using System.Globalization;
using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using Amazon.SimpleNotificationService;
using Amazon.SimpleNotificationService.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;
using WeredaConnect.Server.Tests.Functions;
using Xunit;

namespace WeredaConnect.Server.Tests.Integration;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md 1.1.0): the Lite release walked end to end by a farmer, a
/// trucker and a buyer (the dev test users) against real DynamoDB, through the real Lambda handler
/// classes on real repositories, with <c>PAYMENTS_ENABLED=false</c>, <c>FAYDA_REQUIRED=false</c> and
/// commitments off. Substituted: Cognito, SNS (push and SMS), the Fayda service, and the JWT
/// authorizer (each request carries the claims the handlers read). Stream Lambdas have no stream
/// locally, so they are handed the record built from the rows the table holds.
/// Every fact has its own users, so the day counters and the risk scores of one never reach another.
/// </summary>
[Trait("Category", "Integration")]
public sealed class LiteJourneyDynamoDbTests : IClassFixture<LiteJourneyTables>, IAsyncLifetime
{
    private const string PhonePrefix = "+2519001000";

    private static readonly JsonSerializerOptions CamelCase = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

    private sealed record Party(string Id, string Role, string Phone, string Name);

    private readonly LiteJourneyTables _t;
    private readonly TestLambdaContext _context = new();
    private readonly string _run = Guid.NewGuid().ToString("N")[..8];
    private readonly ICognitoAuthService _cognito = Substitute.For<ICognitoAuthService>();
    private readonly IAmazonSimpleNotificationService _sns = Substitute.For<IAmazonSimpleNotificationService>();
    private int _sequence;

    private readonly Party _farmer;
    private readonly Party _trucker;
    private readonly Party _buyer;
    private readonly Party _farmer2;
    private readonly Party _trucker2;
    private readonly Party _buyer2;

    public LiteJourneyDynamoDbTests(LiteJourneyTables tables)
    {
        _t = tables;
        _farmer = new Party($"farmer-{_run}", "farmer", PhonePrefix + "01", "Abebe Kebede");
        _trucker = new Party($"trucker-{_run}", "trucker", PhonePrefix + "02", "Tadesse Worku");
        _buyer = new Party($"buyer-{_run}", "buyer", PhonePrefix + "03", "Selam Traders");
        _farmer2 = new Party($"farmer2-{_run}", "farmer", PhonePrefix + "04", "Mulu Tadesse");
        _trucker2 = new Party($"trucker2-{_run}", "trucker", PhonePrefix + "05", "Girma Bekele");
        _buyer2 = new Party($"buyer2-{_run}", "buyer", PhonePrefix + "06", "Meron Alemu");

        _cognito.AdminGlobalSignOutAsync(Arg.Any<string>()).Returns(AuthResult<bool>.Success(true));
        _cognito.AdminDeleteUserAsync(Arg.Any<string>()).Returns(AuthResult<bool>.Success(true));
        _sns.DeleteEndpointAsync(Arg.Any<DeleteEndpointRequest>(), Arg.Any<CancellationToken>())
            .Returns(new DeleteEndpointResponse());
    }

    public async Task InitializeAsync()
    {
        if (LocalDynamoDbEnvironment.Skip != null)
        {
            return;
        }

        foreach (var party in new[] { _farmer, _trucker, _buyer, _farmer2, _trucker2, _buyer2 })
        {
            (await Users.CreateUserAsync(new UserDto
            {
                UserId = party.Id,
                PhoneNumber = party.Phone,
                DisplayName = party.Name,
                Role = party.Role,
                Woreda = "Adama",
                IsPhoneVerified = true,
                CreatedAt = "2026-12-01T00:00:00Z",
                UpdatedAt = "2026-12-01T00:00:00Z",
                Version = 1
            })).IsSuccess.Should().BeTrue();
        }
    }

    public Task DisposeAsync() => Task.CompletedTask;

    // ──────────────────────────────────────────────
    // The real repositories and handlers
    // ──────────────────────────────────────────────

    private IAmazonDynamoDB Ddb => _t.Client;
    private UserRepository Users => new(Ddb, _t.Users, _t.TransactionAudit);
    private CropRepository Crops => new(Ddb, _t.Crops);
    private TripRepository Trips => new(Ddb, _t.Trips);
    private OrderRepository Orders => new(Ddb, _t.Orders);
    private MessageRepository Messages => new(Ddb, _t.Messages);
    private RateLimitRepository Limits => new(Ddb, _t.RateLimits);
    private TransactionAuditRepository Audit => new(Ddb, _t.TransactionAudit);
    private ListingReportRepository Reports => new(Ddb, _t.ListingReports);
    private NotificationRepository Inbox => new(Ddb, _t.Notifications);
    private DeliveryRepository Deliveries => new(Ddb, _t.Deliveries);
    private EscrowRepository Escrows => new(Ddb, _t.Escrows);

    private FraudDetectionService Fraud => new(Ddb, _t.Crops, _t.FraudSignals, Limits) { TripsTable = _t.Trips };

    /// <summary>The sync Lambda wired as its environment constructor wires it, on the journey's tables.</summary>
    private SyncFunction Sync(bool lite = true)
    {
        var users = Users;
        var orders = Orders;
        var escrows = Escrows;
        var deliveries = Deliveries;
        var audit = Audit;
        return new SyncFunction(
            new SyncMetadataRepository(Ddb, _t.SyncMetadata), Crops, Ddb, _t.Trips, _t.Deliveries,
            rateLimitService: new RateLimitService(Limits),
            fraudService: Fraud,
            userRepo: users,
            orderRepo: orders,
            intentRepo: new IntentRepository(Ddb, _t.Intents),
            matchEventRepo: new MatchEventRepository(Ddb, _t.MatchEvents),
            escrowRepo: escrows,
            ratingRepo: new RatingRepository(Ddb, _t.Ratings, _t.Users, _t.ReputationEvents),
            transactionAuditRepo: audit,
            qrSecretRepo: new DeliveryQrSecretRepository(Ddb, _t.QrSecrets),
            messageRepo: Messages,
            orderEscrowService: new EscrowService(
                escrows, new EscrowAuditRepository(Ddb, _t.EscrowAudit), idempotencyRepo: null, telebirrGateway: null,
                userRepo: users, orderRepo: orders, deliveryRepo: deliveries, transactionAuditRepo: audit),
            deliveryRepo: deliveries,
            tripRepo: Trips,
            tripLocationRepo: new TripLocationRepository(Ddb, _t.TripLocations))
        {
            PaymentsEnabled = !lite,
            CommitmentsEnabled = false,
            EscrowsTableName = _t.Escrows,
            ListingReportRepo = Reports,
            ReportRateLimits = Limits,
            RatingHeal = new RatingAggregateHeal(Ddb, _t.Users, _t.Ratings)
        };
    }

    private CropFunction CropApi => new(Crops, fraudService: Fraud);
    private TripFunction TripApi => new(Trips, Fraud) { CommitmentsEnabled = false };
    private OrderFunction OrderApi => new(Orders, Users, Fraud) { PaymentsEnabled = false };
    private MessageFunction MessageApi => new(Messages, Orders, Deliveries, Fraud);
    private MatchFunction MatchApi => new(Crops, new IntentRepository(Ddb, _t.Intents), Fraud);

    private OrderCronFunction Cron(DateTime at) =>
        new(Orders, Audit, cropRepo: Crops, tripRepo: Trips, deliveryRepo: Deliveries)
        {
            PaymentsEnabled = false,
            CommitmentsEnabled = false,
            LiteClock = () => at
        };

    private AccountDeletionService Deletion =>
        new(new AccountDeletionRepository(Ddb, _t.DeletionTables), _cognito, _sns, Audit) { PaymentsEnabled = false };

    private OrderNotifyStreamFunction NotifyStream =>
        new(new DeviceTokenRepository(Ddb, _t.DeviceTokens), Users, Inbox, _sns) { PaymentsEnabled = false };

    // ──────────────────────────────────────────────
    // What a client sends
    // ──────────────────────────────────────────────

    /// <summary>An API Gateway request with the claims the JWT authorizer hands the handlers.</summary>
    private static APIGatewayProxyRequest Call(
        Party who, string method, string path, string? body = null,
        Dictionary<string, string>? query = null, string? id = null) => new()
        {
            HttpMethod = method,
            Path = path,
            Resource = path,
            Body = body,
            QueryStringParameters = query,
            PathParameters = id == null ? null : new Dictionary<string, string> { { "id", id } },
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
            {
                Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", who.Id }, { "custom:role", who.Role } }
            }
        };

    private static SyncOperationRequest Op(
        Party who, string entityType, string entityId, string action, Dictionary<string, object>? data) => new()
        {
            OperationId = $"op-{Guid.NewGuid():N}",
            IdempotencyKey = $"{who.Id}:{entityType}:{entityId}:{action}:{Guid.NewGuid():N}",
            EntityType = entityType,
            EntityId = entityId,
            Action = action,
            Data = data,
            Timestamp = DateTime.UtcNow.ToString("o")
        };

    private async Task<List<JsonElement>> SyncBatchAsync(Party who, SyncFunction function, params SyncOperationRequest[] operations)
    {
        var body = JsonSerializer.Serialize(new SyncRequest
        {
            SyncBatchId = $"batch-{Guid.NewGuid():N}",
            ClientId = $"device-{who.Id}",
            Operations = operations.ToList()
        }, CamelCase);
        var response = await function.FunctionHandler(Call(who, "POST", "/sync", body), _context);
        response.StatusCode.Should().Be(200, response.Body);
        using var doc = JsonDocument.Parse(response.Body);
        return doc.RootElement.GetProperty("results").EnumerateArray().Select(r => r.Clone()).ToList();
    }

    private async Task<JsonElement> SyncAsync(Party who, SyncOperationRequest operation, bool lite = true)
        => (await SyncBatchAsync(who, Sync(lite), operation))[0];

    private static string StatusOf(JsonElement result) => result.GetProperty("status").GetString()!;

    private static string MessageOf(JsonElement result)
        => result.TryGetProperty("message", out var message) ? message.GetString() ?? "" : "";

    private static void Succeeded(JsonElement result) => StatusOf(result).Should().Be("success", result.ToString());

    private static void Refused(JsonElement result, string code)
    {
        StatusOf(result).Should().Be("error", result.ToString());
        MessageOf(result).Should().StartWith(code);
    }

    private static string CodeOf(APIGatewayProxyResponse response)
    {
        using var doc = JsonDocument.Parse(response.Body);
        return doc.RootElement.GetProperty("error").GetProperty("code").GetString()!;
    }

    private static JsonElement Json(APIGatewayProxyResponse response)
    {
        using var doc = JsonDocument.Parse(response.Body);
        return doc.RootElement.Clone();
    }

    /// <summary>No test user's phone in a body. Raw JSON escapes the plus sign, so the digits are what is looked for.</summary>
    private static void NoPhone(string text) => text.Should().NotContain(PhonePrefix.TrimStart('+'));

    private string NewId(string kind) => $"{kind}-{_run}-{Guid.NewGuid().ToString("N")[..8]}";

    // ──────────────────────────────────────────────
    // What the users do
    // ──────────────────────────────────────────────

