using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Integration;

/// <summary>
/// ESC-03 against real DynamoDB (LocalStack in CI): the condition expressions the money
/// depends on, evaluated by DynamoDB itself instead of mocked. The settlement lock, the
/// verdict write, the order and delivery mirror, the hourly sweep, a manual admin settlement,
/// the live-gateway manual payout close, and a sweep-versus-admin race.
/// </summary>
[Collection(LocalDynamoDbCollection.Name)]
[Trait("Category", "Integration")]
public sealed class DisputeSettlementDynamoDbTests
{
    private const string CreatedAt = "2026-10-01T10:00:00.0000000Z";
    private const string BuyerId = "buyer-it";
    private const string FarmerId = "farmer-it";

    private readonly LocalDynamoDbFixture _db;
    private readonly ITelebirrGateway _gateway = Substitute.For<ITelebirrGateway>();
    private int _releases;
    private int _refunds;

    public DisputeSettlementDynamoDbTests(LocalDynamoDbFixture db)
    {
        _db = db;
        _gateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>()).Returns(_ =>
        {
            Interlocked.Increment(ref _releases);
            return new ReleaseFundsResponse { Success = true, TelebirrRef = $"GW-REL-{Guid.NewGuid():N}" };
        });
        _gateway.RefundFundsAsync(Arg.Any<RefundFundsRequest>()).Returns(_ =>
        {
            Interlocked.Increment(ref _refunds);
            return new RefundFundsResponse { Success = true, TelebirrRef = $"GW-REF-{Guid.NewGuid():N}" };
        });
    }

    private IAmazonDynamoDB Ddb => _db.Client;
    private EscrowRepository EscrowRepo => new(Ddb, _db.Escrows);
    private EscrowAuditRepository AuditRepo => new(Ddb, _db.EscrowAudit);
    private OrderRepository OrderRepo => new(Ddb, _db.Orders);
    private DeliveryRepository DeliveryRepo => new(Ddb, _db.Deliveries);
    private TransactionAuditRepository TxRepo => new(Ddb, _db.TransactionAudit);
    private CropRepository CropRepo => new(Ddb, _db.Crops);

    private readonly List<string> _alarms = new();

    private EscrowService Service(ITelebirrGateway? gateway = null, IOrderRepository? orderRepo = null) => new(
        EscrowRepo, AuditRepo, new EscrowIdempotencyRepository(Ddb, _db.Idempotency), gateway ?? _gateway,
        userRepo: null, orderRepo ?? OrderRepo, DeliveryRepo, orderCheckoutRepo: null, transactionAuditRepo: TxRepo,
        cropRepo: CropRepo)
    {
        AlarmLog = line => { lock (_alarms) { _alarms.Add(line); } }
    };

    private static string NewId(string prefix) => $"{prefix}-{Guid.NewGuid():N}";

    private static AttributeValue S(string value) => new() { S = value };
    private static AttributeValue N(string value) => new() { N = value };

    private async Task<string> SeedEscrowAsync(
        string status, string? orderId = null, string? deliveryId = null, string? resolution = null,
        bool swept = false, (string Key, string Value)[]? extra = null)
    {
        var escrowId = NewId("escrow-it");
        var item = new Dictionary<string, AttributeValue>
        {
            ["escrowId"] = S(escrowId),
            ["createdAt"] = S(CreatedAt),
            ["status"] = S(status),
            ["buyerId"] = S(BuyerId),
            ["farmerId"] = S(FarmerId),
            ["amount"] = N("8000"),
            ["commission"] = N("200"),
            ["farmerPayout"] = N("7800"),
            ["currency"] = S("ETB"),
            ["telebirrHoldRef"] = S("HOLD-IT"),
            ["disputedBy"] = S(BuyerId),
            ["version"] = N("3")
        };
        if (orderId != null) item["orderId"] = S(orderId);
        if (deliveryId != null) item["deliveryId"] = S(deliveryId);
        if (resolution != null)
        {
            item["disputeResolution"] = S(resolution);
            item["disputeResolvedAt"] = S("2026-10-05T10:00:00.0000000Z");
        }

        // Only rows meant for the hourly sweep sit in StatusExpiresIndex, so a sweep run never
        // picks up another test's escrow.
        if (swept) item["expiresAt"] = S("2026-10-08T10:00:00.0000000Z");
        foreach (var (key, value) in extra ?? []) item[key] = S(value);

        await Ddb.PutItemAsync(new PutItemRequest { TableName = _db.Escrows, Item = item });
        return escrowId;
    }

    private async Task<string> SeedOrderAsync(
        string status, int version, string? activeDeliveryId = null, string? listingId = null)
    {
        var orderId = NewId("order-it");
        var item = new Dictionary<string, AttributeValue>
        {
            ["orderId"] = S(orderId), ["createdAt"] = S(CreatedAt), ["status"] = S(status),
            ["buyerId"] = S(BuyerId), ["farmerId"] = S(FarmerId), ["version"] = N(version.ToString())
        };
        if (activeDeliveryId != null) item["activeDeliveryId"] = S(activeDeliveryId);
        if (listingId != null)
        {
            item["listingId"] = S(listingId);
            item["quantity"] = N("300"); // kg, 3 quintals
        }
        await Ddb.PutItemAsync(new PutItemRequest { TableName = _db.Orders, Item = item });
        return orderId;
    }

    private async Task<string> SeedDeliveryAsync(string status, string? orderId = null)
    {
        var deliveryId = NewId("delivery-it");
        var item = new Dictionary<string, AttributeValue>
        {
            ["deliveryId"] = S(deliveryId), ["tripId"] = S("trip-it"), ["status"] = S(status),
            ["createdAt"] = S(CreatedAt), ["version"] = N("2")
        };
        if (orderId != null) item["orderId"] = S(orderId);
        await Ddb.PutItemAsync(new PutItemRequest { TableName = _db.Deliveries, Item = item });
        return deliveryId;
    }

    private async Task<string> SeedListingAsync(double quintals)
    {
        var cropId = NewId("crop-it");
        await Ddb.PutItemAsync(new PutItemRequest
        {
            TableName = _db.Crops,
            Item = new Dictionary<string, AttributeValue>
            {
                ["cropId"] = S(cropId), ["createdAt"] = S(CreatedAt), ["status"] = S("reserved"),
                ["quantity"] = N(quintals.ToString(System.Globalization.CultureInfo.InvariantCulture)), ["version"] = N("4")
            }
        });
        return cropId;
    }

    private async Task MakeSweepableAsync(string escrowId) => await Ddb.UpdateItemAsync(new UpdateItemRequest
    {
        TableName = _db.Escrows,
        Key = new Dictionary<string, AttributeValue> { ["escrowId"] = S(escrowId), ["createdAt"] = S(CreatedAt) },
        UpdateExpression = "SET expiresAt = :e",
        ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":e"] = S("2026-10-08T10:00:00.0000000Z") }
    });

    private async Task SweepAsync(int runs = 1)
    {
        var cron = new EscrowCronFunction(Service(), EscrowRepo, AuditRepo, _gateway, DeliveryRepo, OrderRepo, CropRepo);
        for (var run = 0; run < runs; run++)
        {
            var response = await cron.FunctionHandler(
                new APIGatewayProxyRequest { Body = "{\"action\":\"auto_release_and_refund\"}" }, new TestLambdaContext());
            response.StatusCode.Should().Be(200, response.Body);
        }
    }

    private async Task<Dictionary<string, object>> EscrowAsync(string id) => (await EscrowRepo.GetByIdAsync(id, true))!;
    private async Task<Dictionary<string, object>> OrderAsync(string id) => (await OrderRepo.GetByIdAsync(id, true))!;
    private async Task<Dictionary<string, object>> DeliveryAsync(string id) => (await DeliveryRepo.GetByIdAsync(id, true))!;

    private static string? Str(Dictionary<string, object> item, string key)
        => item.TryGetValue(key, out var value) ? value?.ToString() : null;

    private async Task<List<string>> AuditActionsAsync(string escrowId)
        => (await AuditRepo.GetAuditTrailAsync(escrowId)).Select(a => a["action"].ToString()!).ToList();

    // ──────────────────────────────────────────────
    // The settlement lock: the exact status, never a set
    // ──────────────────────────────────────────────

    [LocalDynamoDbTheory]
    [InlineData("escrowed", "escrowed", true)]
    [InlineData("dispute_resolved", "dispute_resolved", true)]
    [InlineData("dispute_resolved", "escrowed", false)]
    [InlineData("escrowed", "dispute_resolved", false)]
    [InlineData("disputed", "disputed", false)]
    [InlineData("initiated", "initiated", false)]
    [InlineData("released", "released", false)]
    [InlineData("completed", "completed", false)]
    [InlineData("refunded", "refunded", false)]
    [InlineData("held", "held", false)]
    public async Task Lock_AcquiresOnlyOnTheSettleableStatusTheCallerValidated(
        string status, string expected, bool acquires)
    {
        var escrowId = await SeedEscrowAsync(status);

        var acquired = await EscrowRepo.TryAcquireSettlementLockAsync(escrowId, CreatedAt, "refund", expected);

        acquired.Should().Be(acquires);
        Str(await EscrowAsync(escrowId), "settlementLock").Should().Be(acquires ? "refund" : null);
    }

    [LocalDynamoDbFact]
    public async Task Lock_RefusedWhileAnotherSettlementHoldsIt_OrAManualPayoutIsOpen()
    {
        var locked = await SeedEscrowAsync("dispute_resolved", extra: [("settlementLock", "release")]);
        var queued = await SeedEscrowAsync("dispute_resolved", extra: [("manualPayout", "open")]);

        (await EscrowRepo.TryAcquireSettlementLockAsync(locked, CreatedAt, "refund", "dispute_resolved")).Should().BeFalse();
        (await EscrowRepo.TryAcquireSettlementLockAsync(queued, CreatedAt, "refund", "dispute_resolved")).Should().BeFalse();
        Str(await EscrowAsync(locked), "settlementLock").Should().Be("release");
    }

    [LocalDynamoDbFact]
    public async Task DisputedWrite_RefusedWhileASettlementHoldsTheLock()
    {
        var locked = await SeedEscrowAsync("escrowed", extra: [("settlementLock", "release")]);
        var free = await SeedEscrowAsync("escrowed");

        var act = () => EscrowRepo.UpdateStatusAsync(locked, CreatedAt, "disputed", "escrowed");
        await act.Should().ThrowAsync<ConditionalCheckFailedException>();
        await EscrowRepo.UpdateStatusAsync(free, CreatedAt, "disputed", "escrowed");

        Str(await EscrowAsync(locked), "status").Should().Be("escrowed");
        Str(await EscrowAsync(free), "status").Should().Be("disputed");
    }

    // ──────────────────────────────────────────────
    // The verdict, through the admin Lambda
    // ──────────────────────────────────────────────

    private AdminFunction Admin() => new(
        Ddb, _db.Users, _db.Orders, _db.Escrows, _db.Deliveries, _db.EscrowAudit, _db.TransactionAudit);

    private static APIGatewayProxyRequest Verdict(string escrowId, string resolution, string action) => new()
    {
        HttpMethod = "POST",
        Path = $"/admin/disputes/{escrowId}/resolve",
        Body = JsonSerializer.Serialize(new { resolution, action }),
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-it" }, { "cognito:groups", "admin" } }
        }
    };

    private const string DispositionReason = "Truck turned back at Adama with the bags.";

    /// <summary>FUP-16: a verdict with a disposition and the admin's reason.</summary>
    private static APIGatewayProxyRequest Verdict(string escrowId, string resolution, string disposition, bool withReason) => new()
    {
        HttpMethod = "POST",
        Path = $"/admin/disputes/{escrowId}/resolve",
        Body = JsonSerializer.Serialize(new
        {
            resolution,
            action = resolution == "farmer_wins" ? "release" : "refund",
            disposition,
            reason = withReason ? DispositionReason : null
        }),
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-it" }, { "cognito:groups", "admin" } }
        }
    };

    [LocalDynamoDbFact]
    public async Task Verdict_MovesEscrowOrderAndDelivery_AndAReplayWritesNothingNew()
    {
        var deliveryId = await SeedDeliveryAsync("delivered");
        var orderId = await SeedOrderAsync("delivered", 3, deliveryId);
        var escrowId = await SeedEscrowAsync("disputed", orderId, deliveryId);

        var response = await Admin().FunctionHandler(Verdict(escrowId, "buyer_wins", "refund"), new TestLambdaContext());

        response.StatusCode.Should().Be(200, response.Body);
        var escrow = await EscrowAsync(escrowId);
        Str(escrow, "status").Should().Be("dispute_resolved");
        Str(escrow, "disputeResolution").Should().Be("buyer_wins");
        Str(escrow, "disputeResolvedBy").Should().Be("admin-it");
        var order = await OrderAsync(orderId);
        Str(order, "status").Should().Be("dispute_resolved");
        Str(order, "version").Should().Be("5");
        var delivery = await DeliveryAsync(deliveryId);
        Str(delivery, "status").Should().Be("disputed");
        Str(delivery, "disputeResolution").Should().Be("buyer_wins");
        var deliveryVersion = Str(delivery, "version");
        var txRows = await TxRepo.GetByTransactionAsync(orderId);
        txRows.Select(r => $"{r["entityType"]}:{r["action"]}").Should().BeEquivalentTo(
            "escrow:admin_dispute_resolved", "order:dispute", "order:dispute_resolved",
            "delivery:dispute", "delivery:dispute_resolved", "label:outcome_label");

        // The same verdict again (a double click): 200, the escrow's real status, nothing new.
        var replay = await Admin().FunctionHandler(Verdict(escrowId, "buyer_wins", "refund"), new TestLambdaContext());

        replay.StatusCode.Should().Be(200, replay.Body);
        replay.Body.Should().Contain("Verdict already recorded.");
        Str(await DeliveryAsync(deliveryId), "version").Should().Be(deliveryVersion);
        (await TxRepo.GetByTransactionAsync(orderId)).Should().HaveCount(txRows.Count);
        (await AuditActionsAsync(escrowId)).Should().Equal("admin_dispute_resolved");

        // Another verdict is refused.
        var other = await Admin().FunctionHandler(Verdict(escrowId, "farmer_wins", "release"), new TestLambdaContext());
        other.StatusCode.Should().Be(409);
        other.Body.Should().Contain("ADMIN_010");
    }

    [LocalDynamoDbFact]
    public async Task Verdict_OrderLeftBehindADeliveredDelivery_IsAdvancedThenResolved()
    {
        var deliveryId = await SeedDeliveryAsync("delivered");
        var orderId = await SeedOrderAsync("in_transit", 4, deliveryId);
        var escrowId = await SeedEscrowAsync("disputed", orderId, deliveryId);

        var response = await Admin().FunctionHandler(Verdict(escrowId, "farmer_wins", "release"), new TestLambdaContext());

        response.StatusCode.Should().Be(200, response.Body);
        var order = await OrderAsync(orderId);
        Str(order, "status").Should().Be("dispute_resolved");
        Str(order, "version").Should().Be("7");
    }

    [LocalDynamoDbFact]
    public async Task Verdict_OrderThatCannotFollow_WithoutDisposition_IsRefused_AndNothingIsWritten()
    {
        // FUP-16: before 1.21.0 this verdict was recorded and then refused by every hourly sweep.
        var deliveryId = await SeedDeliveryAsync("inTransit");
        var orderId = await SeedOrderAsync("in_transit", 4, deliveryId);
        var escrowId = await SeedEscrowAsync("disputed", orderId, deliveryId);

        var response = await Admin().FunctionHandler(Verdict(escrowId, "buyer_wins", "refund"), new TestLambdaContext());

        response.StatusCode.Should().Be(422, response.Body);
        response.Body.Should().Contain("ADMIN_015");
        var escrow = await EscrowAsync(escrowId);
        Str(escrow, "status").Should().Be("disputed");
        Str(escrow, "disputeResolution").Should().BeNull();
        Str(await OrderAsync(orderId), "status").Should().Be("in_transit");
        Str(await DeliveryAsync(deliveryId), "status").Should().Be("inTransit");
        (await AuditRepo.GetAuditTrailAsync(escrowId)).Should().BeEmpty();
    }

    [LocalDynamoDbFact]
    public async Task ReturnToFarmer_CancelsTheDelivery_ResolvesTheOrder_AndTheSweepRefunds()
    {
        var listingId = await SeedListingAsync(10);
        var deliveryId = await SeedDeliveryAsync("inTransit");
        var orderId = await SeedOrderAsync("in_transit", 4, deliveryId, listingId);
        var escrowId = await SeedEscrowAsync("disputed", orderId, deliveryId);

        var response = await Admin().FunctionHandler(
            Verdict(escrowId, "buyer_wins", "return_to_farmer", withReason: true), new TestLambdaContext());

        response.StatusCode.Should().Be(200, response.Body);
        var escrow = await EscrowAsync(escrowId);
        Str(escrow, "status").Should().Be("dispute_resolved");
        Str(escrow, "disputeDisposition").Should().Be("return_to_farmer");
        Str(escrow, "disputeDispositionReason").Should().Be(DispositionReason);
        Str(escrow, "disputeDispositionBy").Should().Be("admin-it");
        var delivery = await DeliveryAsync(deliveryId);
        Str(delivery, "status").Should().Be("cancelled");
        Str(delivery, "cancelReason").Should().Be("dispute_buyer_wins");
        Str(delivery, "disputeResolution").Should().Be("buyer_wins");
        Str(delivery, "version").Should().Be("3");
        Str(await OrderAsync(orderId), "status").Should().Be("dispute_resolved");
        (await AuditActionsAsync(escrowId)).Should().Equal("admin_dispute_resolved", "dispute_resolved_goods_returned");
        (await TxRepo.GetByTransactionAsync(orderId)).Select(r => $"{r["entityType"]}:{r["action"]}").Should().BeEquivalentTo(
            "escrow:admin_dispute_resolved", "escrow:dispute_resolved_goods_returned",
            "delivery:delivery_cancelled", "order:dispute_resolved", "label:outcome_label");

        await MakeSweepableAsync(escrowId);
        await SweepAsync();

        Str(await EscrowAsync(escrowId), "status").Should().Be("refunded");
        await _gateway.Received(1).RefundFundsAsync(Arg.Is<RefundFundsRequest>(r => r.TransactionRef == $"refund:{escrowId}"));
        _alarms.Should().NotContain(l => l.Contains(escrowId));
        // The goods may come back damaged: the listing keeps its stock as it was.
        Str((await CropRepo.GetByIdAsync(listingId))!, "quantity").Should().Be("10");

        // The same verdict again: nothing new, no second choice row.
        var replay = await Admin().FunctionHandler(
            Verdict(escrowId, "buyer_wins", "return_to_farmer", withReason: true), new TestLambdaContext());
        replay.StatusCode.Should().Be(200, replay.Body);
        (await AuditActionsAsync(escrowId)).Count(a => a == "dispute_resolved_goods_returned").Should().Be(1);
    }

    [LocalDynamoDbFact]
    public async Task DeliveredAnyway_DisputesTheDeliveryUnderTheVerdict_AndTheSweepRefunds()
    {
        var deliveryId = await SeedDeliveryAsync("pickedUp");
        var orderId = await SeedOrderAsync("pickup_confirmed", 4, deliveryId);
        var escrowId = await SeedEscrowAsync("disputed", orderId, deliveryId);

        var response = await Admin().FunctionHandler(
            Verdict(escrowId, "buyer_wins", "delivered_anyway", withReason: true), new TestLambdaContext());

        response.StatusCode.Should().Be(200, response.Body);
        var delivery = await DeliveryAsync(deliveryId);
        Str(delivery, "status").Should().Be("disputed");
        Str(delivery, "disputeResolution").Should().Be("buyer_wins");
        Str(delivery, "confirmedAt").Should().NotBeNull();
        Str(delivery, "cancelReason").Should().BeNull();
        Str(await OrderAsync(orderId), "status").Should().Be("dispute_resolved");

        await MakeSweepableAsync(escrowId);
        await SweepAsync();

        Str(await EscrowAsync(escrowId), "status").Should().Be("refunded");
        _alarms.Should().NotContain(l => l.Contains(escrowId));
    }

    [LocalDynamoDbFact]
    public async Task WaitForDelivery_TheSweepWaits_ThenSettleNowOnAReplay_AndTheSweepReleases()
    {
        var deliveryId = await SeedDeliveryAsync("inTransit");
        var orderId = await SeedOrderAsync("in_transit", 4, deliveryId);
        var escrowId = await SeedEscrowAsync("disputed", orderId, deliveryId);

        var wait = await Admin().FunctionHandler(
            Verdict(escrowId, "farmer_wins", "wait_for_delivery", withReason: true), new TestLambdaContext());

        wait.StatusCode.Should().Be(200, wait.Body);
        Str(await EscrowAsync(escrowId), "disputeDisposition").Should().Be("wait_for_delivery");
        Str(await DeliveryAsync(deliveryId), "status").Should().Be("inTransit");
        await MakeSweepableAsync(escrowId);
        await SweepAsync();
        // An explicit wait is refused until the order is delivered, audited once, but not alarmed:
        // an hourly alarm line would keep the mismatch alarm red and hide a really stuck verdict.
        Str(await EscrowAsync(escrowId), "status").Should().Be("dispute_resolved");
        _alarms.Should().NotContain(l => l.Contains(escrowId));
        (await AuditActionsAsync(escrowId)).Should().Contain("dispute_verdict_mismatch");

        // The trucker stopped: the admin settles now.
        var settle = await Admin().FunctionHandler(
            Verdict(escrowId, "farmer_wins", "settle_now", withReason: true), new TestLambdaContext());

        settle.StatusCode.Should().Be(200, settle.Body);
        Str(await EscrowAsync(escrowId), "disputeDisposition").Should().Be("settle_now");
        Str(await DeliveryAsync(deliveryId), "cancelReason").Should().Be("dispute_farmer_wins");
        Str(await OrderAsync(orderId), "status").Should().Be("dispute_resolved");
        (await AuditActionsAsync(escrowId)).Should().Contain(new[]
        {
            "admin_dispute_resolved", "dispute_resolved_waiting_for_delivery", "dispute_resolved_settled_early"
        });

        await SweepAsync();

        Str(await EscrowAsync(escrowId), "status").Should().Be("completed");
        await _gateway.Received(1).ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.TransactionRef == $"release:{escrowId}"));
    }

    [LocalDynamoDbFact]
    public async Task DeliveryCloseForVerdict_OnlyFromTheStatusRead_AndOnlyOnce()
    {
        var delivered = await SeedDeliveryAsync("delivered");
        var inTransit = await SeedDeliveryAsync("inTransit");

        (await DeliveryRepo.TryCloseForVerdictAsync(delivered, "inTransit", "cancelled", "buyer_wins",
            "2026-10-05T10:00:00.0000000Z", "dispute_buyer_wins")).Should().BeFalse();
        (await DeliveryRepo.TryCloseForVerdictAsync(inTransit, "inTransit", "cancelled", "buyer_wins",
            "2026-10-05T10:00:00.0000000Z", "dispute_buyer_wins")).Should().BeTrue();
        (await DeliveryRepo.TryCloseForVerdictAsync(inTransit, "cancelled", "disputed", "farmer_wins",
            "2026-10-05T10:00:00.0000000Z", null)).Should().BeFalse();

        Str(await DeliveryAsync(delivered), "status").Should().Be("delivered");
        Str(await DeliveryAsync(inTransit), "disputeResolution").Should().Be("buyer_wins");
    }

    [LocalDynamoDbFact]
    public async Task PreDeliveryDispute_BuyerWins_CancelsDeliveryAndOrder_RestoresStock_AndRefunds()
    {
        // The reviewer's case: a dispute raised before pickup (order accepted v2, delivery still
        // pending), buyer_wins recorded, then the hourly sweep. Nothing left the farm, so the
        // sweep cancels the delivery and the order, gives the stock back, and refunds.
        var listingId = await SeedListingAsync(10);
        var deliveryId = await SeedDeliveryAsync("pending");
        var orderId = await SeedOrderAsync("accepted", 2, deliveryId, listingId);
        var escrowId = await SeedEscrowAsync("disputed", orderId, deliveryId);

        var verdict = await Admin().FunctionHandler(Verdict(escrowId, "buyer_wins", "refund"), new TestLambdaContext());
        verdict.StatusCode.Should().Be(200, verdict.Body);
        // The verdict leaves the cancel to the refund settlement: nothing moved yet.
        Str(await OrderAsync(orderId), "status").Should().Be("accepted");

        await MakeSweepableAsync(escrowId);
        await SweepAsync(runs: 2);

        Str(await EscrowAsync(escrowId), "status").Should().Be("refunded");
        await _gateway.Received(1).RefundFundsAsync(Arg.Is<RefundFundsRequest>(r => r.TransactionRef == $"refund:{escrowId}"));
        var order = await OrderAsync(orderId);
        Str(order, "status").Should().Be("cancelled");
        Str(order, "cancelReason").Should().Be("escrow_refunded");
        Str(order, "version").Should().Be("3");
        var delivery = await DeliveryAsync(deliveryId);
        Str(delivery, "status").Should().Be("cancelled");
        Str(delivery, "deletedAt").Should().BeNull();
        var listing = (await CropRepo.GetByIdAsync(listingId))!;
        double.Parse(Str(listing, "quantity")!, System.Globalization.CultureInfo.InvariantCulture).Should().Be(13);
        Str(listing, "status").Should().Be("available");
        (await TxRepo.GetByTransactionAsync(orderId)).Select(r => $"{r["entityType"]}:{r["action"]}")
            .Should().Contain(new[] { "order:order_cancelled", "delivery:delivery_cancelled" });
        (await AuditActionsAsync(escrowId)).Should().NotContain("dispute_verdict_mismatch");
    }

    [LocalDynamoDbFact]
    public async Task BuyerWins_OnACancelledOrder_IsRefunded_AndTheOrderStaysAsItIs()
    {
        var orderId = await SeedOrderAsync("cancelled", 5);
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, resolution: "buyer_wins", swept: true);

        await SweepAsync();

        Str(await EscrowAsync(escrowId), "status").Should().Be("refunded");
        var order = await OrderAsync(orderId);
        Str(order, "status").Should().Be("cancelled");
        Str(order, "version").Should().Be("5");
    }

    [LocalDynamoDbFact]
    public async Task GoodsMoving_BuyerWins_RefusedAndAlarmedOnce_TheOldOverrideNoLongerSettlesIt()
    {
        // A verdict recorded before 1.21.0 (a fresh one is refused without a disposition now). FUP-64
        // (2.21.0): the override no longer refunds it; a disposition on the verdict does.
        var deliveryId = await SeedDeliveryAsync("inTransit");
        var orderId = await SeedOrderAsync("in_transit", 4, deliveryId);
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, deliveryId, resolution: "buyer_wins", swept: true);

        await SweepAsync(runs: 2);

        Str(await EscrowAsync(escrowId), "status").Should().Be("dispute_resolved");
        Str(await EscrowAsync(escrowId), "settlementLock").Should().BeNull();
        _alarms.Where(l => l.StartsWith($"DISPUTE_VERDICT_ORDER_MISMATCH escrowId={escrowId} op=refund")).Should().HaveCount(2);
        // One mismatch row (both sweeps share the key), sorted right after the verdict time.
        var trail = await AuditRepo.GetAuditTrailAsync(escrowId);
        trail.Select(a => a["action"].ToString()).Should().Equal("dispute_verdict_mismatch");
        trail[0]["timestamp"].ToString().Should().Be(
            DisputeVerdictMirror.VerdictAuditTimestamp("2026-10-05T10:00:00.0000000Z", DisputeVerdictMirror.MismatchAuditAction));

        var service = Service();
        RefundEscrowRequest Refund(bool overrideIt, string? reason, int n) => new()
        {
            EscrowId = escrowId, Trigger = "dispute_resolved", Reason = reason, OverrideOrderMismatch = overrideIt,
            IdempotencyKey = $"admin-it:{escrowId}:refund:{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() + n}"
        };
        (await service.RefundAsync(Refund(false, null, 1), "admin-it", "admin", adminGroupVerified: true)).Error!.HttpStatus.Should().Be(422);
        (await service.RefundAsync(Refund(true, "Truck lost the goods on the road.", 2), "admin-it", "admin", adminGroupVerified: false))
            .Error!.HttpStatus.Should().Be(403);
        (await service.RefundAsync(Refund(true, "short", 3), "admin-it", "admin", adminGroupVerified: true))
            .Error!.HttpStatus.Should().Be(400);
        await _gateway.DidNotReceive().RefundFundsAsync(Arg.Is<RefundFundsRequest>(r => r.TransactionRef == $"refund:{escrowId}"));

        var overridden = await service.RefundAsync(Refund(true, "Truck lost the goods on the road.", 4), "admin-it", "admin",
            adminGroupVerified: true);

        overridden.Error!.HttpStatus.Should().Be(422);
        Str(await EscrowAsync(escrowId), "status").Should().Be("dispute_resolved");
        Str(await EscrowAsync(escrowId), "settlementLock").Should().BeNull();
        await _gateway.DidNotReceive().RefundFundsAsync(Arg.Is<RefundFundsRequest>(r => r.TransactionRef == $"refund:{escrowId}"));
        (await AuditActionsAsync(escrowId)).Should().NotContain("dispute_order_mismatch_overridden");
        (await TxRepo.GetByTransactionAsync(orderId)).Should().NotContain(r => r["action"].ToString() == "dispute_mismatch_override");
        var order = await OrderAsync(orderId);
        Str(order, "status").Should().Be("in_transit");
        Str(order, "disputeOverrideBy").Should().BeNull();

        // The exit is a disposition on the verdict: here a goods choice fits, so settle_as_is does not.
        var asIs = await Admin().FunctionHandler(
            Verdict(escrowId, "buyer_wins", "settle_as_is", withReason: true), new TestLambdaContext());
        asIs.StatusCode.Should().Be(422, asIs.Body);
        asIs.Body.Should().Contain("ADMIN_016");
        Str(await EscrowAsync(escrowId), "disputeDisposition").Should().BeNull();
    }

    // ──────────────────────────────────────────────
    // FUP-64: settle_as_is, the admin exit of a verdict no goods disposition fits
    // ──────────────────────────────────────────────

    [LocalDynamoDbFact]
    public async Task SettleAsIs_BuyerWins_DeliveryRowMissing_ClosesTheOrder_ThenTheSweepRefunds()
    {
        // A verdict recorded before 1.21.0 whose delivery row is gone: no goods choice fits.
        var orderId = await SeedOrderAsync("in_transit", 4, activeDeliveryId: NewId("delivery-gone"));
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, resolution: "buyer_wins", swept: true);

        await SweepAsync();
        Str(await EscrowAsync(escrowId), "status").Should().Be("dispute_resolved");
        _alarms.Should().ContainSingle(l => l.StartsWith($"DISPUTE_VERDICT_ORDER_MISMATCH escrowId={escrowId}"));

        var choice = await Admin().FunctionHandler(
            Verdict(escrowId, "buyer_wins", "settle_as_is", withReason: true), new TestLambdaContext());

        choice.StatusCode.Should().Be(200, choice.Body);
        var escrow = await EscrowAsync(escrowId);
        Str(escrow, "disputeDisposition").Should().Be("settle_as_is");
        Str(escrow, "disputeDispositionBy").Should().Be("admin-it");
        Str(escrow, "disputeDispositionReason").Should().Be(DispositionReason);
        Str(await OrderAsync(orderId), "status").Should().Be("dispute_resolved");
        var row = (await AuditRepo.GetAuditTrailAsync(escrowId)).Single(a => a["action"].ToString() == "dispute_resolved_settled_as_is");
        row["actor"].ToString().Should().Be("admin-it");
        row["metadata"].ToString().Should().Be(
            $"disposition=settle_as_is;reason={DispositionReason};legs=order:mismatch:in_transit,delivery:missing");
        (await TxRepo.GetByTransactionAsync(orderId)).Select(r => $"{r["entityType"]}:{r["action"]}")
            .Should().Contain(new[] { "escrow:dispute_resolved_settled_as_is", "order:dispute_resolved" });

        // The same choice again records nothing new.
        var replay = await Admin().FunctionHandler(
            Verdict(escrowId, "buyer_wins", "settle_as_is", withReason: true), new TestLambdaContext());
        replay.StatusCode.Should().Be(200, replay.Body);
        (await AuditActionsAsync(escrowId)).Count(a => a == "dispute_resolved_settled_as_is").Should().Be(1);

        await SweepAsync(runs: 2);

        Str(await EscrowAsync(escrowId), "status").Should().Be("refunded");
        await _gateway.Received(1).RefundFundsAsync(Arg.Is<RefundFundsRequest>(r => r.TransactionRef == $"refund:{escrowId}"));
        // Only the sweep before the choice alarmed.
        _alarms.Count(l => l.Contains(escrowId)).Should().Be(1);
    }

    [LocalDynamoDbFact]
    public async Task SettleAsIs_FarmerWins_AWaitWhoseOrderWasCancelledAfterDelivery_Releases()
    {
        // The admin chose to wait; the order was then cancelled although its goods were delivered.
        var deliveryId = await SeedDeliveryAsync("delivered");
        var orderId = await SeedOrderAsync("cancelled", 6, deliveryId);
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, deliveryId, resolution: "farmer_wins", swept: true,
            extra: [("disputeDisposition", "wait_for_delivery"), ("disputeDispositionAt", "2026-10-05T10:00:00.0000000Z")]);

        await SweepAsync();
        // No longer a wait the order can end: the mismatch alarm, not the wait's.
        _alarms.Should().ContainSingle(l => l.StartsWith($"DISPUTE_VERDICT_ORDER_MISMATCH escrowId={escrowId} op=release"));

        var choice = await Admin().FunctionHandler(
            Verdict(escrowId, "farmer_wins", "settle_as_is", withReason: true), new TestLambdaContext());

        choice.StatusCode.Should().Be(200, choice.Body);
        Str(await EscrowAsync(escrowId), "disputeDisposition").Should().Be("settle_as_is");
        var order = await OrderAsync(orderId);
        Str(order, "status").Should().Be("cancelled");
        Str(order, "version").Should().Be("6");

        await SweepAsync();

        Str(await EscrowAsync(escrowId), "status").Should().Be("completed");
        await _gateway.Received(1).ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.TransactionRef == $"release:{escrowId}"));
        Str(await DeliveryAsync(deliveryId), "status").Should().Be("delivered");
    }

    [LocalDynamoDbFact]
    public async Task SettleAsIs_FarmerWins_GoodsNeverHandedOver_IsRefused_NothingWritten()
    {
        var orderId = await SeedOrderAsync("cancelled", 3);
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, resolution: "farmer_wins", swept: true);

        var choice = await Admin().FunctionHandler(
            Verdict(escrowId, "farmer_wins", "settle_as_is", withReason: true), new TestLambdaContext());

        choice.StatusCode.Should().Be(422, choice.Body);
        choice.Body.Should().Contain("ADMIN_016").And.Contain("nothing shows the goods left the farm");
        Str(await EscrowAsync(escrowId), "disputeDisposition").Should().BeNull();
        (await AuditActionsAsync(escrowId)).Should().NotContain("dispute_resolved_settled_as_is");
        await SweepAsync();
        Str(await EscrowAsync(escrowId), "status").Should().Be("dispute_resolved");
        await _gateway.DidNotReceive().ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.TransactionRef == $"release:{escrowId}"));
    }

    [LocalDynamoDbFact]
    public async Task SettleAsIs_FarmerWins_TheOrdersOwnEscrowAlreadyPaidOut_IsRefused_NothingWritten()
    {
        // FUP-64 review: a legacy delivery escrow with a farmer_wins verdict, while the order's own escrow (a second
        // payment for the same trade) was already released; the order itself was cancelled and shows no payout.
        var deliveryId = await SeedDeliveryAsync("delivered");
        var orderId = await SeedOrderAsync("cancelled", 6, deliveryId);
        await Ddb.PutItemAsync(new PutItemRequest
        {
            TableName = _db.Escrows,
            Item = new Dictionary<string, AttributeValue>
            {
                ["escrowId"] = S($"escrow-order-{orderId}"), ["createdAt"] = S(CreatedAt), ["status"] = S("completed"),
                ["orderId"] = S(orderId), ["buyerId"] = S(BuyerId), ["farmerId"] = S(FarmerId), ["amount"] = N("8000"),
                ["version"] = N("5")
            }
        });
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, deliveryId, resolution: "farmer_wins", swept: true);

        var choice = await Admin().FunctionHandler(
            Verdict(escrowId, "farmer_wins", "settle_as_is", withReason: true), new TestLambdaContext());

        choice.StatusCode.Should().Be(422, choice.Body);
        choice.Body.Should().Contain("ADMIN_016").And.Contain("second payment").And.Contain("never released");
        Str(await EscrowAsync(escrowId), "disputeDisposition").Should().BeNull();
        await SweepAsync();
        Str(await EscrowAsync(escrowId), "status").Should().Be("dispute_resolved");
        await _gateway.DidNotReceive().ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.TransactionRef == $"release:{escrowId}"));
    }

    [LocalDynamoDbFact]
    public async Task SettleAsIs_FarmerWins_AnotherEscrowsReleaseIsQueued_IsRefused_NothingWritten()
    {
        // FUP-64 delta review: two escrows on one trade, both farmer_wins; the other's release waits in the manual
        // payout queue (gateway down). Releasing this one too would pay the farmer twice when the queue closes.
        var deliveryId = await SeedDeliveryAsync("delivered");
        var orderId = await SeedOrderAsync("cancelled", 6, deliveryId);
        await SeedEscrowAsync("dispute_resolved", orderId, resolution: "farmer_wins",
            extra: [("manualPayout", "open"), ("manualPayoutOp", "release")]);
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, deliveryId, resolution: "farmer_wins", swept: true);

        var choice = await Admin().FunctionHandler(
            Verdict(escrowId, "farmer_wins", "settle_as_is", withReason: true), new TestLambdaContext());

        choice.StatusCode.Should().Be(422, choice.Body);
        choice.Body.Should().Contain("ADMIN_016").And.Contain("the order already shows a payout");
        Str(await EscrowAsync(escrowId), "disputeDisposition").Should().BeNull();
        await _gateway.DidNotReceive().ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.TransactionRef == $"release:{escrowId}"));
    }

    [LocalDynamoDbFact]
    public async Task SettleAsIs_BuyerWins_OnASettledOrder_FlagsTheOrder_ThenTheSweepRefunds()
    {
        // FUP-64 review: the refund leaves the order at settled; the flag closes its contact, as the old override's did.
        var orderId = await SeedOrderAsync("settled", 7);
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, resolution: "buyer_wins", swept: true);

        var choice = await Admin().FunctionHandler(
            Verdict(escrowId, "buyer_wins", "settle_as_is", withReason: true), new TestLambdaContext());

        choice.StatusCode.Should().Be(200, choice.Body);
        var order = await OrderAsync(orderId);
        Str(order, "status").Should().Be("settled");
        Str(order, "disputeOverrideBy").Should().Be("admin-it");
        Str(order, "disputeOverrideReason").Should().Be(DispositionReason);
        Str(order, "disputeOverrideEscrowId").Should().Be(escrowId);
        Str(order, "disputeOverrideAt").Should().NotBeNull();
        WeredaConnect.Server.Helpers.ContactReveal.IsOpen(order).Should().BeFalse();

        await SweepAsync();

        Str(await EscrowAsync(escrowId), "status").Should().Be("refunded");
        await _gateway.Received(1).RefundFundsAsync(Arg.Is<RefundFundsRequest>(r => r.TransactionRef == $"refund:{escrowId}"));
    }

    [LocalDynamoDbFact]
    public async Task WaitForDelivery_AWeekOld_AlarmsOnItsOwnToken_AFreshOneStaysQuiet()
    {
        var oldDelivery = await SeedDeliveryAsync("inTransit");
        var oldOrder = await SeedOrderAsync("in_transit", 4, oldDelivery);
        var stale = await SeedEscrowAsync("dispute_resolved", oldOrder, oldDelivery, resolution: "farmer_wins", swept: true,
            extra: [("disputeDisposition", "wait_for_delivery"), ("disputeDispositionAt", DateTime.UtcNow.AddDays(-8).ToString("o"))]);
        var newDelivery = await SeedDeliveryAsync("inTransit");
        var newOrder = await SeedOrderAsync("in_transit", 4, newDelivery);
        var fresh = await SeedEscrowAsync("dispute_resolved", newOrder, newDelivery, resolution: "farmer_wins", swept: true,
            extra: [("disputeDisposition", "wait_for_delivery"), ("disputeDispositionAt", DateTime.UtcNow.AddDays(-2).ToString("o"))]);

        await SweepAsync(runs: 2);

        _alarms.Where(l => l.StartsWith($"DISPUTE_VERDICT_WAIT_OVERDUE escrowId={stale} op=release ageDays=8 ")).Should().HaveCount(2);
        _alarms.Should().NotContain(l => l.Contains(fresh));
        _alarms.Should().NotContain(l => l.StartsWith("DISPUTE_VERDICT_ORDER_MISMATCH") && l.Contains(stale));
        Str(await EscrowAsync(stale), "status").Should().Be("dispute_resolved");
        Str(await EscrowAsync(fresh), "status").Should().Be("dispute_resolved");
    }

    [LocalDynamoDbFact]
    public async Task WaitForDelivery_AWeekOld_IsAnnouncedNewlyOverdueOnceByTheSweep_AnAdminsCallNeverMarksIt()
    {
        var delivery = await SeedDeliveryAsync("inTransit");
        var orderId = await SeedOrderAsync("in_transit", 4, delivery);
        var chosenAt = DateTime.UtcNow.AddDays(-8).ToString("o");
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, delivery, resolution: "farmer_wins", swept: true,
            extra: [("disputeDisposition", "wait_for_delivery"), ("disputeDispositionAt", chosenAt)]);

        // FUP-467: an admin's release first, in the escrow Lambda: refused, the level line only, no marker.
        var admin = await Service().ReleaseAsync(new ReleaseEscrowRequest
        {
            EscrowId = escrowId, Trigger = "dispute_resolved", DeliveryId = "",
            IdempotencyKey = $"admin-it:{escrowId}:release:{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}"
        }, "admin-it", "admin", adminGroupVerified: true);

        admin.Error!.HttpStatus.Should().Be(422);
        _alarms.Where(l => l.Contains(escrowId)).Should().ContainSingle()
            .Which.Should().StartWith($"DISPUTE_VERDICT_WAIT_OVERDUE escrowId={escrowId} op=release ageDays=8 ");
        Str(await EscrowAsync(escrowId), DisputeDispositionFields.WaitOverdueLoggedFor).Should().BeNull();

        // The sweep's first report announces it; the next one does not.
        await SweepAsync(runs: 2);

        _alarms.Where(l => l.StartsWith($"DISPUTE_VERDICT_WAIT_OVERDUE escrowId={escrowId} op=release ageDays=8 ")).Should().HaveCount(3);
        _alarms.Where(l => l.StartsWith("DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE") && l.Contains(escrowId)).Should().ContainSingle()
            .Which.Should().StartWith($"DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE escrowId={escrowId} op=release ageDays=8 ");
        var escrow = await EscrowAsync(escrowId);
        Str(escrow, DisputeDispositionFields.WaitOverdueLoggedFor).Should().Be(chosenAt);
        Str(escrow, "status").Should().Be("dispute_resolved");
        Convert.ToInt32(escrow["version"]).Should().Be(3);
    }

    [LocalDynamoDbFact]
    public async Task FarmerWins_BeforeDelivery_IsRefused_BySweepAndAdmin_WithNoOverride()
    {
        var orderId = await SeedOrderAsync("accepted", 2);
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, resolution: "farmer_wins", swept: true);

        await SweepAsync();
        var admin = await Service().ReleaseAsync(new ReleaseEscrowRequest
        {
            EscrowId = escrowId, Trigger = "dispute_resolved", DeliveryId = "",
            IdempotencyKey = $"admin-it:{escrowId}:release:{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}"
        }, "admin-it", "admin", adminGroupVerified: true);

        admin.Error!.HttpStatus.Should().Be(422);
        Str(await EscrowAsync(escrowId), "status").Should().Be("dispute_resolved");
        await _gateway.DidNotReceive().ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.TransactionRef == $"release:{escrowId}"));
        Str(await OrderAsync(orderId), "status").Should().Be("accepted");
    }

    [LocalDynamoDbFact]
    public async Task OrderReadFailure_FailsClosed_NoLockNoGateway()
    {
        // MAJOR 2: point the order repository at a table that does not exist, so its read throws.
        var orderId = await SeedOrderAsync("disputed", 3);
        var escrowId = await SeedEscrowAsync("dispute_resolved", orderId, resolution: "farmer_wins");
        var broken = Service(orderRepo: new OrderRepository(Ddb, $"missing-{Guid.NewGuid():N}"));

        // Two attempts (two hourly sweeps, say): both fail closed.
        for (var attempt = 0; attempt < 2; attempt++)
        {
            var result = await broken.ReleaseAsync(new ReleaseEscrowRequest
            {
                EscrowId = escrowId, Trigger = "dispute_resolved", DeliveryId = "",
                IdempotencyKey = $"admin-it:{escrowId}:release:{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() + attempt}"
            }, "admin-it", "admin", adminGroupVerified: true);

            result.Error!.HttpStatus.Should().Be(503);
            result.Error.Code.Should().Be("ESCROW_012");
        }

        Str(await EscrowAsync(escrowId), "settlementLock").Should().BeNull();
        await _gateway.DidNotReceive().ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.TransactionRef == $"release:{escrowId}"));
        // Each attempt logs the blocked line (the persistence alarm counts them); never the mismatch line.
        _alarms.Where(l => l.StartsWith($"DISPUTE_VERDICT_SETTLEMENT_BLOCKED escrowId={escrowId} op=release legs=order:read:"))
            .Should().HaveCount(2);
        _alarms.Should().NotContain(l => l.StartsWith("DISPUTE_VERDICT_ORDER_MISMATCH") && l.Contains(escrowId));
        // One timeline row with the reason, right after the verdict time.
        var blocked = (await AuditRepo.GetAuditTrailAsync(escrowId))
            .Where(a => a["action"].ToString() == "dispute_settlement_blocked").ToList();
        blocked.Should().ContainSingle();
        blocked[0]["timestamp"].ToString().Should().Be("2026-10-05T10:00:00.0000003Z");
        blocked[0]["metadata"].ToString().Should().StartWith("legs=order:read:[ResourceNotFoundException]");
    }

    [LocalDynamoDbFact]
    public async Task CancelPending_LeavesAPickedUpDeliveryAlone()
    {
        // The `#status = :pending` guard evaluated by DynamoDB: a delivery that left the farm is
        // never cancelled by a buyer_wins refund.
        var pickedUp = await SeedDeliveryAsync("pickedUp");
        var pending = await SeedDeliveryAsync("pending");

        (await DeliveryRepo.TryCancelPendingAsync(pickedUp)).Should().BeFalse();
        (await DeliveryRepo.TryCancelPendingAsync(pending)).Should().BeTrue();
        (await DeliveryRepo.TryCancelPendingAsync(pending)).Should().BeFalse();

        var untouched = await DeliveryAsync(pickedUp);
        Str(untouched, "status").Should().Be("pickedUp");
        Str(untouched, "version").Should().Be("2");
        Str(untouched, "deletedAt").Should().BeNull();
        var cancelled = await DeliveryAsync(pending);
        Str(cancelled, "status").Should().Be("cancelled");
        Str(cancelled, "version").Should().Be("3");
    }

    [LocalDynamoDbFact]
    public async Task DeliveryVerdictStamp_IsWrittenOnce()
    {
        // The once-guard (attribute_not_exists on disputeResolution) evaluated by DynamoDB:
        // a second stamp, even with another verdict, changes nothing.
        var deliveryId = await SeedDeliveryAsync("disputed");

        (await DeliveryRepo.TryRecordDisputeResolutionAsync(deliveryId, "buyer_wins", "2026-10-09T10:00:00Z")).Should().BeTrue();
        var stamped = await DeliveryAsync(deliveryId);
        (await DeliveryRepo.TryRecordDisputeResolutionAsync(deliveryId, "farmer_wins", "2026-10-09T11:00:00Z")).Should().BeFalse();

        var after = await DeliveryAsync(deliveryId);
        Str(after, "disputeResolution").Should().Be("buyer_wins");
        Str(after, "disputeResolvedAt").Should().Be("2026-10-09T10:00:00Z");
        Str(after, "version").Should().Be(Str(stamped, "version")).And.Be("3");

        // And never on a delivery that is not disputed.
        var delivered = await SeedDeliveryAsync("delivered");
        (await DeliveryRepo.TryRecordDisputeResolutionAsync(delivered, "buyer_wins", "2026-10-09T10:00:00Z")).Should().BeFalse();
        Str(await DeliveryAsync(delivered), "disputeResolution").Should().BeNull();
    }

    [LocalDynamoDbFact]
    public async Task Verdict_RefusedWhileASettlementHoldsTheLock_OrAPayoutIsQueued_OrInvalid()
    {
        var locked = await SeedEscrowAsync("disputed", extra: [("settlementLock", "release")]);
        var queued = await SeedEscrowAsync("disputed", extra: [("manualPayout", "open")]);
        var open = await SeedEscrowAsync("disputed");

        var lockedResponse = await Admin().FunctionHandler(Verdict(locked, "buyer_wins", "refund"), new TestLambdaContext());
        var queuedResponse = await Admin().FunctionHandler(Verdict(queued, "buyer_wins", "refund"), new TestLambdaContext());
        var invalid = await Admin().FunctionHandler(Verdict(open, "partial_refund", "refund"), new TestLambdaContext());

        lockedResponse.StatusCode.Should().Be(409);
        lockedResponse.Body.Should().Contain("ADMIN_010").And.Contain("settlement is in progress");
        queuedResponse.StatusCode.Should().Be(409);
        queuedResponse.Body.Should().Contain("ADMIN_013");
        invalid.StatusCode.Should().Be(400);
        invalid.Body.Should().Contain("ADMIN_014");
        foreach (var id in new[] { locked, queued, open })
        {
            var row = await EscrowAsync(id);
            Str(row, "status").Should().Be("disputed");
            Str(row, "disputeResolution").Should().BeNull();
        }
    }

    // ──────────────────────────────────────────────
    // Settlement: the hourly sweep and a manual admin call
    // ──────────────────────────────────────────────

    [LocalDynamoDbFact]
    public async Task Sweep_ReleasesFarmerWins_AndRefundsBuyerWins()
    {
        // The verdict could not move this order when it was recorded; the sweep repairs it first.
        var orderId = await SeedOrderAsync("disputed", 6);
        var farmerWins = await SeedEscrowAsync("dispute_resolved", orderId, resolution: "farmer_wins", swept: true);
        var buyerWins = await SeedEscrowAsync("dispute_resolved", resolution: "buyer_wins", swept: true);
        var cron = new EscrowCronFunction(Service(), EscrowRepo, AuditRepo, _gateway, DeliveryRepo, OrderRepo);

        var response = await cron.FunctionHandler(
            new APIGatewayProxyRequest { Body = "{\"action\":\"auto_release_and_refund\"}" }, new TestLambdaContext());

        response.StatusCode.Should().Be(200, response.Body);
        Str(await EscrowAsync(farmerWins), "status").Should().Be("completed");
        Str(await EscrowAsync(buyerWins), "status").Should().Be("refunded");
        await _gateway.Received(1).ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.TransactionRef == $"release:{farmerWins}"));
        await _gateway.Received(1).RefundFundsAsync(Arg.Is<RefundFundsRequest>(r => r.TransactionRef == $"refund:{buyerWins}"));
        await _gateway.DidNotReceive().RefundFundsAsync(Arg.Is<RefundFundsRequest>(r => r.TransactionRef == $"refund:{farmerWins}"));
        await _gateway.DidNotReceive().ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.TransactionRef == $"release:{buyerWins}"));
        (await AuditActionsAsync(farmerWins)).Should().Contain(new[] { "release", "complete" });
        (await AuditActionsAsync(buyerWins)).Should().Contain("refund");
        Str(await OrderAsync(orderId), "status").Should().Be("dispute_resolved");
        (await TxRepo.GetByTransactionAsync(orderId)).Should().ContainSingle(r =>
            r["action"].ToString() == "dispute_resolved" && r["actor"].ToString() == "system");
    }

    [LocalDynamoDbFact]
    public async Task ManualAdmin_SettlesOnlyTheWayTheVerdictSays()
    {
        var farmerWins = await SeedEscrowAsync("dispute_resolved", resolution: "farmer_wins");
        var buyerWins = await SeedEscrowAsync("dispute_resolved", resolution: "buyer_wins");
        var service = Service();
        var key = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

        var wrongRefund = await service.RefundAsync(new RefundEscrowRequest
        {
            EscrowId = farmerWins, Trigger = "dispute_resolved", IdempotencyKey = $"admin-it:{farmerWins}:refund:{key}"
        }, "admin-it", "admin", adminGroupVerified: true);
        var wrongRelease = await service.ReleaseAsync(new ReleaseEscrowRequest
        {
            EscrowId = buyerWins, Trigger = "dispute_resolved", DeliveryId = "", IdempotencyKey = $"admin-it:{buyerWins}:release:{key}"
        }, "admin-it", "admin", adminGroupVerified: true);

        wrongRefund.Error!.HttpStatus.Should().Be(422);
        wrongRelease.Error!.HttpStatus.Should().Be(422);
        Str(await EscrowAsync(farmerWins), "settlementLock").Should().BeNull();
        Str(await EscrowAsync(buyerWins), "settlementLock").Should().BeNull();

        var release = await service.ReleaseAsync(new ReleaseEscrowRequest
        {
            EscrowId = farmerWins, Trigger = "dispute_resolved", DeliveryId = "", IdempotencyKey = $"admin-it:{farmerWins}:release:{key + 1}"
        }, "admin-it", "admin", adminGroupVerified: true);
        var refund = await service.RefundAsync(new RefundEscrowRequest
        {
            EscrowId = buyerWins, Trigger = "dispute_resolved", IdempotencyKey = $"admin-it:{buyerWins}:refund:{key + 1}"
        }, "admin-it", "admin", adminGroupVerified: true);

        release.IsSuccess.Should().BeTrue(release.Error?.Message);
        refund.IsSuccess.Should().BeTrue(refund.Error?.Message);
        Str(await EscrowAsync(farmerWins), "status").Should().Be("completed");
        Str(await EscrowAsync(buyerWins), "status").Should().Be("refunded");
        _releases.Should().Be(1);
        _refunds.Should().Be(1);
    }

    [LocalDynamoDbFact]
    public async Task LiveGateway_QueuesTheVerdictsPayout_AndTheAdminCloseSettlesIt()
    {
        var liveGateway = Substitute.For<ITelebirrGateway>();
        liveGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>()).Returns(new ReleaseFundsResponse
        {
            Success = false, ErrorCode = ManualPayoutFields.ReasonPayoutNotSupported
        });
        var escrowId = await SeedEscrowAsync("dispute_resolved", resolution: "farmer_wins");
        var service = Service(liveGateway);

        var queued = await service.ReleaseAsync(new ReleaseEscrowRequest
        {
            EscrowId = escrowId, Trigger = "dispute_resolved", DeliveryId = "",
            IdempotencyKey = $"system:{escrowId}:dispute_release:{DateTime.UtcNow:yyyyMMddHH}"
        }, EscrowService.SystemActor);

        queued.Error!.HttpStatus.Should().Be(202);
        queued.Error.Code.Should().Be("ESCROW_034");
        var row = await EscrowAsync(escrowId);
        Str(row, "status").Should().Be("dispute_resolved");
        Str(row, ManualPayoutFields.Marker).Should().Be(ManualPayoutFields.MarkerOpen);
        Str(row, ManualPayoutFields.FromStatus).Should().Be("dispute_resolved");

        var closed = await service.CompleteManualPayoutAsync(escrowId, ManualPayoutFields.LegFarmer, "TB-IT-0001", "admin-it", true);

        closed.IsSuccess.Should().BeTrue(closed.Error?.Message);
        closed.Value!.EscrowStatus.Should().Be("completed");
        Str(await EscrowAsync(escrowId), "telebirrReleaseRef").Should().Be("TB-IT-0001");
    }

    [LocalDynamoDbFact]
    public async Task SweepAndAdminRefundingAtOnce_MoveTheMoneyOnce()
    {
        for (var i = 0; i < 10; i++)
        {
            var escrowId = await SeedEscrowAsync("dispute_resolved", resolution: "buyer_wins");
            var before = _refunds;

            var sweep = Service().RefundAsync(new RefundEscrowRequest
            {
                EscrowId = escrowId, Trigger = "dispute_resolved",
                IdempotencyKey = $"system:{escrowId}:dispute_refund:{DateTime.UtcNow:yyyyMMddHH}"
            }, EscrowService.SystemActor);
            var admin = Service().RefundAsync(new RefundEscrowRequest
            {
                EscrowId = escrowId, Trigger = "dispute_resolved",
                IdempotencyKey = $"admin-it:{escrowId}:refund:{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}"
            }, "admin-it", "admin", adminGroupVerified: true);
            await Task.WhenAll(sweep, admin);

            (_refunds - before).Should().Be(1, $"run {i}: exactly one gateway refund");
            Str(await EscrowAsync(escrowId), "status").Should().Be("refunded");
        }
    }
}
