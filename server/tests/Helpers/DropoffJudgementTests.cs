using FluentAssertions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Helpers;

/// <summary>
/// ESC-36 (spec 4.5 T8 and T9, 4.8, E3): the pure rules of the drop-off judgement: which deadline is due
/// and when, the decision at T8 and T9, the stamp at pickup, the trucker and escrow checks of the
/// auto-confirm, and the deadline index entry (<see cref="OrderDeadlines"/>).
/// </summary>
public class DropoffJudgementTests
{
    private static readonly DateTime PickedUp = new(2026, 11, 20, 6, 0, 0, DateTimeKind.Utc);
    private static readonly DateTime T8 = PickedUp.AddHours(72);

    private static string Iso(DateTime utc) => OrderCommitment.Iso(utc);

    private static Dictionary<string, object> Order(string status = "in_transit", Dictionary<string, object>? checkIn = null)
    {
        var order = new Dictionary<string, object>
        {
            { "orderId", "ord-1" }, { "status", status }, { "version", "5" }, { "truckerId", "trucker-1" }, { "tripId", "trip-1" },
            { OrderCommitment.FulfillmentField, OrderCommitment.Fulfillment.Trucker },
            { DropoffJudgement.Field, DropoffJudgement.Outcome.Pending },
            { DropoffJudgement.DeadlineField, Iso(T8) }
        };
        if (checkIn != null)
        {
            order[DropoffJudgement.CheckInField] = checkIn;
        }

        return order;
    }

    private static Dictionary<string, object> CheckIn(DateTime received, bool measured = true, bool late = false) => new()
    {
        { PickupJudgement.EntryReceivedAt, Iso(received) },
        { PickupJudgement.EntryDistanceChecked, measured },
        { PickupJudgement.EntryLate, late }
    };

    // ===== which deadline =====

    [Fact]
    public void WithoutACheckIn_T8IsDue_AfterTheSettleMargin()
    {
        var due = DropoffJudgement.Due(Order(), OrderTimings.Defaults);

        due.Should().Be(new OrderDeadline(T8 + PickupJudgement.SettleMargin, OrderDeadlines.Kind.DeliveryOverdue));
        OrderDeadlines.Next(Order(), OrderTimings.Defaults).Should().Be(due);
        OrderDeadlines.IsSwept(OrderDeadlines.Kind.DeliveryOverdue).Should().BeTrue();
    }

    [Fact]
    public void ACountedCheckIn_MakesT9Due_48HoursAfterItsReceipt()
    {
        var received = T8.AddHours(-10);
        var order = Order(checkIn: CheckIn(received));

        var due = DropoffJudgement.Due(order, OrderTimings.Defaults);

        due.Should().Be(new OrderDeadline(received.AddHours(48) + PickupJudgement.SettleMargin, OrderDeadlines.Kind.SilentBuyer));
        // FUP-338: the silent buyer's reminder comes first, 6 hours before T9; once it is stamped, T9 itself.
        OrderDeadlines.Next(order, OrderTimings.Defaults)
            .Should().Be(new OrderDeadline(received.AddHours(42), OrderDeadlines.Kind.SilentBuyerReminder));
        order[DropoffJudgement.ReminderAtField] = Iso(received.AddHours(42));
        OrderDeadlines.Next(order, OrderTimings.Defaults).Should().Be(due);
    }

    [Fact]
    public void T9_FollowsTheSsmWindow()
    {
        var received = T8.AddHours(-10);
        var timings = OrderTimings.Defaults with { SilentBuyerWindow = TimeSpan.FromHours(30) };

        DropoffJudgement.Due(Order(checkIn: CheckIn(received)), timings)!.Value.At
            .Should().Be(received.AddHours(30) + PickupJudgement.SettleMargin);
        DropoffJudgement.SilentBuyerDeadline(Order(checkIn: CheckIn(received)), timings).Should().Be(received.AddHours(30));
    }

    // ===== the silent buyer's reminder (FUP-338) =====

    [Fact]
    public void FUP338_TheReminder_IsTheLeadBeforeT9_WithTheSsmValues()
    {
        var received = T8.AddHours(-10);
        var timings = OrderTimings.Defaults with { SilentBuyerWindow = TimeSpan.FromHours(30), ReminderLead = TimeSpan.FromHours(4) };

        DropoffJudgement.ReminderDueAt(Order(checkIn: CheckIn(received)), timings).Should().Be(received.AddHours(26));
        OrderDeadlines.Next(Order(checkIn: CheckIn(received)), timings)!.Value.Kind.Should().Be(OrderDeadlines.Kind.SilentBuyerReminder);
    }

