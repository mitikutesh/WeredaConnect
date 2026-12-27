namespace WeredaConnect.Server.Helpers;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 2): the rules of a request, an <c>order</c> row
/// without money. Used only when <see cref="LiteFlags.PaymentsEnabled"/> is off; the full app never
/// reads any of it. Pure values and functions, so each rule is tested on its own.
/// </summary>
public static class LiteRequests
{
    public const string Created = "created";
    public const string Accepted = "accepted";
    public const string Rejected = "rejected";
    public const string Cancelled = "cancelled";
    public const string Settled = "settled";

    /// <summary>The status map clients are held to in Lite: nothing else can be asked for.</summary>
    public static readonly IReadOnlyDictionary<string, IReadOnlySet<string>> Transitions =
        new Dictionary<string, IReadOnlySet<string>>(StringComparer.Ordinal)
        {
            { Created, new HashSet<string>(StringComparer.Ordinal) { Accepted, Rejected, Cancelled } },
            { Accepted, new HashSet<string>(StringComparer.Ordinal) { Settled, Cancelled } }
        };

    /// <summary>The statuses a client may ask for in Lite; every other one is <see cref="StatusNotAvailableCode"/>.</summary>
    public static readonly IReadOnlySet<string> ClientStatuses =
        new HashSet<string>(StringComparer.Ordinal) { Accepted, Rejected, Cancelled, Settled };

    /// <summary>Permanent refusal: a status (or a trucker command) that does not exist in Lite.</summary>
    public const string StatusNotAvailableCode = "ORDER_STATUS_NOT_AVAILABLE";

    /// <summary>Permanent refusal: a request names a trip.</summary>
    public const string TripNotAllowedCode = "ORDER_TRIP_NOT_ALLOWED";

    /// <summary>Permanent refusal: any <c>delivery</c> create, update or delete.</summary>
    public const string DeliveryNotAvailableCode = "DELIVERY_NOT_AVAILABLE";

    /// <summary><c>cancelReason</c> of a buyer's cancel of a pending request that names no reason.</summary>
    public const string BuyerWithdrewReason = "buyer_withdrew";

    /// <summary><c>cancelReason</c> of a <c>created</c> request the farmer did not answer in <see cref="PendingExpiry"/>.</summary>
    public const string ExpiredReason = "request_expired";

    /// <summary><c>cancelReason</c> of an <c>accepted</c> request nobody completed or cancelled in <see cref="AcceptedExpiry"/>.</summary>
    public const string ClosedUnconfirmedReason = "request_closed_unconfirmed";

    /// <summary>The two cancel codes only the order cron writes in Lite (reserved: a client text spelling one is kept as a note).</summary>
    public static readonly IReadOnlySet<string> ReservedCancelReasons =
        new HashSet<string>(StringComparer.OrdinalIgnoreCase) { ExpiredReason, ClosedUnconfirmedReason };

    /// <summary>A pending request expires this long after it was created.</summary>
    public static readonly TimeSpan PendingExpiry = TimeSpan.FromDays(7);

    /// <summary>An accepted request closes this long after the farmer accepted it.</summary>
    public static readonly TimeSpan AcceptedExpiry = TimeSpan.FromDays(14);

    /// <summary>The row field stamped when a request is completed.</summary>
    public const string SettledAtField = "settledAt";

    /// <summary>The row field that says who marked the request complete (<c>buyer</c> or <c>farmer</c>), so the other one is told.</summary>
    public const string SettledByField = "settledBy";

    /// <summary>
    /// Whether the buyer and the farmer of this request may message each other on its thread: from
    /// <c>created</c> on, until it is <c>rejected</c> or <c>cancelled</c>; a <c>settled</c> request
    /// stays open. Phones follow <see cref="IsPhoneOpen"/>, not this.
    /// </summary>
    public static bool IsContactOpen(IReadOnlyDictionary<string, object> order)
        => (order.TryGetValue("status", out var status) ? status?.ToString() : null) is Created or Accepted or Settled;

    /// <summary>
    /// <see cref="IsContactOpen"/> for <paramref name="userId"/>: only the buyer and the farmer are
    /// parties of a request. A trucker id on an old row never opens anything.
    /// </summary>
    public static bool IsContactOpenFor(IReadOnlyDictionary<string, object> order, string? userId)
        => !string.IsNullOrEmpty(userId)
           && (userId == Id(order, "buyerId") || userId == Id(order, "farmerId"))
           && IsContactOpen(order);

