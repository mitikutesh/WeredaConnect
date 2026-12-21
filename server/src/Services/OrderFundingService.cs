using System.Globalization;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;

namespace WeredaConnect.Server.Services;

/// <summary>
/// ESC-01: the single funding path for orders, shared by the mock auto-fund in
/// <c>SyncFunction</c> and the live Telebirr webhook (order-lifecycle.md, escrow-protocol.md
/// §Order-Funded Escrow).
///
/// Funding has two parts:
/// 1. The status change. Live payments use <see cref="TryFundFromPaymentAsync"/>, a write that
///    only succeeds while the order is still <c>payment_submitted</c> and that records the
///    Telebirr references in server-only fields. The mock path keeps its version-checked write.
/// 2. The side effects every funded order needs (<see cref="EnsureFundedSideEffectsAsync"/>):
///    the listing gives up the ordered stock and the order escrow is created. Both are
///    idempotent per order, so a payment redelivery can repeat them to repair a partial attempt.
///    ESC-18: when the listing no longer holds the ordered stock, the funding lost the race and
///    the order is cancelled with a full refund instead.
/// </summary>
public sealed class OrderFundingService
{
    /// <summary>Server-only order field: the merch_order_id of the Telebirr checkout that paid.</summary>
    public const string MerchOrderIdField = "telebirrMerchOrderId";

    /// <summary>Server-only order field: Telebirr's payment_order_id for the payment.</summary>
    public const string PaymentOrderIdField = "telebirrPaymentOrderId";

    /// <summary>Server-only order field: Telebirr's trans_id for the payment.</summary>
    public const string TransIdField = "telebirrTransId";

    private const double KgPerQuintal = 100.0;

    private readonly IOrderRepository _orderRepo;
    private readonly ICropRepository _cropRepo;
    private readonly EscrowService? _escrowService;
    private readonly ITripRepository? _tripRepo;
    private readonly bool _commitmentsEnabled;
    private readonly ITransactionAuditRepository? _txAuditRepo;

    /// <param name="commitmentsEnabled">ESC-15 on or off; null reads <see cref="_commitmentsEnabled"/> (the env flag).</param>
    /// <param name="txAuditRepo">ESC-18: where the out-of-stock end of an order is audited; null writes no row.</param>
    public OrderFundingService(
        IOrderRepository orderRepo, ICropRepository cropRepo, EscrowService? escrowService,
        ITripRepository? tripRepo = null, bool? commitmentsEnabled = null,
        ITransactionAuditRepository? txAuditRepo = null)
    {
        _orderRepo = orderRepo ?? throw new ArgumentNullException(nameof(orderRepo));
        _cropRepo = cropRepo ?? throw new ArgumentNullException(nameof(cropRepo));
        _escrowService = escrowService;
        _tripRepo = tripRepo;
        _commitmentsEnabled = commitmentsEnabled ?? OrderCommitment.IsEnabled;
        _txAuditRepo = txAuditRepo;
    }

    /// <summary>
    /// Fund a <c>payment_submitted</c> order from a verified live payment. Returns the funded
    /// order, or null when the order is missing or no longer <c>payment_submitted</c> (the
    /// caller re-reads it and classifies the payment). ESC-15: the write also carries the
    /// commitment stamps (<see cref="FundingStampsAsync"/>), so the farmer's request and its
    /// deadline exist the moment the money is held.
    /// </summary>
    public async Task<Dictionary<string, object>?> TryFundFromPaymentAsync(
        string orderId, string merchOrderId, string paymentOrderId, string? transId)
    {
        var nowUtc = DateTime.UtcNow;
        var fields = new Dictionary<string, object>
        {
            { "paymentVerifiedAt", nowUtc.ToString("o") },
            { MerchOrderIdField, merchOrderId },
            { PaymentOrderIdField, paymentOrderId }
        };
        if (!string.IsNullOrEmpty(transId))
        {
            fields[TransIdField] = transId;
        }

        if (_commitmentsEnabled)
        {
            var order = await _orderRepo.GetByIdAsync(orderId, consistentRead: true);
            if (order != null)
            {
                foreach (var (key, value) in await FundingStampsAsync(order, nowUtc))
                {
                    fields[key] = value;
                }
            }
        }

        return await _orderRepo.TryMarkFundedAsync(orderId, fields);
    }

