using FluentAssertions;
using WeredaConnect.Server.Helpers;
using Xunit;

namespace WeredaConnect.Server.Tests.Helpers;

/// <summary>
/// ESC-13: the money alarm lines are the producer side of the CloudWatch metric filters in
/// infra/lib/stacks/monitoring-stack.ts, so their exact shape is a contract.
/// </summary>
public class MoneyAlarmLogTests
{
    /// <summary>
    /// Every token a money metric filter counts in the escrow, escrow-cron, sync and webhook
    /// log groups (infra/lib/stacks/monitoring-stack.ts). Each contains an underscore, which the
    /// infra tests enforce.
    /// </summary>
    public static readonly string[] AlarmTokens =
    {
        "ESCROW_SETTLEMENT_FAILED", "MANUAL_PAYOUT_OVERDUE", "ADMIN_QUEUE_OVERDUE",
        "ORDER_ESCROW_CREATE_FAILED", "ORDER_ESCROW_LINK_FAILED", "ORDER_ESCROW_REFUND_SCHEDULE_FAILED",
        "ORDER_PAYMENT_UNMATCHED", "ORDER_PAYMENT_DUPLICATE", "ORDER_PAYMENT_UNPROCESSED",
        "ORDER_STOCK_DECREMENT_FAILED", "ORDER_MONEY_MISMATCH",
        // ESC-45: the inbox replay heartbeat; a spelled one would hide a stalled sweep.
        "TELEBIRR_INBOX_REPLAY_RUN",
        // FRD-03: RISK_SETTLEMENT_SKIPPED is counted from FRD-03, RISK_HOLD_ORDER_MISMATCH by FRD-16.
        "RISK_SETTLEMENT_SKIPPED", "RISK_HOLD_ORDER_MISMATCH",
        // FRD-04: logged flag on or off; its metric filter and alarm are FRD-16's.
        "RISK_TABLE_UNCONFIGURED",
        // FUP-27: the dispute mirror's failed legs, and a sync delivery dispute's freeze (dispute rate).
        "DISPUTE_PROPAGATION_FAILED", "DELIVERY_DISPUTE_FROZEN",
        // FUP-41: a release the payout identity gate has blocked for a day.
        "RELEASE_BLOCKED_OVERDUE",
        // FUP-64: a recorded wait_for_delivery a week old.
        "DISPUTE_VERDICT_WAIT_OVERDUE",
        // FUP-06: a manual payout leg overdue for the first time.
        "MANUAL_PAYOUT_NEWLY_OVERDUE",
        // FUP-436: the edge twins of the trucker, release-blocked and ledger row overdue lines.
        "TRUCKER_PAYOUT_NEWLY_OVERDUE", "RELEASE_BLOCKED_NEWLY_OVERDUE", "LEDGER_ROW_NEWLY_OVERDUE",
        // FUP-466 and FUP-467: the edge twins of the admin queue and the overdue dispute wait lines.
        "ADMIN_QUEUE_NEWLY_OVERDUE", "DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE"
    };

    /// <summary>A client value that spells every alarm token.</summary>
    public static readonly string Hostile = string.Join("-", AlarmTokens);

    [Fact]
    public void SettlementFailed_FormatsTokenAndFields()
    {
        MoneyAlarmLog.SettlementFailed("escrow-001", "release_failed", MoneyAlarmLog.OutcomeFailed, "TELEBIRR_RELEASE_FAILED")
            .Should().Be(
                "ESCROW_SETTLEMENT_FAILED escrowId=escrow-001 action=release_failed outcome=failed code=TELEBIRR_RELEASE_FAILED");
    }

    [Fact]
    public void SettlementFailed_SanitizesIdsAndCode()
    {
        var longCode = new string('a', 100);

        var line = MoneyAlarmLog.SettlementFailed("bad id\nMANUAL_PAYOUT_OVERDUE x=1", "a b=c", null, longCode);

        // Spaces, newlines and '=' are dropped, so a value cannot add a second field or break
        // the line; the id also loses its underscores, so it cannot spell a token; long values
        // are cut at 64 characters.
        line.Should().Be(
            "ESCROW_SETTLEMENT_FAILED escrowId=badidMANUAL-PAYOUT-OVERDUEx1 action=abc outcome=- "
            + $"code={new string('a', 64)}");
        line.Should().NotContain("\n");
    }

