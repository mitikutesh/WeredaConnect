using System.Globalization;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// EventBridge scheduled event handler for escrow background jobs.
/// Routes based on "action" field in the request body:
///   - auto_release_and_refund (hourly): release confirmed + refund expired escrows
///   - reconciliation (every 6h): reconcile stuck "initiated" escrows with Telebirr
///   - park_legacy_trucker_legs (no schedule; the server deploy invokes it, ESC-04): queue the
///     trucker legs of escrows completed before ESC-04 without them
///   - ledger_sweep (every 15 minutes, ESC-20): call, check or retry the open rows of the escrow ledger
///   - backfill_payout_references (no schedule; run by hand once per environment, FUP-215): write the
///     FUP-05 reference item of every manual payout recorded before escrow-protocol 2.12.0, and of every
///     FUP-02 unapplied refund recorded before 2.34.0 (FUP-216)
///   - order_payment_reconcile (every 15 minutes on a live deployment, FUP-37): ask Telebirr's
///     queryOrder about the checkouts of orders about to fail and about stuck checkouts
///     (<see cref="OrderPaymentReconciler"/>)
///
/// Accepts APIGatewayProxyRequest for compatibility with the existing Lambda bootstrap.
/// EventBridge rule passes the action payload in the request body as JSON.
///
/// Error codes:
/// - 400: ESCROW_CRON_VALIDATION - Invalid or missing action
/// - 500: ESCROW_CRON_ERROR - Unexpected failure during processing
/// </summary>
public class EscrowCronFunction
{
    private readonly EscrowService _escrowService;
    private readonly IEscrowRepository _escrowRepo;
    private readonly IEscrowAuditRepository _auditRepo;
    private readonly ITelebirrGateway _telebirrGateway;
    // Optional: lets the auto-refund sweep verify a delivery's real status so a
    // confirmed-but-unstamped escrow is never refunded to the buyer.
    private readonly IDeliveryRepository? _deliveryRepo;
    // Optional: lets the auto-refund sweep check an ORDER-funded escrow's order
    // before refunding — a 7-day expiry can pass while the trade is legitimately
    // still in flight. Absent env → order-sourced escrows are skipped (fail-safe),
    // never refunded blind.
    private readonly IOrderRepository? _orderRepo;
    // Optional: lets a cancelled stale-funded order give its listing stock back
    // (SIM-13). Absent env → the cancel and refund still happen, stock is not restored.
    private readonly ICropRepository? _cropRepo;
    // Optional: holds the ESC-04 legacy action's done marker. Absent → the action always runs.
    private readonly IEscrowIdempotencyRepository? _idempotencyRepo;
    // Optional: ESC-06 audits an order entering or leaving the admin stuck-order queue.
    private readonly ITransactionAuditRepository? _transactionAuditRepo;
    // Optional (FUP-123): an order the refund sweep cancels gives its trip booking back. Wired only
    // while COMMITMENTS_ENABLED is on (the only time bookings exist) and the trips table is provisioned.
    private readonly ITripRepository? _tripRepo;

    /// <summary>
    /// Order statuses that mean the trade is actively progressing toward delivery —
    /// its escrow must NOT be refunded by the 7-day sweep; push the expiry instead,
    /// never past the 21-day hold cap (ESC-06).
    /// </summary>
    private static readonly HashSet<string> ProgressingOrderStatuses = new()
    {
        "accepted", "pickup_confirmed", "in_transit", "delivered", "disbursing"
    };

    /// <summary>
    /// Order statuses whose escrow may be refunded: stale-funded (farmer never
    /// responded within the expiry window), parked in <c>awaiting_transport</c> (ESC-15: the
    /// transport failed and the buyer never decided; the money backstop should the hourly
    /// commitment cron stop) or terminated by a party.
    /// </summary>
    private static readonly HashSet<string> RefundableOrderStatuses = new()
    {
        "funded", OrderCommitment.AwaitingTransportStatus, "rejected", "cancelled"
    };

    private const int OrderEscrowExpiryExtensionHours = 48;

    /// <summary>
    /// FUP-53: the <c>refundReason</c> the auto-refund sweep arms with its cancel of a stale funded
    /// order. It is the refund's trigger, so the refund reads the same with or without the arm.
    /// </summary>
    internal const string ExpiredOrderRefundReason = "delivery_timeout";

    /// <summary>
    /// The <c>cancelReason</c> of a cancel that was the refund's own: this sweep's cancel of a stale
    /// order, and an admin refund's cancel before pickup (ESC-09). FUP-211: its stock goes back before
    /// the refund.
    /// </summary>
    internal const string EscrowRefundedCancelReason = "escrow_refunded";

    /// <summary>
    /// ESC-10: order statuses with no trade under way: before payment, funded or awaiting transport but
    /// not accepted, ended (rejected, cancelled, payment_failed) or settled. The auto-release never pays
    /// an escrow whose order is in one; the refund of an /escrow/initiate escrow then follows its delivery alone.
    /// </summary>
    internal static readonly HashSet<string> IdleOrderStatuses = new(StringComparer.Ordinal)
    {
        "created", "pending_payment", "payment_submitted", "payment_failed", "funded", OrderCommitment.AwaitingTransportStatus,
        "rejected", "cancelled", "settled"
    };

    /// <summary>
    /// ESC-10: how the auto-release and the /escrow/initiate refund read an order status; ESC-09's admin
    /// release reads it the same way (<c>disbursing</c> is in flight: a release may wait in the manual
    /// payout queue; <c>settled</c> is idle and never paid again). Every status of the order state machine
    /// has a class (a test enforces it); an unknown status blocks.
    /// </summary>
    internal enum OrderTradeClass
    {
        Unknown,
        InFlight,
        Idle,
        Disputed,
        DisputeResolved
    }

    internal static OrderTradeClass ClassifyOrder(string? status) => status switch
    {
        "disputed" => OrderTradeClass.Disputed,
        "dispute_resolved" => OrderTradeClass.DisputeResolved,
        not null when ProgressingOrderStatuses.Contains(status) => OrderTradeClass.InFlight,
        not null when IdleOrderStatuses.Contains(status) => OrderTradeClass.Idle,
        _ => OrderTradeClass.Unknown
    };

    /// <summary>
    /// ESC-02: settlements this run found waiting in the manual payout queue (202
    /// ESCROW_034). Not a failure: the gateway cannot pay out and an admin settles them.
    /// Reset at the start of each auto_release_and_refund run; Lambda runs one invocation
    /// per instance at a time.
    /// </summary>
    private int _manualPayoutsWaiting;

    /// <summary>ESC-06: orders this run put in the admin queue, and overdue lines logged for missing orders.</summary>
    private int _adminQueueEntered;
    private int _adminQueueOverdue;

    /// <summary>FUP-466: <c>ADMIN_QUEUE_NEWLY_OVERDUE</c> lines this run logged, from all three producers.</summary>
    private int _adminQueueNewlyOverdue;

    /// <summary>
    /// ESC-10: settlements this run left alone because a gate blocked them (the farmer payout gate, or
    /// the order and delivery check), disputed trades it froze, pending deliveries it cancelled before a
    /// refund, and the paged sweeps a budget stopped early.
    /// </summary>
    private int _releaseBlocked;
    private int _refundBlocked;
    private int _disputesFrozen;
    private int _pendingDeliveriesCancelled;
    private readonly List<string> _sweepsTruncated = new();

    /// <summary>
    /// The run budget (ESC-09), started with each invocation from <see cref="BudgetFactory"/>. Every sweep
    /// that stops on time takes a slice of it: ESC-10's paged sweeps and the order-money sweep.
    /// </summary>
    private CronRunBudget _runBudget = CronRunBudget.StartNew();

    /// <summary>ESC-10: rows per page of a paged sweep (evaluated by the Query, before its filter).</summary>
    internal int SweepPageSize { get; init; } = 100;

    /// <summary>ESC-10: pages a paged sweep reads at most per run.</summary>
    internal int SweepMaxPages { get; init; } = 50;

    /// <summary>ESC-10: rows a paged sweep handles at most per run; only rows that needed a read or a write count.</summary>
    internal int SweepMaxRows { get; init; } = 1000;

    /// <summary>
    /// ESC-10: how far into the run each paged sweep may still start a row
    /// (<see cref="CronRunBudget.SliceUntil"/>). Anchored to the run start, so the reports and recovery
    /// steps before them count too and the trucker retry (last) keeps its reserve.
    /// </summary>
    internal static readonly TimeSpan ReleaseSweepUntil = TimeSpan.FromSeconds(90);
    internal static readonly TimeSpan RefundSweepUntil = TimeSpan.FromSeconds(135);
    internal static readonly TimeSpan DisputeSweepUntil = TimeSpan.FromSeconds(165);
    internal static readonly TimeSpan ReconciliationSweepUntil = TimeSpan.FromSeconds(180);

    /// <summary>ESC-10: no paged sweep starts a row with less Lambda time left than the trucker reserve plus this.</summary>
    internal static readonly TimeSpan SweepRemainingMargin = TimeSpan.FromSeconds(30);

    /// <summary>
    /// ESC-10: the Lambda reserve of a paged sweep (120 seconds). A property, not a field, so it never
    /// reads <see cref="TruckerRetryTimeReserve"/> before that field is initialised.
    /// </summary>
    internal static TimeSpan SweepReserve => TruckerRetryTimeReserve + SweepRemainingMargin;

    /// <summary>ESC-09: makes the run budget at handler entry (tests inject a hand-driven clock).</summary>
    internal Func<CronRunBudget> BudgetFactory { get; init; } = CronRunBudget.StartNew;

    /// <summary>
    /// FRD-03 (fraud-detection-architecture.md 17.2, 18): the risk gate the three settlement sweeps ask
    /// before an escrow's first money-related side effect. The Lambda wires the party suspension gate, which
    /// reads the parties' risk tiers too when <c>FRAUD_SIGNALS_TABLE</c> is set (FRD-04); without a gate (the
    /// test constructor) the sweeps settle as before.
    /// </summary>
    internal ISettlementRiskGate? RiskGate { get; init; }

    /// <summary>
    /// FRD-03: <c>FRAUD_HOLD_ENABLED</c>. On, a gate trigger writes <c>held</c>; off (the default), the sweep
    /// only skips the escrow for the run and logs <c>RISK_SETTLEMENT_SKIPPED reason=flag_off</c>. Turned on
    /// only once every client parses <c>held</c> (FRD-06, section 18.7).
    /// </summary>
    internal bool FraudHoldEnabled { get; init; }

    /// <summary>FUP-29: the escrow service asks the payee's risk tier at every system payout (wiring test).</summary>
    internal bool PayoutRiskGateWired => _escrowService.PayoutRiskService != null;

    /// <summary>FRD-03: the orders table the auto-refund sweep fences its hold on (<c>ORDERS_TABLE</c>).</summary>
    internal string? OrdersTableName { get; init; }

    /// <summary>
    /// ESC-16: <c>COMMITMENTS_ENABLED</c>. On, the order deadlines own an order escrow's life (spec 4.5):
    /// the auto-refund sweep no longer pushes the expiry of an order escrow whose trade is live by
    /// 48 hours at a time, it sets it once to the hold cap (T12), where an admin decides. Off, the
    /// rolling extension stays as it was. Tests set it in the object initializer.
    /// </summary>
    internal bool CommitmentsEnabled { get; init; } = OrderCommitment.IsEnabled;

    /// <summary>ESC-16: the log token of an order escrow held to its cap instead of extended.</summary>
    internal const string OrderEscrowHeldToCapToken = "ORDER_ESCROW_HELD_TO_CAP";

    /// <summary>FUP-334: the info line of a hold-cap stamp that did not land (its queue entry or its escrow changed since the read).</summary>
    internal const string HoldCapStampSkippedToken = "ORDER_ESCROW_HOLD_CAP_STAMP_SKIPPED";

    /// <summary>FRD-03: the skip reason when a trigger finds <see cref="FraudHoldEnabled"/> off.</summary>
    internal const string RiskSkipFlagOff = "flag_off";

    /// <summary>FRD-03: escrows this run held, and settlements the risk gate skipped (flag off or a party read failure).</summary>
    private int _fraudHolds;
    private int _riskSkips;

    /// <summary>
    /// FRD-13 (fraud-detection-architecture.md 17.5): classes the payees when the stamp repair confirms a delivery, so
    /// the escrow gets its <c>releaseNotBefore</c>. The Lambda wires it; without one (the test constructor) the repair
    /// stamps as before. The auto-release and the trucker retry read the stored value either way.
    /// </summary>
    internal PayoutDelayPolicy? PayoutDelay { get; init; }

    /// <summary>FRD-13: confirmed escrows past their dispute window that wait for their payout delay this run.</summary>
    private int _payoutsDelayed;

    /// <summary>
    /// FRD-10 (fraud-detection-architecture.md sections 15 and 20): after the auto-release pays a clean trade,
    /// writes one <c>CLEAN_DELIVERY</c> credit per party. The Lambda wires it when <c>FRAUD_SIGNALS_TABLE</c> is
    /// set; without one (the test constructor) no credit is written. A credit never decides or undoes a release.
    /// </summary>
    internal CleanDeliveryCreditService? CleanDeliveryCredits { get; init; }

    /// <summary>FRD-10: log lines of the clean-delivery credit (not alarmed; a lost credit only means a higher score).</summary>
    internal const string CleanDeliveryCreditedToken = CleanDeliveryCreditService.CreditedToken;
    internal const string CleanDeliveryNotCreditedToken = CleanDeliveryCreditService.NotCreditedToken;
    internal const string CleanDeliveryCreditFailedToken = CleanDeliveryCreditService.CreditFailedToken;

    /// <summary>
    /// FUP-137: the escrows whose credit this cron still owes (<see cref="CleanDeliveryCreditJournal"/>). The
    /// auto-release notes an escrow before its release and clears it once the credit is settled, or at once when
    /// the payout gate blocked the release or (a 1.x escrow) it waits in the manual payout queue (FUP-155); the next
    /// run reads what a dead run left behind (<see cref="RecoverCleanDeliveryCreditsAsync"/>). The Lambda wires it
    /// with the credits; without one the credit is written as before and a crash loses it.
    /// </summary>
    internal CleanDeliveryCreditJournal? CleanDeliveryJournal { get; init; }

    /// <summary>FUP-137: journaled escrows read again per run; the rest wait for the next run.</summary>
    internal const int CleanDeliveryRecoveryMaxRows = 50;

    /// <summary>
    /// FUP-499: the clock the recovery window turns with (<see cref="CleanDeliveryRecoveryWindow"/>). Tests set it.
    /// </summary>
    internal Func<DateTime> CleanDeliveryRecoveryClock { get; init; } = () => DateTime.UtcNow;

    /// <summary>
    /// FUP-499: the journaled escrows one run reads again. With more than <see cref="CleanDeliveryRecoveryMaxRows"/>
    /// the window starts at (hour since the epoch times the cap) modulo the count and wraps, so the windows of
    /// consecutive hourly runs follow each other round the list and every entry is read within
    /// ceil(count / cap) runs. Before, the window was always the first entries in id order: escrows the gateway
    /// refused every hour (their entry comes back each run) could keep a crashed credit that sorts after them
    /// out of it for a whole outage. With the cap or fewer, every entry is read in id order, as before.
    /// </summary>
    internal static IEnumerable<string> CleanDeliveryRecoveryWindow(IReadOnlyList<string> pending, DateTime now)
    {
        var count = pending.Count;
        if (count <= CleanDeliveryRecoveryMaxRows)
        {
            return pending;
        }

        var hour = (long)Math.Floor((now - DateTime.UnixEpoch).TotalHours);
        var start = (int)(hour * CleanDeliveryRecoveryMaxRows % count);
        return Enumerable.Range(0, CleanDeliveryRecoveryMaxRows).Select(i => pending[(start + i) % count]);
    }

    /// <summary>FUP-137: log lines of the journal (not alarmed, like the credit's own).</summary>
    internal const string CleanDeliveryRecoveredToken = "CLEAN_DELIVERY_CREDIT_RECOVERY";
    internal const string CleanDeliveryJournalFailedToken = "CLEAN_DELIVERY_JOURNAL_FAILED";

    /// <summary>
    /// ESC-09: order partitions the order-money sweep reads, in this order: where money moves first
    /// (delivered, disbursing, disputed), then the logistics statuses a lagging order may sit in.
    /// </summary>
    internal static readonly string[] OrderMoneySweepStatuses =
    {
        "delivered", "disbursing", "disputed", "accepted", "pickup_confirmed", "in_transit"
    };

    /// <summary>ESC-09: the order-money sweep's share of the run, its row cap and its page size.</summary>
    internal TimeSpan OrderMoneySweepSlice { get; init; } = TimeSpan.FromSeconds(30);
    internal int OrderMoneySweepMaxRows { get; init; } = 2000;
    private const int OrderMoneySweepPageSize = 100;

    /// <summary>ESC-02: page size and page cap of the hourly overdue-payout report.</summary>
    private const int ManualPayoutReportPageSize = 50;
    private const int ManualPayoutReportMaxPages = 20;

    /// <summary>ESC-05: stale settlement locks parked per status per run.</summary>
    private const int StaleLockBatchSize = 50;

    /// <summary>
    /// ESC-04: pending trucker legs read per run (the released partition holds little else), and
    /// gateway calls per run. Rows past the read cap log a truncation alarm line.
    /// </summary>
    private const int TruckerRetryMaxRows = 500;
    private const int MaxTruckerGatewayCallsPerRun = 25;

    /// <summary>
    /// ESC-04: a trucker lock is taken only with more time left than this: the gateway's 30 second
    /// timeout plus a margin for the writes after it, so the 5 minute run is never killed under a lock.
    /// </summary>
    internal static readonly TimeSpan TruckerRetryTimeReserve = TimeSpan.FromSeconds(90);

    /// <summary>ESC-04: legacy rows the one-off action reads in one invocation.</summary>
    private const int LegacyTruckerMaxRows = 5000;

    /// <summary>
    /// ESC-04: the legacy action's marker in the escrow idempotency table (30-day TTL, so the action
    /// reads the completed partition again at most a few times a month). <c>clean</c> after the first
    /// run that found nothing, <c>done</c> after a second clean run at least
    /// <see cref="LegacyTruckerSettleTime"/> later; a done marker skips the read. Two clean runs apart
    /// catch a release that an instance still running the old code completed after the first one.
    /// </summary>
    internal const string LegacyTruckerMarkerKey = "migration:esc-04:park_legacy_trucker_legs";
    internal static readonly TimeSpan LegacyTruckerSettleTime = TimeSpan.FromMinutes(15);

    private const int ReconciliationStaleMinutes = 30;

    /// <summary>
    /// Grace period before a still-"initiated" escrow with NO Telebirr reference is
    /// cancelled. In the async H5/C2B flow such an escrow is normally just awaiting the
    /// buyer's payment — the webhook stamps the ref and flips it to "escrowed". The buyer
    /// has up to the preOrder timeout (timeout_express = 120m) to pay, so cancelling
    /// earlier could strand a real payment: the webhook's initiated→escrowed CAS would
    /// fail against a "cancelled" record. 150m = the 120m window + a 30m safety buffer.
    /// </summary>
    private const int NoRefCancelGraceMinutes = 150;

    /// <summary>
    /// Default constructor for Lambda runtime.
    /// Reads table names from environment variables.
    /// </summary>
    public EscrowCronFunction()
    {
        var escrowsTable = Environment.GetEnvironmentVariable("ESCROWS_TABLE")
                           ?? throw new InvalidOperationException("ESCROWS_TABLE is not set.");
        var auditTable = Environment.GetEnvironmentVariable("ESCROW_AUDIT_TABLE")
                         ?? throw new InvalidOperationException("ESCROW_AUDIT_TABLE is not set.");
        var idempotencyTable = Environment.GetEnvironmentVariable("ESCROW_IDEMPOTENCY_TABLE")
                               ?? throw new InvalidOperationException("ESCROW_IDEMPOTENCY_TABLE is not set.");

        var dynamoDb = new AmazonDynamoDBClient();
        _escrowRepo = new EscrowRepository(dynamoDb, escrowsTable);
        _auditRepo = new EscrowAuditRepository(dynamoDb, auditTable);
        var idempotencyRepo = new EscrowIdempotencyRepository(dynamoDb, idempotencyTable);
        _idempotencyRepo = idempotencyRepo;
        _telebirrGateway = CreateTelebirrGateway();

        // Optional: only wired when the deliveries table is provisioned for this
        // Lambda. Enables the refund-safety check below.
        var deliveriesTable = Environment.GetEnvironmentVariable("DELIVERIES_TABLE");
        _deliveryRepo = deliveriesTable != null
            ? new DeliveryRepository(dynamoDb, deliveriesTable)
            : null;

        // Optional: only wired when the orders table is provisioned for this Lambda.
        // Enables the order-aware refund gate for order-funded escrows.
        var ordersTable = Environment.GetEnvironmentVariable("ORDERS_TABLE");
        _orderRepo = ordersTable != null
            ? new OrderRepository(dynamoDb, ordersTable)
            : null;

        var cropsTable = Environment.GetEnvironmentVariable("CROPS_TABLE");
        _cropRepo = cropsTable != null
            ? new CropRepository(dynamoDb, cropsTable)
            : null;

        // Payout destinations and the release-time identity gate need the profiles.
        var usersTable = Environment.GetEnvironmentVariable("USERS_TABLE");
        var userRepo = usersTable != null ? new UserRepository(dynamoDb, usersTable) : null;

        // ESC-03: settling a dispute verdict first moves its order and delivery to the verdict
        // (repairing a leg the admin verdict could not write; a buyer_wins refund before pickup
        // cancels the order and restores its stock), audited in transaction-audit.
        var txAuditTable = Environment.GetEnvironmentVariable("TRANSACTION_AUDIT_TABLE");
        var txAuditRepo = !string.IsNullOrEmpty(txAuditTable)
            ? new TransactionAuditRepository(dynamoDb, txAuditTable)
            : null;

        // FUP-123: the sweep's cancel, and the buyer_wins refund cancel before pickup, release the order's
        // trip booking as the sync cancels do. Off with the flag, like every other booking write.
        var tripsTable = Environment.GetEnvironmentVariable("TRIPS_TABLE");
        _tripRepo = OrderCommitment.IsEnabled && !string.IsNullOrEmpty(tripsTable)
            ? new TripRepository(dynamoDb, tripsTable)
            : null;

        _transactionAuditRepo = txAuditRepo;

        // FRD-04: the gate also reads each party's risk tier from the fraud-signals table. The cron never
        // runs the velocity checks, so the service gets no rate-limit table. FRD-10: its only write to the
        // table is the clean-delivery credit after an auto-release.
        var fraudSignalsTable = Environment.GetEnvironmentVariable("FRAUD_SIGNALS_TABLE");
        var fraudService = string.IsNullOrEmpty(fraudSignalsTable)
            ? null
            : new FraudDetectionService(dynamoDb, cropsTable ?? "", fraudSignalsTable, new RateLimitRepository(dynamoDb, ""));

        _escrowService = new EscrowService(_escrowRepo, _auditRepo, idempotencyRepo, _telebirrGateway, userRepo,
            _orderRepo, _deliveryRepo, transactionAuditRepo: txAuditRepo, cropRepo: _cropRepo, tripRepo: _tripRepo)
        {
            // ESC-20: the cron settles ledger escrows (sweeps, verdicts, the ledger sweep).
            LedgerRepo = EscrowLedgerConfig.FromEnvironment(dynamoDb, escrowsTable, auditTable),
            // FUP-29: every system payout asks the payee's risk tier again at the moment of payment.
            PayoutRiskService = fraudService
        };

        // FRD-03: the sweeps hold the escrow of a suspended party; without a users table every check
        // fails closed (the settlement is skipped and logged), so it is never paid out blind.
        RiskGate = new PartySuspensionGate(userRepo,
            async escrow => (await _escrowService.ResolveTruckerIdAsync(escrow)).TruckerId, fraudService);
        FraudHoldEnabled = string.Equals(
            Environment.GetEnvironmentVariable("FRAUD_HOLD_ENABLED"), "true", StringComparison.OrdinalIgnoreCase);
        OrdersTableName = ordersTable;
        PayoutDelay = new PayoutDelayPolicy(fraudService, userRepo, _escrowRepo);
        CleanDeliveryCredits = string.IsNullOrEmpty(fraudSignalsTable)
            ? null
            : new CleanDeliveryCreditService(dynamoDb, fraudSignalsTable);
        CleanDeliveryJournal = CleanDeliveryCredits == null
            ? null
            : new CleanDeliveryCreditJournal(dynamoDb, idempotencyTable);
        // FUP-215: the reference items live in escrow-idempotency, next to the FUP-05 record's own. FUP-216: the refund
        // rows are read from escrow-audit; FUP-311: the ledger rows are checked in their table.
        PayoutReferences = new PayoutReferenceBackfill(dynamoDb, escrowsTable, idempotencyTable, auditTable,
            _escrowService.LedgerRepo, Environment.GetEnvironmentVariable(EscrowLedgerConfig.TableVariable));
        // FUP-37: the checkout slots, their mappings and the webhook inbox live in escrow-idempotency.
        PaymentReconciler = _orderRepo == null
            ? null
            : new OrderPaymentReconciler(_orderRepo, new OrderCheckoutRepository(dynamoDb, idempotencyTable),
                new WebhookInboxRepository(dynamoDb, idempotencyTable), _telebirrGateway, _auditRepo);
    }

