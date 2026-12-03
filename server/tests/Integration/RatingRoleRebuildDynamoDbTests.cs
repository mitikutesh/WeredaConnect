using System.Globalization;
using System.Text.Json;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Integration;

/// <summary>
/// FUP-196 against real DynamoDB (rating-api.md 1.8.0 "Stored aggregate" step 5): an admin <c>change_role</c>
/// leaves only the ratings received in the new role in the stored sum and count, flips <c>inAggregate</c> to
/// match, keeps a rating between linked accounts out, and the deployed rating create keeps the rebuilt
/// aggregate exact afterwards. Shares the users and ratings tables of the rating aggregate collection.
/// </summary>
[Collection(RatingAggregateDynamoDbCollection.Name)]
[Trait("Category", "Integration")]
public sealed class RatingRoleRebuildDynamoDbTests
{
    private const string Now = "2026-12-03T09:00:00.000Z";

    private readonly RatingAggregateDynamoDbFixture _db;

    public RatingRoleRebuildDynamoDbTests(RatingAggregateDynamoDbFixture db)
    {
        _db = db;
    }

    private static string Id(string prefix) => $"{prefix}-{Guid.NewGuid():N}";

    private RatingRepository Repo() => new(_db.Client, _db.Ratings, _db.Users);

    private RatingRoleRebuild Rebuild() => new(_db.Client, _db.Users, _db.Ratings);

    /// <summary>A users row as registration writes it since ESC-28: stamped, no rating yet.</summary>
    private async Task<string> PutUser(string role)
    {
        var userId = Id(role);
        await _db.Client.PutItemAsync(_db.Users, new Dictionary<string, AttributeValue>
        {
            ["userId"] = new() { S = userId },
            ["role"] = new() { S = role },
            ["woreda"] = new() { S = "Jimma" },
            ["ratingSum"] = new() { N = "0" },
            ["ratingCount"] = new() { N = "0" },
            ["ratingsAggregatedAt"] = new() { S = "2026-11-01T00:00:00.000Z" },
            ["createdAt"] = new() { S = "2026-11-01T00:00:00.000Z" },
            ["version"] = new() { N = "1" }
        });
        return userId;
    }

    private static Dictionary<string, object> RatingData(string rateeId, string rateeRole, int stars, string orderId) => new()
    {
        ["orderId"] = orderId,
        ["raterId"] = "buyer-1",
        ["rateeId"] = rateeId,
        ["rateeRole"] = rateeRole,
        ["stars"] = stars
    };

    /// <summary>A rating through the deployed create (rating-api.md "Stored aggregate" step 1).</summary>
    private async Task<string> Create(string rateeId, string rateeRole, int stars)
    {
        var orderId = Id("order");
        var ratingId = $"{orderId}:{rateeId}";
        (await Repo().CreateAsync(ratingId, RatingData(rateeId, rateeRole, stars, orderId))).IsSuccess.Should().BeTrue();
        return ratingId;
    }

    /// <summary>A rating between linked accounts (rating-api.md 1.7.0): stored, never in the aggregate.</summary>
    private async Task<string> CreateLinked(string rateeId, string rateeRole, int stars)
    {
        var orderId = Id("order");
        var ratingId = $"{orderId}:{rateeId}";
        (await Repo().CreateOutsideAggregateAsync(ratingId, RatingData(rateeId, rateeRole, stars, orderId), RatingRepository.LinkedAccountsExclusion))
            .IsSuccess.Should().BeTrue();
        return ratingId;
    }

    private async Task<Dictionary<string, AttributeValue>> Row(string table, string key, string id)
        => (await _db.Client.GetItemAsync(new GetItemRequest
        {
            TableName = table,
            Key = new Dictionary<string, AttributeValue> { [key] = new() { S = id } },
            ConsistentRead = true
        })).Item;

    private async Task<(string Role, long Sum, long Count, bool Stamped)> User(string userId)
    {
        var row = await Row(_db.Users, "userId", userId);
        return (row["role"].S,
            long.Parse(row["ratingSum"].N, CultureInfo.InvariantCulture),
            long.Parse(row["ratingCount"].N, CultureInfo.InvariantCulture),
            row.ContainsKey("ratingsAggregatedAt"));
    }

    private async Task<bool?> InAggregate(string ratingId)
        => (await Row(_db.Ratings, "ratingId", ratingId)).TryGetValue("inAggregate", out var flag) ? flag.BOOL : null;

    /// <summary>The ratee index is eventually consistent: wait until it shows the ratings.</summary>
    private async Task WaitForRatings(string rateeId, int count)
    {
        for (var i = 0; i < 50; i++)
        {
            var page = await _db.Client.QueryAsync(new QueryRequest
            {
                TableName = _db.Ratings,
                IndexName = RatingAggregateBackfill.RateeIndex,
                KeyConditionExpression = "rateeId = :u",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":u"] = new() { S = rateeId } }
            });
            if (page.Items.Count >= count)
            {
                return;
            }

