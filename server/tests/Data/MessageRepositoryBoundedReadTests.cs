using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using Xunit;

namespace WeredaConnect.Server.Tests.Data;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md 1.1.0): the two message reads of the Lite contact checks. Both
/// read a bounded number of index rows, whatever the size of the inbox or the thread.
/// </summary>
public class MessageRepositoryBoundedReadTests
{
    private const string Table = "test-messages";

    private readonly IAmazonDynamoDB _dynamo = Substitute.For<IAmazonDynamoDB>();
    private readonly MessageRepository _repo;
    private readonly List<QueryRequest> _queries = new();

    public MessageRepositoryBoundedReadTests()
    {
        _repo = new MessageRepository(_dynamo, Table);
    }

    private void Answer(Func<QueryRequest, QueryResponse> answer)
        => _dynamo.QueryAsync(Arg.Do<QueryRequest>(_queries.Add), Arg.Any<CancellationToken>())
            .Returns(call => answer(call.Arg<QueryRequest>()));

    private static Dictionary<string, AttributeValue> MoreKey() => new() { ["messageId"] = new() { S = "next" } };

    [Fact]
    public async Task TheOldestPage_IsOneAscendingRead()
    {
        Answer(_ => new QueryResponse
        {
            Items = new List<Dictionary<string, AttributeValue>>
            {
                new() { ["messageId"] = new() { S = "m-1" }, ["senderId"] = new() { S = "buyer-1" } }
            },
            LastEvaluatedKey = MoreKey()
        });

        var oldest = await _repo.QueryOldestInConversationAsync("crop:crop-1:buyer-1:farmer-1", 30);

        oldest.Should().ContainSingle().Which["senderId"].Should().Be("buyer-1");
        var query = _queries.Should().ContainSingle().Subject;
        query.IndexName.Should().Be("ConversationIdCreatedAtIndex");
        query.ScanIndexForward.Should().BeTrue();
        query.Limit.Should().Be(30);
    }

    [Fact]
    public async Task AMessageFromTheSender_IsFoundByCount_WithoutLoadingAnyRow()
    {
        Answer(_ => new QueryResponse { Count = 2, Items = new List<Dictionary<string, AttributeValue>>() });

        (await _repo.HasRecentMessageFromAsync("farmer-1", "buyer-1")).Should().BeTrue();

        var query = _queries.Should().ContainSingle().Subject;
        query.IndexName.Should().Be("RecipientIdCreatedAtIndex");
        query.Select.Should().Be(Select.COUNT);
        query.ScanIndexForward.Should().BeFalse();
        query.Limit.Should().Be(100);
        query.FilterExpression.Should().Be("#s = :sender");
        query.ExpressionAttributeValues[":recipient"].S.Should().Be("farmer-1");
        query.ExpressionAttributeValues[":sender"].S.Should().Be("buyer-1");
    }

    [Fact]
    public async Task AnEndlessInbox_IsReadOnlyUpToTheBound()
    {
        // Every page says there is more, and none holds a match.
        Answer(_ => new QueryResponse
        {
            Count = 0,
            Items = new List<Dictionary<string, AttributeValue>>(),
            LastEvaluatedKey = MoreKey()
        });

        (await _repo.HasRecentMessageFromAsync("farmer-1", "buyer-1", maxEvaluated: 250)).Should().BeFalse();

        _queries.Should().HaveCount(3);
        _queries.Sum(q => q.Limit ?? 0).Should().Be(250);
        _queries.Skip(1).Should().OnlyContain(q => q.ExclusiveStartKey != null && q.ExclusiveStartKey.Count > 0);
    }

    [Fact]
    public async Task AShortInbox_StopsAtItsEnd()
    {
        Answer(_ => new QueryResponse { Count = 0, Items = new List<Dictionary<string, AttributeValue>>() });

        (await _repo.HasRecentMessageFromAsync("farmer-1", "buyer-1")).Should().BeFalse();

        _queries.Should().ContainSingle();
    }
}