    /// <summary>
    /// ESC-15: the commitment fields a funding write carries (<see cref="OrderCommitment.FundingStamps"/>):
    /// who is asked first and until when. The trip's departure bounds the farmer's window; a trip
    /// that cannot be read (or no trip repository) leaves the plain 24-hour window. Empty when the
    /// feature is off, so the old funding write is unchanged.
    /// </summary>
    public async Task<Dictionary<string, object>> FundingStampsAsync(
        IReadOnlyDictionary<string, object> order, DateTime nowUtc)
    {
        if (!_commitmentsEnabled)
        {
            return new Dictionary<string, object>();
        }

        DateTime? departure = null;
        var tripId = GetString(order, "tripId");
        if (tripId.Length > 0 && _tripRepo != null)
        {
            try
            {
                var trip = await _tripRepo.GetByIdAsync(tripId);
                if (trip != null && OrderCommitment.TryParseUtc(GetString(trip, "departureDate"), out var departureUtc))
                {
                    departure = departureUtc;
                }
            }
            catch (Exception)
            {
                // The deadline falls back to the plain window; the trip is read again at the
                // farmer's accept and at the capacity reservation.
            }
        }

        var stamps = OrderCommitment.FundingStamps(order, nowUtc, departure);
        if (BuyerCancelFee.AppliesTo(order))
        {
            // Order-lifecycle 2.36.0. A trip that could not be read leaves no limit, so the buyer of a truck order cannot
            // cancel once it is accepted (fail closed: the crops may be on the truck).
            if (departure is { } leaves)
            {
                stamps[BuyerCancelFee.CancelUntilField] = OrderCommitment.Iso(leaves - BuyerCancelFee.TruckMargin);
            }

            if (await CountBuyerCancelsAsync(GetString(order, "buyerId"), nowUtc) is { } count)
            {
                stamps[BuyerCancelFee.RecentCancelsField] = count;
            }
        }

        return stamps;
    }

    /// <summary>At most this many pages of a buyer's newest orders are read for the count.</summary>
    private const int BuyerOrderPages = 10;

    /// <summary>The most <see cref="IOrderRepository.QueryOrdersAsync"/> takes; it reads only 20 when asked for more.</summary>
    private const int BuyerOrderPageSize = 50;

    /// <summary>
    /// The paid orders created in the last <see cref="BuyerCancelFee.CountWindowDays"/> days that the buyer cancelled, for
    /// the farmer and the trucker who are asked next. Null when they cannot be read: the order is funded without the count.
    /// </summary>
    private async Task<int?> CountBuyerCancelsAsync(string buyerId, DateTime nowUtc)
    {
        // QueryOrdersAsync scans the table when every id it gets is empty: never send it one.
        if (buyerId.Length == 0)
        {
            return null;
        }

        var since = nowUtc.AddDays(-BuyerCancelFee.CountWindowDays);
        var count = 0;
        try
        {
            Dictionary<string, AttributeValue>? start = null;
            for (var page = 0; page < BuyerOrderPages; page++)
            {
                var (items, next) = await _orderRepo.QueryOrdersAsync(
                    buyerId: buyerId, limit: BuyerOrderPageSize, exclusiveStartKey: start);
                foreach (var item in items)
                {
                    if (OrderCommitment.TryParseUtc(GetString(item, "createdAt"), out var createdAt) && createdAt < since)
                    {
                        return count;
                    }

                    count += BuyerCancelFee.IsBuyerCancel(item) ? 1 : 0;
                }

                if (next == null)
                {
                    break;
                }

                start = next;
            }

            return count;
        }
        catch (Exception ex)
        {
            Console.WriteLine($"ORDER_BUYER_CANCEL_COUNT_UNREAD buyerId={MoneyAlarmLog.LogId(buyerId)} error={ex.GetType().Name}");
            return null;
        }
    }

