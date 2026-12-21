using System.Globalization;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;

namespace WeredaConnect.Server.Services;

/// <summary>
/// FRD-09 (fraud-detection-architecture.md section 15.1): the bounded history reads behind the
/// transaction pattern rules of <see cref="TransactionPatternRules"/>. Each check reads one user's
/// newest rows on an existing GSI (orders by buyer, farmer or trucker; escrows by buyer), at most
/// <c>FRAUD_PATTERN_MAX_PAGES</c> pages of <see cref="TransactionPatternSettings.PageSize"/> rows, and stops at
/// the first row older than <c>FRAUD_PATTERN_WINDOW_DAYS</c>. No Scan. A check returns the hits; the caller
/// writes them as signals on the subject, best effort, after the business write it observes succeeded.
/// A check may throw on a failed read: the caller logs it and writes nothing.
/// </summary>
internal sealed class TransactionPatternService
{
    /// <summary>The party a cancel-after-fund check is about.</summary>
    internal const string Farmer = OrderCommitment.Party.Farmer;

    /// <summary>The party a cancel-after-fund check is about.</summary>
    internal const string Trucker = OrderCommitment.Party.Trucker;

    /// <summary>Escrow statuses that mean the money was held at some point (the dispute rate's base).</summary>
    private static readonly HashSet<string> HeldEscrowStatuses = new(StringComparer.Ordinal)
    {
        "escrowed", "released", "completed", "disputed", "dispute_resolved", "held", "refunded"
    };

    private readonly IOrderRepository? _orders;
    private readonly IEscrowRepository? _escrows;
    private readonly TransactionPatternSettings? _settings;

    /// <param name="orders">Reads order history; without it the payment and cancel rules skip.</param>
    /// <param name="escrows">Reads escrow history; without it the dispute rate skips.</param>
    /// <param name="settings">Fixed settings for tests; null reads the environment on every check.</param>
    public TransactionPatternService(
        IOrderRepository? orders, IEscrowRepository? escrows, TransactionPatternSettings? settings = null)
    {
        _orders = orders;
        _escrows = escrows;
        _settings = settings;
    }

    internal TransactionPatternSettings Settings => _settings ?? TransactionPatternSettings.FromEnvironment();

    /// <summary>
    /// The three buyer payment rules on a submitted payment of <paramref name="orderId"/>: amount above 3
    /// sigma, new account with a large amount, repeated amounts just under the Fayda threshold. One read of
    /// the buyer's orders (the current order left out of the history); the account age and the Fayda flag
    /// come from the caller, which read the buyer's row for the KYC gate. One payment is not counted twice
    /// for the same reason: when it is structuring, the new-account signal is not written for it.
    /// </summary>
    public async Task<IReadOnlyList<PatternHit>> CheckPaymentAsync(
        string buyerId, string orderId, decimal amountEtb, string? accountCreatedAt, bool buyerFaydaVerified,
        DateTime nowUtc)
    {
        var settings = Settings;
        var hits = new List<PatternHit>();
        if (string.IsNullOrWhiteSpace(buyerId) || amountEtb <= 0)
        {
            return hits;
        }

        var history = new List<PaymentSample>();
        if (_orders != null)
        {
            foreach (var order in await ReadRecentOrdersAsync(OrderCommitment.Party.Buyer, buyerId, nowUtc, settings))
            {
                if (Str(order, "orderId") == orderId || ReadDecimal(order, "orderTotal") is not { } amount || amount <= 0m)
                {
                    continue;
                }

                var verifiedAt = TransactionPatternRules.ParseUtc(Str(order, "paymentVerifiedAt"));
                var submittedAt = TransactionPatternRules.ParseUtc(Str(order, "paymentSubmittedAt"));
                if ((submittedAt ?? verifiedAt) is { } paidAt)
                {
                    history.Add(new PaymentSample(amount, paidAt, verifiedAt != null));
                }
            }
        }

        var structuring = TransactionPatternRules.KycThresholdStructuring(
            amountEtb, history, buyerFaydaVerified, nowUtc, settings);
        Add(hits, TransactionPatternRules.AmountAnomaly(amountEtb, history, settings));
        if (structuring == null)
        {
            Add(hits, TransactionPatternRules.NewAccountLargeAmount(
                amountEtb, TransactionPatternRules.ParseUtc(accountCreatedAt), nowUtc, settings));
        }

        Add(hits, structuring);
        return hits;
    }

