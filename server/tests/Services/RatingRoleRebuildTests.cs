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

    /// <summary>The waits the rebuild asked for, by the attempt that lost (no real sleep).</summary>
    private readonly List<int> _delays = new();

    private RatingRoleRebuild Rebuild() => new(_dynamoDb, "users", "ratings")
    {
        Delay = attempt =>
        {
            _delays.Add(attempt);
            return Task.CompletedTask;
        }
    };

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

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().Be(RoleChangeOutcome.Changed);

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

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().Be(RoleChangeOutcome.NoUser);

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

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().Be(RoleChangeOutcome.Changed);

        Transactions().Should().HaveCount(2);
        _dynamoDb.ReceivedCalls().Count(c => c.GetMethodInfo().Name == nameof(IAmazonDynamoDB.GetItemAsync)).Should().Be(2);
        _dynamoDb.ReceivedCalls().Count(c => c.GetMethodInfo().Name == nameof(IAmazonDynamoDB.QueryAsync)).Should().Be(2);
        _delays.Should().Equal(new[] { 1 }, "one wait before the second read, for the lagging index");
    }

    [Fact]
    public async Task ThreeLostRaces_Throw()
    {
        _dynamoDb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new TransactionCanceledException("conflict"));

        var act = () => Rebuild().ChangeRoleAsync("user-1", "trucker", Now);

        await act.Should().ThrowAsync<TransactionCanceledException>();
        Transactions().Should().HaveCount(RatingRoleRebuild.MaxAttempts);
        _delays.Should().Equal(new[] { 1, 2 }, "a wait between attempts, none after the last");
    }

    [Fact]
    public void TheDefaultDelay_GrowsWithTheAttempt_AndStaysShort()
    {
        RatingRoleRebuild.DelayFor(1, 0).Should().Be(TimeSpan.FromMilliseconds(250));
        RatingRoleRebuild.DelayFor(2, 0).Should().Be(TimeSpan.FromMilliseconds(500));
        RatingRoleRebuild.DelayFor(2, 100).Should().Be(TimeSpan.FromMilliseconds(600), "the jitter adds on");
        var longest = RatingRoleRebuild.DelayFor(RatingRoleRebuild.MaxAttempts - 1, RatingRoleRebuild.MaxJitterMs);
        longest.Should().BeLessThan(TimeSpan.FromSeconds(1), "a 30 second admin call waits at most a few of these");
    }

    [Fact]
    public async Task MoreFlipsThanOneTransaction_WritesTheUsersRowFirst_ThenTheOtherFlips()
    {
        var count = RatingRoleRebuild.RatingsPerTransaction + 5;
        Ratings(Enumerable.Range(0, count).Select(i => Rating($"o{i}:user-1", 4, "farmer", true)).ToArray());

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().Be(RoleChangeOutcome.Changed);

        var writes = Transactions();
        writes.Should().HaveCount(2);
        writes[0].TransactItems.Should().HaveCount(RatingRoleRebuild.RatingsPerTransaction + 1, "99 flips and the users row");
        writes[0].TransactItems[^1].Update.TableName.Should().Be("users");
        writes[1].TransactItems.Should().HaveCount(5).And.OnlyContain(i => i.Update.TableName == "ratings");
    }

    // An unstamped row whose users row keeps losing: no flag may be written without it, or the backfill would
    // find those ratings flagged and stamp too low a count.
    [Fact]
    public async Task AnUnstampedRowThatKeepsLosing_WritesNoFlagWithoutTheUsersRow()
    {
        UserRow("farmer", ratingCount: null);
        var count = RatingRoleRebuild.RatingsPerTransaction + 5;
        Ratings(Enumerable.Range(0, count).Select(i => Rating($"o{i}:user-1", 4, "farmer", null)).ToArray());
        _dynamoDb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new TransactionCanceledException("conflict"));

        var act = () => Rebuild().ChangeRoleAsync("user-1", "trucker", Now);

        await act.Should().ThrowAsync<TransactionCanceledException>();
        Transactions().Should().HaveCount(RatingRoleRebuild.MaxAttempts)
            .And.OnlyContain(t => t.TransactItems.Any(i => i.Update.TableName == "users"));
    }

    [Fact]
    public async Task TheOtherFlipsLosingARace_ReadTheFlagsAgain_AndWriteTheOnesStillDiffering()
    {
        var count = RatingRoleRebuild.RatingsPerTransaction + 2;
        Ratings(Enumerable.Range(0, count).Select(i => Rating($"o{i}:user-1", 4, "farmer", true)).ToArray());
        var calls = 0;
        _dynamoDb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .Returns(_ =>
            {
                calls++;
                if (calls == 2)
                {
                    // The users row and 99 flips stand; a heal set one of the other two meanwhile.
                    Ratings(Enumerable.Range(0, count)
                        .Select(i => Rating($"o{i}:user-1", 4, "farmer", i < RatingRoleRebuild.RatingsPerTransaction + 1 ? false : true))
                        .ToArray());
                    throw new TransactionCanceledException("a flag changed meanwhile");
                }

                return Task.FromResult(new TransactWriteItemsResponse());
            });

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().Be(RoleChangeOutcome.Changed);

        var writes = Transactions();
        writes.Should().HaveCount(3);
        writes[0].TransactItems.Should().Contain(i => i.Update.TableName == "users");
        writes[2].TransactItems.Should().ContainSingle().Which.Update.Key["ratingId"].S
            .Should().Be($"o{RatingRoleRebuild.RatingsPerTransaction + 1}:user-1");
        _dynamoDb.ReceivedCalls().Count(c => c.GetMethodInfo().Name == nameof(IAmazonDynamoDB.GetItemAsync))
            .Should().Be(1, "the users row is written; only the flags are read again");
        _delays.Should().Equal(1);
    }

    [Fact]
    public async Task TheOtherFlipsLosingThreeTimes_KeepTheRoleChange_AndSayFlagsAreLeft()
    {
        var count = RatingRoleRebuild.RatingsPerTransaction + 2;
        Ratings(Enumerable.Range(0, count).Select(i => Rating($"o{i}:user-1", 4, "farmer", true)).ToArray());
        var calls = 0;
        _dynamoDb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .Returns(_ => calls++ == 0
                ? Task.FromResult(new TransactWriteItemsResponse())
                : throw new TransactionCanceledException("conflict"));

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().Be(RoleChangeOutcome.ChangedFlagsLeft);

        Transactions().Should().HaveCount(1 + RatingRoleRebuild.MaxAttempts);
        Transactions().Count(t => t.TransactItems.Any(i => i.Update.TableName == "users")).Should().Be(1);
    }

    [Fact]
    public async Task TheOtherFlipsFailingOtherwise_KeepTheRoleChange_AndSayFlagsAreLeft()
    {
        var count = RatingRoleRebuild.RatingsPerTransaction + 2;
        Ratings(Enumerable.Range(0, count).Select(i => Rating($"o{i}:user-1", 4, "farmer", true)).ToArray());
        var calls = 0;
        _dynamoDb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .Returns(_ => calls++ == 0
                ? Task.FromResult(new TransactWriteItemsResponse())
                : throw new AmazonDynamoDBException("throttled"));

        (await Rebuild().ChangeRoleAsync("user-1", "trucker", Now)).Should().Be(RoleChangeOutcome.ChangedFlagsLeft);

        Transactions().Should().HaveCount(2, "no retry for an error that is not a lost race");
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
