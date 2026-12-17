using System.Text.Json;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// The buyer's cancel fee (order-lifecycle.md 2.36.0): who may cancel until when, what the buyer must have agreed to,
/// and the shares written with the cancel. Shares the setup of <see cref="SyncFunctionTransportCancelTests"/>.
/// The order: 22,750 crop, 300 transport, 1,137.50 commission, so 1 % is 227.50 + 3.00 + 11.38 = 241.88.
/// </summary>
public partial class SyncFunctionTransportCancelTests
{
    private static readonly CancelFeeShares TruckFee = new(227.50m, 3.00m, 11.38m);
    private static readonly CancelFeeShares SelfPickupFee = new(227.50m, 0m, 11.38m);

    /// <summary>An accepted order created under the fee, its ledger escrow, and a pickup days away.</summary>
    private void FeeOrder(bool selfPickup = false, string status = "accepted", string farmer = "accepted", string trucker = "accepted",
        TimeSpan? cancelUntil = null, string? activeDeliveryId = null)
    {
        _order = Order(status, version: 4, pickupDeadlineAt: status == "accepted" ? DateTime.UtcNow.AddDays(5) : null,
            selfPickup: selfPickup, activeDeliveryId: activeDeliveryId);
        _order[BuyerCancelFee.RateField] = 0.01m;
        _order[OrderCommitment.FarmerResponseField] = farmer;
        if (!selfPickup)
        {
            _order[OrderCommitment.TruckerResponseField] = trucker;
            _order[BuyerCancelFee.CancelUntilField] = OrderCommitment.Iso(DateTime.UtcNow + (cancelUntil ?? TimeSpan.FromDays(2)));
        }

        _escrow = Escrow();
        _escrow["farmerPayout"] = 22750m;
        _escrow["truckerPayout"] = selfPickup ? 0m : 300m;
        _escrow["commission"] = 1137.5m;
        _escrow["amount"] = selfPickup ? 23887.5m : 24187.5m;
        _escrow["truckerId"] = selfPickup ? "" : TruckerId;
        _escrow[LedgerEscrowFields.SettlementModel] = LedgerEscrowFields.ModelLedger;
        _escrow[LedgerEscrowFields.LegStatus] = EscrowLedgerBook.BirthLegs(22750m, selfPickup ? 0m : 300m, 1137.5m);
        _escrows.BuildRefundArm(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<bool>(), Arg.Any<CancelFeeShares?>())
            .Returns(call => Arm(call.ArgAt<string>(0), call.ArgAt<string>(2)));
    }

    private Task<JsonElement> CancelForFeeAsync(double? accepted, SyncFunction? function = null)
    {
        var data = new Dictionary<string, object> { { "status", "cancelled" }, { "version", 4 } };
        if (accepted != null)
        {
            data["cancelFeeAccepted"] = accepted.Value;
        }

        return SendAsync(BuyerId, data, function);
    }

    private void ArmedWith(CancelFeeShares? fee)
        => _escrows.Received(1).BuildRefundArm(EscrowId, Arg.Any<string>(), "order_buyer_cancelled", Arg.Any<string>(), Arg.Any<bool>(), fee);

    [Fact]
    public async Task Fee_TheBuyerCancelsAnAcceptedTruckOrder_EachPartyGetsItsShare()
    {
        FeeOrder();

        var result = await CancelForFeeAsync(241.88);

        result.GetProperty("status").GetString().Should().Be("success", result.GetRawText());
        _written!["status"].Should().Be("cancelled");
        _written["cancelReason"].Should().Be("buyer_cancelled");
        _written[OrderCommitment.CancelledByField].Should().Be("buyer");
        _written[OrderCommitment.FaultPartyField].Should().Be("buyer");
        _written["cancelFeeTotal"].Should().Be(241.88m);
        _written["cancelFeeFarmer"].Should().Be(227.50m);
        _written["cancelFeeTrucker"].Should().Be(3.00m);
        _written["cancelFeePlatform"].Should().Be(11.38m);
        _written.Should().NotContainKey("cancelFeeAccepted");
        ArmedWith(TruckFee);
        await _crops.Received(1).TryRestoreStockAsync(ListingId, OrderId, 5.0);
        _auditRows.Single(r => (string)r["action"] == "order_cancelled")["metadata"].ToString().Should().Contain("cancelFee=241.88");
    }

    [Fact]
    public async Task Fee_ASelfPickupOrder_HasNoTruckerShare()
    {
        FeeOrder(selfPickup: true);

        var result = await CancelForFeeAsync(238.88);

        result.GetProperty("status").GetString().Should().Be("success", result.GetRawText());
        _written!["cancelFeeTrucker"].Should().Be(0m);
        ArmedWith(SelfPickupFee);
    }

