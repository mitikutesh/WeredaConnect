using Amazon.Lambda.TestUtilities;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Services;

/// <summary>
/// ESC-01: the shared funding path for mock and live order payments.
/// </summary>
public class OrderFundingServiceTests
{
    private const string OrderId = "00000000-0000-0000-0000-00000000000b";

    private readonly IOrderRepository _orderRepo = Substitute.For<IOrderRepository>();
    private readonly ICropRepository _cropRepo = Substitute.For<ICropRepository>();
    private readonly TestLambdaContext _context = new();
    private readonly OrderFundingService _sut;

    public OrderFundingServiceTests()
    {
        _sut = new OrderFundingService(_orderRepo, _cropRepo, escrowService: null);
    }

    private static Dictionary<string, object> FundedOrder(object quantityKg) => new()
    {
        { "orderId", OrderId }, { "listingId", "listing-1" }, { "quantity", quantityKg }, { "status", "funded" }
    };

    private string Logs => ((TestLambdaLogger)_context.Logger).Buffer.ToString();

    [Fact]
    public async Task DecrementStock_TakesTheOrderQuantityInQuintals()
    {
        _cropRepo.TryDecrementStockAsync("listing-1", OrderId, 5.0).Returns(StockDecrementResult.Decremented);

        var actual = await _sut.DecrementStockAsync(FundedOrder("500"), _context);

        Assert.Equal(StockDecrementResult.Decremented, actual);
        await _cropRepo.Received(1).TryDecrementStockAsync("listing-1", OrderId, 5.0);
    }

    [Theory]
    [InlineData(StockDecrementResult.Failed)]
    [InlineData(StockDecrementResult.ListingNotFound)]
    public async Task DecrementStock_Failure_LogsTheAlarmToken(StockDecrementResult result)
    {
        _cropRepo.TryDecrementStockAsync("listing-1", OrderId, 5.0).Returns(result);

        var actual = await _sut.DecrementStockAsync(FundedOrder(500.0), _context);

        Assert.Equal(result, actual);
        Assert.Contains("ORDER_STOCK_DECREMENT_FAILED", Logs);
    }

    [Fact]
    public async Task DecrementStock_RepositoryThrows_ReportsFailedWithoutThrowing()
    {
        _cropRepo.TryDecrementStockAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<double>())
            .Returns<StockDecrementResult>(_ => throw new InvalidOperationException("dynamo down"));

        var actual = await _sut.DecrementStockAsync(FundedOrder("500"), _context);

