using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;

namespace WeredaConnect.Server.Helpers;

/// <summary>
/// ESC-17 (design 4.10): the last delivery done finishes its trip. One step for every writer of a delivery's
/// end: the sync's delivery writes (the buyer's confirm, a party's dispute or cancel,
/// <c>SyncFunction.TryCompleteTripAsync</c>) and, since FUP-337, the order cron's system confirm (T9) and
/// system dispute (T8 or T9) of a delivery on the road. The rules are <see cref="TripLifecycle"/>'s; the
/// callers keep their own <c>COMMITMENTS_ENABLED</c> gate.
/// </summary>
public static class TripCompletion
{
    /// <summary>Pages of the deliveries TripIdIndex read per trip at most; a trip with more is left to its trucker.</summary>
    public const int MaxDeliveryPages = 10;

    private const int DeliveryPageSize = 50;

    private const string SelfPickupDeliveryType = "self_pickup";

    /// <summary>
    /// After a delivery reached <c>delivered</c>, <c>disputed</c> or <c>cancelled</c>, an <c>inTransit</c> trip
    /// becomes <c>delivered</c> when every delivery on it is done or cancelled and at least one is done
    /// (<see cref="TripLifecycle.AllDeliveriesDone"/>), and no order on it still waits for the truck without a
    /// done delivery (<see cref="TripLifecycle.FirstOrderAwaitingCarriage"/>: a funded or accepted order may have
    /// no delivery yet). The trip is read strongly consistent; the deliveries and the orders through their
    /// TripIdIndex, which can lag the write the caller just made, so that delivery counts with the status it was
    /// given (and a lagging order row of a done delivery does not hold the trip). The trip write is conditioned
    /// on the version read and on <c>inTransit</c> (<see cref="ITripRepository.TryMarkDeliveredAsync"/>), so the
    /// trucker's own "Mark delivered" landing first wins and a replay changes nothing. A self-pickup never
    /// touches a trip. Best effort, never throws: the delivery write has landed, a failure is logged with
    /// <c>TRIP_COMPLETE_FAILED</c>, and the trucker can still mark the trip delivered.
    /// </summary>
    /// <param name="tripId">The delivery's trip, as read before the write.</param>
    /// <param name="deliveryType">The delivery's <c>deliveryType</c> (a self-pickup is left out).</param>
    /// <param name="deliveryStatus">The status the caller's write gave the delivery.</param>
    /// <param name="deliveryOrderId">The delivery's order, as read before the write (empty when it has none).</param>
    public static async Task TryCompleteAsync(
        ITripRepository trips, IDeliveryRepository deliveries, IOrderRepository orders,
        string tripId, string deliveryType, string deliveryId, string deliveryStatus, string deliveryOrderId,
        ILambdaContext context)
    {
        if (deliveryStatus is not ("delivered" or "disputed" or "cancelled")
            || deliveryType == SelfPickupDeliveryType
            || tripId.Length == 0)
        {
            return;
        }

        try
        {
            var trip = await trips.GetRawItemAsync(tripId);
            if (trip == null || Attr(trip, "status") != "inTransit" || trip.ContainsKey("deletedAt"))
            {
                return;
            }

            var onTrip = await ReadDeliveryStatusesAsync(deliveries, tripId, deliveryId, deliveryStatus, deliveryOrderId);
            if (onTrip == null)
            {
                context.Logger.LogWarning(
                    $"Trip {MoneyAlarmLog.LogId(tripId)}: more than {MaxDeliveryPages * DeliveryPageSize} deliveries; left for the trucker to mark delivered.");
                return;
            }

            if (!TripLifecycle.AllDeliveriesDone(onTrip.Select(d => d.Status).ToList()))
            {
                return;
            }

            var tripOrders = await orders.QueryByTripAsync(tripId) ?? new List<Dictionary<string, object>>();
            var waiting = TripLifecycle.FirstOrderAwaitingCarriage(
                tripOrders.Select(o => (Item(o, "orderId"), Item(o, "status"))), onTrip);
            if (waiting != null)
            {
                context.Logger.LogInformation(
                    $"Trip {MoneyAlarmLog.LogId(tripId)}: order {MoneyAlarmLog.LogId(waiting)} still waits for the truck; not marked delivered.");
                return;
            }

            var marked = await trips.TryMarkDeliveredAsync(
                tripId, Attr(trip, "createdAt"), Version(trip), DateTime.UtcNow.ToString("o"));
            context.Logger.LogInformation(marked
                ? $"Trip {MoneyAlarmLog.LogId(tripId)}: inTransit -> delivered (all {onTrip.Count} deliveries done or cancelled)."
                : $"Trip {MoneyAlarmLog.LogId(tripId)}: changed since it was read; not marked delivered.");
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"TRIP_COMPLETE_FAILED tripId={MoneyAlarmLog.LogId(tripId)} deliveryId={MoneyAlarmLog.LogId(deliveryId)} reason=[{ex.GetType().Name}]");
        }
    }

    /// <summary>
    /// The status and order of every delivery on the trip (soft-deleted rows are left out by the repository),
    /// with <paramref name="deliveryId"/> at <paramref name="deliveryStatus"/>; null when the trip has more than
    /// <see cref="MaxDeliveryPages"/> pages of them. A trip is never finished on a partial list.
    /// </summary>
    private static async Task<List<(string Status, string OrderId)>?> ReadDeliveryStatusesAsync(
        IDeliveryRepository deliveries, string tripId, string deliveryId, string deliveryStatus, string deliveryOrderId)
    {
        var statuses = new Dictionary<string, (string Status, string OrderId)>(StringComparer.Ordinal);
        Dictionary<string, AttributeValue>? startKey = null;
        for (var page = 0; page < MaxDeliveryPages; page++)
        {
            var (items, next) = await deliveries.QueryDeliveriesAsync(tripId: tripId, limit: DeliveryPageSize, exclusiveStartKey: startKey);
            foreach (var item in items ?? new List<Dictionary<string, object>>())
            {
                var id = Item(item, "deliveryId");
                if (id.Length > 0)
                {
                    statuses[id] = (Item(item, "status"), Item(item, "orderId"));
                }
            }

            if (next == null)
            {
                var orderId = deliveryOrderId.Length > 0 || !statuses.TryGetValue(deliveryId, out var indexed)
                    ? deliveryOrderId
                    : indexed.OrderId;
                statuses[deliveryId] = (deliveryStatus, orderId);
                return statuses.Values.ToList();
            }

            startKey = next;
        }

        return null;
    }

    private static string Attr(Dictionary<string, AttributeValue> row, string key)
        => row.TryGetValue(key, out var value) ? value.S ?? "" : "";

    private static string Item(Dictionary<string, object> row, string key)
        => row.TryGetValue(key, out var value) ? value?.ToString() ?? "" : "";

    private static int Version(Dictionary<string, AttributeValue> row)
        => row.TryGetValue("version", out var value)
           && int.TryParse(value.N, System.Globalization.NumberStyles.Integer, System.Globalization.CultureInfo.InvariantCulture, out var version)
            ? version
            : 0;
}