    [Fact]
    public async Task Fee_BeforeTheFarmerAccepted_TheCancelIsFree()
    {
        FeeOrder(status: "funded", farmer: "pending", trucker: "pending");

        var result = await CancelForFeeAsync(null);

        result.GetProperty("status").GetString().Should().Be("success", result.GetRawText());
        _written!["cancelReason"].Should().Be("buyer_cancelled");
        _written.Should().NotContainKey("cancelFeeTotal");
        ArmedWith(null);
    }

    [Fact]
    public async Task Fee_TheFarmerAcceptedAndTheTruckerHasNot_OnlyTheFarmerAndThePlatformGetAShare()
    {
        FeeOrder(status: "funded", trucker: "pending");

        var result = await CancelForFeeAsync(238.88);

        result.GetProperty("status").GetString().Should().Be("success", result.GetRawText());
        ArmedWith(SelfPickupFee);
    }

    [Theory]
    [InlineData(null)]
    [InlineData(0.0)]
    [InlineData(241.87)]
    [InlineData(238.88)]
    public async Task Fee_ABuyerWhoDidNotAgreeToThisFee_IsRefused_AndNothingIsWritten(double? accepted)
    {
        FeeOrder(activeDeliveryId: DeliveryId);

        var result = await CancelForFeeAsync(accepted);

        result.GetProperty("status").GetString().Should().Be("error");
        result.GetProperty("message").GetString().Should()
            .Be("ORDER_CANCEL_NOT_ALLOWED: cancel_fee_changed: The cancel fee is 241.88 ETB.");
        await NothingWritten();
    }

    [Fact]
    public async Task Fee_TheFarmerAcceptsWhileTheBuyerCancelsForFree_TheBuyerIsShownTheFeeFirst()
    {
        FeeOrder(status: "funded", farmer: "pending", trucker: "pending");
        CancelWriteReturns(_ =>
        {
            _order = new Dictionary<string, object>(_order) { ["version"] = "5", [OrderCommitment.FarmerResponseField] = "accepted" };
            return new OrderLinkedWriteResult(OrderLinkedWriteOutcome.OrderChanged);
        });

        var result = await CancelForFeeAsync(null);

        result.GetProperty("message").GetString().Should()
            .Be("ORDER_CANCEL_NOT_ALLOWED: cancel_fee_changed: The cancel fee is 238.88 ETB.");
        await _orders.Received(1).TryUpdateWithAsync(OrderId, Arg.Any<Dictionary<string, object>>(), Arg.Any<int>(),
            Arg.Any<string>(), Arg.Any<IReadOnlyList<TransactWriteItem>>());
    }

    [Theory]
    [InlineData("funded", "pending", "238.88")]
    [InlineData("accepted", "accepted", "241.88")]
    public async Task Fee_AFreeCancelSentLate_FromAPhoneThatWasOffline_IsToldTheFee_NotAConflict(string status, string trucker, string fee)
    {
        FeeOrder(status: status, trucker: trucker);
        _order["version"] = 6;

        var result = await CancelForFeeAsync(null);

        result.GetProperty("message").GetString().Should()
            .Be($"ORDER_CANCEL_NOT_ALLOWED: cancel_fee_changed: The cancel fee is {fee} ETB.");
        await NothingWritten();
    }

    [Fact]
    public async Task Fee_AnOlderCopyWithTheSameFee_IsAConflict()
    {
        FeeOrder();
        _order["version"] = 6;

        var result = await CancelForFeeAsync(241.88);

        result.GetProperty("status").GetString().Should().Be("conflict");
        await NothingWritten();
    }

