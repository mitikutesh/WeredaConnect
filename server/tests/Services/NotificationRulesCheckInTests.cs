using FluentAssertions;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;
using Xunit;
using P = WeredaConnect.Server.Services.NotificationParams;
using T = WeredaConnect.Server.Services.NotificationTypes;

namespace WeredaConnect.Server.Tests.Services;

/// <summary>
/// FUP-286 (ESC-34) and FUP-338 (ESC-36), spec 4.12: the check-in pushes per outcome and per role
/// (notifications-api.md 1.6.0). The pickup: the counterpart told when the other side checks in, the
/// reminder to each party who has not, and the judged outcomes with their reason. The drop-off: the
/// buyer told when the trucker checks in, with T9 (the order cron's rule and the SSM window), the
/// reminder before T9, the system's confirm and the system's disputes to the parties they name.
/// </summary>
public class NotificationRulesCheckInTests
{
    private static readonly DateTime RecordTime = new(2026, 11, 20, 9, 0, 0, DateTimeKind.Utc);
    private static readonly DateTime PickupBy = new(2026, 11, 21, 6, 0, 0, DateTimeKind.Utc);
    private static readonly DateTime T8 = new(2026, 11, 23, 6, 0, 0, DateTimeKind.Utc);
    private static readonly DateTime Received = new(2026, 11, 22, 10, 0, 0, DateTimeKind.Utc);

    private const string Buyer = "buyer-1";
    private const string Farmer = "farmer-1";
    private const string Trucker = "trucker-1";

    private static string Iso(DateTime utc) => OrderCommitment.Iso(utc);

    private static Dictionary<string, object?> With(Dictionary<string, object?> row, params (string Key, object? Value)[] changes)
    {
        var copy = new Dictionary<string, object?>(row, StringComparer.Ordinal);
        foreach (var (key, value) in changes)
        {
            copy[key] = value;
        }

        return copy;
    }

