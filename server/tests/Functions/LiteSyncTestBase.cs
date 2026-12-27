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
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281: the sync Lambda in Lite (<c>PAYMENTS_ENABLED=false</c>) over substituted repositories, with
/// the escrow table wired as it is in a Lite deployment. One farmer with a crop, one trucker with a
/// trip, two buyers, a second farmer and a second trucker.
/// </summary>
public abstract class LiteSyncTestBase
{
    protected const string BuyerId = "buyer-1";
    protected const string OtherBuyerId = "buyer-2";
    protected const string FarmerId = "farmer-1";
    protected const string OtherFarmerId = "farmer-2";
    protected const string TruckerId = "trucker-1";
    protected const string OtherTruckerId = "trucker-2";
    protected const string CropId = "crop-1";
    protected const string TripId = "trip-1";
    protected const string OrderId = "order-1";
    protected const string TripsTable = "test-trips";
    protected const string DeliveriesTable = "test-deliveries";
    protected const string FarmerPhone = "+251911000001";
    protected const string TruckerPhone = "+251911000002";

    protected static readonly DateTime Now = new(2026, 12, 20, 9, 30, 0, DateTimeKind.Utc);

    protected static readonly JsonSerializerOptions SerializerOptions = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

    protected readonly IAmazonDynamoDB Dynamo = Substitute.For<IAmazonDynamoDB>();
    protected readonly ISyncMetadataRepository SyncMeta = Substitute.For<ISyncMetadataRepository>();
    protected readonly ICropRepository Crops = Substitute.For<ICropRepository>();
    protected readonly IOrderRepository Orders = Substitute.For<IOrderRepository>();
    protected readonly IUserRepository Users = Substitute.For<IUserRepository>();
    protected readonly IMessageRepository Messages = Substitute.For<IMessageRepository>();
    protected readonly IRatingRepository Ratings = Substitute.For<IRatingRepository>();
    protected readonly IEscrowRepository Escrows = Substitute.For<IEscrowRepository>();
    protected readonly ITransactionAuditRepository Audit = Substitute.For<ITransactionAuditRepository>();
    protected readonly IListingReportRepository Reports = Substitute.For<IListingReportRepository>();
    protected readonly IRateLimitRepository Limits = Substitute.For<IRateLimitRepository>();
    protected readonly TestLambdaContext Context = new();

    protected readonly Dictionary<string, UserDto> UserRows = new();
    protected readonly List<Dictionary<string, object>> Conversation = new();

    /// <summary>The (conversation, user) writer markers the server wrote.</summary>
    protected readonly HashSet<(string ConversationId, string UserId)> WriterMarkers = new();
    protected readonly List<ListingReportRow> WrittenReports = new();
    protected readonly List<Dictionary<string, object>> AuditRows = new();

    protected Dictionary<string, object>? CreatedOrder;
    protected Dictionary<string, object>? WrittenOrder;
    protected Dictionary<string, object>? StoredOrder;
    protected Dictionary<string, object>? CropRow;
    protected Dictionary<string, AttributeValue>? TripRow;

