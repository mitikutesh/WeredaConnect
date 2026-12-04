using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// ESC-17 (design 4.10): the trip moves the server makes after a delivery, and the answer a client
/// gets when it changes a trip the server already closed. The rules are in <see cref="TripLifecycle"/>
/// and the completion step in <see cref="TripCompletion"/>; the order cron closes the trips that left
/// unbooked (<c>OrderCronFunction</c>).
/// </summary>
public partial class SyncFunction
{
    /// <summary>
    /// ESC-17: after a delivery reached <c>delivered</c>, <c>disputed</c> or <c>cancelled</c> through
    /// sync, its <c>inTransit</c> trip may become <c>delivered</c>: the shared step
    /// <see cref="TripCompletion.TryCompleteAsync"/> (the order cron's system confirm and dispute run it
    /// too, FUP-337). Behind <c>COMMITMENTS_ENABLED</c> like the other 4.10 trip rules. Best effort: a
    /// failure is logged with <c>TRIP_COMPLETE_FAILED</c>, and the trucker can still mark the trip delivered.
    /// </summary>
    /// <param name="delivery">The delivery row as read before the write (its trip, type and order).</param>
    private Task TryCompleteTripAsync(
        Dictionary<string, AttributeValue> delivery, string deliveryId, string deliveryStatus, ILambdaContext context)
        => CommitmentsEnabled
            ? TripCompletion.TryCompleteAsync(_tripRepo, _deliveryRepo, _orderRepo,
                tripId: AttrString(delivery, "tripId"), deliveryType: AttrString(delivery, "deliveryType"),
                deliveryId, deliveryStatus, deliveryOrderId: AttrString(delivery, "orderId"), context)
            : Task.CompletedTask;

    /// <summary>
    /// ESC-17: a change to a trip that is already over (<c>cancelled</c>, <c>delivered</c> or
    /// deleted). When what the client asks already holds (a cancel of a cancelled trip, a delivered
    /// for a delivered one) or the client is behind the stored version (the order cron closed the
    /// trip, or the last delivery made it delivered, while the phone was offline), the answer is a
    /// conflict with the stored row, so the client takes the server's trip (server wins) instead of
    /// retrying an error. Null otherwise: the caller keeps its refusal.
    /// </summary>
    /// <param name="requestedStatus">The status the update sends (null when it sends none); <c>cancelled</c> for a delete.</param>
    private static SyncOperationResult? TerminalTripConflict(
        SyncOperationRequest operation, Dictionary<string, AttributeValue> trip, string? requestedStatus)
    {
        var stored = trip.TryGetValue("deletedAt", out var deletedAt) && !string.IsNullOrEmpty(deletedAt.S)
            ? "cancelled"
            : AttrString(trip, "status");
        var storedVersion = ItemVersion(trip);
        var serverData = ScrubSyncSecrets(CropRepository.FromItem(trip));

        if (requestedStatus == stored)
        {
            return new SyncOperationResult
            {
                OperationId = operation.OperationId,
                Status = "conflict",
                ServerVersion = storedVersion,
                ServerData = serverData,
                Message = $"TRIP_ALREADY_{stored.ToUpperInvariant()}: The trip is already {stored}."
            };
        }

        return StaleClientVersion(operation, storedVersion) is int sent
            ? StaleVersionConflict(operation, storedVersion, sent, serverData)
            : null;
    }
}
