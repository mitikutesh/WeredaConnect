using Amazon.DynamoDBv2;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.Core;
using Amazon.Lambda.TestUtilities;
using Amazon.S3;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// FUP-111 (fraud-detection-architecture.md section 15): the REST read refusals no current app asks for
/// write <c>ROLE_FORBIDDEN</c> on the caller, with the refused id as the entity; the ones the apps send
/// for honest users write nothing; a failed write never changes the 403. FUP-610: the same for the
/// photo upload refusals and <c>GET /intents</c>.
/// </summary>
public class ReadRefusalSignalTests
{
    private const string Role = FraudDetectionService.RoleForbiddenSignal;

    private readonly IFraudDetectionService _fraud = Substitute.For<IFraudDetectionService>();
    private readonly ICropRepository _crops = Substitute.For<ICropRepository>();
    private readonly ITripRepository _trips = Substitute.For<ITripRepository>();
    private readonly IOrderRepository _orders = Substitute.For<IOrderRepository>();
    private readonly IDeliveryRepository _deliveries = Substitute.For<IDeliveryRepository>();
    private readonly IMessageRepository _messages = Substitute.For<IMessageRepository>();
    private readonly TestLambdaContext _ctx = new();

    private static APIGatewayProxyRequest Get(
        string path,
        string? userId,
        string? role,
        Dictionary<string, string>? query = null,
        string? id = null)
    {
        APIGatewayCustomAuthorizerContext? authorizer = null;
        if (userId != null)
        {
            authorizer = new APIGatewayCustomAuthorizerContext { { "sub", userId } };
            if (role != null)
            {
                authorizer["custom:role"] = role;
            }
        }

        return new APIGatewayProxyRequest
        {
            HttpMethod = "GET",
            Path = path,
            QueryStringParameters = query,
            PathParameters = id == null ? null : new Dictionary<string, string> { { "id", id } },
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };
    }

    private Task AssertNoSignal()
        => _fraud.DidNotReceiveWithAnyArgs().RecordFraudSignalAsync(default!, default!, default, default!, default);

    private Task AssertSignal(string callerId, string? entityId, string entityType, string descriptionPart)
        => _fraud.Received(1).RecordFraudSignalAsync(
            Arg.Is(callerId), Arg.Is(Role), Arg.Is<string?>(e => e == entityId), Arg.Is(entityType),
            Arg.Is<string?>(d => d != null && d.Contains(descriptionPart)));

    // ── Sources ──────────────────────────────────────────────────────────