    private async Task<string> ListCropAsync(Party farmer, string cropType, double quantityKg, double pricePerKg)
    {
        var cropId = NewId("crop");
        Succeeded(await SyncAsync(farmer, Op(farmer, "crop_listing", cropId, "create", new Dictionary<string, object>
        {
            { "farmerId", farmer.Id }, { "cropType", cropType }, { "quantity", quantityKg }, { "pricePerKg", pricePerKg },
            { "woreda", "Adama" }, { "locationName", "Adama market" }, { "description", "Fresh from this season" },
            { "photoIds", new[] { $"{Guid.NewGuid()}", $"{Guid.NewGuid()}" } }
        })));
        return cropId;
    }

    private async Task<string> ListTripAsync(Party trucker, string fromWoreda, string toWoreda)
    {
        var tripId = NewId("trip");
        Succeeded(await SyncAsync(trucker, Op(trucker, "trip", tripId, "create", new Dictionary<string, object>
        {
            { "truckerId", trucker.Id }, { "fromWoreda", fromWoreda }, { "toWoreda", toWoreda },
            { "departureDate", DateTime.UtcNow.AddDays(3).ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture) },
            { "capacity", 40 }, { "pricePerQuintal", 120 }, { "vehiclePlate", "AA-3-12345" }, { "status", "open" }
        })));
        return tripId;
    }

    /// <summary>Listings that were on the market before the journey starts, written by the repository.</summary>
    private async Task<List<string>> SeedMarketCropsAsync(Party farmer, int count)
    {
        var crops = Crops;
        var ids = new List<string>();
        for (var i = 0; i < count; i++)
        {
            var cropId = NewId("market");
            (await crops.CreateAsync(cropId, new Dictionary<string, object>
            {
                { "farmerId", farmer.Id }, { "farmerName", farmer.Name }, { "cropType", "maize" },
                { "quantity", 100.0 + i }, { "pricePerKg", 20.0 }, { "woreda", "Adama" }, { "status", "available" }
            })).IsSuccess.Should().BeTrue();
            ids.Add(cropId);
        }

        return ids;
    }

    private static Dictionary<string, object> RequestData(
        Party buyer, Party farmer, string cropId, double quantityKg, double pricePerKg, string cropType = "teff") => new()
        {
            { "buyerId", buyer.Id }, { "farmerId", farmer.Id }, { "listingId", cropId },
            { "buyerName", buyer.Name }, { "farmerName", farmer.Name },
            { "cropType", cropType }, { "quantity", quantityKg }, { "pricePerUnit", pricePerKg }
        };

    private async Task<string> SendRequestAsync(
        Party buyer, Party farmer, string cropId, double quantityKg = 50, double pricePerKg = 45.5, string cropType = "teff")
    {
        var orderId = NewId("order");
        Succeeded(await SyncAsync(buyer, Op(buyer, "order", orderId, "create", RequestData(buyer, farmer, cropId, quantityKg, pricePerKg, cropType))));
        return orderId;
    }

    /// <summary>The order row as the table holds it (strongly consistent).</summary>
    private async Task<Dictionary<string, object>> OrderRowAsync(string orderId)
        => (await Orders.GetByIdAsync(orderId, consistentRead: true))!;

    private async Task<Dictionary<string, AttributeValue>> OrderItemAsync(string orderId)
        => (await Ddb.QueryAsync(new QueryRequest
        {
            TableName = _t.Orders,
            KeyConditionExpression = "orderId = :id",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":id"] = new() { S = orderId } },
            ConsistentRead = true
        })).Items.Single();

    /// <summary>An order update with the version the client last saw.</summary>
    private async Task<JsonElement> UpdateRequestAsync(Party who, string orderId, Dictionary<string, object> data, bool lite = true)
    {
        data["version"] = int.Parse((await OrderRowAsync(orderId))["version"].ToString()!, CultureInfo.InvariantCulture);
        return await SyncAsync(who, Op(who, "order", orderId, "update", data), lite);
    }

    private Task<JsonElement> MoveRequestAsync(Party who, string orderId, string status)
        => UpdateRequestAsync(who, orderId, new Dictionary<string, object> { { "status", status } });

    private static string ConversationId(string contextType, string contextId, Party a, Party b)
    {
        var ids = new[] { a.Id, b.Id };
        Array.Sort(ids, StringComparer.Ordinal);
        return $"{contextType}:{contextId}:{ids[0]}:{ids[1]}";
    }

    private SyncOperationRequest MessageOp(Party from, Party to, string contextType, string contextId, string body, string? messageId = null)
    {
        messageId ??= NewId("msg");
        return Op(from, "message", messageId, "create", new Dictionary<string, object>
        {
            { "messageId", messageId }, { "conversationId", ConversationId(contextType, contextId, from, to) },
            { "contextType", contextType }, { "contextId", contextId },
            { "senderId", from.Id }, { "recipientId", to.Id }, { "body", body },
            { "createdAt", DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture) }
        });
    }

    private Task<JsonElement> SayAsync(
        Party from, Party to, string contextType, string contextId, string body = "Selam, is this still available?", bool lite = true)
        => SyncAsync(from, MessageOp(from, to, contextType, contextId, body), lite);

    private async Task<List<JsonElement>> ThreadAsync(Party reader, string conversationId)
    {
        var response = await MessageApi.FunctionHandler(
            Call(reader, "GET", "/messages", query: new Dictionary<string, string> { { "conversationId", conversationId } }), _context);
        response.StatusCode.Should().Be(200, response.Body);
        return Json(response).GetProperty("messages").EnumerateArray().ToList();
    }

    private Task<APIGatewayProxyResponse> RevealAsync(Party who, string listingType, string listingId, bool lite = true)
        => Sync(lite).FunctionHandler(
            Call(who, "POST", "/contact/reveal", JsonSerializer.Serialize(new Dictionary<string, string>
            {
                { "listingType", listingType }, { "listingId", listingId }
            })), _context);

    /// <summary>GET /orders/{id} as a party sees it.</summary>
    private async Task<JsonElement> ReadRequestAsync(Party reader, string orderId)
    {
        var response = await OrderApi.FunctionHandler(Call(reader, "GET", $"/orders/{orderId}", id: orderId), _context);
        response.StatusCode.Should().Be(200, response.Body);
        return Json(response).GetProperty("order");
    }

    private static string? Text(JsonElement element, string field)
        => element.TryGetProperty(field, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;

    /// <summary>Every page of a list route, as a client that follows <c>nextToken</c> reads it.</summary>
    private async Task<(List<JsonElement> Items, string Raw)> ListAllAsync(
        Func<APIGatewayProxyRequest, Task<APIGatewayProxyResponse>> handler, Party reader, string path, string array)
    {
        var items = new List<JsonElement>();
        var raw = new System.Text.StringBuilder();
        string? nextToken = null;
        do
        {
            var query = new Dictionary<string, string> { { "limit", "50" } };
            if (nextToken != null)
            {
                query["nextToken"] = nextToken;
            }

            var response = await handler(Call(reader, "GET", path, query: query));
            response.StatusCode.Should().Be(200, response.Body);
            raw.Append(response.Body);
            var page = Json(response);
            items.AddRange(page.GetProperty(array).EnumerateArray());
            nextToken = Text(page, "nextToken");
        }
        while (nextToken != null);

        return (items, raw.ToString());
    }

    private async Task<List<Dictionary<string, AttributeValue>>> AuditRowsOfAsync(string entityId)
        => (await Ddb.QueryAsync(new QueryRequest
        {
            TableName = _t.TransactionAudit,
            IndexName = "EntityIndex",
            KeyConditionExpression = "entityId = :id",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":id"] = new() { S = entityId } }
        })).Items;

    private async Task<List<Dictionary<string, AttributeValue>>> FraudSignalsOfAsync(Party who)
        => (await Ddb.QueryAsync(new QueryRequest
        {
            TableName = _t.FraudSignals,
            KeyConditionExpression = "userId = :id",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":id"] = new() { S = who.Id } },
            ConsistentRead = true
        })).Items;

    /// <summary>
    /// The reputation events in the table. The rating write keeps a <c>HEAL#</c> marker per ratee and day
    /// there (the rating aggregate's repair marker, rating-api.md 1.2.0); it is no reputation event.
    /// </summary>
    private async Task<List<string>> ReputationEventsAsync()
        => (await _t.ScanAsync(_t.ReputationEvents))
            .Where(r => !r["eventId"].S.StartsWith("HEAL#", StringComparison.Ordinal)).Select(Flat).ToList();

    private static string Flat(Dictionary<string, AttributeValue> row)
        => string.Join(" ", row.Select(kv => $"{kv.Key}={kv.Value.S ?? kv.Value.N}"));

    /// <summary>Hands the order stream Lambda the record the orders stream would carry for this write.</summary>
    private async Task NotifyAsync(Dictionary<string, AttributeValue>? before, Dictionary<string, AttributeValue> after)
    {
        var response = await NotifyStream.ProcessBatchAsync(
            LiteStreamRecords.Batch(LiteStreamRecords.Record(_t.Orders, "orderId", before, after, ++_sequence)), _context);
        response.BatchItemFailures.Should().BeEmpty();
    }

    private async Task<List<NotificationRow>> InboxOfAsync(Party who) => (await Inbox.QueryByUserAsync(who.Id, 50)).Items;

    // ══════════════════════════════════════════════
    // 1. Listing and browsing
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S01_ListingAndBrowsing_FarmersAndTruckersSeeOnlyTheirOwn_TheBuyerSeesAll_NoPhoneAnywhere()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var maize = await ListCropAsync(_farmer, "maize", 300, 21);
        var wheat = await ListCropAsync(_farmer2, "wheat", 200, 38);
        var trip = await ListTripAsync(_trucker, "Adama", "Addis Ababa");
        var trip2 = await ListTripAsync(_trucker2, "Bishoftu", "Hawassa");

        // The rows are in the tables, owned by who created them, with the status the server forces.
        var cropRow = (await Crops.GetByIdAsync(teff))!;
        cropRow["farmerId"].ToString().Should().Be(_farmer.Id);
        cropRow["farmerName"].ToString().Should().Be(_farmer.Name);
        cropRow["status"].ToString().Should().Be("available");
        var tripRow = (await Trips.GetByIdAsync(trip))!;
        tripRow["truckerId"].ToString().Should().Be(_trucker.Id);
        tripRow["status"].ToString().Should().Be("open");

        // The farmer: own crops only, and no trips at all.
        var (farmerCrops, farmerRaw) = await ListAllAsync(r => CropApi.FunctionHandler(r, _context), _farmer, "/crops", "crops");
        farmerCrops.Select(c => Text(c, "cropId")).Should().BeEquivalentTo(teff, maize);
        // The owner's own rows may carry the owner's own number, never anybody else's.
        NoPhone(farmerRaw.Replace(_farmer.Phone.TrimStart('+'), ""));
        var probe = await CropApi.FunctionHandler(
            Call(_farmer, "GET", "/crops", query: new Dictionary<string, string> { { "farmerId", _farmer2.Id } }), _context);
        probe.StatusCode.Should().Be(403);
        CodeOf(probe).Should().Be("CROP_FORBIDDEN");
        var otherCrop = await CropApi.FunctionHandler(Call(_farmer, "GET", $"/crops/{wheat}", id: wheat), _context);
        otherCrop.StatusCode.Should().BeOneOf(403, 404);
        otherCrop.Body.Should().NotContain(_farmer2.Name);
        NoPhone(otherCrop.Body);
        var farmerTrips = await TripApi.FunctionHandler(Call(_farmer, "GET", "/trips"), _context);
        farmerTrips.StatusCode.Should().Be(403);
        CodeOf(farmerTrips).Should().Be("TRIP_FORBIDDEN");
        (await TripApi.FunctionHandler(Call(_farmer, "GET", $"/trips/{trip}", id: trip), _context)).StatusCode.Should().Be(403);

        // The trucker: own trips only, and no crops at all.
        var (truckerTrips, truckerRaw) = await ListAllAsync(r => TripApi.FunctionHandler(r, _context), _trucker, "/trips", "trips");
        truckerTrips.Select(t => Text(t, "tripId")).Should().BeEquivalentTo(trip);
        NoPhone(truckerRaw.Replace(_trucker.Phone.TrimStart('+'), ""));
        var otherTrip = await TripApi.FunctionHandler(Call(_trucker, "GET", $"/trips/{trip2}", id: trip2), _context);
        otherTrip.StatusCode.Should().Be(403);
        NoPhone(otherTrip.Body);
        var truckerCrops = await CropApi.FunctionHandler(Call(_trucker, "GET", "/crops"), _context);
        truckerCrops.StatusCode.Should().Be(403);
        CodeOf(truckerCrops).Should().Be("CROP_FORBIDDEN");
        (await CropApi.FunctionHandler(Call(_trucker, "GET", $"/crops/{teff}", id: teff), _context)).StatusCode.Should().Be(403);

        // The buyer: all crops and all trips from everyone, never with a phone.
        var (buyerCrops, buyerCropsRaw) = await ListAllAsync(r => CropApi.FunctionHandler(r, _context), _buyer, "/crops", "crops");
        buyerCrops.Select(c => Text(c, "cropId")).Should().Contain(new[] { teff, maize, wheat });
        NoPhone(buyerCropsRaw);
        var (buyerTrips, buyerTripsRaw) = await ListAllAsync(r => TripApi.FunctionHandler(r, _context), _buyer, "/trips", "trips");
        buyerTrips.Select(t => Text(t, "tripId")).Should().Contain(new[] { trip, trip2 });
        NoPhone(buyerTripsRaw);

        var cropDetail = await CropApi.FunctionHandler(Call(_buyer, "GET", $"/crops/{teff}", id: teff), _context);
        cropDetail.StatusCode.Should().Be(200, cropDetail.Body);
        cropDetail.Body.Should().Contain(_farmer.Name);
        NoPhone(cropDetail.Body);
        var tripDetail = await TripApi.FunctionHandler(Call(_buyer, "GET", $"/trips/{trip2}", id: trip2), _context);
        tripDetail.StatusCode.Should().Be(200, tripDetail.Body);
        NoPhone(tripDetail.Body);

        // A buyer creates neither a crop nor a trip.
        Refused(await SyncAsync(_buyer, Op(_buyer, "crop_listing", NewId("crop"), "create", new Dictionary<string, object>
        {
            { "farmerId", _buyer.Id }, { "cropType", "teff" }, { "quantity", 10 }, { "pricePerKg", 40 }, { "woreda", "Adama" }
        })), "CROP_UNAUTHORIZED");
    }

    // ══════════════════════════════════════════════
    // 2. Intent matching
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S02_BuyerIntent_IsStored_AndMatchesTheCrop_WithoutCommissionOrPhone()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var intentId = NewId("intent");

        Succeeded(await SyncAsync(_buyer, Op(_buyer, "buyer_intent", intentId, "create", new Dictionary<string, object>
        {
            { "intentId", intentId }, { "buyerId", _buyer.Id }, { "cropType", "teff" },
            { "quantityNeeded", 100 }, { "maxPricePerKg", 50 }, { "deliveryWoreda", "Adama" }
        })));

        var stored = await Ddb.GetItemAsync(new GetItemRequest
        {
            TableName = _t.Intents,
            Key = new Dictionary<string, AttributeValue> { ["buyerId"] = new() { S = _buyer.Id }, ["intentId"] = new() { S = intentId } },
            ConsistentRead = true
        });
        stored.Item["cropType"].S.Should().Be("teff");
        stored.Item["status"].S.Should().Be("active");

        var intents = await MatchApi.FunctionHandler(Call(_buyer, "GET", "/intents"), _context);
        intents.StatusCode.Should().Be(200, intents.Body);
        intents.Body.Should().Contain(intentId);

        var match = await MatchApi.FunctionHandler(Call(_buyer, "GET", "/match", query: new Dictionary<string, string>
        {
            { "cropType", "teff" }, { "maxPricePerKg", "50" }, { "quantityNeeded", "100" }, { "deliveryWoreda", "Adama" }, { "limit", "50" }
        }), _context);
        match.StatusCode.Should().Be(200, match.Body);
        Json(match).GetProperty("matches").EnumerateArray().Select(m => Text(m, "cropId")).Should().Contain(teff);
        match.Body.ToLowerInvariant().Should().NotContain("commission");
        NoPhone(match.Body);

        // Matching reads every farmer's crops, so only a buyer may ask.
        (await MatchApi.FunctionHandler(Call(_farmer, "GET", "/match", query: new Dictionary<string, string> { { "cropType", "teff" } }), _context))
            .StatusCode.Should().Be(403);
        (await MatchApi.FunctionHandler(Call(_trucker, "GET", "/intents"), _context)).StatusCode.Should().Be(403);
    }

    // ══════════════════════════════════════════════
    // 3. Contact reveal
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S03_ContactReveal_GivesTheBuyerOneNumberAtATime_Audited_Limited_AndRefusedToEveryoneElse()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var maize = await ListCropAsync(_farmer, "maize", 300, 21);
        var wheat = await ListCropAsync(_farmer2, "wheat", 200, 38);
        var trip = await ListTripAsync(_trucker, "Adama", "Addis Ababa");

        // The buyer gets the farmer's number of the crop and the trucker's of the trip.
        var crop = await RevealAsync(_buyer, "crop", teff);
        crop.StatusCode.Should().Be(200, crop.Body);
        var cropBody = Json(crop);
        Text(cropBody, "phone").Should().Be(_farmer.Phone);
        Text(cropBody, "ownerId").Should().Be(_farmer.Id);
        Text(cropBody, "displayName").Should().Be(_farmer.Name);

        // One audit row, with who asked for whose listing and no number.
        var audit = (await AuditRowsOfAsync(teff)).Where(r => r["action"].S == "contact_revealed").ToList();
        var row = audit.Should().ContainSingle().Subject;
        Flat(row).Should().Contain(_buyer.Id).And.Contain(_farmer.Id).And.Contain(teff);
        NoPhone(Flat(row));

        var tripReveal = await RevealAsync(_buyer, "trip", trip);
        tripReveal.StatusCode.Should().Be(200, tripReveal.Body);
        Text(Json(tripReveal), "phone").Should().Be(_trucker.Phone);

        // Asking again for the same listing costs no quota.
        (await RevealAsync(_buyer, "crop", teff)).StatusCode.Should().Be(200);
        (await Limits.GetAsync(SyncFunction.LiteRevealDayKey(_buyer.Id, DateTime.UtcNow)))!.Count.Should().Be(2);

        // Nobody but a buyer asks: not the owner, not another farmer, not a trucker.
        foreach (var (caller, type, id) in new[]
                 {
                     (_farmer, "crop", teff), (_farmer2, "crop", teff), (_trucker, "trip", trip),
                     (_trucker, "crop", teff), (_farmer, "trip", trip)
                 })
        {
            var refused = await RevealAsync(caller, type, id);
            refused.StatusCode.Should().Be(403, refused.Body);
            CodeOf(refused).Should().Be("CONTACT_FORBIDDEN");
            NoPhone(refused.Body);
        }

        // A listing that is deleted, sold or unknown has no number to give.
        Succeeded(await SyncAsync(_farmer, Op(_farmer, "crop_listing", maize, "delete", new Dictionary<string, object> { { "version", 1 } })));
        Succeeded(await SyncAsync(_farmer2, Op(_farmer2, "crop_listing", wheat, "update",
            new Dictionary<string, object> { { "status", "sold" }, { "version", 1 } })));
        foreach (var gone in new[] { maize, wheat, NewId("crop") })
        {
            var notFound = await RevealAsync(_buyer, "crop", gone);
            notFound.StatusCode.Should().Be(404, notFound.Body);
            CodeOf(notFound).Should().Be("CONTACT_NOT_FOUND");
            NoPhone(notFound.Body);
        }

        // 30 different listings a day: 2 are used, 28 more pass, the next one is refused.
        var market = await SeedMarketCropsAsync(_farmer2, 29);
        foreach (var listing in market.Take(28))
        {
            (await RevealAsync(_buyer, "crop", listing)).StatusCode.Should().Be(200);
        }

        var over = await RevealAsync(_buyer, "crop", market[28]);
        over.StatusCode.Should().Be(429, over.Body);
        CodeOf(over).Should().Be("CONTACT_RATE_LIMITED");
        NoPhone(over.Body);
        (await AuditRowsOfAsync(market[28])).Should().BeEmpty();

        // A listing already revealed today still answers past the limit.
        (await RevealAsync(_buyer, "crop", teff)).StatusCode.Should().Be(200);
    }

    // ══════════════════════════════════════════════
    // 4. Listing chat
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S04_ListingChat_OnlyABuyerStarts_TheOwnerReplies_AndNobodyElseGetsIn()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var trip = await ListTripAsync(_trucker, "Adama", "Addis Ababa");
        var cropThread = ConversationId("crop", teff, _buyer, _farmer);

        // The owner cannot start, with anyone.
        Refused(await SayAsync(_farmer, _buyer, "crop", teff), "MESSAGE_FORBIDDEN");
        Refused(await SayAsync(_trucker, _buyer, "trip", trip), "MESSAGE_FORBIDDEN");

        // The buyer starts, the farmer replies, both read the thread.
        Succeeded(await SayAsync(_buyer, _farmer, "crop", teff, "Selam, is the teff still available?"));
        Succeeded(await SayAsync(_farmer, _buyer, "crop", teff, "Yes, 500 kg."));
        foreach (var reader in new[] { _buyer, _farmer })
        {
            var thread = await ThreadAsync(reader, cropThread);
            thread.Select(m => Text(m, "body")).Should().BeEquivalentTo("Selam, is the teff still available?", "Yes, 500 kg.");
            NoPhone(string.Join(" ", thread.Select(m => m.ToString())));
        }

        // Somebody who is not in the thread reads nothing of it.
        (await ThreadAsync(_buyer2, cropThread)).Should().BeEmpty();
        (await ThreadAsync(_farmer2, cropThread)).Should().BeEmpty();

        // The farmer still cannot write to a buyer who never wrote.
        Refused(await SayAsync(_farmer, _buyer2, "crop", teff), "MESSAGE_FORBIDDEN");
        // Another farmer cannot write on this farmer's crop, and a trucker cannot write to the farmer.
        Refused(await SayAsync(_farmer2, _farmer, "crop", teff), "MESSAGE_FORBIDDEN");
        Refused(await SayAsync(_trucker, _farmer, "crop", teff), "MESSAGE_FORBIDDEN");
        Refused(await SayAsync(_trucker, _farmer, "trip", trip), "MESSAGE_FORBIDDEN");
        Refused(await SayAsync(_farmer, _trucker, "trip", trip), "MESSAGE_FORBIDDEN");
        Refused(await SayAsync(_trucker2, _trucker, "trip", trip), "MESSAGE_FORBIDDEN");

        // The buyer and the trucker chat on the trip.
        Succeeded(await SayAsync(_buyer, _trucker, "trip", trip, "Do you have room for 5 quintals?"));
        Succeeded(await SayAsync(_trucker, _buyer, "trip", trip, "Yes."));
        (await ThreadAsync(_trucker, ConversationId("trip", trip, _buyer, _trucker))).Should().HaveCount(2);

        // A phone number in a message is stored as sent and flags nobody.
        var withPhone = MessageOp(_buyer, _farmer, "crop", teff, "Call me on 0911223344");
        Succeeded(await SyncAsync(_buyer, withPhone));
        var storedMessage = (await Messages.GetByIdAsync(withPhone.EntityId))!;
        storedMessage["body"].ToString().Should().Be("Call me on 0911223344");
        storedMessage.Keys.Should().NotContain(new[] { "senderPhone", "recipientPhone" });
        (await FraudSignalsOfAsync(_buyer)).Select(Flat).Should().NotContain(s => s.Contains("CONTACT"));

        // The farmer's pull holds what was sent to them and what they sent.
        var pull = await MessageApi.FunctionHandler(
            Call(_farmer, "GET", "/messages", query: new Dictionary<string, string> { { "since", "" } }), _context);
        pull.StatusCode.Should().Be(200, pull.Body);
        Json(pull).GetProperty("messages").GetArrayLength().Should().Be(3);

        // The listing is deleted: a new buyer cannot start on it, the thread that exists goes on.
        Succeeded(await SyncAsync(_farmer, Op(_farmer, "crop_listing", teff, "delete", new Dictionary<string, object> { { "version", 1 } })));
        var late = await SayAsync(_buyer2, _farmer, "crop", teff);
        Refused(late, "MESSAGE_VALIDATION");
        MessageOf(late).Should().Be(SyncFunction.LiteListingInactiveMessage);
        (await ThreadAsync(_farmer, ConversationId("crop", teff, _buyer2, _farmer))).Should().BeEmpty();
        Succeeded(await SayAsync(_buyer, _farmer, "crop", teff, "Is it sold?"));
        Succeeded(await SayAsync(_farmer, _buyer, "crop", teff, "Yes, sorry."));
        (await ThreadAsync(_buyer, cropThread)).Should().HaveCount(5);
    }

    // ══════════════════════════════════════════════
    // 5. The request lifecycle, happy path
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S05_Request_HappyPath_CreatedAcceptedCompletedRated_WithoutMoneyStockOrReputation()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var orderId = NewId("order");

        // The buyer sends a request on the crop, with no trip.
        var created = await SyncAsync(_buyer, Op(_buyer, "order", orderId, "create", RequestData(_buyer, _farmer, teff, 50, 45.5)));
        Succeeded(created);
        NoPhone(created.ToString());

        var row = await OrderRowAsync(orderId);
        row["status"].ToString().Should().Be("created");
        row["buyerId"].ToString().Should().Be(_buyer.Id);
        row["farmerId"].ToString().Should().Be(_farmer.Id);
        row["buyerName"].ToString().Should().Be(_buyer.Name);
        row["farmerName"].ToString().Should().Be(_farmer.Name);
        Number(row, "commissionRate").Should().Be(0);
        Number(row, "commissionAmount").Should().Be(0);
        Number(row, "cropCost").Should().Be(50 * 45.5);
        Number(row, "orderTotal").Should().Be(50 * 45.5);
        Number(row, "transportCost").Should().Be(0);
        row.Keys.Should().NotContain(new[] { "tripId", "truckerId", "paymentMethod", "cbeTransactionId", "paymentVerifiedAt" });

        // The farmer is told that a request arrived.
        var createdItem = await OrderItemAsync(orderId);
        await NotifyAsync(null, createdItem);
        var farmerInbox = await InboxOfAsync(_farmer);
        farmerInbox.Should().ContainSingle().Which.Type.Should().Be(NotificationTypes.OrderRequest);
        farmerInbox[0].OrderId.Should().Be(orderId);
        (await InboxOfAsync(_buyer)).Should().BeEmpty();

        // Both see the request; neither gets a phone before the farmer answers.
        foreach (var reader in new[] { _buyer, _farmer })
        {
            var pending = await ReadRequestAsync(reader, orderId);
            Text(pending, "status").Should().Be("created");
            Text(pending, "buyerPhone").Should().BeNull();
            Text(pending, "farmerPhone").Should().BeNull();
            NoPhone(pending.ToString());
            var (list, raw) = await ListAllAsync(r => OrderApi.FunctionHandler(r, _context), reader, "/orders", "orders");
            list.Select(o => Text(o, "orderId")).Should().Contain(orderId);
            NoPhone(raw);
        }

        // Somebody else cannot read it.
        (await OrderApi.FunctionHandler(Call(_buyer2, "GET", $"/orders/{orderId}", id: orderId), _context)).StatusCode.Should().Be(403);
        (await OrderApi.FunctionHandler(Call(_trucker, "GET", $"/orders/{orderId}", id: orderId), _context)).StatusCode.Should().Be(403);

        // The request's thread is open from created.
        var thread = ConversationId("order", orderId, _buyer, _farmer);
        Succeeded(await SayAsync(_buyer, _farmer, "order", orderId, "Can I come on Saturday?"));
        Succeeded(await SayAsync(_farmer, _buyer, "order", orderId, "Yes, come in the morning."));
        (await ThreadAsync(_buyer, thread)).Should().HaveCount(2);
        (await ThreadAsync(_farmer, thread)).Should().HaveCount(2);
        Refused(await SayAsync(_buyer2, _farmer, "order", orderId), "MESSAGE_FORBIDDEN");

        // The farmer accepts: no stock is reserved, the buyer is told, and both now see the other's phone.
        var stockBefore = Number((await Crops.GetByIdAsync(teff))!, "quantity");
        var accepted = await MoveRequestAsync(_farmer, orderId, "accepted");
        Succeeded(accepted);
        accepted.GetProperty("serverVersion").GetInt32().Should().Be(2);
        var acceptedItem = await OrderItemAsync(orderId);
        acceptedItem["status"].S.Should().Be("accepted");
        acceptedItem.Should().ContainKey("respondedAt");
        await NotifyAsync(createdItem, acceptedItem);
        (await InboxOfAsync(_buyer)).Should().ContainSingle().Which.Type.Should().Be(NotificationTypes.OrderConfirmed);

        foreach (var reader in new[] { _buyer, _farmer })
        {
            var open = await ReadRequestAsync(reader, orderId);
            Text(open, "buyerPhone").Should().Be(_buyer.Phone);
            Text(open, "farmerPhone").Should().Be(_farmer.Phone);
            Text(open, "truckerPhone").Should().BeNull();
        }

        var crop = (await Crops.GetByIdAsync(teff))!;
        Number(crop, "quantity").Should().Be(stockBefore);
        crop["status"].ToString().Should().Be("available");

        // The buyer marks it completed.
        var settled = await MoveRequestAsync(_buyer, orderId, "settled");
        Succeeded(settled);
        var settledItem = await OrderItemAsync(orderId);
        settledItem["status"].S.Should().Be("settled");
        settledItem["settledBy"].S.Should().Be("buyer");
        settledItem.Should().ContainKey("settledAt");
        await NotifyAsync(acceptedItem, settledItem);
        (await InboxOfAsync(_farmer)).Select(n => n.Type).Should().BeEquivalentTo(NotificationTypes.OrderRequest, NotificationTypes.OrderSettled);
        Number((await Crops.GetByIdAsync(teff))!, "quantity").Should().Be(stockBefore);
        Text(await ReadRequestAsync(_farmer, orderId), "buyerPhone").Should().Be(_buyer.Phone);

        // Both rate each other, once.
        Succeeded(await SyncAsync(_buyer, RatingOp(_buyer, _farmer, orderId, 5)));
        Succeeded(await SyncAsync(_farmer, RatingOp(_farmer, _buyer, orderId, 4)));
        StatusOf(await SyncAsync(_buyer, RatingOp(_buyer, _farmer, orderId, 1))).Should().Be("conflict");
        var ratings = await _t.ScanAsync(_t.Ratings);
        var ofThisOrder = ratings.Where(r => r["orderId"].S == orderId).ToList();
        ofThisOrder.Select(r => r["ratingId"].S).Should().BeEquivalentTo($"{orderId}:{_farmer.Id}", $"{orderId}:{_buyer.Id}");
        ofThisOrder.Single(r => r["rateeId"].S == _farmer.Id)["stars"].N.Should().Be("5");
        ofThisOrder.Single(r => r["rateeId"].S == _buyer.Id)["stars"].N.Should().Be("4");
        Refused(await SyncAsync(_trucker, RatingOp(_trucker, _farmer, orderId, 5)), "RATING_UNAUTHORIZED");

        // The reputation stream sees the completion and writes nothing.
        var reputation = new ReputationStreamFunction(
            new ReputationRecordProcessor(
                new ReputationService(new ReputationEventRepository(Ddb, _t.ReputationEvents, _t.Users), ReputationPolicySettings.Defaults, Fraud),
                _ => Task.FromResult(true), true),
            null, null, penaltiesEnabled: true)
        {
            PaymentsEnabled = false
        };
        var streamed = await reputation.ProcessBatchAsync(
            LiteStreamRecords.Batch(LiteStreamRecords.Record(_t.Orders, "orderId", acceptedItem, settledItem, ++_sequence)), _context);
        streamed.BatchItemFailures.Should().BeEmpty();

        // No money, no escrow, no ledger, no delivery and no reputation event exists anywhere.
        foreach (var table in new[] { _t.Escrows, _t.EscrowAudit, _t.EscrowLedger, _t.EscrowIdempotency, _t.Deliveries, _t.QrSecrets })
        {
            (await _t.ScanAsync(table)).Select(Flat).Should().BeEmpty($"{table} holds nothing in Lite");
        }

        (await ReputationEventsAsync()).Should().BeEmpty();

        // The timeline of the request: created, the farmer's answer, the completion. Nothing about a payment.
        var actions = (await AuditRowsOfAsync(orderId)).Select(r => r["action"].S).ToList();
        actions.Should().BeEquivalentTo("order_created", "farmer_responded", "order_completed");
        foreach (var party in new[] { _buyer, _farmer })
        {
            (await InboxOfAsync(party)).Select(n => n.Type).Should().NotContain(new[]
            {
                NotificationTypes.PaymentConfirmed, NotificationTypes.PaymentFailed, NotificationTypes.PayoutSent,
                NotificationTypes.RefundSent, NotificationTypes.DisputeOpened, NotificationTypes.OrderExpiredUnpaid
            });
        }
    }

    private SyncOperationRequest RatingOp(Party rater, Party ratee, string orderId, int stars)
        => Op(rater, "rating", $"{orderId}:{ratee.Id}", "create", new Dictionary<string, object>
        {
            { "ratingId", $"{orderId}:{ratee.Id}" }, { "orderId", orderId }, { "raterId", rater.Id },
            { "rateeId", ratee.Id }, { "rateeRole", ratee.Role }, { "stars", stars }
        });

    private static double Number(Dictionary<string, object> row, string key)
        => double.Parse(row[key].ToString()!, CultureInfo.InvariantCulture);

    // ══════════════════════════════════════════════
    // 6. The request lifecycle, other endings
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S06_Request_OtherEndings_RejectedOrCancelled_CloseTheThreadAndThePhones()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);

        // The farmer rejects.
        var rejected = await SendRequestAsync(_buyer, _farmer, teff);
        Succeeded(await SayAsync(_buyer, _farmer, "order", rejected, "Hello"));
        Succeeded(await UpdateRequestAsync(_farmer, rejected, new Dictionary<string, object>
        {
            { "status", "rejected" }, { "rejectionReason", "Already promised to someone else" }
        }));
        var rejectedRow = await OrderRowAsync(rejected);
        rejectedRow["status"].ToString().Should().Be("rejected");
        rejectedRow["rejectionReason"].ToString().Should().Be("Already promised to someone else");
        rejectedRow.Should().ContainKey("respondedAt");
        await ClosedAsync(rejected);

        // The buyer withdraws a request the farmer has not answered; the farmer cannot cancel it.
        var withdrawn = await SendRequestAsync(_buyer, _farmer, teff);
        Refused(await MoveRequestAsync(_farmer, withdrawn, "cancelled"), "ORDER_UNAUTHORIZED");
        Succeeded(await MoveRequestAsync(_buyer, withdrawn, "cancelled"));
        var withdrawnRow = await OrderRowAsync(withdrawn);
        withdrawnRow["status"].ToString().Should().Be("cancelled");
        withdrawnRow["cancelReason"].ToString().Should().Be("buyer_withdrew");
        withdrawnRow["cancelledBy"].ToString().Should().Be("buyer");
        withdrawnRow.Should().ContainKey("cancelledAt");
        await ClosedAsync(withdrawn);

        // The buyer cancels after the farmer accepted.
        var buyerCancelled = await SendRequestAsync(_buyer, _farmer, teff);
        Succeeded(await MoveRequestAsync(_farmer, buyerCancelled, "accepted"));
        Text(await ReadRequestAsync(_buyer, buyerCancelled), "farmerPhone").Should().Be(_farmer.Phone);
        Succeeded(await UpdateRequestAsync(_buyer, buyerCancelled, new Dictionary<string, object>
        {
            { "status", "cancelled" }, { "cancelReason", "Found it closer" }
        }));
        var buyerCancelledRow = await OrderRowAsync(buyerCancelled);
        buyerCancelledRow["status"].ToString().Should().Be("cancelled");
        buyerCancelledRow["cancelledBy"].ToString().Should().Be("buyer");
        buyerCancelledRow["faultParty"].ToString().Should().Be("none");
        buyerCancelledRow["cancelReason"].ToString().Should().Be("Found it closer");
        await ClosedAsync(buyerCancelled);

        // The farmer cancels after accepting.
        var farmerCancelled = await SendRequestAsync(_buyer, _farmer, teff);
        Succeeded(await MoveRequestAsync(_farmer, farmerCancelled, "accepted"));
        Succeeded(await MoveRequestAsync(_farmer, farmerCancelled, "cancelled"));
        var farmerCancelledRow = await OrderRowAsync(farmerCancelled);
        farmerCancelledRow["status"].ToString().Should().Be("cancelled");
        farmerCancelledRow["cancelledBy"].ToString().Should().Be("farmer");
        farmerCancelledRow["faultParty"].ToString().Should().Be("none");
        await ClosedAsync(farmerCancelled);

        // A closed request stays closed, and a closed request cannot be rated.
        Refused(await MoveRequestAsync(_farmer, rejected, "accepted"), "ORDER_VALIDATION");
        Refused(await MoveRequestAsync(_buyer, farmerCancelled, "settled"), "ORDER_VALIDATION");
        Refused(await SyncAsync(_buyer, RatingOp(_buyer, _farmer, farmerCancelled, 1)), "RATING_FORBIDDEN");

        // No cancellation left a penalty, and the stock never moved.
        (await ReputationEventsAsync()).Should().BeEmpty();
        Number((await Crops.GetByIdAsync(teff))!, "quantity").Should().Be(500);
    }

    /// <summary>A rejected or cancelled request: the thread takes no message from either side and no phone is returned.</summary>
    private async Task ClosedAsync(string orderId)
    {
        foreach (var (from, to) in new[] { (_buyer, _farmer), (_farmer, _buyer) })
        {
            var refused = await SayAsync(from, to, "order", orderId, "Are you there?");
            Refused(refused, "MESSAGE_CONTACT_LOCKED");
            MessageOf(refused).Should().Be(SyncFunction.LiteRequestClosedMessage);

            var seen = await ReadRequestAsync(from, orderId);
            Text(seen, "buyerPhone").Should().BeNull();
            Text(seen, "farmerPhone").Should().BeNull();
            NoPhone(seen.ToString());
        }
    }

    // ══════════════════════════════════════════════
    // 7. Refusals
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S07_Refusals_NoTripNoPaymentNoDelivery_AndOnlyABuyerSendsARequest()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var trip = await ListTripAsync(_trucker, "Adama", "Addis Ababa");

        // A request names no trip.
        var withTripId = NewId("order");
        var withTrip = RequestData(_buyer, _farmer, teff, 50, 45.5);
        withTrip["tripId"] = trip;
        withTrip["truckerId"] = _trucker.Id;
        withTrip["transportCost"] = 600;
        Refused(await SyncAsync(_buyer, Op(_buyer, "order", withTripId, "create", withTrip)), "ORDER_TRIP_NOT_ALLOWED");
        (await Orders.GetByIdAsync(withTripId, consistentRead: true)).Should().BeNull();

        // Only a buyer sends a request.
        foreach (var caller in new[] { _trucker, _farmer, _farmer2 })
        {
            var id = NewId("order");
            Refused(await SyncAsync(caller, Op(caller, "order", id, "create", RequestData(caller, _farmer, teff, 50, 45.5))), "ORDER_UNAUTHORIZED");
            (await Orders.GetByIdAsync(id, consistentRead: true)).Should().BeNull();
        }

        // A buyer cannot send a request in another buyer's name.
        Refused(await SyncAsync(_buyer2, Op(_buyer2, "order", NewId("order"), "create", RequestData(_buyer, _farmer, teff, 50, 45.5))),
            "ORDER_UNAUTHORIZED");

        // A price of the client's own is refused: the price is the listing's.
        var cheapId = NewId("order");
        Refused(await SyncAsync(_buyer, Op(_buyer, "order", cheapId, "create", RequestData(_buyer, _farmer, teff, 10, 1))), "ORDER_VALIDATION");
        (await Orders.GetByIdAsync(cheapId, consistentRead: true)).Should().BeNull();

        // A request for more than the listing holds (500 quintals) is refused, as in the full app.
        var tooMuchId = NewId("order");
        var tooMuch = await SyncAsync(_buyer, Op(_buyer, "order", tooMuchId, "create", RequestData(_buyer, _farmer, teff, 50001, 45.5)));
        Refused(tooMuch, "ORDER_VALIDATION");
        MessageOf(tooMuch).Should().Contain("exceeds the listing stock");
        (await Orders.GetByIdAsync(tooMuchId, consistentRead: true)).Should().BeNull();
        await SendRequestAsync(_buyer, _farmer, teff, 50000);

        // Money fields a client injects are not stored, and the commission stays 0.
        var injectedId = NewId("order");
        var injected = RequestData(_buyer, _farmer, teff, 10, 45.5);
        injected["commissionRate"] = 0.5;
        injected["commissionAmount"] = 999;
        injected["orderTotal"] = 1;
        injected["cropCost"] = 1;
        injected["paymentMethod"] = "telebirr";
        injected["cbeTransactionId"] = "FT123456";
        injected["paymentVerifiedAt"] = "2026-12-01T00:00:00Z";
        Succeeded(await SyncAsync(_buyer, Op(_buyer, "order", injectedId, "create", injected)));
        var injectedRow = await OrderRowAsync(injectedId);
        Number(injectedRow, "commissionRate").Should().Be(0);
        Number(injectedRow, "commissionAmount").Should().Be(0);
        Number(injectedRow, "cropCost").Should().Be(10 * 45.5);
        Number(injectedRow, "orderTotal").Should().Be(10 * 45.5);
        injectedRow.Keys.Should().NotContain(new[] { "paymentMethod", "cbeTransactionId", "paymentVerifiedAt" });

        // No status of the full app exists, from created or from accepted.
        var orderId = await SendRequestAsync(_buyer, _farmer, teff);
        foreach (var from in new[] { "created", "accepted" })
        {
            if (from == "accepted")
            {
                Succeeded(await MoveRequestAsync(_farmer, orderId, "accepted"));
            }

            foreach (var status in new[] { "pending_payment", "payment_submitted", "funded", "pickup_confirmed", "in_transit", "delivered", "disputed" })
            {
                foreach (var caller in new[] { _buyer, _farmer })
                {
                    Refused(await UpdateRequestAsync(caller, orderId, new Dictionary<string, object>
                    {
                        { "status", status }, { "paymentMethod", "telebirr" }
                    }), "ORDER_STATUS_NOT_AVAILABLE");
                }
            }

            (await OrderRowAsync(orderId))["status"].ToString().Should().Be(from);
        }

        // Completed needs the farmer's accept first.
        var pending = await SendRequestAsync(_buyer, _farmer, teff);
        Refused(await MoveRequestAsync(_buyer, pending, "settled"), "ORDER_VALIDATION");
        Refused(await MoveRequestAsync(_farmer, pending, "settled"), "ORDER_VALIDATION");
        Refused(await MoveRequestAsync(_buyer, pending, "accepted"), "ORDER_UNAUTHORIZED");
        (await OrderRowAsync(pending))["status"].ToString().Should().Be("created");

        // An outsider completes, accepts or cancels nothing.
        foreach (var outsider in new[] { _buyer2, _farmer2, _trucker })
        {
            Refused(await MoveRequestAsync(outsider, orderId, "settled"), "ORDER_UNAUTHORIZED");
            Refused(await MoveRequestAsync(outsider, orderId, "cancelled"), "ORDER_UNAUTHORIZED");
            Refused(await MoveRequestAsync(outsider, pending, "accepted"), "ORDER_UNAUTHORIZED");
        }

        (await OrderRowAsync(orderId))["status"].ToString().Should().Be("accepted");

        // A payment field on an allowed update is dropped.
        Succeeded(await UpdateRequestAsync(_buyer, orderId, new Dictionary<string, object>
        {
            { "status", "settled" }, { "paymentMethod", "telebirr" }, { "cbeTransactionId", "FT1" }, { "paymentVerifiedAt", "2026-12-01T00:00:00Z" }
        }));
        (await OrderRowAsync(orderId)).Keys.Should().NotContain(new[] { "paymentMethod", "cbeTransactionId", "paymentVerifiedAt" });

        // No delivery, whoever asks.
        foreach (var caller in new[] { _buyer, _farmer, _trucker })
        {
            var deliveryId = NewId("delivery");
            Refused(await SyncAsync(caller, Op(caller, "delivery", deliveryId, "create", new Dictionary<string, object>
            {
                { "deliveryId", deliveryId }, { "orderId", orderId }, { "deliveryType", "self_pickup" },
                { "buyerId", _buyer.Id }, { "farmerId", _farmer.Id }, { "listingId", teff }, { "status", "pending" }
            })), "DELIVERY_NOT_AVAILABLE");
        }

        (await _t.ScanAsync(_t.Deliveries)).Select(Flat).Should().BeEmpty();
        (await _t.ScanAsync(_t.Escrows)).Select(Flat).Should().BeEmpty();
    }

    // ══════════════════════════════════════════════
    // 8. Abuse controls
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S08_AbuseControls_BlockReportAndTheDayCaps()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var accepted = await SendRequestAsync(_buyer, _farmer, teff);
        Succeeded(await MoveRequestAsync(_farmer, accepted, "accepted"));
        Succeeded(await SayAsync(_buyer, _farmer, "crop", teff));
        Text(await ReadRequestAsync(_buyer, accepted), "farmerPhone").Should().Be(_farmer.Phone);

        // The farmer blocks the buyer.
        Succeeded(await SyncAsync(_farmer, Op(_farmer, "user_block", _buyer.Id, "create", new Dictionary<string, object>())));
        (await Users.GetUserByIdAsync(_farmer.Id, consistentRead: true))!.BlockedUserIds.Should().BeEquivalentTo(_buyer.Id);

        // The buyer's message, reveal and new request are refused.
        Refused(await SayAsync(_buyer, _farmer, "crop", teff, "Hello?"), "MESSAGE_BLOCKED");
        Refused(await SayAsync(_buyer, _farmer, "order", accepted, "Hello?"), "MESSAGE_BLOCKED");
        var reveal = await RevealAsync(_buyer, "crop", teff);
        reveal.StatusCode.Should().Be(403, reveal.Body);
        CodeOf(reveal).Should().Be("CONTACT_BLOCKED");
        NoPhone(reveal.Body);
        var blockedId = NewId("order");
        Refused(await SyncAsync(_buyer, Op(_buyer, "order", blockedId, "create", RequestData(_buyer, _farmer, teff, 5, 45.5))), "ORDER_BLOCKED");
        (await Orders.GetByIdAsync(blockedId, consistentRead: true)).Should().BeNull();

        // The request they already agreed on returns no phone to either side.
        foreach (var reader in new[] { _buyer, _farmer })
        {
            var seen = await ReadRequestAsync(reader, accepted);
            Text(seen, "status").Should().Be("accepted");
            Text(seen, "buyerPhone").Should().BeNull();
            Text(seen, "farmerPhone").Should().BeNull();
            NoPhone(seen.ToString());
        }

        // GET /user/profile returns the caller's own list, and only theirs.
        var farmerProfile = await Sync().FunctionHandler(Call(_farmer, "GET", "/user/profile"), _context);
        farmerProfile.StatusCode.Should().Be(200, farmerProfile.Body);
        Json(farmerProfile).GetProperty("user").GetProperty("blockedUserIds").EnumerateArray().Select(b => b.GetString())
            .Should().BeEquivalentTo(_buyer.Id);
        var buyerProfile = await Sync().FunctionHandler(Call(_buyer, "GET", "/user/profile"), _context);
        buyerProfile.StatusCode.Should().Be(200, buyerProfile.Body);
        Json(buyerProfile).GetProperty("user").GetProperty("blockedUserIds").GetArrayLength().Should().Be(0);
        buyerProfile.Body.Should().NotContain(_farmer.Id);

        // The block is the farmer's: another buyer still reaches the farmer.
        (await RevealAsync(_buyer2, "crop", teff)).StatusCode.Should().Be(200);

        // Unblocking restores everything.
        Succeeded(await SyncAsync(_farmer, Op(_farmer, "user_block", _buyer.Id, "delete", null)));
        (await Users.GetUserByIdAsync(_farmer.Id, consistentRead: true))!.BlockedUserIds.Should().BeEmpty();
        Succeeded(await SayAsync(_buyer, _farmer, "crop", teff, "Hello again"));
        (await RevealAsync(_buyer, "crop", teff)).StatusCode.Should().Be(200);
        await SendRequestAsync(_buyer, _farmer, teff, 5);
        Text(await ReadRequestAsync(_buyer, accepted), "farmerPhone").Should().Be(_farmer.Phone);

        // The farmer reports the buyer, who sent them a message and a request.
        Succeeded(await SyncAsync(_farmer, UserReportOp(_farmer, _buyer)));
        var report = (await _t.ScanAsync(_t.ListingReports)).Single(r => r["listingId"].S == _buyer.Id);
        report["reporterId"].S.Should().Be(_farmer.Id);
        report["listingType"].S.Should().Be("user");
        report["ownerId"].S.Should().Be(_buyer.Id);
        report["reason"].S.Should().Be("scam");
        report["status"].S.Should().Be("open");
        StatusOf(await SyncAsync(_farmer, UserReportOp(_farmer, _buyer))).Should().Be("duplicate");

        // It is in the admin queue.
        var admin = new AdminFunction(
            Ddb, _t.Users, "", "", "", "", _t.TransactionAudit, tripsTable: _t.Trips, cropsTable: _t.Crops)
        {
            ListingReportRepo = Reports
        };
        var queue = await admin.FunctionHandler(new APIGatewayProxyRequest
        {
            HttpMethod = "GET",
            Path = "/admin/listing-reports",
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
            {
                Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "cognito:groups", "admin" } }
            }
        }, _context);
        queue.StatusCode.Should().Be(200, queue.Body);
        Json(queue).GetProperty("reports").EnumerateArray()
            .Should().Contain(r => Text(r, "ownerId") == _buyer.Id && Text(r, "reporterId") == _farmer.Id && Text(r, "listingType") == "user");

        // A user who never contacted the reporter cannot be reported; nobody reports themselves.
        Refused(await SyncAsync(_farmer, UserReportOp(_farmer, _trucker2)), "SYNC_VALIDATION");
        Refused(await SyncAsync(_trucker, UserReportOp(_trucker, _buyer)), "SYNC_VALIDATION");
        Refused(await SyncAsync(_farmer, UserReportOp(_farmer, _farmer)), "SYNC_VALIDATION");
        (await _t.ScanAsync(_t.ListingReports)).Where(r => r["reporterId"].S == _farmer.Id || r["reporterId"].S == _trucker.Id)
            .Should().ContainSingle();

        // 20 requests a day: the second buyer sends 20 (one sync batch), the 21st is refused.
        var twenty = Enumerable.Range(0, 20)
            .Select(_ => Op(_buyer2, "order", NewId("order"), "create", RequestData(_buyer2, _farmer, teff, 1, 45.5))).ToArray();
        (await SyncBatchAsync(_buyer2, Sync(), twenty)).Should().OnlyContain(r => StatusOf(r) == "success");
        var overId = NewId("order");
        Refused(await SyncAsync(_buyer2, Op(_buyer2, "order", overId, "create", RequestData(_buyer2, _farmer, teff, 1, 45.5))), "ORDER_RATE_LIMITED");
        (await Orders.GetByIdAsync(overId, consistentRead: true)).Should().BeNull();
        var (sent, _) = await ListAllAsync(r => OrderApi.FunctionHandler(r, _context), _buyer2, "/orders", "orders");
        sent.Should().HaveCount(20);

        // 20 new listing conversations a day: the second buyer opens 20 (one sync batch), the 21st is refused.
        var market = await SeedMarketCropsAsync(_farmer2, 21);
        var openers = market.Take(20).Select(crop => MessageOp(_buyer2, _farmer2, "crop", crop, "Selam")).ToArray();
        (await SyncBatchAsync(_buyer2, Sync(), openers)).Should().OnlyContain(r => StatusOf(r) == "success");
        var oneTooMany = MessageOp(_buyer2, _farmer2, "crop", market[20], "Selam");
        Refused(await SyncAsync(_buyer2, oneTooMany), "MESSAGE_RATE_LIMITED");
        (await Messages.GetByIdAsync(oneTooMany.EntityId)).Should().BeNull();
        // A conversation that is already open is not a new one.
        Succeeded(await SayAsync(_buyer2, _farmer2, "crop", market[0], "One more question"));
    }

    private static SyncOperationRequest UserReportOp(Party reporter, Party reported)
        => Op(reporter, "listing_report", $"user#{reported.Id}", "create", new Dictionary<string, object>
        {
            { "listingType", "user" }, { "listingId", reported.Id }, { "reason", "scam" }
        });

    // ══════════════════════════════════════════════
    // 9. Expiry
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S09_Expiry_ThePendingRequestAfter7Days_TheAcceptedAfter14_AndNoOrderOfTheFullApp()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var pending = await SendRequestAsync(_buyer, _farmer, teff);
        var accepted = await SendRequestAsync(_buyer, _farmer, teff);
        Succeeded(await MoveRequestAsync(_farmer, accepted, "accepted"));

        // Orders of the full app in the same table: money was paid on them, a month ago.
        var funded = NewId("legacy");
        var paid = NewId("legacy");
        var submitted = NewId("legacy");
        await PutLegacyOrderAsync(funded, "funded", _buyer, _farmer, ("paymentVerifiedAt", "2026-11-20T08:00:00.0000000Z"));
        await PutLegacyOrderAsync(paid, "accepted", _buyer, _farmer,
            ("paymentVerifiedAt", "2026-11-20T08:00:00.0000000Z"), ("respondedAt", "2026-11-20T09:00:00.0000000Z"));
        await PutLegacyOrderAsync(submitted, "created", _buyer, _farmer, ("cbeTransactionId", "FT20261120"));

        var now = DateTime.UtcNow;

        // Six days on: nothing of this journey is old enough.
        await RunExpiryAsync(now.AddDays(6));
        (await OrderRowAsync(pending))["status"].ToString().Should().Be("created");
        (await OrderRowAsync(accepted))["status"].ToString().Should().Be("accepted");

        // A week on: the unanswered request expires, the accepted one stays.
        var pendingBefore = await OrderItemAsync(pending);
        var weekOn = now.AddDays(7).AddHours(1);
        await RunExpiryAsync(weekOn);
        var expired = await OrderRowAsync(pending);
        expired["status"].ToString().Should().Be("cancelled");
        expired["cancelReason"].ToString().Should().Be("request_expired");
        expired["cancelledBy"].ToString().Should().Be("system");
        expired["cancelledAt"].ToString().Should().Be(weekOn.ToString("o"));
        (await OrderRowAsync(accepted))["status"].ToString().Should().Be("accepted");
        (await AuditRowsOfAsync(pending)).Select(r => r["action"].S).Should().Contain("order_cancelled");

        // Both are told that it expired, in words of a request.
        await NotifyAsync(pendingBefore, await OrderItemAsync(pending));
        (await InboxOfAsync(_buyer)).Should().ContainSingle(n => n.OrderId == pending).Which.Type.Should().Be(NotificationTypes.RequestExpired);
        (await InboxOfAsync(_farmer)).Should().ContainSingle(n => n.OrderId == pending).Which.Type.Should().Be(NotificationTypes.RequestExpired);

        // Two weeks after the accept: the accepted request nobody completed is closed.
        await RunExpiryAsync(now.AddDays(13));
        (await OrderRowAsync(accepted))["status"].ToString().Should().Be("accepted");
        await RunExpiryAsync(now.AddDays(14).AddHours(1));
        var closed = await OrderRowAsync(accepted);
        closed["status"].ToString().Should().Be("cancelled");
        closed["cancelReason"].ToString().Should().Be("request_closed_unconfirmed");
        closed["cancelledBy"].ToString().Should().Be("system");

        // The orders of the full app were never touched.
        (await OrderRowAsync(funded))["status"].ToString().Should().Be("funded");
        (await OrderRowAsync(paid))["status"].ToString().Should().Be("accepted");
        (await OrderRowAsync(submitted))["status"].ToString().Should().Be("created");
        foreach (var legacy in new[] { funded, paid, submitted })
        {
            var row = await OrderRowAsync(legacy);
            row["version"].ToString().Should().Be("3");
            row.Keys.Should().NotContain(new[] { "cancelReason", "cancelledBy", "cancelledAt" });
        }

        // An expired request is closed like any cancelled one.
        Refused(await SayAsync(_buyer, _farmer, "order", pending), "MESSAGE_CONTACT_LOCKED");
        Refused(await MoveRequestAsync(_farmer, pending, "accepted"), "ORDER_VALIDATION");
    }

    private async Task RunExpiryAsync(DateTime at)
    {
        var response = await Cron(at).FunctionHandler(
            new APIGatewayProxyRequest { HttpMethod = "POST", Body = "{\"action\":\"auto_cancel_expired\"}" }, _context);
        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"paymentFailed\":\"0\"");
    }

    /// <summary>An order row as the full app left it, written straight into the table (Lite never writes one).</summary>
    private Task PutLegacyOrderAsync(string orderId, string status, Party buyer, Party farmer, params (string Key, string Value)[] marks)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            ["orderId"] = new() { S = orderId },
            ["createdAt"] = new() { S = "2026-11-20T07:00:00.0000000Z" },
            ["updatedAt"] = new() { S = "2026-11-20T09:00:00.0000000Z" },
            ["status"] = new() { S = status },
            ["buyerId"] = new() { S = buyer.Id },
            ["buyerName"] = new() { S = buyer.Name },
            ["farmerId"] = new() { S = farmer.Id },
            ["farmerName"] = new() { S = farmer.Name },
            ["listingId"] = new() { S = $"legacy-crop-{_run}" },
            ["cropType"] = new() { S = "teff" },
            ["quantity"] = new() { N = "100" },
            ["pricePerUnit"] = new() { N = "45" },
            ["cropCost"] = new() { N = "4500" },
            ["commissionRate"] = new() { N = "0.05" },
            ["commissionAmount"] = new() { N = "225" },
            ["orderTotal"] = new() { N = "4725" },
            ["version"] = new() { N = "3" }
        };
        foreach (var (key, value) in marks)
        {
            item[key] = new AttributeValue { S = value };
        }

        return Ddb.PutItemAsync(new PutItemRequest { TableName = _t.Orders, Item = item });
    }

    // ══════════════════════════════════════════════
    // 10. Deletion
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S10_Deletion_NoRequestBlocksAListingOrAnAccount_AnOrderWithMoneyStillDoes()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var wheat = await ListCropAsync(_farmer2, "wheat", 200, 38);
        var onDeletedCrop = await SendRequestAsync(_buyer, _farmer, teff);

        // The farmer deletes a crop that has an open request.
        Succeeded(await SyncAsync(_farmer, Op(_farmer, "crop_listing", teff, "delete", new Dictionary<string, object> { { "version", 1 } })));
        var deletedCrop = (await Crops.GetByIdAsync(teff))!;
        deletedCrop["status"].ToString().Should().Be("deleted");
        deletedCrop.Should().ContainKey("deletedAt");
        var (browse, _) = await ListAllAsync(r => CropApi.FunctionHandler(r, _context), _buyer, "/crops", "crops");
        browse.Select(c => Text(c, "cropId")).Should().NotContain(teff);
        // The request itself is still there for both, and the farmer can still answer it.
        (await OrderRowAsync(onDeletedCrop))["status"].ToString().Should().Be("created");
        Succeeded(await MoveRequestAsync(_farmer, onDeletedCrop, "accepted"));

        // The buyer has one accepted request (above) and one the second farmer has not answered.
        var unanswered = await SendRequestAsync(_buyer, _farmer2, wheat, 20, 38, "wheat");
        Succeeded(await SayAsync(_buyer, _farmer2, "order", unanswered, "Selam"));

        var outcome = await Deletion.RequestAsync(_buyer.Id, true, true,
            new AuditContext { Actor = _buyer.Id, IpAddress = "203.0.113.7", CorrelationId = $"corr-{_run}" },
            DeletionBudget.Unlimited, _context);

        outcome.Result.Should().Be(AccountDeletionResult.Completed);
        outcome.Blockers.Should().BeEmpty();
        foreach (var orderId in new[] { onDeletedCrop, unanswered })
        {
            var row = await OrderRowAsync(orderId);
            row["status"].ToString().Should().Be("cancelled");
            row["cancelReason"].ToString().Should().Be("account_deleted");
            row["cancelledBy"].ToString().Should().Be("system");
        }

        // The account is gone: its row holds no phone or name, and its token is refused.
        var gone = (await Ddb.GetItemAsync(new GetItemRequest
        {
            TableName = _t.Users,
            Key = new Dictionary<string, AttributeValue> { ["userId"] = new() { S = _buyer.Id } },
            ConsistentRead = true
        })).Item;
        gone.Should().ContainKey("deletionState");
        Flat(gone).Should().NotContain(_buyer.Phone).And.NotContain(_buyer.Name);
        var afterwards = await Sync().FunctionHandler(Call(_buyer, "POST", "/sync", JsonSerializer.Serialize(new SyncRequest
        {
            SyncBatchId = "after-deletion",
            ClientId = "device",
            Operations = new List<SyncOperationRequest> { MessageOp(_buyer, _farmer2, "crop", wheat, "Selam") }
        }, CamelCase)), _context);
        afterwards.StatusCode.Should().Be(410, afterwards.Body);

        // The farmers no longer get the deleted buyer's phone, and cannot write to them.
        foreach (var (farmer, orderId) in new[] { (_farmer, onDeletedCrop), (_farmer2, unanswered) })
        {
            NoPhone((await ReadRequestAsync(farmer, orderId)).ToString());
            StatusOf(await SayAsync(farmer, _buyer, "order", orderId, "Hello?")).Should().Be("error");
        }

        // An account with an order of the full app that holds money is still blocked, in Lite too.
        var legacy = NewId("legacy");
        await PutLegacyOrderAsync(legacy, "funded", _buyer2, _farmer2, ("paymentVerifiedAt", "2026-11-20T08:00:00.0000000Z"));
        var blocked = await Deletion.RequestAsync(_farmer2.Id, true, true,
            new AuditContext { Actor = _farmer2.Id, IpAddress = "203.0.113.7", CorrelationId = $"corr2-{_run}" },
            DeletionBudget.Unlimited, _context);
        blocked.Result.Should().Be(AccountDeletionResult.Blocked);
        blocked.Blockers.Should().NotBeEmpty();
        (await OrderRowAsync(legacy))["status"].ToString().Should().Be("funded");
        (await Users.GetUserByIdAsync(_farmer2.Id, consistentRead: true))!.PhoneNumber.Should().Be(_farmer2.Phone);
    }

    // ══════════════════════════════════════════════
    // 11. Registration
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S11_Registration_NeedsNoFayda_ProvesThePhoneBySms_AndNeedsAName()
    {
        var sms = Substitute.For<ISmsSender>();
        sms.SendAsync(Arg.Any<string>(), Arg.Any<string>()).Returns(true);
        var fayda = Substitute.For<IFaydaOidcService>();
        var newUserId = $"registered-{_run}";
        _cognito.RegisterAsync(
                Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(),
                Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<string>())
            .Returns(AuthResult<string>.Success(newUserId));
        var authState = new AuthStateRepository(Ddb, _t.RateLimits);
        var register = new RegisterFunction(
            _cognito, fayda, Users, new RateLimitService(Limits),
            new OtpService(authState, System.Text.Encoding.UTF8.GetBytes("lite-journey-otp-secret-0123456789")), sms, authState)
        {
            FaydaRequired = false,
            PaymentsEnabled = false
        };
        var digits = string.Concat(_run.Select(c => (c % 10).ToString(CultureInfo.InvariantCulture)));
        var phone = $"+2519{digits}";
        var namelessPhone = $"+2517{digits}";

        APIGatewayProxyRequest Request(string phoneNumber, string? displayName, string? faydaToken) => new()
        {
            HttpMethod = "POST",
            Path = "/auth/register",
            Body = JsonSerializer.Serialize(new Dictionary<string, object?>
            {
                ["phoneNumber"] = phoneNumber,
                ["password"] = "TestPass1dev",
                ["role"] = "farmer",
                ["woreda"] = "Adama",
                ["faydaVerificationToken"] = faydaToken,
                ["displayName"] = displayName,
                ["preferredLanguage"] = "am"
            })
        };

        // Without a name: a validation error on the name, nothing is created.
        var nameless = await register.FunctionHandler(Request(namelessPhone, null, null), _context);
        nameless.StatusCode.Should().Be(400, nameless.Body);
        nameless.Body.Should().Contain("displayName").And.NotContain("AUTH_021");
        (await Users.GetUserByPhoneAsync(namelessPhone)).Should().BeNull();

        // Without a Fayda token (one that is sent is ignored): 202, the phone is proven by the SMS code.
        var response = await register.FunctionHandler(Request(phone, "Chaltu Bekele", "a-token-nobody-reads"), _context);
        response.StatusCode.Should().Be(202, response.Body);
        Json(response).GetProperty("otpRequired").GetBoolean().Should().BeTrue();
        response.Body.Should().NotContain("AUTH_021").And.NotContain("AUTH_041").And.NotContain("KYC");
        Json(response).GetProperty("user").GetProperty("faydaVerified").GetBoolean().Should().BeFalse();
        fayda.ReceivedCalls().Should().BeEmpty();
        await sms.Received(1).SendAsync(phone, Arg.Any<string>());
        await _cognito.DidNotReceive().LoginAsync(Arg.Any<string>(), Arg.Any<string>());

        // The row: unverified phone, the name, and every Fayda attribute empty.
        var item = (await Ddb.GetItemAsync(new GetItemRequest
        {
            TableName = _t.Users,
            Key = new Dictionary<string, AttributeValue> { ["userId"] = new() { S = newUserId } },
            ConsistentRead = true
        })).Item;
        item["phoneNumber"].S.Should().Be(phone);
        item["displayName"].S.Should().Be("Chaltu Bekele");
        item["role"].S.Should().Be("farmer");
        foreach (var (key, value) in item.Where(kv => kv.Key.StartsWith("fayda", StringComparison.OrdinalIgnoreCase)))
        {
            (value.S ?? value.N ?? "").Should().BeEmpty($"{key} is never written in Lite");
            (value.BOOL ?? false).Should().BeFalse($"{key} is never set in Lite");
        }

        var user = (await Users.GetUserByIdAsync(newUserId, consistentRead: true))!;
        user.IsPhoneVerified.Should().BeFalse();
        user.FaydaVerified.Should().BeFalse();
        user.FaydaId.Should().BeNull();
        user.FullName.Should().BeNull();

        // The code is waiting in the auth-state store (the rate-limits table), hashed.
        (await _t.ScanAsync(_t.RateLimits)).Should().Contain(r => r["pk"].S.StartsWith("AUTHSTATE#OTP#", StringComparison.Ordinal));
    }

    // ══════════════════════════════════════════════
    // 12. Flag isolation
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S12_WithTheFlagsAtTheirDefaults_TheSameTablesBehaveAsTheFullApp()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var orderId = await SendRequestAsync(_buyer, _farmer, teff);

        // The reveal route does not exist.
        var reveal = await RevealAsync(_buyer, "crop", teff, lite: false);
        reveal.StatusCode.Should().Be(404, reveal.Body);
        CodeOf(reveal).Should().Be("NOT_FOUND");
        NoPhone(reveal.Body);
        (await AuditRowsOfAsync(teff)).Should().BeEmpty();

        // A crop thread takes no message.
        var message = MessageOp(_buyer, _farmer, "crop", teff, "Selam");
        Refused(await SyncAsync(_buyer, message, lite: false), "MESSAGE_CONTACT_LOCKED");
        (await Messages.GetByIdAsync(message.EntityId)).Should().BeNull();

        // The farmer cannot accept an order nobody paid for.
        var accept = await UpdateRequestAsync(_farmer, orderId, new Dictionary<string, object> { { "status", "accepted" } }, lite: false);
        StatusOf(accept).Should().Be("error", accept.ToString());
        MessageOf(accept).Should().StartWith("ORDER_").And.NotContain("NOT_AVAILABLE");
        (await OrderRowAsync(orderId))["status"].ToString().Should().Be("created");

        // No block entity, and no phone on an order without money.
        Refused(await SyncAsync(_farmer, Op(_farmer, "user_block", _buyer.Id, "create", new Dictionary<string, object>()), lite: false),
            "SYNC_VALIDATION: Unsupported entity type");
        var fullOrderApi = new OrderFunction(Orders, Users, Fraud) { PaymentsEnabled = true };
        var seen = await fullOrderApi.FunctionHandler(Call(_buyer, "GET", $"/orders/{orderId}", id: orderId), _context);
        seen.StatusCode.Should().Be(200, seen.Body);
        NoPhone(seen.Body);

        // The same request is still a request in Lite.
        Succeeded(await MoveRequestAsync(_farmer, orderId, "accepted"));
    }

    // ══════════════════════════════════════════════
    // 13. An order of the full app that holds money
    // ══════════════════════════════════════════════

    /// <summary>
    /// Found by this simulation and fixed (WC-281): on tables shared with a deployment that took payments,
    /// a Lite status write must not move an order that may hold money, or it is closed with no refund
    /// and no payout. Such an order that was settled by the full app can still be rated.
    /// </summary>
    [LocalDynamoDbFact]
    public async Task S13_KnownBug_APaidOrderOfTheFullApp_IsNotClosedByALiteStatusWrite()
    {
        foreach (var (caller, status) in new[] { (_buyer, "cancelled"), (_buyer, "settled"), (_farmer, "cancelled"), (_farmer, "settled") })
        {
            var paid = NewId("legacy");
            await PutLegacyOrderAsync(paid, "accepted", _buyer, _farmer,
                ("paymentVerifiedAt", "2026-11-20T08:00:00.0000000Z"), ("respondedAt", "2026-11-20T09:00:00.0000000Z"));

            var result = await MoveRequestAsync(caller, paid, status);

            Refused(result, "ORDER_STATUS_NOT_AVAILABLE");
            var row = await OrderRowAsync(paid);
            row["status"].ToString().Should().Be("accepted");
            row["version"].ToString().Should().Be("3");
        }

        var submitted = NewId("legacy");
        await PutLegacyOrderAsync(submitted, "created", _buyer, _farmer, ("cbeTransactionId", "FT20261120"));
        Refused(await MoveRequestAsync(_farmer, submitted, "accepted"), "ORDER_STATUS_NOT_AVAILABLE");
        Refused(await UpdateRequestAsync(_farmer, submitted, new Dictionary<string, object> { { "farmerResponse", "accept" } }),
            "ORDER_STATUS_NOT_AVAILABLE");
        Refused(await MoveRequestAsync(_buyer, submitted, "cancelled"), "ORDER_STATUS_NOT_AVAILABLE");
        (await OrderRowAsync(submitted))["status"].ToString().Should().Be("created");

        // An outsider still gets the answer of an outsider.
        Refused(await MoveRequestAsync(_buyer2, submitted, "cancelled"), "ORDER_UNAUTHORIZED");

        // An order the full app settled is still rated.
        var settled = NewId("legacy");
        await PutLegacyOrderAsync(settled, "settled", _buyer, _farmer, ("paymentVerifiedAt", "2026-11-20T08:00:00.0000000Z"));
        Succeeded(await SyncAsync(_buyer, RatingOp(_buyer, _farmer, settled, 5)));
    }

    // ══════════════════════════════════════════════
    // 14. The owner's reply and the clocks of the two phones (1.1.2)
    // ══════════════════════════════════════════════

    private Task<JsonElement> SayAtAsync(Party from, Party to, string contextType, string contextId, string createdAt)
    {
        var op = MessageOp(from, to, contextType, contextId, "Selam");
        op.Data!["createdAt"] = createdAt;
        return SyncAsync(from, op);
    }

    /// <summary>The senders of a thread in the order its index holds it (by the phones' createdAt), oldest first.</summary>
    private async Task<List<string>> SendersOldestFirstAsync(string conversationId)
        => (await Ddb.QueryAsync(new QueryRequest
        {
            TableName = _t.Messages,
            IndexName = "ConversationIdCreatedAtIndex",
            KeyConditionExpression = "conversationId = :c",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":c"] = new() { S = conversationId } },
            ScanIndexForward = true
        })).Items.Select(m => m["senderId"].S).ToList();

    [LocalDynamoDbFact]
    public async Task S14_TheOwnersReply_DoesNotDependOnTheClocksOfTheTwoPhones()
    {
        var teff = await ListCropAsync(_farmer, "teff", 500, 45.5);
        var trip = await ListTripAsync(_trucker, "Adama", "Addis Ababa");

        // The farmer's phone says 2001: every reply sorts before the buyer's first message.
        Succeeded(await SayAsync(_buyer, _farmer, "crop", teff));
        for (var i = 0; i < 35; i++)
        {
            Succeeded(await SayAtAsync(_farmer, _buyer, "crop", teff, $"2001-01-01T00:{i:00}:00.000Z"));
        }

        var cropSenders = await SendersOldestFirstAsync(ConversationId("crop", teff, _buyer, _farmer));
        cropSenders.Should().HaveCount(36);
        cropSenders.Take(35).Should().OnlyContain(id => id == _farmer.Id);

        // The buyer's phone says 2031: the server stores its own clock (lite-mode.md, server hardening), so the
        // message sorts where it was sent, before every reply of the trucker, and the replies still pass.
        Succeeded(await SayAtAsync(_buyer, _trucker, "trip", trip, "2031-06-01T08:00:00.000Z"));
        for (var i = 0; i < 35; i++)
        {
            Succeeded(await SayAsync(_trucker, _buyer, "trip", trip, $"Reply {i}"));
        }

        var tripSenders = await SendersOldestFirstAsync(ConversationId("trip", trip, _buyer, _trucker));
        tripSenders.Should().HaveCount(36);
        tripSenders.First().Should().Be(_buyer.Id);
        tripSenders.Skip(1).Should().OnlyContain(id => id == _trucker.Id);

        // The marker is in no thread, inbox or sent list.
        (await ThreadAsync(_buyer, ConversationId("crop", teff, _buyer, _farmer))).Should().OnlyContain(m => Text(m, "body") != null);
        var pull = await MessageApi.FunctionHandler(
            Call(_buyer, "GET", "/messages", query: new Dictionary<string, string> { { "since", "" } }), _context);
        Json(pull).GetProperty("messages").GetArrayLength().Should().Be(72);

        // A thread stored before the markers, the owner's rows first by more than a page: found, then marked.
        var wheat = await ListCropAsync(_farmer2, "wheat", 300, 38);
        var legacyThread = ConversationId("crop", wheat, _buyer2, _farmer2);
        for (var i = 0; i < 120; i++)
        {
            (await Messages.CreateAsync(NewId("old"), LegacyMessage(_farmer2, _buyer2, legacyThread, wheat,
                $"2001-01-01T{i / 60:00}:{i % 60:00}:00.000Z"))).IsSuccess.Should().BeTrue();
        }

        // Only the owner ever wrote here: the owner still cannot write to this buyer.
        Refused(await SayAsync(_farmer2, _buyer2, "crop", wheat), "MESSAGE_FORBIDDEN");

        (await Messages.CreateAsync(NewId("old"), LegacyMessage(_buyer2, _farmer2, legacyThread, wheat,
            "2026-12-01T08:00:00.000Z"))).IsSuccess.Should().BeTrue();
        (await Messages.HasWrittenInConversationAsync(legacyThread, _buyer2.Id, maxEvaluated: 100)).Should().BeFalse();
        Succeeded(await SayAsync(_farmer2, _buyer2, "crop", wheat));
        // Marked by the reply's check: the answer is now the one key read, whatever the bound.
        (await Messages.HasWrittenInConversationAsync(legacyThread, _buyer2.Id, maxEvaluated: 1)).Should().BeTrue();
    }

    private static Dictionary<string, object> LegacyMessage(Party from, Party to, string conversationId, string cropId, string createdAt) => new()
    {
        { "conversationId", conversationId }, { "contextType", "crop" }, { "contextId", cropId },
        { "senderId", from.Id }, { "recipientId", to.Id }, { "body", "Selam" }, { "createdAt", createdAt }
    };

    // ══════════════════════════════════════════════
    // 15. An order of the full app that never took money (1.1.2)
    // ══════════════════════════════════════════════

    [LocalDynamoDbFact]
    public async Task S15_AnUnpaidOrderOfTheFullApp_IsCancelledByItsBuyerOrByADeletion_AndMovesNowhereElse()
    {
        foreach (var status in new[] { "pending_payment", "payment_failed" })
        {
            var unpaid = NewId("legacy");
            await PutLegacyOrderAsync(unpaid, status, _buyer, _farmer, ("cbeTransactionId", "FT20261120"));

            Refused(await MoveRequestAsync(_farmer, unpaid, "accepted"), "ORDER_STATUS_NOT_AVAILABLE");
            Refused(await MoveRequestAsync(_buyer, unpaid, "settled"), "ORDER_STATUS_NOT_AVAILABLE");
            Refused(await MoveRequestAsync(_buyer, unpaid, "payment_submitted"), "ORDER_STATUS_NOT_AVAILABLE");
            Refused(await MoveRequestAsync(_farmer, unpaid, "cancelled"), "ORDER_UNAUTHORIZED");
            (await OrderRowAsync(unpaid))["status"].ToString().Should().Be(status);

            Succeeded(await MoveRequestAsync(_buyer, unpaid, "cancelled"));
            var row = await OrderRowAsync(unpaid);
            row["status"].ToString().Should().Be("cancelled");
            row["cancelledBy"].ToString().Should().Be("buyer");
            row["version"].ToString().Should().Be("4");
            row["orderTotal"].ToString().Should().Be("4725");

            // With a verified payment the same status is money: nobody moves it.
            var paid = NewId("legacy");
            await PutLegacyOrderAsync(paid, status, _buyer, _farmer, ("paymentVerifiedAt", "2026-11-20T08:00:00.0000000Z"));
            Refused(await MoveRequestAsync(_buyer, paid, "cancelled"), "ORDER_STATUS_NOT_AVAILABLE");
            (await OrderRowAsync(paid))["status"].ToString().Should().Be(status);
        }

        // A deletion cancels the unpaid ones of the account instead of leaving them open.
        var pending = NewId("legacy");
        var failed = NewId("legacy");
        await PutLegacyOrderAsync(pending, "pending_payment", _buyer2, _farmer2);
        await PutLegacyOrderAsync(failed, "payment_failed", _buyer2, _farmer2);
        var outcome = await Deletion.RequestAsync(_farmer2.Id, true, true,
            new AuditContext { Actor = _farmer2.Id, IpAddress = "203.0.113.7", CorrelationId = $"corr15-{_run}" },
            DeletionBudget.Unlimited, _context);
        outcome.Result.Should().Be(AccountDeletionResult.Completed);
        foreach (var orderId in new[] { pending, failed })
        {
            var row = await OrderRowAsync(orderId);
            row["status"].ToString().Should().Be("cancelled");
            row["cancelReason"].ToString().Should().Be("account_deleted");
        }
    }
}
