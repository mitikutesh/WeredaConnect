using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;
using DynamoValue = Amazon.DynamoDBv2.Model.AttributeValue;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// GCR-12 (good-conduct-rewards.md section 6, notifications-api.md 1.9.0): the rating reminder. Every hour the
/// action <c>rating_reminders</c> reads the deliveries confirmed between 51 and 48 hours ago (the deliveries'
/// <c>StatusIndex</c>, oldest first), so each delivery gets three hourly tries and nothing older is backfilled.
/// For each one whose buyer can still rate the order and has not rated every ratee, it stamps
/// <see cref="RatingRules.ReminderAtField"/> on the order once (no version bump, conditioned on the status it
/// read); the order notifier tells the buyer <c>rating_reminder</c> when the marker appears. Not behind a flag.
/// Nothing is written for:
/// <list type="bullet">
/// <item>a delivery that names no order or is no longer its order's active delivery;</item>
/// <item>an order that is not <c>delivered</c>, <c>disbursing</c> or <c>settled</c> (the statuses a rating is
/// taken in), or was reminded already;</item>
/// <item>any sign of a dispute: <c>disputeOverride*</c> on the order; <c>disputedAt</c>, <c>disputedBy</c> or
/// <c>disputeResolution</c> on the delivery; an escrow <c>disputed</c> or <c>dispute_resolved</c>, a held one
/// counted by the status it was held from (<see cref="RatingRules.EscrowStatusAsync"/>, the sync's own rating
/// check). An escrow that cannot be read skips the order for this run;</item>
/// <item>a buyer whose account is being deleted, or who is no longer a buyer;</item>
/// <item>an order whose ratees are all rated: the farmer, and the trucker of a trip order (never on a
/// self-pickup). A ratee whose account is being deleted cannot be rated (ACC-02), so does not count.</item>
/// </list>
/// The row never says which ratee is unrated: the farmer and the trucker read the order too.
/// </summary>
public partial class OrderCronFunction
{
    private const string RatingRemindersAction = "rating_reminders";

    internal const string RatingRemindersToken = "RATING_REMINDERS";

    /// <summary>The reminder goes out this long after the delivery was confirmed.</summary>
    internal static readonly TimeSpan RatingReminderAfter = TimeSpan.FromHours(48);

    /// <summary>How much older than <see cref="RatingReminderAfter"/> a confirmation may be: three hourly runs try each delivery.</summary>
    internal static readonly TimeSpan RatingReminderWindow = TimeSpan.FromHours(3);

    /// <summary>
    /// The ratings looked at start this long before the confirmation. A rating is taken only once the order is
    /// delivered (after its delivery was confirmed) and its <c>createdAt</c> is the server's, so none is older.
    /// </summary>
    internal static readonly TimeSpan RatingLookbackMargin = TimeSpan.FromHours(1);

    /// <summary>The run's share of the 5 minute Lambda, with the 30 second reserve for the summary.</summary>
    internal static readonly TimeSpan RatingReminderRunTime = TimeSpan.FromMinutes(4);

    internal const int RatingReminderPageSize = 50;

    /// <summary>Pages read per run at most (1,000 deliveries); the next run reads on while they are in its window.</summary>
    internal const int RatingReminderMaxPages = 20;

    /// <summary>The order statuses a buyer may rate in (the sync's rating check, rating-api.md).</summary>
    private static readonly HashSet<string> RateableStatuses = new(StringComparer.Ordinal) { "delivered", "disbursing", "settled" };

    /// <summary>The delivery attributes any dispute leaves: the cron's, a party's, an admin's verdict.</summary>
    private static readonly string[] DeliveryDisputeFields = { "disputedAt", "disputedBy", "disputeResolution" };

    /// <summary>GCR-12: the ratings the reminder checks (a Query of the ratee index only); wired when <c>RATINGS_TABLE</c> is set.</summary>
    internal IRatingRepository? RatingRepo { get; init; }

    /// <summary>The state of one <c>rating_reminders</c> run: its clock, its window and the counters of the response body.</summary>
    private sealed class RatingReminderRun
    {
        public RatingReminderRun(ILambdaContext context, DateTime now)
        {
            Context = context;
            NowIso = OrderCommitment.Iso(now);
            FromIso = OrderCommitment.Iso(now - RatingReminderAfter - RatingReminderWindow);
            ToIso = OrderCommitment.Iso(now - RatingReminderAfter);
        }

        public ILambdaContext Context { get; }
        public string NowIso { get; }
        public string FromIso { get; }
        public string ToIso { get; }

