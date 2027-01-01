using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Data;

/// <summary>
/// DynamoDB message repository using the low-level API for AOT compatibility.
/// Manual marshalling — no Document Model or reflection.
///
/// Table schema (Messages):
///   PK: messageId (STRING, client-generated UUID) — sole key, no sort key
///   GSI ConversationIdCreatedAtIndex: conversationId + createdAt
///   GSI RecipientIdCreatedAtIndex:    recipientId + createdAt
///   GSI SenderIdCreatedAtIndex:       senderId + createdAt
///
/// Messages are create-only and immutable; the client-generated messageId + the
/// create-time <c>attribute_not_exists(messageId)</c> condition make the create
/// idempotent across network retries (a re-submission of the same client message
/// is a no-op conflict, not a duplicate row).
/// </summary>
public sealed class MessageRepository : IMessageRepository
{
    private readonly IAmazonDynamoDB _dynamoDb;
    private readonly string _tableName;

    private const string ConversationIndex = "ConversationIdCreatedAtIndex";
    private const string RecipientIndex = "RecipientIdCreatedAtIndex";
    private const string SenderIndex = "SenderIdCreatedAtIndex";

    public MessageRepository(IAmazonDynamoDB dynamoDb, string tableName)
    {
        _dynamoDb = dynamoDb ?? throw new ArgumentNullException(nameof(dynamoDb));
        _tableName = tableName ?? throw new ArgumentNullException(nameof(tableName));
    }

    /// <inheritdoc />
    public async Task<AuthResult<Dictionary<string, object>>> CreateAsync(
        string messageId,
        Dictionary<string, object> data)
    {
        // createdAt is the client's compose time so offline messages sort by when
        // they were written, not when they synced. Fall back to now if missing.
        var createdAt = data.TryGetValue("createdAt", out var caObj)
                        && caObj?.ToString() is { Length: > 0 } ca
            ? ca
            : DateTime.UtcNow.ToString("o");

        var item = new Dictionary<string, AttributeValue>
        {
            { "messageId", new AttributeValue { S = messageId } },
            { "createdAt", new AttributeValue { S = createdAt } },
            { "version", new AttributeValue { N = "1" } }
        };

        foreach (var kvp in data)
        {
            if (kvp.Key is "messageId" or "version" or "createdAt")
            {
                continue;
            }

            item[kvp.Key] = DynamoDbHelper.ToAttributeValue(kvp.Value);
        }

        var request = new PutItemRequest
        {
            TableName = _tableName,
            Item = item,
            ConditionExpression = "attribute_not_exists(messageId)"
        };

        try
        {
            await _dynamoDb.PutItemAsync(request);
            return AuthResult<Dictionary<string, object>>.Success(DynamoDbHelper.FromItem(item));
        }
        catch (ConditionalCheckFailedException)
        {
            return AuthResult<Dictionary<string, object>>.Failure(
                409, "SYNC_CONFLICT", "Message already exists.", "messageId");
        }
    }

    /// <inheritdoc />
    public async Task<Dictionary<string, object>?> GetByIdAsync(string messageId)
    {
        var response = await _dynamoDb.GetItemAsync(new GetItemRequest
        {
            TableName = _tableName,
            Key = new Dictionary<string, AttributeValue>
            {
                { "messageId", new AttributeValue { S = messageId } }
            }
        });

        return response.Item is { Count: > 0 }
            ? DynamoDbHelper.FromItem(response.Item)
            : null;
    }