        Assert.Equal(StockDecrementResult.Failed, actual);
        Assert.Contains("ORDER_STOCK_DECREMENT_FAILED", Logs);
    }

    [Fact]
    public async Task DecrementStock_OrderWithoutListingOrQuantity_DoesNothing()
    {
        var actual = await _sut.DecrementStockAsync(
            new Dictionary<string, object> { { "orderId", OrderId }, { "quantity", "0" } }, _context);

        Assert.Null(actual);
        await _cropRepo.DidNotReceive().TryDecrementStockAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<double>());
    }

    [Fact]
    public async Task TryFundFromPayment_RecordsTheTelebirrReferences()
    {
        await _sut.TryFundFromPaymentAsync(OrderId, "WCO1", "TB-1", "TXN-1");

        await _orderRepo.Received(1).TryMarkFundedAsync(OrderId, Arg.Is<Dictionary<string, object>>(f =>
            (string)f[OrderFundingService.MerchOrderIdField] == "WCO1"
            && (string)f[OrderFundingService.PaymentOrderIdField] == "TB-1"
            && (string)f[OrderFundingService.TransIdField] == "TXN-1"
            && f.ContainsKey("paymentVerifiedAt")
            && !f.ContainsKey("status")));
    }

    [Fact]
    public async Task TryFundFromPayment_WithoutTransId_OmitsIt()
    {
        await _sut.TryFundFromPaymentAsync(OrderId, "WCO1", "TB-1", null);

        await _orderRepo.Received(1).TryMarkFundedAsync(OrderId, Arg.Is<Dictionary<string, object>>(f =>
            !f.ContainsKey(OrderFundingService.TransIdField)));
    }

    [Fact]
    public async Task EnsureFundedSideEffects_WithoutEscrowService_StillTakesTheStock()
    {
        _cropRepo.TryDecrementStockAsync("listing-1", OrderId, 5.0).Returns(StockDecrementResult.Decremented);

        var actual = await _sut.EnsureFundedSideEffectsAsync(FundedOrder("500"), "system", null, _context);

        Assert.Equal(StockDecrementResult.Decremented, actual.Stock);
        Assert.False(actual.EscrowCreated);
        Assert.Null(actual.Trip);
    }

    // ===== ESC-15: commitment stamps and the trip booking =====

    private readonly ITripRepository _tripRepo = Substitute.For<ITripRepository>();

    private OrderFundingService Committing(bool enabled = true)
        => new(_orderRepo, _cropRepo, escrowService: null, tripRepo: _tripRepo, commitmentsEnabled: enabled);

    private static Dictionary<string, object> TripOrder(string status = "funded") => new()
    {
        { "orderId", OrderId }, { "listingId", "listing-1" }, { "quantity", "500" }, { "status", status },
        { "tripId", "trip-1" }, { "truckerId", "trucker-1" }
    };

    [Fact]
    public async Task FundingStamps_AskTheFarmer_BoundedByTheTripDeparture()
    {
        var departure = DateTime.UtcNow.AddHours(20);
        _tripRepo.GetByIdAsync("trip-1").Returns(new Dictionary<string, object> { { "departureDate", departure.ToString("o") } });

        var stamps = await Committing().FundingStampsAsync(TripOrder(), DateTime.UtcNow);

        Assert.Equal(OrderCommitment.Response.Pending, stamps[OrderCommitment.FarmerResponseField]);
        Assert.Equal(OrderCommitment.Response.NotAsked, stamps[OrderCommitment.TruckerResponseField]);
        var deadline = DateTime.Parse((string)stamps[OrderCommitment.FarmerDeadlineAtField], null,
            System.Globalization.DateTimeStyles.AdjustToUniversal);
        Assert.True(Math.Abs((deadline - departure.AddHours(-12)).TotalSeconds) < 5);
    }

    // ===== order-lifecycle 2.36.0: the buyer's cancel fee =====

    private static Dictionary<string, object> FeeOrder()
    {
        var order = TripOrder();
        order["buyerId"] = "buyer-1";
        order[BuyerCancelFee.RateField] = "0.01";
        return order;
    }

    private static Dictionary<string, object> PastOrder(int daysAgo, string status, string reason) => new()
    {
        { "orderId", $"past-{daysAgo}" }, { "status", status }, { "cancelReason", reason },
        { "createdAt", OrderCommitment.Iso(DateTime.UtcNow.AddDays(-daysAgo)) }
    };

    private void PastOrders(params Dictionary<string, object>[] orders)
        => _orderRepo.QueryOrdersAsync(buyerId: "buyer-1", limit: Arg.Any<int>())
            .ReturnsForAnyArgs((orders.ToList(), (Dictionary<string, Amazon.DynamoDBv2.Model.AttributeValue>?)null));

    [Fact]
    public async Task FundingStamps_CancelFee_TheBuyerMayCancelUntilADayBeforeTheTrip()
    {
        var departure = DateTime.UtcNow.AddDays(4);
        _tripRepo.GetByIdAsync("trip-1").Returns(new Dictionary<string, object> { { "departureDate", departure.ToString("o") } });
        PastOrders();

        var stamps = await Committing().FundingStampsAsync(FeeOrder(), DateTime.UtcNow);

        Assert.Equal(OrderCommitment.Iso(departure.AddHours(-24)), stamps[BuyerCancelFee.CancelUntilField]);
        Assert.Equal(0, stamps[BuyerCancelFee.RecentCancelsField]);
    }

    [Fact]
    public async Task FundingStamps_CancelFee_CountsTheOrdersThisBuyerCancelledIn90Days()
    {
        PastOrders(
            PastOrder(1, "cancelled", BuyerCancelFee.CancelReason),
            PastOrder(2, "cancelled", PickupJudgement.BuyerNoShowReason),
            PastOrder(3, "cancelled", PickupDeadline.CancelReason),
            PastOrder(4, "settled", ""),
            PastOrder(91, "cancelled", BuyerCancelFee.CancelReason));

        var stamps = await Committing().FundingStampsAsync(FeeOrder(), DateTime.UtcNow);

        Assert.Equal(2, stamps[BuyerCancelFee.RecentCancelsField]);
        Assert.False(stamps.ContainsKey(BuyerCancelFee.CancelUntilField), "a trip that was not found leaves no time to cancel");
    }

    [Fact]
    public async Task FundingStamps_CancelFee_AsksForNoMoreThanOnePageHolds_AndReadsOn()
    {
        var next = new Dictionary<string, Amazon.DynamoDBv2.Model.AttributeValue> { ["orderId"] = new() { S = "past-1" } };
        var limits = new List<int>();
        _orderRepo.QueryOrdersAsync(buyerId: "buyer-1").ReturnsForAnyArgs(call =>
        {
            limits.Add(call.ArgAt<int>(5));
            return call.ArgAt<Dictionary<string, Amazon.DynamoDBv2.Model.AttributeValue>?>(6) == null
                ? (new List<Dictionary<string, object>> { PastOrder(1, "settled", "") }, next)
                : (new List<Dictionary<string, object>> { PastOrder(2, "cancelled", BuyerCancelFee.CancelReason) }, null);
        });

        var stamps = await Committing().FundingStampsAsync(FeeOrder(), DateTime.UtcNow);

        Assert.Equal(1, stamps[BuyerCancelFee.RecentCancelsField]);
        // QueryOrdersAsync falls back to 20 rows when it is asked for more than 50.
        Assert.Equal(new[] { 50, 50 }, limits);
    }

    [Fact]
    public async Task FundingStamps_CancelFee_AnUnreadableHistory_StillFundsTheOrder()
    {
        _orderRepo.QueryOrdersAsync(buyerId: "buyer-1")
            .ReturnsForAnyArgs<(List<Dictionary<string, object>>, Dictionary<string, Amazon.DynamoDBv2.Model.AttributeValue>?)>(
                _ => throw new InvalidOperationException("dynamo down"));

        var stamps = await Committing().FundingStampsAsync(FeeOrder(), DateTime.UtcNow);

        Assert.Equal(OrderCommitment.Response.Pending, stamps[OrderCommitment.FarmerResponseField]);
        Assert.False(stamps.ContainsKey(BuyerCancelFee.RecentCancelsField));
    }

    [Fact]
    public async Task FundingStamps_AnOrderWithoutTheFee_ReadsNoHistory()
    {
        var order = FeeOrder();
        order.Remove(BuyerCancelFee.RateField);

        var stamps = await Committing().FundingStampsAsync(order, DateTime.UtcNow);

        Assert.DoesNotContain(stamps.Keys, BuyerCancelFee.ServerOnlyFields.Contains);
        await _orderRepo.DidNotReceiveWithAnyArgs().QueryOrdersAsync();
    }

    [Fact]
    public async Task FundingStamps_FlagOff_AreEmpty()
    {
        var stamps = await Committing(enabled: false).FundingStampsAsync(TripOrder(), DateTime.UtcNow);

        Assert.Empty(stamps);
        await _tripRepo.DidNotReceive().GetByIdAsync(Arg.Any<string>());
    }

    [Fact]
    public async Task NoFlagGiven_FollowsTheEnvironmentFlag()
    {
        // The webhook Lambda builds the service without a flag: it must follow COMMITMENTS_ENABLED
        // (off in this test process), never a hard-coded value, or mock and live funding drift apart.
        var service = new OrderFundingService(_orderRepo, _cropRepo, escrowService: null, tripRepo: _tripRepo);

        var stamps = await service.FundingStampsAsync(TripOrder(), DateTime.UtcNow);

        Assert.Equal(OrderCommitment.IsEnabled, stamps.Count > 0);
    }

    [Fact]
    public async Task TryFundFromPayment_CarriesTheStamps()
    {
        _orderRepo.GetByIdAsync(OrderId, true).Returns(TripOrder("payment_submitted"));

        await Committing().TryFundFromPaymentAsync(OrderId, "WCO1", "TB-1", null);

        await _orderRepo.Received(1).TryMarkFundedAsync(OrderId, Arg.Is<Dictionary<string, object>>(f =>
            (string)f[OrderCommitment.FarmerResponseField] == OrderCommitment.Response.Pending
            && (string)f[OrderCommitment.TruckerResponseField] == OrderCommitment.Response.NotAsked
            && (string)f[OrderCommitment.FulfillmentField] == OrderCommitment.Fulfillment.Trucker));
    }

    [Fact]
    public async Task EnsureFundedSideEffects_ReservesTheTripCapacity()
    {
        _tripRepo.TryReserveCapacityAsync("trip-1", OrderId, 5.0).Returns(new TripReserveResult(TripReserveOutcome.Reserved, 95));

        var actual = await Committing().EnsureFundedSideEffectsAsync(TripOrder(), "system", null, _context);

        Assert.Equal(TripReserveOutcome.Reserved, actual.Trip);
        await _orderRepo.DidNotReceive().TryAdvanceStatusAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Theory]
    [InlineData(TripReserveOutcome.Full, OrderCommitment.TransportFailure.TripFull, OrderCommitment.Response.FailedCapacity)]
    [InlineData(TripReserveOutcome.Unavailable, OrderCommitment.TransportFailure.TripCancelled, OrderCommitment.Response.Cancelled)]
    [InlineData(TripReserveOutcome.NotFound, OrderCommitment.TransportFailure.TripCancelled, OrderCommitment.Response.Cancelled)]
    public async Task EnsureFundedSideEffects_TripCannotCarryTheOrder_ParksItWithTheBuyer(
        TripReserveOutcome outcome, string failure, string truckerResponse)
    {
        _tripRepo.TryReserveCapacityAsync("trip-1", OrderId, 5.0).Returns(new TripReserveResult(outcome, 0));

        await Committing().EnsureFundedSideEffectsAsync(TripOrder(), "system", null, _context);

        await _orderRepo.Received(1).TryAdvanceStatusAsync(OrderId, "funded", OrderCommitment.AwaitingTransportStatus,
            Arg.Is<Dictionary<string, object>>(f =>
                (string)f[OrderCommitment.TransportFailureField] == failure
                && (string)f[OrderCommitment.TruckerResponseField] == truckerResponse
                && f.ContainsKey(OrderCommitment.BuyerChoiceDeadlineAtField)
                && !f.ContainsKey("status")));
    }

    [Fact]
    public async Task EnsureFundedSideEffects_ReservationThrows_LeavesTheOrderFunded_AndAlarms()
    {
        _tripRepo.TryReserveCapacityAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<double>())
            .Returns<TripReserveResult>(_ => throw new InvalidOperationException("dynamo down"));

        var actual = await Committing().EnsureFundedSideEffectsAsync(TripOrder(), "system", null, _context);

        Assert.Null(actual.Trip);
        Assert.Contains("ORDER_TRIP_RESERVE_FAILED", Logs);
        await _orderRepo.DidNotReceive().TryAdvanceStatusAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task EnsureFundedSideEffects_SelfPickup_ReservesNothing()
    {
        var actual = await Committing().EnsureFundedSideEffectsAsync(FundedOrder("500"), "system", null, _context);

        Assert.Null(actual.Trip);
        await _tripRepo.DidNotReceive().TryReserveCapacityAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<double>());
    }
}