    [Fact]
    public void FUP338_NoReminder_WithoutACountedCheckIn_OnceStamped_OnceJudged_OrWhenTheLeadCoversTheWindow()
    {
        var received = T8.AddHours(-10);
        DropoffJudgement.ReminderDueAt(Order(), OrderTimings.Defaults).Should().BeNull("T8 is the trucker's; nobody is reminded");
        DropoffJudgement.ReminderDueAt(Order(checkIn: CheckIn(received, late: true)), OrderTimings.Defaults).Should().BeNull();

        var stamped = Order(checkIn: CheckIn(received));
        stamped[DropoffJudgement.ReminderAtField] = Iso(received.AddHours(42));
        DropoffJudgement.ReminderDueAt(stamped, OrderTimings.Defaults).Should().BeNull();

        var judged = Order(checkIn: CheckIn(received));
        judged[DropoffJudgement.Field] = DropoffJudgement.Outcome.Closed;
        DropoffJudgement.ReminderDueAt(judged, OrderTimings.Defaults).Should().BeNull();

        // A lead as long as the window would remind at the check-in itself: the arrival push says it.
        DropoffJudgement.ReminderDueAt(Order(checkIn: CheckIn(received)),
            OrderTimings.Defaults with { ReminderLead = TimeSpan.FromHours(48) }).Should().BeNull();
    }

    [Fact]
    public void FUP338_TheSystemDisputeReason_IsReadBackFromItsEscrowDescription()
    {
        foreach (var reason in new[] { DropoffJudgement.OverdueReason, DropoffJudgement.SilentBuyerReason, DropoffJudgement.OutOfRangeReason })
        {
            DropoffJudgement.DisputeReasonOfDescription(WeredaConnect.Server.Functions.OrderCronFunction.DisputeDescription(reason))
                .Should().Be(reason);
        }

        DropoffJudgement.DisputeReasonOfDescription("Frozen by the hourly sweep: the delivery or order was already disputed.")
            .Should().BeNull();
        DropoffJudgement.DisputeReasonOfDescription("silent_buyer").Should().BeNull("only the cron's own text, code and colon");
        DropoffJudgement.DisputeReasonOfDescription(null).Should().BeNull();
    }

    [Theory]
    [InlineData(true, false)] // stored as late
    [InlineData(false, true)] // received after T8
    public void ALateCheckIn_NeverCounts_T8StaysDue(bool storedLate, bool afterT8)
    {
        var order = Order(checkIn: CheckIn(afterT8 ? T8.AddMinutes(5) : T8.AddHours(-1), late: storedLate));

        DropoffJudgement.CountedCheckIn(order).Should().BeNull();
        DropoffJudgement.Due(order, OrderTimings.Defaults)!.Value.Kind.Should().Be(OrderDeadlines.Kind.DeliveryOverdue);
    }

    [Theory]
    [InlineData(DropoffJudgement.Outcome.Closed)]
    [InlineData(DropoffJudgement.Outcome.Queued)]
    [InlineData(DropoffJudgement.Outcome.SilentBuyer)]
    public void AJudgedOrder_HasNoDropoffDeadline(string outcome)
    {
        var order = Order();
        order[DropoffJudgement.Field] = outcome;

        OrderDeadlines.Next(order, OrderTimings.Defaults).Should().BeNull();
    }

    [Theory]
    [InlineData("accepted")]
    [InlineData("delivered")]
    [InlineData("disputed")]
    public void OnlyAnOrderOnTheRoad_IsJudged(string status)
    {
        var order = Order(status);
        order.Remove(PickupDeadline.Field);

        OrderDeadlines.Next(order, OrderTimings.Defaults).Should().BeNull();
    }

    // ===== the decision =====

    [Fact]
    public void NoCountedCheckIn_IsAlwaysT8_WhateverElseHolds()
        => DropoffJudgement.Decide(Order(), arrivalPhoto: true, truckerHeld: false, escrowPlain: true)
            .Should().Be(DropoffJudgement.Decision.DeliveryOverdue);

