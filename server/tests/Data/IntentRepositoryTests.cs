using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using Xunit;

namespace WeredaConnect.Server.Tests.Data;

/// <summary>
/// FUP-305: the buyer's own partition as <c>GET /intents</c> reads it (push-alerts-api.md 1.6.0):
/// strongly consistent, every page walked up to the cap, and whether the walk reached the end.
/// </summary>
public class IntentRepositoryTests
{
    private const string Table = "test-intents";

    private readonly IAmazonDynamoDB _dynamoDb = Substitute.For<IAmazonDynamoDB>();
    private readonly IntentRepository _repo;

    public IntentRepositoryTests()
    {
        _repo = new IntentRepository(_dynamoDb, Table);
    }

    private static Dictionary<string, AttributeValue> Item(string intentId) => new()
    {
        ["buyerId"] = new AttributeValue { S = "buyer-1" },
        ["intentId"] = new AttributeValue { S = intentId },
        ["cropType"] = new AttributeValue { S = "teff" },
    };

    private static QueryResponse Page(string intentId, bool more) => new()
    {
        Items = new List<Dictionary<string, AttributeValue>> { Item(intentId) },
        LastEvaluatedKey = more
            ? new Dictionary<string, AttributeValue>
            {
                ["buyerId"] = new AttributeValue { S = "buyer-1" },
                ["intentId"] = new AttributeValue { S = intentId },
            }
            : new Dictionary<string, AttributeValue>(),
    };

    [Fact]
    public async Task QueryByBuyer_WalksEveryPage_StronglyConsistent_AndIsComplete()
    {
        var requests = new List<QueryRequest>();
        _dynamoDb.QueryAsync(Arg.Do<QueryRequest>(requests.Add), Arg.Any<CancellationToken>())
            .Returns(Page("a", more: true), Page("b", more: false));

        var (rows, complete) = await _repo.QueryByBuyerAsync("buyer-1");

        rows.Select(r => r["intentId"].ToString()).Should().Equal("a", "b");
        complete.Should().BeTrue();
        requests.Should().HaveCount(2);
        requests.Should().OnlyContain(r => r.ConsistentRead == true && r.TableName == Table);
        requests[0].ExpressionAttributeValues[":b"].S.Should().Be("buyer-1");
        requests[1].ExclusiveStartKey["intentId"].S.Should().Be("a");
    }

    [Fact]
    public async Task QueryByBuyer_StoppedByThePageCap_IsNotComplete()
    {
        var page = 0;
        _dynamoDb.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(_ => Page($"i-{page++}", more: true));

        var (rows, complete) = await _repo.QueryByBuyerAsync("buyer-1");

        complete.Should().BeFalse();
        rows.Should().HaveCount(50);
        await _dynamoDb.Received(50).QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
    }
}
