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
/// Admin Lambda handler for all /admin/* endpoints.
/// Requires admin role in JWT claims. Routes based on HTTP method and path segments.
///
/// Endpoints:
/// - GET  /admin/dashboard/stats        → KPI aggregation
/// - GET  /admin/escrows                → paginated escrow list
/// - GET  /admin/escrows/{id}           → single escrow detail
/// - GET  /admin/escrows/{id}/audit     → audit trail
/// - GET  /admin/disputes               → disputed escrows
/// - POST /admin/disputes/{id}/resolve  → resolve dispute
/// - GET  /admin/disputes/{id}/evidence → the dispute's evidence package (admin group only, FRD-14)
/// - GET  /admin/fraud-signals          → fraud signals list
/// - POST /admin/fraud-signals/{id}/action → review fraud signal
/// - GET  /admin/listing-reports        → buyers' reports of listings (FUP-67)
/// - POST /admin/listing-reports/{listingId}/review → decide a listing's open reports
/// - GET  /admin/users                  → user list with search
/// - GET  /admin/users/{id}             → user detail
/// - POST /admin/users/{id}/action      → suspend/verify/change role
/// - GET  /admin/health/overview        → system health metrics
/// - GET  /admin/compliance/summary     → NBE compliance
/// - GET  /admin/analytics/revenue      → commission analytics
/// - GET  /admin/analytics/transactions → volume metrics
/// - GET  /admin/transactions           → transaction monitor list (order-anchored)
/// - GET  /admin/transactions/{orderId} → stitched transaction detail + timeline
/// - GET  /admin/payouts/manual         → manual payout queue (ESC-02)
/// - POST /admin/payouts/{escrowId}/{ref}/complete → record an admin-paid leg (admin group only)
/// - POST /admin/payouts/{escrowId}/{ref}/claim    → claim a leg before paying it (admin group only, FUP-05)
/// - POST /admin/payouts/{escrowId}/{ref}/unclaim  → give a claimed leg back (admin group only, FUP-05)
/// - POST /admin/payouts/{escrowId}/{ref}/correct  → replace a recorded leg's portal reference (admin group only, FUP-218)
/// - GET  /admin/payments/unapplied      → captured payments the webhook did not apply (FUP-02)
/// - POST /admin/payments/{orderId}/refund-manual → record their manual refund (admin group only)
/// - GET  /admin/deliveries/{id}/trail → the trip trail of a delivery, dispute evidence (admin group only, LT-13)
/// - POST /admin/deliveries/{id}/cancel → cancel a delivery after pickup once its money is decided (admin group only, FUP-19)
/// - GET  /admin/escrows/{id}/ledger   → the escrow's ledger rows, read only (ESC-24)
/// - GET  /admin/orders/queue          → stuck orders: the admin queue or a passed deadline (ESC-24)
/// - POST /admin/orders/{orderId}/reopen-pickup → re-open a judged pickup (admin group only, FUP-287)
/// - POST /admin/orders/{orderId}/commission → another commission rate on an unpaid order (admin group only, order-lifecycle 2.26.0)
/// - GET  /admin/users/{id}/reputation → a user's reputation, restrictions and events (admin group only, ESC-32)
/// - POST /admin/users/{id}/reputation → tag, untag, restrict or lift (admin group only, ESC-32)
/// - POST /admin/users/{id}/reputation/events/{eventId}/decision → excuse or uphold one event (admin group only, ESC-32)
/// - GET  /admin/reputation/appeals    → the appeals queue (admin group only, ESC-32)
/// - GET  /admin/manual/{slug}         → the administrator manual: chapter list (index) or one chapter (admin group only)
/// </summary>
public partial class AdminFunction
{
    private readonly IAmazonDynamoDB _dynamoDb;
    private readonly string _escrowsTable;
    private readonly string _escrowAuditTable;
    private readonly string _transactionAuditTable;
    private readonly string _fraudSignalsTable;
    private readonly string _usersTable;
    private readonly string _cropsTable;
    private readonly string _tripsTable;
    private readonly string _ordersTable;
    private readonly string _deliveriesTable;
    private readonly string _paymentsTable;

    // FUP-02: the refund claim rows of the unapplied payment queue (PutItem only).
    private readonly string _escrowIdempotencyTable;

    // LT-13: the check-ins of the delivery trail (Query only).
    private readonly string _tripLocationsTable;

    /// <summary>The server clock of the delivery trail (its open window); tests set it.</summary>
    internal Func<DateTime> Clock { get; init; } = () => DateTime.UtcNow;

    /// <summary>WC-281: <c>PAYMENTS_ENABLED</c>. Off is Lite mode (lite-mode.md); tests set it.</summary>
    internal bool PaymentsEnabled { get; init; } = LiteFlags.PaymentsEnabled;

    /// <summary>WC-281: <c>FAYDA_REQUIRED</c>. Off, no user action marks an account Fayda verified.</summary>
    internal bool FaydaRequired { get; init; } = LiteFlags.FaydaRequired;

    private bool Lite => !PaymentsEnabled;

    /// <summary>
    /// ESC-20: the escrow ledger table (<c>ESCROW_LEDGER_TABLE</c>): the manual payout queue lists and records its
    /// rows, and the unapplied payment record refuses a duplicate payment the ledger refunds. Empty: no ledger.
    /// </summary>
    internal string LedgerTable { get; init; } = Environment.GetEnvironmentVariable(EscrowLedgerConfig.TableVariable) ?? "";

    /// <summary>
    /// FUP-196: the ratings table (<c>RATINGS_TABLE</c>). Set, <c>change_role</c> rebuilds the user's stored
    /// rating for the new role in the role write (<see cref="RatingRoleRebuild"/>); empty, the plain role write.
    /// </summary>
    internal string RatingsTable { get; init; } = Environment.GetEnvironmentVariable("RATINGS_TABLE") ?? "";

    /// <summary>The rebuild's wait between attempts (<see cref="RatingRoleRebuild.Delay"/>); null keeps its own. Tests set it.</summary>
    internal Func<int, Task>? RoleRebuildDelayOverride { get; init; }

    private Func<int, Task> RoleRebuildDelay => RoleRebuildDelayOverride ?? RatingRoleRebuild.DefaultDelay;

    private IEscrowLedgerRepository? LedgerRepository()
        => string.IsNullOrEmpty(LedgerTable) || string.IsNullOrEmpty(_escrowsTable) || string.IsNullOrEmpty(_escrowAuditTable)
            ? null
            : new EscrowLedgerRepository(_dynamoDb, LedgerTable, _escrowsTable, _escrowAuditTable);

    // Account controls that must reach Cognito (disable, global sign-out, role
    // attribute); null in tests that only exercise DynamoDB behaviour.
    private readonly ICognitoAuthService? _cognitoAuth;

    public AdminFunction()
    {
        _dynamoDb = new AmazonDynamoDBClient();
        var clientId = Environment.GetEnvironmentVariable("COGNITO_CLIENT_ID");
        var userPoolId = Environment.GetEnvironmentVariable("COGNITO_USER_POOL_ID");
        if (!string.IsNullOrEmpty(clientId) && !string.IsNullOrEmpty(userPoolId))
        {
            _cognitoAuth = new CognitoAuthService(
                new Amazon.CognitoIdentityProvider.AmazonCognitoIdentityProviderClient(), clientId, userPoolId);
        }
        _escrowsTable = Environment.GetEnvironmentVariable("ESCROWS_TABLE") ?? "";
        _escrowAuditTable = Environment.GetEnvironmentVariable("ESCROW_AUDIT_TABLE") ?? "";
        _transactionAuditTable = Environment.GetEnvironmentVariable("TRANSACTION_AUDIT_TABLE") ?? "";
        _fraudSignalsTable = Environment.GetEnvironmentVariable("FRAUD_SIGNALS_TABLE") ?? "";
        _usersTable = Environment.GetEnvironmentVariable("USERS_TABLE") ?? "";
        _cropsTable = Environment.GetEnvironmentVariable("CROPS_TABLE") ?? "";
        _tripsTable = Environment.GetEnvironmentVariable("TRIPS_TABLE") ?? "";
        _ordersTable = Environment.GetEnvironmentVariable("ORDERS_TABLE") ?? "";
        _deliveriesTable = Environment.GetEnvironmentVariable("DELIVERIES_TABLE") ?? "";
        _paymentsTable = Environment.GetEnvironmentVariable("PAYMENTS_TABLE") ?? "";
        _escrowIdempotencyTable = Environment.GetEnvironmentVariable("ESCROW_IDEMPOTENCY_TABLE") ?? "";
        _tripLocationsTable = Environment.GetEnvironmentVariable("TRIP_LOCATIONS_TABLE") ?? "";
    }

    /// <summary>
    /// Test/DI constructor: inject the DynamoDB client and the users table name so the
    /// handler can be exercised without a live AWS client. Other table names default to
    /// empty (their handlers short-circuit on empty table names).
    /// </summary>
    internal AdminFunction(IAmazonDynamoDB dynamoDb, string usersTable, string fraudSignalsTable = "",
        ICognitoAuthService? cognitoAuth = null, string escrowsTable = "", string transactionAuditTable = "")
    {
        _dynamoDb = dynamoDb;
        _usersTable = usersTable;
        _cognitoAuth = cognitoAuth;
        _escrowsTable = escrowsTable;
        _escrowAuditTable = "";
        _transactionAuditTable = transactionAuditTable;
        _fraudSignalsTable = fraudSignalsTable;
        _cropsTable = "";
        _tripsTable = "";
        _ordersTable = "";
        _deliveriesTable = "";
        _paymentsTable = "";
        _escrowIdempotencyTable = "";
        _tripLocationsTable = "";
    }

    /// <summary>
    /// Test/DI constructor for the transaction-monitor endpoints: inject the client
    /// plus the tables those handlers touch (orders + escrows + deliveries + escrow
    /// audit, and trip-locations for the delivery trail). Unrelated table names
    /// default to empty.
    /// </summary>
    internal AdminFunction(
        IAmazonDynamoDB dynamoDb,
        string usersTable,
        string ordersTable,
        string escrowsTable,
        string deliveriesTable,
        string escrowAuditTable,
        string transactionAuditTable = "",
        string escrowIdempotencyTable = "",
        string tripLocationsTable = "",
        string tripsTable = "",
        string cropsTable = "",
        string fraudSignalsTable = "")
    {
        _dynamoDb = dynamoDb;
        _usersTable = usersTable;
        _ordersTable = ordersTable;
        _escrowsTable = escrowsTable;
        _deliveriesTable = deliveriesTable;
        _escrowAuditTable = escrowAuditTable;
        _transactionAuditTable = transactionAuditTable;
        _fraudSignalsTable = fraudSignalsTable;
        _cropsTable = cropsTable;
        _tripsTable = tripsTable;
        _paymentsTable = "";
        _escrowIdempotencyTable = escrowIdempotencyTable;
        _tripLocationsTable = tripLocationsTable;
    }

    /// <summary>
    /// Marketplace roles an admin may assign via change_role. "admin" is deliberately
    /// excluded: allowing it here would let an admin escalate any account (including their
    /// own) to admin, which EscrowService trusts for fund release (CHAIN-01). Compared
    /// case-insensitively; the matched canonical lowercase value is what gets stored,
    /// matching the role-claim convention used across the server (e.g. "buyer"/"farmer").
    /// </summary>
    private static readonly string[] AssignableRoles = { "farmer", "trucker", "buyer" };