    [Fact]
    public void CompleteEvidence_AGoodTrucker_PlainMoney_IsTheAutoConfirm()
        => DropoffJudgement.Decide(Order(checkIn: CheckIn(T8.AddHours(-5))), true, false, true)
            .Should().Be(DropoffJudgement.Decision.AutoConfirm);

    [Theory]
    [InlineData(false, true, false, true)] // unmeasured
    [InlineData(true, false, false, true)] // no arrival photo
    [InlineData(true, true, true, true)] // low or restricted trucker
    [InlineData(true, true, false, false)] // the money not plainly held
    public void AnythingMissing_IsTheSilentBuyerDispute(bool measured, bool photo, bool held, bool plain)
        => DropoffJudgement.Decide(Order(checkIn: CheckIn(T8.AddHours(-5), measured)), photo, held, plain)
            .Should().Be(DropoffJudgement.Decision.SilentBuyerDispute);

    [Theory]
    [InlineData(3000.0, DropoffJudgement.Decision.SilentBuyerDispute)]
    [InlineData(1000.1, DropoffJudgement.Decision.SilentBuyerDispute)]
    [InlineData(1000.0, DropoffJudgement.Decision.AutoConfirm)]
    [InlineData(null, DropoffJudgement.Decision.AutoConfirm)]
    public void FUP445_T9_NeverConfirmsOnACoarseCheckIn_AnOldAppWithoutAccuracyIsJudgedAsBefore(
        double? accuracyM, DropoffJudgement.Decision expected)
    {
        // 0.8 km from the drop-off by its position; everything else in place for the auto-confirm.
        var checkIn = new ParsedCheckIn("ord-1", PickupJudgement.Kind.ArrivedDropoff, null, 9.01, 38.76, accuracyM);
        var order = Order(checkIn: PickupJudgement.Entry(checkIn, "trucker-1", T8.AddHours(-5), 0.8, late: false));

        DropoffJudgement.Decide(order, arrivalPhoto: true, truckerHeld: false, escrowPlain: true).Should().Be(expected);
        // A coarse check-in is still a counted check-in: T9, never the T8 overdue dispute.
        DropoffJudgement.CountedCheckIn(order).Should().NotBeNull();
    }

    [Fact]
    public void FUP204_ABuyerWhoWithholdsTheScanAfterTheCheckIn_MakesAT9_NeverAT8()
    {
        // Whatever the buyer's silence leaves missing, a counted check-in rules T8 out.
        var order = Order(checkIn: CheckIn(T8.AddHours(-1)));
        foreach (var photo in new[] { true, false })
        {
            foreach (var plain in new[] { true, false })
            {
                DropoffJudgement.Decide(order, photo, truckerHeld: true, plain)
                    .Should().NotBe(DropoffJudgement.Decision.DeliveryOverdue);
            }
        }
    }

    [Fact]
    public void TheTrucker_HoldsTheAutoConfirm_WhenLowRestrictedOrUnderAnActiveRestriction()
    {
        var now = PickedUp;
        DropoffJudgement.HoldsAutoConfirm(null, now).Should().BeFalse();
        DropoffJudgement.HoldsAutoConfirm(new ReputationSnapshot { Tier = ReputationTiers.Good }, now).Should().BeFalse();
        DropoffJudgement.HoldsAutoConfirm(new ReputationSnapshot { Tier = ReputationTiers.Warning }, now).Should().BeFalse();
        DropoffJudgement.HoldsAutoConfirm(new ReputationSnapshot { Tier = ReputationTiers.Low }, now).Should().BeTrue();
        DropoffJudgement.HoldsAutoConfirm(new ReputationSnapshot { Tier = ReputationTiers.Restricted }, now).Should().BeTrue();
        DropoffJudgement.HoldsAutoConfirm(new ReputationSnapshot
        {
            Tier = ReputationTiers.Good,
            HasRestriction = true,
            RestrictionSince = now.AddDays(-1)
        }, now).Should().BeTrue("an open DELIVERY_OVERDUE review has no end date");
        DropoffJudgement.HoldsAutoConfirm(new ReputationSnapshot
        {
            Tier = ReputationTiers.Good,
            HasRestriction = true,
            RestrictionSince = now.AddDays(-9),
            RestrictionUntil = now.AddDays(-1)
        }, now).Should().BeFalse("an ended restriction holds nothing");
    }

