using System.Text.Json;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md 1.1.0): what the server review tightened. A request is no way
/// around a block or a quota, a dead listing takes no new conversation, the contact checks read a
/// bounded number of rows, the caps fail closed, and an order from the full app keeps its rules.
/// </summary>
public class LiteHardeningTests : LiteSyncTestBase
{
    private static Dictionary<string, object> RequestData() => new()
    {
        { "buyerId", BuyerId }, { "farmerId", FarmerId }, { "listingId", CropId },
        { "buyerName", "Selam Traders" }, { "farmerName", "Abebe Kebede" },
        { "cropType", "teff" }, { "quantity", 5 }, { "pricePerUnit", 45.5 }
    };

    private Task<JsonElement> CreateRequestAsync(SyncFunction? function = null)
        => RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", RequestData()), function);

    // ===== a request: block and day cap =====

    [Fact]
    public async Task ABuyerTheFarmerBlocked_CannotSendARequest()
    {
        Blocks(FarmerId, BuyerId);

        var result = await CreateRequestAsync();

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("ORDER_BLOCKED:");
        await Orders.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
        // A refused request costs no quota.
        await Limits.DidNotReceive().IncrementAsync(Arg.Is<string>(k => k.StartsWith("ORDER_REQUEST_DAY#")), Arg.Any<int>());
    }

    [Fact]
    public async Task ABuyerSomeoneElseBlocked_StillSendsARequest()
    {
        Blocks(OtherFarmerId, BuyerId);
        Blocks(BuyerId, FarmerId);

        StatusOf(await CreateRequestAsync()).Should().Be("success");
    }

    [Fact]
    public async Task ARequest_CountsOnTheBuyersUtcDay()
    {
        await CreateRequestAsync();

        await Limits.Received(1).IncrementAsync("ORDER_REQUEST_DAY#buyer-1#2026-12-20", Arg.Any<int>());
    }

    [Fact]
    public async Task TheTwentyFirstRequestOfADay_IsRefused()
    {
        Limits.IncrementAsync(Arg.Is<string>(k => k.StartsWith("ORDER_REQUEST_DAY#")), Arg.Any<int>()).Returns(20);
        StatusOf(await CreateRequestAsync()).Should().Be("success");

        Limits.IncrementAsync(Arg.Is<string>(k => k.StartsWith("ORDER_REQUEST_DAY#")), Arg.Any<int>()).Returns(21);
        var refused = await CreateRequestAsync();

        MessageOf(refused).Should().StartWith("ORDER_RATE_LIMITED:");
        await Orders.Received(1).CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task AResentRequest_CostsNoQuota()
    {
        RequestIn("created");
        Orders.CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>())
            .Returns(AuthResult<Dictionary<string, object>>.Failure(409, "SYNC_CONFLICT", "exists"));

        var result = await CreateRequestAsync();

        StatusOf(result).Should().Be("conflict");
        await Limits.DidNotReceive().IncrementAsync(Arg.Is<string>(k => k.StartsWith("ORDER_REQUEST_DAY#")), Arg.Any<int>());
    }

