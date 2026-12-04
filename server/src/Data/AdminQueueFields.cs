namespace WeredaConnect.Server.Data;

/// <summary>
/// Attribute names and reasons of the admin stuck-order queue (ESC-06). The queue lives on the
/// order row: an order whose money an admin must decide on is marked <c>adminQueue = open</c>
/// (the partition key of the sparse <c>AdminQueueIndex</c> on the orders table) and sorted by
/// <c>adminQueuedAt</c>, oldest first, the shape of the manual payout queue. The marker is written
/// and removed without bumping the order version, so a buyer's queued change never conflicts
/// with it. ESC-16 adds more reasons to the same index.
/// </summary>
internal static class AdminQueueFields
{
    public const string IndexName = "AdminQueueIndex";

    /// <summary>"open" while an admin must decide; REMOVEd when the escrow shows the money moved on.</summary>
    public const string Marker = "adminQueue";
    public const string MarkerOpen = "open";

    /// <summary>ISO time the order entered the queue; sort key of the index (oldest first).</summary>
    public const string QueuedAt = "adminQueuedAt";

    public const string Reason = "adminQueueReason";

    /// <summary>The escrow whose money the entry is about.</summary>
    public const string EscrowId = "adminQueueEscrowId";

    /// <summary>
    /// The order escrow was held 21 days after funding and its order is still not done; the
    /// escrow sweep no longer extends it (escrow-protocol.md 1.13.0).
    /// </summary>
    public const string ReasonHoldCap = "hold_cap";

    /// <summary>A capped order escrow names an order that does not exist; logged only (no row to mark).</summary>
    public const string ReasonOrderMissing = "order_missing";

    /// <summary>
    /// ESC-10: an /escrow/initiate escrow with no order reached the cap while its trade was still live;
    /// logged only (no order row to mark), with the escrow id on the line.
    /// </summary>
    public const string ReasonNoOrder = "no_order";

    /// <summary>Escrow attribute stamped last when its order entered the queue at the hold cap.</summary>
    public const string HoldCapReachedAt = "holdCapReachedAt";

    /// <summary>
    /// FUP-466: escrow attribute (never on the order row), the since-time whose <c>ADMIN_QUEUE_OVERDUE</c> the
    /// hourly run has announced (<c>ADMIN_QUEUE_NEWLY_OVERDUE</c>): the review's due time for a queue entry (its
    /// <see cref="QueuedAt"/>, or the later pickup deadline of an accepted order), the hold cap (funding + 21 days) for
    /// a capped escrow whose order is missing or that has none. Server bookkeeping like the FUP-06 marker: no version
    /// moves, and a new since-time is announced again.
    /// </summary>
    public const string OverdueLoggedFor = "adminQueueOverdueLoggedFor";

    public static readonly string[] All = { Marker, QueuedAt, Reason, EscrowId };
}