    [Fact]
    public void OnlyPlainlyHeldMoney_IsTheSystemsToConfirm()
    {
        Dictionary<string, object> Escrow(params (string Key, string Value)[] extra)
        {
            var row = new Dictionary<string, object> { { "escrowId", "escrow-order-ord-1" }, { "status", "escrowed" } };
            foreach (var (key, value) in extra)
            {
                row[key] = value;
            }

            return row;
        }

        const string delivery = "del-1";
        DropoffJudgement.IsPlainForConfirm(Escrow(), delivery).Should().BeTrue();
        DropoffJudgement.IsPlainForConfirm(Escrow(("deliveryId", delivery)), delivery).Should().BeTrue();
        DropoffJudgement.IsPlainForConfirm(null, delivery).Should().BeFalse();
        DropoffJudgement.IsPlainForConfirm(Escrow(("status", "disputed")), delivery).Should().BeFalse();
        DropoffJudgement.IsPlainForConfirm(Escrow(("status", "held")), delivery).Should().BeFalse();
        DropoffJudgement.IsPlainForConfirm(Escrow(("refundReason", "order_cancelled")), delivery).Should().BeFalse();
        DropoffJudgement.IsPlainForConfirm(Escrow((ManualPayoutFields.Marker, ManualPayoutFields.MarkerOpen)), delivery).Should().BeFalse();
        DropoffJudgement.IsPlainForConfirm(Escrow((SettlementLockFields.Lock, "release")), delivery).Should().BeFalse();
        DropoffJudgement.IsPlainForConfirm(Escrow(("deliveryConfirmedAt", Iso(PickedUp))), delivery).Should().BeFalse();
        DropoffJudgement.IsPlainForConfirm(Escrow(("deliveryId", "del-other")), delivery).Should().BeFalse("another delivery's money");
    }

    // ===== the stamp at pickup =====

    [Fact]
    public void ThePickupStamp_CarriesT8AndThePointsKnown()
    {
        var stamp = DropoffJudgement.PickupStamp(PickedUp, new TrackPoint(9.03, 38.74), new TrackPoint(9.01, 38.76),
            tripRead: true, OrderTimings.Defaults, PickedUp);

        stamp[DropoffJudgement.Field].Should().Be(DropoffJudgement.Outcome.Pending);
        stamp[DropoffJudgement.DeadlineField].Should().Be(Iso(T8));
        stamp[DropoffJudgement.OrderLatitudeField].Should().Be(9.03);
        stamp[DropoffJudgement.TripLongitudeField].Should().Be(38.76);
        stamp[DropoffJudgement.TripReadField].Should().Be(true);

        DropoffJudgement.PickupStamp(PickedUp, null, null, tripRead: false, OrderTimings.Defaults, PickedUp)
            .Keys.Should().BeEquivalentTo(new[] { DropoffJudgement.Field, DropoffJudgement.DeadlineField });
    }

    [Fact]
    public void AStampThatLandsLate_StillLeavesADayToCheckIn()
    {
        // The first advance failed; a later one stamps the order 80 hours after the pickup.
        var now = PickedUp.AddHours(80);

        var stamp = DropoffJudgement.PickupStamp(PickedUp, null, null, tripRead: true, OrderTimings.Defaults, now);

        stamp[DropoffJudgement.DeadlineField].Should().Be(Iso(now + DropoffJudgement.LateStampGrace));
    }

    // ===== FUP-204: the trucker came, out of range of the buyer's pin =====

    [Fact]
    public void FUP204_AnOutOfRangeAttemptByT8_IsAnAdminReview_NotAnOverdueDelivery()
    {
        var order = Order();
        order[DropoffJudgement.AttemptField] = CheckIn(T8.AddHours(-3), measured: false);

        DropoffJudgement.Decide(order, arrivalPhoto: true, truckerHeld: false, escrowPlain: true)
            .Should().Be(DropoffJudgement.Decision.OutOfRangeReview);
        DropoffJudgement.Due(order, OrderTimings.Defaults)!.Value.Kind.Should().Be(OrderDeadlines.Kind.DeliveryOverdue,
            "an attempt never counts as a check-in: the order is still looked at at T8");

        order[DropoffJudgement.AttemptField] = CheckIn(T8.AddMinutes(10), measured: false);
        DropoffJudgement.Decide(order, true, false, true).Should().Be(DropoffJudgement.Decision.DeliveryOverdue, "one after T8 is too late");
    }

