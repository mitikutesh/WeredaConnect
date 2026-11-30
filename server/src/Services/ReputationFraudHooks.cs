using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;

namespace WeredaConnect.Server.Services;

/// <summary>
/// ESC-33 (reputation-architecture.md section 13, fraud-detection-architecture.md section 15.3): the fraud
/// signals a recorded reputation event leads to. They run in <see cref="ReputationService.RecordAsync"/>
/// right after the event's transaction committed, so:
/// - only while <c>reputationPenalties</c> is on (nothing records events otherwise);
/// - once per event: a replayed record meets the existing slot and never comes here, and the signal
///   writer keeps one row per user, type and hour on top;
/// - never against the event: every hook is best effort, a failure is logged and the event stands.
///
/// The hooks:
/// - <c>NO_SHOW</c> and <c>DELIVERY_OVERDUE</c> with points: the same-named signal on the penalised
///   party, the order as the entity. Their producers are ESC-34 and ESC-36. FUP-204: an event another
///   party's report decided (<see cref="ReputationEvent.ReportedBy"/>, a farmer no-show) goes through the
///   attribution guard of <see cref="IFraudDetectionService.RecordAttributedSignalAsync"/>;
/// - a decline or an expiry (<c>DECLINED_REQUEST</c>, <c>RESPONSE_EXPIRED</c>, with or without points):
///   the buyer decline pattern on the order's buyer, which feeds the FRD-09 pattern set. It needs the
///   declines of at least two different farmers or truckers;
/// - FUP-200 (R18): an event that starts a <c>points</c> restriction while an earlier one lies within
///   <c>repeatWindowDays</c>: <c>REPUTATION_REPEAT_RESTRICTION</c> (weight 0, review only) on the party, the
///   new restriction as the entity, so the account reaches the Fraud Review queue.
/// </summary>
internal static class ReputationFraudHooks
{
    /// <summary>Log line of a hook that failed (the exception type only; the event is not affected).</summary>
    public const string FailedToken = "REPUTATION_FRAUD_HOOK_FAILED";

    /// <summary>FUP-200: the <c>entityType</c> of a repeat restriction row (its entity is the new <c>RESTRICTION#</c> row).</summary>
    public const string RestrictionEntityType = "reputation_restriction";

    public static async Task AfterRecordedAsync(
        IFraudDetectionService? fraud, TransactionPatternService? buyerPatterns, ReputationPolicySettings settings,
        ReputationEvent recorded, RepeatRestriction? repeat, DateTime nowUtc, ILambdaLogger logger)
    {
        if (fraud == null)
        {
            return;
        }

        if (repeat != null)
        {
            try
            {
                // Keyed by the new restriction: a hook that ran before for it (a retry, a replay tool) writes no
                // second row, whatever the hour. The row weighs 0, so the risk score does not move.
                if (!await fraud.HasSignalAsync(
                        recorded.UserId, FraudDetectionService.ReputationRepeatRestrictionSignal, repeat.Restriction.EventId))
                {
                    await fraud.RecordFraudSignalAsync(
                        recorded.UserId, FraudDetectionService.ReputationRepeatRestrictionSignal, repeat.Restriction.EventId,
                        RestrictionEntityType, RepeatDescription(recorded, repeat, settings));
                }
            }
            catch (Exception ex)
            {
                logger.LogWarning($"{FailedToken} hook=repeat_restriction code={recorded.Code} [{ex.GetType().Name}]");
            }
        }

        if (string.IsNullOrEmpty(recorded.OrderId))
        {
            return;
        }

        if (ReliabilitySignalOf(recorded) is { } signalType)
        {
            try
            {
                // FUP-204: an event decided by another party's own report (a farmer no-show resting on the
                // trucker's or the self-pickup buyer's check-in) is a signal written at that party's request:
                // it goes through the attribution guard (fraud spec 14.3), one per order, one per reporter and
                // party, two per party in 30 days. The guard logs what it held back.
                if (ReportedByAnother(recorded) is { } reporter)
                {
                    await fraud.RecordAttributedSignalAsync(
                        recorded.UserId, reporter, signalType, recorded.OrderId, "order", ReliabilityDescription(recorded));
                }
                else
                {
                    await fraud.RecordFraudSignalAsync(
                        recorded.UserId, signalType, recorded.OrderId, "order", ReliabilityDescription(recorded));
                }
            }
            catch (Exception ex)
            {
                logger.LogWarning($"{FailedToken} hook=reliability code={recorded.Code} [{ex.GetType().Name}]");
            }
        }

        if (buyerPatterns != null && ReputationCodes.Requests.Contains(recorded.Code) && !string.IsNullOrEmpty(recorded.BuyerId))
        {
            try
            {
                var hits = await buyerPatterns.CheckBuyerDeclinePatternAsync(
                    recorded.BuyerId, recorded.OrderId, recorded.UserId, nowUtc,
                    settings.BuyerDeclineSignalCount, settings.BuyerDeclineSignalDays);
                foreach (var hit in hits)
                {
                    await fraud.RecordFraudSignalAsync(recorded.BuyerId, hit.SignalType, recorded.OrderId, "order", hit.Description);
                }
            }
            catch (Exception ex)
            {
                logger.LogWarning($"{FailedToken} hook=buyer_decline code={recorded.Code} [{ex.GetType().Name}]");
            }
        }
    }