    /// <summary>
    /// FUP-37: the <c>order_payment_reconcile</c> action. The Lambda wires it when <c>ORDERS_TABLE</c> is
    /// set; without one (the test constructor, unless set) the action answers 503.
    /// </summary>
    internal OrderPaymentReconciler? PaymentReconciler { get; init; }

    /// <summary>FUP-37: the reconciliation's share of the 5 minute run.</summary>
    internal TimeSpan PaymentReconcileSlice { get; init; } = TimeSpan.FromMinutes(4);

    /// <summary>
    /// FUP-215: the one-off <c>backfill_payout_references</c> action (escrow-protocol.md 2.14.0). The Lambda
    /// wires it; without one (the test constructor) the action answers 503.
    /// </summary>
    internal PayoutReferenceBackfill? PayoutReferences { get; init; }

    /// <summary>FUP-215: the backfill's share of the 5 minute run, as the ledger sweep's.</summary>
    internal TimeSpan PayoutReferenceBackfillSlice { get; init; } = TimeSpan.FromMinutes(4);

    /// <summary>
    /// Constructor for testing with mocked dependencies.
    /// </summary>
    public EscrowCronFunction(
        EscrowService escrowService,
        IEscrowRepository escrowRepo,
        IEscrowAuditRepository auditRepo,
        ITelebirrGateway telebirrGateway,
        IDeliveryRepository? deliveryRepo = null,
        IOrderRepository? orderRepo = null,
        ICropRepository? cropRepo = null,
        IEscrowIdempotencyRepository? idempotencyRepo = null,
        ITransactionAuditRepository? transactionAuditRepo = null,
        ITripRepository? tripRepo = null)
    {
        _escrowService = escrowService ?? throw new ArgumentNullException(nameof(escrowService));
        _escrowRepo = escrowRepo ?? throw new ArgumentNullException(nameof(escrowRepo));
        _auditRepo = auditRepo ?? throw new ArgumentNullException(nameof(auditRepo));
        _telebirrGateway = telebirrGateway ?? throw new ArgumentNullException(nameof(telebirrGateway));
        _deliveryRepo = deliveryRepo;
        _orderRepo = orderRepo;
        _cropRepo = cropRepo;
        _idempotencyRepo = idempotencyRepo;
        _transactionAuditRepo = transactionAuditRepo;
        _tripRepo = tripRepo;
    }