    [Fact]
    public async Task Fee_ASelfPickupStartedWhileTheBuyerCancels_IsRefused()
    {
        FeeOrder(selfPickup: true);
        CancelWriteReturns(_ =>
        {
            _order = new Dictionary<string, object>(_order) { ["version"] = "5", ["activeDeliveryId"] = DeliveryId };
            return new OrderLinkedWriteResult(OrderLinkedWriteOutcome.OrderChanged);
        });

        var result = await CancelForFeeAsync(238.88);

        result.GetProperty("message").GetString().Should()
            .Be("ORDER_CANCEL_NOT_ALLOWED: pickup_started: The pickup was already started. Contact support.");
        await _orders.Received(1).TryUpdateWithAsync(OrderId, Arg.Any<Dictionary<string, object>>(), Arg.Any<int>(),
            Arg.Any<string>(), Arg.Any<IReadOnlyList<TransactWriteItem>>());
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task Fee_ATruckOrderCloseToItsTrip_OrWithNoStoredLimit_CannotBeCancelled(bool stamped)
    {
        FeeOrder(cancelUntil: TimeSpan.FromMinutes(-1));
        if (!stamped)
        {
            _order.Remove(BuyerCancelFee.CancelUntilField);
        }

        var result = await CancelForFeeAsync(241.88);

        result.GetProperty("message").GetString().Should()
            .Be("ORDER_CANCEL_NOT_ALLOWED: trip_leaves_soon: The trip leaves soon, so the order can no longer be cancelled. Contact support.");
        await NothingWritten();
    }

    [Fact]
    public async Task Fee_ASelfPickupThatWasStarted_CannotBeCancelledBeforeItsDeadline()
    {
        // The buyer makes the handoff scan on their own phone: it may wait there while the buyer cancels on another.
        FeeOrder(selfPickup: true, activeDeliveryId: DeliveryId);

        var result = await CancelForFeeAsync(238.88);

        result.GetProperty("message").GetString().Should()
            .Be("ORDER_CANCEL_NOT_ALLOWED: pickup_started: The pickup was already started. Contact support.");
        await NothingWritten();
    }

    [Fact]
    public async Task Fee_ASelfPickupPastItsDeadline_StillCostsTheFee()
    {
        FeeOrder(selfPickup: true, activeDeliveryId: DeliveryId);
        _order["pickupDeadlineAt"] = DateTime.UtcNow.AddHours(-1).ToString("o");

        var result = await CancelForFeeAsync(238.88);

        result.GetProperty("status").GetString().Should().Be("success", result.GetRawText());
        _written!["cancelReason"].Should().Be("buyer_cancelled");
        ArmedWith(SelfPickupFee);
    }

    [Fact]
    public async Task Fee_ATruckNobodySentByTheDeadline_IsTheTransportsFault_AndFree()
    {
        FeeOrder(cancelUntil: TimeSpan.FromDays(-3));
        _order["pickupDeadlineAt"] = DateTime.UtcNow.AddHours(-1).ToString("o");

        var result = await CancelForFeeAsync(null);

        result.GetProperty("status").GetString().Should().Be("success", result.GetRawText());
        _written!["cancelReason"].Should().Be("transport_failed_buyer_cancelled");
        _written.Should().NotContainKey("cancelFeeTotal");
        await _escrows.Received(1).GetByIdAsync(EscrowId, true);
        _escrows.DidNotReceive().BuildRefundArm(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(),
            Arg.Any<bool>(), Arg.Is<CancelFeeShares?>(f => f != null));
    }

    [Fact]
    public async Task Fee_AnOrderFromBeforeTheFee_KeepsTheOldRule()
    {
        FeeOrder();
        _order.Remove(BuyerCancelFee.RateField);

        var result = await CancelForFeeAsync(241.88);

        result.GetProperty("message").GetString().Should().StartWith("ORDER_CANCEL_NOT_ALLOWED: The crops can still be collected until");
        await NothingWritten();
    }

    [Fact]
    public async Task Fee_AnEscrowThatCannotPayTheShares_RefusesTheCancel()
    {
        FeeOrder();
        _escrow!.Remove(LedgerEscrowFields.SettlementModel);

        var result = await CancelForFeeAsync(241.88);

        result.GetProperty("message").GetString().Should()
            .Be("ORDER_CANCEL_NOT_ALLOWED: This order cannot be cancelled in the app. Contact support.");
        await NothingWritten();
    }

    [Fact]
    public async Task Fee_TheBuyerCannotWriteTheFeeFieldsThemselves()
    {
        FeeOrder();

        var result = await SendAsync(BuyerId, new Dictionary<string, object>
        {
            { "status", "cancelled" }, { "version", 4 }, { "cancelFeeAccepted", 241.88 },
            { "cancelFeeTotal", 0.01 }, { "cancelFeeFarmer", 0.01 }, { "cancelFeeRate", 0.0 }
        });

        result.GetProperty("status").GetString().Should().Be("success", result.GetRawText());
        _written!["cancelFeeTotal"].Should().Be(241.88m);
        _written.Should().NotContainKey("cancelFeeRate");
    }

    [Fact]
    public async Task Fee_ACancelAfterContactOpened_IsStillASignal_AndCountsAsARepeat()
    {
        FeeOrder();
        BuyerOrders(EarlierCancel("ord-early-1", o => o["cancelReason"] = "buyer_cancelled"), EarlierCancel("ord-early-2"));

        await CancelForFeeAsync(241.88, MakeFunctionWithPatterns());

        await _fraud.Received(1).RecordFraudSignalAsync(
            BuyerId, "CONTACT_THEN_TRANSPORT_CANCEL", OrderId, "order", Arg.Is<string?>(d => d != null && d.Contains("against the cancel fee")));
        await _fraud.Received(1).RecordFraudSignalAsync(
            BuyerId, "TRANSPORT_CANCEL_REPEAT", OrderId, "order", Arg.Is<string?>(d => d != null && d.Contains("cancelled 3 orders")));
    }
}