        public int Pages;
        public int Read;
        public int Sent;

        /// <summary>Every live ratee is rated.</summary>
        public int Rated;

        /// <summary>The marker was there already.</summary>
        public int Reminded;

        /// <summary>The delivery names no order, or is not its order's active delivery.</summary>
        public int Stale;

        public int NotRateable;
        public int Disputed;
        public int BuyerGone;
        public int EscrowUnreadable;
        public int Conflicts;
        public int RowErrors;

        /// <summary>Why the run stopped before the window ran out (<c>time</c>, <c>lambda</c>, <c>pages</c>), or null.</summary>
        public string? StopReason;

        public Dictionary<string, string> Summary(string outcome) => new()
        {
            { "action", RatingRemindersAction },
            { "outcome", outcome },
            { "windowFrom", FromIso },
            { "windowTo", ToIso },
            { "pages", Pages.ToString() },
            { "read", Read.ToString() },
            { "sent", Sent.ToString() },
            { "rated", Rated.ToString() },
            { "reminded", Reminded.ToString() },
            { "stale", Stale.ToString() },
            { "notRateable", NotRateable.ToString() },
            { "disputed", Disputed.ToString() },
            { "buyerGone", BuyerGone.ToString() },
            { "escrowUnreadable", EscrowUnreadable.ToString() },
            { "conflicts", Conflicts.ToString() },
            { "rowErrors", RowErrors.ToString() },
            { "stopReason", StopReason ?? "" },
            { "completedAt", NowIso }
        };
    }

    /// <summary>GCR-12: stamp the rating reminder on the orders delivered 48 to 51 hours ago that wait for a rating.</summary>
    private async Task<APIGatewayProxyResponse> HandleRatingRemindersAsync(ILambdaContext context)
    {
        var run = new RatingReminderRun(context, DateTime.UtcNow);

        if (_deliveryRepo == null || RatingRepo == null || UserRepo == null || EscrowRepo == null)
        {
            var missing = string.Join(",", new[]
            {
                _deliveryRepo == null ? "deliveries" : null,
                RatingRepo == null ? "ratings" : null,
                UserRepo == null ? "users" : null,
                EscrowRepo == null ? "escrows" : null
            }.Where(m => m != null));
            context.Logger.LogError(
                $"ORDER_CRON_RATING_REMINDERS_UNCONFIGURED missing={missing}: no rating reminder was stamped this run.");
            return JsonResponse(run.Summary("unconfigured"));
        }

        var slice = CronRunBudget.StartNew().Slice(RatingReminderRunTime);
        Dictionary<string, DynamoValue>? startKey = null;
        do
        {
            if (run.Pages >= RatingReminderMaxPages)
            {
                run.StopReason = "pages";
                break;
            }

            if (!slice.MayStartRow(context))
            {
                run.StopReason = slice.StopReason;
                break;
            }

            var (deliveries, next) = await _deliveryRepo.QueryConfirmedBetweenAsync(
                "delivered", run.FromIso, run.ToIso, RatingReminderPageSize, startKey);
            run.Pages++;

            foreach (var delivery in deliveries)
            {
                if (!slice.MayStartRow(context))
                {
                    run.StopReason = slice.StopReason;
                    break;
                }

                run.Read++;
                try
                {
                    await RemindToRateAsync(delivery, run, RatingRepo, UserRepo, EscrowRepo);
                }
                catch (Exception ex)
                {
                    run.RowErrors++;
                    context.Logger.LogWarning(
                        $"Rating reminders: delivery {MoneyAlarmLog.LogId(GetString(delivery, "deliveryId"))} failed [{ex.GetType().Name}]; the next run tries it again while it is in the window.");
                }
            }

            startKey = next;
        }
        while (run.StopReason == null && startKey != null);

        context.Logger.LogInformation(
            $"{RatingRemindersToken} window={run.FromIso}..{run.ToIso} read={run.Read} sent={run.Sent} rated={run.Rated} "
            + $"reminded={run.Reminded} stale={run.Stale} notRateable={run.NotRateable} disputed={run.Disputed} "
            + $"buyerGone={run.BuyerGone} escrowUnreadable={run.EscrowUnreadable} conflicts={run.Conflicts} "
            + $"rowErrors={run.RowErrors} stopReason={run.StopReason ?? "none"}");

        return JsonResponse(run.Summary(run.StopReason == null ? "ok" : "partial"));
    }