    public async Task<APIGatewayProxyResponse> FunctionHandler(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        context.Logger.LogInformation("EscrowCronFunction invoked.");
        // ESC-09: the run's time budget starts with the handler; every timed sweep takes a slice of it.
        _runBudget = BudgetFactory();
        // ESC-45 (D6): Telebirr calls end 30 s before the run does (settlement writes, parking).
        using var gatewayDeadline = GatewayDeadline.Begin(context, TimeSpan.FromSeconds(30));

        // Parse action from request body
        string? action = null;
        Dictionary<string, string>? payload = null;
        if (!string.IsNullOrEmpty(request.Body))
        {
            try
            {
                payload = JsonSerializer.Deserialize(request.Body, AppJsonContext.Default.DictionaryStringString);
                payload?.TryGetValue("action", out action);
            }
            catch (JsonException)
            {
                return LambdaResponse.Error(400, "ESCROW_CRON_VALIDATION",
                    "Invalid JSON in request body.");
            }
        }

        // Fallback: check query string parameters
        if (string.IsNullOrEmpty(action))
        {
            request.QueryStringParameters?.TryGetValue("action", out action);
        }

        if (string.IsNullOrEmpty(action))
        {
            return LambdaResponse.Error(400, "ESCROW_CRON_VALIDATION",
                $"Missing 'action' field. Expected: {ExpectedActions}.");
        }

        var safeAction = action.Length > 50 ? action[..50] : action;
        context.Logger.LogInformation($"Cron action: {safeAction}");

        try
        {
            return action switch
            {
                "auto_release_and_refund" => await HandleAutoReleaseAndRefundAsync(context),
                "reconciliation" => await HandleReconciliationAsync(context),
                "park_legacy_trucker_legs" => await HandleParkLegacyTruckerLegsAsync(context),
                "ledger_sweep" => await HandleLedgerSweepAsync(context),
                PayoutReferenceBackfill.Action => await HandleBackfillPayoutReferencesAsync(payload, context),
                OrderPaymentReconciler.Action => await HandleOrderPaymentReconcileAsync(context),
                _ => LambdaResponse.Error(400, "ESCROW_CRON_VALIDATION",
                    $"Unknown action '{safeAction}'. Expected: {ExpectedActions}.")
            };
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"EscrowCronFunction error for action '{safeAction}': [{ex.GetType().Name}]");
            // ESC-13: a sweep that died mid-run. ESC-05: the outcome is unknown only when the
            // exception escaped a settlement after its lock (the sweeps catch those per escrow).
            context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                null, "sweep_failed", MoneyAlarmLog.ExceptionOutcome(ex), $"{safeAction}:{ex.GetType().Name}"));
            return LambdaResponse.Error(500, "ESCROW_CRON_ERROR",
                $"Cron job '{safeAction}' failed unexpectedly.");
        }
    }

    // ──────────────────────────────────────────────
    // Auto-Release & Auto-Refund
    // ──────────────────────────────────────────────

    /// <summary>
    /// Runs auto-release for confirmed deliveries past the dispute window,
    /// then auto-refund for expired escrows.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleAutoReleaseAndRefundAsync(ILambdaContext context)
    {
        var runStart = DateTime.UtcNow;
        _manualPayoutsWaiting = 0;
        _adminQueueEntered = 0;
        _adminQueueOverdue = 0;
        _adminQueueNewlyOverdue = 0;
        _releaseBlocked = 0;
        _refundBlocked = 0;
        _disputesFrozen = 0;
        _pendingDeliveriesCancelled = 0;
        _sweepsTruncated.Clear();
        _fraudHolds = 0;
        _riskSkips = 0;
        _payoutsDelayed = 0;
        RiskGate?.BeginRun();
        // FRD-04 (fraud-detection-architecture.md 14.4): a gate without the signals table stops suspended
        // parties only. Flag on or off (off, the skip is what keeps a CRITICAL party unpaid), a CRITICAL
        // party would then be paid without a trace, so say so.
        if (RiskGate is { ReadsRiskTier: false })
        {
            context.Logger.LogError(MoneyAlarmLog.RiskTableUnconfigured("auto_release_and_refund"));
        }

        // First and self-contained, so a failing sweep below can never skip the overdue alarm lines.
        var (overdueCount, newlyOverdueCount) = await ReportOverdueManualPayoutsAsync(context);
        // ESC-06: the admin queue owns the capped order escrows the sweeps no longer see.
        var (queueOverdue, queueCleared) = await ReportAdminQueueAsync(context);
        // ESC-05: before the sweeps, so a parked escrow is already out of their way this run.
        var parkedCount = await ParkStaleSettlementLocksAsync(context);
        // FUP-137: before the auto-release, so the journal holds only what earlier runs left behind.
        await RecoverCleanDeliveryCreditsAsync(context);
        var releaseCount = await AutoReleaseAsync(context);
        var refundCount = await AutoRefundAsync(context);
        var (settledReleases, settledRefunds) = await SettleResolvedDisputesAsync(context);
        var completedCount = await CompleteReleasedAsync(context);
        // ESC-04: last, so the money sweeps above keep their share of the 5 minute run.
        var trucker = await RetryPendingTruckerLegsAsync(context, runStart);
        // ESC-20: a ledger escrow's transport leg the identity gate held back at the release (F2).
        var ledgerTransport = await RetryLedgerTransportLegsAsync(context);
        // ESC-09: after every money sweep (it moves no money): orders follow where the money went.
        var orders = await FollowMoneySweepAsync(context);

        var summary = new Dictionary<string, string>
        {
            { "action", "auto_release_and_refund" },
            { "released", (releaseCount + settledReleases).ToString() },
            { "refunded", (refundCount + settledRefunds).ToString() },
            { "disputesSettled", (settledReleases + settledRefunds).ToString() },
            { "completed", completedCount.ToString() },
            { "manualPayoutsWaiting", _manualPayoutsWaiting.ToString() },
            { "manualPayoutsOverdue", overdueCount.ToString() },
            { "manualPayoutsNewlyOverdue", newlyOverdueCount.ToString() },
            { "staleLocksParked", parkedCount.ToString() },
            { "truckerLegsPaid", trucker.Paid.ToString() },
            { "truckerLegsQueued", trucker.Queued.ToString() },
            { "truckerLegsBlocked", trucker.Blocked.ToString() },
            { "truckerLegsFailed", trucker.Failed.ToString() },
            { "truckerLegsDeferred", trucker.Deferred.ToString() },
            { "truckerLegsOverdue", trucker.Overdue.ToString() },
            { "truckerLegsNewlyOverdue", trucker.NewlyOverdue.ToString() },
            { "ledgerTransportLegsDecided", ledgerTransport.Decided.ToString() },
            { "ledgerTransportLegsBlocked", ledgerTransport.Blocked.ToString() },
            { "ledgerTransportLegsOverdue", ledgerTransport.Overdue.ToString() },
            { "ledgerTransportLegsNewlyOverdue", ledgerTransport.NewlyOverdue.ToString() },
            { "adminQueueEntered", _adminQueueEntered.ToString() },
            { "adminQueueOverdue", (queueOverdue + _adminQueueOverdue).ToString() },
            { "adminQueueNewlyOverdue", _adminQueueNewlyOverdue.ToString() },
            { "adminQueueCleared", queueCleared.ToString() },
            { "releaseBlocked", _releaseBlocked.ToString() },
            { "refundBlocked", _refundBlocked.ToString() },
            { "disputesFrozen", _disputesFrozen.ToString() },
            { "pendingDeliveriesCancelled", _pendingDeliveriesCancelled.ToString() },
            { "fraudHolds", _fraudHolds.ToString() },
            { "riskSettlementsSkipped", _riskSkips.ToString() },
            { "payoutsDelayed", _payoutsDelayed.ToString() },
            { "sweepsTruncated", _sweepsTruncated.Count == 0 ? "-" : string.Join(",", _sweepsTruncated) },
            { "ordersMoved", orders.Moved.ToString() },
            { "ordersSettled", orders.Settled.ToString() },
            { "orderMoneyMismatches", orders.Mismatches.ToString() },
            { "orderMoneyFailed", orders.Failed.ToString() },
            { "ordersWithoutEscrow", orders.WithoutEscrow.ToString() },
            { "deliveryStampsRepaired", orders.DeliveryStamps.ToString() },
            { "completedAt", DateTime.UtcNow.ToString("o") }
        };

        context.Logger.LogInformation(
            $"Auto-release/refund complete: {releaseCount} released, {refundCount} refunded, "
            + $"{settledReleases + settledRefunds} resolved disputes settled, {completedCount} crash-recovered to completed, "
            + $"{_manualPayoutsWaiting} waiting for a manual payout, {overdueCount} manual payout legs overdue "
            + $"({newlyOverdueCount} newly), "
            + $"{parkedCount} stale settlement locks parked, trucker legs: {trucker.Paid} paid, {trucker.Queued} queued, "
            + $"{trucker.Blocked} blocked, {trucker.Failed} failed, {trucker.Deferred} deferred, {trucker.Overdue} overdue "
            + $"({trucker.NewlyOverdue} newly), "
            + $"{_adminQueueEntered} orders entered the admin queue, "
            + $"{queueOverdue + _adminQueueOverdue} admin queue entries overdue ({_adminQueueNewlyOverdue} newly), {queueCleared} cleared, "
            + $"{_releaseBlocked} releases and {_refundBlocked} refunds blocked, {_disputesFrozen} disputed trades frozen, "
            + $"{_pendingDeliveriesCancelled} pending deliveries cancelled before a refund, "
            + $"{_fraudHolds} escrows held for review, {_riskSkips} settlements skipped by the risk gate, "
            + $"{_payoutsDelayed} payouts waiting for their payout delay, "
            + $"orders: {orders.Moved} moved, {orders.Settled} settled, {orders.Mismatches} mismatched, {orders.Failed} failed.");

        return new APIGatewayProxyResponse
        {
            StatusCode = 200,
            Body = JsonSerializer.Serialize(summary, AppJsonContext.Default.DictionaryStringString),
            Headers = new Dictionary<string, string> { { "Content-Type", "application/json" } }
        };
    }

    /// <summary>
    /// An admin verdict (POST /admin/disputes/{id}/resolve) records disputeResolution
    /// on the escrow and leaves it in dispute_resolved; this sweep moves the money:
    /// farmer_wins releases, buyer_wins refunds (ESC-03: the lock now accepts
    /// dispute_resolved, and the service moves the order and delivery to the verdict
    /// first). The verdict endpoint refuses anything else since ESC-03; a legacy row with
    /// another value (partial_refund) is left for a manual admin release/refund. Money
    /// moves only here and on the admin settlement routes, never in the admin Lambda itself.
    /// ESC-10: the sweep pages through the whole partition, so legacy verdicts and blocked settlements
    /// never hide the verdicts behind them. A failed page logs <c>sweep_failed</c> (<c>dispute_query</c>):
    /// no gateway call happened, so the outcome is a definite failure (ESC-13; the verdicts wait).
    /// </summary>
    private async Task<(int released, int refunded)> SettleResolvedDisputesAsync(ILambdaContext context)
    {
        var sweep = new SweepRun("dispute_query", new CronSweepQuery("dispute_resolved", ExcludeLocked: true), SweepSlice(DisputeSweepUntil));
        var released = 0;
        var refunded = 0;
        var hourBucket = DateTime.UtcNow.ToString("yyyyMMddHH");

        await foreach (var escrow in SweepRowsAsync(context, sweep))
        {
            try
            {
                var escrowId = GetString(escrow, "escrowId");
                var deliveryId = GetStringOrNull(escrow, "deliveryId") ?? "";
                var resolution = GetStringOrNull(escrow, "disputeResolution");
                // ESC-20: a split verdict (partial_refund) on a ledger escrow pays farmer, trucker and buyer.
                var split = resolution == DisputeVerdicts.PartialRefund && EscrowService.IsLedgerEscrow(escrow);
                if (resolution is "farmer_wins" or "buyer_wins" || split)
                {
                    sweep.CountRow();

                    // FRD-03: the risk gate, before the verdict's order and delivery hops and the money.
                    if (await HoldsSettlementAsync(escrow, "dispute_resolved",
                            resolution == "buyer_wins" ? EscrowHoldFields.ForRefund : EscrowHoldFields.ForRelease,
                            "dispute", null, context))
                    {
                        continue;
                    }
                }

                if (split)
                {
                    var result = await _escrowService.SettleSplitVerdictAsync(escrowId);
                    if (result.IsSuccess)
                    {
                        released++;
                    }
                    else if (IsManualPayoutWaiting(result.Error))
                    {
                        NoteManualPayoutWaiting(context, escrowId, "split verdict");
                    }
                    else if (IsPayoutBlocked(result.Error))
                    {
                        NoteReleaseBlocked(context, escrowId, "split verdict");
                    }
                    else
                    {
                        context.Logger.LogError(
                            $"Dispute settlement (split) failed for {MoneyAlarmLog.LogId(escrowId)}: {result.Error?.Code} - {MoneyAlarmLog.LogText(result.Error?.Message)}");
                    }

                    continue;
                }

                switch (resolution)
                {
                    case "farmer_wins":
                        {
                            var result = await _escrowService.ReleaseAsync(
                                new ReleaseEscrowRequest
                                {
                                    EscrowId = escrowId,
                                    Trigger = "dispute_resolved",
                                    DeliveryId = deliveryId,
                                    IdempotencyKey = $"system:{escrowId}:dispute_release:{hourBucket}"
                                },
                                authenticatedUserId: "system");
                            if (result.IsSuccess)
                            {
                                released++;
                            }
                            else if (IsManualPayoutWaiting(result.Error))
                            {
                                NoteManualPayoutWaiting(context, escrowId, "dispute release");
                            }
                            else if (IsPayoutBlocked(result.Error))
                            {
                                NoteReleaseBlocked(context, escrowId, "dispute release");
                            }
                            else
                            {
                                context.Logger.LogError(
                                    $"Dispute settlement (release) failed for {MoneyAlarmLog.LogId(escrowId)}: {result.Error?.Code} - {MoneyAlarmLog.LogText(result.Error?.Message)}");
                            }
                            break;
                        }
                    case "buyer_wins":
                        {
                            var result = await _escrowService.RefundAsync(
                                new RefundEscrowRequest
                                {
                                    EscrowId = escrowId,
                                    Trigger = "dispute_resolved",
                                    Reason = "Dispute resolved in the buyer's favour.",
                                    IdempotencyKey = $"system:{escrowId}:dispute_refund:{hourBucket}"
                                },
                                authenticatedUserId: "system");
                            if (result.IsSuccess)
                            {
                                refunded++;
                            }
                            else if (IsManualPayoutWaiting(result.Error))
                            {
                                NoteManualPayoutWaiting(context, escrowId, "dispute refund");
                            }
                            else
                            {
                                context.Logger.LogError(
                                    $"Dispute settlement (refund) failed for {MoneyAlarmLog.LogId(escrowId)}: {result.Error?.Code} - {MoneyAlarmLog.LogText(result.Error?.Message)}");
                            }
                            break;
                        }
                    default:
                        context.Logger.LogWarning(
                            $"Dispute {MoneyAlarmLog.LogId(escrowId)} resolved as '{MoneyAlarmLog.LogId(resolution ?? "unset")}': no automatic settlement, admin must release or refund.");
                        break;
                }
            }
            catch (Exception ex)
            {
                context.Logger.LogError(
                    $"Dispute settlement: unexpected error processing an escrow: [{ex.GetType().Name}]. Continuing batch.");
                // ESC-13: unknown when the exception escaped after the settlement lock (ESC-05).
                context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                    GetStringOrNull(escrow, "escrowId"), "dispute_settlement_exception",
                    MoneyAlarmLog.ExceptionOutcome(ex), ex.GetType().Name));
            }
        }

        return (released, refunded);
    }

    /// <summary>
    /// Auto-release: query "escrowed" items where delivery is confirmed and dispute window has passed.
    /// ESC-10: the query keeps confirmed, unlocked rows and pages through the whole partition; before the
    /// money moves the delivery and order must agree (<see cref="CheckReleaseTradeAsync"/>, FUP-28).
    /// </summary>
    private async Task<int> AutoReleaseAsync(ILambdaContext context)
    {
        var now = DateTime.UtcNow;
        var sweep = new SweepRun("release_query",
            new CronSweepQuery("escrowed", DeliveryConfirmed: true, ExcludeLocked: true), SweepSlice(ReleaseSweepUntil));

        var releaseCount = 0;
        await foreach (var escrow in SweepRowsAsync(context, sweep))
        {
            // Per-item isolation: a single poison escrow (throttle, transient error) must not
            // abort the whole batch and starve every other releasable escrow.
            try
            {
                var deliveryConfirmedAt = GetStringOrNull(escrow, "deliveryConfirmedAt");
                if (string.IsNullOrEmpty(deliveryConfirmedAt))
                {
                    continue; // delivery not yet confirmed
                }

                var disputeWindowEndsAt = GetStringOrNull(escrow, "disputeWindowEndsAt");
                if (string.IsNullOrEmpty(disputeWindowEndsAt))
                {
                    continue; // no dispute window set
                }

                // Check if dispute window has passed
                if (!DateTime.TryParse(disputeWindowEndsAt, CultureInfo.InvariantCulture,
                        DateTimeStyles.RoundtripKind, out var windowEnd) || now <= windowEnd)
                {
                    continue; // dispute window still open
                }

                // FRD-13: the payout delay of a new or flagged payee (never before the window). An escrow
                // stamped before FRD-13 has none and settles as before.
                if (PayoutDelayPolicy.ReleaseNotBeforeOf(escrow) is { } notBefore && now < notBefore)
                {
                    _payoutsDelayed++;
                    continue;
                }

                sweep.CountRow();
                var escrowId = GetString(escrow, "escrowId");
                var deliveryId = GetString(escrow, "deliveryId");

                // ESC-10: never pay a trade whose delivery is not delivered or whose order disagrees.
                if (await CheckReleaseTradeAsync(escrow, context) != TradeCheck.Proceed)
                {
                    continue;
                }

                // FRD-03: the risk gate, before the payout resolution, its audit row, the lock and Telebirr.
                if (await HoldsSettlementAsync(escrow, "escrowed", EscrowHoldFields.ForRelease, "auto-release", null, context))
                {
                    continue;
                }

                // Hourly-bucketed idempotency key allows a crashed run to safely re-drive the next
                // hour; Telebirr dedupes on the stable per-escrow transactionRef (release:{id}), so
                // re-driving never double-pays. (Review C1/C2: the rotating key no longer risks a
                // double payout now that the Telebirr ref is stable.)
                var hourBucket = now.ToString("yyyyMMddHH");

                context.Logger.LogInformation($"Auto-releasing escrow {MoneyAlarmLog.LogId(escrowId)} (dispute window ended).");

                // FUP-137: noted before the release, so a run that dies after it still owes the credit.
                await NoteCleanDeliveryPendingAsync(escrowId, context);

                var result = await _escrowService.ReleaseAsync(
                    new ReleaseEscrowRequest
                    {
                        EscrowId = escrowId,
                        Trigger = "delivery_confirmed",
                        DeliveryId = deliveryId,
                        IdempotencyKey = $"system:{escrowId}:auto_release:{hourBucket}"
                    },
                    authenticatedUserId: "system");

                if (result.IsSuccess)
                {
                    releaseCount++;
                    // FRD-10: a duplicate answer means another run released it, and that run credits. FUP-137:
                    // after a release the journal entry is cleared only by a settled credit. After a duplicate,
                    // a failed credit write or an answer below that keeps it, the next run decides from the row.
                    if (!result.IsDuplicate && await TryCreditCleanDeliveryAsync(escrow, result.Value!, context))
                    {
                        await ClearCleanDeliveryPendingAsync(escrowId, context);
                    }
                }
                else if (IsManualPayoutWaiting(result.Error))
                {
                    NoteManualPayoutWaiting(context, escrowId, "auto-release");
                    // FUP-155: a 1.x escrow in the manual payout queue is credited by the admin's close, never
                    // by this cron, so its entry goes now. A ledger escrow keeps it as a backup: a row the ledger
                    // sweep finishes is credited by that sweep (FUP-154), and the next run's recovery writes what
                    // the sweep could not (the release sweep skips it).
                    if (!EscrowService.IsLedgerEscrow(escrow))
                    {
                        await ClearCleanDeliveryPendingAsync(escrowId, context);
                    }
                }
                else if (IsPayoutBlocked(result.Error))
                {
                    NoteReleaseBlocked(context, escrowId, "auto-release");
                    // FUP-155: the payout gate held the farmer's payout back, so the escrow was not released and no
                    // credit is owed (a ledger escrow may have paid its transport leg, F1, which earns none). The
                    // entry goes now: this sweep adds it again every hour the gate still blocks.
                    await ClearCleanDeliveryPendingAsync(escrowId, context);
                }
                else
                {
                    context.Logger.LogError(
                        $"Auto-release failed for {MoneyAlarmLog.LogId(escrowId)}: {result.Error?.Code} - {MoneyAlarmLog.LogText(result.Error?.Message)}");
                }
            }
            catch (Exception ex)
            {
                context.Logger.LogError(
                    $"Auto-release: unexpected error processing an escrow: [{ex.GetType().Name}]. Continuing batch.");
                // ESC-13: unknown when the exception escaped after the settlement lock (ESC-05).
                context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                    GetStringOrNull(escrow, "escrowId"), "auto_release_exception",
                    MoneyAlarmLog.ExceptionOutcome(ex), ex.GetType().Name));
            }
        }

        return releaseCount;
    }

    /// <summary>
    /// FRD-10 (fraud-detection-architecture.md section 20): after an auto-release paid the escrow, credit each
    /// party of a clean trade: the buyer, the farmer, and the trucker when the escrow names one or pays one (taken
    /// the way the payout takes it). Runs after the money moved and catches everything, so a failed credit never
    /// fails, retries or rolls back the release; it is logged and the party's score is just not lowered.
    /// FUP-137: true when the credit is settled (written, already there, or ruled out), false when a read or
    /// a write failed, so the journal keeps the escrow for the next run.
    /// </summary>
    private async Task<bool> TryCreditCleanDeliveryAsync(
        Dictionary<string, object> escrow, ReleaseEscrowResponse released, ILambdaContext context)
    {
        if (CleanDeliveryCredits == null)
        {
            return false;
        }

        var escrowId = GetString(escrow, "escrowId");
        try
        {
            if (CleanDeliveryCreditService.EscrowNotCleanReason(escrow) is { } escrowReason)
            {
                context.Logger.LogInformation(
                    $"{CleanDeliveryNotCreditedToken} escrowId={MoneyAlarmLog.LogId(escrowId)} reason={MoneyAlarmLog.LogId(escrowReason)}");
                return true;
            }

            var truckerId = GetStringOrNull(escrow, "truckerId");
            if (string.IsNullOrEmpty(truckerId) && PartySuspensionGate.HasTruckerLeg(escrow))
            {
                truckerId = (await _escrowService.ResolveTruckerIdAsync(escrow)).TruckerId;
            }

            var outcome = await CleanDeliveryCredits.CreditAsync(
                new CleanDeliveryTrade(
                    escrowId,
                    GetStringOrNull(escrow, "orderId"),
                    GetStringOrNull(escrow, "deliveryId"),
                    new[] { GetStringOrNull(escrow, "buyerId"), GetStringOrNull(escrow, "farmerId"), truckerId },
                    released.ReleasedAt),
                DateTime.UtcNow);

            return CleanDeliveryCreditService.LogOutcome(
                escrowId, outcome, context.Logger.LogInformation, context.Logger.LogError);
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"{CleanDeliveryCreditFailedToken} escrowId={MoneyAlarmLog.LogId(escrowId)} error={MoneyAlarmLog.LogId(ex.GetType().Name)}");
            return false;
        }
    }

    /// <summary>
    /// FUP-137: adds the escrow to the journal. A failed or refused add only logs: the release goes on. FUP-154:
    /// true when the escrow is in the journal.
    /// </summary>
    private async Task<bool> NoteCleanDeliveryPendingAsync(string escrowId, ILambdaContext context)
    {
        if (CleanDeliveryJournal == null)
        {
            return false;
        }

        try
        {
            if (!await CleanDeliveryJournal.AddAsync(escrowId))
            {
                context.Logger.LogWarning(
                    $"{CleanDeliveryJournalFailedToken} op=add escrowId={MoneyAlarmLog.LogId(escrowId)} error=journal_full");
                return false;
            }

            return true;
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"{CleanDeliveryJournalFailedToken} op=add escrowId={MoneyAlarmLog.LogId(escrowId)} error={MoneyAlarmLog.LogId(ex.GetType().Name)}");
            return false;
        }
    }

    /// <summary>FUP-137: removes the escrow from the journal. A failed remove only logs: the next run reads the row again.</summary>
    private async Task ClearCleanDeliveryPendingAsync(string escrowId, ILambdaContext context)
    {
        if (CleanDeliveryJournal == null)
        {
            return;
        }

        try
        {
            await CleanDeliveryJournal.RemoveAsync(escrowId);
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"{CleanDeliveryJournalFailedToken} op=remove escrowId={MoneyAlarmLog.LogId(escrowId)} error={MoneyAlarmLog.LogId(ex.GetType().Name)}");
        }
    }

    /// <summary>
    /// FUP-137: the crash recovery of the clean-delivery credit. Reads the journal (one GetItem) and, for each
    /// escrow an earlier run left there, its row (one consistent GetItem each, at most
    /// <see cref="CleanDeliveryRecoveryMaxRows"/> per run, a window that turns each hour, FUP-499):
    /// <list type="bullet">
    /// <item>released or completed: the credit is written through
    /// <see cref="CleanDeliveryCreditService.CreditReleasedAsync"/> (only a row the auto-release marked, with
    /// the same key as the first attempt, so nothing is credited twice), and the entry is cleared unless a
    /// write failed;</item>
    /// <item>waiting in the manual payout queue: cleared, the admin's close credits it;</item>
    /// <item>under a settlement lock with no queue entry: kept, a release is in flight or about to be parked;</item>
    /// <item>anything else (still escrowed after a refused release, refunded, disputed, held, gone): cleared,
    /// no release happened and a later auto-release notes it again.</item>
    /// </list>
    /// It moves no money and never throws: a failure only leaves the entry for the next run.
    /// </summary>
    private async Task RecoverCleanDeliveryCreditsAsync(ILambdaContext context)
    {
        if (CleanDeliveryJournal == null || CleanDeliveryCredits == null)
        {
            return;
        }

        IReadOnlyList<string> pending;
        try
        {
            pending = await CleanDeliveryJournal.ReadAsync();
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"{CleanDeliveryJournalFailedToken} op=read error={MoneyAlarmLog.LogId(ex.GetType().Name)}");
            return;
        }

        if (pending.Count == 0)
        {
            return;
        }

        int credited = 0, cleared = 0, kept = 0;
        foreach (var escrowId in CleanDeliveryRecoveryWindow(pending, CleanDeliveryRecoveryClock()))
        {
            try
            {
                var row = await _escrowRepo.GetByIdAsync(escrowId, consistentRead: true);
                var status = row != null ? GetStringOrNull(row, "status") : null;
                if (row != null && status is "released" or "completed")
                {
                    var outcome = await CleanDeliveryCredits.CreditReleasedAsync(
                        row, async escrow => (await _escrowService.ResolveTruckerIdAsync(escrow)).TruckerId, DateTime.UtcNow);
                    if (!CleanDeliveryCreditService.LogOutcome(
                            escrowId, outcome, context.Logger.LogInformation, context.Logger.LogError))
                    {
                        kept++;
                        continue;
                    }

                    credited += outcome.Credited.Count;
                }
                else if (row != null && !EscrowService.IsManualPayoutOpen(row)
                         && GetStringOrNull(row, SettlementLockFields.Lock) != null)
                {
                    kept++;
                    continue;
                }

                await ClearCleanDeliveryPendingAsync(escrowId, context);
                cleared++;
            }
            catch (Exception ex)
            {
                kept++;
                context.Logger.LogError(
                    $"{CleanDeliveryCreditFailedToken} escrowId={MoneyAlarmLog.LogId(escrowId)} error={MoneyAlarmLog.LogId(ex.GetType().Name)}");
            }
        }

        context.Logger.LogInformation(
            $"{CleanDeliveryRecoveredToken} pending={pending.Count} read={Math.Min(pending.Count, CleanDeliveryRecoveryMaxRows)} creditsWritten={credited} cleared={cleared} kept={kept}");
    }

    /// <summary>
    /// Auto-refund: query "escrowed" items where expiresAt has passed (7-day timeout).
    /// ESC-10: the query keeps unconfirmed, unlocked rows and pages through the whole partition. An
    /// /escrow/initiate escrow follows its delivery and order (<see cref="CheckInitiateRefundAsync"/>) and
    /// is never refunded while its goods move; order escrows follow their order (ESC-06).
    /// </summary>
    private async Task<int> AutoRefundAsync(ILambdaContext context)
    {
        var now = DateTime.UtcNow;
        var nowIso = now.ToString("o");

        // Query escrowed items with expiresAt <= now
        var sweep = new SweepRun("refund_query",
            new CronSweepQuery("escrowed", ExpiresAtBefore: nowIso, DeliveryConfirmed: false, ExcludeLocked: true),
            SweepSlice(RefundSweepUntil));

        var refundCount = 0;
        await foreach (var escrow in SweepRowsAsync(context, sweep))
        {
            // Per-item isolation: one failing refund must not abort the whole batch.
            try
            {
                // Skip items that have a confirmed delivery (those should be auto-released, not refunded)
                var deliveryConfirmedAt = GetStringOrNull(escrow, "deliveryConfirmedAt");
                if (!string.IsNullOrEmpty(deliveryConfirmedAt))
                {
                    continue;
                }

                // ESC-02: a refund already waiting in the manual payout queue is left to the admin.
                // Skipped before the delivery stamp and the order cancel and restock below, which
                // must not run again.
                if (EscrowService.IsManualPayoutOpen(escrow))
                {
                    NoteManualPayoutWaiting(context, GetString(escrow, "escrowId"), "auto-refund");
                    continue;
                }

                // ESC-05: a settlement holds this escrow: one in flight, or one the recovery step
                // just parked while this index copy still lacks the queue marker. Stamping the
                // delivery, cancelling the order or giving its stock back now would act on money
                // another settlement owns, and the refund would only 409 on the lock afterwards.
                if (GetStringOrNull(escrow, SettlementLockFields.Lock) != null)
                {
                    context.Logger.LogInformation(
                        $"ESCROW_SETTLEMENT_IN_FLIGHT_SKIPPED escrowId={MoneyAlarmLog.LogId(GetString(escrow, "escrowId"))} sweep=auto-refund");
                    continue;
                }

                sweep.CountRow();

                // ESC-05: the index copy can lag the base row (an admin release that just took the
                // lock, a queue write, a status move, a delivery confirmation). One strongly
                // consistent read decides before any side effect below.
                var baseRow = await _escrowRepo.GetByIdAsync(GetString(escrow, "escrowId"), consistentRead: true);
                var skipReason = AutoRefundSkipReason(baseRow);
                if (skipReason != null)
                {
                    context.Logger.LogInformation(
                        $"ESCROW_AUTO_REFUND_SKIPPED escrowId={MoneyAlarmLog.LogId(GetString(escrow, "escrowId"))} reason={skipReason}");
                    continue;
                }

                // ESC-10: an /escrow/initiate escrow (no source) pays for its delivery: never refunded
                // while its goods move, and a pending delivery is cancelled first.
                var isInitiateEscrow = !string.Equals(GetStringOrNull(escrow, "source"), "order", StringComparison.Ordinal);
                if (isInitiateEscrow && await CheckInitiateRefundAsync(baseRow!, now, context) != TradeCheck.Proceed)
                {
                    continue;
                }

                // Safety net: never refund a buyer whose delivery was actually
                // confirmed. If deliveryConfirmedAt was never stamped (e.g. the
                // inline stamp during confirmation failed transiently), verify the
                // delivery's real status. If it is "delivered", stamp the escrow now
                // so the auto-release cron pays the farmer, and skip the refund.
                // FUP-191: the linked delivery read here is kept for the order check below.
                Dictionary<string, object>? linkedDelivery = null;
                if (!isInitiateEscrow && _deliveryRepo != null
                    && GetStringOrNull(escrow, "deliveryId") is { Length: > 0 } linkedDeliveryId)
                {
                    linkedDelivery = await _deliveryRepo.GetByIdAsync(linkedDeliveryId);
                    if (await StampIfDeliveredAsync(escrow, linkedDelivery, context))
                    {
                        continue;
                    }
                }

                var escrowId = GetString(escrow, "escrowId");
                var escrowCreatedAt = GetString(escrow, "createdAt");

                // Order-funded escrows: the 7-day expiry started at FUNDING, so it can
                // lapse while the trade is legitimately still in flight (rural
                // logistics). Gate the refund on the order's real state; fail-safe
                // (skip, never refund blind) when the order can't be checked.
                var isOrderSourced = string.Equals(
                    GetStringOrNull(escrow, "source"), "order", StringComparison.Ordinal);
                var escrowOrderId = GetStringOrNull(escrow, "orderId");
                Dictionary<string, object>? fundedOrder = null;
                var refundedOrderWasFunded = false;
                if (isOrderSourced && !string.IsNullOrEmpty(escrowOrderId))
                {
                    if (_orderRepo == null)
                    {
                        context.Logger.LogWarning(
                            $"Order-funded escrow {MoneyAlarmLog.LogId(escrowId)} expired but ORDERS_TABLE is not "
                            + "wired — skipping refund (fail-safe).");
                        continue;
                    }

                    fundedOrder = await _orderRepo.GetByIdAsync(escrowOrderId);
                    var orderStatus = fundedOrder != null
                        ? GetStringOrNull(fundedOrder, "status") : null;

                    // FUP-66: the safety net above needs the escrow's deliveryId. An order escrow
                    // whose link to its delivery never landed is checked through the order's active
                    // delivery, so a confirmed delivery is stamped and never refunded here either.
                    // FUP-191: so is one still linked to a cancelled delivery (the one the safety net
                    // read) whose replacement it was never re-linked to.
                    var baseLinkedId = GetStringOrNull(baseRow!, "deliveryId");
                    if (fundedOrder != null
                        && (string.IsNullOrEmpty(baseLinkedId)
                            || (baseLinkedId == GetStringOrNull(escrow, "deliveryId") && IsCancelledDelivery(linkedDelivery)))
                        && await StampThroughActiveDeliveryAsync(baseRow!, fundedOrder, context))
                    {
                        continue;
                    }

                    if (orderStatus == null || !RefundableOrderStatuses.Contains(orderStatus))
                    {
                        // ESC-06: never held past funding + 21 days. Before the cap a live trade gets
                        // its expiry pushed (never past the cap); at the cap an admin decides.
                        var capAt = HoldCapAt(escrowCreatedAt);
                        if (capAt == null || now >= capAt.Value)
                        {
                            await EnterHoldCapQueueAsync(baseRow!, fundedOrder, escrowOrderId, now, capAt, context);
                            continue;
                        }

                        if (orderStatus != null && ProgressingOrderStatuses.Contains(orderStatus))
                        {
                            if (CommitmentsEnabled)
                            {
                                // ESC-16 (spec 4.5): the order deadlines own the trade's life now: every
                                // order exit that refunds schedules the refund itself (the expiry moves to
                                // that moment). So no rolling extension: the hold runs to the cap (T12) in
                                // one write, and the next look is the cap's admin queue. Conditional, so a
                                // refund scheduled since the read above keeps its expiry.
                                if (await _escrowRepo.TryExtendExpiryAsync(escrowId, escrowCreatedAt, capAt.Value.ToString("o")))
                                {
                                    context.Logger.LogInformation(
                                        $"{OrderEscrowHeldToCapToken} escrowId={MoneyAlarmLog.LogId(escrowId)} "
                                        + $"orderId={MoneyAlarmLog.LogId(escrowOrderId)} until={capAt.Value:o}");
                                }

                                continue;
                            }

                            // Trade is live: push the expiry forward and re-check next sweep. Conditional,
                            // so a refund scheduled since the read above keeps its expiry.
                            var extendTo = now.AddHours(OrderEscrowExpiryExtensionHours);
                            await _escrowRepo.TryExtendExpiryAsync(
                                escrowId, escrowCreatedAt, (extendTo < capAt.Value ? extendTo : capAt.Value).ToString("o"));
                            continue;
                        }

                        context.Logger.LogWarning(
                            $"Order-funded escrow {MoneyAlarmLog.LogId(escrowId)} expired but its order "
                            + $"{MoneyAlarmLog.LogId(escrowOrderId)} is '{MoneyAlarmLog.LogId(orderStatus ?? "missing")}', skipping "
                            + "refund; needs reconciliation.");
                        continue;
                    }

                    // FRD-03: the risk gate, before the stock repair, the order cancel, the restock and the
                    // refund. The hold is fenced on the order as read, like the cancel below, so a farmer's
                    // accept in between holds nothing and the next run pushes the expiry instead.
                    if (await HoldsSettlementAsync(baseRow!, "escrowed", EscrowHoldFields.ForRefund, "auto-refund",
                            FenceOn(fundedOrder!, orderStatus), context))
                    {
                        continue;
                    }

                    // ESC-06: a buyer's transport-failure cancel gives the stock back before the
                    // money (the sync cancel restores it best-effort; this repairs a restore that
                    // did not land). Fails closed like the dispute verdict's cancel-then-refund.
                    // FUP-211: so does a cancel that was the refund's own (escrow_refunded): an admin
                    // refund whose restore failed after its cancel armed the refund in the same write,
                    // a sweep refund that failed after this sweep's cancel, and (FUP-230) this sweep's
                    // own restore that failed right after its cancel.
                    if (orderStatus == "cancelled"
                        && GetStringOrNull(fundedOrder!, "cancelReason") is PickupDeadline.CancelReason
                            or BuyerCancelFee.CancelReason or EscrowRefundedCancelReason
                        && !await EnsureListingStockRestoredAsync(fundedOrder!, context))
                    {
                        continue;
                    }

                    // ESC-15: an order parked in awaiting_transport still holds the buyer's money and
                    // ends the same way when the buyer never decided.
                    refundedOrderWasFunded = orderStatus is "funded" or OrderCommitment.AwaitingTransportStatus;

                    // Cancel-then-refund: the version-CAS cancel fences out a
                    // farmer accepting in the read→refund window. On conflict,
                    // skip — the next sweep re-reads the order and (now
                    // 'accepted') pushes the expiry instead of refunding. If the
                    // refund below fails transiently, the order is already
                    // cancelled and the next sweep retries the refund (terminal
                    // orders stay refundable).
                    if (refundedOrderWasFunded && fundedOrder != null)
                    {
                        // FUP-53: the cancel and the refund arm on this escrow are one transaction, so
                        // a dispute cannot freeze the money between the cancel and the refund below.
                        if (!await TryCancelRefundedOrderAsync(fundedOrder, orderStatus, escrowId, escrowCreatedAt, context))
                        {
                            continue;
                        }

                        // SIM-13: the cancelled order's goods go back on the market. FUP-230: before the
                        // money, fail closed like the restore-first check above. A restore that fails
                        // leaves the refund armed by the cancel; the next run finds the order cancelled
                        // (escrow_refunded), restores first, then refunds.
                        var stockBack = await EnsureListingStockRestoredAsync(fundedOrder, context);

                        // FUP-123: and its quintals back on the trip. Best-effort, never blocks the refund,
                        // and runs even when the restore failed: the next run sees a cancelled order and
                        // does not come back here.
                        await TripBookingRelease.ReleaseAsync(_tripRepo, fundedOrder, context);
                        if (!stockBack)
                        {
                            continue;
                        }
                    }
                }
                else if (!isInitiateEscrow
                         && await HoldsSettlementAsync(baseRow!, "escrowed", EscrowHoldFields.ForRefund, "auto-refund", null, context))
                {
                    // FRD-03: the risk gate for an order escrow without an order id. An /escrow/initiate
                    // escrow passed it inside its delivery check, before its pending delivery was cancelled.
                    continue;
                }

                // Hourly-bucketed key allows safe re-drive after a crash; Telebirr dedupes on the
                // stable per-escrow ref (refund:{id}), so re-driving never double-refunds.
                var hourBucket = now.ToString("yyyyMMddHH");

                context.Logger.LogInformation($"Auto-refunding expired escrow {MoneyAlarmLog.LogId(escrowId)}.");

                // FUP-53: the arm of this sweep's own cancel is not an order exit's reason (a retry of
                // a refund that failed after the cancel keeps the expiry text).
                var scheduledReason = GetStringOrNull(escrow, "refundReason") is { } armedReason
                    && armedReason != ExpiredOrderRefundReason
                    ? armedReason
                    : null;
                var result = await _escrowService.RefundAsync(
                    new RefundEscrowRequest
                    {
                        EscrowId = escrowId,
                        Trigger = "delivery_timeout",
                        Reason = scheduledReason != null
                            ? $"Order escrow refund: {scheduledReason}."
                            : "Escrow expired: delivery not completed within 7 days.",
                        IdempotencyKey = $"system:{escrowId}:auto_refund:{hourBucket}"
                    },
                    authenticatedUserId: "system");

                if (result.IsSuccess)
                {
                    refundCount++;
                }
                else if (IsManualPayoutWaiting(result.Error))
                {
                    NoteManualPayoutWaiting(context, escrowId, "auto-refund");
                }
                else
                {
                    context.Logger.LogError(
                        $"Auto-refund failed for {MoneyAlarmLog.LogId(escrowId)}: {result.Error?.Code} - {MoneyAlarmLog.LogText(result.Error?.Message)}");
                }
            }
            catch (Exception ex)
            {
                context.Logger.LogError(
                    $"Auto-refund: unexpected error processing an escrow: [{ex.GetType().Name}]. Continuing batch.");
                // ESC-13: unknown when the exception escaped after the settlement lock (ESC-05).
                context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                    GetStringOrNull(escrow, "escrowId"), "auto_refund_exception",
                    MoneyAlarmLog.ExceptionOutcome(ex), ex.GetType().Name));
            }
        }

        return refundCount;
    }

    /// <summary>
    /// ESC-05 (O5): a sweep's status query. A failure skips that sweep for this run with a definite
    /// failure line (no gateway call happened), like the dispute query, so the sweeps after it
    /// still run.
    /// </summary>
    private static async Task<List<Dictionary<string, object>>> QuerySweepAsync(
        ILambdaContext context, string code, Func<Task<List<Dictionary<string, object>>>> query)
    {
        try
        {
            return await query() ?? new List<Dictionary<string, object>>();
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"Sweep query {code} failed [{ex.GetType().Name}]; skipping this sweep for this run.");
            context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                null, "sweep_failed", MoneyAlarmLog.OutcomeFailed, $"{code}:{ex.GetType().Name}"));
            return new List<Dictionary<string, object>>();
        }
    }

    /// <summary>
    /// ESC-05 recovery step: a settlement lock older than 15 minutes on an escrowed,
    /// dispute_resolved or (pre-1.9.0) disputed escrow that is not queued has no living owner,
    /// and the gateway may have been called under it. Each one is parked in the manual payout
    /// queue as <c>GATEWAY_OUTCOME_UNKNOWN</c> (<see cref="EscrowService.ParkStaleSettlementAsync"/>).
    /// Never calls the gateway and never releases a lock. A failed query logs a definite failure
    /// line; a failed park logs an unknown one (the lock stays and the next run tries again).
    /// </summary>
    private async Task<int> ParkStaleSettlementLocksAsync(ILambdaContext context)
    {
        var now = DateTime.UtcNow;
        var lockedBefore = (now - SettlementLockFields.StaleAfter).ToString("o");
        var parked = 0;
        foreach (var status in EscrowService.StaleLockStatuses)
        {
            var rows = await QuerySweepAsync(context, $"lock_recovery_query:{status}",
                () => _escrowRepo.QueryStaleSettlementLocksAsync(status, lockedBefore, StaleLockBatchSize));
            foreach (var row in rows)
            {
                try
                {
                    if (await _escrowService.ParkStaleSettlementAsync(row, now) == EscrowService.StaleSettlementOutcome.Parked)
                    {
                        parked++;
                        context.Logger.LogInformation(
                            $"ESCROW_STALE_LOCK_PARKED escrowId={MoneyAlarmLog.LogId(GetStringOrNull(row, "escrowId"))} status={status}");
                    }
                }
                catch (Exception ex)
                {
                    context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                        GetStringOrNull(row, "escrowId"), "stale_lock_recovery_failed",
                        MoneyAlarmLog.OutcomeUnknown, ex.GetType().Name));
                }
            }
        }

        return parked;
    }

    /// <summary>
    /// ESC-05: why the auto-refund sweep must leave this escrow alone, read from the base row (not
    /// the index copy), or null when it may go on: gone, no longer escrowed, an open manual payout,
    /// a settlement lock, or a delivery confirmed meanwhile (the release sweep pays it).
    /// </summary>
    private static string? AutoRefundSkipReason(Dictionary<string, object>? current)
    {
        if (current == null)
        {
            return "missing";
        }

        if (GetString(current, "status") != "escrowed")
        {
            return "status";
        }

        if (EscrowService.IsManualPayoutOpen(current))
        {
            return "queued";
        }

        if (GetStringOrNull(current, SettlementLockFields.Lock) != null)
        {
            return "locked";
        }

        return string.IsNullOrEmpty(GetStringOrNull(current, "deliveryConfirmedAt")) ? null : "confirmed";
    }

    /// <summary>ESC-02: 202 ESCROW_034 means the settlement sits in the manual payout queue.</summary>
    private static bool IsManualPayoutWaiting(EscrowResultError? error)
        => error != null && error.HttpStatus == 202 && error.Code == "ESCROW_034";

    /// <summary>ESC-10: the farmer payout gate blocked the release (<c>ESCROW_029</c>); the service audits it once per reason.</summary>
    private static bool IsPayoutBlocked(EscrowResultError? error) => error is { Code: "ESCROW_029" };

    /// <summary>ESC-10: a release the payout gate blocks waits for the farmer to verify: counted, logged at Information, not an error.</summary>
    private void NoteReleaseBlocked(ILambdaContext context, string escrowId, string sweep)
    {
        _releaseBlocked++;
        context.Logger.LogInformation($"ESCROW_RELEASE_BLOCKED escrowId={MoneyAlarmLog.LogId(escrowId)} code=ESCROW_029 sweep={sweep}");
    }

    /// <summary>
    /// Logged at Information with a stable token, never as an error: the gateway cannot pay
    /// out and the admin queue owns the settlement. No alarm counts it; the overdue report
    /// below feeds the alarm.
    /// </summary>
    private void NoteManualPayoutWaiting(ILambdaContext context, string escrowId, string sweep)
    {
        _manualPayoutsWaiting++;
        context.Logger.LogInformation($"ESCROW_MANUAL_PAYOUT_WAITING escrowId={MoneyAlarmLog.LogId(escrowId)} sweep={sweep}");
    }

    /// <summary>
    /// ESC-02 producer of the ESC-13 <c>MANUAL_PAYOUT_OVERDUE</c> alarm: one line per pending
    /// leg of every manual payout queued more than 24 hours ago, every hourly run (the
    /// metric filter sits on this Lambda's log group). The index is oldest first, so paging
    /// stops at the first younger row. An open row without a pending leg cannot close from
    /// the admin page, so it gets a line too. Never throws: a failed query logs a
    /// settlement-failure line instead, so the operator still hears about it.
    /// FUP-06: the first run that sees an entry overdue also logs <c>MANUAL_PAYOUT_NEWLY_OVERDUE</c> for
    /// each of those legs (see <see cref="IsNewlyOverdueAsync"/>), which a standing overdue alarm cannot mask.
    /// </summary>
    private async Task<(int Lines, int Newly)> ReportOverdueManualPayoutsAsync(ILambdaContext context)
    {
        var now = DateTime.UtcNow;
        var lines = 0;
        var newly = 0;
        try
        {
            Dictionary<string, Amazon.DynamoDBv2.Model.AttributeValue>? startKey = null;
            for (var page = 1; page <= ManualPayoutReportMaxPages; page++)
            {
                var (items, lastKey) = await _escrowRepo.QueryOpenManualPayoutsAsync(ManualPayoutReportPageSize, startKey);
                foreach (var item in items)
                {
                    var queuedAt = GetStringOrNull(item, ManualPayoutFields.QueuedAt);
                    var age = DateTime.TryParse(queuedAt, CultureInfo.InvariantCulture,
                        DateTimeStyles.RoundtripKind, out var queued)
                        ? now - queued.ToUniversalTime()
                        : MoneyAlarmLog.QueueAlarmAfter; // unreadable time: treat as overdue
                    if (age < MoneyAlarmLog.QueueAlarmAfter)
                    {
                        return (lines, newly);
                    }

                    var escrowId = GetStringOrNull(item, "escrowId");
                    var op = GetStringOrNull(item, ManualPayoutFields.Op) ?? "unknown";
                    var ageHours = (int)age.TotalHours;
                    var pending = ManualPayoutFields.AllLegs
                        .Where(leg => GetStringOrNull(item, ManualPayoutFields.StatusAttr(leg)) == ManualPayoutFields.LegPending)
                        .ToList();
                    List<string> legs = pending.Count > 0 ? pending : ["no_pending_leg"];
                    foreach (var leg in legs)
                    {
                        context.Logger.LogWarning(MoneyAlarmLog.ManualPayoutOverdue(escrowId, $"{op}:{leg}", ageHours));
                        lines++;
                    }

                    if (await IsNewlyOverdueAsync(item, escrowId, queuedAt, context))
                    {
                        foreach (var leg in legs)
                        {
                            context.Logger.LogWarning(MoneyAlarmLog.ManualPayoutNewlyOverdue(escrowId, $"{op}:{leg}", ageHours));
                            newly++;
                        }
                    }
                }

                if (lastKey == null)
                {
                    return (lines, newly);
                }

                startKey = lastKey;
            }

            context.Logger.LogWarning(
                $"Manual payout report stopped after {ManualPayoutReportMaxPages} pages; older entries may be unreported.");
        }
        catch (Exception ex)
        {
            context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                null, "sweep_failed", MoneyAlarmLog.OutcomeFailed, $"manual_payout_query:{ex.GetType().Name}"));
        }

        return (lines, newly);
    }

    /// <summary>
    /// FUP-06: true once per queue entry: when the row's <c>manualPayoutOverdueLoggedFor</c> is not its queue time
    /// and the conditional write that sets it lands (a false answer means an earlier run announced it, or the entry
    /// closed or was queued again since the read). A row the write cannot be keyed on, or a write that fails for
    /// another reason, announces anyway: the next run may announce it again, but a new overdue leg is never hidden.
    /// </summary>
    private async Task<bool> IsNewlyOverdueAsync(
        Dictionary<string, object> item, string? escrowId, string? queuedAt, ILambdaContext context)
    {
        if (queuedAt != null && GetStringOrNull(item, ManualPayoutFields.OverdueLoggedFor) == queuedAt)
        {
            return false;
        }

        var createdAt = GetStringOrNull(item, "createdAt");
        if (escrowId == null || createdAt == null || queuedAt == null)
        {
            return true; // an index row always carries all three
        }

        try
        {
            return await _escrowRepo.TryMarkManualPayoutOverdueLoggedAsync(escrowId, createdAt, queuedAt);
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"Manual payout report: the newly overdue marker of {MoneyAlarmLog.LogId(escrowId)} was not written: "
                + $"[{ex.GetType().Name}]. Announced anyway; the next run may announce it again.");
            return true;
        }
    }

    /// <summary>
    /// Cancel a stale-funded (or awaiting-transport) order BEFORE refunding its escrow. The version-CAS
    /// write doubles as the race fence: if the farmer accepted in the meantime,
    /// the version moved, the cancel conflicts, and the caller skips the refund
    /// (the next sweep re-reads the order and pushes the expiry instead).
    /// FUP-53: the cancel is one transaction with the refund arm on the escrow
    /// (<c>refundReason: delivery_timeout</c>, <c>expiresAt = now</c>), conditioned on the order's
    /// status as read and on the escrow still being a plain hold. A dispute that froze the money
    /// since the sweep read it refuses the cancel (nothing written, the next sweep decides again),
    /// and once the cancel landed no dispute can freeze the refund.
    /// Returns true only when the order is now cancelled.
    /// </summary>
    private async Task<bool> TryCancelRefundedOrderAsync(
        Dictionary<string, object> order, string orderStatus, string escrowId, string escrowCreatedAt, ILambdaContext context)
    {
        var orderId = GetString(order, "orderId");
        try
        {
            var version = 1;
            if (order.TryGetValue("version", out var vObj))
            {
                _ = int.TryParse(vObj?.ToString(), out version);
            }

            var now = DateTime.UtcNow.ToString("o");
            var write = await _orderRepo!.TryUpdateWithAsync(orderId, new Dictionary<string, object>
            {
                { "status", "cancelled" },
                { "cancelledAt", now },
                { "cancelReason", EscrowRefundedCancelReason }
            }, version, orderStatus, new[] { _escrowRepo.BuildRefundArm(escrowId, escrowCreatedAt, ExpiredOrderRefundReason, now) });

            if (write.Outcome == OrderLinkedWriteOutcome.LinkedItemRefused)
            {
                // Not a failure: a dispute, a settlement or a confirmation took the escrow since the read.
                context.Logger.LogInformation(
                    $"ESCROW_AUTO_REFUND_SKIPPED escrowId={MoneyAlarmLog.LogId(escrowId)} reason=escrow_changed");
                return false;
            }

            if (write.Outcome != OrderLinkedWriteOutcome.Written)
            {
                context.Logger.LogWarning(
                    $"ORDER_ESCROW_REFUND_ORDER_CANCEL_FAILED orderId={MoneyAlarmLog.LogId(orderId)}: "
                    + $"{write.Outcome}; refund deferred to the next sweep.");
                return false;
            }

            return true;
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"ORDER_ESCROW_REFUND_ORDER_CANCEL_FAILED orderId={MoneyAlarmLog.LogId(orderId)}: "
                + $"[{ex.GetType().Name}] — refund deferred to the next sweep.");
            return false;
        }
    }

    // ──────────────────────────────────────────────
    // ESC-06: 21-day hold cap and the admin stuck-order queue
    // ──────────────────────────────────────────────

    /// <summary>ESC-06: an order escrow is never extended past funding + 21 days.</summary>
    private static readonly TimeSpan HoldCap = TimeSpan.FromDays(21);

    /// <summary>ESC-06: page size and page cap of the hourly admin queue report.</summary>
    private const int AdminQueueReportPageSize = 50;
    private const int AdminQueueReportMaxPages = 20;

    /// <summary>
    /// ESC-06: the hold cap of an order escrow, whose <c>createdAt</c> is the funding time. Null when
    /// that cannot be read, which the caller treats as capped.
    /// </summary>
    private static DateTime? HoldCapAt(string createdAt)
        => ParseUtc(createdAt) is { } fundedAt ? fundedAt + HoldCap : null;

    /// <summary>
    /// ESC-06: an order escrow reached its hold cap while its order is not refundable (still moving,
    /// disputed, or anything else the sweep cannot settle), so an admin decides. The order enters the
    /// admin queue (<see cref="IOrderRepository.TryEnterAdminQueueAsync"/>, not versioned), with a
    /// transaction-audit row <c>admin_queue_entered</c> and an escrow-audit row <c>hold_cap_reached</c>
    /// keyed on the queue time (a repeat writes nothing). The escrow is stamped
    /// <c>holdCapReachedAt</c> LAST: the stamp takes it out of the sweep windows, so it is written only
    /// once the queue owns the order. A missing order has no row to queue: its escrow is not stamped,
    /// stays in the windows and logs <c>ADMIN_QUEUE_OVERDUE ... reason=order_missing</c> every run
    /// once the cap is 24 hours old. ESC-10: an /escrow/initiate escrow with an order comes here too;
    /// an order has one entry, so an escrow is stamped and audited only for an entry it owns
    /// (<c>adminQueueEscrowId</c>, else the order escrow's id). FUP-334: the stamp is one transaction with a
    /// check that the order's entry is still the one written or read (<see cref="IOrderRepository.BuildAdminQueueEntryCheck"/>):
    /// an entry removed in between (an admin's pickup re-open, a clear) leaves the escrow unstamped in the
    /// windows, and the next run decides again. That refusal, like an escrow that moved on since its read, logs
    /// <see cref="HoldCapStampSkippedToken"/> (info, no alarm). FUP-356: so does a stamp transaction cancelled by
    /// a conflicting write or throttling (<c>reason=transaction_cancelled</c>), which wrote nothing either.
    /// </summary>
    private async Task EnterHoldCapQueueAsync(
        Dictionary<string, object> escrow, Dictionary<string, object>? order, string orderId,
        DateTime now, DateTime? capAt, ILambdaContext context)
    {
        var escrowId = GetString(escrow, "escrowId");
        if (order == null)
        {
            var overdueFor = capAt == null ? MoneyAlarmLog.QueueAlarmAfter : now - capAt.Value;
            if (overdueFor >= MoneyAlarmLog.QueueAlarmAfter)
            {
                context.Logger.LogWarning(MoneyAlarmLog.AdminQueueOverdue(
                    orderId, AdminQueueFields.ReasonOrderMissing, (int)overdueFor.TotalHours));
                _adminQueueOverdue++;
                // FUP-466: keyed on the hold cap, so a standing admin-queue-overdue cannot mask it.
                if (await IsAdminQueueNewlyOverdueAsync(escrow, escrowId, capAt?.ToString("o"), context))
                {
                    context.Logger.LogWarning(MoneyAlarmLog.AdminQueueNewlyOverdue(
                        orderId, AdminQueueFields.ReasonOrderMissing, (int)overdueFor.TotalHours));
                    _adminQueueNewlyOverdue++;
                }
            }

            return;
        }

        var orderStatus = GetString(order, "status");
        string? queuedAt = now.ToString("o");
        // FUP-334: the entry the stamp waits on: the one written here, or the one read below.
        var orderCreatedAt = GetString(order, "createdAt");
        string? entryEscrowId = escrowId;
        if (await _orderRepo!.TryEnterAdminQueueAsync(
                orderId, AdminQueueFields.ReasonHoldCap, escrowId, queuedAt, orderStatus))
        {
            _adminQueueEntered++;
            await TransactionAuditWriter.EmitAsync(
                _transactionAuditRepo, context, orderId, "order", orderId,
                "admin_queue_entered", orderStatus, orderStatus, AuditContext.ForSystem(),
                metadata: $"reason={AdminQueueFields.ReasonHoldCap};escrowId={escrowId}");
            context.Logger.LogInformation(
                $"ORDER_ESCROW_HOLD_CAPPED orderId={MoneyAlarmLog.LogId(orderId)} escrowId={MoneyAlarmLog.LogId(escrowId)}");
        }
        else
        {
            // Queued by an earlier run (whose stamp below may not have landed), or the order moved on
            // since it was read: then the next run decides again.
            var current = await _orderRepo.GetByIdAsync(orderId, consistentRead: true);
            queuedAt = current == null ? null : GetStringOrNull(current, AdminQueueFields.QueuedAt);
            // ESC-10: one entry per order. An entry another escrow of the order owns does not stamp
            // this one, which would leave the sweep windows with no queue entry of its own.
            entryEscrowId = current == null ? null : GetStringOrNull(current, AdminQueueFields.EscrowId);
            if (queuedAt == null || (entryEscrowId ?? $"escrow-order-{orderId}") != escrowId)
            {
                return;
            }

            orderCreatedAt = GetString(current!, "createdAt");
        }

        await _auditRepo.AppendIfAbsentAsync(new Dictionary<string, object>
        {
            { "auditId", EscrowAuditRepository.DeterministicAuditId("hold_cap_reached", queuedAt) },
            { "escrowId", escrowId },
            { "action", "hold_cap_reached" },
            { "fromState", "escrowed" },
            { "toState", "escrowed" },
            { "actor", "system" },
            { "timestamp", queuedAt },
            { "metadata", $"orderId={orderId};reason={AdminQueueFields.ReasonHoldCap}" }
        });

        if (GetStringOrNull(escrow, AdminQueueFields.HoldCapReachedAt) == null)
        {
            EscrowLinkedWriteOutcome stamp;
            try
            {
                stamp = await _escrowRepo.TryUpdateStatusWithAsync(escrowId, GetString(escrow, "createdAt"), "escrowed", "escrowed",
                    new Dictionary<string, object> { { AdminQueueFields.HoldCapReachedAt, queuedAt } },
                    new[] { _orderRepo.BuildAdminQueueEntryCheck(orderId, orderCreatedAt, queuedAt, entryEscrowId) });
            }
            catch (TransactionCanceledException ex) when (IsTransientCancel(ex))
            {
                // FUP-356: a conflicting write on the order or the escrow, or throttling, cancelled the
                // transaction: nothing was written and no money moved, so this is no settlement failure (the
                // refund sweep's catch logged it as auto_refund_exception). The next run repeats the step; a
                // stamp that keeps failing stays covered by the entry's ADMIN_QUEUE_OVERDUE after 24 hours.
                context.Logger.LogInformation(
                    $"{HoldCapStampSkippedToken} escrowId={MoneyAlarmLog.LogId(escrowId)} orderId={MoneyAlarmLog.LogId(orderId)} "
                    + $"reason=transaction_cancelled codes={CancelCodes(ex)}; the next run decides again.");
                return;
            }

            if (stamp != EscrowLinkedWriteOutcome.Written)
            {
                // Not a failure: nothing was written and the escrow stays in the sweep windows. The next run
                // reads the order and the escrow again: an order no longer queued gets its own hold_cap entry,
                // and the stamp waits on that one.
                var reason = stamp == EscrowLinkedWriteOutcome.LinkedItemRefused ? "queue_entry_changed" : "escrow_changed";
                context.Logger.LogInformation(
                    $"{HoldCapStampSkippedToken} escrowId={MoneyAlarmLog.LogId(escrowId)} orderId={MoneyAlarmLog.LogId(orderId)} "
                    + $"reason={reason}; the next run decides again.");
            }
        }
    }

    /// <summary>
    /// FUP-356: a transaction cancelled only because another write held one of its rows or DynamoDB throttled
    /// it (nothing written, the next run repeats it). Any other reason (a validation error) is a bug, which
    /// escapes to the sweep's failure line.
    /// </summary>
    private static bool IsTransientCancel(TransactionCanceledException ex)
        => ex.CancellationReasons is { Count: > 0 } reasons
           && reasons.Any(r => r?.Code is "TransactionConflict" or "ThrottlingError" or "ProvisionedThroughputExceeded")
           && reasons.All(r => r?.Code is null or "None" or "TransactionConflict" or "ThrottlingError" or "ProvisionedThroughputExceeded");

    /// <summary>The cancellation codes of a transaction, comma separated, for the log line (DynamoDB's own words).</summary>
    private static string CancelCodes(TransactionCanceledException ex)
        => string.Join(",", (ex.CancellationReasons ?? new List<CancellationReason>())
            .Select(r => r?.Code is { Length: > 0 } code ? code : "None"));

    /// <summary>
    /// ESC-06: before the refund of a buyer's transport-failure cancel (FUP-211: or of an
    /// <c>escrow_refunded</c> cancel; FUP-230: also right after this sweep's own cancel), make sure the
    /// cancelled order's
    /// quintals are back on its listing (idempotent per order). The dispute verdict's rules: nothing to
    /// give back (no listing, a quantity that is not positive) or a listing that is gone counts as
    /// done; a restore that keeps conflicting or throws logs <c>ORDER_STOCK_RESTORE_FAILED</c> and
    /// blocks this run's refund, and the next run retries. Without a crops table there is nothing to
    /// check, and the refund goes ahead.
    /// </summary>
    private async Task<bool> EnsureListingStockRestoredAsync(Dictionary<string, object> order, ILambdaContext context)
    {
        var orderId = GetString(order, "orderId");
        var listingId = GetStringOrNull(order, "listingId");
        var quintals = double.TryParse(GetStringOrNull(order, "quantity"), NumberStyles.Any,
            CultureInfo.InvariantCulture, out var kg) ? kg / 100.0 : 0.0;
        if (_cropRepo == null || string.IsNullOrEmpty(listingId) || quintals <= 0)
        {
            return true;
        }

        string reason;
        try
        {
            var result = await _cropRepo.RestoreStockAsync(listingId, orderId, quintals);
            if (result == StockRestoreResult.Restored)
            {
                context.Logger.LogInformation(
                    $"Listing {MoneyAlarmLog.LogId(listingId)}: +{quintals.ToString(CultureInfo.InvariantCulture)} quintals restored "
                    + $"(order {MoneyAlarmLog.LogId(orderId)} cancelled, before its refund)");
            }

            if (result is StockRestoreResult.Restored or StockRestoreResult.AlreadyRestored or StockRestoreResult.ListingNotFound)
            {
                return true;
            }

            reason = "restock:conflict";
        }
        catch (Exception ex)
        {
            reason = $"restock:[{ex.GetType().Name}]";
        }

        context.Logger.LogWarning(
            $"ORDER_STOCK_RESTORE_FAILED orderId={MoneyAlarmLog.LogId(orderId)} listingId={MoneyAlarmLog.LogId(listingId)} "
            + $"reason={MoneyAlarmLog.LogText(reason)}; refund deferred to the next sweep.");
        return false;
    }

    /// <summary>What <see cref="ReviewAdminQueueEntryAsync"/> did with one admin queue entry.</summary>
    private enum AdminQueueReview
    {
        Waiting,
        Overdue,
        Cleared
    }

    /// <summary>
    /// ESC-06 producer of the ESC-13 <c>ADMIN_QUEUE_OVERDUE</c> alarm, and the owner of the queued
    /// orders: their capped escrows are out of the sweep windows. Every hourly run reads each entry
    /// (oldest first, pages of 50, at most 20 pages) and decides it with
    /// <see cref="ReviewAdminQueueEntryAsync"/>. Never throws: a failed query logs a definite
    /// settlement-failure line (<c>admin_queue_query</c>); an entry that cannot be reviewed is never
    /// cleared, and logs the overdue line once it is 24 hours old.
    /// </summary>
    private async Task<(int Overdue, int Cleared)> ReportAdminQueueAsync(ILambdaContext context)
    {
        if (_orderRepo == null)
        {
            return (0, 0);
        }

        var now = DateTime.UtcNow;
        var overdue = 0;
        var cleared = 0;
        try
        {
            Dictionary<string, Amazon.DynamoDBv2.Model.AttributeValue>? startKey = null;
            for (var page = 1; page <= AdminQueueReportMaxPages; page++)
            {
                var (items, lastKey) = await _orderRepo.QueryAdminQueueAsync(AdminQueueReportPageSize, startKey);
                foreach (var item in items)
                {
                    AdminQueueReview review;
                    try
                    {
                        review = await ReviewAdminQueueEntryAsync(item, now, context);
                    }
                    catch (Exception ex)
                    {
                        context.Logger.LogWarning(
                            $"Admin queue entry {MoneyAlarmLog.LogId(GetStringOrNull(item, "orderId"))} could not be reviewed: [{ex.GetType().Name}]");
                        review = await LogIfOverdueAsync(
                            item, ParseUtc(GetStringOrNull(item, AdminQueueFields.QueuedAt)), null, now, context);
                    }

                    if (review == AdminQueueReview.Overdue)
                    {
                        overdue++;
                    }
                    else if (review == AdminQueueReview.Cleared)
                    {
                        cleared++;
                    }
                }

                if (lastKey == null)
                {
                    return (overdue, cleared);
                }

                startKey = lastKey;
            }

            context.Logger.LogWarning(
                $"Admin queue report stopped after {AdminQueueReportMaxPages} pages; newer entries may be unreported.");
        }
        catch (Exception ex)
        {
            context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                null, "sweep_failed", MoneyAlarmLog.OutcomeFailed, $"admin_queue_query:{ex.GetType().Name}"));
        }

        return (overdue, cleared);
    }

    /// <summary>
    /// ESC-06: one admin queue entry, read with its escrow, both strongly consistent.
    /// - Cleared only on escrow evidence: the escrow is gone or no longer <c>escrowed</c>, waits in
    ///   the manual payout queue, or has a confirmed delivery (the release sweep pays it). Never on
    ///   the order status alone.
    /// - Re-armed when the order ended without its exit: a <c>cancelled</c> or <c>rejected</c> order
    ///   whose escrow has no refund scheduled gets one (the refund sweep then sees the escrow again);
    ///   otherwise an escrow linked to a delivery that is <c>delivered</c> gets the stamp repair,
    ///   whatever the order status says (it can lag the delivery).
    /// - Otherwise, with no refund on its way, the entry logs one <c>ADMIN_QUEUE_OVERDUE</c> line once
    ///   it has been due for 24 hours. It is due from its queue time, or from the order's
    ///   <c>pickupDeadlineAt</c> when the order is still <c>accepted</c> and that is later (a trip that
    ///   departs after day 21 is not overdue yet).
    /// </summary>
    private async Task<AdminQueueReview> ReviewAdminQueueEntryAsync(
        Dictionary<string, object> item, DateTime now, ILambdaContext context)
    {
        var orderId = GetString(item, "orderId");
        var queuedAt = GetStringOrNull(item, AdminQueueFields.QueuedAt);
        var escrowId = QueueEntryEscrowId(item);
        var escrow = await _escrowRepo.GetByIdAsync(escrowId, consistentRead: true);

        if (escrow == null
            || GetString(escrow, "status") != "escrowed"
            || EscrowService.IsManualPayoutOpen(escrow)
            || !string.IsNullOrEmpty(GetStringOrNull(escrow, "deliveryConfirmedAt")))
        {
            if (queuedAt == null || !await _orderRepo!.TryLeaveAdminQueueAsync(orderId, queuedAt))
            {
                return AdminQueueReview.Waiting;
            }

            await TransactionAuditWriter.EmitAsync(
                _transactionAuditRepo, context, orderId, "order", orderId,
                "admin_queue_cleared", null, null, AuditContext.ForSystem(),
                metadata: $"reason={GetStringOrNull(item, AdminQueueFields.Reason)};escrowStatus={(escrow == null ? "missing" : GetString(escrow, "status"))}");
            context.Logger.LogInformation(
                $"Admin queue entry for order {MoneyAlarmLog.LogId(orderId)} cleared: escrow {MoneyAlarmLog.LogId(escrowId)} moved on.");
            return AdminQueueReview.Cleared;
        }

        var order = await _orderRepo!.GetByIdAsync(orderId, consistentRead: true);
        var orderStatus = order == null ? null : GetStringOrNull(order, "status");
        var exitArmed = !string.IsNullOrEmpty(GetStringOrNull(escrow, "refundReason"));
        if (!exitArmed && orderStatus is "cancelled" or "rejected")
        {
            exitArmed = await _escrowService.ScheduleRefundForOrderAsync(orderId, $"order_{orderStatus}", "system");
            context.Logger.LogInformation(
                $"Admin queue entry for order {MoneyAlarmLog.LogId(orderId)}: refund {(exitArmed ? "scheduled" : "not scheduled")} "
                + $"for its {orderStatus} order.");
        }
        else if (!exitArmed)
        {
            // The order status can lag its delivery: a delivery that is delivered (the escrow's, or
            // for an unlinked order escrow the order's active one, FUP-66, and for one still linked to
            // a cancelled delivery its replacement, FUP-191) gets the escrow stamped, so the release
            // sweep sees it again.
            exitArmed = await IsDeliveryConfirmedAndStampAsync(escrow, context, order);
        }

        if (exitArmed)
        {
            return AdminQueueReview.Waiting;
        }

        var dueAt = ParseUtc(queuedAt);
        if (dueAt != null && orderStatus == "accepted"
            && PickupDeadline.TryParse(GetStringOrNull(order!, PickupDeadline.Field), out var pickupBy)
            && pickupBy > dueAt.Value)
        {
            dueAt = pickupBy;
        }

        return await LogIfOverdueAsync(item, dueAt, escrow, now, context);
    }

    /// <summary>The escrow an admin queue entry is about: its <c>adminQueueEscrowId</c>, else the order's own escrow.</summary>
    private static string QueueEntryEscrowId(Dictionary<string, object> item)
        => GetStringOrNull(item, AdminQueueFields.EscrowId) ?? $"escrow-order-{GetString(item, "orderId")}";

    /// <summary>
    /// ESC-06: log <c>ADMIN_QUEUE_OVERDUE</c> for an entry due since <paramref name="dueAt"/> once that is
    /// 24 hours ago; <c>ageHours</c> counts whole hours since it became due. An unreadable time counts
    /// as overdue. FUP-466: the first run that reports the entry overdue from this due time also logs
    /// <c>ADMIN_QUEUE_NEWLY_OVERDUE</c>, keyed on <paramref name="dueAt"/> in round-trip form, so an entry whose pickup
    /// deadline moved (an admin's pickup reopen) and that goes overdue again is announced again; the raw
    /// <c>adminQueuedAt</c> when no due time could be read. The marker is on the entry's escrow
    /// (<paramref name="escrow"/> as the review read it, or null when the review failed).
    /// </summary>
    private async Task<AdminQueueReview> LogIfOverdueAsync(
        Dictionary<string, object> item, DateTime? dueAt, Dictionary<string, object>? escrow, DateTime now,
        ILambdaContext context)
    {
        var dueFor = dueAt == null ? MoneyAlarmLog.QueueAlarmAfter : now - dueAt.Value;
        if (dueFor < MoneyAlarmLog.QueueAlarmAfter)
        {
            return AdminQueueReview.Waiting;
        }

        var orderId = GetStringOrNull(item, "orderId");
        var reason = GetStringOrNull(item, AdminQueueFields.Reason);
        context.Logger.LogWarning(MoneyAlarmLog.AdminQueueOverdue(orderId, reason, (int)dueFor.TotalHours));
        var since = dueAt?.ToString("o", CultureInfo.InvariantCulture) ?? GetStringOrNull(item, AdminQueueFields.QueuedAt);
        if (await IsAdminQueueNewlyOverdueAsync(escrow, QueueEntryEscrowId(item), since, context))
        {
            context.Logger.LogWarning(MoneyAlarmLog.AdminQueueNewlyOverdue(orderId, reason, (int)dueFor.TotalHours));
            _adminQueueNewlyOverdue++;
        }

        return AdminQueueReview.Overdue;
    }

    /// <summary>
    /// FUP-466: true once per escrow and since-time (a queue entry's due time, or the hold cap of an order-less
    /// capped escrow), with the rules of <see cref="IsNewlyOverdueAsync"/>: a marker that already names it
    /// answers false without a write; otherwise the conditional write on the escrow row decides (false: another run
    /// marked it, or the escrow moved on). The marker is on the escrow row, never on the order row: the parties read
    /// the order and two streams watch it. A since-time that cannot be read, an escrow that cannot be found, or a
    /// write that fails for another reason announces anyway (the next run may announce it again).
    /// <paramref name="escrow"/> null (the review failed) reads the escrow first.
    /// </summary>
    private async Task<bool> IsAdminQueueNewlyOverdueAsync(
        Dictionary<string, object>? escrow, string escrowId, string? since, ILambdaContext context)
    {
        if (since == null)
        {
            return true;
        }

        if (escrow != null && GetStringOrNull(escrow, AdminQueueFields.OverdueLoggedFor) == since)
        {
            return false;
        }

        return await MarkNewlyOverdueAsync(async () =>
        {
            var row = escrow ?? await _escrowRepo.GetByIdAsync(escrowId, consistentRead: true);
            var createdAt = row == null ? null : GetStringOrNull(row, "createdAt");
            if (createdAt == null)
            {
                return true; // no row to mark
            }

            return GetStringOrNull(row!, AdminQueueFields.OverdueLoggedFor) != since
                   && await _escrowRepo.TryMarkAdminQueueOverdueLoggedAsync(escrowId, createdAt, since);
        }, "Admin queue report", escrowId, context);
    }

    /// <summary>
    /// Crash-recovery sweep: query escrows stuck in "released" state and complete them.
    ///
    /// EscrowService.ReleaseAsync performs two sequential DynamoDB writes:
    ///   1. escrowed/disputed → released  (Telebirr ReleaseFunds succeeded)
    ///   2. released → completed
    ///
    /// If Lambda crashes between the two writes the escrow is permanently stuck in "released".
    /// Money has already moved at this point so no Telebirr call is required — we only need
    /// to write the final status and append an audit entry. ESC-04: a released escrow whose
    /// trucker leg is still owed is not stuck: the query leaves it to the trucker retry, and the
    /// repository refuses to complete it.
    ///
    /// FUP-65: a row released less than <see cref="ReleasedRecoveryGrace"/> ago is left alone this run:
    /// the release that wrote it normally completes it itself within seconds, and completing it here
    /// only races that write. A row without a readable <c>releasedAt</c> is completed as before. A
    /// lost race (the release completed it between the query and the write) is not a failure.
    /// </summary>
    private async Task<int> CompleteReleasedAsync(ILambdaContext context)
    {
        var nowUtc = DateTime.UtcNow;
        var now = nowUtc.ToString("o");
        var escrows = await QuerySweepAsync(context, "complete_query",
            () => _escrowRepo.QueryByStatusForCronAsync("released"));

        var completedCount = 0;
        foreach (var escrow in escrows)
        {
            var escrowId = GetString(escrow, "escrowId");
            var createdAt = GetString(escrow, "createdAt");

            if (ParseUtc(GetStringOrNull(escrow, "releasedAt")) is { } releasedAt
                && nowUtc - releasedAt < ReleasedRecoveryGrace)
            {
                context.Logger.LogInformation(
                    $"Crash-recovery: 'released' escrow {MoneyAlarmLog.LogId(escrowId)} is younger than the grace, left to its release this run.");
                continue;
            }

            context.Logger.LogInformation(
                $"Crash-recovery: completing stuck 'released' escrow {MoneyAlarmLog.LogId(escrowId)}.");

            try
            {
                await _escrowRepo.UpdateStatusAsync(escrowId, createdAt, "completed", "released",
                    new Dictionary<string, object> { { "completedAt", now } });

                // Keyed on completedAt like the escrow service's complete row (ESC-02), so a
                // manual payout replay that re-ensures it never writes a second one.
                await _auditRepo.AppendIfAbsentAsync(new Dictionary<string, object>
                {
                    { "auditId", EscrowAuditRepository.DeterministicAuditId("complete", now) },
                    { "escrowId", escrowId },
                    { "action", "complete" },
                    { "fromState", "released" },
                    { "toState", "completed" },
                    { "actor", "system" },
                    { "timestamp", now },
                    { "metadata", "crash_recovery" }
                });

                completedCount++;

                // ESC-09: every leg is paid now, so the order is settled.
                await _escrowService.FollowMoneyAsync(escrowId, "crash_recovery", context);
            }
            catch (ConditionalCheckFailedException)
            {
                // FUP-65: its own release (or a manual close) completed it since the query, or a leg
                // is owed again: the row's writer owns it, nothing is stuck.
                context.Logger.LogInformation(
                    $"Crash-recovery: 'released' escrow {MoneyAlarmLog.LogId(escrowId)} moved on before the write, skipped.");
            }
            catch (Exception ex)
            {
                context.Logger.LogError(
                    $"Crash-recovery: failed to complete 'released' escrow {MoneyAlarmLog.LogId(escrowId)}: [{ex.GetType().Name}]");
            }
        }

        return completedCount;
    }

    /// <summary>
    /// FUP-65: how long the crash recovery leaves a fresh <c>released</c> row to the release that wrote
    /// it (far above any release's remaining run time, far below the hourly schedule).
    /// </summary>
    internal TimeSpan ReleasedRecoveryGrace { get; init; } = TimeSpan.FromMinutes(2);

    /// <summary>
    /// ESC-20: the ledger sweep (escrow-protocol.md 2.2.0, P.6), every 15 minutes: open rows due now, oldest
    /// first, within a 4 minute slice of the run. A <c>pending</c> row is called, a <c>sent</c> row (or one
    /// whose caller died after stamping it) is checked with the gateway first, a <c>failed</c> row is retried
    /// with the same reference; then the overdue lines.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleLedgerSweepAsync(ILambdaContext context)
    {
        var slice = _runBudget.Slice(LedgerSweepSlice, CronRunBudget.DefaultReserve);
        var counts = await _escrowService.SweepLedgerAsync(() => slice.MayStartRow(context), context);
        if (counts.Truncated)
        {
            context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                null, "sweep_truncated", MoneyAlarmLog.OutcomeFailed, $"ledger_sweep:{slice.StopReason ?? "time"}"));
        }

        await CreditLedgerReleasesAsync(counts.FarmerReleases, context);

        var summary = new Dictionary<string, string>
        {
            { "action", "ledger_sweep" },
            { "seen", counts.Seen.ToString() },
            { "done", counts.Done.ToString() },
            { "sent", counts.Sent.ToString() },
            { "failed", counts.Failed.ToString() },
            { "manual", counts.Manual.ToString() },
            { "blocked", counts.Blocked.ToString() },
            { "skipped", counts.Skipped.ToString() },
            { "overdue", counts.Overdue.ToString() },
            { "newlyOverdue", counts.NewlyOverdue.ToString() },
            { "manualOverdue", counts.ManualOverdue.ToString() },
            { "manualNewlyOverdue", counts.ManualNewlyOverdue.ToString() },
            { "invariantFailures", counts.Invariant.ToString() },
            { "truncated", counts.Truncated ? "true" : "false" },
            { "completedAt", DateTime.UtcNow.ToString("o") }
        };
        context.Logger.LogInformation(
            $"Ledger sweep complete: {counts.Seen} rows seen, {counts.Done} done, {counts.Sent} sent, {counts.Failed} failed, "
            + $"{counts.Manual} manual, {counts.Blocked} blocked, {counts.Skipped} skipped, {counts.Overdue} overdue "
            + $"({counts.NewlyOverdue} newly), "
            + $"{counts.ManualOverdue} manual overdue ({counts.ManualNewlyOverdue} newly), {counts.Invariant} invariant failures.");

        return new APIGatewayProxyResponse
        {
            StatusCode = counts.QueryFailed ? 500 : 200,
            Body = JsonSerializer.Serialize(summary, AppJsonContext.Default.DictionaryStringString),
            Headers = new Dictionary<string, string> { { "Content-Type", "application/json" } }
        };
    }

    /// <summary>ESC-20: how long the ledger sweep may run (the escrow-cron Lambda has 5 minutes).</summary>
    internal TimeSpan LedgerSweepSlice { get; init; } = TimeSpan.FromMinutes(4);

    /// <summary>
    /// FUP-154: the time a ledger sweep run keeps for the credits after it. With less left, an escrow goes into the
    /// journal (one write) instead, and the next hourly run's recovery credits it. Tests set it.
    /// </summary>
    internal TimeSpan LedgerCreditReserve { get; init; } = TimeSpan.FromSeconds(10);

    /// <summary>FUP-154: the summary line of the credits after a ledger sweep (not alarmed, like the other credit lines).</summary>
    internal const string LedgerCreditsToken = "CLEAN_DELIVERY_LEDGER_CREDITS";

    /// <summary>
    /// FUP-154 (fraud-detection-architecture.md section 20): the clean-delivery credit of a ledger release whose
    /// <c>release#farmer</c> row this sweep finished. The release call itself could not pay it (the gateway answered
    /// retrying or unknown), so the hourly run did not credit, and its recovery clears the journal entry of an
    /// escrow it still finds unreleased. The sweep wrote <c>releasedAt</c>, so the row is read again here (strongly
    /// consistent) and credited through <see cref="CleanDeliveryCreditService.CreditReleasedAsync"/>: only a release
    /// the auto-release decided (<c>releaseOrigin</c>), only a clean trade, keyed by the stored <c>releasedAt</c>,
    /// so this step, a later sweep and the recovery write each party's row once between them. A credit that fails,
    /// or that the run has no time left for, goes into the journal for the next hourly run. Moves no money and
    /// never throws.
    /// </summary>
    private async Task CreditLedgerReleasesAsync(IReadOnlyList<string> escrowIds, ILambdaContext context)
    {
        if (CleanDeliveryCredits == null || escrowIds.Count == 0)
        {
            return;
        }

        int credited = 0, journaled = 0;
        foreach (var escrowId in escrowIds)
        {
            if (CronRunBudget.IsLambdaTimeLow(context, LedgerCreditReserve))
            {
                journaled += await NoteCleanDeliveryPendingAsync(escrowId, context) ? 1 : 0;
                continue;
            }

            try
            {
                var row = await _escrowRepo.GetByIdAsync(escrowId, consistentRead: true);
                if (row == null)
                {
                    continue;
                }

                var outcome = await CleanDeliveryCredits.CreditReleasedAsync(
                    row, async escrow => (await _escrowService.ResolveTruckerIdAsync(escrow)).TruckerId, DateTime.UtcNow);
                // A release an admin or a verdict decided is the normal case here, not a line worth logging.
                if (outcome.NotCleanReason == CleanDeliveryCreditService.NotCleanNotAutoRelease)
                {
                    continue;
                }

                var settled = CleanDeliveryCreditService.LogOutcome(
                    escrowId, outcome, context.Logger.LogInformation, context.Logger.LogError);
                credited += outcome.Credited.Count;
                if (!settled)
                {
                    // A party's write failed: the recovery writes only what is missing, under the same key.
                    journaled += await NoteCleanDeliveryPendingAsync(escrowId, context) ? 1 : 0;
                }
            }
            catch (Exception ex)
            {
                context.Logger.LogError(
                    $"{CleanDeliveryCreditFailedToken} escrowId={MoneyAlarmLog.LogId(escrowId)} error={MoneyAlarmLog.LogId(ex.GetType().Name)}");
                journaled += await NoteCleanDeliveryPendingAsync(escrowId, context) ? 1 : 0;
            }
        }

        context.Logger.LogInformation(
            $"{LedgerCreditsToken} releases={escrowIds.Count} creditsWritten={credited} journaled={journaled}");
    }

    private const string ExpectedActions =
        "auto_release_and_refund, reconciliation, park_legacy_trucker_legs, ledger_sweep, backfill_payout_references, "
        + OrderPaymentReconciler.Action;

    /// <summary>
    /// FUP-37: the queryOrder reconciliation of live order checkouts (<see cref="OrderPaymentReconciler"/>).
    /// A gateway with no hosted checkout (the mock) has no checkout to ask about, so nothing is queried.
    /// 500 when the payment_submitted orders could not be read: the order cron keeps waiting on the
    /// orders that need a verdict, and its overdue line pages if that lasts.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleOrderPaymentReconcileAsync(ILambdaContext context)
    {
        if (!_telebirrGateway.SupportsHostedCheckout)
        {
            context.Logger.LogInformation("Order payment reconcile: this gateway opens no Telebirr checkout; nothing to ask.");
            return SummaryResponse(200, new Dictionary<string, string>
            {
                { "action", OrderPaymentReconciler.Action }, { "skipped", "no_hosted_checkout" }
            });
        }

        if (PaymentReconciler == null)
        {
            context.Logger.LogError("ORDER_PAYMENT_RECONCILE_UNCONFIGURED: the orders table is not wired to escrow-cron.");
            return LambdaResponse.Error(503, "ESCROW_CRON_ERROR", "Order payment reconciliation is not configured.");
        }

        var slice = _runBudget.Slice(PaymentReconcileSlice, CronRunBudget.DefaultReserve);
        var counts = await PaymentReconciler.RunAsync(() => slice.MayStartRow(context), context);
        return SummaryResponse(counts.QueryFailed ? 500 : 200, new Dictionary<string, string>
        {
            { "action", OrderPaymentReconciler.Action },
            { "seen", counts.Seen.ToString(CultureInfo.InvariantCulture) },
            { "queries", counts.Queries.ToString(CultureInfo.InvariantCulture) },
            { "paid", counts.Paid.ToString(CultureInfo.InvariantCulture) },
            { "notPaid", counts.NotPaid.ToString(CultureInfo.InvariantCulture) },
            { "unresolved", counts.Unresolved.ToString(CultureInfo.InvariantCulture) },
            { "gaveUp", counts.GaveUp.ToString(CultureInfo.InvariantCulture) },
            { "slotsClosed", counts.SlotsClosed.ToString(CultureInfo.InvariantCulture) },
            { "errors", counts.Errors.ToString(CultureInfo.InvariantCulture) },
            { "truncated", counts.Truncated ? "true" : "false" },
            { "completedAt", DateTime.UtcNow.ToString("o") }
        });
    }

    private static APIGatewayProxyResponse SummaryResponse(int status, Dictionary<string, string> summary) => new()
    {
        StatusCode = status,
        Body = JsonSerializer.Serialize(summary, AppJsonContext.Default.DictionaryStringString),
        Headers = new Dictionary<string, string> { { "Content-Type", "application/json" } }
    };

    /// <summary>What the ledger transport retry did this run (ESC-20, F2).</summary>
    private sealed class LedgerTransportCounts
    {
        public int Decided { get; set; }
        public int Blocked { get; set; }
        public int Overdue { get; set; }

        /// <summary>FUP-436: transport legs announced overdue for the first time on this run.</summary>
        public int NewlyOverdue { get; set; }
    }

    /// <summary>
    /// ESC-20 (F2): ledger escrows whose crop leg is decided while the transport leg is still held, because
    /// the trucker failed the identity gate at the release. Each is retried once the gate passes (the
    /// trucker row is decided and called); the block is recorded once per reason. Replaces the 1.x trucker
    /// retry for ledger escrows. At most <see cref="TruckerRetryMaxRows"/> rows a run. A transport leg still
    /// blocked more than 24 hours after the farmer was paid (<c>releasedAt</c>) logs the 1.x
    /// <c>TRUCKER_PAYOUT_OVERDUE</c> line every run (alarm <c>trucker-payouts-overdue</c>): no ledger row exists
    /// for it, so <c>LEDGER_ROW_OVERDUE</c> cannot. The read starts from the oldest row every run (no cursor;
    /// blocked rows at the head can hold back newer ones past the cap, a follow-up). FUP-436: the first run that
    /// reports a leg overdue also logs <c>TRUCKER_PAYOUT_NEWLY_OVERDUE</c> (see <see cref="IsTransportLegNewlyOverdueAsync"/>).
    /// </summary>
    private async Task<LedgerTransportCounts> RetryLedgerTransportLegsAsync(ILambdaContext context)
    {
        var counts = new LedgerTransportCounts();
        var ledger = _escrowService.LedgerRepo;
        if (ledger == null)
        {
            return counts;
        }

        var slice = _runBudget.Slice(TimeSpan.FromSeconds(30), CronRunBudget.DefaultReserve);
        var seen = 0;
        foreach (var status in new[] { "released", "escrowed" })
        {
            Dictionary<string, AttributeValue>? startKey = null;
            do
            {
                List<Dictionary<string, object>> page;
                try
                {
                    (page, startKey) = await ledger.QueryOwedTransportLegsAsync(status, startKey);
                }
                catch (Exception ex)
                {
                    context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                        null, "sweep_failed", MoneyAlarmLog.OutcomeFailed, $"ledger_transport_query:{ex.GetType().Name}"));
                    break;
                }

                foreach (var escrow in page)
                {
                    if (++seen > TruckerRetryMaxRows || !slice.MayStartRow(context))
                    {
                        return counts;
                    }

                    try
                    {
                        var retry = await _escrowService.RetryLedgerTransportLegAsync(escrow);
                        switch (retry.Outcome)
                        {
                            case EscrowService.LedgerCallOutcome.Blocked:
                                {
                                    counts.Blocked++;
                                    var releasedAtText = GetStringOrNull(escrow, "releasedAt");
                                    if (ParseUtc(releasedAtText) is { } releasedAt
                                        && DateTime.UtcNow - releasedAt >= MoneyAlarmLog.QueueAlarmAfter)
                                    {
                                        var escrowId = GetStringOrNull(escrow, "escrowId");
                                        var reason = retry.BlockReason ?? "blocked";
                                        var ageHours = (int)(DateTime.UtcNow - releasedAt).TotalHours;
                                        context.Logger.LogWarning(MoneyAlarmLog.TruckerPayoutOverdue(escrowId, reason, ageHours));
                                        counts.Overdue++;
                                        if (await IsTransportLegNewlyOverdueAsync(ledger, escrow, escrowId, releasedAtText!, context))
                                        {
                                            context.Logger.LogWarning(MoneyAlarmLog.TruckerPayoutNewlyOverdue(escrowId, reason, ageHours));
                                            counts.NewlyOverdue++;
                                        }
                                    }

                                    break;
                                }
                            case null:
                                break;
                            default:
                                counts.Decided++;
                                break;
                        }
                    }
                    catch (Exception ex)
                    {
                        context.Logger.LogError(
                            $"Ledger transport retry: {MoneyAlarmLog.LogId(GetStringOrNull(escrow, "escrowId"))} failed: [{ex.GetType().Name}]. Continuing.");
                    }
                }
            } while (startKey != null);
        }

        return counts;
    }

    /// <summary>
    /// FUP-436: true once per owed transport leg, keyed on the escrow's <c>releasedAt</c> (its overdue age counts
    /// from there), with the rules of <see cref="IsNewlyOverdueAsync"/>: a marker that already names it answers false
    /// without a write; otherwise the conditional write decides (false: another run marked it, or the leg was paid
    /// since the read).
    /// </summary>
    private static async Task<bool> IsTransportLegNewlyOverdueAsync(
        IEscrowLedgerRepository ledger, Dictionary<string, object> escrow, string? escrowId, string releasedAt,
        ILambdaContext context)
    {
        if (GetStringOrNull(escrow, TruckerPayoutFields.OverdueLoggedFor) == releasedAt)
        {
            return false;
        }

        var createdAt = GetStringOrNull(escrow, "createdAt");
        if (escrowId == null || createdAt == null)
        {
            return true; // an index row always carries both
        }

        return await MarkNewlyOverdueAsync(
            () => ledger.TryMarkTransportOverdueLoggedAsync(escrowId, createdAt, releasedAt), "Ledger transport retry",
            escrowId, context);
    }

    /// <summary>
    /// FUP-436: true once per owed 1.x trucker leg, keyed on its <c>truckerPayoutPendingSince</c>, with the rules of
    /// <see cref="IsNewlyOverdueAsync"/>. A leg without a pending time (before ESC-04; such a leg is parked, not
    /// retried) cannot be keyed, so it is announced on every run that reports it.
    /// </summary>
    private async Task<bool> IsTruckerLegNewlyOverdueAsync(
        Dictionary<string, object> row, string? escrowId, ILambdaContext context)
    {
        var since = GetStringOrNull(row, TruckerPayoutFields.PendingSince);
        if (since != null && GetStringOrNull(row, TruckerPayoutFields.OverdueLoggedFor) == since)
        {
            return false;
        }

        var createdAt = GetStringOrNull(row, "createdAt");
        if (escrowId == null || createdAt == null || since == null)
        {
            return true;
        }

        return await MarkNewlyOverdueAsync(
            () => _escrowRepo.TryMarkTruckerPayoutOverdueLoggedAsync(escrowId, createdAt, since), "Trucker retry",
            escrowId, context);
    }

    /// <summary>
    /// FUP-436: one newly overdue marker write. Its answer when it lands or its condition is refused; a write that
    /// fails for another reason (throttling, IAM) announces anyway with a warning that names the escrow, so the next
    /// run may announce the item again, but a newly overdue item is never hidden.
    /// </summary>
    private static async Task<bool> MarkNewlyOverdueAsync(
        Func<Task<bool>> mark, string report, string escrowId, ILambdaContext context)
    {
        try
        {
            return await mark();
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"{report}: the newly overdue marker of {MoneyAlarmLog.LogId(escrowId)} was not written: "
                + $"[{ex.GetType().Name}]. Announced anyway; the next run may announce it again.");
            return true;
        }
    }

    /// <summary>What the trucker retry did this run (ESC-04).</summary>
    private sealed class TruckerRetryCounts
    {
        public int Paid { get; set; }
        public int Queued { get; set; }
        public int Blocked { get; set; }
        public int Failed { get; set; }
        public int Deferred { get; set; }
        public int Overdue { get; set; }

        /// <summary>FUP-436: legs announced overdue for the first time on this run.</summary>
        public int NewlyOverdue { get; set; }
    }

    /// <summary>
    /// ESC-04 trucker retry, last in the run: every released escrow whose trucker leg is still owed
    /// and not queued, oldest first (<see cref="EscrowService.RetryTruckerLegAsync"/>). A leg that
    /// went pending in this run waits for the next one. A trucker lock (and so a gateway call) is
    /// taken only while the run has more than <see cref="TruckerRetryTimeReserve"/> left and fewer
    /// than <see cref="MaxTruckerGatewayCallsPerRun"/> calls were made. Every leg still owed more
    /// than 24 hours after it went pending logs <c>TRUCKER_PAYOUT_OVERDUE</c>, so none waits silently, and
    /// (FUP-436) the first run that reports it also logs <c>TRUCKER_PAYOUT_NEWLY_OVERDUE</c>.
    /// A failed query logs <c>sweep_failed</c>; rows past the read cap log <c>sweep_truncated</c>.
    /// </summary>
    private async Task<TruckerRetryCounts> RetryPendingTruckerLegsAsync(ILambdaContext context, DateTime runStart)
    {
        var counts = new TruckerRetryCounts();
        var rows = await QuerySweepAsync(context, "trucker_retry_query",
            () => _escrowRepo.QueryPendingTruckerLegsAsync(TruckerRetryMaxRows + 1));
        if (rows.Count > TruckerRetryMaxRows)
        {
            // O5: the rows past the cap are neither retried nor reported overdue this run.
            context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                null, "sweep_truncated", MoneyAlarmLog.OutcomeFailed, $"trucker_retry_query:{TruckerRetryMaxRows}"));
            context.Logger.LogWarning(
                $"Trucker retry read stopped after {TruckerRetryMaxRows} rows; the newer pending trucker legs wait for a later run.");
            rows = rows.Take(TruckerRetryMaxRows).ToList();
        }

        var now = DateTime.UtcNow;
        var gatewayCalls = 0;
        foreach (var row in rows)
        {
            var escrowId = GetStringOrNull(row, "escrowId");
            EscrowService.TruckerRetryResult result;
            if (ParseUtc(GetStringOrNull(row, TruckerPayoutFields.PendingSince)) is { } since && since >= runStart)
            {
                result = new(EscrowService.TruckerRetryOutcome.Deferred, "pending_this_run");
            }
            else
            {
                var mayCallGateway = gatewayCalls < MaxTruckerGatewayCallsPerRun
                                     && context.RemainingTime > TruckerRetryTimeReserve;
                try
                {
                    result = await _escrowService.RetryTruckerLegAsync(row, now, mayCallGateway);
                }
                catch (Exception ex)
                {
                    // Unknown when the exception escaped after the trucker lock (ESC-05 rule).
                    context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                        escrowId, "trucker_retry_exception", MoneyAlarmLog.ExceptionOutcome(ex), ex.GetType().Name));
                    result = new(EscrowService.TruckerRetryOutcome.Failed, "error");
                }

                if (result.Outcome is EscrowService.TruckerRetryOutcome.Paid or EscrowService.TruckerRetryOutcome.Failed
                    || (result.Outcome == EscrowService.TruckerRetryOutcome.Queued && result.Reason is not ("stale_lock" or "legacy")))
                {
                    gatewayCalls++;
                }
            }

            switch (result.Outcome)
            {
                case EscrowService.TruckerRetryOutcome.Paid:
                    counts.Paid++;
                    break;
                case EscrowService.TruckerRetryOutcome.Queued:
                    counts.Queued++;
                    break;
                case EscrowService.TruckerRetryOutcome.Blocked:
                    counts.Blocked++;
                    break;
                case EscrowService.TruckerRetryOutcome.Failed:
                    counts.Failed++;
                    break;
                case EscrowService.TruckerRetryOutcome.Deferred:
                case EscrowService.TruckerRetryOutcome.InFlight:
                    counts.Deferred++;
                    break;
            }

            if (result.Outcome is EscrowService.TruckerRetryOutcome.Skipped or EscrowService.TruckerRetryOutcome.Paid
                or EscrowService.TruckerRetryOutcome.Queued)
            {
                continue;
            }

            var pendingSince = ParseUtc(GetStringOrNull(row, TruckerPayoutFields.PendingSince))
                               ?? ParseUtc(GetStringOrNull(row, "releasedAt"))
                               ?? ParseUtc(GetStringOrNull(row, "updatedAt"));
            // FRD-13: a leg is owed from the end of its payout delay, so waiting for it never alarms.
            if (pendingSince is { } owedFrom && PayoutDelayPolicy.ReleaseNotBeforeOf(row) is { } notBefore && notBefore > owedFrom)
            {
                pendingSince = notBefore;
            }

            var age = pendingSince is { } at ? now - at : MoneyAlarmLog.QueueAlarmAfter; // unreadable time: overdue
            if (age >= MoneyAlarmLog.QueueAlarmAfter)
            {
                var reason = result.Reason ?? "pending";
                context.Logger.LogWarning(MoneyAlarmLog.TruckerPayoutOverdue(escrowId, reason, (int)age.TotalHours));
                counts.Overdue++;
                // FUP-436: the first run that reports the leg, so a standing trucker-payouts-overdue cannot mask it.
                if (await IsTruckerLegNewlyOverdueAsync(row, escrowId, context))
                {
                    context.Logger.LogWarning(MoneyAlarmLog.TruckerPayoutNewlyOverdue(escrowId, reason, (int)age.TotalHours));
                    counts.NewlyOverdue++;
                }
            }
        }

        return counts;
    }

    /// <summary>What the order-money sweep did this run (ESC-09).</summary>
    private sealed class OrderMoneySweepCounts
    {
        public int Rows { get; set; }
        public int Moved { get; set; }
        public int Settled { get; set; }
        public int Mismatches { get; set; }
        public int Failed { get; set; }
        public int WithoutEscrow { get; set; }

        /// <summary>ESC-16: delivered orders whose escrow got its missing delivery stamp this run.</summary>
        public int DeliveryStamps { get; set; }
    }

    /// <summary>
    /// ESC-09: where the order-money sweep goes on next run, in the escrow idempotency table (30-day TTL):
    /// <c>result</c> holds the partition and the key of the last order it decided, <c>createdAt</c> the
    /// start of the current cycle. Deleted once a cycle has read every partition.
    /// </summary>
    internal const string OrderMoneyCursorKey = "cursor:esc-09:order_money_sweep";

    /// <summary>ESC-09: a cycle still unfinished this long after it started alarms (<c>sweep_truncated</c>).</summary>
    internal static readonly TimeSpan OrderMoneyCycleAlarmAfter = TimeSpan.FromHours(24);

    /// <summary>
    /// ESC-09 order-money sweep, last in the run: the self-heal and the backfill of the order mirror.
    /// Pages the orders <c>StatusCreatedAtIndex</c> partitions in <see cref="OrderMoneySweepStatuses"/>,
    /// oldest first, without rows already decided at their status (the skip marker), and moves each order
    /// where its escrow's money says (<see cref="EscrowService.ReconcileOrderMoneyAsync"/>). Bounded by its
    /// slice of the run budget and a row cap. A run that stops early saves a cursor
    /// (<see cref="OrderMoneyCursorKey"/>) at the last order it decided, and the next run goes on from
    /// there, so every order is read once per cycle however many runs a cycle takes; the cursor is
    /// removed when the cycle ends. A cycle unfinished after <see cref="OrderMoneyCycleAlarmAfter"/> logs
    /// <c>ORDER_MONEY_MISMATCH orderId=- ... reason=sweep_truncated</c>, a failed page query
    /// <c>reason=sweep_failed</c>. Never throws.
    /// </summary>
    private async Task<OrderMoneySweepCounts> FollowMoneySweepAsync(ILambdaContext context)
    {
        var counts = new OrderMoneySweepCounts();
        if (_orderRepo == null)
        {
            return counts;
        }

        // Last in the run: it keeps only the default reserve for the summary.
        var slice = _runBudget.Slice(OrderMoneySweepSlice, CronRunBudget.DefaultReserve);
        var now = DateTime.UtcNow;
        var cursor = await ReadOrderMoneyCursorAsync(context);
        var first = cursor?.Status is { } cursorStatus ? Math.Max(0, Array.IndexOf(OrderMoneySweepStatuses, cursorStatus)) : 0;
        Dictionary<string, string>? last = null;

        for (var index = first; index < OrderMoneySweepStatuses.Length; index++)
        {
            var status = OrderMoneySweepStatuses[index];
            var startKey = index == first && cursor?.Key != null ? StartKey(cursor.Key) : null;
            do
            {
                if (!slice.MayStartRow(context) || counts.Rows >= OrderMoneySweepMaxRows)
                {
                    await PauseOrderMoneySweepAsync(cursor, last ?? (cursor?.Status == status ? cursor.Key : null), status, now, context,
                        counts.Rows >= OrderMoneySweepMaxRows ? "rows" : slice.StopReason);
                    return counts;
                }

                List<Dictionary<string, object>> items;
                try
                {
                    var page = await _orderRepo.QueryMoneySweepPageAsync(status, OrderMoneySweepPageSize, startKey);
                    items = page.Items ?? new List<Dictionary<string, object>>();
                    startKey = page.LastEvaluatedKey;
                }
                catch (Exception ex)
                {
                    context.Logger.LogError(
                        $"Order-money sweep: query for {status} failed [{ex.GetType().Name}]; going on with the next status.");
                    context.Logger.LogError(MoneyAlarmLog.OrderMoneyMismatch(null, null, status, null, "sweep_failed"));
                    break;
                }

                foreach (var order in items)
                {
                    if (!slice.MayStartRow(context) || counts.Rows >= OrderMoneySweepMaxRows)
                    {
                        await PauseOrderMoneySweepAsync(cursor, last ?? (cursor?.Status == status ? cursor.Key : null), status, now, context,
                            counts.Rows >= OrderMoneySweepMaxRows ? "rows" : slice.StopReason);
                        return counts;
                    }

                    counts.Rows++;
                    try
                    {
                        switch (await _escrowService.ReconcileOrderMoneyAsync(order, now, context))
                        {
                            case OrderMoneySweepOutcome.Moved:
                                counts.Moved++;
                                break;
                            case OrderMoneySweepOutcome.Settled:
                                counts.Settled++;
                                break;
                            case OrderMoneySweepOutcome.Mismatch:
                                counts.Mismatches++;
                                break;
                            case OrderMoneySweepOutcome.Failed:
                                counts.Failed++;
                                break;
                            case OrderMoneySweepOutcome.NoEscrow:
                                counts.WithoutEscrow++;
                                break;
                            case OrderMoneySweepOutcome.Waiting when status == "delivered":
                                // ESC-16: the money has not moved; make sure the auto-release can see the delivery.
                                if (await StampDeliveredOrderEscrowAsync(order, context))
                                {
                                    counts.DeliveryStamps++;
                                }

                                break;
                        }
                    }
                    catch (Exception ex)
                    {
                        // A read failed before anything was decided: the next cycle tries again.
                        counts.Failed++;
                        context.Logger.LogWarning(
                            $"Order-money sweep: order {MoneyAlarmLog.LogId(GetStringOrNull(order, "orderId"))} not checked: [{ex.GetType().Name}]");
                    }

                    last = new Dictionary<string, string>
                    {
                        { "status", status },
                        { "orderId", GetString(order, "orderId") },
                        { "createdAt", GetString(order, "createdAt") }
                    };
                }
            }
            while (startKey != null);
        }

        // Every partition was read: the cycle is over.
        if (cursor != null && _idempotencyRepo != null)
        {
            try
            {
                await _idempotencyRepo.DeleteAsync(OrderMoneyCursorKey);
            }
            catch (Exception ex)
            {
                context.Logger.LogWarning($"Order-money sweep: cursor delete failed [{ex.GetType().Name}].");
            }
        }

        return counts;
    }

    /// <summary>
    /// ESC-16: a <c>delivered</c> order whose escrow still waits (<c>escrowed</c>) without
    /// <c>deliveryConfirmedAt</c>: the sync's inline stamp at the buyer's confirmation failed
    /// (<c>ESCROW_DELIVERY_STAMP_FAILED</c>). The auto-release only pays a stamped escrow, and with the
    /// commitments on the refund sweep holds a live order escrow to its 21 day cap, so nothing else
    /// would look at it before then. When its delivery is <c>delivered</c>, stamp it now, as the refund
    /// sweep's safety net does (<see cref="StampIfDeliveredAsync"/>): the farmer is paid after the dispute
    /// window and any payout delay. The order-money sweep reads every <c>delivered</c> order each run
    /// until its money moves, so a failed stamp is retried. FUP-191: an escrow still linked to a cancelled
    /// delivery is stamped through the order's active one (<see cref="StampThroughActiveDeliveryAsync"/>).
    /// True when the escrow was stamped.
    /// </summary>
    private async Task<bool> StampDeliveredOrderEscrowAsync(Dictionary<string, object> order, ILambdaContext context)
    {
        var orderId = GetString(order, "orderId");
        if (_deliveryRepo == null || orderId.Length == 0)
        {
            return false;
        }

        var escrow = await _escrowRepo.GetByIdAsync($"escrow-order-{orderId}", consistentRead: true);
        if (escrow == null
            || GetString(escrow, "status") != "escrowed"
            || !string.IsNullOrEmpty(GetStringOrNull(escrow, "deliveryConfirmedAt")))
        {
            return false;
        }

        var linkedId = GetStringOrNull(escrow, "deliveryId");
        var deliveryId = !string.IsNullOrEmpty(linkedId) ? linkedId : GetStringOrNull(order, "activeDeliveryId");
        if (string.IsNullOrEmpty(deliveryId))
        {
            return false;
        }

        var delivery = await _deliveryRepo.GetByIdAsync(deliveryId);
        if (!string.IsNullOrEmpty(linkedId) && IsCancelledDelivery(delivery))
        {
            // FUP-191: linked to a cancelled delivery whose replacement the escrow was never re-linked to.
            if (!await StampThroughActiveDeliveryAsync(escrow, order, context))
            {
                return false;
            }
        }
        else
        {
            if (delivery == null || GetStringOrNull(delivery, "status") != "delivered")
            {
                return false;
            }

            if (string.IsNullOrEmpty(linkedId))
            {
                // StampIfDeliveredAsync names the escrow's own delivery in its log line.
                escrow["deliveryId"] = deliveryId;
            }

            await StampIfDeliveredAsync(escrow, delivery, context);
        }

        var stamped = await _escrowRepo.GetByIdAsync($"escrow-order-{orderId}", consistentRead: true);
        return stamped != null && !string.IsNullOrEmpty(GetStringOrNull(stamped, "deliveryConfirmedAt"));
    }

    /// <summary>The saved cursor: the cycle's start, the partition and the key of the last order decided.</summary>
    private sealed record OrderMoneyCursor(DateTime? CycleStartedAt, string? Status, Dictionary<string, string>? Key);

    private async Task<OrderMoneyCursor?> ReadOrderMoneyCursorAsync(ILambdaContext context)
    {
        if (_idempotencyRepo == null)
        {
            return null;
        }

        try
        {
            var row = await _idempotencyRepo.GetAsync(OrderMoneyCursorKey);
            if (row == null)
            {
                return null;
            }

            var json = GetStringOrNull(row, "result");
            var key = string.IsNullOrEmpty(json)
                ? null
                : JsonSerializer.Deserialize(json, AppJsonContext.Default.DictionaryStringString);
            var status = key != null && key.TryGetValue("status", out var s) ? s : null;
            var position = key != null && key.ContainsKey("orderId") && key.ContainsKey("createdAt") ? key : null;
            return new OrderMoneyCursor(ParseUtc(GetStringOrNull(row, "createdAt")), status, position);
        }
        catch (Exception ex)
        {
            // An unreadable cursor starts a new cycle: every order is still read, only later.
            context.Logger.LogWarning($"Order-money sweep: cursor read failed [{ex.GetType().Name}]; starting a new cycle.");
            return null;
        }
    }

    /// <summary>
    /// The run stops early: save where the next run goes on (a new cycle starts its clock now) and alarm
    /// only a cycle older than <see cref="OrderMoneyCycleAlarmAfter"/>.
    /// </summary>
    private async Task PauseOrderMoneySweepAsync(
        OrderMoneyCursor? cursor, Dictionary<string, string>? position, string status, DateTime now,
        ILambdaContext context, string? why)
    {
        var saved = position ?? new Dictionary<string, string> { { "status", status } };
        if (_idempotencyRepo != null)
        {
            try
            {
                var json = JsonSerializer.Serialize(saved, AppJsonContext.Default.DictionaryStringString);
                // Update only an existing cursor, so a row another run deleted at its cycle end never comes
                // back without its cycle start and TTL; a missing one starts a new cycle.
                var updated = cursor != null
                              && await _idempotencyRepo.TryUpdateExistingAsync(OrderMoneyCursorKey, "open", json);
                if (!updated && !await _idempotencyRepo.StoreAsync(OrderMoneyCursorKey, "-", "open", json))
                {
                    await _idempotencyRepo.TryUpdateExistingAsync(OrderMoneyCursorKey, "open", json);
                }
            }
            catch (Exception ex)
            {
                context.Logger.LogWarning($"Order-money sweep: cursor write failed [{ex.GetType().Name}]; the next run starts over.");
            }
        }

        var cycleAge = now - (cursor?.CycleStartedAt ?? now);
        context.Logger.LogInformation(
            $"ORDER_MONEY_SWEEP_PAUSED status={status} reason={why} cycleAgeHours={(int)cycleAge.TotalHours}");
        if (cycleAge >= OrderMoneyCycleAlarmAfter || _idempotencyRepo == null)
        {
            context.Logger.LogError(MoneyAlarmLog.OrderMoneyMismatch(null, null, null, null, "sweep_truncated"));
        }
    }

    /// <summary>The page start of a saved position: the index key (status, createdAt) and the table key (orderId, createdAt).</summary>
    private static Dictionary<string, Amazon.DynamoDBv2.Model.AttributeValue> StartKey(Dictionary<string, string> position) => new()
    {
        { "orderId", new Amazon.DynamoDBv2.Model.AttributeValue { S = position["orderId"] } },
        { "createdAt", new Amazon.DynamoDBv2.Model.AttributeValue { S = position["createdAt"] } },
        { "status", new Amazon.DynamoDBv2.Model.AttributeValue { S = position["status"] } }
    };

    /// <summary>
    /// ESC-04 legacy action (<c>park_legacy_trucker_legs</c>, invoked by the server deploy, never
    /// scheduled): a <c>completed</c> escrow still flagged <c>truckerPayoutPending</c> was completed
    /// before ESC-04 without its trucker leg, which the old runbook said to pay by hand. Each one goes
    /// back to <c>released</c> with the leg in the manual payout queue as
    /// <c>GATEWAY_OUTCOME_UNKNOWN</c> (<see cref="EscrowService.ParkLegacyTruckerLegAsync"/>), never
    /// retried. Idempotent: a parked row is no longer in the query. Answers 500 when a row could not
    /// be parked, so the deploy step fails visibly; a re-run picks it up. Bounded: once the marker
    /// (<see cref="LegacyTruckerMarkerKey"/>) is done, a run reads nothing. A release completed by an
    /// instance still running the old code after a run waits for the next deploy's run. A released
    /// legacy row (no pending time) is parked by the hourly trucker retry instead.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleParkLegacyTruckerLegsAsync(ILambdaContext context)
    {
        var marker = await ReadLegacyMarkerAsync(context);
        var markerStatus = marker != null ? GetStringOrNull(marker, "status") : null;
        if (markerStatus == "done")
        {
            context.Logger.LogInformation("Legacy trucker legs: done marker found, nothing read.");
            return LegacySummary(200, found: 0, parked: 0, failed: 0, truncated: false, "done", skipped: true);
        }

        var rows = await _escrowRepo.QueryLegacyTruckerLegsAsync(LegacyTruckerMaxRows);
        var parked = 0;
        var failed = 0;
        foreach (var row in rows)
        {
            try
            {
                if (await _escrowService.ParkLegacyTruckerLegAsync(row))
                {
                    parked++;
                }
            }
            catch (Exception ex)
            {
                failed++;
                context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                    GetStringOrNull(row, "escrowId"), "legacy_trucker_park_failed", MoneyAlarmLog.OutcomeFailed, ex.GetType().Name));
            }
        }

        var truncated = rows.Count >= LegacyTruckerMaxRows;
        if (rows.Count == 0 && failed == 0)
        {
            markerStatus = await AdvanceLegacyMarkerAsync(marker, context) ?? markerStatus;
        }

        context.Logger.LogInformation(
            $"Legacy trucker legs: {rows.Count} found, {parked} parked, {failed} failed, marker {markerStatus ?? "none"}.");
        return LegacySummary(failed > 0 ? 500 : 200, rows.Count, parked, failed, truncated, markerStatus, skipped: false);
    }

    /// <summary>The legacy action's marker, or null (none, no idempotency table, or a failed read: the action runs).</summary>
    private async Task<Dictionary<string, object>?> ReadLegacyMarkerAsync(ILambdaContext context)
    {
        if (_idempotencyRepo == null)
        {
            return null;
        }

        try
        {
            return await _idempotencyRepo.GetAsync(LegacyTruckerMarkerKey);
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning($"Legacy trucker legs: marker read failed [{ex.GetType().Name}]; running the read.");
            return null;
        }
    }

    /// <summary>
    /// A clean run (nothing found) moves the marker from none to <c>clean</c>, and from <c>clean</c> to
    /// <c>done</c> once <see cref="LegacyTruckerSettleTime"/> passed since it was written. Returns the
    /// new status, or null when nothing was written. A failed write only logs: the next run tries again.
    /// </summary>
    private async Task<string?> AdvanceLegacyMarkerAsync(Dictionary<string, object>? marker, ILambdaContext context)
    {
        if (_idempotencyRepo == null)
        {
            return null;
        }

        try
        {
            if (marker == null)
            {
                await _idempotencyRepo.StoreAsync(LegacyTruckerMarkerKey, "-", "clean");
                return "clean";
            }

            var cleanAt = ParseUtc(GetStringOrNull(marker, "createdAt"));
            if (GetStringOrNull(marker, "status") == "clean" && cleanAt is { } at
                && DateTime.UtcNow - at >= LegacyTruckerSettleTime)
            {
                await _idempotencyRepo.UpdateAsync(LegacyTruckerMarkerKey, "done");
                return "done";
            }
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning($"Legacy trucker legs: marker write failed [{ex.GetType().Name}].");
        }

        return null;
    }

    private static APIGatewayProxyResponse LegacySummary(
        int statusCode, int found, int parked, int failed, bool truncated, string? marker, bool skipped) => new()
        {
            StatusCode = statusCode,
            Body = JsonSerializer.Serialize(new Dictionary<string, string>
        {
            { "action", "park_legacy_trucker_legs" },
            { "found", found.ToString() },
            { "parked", parked.ToString() },
            { "failed", failed.ToString() },
            { "truncated", truncated ? "true" : "false" },
            { "marker", marker ?? "none" },
            { "skipped", skipped ? "true" : "false" },
            { "completedAt", DateTime.UtcNow.ToString("o") }
        }, AppJsonContext.Default.DictionaryStringString),
            Headers = new Dictionary<string, string> { { "Content-Type", "application/json" } }
        };

    /// <summary>
    /// FUP-215 (<c>backfill_payout_references</c>, run by hand, never scheduled): the reference items of the
    /// manual payouts recorded before escrow-protocol 2.12.0 and of the unapplied refunds recorded before 2.34.0
    /// (<see cref="PayoutReferenceBackfill"/>). Takes the optional <c>scanFrom</c> (the <c>scanCursor</c> of an
    /// earlier run that stopped on time). Always answers 200 with the counts and an <c>outcome</c> (<c>ok</c> once
    /// both tables were read with no failure); a failure of its own never logs a settlement-failure line, since it
    /// moves no money.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleBackfillPayoutReferencesAsync(
        Dictionary<string, string>? payload, ILambdaContext context)
    {
        if (PayoutReferences == null)
        {
            return LambdaResponse.Error(503, "ESCROW_CRON_ERROR", "The payout reference backfill is not configured.");
        }

        string? scanFrom = null;
        if (payload != null && payload.TryGetValue("scanFrom", out var from) && !string.IsNullOrEmpty(from))
        {
            if (!PayoutReferenceBackfill.IsCursor(from))
            {
                return LambdaResponse.Error(400, "ESCROW_CRON_VALIDATION",
                    "Invalid 'scanFrom': pass the scanCursor of an earlier run.");
            }

            scanFrom = from;
        }

        PayoutReferenceBackfill.Counts counts;
        try
        {
            counts = await PayoutReferences.RunAsync(
                scanFrom, _runBudget.Slice(PayoutReferenceBackfillSlice, CronRunBudget.DefaultReserve), context);
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"{PayoutReferenceBackfill.FailedToken} step=run reason=[{ex.GetType().Name}]");
            return LambdaResponse.Error(500, "ESCROW_CRON_ERROR", "The payout reference backfill failed; run it again.");
        }

        var body = new Dictionary<string, string>
        {
            { "action", PayoutReferenceBackfill.Action },
            { "outcome", counts.Outcome },
            { "escrows", counts.Escrows.ToString(CultureInfo.InvariantCulture) },
            { "legs", counts.Legs.ToString(CultureInfo.InvariantCulture) },
            { "ledgerRows", counts.LedgerRows.ToString(CultureInfo.InvariantCulture) },
            { "refunds", counts.Refunds.ToString(CultureInfo.InvariantCulture) },
            { "written", counts.Written.ToString(CultureInfo.InvariantCulture) },
            { "present", counts.Present.ToString(CultureInfo.InvariantCulture) },
            { "conflicts", counts.Conflicts.ToString(CultureInfo.InvariantCulture) },
            { "failed", counts.Failed.ToString(CultureInfo.InvariantCulture) },
            { "skippedLegs", counts.Skipped.ToString(CultureInfo.InvariantCulture) },
            { "changed", counts.Changed.ToString(CultureInfo.InvariantCulture) },
            { "scanDone", counts.ScanDone ? "true" : "false" },
            { "marker", counts.Marker ?? "none" },
            { "skipped", counts.SkippedRun ? "true" : "false" },
            { "completedAt", DateTime.UtcNow.ToString("o") }
        };
        if (!counts.ScanDone && !counts.SkippedRun && !string.IsNullOrEmpty(counts.Cursor))
        {
            body["scanCursor"] = counts.Cursor;
        }

        return new APIGatewayProxyResponse
        {
            StatusCode = 200,
            Body = JsonSerializer.Serialize(body, AppJsonContext.Default.DictionaryStringString),
            Headers = new Dictionary<string, string> { { "Content-Type", "application/json" } }
        };
    }

    private static DateTime? ParseUtc(string? value)
        => DateTime.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var parsed)
            ? parsed.ToUniversalTime()
            : null;

    // ──────────────────────────────────────────────
    // Reconciliation
    // ──────────────────────────────────────────────

    /// <summary>
    /// Reconcile stuck "initiated" escrows by checking Telebirr transaction status.
    /// Items older than 30 minutes in "initiated" state are considered stale.
    /// ESC-10: pages through the whole partition within a time budget. A cancel that lost to the webhook
    /// is a quiet skip and any other failed cancel alarms, so one row no longer stops the others. A failed
    /// page query still fails the run (500, <c>sweep_failed</c>).
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleReconciliationAsync(ILambdaContext context)
    {
        var now = DateTime.UtcNow;
        _sweepsTruncated.Clear();
        var sweep = new SweepRun("reconciliation", new CronSweepQuery("initiated"), SweepSlice(ReconciliationSweepUntil));

        var reconciledToEscrowed = 0;
        var reconciledToCancelled = 0;
        var skipped = 0;
        var total = 0;

        await foreach (var escrow in SweepRowsAsync(context, sweep, rethrowQueryFailure: true))
        {
            total++;
            var createdAtStr = GetString(escrow, "createdAt");
            if (!DateTime.TryParse(createdAtStr, CultureInfo.InvariantCulture,
                    DateTimeStyles.RoundtripKind, out var createdAt))
            {
                continue;
            }

            // Only reconcile items older than 30 minutes
            if (now - createdAt < TimeSpan.FromMinutes(ReconciliationStaleMinutes))
            {
                skipped++;
                continue;
            }

            var escrowId = GetString(escrow, "escrowId");
            var telebirrRef = GetStringOrNull(escrow, "telebirrRef");

            // No Telebirr ref: either the async buyer hasn't paid yet (normal — the
            // webhook will stamp the ref + flip to escrowed) or the hold never returned.
            // Do NOT cancel inside the payment window: cancelling and then receiving the
            // webhook would strand a real payment in "cancelled" (the webhook's
            // initiated→escrowed CAS would fail). Only cancel once the window has closed.
            if (string.IsNullOrEmpty(telebirrRef))
            {
                if (now - createdAt < TimeSpan.FromMinutes(NoRefCancelGraceMinutes))
                {
                    skipped++;
                    continue;
                }

                sweep.CountRow();
                context.Logger.LogInformation(
                    $"Reconciliation: cancelling {MoneyAlarmLog.LogId(escrowId)} (no Telebirr ref, payment window elapsed).");

                try
                {
                    await _escrowRepo.UpdateStatusAsync(escrowId, createdAtStr, "cancelled", "initiated",
                        new Dictionary<string, object> { { "cancelledAt", now.ToString("o") } });
                }
                catch (ConditionalCheckFailedException)
                {
                    // ESC-10: the webhook moved it meanwhile (paid): nothing to reconcile.
                    context.Logger.LogInformation($"Reconciliation: {MoneyAlarmLog.LogId(escrowId)} is no longer initiated; skipped.");
                    skipped++;
                    continue;
                }
                catch (Exception ex)
                {
                    context.Logger.LogError($"Reconciliation: cancel failed for {MoneyAlarmLog.LogId(escrowId)}: [{ex.GetType().Name}]");
                    context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                        escrowId, "reconciliation_exception", MoneyAlarmLog.OutcomeFailed, ex.GetType().Name));
                    skipped++;
                    continue;
                }

                reconciledToCancelled++;
                try
                {
                    await AppendAuditAsync(escrowId, "reconcile_cancel", "initiated", "cancelled",
                        "system", metadata: "No Telebirr reference; payment window elapsed with no completion.");
                }
                catch (Exception ex)
                {
                    // ESC-10: the cancel landed; only its audit row is missing, and the other rows go on.
                    context.Logger.LogError(
                        $"Reconciliation: {MoneyAlarmLog.LogId(escrowId)} cancelled but its audit row failed: [{ex.GetType().Name}]");
                    context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                        escrowId, "reconciliation_exception", MoneyAlarmLog.OutcomeFailed, $"audit:{ex.GetType().Name}"));
                }

                continue;
            }

            // Query Telebirr for the transaction status
            sweep.CountRow();
            context.Logger.LogInformation($"Reconciliation: checking Telebirr status for {MoneyAlarmLog.LogId(escrowId)}.");

            try
            {
                var txStatus = await _telebirrGateway.GetTransactionStatusAsync(telebirrRef);

                if (txStatus.Status is "completed" or "held" or "success")
                {
                    // Telebirr confirms the hold — transition to escrowed
                    await _escrowRepo.UpdateStatusAsync(escrowId, createdAtStr, "escrowed", "initiated",
                        new Dictionary<string, object>
                        {
                            { "telebirrHoldRef", txStatus.TelebirrRef ?? telebirrRef }
                        });

                    await AppendAuditAsync(escrowId, "reconcile_confirm", "initiated", "escrowed",
                        "system", txStatus.TelebirrRef);

                    reconciledToEscrowed++;
                }
                else if (txStatus.Status is "failed" or "not_found" or "expired")
                {
                    // Telebirr has no valid record — cancel
                    await _escrowRepo.UpdateStatusAsync(escrowId, createdAtStr, "cancelled", "initiated",
                        new Dictionary<string, object> { { "cancelledAt", now.ToString("o") } });

                    await AppendAuditAsync(escrowId, "reconcile_cancel", "initiated", "cancelled",
                        "system", metadata: $"Telebirr status: {txStatus.Status}");

                    reconciledToCancelled++;
                }
                else
                {
                    // Unknown/pending status — skip for now
                    skipped++;
                }
            }
            catch (ConditionalCheckFailedException)
            {
                // ESC-10: the webhook moved it meanwhile; nothing to reconcile.
                context.Logger.LogInformation($"Reconciliation: {MoneyAlarmLog.LogId(escrowId)} is no longer initiated; skipped.");
                skipped++;
            }
            catch (Exception ex)
            {
                context.Logger.LogError(
                    $"Reconciliation: Telebirr query failed for {MoneyAlarmLog.LogId(escrowId)}: [{ex.GetType().Name}]");
                skipped++;
            }
        }

        var summary = new Dictionary<string, string>
        {
            { "action", "reconciliation" },
            { "reconciledToEscrowed", reconciledToEscrowed.ToString() },
            { "reconciledToCancelled", reconciledToCancelled.ToString() },
            { "skipped", skipped.ToString() },
            { "total", total.ToString() },
            { "sweepsTruncated", _sweepsTruncated.Count == 0 ? "-" : string.Join(",", _sweepsTruncated) },
            { "completedAt", DateTime.UtcNow.ToString("o") }
        };

        context.Logger.LogInformation(
            $"Reconciliation complete: {reconciledToEscrowed} escrowed, {reconciledToCancelled} cancelled, {skipped} skipped out of {total}.");

        return new APIGatewayProxyResponse
        {
            StatusCode = 200,
            Body = JsonSerializer.Serialize(summary, AppJsonContext.Default.DictionaryStringString),
            Headers = new Dictionary<string, string> { { "Content-Type", "application/json" } }
        };
    }

    // ──────────────────────────────────────────────
    // ESC-10: paged sweeps, and the order and delivery behind a settlement
    // ──────────────────────────────────────────────

    /// <summary>
    /// ESC-10: one paged sweep's query and budget. The sweep calls <see cref="CountRow"/> once a row needs a
    /// read or a write, so rows it skips on their own attributes never use up <see cref="SweepMaxRows"/>.
    /// </summary>
    private sealed class SweepRun(string code, CronSweepQuery query, CronRunSlice budget)
    {
        public string Code { get; } = code;
        public CronSweepQuery Query { get; } = query;
        public CronRunSlice Budget { get; } = budget;
        public int Rows { get; private set; }

        public void CountRow() => Rows++;
    }

    /// <summary>
    /// ESC-10: the rows of one status partition of <c>StatusExpiresIndex</c>, page by page, so a row the sweep
    /// cannot act on no longer hides the rows behind it. Ends at the end of the partition or, logging
    /// <c>sweep_truncated</c> (<c>code=&lt;code&gt;:&lt;pages|rows|time&gt;</c>), after <see cref="SweepMaxPages"/>
    /// pages, after <see cref="SweepMaxRows"/> counted rows, or once its <see cref="SweepRun.Budget"/> says no:
    /// the run reached the sweep's limit, or the Lambda has less than <see cref="SweepReserve"/> left. A
    /// failed page query logs <c>sweep_failed</c> with the sweep's code and ends the sweep; with
    /// <paramref name="rethrowQueryFailure"/> it fails the run instead.
    /// </summary>
    private async IAsyncEnumerable<Dictionary<string, object>> SweepRowsAsync(
        ILambdaContext context, SweepRun sweep, bool rethrowQueryFailure = false)
    {
        Dictionary<string, AttributeValue>? startKey = null;
        var pages = 0;
        string? stop = null;
        do
        {
            if (pages >= SweepMaxPages)
            {
                stop = "pages";
                break;
            }

            List<Dictionary<string, object>>? items = null;
            Dictionary<string, AttributeValue>? lastKey = null;
            var failed = false;
            try
            {
                (items, lastKey) = await _escrowRepo.QueryCronPageAsync(sweep.Query with { PageSize = SweepPageSize }, startKey);
            }
            catch (Exception ex) when (!rethrowQueryFailure)
            {
                context.Logger.LogError($"Sweep query {sweep.Code} failed [{ex.GetType().Name}]; skipping the rest of this sweep for this run.");
                context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                    null, "sweep_failed", MoneyAlarmLog.OutcomeFailed, $"{sweep.Code}:{ex.GetType().Name}"));
                failed = true;
            }

            if (failed)
            {
                yield break;
            }

            pages++;
            foreach (var row in items ?? [])
            {
                // Both budget stops log "time", as before the budget was shared.
                if (!sweep.Budget.MayStartRow(context))
                {
                    stop = "time";
                    break;
                }

                if (sweep.Rows >= SweepMaxRows)
                {
                    stop = "rows";
                    break;
                }

                yield return row;
            }

            startKey = lastKey;
        } while (stop == null && startKey != null);

        if (stop != null)
        {
            _sweepsTruncated.Add(sweep.Code);
            context.Logger.LogError(MoneyAlarmLog.SettlementFailed(
                null, "sweep_truncated", MoneyAlarmLog.OutcomeFailed, $"{sweep.Code}:{stop}"));
            context.Logger.LogWarning(
                $"Sweep {sweep.Code} stopped ({stop}) after {pages} pages and {sweep.Rows} rows; the rest waits for a later run.");
        }
    }

    /// <summary>
    /// ESC-10: a paged sweep's share of the run budget: no new row once the run is <paramref name="until"/>
    /// old (counted from the run start) or the Lambda has less than <see cref="SweepReserve"/> left. The
    /// pager asks it before each row; nothing else in the pager reads a clock.
    /// </summary>
    private CronRunSlice SweepSlice(TimeSpan until) => _runBudget.SliceUntil(until, SweepReserve);

    /// <summary>
    /// FRD-03 (fraud-detection-architecture.md 17.2, 18): the risk gate at a sweep's gate position. True when
    /// the sweep must leave this escrow alone on this run:
    /// <list type="bullet">
    /// <item>a party row could not be read: <c>RISK_SETTLEMENT_SKIPPED reason=user_read_failed</c>;</item>
    /// <item>FRD-04: a party's risk score could not be read: <c>RISK_SETTLEMENT_SKIPPED reason=score_unavailable</c>;</item>
    /// <item>a trigger (a suspended party, or FRD-04 a party at risk tier CRITICAL) while
    /// <see cref="FraudHoldEnabled"/> is off: <c>RISK_SETTLEMENT_SKIPPED reason=flag_off</c>, status unchanged,
    /// no money;</item>
    /// <item>a trigger with the flag on: the escrow is held (<see cref="EscrowService.HoldForReviewAsync"/>) and
    /// no sweep selects it again, or the hold lost its condition to a settlement or an order change and the
    /// next run decides again.</item>
    /// </list>
    /// False when there is no gate or no trigger: the sweep settles as before (MEDIUM and HIGH included,
    /// section 17).
    /// </summary>
    private async Task<bool> HoldsSettlementAsync(
        Dictionary<string, object> escrow, string fromStatus, string heldFor, string sweep, OrderFence? fence,
        ILambdaContext context)
    {
        if (RiskGate == null)
        {
            return false;
        }

        var escrowId = GetString(escrow, "escrowId");
        var decision = await RiskGate.CheckAsync(escrow);
        if (decision.Settles)
        {
            return false;
        }

        if (decision.SkipReason != null || !FraudHoldEnabled)
        {
            _riskSkips++;
            context.Logger.LogWarning(MoneyAlarmLog.RiskSettlementSkipped(
                escrowId, sweep, decision.SkipReason ?? RiskSkipFlagOff, decision.HoldReason));
            return true;
        }

        var outcome = await _escrowService.HoldForReviewAsync(
            escrow, fromStatus, heldFor, decision.HoldReason!, decision.Party ?? "-", sweep, fence, context,
            decision.Risk);
        // EscrowChanged, OrderChanged or Conflict: nothing held and nothing settled; the next run decides again.
        if (outcome == EscrowHoldWrite.Held)
        {
            _fraudHolds++;
            context.Logger.LogWarning(
                $"ESCROW_FRAUD_HOLD escrowId={MoneyAlarmLog.LogId(escrowId)} holdReason={decision.HoldReason} heldFor={heldFor} sweep={sweep}");
        }
        else
        {
            context.Logger.LogInformation(
                $"ESCROW_FRAUD_HOLD_LOST escrowId={MoneyAlarmLog.LogId(escrowId)} outcome={outcome} sweep={sweep}; the next run decides again.");
        }

        return true;
    }

    /// <summary>FRD-03: the fence of an auto-refund hold: the order's key, and the version and status this run read.</summary>
    private OrderFence FenceOn(Dictionary<string, object> order, string orderStatus)
    {
        var version = 1;
        if (order.TryGetValue("version", out var vObj))
        {
            _ = int.TryParse(vObj?.ToString(), NumberStyles.Integer, CultureInfo.InvariantCulture, out version);
        }

        return new OrderFence(OrdersTableName ?? "", GetString(order, "orderId"), GetString(order, "createdAt"), version, orderStatus);
    }

    /// <summary>What a sweep's order and delivery check decided for one escrow (ESC-10).</summary>
    private enum TradeCheck
    {
        /// <summary>The settlement may go ahead.</summary>
        Proceed,

        /// <summary>Blocked for a reason a person must look at; audited once.</summary>
        Blocked,

        /// <summary>The trade was disputed: the escrow is frozen now and the dispute flow owns it.</summary>
        Frozen,

        /// <summary>Nothing to settle this run (held while the trade is live, stamped, or raced): the next run decides again.</summary>
        Deferred
    }

    /// <summary>The delivery and order behind an escrow, read strongly consistent (ESC-10).</summary>
    private sealed record TradeRows(
        Dictionary<string, object>? Delivery, Dictionary<string, object>? Order, string? DeliveryStatus, string? OrderStatus);

    private async Task<TradeRows> ReadTradeAsync(string? deliveryId, string? orderId)
    {
        var delivery = string.IsNullOrEmpty(deliveryId)
            ? null
            : await _deliveryRepo!.GetByIdAsync(deliveryId, consistentRead: true);
        var order = string.IsNullOrEmpty(orderId)
            ? null
            : await _orderRepo!.GetByIdAsync(orderId, consistentRead: true);
        return new TradeRows(delivery, order,
            delivery == null ? null : GetStringOrNull(delivery, "status"),
            order == null ? null : GetStringOrNull(order, "status"));
    }

    /// <summary>A dispute an admin already decided: the order says so, or the disputed delivery carries the verdict.</summary>
    private static bool IsResolvedDispute(TradeRows trade)
        => trade.OrderStatus == "dispute_resolved"
           || (trade.DeliveryStatus == "disputed" && trade.Delivery != null
               && !string.IsNullOrEmpty(GetStringOrNull(trade.Delivery, "disputeResolution")));

    /// <summary>
    /// Escrow statuses that hold a trade's money or paid it out, for the double-escrow check (FRD-03: held too).
    /// FUP-41: built from the admin refund's rule (<see cref="EscrowService.OrderEscrowPaidStatuses"/>, which has
    /// <c>completed</c>: an order escrow that paid out in full) plus <c>initiated</c> (a payment that may still
    /// come), so the sweeps never pay a second escrow the admin exit would call a double payment.
    /// </summary>
    internal static readonly IReadOnlySet<string> MoneyHoldingEscrowStatuses =
        new HashSet<string>(EscrowService.OrderEscrowPaidStatuses.Append("initiated"), StringComparer.Ordinal);

    /// <summary>
    /// ESC-10: the escrow names an order whose own escrow (<c>escrow-order-{orderId}</c>) also holds the
    /// trade's money or paid it out: two payments for one trade, so neither sweep settles this one (a person
    /// decides). Checked before any other read, and before a freeze, which would land on the order's escrow.
    /// </summary>
    private async Task<bool> IsDoubleEscrowAsync(Dictionary<string, object> escrow)
    {
        var orderId = GetStringOrNull(escrow, "orderId");
        if (string.IsNullOrEmpty(orderId) || $"escrow-order-{orderId}" == GetString(escrow, "escrowId"))
        {
            return false;
        }

        var orderEscrow = await _escrowRepo.GetByIdAsync($"escrow-order-{orderId}", consistentRead: true);
        return orderEscrow != null && MoneyHoldingEscrowStatuses.Contains(GetString(orderEscrow, "status"));
    }

    /// <summary>
    /// ESC-10 (FUP-28): the auto-release pays only a delivery that is <c>delivered</c>, behind an order
    /// that is in flight (<c>accepted</c> to <c>disbursing</c>: the order may lag the delivery) or none.
    /// Both are read strongly consistent; a read that throws fails the row (its alarm line), nothing
    /// paid. A double escrow blocks first; a disputed trade is frozen (<see cref="FreezeDisputedTradeAsync"/>);
    /// a resolved dispute, any other mismatch and a missing repository block, audited once with one alarm line.
    /// </summary>
    private async Task<TradeCheck> CheckReleaseTradeAsync(Dictionary<string, object> escrow, ILambdaContext context)
    {
        var deliveryId = GetStringOrNull(escrow, "deliveryId");
        var orderId = GetStringOrNull(escrow, "orderId");
        if (_deliveryRepo == null || (!string.IsNullOrEmpty(orderId) && _orderRepo == null))
        {
            return await BlockSettlementAsync(escrow, "release", "repo_unavailable", null, context);
        }

        if (await IsDoubleEscrowAsync(escrow))
        {
            return await BlockSettlementAsync(escrow, "release", "double_escrow", null, context);
        }

        if (string.IsNullOrEmpty(deliveryId))
        {
            return await BlockSettlementAsync(escrow, "release", "no_delivery", null, context);
        }

        var trade = await ReadTradeAsync(deliveryId, orderId);
        if (trade.Delivery == null)
        {
            return await BlockSettlementAsync(escrow, "release", "delivery_missing", trade, context);
        }

        if (IsResolvedDispute(trade))
        {
            return await BlockSettlementAsync(escrow, "release", "dispute_resolved", trade, context);
        }

        if (trade.DeliveryStatus == "disputed" || trade.OrderStatus == "disputed")
        {
            return await FreezeDisputedTradeAsync(escrow, trade, "release", context);
        }

        if (trade.DeliveryStatus != "delivered")
        {
            return await BlockSettlementAsync(
                escrow, "release", $"delivery_{StatusToken(trade.DeliveryStatus)}", trade, context);
        }

        if (!string.IsNullOrEmpty(orderId))
        {
            if (trade.Order == null)
            {
                return await BlockSettlementAsync(escrow, "release", "order_missing", trade, context);
            }

            if (ClassifyOrder(trade.OrderStatus) != OrderTradeClass.InFlight)
            {
                return await BlockSettlementAsync(
                    escrow, "release", $"order_{StatusToken(trade.OrderStatus)}", trade, context);
            }
        }

        await _escrowService.ClearSettlementBlockAsync(escrow, "release", SettlementBlockFields.GateTrade);
        return TradeCheck.Proceed;
    }

    /// <summary>
    /// ESC-10: may the 7-day refund of an expired /escrow/initiate escrow (no <c>source</c>) go ahead? It
    /// pays for its delivery, so the delivery decides, and the order (when there is one) says whether the
    /// trade is still live (<c>accepted</c> to <c>disbursing</c>). Both read strongly consistent; a read
    /// that throws fails the row. In order:
    /// <list type="bullet">
    /// <item>no repository: blocked <c>repo_unavailable</c>; the order's own escrow
    /// (<c>escrow-order-{orderId}</c>) holds or paid the money too: blocked <c>double_escrow</c>;</item>
    /// <item>order missing: ESC-06's rule (skipped; from the cap <c>ADMIN_QUEUE_OVERDUE reason=order_missing</c>);</item>
    /// <item>a resolved dispute: blocked; a disputed delivery or order: frozen; no delivery row: blocked;
    /// an order status without a class: blocked;</item>
    /// <item><c>delivered</c>: stamped for the release sweep; <c>pickedUp</c> or <c>inTransit</c>: held
    /// (<see cref="HoldLiveTradeAsync"/>) unless the order ended (blocked <c>delivery_moving</c>);
    /// <c>pending</c> or <c>cancelled</c> behind a live order: held; <c>pending</c> otherwise: the delivery is
    /// cancelled first (a lost race defers), then refunded; <c>cancelled</c> otherwise: refunded.</item>
    /// </list>
    /// </summary>
    private async Task<TradeCheck> CheckInitiateRefundAsync(
        Dictionary<string, object> escrow, DateTime now, ILambdaContext context)
    {
        var escrowId = GetString(escrow, "escrowId");
        var deliveryId = GetStringOrNull(escrow, "deliveryId");
        var orderId = GetStringOrNull(escrow, "orderId");
        if (_deliveryRepo == null || (!string.IsNullOrEmpty(orderId) && _orderRepo == null))
        {
            return await BlockSettlementAsync(escrow, "refund", "repo_unavailable", null, context);
        }

        if (await IsDoubleEscrowAsync(escrow))
        {
            return await BlockSettlementAsync(escrow, "refund", "double_escrow", null, context);
        }

        var trade = await ReadTradeAsync(deliveryId, orderId);
        if (!string.IsNullOrEmpty(orderId) && trade.Order == null)
        {
            var capAt = HoldCapAt(GetString(escrow, "createdAt"));
            if (capAt == null || now >= capAt.Value)
            {
                await EnterHoldCapQueueAsync(escrow, null, orderId, now, capAt, context);
            }

            context.Logger.LogWarning(
                $"Escrow {MoneyAlarmLog.LogId(escrowId)} expired but its order {MoneyAlarmLog.LogId(orderId)} is missing, "
                + "skipping refund; needs reconciliation.");
            return TradeCheck.Deferred;
        }

        if (IsResolvedDispute(trade))
        {
            return await BlockSettlementAsync(escrow, "refund", "dispute_resolved", trade, context);
        }

        if (trade.DeliveryStatus == "disputed" || trade.OrderStatus == "disputed")
        {
            return await FreezeDisputedTradeAsync(escrow, trade, "refund", context);
        }

        if (trade.Delivery == null)
        {
            return await BlockSettlementAsync(escrow, "refund", "delivery_missing", trade, context);
        }

        var orderClass = trade.Order == null ? OrderTradeClass.Unknown : ClassifyOrder(trade.OrderStatus);
        if (trade.Order != null && orderClass == OrderTradeClass.Unknown)
        {
            return await BlockSettlementAsync(escrow, "refund", $"order_{StatusToken(trade.OrderStatus)}", trade, context);
        }

        var live = orderClass == OrderTradeClass.InFlight;
        switch (trade.DeliveryStatus)
        {
            case "delivered":
                // The release sweep pays it once the escrow carries the confirmation.
                await StampIfDeliveredAsync(escrow, trade.Delivery, context);
                return TradeCheck.Deferred;
            case "pickedUp" or "inTransit":
                return live || trade.Order == null
                    ? await HoldLiveTradeAsync(escrow, trade.Order, orderId, now, context)
                    : await BlockSettlementAsync(escrow, "refund", "delivery_moving", trade, context);
            case "pending" or "cancelled":
                if (live)
                {
                    return await HoldLiveTradeAsync(escrow, trade.Order, orderId, now, context);
                }

                break;
            default:
                return await BlockSettlementAsync(
                    escrow, "refund", $"delivery_{StatusToken(trade.DeliveryStatus)}", trade, context);
        }

        // FRD-03: the risk gate, before the pending delivery is cancelled and the refund made, so a
        // refund the gate holds or skips leaves the delivery as it is.
        if (await HoldsSettlementAsync(escrow, "escrowed", EscrowHoldFields.ForRefund, "auto-refund", null, context))
        {
            return TradeCheck.Deferred;
        }

        if (trade.DeliveryStatus == "pending")
        {
            // D3: a pickup after the refund would move goods nobody pays for, so the delivery goes first.
            if (!await _deliveryRepo.TryCancelPendingAsync(deliveryId!))
            {
                context.Logger.LogInformation(
                    $"ESCROW_REFUND_DELIVERY_CANCEL_LOST escrowId={MoneyAlarmLog.LogId(escrowId)} deliveryId={MoneyAlarmLog.LogId(deliveryId)}; the next run decides again.");
                return TradeCheck.Deferred;
            }

            _pendingDeliveriesCancelled++;
            await TransactionAuditWriter.EmitAsync(
                _transactionAuditRepo, context, string.IsNullOrEmpty(orderId) ? escrowId : orderId, "delivery", deliveryId!,
                "delivery_cancelled", "pending", "cancelled", AuditContext.ForSystem(),
                metadata: $"reason=escrow_expired;escrowId={escrowId}");
            context.Logger.LogInformation(
                $"ESCROW_REFUND_DELIVERY_CANCELLED escrowId={MoneyAlarmLog.LogId(escrowId)} deliveryId={MoneyAlarmLog.LogId(deliveryId)}");
        }

        await _escrowService.ClearSettlementBlockAsync(escrow, "refund", SettlementBlockFields.GateTrade);
        return TradeCheck.Proceed;
    }

    /// <summary>
    /// ESC-10: an /escrow/initiate escrow whose trade is still live keeps its money held like an order
    /// escrow (ESC-06): its expiry is pushed to <c>min(now + 48h, createdAt + 21 days)</c>, written only while it
    /// is a plain hold. At the cap its order enters the admin queue. Without an order there is no queue: from
    /// the cap plus 24 hours every run logs <c>ADMIN_QUEUE_OVERDUE orderId=- reason=no_order ageHours=..
    /// escrowId=..</c> (ESC-06's missing-order rule), and the block <c>hold_cap_no_order</c> is audited once.
    /// </summary>
    private async Task<TradeCheck> HoldLiveTradeAsync(
        Dictionary<string, object> escrow, Dictionary<string, object>? order, string? orderId, DateTime now,
        ILambdaContext context)
    {
        var escrowId = GetString(escrow, "escrowId");
        var createdAt = GetString(escrow, "createdAt");
        var capAt = HoldCapAt(createdAt);
        if (capAt == null || now >= capAt.Value)
        {
            if (order != null && !string.IsNullOrEmpty(orderId))
            {
                await EnterHoldCapQueueAsync(escrow, order, orderId, now, capAt, context);
                return TradeCheck.Deferred;
            }

            var overdueFor = capAt == null ? MoneyAlarmLog.QueueAlarmAfter : now - capAt.Value;
            if (overdueFor >= MoneyAlarmLog.QueueAlarmAfter)
            {
                context.Logger.LogWarning(MoneyAlarmLog.AdminQueueOverdue(
                    null, AdminQueueFields.ReasonNoOrder, (int)overdueFor.TotalHours, escrowId));
                _adminQueueOverdue++;
                // FUP-466: keyed on the hold cap, as a missing order's.
                if (await IsAdminQueueNewlyOverdueAsync(escrow, escrowId, capAt?.ToString("o"), context))
                {
                    context.Logger.LogWarning(MoneyAlarmLog.AdminQueueNewlyOverdue(
                        null, AdminQueueFields.ReasonNoOrder, (int)overdueFor.TotalHours, escrowId));
                    _adminQueueNewlyOverdue++;
                }
            }

            return await BlockSettlementAsync(escrow, "refund", "hold_cap_no_order", null, context, alarm: false);
        }

        var extendTo = now.AddHours(OrderEscrowExpiryExtensionHours);
        await _escrowRepo.TryExtendExpiryAsync(
            escrowId, createdAt, (extendTo < capAt.Value ? extendTo : capAt.Value).ToString("o"));
        context.Logger.LogInformation($"ESCROW_REFUND_HELD escrowId={MoneyAlarmLog.LogId(escrowId)} reason=trade_live");
        return TradeCheck.Deferred;
    }

    /// <summary>
    /// ESC-10: freeze refusals a later run cannot change, so the freeze is not asked again. FUP-32: a
    /// scheduled refund (<c>refundReason</c>) is never removed from the escrow, so it is one of them.
    /// </summary>
    private static readonly HashSet<string> PermanentFreezeRefusals = new(StringComparer.Ordinal)
    {
        "freeze_other_escrow", "freeze_other_delivery", "freeze_not_held", "freeze_no_escrow", "freeze_refund_scheduled"
    };

    /// <summary>
    /// ESC-10: a sweep found the delivery or the order disputed while the escrow is still <c>escrowed</c>
    /// (rows left from before ESC-07). The money is frozen through the ESC-07 delivery dispute path, and
    /// only when that path freezes this very escrow (it prefers <c>escrow-order-{orderId}</c>); then the
    /// delivery and order follow (<see cref="EscrowService.MirrorDisputeAsync"/>), like every dispute path.
    /// A lock or queue entry that appeared since the read defers; any other outcome blocks
    /// (<c>freeze_&lt;outcome&gt;</c>, audited once with one alarm line), and a refusal that cannot change is
    /// not asked again.
    /// </summary>
    private async Task<TradeCheck> FreezeDisputedTradeAsync(
        Dictionary<string, object> escrow, TradeRows trade, string op, ILambdaContext context)
    {
        var escrowId = GetString(escrow, "escrowId");
        var deliveryId = GetStringOrNull(escrow, "deliveryId");
        var orderId = GetStringOrNull(escrow, "orderId");
        if (string.IsNullOrEmpty(deliveryId))
        {
            return await BlockSettlementAsync(escrow, op, "order_disputed", trade, context);
        }

        var prefix = SettlementBlockFields.Prefix(op, SettlementBlockFields.GateTrade);
        var stored = GetStringOrNull(escrow, SettlementBlockFields.Reason);
        if (stored != null && stored.StartsWith(prefix, StringComparison.Ordinal)
            && PermanentFreezeRefusals.Contains(stored[prefix.Length..]))
        {
            return await BlockSettlementAsync(escrow, op, stored[prefix.Length..], trade, context);
        }

        var disputedBy = (trade.Delivery == null ? null : GetStringOrNull(trade.Delivery, "disputedBy"))
                         ?? (trade.Order == null ? null : GetStringOrNull(trade.Order, "disputedBy"))
                         ?? EscrowService.SystemActor;
        var result = await _escrowService.FreezeForDeliveryDisputeAsync(deliveryId, orderId, disputedBy,
            "Frozen by the hourly sweep: the delivery or order was already disputed.");
        if (result.EscrowId == escrowId && result.MayMirror)
        {
            await _escrowService.MirrorDisputeAsync(escrowId, orderId, deliveryId, disputedBy,
                (trade.Delivery == null ? null : GetStringOrNull(trade.Delivery, "disputeReason")) ?? "other",
                markDelivery: true);
            _disputesFrozen++;
            context.Logger.LogWarning($"ESCROW_SWEEP_DISPUTE_FROZEN escrowId={MoneyAlarmLog.LogId(escrowId)} op={op}");
            return TradeCheck.Frozen;
        }

        if (result.EscrowId == escrowId
            && result.Outcome is DeliveryDisputeFreeze.RefusedManualPayout or DeliveryDisputeFreeze.RefusedSettlementInFlight)
        {
            context.Logger.LogInformation(
                $"ESCROW_SWEEP_FREEZE_DEFERRED escrowId={MoneyAlarmLog.LogId(escrowId)} outcome={result.Outcome}");
            return TradeCheck.Deferred;
        }

        var reason = result.EscrowId != null && result.EscrowId != escrowId
            ? "freeze_other_escrow"
            : result.Outcome switch
            {
                DeliveryDisputeFreeze.RefusedOtherDelivery => "freeze_other_delivery",
                DeliveryDisputeFreeze.RefusedNotHeld => "freeze_not_held",
                DeliveryDisputeFreeze.NoEscrow => "freeze_no_escrow",
                DeliveryDisputeFreeze.RefusedRefundScheduled => "freeze_refund_scheduled",
                _ => "freeze_refused"
            };
        return await BlockSettlementAsync(escrow, op, reason, trade, context);
    }

    /// <summary>
    /// ESC-10: the order and delivery check blocks this settlement. Logged every run
    /// (<c>ESCROW_SETTLEMENT_BLOCKED</c>, not an alarm token), stored and audited once per reason
    /// (<c>auto_release_blocked</c>, <c>auto_refund_blocked</c>), and with <paramref name="alarm"/> one
    /// <c>ESCROW_SETTLEMENT_FAILED</c> line when the reason is first stored.
    /// </summary>
    private async Task<TradeCheck> BlockSettlementAsync(
        Dictionary<string, object> escrow, string op, string reason, TradeRows? trade, ILambdaContext context,
        bool alarm = true)
    {
        var escrowId = GetString(escrow, "escrowId");
        var action = op == "release" ? "auto_release_blocked" : "auto_refund_blocked";
        if (op == "release")
        {
            _releaseBlocked++;
        }
        else
        {
            _refundBlocked++;
        }

        context.Logger.LogWarning(
            $"ESCROW_SETTLEMENT_BLOCKED escrowId={MoneyAlarmLog.LogId(escrowId)} op={op} reason={reason}");
        await _escrowService.NoteSettlementBlockedAsync(escrow, "escrowed",
            SettlementBlockFields.Value(op, SettlementBlockFields.GateTrade, reason), action,
            $"reason={reason};orderStatus={StatusToken(trade?.OrderStatus)};deliveryStatus={StatusToken(trade?.DeliveryStatus)}",
            alarm ? action : null);
        return TradeCheck.Blocked;
    }

    /// <summary>A status inside a reason code or a log line: letters, digits and <c>_</c>, at most 32; <c>-</c> when there is none.</summary>
    private static string StatusToken(string? status)
    {
        if (status == null)
        {
            return "-";
        }

        var token = new string(status.Where(c => char.IsAsciiLetterOrDigit(c) || c == '_').Take(32).ToArray());
        return token.Length == 0 ? "unknown" : token;
    }

    // ──────────────────────────────────────────────
    // Helpers
    // ──────────────────────────────────────────────

    private async Task AppendAuditAsync(
        string escrowId, string action, string fromState, string toState,
        string actor, string? telebirrRef = null, string? metadata = null)
    {
        var auditEntry = new Dictionary<string, object>
        {
            { "auditId", $"audit-{Guid.NewGuid():N}" },
            { "escrowId", escrowId },
            { "action", action },
            { "fromState", fromState },
            { "toState", toState },
            { "actor", actor },
            { "timestamp", DateTime.UtcNow.ToString("o") }
        };

        if (telebirrRef != null)
        {
            auditEntry["telebirrRef"] = telebirrRef;
        }

        if (metadata != null)
        {
            auditEntry["metadata"] = metadata;
        }

        await _auditRepo.AppendAsync(auditEntry);
    }

    private static string GetString(Dictionary<string, object> item, string key)
        => item.TryGetValue(key, out var value) ? value.ToString() ?? "" : "";

    private static string? GetStringOrNull(Dictionary<string, object> item, string key)
        => item.TryGetValue(key, out var value) ? value.ToString() : null;

    /// <summary>
    /// Money-safety backstop (the admin queue review's repair; the refund sweep's safety net takes the
    /// same steps inline, keeping the linked delivery it read for its order check): if this escrow's linked
    /// delivery is actually "delivered" but the escrow was never stamped (e.g. the inline stamp
    /// at confirmation time failed transiently), stamp deliveryConfirmedAt +
    /// disputeWindowEndsAt now so the auto-release cron pays the farmer, and return
    /// true so the caller SKIPS the refund. Returns false when the delivery is not
    /// confirmed (a genuine timeout → refund proceeds). Best-effort: a stamp failure
    /// still returns true so we never refund a delivered order.
    /// FUP-66 and FUP-191: an order escrow whose link names no delivery, or a cancelled one, is
    /// checked through <paramref name="order"/>'s active delivery (<see cref="StampThroughActiveDeliveryAsync"/>).
    /// </summary>
    private async Task<bool> IsDeliveryConfirmedAndStampAsync(
        Dictionary<string, object> escrow, ILambdaContext context, Dictionary<string, object>? order)
    {
        if (_deliveryRepo == null)
        {
            return false;
        }

        var deliveryId = GetStringOrNull(escrow, "deliveryId");
        if (string.IsNullOrEmpty(deliveryId))
        {
            return await StampThroughActiveDeliveryAsync(escrow, order, context);
        }

        var linked = await _deliveryRepo.GetByIdAsync(deliveryId);
        if (await StampIfDeliveredAsync(escrow, linked, context))
        {
            return true;
        }

        return IsCancelledDelivery(linked) && await StampThroughActiveDeliveryAsync(escrow, order, context);
    }

    /// <summary>
    /// FUP-66 and FUP-191: an order escrow (<c>escrow-order-{orderId}</c>) whose own link names no delivery
    /// (the link write failed), or names a <c>cancelled</c> one whose replacement it was never re-linked to
    /// (the re-link failed, <c>ORDER_ESCROW_LINK_FAILED</c>), is checked through <paramref name="order"/>'s
    /// <c>activeDeliveryId</c>: a delivery other than the linked one, read strongly consistent, that names the
    /// same order. When it is <c>delivered</c> the escrow is stamped as <see cref="StampIfDeliveredAsync"/>
    /// stamps (the stamp does not link the escrow) and the answer is true, so it is never refunded. A delivery
    /// an admin cancelled after pickup keeps the order's slot, so it is never replaced and never passes.
    /// </summary>
    private async Task<bool> StampThroughActiveDeliveryAsync(
        Dictionary<string, object> escrow, Dictionary<string, object>? order, ILambdaContext context)
    {
        var orderId = GetStringOrNull(escrow, "orderId");
        var activeDeliveryId = order == null ? null : GetStringOrNull(order, "activeDeliveryId");
        if (_deliveryRepo == null
            || string.IsNullOrEmpty(orderId) || string.IsNullOrEmpty(activeDeliveryId)
            || string.Equals(activeDeliveryId, GetStringOrNull(escrow, "deliveryId"), StringComparison.Ordinal)
            || !string.Equals(GetString(escrow, "escrowId"), $"escrow-order-{orderId}", StringComparison.Ordinal)
            || !string.Equals(GetStringOrNull(order!, "orderId"), orderId, StringComparison.Ordinal))
        {
            return false;
        }

        var delivery = await _deliveryRepo.GetByIdAsync(activeDeliveryId, consistentRead: true);
        if (delivery == null || !string.Equals(GetStringOrNull(delivery, "orderId"), orderId, StringComparison.Ordinal))
        {
            return false;
        }

        // StampIfDeliveredAsync names the delivery it stamps through in its log line.
        var named = new Dictionary<string, object>(escrow) { ["deliveryId"] = activeDeliveryId };
        return await StampIfDeliveredAsync(named, delivery, context);
    }

    /// <summary>FUP-191: a delivery row read as <c>cancelled</c> (terminal, so a lagging read never shows it wrongly).</summary>
    private static bool IsCancelledDelivery(Dictionary<string, object>? delivery)
        => delivery != null && GetStringOrNull(delivery, "status") == "cancelled";

    /// <summary>
    /// The stamp of <see cref="IsDeliveryConfirmedAndStampAsync"/> for a delivery already read (ESC-10:
    /// the /escrow/initiate refund check reads it strongly consistent). True when it is delivered.
    /// </summary>
    private async Task<bool> StampIfDeliveredAsync(
        Dictionary<string, object> escrow, Dictionary<string, object>? delivery, ILambdaContext context)
    {
        var deliveryStatus = delivery != null && delivery.TryGetValue("status", out var ds)
            ? ds?.ToString()
            : null;
        if (deliveryStatus != "delivered")
        {
            return false; // not confirmed: a real timeout, let the refund proceed
        }

        var escrowId = GetString(escrow, "escrowId");
        var deliveryId = GetStringOrNull(escrow, "deliveryId");
        try
        {
            var confirmedAt = (delivery!.TryGetValue("confirmedAt", out var ca) ? ca?.ToString() : null)
                ?? DateTime.UtcNow.ToString("o");
            var windowBase = DateTime.TryParse(confirmedAt, CultureInfo.InvariantCulture,
                DateTimeStyles.RoundtripKind, out var cdt) ? cdt : DateTime.UtcNow;
            var fields = new Dictionary<string, object>
            {
                { "deliveryConfirmedAt", confirmedAt },
                { "disputeWindowEndsAt", windowBase.AddHours(48).ToString("o") }
            };

            // FRD-13: the same payout delay as the stamp at delivery confirm (sync).
            PayoutDelayDecision? delay = null;
            if (PayoutDelay != null)
            {
                delay = await PayoutDelay.DecideAsync(escrow, GetStringOrNull(delivery, "truckerId"), windowBase,
                    windowBase.AddHours(48), DateTime.UtcNow);
                fields[PayoutDelayPolicy.ReleaseNotBeforeField] = delay.Value.ReleaseNotBeforeIso;
            }

            await _escrowRepo.UpdateStatusAsync(
                escrowId,
                GetString(escrow, "createdAt"),
                newStatus: "escrowed",
                expectedCurrentStatus: "escrowed",
                additionalFields: fields);
            if (delay is { } decided)
            {
                context.Logger.LogInformation(decided.LogLine(escrowId));
            }

            context.Logger.LogWarning(
                $"Escrow {MoneyAlarmLog.LogId(escrowId)}: delivery {MoneyAlarmLog.LogId(deliveryId)} was delivered but escrow was unstamped; "
                + "stamped now to trigger auto-release (refund averted).");
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"{MoneyAlarmLog.EscrowDeliveryStampFailedToken} escrowId={MoneyAlarmLog.LogId(escrowId)} "
                + $"deliveryId={MoneyAlarmLog.LogId(deliveryId)} source=escrow-cron reason=[{ex.GetType().Name}]: "
                + "failed to stamp a delivered-but-unstamped escrow; no refund (the order was delivered), the next run retries.");
        }
        return true; // delivery was confirmed → never refund
    }

    /// <summary>
    /// Create the Telebirr gateway based on the TELEBIRR_MOCK environment variable.
    /// Set TELEBIRR_MOCK=true in development/staging to use the mock gateway.
    /// In production (TELEBIRR_MOCK absent or false), this throws to prevent
    /// accidental mock usage with real user funds.
    /// </summary>
    private static ITelebirrGateway CreateTelebirrGateway()
    {
        var useMock = string.Equals(
            Environment.GetEnvironmentVariable("TELEBIRR_MOCK"),
            "true",
            StringComparison.OrdinalIgnoreCase);

        if (useMock)
        {
            return new MockTelebirrGateway();
        }

        // Real gateway: local sandbox simulator or the live Telebirr sandbox,
        // selected purely by config (TELEBIRR_LOCAL_CREDENTIALS_FILE / TELEBIRR_SECRET_ARN).
        return TelebirrGatewayFactory.CreateGateway(TelebirrGatewayFactory.LoadConfigOrThrow());
    }
}
