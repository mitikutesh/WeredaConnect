using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md sections 4 and 5): chat in Lite. A buyer starts a crop or
/// trip conversation with the listing's owner and the owner replies; a request's thread is open from
/// <c>created</c>; a delivery thread takes nothing; phone numbers are allowed in text; and the abuse
/// controls (block, the two day caps, report a user) run.
/// </summary>
public class LiteMessagingTests : LiteSyncTestBase
{
    // ===== crop and trip threads: the buyer starts, the owner replies =====

    [Fact]
    public async Task ABuyer_StartsACropConversationWithItsFarmer()
    {
        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("success", result.ToString());
        await Messages.Received(1).CreateAsync("msg-1", Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task ABuyer_StartsATripConversationWithItsTrucker()
    {
        var result = await RunAsync(BuyerId, "buyer", MessageOp("trip", TripId, BuyerId, TruckerId));

        StatusOf(result).Should().Be("success", result.ToString());
        await Messages.Received(1).CreateAsync("msg-1", Arg.Any<Dictionary<string, object>>());
    }

    [Theory]
    [InlineData("crop", CropId, FarmerId, "farmer")]
    [InlineData("trip", TripId, TruckerId, "trucker")]
    public async Task TheOwner_RepliesToABuyerWhoWrote(string contextType, string contextId, string owner, string role)
    {
        Stored(contextType, contextId, BuyerId, owner);

        var result = await RunAsync(owner, role, MessageOp(contextType, contextId, owner, BuyerId));

        StatusOf(result).Should().Be("success", result.ToString());
    }

    [Theory]
    [InlineData("crop", CropId, FarmerId, "farmer")]
    [InlineData("trip", TripId, TruckerId, "trucker")]
    public async Task TheOwner_CannotStartAConversation(string contextType, string contextId, string owner, string role)
    {
        var result = await RunAsync(owner, role, MessageOp(contextType, contextId, owner, BuyerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
        await NoMessageStored();
    }

    [Fact]
    public async Task TheOwner_CannotWriteToABuyerWhoOnlyWroteOnAnotherListing()
    {
        Stored("crop", "crop-other", BuyerId, FarmerId);

        var result = await RunAsync(FarmerId, "farmer", MessageOp("crop", CropId, FarmerId, BuyerId));

        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
        await NoMessageStored();
    }

    [Fact]
    public async Task TheOwner_CannotWriteToASecondBuyerWhoNeverWrote()
    {
        Stored("crop", CropId, BuyerId, FarmerId);

        var result = await RunAsync(FarmerId, "farmer", MessageOp("crop", CropId, FarmerId, OtherBuyerId));

        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
        await NoMessageStored();
    }

    [Fact]
    public async Task AFarmer_CannotMessageOnAnotherFarmersListing()
    {
        var result = await RunAsync(OtherFarmerId, "farmer", MessageOp("crop", CropId, OtherFarmerId, FarmerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
        await NoMessageStored();
    }

    [Fact]
    public async Task ATrucker_CannotMessageOnAnotherTruckersTrip()
    {
        var result = await RunAsync(OtherTruckerId, "trucker", MessageOp("trip", TripId, OtherTruckerId, TruckerId));

        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
        await NoMessageStored();
    }

    [Theory]
    [InlineData("crop", CropId, TruckerId, "trucker", FarmerId)]
    [InlineData("trip", TripId, FarmerId, "farmer", TruckerId)]
    public async Task AFarmerAndATrucker_NeverMessageEachOther(
        string contextType, string contextId, string sender, string role, string owner)
    {
        var result = await RunAsync(sender, role, MessageOp(contextType, contextId, sender, owner));

        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
        await NoMessageStored();
    }

    [Fact]
    public async Task ABuyer_CannotWriteToSomeoneWhoDoesNotOwnTheListing()
    {
        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, OtherFarmerId));

        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
        await NoMessageStored();
    }

    [Fact]
    public async Task TwoBuyers_NeverMessageEachOtherOnAListing()
    {
        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, OtherBuyerId));

        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
    }

    [Fact]
    public async Task ARoleClaimOfBuyer_DoesNotLetAFarmerStart()
    {
        // The token says buyer; the stored account is a farmer. The stored role wins.
        var result = await RunAsync(OtherFarmerId, "buyer", MessageOp("crop", CropId, OtherFarmerId, FarmerId));

        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
        await NoMessageStored();
    }

    [Fact]
    public async Task InTheFullApp_ACropThreadStaysClosed()
    {
        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId), Build(paymentsEnabled: true));

        StatusOf(result).Should().Be("error");
        await NoMessageStored();
    }