    [Fact]
    public async Task WithoutTheCounterTable_NoRequestIsWritten_AndTheClientRetries()
    {
        var function = new SyncFunction(SyncMeta, Crops, Dynamo, TripsTable, DeliveriesTable,
            userRepo: Users, orderRepo: Orders, messageRepo: Messages)
        {
            PaymentsEnabled = false
        };

        var result = await CreateRequestAsync(function);

        StatusOf(result).Should().Be("error");
        // No permanent prefix: the client keeps the request and retries.
        MessageOf(result).Should().NotContain(":");
        await Orders.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task WhenTheCounterFails_NoRequestIsWritten()
    {
        Limits.IncrementAsync(Arg.Is<string>(k => k.StartsWith("ORDER_REQUEST_DAY#")), Arg.Any<int>())
            .ThrowsAsync(new InvalidOperationException("throttled"));

        var result = await CreateRequestAsync();

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().NotContain(":");
        await Orders.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task InTheFullApp_AnOrderIsNeitherBlockedNorCounted()
    {
        Blocks(FarmerId, BuyerId);

        var result = await CreateRequestAsync(Build(paymentsEnabled: true));

        result.ToString().Should().NotContain("ORDER_BLOCKED").And.NotContain("ORDER_RATE_LIMITED");
        await Limits.DidNotReceive().IncrementAsync(Arg.Is<string>(k => k.StartsWith("ORDER_REQUEST_DAY#")), Arg.Any<int>());
    }

    // ===== a suspended owner (lite-mode.md 1.1.3 section 7) =====

    [Fact]
    public async Task ARequestToASuspendedFarmer_IsRefused_WithTheReputationFlagOff()
    {
        UserRows[FarmerId] = UserRows[FarmerId] with { Suspended = true };

        var result = await CreateRequestAsync();

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().Contain("This farmer or trucker can't take new orders right now.");
        await Orders.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task ARequestToARestrictedFarmer_StillNeedsTheReputationFlag()
    {
        Restricted(FarmerId);

        StatusOf(await CreateRequestAsync()).Should().Be("success");
    }

    [Fact]
    public async Task InTheFullApp_WithTheFlagOff_ASuspendedFarmerIsNotChecked()
    {
        UserRows[FarmerId] = UserRows[FarmerId] with { Suspended = true };

        var result = await CreateRequestAsync(Build(paymentsEnabled: true));

        MessageOf(result).Should().NotContain("can't take new orders");
    }

    [Theory]
    [InlineData("crop", CropId, FarmerId)]
    [InlineData("trip", TripId, TruckerId)]
    public async Task ABuyersFirstMessage_ToASuspendedOwner_IsRefused_AndCostsNoQuota(
        string contextType, string contextId, string ownerId)
    {
        UserRows[ownerId] = UserRows[ownerId] with { Suspended = true };

        var result = await RunAsync(BuyerId, "buyer", MessageOp(contextType, contextId, BuyerId, ownerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().Be(SyncFunction.LiteOwnerUnavailableMessage);
        await NoMessageStored();
        await Limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    [Fact]
    public async Task AnExistingThread_WithASuspendedOwner_GoesOn()
    {
        Stored("crop", CropId, BuyerId, FarmerId);
        UserRows[FarmerId] = UserRows[FarmerId] with { Suspended = true };

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("success");
    }

    // ===== chat: the first message needs an active listing =====

    [Theory]
    [InlineData("deleted")]
    [InlineData("sold")]
    public async Task ABuyersFirstMessage_OnADeletedOrInactiveCrop_IsRefused(string status)
    {
        CropRow!["status"] = status;

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().Be(SyncFunction.LiteListingInactiveMessage);
        await NoMessageStored();
    }

    [Fact]
    public async Task ABuyersFirstMessage_OnATripThatIsNotOpen_IsRefused()
    {
        TripRow!["status"] = new AttributeValue { S = "completed" };

        var result = await RunAsync(BuyerId, "buyer", MessageOp("trip", TripId, BuyerId, TruckerId));

        MessageOf(result).Should().Be(SyncFunction.LiteListingInactiveMessage);
        await NoMessageStored();
    }

    [Fact]
    public async Task AnExistingThread_GoesOnAfterTheListingIsDeleted_ForBothSides()
    {
        Stored("crop", CropId, BuyerId, FarmerId);
        CropRow!["status"] = "deleted";

        var buyer = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));
        var farmer = await RunAsync(FarmerId, "farmer", MessageOp("crop", CropId, FarmerId, BuyerId));

        StatusOf(buyer).Should().Be("success", buyer.ToString());
        StatusOf(farmer).Should().Be("success", farmer.ToString());
    }

    [Fact]
    public async Task ASecondBuyer_CannotStartOnTheDeletedListing_WhileTheFirstThreadGoesOn()
    {
        Stored("crop", CropId, BuyerId, FarmerId);
        CropRow!["status"] = "deleted";

        var result = await RunAsync(OtherBuyerId, "buyer", MessageOp("crop", CropId, OtherBuyerId, FarmerId));

        MessageOf(result).Should().Be(SyncFunction.LiteListingInactiveMessage);
    }

    // ===== chat: the owner's reply does not depend on how recent the buyer's message is =====

    [Fact]
    public async Task TheOwner_StillRepliesAfterHundredsOfTheirOwnMessages_WithOneBoundedCheck()
    {
        Stored("crop", CropId, BuyerId, FarmerId);
        for (var i = 0; i < 400; i++)
        {
            Stored("crop", CropId, FarmerId, BuyerId, $"msg-own-{i}");
        }

        var result = await RunAsync(FarmerId, "farmer", MessageOp("crop", CropId, FarmerId, BuyerId));

        StatusOf(result).Should().Be("success", result.ToString());
        await Messages.Received(1).HasWrittenInConversationAsync(
            ConversationId("crop", CropId, BuyerId, FarmerId), BuyerId, Arg.Is<int>(max => max <= 1000));
        await Messages.DidNotReceive().QueryByConversationAsync(
            Arg.Any<string>(), Arg.Any<int>(), Arg.Is<Dictionary<string, AttributeValue>?>(k => k != null));
    }

    // ===== chat: the owner's reply does not depend on the clocks of the two phones =====
    // createdAt is the sender's phone clock and the thread is read in createdAt order, so the
    // buyer's first message may sort after any number of the owner's replies.

    [Fact]
    public async Task ABuyersFirstMessage_MarksTheConversation_BeforeItIsStored()
    {
        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("success", result.ToString());
        WriterMarkers.Should().BeEquivalentTo(new[] { (ConversationId("crop", CropId, BuyerId, FarmerId), BuyerId) });
        Received.InOrder(() =>
        {
            Messages.MarkConversationWriterAsync(ConversationId("crop", CropId, BuyerId, FarmerId), BuyerId);
            Messages.CreateAsync("msg-1", Arg.Any<Dictionary<string, object>>());
        });
    }

    [Fact]
    public async Task AnOwnerWhoseClockIsFarBehind_StillReplies_PastThirtyOfTheirOwnMessages()
    {
        // The buyer opens the thread through the server; the owner's phone says 2001.
        var opened = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));
        Stored("crop", CropId, BuyerId, FarmerId, "msg-1", createdAt: "2026-12-20T09:30:00Z");
        for (var i = 0; i < 45; i++)
        {
            Stored("crop", CropId, FarmerId, BuyerId, $"msg-own-{i}", createdAt: $"2001-01-01T00:{i:00}:00Z");
        }

        var reply = await RunAsync(FarmerId, "farmer",
            MessageOp("crop", CropId, FarmerId, BuyerId, messageId: "msg-reply", createdAt: "2001-01-01T01:00:00Z"));

        StatusOf(opened).Should().Be("success", opened.ToString());
        StatusOf(reply).Should().Be("success", reply.ToString());
        // The 30 oldest rows of the thread are all the owner's: the answer came from the marker.
        Conversation.OrderBy(m => m["createdAt"].ToString(), StringComparer.Ordinal).Take(30)
            .Should().OnlyContain(m => m["senderId"].ToString() == FarmerId);
    }

    [Fact]
    public async Task ABuyerWhoseClockIsFarAhead_IsStillRepliedTo_PastThirtyOwnerMessages()
    {
        // The buyer's phone says 2031, so their message sorts after every reply the owner sends.
        var opened = await RunAsync(BuyerId, "buyer",
            MessageOp("trip", TripId, BuyerId, TruckerId, createdAt: "2031-06-01T08:00:00Z"));
        Stored("trip", TripId, BuyerId, TruckerId, "msg-1", createdAt: "2031-06-01T08:00:00Z");
        for (var i = 0; i < 45; i++)
        {
            Stored("trip", TripId, TruckerId, BuyerId, $"msg-own-{i}", createdAt: $"2026-12-20T10:{i:00}:00Z");
        }

        var reply = await RunAsync(TruckerId, "trucker", MessageOp("trip", TripId, TruckerId, BuyerId, messageId: "msg-reply"));

        StatusOf(opened).Should().Be("success", opened.ToString());
        StatusOf(reply).Should().Be("success", reply.ToString());
        Conversation.OrderBy(m => m["createdAt"].ToString(), StringComparer.Ordinal).Take(30)
            .Should().OnlyContain(m => m["senderId"].ToString() == TruckerId);
    }

    [Fact]
    public async Task AThreadFromBeforeTheMarkers_WithAnOwnerClockBehind_IsFoundAndMarked()
    {
        Stored("crop", CropId, BuyerId, FarmerId, "msg-buyer", createdAt: "2026-12-19T10:00:00Z");
        for (var i = 0; i < 45; i++)
        {
            Stored("crop", CropId, FarmerId, BuyerId, $"msg-own-{i}", createdAt: $"2001-01-01T00:{i:00}:00Z");
        }

        var reply = await RunAsync(FarmerId, "farmer", MessageOp("crop", CropId, FarmerId, BuyerId));

        StatusOf(reply).Should().Be("success", reply.ToString());
        WriterMarkers.Should().Contain((ConversationId("crop", CropId, BuyerId, FarmerId), BuyerId));
    }

    [Fact]
    public async Task AnOwner_StillCannotWriteFirst_WhateverTheirClockSays()
    {
        var result = await RunAsync(FarmerId, "farmer",
            MessageOp("crop", CropId, FarmerId, BuyerId, createdAt: "2001-01-01T00:00:00Z"));

        MessageOf(result).Should().StartWith("MESSAGE_FORBIDDEN:");
        WriterMarkers.Should().BeEmpty();
        await NoMessageStored();
    }

    [Fact]
    public async Task WhenTheMarkerCannotBeWritten_TheFirstMessageIsNotStored_AndTheClientRetries()
    {
        Messages.MarkConversationWriterAsync(Arg.Any<string>(), Arg.Any<string>())
            .Returns(Task.FromException(new InvalidOperationException("table unreachable")));

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().NotContain(":");
        await NoMessageStored();
    }

    // ===== caps fail closed =====

    [Fact]
    public async Task WithoutTheCounterTable_NoMessageIsStored_AndTheClientRetries()
    {
        var function = new SyncFunction(SyncMeta, Crops, Dynamo, TripsTable, DeliveriesTable,
            userRepo: Users, orderRepo: Orders, messageRepo: Messages)
        {
            PaymentsEnabled = false
        };

        var result = await RunAsync(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId), function);

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().NotContain(":");
        await NoMessageStored();
    }

    // ===== report a user: the contact check is bounded =====

    private static SyncOperationRequest UserReport(string reporter, string reported)
        => Op("listing_report", $"user#{reported}", "create", new Dictionary<string, object>
        {
            { "listingType", "user" }, { "listingId", reported }, { "reason", "scam" }
        }, reporter);

    [Fact]
    public async Task TheContactCheck_LooksAtABoundedNumberOfMessages_NeverTheWholeInbox()
    {
        Stored("crop", CropId, BuyerId, FarmerId);

        var result = await RunAsync(FarmerId, "farmer", UserReport(FarmerId, BuyerId));

        StatusOf(result).Should().Be("success", result.ToString());
        await Messages.Received(1).HasRecentMessageFromAsync(FarmerId, BuyerId, SyncFunction.LiteReportMessagesEvaluated);
        SyncFunction.LiteReportMessagesEvaluated.Should().BeLessThanOrEqualTo(1000);
        await Messages.DidNotReceive().QueryByRecipientSinceAsync(Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<int>());
        await Messages.DidNotReceive().QueryBySenderSinceAsync(Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<int>());
    }

    [Fact]
    public async Task WithoutAMessageOrARequest_TheReportIsRefused_AfterABoundedNumberOfReads()
    {
        // The reporter has more requests than the check will ever page through.
        Orders.QueryOrdersAsync(
                Arg.Any<string?>(), Arg.Any<string?>(), Arg.Any<string?>(), Arg.Any<string?>(),
                Arg.Any<string?>(), Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>())
            .Returns((new List<Dictionary<string, object>>(),
                (Dictionary<string, AttributeValue>?)new Dictionary<string, AttributeValue> { ["orderId"] = new() { S = "more" } }));

        var result = await RunAsync(FarmerId, "farmer", UserReport(FarmerId, OtherBuyerId));

        MessageOf(result).Should().StartWith("SYNC_VALIDATION:");
        WrittenReports.Should().BeEmpty();
        Orders.ReceivedCalls().Count(c => c.GetMethodInfo().Name == nameof(IOrderRepository.QueryOrdersAsync))
            .Should().BeLessThanOrEqualTo(10);
    }

    // ===== reveal: behind the per-minute limiter =====

    private static APIGatewayProxyRequest Reveal() => new()
    {
        HttpMethod = "POST",
        Path = "/contact/reveal",
        Body = "{\"listingType\":\"crop\",\"listingId\":\"crop-1\"}",
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = new APIGatewayCustomAuthorizerContext { { "userId", BuyerId }, { "custom:role", "buyer" } }
        }
    };