    [Fact]
    public void Lines_WithAClientIdThatSpellsTokens_CarryOnlyTheirOwnToken()
    {
        var settlement = MoneyAlarmLog.SettlementFailed($"escrow-order-{Hostile}", "release_failed", "failed", "TELEBIRR_TIMEOUT");
        var overdue = MoneyAlarmLog.ManualPayoutOverdue($"escrow-order-{Hostile}", "release:farmer", 26);
        var queue = MoneyAlarmLog.AdminQueueOverdue(Hostile, "undelivered", 30);

        TokensIn(settlement).Should().Equal("ESCROW_SETTLEMENT_FAILED");
        TokensIn(overdue).Should().Equal("MANUAL_PAYOUT_OVERDUE");
        TokensIn(queue).Should().Equal("ADMIN_QUEUE_OVERDUE");
    }

    [Fact]
    public void OrderMoneyMismatch_FormatsTokenAndFields_AndDefangsTheIds()
    {
        MoneyAlarmLog.OrderMoneyMismatch("ord-1", "escrow-order-ord-1", "delivered", "refunded", "cannot_follow")
            .Should().Be(
                "ORDER_MONEY_MISMATCH orderId=ord-1 escrowId=escrow-order-ord-1 orderStatus=delivered escrowStatus=refunded reason=cannot_follow");
        MoneyAlarmLog.OrderMoneyMismatch(null, null, null, null, "sweep_truncated")
            .Should().Be("ORDER_MONEY_MISMATCH orderId=- escrowId=- orderStatus=- escrowStatus=- reason=sweep_truncated");
        TokensIn(MoneyAlarmLog.OrderMoneyMismatch(Hostile, $"escrow-order-{Hostile}", "delivered", "completed", "write_failed"))
            .Should().Equal("ORDER_MONEY_MISMATCH");
    }

    [Fact]
    public void DisputeVerdictWaitOverdue_FormatsTokenAndFields_AndDefangsTheIds()
    {
        MoneyAlarmLog.DisputeVerdictWaitOverdue("escrow-order-ord-1", "release", TimeSpan.FromDays(8.6), "order:mismatch:in_transit")
            .Should().Be("DISPUTE_VERDICT_WAIT_OVERDUE escrowId=escrow-order-ord-1 op=release ageDays=8 legs=order:mismatch:in-transit");
        MoneyAlarmLog.DisputeVerdictWaitOverdue("e-1", "release", null, null)
            .Should().Be("DISPUTE_VERDICT_WAIT_OVERDUE escrowId=e-1 op=release ageDays=unknown legs=-");
        TokensIn(MoneyAlarmLog.DisputeVerdictWaitOverdue($"escrow-order-{Hostile}", "release", TimeSpan.FromDays(9), Hostile))
            .Should().Equal("DISPUTE_VERDICT_WAIT_OVERDUE");
    }

    [Fact]
    public void RiskLines_FormatTokenAndFields_AndCarryOnlyTheirOwnToken()
    {
        MoneyAlarmLog.RiskSettlementSkipped("escrow-order-ord-1", "auto-refund", "flag_off", "account_suspended")
            .Should().Be("RISK_SETTLEMENT_SKIPPED escrowId=escrow-order-ord-1 sweep=auto-refund reason=flag_off holdReason=account_suspended");
        MoneyAlarmLog.RiskSettlementSkipped("e-1", "dispute", "user_read_failed", null)
            .Should().Be("RISK_SETTLEMENT_SKIPPED escrowId=e-1 sweep=dispute reason=user_read_failed holdReason=-");
        MoneyAlarmLog.RiskHoldOrderMismatch("e-1", "release", "order:mismatch:in_transit,delivery:mismatch:inTransit")
            .Should().Be("RISK_HOLD_ORDER_MISMATCH escrowId=e-1 heldFor=release legs=order:mismatch:in-transit.delivery:mismatch:inTransit");

        TokensIn(MoneyAlarmLog.RiskSettlementSkipped($"escrow-order-{Hostile}", "auto-release", "flag_off", "account_suspended"))
            .Should().Equal("RISK_SETTLEMENT_SKIPPED");
        TokensIn(MoneyAlarmLog.RiskHoldOrderMismatch($"escrow-order-{Hostile}", "refund", Hostile))
            .Should().Equal("RISK_HOLD_ORDER_MISMATCH");

        // FRD-04: a party score that could not be read, and a gate that reads no tier while the flag is on.
        MoneyAlarmLog.RiskSettlementSkipped("e-1", "auto-release", "score_unavailable", null)
            .Should().Be("RISK_SETTLEMENT_SKIPPED escrowId=e-1 sweep=auto-release reason=score_unavailable holdReason=-");
        MoneyAlarmLog.RiskTableUnconfigured("auto_release_and_refund")
            .Should().Be("RISK_TABLE_UNCONFIGURED action=auto_release_and_refund");
        TokensIn(MoneyAlarmLog.RiskTableUnconfigured("auto_release_and_refund")).Should().Equal("RISK_TABLE_UNCONFIGURED");
    }

