using System.Globalization;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 2): the two expiries of a request, which take the
/// place of the 24 hour unpaid cancel and the stale-payment step when <c>PAYMENTS_ENABLED</c> is
/// <c>false</c>.
/// </summary>
public partial class OrderCronFunction
{
    /// <summary><c>PAYMENTS_ENABLED</c>. Defaults to the env flag (true when unset); tests set it.</summary>
    public bool PaymentsEnabled { get; init; } = LiteFlags.PaymentsEnabled;

    /// <summary>The clock of the Lite expiries; tests set it.</summary>
    internal Func<DateTime> LiteClock { get; init; } = () => DateTime.UtcNow;

    /// <summary>
    /// <c>auto_cancel_expired</c> in Lite: a request still <c>created</c> 7 days after it was made is
    /// cancelled with <c>request_expired</c>; one still <c>accepted</c> 14 days after the farmer
    /// accepted it is cancelled with <c>request_closed_unconfirmed</c>. Both are the system's
    /// (<c>cancelledBy: system</c>). Nothing is cancelled for not paying and no payment is failed.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleLiteExpiriesAsync(ILambdaContext context)
    {
        var now = LiteClock();
        var (expired, expiredFailures) = await ExpireLiteRequestsAsync(
            LiteRequests.Created, now - LiteRequests.PendingExpiry, "createdAt", LiteRequests.ExpiredReason, now, context);
        var (closed, closedFailures) = await ExpireLiteRequestsAsync(
            LiteRequests.Accepted, now - LiteRequests.AcceptedExpiry, "respondedAt", LiteRequests.ClosedUnconfirmedReason, now, context);
        var failed = expiredFailures + closedFailures;

        context.Logger.LogInformation(
            $"Request expiry complete: {expired} pending requests expired, {closed} accepted requests closed, {failed} failed.");

        return JsonResponse(new Dictionary<string, string>
        {
            { "action", "auto_cancel_expired" },
            { "cancelled", (expired + closed).ToString(CultureInfo.InvariantCulture) },
            { "expired", expired.ToString(CultureInfo.InvariantCulture) },
            { "closedUnconfirmed", closed.ToString(CultureInfo.InvariantCulture) },
            { "paymentFailed", "0" },
            { "failed", failed.ToString(CultureInfo.InvariantCulture) },
            { "completedAt", now.ToString("o") }
        });
    }

    /// <summary>
    /// The answer of the reputation jobs that write events (the daily pass and the replay of parked
    /// stream records) in Lite: nothing is read or written.
    /// </summary>
    private static APIGatewayProxyResponse LiteReputationQuiet(string action) => JsonResponse(new Dictionary<string, string>
    {
        { "action", action },
        { "skipped", "payments_disabled" }
    });

    /// <summary>
    /// Cancels the requests in <paramref name="status"/> whose clock (<paramref name="clockField"/>,
    /// else <c>createdAt</c>) is at or before <paramref name="threshold"/>. The write is
    /// version-checked, so a party's own answer in the same moment wins and the request is left alone.
    /// One request whose write throws is logged (<see cref="LiteExpiryFailedToken"/>, the order id
    /// only) and counted, and the run goes on: the next hourly run takes it again. A status whose
    /// query throws counts one failure and the other status still runs.
    /// </summary>
    private async Task<(int Cancelled, int Failed)> ExpireLiteRequestsAsync(
        string status, DateTime threshold, string clockField, string reason, DateTime now, ILambdaContext context)
    {
        List<Dictionary<string, object>> orders;
        try
        {
            // createdAt is never later than the clock field, so it is a safe pre-filter.
            orders = await _orderRepo.QueryByStatusForCronAsync(status, threshold.ToString("o"));
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"{LiteExpiryFailedToken} status={status} step=query reason=[{ex.GetType().Name}]");
            return (0, 1);
        }

        var count = 0;
        var failed = 0;
        foreach (var order in orders)
        {
            try
            {
                if (await ExpireLiteRequestAsync(order, status, threshold, clockField, reason, now, context))
                {
                    count++;
                }
            }
            catch (Exception ex)
            {
                failed++;
                context.Logger.LogError(
                    $"{LiteExpiryFailedToken} orderId={MoneyAlarmLog.LogId(GetString(order, "orderId"))} status={status} step=cancel reason=[{ex.GetType().Name}]");
            }
        }

        return (count, failed);
    }

    /// <summary>The log token of a request the expiry could not cancel (or a status it could not read).</summary>
    internal const string LiteExpiryFailedToken = "LITE_REQUEST_EXPIRY_FAILED";

    /// <summary>Cancels one request when its clock has run out. True when it was cancelled.</summary>
    private async Task<bool> ExpireLiteRequestAsync(
        Dictionary<string, object> order, string status, DateTime threshold, string clockField, string reason,
        DateTime now, ILambdaContext context)
    {
        // An order from the full app that may hold money is never closed by a request's clock.
        if (LiteRequests.IsLegacyMoneyOrder(order))
        {
            return false;
        }

        var clock = GetString(order, clockField) is { Length: > 0 } stamped ? stamped : GetString(order, "createdAt");
        if (!DateTime.TryParse(clock, CultureInfo.InvariantCulture,
                DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out var startedAt)
            || startedAt > threshold)
        {
            return false;
        }

        var orderId = GetString(order, "orderId");
        var result = await _orderRepo.UpdateAsync(orderId, new Dictionary<string, object>
        {
            { "status", LiteRequests.Cancelled },
            { "cancelledAt", now.ToString("o") },
            { "cancelReason", reason },
            { OrderCommitment.CancelledByField, OrderCommitment.Party.System }
        }, GetInt(order, "version"));

        if (result.IsSuccess)
        {
            await TransactionAuditWriter.EmitAsync(
                _transactionAuditRepo, context, orderId, "order", orderId,
                "order_cancelled", status, LiteRequests.Cancelled,
                AuditContext.ForSystem(),
                metadata: reason);
            return true;
        }

        context.Logger.LogWarning(
            $"Request expiry skipped for order {orderId}: {result.Error?.Code}");
        return false;
    }
}