    /// <summary>
    /// Apply what every funded order needs: take the ordered stock off the listing, create the
    /// order escrow and (ESC-15) reserve the trip capacity. Every step is idempotent per order.
    /// Failures are logged with an alarmable token and reported in the result; they never undo
    /// the funding. ESC-18: a funding that finds too little stock on the listing lost the race
    /// (<see cref="StockDecrementResult.InsufficientStock"/>): the escrow is still created, so the
    /// money has its record, then the order ends with a full refund (<see cref="EndOutOfStockAsync"/>)
    /// and no trip capacity is reserved for it.
    /// </summary>
    public async Task<FundingSideEffectsResult> EnsureFundedSideEffectsAsync(
        Dictionary<string, object> fundedOrder, string actor, AuditContext? auditContext, ILambdaContext context)
    {
        var stock = await DecrementStockAsync(fundedOrder, context);
        var escrowCreated = await EnsureEscrowAsync(fundedOrder, actor, auditContext, context);
        if (stock == StockDecrementResult.InsufficientStock)
        {
            var ended = await EndOutOfStockAsync(fundedOrder, escrowCreated, actor, auditContext, context);
            return new FundingSideEffectsResult(stock, escrowCreated, Trip: null, OutOfStockOrder: ended);
        }

        var trip = await ReserveTripCapacityAsync(fundedOrder, context);
        return new FundingSideEffectsResult(stock, escrowCreated, trip);
    }

    /// <summary>ESC-18: the status a funded order ends in when its funding lost the listing's stock.</summary>
    public const string OutOfStockStatus = "cancelled";

    /// <summary>
    /// ESC-18: the <c>cancelReason</c> (and escrow <c>refundReason</c>) of that end, one of the
    /// server-only codes (<see cref="OrderCommitment.ServerCancelReasons"/>).
    /// </summary>
    public const string OutOfStockReason = "listing_out_of_stock";

    /// <summary>
    /// The statuses an order whose funding lost the stock can be ended from: the money is held and
    /// no goods have changed hands. A farmer who already accepted is checked separately.
    /// </summary>
    private static readonly string[] OutOfStockEndableStatuses = { "funded", OrderCommitment.AwaitingTransportStatus };

