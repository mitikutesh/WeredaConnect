using System.Text.Json;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// GCR-12: the order cron's <c>rating_reminders</c>. The deliveries confirmed 48 to 51 hours ago are read from
/// the deliveries' <c>StatusIndex</c>; an order whose buyer has not rated every live ratee gets
/// <c>ratingReminderAt</c> once (a marker write conditioned on the status read), and nothing is written when
/// every ratee is rated, on any sign of a dispute, for a buyer or a delivery that no longer counts, or when the
/// escrow cannot be read.
/// </summary>
public class OrderCronRatingReminderTests
{
    private const string OrderId = "ord-rr";
    private const string DeliveryId = "del-rr";
    private const string BuyerId = "buyer-1";
    private const string FarmerId = "farmer-1";
    private const string TruckerId = "trucker-1";
    private const string EscrowId = "escrow-order-ord-rr";

    private readonly IOrderRepository _orders = Substitute.For<IOrderRepository>();
    private readonly IDeliveryRepository _deliveries = Substitute.For<IDeliveryRepository>();
    private readonly IRatingRepository _ratings = Substitute.For<IRatingRepository>();
    private readonly IUserRepository _users = Substitute.For<IUserRepository>();
    private readonly IEscrowRepository _escrows = Substitute.For<IEscrowRepository>();
    private readonly TestLambdaContext _context = new();
    private readonly DateTime _now = DateTime.UtcNow;

    private readonly Dictionary<string, object> _order;
    private readonly Dictionary<string, object> _delivery;
    private Dictionary<string, object>? _escrow;

