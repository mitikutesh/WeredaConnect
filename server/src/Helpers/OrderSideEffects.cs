using System.Globalization;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Helpers;

/// <summary>
/// FUP-125: the best-effort side effects that follow an order write which ends the order or takes it
/// off its trip, shared by the sync handler (the commitment commands and the cancels) and the order
/// cron's commitment deadlines, which each had a copy. With <see cref="TripBookingRelease"/> (the
/// trip's booking back) they are the whole set: the listing's stock back, and the order's escrow
/// armed for the refund sweep. Each is idempotent per order, never throws, and never fails the write
/// it follows: a failure is logged and the next run or an admin picks it up.
/// </summary>
public static class OrderSideEffects
{
    private const double KgPerQuintal = 100.0;

    /// <summary>
    /// SIM-13: give the listing back the stock the order took
    /// (<see cref="ICropRepository.TryRestoreStockAsync"/>, idempotent per order through the listing's
    /// set of restored order ids). No-op without a crop repository, a <c>listingId</c>, an
    /// <c>orderId</c> or a quantity. A failure is logged as a warning; the listing then keeps the
    /// reservation.
    /// </summary>
    /// <param name="order">The order row (reads <c>orderId</c>, <c>listingId</c>, <c>quantity</c> in kilograms).</param>
    public static async Task RestoreListingStockAsync(
        ICropRepository? crops, Dictionary<string, object> order, ILambdaContext context)
    {
        var listingId = Str(order, "listingId");
        var orderId = Str(order, "orderId");
        var quintals = Kilograms(order) / KgPerQuintal;
        if (crops == null || listingId.Length == 0 || orderId.Length == 0 || quintals <= 0)
        {
            return;
        }

        try
        {
            var restored = await crops.TryRestoreStockAsync(listingId, orderId, quintals);
            context.Logger.LogInformation(restored
                ? $"Listing {MoneyAlarmLog.LogId(listingId)}: +{Quintals(quintals)} quintals restored (order {MoneyAlarmLog.LogId(orderId)} ended)"
                : $"Listing {MoneyAlarmLog.LogId(listingId)}: nothing to restore for order {MoneyAlarmLog.LogId(orderId)} (already restored or listing gone)");
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"Listing stock restore for order {MoneyAlarmLog.LogId(orderId)} failed: [{ex.GetType().Name}] {MoneyAlarmLog.LogText(ex.Message)}; the listing keeps the reservation.");
        }
    }

    /// <summary>
    /// Arm the order's escrow for the refund (<see cref="EscrowService.ScheduleRefundForOrderAsync"/>:
    /// it expires the hold so the hourly sweep pays the buyer back). No-op without an escrow service.
    /// A failure leaves the buyer's money held, so it is logged with the alarmed
    /// <c>ORDER_ESCROW_REFUND_SCHEDULE_FAILED</c> token, the line the sync and order-cron metric
    /// filters count.
    /// </summary>
    /// <param name="reason">The <c>refundReason</c> to arm (<c>order_rejected</c>, <c>order_cancelled</c>, ...).</param>
    /// <param name="audit">The audit context of the escrow rows (the request's, or <see cref="AuditContext.ForSystem"/>).</param>
    public static async Task ScheduleRefundAsync(
        EscrowService? escrow, string orderId, string reason, AuditContext? audit, ILambdaContext context)
    {
        if (escrow == null)
        {
            return;
        }

        try
        {
            var scheduled = await escrow.ScheduleRefundForOrderAsync(orderId, reason, "system", audit);
            context.Logger.LogInformation(scheduled
                ? $"Order escrow refund scheduled: orderId={MoneyAlarmLog.LogId(orderId)} reason={reason}"
                : $"No refundable order escrow for orderId={MoneyAlarmLog.LogId(orderId)} ({reason}): "
                  + "either none exists or delivery already confirmed.");
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"ORDER_ESCROW_REFUND_SCHEDULE_FAILED orderId={MoneyAlarmLog.LogId(orderId)} reason=[{ex.GetType().Name}]");
        }
    }

    private static string Str(Dictionary<string, object> item, string key)
        => item.TryGetValue(key, out var value) ? value?.ToString() ?? "" : "";

    /// <summary>The order's <c>quantity</c> (kilograms), read culture-free; 0 when missing or unreadable.</summary>
    private static double Kilograms(Dictionary<string, object> order)
        => order.TryGetValue("quantity", out var value)
           && double.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture), NumberStyles.Any, CultureInfo.InvariantCulture, out var kg)
            ? kg
            : 0.0;

    private static string Quintals(double quintals) => quintals.ToString(CultureInfo.InvariantCulture);
}
