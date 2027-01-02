using WeredaConnect.Server.Data;

namespace WeredaConnect.Server.Helpers;

/// <summary>
/// Rules a buyer's rating of an order shares between the sync handler (the rating itself) and the order
/// cron (GCR-12, the rating reminder): when the order's money says it is in dispute, and the reminder's
/// marker on the order.
/// </summary>
public static class RatingRules
{
    /// <summary>
    /// GCR-12: server-only order field, the ISO time the order cron asked the buyer to rate the order
    /// (stamped once, 48 hours after the delivery was confirmed, while a ratee had no rating). It names no
    /// ratee: the farmer and the trucker read the order row, and it must not tell them whether the buyer
    /// rated the other.
    /// </summary>
    public const string ReminderAtField = "ratingReminderAt";

    /// <summary>WC-281: the environment variable holding the ratings one account may give per UTC day.</summary>
    public const string DailyCapVariable = "RATINGS_DAILY_CAP";

    /// <summary>The cap when <see cref="DailyCapVariable"/> is unset.</summary>
    public const int DefaultDailyCap = 10;

    /// <summary>
    /// Unset, empty, not a whole number or below zero: <see cref="DefaultDailyCap"/>. <c>0</c>: no
    /// rating is accepted.
    /// </summary>
    public static int ParseDailyCap(string? value)
        => int.TryParse(value, System.Globalization.NumberStyles.None,
            System.Globalization.CultureInfo.InvariantCulture, out var cap) ? cap : DefaultDailyCap;

    public static int DailyCapFromEnvironment() => ParseDailyCap(Environment.GetEnvironmentVariable(DailyCapVariable));

    /// <summary>
    /// The status of the order's escrow that decides a rating: the order's own (<c>escrow-order-{orderId}</c>,
    /// strongly consistent), else, when the order has none, the one the <c>DeliveryIndex</c> names for the
    /// order's active delivery (paid through <c>POST /escrow/initiate</c>, which is refused once an order
    /// escrow exists, so there is never one of each). An escrow <c>held</c> for review counts by the status
    /// it was held from: a hold on a recorded verdict is still a dispute. Null when there is no escrow. A read
    /// failure throws: the caller decides nothing for now.
    /// </summary>
    public static async Task<string?> EscrowStatusAsync(
        IEscrowRepository escrows, IReadOnlyDictionary<string, object> order, string orderId)
    {
        var escrow = await escrows.GetByIdAsync($"escrow-order-{orderId}", consistentRead: true);
        if (escrow == null
            && order.TryGetValue("activeDeliveryId", out var activeDelivery)
            && activeDelivery?.ToString() is { Length: > 0 } activeDeliveryId)
        {
            escrow = await escrows.GetByDeliveryIdAsync(activeDeliveryId);
        }

        var status = escrow != null && escrow.TryGetValue("status", out var es) ? es?.ToString() : null;
        if (status == EscrowHoldFields.Status)
        {
            status = escrow!.TryGetValue(EscrowHoldFields.HeldFromStatus, out var heldFrom) ? heldFrom?.ToString() : null;
        }

        return status;
    }

    /// <summary>An escrow status (as <see cref="EscrowStatusAsync"/> reads it) that refuses a rating: <c>disputed</c> or <c>dispute_resolved</c>.</summary>
    public static bool IsDisputed(string? escrowStatus) => escrowStatus is "disputed" or "dispute_resolved";
}
