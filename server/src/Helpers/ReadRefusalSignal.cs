using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Helpers;

/// <summary>
/// FUP-111 (fraud-detection-architecture.md section 15): a REST read refused in a way no current app
/// asks for writes <c>ROLE_FORBIDDEN</c> on the caller, like the /sync refusals FRD-08 counts. The
/// sources: a party filter that names another user (<c>GET /crops?farmerId=</c> by a farmer,
/// <c>GET /trips?truckerId=</c> by a trucker, <c>GET /orders</c> and <c>GET /deliveries</c>),
/// <c>GET /deliveries/{id}</c> and <c>GET /messages/{id}</c> by a caller who is no party to the row,
/// and <c>GET /match</c> by a role other than buyer. FUP-610 adds two photo upload refusals:
/// <c>POST /crops/{id}/photos</c> by a farmer for another farmer's listing and
/// <c>POST /deliveries/{id}/photos</c> by a caller who is no party to the delivery. The other
/// refusals are not sources: the apps send them for honest users (section 15, "Not sources").
/// </summary>
internal static class ReadRefusalSignal
{
    /// <summary>The longest refused id stored as it was sent; user and row ids are UUIDs (36).</summary>
    internal const int MaxStoredIdLength = 64;

    /// <summary>Stored as the entity instead of a refused id that is too long or not id-shaped.</summary>
    internal const string UnreadableIdEntity = "unreadable-id";

    /// <summary>
    /// The entity stored for a refused id. A party filter's id is the raw query value and Fraud Review
    /// shows the entity as text, so a value longer than <see cref="MaxStoredIdLength"/> or with a
    /// character outside letters, digits, <c>-</c>, <c>_</c>, <c>:</c> and <c>.</c> is stored as
    /// <see cref="UnreadableIdEntity"/>. Such values also count once together, as one entity.
    /// </summary>
    internal static string? StoredEntityId(string? id)
        => id == null
           || (id.Length <= MaxStoredIdLength && id.All(c => char.IsAsciiLetterOrDigit(c) || c is '-' or '_' or ':' or '.'))
            ? id
            : UnreadableIdEntity;

    /// <summary>
    /// Record the signal on the caller with the refused id as the entity (a user id for a party
    /// filter, the row id for a read by id, none for <c>GET /match</c>; bounded by
    /// <see cref="StoredEntityId"/>). An admin, a caller without a user id or a Lambda without
    /// <c>FRAUD_SIGNALS_TABLE</c> writes nothing. Best effort: a failed write is logged with the
    /// exception type only, and the 403 is the same either way.
    /// </summary>
    internal static async Task RecordAsync(
        IFraudDetectionService? fraudService, APIGatewayProxyRequest request, string? entityId,
        string entityType, string description, ILambdaContext context)
    {
        var callerId = AuthHelper.GetUserId(request);
        if (fraudService == null || string.IsNullOrEmpty(callerId) || AdminAuthHelper.IsAdmin(request))
        {
            return;
        }

        try
        {
            await fraudService.RecordFraudSignalAsync(
                callerId, FraudDetectionService.RoleForbiddenSignal, StoredEntityId(entityId), entityType, description);
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"Failed to record fraud signal {FraudDetectionService.RoleForbiddenSignal} for user {callerId}: [{ex.GetType().Name}]");
        }
    }
}