    [Fact]
    public void TheLivePoints_AreReadPointByPoint_AndATripReadAtPickupStaysAsItWas()
    {
        var order = Order();
        DropoffJudgement.ReadsLiveOrderPoint(order).Should().BeTrue();
        DropoffJudgement.ReadsLiveTripPoint(order).Should().BeTrue("the trip could not be read at pickup");

        order[DropoffJudgement.TripReadField] = true;
        DropoffJudgement.ReadsLiveTripPoint(order).Should().BeFalse("a destination added after the handoff never counts");

        order[DropoffJudgement.OrderLatitudeField] = "9.03";
        order[DropoffJudgement.OrderLongitudeField] = "38.74";
        DropoffJudgement.ReadsLiveOrderPoint(order).Should().BeFalse();
    }

    [Fact]
    public void OnlyATruckedOrdersFirstMoveOutOfAccepted_TakesTheStamp()
    {
        var order = Order("accepted");
        order.Remove(DropoffJudgement.Field);

        DropoffJudgement.TakesPickupStamp(order, "accepted", "pickup_confirmed").Should().BeTrue();
        DropoffJudgement.TakesPickupStamp(order, "accepted", "in_transit").Should().BeTrue();
        DropoffJudgement.TakesPickupStamp(order, "pickup_confirmed", "in_transit").Should().BeFalse("picked up before the flag");
        DropoffJudgement.TakesPickupStamp(order, "accepted", "delivered").Should().BeFalse("a self-pickup jumps to delivered");

        var selfPickup = new Dictionary<string, object>(order) { [OrderCommitment.FulfillmentField] = OrderCommitment.Fulfillment.SelfPickup };
        DropoffJudgement.TakesPickupStamp(selfPickup, "accepted", "pickup_confirmed").Should().BeFalse();

        DropoffJudgement.TakesPickupStamp(Order("accepted"), "accepted", "pickup_confirmed").Should().BeFalse("stamped once");
    }

    [Fact]
    public void OnlyTheSystemsOwnDispute_IsFinishedByTheCron()
    {
        var delivery = new Dictionary<string, object>
        {
            { "status", "disputed" }, { "disputedBy", DropoffJudgement.SystemActor }, { "disputeReason", DropoffJudgement.OverdueReason }
        };
        DropoffJudgement.SystemDisputeReasonOf(delivery).Should().Be(DropoffJudgement.OverdueReason);

        delivery["disputeReason"] = DropoffJudgement.OutOfRangeReason;
        DropoffJudgement.SystemDisputeReasonOf(delivery).Should().Be(DropoffJudgement.OutOfRangeReason);
        delivery["disputeReason"] = DropoffJudgement.OverdueReason;

        delivery["disputedBy"] = "buyer-1";
        DropoffJudgement.SystemDisputeReasonOf(delivery).Should().BeNull();

        delivery["disputedBy"] = DropoffJudgement.SystemActor;
        delivery["disputeReason"] = "anything a party typed";
        DropoffJudgement.SystemDisputeReasonOf(delivery).Should().BeNull();
    }

    [Theory]
    [InlineData("pickedUp", null, null, null, true)]
    [InlineData("inTransit", null, null, null, true)]
    [InlineData("pending", null, null, null, false)]
    [InlineData("delivered", null, null, null, false)]
    [InlineData("cancelled", null, null, null, false)]
    // FUP-373: the T8 dispute takes it as late evidence until an admin decides.
    [InlineData("disputed", DropoffJudgement.SystemActor, DropoffJudgement.OverdueReason, null, true)]
    [InlineData("disputed", DropoffJudgement.SystemActor, DropoffJudgement.OutOfRangeReason, null, true)]
    [InlineData("disputed", DropoffJudgement.SystemActor, DropoffJudgement.OverdueReason, "buyer_wins", false)]
    [InlineData("disputed", DropoffJudgement.SystemActor, DropoffJudgement.SilentBuyerReason, null, false)]
    [InlineData("disputed", "buyer-1", DropoffJudgement.OverdueReason, null, false)]
    [InlineData("disputed", "buyer-1", "not_received", null, false)]
    public void TheArrivalPhoto_IsTakenOnTheRoad_OrOnTheUndecidedT8Dispute(
        string status, string? disputedBy, string? reason, string? resolution, bool takes)
    {
        var delivery = new Dictionary<string, object> { { "status", status } };
        if (disputedBy != null)
        {
            delivery["disputedBy"] = disputedBy;
        }

        if (reason != null)
        {
            delivery["disputeReason"] = reason;
        }

        if (resolution != null)
        {
            delivery["disputeResolution"] = resolution;
        }

        DropoffJudgement.TakesArrivalPhoto(delivery).Should().Be(takes);
        // Off the road it can only be late evidence, marked so by the attach.
        DropoffJudgement.TakesLateArrivalPhoto(delivery).Should().Be(takes && status == "disputed");
    }

