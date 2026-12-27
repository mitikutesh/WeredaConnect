using System.Text.Json;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md 1.1.2): in Lite the server treats commitments as off whatever
/// <c>COMMITMENTS_ENABLED</c> says. A Lite deployment can share its tables with one that took
/// payments, so a trucker's trip cancel or delete must never move a funded or accepted order of the
/// full app to <c>awaiting_transport</c>, and no check-in is taken.
/// </summary>
public class LiteCommitmentsOffTests : LiteSyncTestBase
{
    private readonly IDeliveryRepository _deliveries = Substitute.For<IDeliveryRepository>();
    private readonly ITripRepository _trips = Substitute.For<ITripRepository>();
    private readonly List<string> _advanced = new();

    public LiteCommitmentsOffTests()
    {
        TripRow = new Dictionary<string, AttributeValue>
        {
            ["tripId"] = new() { S = TripId },
            ["truckerId"] = new() { S = TruckerId },
            ["truckerName"] = new() { S = "Tadesse Worku" },
            ["fromWoreda"] = new() { S = "Bishoftu" },
            ["toWoreda"] = new() { S = "Addis Ababa" },
            ["departureDate"] = new() { S = "2027-01-05T00:00:00.000Z" },
            ["capacity"] = new() { N = "100" },
            ["pricePerQuintal"] = new() { N = "120" },
            ["bookedQuintals"] = new() { N = "20" },
            ["remainingQuintals"] = new() { N = "80" },
            ["status"] = new() { S = "open" },
            ["version"] = new() { N = "3" },
            ["createdAt"] = new() { S = "2026-10-01T08:00:00.000Z" },
            ["updatedAt"] = new() { S = "2026-10-01T08:00:00.000Z" }
        };
        Dynamo.UpdateItemAsync(Arg.Any<UpdateItemRequest>())
            .Returns(_ => new UpdateItemResponse { Attributes = new Dictionary<string, AttributeValue>(TripRow) });

        // Orders of the full app on this trip, with money in escrow.
        Orders.QueryByTripAsync(TripId).Returns(new List<Dictionary<string, object>>
        {
            MoneyOrder("order-trucker-asked", "funded", farmer: "accepted", trucker: "pending"),
            MoneyOrder("order-agreed", "accepted", farmer: "accepted", trucker: "accepted")
        });
        Orders.TryAdvanceStatusAsync(
                Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<Dictionary<string, object>?>())
            .Returns(call =>
            {
                _advanced.Add(call.ArgAt<string>(0));
                return new Dictionary<string, object> { { "orderId", call.ArgAt<string>(0) }, { "status", call.ArgAt<string>(2) } };
            });
        Orders.TryStampAsync(
                Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<IReadOnlyDictionary<string, string>>())
            .Returns(true);
    }

    private static Dictionary<string, object> MoneyOrder(string orderId, string status, string farmer, string trucker) => new()
    {
        { "orderId", orderId }, { "listingId", CropId }, { "buyerId", BuyerId }, { "farmerId", FarmerId },
        { "tripId", TripId }, { "truckerId", TruckerId }, { "quantity", 500.0 },
        { "status", status }, { "version", "4" }, { "paymentVerifiedAt", "2026-11-20T08:00:00.0000000Z" },
        { OrderCommitment.FarmerResponseField, farmer }, { OrderCommitment.TruckerResponseField, trucker }
    };

    /// <summary>The sync Lambda with <c>COMMITMENTS_ENABLED=true</c>.</summary>
    private SyncFunction WithCommitmentsOn(bool paymentsEnabled) =>
        new(SyncMeta, Crops, Dynamo, TripsTable, DeliveriesTable,
            userRepo: Users, orderRepo: Orders, escrowRepo: Escrows, transactionAuditRepo: Audit,
            messageRepo: Messages, deliveryRepo: _deliveries, tripRepo: _trips)
        {
            PaymentsEnabled = paymentsEnabled,
            CommitmentsEnabled = true,
            ListingReportRepo = Reports,
            ReportRateLimits = Limits,
            ReportClock = () => Now
        };

    private static SyncOperationRequest CancelTrip()
        => Op("trip", TripId, "update", new Dictionary<string, object> { { "status", "cancelled" }, { "version", 3 } }, TruckerId);

    private static SyncOperationRequest DeleteTrip()
        => Op("trip", TripId, "delete", new Dictionary<string, object> { { "version", 3 } }, TruckerId);

    private async Task NoOrderMoved()
    {
        _advanced.Should().BeEmpty();
        await Orders.DidNotReceive().TryAdvanceStatusAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<Dictionary<string, object>?>());
        await Orders.DidNotReceive().TryStampAsync(
            Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<IReadOnlyDictionary<string, string>>());
        await Orders.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        await _deliveries.DidNotReceive().TryCancelPendingAsync(Arg.Any<string>());
    }

    [Fact]
    public void InLite_CommitmentsAreOff_WhateverTheVariableSays()
    {
        WithCommitmentsOn(paymentsEnabled: false).CommitmentsEnabled.Should().BeFalse();
        WithCommitmentsOn(paymentsEnabled: true).CommitmentsEnabled.Should().BeTrue();
    }

    [Fact]
    public async Task InLite_ATripCancel_MovesNoOrderOfTheFullApp_EvenWithCommitmentsOn()
    {
        var result = await RunAsync(TruckerId, "trucker", CancelTrip(), WithCommitmentsOn(paymentsEnabled: false));

        StatusOf(result).Should().Be("success", result.ToString());
        await NoOrderMoved();
    }

    [Fact]
    public async Task InLite_ATripDelete_MovesNoOrderOfTheFullApp_EvenWithCommitmentsOn()
    {
        var result = await RunAsync(TruckerId, "trucker", DeleteTrip(), WithCommitmentsOn(paymentsEnabled: false));

        StatusOf(result).Should().Be("success", result.ToString());
        await NoOrderMoved();
    }

    [Fact]
    public async Task InTheFullApp_TheSameTripCancel_StillMovesItsPaidOrders()
    {
        // The control: the same rows and the same variable, with payments on.
        var result = await RunAsync(TruckerId, "trucker", CancelTrip(), WithCommitmentsOn(paymentsEnabled: true));

        StatusOf(result).Should().Be("success", result.ToString());
        _advanced.Should().BeEquivalentTo("order-trucker-asked", "order-agreed");
    }

    [Fact]
    public async Task InLite_ACheckIn_IsNotTaken_EvenWithCommitmentsAndTheClassificationOn()
    {
        var function = new SyncFunction(SyncMeta, Crops, Dynamo, TripsTable, DeliveriesTable,
            userRepo: Users, orderRepo: Orders, transactionAuditRepo: Audit, deliveryRepo: _deliveries, tripRepo: _trips)
        {
            PaymentsEnabled = false,
            CommitmentsEnabled = true,
            PickupClassificationEnabled = true
        };

        var result = await RunAsync(TruckerId, "trucker", Op("handoff_check_in", OrderId, "create", new Dictionary<string, object>
        {
            { "orderId", OrderId }, { "kind", "arrived_pickup" }, { "latitude", 8.75 }, { "longitude", 38.98 }
        }, TruckerId), function);

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().Be("SYNC_VALIDATION: Unsupported entity type: 'handoff_check_in'.");
        await Orders.DidNotReceive().GetByIdAsync(Arg.Any<string>(), Arg.Any<bool>());
    }
}
