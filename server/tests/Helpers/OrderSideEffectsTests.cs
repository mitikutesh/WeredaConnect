using Amazon.DynamoDBv2;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Helpers;

/// <summary>
/// FUP-125: the shared side effects of an order write that ends the order or takes it off its trip
/// (the sync handler and the order cron's commitment deadlines both call them): the listing's stock
/// back, the refund armed, the trip's booking back. Each reads the order row, is a no-op without what
/// it needs, and never throws.
/// </summary>
public class OrderSideEffectsTests
{
    private readonly ICropRepository _crops = Substitute.For<ICropRepository>();
    private readonly ITripRepository _trips = Substitute.For<ITripRepository>();
    private readonly IEscrowRepository _escrows = Substitute.For<IEscrowRepository>();
    private readonly TestLambdaContext _context = new();

    private string Logs => ((TestLambdaLogger)_context.Logger).Buffer.ToString();

    /// <summary>A 500 kg trip order on listing-1, as DynamoDB returns it (numbers as text).</summary>
    private static Dictionary<string, object> Order(params (string Key, object? Value)[] fields)
    {
        var row = new Dictionary<string, object>
        {
            { "orderId", "ord-1" }, { "listingId", "listing-1" }, { "tripId", "trip-1" }, { "quantity", "500" }
        };
        foreach (var (key, value) in fields)
        {
            if (value == null)
            {
                row.Remove(key);
            }
            else
            {
                row[key] = value;
            }
        }

        return row;
    }

    private EscrowService Escrow()
        => new(_escrows, Substitute.For<IEscrowAuditRepository>(), idempotencyRepo: null, telebirrGateway: null);

    // ===== Listing stock =====

    [Fact]
    public async Task RestoreListingStock_GivesTheOrdersQuintalsBack()
    {
        _crops.TryRestoreStockAsync("listing-1", "ord-1", 5.0).Returns(true);

        await OrderSideEffects.RestoreListingStockAsync(_crops, Order(), _context);

        await _crops.Received(1).TryRestoreStockAsync("listing-1", "ord-1", 5.0);
        Logs.Should().Contain("Listing listing-1: +5 quintals restored (order ord-1 ended)");
    }

    [Fact]
    public async Task RestoreListingStock_ReadsANumberQuantity()
    {
        await OrderSideEffects.RestoreListingStockAsync(_crops, Order(("quantity", 250.0)), _context);

        await _crops.Received(1).TryRestoreStockAsync("listing-1", "ord-1", 2.5);
    }

    [Theory]
    [InlineData("listingId")]
    [InlineData("orderId")]
    [InlineData("quantity")]
    public async Task RestoreListingStock_WithoutWhatItNeeds_DoesNothing(string missing)
    {
        await OrderSideEffects.RestoreListingStockAsync(_crops, Order((missing, null)), _context);
        await OrderSideEffects.RestoreListingStockAsync(null, Order(), _context);

        await _crops.DidNotReceiveWithAnyArgs().TryRestoreStockAsync(default!, default!, default);
    }

    [Fact]
    public async Task RestoreListingStock_AFailure_IsLoggedAndNeverThrown()
    {
        _crops.TryRestoreStockAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<double>())
            .ThrowsAsync(new AmazonDynamoDBException("throttled"));

        var act = () => OrderSideEffects.RestoreListingStockAsync(_crops, Order(), _context);

        await act.Should().NotThrowAsync();
        Logs.Should().Contain("Listing stock restore for order ord-1 failed: [AmazonDynamoDBException]");
    }

    // ===== Refund =====

    [Fact]
    public async Task ScheduleRefund_WithoutAnEscrowService_DoesNothing()
    {
        await OrderSideEffects.ScheduleRefundAsync(null, "ord-1", "order_cancelled", AuditContext.ForSystem(), _context);

        Logs.Should().BeEmpty();
    }

    [Fact]
    public async Task ScheduleRefund_NoEscrow_LogsThatNothingWasRefundable()
    {
        _escrows.QueryByOrderIdAsync(Arg.Any<string>(), Arg.Any<int>()).Returns(new List<Dictionary<string, object>>());

        await OrderSideEffects.ScheduleRefundAsync(Escrow(), "ord-1", "order_rejected", null, _context);

        Logs.Should().Contain("No refundable order escrow for orderId=ord-1 (order_rejected)");
        Logs.Should().NotContain("ORDER_ESCROW_REFUND_SCHEDULE_FAILED");
    }

    [Fact]
    public async Task ScheduleRefund_AFailure_LogsTheAlarmedToken_AndIsNeverThrown()
    {
        _escrows.QueryByOrderIdAsync(Arg.Any<string>(), Arg.Any<int>())
            .ThrowsAsync(new AmazonDynamoDBException("throttled"));

        var act = () => OrderSideEffects.ScheduleRefundAsync(Escrow(), "ord-1", "order_cancelled", AuditContext.ForSystem(), _context);

        await act.Should().NotThrowAsync();
        Logs.Should().Contain("ORDER_ESCROW_REFUND_SCHEDULE_FAILED orderId=ord-1 reason=[AmazonDynamoDBException]");
    }

    // ===== Trip booking (TripBookingRelease, the third helper of the set) =====

    [Fact]
    public async Task ReleaseTripBooking_GivesTheOrdersQuintalsBack_OrLogsTheToken()
    {
        await TripBookingRelease.ReleaseAsync(_trips, Order(), _context);
        await _trips.Received(1).TryReleaseCapacityAsync("trip-1", "ord-1", 5.0);

        _trips.TryReleaseCapacityAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<double>())
            .ThrowsAsync(new AmazonDynamoDBException("throttled"));
        var act = () => TripBookingRelease.ReleaseAsync(_trips, Order(), _context);

        await act.Should().NotThrowAsync();
        Logs.Should().Contain("TRIP_RELEASE_FAILED tripId=trip-1 orderId=ord-1 reason=[AmazonDynamoDBException]");
    }
}