    /// <summary>The signal of a no-show or an overdue delivery that cost the party points; null for anything else.</summary>
    internal static string? ReliabilitySignalOf(ReputationEvent recorded)
    {
        if (recorded.Points <= 0)
        {
            return null; // not penalised (a policy of 0 points): reputation recorded it, the risk score ignores it
        }

        return recorded.Code switch
        {
            ReputationCodes.NoShow => FraudDetectionService.NoShowSignal,
            ReputationCodes.DeliveryOverdue => FraudDetectionService.DeliveryOverdueSignal,
            _ => null
        };
    }

    /// <summary>FUP-204: the other party whose report decided the event, or null when it rests on the party alone.</summary>
    internal static string? ReportedByAnother(ReputationEvent recorded)
        => string.IsNullOrEmpty(recorded.ReportedBy) || recorded.ReportedBy == recorded.UserId ? null : recorded.ReportedBy;

    /// <summary>What Fraud Review shows: the role and the points, no person and no phone.</summary>
    private static string ReliabilityDescription(ReputationEvent recorded)
    {
        var party = string.IsNullOrEmpty(recorded.Party) ? "party" : recorded.Party;
        return recorded.Code == ReputationCodes.NoShow
            ? $"The {party} was judged a no-show at the pickup of this order ({recorded.Points} reputation points)."
            : $"The {party} did not deliver this order by its deadline ({recorded.Points} reputation points).";
    }

    /// <summary>FUP-200: what Fraud Review shows for a repeat restriction: the role, the two starts, no person and no phone.</summary>
    private static string RepeatDescription(ReputationEvent recorded, RepeatRestriction repeat, ReputationPolicySettings settings)
    {
        var party = string.IsNullOrEmpty(recorded.Party) ? "party" : recorded.Party;
        var earlier = repeat.Earlier;
        var earlierDay = earlier.Since is { } since ? ReputationPolicy.Day(since) : "an unknown day";
        var newDay = repeat.Restriction.Since is { } start ? ReputationPolicy.Day(start) : "today";
        // A new points restriction starts only when none is active, so an earlier row still marked active is one
        // past its end that the daily job has not rewritten yet.
        var earlierStatus = earlier.Status == ReputationStatuses.Active ? ReputationStatuses.Ended : earlier.Status;
        return $"The {party} was restricted for reputation points again on {newDay}. An earlier points restriction began on "
               + $"{earlierDay} ({earlierStatus}), within the {settings.RepeatWindowDays} day repeat window.";
    }
}

/// <summary>
/// FUP-200 (R18): a <c>points</c> restriction a recorded event starts (<see cref="Restriction"/>) and the latest
/// earlier one within <c>repeatWindowDays</c> (<see cref="Earlier"/>).
/// </summary>
internal sealed record RepeatRestriction(ReputationEvent Restriction, ReputationEvent Earlier);