    // ===== order threads: open from created =====

    [Theory]
    [InlineData("created", BuyerId, "buyer", FarmerId)]
    [InlineData("created", FarmerId, "farmer", BuyerId)]
    [InlineData("accepted", BuyerId, "buyer", FarmerId)]
    [InlineData("accepted", FarmerId, "farmer", BuyerId)]
    [InlineData("settled", BuyerId, "buyer", FarmerId)]
    [InlineData("settled", FarmerId, "farmer", BuyerId)]
    public async Task ARequestThread_IsOpenFromCreated_AndStaysOpenOnceCompleted(
        string status, string sender, string role, string recipient)
    {
        RequestIn(status);

        var result = await RunAsync(sender, role, MessageOp("order", OrderId, sender, recipient));

        StatusOf(result).Should().Be("success", result.ToString());
    }

    [Theory]
    [InlineData("rejected")]
    [InlineData("cancelled")]
    public async Task ARequestThread_ClosesWhenTheRequestIsRejectedOrCancelled(string status)
    {
        RequestIn(status);

        var result = await RunAsync(BuyerId, "buyer", MessageOp("order", OrderId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("MESSAGE_CONTACT_LOCKED:");
        await NoMessageStored();
    }

    [Fact]
    public async Task ARequestThread_IsOnlyForItsBuyerAndFarmer()
    {
        RequestIn("accepted", o => o["truckerId"] = TruckerId);

        var outsider = await RunAsync(OtherBuyerId, "buyer", MessageOp("order", OrderId, OtherBuyerId, FarmerId));
        var trucker = await RunAsync(TruckerId, "trucker", MessageOp("order", OrderId, TruckerId, BuyerId));

        MessageOf(outsider).Should().StartWith("MESSAGE_FORBIDDEN:");
        MessageOf(trucker).Should().StartWith("MESSAGE_FORBIDDEN:");
        await NoMessageStored();
    }

    [Fact]
    public async Task ADeliveryThread_TakesNoNewMessage()
    {
        var result = await RunAsync(BuyerId, "buyer", MessageOp("delivery", "delivery-1", BuyerId, FarmerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("MESSAGE_CONTACT_LOCKED:");
        await NoMessageStored();
    }

    // ===== phone numbers are allowed in text =====

    [Theory]
    [InlineData("Call me on 0911223344")]
    [InlineData("+251 911 22 33 44, telebirr me")]
    public async Task APhoneNumberInAMessage_IsStored_AndNotFlagged(string body)
    {
        var fraud = Substitute.For<IFraudDetectionService>();
        RequestIn("created");
        var function = new SyncFunction(SyncMeta, Crops, Dynamo, TripsTable, DeliveriesTable,
            fraudService: fraud, userRepo: Users, orderRepo: Orders, messageRepo: Messages)
        {
            PaymentsEnabled = false,
            ReportRateLimits = Limits
        };

        var result = await RunAsync(BuyerId, "buyer", MessageOp("order", OrderId, BuyerId, FarmerId, body), function);

        StatusOf(result).Should().Be("success", result.ToString());
        await fraud.DidNotReceive().RecordFraudSignalAsync(
            Arg.Any<string>(), "CHAT_CONTACT_BEFORE_DELIVERY", Arg.Any<string?>(), Arg.Any<string>(), Arg.Any<string?>());
        await fraud.DidNotReceive().RecordFraudSignalAsync(
            Arg.Any<string>(), "CONTACT_IN_TEXT_REFUSED", Arg.Any<string?>(), Arg.Any<string>(), Arg.Any<string?>());
    }

    private static Dictionary<string, object> CropWithAPhoneNumber() => new()
    {
        { "farmerId", FarmerId }, { "cropType", "teff" }, { "quantity", 50 }, { "pricePerKg", 45.5 },
        { "woreda", "Adama" }, { "locationName", "Adama" }, { "description", "Call 0911223344 for a better price" },
        { "photoIds", CropPhotoFixtures.ValidPhotoIds() }
    };

    [Fact]
    public async Task APhoneNumberInACropListing_IsStored()
    {
        Crops.CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>())
            .Returns(call => AuthResult<Dictionary<string, object>>.Success(
                new Dictionary<string, object> { { "cropId", call.ArgAt<string>(0) }, { "version", "1" } }));

        var result = await RunAsync(FarmerId, "farmer", Op("crop_listing", "crop-new", "create", CropWithAPhoneNumber(), FarmerId));

        StatusOf(result).Should().Be("success", result.ToString());
        await Crops.Received(1).CreateAsync("crop-new",
            Arg.Is<Dictionary<string, object>>(d => d["description"].ToString()!.Contains("0911223344")));
    }

    [Fact]
    public async Task InTheFullApp_APhoneNumberInACropListing_IsStillRefused()
    {
        var result = await RunAsync(FarmerId, "farmer",
            Op("crop_listing", "crop-new", "create", CropWithAPhoneNumber(), FarmerId), Build(paymentsEnabled: true));

        MessageOf(result).Should().StartWith("CROP_CONTACT_IN_TEXT");
        await Crops.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task APhoneNumberInARequestsNote_IsStored()
    {
        var result = await RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", new Dictionary<string, object>
        {
            { "buyerId", BuyerId }, { "farmerId", FarmerId }, { "listingId", CropId },
            { "buyerName", "Selam Traders" }, { "farmerName", "Abebe Kebede" },
            { "cropType", "teff" }, { "quantity", 50 }, { "pricePerUnit", 45.5 },
            { "dropoffNote", "Call 0911223344 on arrival" }
        }));

        StatusOf(result).Should().Be("success", result.ToString());
        CreatedOrder!["dropoffNote"].Should().Be("Call 0911223344 on arrival");
    }

    // ===== block =====

    [Fact]
    public async Task AMessageToSomeoneWhoBlockedTheSender_IsRefused()
    {
        Blocks(FarmerId, BuyerId);

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("MESSAGE_BLOCKED:");
        await NoMessageStored();
        await Limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    [Fact]
    public async Task ABlock_AlsoClosesTheRequestThread()
    {
        RequestIn("accepted");
        Blocks(BuyerId, FarmerId);

        var result = await RunAsync(FarmerId, "farmer", MessageOp("order", OrderId, FarmerId, BuyerId));

        MessageOf(result).Should().StartWith("MESSAGE_BLOCKED:");
    }

    [Fact]
    public async Task ABlock_IsOneWay()
    {
        // The farmer blocked nobody; the buyer blocked the farmer and still writes to them.
        Blocks(BuyerId, FarmerId);

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("success", result.ToString());
    }

    [Fact]
    public async Task Blocking_PutsTheUserOnTheCallersList()
    {
        Users.BlockUserAsync(FarmerId, BuyerId, 200).Returns(UserBlockResult.Blocked);

        var result = await RunAsync(FarmerId, "farmer", Op("user_block", BuyerId, "create", new Dictionary<string, object>(), FarmerId));

        StatusOf(result).Should().Be("success", result.ToString());
        await Users.Received(1).BlockUserAsync(FarmerId, BuyerId, 200);
    }

    [Fact]
    public async Task Unblocking_TakesTheUserOffTheList()
    {
        Users.UnblockUserAsync(FarmerId, BuyerId).Returns(true);

        var result = await RunAsync(FarmerId, "farmer", Op("user_block", BuyerId, "delete", null, FarmerId));

        StatusOf(result).Should().Be("success", result.ToString());
        await Users.Received(1).UnblockUserAsync(FarmerId, BuyerId);
    }

    [Fact]
    public async Task TheBlockList_HoldsAtMost200Users()
    {
        Users.BlockUserAsync(FarmerId, BuyerId, 200).Returns(UserBlockResult.ListFull);

        var result = await RunAsync(FarmerId, "farmer", Op("user_block", BuyerId, "create", new Dictionary<string, object>(), FarmerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("SYNC_VALIDATION: block limit reached.");
    }

    [Fact]
    public async Task NobodyBlocksThemselves_AndAnUnknownIdAnswersSuccessWithoutAWrite()
    {
        var self = await RunAsync(FarmerId, "farmer", Op("user_block", FarmerId, "create", new Dictionary<string, object>(), FarmerId));
        var ghost = await RunAsync(FarmerId, "farmer", Op("user_block", "nobody", "create", new Dictionary<string, object>(), FarmerId));

        MessageOf(self).Should().StartWith("SYNC_VALIDATION:");
        // The answer never says whether an id exists.
        StatusOf(ghost).Should().Be("success");
        await Users.DidNotReceive().BlockUserAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<int>());
    }

    [Fact]
    public async Task InTheFullApp_TheBlockEntityDoesNotExist()
    {
        var result = await RunAsync(FarmerId, "farmer",
            Op("user_block", BuyerId, "create", new Dictionary<string, object>(), FarmerId), Build(paymentsEnabled: true));

        StatusOf(result).Should().Be("error");
        await Users.DidNotReceive().BlockUserAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<int>());
    }

    // ===== caps =====

    [Fact]
    public async Task TheSendersDayCounter_IsKeyedByUtcDay()
    {
        await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        await Limits.Received(1).IncrementAsync($"MSG_DAY#{BuyerId}#2026-12-20", 2 * 24 * 60 * 60);
        await Limits.Received(1).IncrementAsync($"MSG_NEW_CONVERSATION#{BuyerId}#2026-12-20", 2 * 24 * 60 * 60);
    }

    [Fact]
    public async Task The200thMessageOfTheDay_IsStored_The201stIsRefused()
    {
        RequestIn("accepted");
        Limits.IncrementAsync(Arg.Is<string>(k => k.StartsWith("MSG_DAY#")), Arg.Any<int>()).Returns(200, 201);

        var last = await RunAsync(BuyerId, "buyer", MessageOp("order", OrderId, BuyerId, FarmerId, messageId: "msg-200"));
        var over = await RunAsync(BuyerId, "buyer", MessageOp("order", OrderId, BuyerId, FarmerId, messageId: "msg-201"));

        StatusOf(last).Should().Be("success", last.ToString());
        StatusOf(over).Should().Be("error");
        MessageOf(over).Should().StartWith("MESSAGE_RATE_LIMITED:");
        await Messages.Received(1).CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task The21stNewListingConversationOfTheDay_IsRefused()
    {
        Limits.IncrementAsync(Arg.Is<string>(k => k.StartsWith("MSG_NEW_CONVERSATION#")), Arg.Any<int>()).Returns(20, 21);

        var last = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId, messageId: "msg-20"));
        var over = await RunAsync(BuyerId, "buyer", MessageOp("trip", TripId, BuyerId, TruckerId, messageId: "msg-21"));

        StatusOf(last).Should().Be("success", last.ToString());
        MessageOf(over).Should().StartWith("MESSAGE_RATE_LIMITED:");
        await Messages.Received(1).CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task AMessageInAConversationAlreadyOpen_CostsNoNewConversation()
    {
        Stored("crop", CropId, BuyerId, FarmerId);

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("success");
        await Limits.DidNotReceive().IncrementAsync(Arg.Is<string>(k => k.StartsWith("MSG_NEW_CONVERSATION#")), Arg.Any<int>());
    }

    [Fact]
    public async Task ARequestThread_CostsNoNewConversation()
    {
        RequestIn("created");

        await RunAsync(BuyerId, "buyer", MessageOp("order", OrderId, BuyerId, FarmerId));

        await Limits.DidNotReceive().IncrementAsync(Arg.Is<string>(k => k.StartsWith("MSG_NEW_CONVERSATION#")), Arg.Any<int>());
    }

    [Fact]
    public async Task AResendOfAStoredMessage_IsADuplicate_AndCostsNothing()
    {
        Messages.GetByIdAsync("msg-1").Returns(new Dictionary<string, object> { { "messageId", "msg-1" }, { "senderId", BuyerId } });
        Limits.IncrementAsync(Arg.Any<string>(), Arg.Any<int>()).Returns(999);

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("duplicate");
        await Limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    // ===== report a user =====

    private static SyncOperationRequest UserReport(string reporter, string reported, string reason = "scam")
        => Op("listing_report", $"user#{reported}", "create", new Dictionary<string, object>
        {
            { "listingType", "user" }, { "listingId", reported }, { "reason", reason }
        }, reporter);

    [Fact]
    public async Task AFarmer_ReportsABuyerWhoMessagedThem()
    {
        Stored("crop", CropId, BuyerId, FarmerId);

        var result = await RunAsync(FarmerId, "farmer", UserReport(FarmerId, BuyerId));

        StatusOf(result).Should().Be("success", result.ToString());
        var row = WrittenReports.Should().ContainSingle().Subject;
        row.ListingType.Should().Be("user");
        row.ListingId.Should().Be(BuyerId);
        row.OwnerId.Should().Be(BuyerId);
        row.ReporterId.Should().Be(FarmerId);
        row.Reason.Should().Be("scam");
        row.Status.Should().Be("open");
        await Limits.Received(1).IncrementAsync($"LISTING_REPORT#{FarmerId}#2026-12-20", Arg.Any<int>());
    }

    [Fact]
    public async Task AFarmer_ReportsABuyerWhoSentThemARequest()
    {
        Orders.QueryOrdersAsync(
                farmerId: FarmerId, limit: 50, exclusiveStartKey: Arg.Any<Dictionary<string, Amazon.DynamoDBv2.Model.AttributeValue>?>())
            .Returns((new List<Dictionary<string, object>> { new() { { "orderId", OrderId }, { "buyerId", BuyerId }, { "farmerId", FarmerId } } },
                (Dictionary<string, Amazon.DynamoDBv2.Model.AttributeValue>?)null));

        var result = await RunAsync(FarmerId, "farmer", UserReport(FarmerId, BuyerId));

        StatusOf(result).Should().Be("success", result.ToString());
        WrittenReports.Should().ContainSingle();
    }

    [Fact]
    public async Task ABuyer_ReportsAFarmerWhoRepliedToThem()
    {
        Stored("crop", CropId, FarmerId, BuyerId);

        var result = await RunAsync(BuyerId, "buyer", UserReport(BuyerId, FarmerId, "offensive"));

        StatusOf(result).Should().Be("success", result.ToString());
    }

    [Fact]
    public async Task AUserWhoNeverContactedTheReporter_CannotBeReported()
    {
        // The buyer wrote to another farmer, never to this one.
        Stored("crop", "crop-other", BuyerId, OtherFarmerId);

        var result = await RunAsync(FarmerId, "farmer", UserReport(FarmerId, BuyerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("SYNC_VALIDATION:");
        WrittenReports.Should().BeEmpty();
        await Limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    [Fact]
    public async Task AUserReport_SharesTheDailyLimitOfListingReports()
    {
        Stored("crop", CropId, BuyerId, FarmerId);
        Limits.IncrementAsync(Arg.Any<string>(), Arg.Any<int>()).Returns(11);

        var result = await RunAsync(FarmerId, "farmer", UserReport(FarmerId, BuyerId));

        MessageOf(result).Should().StartWith("SYNC_VALIDATION: report limit reached.");
        WrittenReports.Should().BeEmpty();
    }

    [Fact]
    public async Task TheSameUser_IsReportedOnce()
    {
        Stored("crop", CropId, BuyerId, FarmerId);
        Reports.ExistsAsync(BuyerId, FarmerId).Returns(true);

        var result = await RunAsync(FarmerId, "farmer", UserReport(FarmerId, BuyerId));

        StatusOf(result).Should().Be("duplicate");
        WrittenReports.Should().BeEmpty();
    }

    [Fact]
    public async Task NobodyReportsThemselves()
    {
        var result = await RunAsync(FarmerId, "farmer", UserReport(FarmerId, FarmerId));

        MessageOf(result).Should().StartWith("SYNC_VALIDATION:");
        WrittenReports.Should().BeEmpty();
    }

    [Fact]
    public async Task InTheFullApp_AUserReportIsRefused()
    {
        Stored("crop", CropId, FarmerId, BuyerId);

        var result = await RunAsync(BuyerId, "buyer", UserReport(BuyerId, FarmerId), Build(paymentsEnabled: true));

        StatusOf(result).Should().Be("error");
        WrittenReports.Should().BeEmpty();
    }

    [Fact]
    public async Task ABuyer_StillReportsAListing()
    {
        var result = await RunAsync(BuyerId, "buyer", Op("listing_report", $"crop#{CropId}", "create", new Dictionary<string, object>
        {
            { "listingType", "crop" }, { "listingId", CropId }, { "reason", "misleading" }
        }));

        StatusOf(result).Should().Be("success", result.ToString());
        WrittenReports.Should().ContainSingle().Which.OwnerId.Should().Be(FarmerId);
    }

    // ===== 1.1.2: an account held for review opens no new conversation =====

    [Theory]
    [InlineData("crop", CropId, FarmerId)]
    [InlineData("trip", TripId, TruckerId)]
    public async Task ABuyerHeldForReview_CannotOpenAListingConversation(string contextType, string contextId, string ownerId)
    {
        HeldForReview(BuyerId);

        var result = await RunAsync(BuyerId, "buyer", MessageOp(contextType, contextId, BuyerId, ownerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("FRAUD_ACCOUNT_HELD:");
        await NoMessageStored();
        WriterMarkers.Should().BeEmpty();
        await Limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    [Fact]
    public async Task ABuyerHeldForReview_StillWritesOnAThreadThatExists()
    {
        HeldForReview(BuyerId);
        Stored("crop", CropId, BuyerId, FarmerId);

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("success", result.ToString());
    }

    [Fact]
    public async Task ABuyerWhoIsNotHeld_OpensAConversation_WithTheRiskGateOn()
    {
        HeldForReview(OtherBuyerId);

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("success", result.ToString());
    }
}
