using WeredaConnect.Server.Helpers;
using static WeredaConnect.Server.Services.OrderCommitment;

namespace WeredaConnect.Server.Services;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 6): who is told what about a request when
/// <c>PAYMENTS_ENABLED</c> is <c>false</c>. A request speaks on the order row's <c>INSERT</c> (it
/// arrived) and on a status move; nothing else on the row speaks, and the deliveries and escrows
/// tables never do, so no payment, payout, refund or dispute type is ever written. The types are the
/// full app's request types (clients already route them); their words are
/// <see cref="PushText.RenderLite"/>'s.
/// </summary>
public static partial class NotificationRules
{
    /// <summary>
    /// The events one stream record produces in Lite.
    /// <list type="bullet">
    /// <item>INSERT of a <c>created</c> request: the farmer, <c>order_request</c>.</item>
    /// <item><c>accepted</c>: the buyer, <c>order_confirmed</c>. <c>rejected</c>: the buyer, <c>order_rejected</c>.</item>
    /// <item><c>settled</c>: whoever did not mark it complete (<c>settledBy</c>), <c>order_settled</c>; the buyer when the row does not say.</item>
    /// <item><c>cancelled</c>: whoever did not cancel, <c>order_cancelled</c>; a pending request the cron
    /// expired tells both, <c>request_expired</c>.</item>
    /// </list>
    /// The party whose own action made the change is never told, as in the full app.
    /// </summary>
    public static IReadOnlyList<NotificationEvent> DeriveLite(
        string table, string eventName, StreamImage oldImage, StreamImage newImage, DateTime recordTimeUtc)
    {
        if (table == ReputationTable)
        {
            return Derive(table, eventName, oldImage, newImage, recordTimeUtc);
        }

        if (table != OrdersTable || !newImage.Exists)
        {
            return NoEvents;
        }

        var orderId = newImage.String("orderId");
        if (orderId.Length == 0)
        {
            return NoEvents;
        }

        var buyer = newImage.String("buyerId");
        var farmer = newImage.String("farmerId");
        var to = newImage.String("status");
        var events = new EventSet(OrderEntity, orderId, orderId, LiteOrderParams(newImage));

        if (eventName == InsertEvent)
        {
            if (to == LiteRequests.Created)
            {
                events.Add(farmer, NotificationTypes.OrderRequest);
            }

            return events.Events;
        }

        if (eventName != ModifyEvent || !oldImage.Exists)
        {
            return NoEvents;
        }

        var from = oldImage.String("status");
        if (from == to)
        {
            return NoEvents;
        }

        switch (to)
        {
            case LiteRequests.Accepted:
                events.Add(buyer, NotificationTypes.OrderConfirmed);
                break;

            case LiteRequests.Rejected:
                events.Add(buyer, NotificationTypes.OrderRejected);
                break;

            case LiteRequests.Settled:
                events.Add(newImage.String(LiteRequests.SettledByField) == Party.Buyer ? farmer : buyer,
                    NotificationTypes.OrderSettled);
                break;

            case LiteRequests.Cancelled:
                {
                    var reason = newImage.String("cancelReason");
                    var by = newImage.String(CancelledByField) is { Length: > 0 } stored ? stored : Party.Buyer;
                    var code = ServerCancelReasons.Contains(reason) || LiteRequests.ReservedCancelReasons.Contains(reason)
                        ? reason
                        : null;
                    var cancel = Params((NotificationParams.Reason, code), (NotificationParams.CancelledBy, by));
                    var type = reason == LiteRequests.ExpiredReason
                        ? NotificationTypes.RequestExpired
                        : NotificationTypes.OrderCancelled;
                    if (by != Party.Buyer)
                    {
                        events.Add(buyer, type, cancel);
                    }

                    if (by != Party.Farmer)
                    {
                        events.Add(farmer, type, cancel);
                    }

                    break;
                }
        }

        return events.Events;
    }

    /// <summary>Names, crop and quantity: a request's notification never carries an amount.</summary>
    private static Dictionary<string, string> LiteOrderParams(StreamImage row)
    {
        var p = Names(row);
        Put(p, NotificationParams.CropType, row.String("cropType"));
        Put(p, NotificationParams.QuantityKg, Quantity(row.Number("quantity")));
        return p;
    }
}
