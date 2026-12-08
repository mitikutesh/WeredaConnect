using FluentAssertions;
using WeredaConnect.Server.Helpers;
using Xunit;

namespace WeredaConnect.Server.Tests.Helpers;

/// <summary>
/// FUP-339 (spec E7): which orders an admin may extend T8 of, once, and how the extension reads back. The route and its
/// transaction are in AdminDropoffExtensionRouteTests.
/// </summary>
public class DropoffExtensionTests
{
    private static readonly DateTime Now = new(2026, 12, 8, 8, 0, 0, DateTimeKind.Utc);

    private static Dictionary<string, object> Order(params (string Key, object Value)[] changes)
    {
        var order = new Dictionary<string, object>
        {
            ["orderId"] = "ord-1",
            ["status"] = "in_transit",
            ["version"] = 9,
            [DropoffJudgement.Field] = DropoffJudgement.Outcome.Pending,
            [DropoffJudgement.DeadlineField] = "2026-12-09T04:00:00.0000000Z"
        };
        foreach (var (key, value) in changes)
        {
            order[key] = value;
        }

        return order;
    }

    private static Dictionary<string, object> Stamp(int fromVersion = 9)
        => DropoffExtension.Stamp("2026-12-08T07:00:00.0000000Z", 24, "2026-12-08T04:00:00.0000000Z",
            "2026-12-09T04:00:00.0000000Z", fromVersion);

    [Theory]
    [InlineData("pickup_confirmed")]
    [InlineData("in_transit")]
    public void AnOrderOnTheRoad_WaitingForT8_MayBeExtended(string status)
        => DropoffExtension.RefusalOf(Order(("status", status)), Now, judgementOn: true).Should().BeNull();

    [Fact]
    public void OnceOnly()
        => DropoffExtension.RefusalOf(Order((DropoffExtension.Field, Stamp())), Now, judgementOn: true)
            .Should().Contain("only once").And.Contain("2026-12-09T04:00:00.0000000Z");

    [Fact]
    public void T8Passed_OrReachedNow_IsRefused()
    {
        DropoffExtension.RefusalOf(Order(), new DateTime(2026, 12, 9, 4, 0, 0, DateTimeKind.Utc), judgementOn: true)
            .Should().Contain("passed");
        DropoffExtension.RefusalOf(Order(), new DateTime(2026, 12, 9, 3, 59, 0, DateTimeKind.Utc), judgementOn: true)
            .Should().BeNull();
    }

    [Fact]
    public void ACountedCheckIn_IsRefused_ALateOneCannotExistBeforeT8()
    {
        var checkIn = new Dictionary<string, object>
        {
            [PickupJudgement.EntryReceivedAt] = "2026-12-08T06:00:00.0000000Z",
            [PickupJudgement.EntryLate] = false
        };

        DropoffExtension.RefusalOf(Order((DropoffJudgement.CheckInField, checkIn)), Now, judgementOn: true)
            .Should().Contain("already checked in")
            .And.Contain($"judged {OrderTimings.HoursText(OrderTimings.Current.SilentBuyerWindow)} hours after the check-in");
    }

    [Theory]
    [InlineData("accepted")]
    [InlineData("delivered")]
    [InlineData("disputed")]
    [InlineData("dispute_resolved")]
    public void AnOrderNotOnTheRoad_IsRefused(string status)
        => DropoffExtension.RefusalOf(Order(("status", status)), Now, judgementOn: true).Should().Contain($"The order is {status}");

    [Fact]
    public void AnOrderNeverStamped_OrJudged_OrWithTheJudgementOff_IsRefused()
    {
        var unstamped = Order();
        unstamped.Remove(DropoffJudgement.Field);
        DropoffExtension.RefusalOf(unstamped, Now, judgementOn: true).Should().Contain("not judged at the drop-off");

        DropoffExtension.RefusalOf(Order((DropoffJudgement.Field, DropoffJudgement.Outcome.Queued)), Now, judgementOn: true)
            .Should().Contain("already judged (queued)");

        DropoffExtension.RefusalOf(Order(), Now, judgementOn: false).Should().Contain("off");

        var noDeadline = Order();
        noDeadline.Remove(DropoffJudgement.DeadlineField);
        DropoffExtension.RefusalOf(noDeadline, Now, judgementOn: true).Should().Contain("no drop-off deadline");
    }

    [Fact]
    public void TheNewDeadline_IsTheHoursAfterTheStoredOne()
        => DropoffExtension.ExtendedDeadline(new DateTime(2026, 12, 9, 4, 0, 0, DateTimeKind.Utc), 48)
            .Should().Be(new DateTime(2026, 12, 11, 4, 0, 0, DateTimeKind.Utc));

    [Fact]
    public void IsReplay_OnlyFromTheVersionRead_WithTheSameHours()
    {
        DropoffExtension.IsReplay(Order((DropoffExtension.Field, Stamp(fromVersion: 9))), 9, 24).Should().BeTrue();
        DropoffExtension.IsReplay(Order((DropoffExtension.Field, Stamp(fromVersion: 8))), 9, 24).Should().BeFalse();
        // Another admin on the same page asked for other hours: theirs was not applied, so it is no replay.
        DropoffExtension.IsReplay(Order((DropoffExtension.Field, Stamp(fromVersion: 9))), 9, 48).Should().BeFalse();
        DropoffExtension.IsReplay(Order(), 9, 24).Should().BeFalse();
    }

    [Fact]
    public void ViewOf_ReadsTheStamp_WithoutAReason()
    {
        var view = DropoffExtension.ViewOf(Order((DropoffExtension.Field, Stamp())));

        view.Should().NotBeNull();
        view!.Hours.Should().Be(24);
        view.At.Should().Be("2026-12-08T07:00:00.0000000Z");
        view.FromDeadlineAt.Should().Be("2026-12-08T04:00:00.0000000Z");
        view.ToDeadlineAt.Should().Be("2026-12-09T04:00:00.0000000Z");
        DropoffExtension.ViewOf(Order()).Should().BeNull();
    }

    [Fact]
    public void TheStamp_NeverReachesAClient()
    {
        DropoffJudgement.HiddenFields.Should().Contain(DropoffExtension.Field);
    }

    [Fact]
    public void TheEvidence_OnTheTransactionView_SaysWhetherItMayBeExtended()
    {
        var open = DropoffJudgement.EvidenceOf(Order(), Now, judgementOn: true)!;
        open.Extendable.Should().BeTrue();
        open.ExtensionMaxHours.Should().Be(DropoffExtension.MaxHours);
        open.DeadlineAt.Should().Be("2026-12-09T04:00:00.0000000Z");

        // The dispute view passes no clock: nothing about the extension but the stamp itself.
        var dispute = DropoffJudgement.EvidenceOf(Order((DropoffExtension.Field, Stamp())))!;
        dispute.Extendable.Should().BeNull();
        dispute.DeadlineAt.Should().BeNull();
        dispute.Extension!.Hours.Should().Be(24);

        var done = DropoffJudgement.EvidenceOf(Order((DropoffExtension.Field, Stamp())), Now, judgementOn: true)!;
        done.Extendable.Should().BeNull("extended once already");
        done.ExtensionMaxHours.Should().BeNull();
    }
}