    /// <summary>
    /// Whether the buyer and the farmer of this request read each other's phone on the order: only
    /// while it is <c>accepted</c> or <c>settled</c> (the farmer's accept is the consent). Before
    /// that the buyer uses the counted and audited reveal call on the listing. The caller must also
    /// check that neither party has blocked the other.
    /// </summary>
    public static bool IsPhoneOpen(IReadOnlyDictionary<string, object> order)
        => (order.TryGetValue("status", out var status) ? status?.ToString() : null) is Accepted or Settled;

    /// <summary><see cref="IsPhoneOpen"/> for <paramref name="userId"/>, who must be the buyer or the farmer.</summary>
    public static bool IsPhoneOpenFor(IReadOnlyDictionary<string, object> order, string? userId)
        => !string.IsNullOrEmpty(userId)
           && (userId == Id(order, "buyerId") || userId == Id(order, "farmerId"))
           && IsPhoneOpen(order);

    /// <summary>
    /// Whether an order row comes from the full app and may hold money: it is in a status no request
    /// has, or it carries a payment mark (<c>paymentVerifiedAt</c>, <c>paymentSubmittedAt</c>, a
    /// payment reference, an escrow field). A Lite deployment can share its tables with one that took
    /// payments, and such a row keeps the full app's rules wherever Lite would otherwise relax them
    /// (listing deletion, the expiry cron, account deletion). No Lite write sets any of these fields.
    /// The one exception is a row that never took money (<see cref="IsLegacyUnpaidOrder"/>), which can be cancelled.
    /// </summary>
    public static bool IsLegacyMoneyOrder(IReadOnlyDictionary<string, object> order)
    {
        var status = Id(order, "status") ?? "";
        if (status.Length > 0 && status is not (Created or Accepted or Rejected or Cancelled or Settled))
        {
            return true;
        }

        return order.Any(kv =>
            (kv.Key is "paymentVerifiedAt" or "paymentSubmittedAt" or "cbeTransactionId"
             || kv.Key.StartsWith("telebirr", StringComparison.Ordinal)
             || kv.Key.StartsWith("escrow", StringComparison.Ordinal))
            && !string.IsNullOrWhiteSpace(kv.Value?.ToString()));
    }

    /// <summary>
    /// Whether a row of the full app (<see cref="IsLegacyMoneyOrder"/>) never took money: it stopped
    /// at <c>pending_payment</c> or <c>payment_failed</c> and carries neither <c>paymentVerifiedAt</c>
    /// nor an escrow field. Its buyer may cancel it in Lite and a Lite account deletion cancels it,
    /// so it is not stranded open for ever; nothing else moves it. Any funded or later status, and
    /// any verified payment, is not unpaid.
    /// </summary>
    public static bool IsLegacyUnpaidOrder(IReadOnlyDictionary<string, object> order)
        => Id(order, "status") is "pending_payment" or "payment_failed"
           && !order.Any(kv =>
               (kv.Key == "paymentVerifiedAt" || kv.Key.StartsWith("escrow", StringComparison.Ordinal))
               && !string.IsNullOrWhiteSpace(kv.Value?.ToString()));

    /// <summary>Permanent refusal: the farmer has blocked the buyer who sends the request.</summary>
    public const string BlockedCode = "ORDER_BLOCKED";

    /// <summary>Permanent refusal: the buyer already sent <see cref="DailyRequestLimit"/> requests today (UTC).</summary>
    public const string RateLimitedCode = "ORDER_RATE_LIMITED";

    /// <summary>Requests one buyer may send per UTC day.</summary>
    public const int DailyRequestLimit = 20;

    /// <summary>Who may ask for <paramref name="newStatus"/> from <paramref name="currentStatus"/>: null when allowed, else the refusal.</summary>
    public static string? TransitionAuthError(
        string currentStatus, string newStatus, string? callerId, string? buyerId, string? farmerId)
    {
        var isBuyer = !string.IsNullOrEmpty(callerId) && callerId == buyerId;
        var isFarmer = !string.IsNullOrEmpty(callerId) && callerId == farmerId;
        return newStatus switch
        {
            Accepted or Rejected when !isFarmer
                => $"ORDER_UNAUTHORIZED: Only the farmer can transition to '{newStatus}'.",
            Cancelled when currentStatus == Created && !isBuyer
                => "ORDER_UNAUTHORIZED: Only the buyer can cancel a request the farmer has not answered.",
            Cancelled or Settled when !isBuyer && !isFarmer
                => $"ORDER_UNAUTHORIZED: Only the buyer or the farmer can transition to '{newStatus}'.",
            _ => null
        };
    }

    private static string? Id(IReadOnlyDictionary<string, object> order, string key)
        => order.TryGetValue(key, out var value) ? value?.ToString() : null;
}