    /// <summary>One delivery of the window: the order read again (strongly consistent), the checks, then the stamp.</summary>
    private async Task RemindToRateAsync(
        Dictionary<string, object> delivery, RatingReminderRun run,
        IRatingRepository ratings, IUserRepository users, IEscrowRepository escrows)
    {
        var deliveryId = GetString(delivery, "deliveryId");
        var orderId = GetString(delivery, "orderId");
        if (deliveryId.Length == 0 || orderId.Length == 0
            || !OrderCommitment.TryParseUtc(GetString(delivery, "confirmedAt"), out var confirmedAt))
        {
            run.Stale++;
            return;
        }

        if (DeliveryDisputeFields.Any(field => GetString(delivery, field).Length > 0))
        {
            run.Disputed++;
            return;
        }

        var order = await _orderRepo.GetByIdAsync(orderId, true);
        if (order == null || GetString(order, "activeDeliveryId") != deliveryId)
        {
            run.Stale++;
            return;
        }

        var status = GetString(order, "status");
        if (!RateableStatuses.Contains(status))
        {
            run.NotRateable++;
            return;
        }

        if (GetString(order, RatingRules.ReminderAtField).Length > 0)
        {
            run.Reminded++;
            return;
        }

        if (order.Keys.Any(key => key.StartsWith("disputeOverride", StringComparison.Ordinal)))
        {
            run.Disputed++;
            return;
        }

        string? escrowStatus;
        try
        {
            escrowStatus = await RatingRules.EscrowStatusAsync(escrows, order, orderId);
        }
        catch (Exception ex)
        {
            run.EscrowUnreadable++;
            run.Context.Logger.LogWarning(
                $"Rating reminders: order {MoneyAlarmLog.LogId(orderId)} skipped, its escrow could not be read [{ex.GetType().Name}]; the next run tries it again while it is in the window.");
            return;
        }

        if (RatingRules.IsDisputed(escrowStatus))
        {
            run.Disputed++;
            return;
        }

        var buyerId = GetString(order, "buyerId");
        var buyer = buyerId.Length > 0 ? await users.GetUserByIdAsync(buyerId) : null;
        if (buyer == null || !string.IsNullOrEmpty(buyer.DeletionState)
            || !string.Equals(buyer.Role, "buyer", StringComparison.OrdinalIgnoreCase))
        {
            run.BuyerGone++;
            return;
        }

        if (!await HasUnratedRateeAsync(order, orderId, confirmedAt, ratings, users))
        {
            run.Rated++;
            return;
        }

        if (await _orderRepo.TryStampAsync(orderId,
                new Dictionary<string, object> { { RatingRules.ReminderAtField, run.NowIso } },
                new Dictionary<string, string> { { "status", status } }))
        {
            run.Sent++;
            return;
        }

        run.Conflicts++;
        run.Context.Logger.LogInformation(
            $"Rating reminders: order {MoneyAlarmLog.LogId(orderId)} moved on before its reminder was stamped; the next run reads it again.");
    }

    /// <summary>
    /// Whether a ratee of the order has no rating for it yet and can still be rated: the farmer, then the trucker
    /// of a trip order. The rating id is <c>{orderId}:{rateeId}</c>, looked for among the ratee's ratings since the
    /// confirmation (less <see cref="RatingLookbackMargin"/>).
    /// </summary>
    private static async Task<bool> HasUnratedRateeAsync(
        Dictionary<string, object> order, string orderId, DateTime confirmedAt, IRatingRepository ratings, IUserRepository users)
    {
        var since = OrderCommitment.Iso(confirmedAt - RatingLookbackMargin);
        foreach (var rateeId in RateesOf(order))
        {
            if (await ratings.HasRatingSinceAsync(rateeId, $"{orderId}:{rateeId}", since))
            {
                continue;
            }

            var ratee = await users.GetUserByIdAsync(rateeId);
            if (string.IsNullOrEmpty(ratee?.DeletionState))
            {
                return true;
            }
        }

        return false;
    }

    /// <summary>The order's farmer, and its trucker unless it is a self-pickup (the buyer takes the trucker's column then).</summary>
    private static IEnumerable<string> RateesOf(Dictionary<string, object> order)
    {
        var farmerId = GetString(order, "farmerId");
        if (farmerId.Length > 0)
        {
            yield return farmerId;
        }

        var truckerId = GetString(order, "truckerId");
        if (truckerId.Length > 0 && !PickupJudgement.IsSelfPickup(order))
        {
            yield return truckerId;
        }
    }
}
