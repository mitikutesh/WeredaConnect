using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using System.Reflection;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;
using WeredaConnect.Server.Tests.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>Tests for the rating entity handler in SyncFunction.</summary>
public class SyncFunctionRatingTests
{
    private static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
    };

    private readonly ISyncMetadataRepository _meta = Substitute.For<ISyncMetadataRepository>();
    private readonly ICropRepository _crop = Substitute.For<ICropRepository>();
    private readonly IAmazonDynamoDB _ddb = Substitute.For<IAmazonDynamoDB>();
    private readonly IOrderRepository _orders = Substitute.For<IOrderRepository>();
    private readonly IRatingRepository _ratings = Substitute.For<IRatingRepository>();

    /// <summary>WC-281: the rater's day counter. Every rating is the first of its day unless a test says otherwise.</summary>
    private readonly IRateLimitRepository _limits = Substitute.For<IRateLimitRepository>();
    private readonly SyncFunction _fn;
    private readonly TestLambdaContext _ctx = new();

    public SyncFunctionRatingTests()
    {
        _meta.IdempotencyKeyExistsAsync(Arg.Any<string>()).Returns(false);
        _limits.IncrementAsync(Arg.Any<string>(), Arg.Any<int>()).Returns(1);
        _ratings.CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>())
            .Returns(AuthResult<Dictionary<string, object>>.Success(
                new Dictionary<string, object>
                {
                    { "ratingId", "order-1:farmer-1" },
                    { "version", "1" },
                }));
        _fn = new SyncFunction(_meta, _crop, _ddb, "trips", "deliveries",
            orderRepo: _orders, ratingRepo: _ratings)
        { ReportRateLimits = _limits };
    }

    private void OrderReturns(string status = "delivered", string buyerId = "buyer-1",
        string farmerId = "farmer-1", string? truckerId = "trucker-1")
    {
        var order = new Dictionary<string, object>
        {
            { "orderId", "order-1" },
            { "buyerId", buyerId },
            { "farmerId", farmerId },
            { "status", status },
        };
        if (truckerId != null)
        {
            order["truckerId"] = truckerId;
        }

        _orders.GetByIdAsync("order-1").Returns(order);
    }

    private static APIGatewayProxyRequest Req(SyncOperationRequest op, string userId, string? role)
    {
        var authorizer = new APIGatewayCustomAuthorizerContext { { "userId", userId } };
        if (role != null)
        {
            authorizer["custom:role"] = role;
        }

        var body = new SyncRequest
        {
            SyncBatchId = "b1",
            ClientId = "d1",
            Operations = new List<SyncOperationRequest> { op },
        };
        return new APIGatewayProxyRequest
        {
            Body = JsonSerializer.Serialize(body, Json),
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };
    }

    private static SyncOperationRequest RatingOp(
        string rateeId = "farmer-1",
        string rateeRole = "farmer",
        string raterId = "buyer-1",
        int stars = 5,
        string? ratingId = null)
    {
        ratingId ??= $"order-1:{rateeId}";
        return new SyncOperationRequest
        {
            OperationId = "op-rating",
            IdempotencyKey = $"{raterId}:rating:{ratingId}:create:1",
            EntityType = "rating",
            EntityId = ratingId,
            Action = "create",
            Data = new Dictionary<string, object>
            {
                { "ratingId", ratingId },
                { "orderId", "order-1" },
                { "raterId", raterId },
                { "rateeId", rateeId },
                { "rateeRole", rateeRole },
                { "stars", stars },
            },
            Timestamp = "2026-07-09T10:00:00Z",
        };
    }

    [Fact]
    public async Task BuyerRatesFarmer_Succeeds()
    {
        OrderReturns();

        var response = await _fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Equal(200, response.StatusCode);
        Assert.Contains("success", response.Body);
        await _ratings.Received(1).CreateAsync("order-1:farmer-1",
            Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task NonBuyerCannotRate()
    {
        OrderReturns();

        var response = await _fn.FunctionHandler(Req(RatingOp(), "farmer-1", "farmer"), _ctx);

        Assert.Contains("RATING_UNAUTHORIZED", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(),
            Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RatingBeforeDelivery_IsRejected()
    {
        OrderReturns(status: "created");

        var response = await _fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_FORBIDDEN", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(),
            Arg.Any<Dictionary<string, object>>());
    }

    [Theory]
    [InlineData("delivered")]
    [InlineData("disbursing")]
    [InlineData("settled")]
    public async Task RatingADeliveredOrder_IsAllowedWhileItsMoneyIsPaidOutAndAfter(string status)
    {
        // ESC-09: the order follows the money (delivered, disbursing, settled); disbursing can last
        // days in the manual payout queue, so the buyer may rate during it.
        OrderReturns(status: status);

        var response = await _fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        await _ratings.Received(1).CreateAsync("order-1:farmer-1", Arg.Any<Dictionary<string, object>>());
    }

    [Theory]
    [InlineData("dispute_resolved")]
    [InlineData("accepted")]
    public async Task RatingAnOrderNotDelivered_IsRejected_WithTheStatusesThatAllowIt(string status)
    {
        OrderReturns(status: status);

        var response = await _fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_FORBIDDEN: You can only rate a delivered order (delivered, disbursing or settled).", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RatingOnDisputedOrder_IsRejected()
    {
        // SIM-12: a dispute (escrow or delivery) moves the order to disputed, which keeps
        // ratings blocked until the dispute is resolved.
        OrderReturns(status: "disputed");

        var response = await _fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_FORBIDDEN", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(),
            Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RatingSomeoneElsesOrder_IsRejected()
    {
        OrderReturns(buyerId: "buyer-2");

        var response = await _fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_FORBIDDEN", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(),
            Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task InvalidStars_IsRejected()
    {
        OrderReturns();

        var response = await _fn.FunctionHandler(Req(RatingOp(stars: 6), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_VALIDATION", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(),
            Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RateeNotOnOrder_IsRejected()
    {
        OrderReturns();

        var response = await _fn.FunctionHandler(
            Req(RatingOp(rateeId: "stranger-9"), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_VALIDATION", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(),
            Arg.Any<Dictionary<string, object>>());
    }

    // --- ACC-02: no rating for a deleted account ---

    private SyncFunction WithRatee(string? deletionState)
    {
        var users = Substitute.For<IUserRepository>();
        users.GetUserByIdAsync("farmer-1").Returns(new UserDto
        {
            UserId = "farmer-1",
            PhoneNumber = deletionState == null ? "+251900000002" : "",
            Role = "farmer",
            Woreda = deletionState == null ? "Adama" : "",
            IsPhoneVerified = deletionState == null,
            DeletionState = deletionState,
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1,
        });
        return new SyncFunction(_meta, _crop, _ddb, "trips", "deliveries",
            userRepo: users, orderRepo: _orders, ratingRepo: _ratings)
        { ReportRateLimits = _limits };
    }

    [Theory]
    [InlineData("in_progress")]
    [InlineData("completed")]
    public async Task RatingForAnAccountBeingOrAlreadyDeleted_IsRefused(string state)
    {
        OrderReturns(status: "settled");

        var response = await WithRatee(state).FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("SYNC_VALIDATION", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(),
            Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RatingForALiveAccount_StillSucceeds_WithTheUsersTable()
    {
        OrderReturns(status: "settled");

        var response = await WithRatee(null).FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        await _ratings.Received(1).CreateAsync("order-1:farmer-1", Arg.Any<Dictionary<string, object>>());
    }

    // Persona sim 2026-11-19, BUG-3: a buyer account on the farmer's own phone bought from that
    // farmer and left a public 5 star rating. The rating is stored, but outside the aggregate.

    private static UserDto User(string userId, string role, string phone, string? faydaId = null, params string[] devices) => new()
    {
        UserId = userId,
        PhoneNumber = phone,
        Role = role,
        Woreda = "Debre Birhan",
        IsPhoneVerified = true,
        FaydaId = faydaId,
        KnownDevices = devices.ToList(),
        CreatedAt = "2026-01-01T00:00:00Z",
        UpdatedAt = "2026-01-01T00:00:00Z",
        Version = 1,
    };

    private SyncFunction WithParties(UserDto rater, UserDto ratee)
    {
        var users = Substitute.For<IUserRepository>();
        users.GetUserByIdAsync(rater.UserId).Returns(rater);
        users.GetUserByIdAsync(ratee.UserId).Returns(ratee);
        _ratings.CreateOutsideAggregateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<string>())
            .Returns(AuthResult<Dictionary<string, object>>.Success(
                new Dictionary<string, object> { { "ratingId", "order-1:farmer-1" }, { "version", "1" } }));
        return new SyncFunction(_meta, _crop, _ddb, "trips", "deliveries",
            userRepo: users, orderRepo: _orders, ratingRepo: _ratings)
        { ReportRateLimits = _limits };
    }

    [Fact]
    public async Task RatingBetweenAccountsOnOneDevice_IsStoredOutsideTheAggregate_AndAnsweredLikeAnyOther()
    {
        OrderReturns(status: "settled");
        var fn = WithParties(
            User("buyer-1", "buyer", "+251900000001", null, "device-other", "device-shared"),
            User("farmer-1", "farmer", "+251900000002", null, "device-shared"));

        var linked = await fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        await _ratings.Received(1).CreateOutsideAggregateAsync(
            "order-1:farmer-1", Arg.Any<Dictionary<string, object>>(), "linked_accounts");
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());

        // No hint to the rater: the answer is byte for byte the one a counted rating gets.
        var counted = await WithParties(
                User("buyer-1", "buyer", "+251900000001", null, "device-a"),
                User("farmer-1", "farmer", "+251900000002", null, "device-b"))
            .FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);
        Assert.Contains("success", linked.Body);
        Assert.Equal(counted.Body, linked.Body);
    }

    [Theory]
    [InlineData("+251900000002", "FAYDA-9", "FAYDA-9")] // one Fayda ID on both rows
    [InlineData("+251900000001", null, null)] // one phone number on both rows
    public async Task RatingBetweenTwoAccountsOfOneIdentity_IsStoredOutsideTheAggregate(
        string farmerPhone, string? buyerFayda, string? farmerFayda)
    {
        OrderReturns(status: "delivered");
        var fn = WithParties(
            User("buyer-1", "buyer", "+251900000001", buyerFayda),
            User("farmer-1", "farmer", farmerPhone, farmerFayda));

        var response = await fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        await _ratings.Received(1).CreateOutsideAggregateAsync(
            "order-1:farmer-1", Arg.Any<Dictionary<string, object>>(), "linked_accounts");
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RatingBetweenUnrelatedAccounts_StillCounts()
    {
        OrderReturns(status: "settled");
        var fn = WithParties(
            User("buyer-1", "buyer", "+251900000001", "FAYDA-1", "device-a"),
            User("farmer-1", "farmer", "+251900000002", "FAYDA-2", "device-b"));

        var response = await fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        await _ratings.Received(1).CreateAsync("order-1:farmer-1", Arg.Any<Dictionary<string, object>>());
        await _ratings.DidNotReceive().CreateOutsideAggregateAsync(
            Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<string>());
    }

    [Fact]
    public async Task RatingByAccountsThatNeverSentADeviceId_StillCounts()
    {
        // Apps from before X-Device-Id have no knownDevices: two empty lists share nothing.
        OrderReturns(status: "settled");
        var fn = WithParties(User("buyer-1", "buyer", "+251900000001"), User("farmer-1", "farmer", "+251900000002"));

        await fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        await _ratings.Received(1).CreateAsync("order-1:farmer-1", Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RatingOfATruckerOnTheRatersDevice_IsStoredOutsideTheAggregateToo()
    {
        OrderReturns(status: "settled");
        var fn = WithParties(
            User("buyer-1", "buyer", "+251900000001", null, "device-shared"),
            User("trucker-1", "trucker", "+251900000003", null, "device-shared"));

        var response = await fn.FunctionHandler(
            Req(RatingOp(rateeId: "trucker-1", rateeRole: "trucker"), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        await _ratings.Received(1).CreateOutsideAggregateAsync(
            "order-1:trucker-1", Arg.Any<Dictionary<string, object>>(), "linked_accounts");
    }

    [Fact]
    public async Task ARaterRowThatCannotBeRead_CountsTheRating_AndNeverFailsIt()
    {
        OrderReturns(status: "settled");
        var users = Substitute.For<IUserRepository>();
        users.GetUserByIdAsync("farmer-1").Returns(User("farmer-1", "farmer", "+251900000002", null, "device-shared"));
        users.GetUserByIdAsync("buyer-1").Returns<UserDto?>(_ => throw new InvalidOperationException("users down"));
        var fn = new SyncFunction(_meta, _crop, _ddb, "trips", "deliveries",
            userRepo: users, orderRepo: _orders, ratingRepo: _ratings)
        { ReportRateLimits = _limits };

        var response = await fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        await _ratings.Received(1).CreateAsync("order-1:farmer-1", Arg.Any<Dictionary<string, object>>());
    }

    // Persona sim 2026-11-19, BUG-1: the order read delivered while its escrow was disputed (a
    // dispute raised in transit), and the rating went through.

    private SyncFunction WithOrderEscrow(IEscrowRepository escrows)
        => new(_meta, _crop, _ddb, "trips", "deliveries",
            orderRepo: _orders, escrowRepo: escrows, ratingRepo: _ratings)
        { ReportRateLimits = _limits };

    private static IEscrowRepository EscrowIn(string status)
    {
        var escrows = Substitute.For<IEscrowRepository>();
        escrows.GetByIdAsync("escrow-order-order-1", true).Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-order-order-1" }, { "orderId", "order-1" }, { "status", status },
        });
        return escrows;
    }

    [Theory]
    [InlineData("disputed")]
    [InlineData("dispute_resolved")]
    public async Task RatingOfADeliveredOrder_WhoseEscrowIsInDispute_IsRefused(string escrowStatus)
    {
        OrderReturns(status: "delivered");

        var response = await WithOrderEscrow(EscrowIn(escrowStatus))
            .FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_FORBIDDEN: This order is in dispute and cannot be rated.", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Theory]
    [InlineData("escrowed")]
    [InlineData("released")]
    public async Task RatingOfADeliveredOrder_WhoseEscrowIsNotInDispute_Succeeds(string escrowStatus)
    {
        OrderReturns(status: "delivered");

        var response = await WithOrderEscrow(EscrowIn(escrowStatus))
            .FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        await _ratings.Received(1).CreateAsync("order-1:farmer-1", Arg.Any<Dictionary<string, object>>());
    }

    [Theory]
    [InlineData("dispute_resolved", false)]
    [InlineData("escrowed", true)]
    public async Task RatingOfADeliveredOrder_WhoseEscrowIsHeld_CountsByTheStatusItWasHeldFrom(string heldFrom, bool rated)
    {
        OrderReturns(status: "delivered");
        var escrows = EscrowIn("held");
        (await escrows.GetByIdAsync("escrow-order-order-1", true))!["heldFromStatus"] = heldFrom;

        var response = await WithOrderEscrow(escrows).FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Equal(!rated, response.Body.Contains("RATING_FORBIDDEN: This order is in dispute"));
        await _ratings.Received(rated ? 1 : 0).CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RatingOfADeliveredOrder_WhoseMoneyIsADisputedDeliveryEscrow_IsRefused()
    {
        // No order escrow: the money was paid through POST /escrow/initiate and is found by the delivery.
        OrderReturns(status: "delivered");
        (await _orders.GetByIdAsync("order-1"))!["activeDeliveryId"] = "del-1";
        var escrows = Substitute.For<IEscrowRepository>();
        escrows.GetByDeliveryIdAsync("del-1").Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-abc" }, { "deliveryId", "del-1" }, { "status", "disputed" },
        });

        var response = await WithOrderEscrow(escrows).FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_FORBIDDEN: This order is in dispute and cannot be rated.", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RatingOfADeliveredOrder_WithoutAnEscrowRecord_Succeeds()
    {
        // A cash order, or one from before order escrows: nothing says it is in dispute.
        OrderReturns(status: "delivered");

        var response = await WithOrderEscrow(Substitute.For<IEscrowRepository>())
            .FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
    }

    [Fact]
    public async Task RatingOfADeliveredOrder_WhoseEscrowCannotBeRead_IsRefusedForNow_WithoutACode()
    {
        // Unprefixed, so the clients retry it: RATING_FORBIDDEN would be permanent.
        OrderReturns(status: "delivered");
        var escrows = Substitute.For<IEscrowRepository>();
        escrows.GetByIdAsync("escrow-order-order-1", true)
            .Returns<Dictionary<string, object>?>(_ => throw new InvalidOperationException("throttled"));

        var response = await WithOrderEscrow(escrows).FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("\"status\":\"error\"", response.Body);
        Assert.Contains("payment could not be read. Please try again later.", response.Body);
        Assert.DoesNotContain("RATING_", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }
    // ===== GCR-03: a late rating re-evaluates the order's conduct stamp once =====

    private static ConductStamp ConductRow(string userId, string party, DateTime recordedAt) => new()
    {
        UserId = userId,
        OrderId = "order-1",
        Party = party,
        FarmerId = "farmer-1",
        TruckerId = "trucker-1",
        BuyerId = "buyer-1",
        Counted = true,
        OccurredAt = recordedAt,
        RecordedAt = recordedAt
    };

    private (SyncFunction Fn, FakeConductStamps Stamps) WithConduct(IOrderRepository? stampOrders = null)
    {
        var stamps = new FakeConductStamps();
        var recorded = DateTime.UtcNow.AddDays(-2);
        stamps.Rows[("buyer-1", "order-1")] = ConductRow("buyer-1", "buyer", recorded);
        stamps.Rows[("farmer-1", "order-1")] = ConductRow("farmer-1", "farmer", recorded);
        stamps.Rows[("trucker-1", "order-1")] = ConductRow("trucker-1", "trucker", recorded);
        var settled = new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "buyerId", "buyer-1" }, { "farmerId", "farmer-1" }, { "truckerId", "trucker-1" },
            { "tripId", "trip-1" }, { "fulfillment", "trucker" }, { "status", "settled" }, { "orderTotal", "1200" },
            { "updatedAt", "2026-11-20T09:00:00.000Z" }
        };
        _orders.GetByIdAsync("order-1").Returns(settled);
        _orders.GetByIdAsync("order-1", true).Returns(settled);
        var service = new ConductStampService(stamps, Substitute.For<IDeliveryRepository>(), stampOrders ?? _orders, _ratings,
            null, Substitute.For<IFraudDetectionService>());
        var fn = new SyncFunction(_meta, _crop, _ddb, "trips", "deliveries", orderRepo: _orders, ratingRepo: _ratings)
        {
            ReportRateLimits = _limits,
            ConductStamps = service
        };
        return (fn, stamps);
    }

    [Fact]
    public async Task GCR03_TheRatingThatCompletesTheSet_ReevaluatesTheStampOnce()
    {
        var (fn, stamps) = WithConduct();
        _ratings.GetByIdAsync("order-1:farmer-1", true).Returns(new Dictionary<string, object> { { "ratingId", "order-1:farmer-1" } });
        _ratings.GetByIdAsync("order-1:trucker-1", true).Returns(new Dictionary<string, object> { { "ratingId", "order-1:trucker-1" } });

        var response = await fn.FunctionHandler(Req(RatingOp("trucker-1", "trucker"), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        var buyer = stamps.Rows[("buyer-1", "order-1")];
        Assert.NotNull(buyer.ReevaluatedAt);
        Assert.Equal("earned", buyer.Steps.Single(s => s.Id == "rated_parties").Result);
        Assert.All(stamps.Rows.Values, row => Assert.NotNull(row.ReevaluatedAt));
    }

    [Fact]
    public async Task GCR03_TheFirstOfTwoRatings_DoesNotTakeTheReevaluation()
    {
        var (fn, stamps) = WithConduct();
        _ratings.GetByIdAsync("order-1:trucker-1", true).Returns((Dictionary<string, object>?)null);

        var response = await fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        Assert.All(stamps.Rows.Values, row => Assert.Null(row.ReevaluatedAt));
        Assert.Equal(0, stamps.Gets);
    }

    [Fact]
    public async Task GCR03_AReevaluationThatFails_LeavesTheRatingASuccess()
    {
        var failing = Substitute.For<IOrderRepository>();
        failing.GetByIdAsync("order-1", true).Returns<Dictionary<string, object>?>(_ => throw new InvalidOperationException("down"));
        var (fn, stamps) = WithConduct(failing);
        _ratings.GetByIdAsync("order-1:trucker-1", true).Returns(new Dictionary<string, object> { { "ratingId", "order-1:trucker-1" } });

        var response = await fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("success", response.Body);
        Assert.All(stamps.Rows.Values, row => Assert.Null(row.ReevaluatedAt));
    }

    // ----- WC-281: the rater's daily cap (lite-mode.md section 9) -----

    private static readonly DateTime CapNow = new(2027, 1, 2, 23, 59, 0, DateTimeKind.Utc);

    private SyncFunction WithCap(int cap = 10, DateTime? now = null, IFraudDetectionService? fraud = null)
        => new(_meta, _crop, _ddb, "trips", "deliveries", fraudService: fraud, orderRepo: _orders, ratingRepo: _ratings)
        {
            ReportRateLimits = _limits,
            RatingsDailyCap = cap,
            ReportClock = () => now ?? CapNow
        };

    [Theory]
    [InlineData(1)]
    [InlineData(9)]
    [InlineData(10)]
    public async Task DailyCap_UpToTheCap_TheRatingIsStored(int givenToday)
    {
        OrderReturns();
        _limits.IncrementAsync("RATING_DAY#buyer-1#2027-01-02", Arg.Any<int>()).Returns(givenToday);

        var response = await WithCap().FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("\"success\"", response.Body);
        await _ratings.Received(1).CreateAsync("order-1:farmer-1", Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task DailyCap_OverTheCap_IsRefusedWithItsCode_AndNothingIsWritten()
    {
        OrderReturns();
        _limits.IncrementAsync("RATING_DAY#buyer-1#2027-01-02", Arg.Any<int>()).Returns(11);
        var fraud = Substitute.For<IFraudDetectionService>();

        var response = await WithCap(fraud: fraud).FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Equal(200, response.StatusCode);
        Assert.Contains("\"error\"", response.Body);
        Assert.Contains("RATING_RATE_LIMITED: ", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
        await _ratings.DidNotReceive().CreateOutsideAggregateAsync(
            Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<string>());
        // As the other daily caps: a refusal over the cap writes no fraud signal.
        Assert.DoesNotContain(fraud.ReceivedCalls(), c => c.GetMethodInfo().Name
            is nameof(IFraudDetectionService.RecordFraudSignalAsync) or nameof(IFraudDetectionService.RecordAttributedSignalAsync));
    }

    [Fact]
    public async Task DailyCap_CountsByRaterAndUtcDay_AndANewDayStartsAgain()
    {
        OrderReturns();
        _limits.IncrementAsync("RATING_DAY#buyer-1#2027-01-02", Arg.Any<int>()).Returns(11);
        _limits.IncrementAsync("RATING_DAY#buyer-1#2027-01-03", Arg.Any<int>()).Returns(1);

        var lastMinute = await WithCap().FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);
        var nextDay = await WithCap(now: CapNow.AddMinutes(1)).FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_RATE_LIMITED", lastMinute.Body);
        Assert.Contains("\"success\"", nextDay.Body);
        await _limits.Received(1).IncrementAsync("RATING_DAY#buyer-1#2027-01-03", 2 * 24 * 60 * 60);
    }

    [Fact]
    public async Task DailyCap_ARatingAlreadyStored_CostsNoQuota_AndAnswersConflictAsBefore()
    {
        OrderReturns();
        // The resend check is a consistent read: the eventually consistent one may not see a
        // rating stored a moment ago, and the resend would be charged a second unit.
        _ratings.GetByIdAsync("order-1:farmer-1", true).Returns(new Dictionary<string, object> { { "ratingId", "order-1:farmer-1" } });
        _ratings.CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>())
            .Returns(AuthResult<Dictionary<string, object>>.Failure(409, "RATING_EXISTS", "Rating already exists."));
        _limits.IncrementAsync(Arg.Any<string>(), Arg.Any<int>()).Returns(11);

        var response = await WithCap().FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("\"conflict\"", response.Body);
        await _limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    [Fact]
    public async Task DailyCap_TheResendCheck_NeverUsesTheEventuallyConsistentRead()
    {
        OrderReturns();

        await WithCap().FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        await _ratings.Received(1).GetByIdAsync("order-1:farmer-1", true);
        await _ratings.DidNotReceive().GetByIdAsync("order-1:farmer-1");
        await _ratings.DidNotReceive().GetByIdAsync("order-1:farmer-1", false);
    }

    [Fact]
    public async Task DailyCap_IsTakenAfterTheLinkedAccountsRead_SoNothingBeforeTheWriteCostsQuota()
    {
        OrderReturns(status: "settled");
        var calls = new List<string>();
        var users = Substitute.For<IUserRepository>();
        users.GetUserByIdAsync(Arg.Any<string>()).Returns(call =>
        {
            calls.Add($"user:{call.ArgAt<string>(0)}");
            return User(call.ArgAt<string>(0), call.ArgAt<string>(0) == "buyer-1" ? "buyer" : "farmer",
                call.ArgAt<string>(0) == "buyer-1" ? "+251900000001" : "+251900000002", null, call.ArgAt<string>(0));
        });
        _limits.IncrementAsync(Arg.Any<string>(), Arg.Any<int>()).Returns(_ =>
        {
            calls.Add("cap");
            return 1;
        });
        var fn = new SyncFunction(_meta, _crop, _ddb, "trips", "deliveries",
            userRepo: users, orderRepo: _orders, ratingRepo: _ratings)
        { ReportRateLimits = _limits };

        var response = await fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("\"success\"", response.Body);
        Assert.Equal("cap", calls.Last());
        Assert.Contains("user:buyer-1", calls);
    }

    [Fact]
    public async Task DailyCap_ARatingRefusedForItsOrder_CostsNoQuota()
    {
        OrderReturns(status: "in_transit");

        var response = await WithCap().FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_FORBIDDEN", response.Body);
        _limits.ReceivedCalls().Should().BeEmpty();
    }

    [Fact]
    public async Task DailyCap_Zero_AcceptsNoRating()
    {
        OrderReturns();

        var response = await WithCap(cap: 0).FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("RATING_RATE_LIMITED", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task DailyCap_ParallelRatings_NeverStoreMoreThanTheCap()
    {
        OrderReturns();
        var counter = 0;
        _limits.IncrementAsync(Arg.Any<string>(), Arg.Any<int>()).Returns(_ => Interlocked.Increment(ref counter));
        var fn = WithCap(cap: 3);

        // One context each: the test logger is not made for parallel writers.
        var responses = await Task.WhenAll(Enumerable.Range(0, 12).Select(_ => Task.Run(
            () => fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), new TestLambdaContext()))));

        Assert.Equal(3, responses.Count(r => r.Body.Contains("\"success\"")));
        Assert.Equal(9, responses.Count(r => r.Body.Contains("RATING_RATE_LIMITED")));
        await _ratings.Received(3).CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task DailyCap_ACounterThatCannotBeMoved_WritesNothing_AndTheClientMayRetry()
    {
        OrderReturns();
        _limits.IncrementAsync(Arg.Any<string>(), Arg.Any<int>())
            .Returns<int>(_ => throw new InvalidOperationException("dynamo down"));

        var response = await WithCap().FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("\"error\"", response.Body);
        Assert.Contains("Ratings cannot be saved right now", response.Body);
        Assert.DoesNotContain("RATING_", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task DailyCap_WithoutTheRateLimitsTable_WritesNothing()
    {
        OrderReturns();
        var fn = new SyncFunction(_meta, _crop, _ddb, "trips", "deliveries", orderRepo: _orders, ratingRepo: _ratings);

        var response = await fn.FunctionHandler(Req(RatingOp(), "buyer-1", "buyer"), _ctx);

        Assert.Contains("Ratings cannot be saved right now", response.Body);
        await _ratings.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());
    }

    [Theory]
    [InlineData(null, 10)]
    [InlineData("", 10)]
    [InlineData("ten", 10)]
    [InlineData("-3", 10)]
    [InlineData("0", 0)]
    [InlineData("25", 25)]
    public void DailyCap_TheEnvironmentValue_UnsetOrUnreadableIsTheDefault(string? value, int expected)
        => Assert.Equal(expected, WeredaConnect.Server.Helpers.RatingRules.ParseDailyCap(value));
}