    /// <summary>
    /// The cancel-after-fund rate of a farmer or a trucker who just ended the funded orders
    /// <paramref name="cancelledOrderIds"/> (counted as funded and cancelled whatever the lagging index says).
    /// Base: the party's orders in the window with <c>paymentVerifiedAt</c>. Counted: a farmer's own cancel
    /// (<c>cancelled</c>, <c>cancelledBy</c> and <c>faultParty</c> farmer; a decline before accepting is an
    /// answer, not a cancel), a trucker's drop-out or trip cancel (<c>truckerResponse: cancelled</c>).
    /// </summary>
    public async Task<IReadOnlyList<PatternHit>> CheckCancelAfterFundAsync(
        string userId, string party, IReadOnlyCollection<string> cancelledOrderIds, DateTime nowUtc)
    {
        var settings = Settings;
        if (_orders == null || string.IsNullOrWhiteSpace(userId) || cancelledOrderIds.Count == 0
            || party is not (Farmer or Trucker))
        {
            return Array.Empty<PatternHit>();
        }

        var funded = cancelledOrderIds.Count;
        var cancelled = cancelledOrderIds.Count;
        foreach (var order in await ReadRecentOrdersAsync(party, userId, nowUtc, settings))
        {
            if (cancelledOrderIds.Contains(Str(order, "orderId") ?? "") || string.IsNullOrEmpty(Str(order, "paymentVerifiedAt")))
            {
                continue;
            }

            funded++;
            if (IsCancelAfterFundBy(order, party))
            {
                cancelled++;
            }
        }

        return One(TransactionPatternRules.CancelAfterFundRate(party, funded, cancelled, settings));
    }

    /// <summary>
    /// The dispute rate of a buyer who just disputed <paramref name="escrowId"/> (counted as held and
    /// disputed). Base: the buyer's escrows in the window that held money; counted: those with
    /// <c>disputedBy</c> the buyer (a farmer's dispute is not the buyer's).
    /// </summary>
    public async Task<IReadOnlyList<PatternHit>> CheckDisputeRateAsync(string buyerId, string escrowId, DateTime nowUtc)
    {
        var settings = Settings;
        if (_escrows == null || string.IsNullOrWhiteSpace(buyerId))
        {
            return Array.Empty<PatternHit>();
        }

        var since = nowUtc.AddDays(-settings.WindowDays);
        var held = 1;
        var disputed = 1;
        Dictionary<string, AttributeValue>? start = null;
        for (var page = 0; page < settings.MaxPages; page++)
        {
            var (items, next) = await _escrows.QueryByBuyerAsync(buyerId, null, TransactionPatternSettings.PageSize, start);
            foreach (var escrow in items)
            {
                if (IsBefore(escrow, since))
                {
                    return One(TransactionPatternRules.DisputeRate(held, disputed, settings));
                }

                if (Str(escrow, "escrowId") == escrowId || !HeldEscrowStatuses.Contains(Str(escrow, "status") ?? ""))
                {
                    continue;
                }

                held++;
                if (Str(escrow, "disputedBy") == buyerId)
                {
                    disputed++;
                }
            }

            if (next == null)
            {
                break;
            }

            start = next;
        }

        return One(TransactionPatternRules.DisputeRate(held, disputed, settings));
    }

