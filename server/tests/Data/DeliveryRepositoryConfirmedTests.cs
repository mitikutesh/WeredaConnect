using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using Xunit;

namespace WeredaConnect.Server.Tests.Data;

/// <summary>
/// GCR-12: the rating reminder's read of the deliveries confirmed in a window. One page of the
/// <c>StatusIndex</c> (<c>status</c> + <c>confirmedAt</c>), the window in the key condition, oldest first,
/// soft-deleted rows filtered out, the page token passed through both ways.
/// </summary>
public class DeliveryRepositoryConfirmedTests
{
    private const string Table = "deliveries-test";
    private const string From = "2026-11-27T07:00:00.0000000Z";
    private const string To = "2026-11-27T10:00:00.0000000Z";

    private readonly IAmazonDynamoDB _dynamoDb = Substitute.For<IAmazonDynamoDB>();
    private readonly DeliveryRepository _repo;
    private QueryRequest? _query;

    public DeliveryRepositoryConfirmedTests()
    {
        _dynamoDb.QueryAsync(Arg.Do<QueryRequest>(r => _query = r), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse
            {
                Items = new List<Dictionary<string, AttributeValue>>
                {
                    new()
                    {
                        ["deliveryId"] = new AttributeValue { S = "del-1" },
                        ["orderId"] = new AttributeValue { S = "ord-1" },
                        ["confirmedAt"] = new AttributeValue { S = From }
                    }
                },
                LastEvaluatedKey = new Dictionary<string, AttributeValue>()
            });
        _repo = new DeliveryRepository(_dynamoDb, Table);
    }

    [Fact]
    public async Task QueryConfirmedBetween_ReadsTheStatusIndex_WindowInTheKey_OldestFirst()
    {
        var (items, next) = await _repo.QueryConfirmedBetweenAsync("delivered", From, To);

        _query!.TableName.Should().Be(Table);
        _query.IndexName.Should().Be("StatusIndex");
        _query.KeyConditionExpression.Should().Be("#status = :status AND #confirmedAt BETWEEN :from AND :to");
        _query.ExpressionAttributeNames["#status"].Should().Be("status");
        _query.ExpressionAttributeNames["#confirmedAt"].Should().Be("confirmedAt");
        _query.ExpressionAttributeValues[":status"].S.Should().Be("delivered");
        _query.ExpressionAttributeValues[":from"].S.Should().Be(From);
        _query.ExpressionAttributeValues[":to"].S.Should().Be(To);
        _query.FilterExpression.Should().Be("attribute_not_exists(#deletedAt)");
        _query.ExpressionAttributeNames["#deletedAt"].Should().Be("deletedAt");
        _query.ScanIndexForward.Should().BeTrue();
        _query.Limit.Should().Be(50);
        _query.ExclusiveStartKey.Should().BeNullOrEmpty();
        _query.ConsistentRead.Should().NotBe(true, "a GSI read cannot be consistent");

        items.Should().ContainSingle().Which["orderId"].Should().Be("ord-1");
        next.Should().BeNull("an empty last key is the end");
    }

    [Theory]
    [InlineData(0, 50)]
    [InlineData(51, 50)]
    [InlineData(10, 10)]
    public async Task QueryConfirmedBetween_PageSizeIsOneTo50(int asked, int read)
    {
        await _repo.QueryConfirmedBetweenAsync("delivered", From, To, asked);

        _query!.Limit.Should().Be(read);
    }

    [Fact]
    public async Task QueryConfirmedBetween_PassesThePageTokenBothWays()
    {
        var start = new Dictionary<string, AttributeValue> { ["deliveryId"] = new AttributeValue { S = "del-0" } };
        var last = new Dictionary<string, AttributeValue> { ["deliveryId"] = new AttributeValue { S = "del-9" } };
        _dynamoDb.QueryAsync(Arg.Do<QueryRequest>(r => _query = r), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = new List<Dictionary<string, AttributeValue>>(), LastEvaluatedKey = last });

        var (items, next) = await _repo.QueryConfirmedBetweenAsync("delivered", From, To, 50, start);

        _query!.ExclusiveStartKey.Should().BeSameAs(start);
        items.Should().BeEmpty();
        next.Should().BeSameAs(last);
    }
}
