using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 2): the two expiries of a request. A pending request
/// expires 7 days after it was made (<c>request_expired</c>); an accepted one closes 14 days after
/// the farmer accepted (<c>request_closed_unconfirmed</c>). Both are the system's. The 24 hour
/// unpaid cancel does not run.
/// </summary>
public class LiteOrderCronTests
{
    private static readonly DateTime Now = new(2026, 12, 20, 6, 0, 0, DateTimeKind.Utc);

    private readonly IOrderRepository _orders = Substitute.For<IOrderRepository>();
    private readonly ITransactionAuditRepository _audit = Substitute.For<ITransactionAuditRepository>();
    private readonly TestLambdaContext _context = new();
    private readonly Dictionary<string, List<Dictionary<string, object>>> _byStatus = new();
    private readonly Dictionary<string, Dictionary<string, object>> _written = new();
    private readonly Dictionary<string, string?> _cutoffs = new();

    public LiteOrderCronTests()
    {
        _orders.QueryByStatusForCronAsync(Arg.Any<string>(), Arg.Any<string?>()).Returns(call =>
        {
            var status = call.ArgAt<string>(0);
            var createdBefore = call.ArgAt<string?>(1);
            _cutoffs[status] = createdBefore;
            // As the index does: only rows created at or before the cutoff.
            return _byStatus.GetValueOrDefault(status, new())
                .Where(o => createdBefore == null || string.CompareOrdinal(o["createdAt"].ToString(), createdBefore) <= 0)
                .ToList();
        });
        _orders.UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>()).Returns(call =>
        {
            _written[call.ArgAt<string>(0)] = call.ArgAt<Dictionary<string, object>>(1);
            return AuthResult<Dictionary<string, object>>.Success(new Dictionary<string, object>());
        });
    }

    private OrderCronFunction Lite() => new(_orders, _audit) { PaymentsEnabled = false, LiteClock = () => Now };

    private static APIGatewayProxyRequest Run() => new() { HttpMethod = "POST", Body = "{\"action\":\"auto_cancel_expired\"}" };

    private void Request(string orderId, string status, TimeSpan createdAgo, TimeSpan? respondedAgo = null)
    {
        var order = new Dictionary<string, object>
        {
            { "orderId", orderId }, { "status", status }, { "version", "4" },
            { "createdAt", (Now - createdAgo).ToString("o") }
        };
        if (respondedAgo != null)
        {
            order["respondedAt"] = (Now - respondedAgo.Value).ToString("o");
        }

        if (!_byStatus.TryGetValue(status, out var list))
        {
            _byStatus[status] = list = new();
        }

        list.Add(order);
    }

    [Fact]
    public async Task APendingRequest_ExpiresAfter7Days()
    {
        Request("old", "created", TimeSpan.FromDays(7) + TimeSpan.FromMinutes(1));
        Request("young", "created", TimeSpan.FromDays(7) - TimeSpan.FromMinutes(1));

        var response = await Lite().FunctionHandler(Run(), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("\"expired\":\"1\"").And.Contain("\"cancelled\":\"1\"");
        _written.Keys.Should().BeEquivalentTo("old");
        _written["old"]["status"].Should().Be("cancelled");
        _written["old"]["cancelReason"].Should().Be("request_expired");
        _written["old"]["cancelledBy"].Should().Be("system");
        _written["old"]["cancelledAt"].Should().Be(Now.ToString("o"));
        await _orders.Received(1).UpdateAsync("old", Arg.Any<Dictionary<string, object>>(), 4);
        await _audit.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "order_cancelled" && e["fromState"].ToString() == "created"));
    }

    [Fact]
    public async Task AnAcceptedRequest_ClosesAfter14DaysFromTheAccept()
    {
        // Made 20 days ago: the clock is the farmer's accept, not the request's age.
        Request("unconfirmed", "accepted", TimeSpan.FromDays(20), TimeSpan.FromDays(14) + TimeSpan.FromMinutes(1));
        Request("recent-accept", "accepted", TimeSpan.FromDays(20), TimeSpan.FromDays(13));

        var response = await Lite().FunctionHandler(Run(), _context);

        response.Body.Should().Contain("\"closedUnconfirmed\":\"1\"");
        _written.Keys.Should().BeEquivalentTo("unconfirmed");
        _written["unconfirmed"]["status"].Should().Be("cancelled");
        _written["unconfirmed"]["cancelReason"].Should().Be("request_closed_unconfirmed");
        _written["unconfirmed"]["cancelledBy"].Should().Be("system");
    }

    [Fact]
    public async Task AnAcceptedRequestWithoutAnAcceptTime_CountsFromWhenItWasMade()
    {
        Request("legacy", "accepted", TimeSpan.FromDays(15));

        await Lite().FunctionHandler(Run(), _context);

        _written.Keys.Should().BeEquivalentTo("legacy");
    }

    [Fact]
    public async Task ARequestOneDayOld_IsNotCancelledForNotPaying()
    {
        // The full app cancels an unpaid order after 24 hours; a request has nothing to pay.
        Request("day-old", "created", TimeSpan.FromHours(25));
        Request("three-days", "created", TimeSpan.FromDays(3));

        var response = await Lite().FunctionHandler(Run(), _context);

        response.Body.Should().Contain("\"cancelled\":\"0\"").And.Contain("\"paymentFailed\":\"0\"");
        _written.Should().BeEmpty();
    }

    [Fact]
    public async Task OnlyRequestStatuses_AreRead()
    {
        await Lite().FunctionHandler(Run(), _context);

        _cutoffs.Keys.Should().BeEquivalentTo("created", "accepted");
        _cutoffs["created"].Should().Be((Now - TimeSpan.FromDays(7)).ToString("o"));
        _cutoffs["accepted"].Should().Be((Now - TimeSpan.FromDays(14)).ToString("o"));
    }

    [Fact]
    public async Task ARequestAnsweredInTheSameMoment_IsLeftAlone()
    {
        Request("raced", "created", TimeSpan.FromDays(8));
        _orders.UpdateAsync("raced", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>())
            .Returns(AuthResult<Dictionary<string, object>>.Failure(409, "ORDER_CONFLICT", "Version conflict."));

        var response = await Lite().FunctionHandler(Run(), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("\"cancelled\":\"0\"");
        await _audit.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Theory]
    [InlineData("paymentVerifiedAt", "2026-11-01T08:00:00Z")]
    [InlineData("telebirrTransId", "TX123")]
    [InlineData("cbeTransactionId", "FT123456")]
    public async Task AnAcceptedOrderOfTheFullAppThatHoldsMoney_IsNeverClosed(string mark, string value)
    {
        Request("legacy", "accepted", TimeSpan.FromDays(40), TimeSpan.FromDays(39));
        _byStatus["accepted"][0][mark] = value;
        Request("plain", "accepted", TimeSpan.FromDays(40), TimeSpan.FromDays(39));

        var response = await Lite().FunctionHandler(Run(), _context);

        response.Body.Should().Contain("\"cancelled\":\"1\"");
        _written.Should().ContainKey("plain").And.NotContainKey("legacy");
    }

    [Theory]
    [InlineData("reputation_daily")]
    [InlineData("reputation_unpark")]
    public async Task TheReputationJobsThatWriteEvents_DoNothingInLite(string action)
    {
        var response = await Lite().FunctionHandler(
            new APIGatewayProxyRequest { HttpMethod = "POST", Body = $"{{\"action\":\"{action}\"}}" }, _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"skipped\":\"payments_disabled\"");
        _orders.ReceivedCalls().Should().BeEmpty();
    }

    [Fact]
    public async Task InTheFullApp_TheUnpaidCancelStillRuns()
    {
        Request("day-old", "created", TimeSpan.FromHours(25));

        var response = await new OrderCronFunction(_orders, _audit).FunctionHandler(Run(), _context);

        response.Body.Should().Contain("\"cancelled\":\"1\"");
        _written["day-old"]["cancelReason"].ToString().Should().StartWith("Auto-cancelled: no payment");
        _written["day-old"].Should().NotContainKey("cancelledBy");
    }

    // ===== one request that cannot be cancelled does not stop the run =====

    [Fact]
    public async Task AWriteThatThrows_IsCounted_AndTheOtherRequestsAreStillExpired()
    {
        Request("first", "created", TimeSpan.FromDays(8));
        Request("broken", "created", TimeSpan.FromDays(8));
        Request("last", "created", TimeSpan.FromDays(8));
        Request("unconfirmed", "accepted", TimeSpan.FromDays(20), TimeSpan.FromDays(15));
        _orders.UpdateAsync("broken", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>())
            .Returns<AuthResult<Dictionary<string, object>>>(_ => throw new InvalidOperationException("+251911000001 throttled"));

        var response = await Lite().FunctionHandler(Run(), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"expired\":\"2\"").And.Contain("\"closedUnconfirmed\":\"1\"")
            .And.Contain("\"cancelled\":\"3\"").And.Contain("\"failed\":\"1\"");
        _written.Keys.Should().BeEquivalentTo("first", "last", "unconfirmed");
        var log = ((TestLambdaLogger)_context.Logger).Buffer.ToString();
        log.Should().Contain(OrderCronFunction.LiteExpiryFailedToken).And.Contain("[InvalidOperationException]");
        // The exception's text (it may quote a row) never reaches the log.
        log.Should().NotContain("+251911000001").And.NotContain("throttled");
    }

    [Fact]
    public async Task AStatusThatCannotBeRead_IsCounted_AndTheOtherStatusStillRuns()
    {
        Request("unconfirmed", "accepted", TimeSpan.FromDays(20), TimeSpan.FromDays(15));
        _orders.QueryByStatusForCronAsync("created", Arg.Any<string?>())
            .Returns<List<Dictionary<string, object>>>(_ => throw new InvalidOperationException("index unreachable"));

        var response = await Lite().FunctionHandler(Run(), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"closedUnconfirmed\":\"1\"").And.Contain("\"failed\":\"1\"");
        _written.Keys.Should().BeEquivalentTo("unconfirmed");
    }

    [Fact]
    public async Task ACleanRun_ReportsNoFailure()
    {
        Request("old", "created", TimeSpan.FromDays(8));

        var response = await Lite().FunctionHandler(Run(), _context);

        response.Body.Should().Contain("\"failed\":\"0\"");
    }

    // ===== 1.1.2: commitments are off in Lite whatever COMMITMENTS_ENABLED says =====

    [Fact]
    public void InLite_TheCommitmentWalkIsOff_WhateverTheVariableSays()
    {
        new OrderCronFunction(_orders, _audit) { PaymentsEnabled = false, CommitmentsEnabled = true }
            .CommitmentsEnabled.Should().BeFalse();
        new OrderCronFunction(_orders, _audit) { PaymentsEnabled = true, CommitmentsEnabled = true }
            .CommitmentsEnabled.Should().BeTrue();
        new OrderCronFunction(_orders, _audit) { PaymentsEnabled = true, CommitmentsEnabled = false }
            .CommitmentsEnabled.Should().BeFalse();
    }

    [Theory]
    [InlineData("commitment_deadlines")]
    [InlineData("deadline_repair")]
    public async Task InLite_TheCommitmentJobs_TouchNoOrder_EvenWithCommitmentsOn(string action)
    {
        var function = new OrderCronFunction(_orders, _audit) { PaymentsEnabled = false, CommitmentsEnabled = true };

        var response = await function.FunctionHandler(
            new APIGatewayProxyRequest { HttpMethod = "POST", Body = $"{{\"action\":\"{action}\"}}" }, _context);

        response.StatusCode.Should().Be(200, response.Body);
        _orders.ReceivedCalls().Should().BeEmpty();
    }
}