    /// <summary>
    /// ESC-33: the buyer decline pattern, checked when the decline or expiry of <paramref name="orderId"/> by
    /// <paramref name="decliningUserId"/> (a farmer or a trucker) was recorded as a reputation event.
    /// Counted: the buyer's orders created in the last <paramref name="windowDays"/> days that were paid
    /// (<c>paymentVerifiedAt</c>) and whose <c>farmerResponse</c> or <c>truckerResponse</c> is
    /// <c>declined</c> or <c>expired</c>, and how many different farmers and truckers gave those answers.
    /// The order just recorded counts for its answer whatever the lagging index shows of it, but like every
    /// other order only when the read shows it paid (it was paid well before it could be declined, so the
    /// index has that by now; an order the read does not return is not counted). A trucker's answer whose
    /// row names no trucker adds an order, not a party. One read of the buyer's orders on
    /// <c>BuyerIdCreatedAtIndex</c>, newest first, at most the page cap.
    /// </summary>
    public async Task<IReadOnlyList<PatternHit>> CheckBuyerDeclinePatternAsync(
        string buyerId, string orderId, string decliningUserId, DateTime nowUtc, int minOrders, int windowDays)
    {
        if (_orders == null || string.IsNullOrWhiteSpace(buyerId) || string.IsNullOrWhiteSpace(orderId))
        {
            return Array.Empty<PatternHit>();
        }

        var declined = 0;
        var parties = new HashSet<string>(StringComparer.Ordinal);
        var settings = Settings with { WindowDays = windowDays };
        foreach (var order in await ReadRecentOrdersAsync(OrderCommitment.Party.Buyer, buyerId, nowUtc, settings))
        {
            if (string.IsNullOrEmpty(Str(order, "paymentVerifiedAt")))
            {
                continue;
            }

            if (Str(order, "orderId") == orderId)
            {
                declined++;
                AddParty(parties, decliningUserId);
                continue;
            }

            var byFarmer = IsDeclinedOrExpired(Str(order, OrderCommitment.FarmerResponseField));
            var byTrucker = IsDeclinedOrExpired(Str(order, OrderCommitment.TruckerResponseField));
            if (!byFarmer && !byTrucker)
            {
                continue;
            }

            declined++;
            if (byFarmer)
            {
                AddParty(parties, Str(order, "farmerId"));
            }

            if (byTrucker)
            {
                AddParty(parties, Str(order, "truckerId"));
            }
        }

        return One(TransactionPatternRules.BuyerDeclinePattern(declined, parties.Count, minOrders, windowDays));
    }

    /// <summary>
    /// FUP-48: the buyer's orders created in the last <paramref name="windowDays"/> days that the buyer cancelled
    /// after a transport failure, or against the cancel fee, while contact was open (status <c>cancelled</c>,
    /// <c>cancelledBy</c> the buyer, <c>cancelReason</c> <see cref="PickupDeadline.CancelReason"/> or
    /// <see cref="BuyerCancelFee.CancelReason"/>, the farmer had accepted, and no admin refund
    /// or dispute override closed the contact), with <paramref name="orderId"/> (the cancel just written) always
    /// in, whatever the lagging index shows of it. Counted from the orders, not from the
    /// <c>CONTACT_THEN_TRANSPORT_CANCEL</c> rows, which the signal writer folds into one per hour. One read of the
    /// buyer's orders on <c>BuyerIdCreatedAtIndex</c>, newest first, at most the page cap.
    /// </summary>
    public Task<IReadOnlyCollection<string>> BuyerTransportCancelsAfterContactAsync(
        string buyerId, string orderId, DateTime nowUtc, int windowDays)
        => TransportCancelsAfterContactAsync(OrderCommitment.Party.Buyer, buyerId, orderId, nowUtc, windowDays);

    /// <summary>
    /// FUP-607: the same orders seen from the farmer: the farmer's orders created in the last
    /// <paramref name="windowDays"/> days that their buyers (one or several) cancelled after a transport failure
    /// while contact was open, with <paramref name="orderId"/> always in. One read of the farmer's orders on
    /// <c>FarmerIdCreatedAtIndex</c>, newest first, at most the page cap.
    /// </summary>
    public Task<IReadOnlyCollection<string>> FarmerTransportCancelsAfterContactAsync(
        string farmerId, string orderId, DateTime nowUtc, int windowDays)
        => TransportCancelsAfterContactAsync(Farmer, farmerId, orderId, nowUtc, windowDays);

    private async Task<IReadOnlyCollection<string>> TransportCancelsAfterContactAsync(
        string party, string userId, string orderId, DateTime nowUtc, int windowDays)
    {
        var orders = new SortedSet<string>(StringComparer.Ordinal);
        if (string.IsNullOrWhiteSpace(orderId))
        {
            return orders;
        }

        orders.Add(orderId);
        if (_orders == null || string.IsNullOrWhiteSpace(userId))
        {
            return orders;
        }

        var settings = Settings with { WindowDays = windowDays };
        foreach (var order in await ReadRecentOrdersAsync(party, userId, nowUtc, settings))
        {
            if (Str(order, "status") == "cancelled"
                && Str(order, OrderCommitment.CancelledByField) == OrderCommitment.Party.Buyer
                && Str(order, "cancelReason") is PickupDeadline.CancelReason or BuyerCancelFee.CancelReason
                && OrderCommitment.FarmerResponseOf(order) == OrderCommitment.Response.Accepted
                && string.IsNullOrEmpty(Str(order, OrderMoneyFields.RefundOverrideAt))
                && string.IsNullOrEmpty(Str(order, OrderMoneyFields.DisputeOverrideAt))
                && Str(order, "orderId") is { Length: > 0 } id)
            {
                orders.Add(id);
            }
        }

        return orders;
    }