    private SyncFunction WithLimiter(IRateLimitService limiter) =>
        new(SyncMeta, Crops, Dynamo, TripsTable, DeliveriesTable,
            userRepo: Users, orderRepo: Orders, transactionAuditRepo: Audit, messageRepo: Messages,
            rateLimitService: limiter)
        {
            PaymentsEnabled = false,
            ReportRateLimits = Limits,
            ReportClock = () => Now
        };

    [Fact]
    public async Task AReveal_PastThePerMinuteLimit_Is429_AndNothingIsRead()
    {
        var limiter = Substitute.For<IRateLimitService>();
        limiter.CheckSyncAllowedAsync(BuyerId)
            .Returns(AuthResult<bool>.Failure(429, "SYNC_RATE_LIMITED", "Too many requests.", retryAfterSeconds: 60));

        var response = await WithLimiter(limiter).FunctionHandler(Reveal(), Context);

        response.StatusCode.Should().Be(429);
        response.Body.Should().NotContain("+251");
        await limiter.DidNotReceive().RecordSyncAsync(Arg.Any<string>());
        await Users.DidNotReceive().GetUserByIdAsync(Arg.Any<string>(), Arg.Any<bool>());
        await Audit.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task AnAllowedReveal_CountsInTheSameWindowAsSync()
    {
        var limiter = Substitute.For<IRateLimitService>();
        limiter.CheckSyncAllowedAsync(BuyerId).Returns(AuthResult<bool>.Success(true));

        var response = await WithLimiter(limiter).FunctionHandler(Reveal(), Context);

        response.StatusCode.Should().Be(200, response.Body);
        await limiter.Received(1).RecordSyncAsync(BuyerId);
    }

    // ===== an order from the full app keeps the full rule =====

    private async Task<JsonElement> DeleteListingWith(Dictionary<string, object> order)
    {
        Orders.QueryByListingAsync(CropId).Returns(new List<Dictionary<string, object>> { order });
        Crops.DeleteAsync(CropId, 1).Returns(AuthResult<Dictionary<string, object>>.Success(
            new Dictionary<string, object> { { "cropId", CropId }, { "status", "deleted" }, { "version", "2" } }));
        return await RunAsync(FarmerId, "farmer",
            Op("crop_listing", CropId, "delete", new Dictionary<string, object> { { "version", 1 } }, FarmerId));
    }

    [Theory]
    [InlineData("funded", null)]
    [InlineData("payment_submitted", null)]
    [InlineData("accepted", "2026-12-01T08:00:00Z")]
    public async Task AnOrderOfTheFullAppThatHoldsMoney_StillBlocksDeletingItsListing(string status, string? paymentVerifiedAt)
    {
        var order = new Dictionary<string, object> { { "orderId", OrderId }, { "listingId", CropId }, { "status", status } };
        if (paymentVerifiedAt != null)
        {
            order["paymentVerifiedAt"] = paymentVerifiedAt;
        }

        var result = await DeleteListingWith(order);

        StatusOf(result).Should().Be("error");
        result.ToString().Should().Contain("order(s) in progress");
        await Crops.DidNotReceive().DeleteAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    [Fact]
    public async Task AnAcceptedRequest_WithoutAnyPaymentMark_DoesNotBlockDeletingItsListing()
    {
        var result = await DeleteListingWith(
            new Dictionary<string, object> { { "orderId", OrderId }, { "listingId", CropId }, { "status", "accepted" } });

        StatusOf(result).Should().Be("success", result.ToString());
    }
}