    /// <inheritdoc />
    public async Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastEvaluatedKey)> QueryByConversationAsync(
        string conversationId,
        int limit = 30,
        Dictionary<string, AttributeValue>? exclusiveStartKey = null)
    {
        if (limit < 1 || limit > 100)
        {
            limit = 30;
        }

        var request = new QueryRequest
        {
            TableName = _tableName,
            IndexName = ConversationIndex,
            KeyConditionExpression = "#c = :val",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                { "#c", "conversationId" }
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":val", new AttributeValue { S = conversationId } }
            },
            ScanIndexForward = false, // newest first
            Limit = limit
        };

        if (exclusiveStartKey != null)
        {
            request.ExclusiveStartKey = exclusiveStartKey;
        }

        var response = await _dynamoDb.QueryAsync(request);
        var items = response.Items.Select(DynamoDbHelper.FromItem).ToList();
        return (items, response.LastEvaluatedKey.Count > 0 ? response.LastEvaluatedKey : null);
    }

    /// <summary>The attribute only a writer marker carries: the id of the user who wrote in the conversation.</summary>
    internal const string ConversationWriterAttribute = "conversationWriterId";

    /// <summary>
    /// The key of the marker that says <paramref name="userId"/> wrote in the conversation. The row
    /// carries no conversationId, senderId, recipientId or createdAt, so it is in none of the indexes
    /// and no thread, inbox or sent list ever returns it.
    /// </summary>
    internal static string ConversationWriterKey(string conversationId, string userId)
        => $"CONVERSATION_WRITER#{conversationId}#{userId}";

    /// <inheritdoc />
    public async Task MarkConversationWriterAsync(string conversationId, string userId)
    {
        try
        {
            await _dynamoDb.PutItemAsync(new PutItemRequest
            {
                TableName = _tableName,
                Item = new Dictionary<string, AttributeValue>
                {
                    { "messageId", new AttributeValue { S = ConversationWriterKey(conversationId, userId) } },
                    { ConversationWriterAttribute, new AttributeValue { S = userId } },
                    { "markedAt", new AttributeValue { S = DateTime.UtcNow.ToString("o") } }
                },
                // Never over a row that is already there (the marker itself, or a message with this id).
                ConditionExpression = "attribute_not_exists(messageId)"
            });
        }
        catch (ConditionalCheckFailedException)
        {
            // Already marked.
        }
    }

    /// <inheritdoc />
    public async Task<bool> HasWrittenInConversationAsync(string conversationId, string userId, int maxEvaluated = 1000)
    {
        var marker = await _dynamoDb.GetItemAsync(new GetItemRequest
        {
            TableName = _tableName,
            Key = new Dictionary<string, AttributeValue>
            {
                { "messageId", new AttributeValue { S = ConversationWriterKey(conversationId, userId) } }
            },
            ConsistentRead = true
        });

        // The attribute is on no message (clients cannot send it), so a message stored under this id proves nothing.
        if (marker.Item != null && marker.Item.TryGetValue(ConversationWriterAttribute, out var writer) && writer.S == userId)
        {
            return true;
        }

        // A thread from before the marker: look for a message from the user, a bounded number of
        // index rows, and mark the thread so the next check is the one read above.
        Dictionary<string, AttributeValue>? startKey = null;
        for (var evaluated = 0; evaluated < maxEvaluated; evaluated += RecentMessagePageSize)
        {
            var request = new QueryRequest
            {
                TableName = _tableName,
                IndexName = ConversationIndex,
                KeyConditionExpression = "#c = :conversation",
                FilterExpression = "#s = :sender",
                ExpressionAttributeNames = new Dictionary<string, string> { { "#c", "conversationId" }, { "#s", "senderId" } },
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    { ":conversation", new AttributeValue { S = conversationId } },
                    { ":sender", new AttributeValue { S = userId } }
                },
                ScanIndexForward = true, // oldest first: where the first writer's message usually is
                Select = Select.COUNT,
                // Limit counts the rows read, before the filter: the bound of this page.
                Limit = Math.Min(RecentMessagePageSize, maxEvaluated - evaluated)
            };
            if (startKey != null)
            {
                request.ExclusiveStartKey = startKey;
            }

            var response = await _dynamoDb.QueryAsync(request);
            if (response.Count > 0)
            {
                try
                {
                    await MarkConversationWriterAsync(conversationId, userId);
                }
                catch (AmazonDynamoDBException)
                {
                    // The answer stands; the next check looks again.
                }

                return true;
            }

            if (response.LastEvaluatedKey is not { Count: > 0 })
            {
                return false;
            }

            startKey = response.LastEvaluatedKey;
        }

        return false;
    }

    /// <summary>Index rows one page of <see cref="HasRecentMessageFromAsync"/> reads.</summary>
    internal const int RecentMessagePageSize = 100;

    /// <inheritdoc />
    public async Task<bool> HasRecentMessageFromAsync(string recipientId, string senderId, int maxEvaluated = 500)
    {
        Dictionary<string, AttributeValue>? startKey = null;
        for (var evaluated = 0; evaluated < maxEvaluated; evaluated += RecentMessagePageSize)
        {
            var request = new QueryRequest
            {
                TableName = _tableName,
                IndexName = RecipientIndex,
                KeyConditionExpression = "#r = :recipient",
                FilterExpression = "#s = :sender",
                ExpressionAttributeNames = new Dictionary<string, string> { { "#r", "recipientId" }, { "#s", "senderId" } },
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    { ":recipient", new AttributeValue { S = recipientId } },
                    { ":sender", new AttributeValue { S = senderId } }
                },
                ScanIndexForward = false, // newest first
                Select = Select.COUNT,
                // Limit counts the rows read, before the filter: the bound of this page.
                Limit = Math.Min(RecentMessagePageSize, maxEvaluated - evaluated)
            };
            if (startKey != null)
            {
                request.ExclusiveStartKey = startKey;
            }

            var response = await _dynamoDb.QueryAsync(request);
            if (response.Count > 0)
            {
                return true;
            }

            if (response.LastEvaluatedKey is not { Count: > 0 })
            {
                return false;
            }

            startKey = response.LastEvaluatedKey;
        }

        return false;
    }

    /// <summary>
    /// WC-281: the most messages one direction of a sync-down pull reads, and the most the
    /// pull returns. At 1000 characters a message this stays well under the Lambda response
    /// limit.
    /// </summary>
    public const int MaxPullItems = 500;

    /// <inheritdoc />
    public Task<List<Dictionary<string, object>>> QueryByRecipientSinceAsync(
        string recipientId, string? since, int limit = 100)
        => QuerySinceAsync(RecipientIndex, "recipientId", recipientId, since, limit);

    /// <inheritdoc />
    public Task<List<Dictionary<string, object>>> QueryBySenderSinceAsync(
        string senderId, string? since, int limit = 100)
        => QuerySinceAsync(SenderIndex, "senderId", senderId, since, limit);

    /// <summary>
    /// Query one participant GSI for items with createdAt &gt; since (oldest
    /// first, so the client can advance its cursor monotonically).
    /// </summary>
    private async Task<List<Dictionary<string, object>>> QuerySinceAsync(
        string indexName, string keyAttr, string keyValue, string? since, int limit)
    {
        if (limit < 1 || limit > 200)
        {
            limit = 100;
        }

        var values = new Dictionary<string, AttributeValue>
        {
            { ":val", new AttributeValue { S = keyValue } }
        };

        // Only declare #ca when the createdAt clause is actually present: DynamoDB
        // rejects a request whose ExpressionAttributeNames contains an unused key
        // (ValidationException). Empty `since` (the recipient-bootstrap case) has no
        // createdAt clause, so #ca must NOT be declared then.
        var names = new Dictionary<string, string> { { "#k", keyAttr } };
        var keyCondition = "#k = :val";
        if (!string.IsNullOrEmpty(since))
        {
            keyCondition += " AND #ca > :since";
            names["#ca"] = "createdAt";
            values[":since"] = new AttributeValue { S = since };
        }

        // Drain the pages since the cursor, newest first, up to MaxPullItems. A single capped
        // page of the OLDEST rows is unsafe here: the sync-down caller merges the recipient
        // and sender results and the client advances its `since` cursor to the newest
        // createdAt it holds (its own sent messages included), so a cut at the old end of
        // one direction would be skipped for good by the other's later timestamps.
        // WC-281: the read used to have no upper bound at all, so a long history passed the
        // Lambda response limit and every pull of that user failed. Reading newest first
        // keeps the newest MaxPullItems: the cursor still lands on the newest message, and
        // only history older than the cap is left out of a pull. `limit` is the page size.
        var results = new List<Dictionary<string, object>>();
        Dictionary<string, AttributeValue>? startKey = null;
        do
        {
            var request = new QueryRequest
            {
                TableName = _tableName,
                IndexName = indexName,
                KeyConditionExpression = keyCondition,
                ExpressionAttributeNames = names,
                ExpressionAttributeValues = values,
                ScanIndexForward = false, // newest first, so the cap keeps the newest
                Limit = Math.Min(limit, MaxPullItems - results.Count)
            };
            if (startKey != null)
            {
                request.ExclusiveStartKey = startKey;
            }

            var response = await _dynamoDb.QueryAsync(request);
            results.AddRange(response.Items.Select(DynamoDbHelper.FromItem));
            startKey = response.LastEvaluatedKey.Count > 0 ? response.LastEvaluatedKey : null;
        } while (startKey != null && results.Count < MaxPullItems);

        // Oldest first, as the interface promises.
        results.Reverse();
        return results;
    }
}