    /// <summary>
    /// ESC-18 (spec A2): end an order whose funding lost the listing's stock. The order moves to
    /// <see cref="OutOfStockStatus"/> with <c>cancelReason: listing_out_of_stock</c>,
    /// <c>cancelledBy: system</c> and <c>faultParty: none</c> (a race the system lost is nobody's
    /// fault, so the farmer gets no penalty), in one write conditioned on its status. Like every
    /// cancel of a funded order, the escrow refund is scheduled (the hourly refund sweep pays the
    /// whole amount back, commission included, once per escrow) and a trip booking an earlier
    /// attempt may have made is released. No stock is restored: none was taken. FUP-210: the end
    /// and the refund arm are one transaction (<see cref="EndWithRefundAsync"/>); the separate
    /// schedule (<see cref="EscrowService.ScheduleRefundForOrderAsync"/>) is left for an end that
    /// armed nothing. Returns the ended order, or null when it could not be ended: an order that
    /// has moved on or whose farmer accepted (checked on the row read and again in the write's
    /// condition, so an accept that lands in between is never cancelled), money a dispute or a
    /// settlement owns (<c>status=escrow_busy</c>), or a failed write, is logged with the alarmable
    /// <c>ORDER_STOCK_DECREMENT_FAILED</c> token, since it now needs stock the listing no longer has.
    /// </summary>
    private async Task<Dictionary<string, object>?> EndOutOfStockAsync(
        Dictionary<string, object> fundedOrder, bool escrowExists, string actor, AuditContext? auditContext,
        ILambdaContext context)
    {
        var orderId = GetString(fundedOrder, "orderId");
        var listingId = GetString(fundedOrder, "listingId");
        if (GetString(fundedOrder, OrderCommitment.FarmerResponseField) == OrderCommitment.Response.Accepted)
        {
            // Only a repair can get here (an earlier attempt's decrement failed and the farmer has
            // answered since). The farmer committed to the goods, so a person decides, not the server.
            context.Logger.LogError(
                $"ORDER_STOCK_DECREMENT_FAILED orderId={MoneyAlarmLog.LogId(orderId)} listingId={MoneyAlarmLog.LogId(listingId)} "
                + "reason=insufficient_stock status=farmer_accepted");
            return null;
        }

        var fields = new Dictionary<string, object>
        {
            { "cancelledAt", DateTime.UtcNow.ToString("o") },
            { "cancelReason", OutOfStockReason },
            { OrderCommitment.CancelledByField, OrderCommitment.Party.System },
            { OrderCommitment.FaultPartyField, OrderCommitment.Party.None }
        };

        // FUP-210: an escrow whose create failed is created once more before the end (it was after
        // it), so the end can arm its refund in the same transaction. The order is cancelled next, so
        // no redelivery or delivery link would create it later.
        if (!escrowExists && _escrowService != null)
        {
            escrowExists = await EnsureEscrowAsync(fundedOrder, actor, auditContext, context);
        }

        Dictionary<string, object>? ended;
        string? endedFrom;
        bool refundArmed;
        try
        {
            var end = await EndWithRefundAsync(orderId, fields);
            if (end.EscrowBusy)
            {
                // A dispute, a settlement or a manual payout owns the money: the order is not ended
                // without its refund armed, so it is left funded for a person, like any order not ended.
                context.Logger.LogError(
                    $"ORDER_STOCK_DECREMENT_FAILED orderId={MoneyAlarmLog.LogId(orderId)} listingId={MoneyAlarmLog.LogId(listingId)} "
                    + "reason=insufficient_stock status=escrow_busy");
                return null;
            }

            (ended, endedFrom, refundArmed) = (end.Order, end.From, end.RefundArmed);
            if (ended == null)
            {
                // Two runs of the same funding (a payment redelivery racing the first delivery) can
                // both lose the stock. The one that ended the order audited it; the refund and the
                // release below are idempotent, so this run arms them again in case that one stopped.
                var current = await _orderRepo.GetByIdAsync(orderId, consistentRead: true);
                if (current == null
                    || GetString(current, "status") != OutOfStockStatus
                    || GetString(current, "cancelReason") != OutOfStockReason)
                {
                    // Moved on, or the farmer accepted after the read (the write's condition refused it).
                    var state = current == null ? "missing"
                        : GetString(current, OrderCommitment.FarmerResponseField) == OrderCommitment.Response.Accepted
                          && OutOfStockEndableStatuses.Contains(GetString(current, "status"))
                            ? "farmer_accepted"
                            : MoneyAlarmLog.LogId(GetString(current, "status"));
                    context.Logger.LogError(
                        $"ORDER_STOCK_DECREMENT_FAILED orderId={MoneyAlarmLog.LogId(orderId)} listingId={MoneyAlarmLog.LogId(listingId)} "
                        + $"reason=insufficient_stock status={state}");
                    return null;
                }

                context.Logger.LogInformation(
                    $"Order {MoneyAlarmLog.LogId(orderId)}: already ended for lack of stock on listing {MoneyAlarmLog.LogId(listingId)}.");
                ended = current;
            }
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"ORDER_STOCK_DECREMENT_FAILED orderId={MoneyAlarmLog.LogId(orderId)} listingId={MoneyAlarmLog.LogId(listingId)} "
                + $"reason=insufficient_stock step=end [{ex.GetType().Name}]");
            return null;
        }