    [Fact]
    public async Task Crops_FarmerNamingAnotherFarmer_RecordsTheNamedUser()
    {
        var fn = new CropFunction(_crops, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/crops", "farmer-1", "farmer", new() { { "farmerId", "farmer-2" } }), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("CROP_FORBIDDEN", response.Body);
        await AssertSignal("farmer-1", "farmer-2", "user", "CROP_FORBIDDEN");
    }

    [Fact]
    public async Task Trips_TruckerNamingAnotherTrucker_RecordsTheNamedUser()
    {
        var fn = new TripFunction(_trips, _fraud);

        var response = await fn.FunctionHandler(
            Get("/trips", "trucker-1", "trucker", new() { { "truckerId", "trucker-2" } }), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("TRIP_FORBIDDEN", response.Body);
        await AssertSignal("trucker-1", "trucker-2", "user", "TRIP_FORBIDDEN");
    }

    [Theory]
    [InlineData("buyerId", "buyer")]
    [InlineData("farmerId", "buyer")]
    [InlineData("truckerId", "farmer")]
    public async Task Orders_PartyFilterNamingAnotherUser_RecordsTheNamedUser(string param, string role)
    {
        var fn = new OrderFunction(_orders, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/orders", "user-1", role, new() { { param, "user-2" } }), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("ORDER_FORBIDDEN", response.Body);
        await AssertSignal("user-1", "user-2", "user", $"as {param}");
    }

    [Theory]
    [InlineData("farmerId", "farmer")]
    [InlineData("truckerId", "trucker")]
    public async Task Deliveries_PartyFilterNamingAnotherUser_RecordsTheNamedUser(string param, string role)
    {
        var fn = new DeliveryFunction(_deliveries, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/deliveries", "user-1", role, new() { { param, "user-2" } }), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("DELIVERY_UNAUTHORIZED", response.Body);
        await AssertSignal("user-1", "user-2", "user", $"as {param}");
    }

    [Fact]
    public async Task DeliveryById_NonParticipant_RecordsTheDelivery()
    {
        _deliveries.GetByIdAsync("delivery-1").Returns(new Dictionary<string, object>
        {
            ["deliveryId"] = "delivery-1",
            ["buyerId"] = "buyer-2",
            ["farmerId"] = "farmer-2",
            ["truckerId"] = "trucker-2",
            ["status"] = "in_transit",
        });
        var fn = new DeliveryFunction(_deliveries, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/deliveries/delivery-1", "buyer-1", "buyer", id: "delivery-1"), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("DELIVERY_UNAUTHORIZED", response.Body);
        await AssertSignal("buyer-1", "delivery-1", "delivery", "no party");
    }

    [Fact]
    public async Task MessageById_NeitherSenderNorRecipient_RecordsTheMessage()
    {
        _messages.GetByIdAsync("msg-1").Returns(Message("msg-1", senderId: "buyer-2", recipientId: "farmer-2"));
        var fn = new MessageFunction(_messages, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/messages/msg-1", "buyer-1", "buyer", id: "msg-1"), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("MESSAGE_FORBIDDEN", response.Body);
        await AssertSignal("buyer-1", "msg-1", "message", "neither sent nor received");
    }

    [Theory]
    [InlineData("farmer")]
    [InlineData("trucker")]
    public async Task Match_NonBuyerRole_RecordsWithoutAnEntity(string role)
    {
        var fn = new MatchFunction(_crops, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/match", "user-1", role, new() { { "cropType", "teff" } }), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("MATCH_FORBIDDEN", response.Body);
        await AssertSignal("user-1", null, "match", "GET /match");
    }

    [Fact]
    public async Task PartyFilterValueNotIdShaped_StoredAsUnreadableId()
    {
        var fn = new OrderFunction(_orders, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/orders", "buyer-1", "buyer", new() { { "buyerId", new string('x', 65) } }), _ctx);
        var spaced = await fn.FunctionHandler(
            Get("/orders", "buyer-1", "buyer", new() { { "farmerId", "<b>free text</b>" } }), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Equal(403, spaced.StatusCode);
        await _fraud.Received(2).RecordFraudSignalAsync(
            "buyer-1", Role, ReadRefusalSignal.UnreadableIdEntity, "user", Arg.Any<string?>());
    }

    [Theory]
    [InlineData("3f2b6c1e-8d4a-4f0e-9b7a-2c5d1e6f7a80", true)]
    [InlineData("order:order-1:buyer-1", true)]
    [InlineData("a.b_c", true)]
    [InlineData("has space", false)]
    [InlineData("<script>", false)]
    public void StoredEntityId_KeepsIdShapedValuesOnly(string id, bool kept)
    {
        Assert.Equal(kept ? id : ReadRefusalSignal.UnreadableIdEntity, ReadRefusalSignal.StoredEntityId(id));
        Assert.Equal(new string('a', 64), ReadRefusalSignal.StoredEntityId(new string('a', 64)));
        Assert.Equal(ReadRefusalSignal.UnreadableIdEntity, ReadRefusalSignal.StoredEntityId(new string('a', 65)));
        Assert.Null(ReadRefusalSignal.StoredEntityId(null));
    }

    // ── Not refused: allowed reads stay silent ───────────────────────────

    [Fact]
    public async Task Crops_BuyerNamingAFarmer_RecordsNothing()
    {
        var fn = new CropFunction(_crops, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/crops", "buyer-1", "buyer", new() { { "farmerId", "farmer-2" } }), _ctx);

        Assert.NotEqual(403, response.StatusCode);
        await AssertNoSignal();
    }

    [Fact]
    public async Task Trips_BuyerNamingATrucker_RecordsNothing()
    {
        var fn = new TripFunction(_trips, _fraud);

        var response = await fn.FunctionHandler(
            Get("/trips", "buyer-1", "buyer", new() { { "truckerId", "trucker-2" } }), _ctx);

        Assert.NotEqual(403, response.StatusCode);
        await AssertNoSignal();
    }

    [Theory]
    [InlineData("/crops", "farmerId", "farmer")]
    [InlineData("/trips", "truckerId", "trucker")]
    [InlineData("/orders", "buyerId", "buyer")]
    [InlineData("/orders", "farmerId", "farmer")]
    [InlineData("/orders", "truckerId", "trucker")]
    [InlineData("/deliveries", "farmerId", "farmer")]
    [InlineData("/deliveries", "truckerId", "trucker")]
    public async Task PartyFilterWithTheCallersOwnId_RecordsNothing(string path, string param, string role)
    {
        Func<APIGatewayProxyRequest, ILambdaContext, Task<APIGatewayProxyResponse>> handler = path switch
        {
            "/crops" => new CropFunction(_crops, fraudService: _fraud).FunctionHandler,
            "/trips" => new TripFunction(_trips, _fraud).FunctionHandler,
            "/orders" => new OrderFunction(_orders, fraudService: _fraud).FunctionHandler,
            _ => new DeliveryFunction(_deliveries, fraudService: _fraud).FunctionHandler,
        };

        var response = await handler(Get(path, "user-1", role, new() { { param, "user-1" } }), _ctx);

        Assert.NotEqual(403, response.StatusCode);
        await AssertNoSignal();
    }

    [Theory]
    [InlineData("buyer-2", "buyer")]
    [InlineData("farmer-2", "farmer")]
    [InlineData("trucker-2", "trucker")]
    public async Task DeliveryById_Party_RecordsNothing(string callerId, string role)
    {
        _deliveries.GetByIdAsync("delivery-1").Returns(new Dictionary<string, object>
        {
            ["deliveryId"] = "delivery-1",
            ["buyerId"] = "buyer-2",
            ["farmerId"] = "farmer-2",
            ["truckerId"] = "trucker-2",
            ["status"] = "in_transit",
        });
        var fn = new DeliveryFunction(_deliveries, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/deliveries/delivery-1", callerId, role, id: "delivery-1"), _ctx);

        Assert.NotEqual(403, response.StatusCode);
        await AssertNoSignal();
    }

    // ── Not sources: the apps send these for honest users ─────────────────

    [Fact]
    public async Task Crops_TruckerRoleGate_RecordsNothing()
    {
        // The app keeps its old role after an admin change_role (AuthBloc), so a former farmer's
        // phone asks for its own listings with a trucker token.
        _crops.GetByIdAsync("crop-1").Returns(new Dictionary<string, object>
        {
            ["cropId"] = "crop-1",
            ["farmerId"] = "trucker-1",
            ["status"] = "available",
        });
        var fn = new CropFunction(_crops, fraudService: _fraud);

        var list = await fn.FunctionHandler(
            Get("/crops", "trucker-1", "trucker", new() { { "farmerId", "trucker-1" } }), _ctx);
        var detail = await fn.FunctionHandler(Get("/crops/crop-1", "trucker-1", "trucker", id: "crop-1"), _ctx);

        Assert.Equal(403, list.StatusCode);
        Assert.Equal(403, detail.StatusCode);
        await AssertNoSignal();
    }

    [Fact]
    public async Task CropById_AnotherFarmersListing_RecordsNothing()
    {
        // A buyer turned farmer still has threads about other farmers' listings, which the apps read.
        _crops.GetByIdAsync("crop-1").Returns(new Dictionary<string, object>
        {
            ["cropId"] = "crop-1",
            ["farmerId"] = "farmer-2",
            ["status"] = "available",
        });
        var fn = new CropFunction(_crops, fraudService: _fraud);

        var response = await fn.FunctionHandler(Get("/crops/crop-1", "farmer-1", "farmer", id: "crop-1"), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("CROP_FORBIDDEN", response.Body);
        await AssertNoSignal();
    }

    [Fact]
    public async Task Trips_FarmerRoleGateAndAnotherTruckersTrip_RecordNothing()
    {
        _trips.GetByIdAsync("trip-1").Returns(new Dictionary<string, object>
        {
            ["tripId"] = "trip-1",
            ["truckerId"] = "trucker-2",
            ["status"] = "open",
        });
        var fn = new TripFunction(_trips, _fraud);

        var roleGate = await fn.FunctionHandler(
            Get("/trips", "farmer-1", "farmer", new() { { "truckerId", "farmer-1" } }), _ctx);
        var detail = await fn.FunctionHandler(Get("/trips/trip-1", "trucker-1", "trucker", id: "trip-1"), _ctx);

        Assert.Equal(403, roleGate.StatusCode);
        Assert.Equal(403, detail.StatusCode);
        Assert.Contains("TRIP_FORBIDDEN", detail.Body);
        await AssertNoSignal();
    }

    [Fact]
    public async Task OrderById_NonParty_RecordsNothing()
    {
        // A push for another account on a shared phone reads the order under the account signed in now.
        _orders.GetByIdAsync("order-1").Returns(new Dictionary<string, object>
        {
            ["orderId"] = "order-1",
            ["buyerId"] = "buyer-2",
            ["farmerId"] = "farmer-2",
            ["status"] = "funded",
        });
        var fn = new OrderFunction(_orders, fraudService: _fraud);

        var response = await fn.FunctionHandler(Get("/orders/order-1", "buyer-1", "buyer", id: "order-1"), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("ORDER_FORBIDDEN", response.Body);
        await AssertNoSignal();
    }

    [Fact]
    public async Task MessageById_TruckerNoLongerCommitted_RecordsNothing()
    {
        // FUP-124: the trucker was a party to the message; the refusal is the read rule, not a probe.
        _messages.GetByIdAsync("m1").Returns(new Dictionary<string, object>
        {
            ["messageId"] = "m1",
            ["conversationId"] = "order:order-1:buyer-1:trucker-1",
            ["contextType"] = "order",
            ["contextId"] = "order-1",
            ["senderId"] = "trucker-1",
            ["recipientId"] = "buyer-1",
            ["body"] = "hello",
            ["createdAt"] = "2026-11-01T10:00:00Z",
            ["version"] = "1",
        });
        _orders.GetByIdAsync("order-1").Returns(new Dictionary<string, object>
        {
            ["status"] = "awaiting_transport",
            ["buyerId"] = "buyer-1",
            ["farmerId"] = "farmer-1",
            ["truckerId"] = "trucker-1",
            ["tripId"] = "trip-1",
            [OrderCommitment.FarmerResponseField] = OrderCommitment.Response.Accepted,
            [OrderCommitment.TruckerResponseField] = OrderCommitment.Response.Declined,
        });
        var fn = new MessageFunction(_messages, _orders, _deliveries, _fraud);

        var response = await fn.FunctionHandler(Get("/messages/m1", "trucker-1", "trucker", id: "m1"), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("MESSAGE_FORBIDDEN", response.Body);
        await AssertNoSignal();
    }

    [Fact]
    public async Task Match_TokenWithoutRoleClaim_RecordsNothing()
    {
        var fn = new MatchFunction(_crops, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/match", "user-1", null, new() { { "cropType", "teff" } }), _ctx);

        Assert.Equal(403, response.StatusCode);
        await AssertNoSignal();
    }

    [Fact]
    public async Task Admin_NamingAnotherUser_RecordsNothing()
    {
        var fn = new OrderFunction(_orders, fraudService: _fraud);

        var response = await fn.FunctionHandler(
            Get("/orders", "admin-1", "admin", new() { { "buyerId", "buyer-2" } }), _ctx);

        Assert.Equal(403, response.StatusCode);
        await AssertNoSignal();
    }

    // ── FUP-610: the photo uploads and GET /intents ───────────────────────

    private const string CropId = "2d8b4e3a-1c5f-4a7b-8c9d-3e4f5a6b7c8d";

    private static APIGatewayProxyRequest Post(string path, string userId, string? role, string id, string body)
    {
        var request = Get(path, userId, role, id: id);
        request.HttpMethod = "POST";
        request.Body = body;
        return request;
    }

    private static APIGatewayProxyRequest CropPhotos(string userId, string? role)
        => Post($"/crops/{CropId}/photos", userId, role, CropId,
            """{"photos":[{"photoId":"7d1c0a52-3f0e-4c4b-9a8e-0f3b6c2d9e11","contentType":"image/jpeg","sizeBytes":1000}]}""");

    private static APIGatewayProxyRequest DeliveryPhoto(string userId, string role, string type)
        => Post("/deliveries/delivery-1/photos", userId, role, "delivery-1",
            $$"""{"type":"{{type}}","sizeBytes":1000,"contentType":"image/webp"}""");

    private CropFunction CropPhotoFunction(string? listingFarmerId)
    {
        _crops.GetByIdAsync(CropId).Returns(listingFarmerId == null
            ? null
            : new Dictionary<string, object> { ["cropId"] = CropId, ["farmerId"] = listingFarmerId, ["status"] = "available" });
        return new CropFunction(_crops, Substitute.For<IAmazonS3>(), "incoming-bucket", "photos-bucket", _fraud);
    }

    private DeliveryFunction DeliveryPhotoFunction()
    {
        _deliveries.GetByIdAsync("delivery-1").Returns(new Dictionary<string, object>
        {
            ["deliveryId"] = "delivery-1",
            ["buyerId"] = "buyer-2",
            ["farmerId"] = "farmer-2",
            ["truckerId"] = "trucker-2",
            ["status"] = "pending",
        });
        return new DeliveryFunction(_deliveries, Substitute.For<IAmazonS3>(), "uploads-bucket", fraudService: _fraud);
    }

    [Fact]
    public async Task CropPhotos_FarmerForAnotherFarmersListing_RecordsTheListing()
    {
        var response = await CropPhotoFunction("farmer-2").FunctionHandler(CropPhotos("farmer-1", "farmer"), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("CROP_FORBIDDEN", response.Body);
        await AssertSignal("farmer-1", CropId, "crop", "POST /crops/{id}/photos");
    }

    [Theory]
    [InlineData("farmer-1")]
    [InlineData(null)]
    public async Task CropPhotos_OwnOrNewListing_RecordsNothing(string? listingFarmerId)
    {
        var response = await CropPhotoFunction(listingFarmerId).FunctionHandler(CropPhotos("farmer-1", "farmer"), _ctx);

        Assert.Equal(200, response.StatusCode);
        await AssertNoSignal();
    }

    [Theory]
    [InlineData("trucker")]
    [InlineData("buyer")]
    [InlineData(null)]
    public async Task CropPhotos_NotAFarmer_RecordsNothing(string? role)
    {
        // A create queued before an admin change_role still sends its photos with the new role's token.
        var response = await CropPhotoFunction("user-1").FunctionHandler(CropPhotos("user-1", role), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("CROP_FORBIDDEN", response.Body);
        await AssertNoSignal();
    }

    [Theory]
    [InlineData("pickup")]
    [InlineData("dropoff")]
    public async Task DeliveryPhotos_NonParticipant_RecordsTheDelivery(string type)
    {
        var response = await DeliveryPhotoFunction().FunctionHandler(DeliveryPhoto("trucker-1", "trucker", type), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("DELIVERY_UNAUTHORIZED", response.Body);
        await AssertSignal("trucker-1", "delivery-1", "delivery", "POST /deliveries/{id}/photos");
    }

    [Theory]
    [InlineData("farmer-2", "farmer", "pickup")]
    [InlineData("buyer-2", "buyer", "pickup")]
    [InlineData("trucker-2", "trucker", "dropoff")]
    public async Task DeliveryPhotos_PartyAskingForAnotherPartysPhoto_RecordsNothing(string userId, string role, string type)
    {
        // As at the delivery_photo attach (FRD-12): only an outsider writes the signal.
        var response = await DeliveryPhotoFunction().FunctionHandler(DeliveryPhoto(userId, role, type), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("DELIVERY_UNAUTHORIZED", response.Body);
        await AssertNoSignal();
    }

    [Theory]
    [InlineData("farmer")]
    [InlineData("trucker")]
    public async Task Intents_NonBuyerRole_RecordsNothing(string role)
    {
        // The buyer screens read GET /intents on every load, also right after an admin change_role.
        var fn = new MatchFunction(_crops, Substitute.For<IIntentRepository>(), _fraud);

        var response = await fn.FunctionHandler(Get("/intents", "user-1", role), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("INTENT_FORBIDDEN", response.Body);
        await AssertNoSignal();
    }

    // ── Best effort ──────────────────────────────────────────────────────

    [Fact]
    public async Task FailedWrite_LeavesThe403Unchanged()
    {
        var request = Get("/orders", "buyer-1", "buyer", new() { { "farmerId", "farmer-2" } });
        var quiet = await new OrderFunction(_orders).FunctionHandler(request, _ctx);

        var failing = Substitute.For<IFraudDetectionService>();
        failing.RecordFraudSignalAsync(default!, default!, default, default!, default)
            .ReturnsForAnyArgs(Task.FromException(new AmazonDynamoDBException("throttled")));
        var response = await new OrderFunction(_orders, fraudService: failing).FunctionHandler(request, _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Equal(quiet.Body, response.Body);
        await failing.ReceivedWithAnyArgs(1).RecordFraudSignalAsync(default!, default!, default, default!, default);
    }

    [Fact]
    public async Task NoFraudService_Answers403AsBefore()
    {
        var response = await new DeliveryFunction(_deliveries).FunctionHandler(
            Get("/deliveries", "user-1", "farmer", new() { { "farmerId", "user-2" } }), _ctx);

        Assert.Equal(403, response.StatusCode);
        Assert.Contains("DELIVERY_UNAUTHORIZED", response.Body);
    }

    private static Dictionary<string, object> Message(string messageId, string senderId, string recipientId) => new()
    {
        ["messageId"] = messageId,
        ["conversationId"] = $"crop:crop-1:{senderId}:{recipientId}",
        ["contextType"] = "crop",
        ["contextId"] = "crop-1",
        ["senderId"] = senderId,
        ["recipientId"] = recipientId,
        ["body"] = "hi",
        ["createdAt"] = "2026-11-01T10:00:00Z",
        ["version"] = "1",
    };
}
