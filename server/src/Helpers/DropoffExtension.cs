using System.Globalization;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Helpers;

/// <summary>
/// FUP-339 (spec E7 "Truck breaks down: the trucker reports it; an admin may extend T8 once (audited)";
/// delivery-verification-api.md 2.31.0 P.4 "An admin's extension of T8", order-lifecycle.md 2.33.0): the rules of an
/// admin's one extension of the drop-off deadline, as pure functions of the order row and the server clock.
/// <c>AdminFunction</c> does the read and the one transaction; what it decides is here.
/// <para>
/// Only an order the drop-off judgement still waits for is extended: on the road (<c>pickup_confirmed</c>,
/// <c>in_transit</c>), <c>dropoffJudgement: pending</c> with its <c>dropoffDeadlineAt</c>, no counted drop-off check-in
/// (once the trucker checked in, T9 decides and T8 no longer applies), T8 not passed yet (after it, the order cron
/// opens the overdue dispute and an admin decides that through the verdict) and never extended before. The extension
/// moves <c>dropoffDeadlineAt</c> on by 1 to <see cref="MaxHours"/> hours from where it stood, and the same write
/// restamps the order's next deadline (the repository derives the <c>DeadlineIndex</c> entry from the row). No money,
/// no delivery and no reputation moves.
/// </para>
/// <para>
/// The trucker reports the breakdown to support today (a call, or a message the admin reads in the dispute evidence
/// later); the admin writes what was reported into the reason, which the audit trail keeps. An in-app report from the
/// trucker is a follow-up (FUP-731).
/// </para>
/// </summary>
public static class DropoffExtension
{
    /// <summary>The <c>{action}</c> of <c>POST /admin/orders/{orderId}/{action}</c>.</summary>
    public const string Action = "extend-dropoff";

    /// <summary>
    /// Server-only order map: the one extension (<see cref="StampAt"/>, <see cref="StampHours"/>,
    /// <see cref="StampFromDeadlineAt"/>, <see cref="StampToDeadlineAt"/>, <see cref="StampFromVersion"/>). No admin id and
    /// no reason: those are in the audit trail only. Its presence is what makes the extension once only.
    /// </summary>
    public const string Field = "dropoffExtension";

    public const string StampAt = "at";
    public const string StampHours = "hours";
    public const string StampFromDeadlineAt = "fromDeadlineAt";
    public const string StampToDeadlineAt = "toDeadlineAt";
    public const string StampFromVersion = "fromVersion";

    /// <summary>The transaction-audit action of an extension (the admin Audit Log and the transaction timeline).</summary>
    public const string AuditAction = "dropoff_deadline_extended";

    /// <summary>The log token of an applied extension.</summary>
    public const string LogToken = "DROPOFF_DEADLINE_EXTENDED";

    public const int ReasonMinLength = 10;
    public const int ReasonMaxLength = 500;
    public const int MinHours = 1;

    /// <summary>
    /// The most hours one extension adds to T8. The spec names no bound (E7 says only "once"); 48 hours is two thirds of
    /// the 72 hour T8 window, room for a repair or a second truck without leaving the buyer's money frozen in doubt for
    /// long. An owner question (delivery-verification-api.md 2.31.0); change it here, the admin form reads it from the
    /// evidence (<c>extensionMaxHours</c>).
    /// </summary>
    public const int MaxHours = 48;

    /// <summary>400: a field of the request is missing or out of range (<c>field</c> names it).</summary>
    public const string InvalidCode = "DROPOFF_EXTEND_INVALID";

    /// <summary>409: the order's drop-off deadline cannot be extended now (the message says why).</summary>
    public const string NotAllowedCode = "DROPOFF_EXTEND_NOT_ALLOWED";

    /// <summary>409: the order changed since it was read; nothing was written.</summary>
    public const string ChangedCode = "DROPOFF_EXTEND_CHANGED";