    [Fact]
    public void ReleaseBlockedOverdue_FormatsTokenAndFields_AndCarriesOnlyItsOwnToken()
    {
        MoneyAlarmLog.ReleaseBlockedOverdue("escrow-order-ord-1", "farmer", "phone_unverified", 30)
            .Should().Be("RELEASE_BLOCKED_OVERDUE escrowId=escrow-order-ord-1 leg=farmer reason=phone_unverified ageHours=30");
        MoneyAlarmLog.ReleaseBlockedOverdue(null, "trucker", null, -3)
            .Should().Be("RELEASE_BLOCKED_OVERDUE escrowId=- leg=trucker reason=- ageHours=0");
        TokensIn(MoneyAlarmLog.ReleaseBlockedOverdue($"escrow-del-{Hostile}", "farmer", "fayda_required", 26))
            .Should().Equal("RELEASE_BLOCKED_OVERDUE");
    }

    [Fact]
    public void LogId_ClientValues_CannotSpellAToken()
    {
        foreach (var value in new[] { Hostile, $"escrow-order-{Hostile}", $"/escrow/{Hostile}", $"a b\n{Hostile}\r\t\"x\"" })
        {
            var logged = MoneyAlarmLog.LogId(value);

            TokensIn(logged).Should().BeEmpty();
            logged.Should().MatchRegex("^[A-Za-z0-9.:-]{1,64}$");
        }

        MoneyAlarmLog.LogId("1f0e7c1a-2b3c-4d5e-8f90-a1b2c3d4e5f6").Should().Be("1f0e7c1a-2b3c-4d5e-8f90-a1b2c3d4e5f6");
        MoneyAlarmLog.LogId(null).Should().Be("-");
        MoneyAlarmLog.LogId("___").Should().Be("---");
    }

    [Fact]
    public void LogText_MessagesThatEchoInput_CannotSpellATokenOrBreakTheLine()
    {
        var message = $"The input string '{Hostile}' was not in a correct format.\nnext line\t{Hostile}";

        var logged = MoneyAlarmLog.LogText(message);

        TokensIn(logged).Should().BeEmpty();
        logged.Should().NotContain("\n").And.NotContain("\t");
        logged.Should().StartWith("The input string 'ESCROW-SETTLEMENT-FAILED-");
        MoneyAlarmLog.LogText(new string('x', 500)).Should().HaveLength(200);
        MoneyAlarmLog.LogText(null).Should().Be("-");
        MoneyAlarmLog.LogText("\n").Should().Be("-");
    }

    [Fact]
    public void Defang_OnlyTurnsUnderscoresIntoDashes()
    {
        MoneyAlarmLog.Defang(Hostile).Should().NotContain("_");
        MoneyAlarmLog.Defang("+251900100003 a_b").Should().Be("+251900100003 a-b");
        MoneyAlarmLog.Defang(null).Should().BeNull();
    }

    private static IEnumerable<string> TokensIn(string line) => AlarmTokens.Where(line.Contains);

    [Fact]
    public void SettlementFailed_NullOrEmptyFieldsBecomeDash()
    {
        MoneyAlarmLog.SettlementFailed(null, "sweep_failed", MoneyAlarmLog.OutcomeUnknown, "")
            .Should().Be("ESCROW_SETTLEMENT_FAILED escrowId=- action=sweep_failed outcome=unknown code=-");
        MoneyAlarmLog.SettlementFailed("escrow-001", "trucker_release_failed", MoneyAlarmLog.OutcomeFailed, "!!!")
            .Should().EndWith(" code=-");
    }

    [Fact]
    public void QueueOverdueLines_FormatTokenIdAndAge()
    {
        // ESC-02 logs ref=<op>:<leg>, one line per pending leg; the colon survives.
        MoneyAlarmLog.ManualPayoutOverdue("escrow-order-ord-1", "release:farmer", 26)
            .Should().Be("MANUAL_PAYOUT_OVERDUE escrowId=escrow-order-ord-1 ref=release:farmer ageHours=26");
        MoneyAlarmLog.ManualPayoutOverdue("escrow-order-ord-1", "refund:no_pending_leg", 40)
            .Should().Be("MANUAL_PAYOUT_OVERDUE escrowId=escrow-order-ord-1 ref=refund:no_pending_leg ageHours=40");
        MoneyAlarmLog.AdminQueueOverdue("order-001", "undelivered", 30)
            .Should().Be("ADMIN_QUEUE_OVERDUE orderId=order-001 reason=undelivered ageHours=30");
        MoneyAlarmLog.AdminQueueOverdue(null, null, -5)
            .Should().Be("ADMIN_QUEUE_OVERDUE orderId=- reason=- ageHours=0");
    }