            await Task.Delay(100);
        }

        throw new TimeoutException($"The ratee index never showed {count} ratings.");
    }

    [LocalDynamoDbFact]
    public async Task FarmerToTruckerAndBack_TheStoredRatingFollowsTheRole_AndTheCreateKeepsItExact()
    {
        var userId = await PutUser("farmer");
        var farmer1 = await Create(userId, "farmer", 5);
        var farmer2 = await Create(userId, "farmer", 3);
        var linked = await CreateLinked(userId, "trucker", 1);
        (await User(userId)).Should().Be(("farmer", 8L, 2L, true));
        await WaitForRatings(userId, 3);

        (await Rebuild().ChangeRoleAsync(userId, "trucker", Now)).Should().Be(RoleChangeOutcome.Changed);

        (await User(userId)).Should().Be(("trucker", 0L, 0L, true), "nothing was received as a trucker; the linked rating never counts");
        (await InAggregate(farmer1)).Should().BeFalse();
        (await InAggregate(farmer2)).Should().BeFalse();
        (await InAggregate(linked)).Should().BeFalse();

        // A trucker rating after the change: the deployed create adds it to the rebuilt aggregate.
        var trucker = await Create(userId, "trucker", 4);
        (await User(userId)).Should().Be(("trucker", 4L, 1L, true));
        // A rating of the old role (an order from before the change) stays out (rating-api.md step 2).
        var late = await Create(userId, "farmer", 2);
        (await InAggregate(late)).Should().BeFalse();
        (await User(userId)).Should().Be(("trucker", 4L, 1L, true));
        await WaitForRatings(userId, 5);

        (await Rebuild().ChangeRoleAsync(userId, "farmer", Now)).Should().Be(RoleChangeOutcome.Changed);

        (await User(userId)).Should().Be(("farmer", 10L, 3L, true), "the three farmer ratings, 5 + 3 + 2");
        (await InAggregate(farmer1)).Should().BeTrue();
        (await InAggregate(farmer2)).Should().BeTrue();
        (await InAggregate(late)).Should().BeTrue();
        (await InAggregate(trucker)).Should().BeFalse();
        (await InAggregate(linked)).Should().BeFalse();
    }

    [LocalDynamoDbFact]
    public async Task AnUnstampedRow_IsStampedWithTheExactAggregateOfTheNewRole()
    {
        // A row from before ESC-28 (no rating fields) with an unflagged trucker rating.
        var userId = Id("farmer");
        await _db.Client.PutItemAsync(_db.Users, new Dictionary<string, AttributeValue>
        {
            ["userId"] = new() { S = userId },
            ["role"] = new() { S = "farmer" },
            ["createdAt"] = new() { S = "2026-01-01T00:00:00.000Z" }
        });
        var orderId = Id("order");
        var legacy = $"{orderId}:{userId}";
        await _db.Client.PutItemAsync(_db.Ratings, new Dictionary<string, AttributeValue>
        {
            ["ratingId"] = new() { S = legacy },
            ["orderId"] = new() { S = orderId },
            ["raterId"] = new() { S = "buyer-1" },
            ["rateeId"] = new() { S = userId },
            ["rateeRole"] = new() { S = "trucker" },
            ["stars"] = new() { N = "4" },
            ["createdAt"] = new() { S = DateTime.UtcNow.ToString("o") }
        });
        await WaitForRatings(userId, 1);

        (await Rebuild().ChangeRoleAsync(userId, "trucker", Now)).Should().Be(RoleChangeOutcome.Changed);

        (await User(userId)).Should().Be(("trucker", 4L, 1L, true));
        (await InAggregate(legacy)).Should().BeTrue();
    }

    [LocalDynamoDbFact]
    public async Task TheAdminRoute_ChangesTheRoleWithTheRebuiltRating()
    {
        var userId = await PutUser("trucker");
        await Create(userId, "trucker", 5);
        await WaitForRatings(userId, 1);
        var admin = new AdminFunction(_db.Client, _db.Users) { RatingsTable = _db.Ratings };

        var response = await admin.FunctionHandler(new APIGatewayProxyRequest
        {
            HttpMethod = "POST",
            Path = $"/admin/users/{userId}/action",
            Body = JsonSerializer.Serialize(new { action = "change_role", newRole = "buyer" }),
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
            {
                Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "role", "admin" } }
            }
        }, new TestLambdaContext());

        response.StatusCode.Should().Be(200, response.Body);
        (await User(userId)).Should().Be(("buyer", 0L, 0L, true));
    }
}
