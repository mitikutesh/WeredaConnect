using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 2): a request is an order without money.
/// <c>created</c> to <c>accepted</c>, <c>rejected</c> or <c>cancelled</c>; <c>accepted</c> to
/// <c>settled</c> or <c>cancelled</c>. No trip, no commission, no delivery, and no status that
/// belongs to a payment.
/// </summary>
public class LiteRequestTests : LiteSyncTestBase
{
    // ===== create =====

    private static Dictionary<string, object> CreateData(Action<Dictionary<string, object>>? with = null)
    {
        var data = new Dictionary<string, object>
        {
            { "buyerId", BuyerId }, { "farmerId", FarmerId }, { "listingId", CropId },
            { "buyerName", "Selam Traders" }, { "farmerName", "Abebe Kebede" },
            { "cropType", "teff" }, { "quantity", 50 }, { "pricePerUnit", 45.5 }
        };
        with?.Invoke(data);
        return data;
    }

    [Fact]
    public async Task Create_ChargesNoCommission_AndTheTotalIsQuantityTimesPrice()
    {
        var result = await RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", CreateData()));

        StatusOf(result).Should().Be("success", result.ToString());
        CreatedOrder.Should().NotBeNull();
        Convert.ToDouble(CreatedOrder!["commissionRate"]).Should().Be(0);
        Convert.ToDouble(CreatedOrder["commissionAmount"]).Should().Be(0);
        Convert.ToDouble(CreatedOrder["orderTotal"]).Should().Be(50 * 45.5);
        Convert.ToDouble(CreatedOrder["cropCost"]).Should().Be(50 * 45.5);
        CreatedOrder["status"].ToString().Should().Be("created");
    }

    // The listing holds 10 quintals (1000 kg). No stock is reserved; the cap is the full app's.
    [Fact]
    public async Task Create_ForMoreThanTheListingHolds_IsRefused_NothingWritten()
    {
        var result = await RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", CreateData(d => d["quantity"] = 1001)));

        StatusOf(result).Should().Be("error", result.ToString());
        MessageOf(result).Should().StartWith("ORDER_VALIDATION:").And.Contain("exceeds the listing stock");
        CreatedOrder.Should().BeNull();
    }

    [Fact]
    public async Task Create_ForAllTheListingHolds_IsAccepted()
    {
        var result = await RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", CreateData(d => d["quantity"] = 1000)));

        StatusOf(result).Should().Be("success", result.ToString());
    }