    /// <summary>A trip order: the buyer, the farmer and the trucker, 500 kg teff.</summary>
    private static Dictionary<string, object?> TripOrder(string status, params (string Key, object? Value)[] changes)
        => With(new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["orderId"] = "order-1",
            ["status"] = status,
            ["buyerId"] = Buyer,
            ["farmerId"] = Farmer,
            ["truckerId"] = Trucker,
            ["tripId"] = "trip-1",
            ["buyerName"] = "Abebe T.",
            ["farmerName"] = "Chaltu G.",
            ["truckerName"] = "Dawit K.",
            ["cropType"] = "teff",
            ["quantity"] = 500,
            ["cropCost"] = 40000,
            ["transportCost"] = 1500,
            ["orderTotal"] = 42500,
            [OrderCommitment.FulfillmentField] = OrderCommitment.Fulfillment.Trucker,
            [OrderCommitment.FarmerResponseField] = OrderCommitment.Response.Accepted,
            [OrderCommitment.TruckerResponseField] = OrderCommitment.Response.Accepted
        }, changes);

    private static Dictionary<string, object?> SelfPickupOrder(string status, params (string Key, object? Value)[] changes)
        => With(TripOrder(status, ("truckerId", null), ("tripId", null), ("truckerName", null), ("transportCost", 0),
            ("orderTotal", 41000), (OrderCommitment.FulfillmentField, OrderCommitment.Fulfillment.SelfPickup),
            (OrderCommitment.TruckerResponseField, OrderCommitment.Response.None)), changes);

    /// <summary>An accepted order waiting for its pickup judgement, with the check-ins given.</summary>
    private static Dictionary<string, object?> Judgeable(bool selfPickup = false, params string[] checkedIn)
    {
        var map = new Dictionary<string, object?>(StringComparer.Ordinal);
        foreach (var kind in checkedIn)
        {
            map[kind] = Entry(PickupBy.AddHours(-10));
        }

        var fields = new (string, object?)[]
        {
            (PickupJudgement.Field, PickupJudgement.Outcome.Pending),
            (PickupDeadline.Field, Iso(PickupBy)),
            (PickupJudgement.CheckInsField, map)
        };
        return selfPickup ? SelfPickupOrder("accepted", fields) : TripOrder("accepted", fields);
    }

    private static Dictionary<string, object?> Entry(DateTime receivedAt, bool late = false) => new(StringComparer.Ordinal)
    {
        [PickupJudgement.EntryReceivedAt] = Iso(receivedAt),
        [PickupJudgement.EntryBy] = "someone",
        [PickupJudgement.EntryDistanceChecked] = true,
        [PickupJudgement.EntryLate] = late,
        [PickupJudgement.EntryLatitude] = 8.75,
        [PickupJudgement.EntryLongitude] = 38.97
    };

    private static Dictionary<string, object?> CheckIns(Dictionary<string, object?> row, string kind, bool late = false)
    {
        var map = new Dictionary<string, object?>((Dictionary<string, object?>)row[PickupJudgement.CheckInsField]!, StringComparer.Ordinal)
        {
            [kind] = Entry(PickupBy.AddHours(-2), late)
        };
        return With(row, (PickupJudgement.CheckInsField, map));
    }

    /// <summary>An order on the road waiting for its drop-off judgement (T8 stamped).</summary>
    private static Dictionary<string, object?> OnTheRoad(params (string Key, object? Value)[] changes)
        => With(TripOrder("in_transit",
            (DropoffJudgement.Field, DropoffJudgement.Outcome.Pending),
            (DropoffJudgement.DeadlineField, Iso(T8))), changes);

    private static IReadOnlyList<NotificationEvent> OrderChange(
        Dictionary<string, object?> old, Dictionary<string, object?> row, Func<OrderTimings>? timings = null)
        => NotificationRules.Derive("orders", "MODIFY",
            NotificationRulesTests.Image(old), NotificationRulesTests.Image(row), RecordTime, timings ?? (() => OrderTimings.Defaults));

    private static NotificationEvent For(IReadOnlyList<NotificationEvent> events, string recipient)
    {
        events.Where(e => e.RecipientUserId == recipient).Should().ContainSingle($"exactly one event for {recipient}");
        return events.Single(e => e.RecipientUserId == recipient);
    }

    private static void Tells(IReadOnlyList<NotificationEvent> events, params (string Recipient, string Type)[] expected)
        => events.Select(e => (e.RecipientUserId, e.Type)).Should().BeEquivalentTo(expected);

    // ===== the pickup: the counterpart (FUP-286) =====

    [Fact]
    public void TheTruckersArrival_TellsTheFarmer_Only()
    {
        var old = Judgeable();
        var events = OrderChange(old, CheckIns(old, PickupJudgement.Kind.ArrivedPickup));

        Tells(events, (Farmer, T.TruckerArrived));
        var told = For(events, Farmer);
        told.Push.Should().BeTrue();
        told.DeadlineUtc.Should().BeNull();
        told.Params[P.TruckerName].Should().Be("Dawit K.");
        told.Params.Keys.Should().NotContain(new[] { "latitude", "longitude", "distanceKm" }, "never where the check-in was made");
    }

    [Fact]
    public void ASelfPickupBuyersArrival_TellsTheFarmer_TheBuyerHasArrived()
    {
        var old = Judgeable(selfPickup: true);

        Tells(OrderChange(old, CheckIns(old, PickupJudgement.Kind.ArrivedPickup)), (Farmer, T.BuyerArrived));
    }

    [Fact]
    public void TheFarmersCropsReady_TellsTheOneWhoCollects()
    {
        var trip = Judgeable(false, PickupJudgement.Kind.ArrivedPickup);
        Tells(OrderChange(trip, CheckIns(trip, PickupJudgement.Kind.CropsReady)), (Trucker, T.CropsReady));

        var self = Judgeable(selfPickup: true);
        Tells(OrderChange(self, CheckIns(self, PickupJudgement.Kind.CropsReady)), (Buyer, T.CropsReady));
    }

    [Fact]
    public void ALateCheckIn_OrOneAlreadyStored_TellsNobody()
    {
        var old = Judgeable();
        OrderChange(old, CheckIns(old, PickupJudgement.Kind.ArrivedPickup, late: true)).Should().BeEmpty();

        var stored = Judgeable(false, PickupJudgement.Kind.ArrivedPickup);
        OrderChange(stored, With(stored, ("updatedAt", Iso(RecordTime)))).Should().BeEmpty();
    }

    // ===== the pickup: the reminder (FUP-286) =====

    [Fact]
    public void TheReminderMarker_TellsEachPartyWhoHasNotCheckedIn_UntilTheDeadline()
    {
        var none = Judgeable();
        var events = OrderChange(none, With(none, (PickupJudgement.ReminderAtField, Iso(PickupBy.AddHours(-6)))));

        Tells(events, (Trucker, T.PickupReminder), (Farmer, T.PickupReminder));
        events.Should().OnlyContain(e => e.DeadlineUtc == PickupBy && e.Params[P.DeadlineAt] == Iso(PickupBy) && e.Push);

        var truckerIn = Judgeable(false, PickupJudgement.Kind.ArrivedPickup);
        Tells(OrderChange(truckerIn, With(truckerIn, (PickupJudgement.ReminderAtField, Iso(PickupBy.AddHours(-6))))),
            (Farmer, T.PickupReminder));

        var self = Judgeable(true, PickupJudgement.Kind.CropsReady);
        Tells(OrderChange(self, With(self, (PickupJudgement.ReminderAtField, Iso(PickupBy.AddHours(-6))))),
            (Buyer, T.PickupReminder));
    }

    [Fact]
    public void AReminderStampedOnlyAfterTheDeadline_TellsNobody()
    {
        var old = Judgeable();

        OrderChange(old, With(old, (PickupJudgement.ReminderAtField, Iso(PickupBy.AddSeconds(30))))).Should().BeEmpty();
    }

    // ===== the pickup: the judged outcomes (FUP-286) =====

    private static (string, object?)[] Judged(string outcome)
        => new (string, object?)[]
        {
            (PickupJudgement.Field, outcome),
            (PickupJudgement.JudgedAtField, Iso(PickupBy.AddMinutes(1))),
            (OrderCommitment.PickupOverdueNotifiedAtField, Iso(PickupBy.AddMinutes(1)))
        };

    [Fact]
    public void TruckerNoShow_TellsTheBuyerAndTheFarmerWhy_AndTheTruckerTheirCheckInWasMissed()
    {
        var old = Judgeable();
        var row = With(old, Judged(PickupJudgement.Outcome.TruckerNoShow).Concat(new (string, object?)[]
        {
            ("status", OrderCommitment.AwaitingTransportStatus),
            (OrderCommitment.TransportFailureField, PickupJudgement.TruckerNoShowFailure),
            (OrderCommitment.TruckerResponseField, PickupJudgement.NoShowResponse),
            (OrderCommitment.BuyerChoiceDeadlineAtField, Iso(PickupBy.AddHours(48)))
        }).ToArray());

        var events = OrderChange(old, row);

        Tells(events, (Buyer, T.TransportFailed), (Farmer, T.TransportFailedKeepCrops), (Trucker, T.PickupMissed));
        events.Should().OnlyContain(e => e.Params[P.Reason] == PickupJudgement.TruckerNoShowFailure && e.Push);
        For(events, Buyer).DeadlineUtc.Should().Be(PickupBy.AddHours(48));
    }

    [Fact]
    public void FarmerNoShow_TellsAllThreeTheOrderWasCancelled_WithTheReason()
    {
        var old = Judgeable(false, PickupJudgement.Kind.ArrivedPickup);
        var row = With(old, Judged(PickupJudgement.Outcome.FarmerNoShow).Concat(new (string, object?)[]
        {
            ("status", "cancelled"), ("cancelReason", PickupJudgement.FarmerNoShowReason),
            (OrderCommitment.CancelledByField, OrderCommitment.Party.System),
            (OrderCommitment.FarmerResponseField, PickupJudgement.NoShowResponse)
        }).ToArray());

        var events = OrderChange(old, row);

        Tells(events, (Buyer, T.OrderCancelled), (Farmer, T.OrderCancelled), (Trucker, T.OrderCancelled));
        events.Should().OnlyContain(e => e.Params[P.Reason] == PickupJudgement.FarmerNoShowReason);
    }

    [Fact]
    public void BuyerNoShow_TellsTheBuyerAndTheFarmer_WithTheReason()
    {
        var old = Judgeable(selfPickup: true);
        var row = With(old, Judged(PickupJudgement.Outcome.BuyerNoShow).Concat(new (string, object?)[]
        {
            ("status", "cancelled"), ("cancelReason", PickupJudgement.BuyerNoShowReason),
            (OrderCommitment.CancelledByField, OrderCommitment.Party.System)
        }).ToArray());

        var events = OrderChange(old, row);

        Tells(events, (Buyer, T.OrderCancelled), (Farmer, T.OrderCancelled));
        events.Should().OnlyContain(e => e.Params[P.Reason] == PickupJudgement.BuyerNoShowReason);
    }

    /// <summary>Order-lifecycle 2.36.0: the farmer reads their share of the cancel fee, not the crop money.</summary>
    [Theory]
    [InlineData(0.85, "0.85")]
    [InlineData(null, null)]
    public void BuyerNoShow_TheFarmerReadsTheirShareOfTheFee(double? share, string? amount)
    {
        var old = Judgeable(selfPickup: true);
        var row = With(old, Judged(PickupJudgement.Outcome.BuyerNoShow).Concat(new (string, object?)[]
        {
            ("status", "cancelled"), ("cancelReason", PickupJudgement.BuyerNoShowReason),
            (OrderCommitment.CancelledByField, OrderCommitment.Party.System), (BuyerCancelFee.FarmerField, share)
        }).ToArray());

        For(OrderChange(old, row), Farmer).Params.GetValueOrDefault(P.AmountEtb).Should().Be(amount);
    }

    /// <summary>Order-lifecycle 2.36.0: the buyer cancelled an accepted order; the farmer and the trucker each read their own share.</summary>
    [Fact]
    public void BuyerCancelled_TellsTheFarmerAndTheTrucker_EachTheirShare()
    {
        var old = Judgeable(false);
        var row = With(old, new (string, object?)[]
        {
            ("status", "cancelled"), ("cancelReason", BuyerCancelFee.CancelReason),
            (OrderCommitment.CancelledByField, OrderCommitment.Party.Buyer),
            (BuyerCancelFee.FarmerField, 0.85), (BuyerCancelFee.TruckerField, 0.1), (BuyerCancelFee.TotalField, 1)
        });

        var events = OrderChange(old, row);

        Tells(events, (Farmer, T.OrderCancelled), (Trucker, T.OrderCancelled));
        For(events, Farmer).Params[P.AmountEtb].Should().Be("0.85");
        For(events, Trucker).Params[P.AmountEtb].Should().Be("0.10");
        events.Should().OnlyContain(e => e.Params[P.Reason] == BuyerCancelFee.CancelReason);
    }

    [Fact]
    public void APickupJudgedScanned_TellsNobody_TheCropsLeftTheFarm()
    {
        var old = Judgeable(false, PickupJudgement.Kind.ArrivedPickup);

        OrderChange(old, With(old, Judged(PickupJudgement.Outcome.Scanned))).Should().BeEmpty();
    }

    [Theory]
    [InlineData(PickupJudgement.Outcome.BothPresentNoScan)]
    [InlineData(PickupJudgement.Outcome.UncheckedCheckIn)]
    public void APickupJudgedForAnAdmin_TellsAllThree_ThatItIsUnderReview(string outcome)
    {
        var old = Judgeable(false, PickupJudgement.Kind.ArrivedPickup, PickupJudgement.Kind.CropsReady);

        var events = OrderChange(old, With(old, Judged(outcome)));

        Tells(events, (Buyer, T.PickupOverdue), (Farmer, T.PickupMissed), (Trucker, T.PickupMissed));
        events.Should().OnlyContain(e => e.Params[P.Reason] == outcome);
    }

    [Fact]
    public void TheFlagTurnedOff_TheP1NoticeKeepsItsOwnWords()
    {
        var old = Judgeable();
        var row = With(old, (PickupJudgement.Field, null), (OrderCommitment.PickupOverdueNotifiedAtField, Iso(PickupBy)));

        var events = OrderChange(old, row);

        Tells(events, (Buyer, T.PickupOverdue), (Farmer, T.PickupMissed), (Trucker, T.PickupMissed));
        events.Should().OnlyContain(e => !e.Params.ContainsKey(P.Reason));
    }

    // ===== an admin's re-open of the judged pickup (FUP-332, FUP-361) =====

    private static readonly DateTime ReopenedAt = PickupBy.AddHours(5);
    private static readonly DateTime NewDeadline = ReopenedAt.AddHours(24);

    /// <summary>The stamp of a re-open made from order version 7, the <c>pending</c> one carrying the new deadline.</summary>
    private static Dictionary<string, object> Stamp(string exit, string fromJudgement, DateTime at, int fromVersion = 7)
        => PickupReopen.Stamp(exit, fromJudgement, fromVersion, Iso(at), exit == PickupReopen.Exit.Pending ? Iso(NewDeadline) : null);

    /// <summary>An accepted order judged for an admin (FUP-287's re-openable outcomes), its pickup deadline passed.</summary>
    private static Dictionary<string, object?> JudgedForAnAdmin(string outcome, bool selfPickup = false)
    {
        var old = Judgeable(selfPickup, PickupJudgement.Kind.ArrivedPickup, PickupJudgement.Kind.CropsReady);
        return With(old, Judged(outcome));
    }

    /// <summary>The <c>pending</c> re-open's write on <paramref name="judged"/>: judged again at the new deadline.</summary>
    private static Dictionary<string, object?> ReopenedPending(Dictionary<string, object?> judged, string fromJudgement, DateTime at)
        => With(judged,
            (PickupJudgement.Field, PickupJudgement.Outcome.Pending),
            (PickupDeadline.Field, Iso(NewDeadline)),
            (PickupJudgement.JudgedAtField, null),
            (OrderCommitment.PickupOverdueNotifiedAtField, null),
            (PickupReopen.Field, Stamp(PickupReopen.Exit.Pending, fromJudgement, at)));

    [Theory]
    [InlineData(PickupJudgement.Outcome.BothPresentNoScan)]
    [InlineData(PickupJudgement.Outcome.UncheckedCheckIn)]
    public void APendingReopen_TellsAllThree_TheCheckInPartiesWithTheNewDeadline(string outcome)
    {
        var old = JudgedForAnAdmin(outcome);

        var events = OrderChange(old, ReopenedPending(old, outcome, ReopenedAt));

        Tells(events, (Trucker, T.PickupReopened), (Farmer, T.PickupReopened), (Buyer, T.PickupReopenedInfo));
        events.Should().OnlyContain(e => e.Push && e.Entity == "order" && e.EntityId == "order-1" && e.OrderId == "order-1");
        events.Where(e => e.RecipientUserId != Buyer).Should()
            .OnlyContain(e => e.Params[P.DeadlineAt] == Iso(NewDeadline) && e.DeadlineUtc == NewDeadline);
        // The trip order's buyer has nothing to do: no deadline, no deadline-bound time to live.
        For(events, Buyer).Params.Should().NotContainKey(P.DeadlineAt);
        For(events, Buyer).DeadlineUtc.Should().BeNull();
        T.ActionRequired.Should().Contain(T.PickupReopened).And.NotContain(T.PickupReopenedInfo);
        events.Should().OnlyContain(e => !e.Params.ContainsKey(P.Reason) && !e.Params.ContainsKey(P.PickupDate));
        // F-1: each party reads their own money.
        For(events, Buyer).Params[P.AmountEtb].Should().Be("42500.00");
        For(events, Farmer).Params[P.AmountEtb].Should().Be("40000.00");
        For(events, Trucker).Params[P.AmountEtb].Should().Be("1500.00");
        For(events, Farmer).Params[P.TruckerName].Should().Be("Dawit K.");
    }

    [Fact]
    public void APendingReopen_OfASelfPickup_TellsTheBuyerAndTheFarmer_ThereIsNoTrucker()
    {
        var old = JudgedForAnAdmin(PickupJudgement.Outcome.UncheckedCheckIn, selfPickup: true);

        var events = OrderChange(old, ReopenedPending(old, PickupJudgement.Outcome.UncheckedCheckIn, ReopenedAt));

        // The buyer collects: told once, as the collector, with the deadline.
        Tells(events, (Buyer, T.PickupReopened), (Farmer, T.PickupReopened));
        For(events, Buyer).DeadlineUtc.Should().Be(NewDeadline);
    }

    [Fact]
    public void AHandoffConfirmedReopen_IsNoReopenNotice_ItsPickupTellsAsAScanDoes()
    {
        var old = JudgedForAnAdmin(PickupJudgement.Outcome.BothPresentNoScan);
        var row = With(old,
            ("status", "pickup_confirmed"),
            (PickupJudgement.Field, PickupJudgement.Outcome.Scanned),
            (PickupReopen.Field, Stamp(PickupReopen.Exit.HandoffConfirmed, PickupJudgement.Outcome.BothPresentNoScan, ReopenedAt)));

        Tells(OrderChange(old, row), (Buyer, T.PickedUp), (Farmer, T.HandoffRecorded));
    }

    [Fact]
    public void AReopen_IsToldOnce_ALaterWriteKeepsTheStamp()
    {
        var judged = JudgedForAnAdmin(PickupJudgement.Outcome.UncheckedCheckIn);
        var reopened = ReopenedPending(judged, PickupJudgement.Outcome.UncheckedCheckIn, ReopenedAt);

        // The same record again, and a later write of the order (an admin queue entry, a version bump): nobody.
        OrderChange(reopened, reopened).Should().BeEmpty();
        OrderChange(reopened, With(reopened, ("version", 9))).Should().BeEmpty();

        // A check-in in the new window tells only its counterpart, as any check-in does.
        var cleared = With(reopened, (PickupJudgement.CheckInsField, new Dictionary<string, object?>(StringComparer.Ordinal)));
        Tells(OrderChange(cleared, CheckIns(cleared, PickupJudgement.Kind.CropsReady)), (Trucker, T.CropsReady));
    }

    [Fact]
    public void ASecondReopen_OfTheSameOrder_IsToldAgain()
    {
        var first = ReopenedPending(JudgedForAnAdmin(PickupJudgement.Outcome.UncheckedCheckIn), PickupJudgement.Outcome.UncheckedCheckIn,
            ReopenedAt);
        // Judged again at the new deadline, then re-opened again from a later version.
        var judgedAgain = With(first, Judged(PickupJudgement.Outcome.UncheckedCheckIn));
        var second = With(ReopenedPending(judgedAgain, PickupJudgement.Outcome.UncheckedCheckIn, NewDeadline.AddHours(2)),
            (PickupReopen.Field, Stamp(PickupReopen.Exit.Pending, PickupJudgement.Outcome.UncheckedCheckIn, NewDeadline.AddHours(2), 9)));

        Tells(OrderChange(judgedAgain, second), (Trucker, T.PickupReopened), (Farmer, T.PickupReopened), (Buyer, T.PickupReopenedInfo));
    }

    /// <summary>A trucker no-show as the judgement left it (FUP-330): <c>awaiting_transport</c>, the buyer to choose.</summary>
    private static Dictionary<string, object?> TruckerNoShow()
        => With(Judgeable(false, PickupJudgement.Kind.CropsReady), Judged(PickupJudgement.Outcome.TruckerNoShow).Concat(new (string, object?)[]
        {
            ("status", OrderCommitment.AwaitingTransportStatus),
            (OrderCommitment.PickupDateField, Iso(PickupBy.AddHours(-30))),
            (OrderCommitment.TransportFailureField, PickupJudgement.TruckerNoShowFailure),
            (OrderCommitment.TruckerResponseField, PickupJudgement.NoShowResponse),
            (OrderCommitment.FaultPartyField, OrderCommitment.Party.Trucker),
            (OrderCommitment.BuyerChoiceDeadlineAtField, Iso(PickupBy.AddHours(48)))
        }).ToArray());

    [Fact]
    public void ANoShowPendingReopen_TellsTheTruckerTheFarmerAndTheBuyer_TheNewDeadline_NotOrderConfirmed()
    {
        var old = TruckerNoShow();
        var row = With(ReopenedPending(old, PickupJudgement.Outcome.TruckerNoShow, ReopenedAt),
            ("status", "accepted"),
            (OrderCommitment.TruckerResponseField, OrderCommitment.Response.Accepted),
            (OrderCommitment.TransportFailureField, null),
            (OrderCommitment.FaultPartyField, null),
            (OrderCommitment.BuyerChoiceDeadlineAtField, null),
            (PickupJudgement.CheckInsField, new Dictionary<string, object?>(StringComparer.Ordinal)));

        var events = OrderChange(old, row);

        Tells(events, (Trucker, T.PickupReopened), (Farmer, T.PickupReopened), (Buyer, T.PickupReopenedInfo));
        events.Should().NotContain(e => e.Type == T.OrderConfirmed);
        events.Where(e => e.RecipientUserId != Buyer).Should().OnlyContain(
            e => e.Params[P.DeadlineAt] == Iso(NewDeadline) && e.DeadlineUtc == NewDeadline,
            "the new window, never the trip's past pickupDate");
        For(events, Buyer).DeadlineUtc.Should().BeNull();
        events.Should().OnlyContain(e => !e.Params.ContainsKey(P.PickupDate));
    }

    [Fact]
    public void AStatusMove_AfterANoShowReopen_TellsItsOwnNotice_JudgedANoShowAgain()
    {
        var reopened = With(ReopenedPending(TruckerNoShow(), PickupJudgement.Outcome.TruckerNoShow, ReopenedAt),
            ("status", "accepted"),
            (OrderCommitment.TruckerResponseField, OrderCommitment.Response.Accepted),
            (OrderCommitment.TransportFailureField, null),
            (OrderCommitment.FaultPartyField, null),
            (OrderCommitment.BuyerChoiceDeadlineAtField, null),
            (PickupJudgement.CheckInsField, new Dictionary<string, object?>(StringComparer.Ordinal)));
        // The new deadline passed with no arrival: judged a trucker no-show again; the stamp stays as the re-open left it.
        var judgedAgain = With(reopened, Judged(PickupJudgement.Outcome.TruckerNoShow).Concat(new (string, object?)[]
        {
            ("status", OrderCommitment.AwaitingTransportStatus),
            (OrderCommitment.TransportFailureField, PickupJudgement.TruckerNoShowFailure),
            (OrderCommitment.TruckerResponseField, PickupJudgement.NoShowResponse),
            (OrderCommitment.BuyerChoiceDeadlineAtField, Iso(NewDeadline.AddHours(48)))
        }).ToArray());

        var events = OrderChange(reopened, judgedAgain);

        Tells(events, (Buyer, T.TransportFailed), (Farmer, T.TransportFailedKeepCrops), (Trucker, T.PickupMissed));
        events.Should().NotContain(e => e.Type == T.PickupReopened || e.Type == T.PickupReopenedInfo);
        For(events, Buyer).DeadlineUtc.Should().Be(NewDeadline.AddHours(48));
    }

    [Fact]
    public void ANoShowHandoffConfirmedReopen_TellsThePickup_AsAScanDoes()
    {
        var old = TruckerNoShow();
        var row = With(old,
            ("status", "pickup_confirmed"),
            (PickupJudgement.Field, PickupJudgement.Outcome.Scanned),
            (OrderCommitment.TruckerResponseField, OrderCommitment.Response.Accepted),
            (OrderCommitment.TransportFailureField, null),
            (PickupReopen.Field, Stamp(PickupReopen.Exit.HandoffConfirmed, PickupJudgement.Outcome.TruckerNoShow, ReopenedAt)));

        Tells(OrderChange(old, row), (Buyer, T.PickedUp), (Farmer, T.HandoffRecorded));
    }

    // ===== the drop-off: the trucker's check-in and the reminder (FUP-338) =====

    private static Dictionary<string, object?> DropoffEntry(DateTime received, bool late = false) => new(StringComparer.Ordinal)
    {
        [PickupJudgement.EntryReceivedAt] = Iso(received),
        [PickupJudgement.EntryBy] = Trucker,
        [PickupJudgement.EntryDistanceChecked] = true,
        [PickupJudgement.EntryLate] = late,
        [PickupJudgement.EntryLatitude] = 9.01,
        [PickupJudgement.EntryLongitude] = 38.76,
        [PickupJudgement.EntryDistanceKm] = 0.8
    };

    [Fact]
    public void TheTruckersDropoffCheckIn_TellsTheBuyer_WithT9()
    {
        var old = OnTheRoad();
        var events = OrderChange(old, With(old, (DropoffJudgement.CheckInField, DropoffEntry(Received))));

        Tells(events, (Buyer, T.DeliveryArrived));
        var told = For(events, Buyer);
        var t9 = Received.AddHours(48);
        told.DeadlineUtc.Should().Be(t9);
        told.Params[P.DeadlineAt].Should().Be(Iso(t9));
        told.Params[P.TruckerName].Should().Be("Dawit K.");
        told.Params.Keys.Should().NotContain(new[] { "latitude", "longitude", "distanceKm" }, "never where the check-in was made");
        told.Push.Should().BeTrue();
    }

    [Fact]
    public void T9_IsTheOrderCronsOwn_ReadFromTheSsmWindow()
    {
        var timings = OrderTimings.Defaults with { SilentBuyerWindow = TimeSpan.FromHours(30) };
        var old = OnTheRoad();
        var row = With(old, (DropoffJudgement.CheckInField, DropoffEntry(Received)));

        var told = For(OrderChange(old, row, () => timings), Buyer);

        told.DeadlineUtc.Should().Be(Received.AddHours(30));
        var asDict = new Dictionary<string, object>
        {
            [DropoffJudgement.Field] = DropoffJudgement.Outcome.Pending,
            [DropoffJudgement.DeadlineField] = Iso(T8),
            [DropoffJudgement.CheckInField] = new Dictionary<string, object>
            {
                [PickupJudgement.EntryReceivedAt] = Iso(Received), [PickupJudgement.EntryLate] = false
            }
        };
        told.DeadlineUtc.Should().Be(DropoffJudgement.SilentBuyerDeadline(asDict, timings), "the same rule as the order cron");
    }

    [Fact]
    public void ACheckInThatDoesNotCount_TellsNobody()
    {
        var old = OnTheRoad();
        OrderChange(old, With(old, (DropoffJudgement.CheckInField, DropoffEntry(Received, late: true)))).Should().BeEmpty();
        OrderChange(old, With(old, (DropoffJudgement.CheckInField, DropoffEntry(T8.AddMinutes(5))))).Should().BeEmpty();

        // The out-of-range attempt is no check-in: T9 never starts.
        OrderChange(old, With(old, (DropoffJudgement.AttemptField, DropoffEntry(Received)))).Should().BeEmpty();
    }

    [Fact]
    public void TheReminderMarker_TellsTheBuyerAgain_BeforeT9()
    {
        var old = OnTheRoad((DropoffJudgement.CheckInField, DropoffEntry(Received)));
        var events = OrderChange(old, With(old, (DropoffJudgement.ReminderAtField, Iso(Received.AddHours(42)))));

        Tells(events, (Buyer, T.DeliveryConfirmReminder));
        For(events, Buyer).DeadlineUtc.Should().Be(Received.AddHours(48));
        For(events, Buyer).Params[P.DeadlineAt].Should().Be(Iso(Received.AddHours(48)));

        OrderChange(old, With(old, (DropoffJudgement.ReminderAtField, Iso(Received.AddHours(48).AddSeconds(20)))))
            .Should().BeEmpty("a reminder stamped only after T9 tells nobody");
    }

    [Fact]
    public void TheTimings_AreReadOnlyForADropoffCheckIn()
    {
        Func<OrderTimings> throwing = () => throw new InvalidOperationException("SSM is not read for this record");

        var old = Judgeable();
        Tells(OrderChange(old, CheckIns(old, PickupJudgement.Kind.ArrivedPickup), throwing), (Farmer, T.TruckerArrived));
        OrderChange(OnTheRoad(), OnTheRoad(("updatedAt", Iso(RecordTime))), throwing).Should().BeEmpty();
    }

    // ===== the drop-off: the judged outcomes (FUP-338) =====

    [Fact]
    public void AutoConfirmed_TellsTheBuyerAndTheFarmerWhy_TheTruckerAsAnyDelivery()
    {
        var old = OnTheRoad((DropoffJudgement.CheckInField, DropoffEntry(Received)));
        var row = With(old, ("status", "delivered"),
            (DropoffJudgement.Field, DropoffJudgement.Outcome.AutoConfirmed), (DropoffJudgement.JudgedAtField, Iso(RecordTime)));

        var events = OrderChange(old, row);

        Tells(events, (Buyer, T.Delivered), (Farmer, T.DeliveredPayoutPending), (Trucker, T.DeliveredPayoutPending));
        For(events, Buyer).Params[P.Reason].Should().Be(DropoffJudgement.Outcome.AutoConfirmed);
        For(events, Buyer).DeadlineUtc.Should().Be(RecordTime + NotificationRules.DisputeWindow, "the buyer's 48 hours to report a problem");
        For(events, Farmer).Params[P.Reason].Should().Be(DropoffJudgement.Outcome.AutoConfirmed);
        For(events, Farmer).Params[P.AmountEtb].Should().Be("40000.00", "the farmer's own leg");
        For(events, Trucker).Params.Should().NotContainKey(P.Reason);
    }

    [Fact]
    public void ABuyersOwnConfirm_KeepsTheDeliveredWords()
    {
        var old = OnTheRoad((DropoffJudgement.CheckInField, DropoffEntry(Received)));
        var row = With(old, ("status", "delivered"), (DropoffJudgement.Field, DropoffJudgement.Outcome.Closed));

        OrderChange(old, row).Should().OnlyContain(e => !e.Params.ContainsKey(P.Reason));
    }

    [Theory]
    [InlineData(DropoffJudgement.OverdueReason)]
    [InlineData(DropoffJudgement.SilentBuyerReason)]
    [InlineData(DropoffJudgement.OutOfRangeReason)]
    public void TheSystemsDropoffDispute_TellsAllThreeParties_WithTheReason(string reason)
    {
        var old = OnTheRoad();
        var row = With(old, ("status", "disputed"), (DropoffJudgement.DisputeReasonField, reason),
            (DropoffJudgement.Field, reason), (DropoffJudgement.JudgedAtField, Iso(RecordTime)));

        var events = OrderChange(old, row);

        Tells(events, (Buyer, T.DisputeOpened), (Farmer, T.DisputeOpened), (Trucker, T.DisputeOpened));
        events.Should().OnlyContain(e => e.Params[P.Reason] == reason && e.Push && !e.Params.ContainsKey(P.Party));
        For(events, Farmer).Params[P.AmountEtb].Should().Be("40000.00");
        For(events, Trucker).Params[P.AmountEtb].Should().Be("1500.00");
    }

    [Fact]
    public void TheSystemsDropoffDispute_IsNotToldASecondTime_FromItsEscrow()
    {
        foreach (var reason in new[] { DropoffJudgement.OverdueReason, DropoffJudgement.SilentBuyerReason, DropoffJudgement.OutOfRangeReason })
        {
            var escrow = new Dictionary<string, object?>
            {
                ["escrowId"] = "escrow-order-order-1", ["orderId"] = "order-1", ["status"] = "escrowed",
                ["buyerId"] = Buyer, ["farmerId"] = Farmer, ["truckerId"] = Trucker, ["deliveryId"] = "delivery-1",
                ["amount"] = 42500
            };
            var disputed = With(escrow, ("status", "disputed"), ("disputedBy", DropoffJudgement.SystemActor),
                ("disputeReason", "other"), ("disputeDescription", OrderCronFunction.DisputeDescription(reason)));

            NotificationRules.Derive("escrows", "MODIFY", NotificationRulesTests.Image(escrow), NotificationRulesTests.Image(disputed), RecordTime)
                .Should().BeEmpty(reason);

            // Any other system dispute (the hourly sweep's freeze) is still told from the escrow.
            var swept = With(disputed, ("disputeDescription", "Frozen by the hourly sweep: the delivery or order was already disputed."));
            NotificationRules.Derive("escrows", "MODIFY", NotificationRulesTests.Image(escrow), NotificationRulesTests.Image(swept), RecordTime)
                .Should().HaveCount(3);
        }
    }

    [Fact]
    public void APartysDisputeOnTheOrder_StillTellsNobodyFromTheOrder()
    {
        var old = OnTheRoad();

        OrderChange(old, With(old, ("status", "disputed"))).Should().BeEmpty("the escrow row tells a party's dispute");
    }

    // ===== the drop-off: a judgement queued for an admin (FUP-400) =====

    /// <summary>The cron's <c>queued</c> stamp: only the judgement and its time, the status as it was.</summary>
    private static Dictionary<string, object?> Queued(Dictionary<string, object?> old)
        => With(old, (DropoffJudgement.Field, DropoffJudgement.Outcome.Queued), (DropoffJudgement.JudgedAtField, Iso(RecordTime)));

    [Theory]
    [InlineData(Buyer, "42500.00")]
    [InlineData(Farmer, "40000.00")]
    [InlineData(Trucker, "1500.00")]
    public void AJudgementQueuedForAnAdmin_TellsEachParty_TheDeliveryIsUnderReview(string party, string ownAmount)
    {
        var old = OnTheRoad((DropoffJudgement.CheckInField, DropoffEntry(Received)));

        var events = OrderChange(old, Queued(old));

        Tells(events, (Buyer, T.DisputeOpened), (Farmer, T.DisputeOpened), (Trucker, T.DisputeOpened));
        var told = For(events, party);
        told.Params[P.Reason].Should().Be(DropoffJudgement.Outcome.Queued);
        told.Params.Should().NotContainKey(P.Party, "the system queued it, no party disputed");
        told.Params[P.CropType].Should().Be("teff");
        told.Push.Should().BeTrue();
        told.DeadlineUtc.Should().BeNull("nobody has to act");
        told.Params[P.AmountEtb].Should().Be(ownAmount, "each party reads their own money");
    }

    [Theory]
    [InlineData("pickup_confirmed", false)] // T8: no check-in
    [InlineData("in_transit", false)]
    [InlineData("in_transit", true)] // T9: after the trucker's check-in
    public void AQueuedJudgement_AtT8OrT9_TellsAllThree(string status, bool checkedIn)
    {
        var old = OnTheRoad(("status", status));
        if (checkedIn)
        {
            old = With(old, (DropoffJudgement.CheckInField, DropoffEntry(Received)));
        }

        OrderChange(old, Queued(old)).Should().HaveCount(3)
            .And.OnlyContain(e => e.Type == T.DisputeOpened && e.Params[P.Reason] == DropoffJudgement.Outcome.Queued);
    }

    [Fact]
    public void AQueuedJudgement_IsToldOnce_ALaterWriteOrAnotherStampTellsNobody()
    {
        var queued = Queued(OnTheRoad());

        OrderChange(queued, With(queued, ("updatedAt", Iso(RecordTime.AddHours(1))))).Should().BeEmpty("the stamp did not change");
        OrderChange(OnTheRoad(), With(OnTheRoad(), (DropoffJudgement.Field, DropoffJudgement.Outcome.Closed)))
            .Should().BeEmpty("a judgement a party closed first tells nobody");
    }
}
