using System.Globalization;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Services;

/// <summary>
/// FUP-196 (rating-api.md 1.8.0 "Stored aggregate" step 5): the role change rebuilds the stored rating for the
/// new role. The plan (which stars count, which flags change), the conditions of the write, the retry on a lost
/// race, and the split of many flips. Against real DynamoDB in <c>Integration/RatingRoleRebuildDynamoDbTests</c>.
/// </summary>
public class RatingRoleRebuildTests
{
    private const string Now = "2026-12-03T09:00:00.000Z";

    private readonly IAmazonDynamoDB _dynamoDb = Substitute.For<IAmazonDynamoDB>();

    public RatingRoleRebuildTests()
    {
        _dynamoDb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .Returns(new TransactWriteItemsResponse());
        UserRow("farmer", ratingCount: 2);
        Ratings();
    }

    private RatingRoleRebuild Rebuild() => new(_dynamoDb, "users", "ratings");

    private void UserRow(string? role, long? ratingCount)
    {
        var item = new Dictionary<string, AttributeValue> { ["userId"] = new() { S = "user-1" } };
        if (role != null)
        {
            item["role"] = new AttributeValue { S = role };
        }

        if (ratingCount != null)
        {
            item["ratingCount"] = new AttributeValue { N = ratingCount.Value.ToString(CultureInfo.InvariantCulture) };
        }

        _dynamoDb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse { Item = item });
    }

    private static Dictionary<string, AttributeValue> Rating(
        string ratingId, int stars, string role, bool? inAggregate, bool excluded = false)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            ["ratingId"] = new() { S = ratingId },
            ["stars"] = new() { N = stars.ToString(CultureInfo.InvariantCulture) },
            ["rateeRole"] = new() { S = role }
        };
        if (inAggregate != null)
        {
            item["inAggregate"] = new AttributeValue { BOOL = inAggregate.Value, IsBOOLSet = true };
        }

        if (excluded)
        {
            item["aggregateExclusion"] = new AttributeValue { S = "linked_accounts" };
        }

        return item;
    }

    private void Ratings(params Dictionary<string, AttributeValue>[] ratings)
        => _dynamoDb.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = ratings.ToList() });

    private List<TransactWriteItemsRequest> Transactions()
        => _dynamoDb.ReceivedCalls()
            .Where(c => c.GetMethodInfo().Name == nameof(IAmazonDynamoDB.TransactWriteItemsAsync))
            .Select(c => (TransactWriteItemsRequest)c.GetArguments()[0]!)
            .ToList();

    private static Update UsersUpdate(TransactWriteItemsRequest request)
        => request.TransactItems.Single(i => i.Update.TableName == "users").Update;

    private static Dictionary<string, bool> Flags(TransactWriteItemsRequest request)
        => request.TransactItems.Where(i => i.Update.TableName == "ratings")
            .ToDictionary(i => i.Update.Key["ratingId"].S, i => i.Update.ExpressionAttributeValues[":ia"].BOOL ?? false);

    [Fact]
    public async Task FarmerToTrucker_CountsOnlyTheTruckerStars_AndFlipsEveryFlagThatDiffers()
    {
        Ratings(
            Rating("o1:user-1", 5, "farmer", true),
            Rating("o2:user-1", 3, "farmer", true),
            Rating("o3:user-1", 4, "farmer", null),
            Rating("o4:user-1", 2, "trucker", false),
            Rating("o5:user-1", 5, "trucker", false, excluded: true));

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().BeTrue();

        var write = Transactions().Single();
        var user = UsersUpdate(write);
        user.UpdateExpression.Should().Be("SET #role = :newRole, #updatedAt = :now, #rs = :sum, #rc = :count, #raa = :now");
        user.ExpressionAttributeValues[":newRole"].S.Should().Be("trucker");
        user.ExpressionAttributeValues[":sum"].N.Should().Be("2", "only the trucker rating counts; the linked one never does");
        user.ExpressionAttributeValues[":count"].N.Should().Be("1");
        user.ExpressionAttributeValues[":now"].S.Should().Be(Now);
        user.ConditionExpression.Should().Be("attribute_exists(userId) AND #role = :readRole AND #rc = :readCount");
        user.ExpressionAttributeValues[":readRole"].S.Should().Be("farmer");
        user.ExpressionAttributeValues[":readCount"].N.Should().Be("2");
        Flags(write).Should().BeEquivalentTo(new Dictionary<string, bool>
        {
            ["o1:user-1"] = false,
            ["o2:user-1"] = false,
            ["o3:user-1"] = false,
            ["o4:user-1"] = true
        }, "the excluded rating is already out and keeps its flag");
        var conditions = write.TransactItems.Where(i => i.Update.TableName == "ratings")
            .ToDictionary(i => i.Update.Key["ratingId"].S, i => i.Update.ConditionExpression);
        conditions["o1:user-1"].Should().Be("attribute_exists(ratingId) AND #ia = :was");
        conditions["o3:user-1"].Should().Be("attribute_exists(ratingId) AND attribute_not_exists(#ia)");
    }

    [Fact]
    public async Task TheQuery_ReadsTheRateeIndex_WithTheFlagAndTheExclusion()
    {
        QueryRequest? query = null;
        _dynamoDb.QueryAsync(Arg.Do<QueryRequest>(r => query = r), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = new List<Dictionary<string, AttributeValue>>() });

        await Rebuild().ChangeRoleAsync("user-1", "trucker", Now);

        query!.IndexName.Should().Be("RateeIdCreatedAtIndex");
        query.KeyConditionExpression.Should().Be("rateeId = :u");
        query.FilterExpression.Should().BeNull("every rating is read, flagged or not");
        query.ProjectionExpression.Should().Contain("#ia").And.Contain("#ex");
        _dynamoDb.ReceivedCalls().Should().Contain(c => c.GetMethodInfo().Name == nameof(IAmazonDynamoDB.GetItemAsync)
            && ((GetItemRequest)c.GetArguments()[0]!).ConsistentRead == true);
    }

    [Fact]
    public async Task ToBuyer_StoresNoRating_AndTakesEveryFlagOut()
    {
        Ratings(Rating("o1:user-1", 5, "farmer", true), Rating("o2:user-1", 4, "trucker", false));

        await Rebuild().ChangeRoleAsync("user-1", "buyer", Now);

        var write = Transactions().Single();
        UsersUpdate(write).ExpressionAttributeValues[":sum"].N.Should().Be("0");
        UsersUpdate(write).ExpressionAttributeValues[":count"].N.Should().Be("0");
        Flags(write).Should().BeEquivalentTo(new Dictionary<string, bool> { ["o1:user-1"] = false });
    }

    [Fact]
    public async Task ARowWithoutRoleOrCount_IsConditionedOnTheirAbsence()
    {
        UserRow(role: null, ratingCount: null);

        await Rebuild().ChangeRoleAsync("user-1", "farmer", Now);

        UsersUpdate(Transactions().Single()).ConditionExpression
            .Should().Be("attribute_exists(userId) AND attribute_not_exists(#role) AND attribute_not_exists(#rc)");
    }

    [Fact]
    public async Task NoUsersRow_IsFalse_AndWritesNothing()
    {
        _dynamoDb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>()).Returns(new GetItemResponse());

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().BeFalse();

        Transactions().Should().BeEmpty();
    }

    [Fact]
    public async Task ALostRace_ReadsAgain_AndWritesTheFreshPlan()
    {
        var calls = 0;
        _dynamoDb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .Returns(_ => calls++ == 0
                ? throw new TransactionCanceledException("a rating was created meanwhile")
                : Task.FromResult(new TransactWriteItemsResponse()));

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().BeTrue();

        Transactions().Should().HaveCount(2);
        _dynamoDb.ReceivedCalls().Count(c => c.GetMethodInfo().Name == nameof(IAmazonDynamoDB.GetItemAsync)).Should().Be(2);
        _dynamoDb.ReceivedCalls().Count(c => c.GetMethodInfo().Name == nameof(IAmazonDynamoDB.QueryAsync)).Should().Be(2);
    }

    [Fact]
    public async Task ThreeLostRaces_Throw()
    {
        _dynamoDb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new TransactionCanceledException("conflict"));

        var act = () => Rebuild().ChangeRoleAsync("user-1", "trucker", Now);

        await act.Should().ThrowAsync<TransactionCanceledException>();
        Transactions().Should().HaveCount(RatingRoleRebuild.MaxAttempts);
    }

    [Fact]
    public async Task MoreFlipsThanOneTransaction_WritesTheEarlierFlipsFirst_AndTheUsersRowLast()
    {
        var count = RatingRoleRebuild.RatingsPerTransaction + 5;
        Ratings(Enumerable.Range(0, count).Select(i => Rating($"o{i}:user-1", 4, "farmer", true)).ToArray());

        await Rebuild().ChangeRoleAsync("user-1", "trucker", Now);

        var writes = Transactions();
        writes.Should().HaveCount(2);
        writes[0].TransactItems.Should().HaveCount(RatingRoleRebuild.RatingsPerTransaction)
            .And.OnlyContain(i => i.Update.TableName == "ratings");
        writes[1].TransactItems.Should().HaveCount(6, "the 5 other flips and the users row");
        writes[1].TransactItems[^1].Update.TableName.Should().Be("users");
    }

    [Fact]
    public async Task TheSameRole_RebuildsTheAggregate_WithNoFlipWhenTheFlagsAgree()
    {
        Ratings(Rating("o1:user-1", 5, "farmer", true), Rating("o2:user-1", 4, "farmer", true));

        await Rebuild().ChangeRoleAsync("user-1", "farmer", Now);

        var write = Transactions().Single();
        write.TransactItems.Should().ContainSingle();
        UsersUpdate(write).ExpressionAttributeValues[":sum"].N.Should().Be("9");
        UsersUpdate(write).ExpressionAttributeValues[":count"].N.Should().Be("2");
    }
}