    [Fact]
    public void TheNearestPoint_Measures()
    {
        var points = new[] { new TrackPoint(9.03, 38.74), new TrackPoint(9.20, 38.74) };

        DropoffJudgement.NearestKm(9.031, 38.74, points)!.Value.Should().BeLessThan(0.2);
        DropoffJudgement.NearestKm(9.031, 38.74, Array.Empty<TrackPoint>()).Should().BeNull();
    }

    // ===== FUP-604: the admin's evidence =====

    [Fact]
    public void TheAdminEvidence_CarriesTheCheckInAndTheAttempt_WithMocked_EmptyWhenStampedWithoutEither()
    {
        // A stamped order with nothing stored (the T8 delivery_overdue case): empty evidence, read as "No check-in".
        var empty = DropoffJudgement.EvidenceOf(Order())!;
        empty.CheckIn.Should().BeNull();
        empty.Attempt.Should().BeNull();
        // An entry without a receipt time is no check-in.
        DropoffJudgement.EvidenceOf(Order(checkIn: new Dictionary<string, object> { { PickupJudgement.EntryBy, "trucker-1" } }))!
            .CheckIn.Should().BeNull();
        // An order never stamped judgeable, with nothing stored: no evidence at all.
        var unstamped = Order();
        unstamped.Remove(DropoffJudgement.Field);
        DropoffJudgement.EvidenceOf(unstamped).Should().BeNull();

        var mocked = CheckIn(T8.AddHours(-2), measured: false);
        mocked[PickupJudgement.EntryMocked] = true;
        mocked[PickupJudgement.EntryBy] = "trucker-1";
        mocked[PickupJudgement.EntryDistanceKm] = "1.2";
        var order = Order(checkIn: mocked);
        var attempt = CheckIn(T8.AddHours(-3), measured: false);
        attempt[PickupJudgement.EntryOutOfRange] = true;
        order[DropoffJudgement.AttemptField] = attempt;

        var evidence = DropoffJudgement.EvidenceOf(order)!;

        evidence.CheckIn!.Mocked.Should().BeTrue();
        evidence.CheckIn.DistanceChecked.Should().BeFalse();
        evidence.CheckIn.DistanceKm.Should().Be(1.2);
        evidence.CheckIn.By.Should().Be("trucker-1");
        evidence.CheckIn.ReceivedAt.Should().Be(Iso(T8.AddHours(-2)));
        evidence.Attempt!.OutOfRange.Should().BeTrue();
        evidence.Attempt.Mocked.Should().BeFalse();
        evidence.CheckIn.Coarse.Should().BeFalse();
    }

    [Fact]
    public void FUP445_TheAdminEvidence_SaysACheckInWasCoarse()
    {
        var coarse = new ParsedCheckIn("ord-1", PickupJudgement.Kind.ArrivedDropoff, null, 9.01, 38.76, 2500);
        var order = Order(checkIn: PickupJudgement.Entry(coarse, "trucker-1", T8.AddHours(-2), 0.8, late: false));
        order[DropoffJudgement.AttemptField] = PickupJudgement.Entry(coarse, "trucker-1", T8.AddHours(-3), 7.5, late: false);

        var evidence = DropoffJudgement.EvidenceOf(order)!;

        evidence.CheckIn!.Coarse.Should().BeTrue();
        evidence.CheckIn.DistanceChecked.Should().BeFalse();
        evidence.CheckIn.AccuracyM.Should().Be(2500);
        evidence.CheckIn.Mocked.Should().BeFalse();
        evidence.Attempt!.Coarse.Should().BeTrue();
        evidence.Attempt.OutOfRange.Should().BeTrue();
    }
}
