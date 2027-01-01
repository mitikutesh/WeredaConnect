using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Data;

/// <summary>
/// Repository interface for chat message persistence in DynamoDB.
/// Messages are create-only and immutable.
/// </summary>
public interface IMessageRepository
{
    /// <summary>
    /// Create a message. Idempotent: fails with SYNC_CONFLICT if the messageId
    /// already exists (attribute_not_exists guard), so a network retry of the
    /// same client message never writes a duplicate row.
    /// </summary>
    Task<AuthResult<Dictionary<string, object>>> CreateAsync(
        string messageId,
        Dictionary<string, object> data);

    /// <summary>Get a message by its id. Returns null if not found.</summary>
    Task<Dictionary<string, object>?> GetByIdAsync(string messageId);

    /// <summary>
    /// Query a conversation thread (newest first), paginated, via
    /// ConversationIdCreatedAtIndex.
    /// </summary>
    Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastEvaluatedKey)> QueryByConversationAsync(
        string conversationId,
        int limit = 30,
        Dictionary<string, AttributeValue>? exclusiveStartKey = null);

    /// <summary>
    /// Query messages addressed to a recipient with createdAt &gt; since
    /// (oldest first), via RecipientIdCreatedAtIndex. Used by the sync-down pull.
    /// WC-281: at most the newest <c>MessageRepository.MaxPullItems</c> of them.
    /// </summary>
    Task<List<Dictionary<string, object>>> QueryByRecipientSinceAsync(
        string recipientId,
        string? since,
        int limit = 100);

    /// <summary>
    /// Query messages sent by a user with createdAt &gt; since (oldest first),
    /// via SenderIdCreatedAtIndex. Used to reconstruct a user's own sent history
    /// on a fresh device / web client.
    /// WC-281: at most the newest <c>MessageRepository.MaxPullItems</c> of them.
    /// </summary>
    Task<List<Dictionary<string, object>>> QueryBySenderSinceAsync(
        string senderId,
        string? since,
        int limit = 100);

    /// <summary>
    /// WC-281: records that <paramref name="userId"/> wrote in the conversation (a marker row keyed by
    /// the conversation and the user, in no index). Idempotent. Written before the first message of a
    /// listing conversation is stored, so <see cref="HasWrittenInConversationAsync"/> never depends on
    /// where a message sorts by its client <c>createdAt</c>.
    /// </summary>
    Task MarkConversationWriterAsync(string conversationId, string userId);

    /// <summary>
    /// WC-281: whether <paramref name="userId"/> wrote in the conversation. One consistent read of
    /// the marker (<see cref="MarkConversationWriterAsync"/>), whatever the thread's length and
    /// whatever the clocks of the two phones. A thread without a marker (stored before markers were
    /// written) is searched for a message from the user, at most <paramref name="maxEvaluated"/>
    /// index rows of ConversationIdCreatedAtIndex (counted, nothing returned), and marked when one is found.
    /// </summary>
    Task<bool> HasWrittenInConversationAsync(string conversationId, string userId, int maxEvaluated = 1000);

    /// <summary>
    /// WC-281: whether <paramref name="senderId"/> has sent <paramref name="recipientId"/> a message,
    /// looking at the recipient's newest messages only: at most <paramref name="maxEvaluated"/> index
    /// rows are read (RecipientIdCreatedAtIndex, newest first, counted, nothing returned), never the
    /// whole inbox.
    /// </summary>
    Task<bool> HasRecentMessageFromAsync(string recipientId, string senderId, int maxEvaluated = 500);
}