    [Fact]
    public void ManualPayoutNewlyOverdue_HasTheOverdueLinesFields_AndOnlyItsOwnToken()
    {
        // FUP-06: the edge-triggered line next to the level-triggered one, same fields.
        MoneyAlarmLog.ManualPayoutNewlyOverdue("escrow-order-ord-1", "release:farmer", 26)
            .Should().Be("MANUAL_PAYOUT_NEWLY_OVERDUE escrowId=escrow-order-ord-1 ref=release:farmer ageHours=26");
        MoneyAlarmLog.ManualPayoutNewlyOverdue("escrow-order-o1", "release.trucker.trucker-1", -1)
            .Should().Be("MANUAL_PAYOUT_NEWLY_OVERDUE escrowId=escrow-order-o1 ref=release.trucker.trucker-1 ageHours=0");
        // Neither line contains the other's token, so each filter counts only its own line.
        MoneyAlarmLog.ManualPayoutNewlyOverdue("e", "r", 1).Should().NotContain(MoneyAlarmLog.ManualPayoutOverdueToken);
        MoneyAlarmLog.ManualPayoutOverdue("e", "r", 1).Should().NotContain(MoneyAlarmLog.ManualPayoutNewlyOverdueToken);
        TokensIn(MoneyAlarmLog.ManualPayoutNewlyOverdue($"escrow-order-{Hostile}", "refund:buyer", 25))
            .Should().Equal("MANUAL_PAYOUT_NEWLY_OVERDUE");
    }

    [Fact]
    public void TheFup436EdgeLines_HaveTheirLevelLinesFields_AndOnlyTheirOwnToken()
    {
        // FUP-436: each edge twin carries the fields of its level-triggered line.
        MoneyAlarmLog.TruckerPayoutNewlyOverdue("escrow-order-ord-1", "phone_unverified", 26)
            .Should().Be("TRUCKER_PAYOUT_NEWLY_OVERDUE escrowId=escrow-order-ord-1 reason=phone_unverified ageHours=26");
        MoneyAlarmLog.ReleaseBlockedNewlyOverdue("escrow-001", "farmer", "fayda_required", -3)
            .Should().Be("RELEASE_BLOCKED_NEWLY_OVERDUE escrowId=escrow-001 leg=farmer reason=fayda_required ageHours=0");
        MoneyAlarmLog.LedgerRowNewlyOverdue("escrow-order-o1", "release#trucker#trucker_1", "pending", 25)
            .Should().Be("LEDGER_ROW_NEWLY_OVERDUE escrowId=escrow-order-o1 ref=release.trucker.trucker-1 status=pending ageHours=25");

        // Neither line of a pair contains the other's token, so each filter counts only its own line.
        var pairs = new (string Level, string Edge, string LevelToken, string EdgeToken)[]
        {
            (MoneyAlarmLog.TruckerPayoutOverdue("e", "r", 1), MoneyAlarmLog.TruckerPayoutNewlyOverdue("e", "r", 1),
                MoneyAlarmLog.TruckerPayoutOverdueToken, MoneyAlarmLog.TruckerPayoutNewlyOverdueToken),
            (MoneyAlarmLog.ReleaseBlockedOverdue("e", "farmer", "r", 1), MoneyAlarmLog.ReleaseBlockedNewlyOverdue("e", "farmer", "r", 1),
                MoneyAlarmLog.ReleaseBlockedOverdueToken, MoneyAlarmLog.ReleaseBlockedNewlyOverdueToken),
            (MoneyAlarmLog.LedgerRowOverdue("e", "r", "sent", 1), MoneyAlarmLog.LedgerRowNewlyOverdue("e", "r", "sent", 1),
                MoneyAlarmLog.LedgerRowOverdueToken, MoneyAlarmLog.LedgerRowNewlyOverdueToken)
        };
        foreach (var (level, edge, levelToken, edgeToken) in pairs)
        {
            level.Should().StartWith(levelToken + " ").And.NotContain(edgeToken);
            edge.Should().StartWith(edgeToken + " ").And.NotContain(levelToken);
        }

        // A client id that spells every token is defanged.
        TokensIn(MoneyAlarmLog.TruckerPayoutNewlyOverdue($"escrow-order-{Hostile}", "blocked", 25))
            .Should().Equal("TRUCKER_PAYOUT_NEWLY_OVERDUE");
        TokensIn(MoneyAlarmLog.ReleaseBlockedNewlyOverdue($"escrow-order-{Hostile}", "trucker", "phone_unverified", 25))
            .Should().Equal("RELEASE_BLOCKED_NEWLY_OVERDUE");
        TokensIn(MoneyAlarmLog.LedgerRowNewlyOverdue($"escrow-order-{Hostile}", $"release#trucker#{Hostile}", "failed", 25))
            .Should().Equal("LEDGER_ROW_NEWLY_OVERDUE");
    }

