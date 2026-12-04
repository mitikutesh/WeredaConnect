using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Data;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// FUP-32: a dispute that freezes the escrow after the transport cancel's checks. The order
/// cancel and the refund arm are one transaction, so the cancel is refused instead of leaving a
/// cancelled order over frozen money, and nothing that follows a cancel runs. Shares the setup of
/// <see cref="SyncFunctionTransportCancelTests"/>.
/// </summary>
public partial class SyncFunctionTransportCancelTests
{
    [Fact]
    public async Task Race_DisputeFrozeTheEscrowAfterTheCheck_RefusesTheCancel_AndNothingAfterItRuns()
    {
        CancelWriteReturns(_ =>
        {
            _escrow = Escrow(status: "disputed");
            return new OrderLinkedWriteResult(OrderLinkedWriteOutcome.LinkedItemRefused);
        });

        var result = await CancelAsync(BuyerId, function: MakeFunctionWithFraud());

        // FUP-180: the escrow is read again for the reason.
        result.GetProperty("status").GetString().Should().Be("error");
        result.GetProperty("message").GetString().Should()
            .Be("ORDER_CANCEL_NOT_ALLOWED: payment_disputed: The payment is being settled or reviewed.");
        // One attempt: an escrow refusal is not retried like a version conflict.
        await _orders.Received(1).TryUpdateWithAsync(OrderId, Arg.Any<Dictionary<string, object>>(), 4, "accepted",
            Arg.Any<IReadOnlyList<TransactWriteItem>>());
        // The pending delivery was cancelled before the write, as on every refusal after it.
        await _deliveries.Received(1).TryCancelPendingAsync(DeliveryId);
        await _orders.DidNotReceive().ReleaseDeliverySlotAsync(Arg.Any<string>(), Arg.Any<string>());
        await _crops.DidNotReceive().TryRestoreStockAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<double>());
        await _escrows.DidNotReceive().UpdateStatusAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(),
            Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
        await _escrowAudit.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
        await _fraud.DidNotReceive().RecordFraudSignalAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<string>(), Arg.Any<string?>());
        _auditRows.Select(r => (string)r["action"]).Should().Equal("delivery_cancelled");
        Logs.Should().Contain("refused: its escrow changed after the check").And.NotContain("refund scheduled");
    }

    [Fact]
    public async Task Race_DisputeFrozeTheEscrowDuringAVersionRetry_RefusesTheCancel()
    {
        var calls = 0;
        CancelWriteReturns(_ =>
        {
            if (++calls == 1)
            {
                _order = new Dictionary<string, object>(_order) { ["version"] = "5" };
                return new OrderLinkedWriteResult(OrderLinkedWriteOutcome.OrderChanged);
            }

            _escrow = Escrow(status: "disputed");
            return new OrderLinkedWriteResult(OrderLinkedWriteOutcome.LinkedItemRefused);
        });

        var result = await CancelAsync(BuyerId);

        result.GetProperty("message").GetString().Should()
            .Be("ORDER_CANCEL_NOT_ALLOWED: payment_disputed: The payment is being settled or reviewed.");
        await _orders.Received(1).TryUpdateWithAsync(OrderId, Arg.Any<Dictionary<string, object>>(), 5, "accepted",
            Arg.Any<IReadOnlyList<TransactWriteItem>>());
        await _orders.DidNotReceive().ReleaseDeliverySlotAsync(Arg.Any<string>(), Arg.Any<string>());
    }

    [Theory]
    [InlineData("held", null, "payment_held")]
    [InlineData("escrowed", "settlementLock", "payment_settling")]
    [InlineData("escrowed", "manualPayout", "payment_settling")]
    public async Task Race_TheEscrowChangedAfterTheCheck_TheRefusalNamesWhatItIsNow(
        string status, string? marker, string reason)
    {
        CancelWriteReturns(_ =>
        {
            _escrow = marker == null ? Escrow(status: status) : Escrow(status: status, extra: (marker, "open"));
            return new OrderLinkedWriteResult(OrderLinkedWriteOutcome.LinkedItemRefused);
        });

        var result = await CancelAsync(BuyerId);

        result.GetProperty("message").GetString().Should()
            .Be($"ORDER_CANCEL_NOT_ALLOWED: {reason}: The payment is being settled or reviewed.");
        await _orders.DidNotReceive().ReleaseDeliverySlotAsync(Arg.Any<string>(), Arg.Any<string>());
    }

    [Fact]
    public async Task Race_TheEscrowIsAPlainHoldAgainWhenReadAgain_RefusesWithTheSentenceAlone()
    {
        // A lock taken and dropped between the transaction and the read: no reason to name, so the
        // 1.49.0 answer goes out as it was (clients read its phrase).
        CancelWriteReturns(_ => new OrderLinkedWriteResult(OrderLinkedWriteOutcome.LinkedItemRefused));

        var result = await CancelAsync(BuyerId);

        result.GetProperty("message").GetString().Should().Be("ORDER_CANCEL_NOT_ALLOWED: The payment is being settled or reviewed.");
        await _orders.DidNotReceive().ReleaseDeliverySlotAsync(Arg.Any<string>(), Arg.Any<string>());
    }

    [Fact]
    public async Task Race_TheEscrowCannotBeReadAgain_RefusesWithTheSentenceAlone_AndWritesNothingMore()
    {
        CancelWriteReturns(_ =>
        {
            _escrows.GetByIdAsync(EscrowId, true).ThrowsAsync(new ProvisionedThroughputExceededException("slow down"));
            return new OrderLinkedWriteResult(OrderLinkedWriteOutcome.LinkedItemRefused);
        });

        var result = await CancelAsync(BuyerId);

        result.GetProperty("status").GetString().Should().Be("error");
        result.GetProperty("message").GetString().Should().Be("ORDER_CANCEL_NOT_ALLOWED: The payment is being settled or reviewed.");
        Logs.Should().Contain("could not be read again");
        await _orders.DidNotReceive().ReleaseDeliverySlotAsync(Arg.Any<string>(), Arg.Any<string>());
        await _escrowAudit.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task Race_TransactionCancelledByAConflict_IsTransient_AndNothingAfterItRuns()
    {
        _orders.TryUpdateWithAsync(OrderId, Arg.Any<Dictionary<string, object>>(), Arg.Any<int>(), Arg.Any<string>(),
                Arg.Any<IReadOnlyList<TransactWriteItem>>())
            .ThrowsAsync(new TransactionCanceledException("Transaction cancelled")
            {
                CancellationReasons = new List<CancellationReason>
            {
                new() { Code = "TransactionConflict" }, new() { Code = "None" }
            }
            });

        var result = await CancelAsync(BuyerId);

        result.GetProperty("status").GetString().Should().Be("error");
        result.GetProperty("message").GetString().Should().Be("The order's order could not be read. Please try again later.");
        await _orders.DidNotReceive().ReleaseDeliverySlotAsync(Arg.Any<string>(), Arg.Any<string>());
        await _crops.DidNotReceive().TryRestoreStockAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<double>());
        _auditRows.Select(r => (string)r["action"]).Should().NotContain("order_cancelled");
    }

    [Fact]
    public async Task Race_OrderGoneAtTheWrite_IsTransient()
    {
        CancelWriteReturns(_ => new OrderLinkedWriteResult(OrderLinkedWriteOutcome.OrderNotFound));

        var result = await CancelAsync(BuyerId);

        result.GetProperty("message").GetString().Should().Be("The order could not be cancelled right now. Please try again later.");
        await _orders.Received(1).TryUpdateWithAsync(OrderId, Arg.Any<Dictionary<string, object>>(), Arg.Any<int>(),
            Arg.Any<string>(), Arg.Any<IReadOnlyList<TransactWriteItem>>());
    }
}