    protected LiteSyncTestBase()
    {
        SyncMeta.IdempotencyKeyExistsAsync(Arg.Any<string>()).Returns(false);

        AddUser(BuyerId, "buyer", "+251911000003", "Selam Traders");
        AddUser(OtherBuyerId, "buyer", "+251911000004", "Meron Alemu");
        AddUser(FarmerId, "farmer", FarmerPhone, "Abebe Kebede");
        AddUser(OtherFarmerId, "farmer", "+251911000005", "Mulu Tadesse");
        AddUser(TruckerId, "trucker", TruckerPhone, "Tadesse Worku");
        AddUser(OtherTruckerId, "trucker", "+251911000006", "Girma Bekele");
        Users.GetUserByIdAsync(Arg.Any<string>()).Returns(call => UserRows.GetValueOrDefault(call.Arg<string>()));
        Users.GetUserByIdAsync(Arg.Any<string>(), Arg.Any<bool>()).Returns(call => UserRows.GetValueOrDefault(call.ArgAt<string>(0)));

        CropRow = new Dictionary<string, object>
        {
            { "cropId", CropId }, { "listingId", CropId }, { "farmerId", FarmerId }, { "farmerName", "Abebe Kebede" },
            { "cropType", "teff" }, { "quantity", 10.0 }, { "pricePerKg", 45.5 }, { "status", "available" }, { "version", "1" }
        };
        Crops.GetByIdAsync(CropId).Returns(_ => CropRow);
        TripRow = new Dictionary<string, AttributeValue>
        {
            ["tripId"] = new() { S = TripId },
            ["truckerId"] = new() { S = TruckerId },
            ["status"] = new() { S = "open" }
        };
        Dynamo.QueryAsync(Arg.Any<QueryRequest>()).Returns(call => new QueryResponse
        {
            Items = call.Arg<QueryRequest>().TableName == TripsTable && TripRow != null
                ? new List<Dictionary<string, AttributeValue>> { TripRow }
                : new List<Dictionary<string, AttributeValue>>()
        });

        Orders.CreateAsync(Arg.Any<string>(), Arg.Do<Dictionary<string, object>>(d => CreatedOrder = d))
            .Returns(call => AuthResult<Dictionary<string, object>>.Success(new Dictionary<string, object>
            {
                { "orderId", call.ArgAt<string>(0) }, { "status", "created" }, { "version", "1" }
            }));
        Orders.GetByIdAsync(OrderId).Returns(_ => StoredOrder);
        Orders.GetByIdAsync(OrderId, Arg.Any<bool>()).Returns(_ => StoredOrder);
        Orders.UpdateAsync(OrderId, Arg.Do<Dictionary<string, object>>(d => WrittenOrder = d), Arg.Any<int>())
            .Returns(call =>
            {
                var row = new Dictionary<string, object>(StoredOrder!);
                foreach (var (key, value) in call.ArgAt<Dictionary<string, object>>(1))
                {
                    row[key] = value is JsonElement json ? json.ToString() : value;
                }

                row["version"] = (call.ArgAt<int>(2) + 1).ToString();
                return AuthResult<Dictionary<string, object>>.Success(row);
            });
        Orders.QueryOrdersAsync(
                Arg.Any<string?>(), Arg.Any<string?>(), Arg.Any<string?>(), Arg.Any<string?>(),
                Arg.Any<string?>(), Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>())
            .Returns((new List<Dictionary<string, object>>(), (Dictionary<string, AttributeValue>?)null));
        Orders.QueryByListingAsync(Arg.Any<string>()).Returns(new List<Dictionary<string, object>>());

        Messages.CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>())
            .Returns(call => AuthResult<Dictionary<string, object>>.Success(
                new Dictionary<string, object> { { "messageId", call.ArgAt<string>(0) }, { "version", "1" } }));
        Messages.GetByIdAsync(Arg.Any<string>()).Returns((Dictionary<string, object>?)null);
        Messages.QueryByConversationAsync(Arg.Any<string>(), Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>())
            .Returns(call => (
                Conversation.Where(m => m["conversationId"].ToString() == call.ArgAt<string>(0)).ToList(),
                (Dictionary<string, AttributeValue>?)null));
        // As the repository: the marker first, else the thread as its index sorts it (by the
        // senders' createdAt), a bounded number of rows, marked when a message is found.
        Messages.MarkConversationWriterAsync(Arg.Any<string>(), Arg.Any<string>())
            .Returns(call =>
            {
                WriterMarkers.Add((call.ArgAt<string>(0), call.ArgAt<string>(1)));
                return Task.CompletedTask;
            });
        Messages.HasWrittenInConversationAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<int>())
            .Returns(call =>
            {
                var key = (call.ArgAt<string>(0), call.ArgAt<string>(1));
                if (WriterMarkers.Contains(key))
                {
                    return true;
                }

                var found = Conversation
                    .Where(m => m["conversationId"].ToString() == key.Item1)
                    .OrderBy(m => m["createdAt"].ToString(), StringComparer.Ordinal)
                    .Take(call.ArgAt<int>(2))
                    .Any(m => m["senderId"].ToString() == key.Item2);
                if (found)
                {
                    WriterMarkers.Add(key);
                }

                return found;
            });
        Messages.HasRecentMessageFromAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<int>())
            .Returns(call => Conversation.Any(m => m["recipientId"].ToString() == call.ArgAt<string>(0)
                                                   && m["senderId"].ToString() == call.ArgAt<string>(1)));

        Ratings.CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>())
            .Returns(call => AuthResult<Dictionary<string, object>>.Success(
                new Dictionary<string, object> { { "ratingId", call.ArgAt<string>(0) }, { "version", "1" } }));

        Audit.AppendAsync(Arg.Do<Dictionary<string, object>>(row => AuditRows.Add(row))).Returns(Task.CompletedTask);

        Reports.ExistsAsync(Arg.Any<string>(), Arg.Any<string>()).Returns(false);
        Reports.TryCreateAsync(Arg.Do<ListingReportRow>(row => WrittenReports.Add(row))).Returns(true);

        Limits.IncrementAsync(Arg.Any<string>(), Arg.Any<int>()).Returns(1);
        Limits.GetAsync(Arg.Any<string>()).Returns((RateLimitEntry?)null);
    }

    protected UserDto AddUser(string id, string role, string phone, string name, params string[] blocked)
    {
        var user = new UserDto
        {
            UserId = id,
            PhoneNumber = phone,
            DisplayName = name,
            Role = role,
            Woreda = "Adama",
            IsPhoneVerified = true,
            BlockedUserIds = blocked.ToList(),
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1
        };
        UserRows[id] = user;
        return user;
    }

    /// <summary>Puts <paramref name="blocked"/> on <paramref name="userId"/>'s block list.</summary>
    protected void Blocks(string userId, params string[] blocked)
        => UserRows[userId] = UserRows[userId] with { BlockedUserIds = blocked.ToList() };

    /// <summary>The stored request between buyer-1 and farmer-1.</summary>
    protected Dictionary<string, object> RequestIn(string status, Action<Dictionary<string, object>>? with = null)
    {
        var order = new Dictionary<string, object>
        {
            { "orderId", OrderId }, { "listingId", CropId }, { "createdAt", "2026-12-18T08:00:00Z" },
            { "buyerId", BuyerId }, { "farmerId", FarmerId },
            { "buyerName", "Selam Traders" }, { "farmerName", "Abebe Kebede" },
            { "cropType", "teff" }, { "quantity", 50.0 }, { "pricePerUnit", 45.5 },
            { "cropCost", 2275.0 }, { "commissionRate", 0.0 }, { "commissionAmount", 0.0 }, { "orderTotal", 2275.0 },
            { "status", status }, { "version", "2" }
        };
        with?.Invoke(order);
        StoredOrder = order;
        return order;
    }

    /// <summary>
    /// A message already stored in a conversation, with no writer marker (a thread from before the
    /// markers). <paramref name="createdAt"/> is the sender's phone clock.
    /// </summary>
    protected void Stored(
        string contextType, string contextId, string senderId, string recipientId, string messageId = "msg-0",
        string createdAt = "2026-12-19T10:00:00Z")
        => Conversation.Add(new Dictionary<string, object>
        {
            { "messageId", messageId }, { "conversationId", ConversationId(contextType, contextId, senderId, recipientId) },
            { "senderId", senderId }, { "recipientId", recipientId }, { "createdAt", createdAt }
        });

    protected static string ConversationId(string contextType, string contextId, string a, string b)
    {
        var ids = new[] { a, b };
        Array.Sort(ids, StringComparer.Ordinal);
        return $"{contextType}:{contextId}:{ids[0]}:{ids[1]}";
    }

    /// <summary>The <c>reputationPenalties</c> flag of the function (the restriction gates); off unless a test sets it.</summary>
    protected bool ReputationGates;

    /// <summary>Restricts <paramref name="userId"/> (a reputation restriction with no end date yet).</summary>
    protected void Restricted(string userId)
        => UserRows[userId] = UserRows[userId] with
        {
            Reputation = new ReputationSnapshot { HasRestriction = true, RestrictionSince = Now.AddDays(-1) }
        };

    /// <summary>The fraud service of the function; null (no risk gate) unless a test sets it.</summary>
    protected IFraudDetectionService? Fraud;

    protected SyncFunction Build(bool paymentsEnabled = false) =>
        new(SyncMeta, Crops, Dynamo, TripsTable, DeliveriesTable, fraudService: Fraud,
            userRepo: Users, orderRepo: Orders, escrowRepo: Escrows, ratingRepo: Ratings,
            transactionAuditRepo: Audit, messageRepo: Messages)
        {
            PaymentsEnabled = paymentsEnabled,
            ListingReportRepo = Reports,
            ReportRateLimits = Limits,
            ReportClock = () => Now,
            ReputationGatesEnabled = ReputationGates
        };

    protected static SyncOperationRequest Op(
        string entityType, string entityId, string action, Dictionary<string, object>? data, string caller = BuyerId) => new()
        {
            OperationId = $"op-{entityType}-{action}",
            IdempotencyKey = $"{caller}:{entityType}:{entityId}:{action}:{Guid.NewGuid():N}",
            EntityType = entityType,
            EntityId = entityId,
            Action = action,
            Data = data,
            Timestamp = "2026-12-20T09:30:00Z"
        };

    protected static SyncOperationRequest MessageOp(
        string contextType, string contextId, string senderId, string recipientId,
        string body = "Selam, is this still available?", string messageId = "msg-1",
        string createdAt = "2026-12-20T09:30:00Z")
        => Op("message", messageId, "create", new Dictionary<string, object>
        {
            { "messageId", messageId },
            { "conversationId", ConversationId(contextType, contextId, senderId, recipientId) },
            { "contextType", contextType },
            { "contextId", contextId },
            { "senderId", senderId },
            { "recipientId", recipientId },
            { "body", body },
            { "createdAt", createdAt }
        }, senderId);

    protected static SyncOperationRequest OrderUpdate(string caller, Dictionary<string, object> data)
    {
        data.TryAdd("version", 2);
        return Op("order", OrderId, "update", data, caller);
    }

    protected static APIGatewayProxyRequest SyncRequestOf(string caller, string role, SyncOperationRequest operation) => new()
    {
        HttpMethod = "POST",
        Path = "/sync",
        Body = JsonSerializer.Serialize(new SyncRequest
        {
            SyncBatchId = "batch-wc-281",
            ClientId = "device-001",
            Operations = new List<SyncOperationRequest> { operation }
        }, SerializerOptions),
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = new APIGatewayCustomAuthorizerContext { { "userId", caller }, { "custom:role", role } }
        }
    };

    protected async Task<JsonElement> RunAsync(
        string caller, string role, SyncOperationRequest operation, SyncFunction? function = null)
    {
        var response = await (function ?? Build()).FunctionHandler(SyncRequestOf(caller, role, operation), Context);
        response.StatusCode.Should().Be(200, response.Body);
        return JsonDocument.Parse(response.Body).RootElement.GetProperty("results")[0].Clone();
    }

    /// <summary>Puts <paramref name="userId"/> at the CRITICAL risk tier (a computed score).</summary>
    protected void HeldForReview(string userId)
    {
        Fraud ??= Substitute.For<IFraudDetectionService>();
        Fraud.GetUserRiskScoreAsync(Arg.Any<string>()).Returns(RiskScoreResult.Unscored(RiskScoreSource.Computed));
        Fraud.GetUserRiskScoreAsync(userId).Returns(new RiskScoreResult
        {
            Score = 100,
            EnforcementScore = 100,
            Tier = RiskTier.Critical,
            Source = RiskScoreSource.Computed
        });
    }

    protected static string StatusOf(JsonElement result) => result.GetProperty("status").GetString()!;

    protected static string MessageOf(JsonElement result)
        => result.TryGetProperty("message", out var message) ? message.GetString() ?? "" : "";

    protected Task NoMessageStored()
        => Messages.DidNotReceive().CreateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>());

    protected Task NoOrderWritten()
        => Orders.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
}