    public async Task<APIGatewayProxyResponse> FunctionHandler(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        context.Logger.LogInformation($"AdminFunction invoked: {request.HttpMethod} {request.Path}");

        if (!AdminAuthHelper.IsAdmin(request))
        {
            return AdminAuthHelper.Forbidden();
        }

        var segments = GetPathSegments(request);

        // WC-281 (lite-mode.md 1.1.3 section 8): the money routes of the full app do not exist in Lite.
        if (!PaymentsEnabled && IsMoneyRoute(request.HttpMethod, segments))
        {
            return LambdaResponse.Error(404, "ADMIN_002", "Admin endpoint not found.");
        }

        try
        {
            return (request.HttpMethod, segments) switch
            {
                ("GET", ["admin", "dashboard", "stats"]) => await HandleDashboardStatsAsync(request, context),
                ("GET", ["admin", "escrows"]) => await HandleListEscrowsAsync(request, context),
                ("GET", ["admin", "escrows", _, "audit"]) => await HandleEscrowAuditAsync(segments[2], context),
                ("GET", ["admin", "escrows", _, "ledger"]) => await HandleEscrowLedgerAsync(segments[2], request),
                ("GET", ["admin", "orders", "queue"]) => await HandleListStuckOrdersAsync(request),
                ("POST", ["admin", "orders", _, _]) => await HandleOrderActionAsync(segments[2], segments[3], request, context),
                // FRD-07: before the {id} route, which would read "held" as an escrow id.
                ("GET", ["admin", "escrows", "held"]) => await HandleListHeldEscrowsAsync(request, context),
                ("GET", ["admin", "escrows", _]) => await HandleGetEscrowAsync(segments[2], context),
                ("GET", ["admin", "disputes"]) => await HandleListDisputesAsync(request, context),
                ("POST", ["admin", "disputes", _, "resolve"]) => await HandleResolveDisputeAsync(segments[2], request, context),
                ("GET", ["admin", "disputes", _, "evidence"]) => await HandleDisputeEvidenceAsync(segments[2], request, context),
                ("GET", ["admin", "fraud-signals"]) => await HandleListFraudSignalsAsync(request, context),
                ("POST", ["admin", "fraud-signals", _, "action"]) => await HandleFraudActionAsync(segments[2], request, context),
                ("GET", ["admin", "listing-reports"]) => await HandleListListingReportsAsync(request, context),
                ("POST", ["admin", "listing-reports", _, "review"]) => await HandleReviewListingReportsAsync(segments[2], request, context),
                ("GET", ["admin", "users"]) => await HandleListUsersAsync(request, context),
                ("GET", ["admin", "users", _]) => await HandleGetUserAsync(segments[2], request, context),
                ("POST", ["admin", "users", _, "action"]) => await HandleUserActionAsync(segments[2], request, context),
                ("GET", ["admin", "health", "overview"]) => await HandleHealthOverviewAsync(context),
                ("GET", ["admin", "compliance", "summary"]) => await HandleComplianceSummaryAsync(context),
                ("GET", ["admin", "analytics", "revenue"]) => await HandleRevenueAnalyticsAsync(request, context),
                ("GET", ["admin", "analytics", "transactions"]) => await HandleTransactionAnalyticsAsync(request, context),
                ("GET", ["admin", "transactions"]) => await HandleListTransactionsAsync(request, context),
                ("GET", ["admin", "transactions", _]) => await HandleGetTransactionAsync(segments[2], context),
                ("GET", ["admin", "audit"]) => await HandleAuditLogAsync(request, context),
                ("GET", ["admin", "payouts", "manual"]) => await HandleListManualPayoutsAsync(request, context),
                ("POST", ["admin", "payouts", _, _, "complete"]) => await HandleCompleteManualPayoutAsync(segments[2], segments[3], request, context),
                ("POST", ["admin", "payouts", _, _, "claim"]) => await HandleClaimManualPayoutAsync(segments[2], segments[3], request, context, claim: true),
                ("POST", ["admin", "payouts", _, _, "unclaim"]) => await HandleClaimManualPayoutAsync(segments[2], segments[3], request, context, claim: false),
                ("POST", ["admin", "payouts", _, _, "correct"]) => await HandleCorrectPayoutReferenceAsync(segments[2], segments[3], request, context),
                ("GET", ["admin", "payments", "unapplied"]) => await HandleListUnappliedPaymentsAsync(request),
                ("POST", ["admin", "payments", _, "refund-manual"]) => await HandleRecordManualRefundAsync(segments[2], request, context),
                ("GET", ["admin", "deliveries", _, "trail"]) => await HandleDeliveryTrailAsync(segments[2], request, context),
                ("POST", ["admin", "deliveries", _, _]) => await HandleDeliveryActionAsync(segments[2], segments[3], request, context),
                ("GET", ["admin", "users", _, "reputation"]) => await HandleGetReputationAsync(segments[2], request, context),
                ("POST", ["admin", "users", _, "reputation"]) => await HandleReputationActionAsync(segments[2], request, context),
                ("POST", ["admin", "users", _, "reputation", "events", _, "decision"]) => await HandleReputationDecisionAsync(segments[2], segments[5], request, context),
                ("GET", ["admin", "reputation", "appeals"]) => await HandleListReputationAppealsAsync(request, context),
                ("GET", ["admin", "manual", _]) => HandleManualChapter(segments[2], request),
                _ => LambdaResponse.Error(404, "ADMIN_002", "Admin endpoint not found.")
            };
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"AdminFunction error: [{ex.GetType().Name}]");
            return LambdaResponse.Error(500, "ADMIN_500", "Internal server error.");
        }
    }

    /// <summary>
    /// WC-281 (lite-mode.md 1.1.3 section 8): the routes that move or record money, or move an order or a
    /// delivery of the full app. Lite answers them 404 <c>ADMIN_002</c>: escrows, disputes, payouts,
    /// payments, the revenue analytics, and every admin action on an order (commission change, pickup and
    /// no-show re-open, drop-off extension) or on a delivery (cancel). The Lite stack does not deploy the
    /// escrow, dispute, payout, payment and revenue routes, so API Gateway answers its own 404 for those
    /// and this is a second guard; the order and delivery actions are still routed and are refused here.
    /// The read-only monitors (transactions, the order queue, the delivery trail) stay.
    /// </summary>
    internal static bool IsMoneyRoute(string? method, string[] segments) => (method, segments) switch
    {
        (_, ["admin", "escrows" or "disputes" or "payouts" or "payments", ..]) => true,
        (_, ["admin", "analytics", "revenue"]) => true,
        ("POST", ["admin", "orders", _, _]) => true,
        ("POST", ["admin", "deliveries", _, _]) => true,
        _ => false
    };

    // ──────────────────────────────────────────────
    // Dashboard
    // ──────────────────────────────────────────────

    private async Task<APIGatewayProxyResponse> HandleDashboardStatsAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        var usersCount = await ScanCountAsync(_usersTable);
        // Roles are stored lowercase (validated case-insensitively, persisted
        // verbatim from the lowercase wire value); the DynamoDB filter is
        // case-sensitive, so capitalized values matched nothing and counted 0.
        // FUP-555: no index has role as its whole partition key, so these stay filtered Scans.
        var farmersCount = await ScanCountWithFilterAsync(_usersTable, "role", "farmer");
        var truckersCount = await ScanCountWithFilterAsync(_usersTable, "role", "trucker");
        var buyersCount = await ScanCountWithFilterAsync(_usersTable, "role", "buyer");
        var escrowsCount = await ScanCountAsync(_escrowsTable);
        // Funded-but-not-released escrows are persisted as "escrowed" (EscrowService
        // sets this after a successful Telebirr hold). "held" means frozen for fraud review
        // (FRD-03) and has its own count below (FRD-07).
        var activeEscrows = await EscrowStatusCountAsync("escrowed");
        var disputedEscrows = await EscrowStatusCountAsync("disputed");
        var ordersCount = await ScanCountAsync(_ordersTable);
        // Crops are created with status "available" (never "active"); the old
        // filter counted 0. Valid crop statuses: available/reserved/sold/deleted.
        // FUP-555: one partition of the crops' status index, not a Scan (see CropStatusIndex).
        var activeListings = await QueryCountAsync(_cropsTable, CropStatusIndex, "available");
        // FRD-07: the review backlog, counted on the sparse status index. Credit and whitelist rows carry
        // no status, so the index never holds them (FRD-05 filtered them out of a Scan).
        var fraudSignalsCount = await QueryCountAsync(
            _fraudSignalsTable, FraudStatusIndex, FraudStatusPending, ScanFilter.SignalRowsOnly);
        // FRD-07: the held queue's length, on the index the settlement sweeps read by status.
        var heldEscrows = await QueryCountAsync(_escrowsTable, EscrowStatusIndex, EscrowHoldFields.Status);
        var (totalVolume, totalCommissions) = await ScanEscrowTotalsAsync();

        var response = new AdminDashboardStatsResponse
        {
            TotalUsers = usersCount,
            TotalFarmers = farmersCount,
            TotalTruckers = truckersCount,
            TotalBuyers = buyersCount,
            TotalEscrows = escrowsCount,
            ActiveEscrows = activeEscrows,
            DisputedEscrows = disputedEscrows,
            TotalOrders = ordersCount,
            ActiveListings = activeListings,
            FraudSignalsCount = fraudSignalsCount,
            HeldEscrows = heldEscrows,
            TotalEscrowVolume = totalVolume,
            TotalCommissions = totalCommissions,
            GeneratedAt = DateTime.UtcNow.ToString("o")
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminDashboardStatsResponse);
    }

    // ──────────────────────────────────────────────
    // Escrows
    // ──────────────────────────────────────────────

    private async Task<APIGatewayProxyResponse> HandleListEscrowsAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        queryParams.TryGetValue("status", out var status);
        queryParams.TryGetValue("nextToken", out var nextToken);
        var limit = ParseLimit(queryParams, 20);

        List<Dictionary<string, object>> items;
        Dictionary<string, AttributeValue>? lastKey;
        if (string.IsNullOrEmpty(status))
        {
            var startKey = string.IsNullOrEmpty(nextToken) ? null : PaginationTokenHelper.DecodeNextToken(nextToken);
            (items, lastKey) = await ScanItemsAsync(_escrowsTable, limit, startKey);
        }
        else
        {
            if (!TryReadIndexToken(queryParams, EscrowStatusIndexKeys, status, out var startKey))
            {
                return InvalidNextToken();
            }

            (items, lastKey) = await EscrowStatusPageAsync(status, limit, startKey);
        }

        var escrows = items.Select(MapToEscrowDto).ToList();
        await EnrichEscrowNamesAsync(escrows);

        string? newNextToken = null;
        if (lastKey != null)
        {
            newNextToken = PaginationTokenHelper.EncodeNextToken(lastKey);
        }

        var response = new AdminEscrowListResponse
        {
            Escrows = escrows,
            NextToken = newNextToken,
            Total = escrows.Count
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminEscrowListResponse);
    }

    /// <summary>
    /// FRD-07: GET /admin/escrows/held?limit=&amp;nextToken=, the held queue: escrows a settlement sweep froze for
    /// fraud review (fraud-detection-architecture.md section 18), oldest <c>expiresAt</c> first, read from the
    /// <c>held</c> partition of <c>StatusExpiresIndex</c> (a hold keeps the escrow's <c>expiresAt</c>), never
    /// scanned. An admin in the admin group releases or refunds each one with a reason through
    /// <c>POST /escrow/release</c> or <c>POST /escrow/refund</c> (section 18.3); this route only lists.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleListHeldEscrowsAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        if (string.IsNullOrEmpty(_escrowsTable))
        {
            return LambdaResponse.Error(503, "ADMIN_004", "Escrow tables not configured.");
        }

        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        var limit = Math.Min(ParseLimit(queryParams, 20), MaxIndexPageSize);
        if (!TryReadIndexToken(queryParams, EscrowStatusIndexKeys, EscrowHoldFields.Status, out var startKey))
        {
            return InvalidNextToken();
        }

        var (items, lastKey) = await QueryIndexPageAsync(
            _escrowsTable, EscrowStatusIndex, EscrowHoldFields.Status, limit, startKey, newestFirst: false);
        var escrows = items.Select(MapToEscrowDto).ToList();
        await EnrichEscrowNamesAsync(escrows);

        var response = new AdminEscrowListResponse
        {
            Escrows = escrows,
            NextToken = lastKey == null ? null : PaginationTokenHelper.EncodeNextToken(lastKey),
            Total = escrows.Count
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminEscrowListResponse);
    }

    private async Task<APIGatewayProxyResponse> HandleGetEscrowAsync(string escrowId, ILambdaContext context)
    {
        var item = await QuerySingleItemAsync(_escrowsTable, "escrowId", escrowId);
        if (item == null)
        {
            return LambdaResponse.Error(404, "ADMIN_003", "Escrow not found.");
        }

        var fields = DynamoDbHelper.FromItem(item);
        var escrow = await WithOrderEscrowAsync(MapToEscrowDto(fields), fields);
        await EnrichEscrowNamesAsync(new List<EscrowDto> { escrow });
        var response = new AdminEscrowDetailResponse { Escrow = escrow };
        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminEscrowDetailResponse);
    }

    /// <summary>
    /// FUP-41: on an escrow that is not order-funded and names an order, the status of the order's own escrow and
    /// whether this one is therefore a second payment (<see cref="EscrowService.OrderEscrowPaidStatuses"/>, the rule
    /// the double escrow refund checks again). One read, on the detail route only.
    /// </summary>
    private async Task<EscrowDto> WithOrderEscrowAsync(EscrowDto escrow, Dictionary<string, object> item)
    {
        if (string.IsNullOrEmpty(escrow.OrderId) || EscrowService.IsOrderFundedEscrow(item))
        {
            return escrow;
        }

        var own = await QuerySingleItemAsync(_escrowsTable, "escrowId", $"escrow-order-{escrow.OrderId}");
        if (own == null)
        {
            return escrow with { DoubleEscrow = false };
        }

        var ownStatus = GetString(DynamoDbHelper.FromItem(own), "status");
        return escrow with
        {
            OrderEscrowStatus = ownStatus,
            DoubleEscrow = EscrowService.OrderEscrowPaidStatuses.Contains(ownStatus)
        };
    }

    private async Task<APIGatewayProxyResponse> HandleEscrowAuditAsync(string escrowId, ILambdaContext context)
    {
        if (string.IsNullOrEmpty(_escrowAuditTable))
        {
            return LambdaResponse.Error(503, "ADMIN_004", "Audit table not configured.");
        }

        var auditRepo = new EscrowAuditRepository(_dynamoDb, _escrowAuditTable);

        // The admin dashboard requests the global feed via the "all" sentinel
        // (useEscrowAudit("all") → /admin/escrows/all/audit). Real escrow IDs are
        // "escrow-{guid}", so this never collides. For "all" we scan recent
        // entries across every escrow (newest first); otherwise we return the
        // per-escrow trail. See EscrowAuditRepository for the scan cap + GSI
        // scale path. F-35.
        var auditItems =
            string.Equals(escrowId, "all", StringComparison.OrdinalIgnoreCase)
                ? await auditRepo.GetRecentAcrossEscrowsAsync(100)
                : await auditRepo.GetAuditTrailAsync(escrowId);
        var entries = auditItems.Select(MapToAuditEntry).ToList();

        var response = new AdminEscrowAuditResponse
        {
            EscrowId = escrowId,
            AuditEntries = entries
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminEscrowAuditResponse);
    }

    // ──────────────────────────────────────────────
    // Disputes
    // ──────────────────────────────────────────────

    private async Task<APIGatewayProxyResponse> HandleListDisputesAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        var limit = ParseLimit(queryParams, 20);
        if (!TryReadIndexToken(queryParams, EscrowStatusIndexKeys, "disputed", out var startKey))
        {
            return InvalidNextToken();
        }

        var (items, lastKey) = await EscrowStatusPageAsync("disputed", limit, startKey);
        var disputes = items.Select(MapToEscrowDto).ToList();
        await EnrichEscrowNamesAsync(disputes);

        string? newNextToken = null;
        if (lastKey != null)
        {
            newNextToken = PaginationTokenHelper.EncodeNextToken(lastKey);
        }

        var response = new AdminDisputeListResponse
        {
            Disputes = disputes,
            NextToken = newNextToken,
            Total = disputes.Count
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminDisputeListResponse);
    }

    private async Task<APIGatewayProxyResponse> HandleResolveDisputeAsync(
        string escrowId,
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        // ESC-03: the sweep settles a verdict within the hour, so recording one is a money
        // action and takes the admin group, like the manual payout queue.
        if (!AdminAuthHelper.IsInAdminGroup(request))
        {
            return LambdaResponse.Error(403, "ESCROW_015", "Only an admin in the admin group can resolve a dispute.");
        }

        ResolveDisputeRequest? body;
        try
        {
            body = JsonSerializer.Deserialize(
                request.Body ?? "",
                AppJsonContext.Default.ResolveDisputeRequest);
        }
        catch (JsonException)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid JSON in request body.");
        }

        if (body == null)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Request body is required.");
        }

        // ESC-03: the verdict decides which way the money goes, so only the verdicts with a settlement
        // are accepted, and the action must say the same thing. ESC-20: partial_refund splits the legs
        // (action split) on an escrow that settles through the ledger.
        var verdictAction = body.Resolution switch
        {
            "farmer_wins" => "release",
            "buyer_wins" => "refund",
            DisputeVerdicts.PartialRefund => "split",
            _ => null
        };
        if (verdictAction == null)
        {
            return LambdaResponse.Error(400, "ADMIN_014",
                "resolution must be farmer_wins, buyer_wins or partial_refund.", "resolution");
        }

        // ESC-20: the order and delivery follow a split as they follow farmer_wins (the goods were delivered).
        var direction = DisputeVerdicts.MirrorDirection(body.Resolution);

        if (!string.Equals(body.Action, verdictAction, StringComparison.Ordinal))
        {
            return LambdaResponse.Error(400, "ADMIN_014",
                $"action must be '{verdictAction}' for {body.Resolution}.", "action");
        }

        // FUP-16: a disposition belongs to one verdict and always carries the admin's reason.
        // FUP-64: settle_as_is goes with farmer_wins and buyer_wins (a split has the ledger's own path).
        var disposition = string.IsNullOrEmpty(body.Disposition) ? null : body.Disposition;
        string? dispositionReason = null;
        if (disposition != null)
        {
            if (disposition == DisputeDisposition.SettleAsIs)
            {
                if (body.Resolution is not ("farmer_wins" or "buyer_wins"))
                {
                    return LambdaResponse.Error(400, "ADMIN_014",
                        $"disposition 'settle_as_is' goes with farmer_wins or buyer_wins, not {body.Resolution}.", "disposition");
                }
            }
            else if (DisputeDisposition.VerdictOf(disposition) is not { } dispositionVerdict)
            {
                return LambdaResponse.Error(400, "ADMIN_014",
                    "disposition must be return_to_farmer, delivered_anyway, settle_now, wait_for_delivery or settle_as_is.",
                    "disposition");
            }
            else if (dispositionVerdict != direction)
            {
                return LambdaResponse.Error(400, "ADMIN_014",
                    $"disposition '{disposition}' goes with {dispositionVerdict}, not {body.Resolution}.", "disposition");
            }

            dispositionReason = body.Reason?.Trim() ?? "";
            if (dispositionReason.Length is < 10 or > 500)
            {
                return LambdaResponse.Error(400, "ADMIN_014",
                    "reason must be 10 to 500 characters with a disposition.", "reason");
            }
        }

        var item = await QuerySingleItemAsync(_escrowsTable, "escrowId", escrowId);
        if (item == null)
        {
            return LambdaResponse.Error(404, "ADMIN_003", "Escrow not found.");
        }

        var now = DateTime.UtcNow.ToString("o");
        var adminUserId = AuthHelper.GetUserId(request) ?? "admin";

        var createdAt = item.TryGetValue("createdAt", out var ca) ? ca.S : "";

        // ESC-20 (P.8): a split is checked against the legs still held before anything is recorded.
        VerdictAmounts? split = null;
        string? splitReason = null;
        if (body.Resolution == DisputeVerdicts.PartialRefund)
        {
            var escrow = DynamoDbHelper.FromItem(item);
            if (!LedgerEscrowFields.IsLedger(escrow))
            {
                return LambdaResponse.Error(400, "ADMIN_014",
                    "partial_refund needs an escrow that settles through the ledger; this one settles on the 1.x path. "
                    + "Choose farmer_wins or buyer_wins.", "resolution");
            }

            if (body.FarmerAmount is not { } farmerAmount || body.TruckerAmount is not { } truckerAmount
                || body.BuyerRefund is not { } buyerRefund)
            {
                var missing = body.FarmerAmount == null ? "farmerAmount" : body.TruckerAmount == null ? "truckerAmount" : "buyerRefund";
                return LambdaResponse.Error(400, "ADMIN_021",
                    "A split needs farmerAmount, truckerAmount and buyerRefund.", missing);
            }

            split = new VerdictAmounts(farmerAmount, truckerAmount, buyerRefund);

            // FUP-174: the same split again on an escrow whose split is recorded and not settled yet is a replay,
            // which records nothing and may add the disposition. The sweep may have decided the legs already, so
            // it is not checked against the legs held; the conditional write below still sends it to the replay.
            var status = item.TryGetValue("status", out var splitStatus) ? splitStatus.S : null;
            var replaysRecordedSplit = status == "dispute_resolved"
                                       && item.TryGetValue("disputeResolution", out var recordedVerdict)
                                       && recordedVerdict.S == DisputeVerdicts.PartialRefund
                                       && VerdictAmounts.From(escrow) == split;
            if (!replaysRecordedSplit)
            {
                var (_, splitRefusal) = EscrowLedgerBook.PlanSplit(LedgerEscrow.From(escrow), farmerAmount, truckerAmount, buyerRefund, "verdict");
                if (splitRefusal != null)
                {
                    return LambdaResponse.Error(400, "ADMIN_021", splitRefusal.Message, splitRefusal.Field);
                }

                // FUP-174: every split but the recorded one again carries the admin's reason (notes), kept in its
                // escrow-audit row. Not keyed on the status read, which may be stale: a split recorded after a stale
                // read would otherwise have no reason. The replay records nothing new, so it needs none.
                splitReason = body.Notes?.Trim() ?? "";
                if (splitReason.Length is < 10 or > 500)
                {
                    return LambdaResponse.Error(400, "ADMIN_014",
                        "notes must be 10 to 500 characters with partial_refund: the reason for the split.", "notes");
                }
            }
        }

        // FUP-16: decide the order and the delivery before the verdict is written. A verdict they
        // cannot follow as they are is recorded only with a disposition that resolves it, so no new
        // verdict waits on a mismatch. An escrow already decided goes to the replay below, and one with a
        // queued payout or a settlement in flight to the 409 answers of the conditional write.
        var mirror = VerdictMirror();
        string? applyDisposition = null;
        string? mismatchedLegs = null;
        var dispositionIgnored = false;
        if (item.TryGetValue("status", out var currentStatusAttr) && currentStatusAttr.S == "disputed"
            && !item.ContainsKey(ManualPayoutFields.Marker) && !item.ContainsKey("settlementLock"))
        {
            var plan = await mirror.PlanDispositionAsync(DynamoDbHelper.FromItem(item), direction,
                split: body.Resolution == DisputeVerdicts.PartialRefund);
            if (plan.Case == DispositionCase.Unknown)
            {
                return LambdaResponse.Error(503, "ESCROW_012",
                    "The order or delivery behind this escrow could not be read. Nothing was recorded; try again.");
            }

            if (plan.Case != DispositionCase.NotNeeded)
            {
                if (DispositionRefusal(plan, disposition, direction, body.Resolution, replay: false) is { } refusal)
                {
                    return refusal;
                }

                applyDisposition = disposition;
                mismatchedLegs = plan.Legs;
            }
            else
            {
                dispositionIgnored = disposition != null;
            }
        }

        var updateRequest = new UpdateItemRequest
        {
            TableName = _escrowsTable,
            Key = new Dictionary<string, AttributeValue>
            {
                { "escrowId", new AttributeValue { S = escrowId } },
                { "createdAt", new AttributeValue { S = createdAt } }
            },
            UpdateExpression = "SET #status = :newStatus, #updatedAt = :now, #resolution = :resolution, #resolvedBy = :resolvedBy, #resolvedAt = :resolvedAt",
            // Only resolve an escrow that is actually disputed — prevents force-
            // transitioning held/released/refunded/already-resolved escrows. ESC-02: a
            // settlement already waiting in the manual payout queue cannot be contradicted
            // by a verdict; the admin settles or clears the queue first. ESC-03: nor can a
            // settlement in flight, whose own status write would then fail after paying.
            ConditionExpression = "#status = :disputed AND attribute_not_exists(#manualPayout) AND attribute_not_exists(#lock)",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                { "#status", "status" },
                { "#updatedAt", "updatedAt" },
                { "#resolution", "disputeResolution" },
                { "#resolvedBy", "disputeResolvedBy" },
                { "#resolvedAt", "disputeResolvedAt" },
                { "#manualPayout", ManualPayoutFields.Marker },
                { "#lock", "settlementLock" }
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":newStatus", new AttributeValue { S = "dispute_resolved" } },
                { ":now", new AttributeValue { S = now } },
                { ":resolution", new AttributeValue { S = body.Resolution } },
                { ":resolvedBy", new AttributeValue { S = adminUserId } },
                { ":resolvedAt", new AttributeValue { S = now } },
                { ":disputed", new AttributeValue { S = "disputed" } }
            }
        };
        if (applyDisposition != null)
        {
            // FUP-16: the verdict and its disposition are recorded in the same conditional write.
            updateRequest.UpdateExpression += ", #disposition = :disposition, #dispositionReason = :dispositionReason, "
                                              + "#dispositionBy = :resolvedBy, #dispositionAt = :resolvedAt";
            updateRequest.ExpressionAttributeNames["#disposition"] = DisputeDispositionFields.Disposition;
            updateRequest.ExpressionAttributeNames["#dispositionReason"] = DisputeDispositionFields.Reason;
            updateRequest.ExpressionAttributeNames["#dispositionBy"] = DisputeDispositionFields.By;
            updateRequest.ExpressionAttributeNames["#dispositionAt"] = DisputeDispositionFields.At;
            updateRequest.ExpressionAttributeValues[":disposition"] = new AttributeValue { S = applyDisposition };
            updateRequest.ExpressionAttributeValues[":dispositionReason"] = new AttributeValue { S = dispositionReason };
        }

        if (split != null)
        {
            // ESC-20: the split is recorded with the verdict, and only while the crop leg is still held.
            updateRequest.UpdateExpression += ", #verdictAmounts = :verdictAmounts";
            updateRequest.ExpressionAttributeNames["#verdictAmounts"] = LedgerEscrowFields.VerdictAmounts;
            updateRequest.ExpressionAttributeValues[":verdictAmounts"] = DynamoDbHelper.ToAttributeValue(split.ToMap());
            updateRequest.ConditionExpression += " AND " + EscrowRepository.LedgerCropHeldCondition;
            EscrowRepository.AddLedgerCropHeldNames(updateRequest.ExpressionAttributeNames, updateRequest.ExpressionAttributeValues);

            // FUP-271: the split's reason is stored with it, so a replay can write the verdict's audit row with it.
            if (splitReason != null)
            {
                updateRequest.UpdateExpression += ", #verdictReason = :verdictReason";
                updateRequest.ExpressionAttributeNames["#verdictReason"] = LedgerEscrowFields.VerdictReason;
                updateRequest.ExpressionAttributeValues[":verdictReason"] = new AttributeValue { S = splitReason };
            }
        }

        // SIM-29: the verdict changes the status, so it adds to the version like every escrow status write.
        updateRequest.UpdateExpression += " ADD #version :one";
        updateRequest.ExpressionAttributeNames["#version"] = "version";
        updateRequest.ExpressionAttributeValues[":one"] = new AttributeValue { N = "1" };

        try
        {
            await _dynamoDb.UpdateItemAsync(updateRequest);
        }
        catch (ConditionalCheckFailedException)
        {
            // Strongly consistent, so a double click sees the verdict the first click wrote.
            var latest = await QuerySingleItemAsync(_escrowsTable, "escrowId", escrowId, consistentRead: true);
            var latestStatus = latest != null && latest.TryGetValue("status", out var ls) ? ls.S : null;
            var recorded = latest != null && latest.TryGetValue("disputeResolution", out var lr) ? lr.S : null;

            // ESC-03: the same verdict again is a replay. Nothing new is recorded; the order and
            // delivery are re-mirrored, which repairs a leg the first attempt could not write.
            // FUP-16: a replay also records or repairs a disposition.
            if (latest != null && latestStatus != "disputed" && recorded == body.Resolution)
            {
                // ESC-20: a split is the same verdict only with the same amounts.
                if (split != null && VerdictAmounts.From(DynamoDbHelper.FromItem(latest)) != split)
                {
                    return LambdaResponse.Error(409, "ADMIN_010", "A different split is already recorded for this escrow.");
                }

                return await ReplayVerdictAsync(
                    latest, body.Resolution, disposition, dispositionReason, adminUserId, now, request, context);
            }

            if (latest != null && latest.TryGetValue(ManualPayoutFields.Marker, out var marker)
                && marker.S == ManualPayoutFields.MarkerOpen)
            {
                return LambdaResponse.Error(409, "ADMIN_013",
                    "A payout for this escrow is waiting in the manual payout queue. Settle it there first.");
            }

            if (latest != null && latestStatus == "disputed" && latest.ContainsKey("settlementLock"))
            {
                return LambdaResponse.Error(409, "ADMIN_010",
                    "A settlement is in progress for this escrow.");
            }

            return LambdaResponse.Error(409, "ADMIN_010",
                recorded != null
                    ? "A different verdict is already recorded for this escrow."
                    : "Escrow is not in a disputed state.");
        }

        // Every escrow state change gets an escrow-audit entry (escrow-protocol.md
        // audit-trail rule). The settlement itself is audited by EscrowService when
        // the cron releases or refunds.
        await EnsureVerdictAuditAsync(escrowId, body.Resolution, split, splitReason, adminUserId, now, context);

        var disputeOrderId = item.TryGetValue("orderId", out var doid) && doid.S != null ? doid.S : escrowId;
        await TransactionAuditWriter.EmitAsync(
            TxAuditRepo(), context, disputeOrderId, "escrow", escrowId,
            "admin_dispute_resolved", "disputed", "dispute_resolved",
            AuditContext.From(request, adminUserId, "admin"), metadata: body.Resolution);
        AuditLogger.LogAudit("ADMIN", "RESOLVE_DISPUTE",
            userId: adminUserId, correlationId: AuditLogger.GetCorrelationId(request),
            entityType: "escrow", entityId: escrowId, outcome: "success");
        await OutcomeLabelWriter.WriteAsync(TxAuditRepo(),
            DisputeLabel(item, disputeOrderId, body, applyDisposition, dispositionReason, adminUserId, now),
            AuditContext.From(request, adminUserId, "admin"), context);

        if (applyDisposition != null)
        {
            return await ApplyDispositionAsync(mirror, item, direction, applyDisposition, dispositionReason!, mismatchedLegs,
                dispositionAt: now, resolvedAt: now, "dispute_resolved", adminUserId, request, context);
        }

        // ESC-03: the order and delivery follow the verdict now; the settlement repairs a leg
        // that fails here.
        await MirrorVerdictAsync(item, direction, now, adminUserId, context);

        var response = new ResolveDisputeResponse
        {
            EscrowId = escrowId,
            Status = "dispute_resolved",
            Resolution = body.Resolution,
            ResolvedAt = now,
            Message = (body.Resolution switch
            {
                "farmer_wins" => "Verdict recorded. The settlement sweep releases the funds to the farmer within the hour.",
                "buyer_wins" => "Verdict recorded. The settlement sweep refunds the buyer within the hour.",
                _ => "Verdict recorded. The settlement sweep pays the split to each party within the hour."
            })
                + (dispositionIgnored ? " No disposition was needed: the order can follow the verdict." : ""),
            VerdictAmounts = split == null
                ? null
                : new VerdictAmountsDto { FarmerAmount = split.FarmerAmount, TruckerAmount = split.TruckerAmount, BuyerRefund = split.BuyerRefund }
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.ResolveDisputeResponse);
    }

    /// <summary>
    /// FRD-18 (section 20.1): the outcome label of a dispute verdict, written once with the verdict (a
    /// replay records nothing new, the label included). Keyed on the verdict's time, the escrow's
    /// <c>disputeResolvedAt</c>. The reason is the disposition's, else the admin's notes.
    /// </summary>
    private static OutcomeLabel DisputeLabel(
        Dictionary<string, AttributeValue> escrow, string transactionId, ResolveDisputeRequest body,
        string? disposition, string? dispositionReason, string adminUserId, string resolvedAt)
    {
        string? Field(string name) => escrow.TryGetValue(name, out var value) && !string.IsNullOrEmpty(value.S) ? value.S : null;

        var escrowId = Field("escrowId") ?? transactionId;
        return new OutcomeLabel
        {
            Case = OutcomeLabels.CaseDispute,
            CaseId = escrowId,
            Outcome = body.Resolution,
            Source = "admin_dispute_resolved",
            TransactionId = transactionId,
            KeyTime = resolvedAt,
            AdminId = adminUserId,
            LabelledAt = resolvedAt,
            Reason = dispositionReason ?? body.Notes,
            OrderId = Field("orderId"),
            EscrowId = escrowId,
            DeliveryId = Field("deliveryId"),
            BuyerId = Field("buyerId"),
            FarmerId = Field("farmerId"),
            TruckerId = Field("truckerId"),
            Amount = escrow.TryGetValue("amount", out var amount)
                     && decimal.TryParse(amount.N, NumberStyles.Number, CultureInfo.InvariantCulture, out var value)
                ? value
                : null,
            DisputedBy = Field("disputedBy"),
            Disposition = disposition
        };
    }

    /// <summary>
    /// FRD-18: a replay of a recorded verdict that is not refused re-ensures its outcome label from what the
    /// escrow stored (the verdict's <c>disputeResolvedAt</c> and <c>disputeResolvedBy</c>), so a label the first
    /// write lost heals through the conditional put, and one already there is left alone. Only for a verdict on a raised
    /// dispute (<c>disputedBy</c>) with its time stored: the FRD-03 refund of an escrow held for release also
    /// records <c>buyer_wins</c>, and that case is labelled as a held exit.
    /// </summary>
    private async Task RepairDisputeLabelAsync(
        Dictionary<string, AttributeValue> latest, string resolution, string? disposition, string? dispositionReason,
        APIGatewayProxyRequest request, ILambdaContext context)
    {
        string? Field(string name) => latest.TryGetValue(name, out var value) && !string.IsNullOrEmpty(value.S) ? value.S : null;

        if (Field("disputedBy") == null || Field("disputeResolvedAt") is not { } resolvedAt)
        {
            return;
        }

        var resolvedBy = Field("disputeResolvedBy") ?? AuthHelper.GetUserId(request) ?? "admin";
        var label = DisputeLabel(latest, Field("orderId") ?? Field("escrowId") ?? "",
            new ResolveDisputeRequest { Resolution = resolution, Action = resolution == "farmer_wins" ? "release" : "refund" },
            disposition, string.IsNullOrEmpty(dispositionReason) ? null : dispositionReason, resolvedBy, resolvedAt);
        // Who decided is stored; where from is not, so the replaying request's address is not put on the label.
        await OutcomeLabelWriter.WriteAsync(TxAuditRepo(), label, new AuditContext { Actor = resolvedBy, ActorRole = "admin" }, context);
    }

    /// <summary>
    /// FUP-271 (escrow-protocol.md 2.36.0): the verdict's escrow-audit row <c>admin_dispute_resolved</c>, put once at
    /// the verdict's own key: <c>timestamp</c> is <paramref name="resolvedAt"/> (the escrow's <c>disputeResolvedAt</c>,
    /// the key the row has always had) and <c>auditId</c> is named after it, conditional on no row with that key. So
    /// the verdict request and every replay of it write the same row, a row lost by the first write is written by a
    /// replay, and a row already there (also one written before 2.36.0 with a random <c>auditId</c>) is left alone.
    /// Metadata: the verdict, and for a split its amounts and then its reason (FUP-174), last because it is free text.
    /// Best effort: a failure is logged and the verdict stands.
    /// </summary>
    private async Task EnsureVerdictAuditAsync(
        string escrowId, string resolution, VerdictAmounts? split, string? splitReason, string resolvedBy, string resolvedAt,
        ILambdaContext context)
    {
        if (string.IsNullOrEmpty(_escrowAuditTable))
        {
            return;
        }

        try
        {
            await new EscrowAuditRepository(_dynamoDb, _escrowAuditTable).AppendIfAbsentAsync(new Dictionary<string, object>
            {
                { "auditId", EscrowAuditRepository.DeterministicAuditId("admin_dispute_resolved", resolvedAt) },
                { "escrowId", escrowId },
                { "action", "admin_dispute_resolved" },
                { "fromState", "disputed" },
                { "toState", "dispute_resolved" },
                { "actor", resolvedBy },
                { "timestamp", resolvedAt },
                { "metadata", split == null
                    ? resolution
                    : $"{resolution};farmerAmount={UnappliedPayments.FormatAmount(split.FarmerAmount)};"
                      + $"truckerAmount={UnappliedPayments.FormatAmount(split.TruckerAmount)};buyerRefund={UnappliedPayments.FormatAmount(split.BuyerRefund)}"
                      + (string.IsNullOrEmpty(splitReason) ? "" : $";reason={splitReason}") }
            });
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"Escrow audit write failed for dispute resolution: [{ex.GetType().Name}] escrowId={MoneyAlarmLog.LogId(escrowId)}");
        }
    }

    /// <summary>
    /// FUP-271: a replay of a recorded verdict that is not refused re-ensures the verdict's escrow-audit row from what
    /// the escrow stored: the verdict, its time and who decided, and for a split its amounts and its reason
    /// (<c>verdictReason</c>, stored since 2.36.0; a split recorded before then gets its row back without the reason).
    /// Only for a verdict on a raised dispute (<c>disputedBy</c>), as the label repair: the FRD-03 refund of an escrow
    /// held for release also records <c>buyer_wins</c> on an escrow never disputed, and it has no verdict row to heal
    /// (the append-only ledger must never get a <c>disputed</c> to <c>dispute_resolved</c> row for it).
    /// </summary>
    private Task RepairVerdictAuditAsync(
        Dictionary<string, AttributeValue> latest, string resolution, string adminUserId, ILambdaContext context)
    {
        string? Field(string name) => latest.TryGetValue(name, out var value) && !string.IsNullOrEmpty(value.S) ? value.S : null;

        if (Field("disputedBy") == null || Field("escrowId") is not { } escrowId || Field("disputeResolvedAt") is not { } resolvedAt)
        {
            return Task.CompletedTask;
        }

        var split = resolution == DisputeVerdicts.PartialRefund ? VerdictAmounts.From(DynamoDbHelper.FromItem(latest)) : null;
        return EnsureVerdictAuditAsync(escrowId, resolution, split, split == null ? null : Field(LedgerEscrowFields.VerdictReason),
            Field("disputeResolvedBy") ?? adminUserId, resolvedAt, context);
    }

    /// <summary>
    /// The same verdict again. ESC-03: nothing new is recorded and the legs are mirrored again.
    /// FUP-16: on a verdict not settled yet whose legs cannot follow it, the disposition in the request
    /// (or the one already recorded) is applied: a new choice is recorded on the escrow first
    /// (conditional on no settlement in flight), and one already recorded is re-applied, which finishes a
    /// run that stopped half way. Without any disposition such a verdict (recorded before 1.21.0) answers
    /// <c>422 ADMIN_015</c> so the admin chooses one. Past the refusals, the verdict's escrow-audit row (FUP-271) and
    /// its outcome label (FRD-18) are put again at their keys, so what a lost write left out heals.
    /// </summary>
    private async Task<APIGatewayProxyResponse> ReplayVerdictAsync(
        Dictionary<string, AttributeValue> latest, string resolution, string? disposition, string? dispositionReason,
        string adminUserId, string now, APIGatewayProxyRequest request, ILambdaContext context)
    {
        var escrowId = latest.TryGetValue("escrowId", out var eid) ? eid.S : "";
        var latestStatus = latest.TryGetValue("status", out var ls) ? ls.S : null;
        var recordedAt = latest.TryGetValue("disputeResolvedAt", out var lra) && lra.S != null ? lra.S : now;
        var recordedDisposition = latest.TryGetValue(DisputeDispositionFields.Disposition, out var rd) ? rd.S : null;
        var direction = DisputeVerdicts.MirrorDirection(resolution);
        if (latestStatus == "dispute_resolved")
        {
            var mirror = VerdictMirror();
            var plan = await mirror.PlanDispositionAsync(DynamoDbHelper.FromItem(latest), direction,
                split: resolution == DisputeVerdicts.PartialRefund);
            if (plan.Case == DispositionCase.Unknown)
            {
                return LambdaResponse.Error(503, "ESCROW_012",
                    "The order or delivery behind this escrow could not be read. Nothing was changed; try again.");
            }

            if (plan.Case != DispositionCase.NotNeeded)
            {
                var chosen = disposition ?? recordedDisposition;
                if (DispositionRefusal(plan, chosen, direction, resolution, replay: true) is { } refusal)
                {
                    return refusal;
                }

                var reason = disposition != null
                    ? dispositionReason!
                    : latest.TryGetValue(DisputeDispositionFields.Reason, out var rr) ? rr.S ?? "" : "";
                var dispositionAt = latest.TryGetValue(DisputeDispositionFields.At, out var rat) && rat.S != null ? rat.S : recordedAt;
                if (disposition != null && disposition != recordedDisposition)
                {
                    if (!await RecordDispositionAsync(latest, resolution, disposition, recordedDisposition, reason, adminUserId, now))
                    {
                        return LambdaResponse.Error(409, "ADMIN_010",
                            "The verdict can no longer take this disposition: a settlement is in progress or done, or another "
                            + "admin recorded a choice meanwhile. Reload the page.");
                    }

                    dispositionAt = now;
                }

                // FRD-18 and FUP-271: past the refusals, which change nothing, the label and the verdict's audit row a
                // lost write left out heal.
                await RepairVerdictAuditAsync(latest, resolution, adminUserId, context);
                await RepairDisputeLabelAsync(latest, resolution, chosen, reason, request, context);
                return await ApplyDispositionAsync(mirror, latest, direction, chosen!, reason, plan.Legs, dispositionAt,
                    recordedAt, latestStatus, adminUserId, request, context);
            }
        }

        await RepairVerdictAuditAsync(latest, resolution, adminUserId, context);
        await RepairDisputeLabelAsync(latest, resolution, recordedDisposition,
            latest.TryGetValue(DisputeDispositionFields.Reason, out var storedReason) ? storedReason.S : null, request, context);
        await MirrorVerdictAsync(latest, direction, recordedAt, adminUserId, context);
        var recordedSplit = VerdictAmounts.From(DynamoDbHelper.FromItem(latest));
        return LambdaResponse.Ok(new ResolveDisputeResponse
        {
            EscrowId = escrowId,
            Status = latestStatus ?? "dispute_resolved",
            Resolution = resolution,
            ResolvedAt = recordedAt,
            Disposition = recordedDisposition,
            Message = "Verdict already recorded.",
            VerdictAmounts = recordedSplit == null
                ? null
                : new VerdictAmountsDto
                {
                    FarmerAmount = recordedSplit.FarmerAmount,
                    TruckerAmount = recordedSplit.TruckerAmount,
                    BuyerRefund = recordedSplit.BuyerRefund
                }
        }, AppJsonContext.Default.ResolveDisputeResponse);
    }

    /// <summary>
    /// FUP-16: why a verdict whose legs cannot follow it is not recorded (or not changed) with
    /// <paramref name="disposition"/>; null when the disposition resolves it. Nothing is written on a refusal.
    /// FUP-64: a verdict no goods disposition fits takes <c>settle_as_is</c> when it is safe
    /// (<see cref="DispositionPlan.SettleAsIsRefusal"/>); otherwise it has no admin exit. A split
    /// (<paramref name="verdict"/> <c>partial_refund</c>, whose <paramref name="resolution"/> is its mirror direction
    /// <c>farmer_wins</c>) never takes it: it settles leg by leg through the ledger.
    /// </summary>
    private static APIGatewayProxyResponse? DispositionRefusal(
        DispositionPlan plan, string? disposition, string resolution, string verdict, bool replay)
    {
        if (plan.Case == DispositionCase.NoFit)
        {
            var exitRefusal = verdict == DisputeVerdicts.PartialRefund ? "split" : plan.SettleAsIsRefusal;
            if (exitRefusal is { } unsafeReason)
            {
                // A recorded verdict cannot change; before it is recorded the admin can still pick the other one.
                return LambdaResponse.Error(422, "ADMIN_016",
                    $"The order or delivery behind this verdict cannot follow {verdict} ({plan.Legs}) and no disposition fits: "
                    + unsafeReason switch
                    {
                        "split" => "a split is never settled as it is (it settles leg by leg through the ledger). ",
                        "double_escrow" => "this escrow is a second payment for an order whose own escrow holds or paid the "
                                           + "trade's money; it is refunded as a double escrow, never released (FUP-41). ",
                        "order_paid_out" => "the order already shows a payout, so a release could pay the farmer twice. ",
                        "goods_returned" => "the goods went back to the farmer, so the farmer is not paid for them. ",
                        _ => "nothing shows the goods left the farm, so the farmer is not paid for them. "
                    }
                    + (replay
                        ? "Nothing was changed. The verdict is recorded and cannot change: escalate, the order must be repaired by hand."
                        : "Nothing was recorded: bring the order to a status the verdict can follow, or choose the other verdict."));
            }

            if (disposition == null)
            {
                return LambdaResponse.Error(422, "ADMIN_015",
                    $"The order or delivery behind this verdict cannot follow {resolution} ({plan.Legs}) and no goods choice fits. "
                    + "Nothing was changed: choose settle_as_is with a reason (the money settles as the verdict says, the order "
                    + "is closed as it is).",
                    "disposition");
            }

            return disposition == DisputeDisposition.SettleAsIs
                ? null
                : LambdaResponse.Error(422, "ADMIN_016",
                    $"{disposition} does not fit this order ({plan.Legs}); only settle_as_is does. Nothing was changed.",
                    "disposition");
        }

        if (disposition == DisputeDisposition.SettleAsIs)
        {
            return LambdaResponse.Error(422, "ADMIN_016",
                "settle_as_is is only for a verdict no other choice fits; choose "
                + (plan.Case == DispositionCase.GoodsMoving ? "return_to_farmer or delivered_anyway" : "wait_for_delivery or settle_now")
                + ". Nothing was changed.",
                "disposition");
        }

        if (disposition == null)
        {
            return LambdaResponse.Error(422, "ADMIN_015", plan.Case == DispositionCase.GoodsMoving
                ? "The goods are on the way, so the order cannot follow buyer_wins as it is. Nothing was changed: "
                  + "choose a disposition (return_to_farmer or delivered_anyway) with a reason."
                : "The order is not delivered, so it cannot follow farmer_wins as it is. Nothing was changed: "
                  + "choose a disposition (wait_for_delivery" + (plan.GoodsHandedOver ? " or settle_now" : "") + ") with a reason.",
                "disposition");
        }

        if (!plan.Fits(disposition))
        {
            return LambdaResponse.Error(422, "ADMIN_016",
                disposition == DisputeDisposition.SettleNow && !plan.GoodsHandedOver
                    ? "settle_now needs the goods picked up; before pickup choose wait_for_delivery. Nothing was changed."
                    : $"{disposition} does not fit this order ({plan.Legs}). Nothing was changed.",
                "disposition");
        }

        return null;
    }

    /// <summary>
    /// FUP-16: record a new disposition on a verdict that is not settled yet. Conditional on the escrow
    /// still being <c>dispute_resolved</c> with this verdict, with no manual payout and no settlement lock,
    /// and still carrying the disposition this request read (<paramref name="previous"/>, or none), so two
    /// admins choosing at once cannot overwrite each other unseen. False when the condition fails.
    /// </summary>
    private async Task<bool> RecordDispositionAsync(
        Dictionary<string, AttributeValue> escrow, string resolution, string disposition, string? previous, string reason,
        string adminUserId, string now)
    {
        var values = new Dictionary<string, AttributeValue>
        {
            { ":disposition", new AttributeValue { S = disposition } },
            { ":reason", new AttributeValue { S = reason } },
            { ":by", new AttributeValue { S = adminUserId } },
            { ":now", new AttributeValue { S = now } },
            { ":resolved", new AttributeValue { S = "dispute_resolved" } },
            { ":resolution", new AttributeValue { S = resolution } },
            { ":one", new AttributeValue { N = "1" } }
        };
        var unchanged = "attribute_not_exists(#disposition)";
        if (previous != null)
        {
            values[":previous"] = new AttributeValue { S = previous };
            unchanged = "#disposition = :previous";
        }

        try
        {
            await _dynamoDb.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _escrowsTable,
                Key = new Dictionary<string, AttributeValue>
                {
                    { "escrowId", escrow["escrowId"] },
                    { "createdAt", escrow["createdAt"] }
                },
                // SIM-29: the admin escrow reads return the disposition, so it adds to the version.
                UpdateExpression = "SET #disposition = :disposition, #dispositionReason = :reason, #dispositionBy = :by, "
                                   + "#dispositionAt = :now, #updatedAt = :now ADD #version :one",
                ConditionExpression = "#status = :resolved AND #resolution = :resolution "
                                      + "AND attribute_not_exists(#manualPayout) AND attribute_not_exists(#lock) AND " + unchanged,
                ExpressionAttributeNames = new Dictionary<string, string>
                {
                    { "#disposition", DisputeDispositionFields.Disposition },
                    { "#dispositionReason", DisputeDispositionFields.Reason },
                    { "#dispositionBy", DisputeDispositionFields.By },
                    { "#dispositionAt", DisputeDispositionFields.At },
                    { "#updatedAt", "updatedAt" },
                    { "#status", "status" },
                    { "#resolution", "disputeResolution" },
                    { "#manualPayout", ManualPayoutFields.Marker },
                    { "#lock", "settlementLock" },
                    { "#version", "version" }
                },
                ExpressionAttributeValues = values
            });
            return true;
        }
        catch (ConditionalCheckFailedException)
        {
            return false;
        }
    }

    /// <summary>
    /// FUP-16: audit the admin's disposition, then move the legs (<see cref="DisputeVerdictMirror.ApplyDispositionAsync"/>).
    /// The escrow-audit row comes first, at a deterministic key (the choice time plus four ticks, conditional
    /// put), with a transaction-audit row when it is new; if it cannot be written nothing moves (503). A leg
    /// that does not move answers 503 too: the verdict and the disposition stand, and the same request again
    /// finishes the job. The settlement sweep never applies a disposition; it only finds the legs following.
    /// </summary>
    private async Task<APIGatewayProxyResponse> ApplyDispositionAsync(
        DisputeVerdictMirror mirror, Dictionary<string, AttributeValue> escrowItem, string resolution, string disposition,
        string reason, string? legs, string dispositionAt, string resolvedAt, string? escrowStatus, string adminUserId,
        APIGatewayProxyRequest request, ILambdaContext context)
    {
        var escrowId = escrowItem.TryGetValue("escrowId", out var eid) ? eid.S : "";
        var escrow = DynamoDbHelper.FromItem(escrowItem);
        var action = DisputeDisposition.AuditAction(disposition);
        if (!string.IsNullOrEmpty(_escrowAuditTable))
        {
            try
            {
                var timestamp = DisputeVerdictMirror.VerdictAuditTimestamp(dispositionAt, action);
                var created = await new EscrowAuditRepository(_dynamoDb, _escrowAuditTable).AppendIfAbsentAsync(
                    new Dictionary<string, object>
                    {
                        { "auditId", EscrowAuditRepository.DeterministicAuditId(action, timestamp) },
                        { "escrowId", escrowId },
                        { "action", action },
                        { "fromState", "dispute_resolved" },
                        { "toState", "dispute_resolved" },
                        { "actor", adminUserId },
                        { "timestamp", timestamp },
                        { "metadata", $"disposition={disposition};reason={reason};legs={legs}" }
                    });
                if (created)
                {
                    var orderId = escrowItem.TryGetValue("orderId", out var oid) && !string.IsNullOrEmpty(oid.S) ? oid.S : escrowId;
                    await TransactionAuditWriter.EmitAsync(TxAuditRepo(), context, orderId, "escrow", escrowId,
                        action, "dispute_resolved", "dispute_resolved", AuditContext.From(request, adminUserId, "admin"),
                        metadata: $"disposition={disposition};reason={reason}");
                    context.Logger.LogInformation(
                        $"DISPUTE_DISPOSITION_RECORDED escrowId={MoneyAlarmLog.LogId(escrowId)} admin={MoneyAlarmLog.LogId(adminUserId)} disposition={disposition}");
                }
            }
            catch (Exception ex)
            {
                context.Logger.LogWarning(
                    $"DISPUTE_DISPOSITION_AUDIT_FAILED escrowId={MoneyAlarmLog.LogId(escrowId)} reason=[{ex.GetType().Name}]");
                return LambdaResponse.Error(503, "ESCROW_012",
                    "The verdict is recorded, but its disposition could not be audited. Nothing moved: send the same verdict again.");
            }
        }

        var result = await mirror.ApplyDispositionAsync(escrow, resolution, disposition, resolvedAt, context, adminUserId, reason);
        if (result.DispositionNotNeeded)
        {
            // The legs moved since the verdict was decided (a handoff landed) and now follow it: the
            // plain verdict mirror applies. The choice stays recorded and audited, unused.
            await MirrorVerdictAsync(escrowItem, resolution, resolvedAt, adminUserId, context);
            return LambdaResponse.Ok(new ResolveDisputeResponse
            {
                EscrowId = escrowId,
                Status = escrowStatus ?? "dispute_resolved",
                Resolution = resolution,
                ResolvedAt = resolvedAt,
                Disposition = disposition,
                Message = "Verdict recorded. The order can now follow the verdict as it is, so the disposition was not needed; "
                          + "the settlement sweep settles it within the hour."
            }, AppJsonContext.Default.ResolveDisputeResponse);
        }

        if (result.FailedLegs != null)
        {
            context.Logger.LogWarning(
                $"DISPUTE_DISPOSITION_INCOMPLETE escrowId={MoneyAlarmLog.LogId(escrowId)} disposition={disposition} legs={MoneyAlarmLog.LogText(result.FailedLegs)}");
            return LambdaResponse.Error(503, "ESCROW_012",
                $"The verdict and its disposition are recorded, but the order or delivery did not move ({result.FailedLegs}). "
                + "Nothing was settled: send the same verdict again to finish.");
        }

        return LambdaResponse.Ok(new ResolveDisputeResponse
        {
            EscrowId = escrowId,
            Status = escrowStatus ?? "dispute_resolved",
            Resolution = resolution,
            ResolvedAt = resolvedAt,
            Disposition = disposition,
            Message = disposition switch
            {
                DisputeDisposition.ReturnToFarmer =>
                    "Verdict recorded. The delivery is cancelled and the goods go back to the farmer; the settlement sweep refunds the buyer within the hour.",
                DisputeDisposition.DeliveredAnyway =>
                    "Verdict recorded. The goods count as delivered to the buyer; the settlement sweep refunds the buyer within the hour.",
                DisputeDisposition.SettleNow =>
                    "Verdict recorded. The delivery is cancelled; the settlement sweep releases the funds to the farmer within the hour.",
                DisputeDisposition.SettleAsIs => resolution == "buyer_wins"
                    ? "Verdict recorded as it is. The order is closed where it was live; the settlement sweep refunds the buyer within the hour."
                    : "Verdict recorded as it is. The order is closed where it was live; the settlement sweep releases the funds to the farmer within the hour.",
                _ => "Verdict recorded. The funds are released to the farmer once the order is delivered."
            }
        }, AppJsonContext.Default.ResolveDisputeResponse);
    }

    /// <summary>The verdict mirror over this Lambda's tables (a missing table is a leg with nothing to mirror).</summary>
    private DisputeVerdictMirror VerdictMirror() => new(
        string.IsNullOrEmpty(_ordersTable) ? null : new OrderRepository(_dynamoDb, _ordersTable),
        string.IsNullOrEmpty(_deliveriesTable) ? null : new DeliveryRepository(_dynamoDb, _deliveriesTable),
        TxAuditRepo(),
        // FUP-64: the order's other escrows, so settle_as_is never pays a farmer another escrow already paid.
        escrowRepo: string.IsNullOrEmpty(_escrowsTable) ? null : new EscrowRepository(_dynamoDb, _escrowsTable));

    /// <summary>
    /// ESC-03: move the order and delivery behind a dispute verdict to it
    /// (<see cref="DisputeVerdictMirror"/>). Best-effort: the verdict itself stands. A leg that
    /// does not reach the verdict is logged as <c>DISPUTE_VERDICT_PROPAGATION_FAILED</c> and
    /// written to the escrow audit ledger once per escrow and action (at the verdict time plus
    /// one or two ticks, shared with the settlement), as <c>dispute_verdict_mismatch</c> when it
    /// cannot follow (the settlement then waits until an admin fixes the order) or
    /// <c>dispute_verdict_propagation_failed</c> when a read or write failed, with
    /// <c>metadata = legs=...</c>. A <c>buyer_wins</c> order before pickup is left to the refund
    /// settlement, which cancels it.
    /// </summary>
    private async Task MirrorVerdictAsync(
        Dictionary<string, AttributeValue> escrowItem, string resolution, string resolvedAt,
        string actor, ILambdaContext context)
    {
        var escrowId = escrowItem.TryGetValue("escrowId", out var eid) ? eid.S : null;
        try
        {
            var result = await VerdictMirror().ApplyAsync(DynamoDbHelper.FromItem(escrowItem), resolution, resolvedAt, context);
            if (result.FailedLegs == null)
            {
                return;
            }

            context.Logger.LogWarning(
                $"DISPUTE_VERDICT_PROPAGATION_FAILED escrowId={MoneyAlarmLog.LogId(escrowId)} orderId={MoneyAlarmLog.LogId(result.OrderId)} deliveryId={MoneyAlarmLog.LogId(result.DeliveryId)} legs={MoneyAlarmLog.LogText(result.FailedLegs)}");
            if (!string.IsNullOrEmpty(_escrowAuditTable) && !string.IsNullOrEmpty(escrowId))
            {
                var now = DateTime.UtcNow;
                var timestamp = DisputeVerdictMirror.VerdictAuditTimestamp(resolvedAt, result.AuditAction);
                await new EscrowAuditRepository(_dynamoDb, _escrowAuditTable).AppendIfAbsentAsync(new Dictionary<string, object>
                {
                    { "auditId", EscrowAuditRepository.DeterministicAuditId(result.AuditAction, timestamp) },
                    { "escrowId", escrowId },
                    { "action", result.AuditAction },
                    { "fromState", "dispute_resolved" },
                    { "toState", "dispute_resolved" },
                    { "actor", actor },
                    { "timestamp", timestamp },
                    { "metadata", $"legs={result.FailedLegs};at={now:o}" }
                });
            }
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"DISPUTE_VERDICT_PROPAGATION_AUDIT_FAILED escrowId={MoneyAlarmLog.LogId(escrowId)} reason=[{ex.GetType().Name}]");
        }
    }

    // ──────────────────────────────────────────────
    // Manual payout queue (ESC-02)
    // ──────────────────────────────────────────────

    /// <summary>
    /// The escrow service without gateway or idempotency wiring: the queue endpoints never
    /// call Telebirr. Null when the escrow tables are not configured. The order and delivery
    /// repositories find the trucker of an escrow that has none (ESC-04), and a closed payout moves
    /// its order after the money, audited in transaction-audit (ESC-09).
    /// </summary>
    private EscrowService? ManualPayoutService()
    {
        if (string.IsNullOrEmpty(_escrowsTable) || string.IsNullOrEmpty(_escrowAuditTable))
        {
            return null;
        }

        return new EscrowService(
            new EscrowRepository(_dynamoDb, _escrowsTable),
            new EscrowAuditRepository(_dynamoDb, _escrowAuditTable),
            idempotencyRepo: null,
            telebirrGateway: null,
            userRepo: string.IsNullOrEmpty(_usersTable) ? null : new UserRepository(_dynamoDb, _usersTable),
            orderRepo: string.IsNullOrEmpty(_ordersTable) ? null : new OrderRepository(_dynamoDb, _ordersTable),
            deliveryRepo: string.IsNullOrEmpty(_deliveriesTable) ? null : new DeliveryRepository(_dynamoDb, _deliveriesTable),
            transactionAuditRepo: string.IsNullOrEmpty(_transactionAuditTable)
                ? null
                : new TransactionAuditRepository(_dynamoDb, _transactionAuditTable))
        {
            // ESC-20: the queue lists and records ledger rows too (P.8).
            LedgerRepo = LedgerRepository(),
            // FUP-05: the claims on its legs, and the reference item each record writes in escrow-idempotency.
            ManualPayoutClaims = string.IsNullOrEmpty(_escrowIdempotencyTable)
                ? null
                : new ManualPayoutClaimRepository(_dynamoDb, _escrowsTable, LedgerTable, _escrowIdempotencyTable),
            PayoutReferenceTable = _escrowIdempotencyTable,
            // FUP-218: the transaction that corrects a recorded leg's reference and moves its reference item.
            PayoutReferenceCorrections = string.IsNullOrEmpty(_escrowIdempotencyTable)
                ? null
                : new PayoutReferenceCorrectionRepository(_dynamoDb, _escrowsTable, LedgerTable, _escrowIdempotencyTable, _escrowAuditTable)
        };
    }

    /// <summary>GET /admin/payouts/manual?limit=&nextToken= (oldest first).</summary>
    private async Task<APIGatewayProxyResponse> HandleListManualPayoutsAsync(
        APIGatewayProxyRequest request, ILambdaContext context)
    {
        var service = ManualPayoutService();
        if (service == null)
        {
            return LambdaResponse.Error(503, "ADMIN_004", "Escrow tables not configured.");
        }

        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        queryParams.TryGetValue("nextToken", out var nextToken);
        var limit = Math.Min(ParseLimit(queryParams, 20), 50);

        var result = await service.ListManualPayoutsAsync(limit, nextToken, AuthHelper.GetUserId(request));
        if (!result.IsSuccess)
        {
            var error = result.Error!;
            return LambdaResponse.Error(error.HttpStatus, error.Code, error.Message, error.Field);
        }

        return LambdaResponse.Ok(result.Value!, AppJsonContext.Default.ManualPayoutListResponse);
    }

    /// <summary>
    /// POST /admin/payouts/{escrowId}/{ref}/complete with {externalRef}. Money-affecting, so
    /// it requires the admin pool's admin group (a role claim alone gets ESCROW_015).
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleCompleteManualPayoutAsync(
        string escrowId, string leg, APIGatewayProxyRequest request, ILambdaContext context)
    {
        // FUP-05: no record without its reference item, so one reference can never record two legs.
        var service = string.IsNullOrEmpty(_escrowIdempotencyTable) ? null : ManualPayoutService();
        if (service == null)
        {
            return LambdaResponse.Error(503, "ADMIN_004", "Escrow tables not configured.");
        }

        CompleteManualPayoutRequest? body;
        try
        {
            body = JsonSerializer.Deserialize(request.Body ?? "", AppJsonContext.Default.CompleteManualPayoutRequest);
        }
        catch (JsonException)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid JSON in request body.");
        }

        if (body == null)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Request body is required.");
        }

        if (!IsSafeEscrowId(escrowId) || !IsPayoutLegRef(leg))
        {
            return LambdaResponse.Error(404, "ESCROW_035", "No such payout leg.");
        }

        var adminUserId = AuthHelper.GetUserId(request) ?? "admin";
        var adminGroupVerified = AdminAuthHelper.IsInAdminGroup(request);
        var auditContext = AuditContext.From(request, adminUserId, "admin");
        var correlationId = AuditLogger.GetCorrelationId(request);

        var result = await service.CompleteManualPayoutAsync(
            escrowId, leg, body.ExternalRef, adminUserId, adminGroupVerified, auditContext);

        if (!result.IsSuccess)
        {
            var error = result.Error!;
            AuditLogger.LogAudit("ADMIN", "MANUAL_PAYOUT",
                userId: adminUserId, correlationId: correlationId,
                entityType: "escrow", entityId: escrowId, outcome: "failure", errorCode: error.Code);
            if (error.Code == EscrowService.ReferenceTakenCode)
            {
                // FUP-05: a reference recorded on another leg is an admin audit row too (the escrow-audit
                // manual_payout_refused row names where it is used).
                await TransactionAuditWriter.EmitAsync(
                    TxAuditRepo(), context, escrowId, "escrow", escrowId,
                    "admin_manual_payout_refused", null, null, auditContext,
                    metadata: $"leg={Uri.UnescapeDataString(leg)};code={error.Code};ref={(body.ExternalRef ?? "").Trim()}");
            }

            return LambdaResponse.Error(error.HttpStatus, error.Code, error.Message, error.Field);
        }

        var value = result.Value!;
        // A replay of an already recorded leg moved nothing: no second transaction-audit row.
        if (!value.AlreadyRecorded)
        {
            await TransactionAuditWriter.EmitAsync(
                TxAuditRepo(), context, value.OrderId ?? escrowId, "escrow", escrowId,
                "admin_manual_payout", null, value.EscrowStatus, auditContext,
                metadata: $"leg={leg};ref={value.ExternalRef}");
        }

        AuditLogger.LogAudit("ADMIN", "MANUAL_PAYOUT",
            userId: adminUserId, correlationId: correlationId,
            entityType: "escrow", entityId: escrowId, outcome: value.AlreadyRecorded ? "replay" : "success",
            detail: $"leg={leg};escrowStatus={value.EscrowStatus}");

        // FUP-137: the close that wrote releasedAt completes the clean-delivery credit of an auto-release.
        // A replay of a recorded leg runs it again, which writes only what an earlier attempt lost.
        if (value.EscrowStatus is "released" or "completed")
        {
            await TryCreditCleanDeliveryAsync(escrowId, service, context);
        }

        return LambdaResponse.Ok(value, AppJsonContext.Default.CompleteManualPayoutResponse);
    }

    /// <summary>
    /// FUP-137 (fraud-detection-architecture.md section 20): in live mode the gateway cannot pay out, so every
    /// auto-release waits in the manual payout queue and the credit of FRD-10 is written here, once the admin
    /// has recorded the payout and the close wrote the escrow's <c>releasedAt</c>. The row is read again
    /// (strongly consistent) and credited through <see cref="CleanDeliveryCreditService.CreditReleasedAsync"/>:
    /// only a release the hourly auto-release queued (the <c>releaseOrigin</c> marker of the queue write), never
    /// an admin release, a dispute verdict, a held exit or a refund, and only a clean trade. The key is the
    /// stored <c>releasedAt</c> and the escrow id with a conditional put, so a double click, a second admin
    /// and a retry write each party's row once between them. Runs after the money is on record and catches
    /// everything: it never fails or changes the payout answer.
    /// FUP-155: there is no journal here. A credit that fails (<c>CLEAN_DELIVERY_CREDIT_FAILED</c>, a dashboard
    /// metric) or a Lambda that dies between the close and this call loses the credit, which only leaves a score
    /// higher; recording the same leg again with the same reference is the replay that runs it again.
    /// </summary>
    private async Task TryCreditCleanDeliveryAsync(string escrowId, EscrowService service, ILambdaContext context)
    {
        if (string.IsNullOrEmpty(_fraudSignalsTable))
        {
            return;
        }

        try
        {
            var escrow = await new EscrowRepository(_dynamoDb, _escrowsTable).GetByIdAsync(escrowId, consistentRead: true);
            if (escrow == null)
            {
                return;
            }

            var outcome = await new CleanDeliveryCreditService(_dynamoDb, _fraudSignalsTable).CreditReleasedAsync(
                escrow, async row => (await service.ResolveTruckerIdAsync(row)).TruckerId, DateTime.UtcNow);
            // Any payout that is not an auto-release's is the normal case here, not a line worth logging.
            if (outcome.NotCleanReason != CleanDeliveryCreditService.NotCleanNotAutoRelease)
            {
                CleanDeliveryCreditService.LogOutcome(
                    escrowId, outcome, context.Logger.LogInformation, context.Logger.LogError);
            }
        }
        catch (Exception ex)
        {
            context.Logger.LogError(
                $"{CleanDeliveryCreditService.CreditFailedToken} escrowId={MoneyAlarmLog.LogId(escrowId)} error={MoneyAlarmLog.LogId(ex.GetType().Name)}");
        }
    }

    /// <summary>Escrow ids are server-generated: 1 to 128 of [A-Za-z0-9_-].</summary>
    private static bool IsSafeEscrowId(string escrowId)
        => escrowId.Length is >= 1 and <= 128
           && escrowId.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-');

    // ──────────────────────────────────────────────
    // Manual refund of an unapplied payment (FUP-02)
    // ──────────────────────────────────────────────

    /// <summary>The unapplied payment queue; null when the escrow-audit or orders table is not configured.</summary>
    private UnappliedPaymentService? UnappliedPaymentQueue()
    {
        if (string.IsNullOrEmpty(_escrowAuditTable) || string.IsNullOrEmpty(_ordersTable))
        {
            return null;
        }

        var ledger = LedgerRepository();
        return new UnappliedPaymentService(
            new EscrowAuditRepository(_dynamoDb, _escrowAuditTable),
            new OrderRepository(_dynamoDb, _ordersTable),
            TxAuditRepo(),
            _escrowIdempotencyTable)
        {
            // ESC-20 (P.9): a duplicate payment the ledger refunds is never recorded here as well.
            LedgerDuplicateRow = ledger == null
                ? null
                : (orderId, paymentOrderId) => ledger.GetRowAsync(UnappliedPayments.EscrowKey(orderId), LedgerRefs.RefundDuplicate(paymentOrderId)),
            // FUP-216: a refused reference names the leg or the refund that holds it.
            ReferenceHolder = string.IsNullOrEmpty(_escrowIdempotencyTable)
                ? null
                : new ManualPayoutClaimRepository(_dynamoDb, _escrowsTable, LedgerTable, _escrowIdempotencyTable).GetReferenceHolderAsync
        };
    }

    /// <summary>GET /admin/payments/unapplied?limit=&amp;nextToken= (a bounded Scan; see the service).</summary>
    private async Task<APIGatewayProxyResponse> HandleListUnappliedPaymentsAsync(APIGatewayProxyRequest request)
    {
        var service = UnappliedPaymentQueue();
        if (service == null)
        {
            return LambdaResponse.Error(503, "ADMIN_004", "Escrow audit or orders table not configured.");
        }

        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        queryParams.TryGetValue("nextToken", out var nextToken);
        var limit = Math.Min(ParseLimit(queryParams, 20), 50);

        var result = await service.ListAsync(limit, nextToken);
        if (!result.IsSuccess)
        {
            var error = result.Error!;
            return LambdaResponse.Error(error.HttpStatus, error.Code, error.Message, error.Field);
        }

        return LambdaResponse.Ok(result.Value!, AppJsonContext.Default.UnappliedPaymentListResponse);
    }

    /// <summary>
    /// POST /admin/payments/{orderId}/refund-manual with {paymentOrderId, telebirrRef, amount,
    /// reason[, merchOrderId]}. Records a refund made in the merchant portal; money-affecting
    /// bookkeeping, so it requires the admin pool's admin group (a role claim alone gets ESCROW_015).
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleRecordManualRefundAsync(
        string orderId, APIGatewayProxyRequest request, ILambdaContext context)
    {
        var service = UnappliedPaymentQueue();
        if (service == null)
        {
            return LambdaResponse.Error(503, "ADMIN_004", "Escrow audit or orders table not configured.");
        }

        RecordManualRefundRequest? body;
        try
        {
            body = JsonSerializer.Deserialize(request.Body ?? "", AppJsonContext.Default.RecordManualRefundRequest);
        }
        catch (JsonException)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid JSON in request body.");
        }

        if (body == null)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Request body is required.");
        }

        var adminUserId = AuthHelper.GetUserId(request) ?? "admin";
        var auditContext = AuditContext.From(request, adminUserId, "admin");
        var correlationId = AuditLogger.GetCorrelationId(request);

        var result = await service.RecordRefundAsync(
            orderId, body, adminUserId, AdminAuthHelper.IsInAdminGroup(request), auditContext, context);

        if (!result.IsSuccess)
        {
            var error = result.Error!;
            AuditLogger.LogAudit("ADMIN", "PAYMENT_REFUND_MANUAL",
                userId: adminUserId, correlationId: correlationId,
                entityType: "order", entityId: MoneyAlarmLog.LogId(orderId), outcome: "failure", errorCode: error.Code);
            return LambdaResponse.Error(error.HttpStatus, error.Code, error.Message, error.Field);
        }

        var value = result.Value!;
        AuditLogger.LogAudit("ADMIN", "PAYMENT_REFUND_MANUAL",
            userId: adminUserId, correlationId: correlationId,
            entityType: "order", entityId: MoneyAlarmLog.LogId(orderId), outcome: value.AlreadyRecorded ? "replay" : "success",
            detail: $"amountChecked={(value.AmountChecked ? "true" : "false")}");

        return LambdaResponse.Ok(value, AppJsonContext.Default.RecordManualRefundResponse);
    }

    // ──────────────────────────────────────────────
    // Fraud Signals
    // ──────────────────────────────────────────────

    /// <summary>
    /// GET /admin/fraud-signals?status=&amp;limit=&amp;nextToken= (fraud-detection-architecture.md section 19). FRD-07: a
    /// Query of one status partition of the sparse <c>StatusCreatedAtIndex</c>, newest <c>createdAt</c> first,
    /// instead of a Scan. <c>status</c> is <c>pending</c> (the default) or <c>reviewed</c>. Credit and whitelist rows
    /// carry no status, so the index never holds them; the signal-row filter stays as a second guard. Every
    /// distinct user on the page comes with the risk score of section 14, so Fraud Review groups by user.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleListFraudSignalsAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        if (string.IsNullOrEmpty(_fraudSignalsTable))
        {
            return LambdaResponse.Ok(
                new AdminFraudSignalListResponse { Signals = new List<FraudSignalDto>(), Total = 0 },
                AppJsonContext.Default.AdminFraudSignalListResponse);
        }

        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        queryParams.TryGetValue("status", out var requested);
        var status = string.IsNullOrEmpty(requested) ? FraudStatusPending : requested;
        if (status != FraudStatusPending && status != FraudStatusReviewed)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "status must be pending or reviewed.", "status");
        }

        var limit = Math.Min(ParseLimit(queryParams, 20), MaxIndexPageSize);
        if (!TryReadIndexToken(queryParams, FraudStatusIndexKeys, status, out var startKey))
        {
            return InvalidNextToken();
        }

        var (items, lastKey) = await QueryIndexPageAsync(
            _fraudSignalsTable, FraudStatusIndex, status, limit, startKey, newestFirst: true, ScanFilter.SignalRowsOnly);
        var signals = items.Select(MapToFraudSignalDto).ToList();

        var response = new AdminFraudSignalListResponse
        {
            Signals = signals,
            NextToken = lastKey == null ? null : PaginationTokenHelper.EncodeNextToken(lastKey),
            Total = signals.Count,
            Users = await ScoreSignalUsersAsync(signals)
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminFraudSignalListResponse);
    }

    /// <summary>
    /// FRD-07: the risk score (section 14) and display name of each distinct user of a Fraud Review page, in first
    /// appearance order. One <see cref="RiskScoreMemo"/> for the page, one bounded Query per user (the page holds
    /// at most <see cref="MaxIndexPageSize"/> rows, so at most that many users). A failed read is shown as
    /// unavailable, never as LOW.
    /// </summary>
    private async Task<List<FraudSignalUserDto>> ScoreSignalUsersAsync(List<FraudSignalDto> signals)
    {
        var userIds = signals.Select(s => s.UserId).Where(id => id.Length > 0).Distinct(StringComparer.Ordinal).ToList();
        if (userIds.Count == 0)
        {
            return new List<FraudSignalUserDto>();
        }

        // The cron's construction: the score never reads the crops or rate-limit tables.
        var memo = new RiskScoreMemo(new FraudDetectionService(
            _dynamoDb, _cropsTable, _fraudSignalsTable, new RateLimitRepository(_dynamoDb, "")));
        // The memo is not thread-safe, so every read is started here, on this thread, before any is awaited.
        var reads = userIds.Select(memo.GetAsync).ToList();
        var names = await BatchGetUserNamesAsync(userIds);
        var scores = await Task.WhenAll(reads);

        return userIds.Select((userId, i) => new FraudSignalUserDto
        {
            UserId = userId,
            DisplayName = names.GetValueOrDefault(userId),
            RiskScore = scores[i].Score,
            EnforcementScore = scores[i].EnforcementScore,
            RiskTier = RiskTierName(scores[i].Tier),
            Truncated = scores[i].Truncated,
            ScoreAvailable = scores[i].Source == RiskScoreSource.Computed
        }).ToList();
    }

    private static string RiskTierName(RiskTier tier) => tier switch
    {
        RiskTier.Critical => "critical",
        RiskTier.High => "high",
        RiskTier.Medium => "medium",
        _ => "low"
    };

    /// <summary>
    /// FRD-05: the admin's verbs on a signal (fraud-detection-architecture.md section 19). The score counts
    /// every resolution but <c>approve</c> and <c>whitelist</c> (section 14.2), so anything else, a
    /// capitalised verb included, is refused before it can be stored.
    /// </summary>
    private static readonly string[] FraudActions = { "approve", "reject", "whitelist" };

    private async Task<APIGatewayProxyResponse> HandleFraudActionAsync(
        string signalId,
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        if (string.IsNullOrEmpty(_fraudSignalsTable))
        {
            return LambdaResponse.Error(503, "ADMIN_006", "Fraud signals table not configured.");
        }

        FraudActionRequest? body;
        try
        {
            body = JsonSerializer.Deserialize(
                request.Body ?? "",
                AppJsonContext.Default.FraudActionRequest);
        }
        catch (JsonException)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid JSON in request body.");
        }

        if (body == null)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Request body is required.");
        }

        // FUP-148: a missing action has the action's own code and field (it was ADMIN_005 "Invalid JSON").
        if (string.IsNullOrWhiteSpace(body.Action))
        {
            return LambdaResponse.Error(400, "ADMIN_009", "action is required.", "action");
        }

        if (!FraudActions.Contains(body.Action, StringComparer.Ordinal))
        {
            return LambdaResponse.Error(400, "ADMIN_009", "Unknown action. Use approve, reject or whitelist.");
        }

        // The path id encodes the table's composite key (userId + signalKey).
        if (!Services.FraudDetectionService.TryParseSignalId(signalId, out var signalUserId, out var signalKey))
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid fraud signal id.");
        }

        var nowUtc = DateTime.UtcNow;
        var now = nowUtc.ToString("o");
        var adminUserId = AuthHelper.GetUserId(request) ?? "admin";

        // FRD-05: the suspension comes before the review stamp, so a failure in between leaves the signal
        // pending and the admin can act again, never a reviewed signal with the user not suspended. FUP-103:
        // the whitelist row and the stamp are one transaction, so neither lands without the other. The row is
        // checked first, so a bad id has no side effect.
        // FRD-18: the same read carries what the outcome label links (its type, entity, prior decision).
        var signalRow = await ReadSignalRowAsync(signalUserId, signalKey);
        if (signalRow == null)
        {
            return LambdaResponse.Error(404, "ADMIN_006", "Fraud signal not found.");
        }

        // FRD-20 P1: the label's feature snapshot, read before the side effects below and the review stamp, so
        // the decided signal still counts and a whitelist being granted silences nothing yet. Read only, and
        // best effort: without one the decision goes on and its label carries no snapshot. A decision the
        // signal already carries writes no label, so it reads none.
        var snapshot = CarriesDecision(signalRow, body.Action) || string.IsNullOrEmpty(_transactionAuditTable)
            ? null
            : await new LabelFeatureSnapshotReader(_dynamoDb, _fraudSignalsTable, _usersTable, _escrowsTable)
                .ReadAsync(signalUserId, nowUtc, context.Logger.LogWarning);

        // reject: the signal keeps counting, and the user is suspended through the one suspend path.
        // Nothing is held here: the next settlement sweep that would pay or refund one of the user's
        // escrows holds it as fraud_confirmed (section 18.1).
        string? cognitoNote = null;
        var listingsLeft = false;
        if (body.Action == "reject")
        {
            var suspension = await ApplyUserActionAsync(
                signalUserId, new UserActionRequest { Action = "suspend", Reason = FraudConfirmedReason }, request, context);
            if (suspension.Error != null)
            {
                return suspension.Error;
            }

            cognitoNote = suspension.CognitoNote;
            // WC-281: the Lite copy onto the listings failed; the answer says so (the user page hides them).
            listingsLeft = suspension.ListingsLeft;
        }

        // status becomes "reviewed" (the admin UI keys on that value); the
        // chosen verb (approve/reject/whitelist) is kept in "resolution".
        // Still conditional: a row that went away since the read is not recreated.
        var stamp = new Update
        {
            TableName = _fraudSignalsTable,
            Key = new Dictionary<string, AttributeValue>
            {
                { "userId", new AttributeValue { S = signalUserId } },
                { "signalKey", new AttributeValue { S = signalKey } }
            },
            ConditionExpression = $"attribute_exists(userId) AND {ScanFilter.SignalRowsOnly.Expression}",
            UpdateExpression = "SET #status = :status, #resolution = :resolution, #reviewedBy = :reviewedBy, #reviewedAt = :reviewedAt, #reviewNotes = :notes",
            ExpressionAttributeNames = new Dictionary<string, string>(ScanFilter.SignalRowsOnly.Names)
            {
                { "#status", "status" },
                { "#resolution", "resolution" },
                { "#reviewedBy", "reviewedBy" },
                { "#reviewedAt", "reviewedAt" },
                { "#reviewNotes", "reviewNotes" }
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>(ScanFilter.SignalRowsOnly.Values)
            {
                { ":status", new AttributeValue { S = "reviewed" } },
                { ":resolution", new AttributeValue { S = body.Action } },
                { ":reviewedBy", new AttributeValue { S = adminUserId } },
                { ":reviewedAt", new AttributeValue { S = now } },
                { ":notes", body.Notes != null ? new AttributeValue { S = body.Notes } : new AttributeValue { NULL = true } }
            }
        };

        string? whitelistUntil = null;
        bool stamped;
        if (body.Action == "whitelist")
        {
            (whitelistUntil, var whitelistRow) = WhitelistRow(signalUserId, nowUtc, adminUserId, body.Notes);
            stamped = await StampWithWhitelistAsync(stamp, whitelistRow);
        }
        else
        {
            stamped = await StampAsync(stamp);
        }

        if (!stamped && body.Action != "reject")
        {
            // Nothing was written: approve has no side effect, and the whitelist row went with the stamp.
            return LambdaResponse.Error(404, "ADMIN_006", "Fraud signal not found.");
        }

        if (!stamped)
        {
            // FUP-103: the row went away (its TTL) between the read and the stamp, after the suspension. The
            // suspension stands, so the reject is answered and audited as done, not as a missing signal.
            context.Logger.LogWarning(
                $"FRAUD_REJECT_SIGNAL_GONE signalId={MoneyAlarmLog.LogId(signalId)} userId={MoneyAlarmLog.LogId(signalUserId)}");
        }

        await TransactionAuditWriter.EmitAsync(
            TxAuditRepo(), context, signalId, "fraud", signalId,
            $"fraud_{body.Action}", null, body.Action,
            AuditContext.From(request, adminUserId, "admin"),
            metadata: whitelistUntil == null
                ? body.Notes
                : $"whitelistUntil={whitelistUntil}" + (body.Notes != null ? $";notes={body.Notes}" : ""));
        AuditLogger.LogAudit("ADMIN", "FRAUD_ACTION",
            userId: adminUserId, correlationId: AuditLogger.GetCorrelationId(request),
            entityType: "fraudSignal", entityId: signalId, detail: body.Action, outcome: "success");
        await LabelFraudDecisionAsync(signalId, signalUserId, signalKey, signalRow, body, adminUserId, now,
            whitelistUntil, snapshot, request, context);

        var response = new FraudActionResponse
        {
            SignalId = signalId,
            Status = "reviewed",
            ReviewedAt = now,
            Resolution = body.Action,
            UserId = signalUserId,
            Message = body.Action switch
            {
                "approve" => "Fraud signal approved. It no longer counts toward the user's risk score.",
                "whitelist" => $"Fraud signal whitelisted. It no longer counts, and the user's soft signals do not count until {whitelistUntil}.",
                _ => (cognitoNote == null
                        ? "Fraud signal rejected. The user is suspended (fraud_confirmed) and signed out."
                        : $"Fraud signal rejected. The user is suspended (fraud_confirmed), but {cognitoNote}")
                    + (stamped ? "" : " The signal had expired and was removed before its review could be recorded on it.")
                    + (listingsLeft ? " The user's listings could not be hidden; suspend the user again from the user page." : "")
            },
            WhitelistUntil = whitelistUntil
        };

        if (body.Action != "reject")
        {
            return LambdaResponse.Ok(response, AppJsonContext.Default.FraudActionResponse);
        }

        var (openEscrows, complete) = await ReadOpenEscrowsAsync(signalUserId, context);
        return LambdaResponse.Ok(response with
        {
            Suspended = true,
            SuspendReason = FraudConfirmedReason,
            SessionsEnded = cognitoNote == null,
            ListingsLeft = listingsLeft ? true : null,
            OpenEscrows = openEscrows,
            OpenEscrowsComplete = complete
        }, AppJsonContext.Default.FraudActionResponse);
    }

    /// <summary>
    /// FRD-05: the row the action names when it exists and is a signal (legacy rows carry no
    /// <c>recordType</c>), else null; read consistently so a row written a moment ago is seen. FRD-18: it
    /// also projects what the outcome label needs: the signal's type, entity and first time, and the
    /// decision it carries now (<c>status</c>, <c>resolution</c>, <c>reviewedAt</c>).
    /// </summary>
    private async Task<Dictionary<string, AttributeValue>?> ReadSignalRowAsync(string userId, string signalKey)
    {
        var response = await _dynamoDb.GetItemAsync(new GetItemRequest
        {
            TableName = _fraudSignalsTable,
            Key = new Dictionary<string, AttributeValue>
            {
                { "userId", new AttributeValue { S = userId } },
                { "signalKey", new AttributeValue { S = signalKey } }
            },
            ConsistentRead = true,
            ProjectionExpression = "#u, #rt, #st, #res, #ra, #type, #et, #eid, #ca",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                { "#u", "userId" },
                { "#rt", "recordType" },
                { "#st", "status" },
                { "#res", "resolution" },
                { "#ra", "reviewedAt" },
                { "#type", "signalType" },
                { "#et", "entityType" },
                { "#eid", "entityId" },
                { "#ca", "createdAt" }
            }
        });
        return response?.Item is { Count: > 0 } item
               && (!item.TryGetValue("recordType", out var recordType)
                   || recordType.S == FraudDetectionService.RecordTypeSignal)
            ? item
            : null;
    }

    /// <summary>
    /// FRD-18 (section 20.1): the outcome label of a Fraud Review decision, after its stamp and audit row.
    /// One label per decision that changes what the signal says: a decision the signal already carries
    /// (a retry, or the same verb again) writes none. The key time is the previous decision's
    /// <c>reviewedAt</c>, or the signal's own <c>createdAt</c> while it was pending, so two identical
    /// decisions in flight write one row and every change of mind writes its own. Best effort: a failed
    /// write is logged and the action answers as before.
    /// </summary>
    private async Task LabelFraudDecisionAsync(
        string signalId, string signalUserId, string signalKey, Dictionary<string, AttributeValue> signalRow,
        FraudActionRequest body, string adminUserId, string now, string? whitelistUntil,
        LabelFeatureSnapshot? snapshot, APIGatewayProxyRequest request, ILambdaContext context)
    {
        string? Field(string name) => signalRow.TryGetValue(name, out var value) && !string.IsNullOrEmpty(value.S) ? value.S : null;

        var reviewed = Field("status") == "reviewed";
        if (CarriesDecision(signalRow, body.Action))
        {
            context.Logger.LogInformation(
                $"OUTCOME_LABEL_EXISTS case={OutcomeLabels.CaseFraudSignal} outcome={OutcomeLabels.FraudOutcome(body.Action)} caseId={MoneyAlarmLog.LogId(signalId)} reason=same_decision");
            return;
        }

        var createdAt = Field("createdAt") ?? signalKey.Split('#')[0];
        var entityType = Field("entityType");
        var entityId = Field("entityId");
        var orderId = SignalOrderId(entityType, entityId);
        await OutcomeLabelWriter.WriteAsync(TxAuditRepo(), new OutcomeLabel
        {
            Case = OutcomeLabels.CaseFraudSignal,
            CaseId = signalId,
            Outcome = OutcomeLabels.FraudOutcome(body.Action)!,
            Source = $"fraud_{body.Action}",
            TransactionId = signalId,
            KeyTime = reviewed ? Field("reviewedAt") ?? createdAt : createdAt,
            AdminId = adminUserId,
            LabelledAt = now,
            Reason = body.Notes,
            SubjectUserId = signalUserId,
            SignalIds = new[] { signalId },
            SignalType = Field("signalType") ?? (signalKey.Contains('#') ? signalKey[(signalKey.IndexOf('#') + 1)..] : null),
            SignalEntityType = entityType,
            SignalEntityId = entityId,
            SignalCreatedAt = createdAt,
            OrderId = orderId,
            EscrowId = entityType == "escrow" ? entityId : null,
            DeliveryId = entityType == "delivery" ? entityId : null,
            WhitelistUntil = whitelistUntil,
            Snapshot = snapshot
        }, AuditContext.From(request, adminUserId, "admin"), context);
    }

    /// <summary>The signal row is reviewed with this very action: a retry or the same verb again, which writes no label.</summary>
    private static bool CarriesDecision(Dictionary<string, AttributeValue> signalRow, string action) =>
        signalRow.TryGetValue("status", out var status) && status.S == "reviewed"
        && signalRow.TryGetValue("resolution", out var resolution) && resolution.S == action;

    /// <summary>
    /// FRD-05: the user's one whitelist row (section 20) and its end (ISO 8601). A new whitelist replaces the
    /// old one. <c>expiresAt</c>, the table's TTL attribute, is the same instant, so the row goes once it no
    /// longer applies.
    /// </summary>
    private static (string UntilIso, Dictionary<string, AttributeValue> Item) WhitelistRow(
        string userId, DateTime nowUtc, string adminUserId, string? notes)
    {
        var until = nowUtc.AddDays(FraudDetectionService.WhitelistDaysFrom(Environment.GetEnvironmentVariable));
        var untilIso = until.ToString("o", CultureInfo.InvariantCulture);
        var item = new Dictionary<string, AttributeValue>
        {
            { "userId", new AttributeValue { S = userId } },
            { "signalKey", new AttributeValue { S = FraudDetectionService.WhitelistSignalKey } },
            { "recordType", new AttributeValue { S = FraudDetectionService.RecordTypeWhitelist } },
            { "whitelistUntil", new AttributeValue { S = untilIso } },
            { "expiresAt", new AttributeValue { N = new DateTimeOffset(until).ToUnixTimeSeconds().ToString(CultureInfo.InvariantCulture) } },
            { "reviewedBy", new AttributeValue { S = adminUserId } },
            { "reviewedAt", new AttributeValue { S = nowUtc.ToString("o", CultureInfo.InvariantCulture) } }
        };
        if (notes != null)
        {
            item["reviewNotes"] = new AttributeValue { S = notes };
        }

        return (untilIso, item);
    }

    /// <summary>The review stamp of approve and reject; false when its condition failed (the row is gone).</summary>
    private async Task<bool> StampAsync(Update stamp)
    {
        try
        {
            await _dynamoDb.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = stamp.TableName,
                Key = stamp.Key,
                ConditionExpression = stamp.ConditionExpression,
                UpdateExpression = stamp.UpdateExpression,
                ExpressionAttributeNames = stamp.ExpressionAttributeNames,
                ExpressionAttributeValues = stamp.ExpressionAttributeValues
            });
            return true;
        }
        catch (ConditionalCheckFailedException)
        {
            return false;
        }
    }

    /// <summary>
    /// FUP-103: the whitelist's stamp and its whitelist row in one transaction. Before, the row was written
    /// first, so a failed stamp left it behind with the signal pending, and an approve or a reject chosen
    /// instead kept the soft bypass until <c>whitelistUntil</c>. False when the stamp's condition failed (the
    /// row is gone), with nothing written; any other failure throws (answered 500) with nothing written.
    /// </summary>
    private async Task<bool> StampWithWhitelistAsync(Update stamp, Dictionary<string, AttributeValue> whitelistRow)
    {
        try
        {
            await _dynamoDb.TransactWriteItemsAsync(new TransactWriteItemsRequest
            {
                TransactItems = new List<TransactWriteItem>
                {
                    new() { Update = stamp },
                    new() { Put = new Put { TableName = _fraudSignalsTable, Item = whitelistRow } }
                }
            });
            return true;
        }
        catch (TransactionCanceledException ex)
            when (ex.CancellationReasons is { Count: > 0 } reasons && reasons[0]?.Code == "ConditionalCheckFailed")
        {
            return false;
        }
    }

    private static readonly (string Index, string Field, string Party)[] PartyEscrowIndexes =
    {
        ("BuyerStatusIndex", "buyerId", "buyer"),
        ("FarmerStatusIndex", "farmerId", "farmer"),
        ("TruckerStatusIndex", "truckerId", "trucker")
    };

    /// <summary>Escrow statuses that still hold a party's money (section 18.1).</summary>
    private static readonly string[] OpenEscrowStatuses = { "escrowed", "disputed", "dispute_resolved", EscrowHoldFields.Status };

    private const int OpenEscrowPageSize = 100;
    private const int OpenEscrowPagesPerIndex = 5;
    private const int MaxOpenEscrows = 50;

    /// <summary>
    /// FRD-05: the rejected user's open escrows, read-only, from the three party indexes with a status
    /// filter (section 18.1): every index, so a role changed by an admin keeps its older escrows in view.
    /// Bounded by <see cref="OpenEscrowPagesPerIndex"/> pages per index and <see cref="MaxOpenEscrows"/>
    /// escrows. <c>Complete</c> is false when a bound cut the read or it failed; the suspension stands
    /// either way, since the list only informs the admin.
    /// </summary>
    private async Task<(List<FraudOpenEscrowDto> Escrows, bool Complete)> ReadOpenEscrowsAsync(
        string userId, ILambdaContext context)
    {
        var escrows = new List<FraudOpenEscrowDto>();
        if (string.IsNullOrEmpty(_escrowsTable))
        {
            return (escrows, false);
        }

        var seen = new HashSet<string>(StringComparer.Ordinal);
        var complete = true;
        try
        {
            foreach (var (index, field, party) in PartyEscrowIndexes)
            {
                Dictionary<string, AttributeValue>? startKey = null;
                var pages = 0;
                do
                {
                    var query = new QueryRequest
                    {
                        TableName = _escrowsTable,
                        IndexName = index,
                        KeyConditionExpression = "#party = :userId",
                        FilterExpression = "#status IN (" + string.Join(", ", OpenEscrowStatuses.Select((_, i) => $":s{i}")) + ")",
                        ExpressionAttributeNames = new Dictionary<string, string>
                        {
                            { "#party", field },
                            { "#status", "status" }
                        },
                        ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                        {
                            { ":userId", new AttributeValue { S = userId } }
                        },
                        Limit = OpenEscrowPageSize,
                        ScanIndexForward = false
                    };
                    for (var i = 0; i < OpenEscrowStatuses.Length; i++)
                    {
                        query.ExpressionAttributeValues[$":s{i}"] = new AttributeValue { S = OpenEscrowStatuses[i] };
                    }

                    if (startKey != null)
                    {
                        query.ExclusiveStartKey = startKey;
                    }

                    var page = await _dynamoDb.QueryAsync(query);
                    pages++;
                    foreach (var row in (page.Items ?? new List<Dictionary<string, AttributeValue>>()).Select(DynamoDbHelper.FromItem))
                    {
                        var escrowId = GetString(row, "escrowId");
                        if (escrowId.Length == 0 || !seen.Add(escrowId))
                        {
                            continue; // a self-trade escrow names the user twice; list it once
                        }

                        if (escrows.Count == MaxOpenEscrows)
                        {
                            return (escrows, false);
                        }

                        escrows.Add(new FraudOpenEscrowDto
                        {
                            EscrowId = escrowId,
                            Status = GetString(row, "status"),
                            Party = party,
                            Amount = GetDecimal(row, "amount"),
                            OrderId = GetStringOrNull(row, "orderId"),
                            CreatedAt = GetStringOrNull(row, "createdAt")
                        });
                    }

                    startKey = page.LastEvaluatedKey is { Count: > 0 } next ? next : null;
                }
                while (startKey != null && pages < OpenEscrowPagesPerIndex);

                if (startKey != null)
                {
                    complete = false;
                }
            }
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"FRAUD_REJECT_OPEN_ESCROWS_UNREAD userId={MoneyAlarmLog.LogId(userId)} error={ex.GetType().Name}");
            return (escrows, false);
        }

        return (escrows, complete);
    }

    // ──────────────────────────────────────────────
    // Users
    // ──────────────────────────────────────────────

    /// <summary>
    /// WC-281: the <c>search</c> of the users list, matched in code on each row read. A name
    /// (<c>displayName</c>, <c>fullName</c>) or a phone number holds the text, whatever its case. A
    /// search made of digits also matches the phone by its digits alone, without a leading 0, so
    /// <c>0900100003</c> finds <c>+251900100003</c>. A whole user id matches its row.
    /// </summary>
    internal readonly struct UserSearchNeedle
    {
        private readonly string? _text;
        private readonly string? _digits;

        private UserSearchNeedle(string? text, string? digits)
        {
            _text = text;
            _digits = digits;
        }

        public static UserSearchNeedle From(string? search)
        {
            var text = search?.Trim();
            if (string.IsNullOrEmpty(text))
            {
                return new UserSearchNeedle(null, null);
            }

            string? digits = null;
            if (text.All(c => char.IsAsciiDigit(c) || c is '+' or ' ' or '-' or '(' or ')'))
            {
                digits = new string(text.Where(char.IsAsciiDigit).ToArray()).TrimStart('0');
                if (digits.Length < 3)
                {
                    digits = null;
                }
            }

            return new UserSearchNeedle(text, digits);
        }

        public bool Matches(Dictionary<string, AttributeValue> item)
        {
            if (_text == null)
            {
                return true;
            }

            var phone = Text(item, "phoneNumber");
            return Holds(phone, _text)
                   || Holds(Text(item, "displayName"), _text)
                   || Holds(Text(item, "fullName"), _text)
                   || string.Equals(Text(item, "userId"), _text, StringComparison.OrdinalIgnoreCase)
                   || (_digits != null && phone != null
                       && new string(phone.Where(char.IsAsciiDigit).ToArray()).Contains(_digits, StringComparison.Ordinal));
        }

        private static string? Text(Dictionary<string, AttributeValue> item, string key)
            => item.TryGetValue(key, out var value) ? value.S : null;

        private static bool Holds(string? value, string text)
            => value != null && value.Contains(text, StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>Rows one Scan of the users list may evaluate.</summary>
    internal const int UserListReadSize = 200;

    /// <summary>Most Scans one users list request makes to fill its page.</summary>
    internal const int UserListMaxReads = 10;

    private async Task<APIGatewayProxyResponse> HandleListUsersAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        queryParams.TryGetValue("role", out var role);
        queryParams.TryGetValue("search", out var search);
        queryParams.TryGetValue("nextToken", out var nextToken);
        var limit = ParseLimit(queryParams, 20);

        Dictionary<string, AttributeValue>? startKey = null;
        if (!string.IsNullOrEmpty(nextToken))
        {
            startKey = PaginationTokenHelper.DecodeNextToken(nextToken);
        }

        if (!string.IsNullOrEmpty(nextToken) && startKey == null)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid nextToken.");
        }

        // The role goes to DynamoDB; the search is matched here, on each row read, so it can ignore
        // case and the way a phone number was typed.
        string? filter = null;
        Dictionary<string, string>? attrNames = null;
        Dictionary<string, AttributeValue>? attrValues = null;
        if (!string.IsNullOrEmpty(role))
        {
            filter = "#role = :role";
            attrNames = new Dictionary<string, string> { ["#role"] = "role" };
            attrValues = new Dictionary<string, AttributeValue> { [":role"] = new AttributeValue { S = role } };
        }

        var needle = UserSearchNeedle.From(search);

        // WC-281: DynamoDB counts a Scan's Limit before its filter, so one read of `limit` rows showed
        // only the matches among the first `limit` users. Read on until the page is full or the table
        // ends, at most UserListMaxReads reads a request; a request that runs out of reads answers what
        // it found with a nextToken, so the caller goes on from there (the page may be short or empty).
        var users = new List<UserDto>(limit);
        Dictionary<string, AttributeValue>? nextKey = null;
        for (var reads = 0; reads < UserListMaxReads; reads++)
        {
            var scanRequest = new ScanRequest { TableName = _usersTable, Limit = UserListReadSize };
            if (startKey != null)
            {
                scanRequest.ExclusiveStartKey = startKey;
            }

            if (filter != null)
            {
                scanRequest.FilterExpression = filter;
                scanRequest.ExpressionAttributeNames = attrNames;
                scanRequest.ExpressionAttributeValues = attrValues;
            }

            var scanResponse = await _dynamoDb.ScanAsync(scanRequest);
            var lastKey = scanResponse.LastEvaluatedKey is { Count: > 0 } key ? key : null;
            var items = scanResponse.Items ?? new List<Dictionary<string, AttributeValue>>();
            nextKey = lastKey;

            for (var i = 0; i < items.Count; i++)
            {
                if (!needle.Matches(items[i]))
                {
                    continue;
                }

                users.Add(UserRepository.FromItem(items[i]));
                if (users.Count < limit)
                {
                    continue;
                }

                // The page is full. If a row of this read that was not looked at yet matches too, the
                // next page starts after the last row taken (the users table's key is userId alone).
                // If none does, the read's own key stands: the next page starts after this read, or
                // there is no next page when this read was the table's last.
                var moreInThisRead = false;
                for (var rest = i + 1; rest < items.Count && !moreInThisRead; rest++)
                {
                    moreInThisRead = needle.Matches(items[rest]);
                }

                if (moreInThisRead && items[i].TryGetValue("userId", out var lastTaken))
                {
                    nextKey = new Dictionary<string, AttributeValue> { ["userId"] = lastTaken };
                }

                break;
            }

            if (users.Count >= limit || lastKey == null)
            {
                break;
            }

            startKey = lastKey;
        }

        var newNextToken = nextKey == null ? null : PaginationTokenHelper.EncodeNextToken(nextKey);

        var response = new AdminUserListResponse
        {
            Users = users,
            NextToken = newNextToken,
            Total = users.Count
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminUserListResponse);
    }

    private async Task<APIGatewayProxyResponse> HandleGetUserAsync(
        string userId, APIGatewayProxyRequest request, ILambdaContext context)
    {
        // FUP-420: an older page of the profile history, before the oldest edit the admin was shown.
        string? before = null;
        if (request.QueryStringParameters != null
            && request.QueryStringParameters.TryGetValue(ProfileEditAudit.BeforeParam, out var rawBefore))
        {
            if (!ProfileEditAudit.TryBefore(rawBefore, out var parsed))
            {
                return LambdaResponse.Error(400, "ADMIN_005",
                    $"{ProfileEditAudit.BeforeParam} must be an ISO 8601 round-trip time, the editedAt of an edit.", ProfileEditAudit.BeforeParam);
            }

            before = parsed;
        }

        var userRepo = new UserRepository(_dynamoDb, _usersTable);
        var user = await userRepo.GetUserByIdAsync(userId);
        if (user == null)
        {
            return LambdaResponse.Error(404, "ADMIN_007", "User not found.");
        }

        // FRD-07: the reason is admin-only, so it travels next to the user, not on the party DTO.
        // FUP-317: a deleting or deleted account's old names are not shown (account-deletion.md: names go; ACC-05).
        var hidden = !string.IsNullOrEmpty(user.DeletionState);
        var (history, more) = hidden ? (null, false) : await ProfileHistoryAsync(userId, before, context);
        var response = new AdminUserDetailResponse
        {
            User = user,
            SuspendReason = user.SuspendReason,
            ProfileHistory = history,
            ProfileHistoryMore = history == null ? null : more,
            ProfileHistoryHidden = hidden ? true : null
        };
        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminUserDetailResponse);
    }

    /// <summary>
    /// FUP-317: the user's newest profile edits from their <c>profile-{userId}</c> transaction-audit rows, newest
    /// first, or (FUP-420) the newest ones older than <paramref name="before"/>: one bounded Query either way. Null
    /// when the table is not configured or the read fails: the user detail still answers.
    /// </summary>
    private async Task<(List<AdminProfileEditDto>? History, bool More)> ProfileHistoryAsync(
        string userId, string? before, ILambdaContext context)
    {
        var txRepo = TxAuditRepo();
        if (txRepo == null)
        {
            return (null, false);
        }

        try
        {
            var (rows, more) = await txRepo.GetLatestByTransactionAsync(
                ProfileEditAudit.TransactionId(userId), ProfileEditAudit.HistoryPageSize, before);
            return (rows.Where(r => GetString(r, "action") == ProfileEditAudit.Action)
                .Select(ProfileEditAudit.FromRow)
                .ToList(), more);
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning($"FUP-317: profile history read failed (non-fatal): [{ex.GetType().Name}]");
            return (null, false);
        }
    }

    private async Task<APIGatewayProxyResponse> HandleUserActionAsync(
        string userId,
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        UserActionRequest? body;
        try
        {
            body = JsonSerializer.Deserialize(
                request.Body ?? "",
                AppJsonContext.Default.UserActionRequest);
        }
        catch (JsonException)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid JSON in request body.");
        }

        if (body == null)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Request body is required.");
        }

        // FUP-148: a missing action has the action's own code and field (it was ADMIN_005 "Invalid JSON").
        if (string.IsNullOrWhiteSpace(body.Action))
        {
            return LambdaResponse.Error(400, "ADMIN_009", "action is required.", "action");
        }

        // FRD-05: typed here, the reject action's reason would make a plain suspension read as confirmed
        // fraud to the settlement sweep.
        if (body.Action == "suspend"
            && string.Equals(body.Reason?.Trim(), FraudConfirmedReason, StringComparison.OrdinalIgnoreCase))
        {
            return LambdaResponse.Error(400, "ADMIN_017",
                "This suspend reason is reserved for the Fraud Review reject action.");
        }

        var outcome = await ApplyUserActionAsync(userId, body, request, context);
        if (outcome.Error != null)
        {
            return outcome.Error;
        }

        var response = new UserActionResponse
        {
            UserId = userId,
            Action = body.Action,
            Status = "completed",
            UpdatedAt = outcome.UpdatedAt,
            Message = (outcome.CognitoNote == null
                    ? $"User action '{body.Action}' completed successfully."
                    : $"User action '{body.Action}' recorded, but {outcome.CognitoNote}")
                + (outcome.ReasonKept
                    ? $" The suspend reason stays {FraudConfirmedReason} (a Fraud Review reject); unsuspend first to replace it."
                    : "")
                // WC-281: the Lite copy onto the listings failed; the same action again writes it.
                + (outcome.ListingsLeft
                    ? " The user's listings could not be updated; repeat the action to hide or show them."
                    : ""),
            ListingsLeft = outcome.ListingsLeft ? true : null
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.UserActionResponse);
    }

    /// <summary>
    /// FRD-05: the suspend reason only the Fraud Review reject action writes. The settlement sweep holds
    /// the escrows of a user suspended with it as <c>fraud_confirmed</c> (fraud-detection-architecture.md
    /// section 18.1), so the user action route refuses it as free text.
    /// </summary>
    private const string FraudConfirmedReason = EscrowHoldFields.ReasonFraudConfirmed;

    /// <summary>What <see cref="ApplyUserActionAsync"/> did: an error to answer with, or the update time, the
    /// note for the admin when Cognito could not be updated, and whether a suspend kept the stored
    /// <c>fraud_confirmed</c> reason instead of the one given (FUP-103), and whether the Lite copy of the
    /// suspension onto the user's listings failed (WC-281).</summary>
    private readonly record struct UserActionOutcome(
        APIGatewayProxyResponse? Error, string UpdatedAt, string? CognitoNote, bool ReasonKept = false,
        bool ListingsLeft = false);

    /// <summary>
    /// The one implementation of the admin user actions: the profile row, Cognito, the audit rows. The user
    /// action route and the Fraud Review reject (FRD-05) both suspend through it.
    /// </summary>
    private async Task<UserActionOutcome> ApplyUserActionAsync(
        string userId,
        UserActionRequest body,
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        var now = DateTime.UtcNow.ToString("o");
        var updateParts = new List<string> { "#updatedAt = :now" };
        var removeParts = new List<string>();
        var attrNames = new Dictionary<string, string>
        {
            { "#updatedAt", "updatedAt" }
        };
        var attrValues = new Dictionary<string, AttributeValue>
        {
            { ":now", new AttributeValue { S = now } }
        };

        switch (body.Action)
        {
            case "suspend":
                updateParts.Add("#suspended = :suspended");
                attrNames["#suspended"] = "suspended";
                attrValues[":suspended"] = new AttributeValue { BOOL = true };
                if (body.Reason != null)
                {
                    updateParts.Add("#suspendReason = :reason");
                    attrNames["#suspendReason"] = "suspendReason";
                    attrValues[":reason"] = new AttributeValue { S = body.Reason };
                }
                break;
            case "unsuspend":
                updateParts.Add("#suspended = :suspended");
                attrNames["#suspended"] = "suspended";
                attrValues[":suspended"] = new AttributeValue { BOOL = false };
                // FRD-05: the reason ends with the suspension, so a stale fraud_confirmed never labels a
                // later suspension that gives no reason.
                removeParts.Add("#suspendReason");
                attrNames["#suspendReason"] = "suspendReason";
                break;
            case "verify":
                // WC-281 (lite-mode.md section 1): without Fayda the platform verifies no identity, and
                // the Fayda attributes of a user row stay empty.
                if (!FaydaRequired)
                {
                    return new UserActionOutcome(
                        LambdaResponse.Error(400, "ADMIN_009", "Unknown action: verify"), now, null);
                }

                updateParts.Add("#faydaVerified = :verified");
                attrNames["#faydaVerified"] = "faydaVerified";
                attrValues[":verified"] = new AttributeValue { BOOL = true };
                break;
            case "change_role":
                if (string.IsNullOrEmpty(body.NewRole))
                {
                    return new UserActionOutcome(
                        LambdaResponse.Error(400, "ADMIN_008", "NewRole is required for change_role action."), now, null);
                }
                // Allowlist guard (CHAIN-01): reject any role outside the three marketplace
                // roles. This forbids escalation to "admin" (which EscrowService trusts for
                // fund release) and any other arbitrary value. Compared case-insensitively;
                // the canonical lowercase value is stored.
                var requestedRole = AssignableRoles.FirstOrDefault(
                    r => string.Equals(r, body.NewRole, StringComparison.OrdinalIgnoreCase));
                if (requestedRole == null)
                {
                    return new UserActionOutcome(
                        LambdaResponse.Error(400, "ADMIN_011", "NewRole must be one of: farmer, trucker, buyer."), now, null);
                }
                updateParts.Add("#role = :newRole");
                attrNames["#role"] = "role";
                attrValues[":newRole"] = new AttributeValue { S = requestedRole };
                break;
            default:
                return new UserActionOutcome(
                    LambdaResponse.Error(400, "ADMIN_009", $"Unknown action: {body.Action}"), now, null);
        }

        // FUP-103: a free-text reason never replaces fraud_confirmed. That reason is what the settlement sweep
        // holds the user's escrows as and what the outcome labels record, so it stays until an unsuspend.
        var guardFraudReason = body.Action == "suspend" && body.Reason != null && body.Reason != FraudConfirmedReason;
        var reasonKept = false;
        if (body.Action == "change_role" && !string.IsNullOrEmpty(RatingsTable))
        {
            // FUP-196: the role write also rebuilds the stored rating for the new role (rating-api.md "Stored
            // aggregate" step 5). The users row losing its race three times throws and answers 500 with nothing
            // of it written. Flags beyond its transaction that keep losing are logged; the change stands.
            var rebuild = new RatingRoleRebuild(_dynamoDb, _usersTable, RatingsTable) { Delay = RoleRebuildDelay };
            var changed = await rebuild.ChangeRoleAsync(userId, attrValues[":newRole"].S, now);
            if (changed == RoleChangeOutcome.NoUser)
            {
                return new UserActionOutcome(LambdaResponse.Error(404, "ADMIN_007", "User not found."), now, null);
            }

            if (changed == RoleChangeOutcome.ChangedFlagsLeft)
            {
                context.Logger.LogWarning($"{RatingRoleRebuild.FlagsLeftToken} user={MoneyAlarmLog.LogId(userId)}");
            }
        }
        else
        {
            try
            {
                await _dynamoDb.UpdateItemAsync(UserUpdate(userId, updateParts, removeParts, attrNames, attrValues, guardFraudReason));
            }
            catch (ConditionalCheckFailedException ex) when (guardFraudReason && ex.Item is { Count: > 0 })
            {
                // The row exists, so it holds fraud_confirmed: suspend again without the free-text reason.
                reasonKept = true;
                updateParts.Remove("#suspendReason = :reason");
                attrNames.Remove("#suspendReason");
                attrValues.Remove(":reason");
                try
                {
                    await _dynamoDb.UpdateItemAsync(UserUpdate(userId, updateParts, removeParts, attrNames, attrValues, guardFraudReason: false));
                }
                catch (ConditionalCheckFailedException)
                {
                    return new UserActionOutcome(LambdaResponse.Error(404, "ADMIN_007", "User not found."), now, null);
                }
            }
            catch (ConditionalCheckFailedException)
            {
                return new UserActionOutcome(LambdaResponse.Error(404, "ADMIN_007", "User not found."), now, null);
            }
        }

        // FUP-95: the audit row follows the profile write it records, before anything that can still fail. A
        // failed phone read or Cognito call after it answers 500, and the suspension already stands.
        var actingAdminId = AuthHelper.GetUserId(request) ?? "admin";
        await TransactionAuditWriter.EmitAsync(
            TxAuditRepo(), context, userId, "user", userId,
            $"user_{body.Action}", null, null,
            AuditContext.From(request, actingAdminId, "admin"),
            metadata: body.Action == "change_role" ? body.NewRole
                : reasonKept ? $"keptReason={FraudConfirmedReason};reason={body.Reason}"
                : body.Reason);

        // ESC-29: the owner fields copied onto the user's listings follow the suspension (daily job).
        await MarkReputationCopyDueAsync(userId, body.Action, context);

        // The DynamoDB flag alone left refreshed and live tokens working: push the
        // change into Cognito so sessions actually end (or the new role is issued).
        var cognitoNote = await ApplyAccountControlAsync(userId, body.Action, attrValues, context);

        // FUP-163: the copies follow in this request, after the sessions were ended (best effort).
        await RefreshReputationAfterSuspensionAsync(userId, body.Action, context);

        // WC-281: in Lite the listings leave (or rejoin) the buyers' browse with the suspension.
        var listingsFollowed = await CopySuspensionToListingsInLiteAsync(userId, body.Action, context);

        AuditLogger.LogAudit("ADMIN", "USER_ACTION",
            userId: actingAdminId, correlationId: AuditLogger.GetCorrelationId(request),
            entityType: "user", entityId: userId, detail: body.Action, outcome: "success");

        return new UserActionOutcome(null, now, cognitoNote, reasonKept, ListingsLeft: !listingsFollowed);
    }

    /// <summary>
    /// The profile write of a user action. With <paramref name="guardFraudReason"/> it also requires that the
    /// stored reason is not <c>fraud_confirmed</c> and returns the old row when the condition fails, so a
    /// missing user (no row) and a kept reason can be told apart.
    /// </summary>
    private UpdateItemRequest UserUpdate(
        string userId, List<string> updateParts, List<string> removeParts,
        Dictionary<string, string> attrNames, Dictionary<string, AttributeValue> attrValues, bool guardFraudReason)
    {
        var values = new Dictionary<string, AttributeValue>(attrValues);
        if (guardFraudReason)
        {
            values[":fraudReason"] = new AttributeValue { S = FraudConfirmedReason };
        }

        return new UpdateItemRequest
        {
            TableName = _usersTable,
            Key = new Dictionary<string, AttributeValue>
            {
                { "userId", new AttributeValue { S = userId } }
            },
            UpdateExpression = "SET " + string.Join(", ", updateParts)
                + (removeParts.Count > 0 ? " REMOVE " + string.Join(", ", removeParts) : ""),
            ExpressionAttributeNames = new Dictionary<string, string>(attrNames),
            ExpressionAttributeValues = values,
            ConditionExpression = guardFraudReason
                ? "attribute_exists(userId) AND (attribute_not_exists(#suspendReason) OR #suspendReason <> :fraudReason)"
                : "attribute_exists(userId)",
            ReturnValuesOnConditionCheckFailure = guardFraudReason ? ReturnValuesOnConditionCheckFailure.ALL_OLD : null
        };
    }

    /// <summary>
    /// suspend: disable the Cognito user and revoke every refresh token (live tokens
    /// die within 15 minutes). unsuspend: re-enable. change_role: rewrite custom:role
    /// and sign the user out so no token with the old role outlives the change.
    /// Returns a note for the admin when Cognito could not be updated; the profile
    /// row already carries the change, so the action is not rolled back.
    /// </summary>
    private async Task<string?> ApplyAccountControlAsync(
        string userId, string action, Dictionary<string, AttributeValue> attrValues, ILambdaContext context)
    {
        if (action is not ("suspend" or "unsuspend" or "change_role"))
        {
            return null;
        }

        if (_cognitoAuth == null)
        {
            context.Logger.LogWarning($"Cognito account control unavailable for user_{action} on {userId}.");
            return "the sign-in service was not updated (no Cognito client configured).";
        }

        var phone = await ReadUserPhoneAsync(userId);
        if (string.IsNullOrEmpty(phone))
        {
            return "the sign-in service was not updated (profile has no phone number).";
        }

        var failures = new List<string>();
        async Task Apply(string what, Task<AuthResult<bool>> call)
        {
            var result = await call;
            if (!result.IsSuccess)
            {
                failures.Add(what);
                AuditLogger.LogSecurity("ADMIN_ACCOUNT_CONTROL_FAILED", userId: userId,
                    detail: $"{action}:{what}:{result.Error!.Code}", outcome: "failure");
            }
        }

        switch (action)
        {
            case "suspend":
                await Apply("disable", _cognitoAuth.AdminDisableUserAsync(phone));
                await Apply("sign-out", _cognitoAuth.AdminGlobalSignOutAsync(phone));
                break;
            case "unsuspend":
                await Apply("enable", _cognitoAuth.AdminEnableUserAsync(phone));
                break;
            case "change_role":
                var newRole = attrValues.TryGetValue(":newRole", out var roleAttr) ? roleAttr.S : null;
                if (!string.IsNullOrEmpty(newRole))
                {
                    await Apply("role", _cognitoAuth.AdminSetRoleAsync(phone, newRole));
                }
                await Apply("sign-out", _cognitoAuth.AdminGlobalSignOutAsync(phone));
                break;
        }

        return failures.Count == 0
            ? null
            : $"the sign-in service update failed for: {string.Join(", ", failures)}.";
    }

    private async Task<string?> ReadUserPhoneAsync(string userId)
    {
        var response = await _dynamoDb.GetItemAsync(new GetItemRequest
        {
            TableName = _usersTable,
            Key = new Dictionary<string, AttributeValue> { { "userId", new AttributeValue { S = userId } } },
            ProjectionExpression = "phoneNumber"
        });
        return response.Item != null && response.Item.TryGetValue("phoneNumber", out var phone) ? phone.S : null;
    }

    // ──────────────────────────────────────────────
    // Health & Compliance
    // ──────────────────────────────────────────────

    private async Task<APIGatewayProxyResponse> HandleHealthOverviewAsync(ILambdaContext context)
    {
        var tableNames = new[] { _usersTable, _escrowsTable, _ordersTable, _cropsTable, _tripsTable }
            .Where(t => !string.IsNullOrEmpty(t))
            .ToArray();

        var activeTables = 0;
        foreach (var table in tableNames)
        {
            try
            {
                var desc = await _dynamoDb.DescribeTableAsync(table);
                if (desc.Table.TableStatus == TableStatus.ACTIVE)
                {
                    activeTables++;
                }
            }
            catch
            {
                // Table not accessible
            }
        }

        var response = new AdminHealthOverviewResponse
        {
            Status = activeTables == tableNames.Length ? "healthy" : "degraded",
            Region = Environment.GetEnvironmentVariable("AWS_REGION") ?? "unknown",
            ActiveTables = activeTables,
            Uptime = "N/A",
            CheckedAt = DateTime.UtcNow.ToString("o")
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminHealthOverviewResponse);
    }

    private async Task<APIGatewayProxyResponse> HandleComplianceSummaryAsync(ILambdaContext context)
    {
        var totalTransactions = await ScanCountAsync(_escrowsTable);
        // FUP-555: no index on faydaVerified, so the users counts stay filtered Scans.
        var faydaVerified = await ScanCountWithBoolFilterAsync(_usersTable, "faydaVerified", true);
        var unverified = await ScanCountWithBoolFilterAsync(_usersTable, "faydaVerified", false);
        var disputesOpen = await EscrowStatusCountAsync("disputed");
        var disputesResolved = await EscrowStatusCountAsync("dispute_resolved");
        var (totalVolume, _) = await ScanEscrowTotalsAsync();

        var response = new AdminComplianceSummaryResponse
        {
            TotalTransactions = totalTransactions,
            FaydaVerifiedUsers = faydaVerified,
            UnverifiedUsers = unverified,
            DisputesOpen = disputesOpen,
            DisputesResolved = disputesResolved,
            TotalVolume = totalVolume,
            Currency = "ETB",
            GeneratedAt = DateTime.UtcNow.ToString("o")
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminComplianceSummaryResponse);
    }

    // ──────────────────────────────────────────────
    // Analytics
    // ──────────────────────────────────────────────

    private async Task<APIGatewayProxyResponse> HandleRevenueAnalyticsAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        queryParams.TryGetValue("period", out var period);
        period ??= "all";

        var (totalVolume, totalCommissions) = await ScanEscrowTotalsAsync();
        // "completed" is the terminal settled state (contract §Status Definitions): every leg is
        // paid. "released" means the farmer is paid; it stays released while the trucker leg is
        // still owed (ESC-04), so such an escrow counts here only once that leg is paid.
        var completedCount = await EscrowStatusCountAsync("completed");

        var avgCommission = completedCount > 0 ? totalCommissions / completedCount : 0m;

        var response = new AdminRevenueAnalyticsResponse
        {
            TotalCommissions = totalCommissions,
            TotalVolume = totalVolume,
            TransactionCount = completedCount,
            AverageCommission = avgCommission,
            Currency = "ETB",
            Period = period,
            GeneratedAt = DateTime.UtcNow.ToString("o")
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminRevenueAnalyticsResponse);
    }

    private async Task<APIGatewayProxyResponse> HandleTransactionAnalyticsAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        queryParams.TryGetValue("period", out var period);
        period ??= "all";

        var total = await ScanCountAsync(_escrowsTable);
        // Terminal settled state is "completed", not "released" (the farmer is paid but a
        // trucker leg may still be owed, ESC-04).
        var completed = await EscrowStatusCountAsync("completed");
        // In-flight (funded, not yet released) escrows are stored as "escrowed",
        // not "held" — the old filter always returned 0.
        var pending = await EscrowStatusCountAsync("escrowed");
        var disputed = await EscrowStatusCountAsync("disputed");
        var refunded = await EscrowStatusCountAsync("refunded");
        var (totalVolume, _) = await ScanEscrowTotalsAsync();

        var response = new AdminTransactionAnalyticsResponse
        {
            TotalTransactions = total,
            CompletedTransactions = completed,
            PendingTransactions = pending,
            DisputedTransactions = disputed,
            RefundedTransactions = refunded,
            TotalVolume = totalVolume,
            Currency = "ETB",
            Period = period,
            GeneratedAt = DateTime.UtcNow.ToString("o")
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminTransactionAnalyticsResponse);
    }

    // ──────────────────────────────────────────────
    // Transaction Monitor (unified order + delivery + escrow view)
    // ──────────────────────────────────────────────

    /// <summary>
    /// GET /admin/transactions — order-anchored list of every transaction with a
    /// derived lifecycle stage. Supports ?status= (exact order status), ?search=
    /// (order id / buyer / farmer name contains), and cursor pagination. The order
    /// status alone encodes the stage, and orders carry party names, so this is a
    /// single scan with no per-row joins. FUP-80: with ?status= it reads that status
    /// partition of <see cref="OrderStatusIndex"/> instead of the whole table.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleListTransactionsAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        if (string.IsNullOrEmpty(_ordersTable))
        {
            return LambdaResponse.Ok(
                new AdminTransactionListResponse { Transactions = new List<AdminTransactionSummary>(), Total = 0 },
                AppJsonContext.Default.AdminTransactionListResponse);
        }

        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        queryParams.TryGetValue("status", out var status);
        queryParams.TryGetValue("search", out var search);
        var limit = ParseLimit(queryParams, 50);

        var scanRequest = new ScanRequest { TableName = _ordersTable };

        var filterParts = new List<string>();
        var attrNames = new Dictionary<string, string>();
        var attrValues = new Dictionary<string, AttributeValue>();

        // FUP-80: a status is read as its partition of the orders' StatusCreatedAtIndex (every order carries
        // status and createdAt), newest first, instead of a Scan of the whole table filtered by status.
        QueryRequest? statusQuery = null;
        if (!string.IsNullOrEmpty(status))
        {
            attrNames["#status"] = "status";
            attrValues[":status"] = new AttributeValue { S = status };
            statusQuery = new QueryRequest
            {
                TableName = _ordersTable,
                IndexName = OrderStatusIndex,
                KeyConditionExpression = "#status = :status",
                ScanIndexForward = false
            };
        }

        if (!string.IsNullOrEmpty(search))
        {
            filterParts.Add("(contains(#orderId, :search) OR contains(#buyerName, :search) OR contains(#farmerName, :search))");
            attrNames["#orderId"] = "orderId";
            attrNames["#buyerName"] = "buyerName";
            attrNames["#farmerName"] = "farmerName";
            attrValues[":search"] = new AttributeValue { S = search };
        }

        if (filterParts.Count > 0)
        {
            scanRequest.FilterExpression = string.Join(" AND ", filterParts);
            scanRequest.ExpressionAttributeNames = attrNames;
            scanRequest.ExpressionAttributeValues = attrValues;
        }

        if (statusQuery != null)
        {
            statusQuery.FilterExpression = scanRequest.FilterExpression;
            statusQuery.ExpressionAttributeNames = attrNames;
            statusQuery.ExpressionAttributeValues = attrValues;
        }

        // Scan has no ordering and applies the filter AFTER the per-page read, so we
        // page through (bounded) collecting EVERY match — otherwise a search would
        // silently miss rows beyond an arbitrary first page. Sort newest-first in
        // memory and return the most recent `limit`. Bounded by MaxScanItems to cap
        // cost; a GSI keyed for a global newest-first feed is the scale path.
        const int MaxScanItems = 5000;
        var matched = new List<Dictionary<string, object>>();
        Dictionary<string, AttributeValue>? lastKey = null;
        var scanned = 0;
        var capped = false;

        do
        {
            List<Dictionary<string, AttributeValue>> pageItems;
            Dictionary<string, AttributeValue> pageKey;
            if (statusQuery != null)
            {
                statusQuery.ExclusiveStartKey = lastKey;
                var page = await _dynamoDb.QueryAsync(statusQuery);
                scanned += page.ScannedCount ?? 0;
                pageItems = page.Items;
                pageKey = page.LastEvaluatedKey;
            }
            else
            {
                if (lastKey != null)
                {
                    scanRequest.ExclusiveStartKey = lastKey;
                }

                var resp = await _dynamoDb.ScanAsync(scanRequest);
                scanned += resp.ScannedCount ?? 0;
                pageItems = resp.Items;
                pageKey = resp.LastEvaluatedKey;
            }

            matched.AddRange(pageItems.Select(DynamoDbHelper.FromItem));
            lastKey = pageKey.Count > 0 ? pageKey : null;

            if (scanned >= MaxScanItems)
            {
                capped = true;
                break;
            }
        } while (lastKey != null);

        if (capped)
        {
            context.Logger.LogWarning(
                $"Transaction list scan hit the {MaxScanItems}-item cap; older transactions may be omitted.");
        }

        // Newest-first (createdAt is ISO-8601 → ordinal descending == chronological).
        matched.Sort((a, b) => string.CompareOrdinal(GetString(b, "createdAt"), GetString(a, "createdAt")));

        var response = new AdminTransactionListResponse
        {
            Transactions = matched.Take(limit).Select(MapToTransactionSummary).ToList(),
            NextToken = null,
            Total = matched.Count
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminTransactionListResponse);
    }

    /// <summary>
    /// GET /admin/transactions/{orderId} — the full stitched transaction. Joins the
    /// escrow (payment/settlement hub) via the OrderIndex GSI, the delivery via
    /// escrow.deliveryId, and merges order + delivery timestamps with the immutable
    /// escrow audit trail into a single chronological timeline.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleGetTransactionAsync(string orderId, ILambdaContext context)
    {
        var orderItem = await QuerySingleItemAsync(_ordersTable, "orderId", orderId);
        if (orderItem == null)
        {
            return LambdaResponse.Error(404, "ADMIN_012", "Transaction not found.");
        }

        var orderRow = DynamoDbHelper.FromItem(orderItem);
        var order = OrderFunction.MapToOrderDto(orderRow);

        // Escrow is the hub: it links the order to its delivery and holds the
        // payment/settlement state. Looked up by orderId via the OrderIndex GSI.
        var escrowItem = await GetEscrowByOrderIdAsync(orderId);
        EscrowDto? escrow = escrowItem != null ? MapToEscrowDto(escrowItem) : null;
        if (escrow != null)
        {
            await EnrichEscrowNamesAsync(new List<EscrowDto> { escrow });
        }

        // Unified audit for the order/delivery/admin legs (Phase 2), anchored on
        // orderId. Gathered first because it can also surface the deliveryId when
        // the escrow join can't (see below).
        var unifiedEvents = new List<Dictionary<string, object>>();
        var txRepo = TxAuditRepo();
        if (txRepo != null)
        {
            unifiedEvents.AddRange(await txRepo.GetByTransactionAsync(orderId));
        }

        // Delivery join: prefer the escrow's deliveryId (the primary link), but fall
        // back to a deliveryId surfaced by a unified delivery event — so the delivery
        // card + GPS still render for orders whose escrow lacks orderId (sparse
        // OrderIndex) or has no escrow yet. Admins see phone + QR token.
        var deliveryId = escrow?.DeliveryId;
        if (string.IsNullOrEmpty(deliveryId))
        {
            var deliveryEvent = unifiedEvents.FirstOrDefault(e => GetString(e, "entityType") == "delivery");
            if (deliveryEvent != null)
            {
                deliveryId = GetStringOrNull(deliveryEvent, "entityId");
            }
        }

        DeliveryDto? delivery = null;
        Dictionary<string, object>? deliveryRow = null;
        if (!string.IsNullOrEmpty(deliveryId) && !string.IsNullOrEmpty(_deliveriesTable))
        {
            var deliveryItem = await QuerySingleItemAsync(_deliveriesTable, "deliveryId", deliveryId);
            if (deliveryItem != null)
            {
                deliveryRow = DynamoDbHelper.FromItem(deliveryItem);
                delivery = WithDeliveryPhotoUrls(DeliveryFunction.MapToDeliveryDto(
                    deliveryRow, includePhone: true, includeQrToken: true), deliveryRow, context);
            }
        }

        // Also pull any delivery events anchored on the deliveryId (when the order
        // wasn't known at write time), deduped against the by-order query.
        if (txRepo != null && !string.IsNullOrEmpty(deliveryId))
        {
            var seen = new HashSet<string>(unifiedEvents.Select(e => GetString(e, "auditId")));
            var byDelivery = await txRepo.GetByEntityAsync(deliveryId);
            unifiedEvents.AddRange(byDelivery.Where(e => seen.Add(GetString(e, "auditId"))));
        }

        // The escrow audit trail is the real who/what/when for the payment leg.
        var auditEntries = new List<EscrowAuditEntryDto>();
        if (escrow != null && !string.IsNullOrEmpty(_escrowAuditTable))
        {
            var auditRepo = new EscrowAuditRepository(_dynamoDb, _escrowAuditTable);
            var auditItems = await auditRepo.GetAuditTrailAsync(escrow.EscrowId);
            auditEntries = auditItems.Select(MapToAuditEntry).ToList();
        }

        var response = new AdminTransactionDetailResponse
        {
            Order = order,
            Escrow = escrow,
            Delivery = delivery,
            Timeline = BuildTimeline(order, delivery, escrow, auditEntries, unifiedEvents),
            PickupEvidence = await PickupEvidenceAsync(orderRow, deliveryRow, escrowItem),
            // FUP-339: with the stored T8 and whether it may be extended now.
            DropoffEvidence = DropoffJudgement.EvidenceOf(orderRow, Clock(), DropoffJudgementOn),
            Conduct = await ConductAsync(order, context)
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminTransactionDetailResponse);
    }

    /// <summary>
    /// FUP-287: the pickup judgement with its check-ins as evidence (<see cref="PickupReopen.EvidenceOf"/>), null for
    /// an order never stamped judgeable. Whether the handoff can be confirmed depends on the order's active delivery:
    /// the one the view joined when it is that one, else read here, only for an order whose judgement can be re-opened.
    /// FUP-330: for a trucker no-show that can be re-opened, the delivery its re-open would bring back
    /// (<see cref="NoShowReopen.DeliveryIdOf"/>: the escrow's, else the slot's) decides the same for that action.
    /// </summary>
    private async Task<AdminPickupEvidenceDto?> PickupEvidenceAsync(
        Dictionary<string, object> orderRow, Dictionary<string, object>? joined, Dictionary<string, object>? escrowRow)
    {
        if (!PickupJudgement.IsStamped(orderRow) && !orderRow.ContainsKey(PickupReopen.Field))
        {
            return null;
        }

        async Task<Dictionary<string, object>?> DeliveryAsync(string deliveryId)
            => joined != null && GetString(joined, "deliveryId") == deliveryId
                ? joined
                : string.IsNullOrEmpty(_deliveriesTable)
                    ? null
                    : await new DeliveryRepository(_dynamoDb, _deliveriesTable).GetByIdAsync(deliveryId);

        var activeId = GetString(orderRow, "activeDeliveryId");
        var active = joined != null && activeId.Length > 0 && GetString(joined, "deliveryId") == activeId ? joined : null;
        if (active == null && activeId.Length > 0 && PickupReopen.RefusalOf(orderRow) == null)
        {
            active = await DeliveryAsync(activeId);
        }

        Dictionary<string, object>? noShow = null;
        if (NoShowReopen.RefusalOf(orderRow) == null && NoShowReopen.DeliveryIdOf(orderRow, escrowRow) is { Length: > 0 } noShowId)
        {
            noShow = await DeliveryAsync(noShowId);
        }

        return PickupReopen.EvidenceOf(orderRow, active, noShow);
    }

    /// <summary>Build the transaction-audit repository, or null when unconfigured.</summary>
    private ITransactionAuditRepository? TxAuditRepo() =>
        string.IsNullOrEmpty(_transactionAuditTable)
            ? null
            : new TransactionAuditRepository(_dynamoDb, _transactionAuditTable);

    /// <summary>
    /// GET /admin/audit — recent cross-entity audit feed (order/delivery/admin
    /// legs) newest-first, for the admin audit log. The escrow leg has its own
    /// per-escrow trail at /admin/escrows/{id}/audit.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleAuditLogAsync(
        APIGatewayProxyRequest request, ILambdaContext context)
    {
        var txRepo = TxAuditRepo();
        var entries = new List<AdminAuditEntryDto>();
        if (txRepo != null)
        {
            var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
            var limit = ParseLimit(queryParams, 100);
            var items = await txRepo.GetRecentAsync(limit);
            entries = items.Select(MapToTransactionAuditEntry).ToList();
        }

        var response = new AdminAuditListResponse { Entries = entries, Total = entries.Count };
        return LambdaResponse.Ok(response, AppJsonContext.Default.AdminAuditListResponse);
    }

    private static AdminAuditEntryDto MapToTransactionAuditEntry(Dictionary<string, object> item) =>
        new()
        {
            AuditId = GetString(item, "auditId"),
            TransactionId = GetString(item, "transactionId"),
            EntityType = GetString(item, "entityType"),
            EntityId = GetString(item, "entityId"),
            Action = GetString(item, "action"),
            FromState = GetStringOrNull(item, "fromState"),
            ToState = GetStringOrNull(item, "toState"),
            Actor = GetString(item, "actor"),
            ActorRole = GetStringOrNull(item, "actorRole"),
            IpAddress = GetStringOrNull(item, "ipAddress"),
            CorrelationId = GetStringOrNull(item, "correlationId"),
            Timestamp = ShownTimestamp(item) ?? "",
            // FUP-317: a profile edit's metadata is the old and new names; the audit log lists the edit without them.
            // They are read only on the user detail, which hides them for a deleting or deleted account.
            Metadata = GetString(item, "action") == ProfileEditAudit.Action ? null : GetStringOrNull(item, "metadata"),
        };

    /// <summary>
    /// FRD-18: when a transaction-audit row happened, as the timeline and the audit log show it. An outcome
    /// label is keyed on its case's time (fraud spec section 20.1), so it shows <c>labelledAt</c>, when the
    /// admin decided; every other row, and a label without it, shows its <c>timestamp</c>.
    /// </summary>
    private static string? ShownTimestamp(Dictionary<string, object> item) =>
        GetString(item, "entityType") == OutcomeLabels.EntityType && GetStringOrNull(item, "labelledAt") is { Length: > 0 } decided
            ? decided
            : GetStringOrNull(item, "timestamp");

    /// <summary>
    /// Look up the escrow for an order via the OrderIndex GSI (sparse — only escrows
    /// created from an order carry orderId). Returns the newest match, or null.
    /// </summary>
    private async Task<Dictionary<string, object>?> GetEscrowByOrderIdAsync(string orderId)
    {
        if (string.IsNullOrEmpty(_escrowsTable))
        {
            return null;
        }

        var request = new QueryRequest
        {
            TableName = _escrowsTable,
            IndexName = "OrderIndex",
            KeyConditionExpression = "#orderId = :orderId",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                { "#orderId", "orderId" }
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":orderId", new AttributeValue { S = orderId } }
            },
            Limit = 1,
            ScanIndexForward = false
        };

        var response = await _dynamoDb.QueryAsync(request);
        return response.Items.Count > 0 ? DynamoDbHelper.FromItem(response.Items[0]) : null;
    }

    /// <summary>
    /// Map an order item to a transaction-monitor summary row. Names live on the
    /// order record, so no user-table enrichment is needed.
    /// </summary>
    private static AdminTransactionSummary MapToTransactionSummary(Dictionary<string, object> item)
    {
        var status = GetString(item, "status");
        return new AdminTransactionSummary
        {
            OrderId = GetString(item, "orderId"),
            Status = status,
            Stage = DeriveStage(status),
            BuyerId = GetString(item, "buyerId"),
            BuyerName = GetStringOrNull(item, "buyerName"),
            FarmerId = GetString(item, "farmerId"),
            FarmerName = GetStringOrNull(item, "farmerName"),
            TruckerId = GetStringOrNull(item, "truckerId"),
            TruckerName = GetStringOrNull(item, "truckerName"),
            CropType = GetString(item, "cropType"),
            Quantity = GetDoubleValue(item, "quantity"),
            OrderTotal = GetDoubleValue(item, "orderTotal"),
            Currency = "ETB",
            PaymentMethod = GetStringOrNull(item, "paymentMethod"),
            CreatedAt = GetString(item, "createdAt"),
            UpdatedAt = GetString(item, "updatedAt")
        };
    }

    /// <summary>
    /// Collapse the fine-grained order status into a coarse lifecycle stage used to
    /// group/colour rows in the monitor. Kept in sync with the OrderDto state machine and
    /// admin/src/lib/transaction.ts. ESC-09: the order follows the money, so <c>disbursing</c>
    /// (paying out, possibly days in Manual Payouts) and <c>dispute_resolved</c> (decided) get
    /// stages of their own, and <c>rejected</c> ends like a cancel.
    /// </summary>
    internal static string DeriveStage(string status) => status switch
    {
        "created" or "pending_payment" => "awaiting_payment",
        "payment_submitted" or "funded" or OrderCommitment.AwaitingTransportStatus or "accepted"
            or "pickup_confirmed" or "in_transit" => "in_progress",
        "delivered" => "delivered",
        "disbursing" => "paying_out",
        "settled" => "completed",
        "cancelled" or "rejected" => "cancelled",
        "dispute_resolved" => "resolved",
        "payment_failed" or "disputed" => "problem",
        _ => "unknown"
    };

    /// <summary>
    /// Merge the order, delivery, and escrow-audit legs into one chronological
    /// timeline. ISO-8601 timestamps sort lexically; empty timestamps are dropped.
    /// </summary>
    private static List<AdminTransactionTimelineEvent> BuildTimeline(
        OrderDto? order,
        DeliveryDto? delivery,
        EscrowDto? escrow,
        List<EscrowAuditEntryDto> auditEntries,
        List<Dictionary<string, object>> unifiedEvents)
    {
        var events = new List<AdminTransactionTimelineEvent>();

        void Add(
            string? timestamp,
            string entity,
            string action,
            string? toState = null,
            string? actor = null,
            string? detail = null,
            LatLngDto? location = null,
            string? telebirrRef = null,
            string? fromState = null,
            string? ipAddress = null)
        {
            if (string.IsNullOrEmpty(timestamp))
            {
                return;
            }

            events.Add(new AdminTransactionTimelineEvent
            {
                Timestamp = timestamp,
                Entity = entity,
                Action = action,
                FromState = fromState,
                ToState = toState,
                Actor = actor,
                TelebirrRef = telebirrRef,
                IpAddress = ipAddress,
                Location = location,
                Detail = detail
            });
        }

        // Unified audit events (Phase 2) — the real who/what/when/where for the
        // order/delivery/admin legs. When present these supersede the synthesised
        // reconstruction below; GPS is attached from the delivery record by action.
        // Gated per-entity (not one combined flag) so a transaction that straddles
        // the Phase-2 deploy — a pre-deploy order with only post-deploy delivery
        // events, or vice versa — still gets the synthesised history for the leg
        // that has no unified events yet.
        var hasUnifiedOrder = false;
        var hasUnifiedDelivery = false;
        foreach (var e in unifiedEvents)
        {
            var entity = GetString(e, "entityType");
            var action = GetString(e, "action");
            if (entity == "order")
            {
                hasUnifiedOrder = true;
            }

            if (entity == "delivery")
            {
                hasUnifiedDelivery = true;
            }

            LatLngDto? location = null;
            if (entity == "delivery" && delivery != null)
            {
                location = action == "picked_up" ? delivery.GpsPickup
                    : action == "delivered" ? delivery.GpsDropoff
                    : null;
            }

            Add(ShownTimestamp(e), entity, action,
                toState: GetStringOrNull(e, "toState"),
                actor: GetStringOrNull(e, "actor"),
                detail: GetStringOrNull(e, "metadata"),
                location: location,
                fromState: GetStringOrNull(e, "fromState"),
                ipAddress: GetStringOrNull(e, "ipAddress"));
        }

        // Order leg synthesised from timestamp fields — only when the unified trail
        // has no order events (e.g. an order created before Phase 2). FRD-14: a dispute's escrow
        // can come without its order (no orderId, or the order is gone).
        if (!hasUnifiedOrder && order != null)
        {
            Add(order.CreatedAt, "order", "order_created", "created", order.BuyerName ?? order.BuyerId);
            Add(order.PaymentVerifiedAt, "order", "payment_verified", "funded",
                order.BuyerName ?? order.BuyerId, detail: BuildPaymentDetail(order));
            Add(order.RespondedAt, "order", "farmer_responded", null,
                order.FarmerName ?? order.FarmerId, detail: order.RejectionReason);
            Add(order.CancelledAt, "order", "order_cancelled", "cancelled", detail: order.CancelReason);
        }

        // Delivery leg synthesised likewise — independent of the order leg.
        if (!hasUnifiedDelivery && delivery != null)
        {
            Add(delivery.CreatedAt, "delivery", "delivery_created", "pending", delivery.TruckerName);
            Add(delivery.PickedUpAt, "delivery", "picked_up", "pickedUp",
                delivery.TruckerName, location: delivery.GpsPickup);
            Add(delivery.ConfirmedAt, "delivery", "delivered", "delivered",
                delivery.BuyerName, location: delivery.GpsDropoff);
        }

        // Escrow / payment leg — always from the immutable escrow audit trail.
        foreach (var entry in auditEntries)
        {
            Add(entry.Timestamp, "escrow", entry.Action, entry.ToState,
                entry.Actor, telebirrRef: entry.TelebirrRef, fromState: entry.FromState,
                ipAddress: entry.IpAddress);
        }

        // Chronological. Parse timestamps so mixed ISO-8601 precisions (with/without
        // fractional seconds) still order correctly; OrderBy is stable, so ties keep
        // insertion order.
        return events.OrderBy(e => ParseTimestamp(e.Timestamp)).ToList();
    }

    /// <summary>Parse an ISO-8601 timestamp for sorting; unparseable → epoch (sorts first).</summary>
    private static DateTimeOffset ParseTimestamp(string timestamp) =>
        DateTimeOffset.TryParse(timestamp, CultureInfo.InvariantCulture,
            DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var dto)
            ? dto
            : DateTimeOffset.MinValue;

    private static string? BuildPaymentDetail(OrderDto order)
    {
        if (!string.IsNullOrEmpty(order.CbeTransactionId))
        {
            return string.IsNullOrEmpty(order.PaymentMethod)
                ? order.CbeTransactionId
                : $"{order.PaymentMethod} · {order.CbeTransactionId}";
        }
        return order.PaymentMethod;
    }

    // ──────────────────────────────────────────────
    // DynamoDB Helpers
    // ──────────────────────────────────────────────

    private static string[] GetPathSegments(APIGatewayProxyRequest request)
    {
        var path = request.Path ?? "";
        return path.Split('/', StringSplitOptions.RemoveEmptyEntries);
    }

    private static int ParseLimit(IDictionary<string, string> queryParams, int defaultLimit)
    {
        if (queryParams.TryGetValue("limit", out var limitStr) &&
            int.TryParse(limitStr, out var limit) &&
            limit >= 1 && limit <= 100)
        {
            return limit;
        }
        return defaultLimit;
    }

    /// <summary>
    /// A filter on fraud-signals rows (FRD-05: signal rows only): the review stamp's condition and, since FRD-07,
    /// the second guard of the Fraud Review Query.
    /// </summary>
    private sealed record ScanFilter(
        string Expression, IReadOnlyDictionary<string, string> Names, IReadOnlyDictionary<string, AttributeValue> Values)
    {
        /// <summary>
        /// FRD-05: the fraud-signals rows that are signals (legacy rows carry no <c>recordType</c>). Credit and
        /// whitelist rows (fraud-detection-architecture.md section 20) stay out of the admin list and count,
        /// and the review action refuses them.
        /// </summary>
        public static ScanFilter SignalRowsOnly { get; } = new(
            "(attribute_not_exists(#recordType) OR #recordType = :signalRecord)",
            new Dictionary<string, string> { { "#recordType", "recordType" } },
            new Dictionary<string, AttributeValue>
            {
                { ":signalRecord", new AttributeValue { S = FraudDetectionService.RecordTypeSignal } }
            });
    }

    private async Task<int> ScanCountAsync(string tableName)
    {
        if (string.IsNullOrEmpty(tableName))
        {
            return 0;
        }

        var request = new ScanRequest
        {
            TableName = tableName,
            Select = Select.COUNT
        };

        var count = 0;
        Dictionary<string, AttributeValue>? lastKey = null;

        do
        {
            if (lastKey != null)
            {
                request.ExclusiveStartKey = lastKey;
            }

            var response = await _dynamoDb.ScanAsync(request);
            count += response.Count ?? 0;
            lastKey = response.LastEvaluatedKey.Count > 0 ? response.LastEvaluatedKey : null;
        } while (lastKey != null);

        return count;
    }

    private async Task<int> ScanCountWithFilterAsync(string tableName, string filterField, string filterValue)
    {
        if (string.IsNullOrEmpty(tableName))
        {
            return 0;
        }

        var request = new ScanRequest
        {
            TableName = tableName,
            Select = Select.COUNT,
            FilterExpression = "#field = :value",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                { "#field", filterField }
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":value", new AttributeValue { S = filterValue } }
            }
        };

        var count = 0;
        Dictionary<string, AttributeValue>? lastKey = null;

        do
        {
            if (lastKey != null)
            {
                request.ExclusiveStartKey = lastKey;
            }

            var response = await _dynamoDb.ScanAsync(request);
            count += response.Count ?? 0;
            lastKey = response.LastEvaluatedKey.Count > 0 ? response.LastEvaluatedKey : null;
        } while (lastKey != null);

        return count;
    }

    private async Task<int> ScanCountWithBoolFilterAsync(string tableName, string filterField, bool filterValue)
    {
        if (string.IsNullOrEmpty(tableName))
        {
            return 0;
        }

        var request = new ScanRequest
        {
            TableName = tableName,
            Select = Select.COUNT,
            FilterExpression = "#field = :value",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                { "#field", filterField }
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":value", new AttributeValue { BOOL = filterValue } }
            }
        };

        var count = 0;
        Dictionary<string, AttributeValue>? lastKey = null;

        do
        {
            if (lastKey != null)
            {
                request.ExclusiveStartKey = lastKey;
            }

            var response = await _dynamoDb.ScanAsync(request);
            count += response.Count ?? 0;
            lastKey = response.LastEvaluatedKey.Count > 0 ? response.LastEvaluatedKey : null;
        } while (lastKey != null);

        return count;
    }

    private async Task<(decimal TotalVolume, decimal TotalCommissions)> ScanEscrowTotalsAsync()
    {
        if (string.IsNullOrEmpty(_escrowsTable))
        {
            return (0m, 0m);
        }

        var request = new ScanRequest
        {
            TableName = _escrowsTable,
            ProjectionExpression = "amount, commission"
        };

        var totalVolume = 0m;
        var totalCommissions = 0m;
        Dictionary<string, AttributeValue>? lastKey = null;

        do
        {
            if (lastKey != null)
            {
                request.ExclusiveStartKey = lastKey;
            }

            var response = await _dynamoDb.ScanAsync(request);

            foreach (var item in response.Items)
            {
                if (item.TryGetValue("amount", out var amountAttr) && amountAttr.N != null)
                {
                    if (decimal.TryParse(amountAttr.N, NumberStyles.Any, CultureInfo.InvariantCulture, out var amount))
                    {
                        totalVolume += amount;
                    }
                }
                if (item.TryGetValue("commission", out var commAttr) && commAttr.N != null)
                {
                    if (decimal.TryParse(commAttr.N, NumberStyles.Any, CultureInfo.InvariantCulture, out var commission))
                    {
                        totalCommissions += commission;
                    }
                }
            }

            lastKey = response.LastEvaluatedKey.Count > 0 ? response.LastEvaluatedKey : null;
        } while (lastKey != null);

        return (totalVolume, totalCommissions);
    }

    /// <summary>
    /// One Scan page of an unfiltered list. FUP-80: the status-filtered lists read a status index instead
    /// (<see cref="EscrowStatusPageAsync"/>), so no filter is applied here.
    /// </summary>
    private async Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastKey)> ScanItemsAsync(
        string tableName,
        int limit,
        Dictionary<string, AttributeValue>? startKey)
    {
        if (string.IsNullOrEmpty(tableName))
        {
            return (new List<Dictionary<string, object>>(), null);
        }

        var request = new ScanRequest
        {
            TableName = tableName,
            Limit = limit
        };

        if (startKey != null)
        {
            request.ExclusiveStartKey = startKey;
        }

        var response = await _dynamoDb.ScanAsync(request);
        var lastKey = response.LastEvaluatedKey is { Count: > 0 } ? response.LastEvaluatedKey : null;
        return (response.Items.Select(DynamoDbHelper.FromItem).ToList(), lastKey);
    }

    /// <summary>
    /// FUP-80: one page of the escrows in <paramref name="status"/> (<c>GET /admin/escrows?status=</c> and
    /// <c>GET /admin/disputes</c>), a Query of that partition of <see cref="EscrowStatusIndex"/>, oldest
    /// <c>expiresAt</c> first, never a Scan. Every escrow is written with <c>status</c> and <c>expiresAt</c>, so the
    /// index holds them all (the settlement sweeps read it the same way). The next token is the index key of the
    /// last row, so the next page starts right after it.
    /// </summary>
    private async Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastKey)> EscrowStatusPageAsync(
        string status, int limit, Dictionary<string, AttributeValue>? startKey) =>
        string.IsNullOrEmpty(_escrowsTable)
            ? (new List<Dictionary<string, object>>(), null)
            : await QueryIndexPageAsync(_escrowsTable, EscrowStatusIndex, status, limit, startKey, newestFirst: false);

    /// <summary>
    /// FUP-555: the escrows in <paramref name="status"/>, counted on that partition of
    /// <see cref="EscrowStatusIndex"/> over every page, never a Scan. Every escrow write path sets
    /// <c>status</c> and <c>expiresAt</c> and none removes either, so the count is the filtered Scan's.
    /// </summary>
    private Task<int> EscrowStatusCountAsync(string status) =>
        QueryCountAsync(_escrowsTable, EscrowStatusIndex, status);

    // ──────────────────────────────────────────────
    // Status index queues (FRD-07)
    // ──────────────────────────────────────────────

    /// <summary>FRD-07: the sparse status index of the fraud-signals table (<c>status</c>, <c>createdAt</c>).</summary>
    internal const string FraudStatusIndex = "StatusCreatedAtIndex";

    /// <summary>FUP-80: the orders index by status (<c>status</c>, <c>createdAt</c>), which every order is on.</summary>
    internal const string OrderStatusIndex = "StatusCreatedAtIndex";

    /// <summary>
    /// FUP-555: the crops index by status (<c>status</c>, <c>createdAt</c>). <c>createdAt</c> is the table's sort
    /// key and the /sync create sets <c>status</c>, so every listing with a status is on it.
    /// </summary>
    internal const string CropStatusIndex = "StatusCreatedAtIndex";

    /// <summary>The key attributes of a <see cref="FraudStatusIndex"/> page's last evaluated key.</summary>
    private static readonly string[] FraudStatusIndexKeys = { "userId", "signalKey", "status", "createdAt" };

    private const string FraudStatusPending = "pending";
    private const string FraudStatusReviewed = "reviewed";

    /// <summary>The escrows index the settlement sweeps read by status (<c>status</c>, <c>expiresAt</c>).</summary>
    internal const string EscrowStatusIndex = "StatusExpiresIndex";

    /// <summary>The key attributes of an <see cref="EscrowStatusIndex"/> page's last evaluated key.</summary>
    private static readonly string[] EscrowStatusIndexKeys = { "escrowId", "createdAt", "status", "expiresAt" };

    /// <summary>The largest page of a status index queue; also bounds the risk scores read per Fraud Review page.</summary>
    private const int MaxIndexPageSize = 50;

    /// <summary>
    /// FRD-07: the start key of a status index page. A token that does not decode, or whose key belongs to another
    /// index or another status, is refused: a Query whose start key lies outside its partition fails, and starting
    /// over would answer the first page again as if it were the next one.
    /// </summary>
    private static bool TryReadIndexToken(
        IDictionary<string, string> queryParams, string[] keyNames, string status,
        out Dictionary<string, AttributeValue>? startKey)
    {
        startKey = null;
        if (!queryParams.TryGetValue("nextToken", out var nextToken) || string.IsNullOrEmpty(nextToken))
        {
            return true;
        }

        var decoded = PaginationTokenHelper.DecodeNextToken(nextToken);
        if (decoded == null
            || decoded.Count != keyNames.Length
            || !keyNames.All(decoded.ContainsKey)
            || decoded["status"].S != status)
        {
            return false;
        }

        startKey = decoded;
        return true;
    }

    private static APIGatewayProxyResponse InvalidNextToken() =>
        LambdaResponse.Error(400, "ADMIN_005", "Invalid nextToken.", "nextToken");

    /// <summary>
    /// FRD-07: one page of the <paramref name="status"/> partition of a status index, at most
    /// <paramref name="limit"/> rows. With a filter, a page the filter emptied is read on, each read asking only for
    /// the rows still missing, so the page never passes the limit and the next token resumes right after the
    /// last row read; at most <see cref="MaxFilteredScanPages"/> reads.
    /// </summary>
    private async Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastKey)> QueryIndexPageAsync(
        string tableName,
        string indexName,
        string status,
        int limit,
        Dictionary<string, AttributeValue>? startKey,
        bool newestFirst,
        ScanFilter? filter = null)
    {
        var items = new List<Dictionary<string, object>>();
        var lastKey = startKey;
        var pages = 0;
        do
        {
            var request = StatusQuery(tableName, indexName, status, filter);
            request.ScanIndexForward = !newestFirst;
            request.Limit = limit - items.Count;
            if (lastKey != null)
            {
                request.ExclusiveStartKey = lastKey;
            }

            var response = await _dynamoDb.QueryAsync(request);
            items.AddRange((response.Items ?? new List<Dictionary<string, AttributeValue>>()).Select(DynamoDbHelper.FromItem));
            lastKey = response.LastEvaluatedKey is { Count: > 0 } ? response.LastEvaluatedKey : null;
            pages++;
        }
        while (filter != null && items.Count < limit && lastKey != null && pages < MaxFilteredScanPages);

        return (items, lastKey);
    }

    /// <summary>FRD-07: the rows of one status partition of a status index, counted over every page.</summary>
    private async Task<int> QueryCountAsync(string tableName, string indexName, string status, ScanFilter? filter = null)
    {
        if (string.IsNullOrEmpty(tableName))
        {
            return 0;
        }

        var request = StatusQuery(tableName, indexName, status, filter);
        request.Select = Select.COUNT;

        var count = 0;
        Dictionary<string, AttributeValue>? lastKey = null;
        do
        {
            if (lastKey != null)
            {
                request.ExclusiveStartKey = lastKey;
            }

            var response = await _dynamoDb.QueryAsync(request);
            count += response.Count ?? 0;
            lastKey = response.LastEvaluatedKey is { Count: > 0 } ? response.LastEvaluatedKey : null;
        }
        while (lastKey != null);

        return count;
    }

    private static QueryRequest StatusQuery(string tableName, string indexName, string status, ScanFilter? filter)
    {
        var request = new QueryRequest
        {
            TableName = tableName,
            IndexName = indexName,
            KeyConditionExpression = "#status = :status",
            ExpressionAttributeNames = new Dictionary<string, string> { { "#status", "status" } },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":status", new AttributeValue { S = status } }
            }
        };
        if (filter != null)
        {
            request.FilterExpression = filter.Expression;
            foreach (var (name, attribute) in filter.Names)
            {
                request.ExpressionAttributeNames[name] = attribute;
            }

            foreach (var (name, value) in filter.Values)
            {
                request.ExpressionAttributeValues[name] = value;
            }
        }

        return request;
    }

    /// <summary>The most Scan pages (of <c>limit</c> rows each) one filtered admin list request reads.</summary>
    private const int MaxFilteredScanPages = 25;

    private async Task<Dictionary<string, AttributeValue>?> QuerySingleItemAsync(
        string tableName,
        string keyName,
        string keyValue,
        bool consistentRead = false)
    {
        var request = new QueryRequest
        {
            TableName = tableName,
            KeyConditionExpression = $"{keyName} = :id",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":id", new AttributeValue { S = keyValue } }
            },
            Limit = 1,
            ConsistentRead = consistentRead
        };

        var response = await _dynamoDb.QueryAsync(request);
        return response.Items.Count > 0 ? response.Items[0] : null;
    }

    /// <summary>
    /// Batch-fetch display names for a set of user IDs from the users table.
    /// Returns a dictionary mapping userId → displayName.
    /// </summary>
    private async Task<Dictionary<string, string>> BatchGetUserNamesAsync(IEnumerable<string> userIds)
    {
        var distinct = userIds.Where(id => !string.IsNullOrEmpty(id)).Distinct().ToList();
        var result = new Dictionary<string, string>();
        if (distinct.Count == 0)
        {
            return result;
        }

        // BatchGetItem supports max 100 keys per request
        foreach (var batch in distinct.Chunk(100))
        {
            var keys = batch.Select(id => new Dictionary<string, AttributeValue>
            {
                { "userId", new AttributeValue { S = id } }
            }).ToList();

            var requestItems = new Dictionary<string, KeysAndAttributes>
            {
                {
                    _usersTable,
                    new KeysAndAttributes
                    {
                        Keys = keys,
                        ProjectionExpression = "userId, displayName"
                    }
                }
            };

            // BatchGetItem can return UnprocessedKeys on partial results (response-size
            // cap or throttling) WITHOUT throwing; the low-level client does not auto-retry.
            // Re-issue with the leftover keys (bounded) so name enrichment isn't silently dropped.
            var attempts = 0;
            while (requestItems.Count > 0 && attempts++ < 5)
            {
                var response = await _dynamoDb.BatchGetItemAsync(new BatchGetItemRequest
                {
                    RequestItems = requestItems
                });

                if (response.Responses.TryGetValue(_usersTable, out var items))
                {
                    foreach (var item in items)
                    {
                        var id = item.TryGetValue("userId", out var uid) ? uid.S : "";
                        var name = item.TryGetValue("displayName", out var dn) ? dn.S : "";
                        if (!string.IsNullOrEmpty(id) && !string.IsNullOrEmpty(name))
                        {
                            result[id] = name;
                        }
                    }
                }

                requestItems = response.UnprocessedKeys is { Count: > 0 }
                    ? response.UnprocessedKeys
                    : new Dictionary<string, KeysAndAttributes>();
            }
        }

        return result;
    }

    /// <summary>
    /// Enrich a list of EscrowDto with buyer/farmer display names from the users table.
    /// </summary>
    private async Task EnrichEscrowNamesAsync(List<EscrowDto> escrows)
    {
        var userIds = escrows.SelectMany(e => new[] { e.BuyerId, e.FarmerId, e.TruckerId ?? "" });
        var names = await BatchGetUserNamesAsync(userIds);
        foreach (var e in escrows)
        {
            e.BuyerName ??= names.GetValueOrDefault(e.BuyerId);
            e.FarmerName ??= names.GetValueOrDefault(e.FarmerId);
            if (e.TruckerId != null)
            {
                e.TruckerName ??= names.GetValueOrDefault(e.TruckerId);
            }
        }
    }

    // ──────────────────────────────────────────────
    // DTO Mapping
    // ──────────────────────────────────────────────

    private static EscrowDto MapToEscrowDto(Dictionary<string, object> item)
    {
        // Build the nested dispute from the flat fields so the admin Disputes list
        // shows a Reason. Previously Dispute was hardcoded null, so the client's
        // row.dispute.reason was always empty. Mirrors EscrowService.MapToEscrowDto.
        DisputeDto? dispute = null;
        var disputeReason = GetStringOrNull(item, "disputeReason");
        var disputeId = GetStringOrNull(item, "disputeId");
        if (disputeReason != null || disputeId != null)
        {
            var evidenceRefsRaw = GetStringOrNull(item, "disputeEvidenceRefs");
            var evidenceRefs = string.IsNullOrEmpty(evidenceRefsRaw)
                ? null
                : evidenceRefsRaw.Split(',', StringSplitOptions.RemoveEmptyEntries).ToList();
            dispute = new DisputeDto
            {
                DisputeId = disputeId ?? "",
                EscrowId = GetString(item, "escrowId"),
                DisputedBy = GetString(item, "disputedBy"),
                Reason = disputeReason ?? "",
                Description = GetStringOrNull(item, "disputeDescription"),
                EvidenceRefs = evidenceRefs,
                Resolution = GetStringOrNull(item, "disputeResolution"),
                ResolvedBy = GetStringOrNull(item, "disputeResolvedBy"),
                ResolvedAt = GetStringOrNull(item, "disputeResolvedAt"),
                CreatedAt = GetString(item, "disputeCreatedAt"),
                Disposition = GetStringOrNull(item, DisputeDispositionFields.Disposition),
                DispositionReason = GetStringOrNull(item, DisputeDispositionFields.Reason),
                DispositionBy = GetStringOrNull(item, DisputeDispositionFields.By),
                DispositionAt = GetStringOrNull(item, DisputeDispositionFields.At),
                HandoffEvidence = DisputeHandoffEvidence.Read(item)
            };
        }

        return new EscrowDto
        {
            EscrowId = GetString(item, "escrowId"),
            DeliveryId = GetString(item, "deliveryId"),
            OrderId = GetStringOrNull(item, "orderId"),
            BuyerId = GetString(item, "buyerId"),
            BuyerName = GetStringOrNull(item, "buyerName"),
            FarmerId = GetString(item, "farmerId"),
            FarmerName = GetStringOrNull(item, "farmerName"),
            Amount = GetDecimal(item, "amount"),
            Commission = GetDecimal(item, "commission"),
            CommissionRate = GetDecimal(item, "commissionRate"),
            FarmerPayout = GetDecimal(item, "farmerPayout"),
            Currency = GetString(item, "currency", "ETB"),
            Status = GetString(item, "status"),
            TelebirrRef = GetStringOrNull(item, "telebirrRef"),
            TelebirrHoldRef = GetStringOrNull(item, "telebirrHoldRef"),
            TelebirrReleaseRef = GetStringOrNull(item, "telebirrReleaseRef"),
            TelebirrRefundRef = GetStringOrNull(item, "telebirrRefundRef"),
            Dispute = dispute,
            BuyerFaydaVerified = GetBool(item, "buyerFaydaVerified"),
            FarmerFaydaVerified = GetBool(item, "farmerFaydaVerified"),
            CreatedAt = GetString(item, "createdAt"),
            UpdatedAt = GetString(item, "updatedAt"),
            ExpiresAt = GetString(item, "expiresAt"),
            DeliveryConfirmedAt = GetStringOrNull(item, "deliveryConfirmedAt"),
            DisputeWindowEndsAt = GetStringOrNull(item, "disputeWindowEndsAt"),
            // FRD-13: when the sweep may pay it out (the payout delay); the class behind it stays in the log.
            ReleaseNotBefore = PayoutDelayPolicy.EffectiveReleaseNotBefore(item),
            ReleasedAt = GetStringOrNull(item, "releasedAt"),
            RefundedAt = GetStringOrNull(item, "refundedAt"),
            CompletedAt = GetStringOrNull(item, "completedAt"),
            // FRD-03: the hold fields are admin-only; the party mapping in EscrowService leaves them out.
            HoldReason = GetStringOrNull(item, EscrowHoldFields.HoldReason),
            HeldAt = GetStringOrNull(item, EscrowHoldFields.HeldAt),
            HeldBy = GetStringOrNull(item, EscrowHoldFields.HeldBy),
            HeldFromStatus = GetStringOrNull(item, EscrowHoldFields.HeldFromStatus),
            HeldFor = GetStringOrNull(item, EscrowHoldFields.HeldFor),
            // FUP-41: why the sweeps do not settle it (the double escrow exit and the payout gate runbook read it).
            SettlementBlockReason = GetStringOrNull(item, SettlementBlockFields.Reason),
            SettlementBlockReasonAt = GetStringOrNull(item, SettlementBlockFields.ReasonAt),
            Version = GetInt(item, "version", 1),
            // ESC-24: the transport leg and the ledger's view of the money (AdminFunction.Legs.cs).
            TruckerPayout = GetDecimalOrNull(item, "truckerPayout"),
            TruckerId = NullIfEmpty(GetStringOrNull(item, "truckerId")),
            TruckerName = NullIfEmpty(GetStringOrNull(item, "truckerName")),
            TruckerLeg = TruckerLegOf(item),
            LegStatus = LegStatusOf(item),
            RefundedTotal = LedgerEscrowFields.IsLedger(item) ? GetDecimal(item, LedgerEscrowFields.RefundedTotal) : null,
            ReleasedTotal = LedgerEscrowFields.IsLedger(item) ? GetDecimal(item, LedgerEscrowFields.ReleasedTotal) : null,
            VerdictAmounts = VerdictAmountsOf(item),
            // FUP-218: the 1.x manual payout legs, so a reference recorded by mistake can be corrected.
            ManualLegs = ManualLegsOf(item)
        };
    }

    private static EscrowAuditEntryDto MapToAuditEntry(Dictionary<string, object> item)
    {
        return new EscrowAuditEntryDto
        {
            AuditId = GetString(item, "auditId"),
            EscrowId = GetString(item, "escrowId"),
            Action = GetString(item, "action"),
            FromState = GetString(item, "fromState"),
            ToState = GetString(item, "toState"),
            Actor = GetString(item, "actor"),
            TelebirrRef = GetStringOrNull(item, "telebirrRef"),
            Timestamp = GetString(item, "timestamp"),
            IpAddress = GetStringOrNull(item, "ipAddress")
        };
    }

    private static FraudSignalDto MapToFraudSignalDto(Dictionary<string, object> item)
    {
        return new FraudSignalDto
        {
            SignalId = GetString(item, "signalId"),
            UserId = GetString(item, "userId"),
            SignalType = GetString(item, "signalType"),
            Severity = GetString(item, "severity"),
            Description = GetString(item, "description"),
            Status = GetString(item, "status"),
            Resolution = GetStringOrNull(item, "resolution"),
            EntityId = GetStringOrNull(item, "entityId"),
            EntityType = GetStringOrNull(item, "entityType"),
            ReviewedBy = GetStringOrNull(item, "reviewedBy"),
            ReviewedAt = GetStringOrNull(item, "reviewedAt"),
            ReviewNotes = GetStringOrNull(item, "reviewNotes"),
            CreatedAt = GetString(item, "createdAt"),
            OrderId = SignalOrderId(GetStringOrNull(item, "entityType"), GetStringOrNull(item, "entityId")),
            // FUP-202: who caused a row written onto another user (ESC-33); admin only, like the rest of the DTO.
            SourceUserId = NullIfEmpty(GetStringOrNull(item, FraudDetectionService.SourceUserIdAttribute)),
            AiConcern = GetStringOrNull(item, "aiConcern"),
            AiModel = GetStringOrNull(item, "aiModel"),
            AiLabels = AdvisoryLabels(item)
        };
    }

    /// <summary>
    /// FUP-145: the label map of an <c>AI_ADVISORY</c> row (<c>aiLabels</c>), by kind and number. Only on an advisory
    /// row, only entries shaped like a timeline label with a string id, at most
    /// <see cref="FraudAdvisory.MaxLabels"/>. Null without a usable map (every row written before the map was kept).
    /// </summary>
    private static List<FraudAdvisoryLabelDto>? AdvisoryLabels(Dictionary<string, object> item)
    {
        if (GetStringOrNull(item, "signalType") != FraudDetectionService.AdvisorySignalType
            || !item.TryGetValue("aiLabels", out var raw)
            || raw is not Dictionary<string, object> map)
        {
            return null;
        }

        var labels = map
            .Where(entry => FraudAdvisory.IsEntityLabel(entry.Key)
                            && entry.Value is string { Length: > 0 and <= FraudAdvisory.MaxLabelIdLength })
            .OrderBy(entry => FraudAdvisory.LabelKind(entry.Key), StringComparer.Ordinal)
            .ThenBy(entry => FraudAdvisory.LabelNumber(entry.Key))
            .Take(FraudAdvisory.MaxLabels)
            .Select(entry =>
            {
                var kind = FraudAdvisory.LabelKind(entry.Key);
                var id = (string)entry.Value;
                return new FraudAdvisoryLabelDto
                {
                    Label = entry.Key,
                    EntityType = kind,
                    EntityId = id,
                    OrderId = SignalOrderId(kind, id)
                };
            })
            .ToList();
        return labels.Count > 0 ? labels : null;
    }

    /// <summary>The key prefix of an order escrow (<c>escrow-order-{orderId}</c>, deterministic since ESC-01).</summary>
    private const string OrderEscrowIdPrefix = "escrow-order-";

    /// <summary>
    /// FRD-07: the order of the transaction timeline a signal belongs to, when its entity names one without a read:
    /// the order itself, or an order escrow. A delivery, trip, listing or delivery-initiated escrow has none.
    /// </summary>
    private static string? SignalOrderId(string? entityType, string? entityId)
    {
        if (string.IsNullOrEmpty(entityId))
        {
            return null;
        }

        return entityType switch
        {
            "order" => entityId,
            "escrow" when entityId.StartsWith(OrderEscrowIdPrefix, StringComparison.Ordinal)
                          && entityId.Length > OrderEscrowIdPrefix.Length => entityId[OrderEscrowIdPrefix.Length..],
            _ => null
        };
    }

    private static string GetString(Dictionary<string, object> item, string key, string defaultValue = "")
    {
        return item.TryGetValue(key, out var val) ? val?.ToString() ?? defaultValue : defaultValue;
    }

    private static string? GetStringOrNull(Dictionary<string, object> item, string key)
    {
        return item.TryGetValue(key, out var val) ? val?.ToString() : null;
    }

    private static decimal GetDecimal(Dictionary<string, object> item, string key)
    {
        if (item.TryGetValue(key, out var val) && val != null)
        {
            if (val is decimal d)
            {
                return d;
            }

            if (decimal.TryParse(val.ToString(), NumberStyles.Any, CultureInfo.InvariantCulture, out var parsed))
            {
                return parsed;
            }
        }
        return 0m;
    }

    private static int GetInt(Dictionary<string, object> item, string key, int defaultValue = 0)
    {
        if (item.TryGetValue(key, out var val) && val != null)
        {
            if (val is int i)
            {
                return i;
            }

            if (int.TryParse(val.ToString(), out var parsed))
            {
                return parsed;
            }
        }
        return defaultValue;
    }

    private static double GetDoubleValue(Dictionary<string, object> item, string key)
    {
        if (item.TryGetValue(key, out var val) && val != null)
        {
            if (val is double d)
            {
                return d;
            }

            if (double.TryParse(val.ToString(), NumberStyles.Any, CultureInfo.InvariantCulture, out var parsed))
            {
                return parsed;
            }
        }
        return 0.0;
    }

    private static bool GetBool(Dictionary<string, object> item, string key)
    {
        if (item.TryGetValue(key, out var val) && val != null)
        {
            if (val is bool b)
            {
                return b;
            }

            if (bool.TryParse(val.ToString(), out var parsed))
            {
                return parsed;
            }
        }
        return false;
    }
}