    public OrderCronRatingReminderTests()
    {
        _delivery = Delivery();
        _order = TripOrder("delivered");
        _escrow = Escrow("escrowed");
        ServeDeliveries(_delivery);
        _orders.GetByIdAsync(OrderId, true).Returns(_ => _order);
        _orders.TryStampAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<IReadOnlyDictionary<string, string>>())
            .Returns(true);
        _escrows.GetByIdAsync(EscrowId, true).Returns(_ => _escrow);
        _users.GetUserByIdAsync(BuyerId).Returns(User(BuyerId, "buyer"));
        _users.GetUserByIdAsync(FarmerId).Returns(User(FarmerId, "farmer"));
        _users.GetUserByIdAsync(TruckerId).Returns(User(TruckerId, "trucker"));
        _ratings.HasRatingSinceAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>()).Returns(false);
    }

    // ===== fixture =====

    private OrderCronFunction Sut(bool withRatings = true, bool commitments = true)
        => new(_orders, deliveryRepo: _deliveries)
        {
            CommitmentsEnabled = commitments,
            RatingRepo = withRatings ? _ratings : null,
            UserRepo = _users,
            EscrowRepo = _escrows
        };

    private Task<APIGatewayProxyResponse> RunAsync(OrderCronFunction? sut = null)
        => (sut ?? Sut()).FunctionHandler(
            new APIGatewayProxyRequest { HttpMethod = "POST", Body = "{\"action\":\"rating_reminders\"}" }, _context);

    private static string Iso(DateTime utc) => OrderCommitment.Iso(utc);

    private DateTime ConfirmedAt => _now.AddHours(-49);

    private string Logs => ((TestLambdaLogger)_context.Logger).Buffer.ToString();

    private static string Field(APIGatewayProxyResponse response, string key)
    {
        using var body = JsonDocument.Parse(response.Body);
        return body.RootElement.GetProperty(key).GetString()!;
    }

    private Dictionary<string, object> Delivery(string deliveryId = DeliveryId, string orderId = OrderId) => new()
    {
        { "deliveryId", deliveryId }, { "tripId", "trip-1" }, { "orderId", orderId }, { "status", "delivered" },
        { "confirmedAt", Iso(ConfirmedAt) }
    };

    private Dictionary<string, object> TripOrder(string status) => new()
    {
        { "orderId", OrderId }, { "status", status }, { "version", "11" },
        { "buyerId", BuyerId }, { "farmerId", FarmerId }, { "truckerId", TruckerId }, { "tripId", "trip-1" },
        { OrderCommitment.FulfillmentField, OrderCommitment.Fulfillment.Trucker },
        { "activeDeliveryId", DeliveryId }, { "createdAt", Iso(_now.AddDays(-6)) }
    };

    private static Dictionary<string, object> Escrow(string status) => new()
    {
        { "escrowId", EscrowId }, { "orderId", OrderId }, { "status", status }, { "createdAt", "2026-11-20T00:00:00.0000000Z" }
    };

    private static UserDto User(string id, string role, string? deletionState = null) => new()
    {
        UserId = id,
        Role = role,
        DeletionState = deletionState,
        PhoneNumber = "+251900100009",
        Woreda = "Adama",
        IsPhoneVerified = true,
        CreatedAt = "2026-01-01T00:00:00Z",
        UpdatedAt = "2026-01-01T00:00:00Z",
        Version = 1
    };

    private void ServeDeliveries(params Dictionary<string, object>[] rows)
        => _deliveries.QueryConfirmedBetweenAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<int>(),
                Arg.Any<Dictionary<string, AttributeValue>?>())
            .Returns((rows.ToList(), (Dictionary<string, AttributeValue>?)null));

    private void Rated(string rateeId)
        => _ratings.HasRatingSinceAsync(Arg.Is(rateeId), Arg.Is($"{OrderId}:{rateeId}"), Arg.Any<string>()).Returns(true);

    private Task AssertStampedOnce(string status = "delivered")
        => _orders.Received(1).TryStampAsync(OrderId,
            Arg.Is<Dictionary<string, object>>(f => f.Count == 1 && f.ContainsKey(RatingRules.ReminderAtField)),
            Arg.Is<IReadOnlyDictionary<string, string>>(c => c.Count == 1 && c["status"] == status));

    private Task AssertNoStamp()
        => _orders.DidNotReceive().TryStampAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(),
            Arg.Any<IReadOnlyDictionary<string, string>>());

    // ===== sent once =====

    [Fact]
    public async Task AnUnratedOrder_IsStampedOnce_AndNotAgainWithTheMarkerSet()
    {
        var first = await RunAsync();

        Assert.Equal("ok", Field(first, "outcome"));
        Assert.Equal("1", Field(first, "read"));
        Assert.Equal("1", Field(first, "sent"));
        await AssertStampedOnce();
        // The marker is the server's time, and the order write is the stamp only (no version bump).
        await _orders.Received(1).TryStampAsync(OrderId,
            Arg.Is<Dictionary<string, object>>(f => IsAboutNow(f[RatingRules.ReminderAtField])),
            Arg.Any<IReadOnlyDictionary<string, string>>());
        await _orders.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());

        _orders.ClearReceivedCalls();
        _order[RatingRules.ReminderAtField] = Iso(_now);
        var second = await RunAsync();

        Assert.Equal("0", Field(second, "sent"));
        Assert.Equal("1", Field(second, "reminded"));
        await AssertNoStamp();
    }

    [Fact]
    public async Task TheRun_IsNotGatedByCommitmentsEnabled()
    {
        var actual = await RunAsync(Sut(commitments: false));

        Assert.Equal("1", Field(actual, "sent"));
        await AssertStampedOnce();
    }

    [Theory]
    [InlineData("disbursing")]
    [InlineData("settled")]
    public async Task AnOrderBeingPaidOutOrSettled_IsStillReminded_ConditionedOnThatStatus(string status)
    {
        _order["status"] = status;

        await RunAsync();

        await AssertStampedOnce(status);
    }

    [Fact]
    public async Task AStampThatLosesTheRace_IsAConflict()
    {
        _orders.TryStampAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<IReadOnlyDictionary<string, string>>())
            .Returns(false);

        var actual = await RunAsync();

        Assert.Equal("0", Field(actual, "sent"));
        Assert.Equal("1", Field(actual, "conflicts"));
    }

    // ===== who is rated =====

    [Fact]
    public async Task BothRated_WritesNothing()
    {
        Rated(FarmerId);
        Rated(TruckerId);

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "rated"));
        await AssertNoStamp();
    }

    [Fact]
    public async Task OnlyTheFarmerRated_StillSends_AndEachRatingIsLookedForSinceAnHourBeforeTheConfirm()
    {
        Rated(FarmerId);

        await RunAsync();

        await AssertStampedOnce();
        var since = Iso(OrderCommitment.TryParseUtc((string)_delivery["confirmedAt"], out var confirmed) ? confirmed.AddHours(-1) : default);
        await _ratings.Received(1).HasRatingSinceAsync(FarmerId, $"{OrderId}:{FarmerId}", since);
        await _ratings.Received(1).HasRatingSinceAsync(TruckerId, $"{OrderId}:{TruckerId}", since);
    }

    [Fact]
    public async Task OnlyTheTruckerRated_StillSends()
    {
        Rated(TruckerId);

        await RunAsync();

        await AssertStampedOnce();
    }

    [Fact]
    public async Task ASelfPickup_ChecksOnlyTheFarmer()
    {
        _order[OrderCommitment.FulfillmentField] = OrderCommitment.Fulfillment.SelfPickup;
        _order.Remove("tripId");
        Rated(FarmerId);

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "rated"));
        await AssertNoStamp();
        // A trucker id left on a self-pickup row is never a ratee.
        await _ratings.DidNotReceive().HasRatingSinceAsync(Arg.Is(TruckerId), Arg.Any<string>(), Arg.Any<string>());
    }

    [Fact]
    public async Task ASelfPickup_WithTheFarmerUnrated_Sends()
    {
        _order[OrderCommitment.FulfillmentField] = OrderCommitment.Fulfillment.SelfPickup;
        _order.Remove("truckerId");
        _order.Remove("tripId");

        await RunAsync();

        await AssertStampedOnce();
    }

    [Fact]
    public async Task AnUnratedRateeWhoseAccountIsBeingDeleted_DoesNotCount()
    {
        Rated(TruckerId);
        _users.GetUserByIdAsync(FarmerId).Returns(User(FarmerId, "farmer", deletionState: "in_progress"));

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "rated"));
        await AssertNoStamp();
    }

    [Fact]
    public async Task ADeletedRateeIsDropped_TheOtherUnratedRateeStillSends()
    {
        _users.GetUserByIdAsync(FarmerId).Returns(User(FarmerId, "farmer", deletionState: "completed"));

        await RunAsync();

        await AssertStampedOnce();
    }

    // ===== the buyer =====

    [Theory]
    [InlineData("buyer", "in_progress")]
    [InlineData("farmer", null)]
    public async Task ABuyerBeingDeletedOrNoLongerABuyer_IsNotReminded(string role, string? deletionState)
    {
        _users.GetUserByIdAsync(BuyerId).Returns(User(BuyerId, role, deletionState));

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "buyerGone"));
        await AssertNoStamp();
    }

    [Fact]
    public async Task ABuyerWithoutAUsersRow_IsNotReminded()
    {
        _users.GetUserByIdAsync(BuyerId).Returns((UserDto?)null);

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "buyerGone"));
        await AssertNoStamp();
    }

    // ===== disputes =====

    [Theory]
    [InlineData("disputed")]
    [InlineData("dispute_resolved")]
    public async Task AnEscrowInDispute_WritesNothing(string escrowStatus)
    {
        _escrow = Escrow(escrowStatus);

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "disputed"));
        await AssertNoStamp();
    }

    [Theory]
    [InlineData("disputed", false)]
    [InlineData("dispute_resolved", false)]
    [InlineData("escrowed", true)]
    public async Task AHeldEscrow_CountsByTheStatusItWasHeldFrom(string heldFrom, bool sent)
    {
        _escrow = Escrow(EscrowHoldFields.Status);
        _escrow[EscrowHoldFields.HeldFromStatus] = heldFrom;

        var actual = await RunAsync();

        Assert.Equal(sent ? "1" : "0", Field(actual, "sent"));
        Assert.Equal(sent ? "0" : "1", Field(actual, "disputed"));
    }

    [Fact]
    public async Task ADisputedDeliveryEscrow_FoundByTheActiveDelivery_WritesNothing()
    {
        _escrow = null;
        _escrows.GetByDeliveryIdAsync(DeliveryId).Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-abc" }, { "deliveryId", DeliveryId }, { "status", "disputed" }
        });

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "disputed"));
        await AssertNoStamp();
    }

    [Fact]
    public async Task NoEscrowAtAll_IsNoDispute()
    {
        _escrow = null;
        _escrows.GetByDeliveryIdAsync(DeliveryId).Returns((Dictionary<string, object>?)null);

        await RunAsync();

        await AssertStampedOnce();
    }

    [Theory]
    [InlineData("disputeResolution", "farmer_wins")]
    [InlineData("disputedAt", "2026-11-26T08:00:00.0000000Z")]
    [InlineData("disputedBy", BuyerId)]
    public async Task ADeliveryThatWasEverDisputed_WritesNothing(string field, string value)
    {
        _delivery[field] = value;

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "disputed"));
        await AssertNoStamp();
        await _orders.DidNotReceive().GetByIdAsync(Arg.Any<string>(), Arg.Any<bool>());
    }

    [Fact]
    public async Task AnOrderWithAnAdminDisputeOverride_WritesNothing()
    {
        _order[OrderMoneyFields.DisputeOverrideAt] = Iso(_now.AddHours(-20));
        _order["disputeOverrideEscrowId"] = EscrowId;

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "disputed"));
        await AssertNoStamp();
    }

    [Fact]
    public async Task AnEscrowThatCannotBeRead_SkipsTheOrderForThisRun()
    {
        _escrows.GetByIdAsync(EscrowId, true).ThrowsAsync(new InvalidOperationException("throttled"));

        var actual = await RunAsync();

        Assert.Equal("ok", Field(actual, "outcome"));
        Assert.Equal("1", Field(actual, "escrowUnreadable"));
        Assert.Equal("0", Field(actual, "rowErrors"));
        await AssertNoStamp();
        Assert.Contains("its escrow could not be read", Logs);
        await _ratings.DidNotReceive().HasRatingSinceAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
    }

    // ===== deliveries that no longer count =====

    [Theory]
    [InlineData("disputed")]
    [InlineData("dispute_resolved")]
    [InlineData("in_transit")]
    [InlineData("cancelled")]
    public async Task AnOrderNotInARateableStatus_WritesNothing(string status)
    {
        _order["status"] = status;

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "notRateable"));
        await AssertNoStamp();
    }

    [Fact]
    public async Task ADeliveryThatIsNotTheOrdersActiveOne_WritesNothing()
    {
        _order["activeDeliveryId"] = "del-newer";

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "stale"));
        await AssertNoStamp();
    }

    [Fact]
    public async Task ADeliveryOfAnOrderThatIsGone_OrNamingNoOrder_WritesNothing()
    {
        var orphan = Delivery("del-orphan", "ord-gone");
        var unnamed = Delivery("del-unnamed");
        unnamed.Remove("orderId");
        ServeDeliveries(orphan, unnamed);
        _orders.GetByIdAsync("ord-gone", true).Returns((Dictionary<string, object>?)null);

        var actual = await RunAsync();

        Assert.Equal("2", Field(actual, "stale"));
        await AssertNoStamp();
    }

    // ===== the window, the pages, the run =====

    [Fact]
    public async Task TheWindow_IsTheDeliveriesConfirmed48To51HoursAgo_DeliveredOnly_InPagesOf50()
    {
        var before = DateTime.UtcNow;
        var actual = await RunAsync();
        var after = DateTime.UtcNow;

        await _deliveries.Received(1).QueryConfirmedBetweenAsync(
            Arg.Is("delivered"),
            Arg.Is<string>(from => Between(from, before.AddHours(-51), after.AddHours(-51))),
            Arg.Is<string>(to => Between(to, before.AddHours(-48), after.AddHours(-48))),
            Arg.Is(50),
            Arg.Is<Dictionary<string, AttributeValue>?>(key => key == null));
        Assert.True(OrderCommitment.TryParseUtc(Field(actual, "windowTo"), out var windowTo));
        Assert.Equal(Iso(windowTo.AddHours(-3)), Field(actual, "windowFrom"));
    }

    private static bool IsAboutNow(object stamped)
        => OrderCommitment.TryParseUtc(stamped.ToString(), out var at) && Math.Abs((at - DateTime.UtcNow).TotalMinutes) < 1;

    private static bool Between(string iso, DateTime from, DateTime to)
        => OrderCommitment.TryParseUtc(iso, out var at) && at >= from.AddSeconds(-1) && at <= to.AddSeconds(1)
           && iso == OrderCommitment.Iso(at);

    [Fact]
    public async Task EveryPage_IsRead_WithTheTokenOfTheOneBefore()
    {
        var token = new Dictionary<string, AttributeValue> { ["deliveryId"] = new AttributeValue { S = DeliveryId } };
        var second = Delivery("del-2", "ord-2");
        var order2 = TripOrder("delivered");
        order2["orderId"] = "ord-2";
        order2["activeDeliveryId"] = "del-2";
        _orders.GetByIdAsync("ord-2", true).Returns(order2);
        _escrows.GetByIdAsync("escrow-order-ord-2", true).Returns(Escrow("escrowed"));
        _deliveries.QueryConfirmedBetweenAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<int>(),
                Arg.Is<Dictionary<string, AttributeValue>?>(key => key == null))
            .Returns((new List<Dictionary<string, object>> { _delivery }, token));
        _deliveries.QueryConfirmedBetweenAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<int>(),
                Arg.Is<Dictionary<string, AttributeValue>?>(key => key == token))
            .Returns((new List<Dictionary<string, object>> { second }, (Dictionary<string, AttributeValue>?)null));

        var actual = await RunAsync();

        Assert.Equal("2", Field(actual, "pages"));
        Assert.Equal("2", Field(actual, "sent"));
        await AssertStampedOnce();
        await _orders.Received(1).TryStampAsync("ord-2", Arg.Any<Dictionary<string, object>>(), Arg.Any<IReadOnlyDictionary<string, string>>());
    }

    [Fact]
    public async Task AWindowThatNeverEnds_StopsAtThePageCap_AsPartial()
    {
        var token = new Dictionary<string, AttributeValue> { ["deliveryId"] = new AttributeValue { S = DeliveryId } };
        _deliveries.QueryConfirmedBetweenAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<int>(),
                Arg.Any<Dictionary<string, AttributeValue>?>())
            .Returns((new List<Dictionary<string, object>>(), token));

        var actual = await RunAsync();

        Assert.Equal("partial", Field(actual, "outcome"));
        Assert.Equal("pages", Field(actual, "stopReason"));
        Assert.Equal(OrderCronFunction.RatingReminderMaxPages.ToString(), Field(actual, "pages"));
    }

    [Fact]
    public async Task ARowThatThrows_IsCounted_AndTheRunGoesOn()
    {
        var second = Delivery("del-2", "ord-2");
        var order2 = TripOrder("delivered");
        order2["orderId"] = "ord-2";
        order2["activeDeliveryId"] = "del-2";
        ServeDeliveries(_delivery, second);
        _orders.GetByIdAsync(OrderId, true).ThrowsAsync(new InvalidOperationException("throttled"));
        _orders.GetByIdAsync("ord-2", true).Returns(order2);
        _escrows.GetByIdAsync("escrow-order-ord-2", true).Returns(Escrow("escrowed"));

        var actual = await RunAsync();

        Assert.Equal("1", Field(actual, "rowErrors"));
        Assert.Equal("1", Field(actual, "sent"));
        await _orders.Received(1).TryStampAsync("ord-2", Arg.Any<Dictionary<string, object>>(), Arg.Any<IReadOnlyDictionary<string, string>>());
    }

    [Fact]
    public async Task WithoutTheRatingsTable_NothingIsReadOrWritten()
    {
        var actual = await RunAsync(Sut(withRatings: false));

        Assert.Equal("unconfigured", Field(actual, "outcome"));
        Assert.Contains("ORDER_CRON_RATING_REMINDERS_UNCONFIGURED missing=ratings", Logs);
        await _deliveries.DidNotReceive().QueryConfirmedBetweenAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(),
            Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>());
        await AssertNoStamp();
    }
}