    [Fact]
    public void TheFup466And467EdgeLines_HaveTheirLevelLinesFields_AndOnlyTheirOwnToken()
    {
        // FUP-466: the admin queue twin, with the optional escrowId of an order-less escrow.
        MoneyAlarmLog.AdminQueueNewlyOverdue("ord-1", "hold_cap", 30)
            .Should().Be("ADMIN_QUEUE_NEWLY_OVERDUE orderId=ord-1 reason=hold_cap ageHours=30");
        MoneyAlarmLog.AdminQueueNewlyOverdue(null, "no_order", -2, "escrow-init-1")
            .Should().Be("ADMIN_QUEUE_NEWLY_OVERDUE orderId=- reason=no_order ageHours=0 escrowId=escrow-init-1");
        // FUP-467: the wait twin, the level line's fields (whole days, or unknown).
        MoneyAlarmLog.DisputeVerdictWaitNewlyOverdue("escrow-order-ord-1", "release", TimeSpan.FromDays(8.6), "order:mismatch:in_transit")
            .Should().Be("DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE escrowId=escrow-order-ord-1 op=release ageDays=8 legs=order:mismatch:in-transit");
        MoneyAlarmLog.DisputeVerdictWaitNewlyOverdue("e-1", "refund", null, null)
            .Should().Be("DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE escrowId=e-1 op=refund ageDays=unknown legs=-");

        var pairs = new (string Level, string Edge, string LevelToken, string EdgeToken)[]
        {
            (MoneyAlarmLog.AdminQueueOverdue("o", "hold_cap", 1, "e"), MoneyAlarmLog.AdminQueueNewlyOverdue("o", "hold_cap", 1, "e"),
                MoneyAlarmLog.AdminQueueOverdueToken, MoneyAlarmLog.AdminQueueNewlyOverdueToken),
            (MoneyAlarmLog.DisputeVerdictWaitOverdue("e", "release", TimeSpan.FromDays(8), "l"),
                MoneyAlarmLog.DisputeVerdictWaitNewlyOverdue("e", "release", TimeSpan.FromDays(8), "l"),
                MoneyAlarmLog.DisputeVerdictWaitOverdueToken, MoneyAlarmLog.DisputeVerdictWaitNewlyOverdueToken)
        };
        foreach (var (level, edge, levelToken, edgeToken) in pairs)
        {
            level.Should().StartWith(levelToken + " ").And.NotContain(edgeToken);
            edge.Should().StartWith(edgeToken + " ").And.NotContain(levelToken);
            edge[(edgeToken.Length + 1)..].Should().Be(level[(levelToken.Length + 1)..]);
        }

        TokensIn(MoneyAlarmLog.AdminQueueNewlyOverdue(Hostile, "hold_cap", 25, $"escrow-{Hostile}"))
            .Should().Equal("ADMIN_QUEUE_NEWLY_OVERDUE");
        TokensIn(MoneyAlarmLog.DisputeVerdictWaitNewlyOverdue($"escrow-order-{Hostile}", "release", TimeSpan.FromDays(9), Hostile))
            .Should().Equal("DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE");
    }

    [Fact]
    public void QueueAlarmAfter_Is24Hours()
    {
        MoneyAlarmLog.QueueAlarmAfter.Should().Be(TimeSpan.FromHours(24));
    }

    [Theory]
    [InlineData("release_failed", true)]
    [InlineData("refund_failed", true)]
    [InlineData("trucker_release_failed", true)]
    [InlineData("release_blocked_kyc", false)]
    [InlineData("release", false)]
    [InlineData("trucker_release", false)]
    [InlineData("refund", false)]
    [InlineData("hold_failed", false)]
    [InlineData("complete", false)]
    [InlineData(null, false)]
    public void IsSettlementFailureAuditAction_CountsOnlyTheThreeFailureActions(string? action, bool expected)
    {
        MoneyAlarmLog.IsSettlementFailureAuditAction(action).Should().Be(expected);
    }
}