    private static void AddParty(HashSet<string> parties, string? userId)
    {
        if (!string.IsNullOrEmpty(userId))
        {
            parties.Add(userId);
        }
    }

    private static bool IsDeclinedOrExpired(string? response) =>
        response is OrderCommitment.Response.Declined or OrderCommitment.Response.Expired;

    /// <summary>The impossible delivery time rule (no read): the facts come from the delivery's written row.</summary>
    public IReadOnlyList<PatternHit> CheckDeliveryTime(DeliveryTimeFacts facts) =>
        One(TransactionPatternRules.ImpossibleDeliveryTime(facts, Settings));

    internal static bool IsCancelAfterFundBy(Dictionary<string, object> order, string party) => party switch
    {
        Farmer => Str(order, "status") == "cancelled"
                  && Str(order, OrderCommitment.CancelledByField) == OrderCommitment.Party.Farmer
                  && Str(order, OrderCommitment.FaultPartyField) == OrderCommitment.Party.Farmer,
        Trucker => Str(order, OrderCommitment.TruckerResponseField) == OrderCommitment.Response.Cancelled,
        _ => false
    };

    /// <summary>
    /// The party's newest orders back to the window's start, newest first on the party's GSI
    /// (<c>BuyerIdCreatedAtIndex</c>, <c>FarmerIdCreatedAtIndex</c> or <c>TruckerIdCreatedAtIndex</c>), at most
    /// the page cap. Rows are read whole (the indexes project all attributes).
    /// </summary>
    private async Task<List<Dictionary<string, object>>> ReadRecentOrdersAsync(
        string party, string userId, DateTime nowUtc, TransactionPatternSettings settings)
    {
        var since = nowUtc.AddDays(-settings.WindowDays);
        var rows = new List<Dictionary<string, object>>();

        // QueryOrdersAsync falls back to a table Scan when every id it gets is empty: never send it one.
        if (string.IsNullOrWhiteSpace(userId))
        {
            return rows;
        }

        Dictionary<string, AttributeValue>? start = null;
        for (var page = 0; page < settings.MaxPages; page++)
        {
            var (items, next) = party switch
            {
                Farmer => await _orders!.QueryOrdersAsync(farmerId: userId, limit: TransactionPatternSettings.PageSize, exclusiveStartKey: start),
                Trucker => await _orders!.QueryOrdersAsync(truckerId: userId, limit: TransactionPatternSettings.PageSize, exclusiveStartKey: start),
                _ => await _orders!.QueryOrdersAsync(buyerId: userId, limit: TransactionPatternSettings.PageSize, exclusiveStartKey: start)
            };

            foreach (var item in items)
            {
                if (IsBefore(item, since))
                {
                    return rows;
                }

                rows.Add(item);
            }

            if (next == null)
            {
                break;
            }

            start = next;
        }

        return rows;
    }

    /// <summary>The row was created before <paramref name="since"/>; a row without a readable time is kept.</summary>
    private static bool IsBefore(Dictionary<string, object> row, DateTime since) =>
        TransactionPatternRules.ParseUtc(Str(row, "createdAt")) is { } createdAt && createdAt < since;

    private static void Add(List<PatternHit> hits, PatternHit? hit)
    {
        if (hit is { } found)
        {
            hits.Add(found);
        }
    }

    private static IReadOnlyList<PatternHit> One(PatternHit? hit) =>
        hit is { } found ? new[] { found } : Array.Empty<PatternHit>();

    private static string? Str(Dictionary<string, object> row, string name) =>
        row.TryGetValue(name, out var value) ? value?.ToString() : null;

    private static decimal? ReadDecimal(Dictionary<string, object> row, string name) =>
        row.TryGetValue(name, out var value) && value != null
        && decimal.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture), NumberStyles.Number | NumberStyles.AllowExponent,
            CultureInfo.InvariantCulture, out var number)
            ? number
            : null;
}