        if (endedFrom != null)
        {
            context.Logger.LogWarning(
                $"Order {MoneyAlarmLog.LogId(orderId)}: listing {MoneyAlarmLog.LogId(listingId)} ran out of stock at funding; "
                + $"{endedFrom} -> {OutOfStockStatus} ({OutOfStockReason}), full refund.");
            await TransactionAuditWriter.EmitAsync(_txAuditRepo, context, orderId, "order", orderId,
                "order_cancelled", endedFrom, OutOfStockStatus, AuditContext.ForSystem(),
                metadata: $"cancelReason={OutOfStockReason};listingId={listingId}");
        }

        if (refundArmed)
        {
            context.Logger.LogInformation(
                $"Order escrow refund scheduled: orderId={MoneyAlarmLog.LogId(orderId)} reason={OutOfStockReason}");
        }
        else
        {
            await ScheduleOutOfStockRefundAsync(orderId, escrowExists, context);
        }

        // FUP-123: no capacity is reserved after a lost stock race, but a funding attempt that
        // crashed after its reservation left one; give it back. Never throws.
        await TripBookingRelease.ReleaseAsync(_tripRepo, fundedOrder, context);
        return ended;
    }

    /// <summary>FUP-210: reads and plans per out-of-stock end (the order or an escrow can change between the plan and the write).</summary>
    private const int OutOfStockEndAttempts = 3;

    /// <summary>
    /// FUP-210: what <see cref="EndWithRefundAsync"/> did: the order as ended and the status it was
    /// ended from, whether its refund was armed in the same write, or that the money is busy.
    /// Nothing ended (all default) when the order is missing, moved on, accepted by its farmer, or
    /// kept changing: the caller reads it again and decides, as before.
    /// </summary>
    private readonly record struct OutOfStockEnd(
        Dictionary<string, object>? Order, string? From, bool RefundArmed, bool EscrowBusy);

    /// <summary>
    /// FUP-210: end the order (<see cref="OutOfStockStatus"/>, <paramref name="fields"/>) only while it
    /// is <c>funded</c> or <c>awaiting_transport</c> and its farmer has not accepted (read strongly
    /// consistent, then the write conditioned on that version and status), and in the same DynamoDB
    /// transaction arm the refund of its money (<see cref="EscrowService.PlanOrderRefundAsync"/>,
    /// <see cref="EscrowService.CloseOrderWithRefundAsync"/>, <c>refundReason: listing_out_of_stock</c>),
    /// so a hold or a settlement can no longer reach the escrow between the end and the arm. An escrow
    /// held for review is not armed and the end lands only while it is still held (as before, the
    /// separate arm then finds nothing to arm). Money frozen or moving ends nothing
    /// (<see cref="OutOfStockEnd.EscrowBusy"/>). With no escrow record holding the money, the end alone
    /// (<see cref="IOrderRepository.TryAdvanceStatusUnlessAsync"/>, as before). An order or an escrow
    /// that changed since the read is read and planned again, at most <see cref="OutOfStockEndAttempts"/>
    /// times. A read or a write that fails throws, with nothing written.
    /// </summary>
    private async Task<OutOfStockEnd> EndWithRefundAsync(string orderId, Dictionary<string, object> fields)
    {
        for (var attempt = 1; attempt <= OutOfStockEndAttempts; attempt++)
        {
            var current = await _orderRepo.GetByIdAsync(orderId, consistentRead: true);
            var status = current == null ? "" : GetString(current, "status");
            if (current == null
                || !OutOfStockEndableStatuses.Contains(status)
                || GetString(current, OrderCommitment.FarmerResponseField) == OrderCommitment.Response.Accepted)
            {
                return default;
            }

            var plan = _escrowService == null ? OrderRefundPlan.Nothing : await _escrowService.PlanOrderRefundAsync(orderId);
            if (plan.Readiness == OrderRefundReadiness.Busy)
            {
                return new OutOfStockEnd(null, null, RefundArmed: false, EscrowBusy: true);
            }

            if (plan.Readiness == OrderRefundReadiness.Nothing)
            {
                var advanced = await _orderRepo.TryAdvanceStatusUnlessAsync(orderId, status, OutOfStockStatus, fields,
                    OrderCommitment.FarmerResponseField, OrderCommitment.Response.Accepted);
                if (advanced != null)
                {
                    return new OutOfStockEnd(advanced, status, RefundArmed: false, EscrowBusy: false);
                }

                continue;
            }

            var closeFields = new Dictionary<string, object>(fields) { ["status"] = OutOfStockStatus };
            var version = int.TryParse(GetString(current, "version"), NumberStyles.Integer, CultureInfo.InvariantCulture, out var v) ? v : 0;
            var write = await _escrowService!.CloseOrderWithRefundAsync(
                orderId, closeFields, version, status, plan, OutOfStockReason, "system", AuditContext.ForSystem());
            if (write.Outcome == OrderLinkedWriteOutcome.Written)
            {
                return new OutOfStockEnd(write.Order, status, RefundArmed: plan.Held.Count > 0, EscrowBusy: false);
            }

            // The order moved (a farmer's accept, another run of this funding) or an escrow changed
            // since the plan (a hold, a settlement, a released hold): read and plan again.
        }

        return default;
    }

    /// <summary>Pause before looking for an escrow written a moment ago once more (its reads are eventually consistent).</summary>
    private static readonly TimeSpan RefundScheduleRetryDelay = TimeSpan.FromMilliseconds(300);

    /// <summary>
    /// ESC-18: expire the ended order's escrow now (<c>refundReason: listing_out_of_stock</c>) so
    /// the hourly refund sweep pays the buyer back through the gateway path every refund takes.
    /// The escrow was usually written a moment before, and the lookup reads are eventually
    /// consistent, so an escrow known to exist that is not found is looked for once more. The same
    /// alarm token as the other cancel paths when the refund still cannot be armed:
    /// <c>reason=no_escrow</c> means the money is held with no escrow record (a person refunds it by
    /// hand); any other reason means the 7 day sweep refunds the terminal order. FUP-210: only when
    /// the end did not arm the refund itself (no escrow record held the money, one is held for
    /// review, or another run of this funding ended the order).
    /// </summary>
    private async Task ScheduleOutOfStockRefundAsync(string orderId, bool escrowExists, ILambdaContext context)
    {
        if (!escrowExists || _escrowService == null)
        {
            context.Logger.LogError(
                $"ORDER_ESCROW_REFUND_SCHEDULE_FAILED orderId={MoneyAlarmLog.LogId(orderId)} reason=no_escrow");
            return;
        }

        try
        {
            var scheduled = await _escrowService.ScheduleRefundForOrderAsync(
                orderId, OutOfStockReason, "system", AuditContext.ForSystem());
            if (!scheduled)
            {
                await Task.Delay(RefundScheduleRetryDelay);
                scheduled = await _escrowService.ScheduleRefundForOrderAsync(
                    orderId, OutOfStockReason, "system", AuditContext.ForSystem());
            }

            if (scheduled)
            {
                context.Logger.LogInformation(
                    $"Order escrow refund scheduled: orderId={MoneyAlarmLog.LogId(orderId)} reason={OutOfStockReason}");
            }
            else
            {
                context.Logger.LogError(
                    $"ORDER_ESCROW_REFUND_SCHEDULE_FAILED orderId={MoneyAlarmLog.LogId(orderId)} reason=escrow_not_armable");
            }
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"ORDER_ESCROW_REFUND_SCHEDULE_FAILED orderId={MoneyAlarmLog.LogId(orderId)} reason=[{ex.GetType().Name}]");
        }
    }

    /// <summary>
    /// ESC-15: hold the order's quintals on its trip, once per order (<see cref="ITripRepository.TryReserveCapacityAsync"/>).
    /// A trip that is full, cancelled or gone cannot carry the order: it moves straight to
    /// <c>awaiting_transport</c> (<see cref="OrderCommitment.TransportFailure.TripFull"/> or
    /// <see cref="OrderCommitment.TransportFailure.TripCancelled"/>) so the buyer is told at once
    /// and the farmer is never asked for a trade that cannot travel. A reservation that threw
    /// leaves the order <c>funded</c>; the trucker's accept verifies the booking and reserves it
    /// then. Null when the order has no trip, the feature is off, or no trip repository is wired.
    /// </summary>
    public async Task<TripReserveOutcome?> ReserveTripCapacityAsync(
        Dictionary<string, object> fundedOrder, ILambdaContext context)
    {
        var orderId = GetString(fundedOrder, "orderId");
        var tripId = GetString(fundedOrder, "tripId");
        var quintals = ParseDouble(fundedOrder, "quantity") / KgPerQuintal;
        if (!_commitmentsEnabled || _tripRepo == null || tripId.Length == 0 || orderId.Length == 0 || quintals <= 0)
        {
            return null;
        }

        TripReserveResult result;
        try
        {
            result = await _tripRepo.TryReserveCapacityAsync(tripId, orderId, quintals);
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"ORDER_TRIP_RESERVE_FAILED orderId={MoneyAlarmLog.LogId(orderId)} tripId={MoneyAlarmLog.LogId(tripId)} reason=[{ex.GetType().Name}]");
            return null;
        }

        if (result.Outcome is TripReserveOutcome.Reserved or TripReserveOutcome.AlreadyReserved)
        {
            context.Logger.LogInformation(
                $"Trip {MoneyAlarmLog.LogId(tripId)}: {quintals} quintals {result.Outcome} for order {MoneyAlarmLog.LogId(orderId)} (remaining {result.RemainingQuintals}).");
            return result.Outcome;
        }

        // A full trip is a capacity race, nobody's fault; a cancelled or gone trip is the trucker's.
        var full = result.Outcome == TripReserveOutcome.Full;
        var failure = full ? OrderCommitment.TransportFailure.TripFull : OrderCommitment.TransportFailure.TripCancelled;
        var fields = OrderCommitment.TransportFailedFields(
            failure,
            full ? OrderCommitment.Response.FailedCapacity : OrderCommitment.Response.Cancelled,
            DateTime.UtcNow,
            faultParty: full ? OrderCommitment.Party.None : OrderCommitment.Party.Trucker);
        fields.Remove("status");
        try
        {
            var moved = await _orderRepo.TryAdvanceStatusAsync(orderId, "funded", OrderCommitment.AwaitingTransportStatus, fields);
            context.Logger.LogWarning(moved != null
                ? $"Order {MoneyAlarmLog.LogId(orderId)}: transport failed at funding ({failure}); the buyer decides."
                : $"Order {MoneyAlarmLog.LogId(orderId)}: transport failed at funding ({failure}) but the order was no longer funded.");
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"ORDER_TRIP_RESERVE_FAILED orderId={MoneyAlarmLog.LogId(orderId)} tripId={MoneyAlarmLog.LogId(tripId)} reason=[{ex.GetType().Name}] step=awaiting_transport");
        }

        return result.Outcome;
    }

    /// <summary>
    /// Take a funded order's stock off its listing, once per order. Returns null when the order
    /// carries no listing or quantity (nothing to take).
    /// </summary>
    public async Task<StockDecrementResult?> DecrementStockAsync(
        Dictionary<string, object> order, ILambdaContext context)
    {
        var orderId = GetString(order, "orderId");
        var listingId = GetString(order, "listingId");
        // SIM-07: order.quantity is kilograms on the wire; listing stock is quintals.
        var quintals = ParseDouble(order, "quantity") / KgPerQuintal;
        if (orderId.Length == 0 || listingId.Length == 0 || quintals <= 0)
        {
            return null;
        }

        StockDecrementResult result;
        try
        {
            result = await _cropRepo.TryDecrementStockAsync(listingId, orderId, quintals);
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"ORDER_STOCK_DECREMENT_FAILED orderId={MoneyAlarmLog.LogId(orderId)} listingId={MoneyAlarmLog.LogId(listingId)} reason=[{ex.GetType().Name}]");
            return StockDecrementResult.Failed;
        }

        if (result is StockDecrementResult.Failed or StockDecrementResult.ListingNotFound)
        {
            context.Logger.LogError(
                $"ORDER_STOCK_DECREMENT_FAILED orderId={MoneyAlarmLog.LogId(orderId)} listingId={MoneyAlarmLog.LogId(listingId)} reason={result}");
        }
        else if (result == StockDecrementResult.InsufficientStock)
        {
            // ESC-18: a lost race, not a fault. The caller ends the order with a full refund.
            context.Logger.LogWarning(
                $"Listing {MoneyAlarmLog.LogId(listingId)}: not enough stock left for order {MoneyAlarmLog.LogId(orderId)} ({quintals} quintals); nothing taken.");
        }
        else
        {
            context.Logger.LogInformation(
                $"Listing {MoneyAlarmLog.LogId(listingId)}: stock for order {MoneyAlarmLog.LogId(orderId)} {result} ({quintals} quintals).");
        }

        return result;
    }

    private async Task<bool> EnsureEscrowAsync(
        Dictionary<string, object> fundedOrder, string actor, AuditContext? auditContext, ILambdaContext context)
    {
        if (_escrowService == null)
        {
            return false;
        }

        var orderId = GetString(fundedOrder, "orderId");
        try
        {
            var created = await _escrowService.CreateFromFundedOrderAsync(fundedOrder, actor, auditContext);
            if (!created)
            {
                context.Logger.LogError($"ORDER_ESCROW_CREATE_FAILED orderId={MoneyAlarmLog.LogId(orderId)} reason=validation");
            }

            return created;
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"ORDER_ESCROW_CREATE_FAILED orderId={MoneyAlarmLog.LogId(orderId)} reason=[{ex.GetType().Name}]");
            return false;
        }
    }

    private static string GetString(IReadOnlyDictionary<string, object> item, string key)
        => item.TryGetValue(key, out var value) ? value?.ToString() ?? "" : "";

    private static double ParseDouble(Dictionary<string, object> item, string key)
    {
        if (!item.TryGetValue(key, out var value))
        {
            return 0.0;
        }

        return value switch
        {
            double d => d,
            float f => f,
            decimal m => (double)m,
            int i => i,
            long l => l,
            string s => double.TryParse(s, NumberStyles.Any, CultureInfo.InvariantCulture, out var r) ? r : 0.0,
            System.Text.Json.JsonElement je when je.ValueKind == System.Text.Json.JsonValueKind.Number => je.GetDouble(),
            _ => 0.0
        };
    }
}

/// <summary>What <see cref="OrderFundingService.EnsureFundedSideEffectsAsync"/> did.</summary>
/// <param name="Stock">The stock step, or null when the order carries no listing or quantity.</param>
/// <param name="EscrowCreated">True when the order escrow exists after the call.</param>
/// <param name="Trip">The trip reservation (ESC-15), or null when the order has no trip or the step did not run.</param>
/// <param name="OutOfStockOrder">
/// ESC-18: the order as ended after its funding lost the listing's stock, or null when the stock
/// was taken (or the end could not be written; then it was logged with an alarm token).
/// </param>
public sealed record FundingSideEffectsResult(
    StockDecrementResult? Stock, bool EscrowCreated, TripReserveOutcome? Trip = null,
    Dictionary<string, object>? OutOfStockOrder = null);