    [Fact]
    public async Task Create_DropsThePaymentFields()
    {
        var result = await RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", CreateData(d =>
        {
            d["paymentMethod"] = "telebirr";
            d["cbeTransactionId"] = "FT123456";
        })));

        StatusOf(result).Should().Be("success", result.ToString());
        CreatedOrder.Should().NotContainKey("paymentMethod").And.NotContainKey("cbeTransactionId");
    }

    [Theory]
    [InlineData("tripId", "trip-1")]
    [InlineData("truckerId", "trucker-1")]
    public async Task Create_ThatNamesATrip_IsRefused_NothingWritten(string field, string value)
    {
        var result = await RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", CreateData(d => d[field] = value)));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("ORDER_TRIP_NOT_ALLOWED:");
        await Orders.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task Create_WithATransportCost_IsRefused()
    {
        var result = await RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", CreateData(d => d["transportCost"] = 60)));

        MessageOf(result).Should().StartWith("ORDER_TRIP_NOT_ALLOWED:");
        await Orders.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task InTheFullApp_ATripOrderIsNotRefusedWithTheLiteCode()
    {
        var result = await RunAsync(BuyerId, "buyer",
            Op("order", OrderId, "create", CreateData(d => d["tripId"] = TripId)), Build(paymentsEnabled: true));

        MessageOf(result).Should().NotContain("ORDER_TRIP_NOT_ALLOWED");
    }

    // ===== allowed transitions =====

    [Theory]
    [InlineData("created", "accepted", FarmerId, "farmer")]
    [InlineData("created", "rejected", FarmerId, "farmer")]
    [InlineData("created", "cancelled", BuyerId, "buyer")]
    [InlineData("accepted", "settled", BuyerId, "buyer")]
    [InlineData("accepted", "settled", FarmerId, "farmer")]
    [InlineData("accepted", "cancelled", BuyerId, "buyer")]
    [InlineData("accepted", "cancelled", FarmerId, "farmer")]
    public async Task AnAllowedTransition_IsWritten(string from, string to, string caller, string role)
    {
        RequestIn(from);

        var result = await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", to } }));

        StatusOf(result).Should().Be("success", result.ToString());
        result.GetProperty("serverVersion").GetInt32().Should().Be(3);
        WrittenOrder!["status"].ToString().Should().Be(to);
        await Orders.Received(1).UpdateAsync(OrderId, Arg.Any<Dictionary<string, object>>(), 2);
        // The timeline row of the status move, and nothing of an escrow.
        AuditRows.Should().ContainSingle();
        Escrows.ReceivedCalls().Should().BeEmpty();
    }

    [Theory]
    [InlineData("accept", "accepted")]
    [InlineData("decline", "rejected")]
    public async Task TheFarmersResponse_IsTheStatusWrite(string command, string status)
    {
        RequestIn("created");

        var result = await RunAsync(FarmerId, "farmer", OrderUpdate(FarmerId, new() { { "farmerResponse", command } }));

        StatusOf(result).Should().Be("success", result.ToString());
        WrittenOrder!["status"].ToString().Should().Be(status);
        WrittenOrder.Should().ContainKey("respondedAt").And.NotContainKey("farmerResponse");
    }

    [Fact]
    public async Task TheBuyersWithdrawal_IsStampedBuyerWithdrew()
    {
        RequestIn("created");

        await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new() { { "status", "cancelled" } }));

        WrittenOrder!["cancelReason"].Should().Be("buyer_withdrew");
        WrittenOrder["cancelledBy"].Should().Be("buyer");
        WrittenOrder.Should().ContainKey("cancelledAt").And.NotContainKey("faultParty");
    }

    [Fact]
    public async Task TheBuyersOwnReason_IsKept()
    {
        RequestIn("created");

        await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new() { { "status", "cancelled" }, { "cancelReason", "Found it closer" } }));

        WrittenOrder!["cancelReason"].ToString().Should().Be("Found it closer");
    }

    [Theory]
    [InlineData(BuyerId, "buyer")]
    [InlineData(FarmerId, "farmer")]
    public async Task CancellingAnAcceptedRequest_RecordsWhoCancelled_AndNoFault(string caller, string role)
    {
        RequestIn("accepted");

        await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", "cancelled" } }));

        WrittenOrder!["cancelledBy"].Should().Be(role);
        WrittenOrder["faultParty"].Should().Be("none");
    }

    [Theory]
    [InlineData("request_expired")]
    [InlineData("request_closed_unconfirmed")]
    [InlineData("account_deleted")]
    public async Task AClientCancel_CannotPassForAServerDecision(string reservedCode)
    {
        RequestIn("accepted");

        await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new() { { "status", "cancelled" }, { "cancelReason", reservedCode } }));

        WrittenOrder.Should().NotContainKey("cancelReason");
        WrittenOrder!["cancelNote"].Should().Be(reservedCode);
        WrittenOrder["cancelledBy"].Should().Be("buyer");
    }

    [Theory]
    [InlineData(BuyerId, "buyer")]
    [InlineData(FarmerId, "farmer")]
    public async Task Completing_StampsWhenAndWho(string caller, string role)
    {
        RequestIn("accepted");

        await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", "settled" } }));

        WrittenOrder.Should().ContainKey("settledAt");
        WrittenOrder!["settledBy"].Should().Be(role);
    }

    [Fact]
    public async Task ACompletion_NeedsNoPaymentAndNoFreshSignIn()
    {
        // No auth_time claim at all: the full app's step-up would refuse a money move here.
        RequestIn("accepted");

        var result = await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new() { { "status", "settled" } }));

        StatusOf(result).Should().Be("success");
        MessageOf(result).Should().BeEmpty();
    }

    // ===== refused transitions =====

    [Theory]
    [InlineData("created", "accepted", BuyerId, "buyer")]
    [InlineData("created", "rejected", BuyerId, "buyer")]
    [InlineData("created", "cancelled", FarmerId, "farmer")]
    public async Task ATransitionByTheWrongParty_IsRefused(string from, string to, string caller, string role)
    {
        RequestIn(from);

        var result = await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", to } }));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("ORDER_UNAUTHORIZED:");
        await NoOrderWritten();
    }

    [Theory]
    [InlineData(OtherBuyerId, "buyer", "cancelled")]
    [InlineData(OtherFarmerId, "farmer", "accepted")]
    [InlineData(TruckerId, "trucker", "settled")]
    public async Task SomeoneWhoIsNotAParty_CannotTouchTheRequest(string caller, string role, string to)
    {
        RequestIn(to == "settled" ? "accepted" : "created");

        var result = await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", to } }));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("ORDER_UNAUTHORIZED:");
        await NoOrderWritten();
    }

    [Theory]
    [InlineData("created", "settled", BuyerId, "buyer")]
    [InlineData("created", "created", BuyerId, "buyer")]
    [InlineData("accepted", "rejected", FarmerId, "farmer")]
    [InlineData("accepted", "accepted", FarmerId, "farmer")]
    [InlineData("accepted", "created", BuyerId, "buyer")]
    [InlineData("rejected", "accepted", FarmerId, "farmer")]
    [InlineData("rejected", "cancelled", BuyerId, "buyer")]
    [InlineData("cancelled", "accepted", FarmerId, "farmer")]
    [InlineData("cancelled", "settled", BuyerId, "buyer")]
    [InlineData("settled", "cancelled", BuyerId, "buyer")]
    [InlineData("settled", "accepted", FarmerId, "farmer")]
    public async Task ATransitionOutsideTheMachine_IsRefused(string from, string to, string caller, string role)
    {
        RequestIn(from);

        var result = await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", to } }));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("ORDER_VALIDATION: Invalid status transition");
        await NoOrderWritten();
    }

    [Theory]
    [InlineData("pending_payment")]
    [InlineData("payment_submitted")]
    [InlineData("payment_failed")]
    [InlineData("funded")]
    [InlineData("awaiting_transport")]
    [InlineData("pickup_confirmed")]
    [InlineData("in_transit")]
    [InlineData("delivered")]
    [InlineData("disbursing")]
    [InlineData("disputed")]
    [InlineData("dispute_resolved")]
    public async Task AStatusOfTheFullApp_IsNotAvailable(string status)
    {
        foreach (var from in new[] { "created", "accepted" })
        {
            RequestIn(from);

            var result = await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new()
            {
                { "status", status }, { "paymentMethod", "telebirr" }
            }));

            StatusOf(result).Should().Be("error");
            MessageOf(result).Should().StartWith("ORDER_STATUS_NOT_AVAILABLE:");
        }

        await NoOrderWritten();
    }

    // An order of the full app that may hold money (tables shared with a deployment that took
    // payments) is no request: closing it here would strand the money with no refund and no payout.
    [Theory]
    [InlineData("accepted", "paymentVerifiedAt", "cancelled", BuyerId, "buyer")]
    [InlineData("accepted", "paymentVerifiedAt", "settled", BuyerId, "buyer")]
    [InlineData("accepted", "paymentVerifiedAt", "cancelled", FarmerId, "farmer")]
    [InlineData("accepted", "paymentVerifiedAt", "settled", FarmerId, "farmer")]
    [InlineData("created", "cbeTransactionId", "accepted", FarmerId, "farmer")]
    [InlineData("created", "cbeTransactionId", "rejected", FarmerId, "farmer")]
    [InlineData("created", "paymentSubmittedAt", "cancelled", BuyerId, "buyer")]
    [InlineData("funded", "paymentVerifiedAt", "cancelled", BuyerId, "buyer")]
    public async Task AnOrderOfTheFullAppThatHoldsMoney_IsNotMovedByALiteWrite(
        string from, string paymentMark, string to, string caller, string role)
    {
        RequestIn(from, o => o[paymentMark] = "2026-11-20T08:00:00.0000000Z");

        var result = await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", to } }));

        StatusOf(result).Should().Be("error", result.ToString());
        MessageOf(result).Should().StartWith("ORDER_STATUS_NOT_AVAILABLE:");
        await NoOrderWritten();
        AuditRows.Should().BeEmpty();
    }

    [Theory]
    [InlineData("accept")]
    [InlineData("decline")]
    public async Task TheFarmersResponse_OnAnOrderThatHoldsMoney_IsRefused(string command)
    {
        RequestIn("created", o => o["cbeTransactionId"] = "FT20261120");

        var result = await RunAsync(FarmerId, "farmer", OrderUpdate(FarmerId, new() { { "farmerResponse", command } }));

        MessageOf(result).Should().StartWith("ORDER_STATUS_NOT_AVAILABLE:");
        await NoOrderWritten();
    }

    [Fact]
    public async Task SomeoneWhoIsNotAParty_LearnsNothingAboutAnOrderThatHoldsMoney()
    {
        RequestIn("accepted", o => o["paymentVerifiedAt"] = "2026-11-20T08:00:00.0000000Z");

        var result = await RunAsync(OtherBuyerId, "buyer", OrderUpdate(OtherBuyerId, new() { { "status", "cancelled" } }));

        MessageOf(result).Should().StartWith("ORDER_UNAUTHORIZED:");
        await NoOrderWritten();
    }

    [Fact]
    public async Task ATruckersResponse_IsNotAvailable()
    {
        RequestIn("accepted");

        var result = await RunAsync(FarmerId, "farmer", OrderUpdate(FarmerId, new() { { "truckerResponse", "accept" } }));

        MessageOf(result).Should().StartWith("ORDER_STATUS_NOT_AVAILABLE:");
        await NoOrderWritten();
    }

    [Fact]
    public async Task APaymentFieldOnAnUpdate_IsDropped_NotStored()
    {
        RequestIn("accepted");

        var result = await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new()
        {
            { "status", "settled" }, { "paymentMethod", "telebirr" }, { "cbeTransactionId", "FT1" }
        }));

        StatusOf(result).Should().Be("success", result.ToString());
        WrittenOrder.Should().NotContainKey("paymentMethod").And.NotContainKey("cbeTransactionId");
    }

    [Fact]
    public async Task AnUpdateWithoutAVersion_IsRefused()
    {
        RequestIn("created");

        var result = await RunAsync(BuyerId, "buyer",
            Op("order", OrderId, "update", new Dictionary<string, object> { { "status", "cancelled" } }));

        MessageOf(result).Should().StartWith("ORDER_VALIDATION:").And.Contain("version");
        await NoOrderWritten();
    }

    [Fact]
    public async Task TheLoserOfAStatusRace_GetsAConflict_NotARefusal()
    {
        // The farmer already accepted (version 3); the buyer's cancel was made against version 2.
        RequestIn("rejected", o => o["version"] = "3");

        var result = await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new() { { "status", "cancelled" } }));

        StatusOf(result).Should().Be("conflict");
        await NoOrderWritten();
    }

    // ===== deliveries =====

    [Theory]
    [InlineData("create")]
    [InlineData("update")]
    [InlineData("delete")]
    public async Task ADelivery_IsNotAvailable_NothingReadOrWritten(string action)
    {
        var result = await RunAsync(BuyerId, "buyer", Op("delivery", "delivery-1", action, new Dictionary<string, object>
        {
            { "deliveryId", "delivery-1" }, { "orderId", OrderId }, { "deliveryType", "self_pickup" },
            { "buyerId", BuyerId }, { "farmerId", FarmerId }, { "status", "pending" }, { "version", 1 }
        }));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("DELIVERY_NOT_AVAILABLE:");
        await Dynamo.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
        await Dynamo.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
        await Dynamo.DidNotReceive().TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>());
    }

    // ===== nothing blocks deleting a listing =====

    [Theory]
    [InlineData("created")]
    [InlineData("accepted")]
    public async Task DeletingAListingWithOpenRequests_IsNotBlocked(string status)
    {
        Orders.QueryByListingAsync(CropId).Returns(new List<Dictionary<string, object>>
        {
            new() { { "orderId", OrderId }, { "listingId", CropId }, { "status", status } }
        });
        Crops.DeleteAsync(CropId, 1).Returns(AuthResult<Dictionary<string, object>>.Success(
            new Dictionary<string, object> { { "cropId", CropId }, { "status", "deleted" }, { "version", "2" } }));

        var result = await RunAsync(FarmerId, "farmer",
            Op("crop_listing", CropId, "delete", new Dictionary<string, object> { { "version", 1 } }, FarmerId));

        StatusOf(result).Should().Be("success", result.ToString());
        await Crops.Received(1).DeleteAsync(CropId, 1);
    }

    // ===== ratings =====

    private static SyncOperationRequest RatingOp(string raterId, string rateeId, string rateeRole)
        => Op("rating", $"{OrderId}:{rateeId}", "create", new Dictionary<string, object>
        {
            { "ratingId", $"{OrderId}:{rateeId}" }, { "orderId", OrderId }, { "raterId", raterId },
            { "rateeId", rateeId }, { "rateeRole", rateeRole }, { "stars", 5 }
        }, raterId);

    [Fact]
    public async Task OnACompletedRequest_TheBuyerRatesTheFarmer()
    {
        RequestIn("settled");

        var result = await RunAsync(BuyerId, "buyer", RatingOp(BuyerId, FarmerId, "farmer"));

        StatusOf(result).Should().Be("success", result.ToString());
        await Ratings.Received(1).CreateAsync($"{OrderId}:{FarmerId}", Arg.Any<Dictionary<string, object>>());
        Escrows.ReceivedCalls().Should().BeEmpty();
    }

    // WC-281 (section 9): the rater's daily cap, the same counter as the full app's.

    [Fact]
    public async Task TheTenthRatingOfTheDay_IsStored_TheEleventhIsRefused()
    {
        RequestIn("settled");
        var key = $"RATING_DAY#{BuyerId}#2026-12-20";
        Limits.IncrementAsync(key, Arg.Any<int>()).Returns(10, 11);

        var tenth = await RunAsync(BuyerId, "buyer", RatingOp(BuyerId, FarmerId, "farmer"));
        var eleventh = await RunAsync(BuyerId, "buyer", RatingOp(BuyerId, FarmerId, "farmer"));

        StatusOf(tenth).Should().Be("success", tenth.ToString());
        StatusOf(eleventh).Should().Be("error");
        MessageOf(eleventh).Should().StartWith("RATING_RATE_LIMITED: ");
        await Ratings.Received(1).CreateAsync($"{OrderId}:{FarmerId}", Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task TheFarmerRatingTheBuyer_IsCountedUnderTheFarmer()
    {
        RequestIn("settled");
        Limits.IncrementAsync($"RATING_DAY#{FarmerId}#2026-12-20", Arg.Any<int>()).Returns(11);

        var result = await RunAsync(FarmerId, "farmer", RatingOp(FarmerId, BuyerId, "buyer"));

        MessageOf(result).Should().StartWith("RATING_RATE_LIMITED: ");
        await Ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
        await Limits.DidNotReceive().IncrementAsync($"RATING_DAY#{BuyerId}#2026-12-20", Arg.Any<int>());
    }

    [Fact]
    public async Task ARatingRefusedBeforeTheCap_CostsNoQuota()
    {
        RequestIn("accepted");

        var result = await RunAsync(BuyerId, "buyer", RatingOp(BuyerId, FarmerId, "farmer"));

        MessageOf(result).Should().StartWith("RATING_FORBIDDEN");
        await Limits.DidNotReceive().IncrementAsync(Arg.Is<string>(k => k.StartsWith("RATING_DAY#")), Arg.Any<int>());
    }

    [Fact]
    public async Task ARatingAlreadyStored_CostsNoQuota()
    {
        RequestIn("settled");
        Ratings.GetByIdAsync($"{OrderId}:{FarmerId}", true).Returns(new Dictionary<string, object> { { "ratingId", $"{OrderId}:{FarmerId}" } });

        await RunAsync(BuyerId, "buyer", RatingOp(BuyerId, FarmerId, "farmer"));

        await Limits.DidNotReceive().IncrementAsync(Arg.Is<string>(k => k.StartsWith("RATING_DAY#")), Arg.Any<int>());
    }

    [Fact]
    public async Task AnOrderTheFullAppSettled_IsStillRated()
    {
        RequestIn("settled", o => o["paymentVerifiedAt"] = "2026-11-20T08:00:00.0000000Z");

        var result = await RunAsync(BuyerId, "buyer", RatingOp(BuyerId, FarmerId, "farmer"));

        StatusOf(result).Should().Be("success", result.ToString());
        await Ratings.Received(1).CreateAsync($"{OrderId}:{FarmerId}", Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task OnACompletedRequest_TheFarmerRatesTheBuyer()
    {
        RequestIn("settled");

        var result = await RunAsync(FarmerId, "farmer", RatingOp(FarmerId, BuyerId, "buyer"));

        StatusOf(result).Should().Be("success", result.ToString());
        await Ratings.Received(1).CreateAsync($"{OrderId}:{BuyerId}",
            Arg.Is<Dictionary<string, object>>(d => d["rateeRole"].ToString() == "buyer"));
    }

    [Theory]
    [InlineData("created")]
    [InlineData("accepted")]
    [InlineData("rejected")]
    [InlineData("cancelled")]
    public async Task ARequestThatIsNotCompleted_CannotBeRated(string status)
    {
        RequestIn(status);

        var result = await RunAsync(BuyerId, "buyer", RatingOp(BuyerId, FarmerId, "farmer"));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("RATING_FORBIDDEN:");
        await Ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task ATruckerIsNeverRated()
    {
        RequestIn("settled", o => o["truckerId"] = TruckerId);

        var result = await RunAsync(BuyerId, "buyer", RatingOp(BuyerId, TruckerId, "trucker"));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("RATING_VALIDATION:");
        await Ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task ATruckerNeverRates()
    {
        RequestIn("settled", o => o["truckerId"] = TruckerId);

        var result = await RunAsync(TruckerId, "trucker", RatingOp(TruckerId, FarmerId, "farmer"));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("RATING_UNAUTHORIZED:");
    }

    [Theory]
    [InlineData(BuyerId, "buyer", BuyerId, "buyer")]
    [InlineData(BuyerId, "buyer", OtherFarmerId, "farmer")]
    [InlineData(FarmerId, "farmer", OtherBuyerId, "buyer")]
    public async Task OnlyTheOtherPartyOfTheRequest_CanBeRated(string rater, string role, string ratee, string rateeRole)
    {
        RequestIn("settled");

        var result = await RunAsync(rater, role, RatingOp(rater, ratee, rateeRole));

        StatusOf(result).Should().Be("error");
        await Ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    // ===== 1.1.2: an order of the full app that never took money can be cancelled by its buyer =====

    [Theory]
    [InlineData("pending_payment")]
    [InlineData("payment_failed")]
    public async Task TheBuyer_CancelsAnUnpaidOrderOfTheFullApp(string status)
    {
        RequestIn(status, o =>
        {
            o["paymentSubmittedAt"] = "2026-11-20T08:00:00.0000000Z";
            o["cbeTransactionId"] = "FT20261120";
        });

        var result = await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new() { { "status", "cancelled" } }));

        StatusOf(result).Should().Be("success", result.ToString());
        WrittenOrder.Should().NotBeNull();
        WrittenOrder!.Keys.Should().BeEquivalentTo("status", "cancelledAt", "cancelledBy", "cancelReason");
        WrittenOrder["status"].Should().Be("cancelled");
        WrittenOrder["cancelledBy"].Should().Be("buyer");
        WrittenOrder["cancelReason"].Should().Be("buyer_withdrew");
        await Orders.Received(1).UpdateAsync(OrderId, Arg.Any<Dictionary<string, object>>(), 2);
        AuditRows.Should().ContainSingle(row =>
            row["fromState"].ToString() == status && row["toState"].ToString() == "cancelled");
    }

    [Fact]
    public async Task AServerCancelCode_SentByTheBuyer_IsKeptAsANote()
    {
        RequestIn("pending_payment");

        var result = await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new()
        {
            { "status", "cancelled" }, { "cancelReason", "request_expired" }, { "quantity", 9999.0 }
        }));

        StatusOf(result).Should().Be("success", result.ToString());
        WrittenOrder!["cancelReason"].Should().Be("buyer_withdrew");
        WrittenOrder["cancelNote"].Should().Be("request_expired");
        WrittenOrder.Should().NotContainKey("quantity");
    }

    [Theory]
    [InlineData("pending_payment", "accepted", FarmerId, "farmer")]
    [InlineData("pending_payment", "rejected", FarmerId, "farmer")]
    [InlineData("pending_payment", "settled", BuyerId, "buyer")]
    [InlineData("pending_payment", "payment_submitted", BuyerId, "buyer")]
    [InlineData("payment_failed", "payment_submitted", BuyerId, "buyer")]
    [InlineData("payment_failed", "pending_payment", BuyerId, "buyer")]
    [InlineData("payment_failed", "created", BuyerId, "buyer")]
    public async Task AnUnpaidOrderOfTheFullApp_MovesNowhereButCancelled(string from, string to, string caller, string role)
    {
        RequestIn(from);

        var result = await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", to } }));

        StatusOf(result).Should().Be("error", result.ToString());
        MessageOf(result).Should().StartWith("ORDER_STATUS_NOT_AVAILABLE:");
        await NoOrderWritten();
    }

    [Theory]
    [InlineData("pending_payment")]
    [InlineData("payment_failed")]
    public async Task AnUnpaidOrderOfTheFullApp_TakesNoOtherWrite(string status)
    {
        RequestIn(status);

        var note = await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new() { { "notes", "call me" } }));
        var answer = await RunAsync(FarmerId, "farmer", OrderUpdate(FarmerId, new() { { "farmerResponse", "accept" } }));

        MessageOf(note).Should().StartWith("ORDER_STATUS_NOT_AVAILABLE:");
        MessageOf(answer).Should().StartWith("ORDER_STATUS_NOT_AVAILABLE:");
        await NoOrderWritten();
    }

    [Fact]
    public async Task OnlyTheBuyer_CancelsAnUnpaidOrderOfTheFullApp()
    {
        RequestIn("pending_payment");

        var result = await RunAsync(FarmerId, "farmer", OrderUpdate(FarmerId, new() { { "status", "cancelled" } }));

        MessageOf(result).Should().StartWith("ORDER_UNAUTHORIZED:");
        await NoOrderWritten();
    }

    [Theory]
    [InlineData("pending_payment", "paymentVerifiedAt")]
    [InlineData("payment_failed", "paymentVerifiedAt")]
    [InlineData("payment_failed", "escrowId")]
    [InlineData("payment_submitted", null)]
    [InlineData("funded", null)]
    [InlineData("awaiting_transport", null)]
    [InlineData("pickup_confirmed", null)]
    [InlineData("delivered", null)]
    public async Task AnOrderThatTookMoney_OrMayHave_StaysUntouchable(string status, string? mark)
    {
        RequestIn(status, o =>
        {
            if (mark != null)
            {
                o[mark] = "2026-11-20T08:00:00.0000000Z";
            }
        });

        var result = await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new() { { "status", "cancelled" } }));

        StatusOf(result).Should().Be("error", result.ToString());
        MessageOf(result).Should().StartWith("ORDER_STATUS_NOT_AVAILABLE:");
        await NoOrderWritten();
        AuditRows.Should().BeEmpty();
    }

    [Fact]
    public async Task AStaleCancelOfAnUnpaidOrder_IsAConflict()
    {
        RequestIn("pending_payment");
        Orders.UpdateAsync(OrderId, Arg.Any<Dictionary<string, object>>(), Arg.Any<int>())
            .Returns(AuthResult<Dictionary<string, object>>.Failure(409, "SYNC_CONFLICT", "Version conflict.", "version"));

        var result = await RunAsync(BuyerId, "buyer", OrderUpdate(BuyerId, new() { { "status", "cancelled" } }));

        StatusOf(result).Should().Be("conflict");
        AuditRows.Should().BeEmpty();
    }
}