    /// <summary>
    /// Why T8 of the order cannot be extended at <paramref name="nowUtc"/> (the 409's message), or null when it can.
    /// <paramref name="judgementOn"/> is <c>dropoffClassification</c> with <c>COMMITMENTS_ENABLED</c> in this Lambda:
    /// with it off a pending stamp is only cleared when it falls due, so there is no T8 to extend.
    /// </summary>
    public static string? RefusalOf(IReadOnlyDictionary<string, object> order, DateTime nowUtc, bool judgementOn)
    {
        var status = Str(order, "status");
        if (!DropoffJudgement.OnTheRoadOrderStatuses.Contains(status))
        {
            return $"The order is {status}: only an order whose goods are on the road (picked up, not delivered) has a drop-off deadline to extend.";
        }

        if (!DropoffJudgement.IsStamped(order))
        {
            return "This order is not judged at the drop-off (picked up before the drop-off judgement was on, or a self-pickup): it has no deadline to extend.";
        }

        if (ViewOf(order) is { } done)
        {
            return $"The drop-off deadline was already extended once (to {done.ToDeadlineAt}): it can be extended only once.";
        }

        if (!DropoffJudgement.IsPending(order))
        {
            return $"The drop-off was already judged ({Str(order, DropoffJudgement.Field)}): decide it through the dispute instead.";
        }

        if (!judgementOn)
        {
            return "The drop-off judgement is off in this environment, so the deadline is not judged and there is nothing to extend.";
        }

        if (DropoffJudgement.DeadlineOf(order) is not { } deadline)
        {
            return "The order carries no drop-off deadline to extend.";
        }

        if (DropoffJudgement.CountedCheckIn(order) != null)
        {
            return "The trucker already checked in at the drop-off, so the deadline no longer applies: the delivery is judged "
                   + $"{OrderTimings.HoursText(OrderTimings.Current.SilentBuyerWindow)} hours after the check-in.";
        }

        return nowUtc >= deadline
            ? $"The drop-off deadline passed at {OrderCommitment.Iso(deadline)}: the delivery is judged overdue; decide it through the dispute."
            : null;
    }

    /// <summary>The new T8: <paramref name="hours"/> after the one stored.</summary>
    public static DateTime ExtendedDeadline(DateTime deadline, int hours) => deadline.AddHours(hours);

    /// <summary>The <see cref="Field"/> stamp an extension writes.</summary>
    public static Dictionary<string, object> Stamp(string at, int hours, string fromDeadlineAt, string toDeadlineAt, int fromVersion) => new()
    {
        { StampAt, at },
        { StampHours, hours },
        { StampFromDeadlineAt, fromDeadlineAt },
        { StampToDeadlineAt, toDeadlineAt },
        { StampFromVersion, fromVersion }
    };

    /// <summary>
    /// Whether the order already carries this extension: made from the version the admin read, with the same hours (a
    /// replay). Another admin's extension from the same page, with other hours, is not one: it was not applied.
    /// </summary>
    public static bool IsReplay(IReadOnlyDictionary<string, object> order, int expectedVersion, int hours)
        => StampOf(order) is { } stamp
           && int.TryParse(Str(stamp, StampFromVersion), NumberStyles.Integer, CultureInfo.InvariantCulture, out var from)
           && from == expectedVersion
           && int.TryParse(Str(stamp, StampHours), NumberStyles.Integer, CultureInfo.InvariantCulture, out var stamped)
           && stamped == hours;

    /// <summary>The order's extension as the admin reads it, or null before one.</summary>
    public static AdminDropoffExtensionDto? ViewOf(IReadOnlyDictionary<string, object> order)
        => StampOf(order) is { } stamp
            ? new AdminDropoffExtensionDto
            {
                At = NullIfEmpty(Str(stamp, StampAt)),
                Hours = int.TryParse(Str(stamp, StampHours), NumberStyles.Integer, CultureInfo.InvariantCulture, out var hours) ? hours : 0,
                FromDeadlineAt = NullIfEmpty(Str(stamp, StampFromDeadlineAt)),
                ToDeadlineAt = NullIfEmpty(Str(stamp, StampToDeadlineAt))
            }
            : null;

    private static IReadOnlyDictionary<string, object>? StampOf(IReadOnlyDictionary<string, object> order)
        => order.TryGetValue(Field, out var raw) && raw is IReadOnlyDictionary<string, object> stamp ? stamp : null;

    private static string Str(IReadOnlyDictionary<string, object> item, string key) => PickupJudgement.Str(item, key);

    private static string? NullIfEmpty(string value) => value.Length == 0 ? null : value;
}
