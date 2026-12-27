using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using Xunit;

namespace WeredaConnect.Server.Tests.Data;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md 1.1.0): the message reads of the Lite contact checks. Each
/// reads a bounded number of rows, whatever the size of the inbox or the thread, and who wrote in a
/// conversation is answered from a marker, never from where a message sorts by its client clock.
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

    // ===== who wrote in a conversation: a marker, never the order of the thread =====

    private const string Thread = "crop:crop-1:buyer-1:farmer-1";
    private const string MarkerKey = "CONVERSATION_WRITER#crop:crop-1:buyer-1:farmer-1#buyer-1";

    private readonly List<GetItemRequest> _gets = new();
    private readonly List<PutItemRequest> _puts = new();

    private void Marker(Dictionary<string, AttributeValue>? item)
        => _dynamo.GetItemAsync(Arg.Do<GetItemRequest>(_gets.Add), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse { Item = item ?? new Dictionary<string, AttributeValue>() });

    private void AcceptPuts()
        => _dynamo.PutItemAsync(Arg.Do<PutItemRequest>(_puts.Add), Arg.Any<CancellationToken>())
            .Returns(new PutItemResponse());

    [Fact]
    public async Task TheMarker_IsARowInNoIndex_WrittenOnce()
    {
        AcceptPuts();

        await _repo.MarkConversationWriterAsync(Thread, "buyer-1");

        var put = _puts.Should().ContainSingle().Subject;
        put.TableName.Should().Be(Table);
        put.Item["messageId"].S.Should().Be(MarkerKey);
        put.Item["conversationWriterId"].S.Should().Be("buyer-1");
        // No index key: the marker is in no thread, inbox or sent list.
        put.Item.Keys.Should().NotContain(new[] { "conversationId", "senderId", "recipientId", "createdAt" });
        put.ConditionExpression.Should().Be("attribute_not_exists(messageId)");
    }

    [Fact]
    public async Task MarkingTwice_IsNotAnError()
    {
        _dynamo.PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>())
            .Returns<PutItemResponse>(_ => throw new ConditionalCheckFailedException("exists"));

        var act = () => _repo.MarkConversationWriterAsync(Thread, "buyer-1");

        await act.Should().NotThrowAsync();
    }

    [Fact]
    public async Task AMarkedWriter_IsOneConsistentKeyRead_AndTheThreadIsNeverQueried()
    {
        Marker(new()
        {
            ["messageId"] = new() { S = MarkerKey },
            ["conversationWriterId"] = new() { S = "buyer-1" }
        });

        (await _repo.HasWrittenInConversationAsync(Thread, "buyer-1")).Should().BeTrue();

        var get = _gets.Should().ContainSingle().Subject;
        get.Key["messageId"].S.Should().Be(MarkerKey);
        get.ConsistentRead.Should().BeTrue();
        await _dynamo.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task AMessageStoredUnderTheMarkersId_ProvesNothing()
    {
        // A client chose this id for a real message: it carries senderId, never conversationWriterId.
        Marker(new()
        {
            ["messageId"] = new() { S = MarkerKey },
            ["senderId"] = new() { S = "farmer-1" },
            ["conversationId"] = new() { S = "order:order-9:buyer-1:farmer-1" }
        });
        Answer(_ => new QueryResponse { Count = 0, Items = new List<Dictionary<string, AttributeValue>>() });

        (await _repo.HasWrittenInConversationAsync(Thread, "buyer-1")).Should().BeFalse();
    }

    [Fact]
    public async Task AThreadWithoutAMarker_IsSearchedForTheSender_ByCount_AndMarked()
    {
        Marker(null);
        AcceptPuts();
        // The first page holds only the other party's rows (their clock is behind); the second holds the sender's.
        Answer(q => q.ExclusiveStartKey is { Count: > 0 }
            ? new QueryResponse { Count = 1, Items = new List<Dictionary<string, AttributeValue>>() }
            : new QueryResponse { Count = 0, Items = new List<Dictionary<string, AttributeValue>>(), LastEvaluatedKey = MoreKey() });

        (await _repo.HasWrittenInConversationAsync(Thread, "buyer-1")).Should().BeTrue();

        _queries.Should().HaveCount(2);
        var query = _queries[0];
        query.IndexName.Should().Be("ConversationIdCreatedAtIndex");
        query.Select.Should().Be(Select.COUNT);
        query.Limit.Should().Be(100);
        query.FilterExpression.Should().Be("#s = :sender");
        query.ExpressionAttributeValues[":conversation"].S.Should().Be(Thread);
        query.ExpressionAttributeValues[":sender"].S.Should().Be("buyer-1");
        _puts.Should().ContainSingle().Which.Item["messageId"].S.Should().Be(MarkerKey);
    }

    [Fact]
    public async Task AnEndlessThreadWithoutAMarker_IsReadOnlyUpToTheBound_AndNothingIsMarked()
    {
        Marker(null);
        AcceptPuts();
        Answer(_ => new QueryResponse
        {
            Count = 0,
            Items = new List<Dictionary<string, AttributeValue>>(),
            LastEvaluatedKey = MoreKey()
        });

        (await _repo.HasWrittenInConversationAsync(Thread, "buyer-1", maxEvaluated: 250)).Should().BeFalse();

        _queries.Should().HaveCount(3);
        _queries.Sum(q => q.Limit ?? 0).Should().Be(250);
        _puts.Should().BeEmpty();
    }

    [Fact]
    public async Task AnEmptyThread_HasNoWriter()
    {
        Marker(null);
        Answer(_ => new QueryResponse { Count = 0, Items = new List<Dictionary<string, AttributeValue>>() });

        (await _repo.HasWrittenInConversationAsync(Thread, "farmer-1")).Should().BeFalse();

        _queries.Should().ContainSingle();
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
