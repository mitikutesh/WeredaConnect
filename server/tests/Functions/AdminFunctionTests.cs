using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// CHAIN-01 regression tests for the admin change_role action: an admin must not be able
/// to assign an arbitrary role string (notably "admin", which EscrowService trusts for
/// fund release). Only the three marketplace roles are assignable.
/// </summary>
public class AdminFunctionTests
{
    private const string UsersTable = "users-test";

    private readonly IAmazonDynamoDB _dynamoDb = Substitute.For<IAmazonDynamoDB>();
    private readonly AdminFunction _function;
    private readonly TestLambdaContext _context = new();

    public AdminFunctionTests()
    {
        _dynamoDb.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new UpdateItemResponse());
        _function = new AdminFunction(_dynamoDb, UsersTable);
    }

    private static APIGatewayProxyRequest ChangeRoleRequest(string userId, string newRole)
    {
        // IsAdmin() accepts a "role"/"custom:role" authorizer claim equal to "admin".
        var authorizer = new APIGatewayCustomAuthorizerContext
        {
            { "sub", "admin-1" },
            { "role", "admin" },
        };

        return new APIGatewayProxyRequest
        {
            HttpMethod = "POST",
            Path = $"/admin/users/{userId}/action",
            Body = JsonSerializer.Serialize(new { action = "change_role", newRole }),
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };
    }

    [Fact]
    public async Task ChangeRole_ToAdmin_IsRejected400_AndDoesNotWrite()
    {
        var response = await _function.FunctionHandler(
            ChangeRoleRequest("user-1", "admin"), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_011");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(
            Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ChangeRole_ToInvalidString_IsRejected400_AndDoesNotWrite()
    {
        var response = await _function.FunctionHandler(
            ChangeRoleRequest("user-1", "superuser"), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_011");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(
            Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ChangeRole_ToValidRole_Succeeds_AndStoresLowercaseRole()
    {
        var response = await _function.FunctionHandler(
            ChangeRoleRequest("user-1", "trucker"), _context);

        response.StatusCode.Should().Be(200);
        await _dynamoDb.Received(1).UpdateItemAsync(
            Arg.Is<UpdateItemRequest>(r =>
                r.TableName == UsersTable
                && r.ExpressionAttributeValues[":newRole"].S == "trucker"),
            Arg.Any<CancellationToken>());
    }

    // FUP-196: with the ratings table, the role write is the rebuild's transaction (role and rating together).
    [Fact]
    public async Task ChangeRole_WithTheRatingsTable_WritesTheRoleWithTheRebuiltRating()
    {
        _dynamoDb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse
            {
                Item = new Dictionary<string, AttributeValue>
                {
                    ["userId"] = new() { S = "user-1" },
                    ["role"] = new() { S = "farmer" },
                    ["ratingCount"] = new() { N = "1" }
                }
            });
        _dynamoDb.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse
            {
                Items = new List<Dictionary<string, AttributeValue>>
                {
                    new()
                    {
                        ["ratingId"] = new() { S = "o1:user-1" },
                        ["stars"] = new() { N = "5" },
                        ["rateeRole"] = new() { S = "farmer" },
                        ["inAggregate"] = new() { BOOL = true, IsBOOLSet = true }
                    }
                }
            });
        TransactWriteItemsRequest? write = null;
        _dynamoDb.TransactWriteItemsAsync(Arg.Do<TransactWriteItemsRequest>(r => write = r), Arg.Any<CancellationToken>())
            .Returns(new TransactWriteItemsResponse());
        var fn = new AdminFunction(_dynamoDb, UsersTable) { RatingsTable = "ratings-test" };

        var response = await fn.FunctionHandler(ChangeRoleRequest("user-1", "Trucker"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        await _dynamoDb.DidNotReceive().UpdateItemAsync(
            Arg.Is<UpdateItemRequest>(r => r.TableName == UsersTable), Arg.Any<CancellationToken>());
        var user = write!.TransactItems.Single(i => i.Update.TableName == UsersTable).Update;
        user.ExpressionAttributeValues[":newRole"].S.Should().Be("trucker", "the canonical lowercase role");
        user.ExpressionAttributeValues[":count"].N.Should().Be("0", "no rating was received as a trucker");
        write.TransactItems.Single(i => i.Update.TableName == "ratings-test").Update
            .ExpressionAttributeValues[":ia"].BOOL.Should().BeFalse();
    }

    // More than one transaction of flips and the later ones keep losing: the role change stands (it answers
    // 200 and goes on to Cognito and the audit) and the flags left are logged.
    [Fact]
    public async Task ChangeRole_WithTheRatingsTable_FlagsLeft_StillChanges_AndLogsThem()
    {
        _dynamoDb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse
            {
                Item = new Dictionary<string, AttributeValue>
                {
                    ["userId"] = new() { S = "user-1" },
                    ["role"] = new() { S = "farmer" },
                    ["ratingCount"] = new() { N = "101" }
                }
            });
        _dynamoDb.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse
            {
                Items = Enumerable.Range(0, RatingRoleRebuild.RatingsPerTransaction + 2)
                    .Select(i => new Dictionary<string, AttributeValue>
                    {
                        ["ratingId"] = new() { S = $"o{i}:user-1" },
                        ["stars"] = new() { N = "4" },
                        ["rateeRole"] = new() { S = "farmer" },
                        ["inAggregate"] = new() { BOOL = true, IsBOOLSet = true }
                    })
                    .ToList()
            });
        var writes = 0;
        _dynamoDb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .Returns(_ => writes++ == 0
                ? Task.FromResult(new TransactWriteItemsResponse())
                : throw new TransactionCanceledException("conflict"));
        var waits = 0;
        var fn = new AdminFunction(_dynamoDb, UsersTable)
        {
            RatingsTable = "ratings-test",
            RoleRebuildDelayOverride = _ =>
            {
                waits++;
                return Task.CompletedTask;
            }
        };

        var response = await fn.FunctionHandler(ChangeRoleRequest("user-1", "trucker"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        ((TestLambdaLogger)_context.Logger).Buffer.ToString().Should().Contain(RatingRoleRebuild.FlagsLeftToken);
        waits.Should().Be(RatingRoleRebuild.MaxAttempts - 1, "the injected wait, never a real sleep");
    }

    [Fact]
    public async Task ChangeRole_WithTheRatingsTable_NoUsersRow_Is404()
    {
        _dynamoDb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>()).Returns(new GetItemResponse());
        var fn = new AdminFunction(_dynamoDb, UsersTable) { RatingsTable = "ratings-test" };

        var response = await fn.FunctionHandler(ChangeRoleRequest("user-1", "buyer"), _context);

        response.StatusCode.Should().Be(404);
        response.Body.Should().Contain("ADMIN_007");
        await _dynamoDb.DidNotReceive().TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ChangeRole_WithTheRatingsTable_ToAdmin_IsStillRejected400_AndReadsNothing()
    {
        var fn = new AdminFunction(_dynamoDb, UsersTable) { RatingsTable = "ratings-test" };

        var response = await fn.FunctionHandler(ChangeRoleRequest("user-1", "admin"), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_011");
        await _dynamoDb.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>());
    }

    // ──────────────────────────────────────────────
    // Transaction monitor (GET /admin/transactions[/{orderId}])
    // ──────────────────────────────────────────────

    private const string OrdersTable = "orders-test";
    private const string EscrowsTable = "escrows-test";
    private const string DeliveriesTable = "deliveries-test";
    private const string AuditTable = "escrow-audit-test";
    private const string TxAuditTable = "transaction-audit-test";
    private const string IdempotencyTable = "escrow-idempotency-test";

    private static AttributeValue S(string v) => new() { S = v };
    private static AttributeValue Num(string v) => new() { N = v };

    private static APIGatewayProxyRequest AdminGet(string path)
    {
        var authorizer = new APIGatewayCustomAuthorizerContext
        {
            { "sub", "admin-1" },
            { "role", "admin" },
        };
        return new APIGatewayProxyRequest
        {
            HttpMethod = "GET",
            Path = path,
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };
    }

    private static APIGatewayProxyRequest AdminGetWithQuery(string path, Dictionary<string, string> query)
    {
        var request = AdminGet(path);
        request.QueryStringParameters = query;
        return request;
    }

    [Fact]
    public async Task GetEscrow_AHeldEscrow_CarriesTheAdminOnlyHoldFields()
    {
        // FRD-03: the admin sees why and from what the sweep held it; party reads never carry these.
        var db = Substitute.For<IAmazonDynamoDB>();
        db.QueryAsync(Arg.Is<QueryRequest>(r => r.TableName == EscrowsTable), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse
            {
                Items = new List<Dictionary<string, AttributeValue>>
                {
                    new()
                    {
                        ["escrowId"] = S("escrow-order-ord-9"), ["createdAt"] = S("2026-10-01T10:00:00Z"),
                        ["updatedAt"] = S("2026-10-20T10:00:00Z"), ["expiresAt"] = S("2026-10-08T10:00:00Z"),
                        ["status"] = S("held"), ["buyerId"] = S("buyer-1"), ["farmerId"] = S("farmer-1"),
                        ["deliveryId"] = S("del-9"), ["currency"] = S("ETB"),
                        ["holdReason"] = S("account_suspended"), ["heldAt"] = S("2026-10-20T10:00:00Z"),
                        ["heldBy"] = S("system"), ["heldFromStatus"] = S("escrowed"), ["heldFor"] = S("release")
                    }
                }
            });
        db.BatchGetItemAsync(Arg.Any<BatchGetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new BatchGetItemResponse
            {
                Responses = new Dictionary<string, List<Dictionary<string, AttributeValue>>>(),
                UnprocessedKeys = new Dictionary<string, KeysAndAttributes>(),
            });

        var response = await TransactionFunction(db).FunctionHandler(AdminGet("/admin/escrows/escrow-order-ord-9"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"status\":\"held\"")
            .And.Contain("\"holdReason\":\"account_suspended\"")
            .And.Contain("\"heldAt\":\"2026-10-20T10:00:00Z\"")
            .And.Contain("\"heldBy\":\"system\"")
            .And.Contain("\"heldFromStatus\":\"escrowed\"")
            .And.Contain("\"heldFor\":\"release\"");
    }

    private AdminFunction TransactionFunction(IAmazonDynamoDB db) =>
        new(db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable);

    [Fact]
    public async Task ListTransactions_ReturnsOrders_WithDerivedStage()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        db.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>())
            .Returns(new ScanResponse
            {
                Items = new List<Dictionary<string, AttributeValue>>
                {
                    new()
                    {
                        ["orderId"] = S("order-1"),
                        ["buyerId"] = S("buyer-1"),
                        ["buyerName"] = S("Almaz"),
                        ["farmerId"] = S("farmer-1"),
                        ["farmerName"] = S("Bekele"),
                        ["cropType"] = S("teff"),
                        ["quantity"] = Num("100"),
                        ["orderTotal"] = Num("5000"),
                        ["status"] = S("in_transit"),
                        ["createdAt"] = S("2026-07-01T00:00:00Z"),
                        ["updatedAt"] = S("2026-07-02T00:00:00Z"),
                    },
                },
                LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
            });

        var response = await TransactionFunction(db)
            .FunctionHandler(AdminGet("/admin/transactions"), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("order-1");
        response.Body.Should().Contain("Almaz");
        // in_transit collapses to the "in_progress" lifecycle stage.
        response.Body.Should().Contain("\"stage\":\"in_progress\"");
    }

    [Fact]
    public async Task GetTransaction_OrderMissing_Returns404()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse
            {
                Items = new List<Dictionary<string, AttributeValue>>(),
                LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
            });

        var response = await TransactionFunction(db)
            .FunctionHandler(AdminGet("/admin/transactions/order-x"), _context);

        response.StatusCode.Should().Be(404);
        response.Body.Should().Contain("ADMIN_012");
    }

    [Fact]
    public async Task GetTransaction_StitchesOrderEscrowDeliveryAndOrdersTimeline()
    {
        var db = Substitute.For<IAmazonDynamoDB>();

        var orderItem = new Dictionary<string, AttributeValue>
        {
            ["orderId"] = S("order-1"),
            ["buyerId"] = S("buyer-1"),
            ["buyerName"] = S("Almaz"),
            ["farmerId"] = S("farmer-1"),
            ["farmerName"] = S("Bekele"),
            ["cropType"] = S("teff"),
            ["quantity"] = Num("100"),
            ["orderTotal"] = Num("5000"),
            ["status"] = S("settled"),
            ["createdAt"] = S("2026-07-01T08:00:00Z"),
            ["updatedAt"] = S("2026-07-05T00:00:00Z"),
            ["paymentVerifiedAt"] = S("2026-07-01T09:00:00Z"),
        };
        var escrowItem = new Dictionary<string, AttributeValue>
        {
            ["escrowId"] = S("escrow-1"),
            ["deliveryId"] = S("delivery-1"),
            ["orderId"] = S("order-1"),
            ["buyerId"] = S("buyer-1"),
            ["farmerId"] = S("farmer-1"),
            ["amount"] = Num("5000"),
            ["status"] = S("completed"),
            ["createdAt"] = S("2026-07-01T09:05:00Z"),
            ["updatedAt"] = S("2026-07-05T00:00:00Z"),
        };
        var deliveryItem = new Dictionary<string, AttributeValue>
        {
            ["deliveryId"] = S("delivery-1"),
            ["tripId"] = S("trip-1"),
            ["listingId"] = S("listing-1"),
            ["farmerId"] = S("farmer-1"),
            ["farmerName"] = S("Bekele"),
            ["truckerId"] = S("trucker-1"),
            ["truckerName"] = S("Chala"),
            ["buyerId"] = S("buyer-1"),
            ["buyerName"] = S("Almaz"),
            ["qrToken"] = S("qr"),
            ["status"] = S("delivered"),
            ["pickedUpAt"] = S("2026-07-02T10:00:00Z"),
            ["confirmedAt"] = S("2026-07-03T14:00:00Z"),
            ["createdAt"] = S("2026-07-01T09:10:00Z"),
            ["updatedAt"] = S("2026-07-03T14:00:00Z"),
            ["version"] = Num("3"),
        };
        var auditItem = new Dictionary<string, AttributeValue>
        {
            ["auditId"] = S("audit-1"),
            ["escrowId"] = S("escrow-1"),
            ["action"] = S("release"),
            ["fromState"] = S("escrowed"),
            ["toState"] = S("released"),
            ["actor"] = S("system"),
            ["timestamp"] = S("2026-07-03T14:05:00Z"),
        };

        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(ci =>
            {
                var req = ci.Arg<QueryRequest>();
                List<Dictionary<string, AttributeValue>> items =
                    req.IndexName == "OrderIndex" ? new() { escrowItem }
                    : req.TableName == OrdersTable ? new() { orderItem }
                    : req.TableName == DeliveriesTable ? new() { deliveryItem }
                    : req.TableName == AuditTable ? new() { auditItem }
                    : new();
                return new QueryResponse
                {
                    Items = items,
                    LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
                };
            });

        // Name enrichment hits BatchGetItem; order already carries names, so return nothing.
        db.BatchGetItemAsync(Arg.Any<BatchGetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new BatchGetItemResponse
            {
                Responses = new Dictionary<string, List<Dictionary<string, AttributeValue>>>(),
                UnprocessedKeys = new Dictionary<string, KeysAndAttributes>(),
            });

        var response = await TransactionFunction(db)
            .FunctionHandler(AdminGet("/admin/transactions/order-1"), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("escrow-1");
        response.Body.Should().Contain("delivery-1");
        response.Body.Should().Contain("Chala"); // trucker joined from delivery
        response.Body.Should().Contain("order_created");
        response.Body.Should().Contain("picked_up");
        response.Body.Should().Contain("\"action\":\"release\""); // escrow audit event
        // Timeline is chronological: order_created (08:00) precedes the release (14:05).
        response.Body.IndexOf("order_created", StringComparison.Ordinal)
            .Should().BeLessThan(response.Body.IndexOf("\"action\":\"release\"", StringComparison.Ordinal));
    }

    [Fact]
    public async Task GetTransaction_UsesUnifiedAuditEvents_WhenPresent()
    {
        var db = Substitute.For<IAmazonDynamoDB>();

        var orderItem = new Dictionary<string, AttributeValue>
        {
            ["orderId"] = S("order-1"),
            ["buyerId"] = S("buyer-1"),
            ["buyerName"] = S("Almaz"),
            ["farmerId"] = S("farmer-1"),
            ["farmerName"] = S("Bekele"),
            ["cropType"] = S("teff"),
            ["quantity"] = Num("100"),
            ["orderTotal"] = Num("5000"),
            ["status"] = S("accepted"),
            ["createdAt"] = S("2026-07-01T08:00:00Z"),
            ["updatedAt"] = S("2026-07-01T09:00:00Z"),
        };
        // A real unified audit event carrying who + where (ipAddress).
        var unifiedEvent = new Dictionary<string, AttributeValue>
        {
            ["auditId"] = S("txaudit-1"),
            ["transactionId"] = S("order-1"),
            ["entityType"] = S("order"),
            ["entityId"] = S("order-1"),
            ["action"] = S("farmer_responded"),
            ["fromState"] = S("funded"),
            ["toState"] = S("accepted"),
            ["actor"] = S("farmer-1"),
            ["ipAddress"] = S("203.0.113.7"),
            ["timestamp"] = S("2026-07-01T09:00:00Z"),
        };

        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(ci =>
            {
                var req = ci.Arg<QueryRequest>();
                List<Dictionary<string, AttributeValue>> items =
                    req.IndexName == "OrderIndex" ? new() // no escrow yet
                    : req.TableName == OrdersTable ? new() { orderItem }
                    : req.TableName == TxAuditTable ? new() { unifiedEvent }
                    : new();
                return new QueryResponse
                {
                    Items = items,
                    LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
                };
            });

        var fn = new AdminFunction(
            db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable);
        var response = await fn.FunctionHandler(AdminGet("/admin/transactions/order-1"), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("farmer_responded");   // from the unified event
        response.Body.Should().Contain("203.0.113.7");         // the audit "where"
        // Unified order events supersede the synthesised reconstruction — the
        // fallback "order_created" is NOT added when unified order events exist.
        response.Body.Should().NotContain("order_created");
    }

    [Fact]
    public async Task ListTransactions_Search_FindsMatchBeyondFirstScanPage()
    {
        // Regression for the "search silently misses matches" bug: DynamoDB applies
        // a filter per page, so the handler must page through — not stop at page 1.
        var db = Substitute.For<IAmazonDynamoDB>();

        var page1 = new ScanResponse
        {
            Items = new List<Dictionary<string, AttributeValue>>(), // no matches this page
            ScannedCount = 1,
            LastEvaluatedKey = new Dictionary<string, AttributeValue>
            {
                ["orderId"] = S("order-a"), // non-empty → a second page exists
            },
        };
        var page2 = new ScanResponse
        {
            Items = new List<Dictionary<string, AttributeValue>>
            {
                new()
                {
                    ["orderId"] = S("order-z"),
                    ["buyerId"] = S("buyer-z"),
                    ["buyerName"] = S("Zewde"),
                    ["farmerId"] = S("farmer-1"),
                    ["cropType"] = S("maize"),
                    ["status"] = S("delivered"),
                    ["createdAt"] = S("2026-07-02T00:00:00Z"),
                    ["updatedAt"] = S("2026-07-02T00:00:00Z"),
                },
            },
            ScannedCount = 1,
            LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
        };

        db.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>())
            .Returns(page1, page2);

        var request = AdminGet("/admin/transactions");
        request.QueryStringParameters = new Dictionary<string, string> { ["search"] = "Zewde" };
        var response = await TransactionFunction(db).FunctionHandler(request, _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("order-z"); // found on page 2, not dropped
        response.Body.Should().Contain("Zewde");
    }

    [Fact]
    public async Task ListTransactions_ByStatus_ReadsThatPartitionOfTheOrderStatusIndex_NewestFirst_AndNeverScans()
    {
        // FUP-80: a status is one partition of StatusCreatedAtIndex, not a Scan of every order; search stays a filter.
        var db = Substitute.For<IAmazonDynamoDB>();
        var queries = new List<QueryRequest>();
        // The handler reuses one request across pages, so each page's start key is copied when it is sent.
        var startKeys = new List<string?>();
        Dictionary<string, AttributeValue> Order(string orderId, string createdAt) => new()
        {
            ["orderId"] = S(orderId),
            ["buyerId"] = S("buyer-1"),
            ["buyerName"] = S("Almaz"),
            ["farmerId"] = S("farmer-1"),
            ["cropType"] = S("teff"),
            ["status"] = S("funded"),
            ["createdAt"] = S(createdAt),
            ["updatedAt"] = S(createdAt),
        };
        db.QueryAsync(
                Arg.Do<QueryRequest>(q =>
                {
                    queries.Add(q);
                    startKeys.Add(q.ExclusiveStartKey is { Count: > 0 } key ? key["orderId"].S : null);
                }),
                Arg.Any<CancellationToken>())
            .Returns(
                new QueryResponse
                {
                    Items = [Order("order-2", "2026-07-02T00:00:00Z")],
                    ScannedCount = 1,
                    LastEvaluatedKey = new Dictionary<string, AttributeValue>
                    {
                        ["orderId"] = S("order-2"),
                        ["createdAt"] = S("2026-07-02T00:00:00Z"),
                        ["status"] = S("funded"),
                    },
                },
                new QueryResponse
                {
                    Items = [Order("order-1", "2026-07-01T00:00:00Z")],
                    ScannedCount = 1,
                    LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
                });

        var response = await TransactionFunction(db).FunctionHandler(
            AdminGetWithQuery("/admin/transactions", new() { ["status"] = "funded", ["search"] = "Almaz" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        await db.DidNotReceive().ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>());
        queries.Should().HaveCount(2).And.OnlyContain(q =>
            q.TableName == OrdersTable && q.IndexName == "StatusCreatedAtIndex"
            && q.KeyConditionExpression == "#status = :status"
            && q.ExpressionAttributeValues[":status"].S == "funded"
            && q.ScanIndexForward == false
            && q.FilterExpression.Contains("contains(#buyerName, :search)"));
        startKeys.Should().Equal(null, "order-2");
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("transactions").EnumerateArray().Select(t => t.GetProperty("orderId").GetString())
            .Should().Equal("order-2", "order-1");
        body.GetProperty("total").GetInt32().Should().Be(2);
    }

    [Fact]
    public async Task GetTransaction_SynthesisesOrderLeg_WhenOnlyDeliveryHasUnifiedEvents()
    {
        // Per-entity gating (M2): a transaction that straddles the Phase-2 deploy —
        // unified events for the delivery leg but none for the order leg — must still
        // synthesise the order history rather than dropping it.
        var db = Substitute.For<IAmazonDynamoDB>();

        var orderItem = new Dictionary<string, AttributeValue>
        {
            ["orderId"] = S("order-1"),
            ["buyerId"] = S("buyer-1"),
            ["buyerName"] = S("Almaz"),
            ["farmerId"] = S("farmer-1"),
            ["cropType"] = S("teff"),
            ["quantity"] = Num("100"),
            ["orderTotal"] = Num("5000"),
            ["status"] = S("in_transit"),
            ["createdAt"] = S("2026-07-01T08:00:00Z"),
            ["updatedAt"] = S("2026-07-02T10:00:00Z"),
        };
        var deliveryItem = new Dictionary<string, AttributeValue>
        {
            ["deliveryId"] = S("delivery-1"),
            ["tripId"] = S("trip-1"),
            ["listingId"] = S("listing-1"),
            ["farmerId"] = S("farmer-1"),
            ["truckerId"] = S("trucker-1"),
            ["truckerName"] = S("Chala"),
            ["truckerPhone"] = S("+251922000001"),
            ["buyerId"] = S("buyer-1"),
            ["qrToken"] = S("qr"),
            ["status"] = S("inTransit"),
            ["pickedUpAt"] = S("2026-07-02T10:00:00Z"),
            ["createdAt"] = S("2026-07-01T09:10:00Z"),
            ["updatedAt"] = S("2026-07-02T10:00:00Z"),
            ["version"] = Num("2"),
        };
        // Only a delivery unified event (surfaces the deliveryId too — no escrow).
        var deliveryEvent = new Dictionary<string, AttributeValue>
        {
            ["auditId"] = S("txaudit-1"),
            ["transactionId"] = S("order-1"),
            ["entityType"] = S("delivery"),
            ["entityId"] = S("delivery-1"),
            ["action"] = S("picked_up"),
            ["toState"] = S("pickedUp"),
            ["actor"] = S("trucker-1"),
            ["timestamp"] = S("2026-07-02T10:00:00Z"),
        };

        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(ci =>
            {
                var req = ci.Arg<QueryRequest>();
                List<Dictionary<string, AttributeValue>> items =
                    req.IndexName == "OrderIndex" ? new()               // no escrow
                    : req.IndexName == "EntityIndex" ? new()            // dedupe query
                    : req.TableName == OrdersTable ? new() { orderItem }
                    : req.TableName == DeliveriesTable ? new() { deliveryItem }
                    : req.TableName == TxAuditTable ? new() { deliveryEvent }
                    : new();
                return new QueryResponse
                {
                    Items = items,
                    LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
                };
            });

        var fn = new AdminFunction(
            db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable);
        var response = await fn.FunctionHandler(AdminGet("/admin/transactions/order-1"), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("picked_up");      // unified delivery event
        response.Body.Should().Contain("order_created");  // synthesised order leg survives
        response.Body.Should().Contain("delivery-1");     // delivery recovered without escrow
        response.Body.Should().Contain("251922000001");   // ESC-48: admins still see party phones
    }

    [Fact]
    public async Task AuditLog_ReturnsRecentUnifiedEntries()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        db.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>())
            .Returns(new ScanResponse
            {
                Items = new List<Dictionary<string, AttributeValue>>
                {
                    new()
                    {
                        ["auditId"] = S("txaudit-1"),
                        ["transactionId"] = S("order-1"),
                        ["entityType"] = S("order"),
                        ["entityId"] = S("order-1"),
                        ["action"] = S("order_created"),
                        ["actor"] = S("buyer-1"),
                        ["ipAddress"] = S("203.0.113.7"),
                        ["timestamp"] = S("2026-07-01T08:00:00Z"),
                    },
                },
                LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
            });

        var fn = new AdminFunction(
            db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable);
        var response = await fn.FunctionHandler(AdminGet("/admin/audit"), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("txaudit-1");
        response.Body.Should().Contain("order_created");
        response.Body.Should().Contain("203.0.113.7");
    }

    // Regression: role counts filtered on capitalized 'Farmer'/'Trucker'/'Buyer'
    // (stored lowercase) so every per-role count was 0. Pin the lowercase values.
    [Fact]
    public async Task DashboardStats_FiltersUserRoles_UsingLowercaseValues()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        var scans = new List<ScanRequest>();
        db.ScanAsync(Arg.Do<ScanRequest>(scans.Add), Arg.Any<CancellationToken>())
            .Returns(new ScanResponse
            {
                Count = 0,
                Items = new List<Dictionary<string, AttributeValue>>(),
                LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
            });
        // FRD-07: the held escrow count is a Query on the escrows status index.
        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Count = 0, LastEvaluatedKey = new Dictionary<string, AttributeValue>() });

        var fn = new AdminFunction(
            db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable);
        var response = await fn.FunctionHandler(AdminGet("/admin/dashboard/stats"), _context);

        response.StatusCode.Should().Be(200);
        var roleValues = scans
            .Where(s => s.TableName == UsersTable
                && s.ExpressionAttributeNames.TryGetValue("#field", out var f)
                && f == "role")
            .Select(s => s.ExpressionAttributeValues[":value"].S)
            .ToList();
        roleValues.Should().Contain(new[] { "farmer", "trucker", "buyer" });
        roleValues.Should().NotContain("Farmer");
        roleValues.Should().NotContain("Buyer");
    }

    // Regression: revenue analytics counted the transient 'released' state; the
    // terminal settled state is 'completed'. Pin the escrow status counted.
    [Fact]
    public async Task RevenueAnalytics_CountsCompletedEscrows_NotReleased()
    {
        var (fn, scans, reads) = CountingAdmin();

        var response = await fn.FunctionHandler(AdminGet("/admin/analytics/revenue"), _context);

        response.StatusCode.Should().Be(200);
        var escrowStatusValues = reads
            .Where(r => r.Table == EscrowsTable && r.Index == "StatusExpiresIndex")
            .Select(r => r.Status)
            .ToList();
        escrowStatusValues.Should().Contain("completed");
        escrowStatusValues.Should().NotContain("released");
        JsonDocument.Parse(response.Body).RootElement.GetProperty("transactionCount").GetInt32().Should().Be(5);
        StatusFilteredScans(scans).Should().BeEmpty();
    }

    // ──────────────────────────────────────────────
    // FUP-555: the status counts read one index partition each, never a Scan
    // ──────────────────────────────────────────────

    private const string CropsTable = "crops-test";

    /// <summary>One page of a status count Query, as it was sent (the request is reused across its pages).</summary>
    private sealed record CountRead(string Table, string? Index, string Status, Select? Select, bool Resumed);

    /// <summary>
    /// An admin function over mocked tables whose status partitions each answer two pages, 2 rows then 3, so a
    /// count that stops after the first page reads 2 instead of 5. Scans answer nothing.
    /// </summary>
    private static (AdminFunction Fn, List<ScanRequest> Scans, List<CountRead> Reads) CountingAdmin()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        var scans = new List<ScanRequest>();
        var reads = new List<CountRead>();
        db.ScanAsync(Arg.Do<ScanRequest>(scans.Add), Arg.Any<CancellationToken>())
            .Returns(new ScanResponse
            {
                Count = 0,
                Items = new List<Dictionary<string, AttributeValue>>(),
                LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
            });
        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(ci =>
            {
                var query = ci.ArgAt<QueryRequest>(0);
                var status = query.ExpressionAttributeValues.TryGetValue(":status", out var s) ? s.S : "";
                var resumed = query.ExclusiveStartKey is { Count: > 0 };
                reads.Add(new CountRead(query.TableName, query.IndexName, status, query.Select, resumed));
                return resumed
                    ? new QueryResponse { Count = 3, LastEvaluatedKey = new Dictionary<string, AttributeValue>() }
                    : new QueryResponse
                    {
                        Count = 2,
                        LastEvaluatedKey = new Dictionary<string, AttributeValue> { ["status"] = new() { S = status } }
                    };
            });

        var fn = new AdminFunction(
            db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable,
            cropsTable: CropsTable);
        return (fn, scans, reads);
    }

    /// <summary>The Scans of the escrows or crops tables filtered on a status: none should be left.</summary>
    private static List<ScanRequest> StatusFilteredScans(List<ScanRequest> scans) => scans
        .Where(s => (s.TableName == EscrowsTable || s.TableName == CropsTable)
            && !string.IsNullOrEmpty(s.FilterExpression))
        .ToList();

    /// <summary>The statuses counted on <paramref name="index"/> of <paramref name="table"/>, each with two pages.</summary>
    private static List<string> CountedStatuses(List<CountRead> reads, string table, string index)
    {
        var mine = reads.Where(r => r.Table == table && r.Index == index).ToList();
        mine.Should().OnlyContain(r => r.Select == Select.COUNT);
        var statuses = mine.Select(r => r.Status).Distinct().ToList();
        foreach (var status in statuses)
        {
            // Paged until LastEvaluatedKey is empty: the first page, then one resumed from its key.
            mine.Where(r => r.Status == status).Select(r => r.Resumed).Should().Equal(false, true);
        }

        return statuses;
    }

    [Fact]
    public async Task DashboardStats_EscrowAndListingCounts_QueryTheStatusIndexes_OverEveryPage()
    {
        var (fn, scans, reads) = CountingAdmin();

        var response = await fn.FunctionHandler(AdminGet("/admin/dashboard/stats"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("activeEscrows").GetInt32().Should().Be(5);
        body.GetProperty("disputedEscrows").GetInt32().Should().Be(5);
        body.GetProperty("activeListings").GetInt32().Should().Be(5);
        body.GetProperty("heldEscrows").GetInt32().Should().Be(5);
        CountedStatuses(reads, EscrowsTable, "StatusExpiresIndex")
            .Should().BeEquivalentTo("escrowed", "disputed", "held");
        CountedStatuses(reads, CropsTable, "StatusCreatedAtIndex").Should().Equal("available");
        StatusFilteredScans(scans).Should().BeEmpty();
        // The users counts by role have no index and stay filtered Scans.
        scans.Where(s => s.TableName == UsersTable && !string.IsNullOrEmpty(s.FilterExpression))
            .Should().HaveCount(3);
    }

    [Fact]
    public async Task ComplianceSummary_DisputeCounts_QueryTheEscrowStatusIndex()
    {
        var (fn, scans, reads) = CountingAdmin();

        var response = await fn.FunctionHandler(AdminGet("/admin/compliance/summary"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("disputesOpen").GetInt32().Should().Be(5);
        body.GetProperty("disputesResolved").GetInt32().Should().Be(5);
        CountedStatuses(reads, EscrowsTable, "StatusExpiresIndex")
            .Should().BeEquivalentTo("disputed", "dispute_resolved");
        StatusFilteredScans(scans).Should().BeEmpty();
        // faydaVerified has no index: the two users counts stay filtered Scans.
        scans.Where(s => s.TableName == UsersTable && !string.IsNullOrEmpty(s.FilterExpression))
            .Should().HaveCount(2);
    }

    [Fact]
    public async Task TransactionAnalytics_StatusCounts_QueryTheEscrowStatusIndex()
    {
        var (fn, scans, reads) = CountingAdmin();

        var response = await fn.FunctionHandler(AdminGet("/admin/analytics/transactions"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("completedTransactions").GetInt32().Should().Be(5);
        body.GetProperty("pendingTransactions").GetInt32().Should().Be(5);
        body.GetProperty("disputedTransactions").GetInt32().Should().Be(5);
        body.GetProperty("refundedTransactions").GetInt32().Should().Be(5);
        CountedStatuses(reads, EscrowsTable, "StatusExpiresIndex")
            .Should().BeEquivalentTo("completed", "escrowed", "disputed", "refunded");
        StatusFilteredScans(scans).Should().BeEmpty();
    }

    // ──────────────────────────────────────────────
    // Fraud signal review (POST /admin/fraud-signals/{id}/action)
    // ──────────────────────────────────────────────

    private const string FraudSignalsTable = "fraud-signals-test";

    private static APIGatewayProxyRequest FraudActionRequest(string signalId, string action)
    {
        var authorizer = new APIGatewayCustomAuthorizerContext
        {
            { "sub", "admin-1" },
            { "role", "admin" },
        };
        return new APIGatewayProxyRequest
        {
            HttpMethod = "POST",
            Path = $"/admin/fraud-signals/{signalId}/action",
            Body = JsonSerializer.Serialize(new { action }),
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };
    }

    [Fact]
    public async Task FraudAction_UpdatesByCompositeKey_AndSetsStatusReviewed()
    {
        var signalKey = "2026-07-11T10:00:00.0000000Z#PRICE_ANOMALY";
        var signalId = WeredaConnect.Server.Services.FraudDetectionService
            .BuildSignalId("farmer-1", signalKey);
        // FRD-05: the row is read first; a legacy signal row carries no recordType.
        _dynamoDb.GetItemAsync(Arg.Is<GetItemRequest>(r => r.TableName == FraudSignalsTable), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse
            {
                Item = new Dictionary<string, AttributeValue>
                {
                    { "userId", new AttributeValue { S = "farmer-1" } },
                    { "signalKey", new AttributeValue { S = signalKey } }
                }
            });
        var fn = new AdminFunction(_dynamoDb, UsersTable, FraudSignalsTable);

        var response = await fn.FunctionHandler(
            FraudActionRequest(signalId, "approve"), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("\"status\":\"reviewed\"");
        await _dynamoDb.Received(1).UpdateItemAsync(
            Arg.Is<UpdateItemRequest>(r =>
                r.TableName == FraudSignalsTable
                && r.Key["userId"].S == "farmer-1"
                && r.Key["signalKey"].S == signalKey
                && r.ExpressionAttributeValues[":status"].S == "reviewed"
                && r.ExpressionAttributeValues[":resolution"].S == "approve"
                // FRD-05: only a signal row (legacy rows carry no recordType) can be reviewed.
                && r.ConditionExpression == "attribute_exists(userId) AND (attribute_not_exists(#recordType) OR #recordType = :signalRecord)"
                && r.ExpressionAttributeValues[":signalRecord"].S == "signal"),
            Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task FraudAction_MalformedSignalId_Returns400_AndDoesNotWrite()
    {
        var fn = new AdminFunction(_dynamoDb, UsersTable, FraudSignalsTable);

        var response = await fn.FunctionHandler(
            FraudActionRequest("not-a-valid-id!!", "approve"), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_005");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(
            Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task FraudAction_UnknownSignal_Returns404()
    {
        var signalId = WeredaConnect.Server.Services.FraudDetectionService
            .BuildSignalId("farmer-1", "2026-07-11T10:00:00.0000000Z#GPS_ANOMALY");
        // FRD-05: the consistent read finds no row, so nothing is written (no suspension either).
        _dynamoDb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse());
        var fn = new AdminFunction(_dynamoDb, UsersTable, FraudSignalsTable);

        var response = await fn.FunctionHandler(
            FraudActionRequest(signalId, "reject"), _context);

        response.StatusCode.Should().Be(404);
        response.Body.Should().Contain("ADMIN_006");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    // ===== Account controls reach Cognito (suspend / unsuspend / change_role) =====

    private static APIGatewayProxyRequest UserActionRequest(string userId, object body)
    {
        var authorizer = new APIGatewayCustomAuthorizerContext
        {
            { "sub", "admin-1" },
            { "role", "admin" },
        };

        return new APIGatewayProxyRequest
        {
            HttpMethod = "POST",
            Path = $"/admin/users/{userId}/action",
            Body = JsonSerializer.Serialize(body),
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };
    }

    private ICognitoAuthService CognitoWithPhone(string phone, bool succeed = true)
    {
        var cognito = Substitute.For<ICognitoAuthService>();
        var outcome = succeed
            ? AuthResult<bool>.Success(true)
            : AuthResult<bool>.Failure(503, "AUTH_008", "Unavailable.");
        cognito.AdminDisableUserAsync(Arg.Any<string>()).Returns(outcome);
        cognito.AdminEnableUserAsync(Arg.Any<string>()).Returns(outcome);
        cognito.AdminGlobalSignOutAsync(Arg.Any<string>()).Returns(outcome);
        cognito.AdminSetRoleAsync(Arg.Any<string>(), Arg.Any<string>()).Returns(outcome);
        _dynamoDb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse
            {
                Item = new Dictionary<string, AttributeValue>
                {
                    { "phoneNumber", new AttributeValue { S = phone } }
                }
            });
        return cognito;
    }

    [Fact]
    public async Task Suspend_DisablesCognitoUserAndSignsOutEverywhere()
    {
        var cognito = CognitoWithPhone("+251911000001");
        var fn = new AdminFunction(_dynamoDb, UsersTable, cognitoAuth: cognito);

        var response = await fn.FunctionHandler(
            UserActionRequest("user-1", new { action = "suspend", reason = "fraud" }), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("completed successfully");
        await cognito.Received(1).AdminDisableUserAsync("+251911000001");
        await cognito.Received(1).AdminGlobalSignOutAsync("+251911000001");
        await cognito.DidNotReceive().AdminEnableUserAsync(Arg.Any<string>());
    }

    // ESC-29 (reputation-api.md 8.4): the copied owner fields follow a suspension through the heal marker.
    [Theory]
    [InlineData("suspend", true, 1)]
    [InlineData("unsuspend", true, 1)]
    [InlineData("change_role", true, 0)]
    [InlineData("suspend", false, 0)]
    public async Task SuspendAndUnsuspend_LeaveTheReputationHealMarker_OnlyWithTheFlag(string action, bool flag, int markers)
    {
        var fn = new AdminFunction(_dynamoDb, UsersTable, cognitoAuth: CognitoWithPhone("+251911000001"))
        {
            ReputationPenaltiesEnabled = flag,
            ReputationEventsTable = "reputation-events"
        };

        var response = await fn.FunctionHandler(
            UserActionRequest("user-1", new { action, reason = "fraud", newRole = "Buyer" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        await _dynamoDb.Received(markers).UpdateItemAsync(
            Arg.Is<UpdateItemRequest>(r => r.TableName == "reputation-events"
                                           && r.Key["userId"].S == "user-1" && r.Key["eventId"].S.StartsWith("HEAL#")),
            Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task Suspend_WhenTheHealMarkerFails_StillSucceeds()
    {
        _dynamoDb.UpdateItemAsync(Arg.Is<UpdateItemRequest>(r => r.TableName == "reputation-events"), Arg.Any<CancellationToken>())
            .Returns<Task<UpdateItemResponse>>(_ => throw new AmazonDynamoDBException("throttled"));
        var fn = new AdminFunction(_dynamoDb, UsersTable, cognitoAuth: CognitoWithPhone("+251911000001"))
        {
            ReputationPenaltiesEnabled = true,
            ReputationEventsTable = "reputation-events"
        };

        var response = await fn.FunctionHandler(
            UserActionRequest("user-1", new { action = "suspend", reason = "fraud" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
    }

    [Fact]
    public async Task Unsuspend_ReEnablesCognitoUser()
    {
        var cognito = CognitoWithPhone("+251911000001");
        var fn = new AdminFunction(_dynamoDb, UsersTable, cognitoAuth: cognito);

        var response = await fn.FunctionHandler(
            UserActionRequest("user-1", new { action = "unsuspend" }), _context);

        response.StatusCode.Should().Be(200);
        await cognito.Received(1).AdminEnableUserAsync("+251911000001");
        await cognito.DidNotReceive().AdminGlobalSignOutAsync(Arg.Any<string>());
    }

    [Fact]
    public async Task ChangeRole_WritesCognitoRoleAndSignsOutOldTokens()
    {
        var cognito = CognitoWithPhone("+251911000001");
        var fn = new AdminFunction(_dynamoDb, UsersTable, cognitoAuth: cognito);

        var response = await fn.FunctionHandler(
            UserActionRequest("user-1", new { action = "change_role", newRole = "Buyer" }), _context);

        response.StatusCode.Should().Be(200);
        await cognito.Received(1).AdminSetRoleAsync("+251911000001", "buyer");
        await cognito.Received(1).AdminGlobalSignOutAsync("+251911000001");
    }

    [Fact]
    public async Task Suspend_WhenCognitoFails_KeepsTheFlagAndTellsTheAdmin()
    {
        var cognito = CognitoWithPhone("+251911000001", succeed: false);
        var fn = new AdminFunction(_dynamoDb, UsersTable, cognitoAuth: cognito);

        var response = await fn.FunctionHandler(
            UserActionRequest("user-1", new { action = "suspend" }), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("sign-in service update failed");
        await _dynamoDb.Received(1).UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task Suspend_WithoutCognitoClient_ReportsThatSessionsWereNotEnded()
    {
        var response = await _function.FunctionHandler(
            UserActionRequest("user-1", new { action = "suspend" }), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("sign-in service was not updated");
    }

    [Fact]
    public async Task Verify_DoesNotTouchCognito()
    {
        var cognito = CognitoWithPhone("+251911000001");
        var fn = new AdminFunction(_dynamoDb, UsersTable, cognitoAuth: cognito);

        var response = await fn.FunctionHandler(
            UserActionRequest("user-1", new { action = "verify" }), _context);

        response.StatusCode.Should().Be(200);
        await cognito.DidNotReceive().AdminGlobalSignOutAsync(Arg.Any<string>());
        await cognito.DidNotReceive().AdminDisableUserAsync(Arg.Any<string>());
    }

    // ===== Dispute resolution records the verdict; the cron settles the money =====

    private static Dictionary<string, AttributeValue> DisputedEscrow(params (string Key, string Value)[] extra)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            { "escrowId", S("escrow-9") },
            { "createdAt", S("2026-09-20T10:00:00Z") },
            { "status", S("disputed") },
            { "orderId", S("order-9") },
            { "disputedBy", S("buyer-9") }
        };
        foreach (var (key, value) in extra)
        {
            item[key] = S(value);
        }

        return item;
    }

    // FUP-127 audit, FUP-148: the admin request bodies mark no member required. An absent member (it was
    // ADMIN_005 "Invalid JSON in request body." with no field), a null or a blank one is answered with
    // the member's own code and field, before any read, and nothing is written.
    [Theory]
    [InlineData("/admin/disputes/escrow-9/resolve", "{\"action\":\"release\"}", "ADMIN_014", "resolution")]
    [InlineData("/admin/disputes/escrow-9/resolve", "{\"resolution\":null,\"action\":\"release\"}", "ADMIN_014", "resolution")]
    [InlineData("/admin/disputes/escrow-9/resolve", "{\"resolution\":\"\",\"action\":\"release\"}", "ADMIN_014", "resolution")]
    [InlineData("/admin/disputes/escrow-9/resolve", "{}", "ADMIN_014", "resolution")]
    [InlineData("/admin/disputes/escrow-9/resolve", "{\"resolution\":\"farmer_wins\"}", "ADMIN_014", "action")]
    [InlineData("/admin/disputes/escrow-9/resolve", "{\"resolution\":\"farmer_wins\",\"action\":null}", "ADMIN_014", "action")]
    [InlineData("/admin/disputes/escrow-9/resolve", "{\"resolution\":\"partial_refund\"}", "ADMIN_014", "action")]
    [InlineData("/admin/users/user-1/action", "{}", "ADMIN_009", "action")]
    [InlineData("/admin/users/user-1/action", "{\"action\":null}", "ADMIN_009", "action")]
    [InlineData("/admin/users/user-1/action", "{\"action\":\" \",\"reason\":\"spam\"}", "ADMIN_009", "action")]
    public async Task AdminBody_MissingMember_Returns400WithItsCodeAndField(
        string path, string body, string code, string field)
    {
        var response = await _function.FunctionHandler(AdminGroupRequest("POST", path, body), _context);

        response.StatusCode.Should().Be(400, response.Body);
        response.Body.Should().Contain($"\"code\":\"{code}\"");
        response.Body.Should().Contain($"\"field\":\"{field}\"");
        await _dynamoDb.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Theory]
    [InlineData("/admin/users/user-1/action", "{}")]
    [InlineData("/admin/users/user-1/action", "{\"action\":null}")]
    public async Task UserActionBody_MissingAction_SaysItIsRequired(string path, string body)
    {
        var response = await _function.FunctionHandler(AdminGroupRequest("POST", path, body), _context);

        response.StatusCode.Should().Be(400, response.Body);
        response.Body.Should().Contain("\"message\":\"action is required.\"");
    }

    [Theory]
    [InlineData("{}")]
    [InlineData("{\"action\":null}")]
    [InlineData("{\"action\":\"\",\"notes\":\"n\"}")]
    public async Task FraudActionBody_MissingAction_Returns400Admin009WithField(string body)
    {
        var fn = new AdminFunction(_dynamoDb, UsersTable, FraudSignalsTable);
        var signalId = WeredaConnect.Server.Services.FraudDetectionService
            .BuildSignalId("farmer-1", "2026-07-11T10:00:00.0000000Z#PRICE_ANOMALY");

        var response = await fn.FunctionHandler(
            AdminGroupRequest("POST", $"/admin/fraud-signals/{signalId}/action", body), _context);

        response.StatusCode.Should().Be(400, response.Body);
        response.Body.Should().Contain("\"code\":\"ADMIN_009\"");
        response.Body.Should().Contain("\"message\":\"action is required.\"");
        response.Body.Should().Contain("\"field\":\"action\"");
        await _dynamoDb.DidNotReceive().GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    private static APIGatewayProxyRequest ResolveRequest(object body)
        => AdminGroupRequest("POST", "/admin/disputes/escrow-9/resolve", JsonSerializer.Serialize(body));

    private void EscrowReads(params Dictionary<string, AttributeValue>[] items)
    {
        var responses = items.Select(i => new QueryResponse { Items = [i] }).ToArray();
        _dynamoDb.QueryAsync(Arg.Any<QueryRequest>()).Returns(responses[0], responses.Skip(1).ToArray());
    }

    [Fact]
    public async Task ResolveDispute_FarmerWins_RecordsVerdictForTheSweep()
    {
        EscrowReads(DisputedEscrow());

        var response = await _function.FunctionHandler(
            ResolveRequest(new { resolution = "farmer_wins", action = "release", notes = "goods fine" }), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("dispute_resolved");
        response.Body.Should().Contain("settlement sweep releases");
        // ESC-03: no verdict while a settlement holds the lock.
        // SIM-29: the verdict is a status change, so it adds to the version.
        await _dynamoDb.Received(1).UpdateItemAsync(
            Arg.Is<UpdateItemRequest>(u => u.ExpressionAttributeValues[":resolution"].S == "farmer_wins"
                                           && u.ConditionExpression == "#status = :disputed AND attribute_not_exists(#manualPayout) AND attribute_not_exists(#lock)"
                                           && u.ExpressionAttributeNames["#lock"] == "settlementLock"
                                           && u.UpdateExpression.EndsWith(" ADD #version :one")
                                           && u.ExpressionAttributeNames["#version"] == "version"
                                           && u.ExpressionAttributeValues[":one"].N == "1"),
            Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_ManualPayoutOpen_Returns409Admin013()
    {
        // ESC-02: a verdict cannot contradict a settlement already waiting in the queue.
        var queued = DisputedEscrow(("manualPayout", "open"), ("manualPayoutOp", "release"));
        EscrowReads(queued, queued);
        _dynamoDb.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("queued"));

        var response = await _function.FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(409);
        response.Body.Should().Contain("ADMIN_013");
        await _dynamoDb.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Theory]
    [InlineData("partial_refund", "refund")]
    [InlineData("", "release")]
    [InlineData("FARMER_WINS", "release")]
    [InlineData("seller_wins", "release")]
    public async Task ResolveDispute_ResolutionWithoutASettlement_Returns400Admin014_NothingRead(
        string resolution, string action)
    {
        var response = await _function.FunctionHandler(ResolveRequest(new { resolution, action }), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_014");
        await _dynamoDb.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Theory]
    [InlineData("farmer_wins", "refund")]
    [InlineData("buyer_wins", "release")]
    [InlineData("buyer_wins", "")]
    public async Task ResolveDispute_ActionContradictsTheVerdict_Returns400Admin014(string resolution, string action)
    {
        var response = await _function.FunctionHandler(ResolveRequest(new { resolution, action }), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_014").And.Contain("action");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_AdminOutsideTheAdminGroup_Returns403()
    {
        // ESC-03: a verdict moves money within the hour, so a role claim is not enough.
        var authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "role", "admin" } };
        var request = new APIGatewayProxyRequest
        {
            HttpMethod = "POST",
            Path = "/admin/disputes/escrow-9/resolve",
            Body = JsonSerializer.Serialize(new { resolution = "farmer_wins", action = "release" }),
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };

        var response = await _function.FunctionHandler(request, _context);

        response.StatusCode.Should().Be(403);
        response.Body.Should().Contain("ESCROW_015");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_SettlementInFlight_Returns409Admin010()
    {
        EscrowReads(DisputedEscrow(), DisputedEscrow(("settlementLock", "release")));
        _dynamoDb.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("locked"));

        var response = await _function.FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(409);
        response.Body.Should().Contain("ADMIN_010").And.Contain("settlement is in progress");
        await _dynamoDb.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_SameVerdictAgain_ReplaysWithTheActualStatus()
    {
        // A double click: the first click recorded the verdict and the sweep already settled it.
        var settled = DisputedEscrow(("status", "completed"), ("disputeResolution", "farmer_wins"),
            ("disputeResolvedAt", "2026-09-21T08:00:00.0000000Z"));
        EscrowReads(DisputedEscrow(), settled);
        _dynamoDb.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("moved"));

        var response = await _function.FunctionHandler(
            ResolveRequest(new { resolution = "farmer_wins", action = "release" }), _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("\"status\":\"completed\"")
            .And.Contain("2026-09-21T08:00:00.0000000Z")
            .And.Contain("Verdict already recorded.");
        // The re-read is strongly consistent, and a replay records nothing new.
        await _dynamoDb.Received(1).QueryAsync(Arg.Is<QueryRequest>(q => q.ConsistentRead == true), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_OtherVerdictAlreadyRecorded_Returns409Admin010()
    {
        EscrowReads(DisputedEscrow(), DisputedEscrow(("status", "dispute_resolved"), ("disputeResolution", "buyer_wins")));
        _dynamoDb.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("moved"));

        var response = await _function.FunctionHandler(
            ResolveRequest(new { resolution = "farmer_wins", action = "release" }), _context);

        response.StatusCode.Should().Be(409);
        response.Body.Should().Contain("ADMIN_010").And.Contain("different verdict");
    }

    private AdminFunction WithMirrorTables()
        => new(_dynamoDb, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable);

    private void TableReads(string table, Dictionary<string, AttributeValue> item)
        => _dynamoDb.QueryAsync(Arg.Is<QueryRequest>(q => q.TableName == table), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = [item] });

    [Fact]
    public async Task ResolveDispute_MovesTheOrderToTheVerdict()
    {
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, new Dictionary<string, AttributeValue>
        {
            { "orderId", S("order-9") }, { "createdAt", S("2026-09-19T10:00:00Z") },
            { "status", S("disputed") }, { "version", Num("6") }
        });
        _dynamoDb.UpdateItemAsync(Arg.Is<UpdateItemRequest>(u => u.TableName == OrdersTable), Arg.Any<CancellationToken>())
            .Returns(new UpdateItemResponse
            {
                Attributes = new Dictionary<string, AttributeValue>
                {
                    { "orderId", S("order-9") }, { "status", S("dispute_resolved") }, { "version", Num("7") }
                }
            });

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(200);
        await _dynamoDb.Received(1).UpdateItemAsync(
            Arg.Is<UpdateItemRequest>(u => u.TableName == OrdersTable
                                           && u.ConditionExpression == "#v = :expectedVersion"
                                           && u.ExpressionAttributeValues[":expectedVersion"].N == "6"
                                           && u.ExpressionAttributeValues.Values.Any(v => v.S == "dispute_resolved")),
            Arg.Any<CancellationToken>());
        await _dynamoDb.Received(1).PutItemAsync(
            Arg.Is<PutItemRequest>(p => p.TableName == TxAuditTable && p.Item["entityType"].S == "order"
                                        && p.Item["action"].S == "dispute_resolved" && p.Item["actor"].S == "system"),
            Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().PutItemAsync(
            Arg.Is<PutItemRequest>(p => p.Item.ContainsKey("action") && p.Item["action"].S == "dispute_verdict_propagation_failed"),
            Arg.Any<CancellationToken>());
    }

    // ===== FRD-18: a dispute verdict writes its outcome label (fraud spec section 20.1) =====

    /// <summary>The verdict handler with the transaction-audit table and no order or delivery table to mirror into.</summary>
    private AdminFunction WithAuditOnly() => new(_dynamoDb, UsersTable, "", EscrowsTable, "", "", TxAuditTable);

    private List<PutItemRequest> LabelPuts => Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync))
        .Where(p => p.TableName == TxAuditTable && p.Item.TryGetValue("action", out var a) && a.S == "outcome_label")
        .ToList();

    [Theory]
    [InlineData("buyer_wins", "refund", 4)]
    [InlineData("farmer_wins", "release", 5)]
    public async Task ResolveDispute_EachVerdict_WritesExactlyOneLabel_KeyedOnTheVerdictTime(
        string resolution, string action, int slot)
    {
        var escrow = DisputedEscrow(("buyerId", "buyer-9"), ("farmerId", "farmer-9"), ("truckerId", "trucker-9"),
            ("deliveryId", "delivery-9"));
        escrow["amount"] = Num("8000");
        EscrowReads(escrow);

        var response = await WithAuditOnly().FunctionHandler(
            ResolveRequest(new { resolution, action, notes = "Photos show the maize was wet." }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var resolvedAt = Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync))
            .Single(u => u.TableName == EscrowsTable).ExpressionAttributeValues[":resolvedAt"].S;
        var label = LabelPuts.Should().ContainSingle().Subject;
        label.ConditionExpression.Should().Be("attribute_not_exists(transactionId)");
        var item = label.Item;
        item["transactionId"].S.Should().Be("order-9");
        item["timestamp"].S.Should().Be(DateTime.Parse(resolvedAt, System.Globalization.CultureInfo.InvariantCulture,
                System.Globalization.DateTimeStyles.RoundtripKind).ToUniversalTime().AddTicks(slot)
            .ToString("o", System.Globalization.CultureInfo.InvariantCulture));
        item["entityId"].S.Should().Be("outcome-labels");
        item["labelCase"].S.Should().Be("dispute");
        item["labelCaseId"].S.Should().Be("escrow-9");
        item["labelOutcome"].S.Should().Be(resolution);
        item["labelSource"].S.Should().Be("admin_dispute_resolved");
        item["labelledAt"].S.Should().Be(resolvedAt);
        item["labelReason"].S.Should().Be("Photos show the maize was wet.");
        item["actor"].S.Should().Be("admin-1");
        item["orderId"].S.Should().Be("order-9");
        item["escrowId"].S.Should().Be("escrow-9");
        item["deliveryId"].S.Should().Be("delivery-9");
        item["buyerId"].S.Should().Be("buyer-9");
        item["farmerId"].S.Should().Be("farmer-9");
        item["truckerId"].S.Should().Be("trucker-9");
        item["amount"].N.Should().Be("8000");
        item["disputedBy"].S.Should().Be("buyer-9");
        item.Should().NotContainKey("disposition");
    }

    private static Dictionary<string, AttributeValue> RecordedVerdictAt(string resolvedAt, bool disputeRaised = true)
    {
        var escrow = DisputedEscrow(("status", "dispute_resolved"), ("disputeResolution", "buyer_wins"),
            ("disputeResolvedAt", resolvedAt), ("disputeResolvedBy", "admin-7"));
        if (!disputeRaised)
        {
            escrow.Remove("disputedBy");
        }

        return escrow;
    }

    private void TheVerdictIsAlreadyRecorded(Dictionary<string, AttributeValue> recorded)
    {
        EscrowReads(DisputedEscrow(), recorded);
        _dynamoDb.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("moved"));
    }

    [Fact]
    public async Task ResolveDispute_AReplay_ReEnsuresTheLabelAtTheVerdictsOwnKey_SoALostOneHeals()
    {
        // The verdict: its label is keyed on the verdict time.
        EscrowReads(DisputedEscrow());
        (await WithAuditOnly().FunctionHandler(ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context))
            .StatusCode.Should().Be(200);
        var resolvedAt = Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync))
            .Single(u => u.TableName == EscrowsTable).ExpressionAttributeValues[":resolvedAt"].S;

        // The same verdict again, from what the escrow stored.
        TheVerdictIsAlreadyRecorded(RecordedVerdictAt(resolvedAt));
        var replay = await WithAuditOnly().FunctionHandler(ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        replay.StatusCode.Should().Be(200, replay.Body);
        replay.Body.Should().Contain("Verdict already recorded.");
        var labels = LabelPuts;
        labels.Should().HaveCount(2);
        labels.Should().OnlyContain(p => p.ConditionExpression == "attribute_not_exists(transactionId)");
        labels[1].Item["transactionId"].S.Should().Be(labels[0].Item["transactionId"].S);
        labels[1].Item["timestamp"].S.Should().Be(labels[0].Item["timestamp"].S);
        labels[1].Item["labelOutcome"].S.Should().Be("buyer_wins");
        labels[1].Item["labelledAt"].S.Should().Be(resolvedAt);
        labels[1].Item["actor"].S.Should().Be("admin-7"); // who decided, not who replayed
        labels[1].Item.Should().NotContainKey("ipAddress");
    }

    [Fact]
    public async Task ResolveDispute_AReplay_WhoseLabelIsThere_WritesNothingNew_AndAnswersAsBefore()
    {
        TheVerdictIsAlreadyRecorded(RecordedVerdictAt("2026-09-21T08:00:00.0000000Z"));
        _dynamoDb.PutItemAsync(
                Arg.Is<PutItemRequest>(p => p.TableName == TxAuditTable && p.Item.ContainsKey("action")
                                            && p.Item["action"].S == "outcome_label"),
                Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("labelled"));

        var response = await WithAuditOnly().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("Verdict already recorded.");
        LabelPuts.Should().ContainSingle().Which.Item["timestamp"].S.Should().Be("2026-09-21T08:00:00.0000004Z");
        Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync)).Should().HaveCount(1);
    }

    [Fact]
    public async Task ResolveDispute_AReplayOfAVerdictWithNoDisputeRaised_WritesNoLabel()
    {
        // FRD-03: the refund of an escrow held for release records buyer_wins too; it is labelled as a held exit.
        TheVerdictIsAlreadyRecorded(RecordedVerdictAt("2026-09-21T08:00:00.0000000Z", disputeRaised: false));

        var response = await WithAuditOnly().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        LabelPuts.Should().BeEmpty();
    }

    // FUP-271 (escrow-protocol.md 2.36.0): the verdict's escrow-audit row is put once, at the verdict's own key.

    private AdminFunction WithEscrowAudit() => new(_dynamoDb, UsersTable, "", EscrowsTable, "", AuditTable, TxAuditTable);

    private List<PutItemRequest> VerdictAuditPuts => Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync))
        .Where(p => p.TableName == AuditTable && p.Item["action"].S == "admin_dispute_resolved")
        .ToList();

    private string RecordedResolvedAt() => Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync))
        .First(u => u.TableName == EscrowsTable).ExpressionAttributeValues[":resolvedAt"].S;

    [Fact]
    public async Task ResolveDispute_TheVerdictsEscrowAuditRow_IsPutOnce_AtTheVerdictsOwnTime()
    {
        EscrowReads(DisputedEscrow());

        var response = await WithEscrowAudit().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var resolvedAt = RecordedResolvedAt();
        var row = VerdictAuditPuts.Should().ContainSingle().Subject;
        row.ConditionExpression.Should().Be("attribute_not_exists(escrowId)");
        row.Item["escrowId"].S.Should().Be("escrow-9");
        row.Item["timestamp"].S.Should().Be(resolvedAt, "the key every verdict row has had: the escrow's disputeResolvedAt");
        row.Item["auditId"].S.Should().Be(
            WeredaConnect.Server.Data.EscrowAuditRepository.DeterministicAuditId("admin_dispute_resolved", resolvedAt));
        row.Item["actor"].S.Should().Be("admin-1");
        (row.Item["fromState"].S, row.Item["toState"].S, row.Item["metadata"].S)
            .Should().Be(("disputed", "dispute_resolved", "buyer_wins"));
    }

    [Theory]
    [InlineData("dispute_resolved")]
    [InlineData("refunded")]
    [InlineData("held")]
    public async Task ResolveDispute_AReplay_PutsTheVerdictsEscrowAuditRowAgain_SoOneTheFirstWriteLostHeals(string status)
    {
        // The verdict stands; its escrow-audit write fails (a throttle) and is only logged.
        EscrowReads(DisputedEscrow());
        _dynamoDb.PutItemAsync(Arg.Is<PutItemRequest>(p => p.TableName == AuditTable), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ProvisionedThroughputExceededException("throttled"));
        (await WithEscrowAudit().FunctionHandler(ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context))
            .StatusCode.Should().Be(200);
        ((TestLambdaLogger)_context.Logger).Buffer.ToString().Should().Contain("Escrow audit write failed for dispute resolution");
        var resolvedAt = RecordedResolvedAt();
        var lost = VerdictAuditPuts.Should().ContainSingle().Subject;

        // The same verdict again, later (settled, held or not yet), from what the escrow stored.
        _dynamoDb.PutItemAsync(Arg.Is<PutItemRequest>(p => p.TableName == AuditTable), Arg.Any<CancellationToken>())
            .Returns(new PutItemResponse());
        var recorded = RecordedVerdictAt(resolvedAt);
        recorded["status"] = S(status);
        TheVerdictIsAlreadyRecorded(recorded);
        var replay = await WithEscrowAudit().FunctionHandler(ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        replay.StatusCode.Should().Be(200, replay.Body);
        replay.Body.Should().Contain("Verdict already recorded.");
        var healed = VerdictAuditPuts.Should().HaveCount(2).And.Subject.Last();
        healed.ConditionExpression.Should().Be("attribute_not_exists(escrowId)", "a row already there is never overwritten");
        healed.Item["timestamp"].S.Should().Be(lost.Item["timestamp"].S).And.Be(resolvedAt);
        healed.Item["auditId"].S.Should().Be(lost.Item["auditId"].S);
        healed.Item["metadata"].S.Should().Be("buyer_wins");
        healed.Item["actor"].S.Should().Be("admin-7", "the admin who decided, as stored, not the one who replayed");
    }

    [Fact]
    public async Task ResolveDispute_ARefusedReplay_PutsNoVerdictAuditRow()
    {
        // A recorded verdict whose order cannot follow it, sent again without a disposition: 422, nothing written.
        var recorded = RecordedVerdictAt("2026-09-21T08:00:00.0000000Z");
        TheVerdictIsAlreadyRecorded(recorded);
        TableReads(OrdersTable, new Dictionary<string, AttributeValue>
        {
            { "orderId", S("order-9") }, { "createdAt", S("2026-09-19T10:00:00Z") },
            { "status", S("in_transit") }, { "version", Num("6") }
        });

        var response = await new AdminFunction(_dynamoDb, UsersTable, OrdersTable, EscrowsTable, "", AuditTable, TxAuditTable)
            .FunctionHandler(ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(422, response.Body);
        VerdictAuditPuts.Should().BeEmpty();
    }

    [Theory]
    [InlineData("held")]
    [InlineData("refunded")]
    public async Task ResolveDispute_AReplayOnAHeldRefundsBuyerWins_PutsNoVerdictAuditRow(string status)
    {
        // FRD-03: the refund of an escrow held for release records buyer_wins on an escrow never disputed. A resolve
        // sent to it is answered as a replay, and must not invent a disputed to dispute_resolved row in the ledger.
        var recorded = RecordedVerdictAt("2026-09-21T08:00:00.0000000Z", disputeRaised: false);
        recorded["status"] = S(status);
        TheVerdictIsAlreadyRecorded(recorded);

        var response = await WithEscrowAudit().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        VerdictAuditPuts.Should().BeEmpty();
        LabelPuts.Should().BeEmpty();
    }

    private static Dictionary<string, AttributeValue> LabelRow() => new()
    {
        ["auditId"] = S("label-dispute-escrow-1-buyer_wins-x"),
        ["transactionId"] = S("order-1"),
        ["timestamp"] = S("2026-07-01T09:00:00.0000004Z"),
        ["labelledAt"] = S("2026-07-03T15:30:00.0000000Z"),
        ["entityType"] = S("label"),
        ["entityId"] = S("outcome-labels"),
        ["action"] = S("outcome_label"),
        ["toState"] = S("buyer_wins"),
        ["actor"] = S("admin-1"),
    };

    [Fact]
    public async Task GetTransaction_AnOutcomeLabel_ShowsWhenTheAdminDecided()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        var orderItem = new Dictionary<string, AttributeValue>
        {
            ["orderId"] = S("order-1"),
            ["buyerId"] = S("buyer-1"),
            ["farmerId"] = S("farmer-1"),
            ["cropType"] = S("teff"),
            ["quantity"] = Num("100"),
            ["orderTotal"] = Num("5000"),
            ["status"] = S("dispute_resolved"),
            ["createdAt"] = S("2026-07-01T08:00:00Z"),
            ["updatedAt"] = S("2026-07-03T15:30:00Z"),
        };
        var orderEvent = new Dictionary<string, AttributeValue>
        {
            ["auditId"] = S("txaudit-1"),
            ["transactionId"] = S("order-1"),
            ["entityType"] = S("order"),
            ["entityId"] = S("order-1"),
            ["action"] = S("order_created"),
            ["actor"] = S("buyer-1"),
            ["timestamp"] = S("2026-07-01T08:00:00Z"),
            ["labelledAt"] = S("2026-07-09T00:00:00Z"),
        };
        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(ci =>
            {
                var req = ci.Arg<QueryRequest>();
                List<Dictionary<string, AttributeValue>> items =
                    req.IndexName == "OrderIndex" ? new()
                    : req.TableName == OrdersTable ? new() { orderItem }
                    : req.TableName == TxAuditTable ? new() { orderEvent, LabelRow() }
                    : new();
                return new QueryResponse { Items = items, LastEvaluatedKey = new Dictionary<string, AttributeValue>() };
            });

        var response = await new AdminFunction(db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable)
            .FunctionHandler(AdminGet("/admin/transactions/order-1"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var timeline = JsonDocument.Parse(response.Body).RootElement.GetProperty("timeline").EnumerateArray().ToList();
        timeline.Single(e => e.GetProperty("action").GetString() == "outcome_label")
            .GetProperty("timestamp").GetString().Should().Be("2026-07-03T15:30:00.0000000Z");
        // Any other row keeps its own time; it is ordered by the time shown.
        timeline.Single(e => e.GetProperty("action").GetString() == "order_created")
            .GetProperty("timestamp").GetString().Should().Be("2026-07-01T08:00:00Z");
        timeline.Last().GetProperty("action").GetString().Should().Be("outcome_label");
    }

    [Fact]
    public async Task AuditLog_AnOutcomeLabel_ShowsWhenTheAdminDecided()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        db.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>())
            .Returns(new ScanResponse
            {
                Items = new List<Dictionary<string, AttributeValue>> { LabelRow() },
                LastEvaluatedKey = new Dictionary<string, AttributeValue>(),
            });

        var response = await new AdminFunction(db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable)
            .FunctionHandler(AdminGet("/admin/audit"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var entry = JsonDocument.Parse(response.Body).RootElement.GetProperty("entries").EnumerateArray().Single();
        entry.GetProperty("timestamp").GetString().Should().Be("2026-07-03T15:30:00.0000000Z");
        entry.GetProperty("action").GetString().Should().Be("outcome_label");
    }

    [Fact]
    public async Task ResolveDispute_ALabelThatCannotBeWritten_DoesNotFailTheVerdict()
    {
        EscrowReads(DisputedEscrow());
        _dynamoDb.PutItemAsync(
                Arg.Is<PutItemRequest>(p => p.TableName == TxAuditTable && p.Item.ContainsKey("action")
                                            && p.Item["action"].S == "outcome_label"),
                Arg.Any<CancellationToken>())
            .ThrowsAsync(new ProvisionedThroughputExceededException("throttled"));

        var response = await WithAuditOnly().FunctionHandler(
            ResolveRequest(new { resolution = "farmer_wins", action = "release" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("settlement sweep releases");
        LabelPuts.Should().ContainSingle();
    }

    // ===== FUP-80 (was FUP-16): the status lists read one partition of StatusExpiresIndex, page after page =====

    private const string EscrowStatusIndex = "StatusExpiresIndex";

    private static Dictionary<string, AttributeValue> ListedEscrow(string escrowId, string status, string expiresAt) => new()
    {
        { "escrowId", S(escrowId) }, { "createdAt", S("2026-10-01T10:00:00Z") }, { "status", S(status) },
        { "expiresAt", S(expiresAt) }, { "buyerId", S("buyer-1") }, { "farmerId", S("farmer-1") }, { "amount", Num("100") }
    };

    private static Dictionary<string, AttributeValue> IndexKeyOf(Dictionary<string, AttributeValue> row) => new()
    {
        { "escrowId", row["escrowId"] }, { "createdAt", row["createdAt"] }, { "status", row["status"] },
        { "expiresAt", row["expiresAt"] }
    };

    /// <summary>A database whose user-name lookup (list enrichment) finds nobody.</summary>
    private static IAmazonDynamoDB ListDb()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        db.BatchGetItemAsync(Arg.Any<BatchGetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new BatchGetItemResponse
            {
                Responses = new Dictionary<string, List<Dictionary<string, AttributeValue>>>(),
                UnprocessedKeys = new Dictionary<string, KeysAndAttributes>()
            });
        return db;
    }

    /// <summary>
    /// A database whose escrows <c>StatusExpiresIndex</c> holds <paramref name="rows"/>, answered the way DynamoDB
    /// answers: the asked status partition, oldest <c>expiresAt</c> first, at most <c>Limit</c> rows after the start
    /// key, and the last row's index key whenever the page is full (so a full last page is followed by an empty one).
    /// </summary>
    private static IAmazonDynamoDB StatusIndexDb(List<QueryRequest> queries, params Dictionary<string, AttributeValue>[] rows)
    {
        var db = ListDb();
        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(ci =>
            {
                var query = ci.ArgAt<QueryRequest>(0);
                queries.Add(query);
                var partition = rows
                    .Where(r => query.IndexName == EscrowStatusIndex
                                && r["status"].S == query.ExpressionAttributeValues[":status"].S)
                    .OrderBy(r => r["expiresAt"].S, StringComparer.Ordinal)
                    .ThenBy(r => r["escrowId"].S, StringComparer.Ordinal)
                    .ToList();
                var start = query.ExclusiveStartKey is { Count: > 0 } key
                    ? partition.FindIndex(r => r["escrowId"].S == key["escrowId"].S) + 1
                    : 0;
                var page = partition.Skip(start).Take(query.Limit ?? 0).ToList();
                return Task.FromResult(new QueryResponse
                {
                    Items = page,
                    LastEvaluatedKey = page.Count == query.Limit
                        ? IndexKeyOf(page[^1])
                        : new Dictionary<string, AttributeValue>()
                });
            });
        return db;
    }

    /// <summary>Every page of an escrow list, following its <c>nextToken</c> (at most 10 calls): the ids in page order.</summary>
    private async Task<(List<string> Ids, int Calls)> WalkAsync(
        IAmazonDynamoDB db, string path, string listName, Dictionary<string, string> query)
    {
        var fn = new AdminFunction(db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable);
        var ids = new List<string>();
        string? token = null;
        var calls = 0;
        do
        {
            var pageQuery = new Dictionary<string, string>(query);
            if (token != null)
            {
                pageQuery["nextToken"] = token;
            }

            var response = await fn.FunctionHandler(AdminGetWithQuery(path, pageQuery), _context);
            response.StatusCode.Should().Be(200, response.Body);
            var body = JsonDocument.Parse(response.Body).RootElement;
            ids.AddRange(body.GetProperty(listName).EnumerateArray().Select(e => e.GetProperty("escrowId").GetString()!));
            token = body.TryGetProperty("nextToken", out var next) && next.ValueKind == JsonValueKind.String
                ? next.GetString()
                : null;
            calls++;
        }
        while (token != null && calls < 10);

        return (ids, calls);
    }

    [Fact]
    public async Task ListDisputes_WalksTheDisputedPartitionOfTheStatusIndex_WithoutGapsOrRepeats_AndNeverScans()
    {
        var queries = new List<QueryRequest>();
        var db = StatusIndexDb(queries,
            ListedEscrow("escrow-c", "disputed", "2026-10-03T00:00:00Z"),
            ListedEscrow("escrow-x", "escrowed", "2026-10-01T12:00:00Z"),
            ListedEscrow("escrow-a", "disputed", "2026-10-01T00:00:00Z"),
            ListedEscrow("escrow-e", "disputed", "2026-10-05T00:00:00Z"),
            ListedEscrow("escrow-y", "dispute_resolved", "2026-10-02T12:00:00Z"),
            ListedEscrow("escrow-b", "disputed", "2026-10-02T00:00:00Z"),
            ListedEscrow("escrow-d", "disputed", "2026-10-04T00:00:00Z"));

        var (ids, calls) = await WalkAsync(db, "/admin/disputes", "disputes", new() { { "limit", "2" } });

        // Every disputed escrow once, in the index's order, and nothing of another status.
        ids.Should().Equal("escrow-a", "escrow-b", "escrow-c", "escrow-d", "escrow-e");
        calls.Should().Be(3);
        queries.Should().HaveCount(3).And.OnlyContain(q =>
            q.TableName == EscrowsTable && q.IndexName == EscrowStatusIndex
            && q.KeyConditionExpression == "#status = :status"
            && q.ExpressionAttributeValues[":status"].S == "disputed"
            && q.ScanIndexForward == true && q.Limit == 2 && q.FilterExpression == null);
        queries[0].ExclusiveStartKey.Should().BeNullOrEmpty();
        queries[1].ExclusiveStartKey.Should().BeEquivalentTo(IndexKeyOf(ListedEscrow("escrow-b", "disputed", "2026-10-02T00:00:00Z")));
        queries[2].ExclusiveStartKey["escrowId"].S.Should().Be("escrow-d");
        await db.DidNotReceive().ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ListEscrows_ByStatus_WalksThePartition_AFullLastPageEndsWithAnEmptyOne_WithoutGapsOrRepeats()
    {
        var queries = new List<QueryRequest>();
        var db = StatusIndexDb(queries,
            ListedEscrow("escrow-4", "dispute_resolved", "2026-10-04T00:00:00Z"),
            ListedEscrow("escrow-1", "dispute_resolved", "2026-10-01T00:00:00Z"),
            ListedEscrow("escrow-x", "disputed", "2026-10-02T12:00:00Z"),
            ListedEscrow("escrow-3", "dispute_resolved", "2026-10-03T00:00:00Z"),
            ListedEscrow("escrow-2", "dispute_resolved", "2026-10-02T00:00:00Z"));

        var (ids, calls) = await WalkAsync(db, "/admin/escrows", "escrows",
            new() { { "status", "dispute_resolved" }, { "limit", "2" } });

        ids.Should().Equal("escrow-1", "escrow-2", "escrow-3", "escrow-4");
        calls.Should().Be(3, "the second page was full, so DynamoDB handed back a key and the third page is empty");
        queries.Should().OnlyContain(q => q.IndexName == EscrowStatusIndex
                                          && q.ExpressionAttributeValues[":status"].S == "dispute_resolved");
        await db.DidNotReceive().ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ListEscrows_ByStatus_ATokenOfAnotherStatusOrOfTheScan_Returns400Admin005_AndReadsNothing()
    {
        var queries = new List<QueryRequest>();
        var db = StatusIndexDb(queries);
        var fn = new AdminFunction(db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable);
        var otherStatus = PaginationTokenHelper.EncodeNextToken(
            IndexKeyOf(ListedEscrow("escrow-a", "disputed", "2026-10-01T00:00:00Z")));
        var scanToken = PaginationTokenHelper.EncodeNextToken(
            new() { { "escrowId", S("escrow-a") }, { "createdAt", S("2026-10-01T10:00:00Z") } });

        foreach (var token in new[] { otherStatus, scanToken, "forged.token" })
        {
            var response = await fn.FunctionHandler(AdminGetWithQuery("/admin/escrows",
                new() { { "status", "escrowed" }, { "nextToken", token } }), _context);

            response.StatusCode.Should().Be(400, token);
            response.Body.Should().Contain("ADMIN_005");
        }

        var disputes = await fn.FunctionHandler(
            AdminGetWithQuery("/admin/disputes", new() { { "nextToken", scanToken } }), _context);
        disputes.StatusCode.Should().Be(400);
        disputes.Body.Should().Contain("ADMIN_005");
        queries.Should().BeEmpty();
    }

    [Fact]
    public async Task ListEscrows_WithoutAStatus_ReadsOneScanPagePerCall_AndTheNextTokenWalksOnWithoutGapsOrRepeats()
    {
        var db = ListDb();
        var scans = new List<ScanRequest>();
        var rows = new[]
        {
            ListedEscrow("escrow-a", "escrowed", "2026-10-01T00:00:00Z"),
            ListedEscrow("escrow-b", "disputed", "2026-10-02T00:00:00Z"),
            ListedEscrow("escrow-c", "released", "2026-10-03T00:00:00Z")
        };
        db.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>())
            .Returns(ci =>
            {
                var scan = ci.ArgAt<ScanRequest>(0);
                scans.Add(scan);
                var start = scan.ExclusiveStartKey is { Count: > 0 } key
                    ? Array.FindIndex(rows, r => r["escrowId"].S == key["escrowId"].S) + 1
                    : 0;
                var page = rows.Skip(start).Take(scan.Limit ?? 0).ToList();
                return Task.FromResult(new ScanResponse
                {
                    Items = page,
                    LastEvaluatedKey = start + page.Count < rows.Length
                        ? new Dictionary<string, AttributeValue> { { "escrowId", page[^1]["escrowId"] }, { "createdAt", page[^1]["createdAt"] } }
                        : new Dictionary<string, AttributeValue>()
                });
            });

        var (ids, calls) = await WalkAsync(db, "/admin/escrows", "escrows", new() { { "limit", "2" } });

        ids.Should().Equal("escrow-a", "escrow-b", "escrow-c");
        calls.Should().Be(2);
        scans.Should().HaveCount(2).And.OnlyContain(s => s.FilterExpression == null && s.Limit == 2);
        scans[1].ExclusiveStartKey["escrowId"].S.Should().Be("escrow-b");
        await db.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
    }

    // ===== FUP-16: a verdict the legs cannot follow needs a disposition =====

    private const string Reason = "Truck turned back at Adama with the bags.";

    private static Dictionary<string, AttributeValue> OrderItem(string status, string? activeDeliveryId = null)
    {
        var order = new Dictionary<string, AttributeValue>
        {
            { "orderId", S("order-9") }, { "createdAt", S("2026-09-19T10:00:00Z") },
            { "status", S(status) }, { "version", Num("3") }
        };
        if (activeDeliveryId != null)
        {
            order["activeDeliveryId"] = S(activeDeliveryId);
        }

        return order;
    }

    private static Dictionary<string, AttributeValue> DeliveryItem(string status) => new()
    {
        { "deliveryId", S("delivery-9") }, { "tripId", S("trip-9") }, { "orderId", S("order-9") },
        { "status", S(status) }, { "version", Num("2") }
    };

    private void OrderAdvanceReturns(string status)
        => _dynamoDb.UpdateItemAsync(Arg.Is<UpdateItemRequest>(u => u.TableName == OrdersTable), Arg.Any<CancellationToken>())
            .Returns(new UpdateItemResponse
            {
                Attributes = new Dictionary<string, AttributeValue>
                {
                    { "orderId", S("order-9") }, { "status", S(status) }, { "version", Num("4") }
                }
            });

    private List<T> Calls<T>(string method)
        => _dynamoDb.ReceivedCalls()
            .Where(c => c.GetMethodInfo().Name == method)
            .Select(c => (T)c.GetArguments()[0]!)
            .ToList();

    private static object DispositionBody(string resolution, string disposition, string? reason = Reason)
        => new { resolution, action = resolution == "farmer_wins" ? "release" : "refund", disposition, reason };

    [Theory]
    [InlineData("buyer_wins", "refund", "in_transit", "return_to_farmer or delivered_anyway")]
    [InlineData("farmer_wins", "release", "pickup_confirmed", "wait_for_delivery or settle_now")]
    [InlineData("farmer_wins", "release", "accepted", "(wait_for_delivery)")]
    public async Task ResolveDispute_LegsThatCannotFollow_WithoutDisposition_Returns422Admin015_NothingWritten(
        string resolution, string action, string orderStatus, string offered)
    {
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, OrderItem(orderStatus));

        var response = await WithMirrorTables().FunctionHandler(ResolveRequest(new { resolution, action }), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_015").And.Contain("\"field\":\"disposition\"").And.Contain(offered);
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_ReturnToFarmer_RecordsItWithTheVerdict_AuditsIt_ThenCancelsTheDeliveryBeforeTheOrder()
    {
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, OrderItem("in_transit", "delivery-9"));
        TableReads(DeliveriesTable, DeliveryItem("inTransit"));
        OrderAdvanceReturns("dispute_resolved");
        var writes = new List<string>();
        _dynamoDb.When(d => d.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>()))
            .Do(c => writes.Add(((UpdateItemRequest)c[0]).TableName));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("buyer_wins", "return_to_farmer")), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"disposition\":\"return_to_farmer\"").And.Contain("goods go back to the farmer");
        writes.Should().Equal(EscrowsTable, DeliveriesTable, OrdersTable);

        var updates = Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync));
        var verdict = updates.Single(u => u.TableName == EscrowsTable);
        verdict.ConditionExpression.Should().Be("#status = :disputed AND attribute_not_exists(#manualPayout) AND attribute_not_exists(#lock)");
        verdict.ExpressionAttributeValues[":disposition"].S.Should().Be("return_to_farmer");
        verdict.ExpressionAttributeValues[":dispositionReason"].S.Should().Be(Reason);
        verdict.ExpressionAttributeNames["#dispositionBy"].Should().Be("disputeDispositionBy");
        // SIM-29: the disposition stays in the SET clause; the version is added after it.
        verdict.UpdateExpression.Should().Contain("#dispositionAt = :resolvedAt ADD #version :one");
        var delivery = updates.Single(u => u.TableName == DeliveriesTable);
        delivery.ExpressionAttributeValues[":to"].S.Should().Be("cancelled");
        delivery.ExpressionAttributeValues[":from"].S.Should().Be("inTransit");
        delivery.ExpressionAttributeValues[":cancelReason"].S.Should().Be("dispute_buyer_wins");
        delivery.ExpressionAttributeValues[":resolution"].S.Should().Be("buyer_wins");
        delivery.ConditionExpression.Should().Be("#status = :from AND attribute_not_exists(#resolution)");
        var order = updates.Single(u => u.TableName == OrdersTable);
        order.ExpressionAttributeValues[":from"].S.Should().Be("in_transit");
        order.ExpressionAttributeValues[":to"].S.Should().Be("dispute_resolved");

        var puts = Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync));
        var verdictRow = puts.Single(p => p.TableName == AuditTable && p.Item["action"].S == "admin_dispute_resolved");
        var choiceRow = puts.Single(p => p.TableName == AuditTable && p.Item["action"].S == "dispute_resolved_goods_returned");
        choiceRow.Item["actor"].S.Should().Be("admin-1");
        choiceRow.Item["metadata"].S.Should().Be(
            $"disposition=return_to_farmer;reason={Reason};legs=order:mismatch:in_transit,delivery:mismatch:inTransit");
        choiceRow.Item["timestamp"].S.Should().Be(
            DisputeVerdictMirror.VerdictAuditTimestamp(verdictRow.Item["timestamp"].S, "dispute_resolved_goods_returned"));
        choiceRow.ConditionExpression.Should().Be("attribute_not_exists(escrowId)");
        puts.Should().ContainSingle(p => p.TableName == TxAuditTable && p.Item["entityType"].S == "escrow"
                                         && p.Item["action"].S == "dispute_resolved_goods_returned"
                                         && p.Item["actor"].S == "admin-1");
        puts.Should().ContainSingle(p => p.TableName == TxAuditTable && p.Item["entityType"].S == "delivery"
                                         && p.Item["action"].S == "delivery_cancelled" && p.Item["actor"].S == "system");
        puts.Should().ContainSingle(p => p.TableName == TxAuditTable && p.Item["entityType"].S == "order"
                                         && p.Item["action"].S == "dispute_resolved" && p.Item["actor"].S == "system");
        puts.Should().NotContain(p => p.Item.ContainsKey("action") && p.Item["action"].S == "dispute_verdict_mismatch");
        // FRD-18: one label, carrying the disposition chosen with the verdict and its reason.
        var label = LabelPuts.Should().ContainSingle().Subject.Item;
        label["labelOutcome"].S.Should().Be("buyer_wins");
        label["disposition"].S.Should().Be("return_to_farmer");
        label["labelReason"].S.Should().Be(Reason);
    }

    [Fact]
    public async Task ResolveDispute_HandoffLandsBetweenTheDecisionAndTheApply_FallsBackToThePlainVerdict()
    {
        TableReads(EscrowsTable, DisputedEscrow());
        QueryResponse Rows(Dictionary<string, AttributeValue> item) => new() { Items = [item] };
        // The decision reads the goods on the way; every later read finds them delivered.
        _dynamoDb.QueryAsync(Arg.Is<QueryRequest>(q => q.TableName == OrdersTable), Arg.Any<CancellationToken>())
            .Returns(Rows(OrderItem("in_transit", "delivery-9")), Rows(OrderItem("delivered", "delivery-9")));
        _dynamoDb.QueryAsync(Arg.Is<QueryRequest>(q => q.TableName == DeliveriesTable), Arg.Any<CancellationToken>())
            .Returns(Rows(DeliveryItem("inTransit")), Rows(DeliveryItem("delivered")));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("buyer_wins", "return_to_farmer")), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("disposition was not needed");
        // Never cancelled under the buyer: the plain verdict path disputes the delivered handoff instead.
        Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync))
            .Should().NotContain(u => u.TableName == DeliveriesTable && u.ExpressionAttributeValues.ContainsKey(":cancelReason"));
    }

    [Fact]
    public async Task ResolveDispute_QueuedPayout_Answers409Admin013_BeforeAnyDispositionQuestion()
    {
        var queued = DisputedEscrow(("manualPayout", "open"), ("manualPayoutOp", "release"));
        TableReads(EscrowsTable, queued);
        TableReads(OrdersTable, OrderItem("in_transit"));
        _dynamoDb.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("queued"));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(409);
        response.Body.Should().Contain("ADMIN_013");
        await _dynamoDb.DidNotReceive().QueryAsync(
            Arg.Is<QueryRequest>(q => q.TableName == OrdersTable), Arg.Any<CancellationToken>());
    }

    [Theory]
    [InlineData("buyer_wins", "keep_the_goods", Reason, "disposition")]
    [InlineData("buyer_wins", "settle_now", Reason, "disposition")]
    [InlineData("farmer_wins", "return_to_farmer", Reason, "disposition")]
    [InlineData("buyer_wins", "return_to_farmer", null, "reason")]
    [InlineData("buyer_wins", "delivered_anyway", "too short", "reason")]
    [InlineData("farmer_wins", "wait_for_delivery", "          ", "reason")]
    public async Task ResolveDispute_InvalidDisposition_Returns400Admin014_NothingRead(
        string resolution, string disposition, string? reason, string field)
    {
        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody(resolution, disposition, reason)), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_014").And.Contain($"\"field\":\"{field}\"");
        await _dynamoDb.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_ReasonOver500Characters_Returns400Admin014()
    {
        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("farmer_wins", "wait_for_delivery", new string('r', 501))), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_014").And.Contain("\"field\":\"reason\"");
    }

    [Fact]
    public async Task ResolveDispute_DispositionOutsideTheAdminGroup_Returns403()
    {
        var authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "role", "admin" } };
        var request = new APIGatewayProxyRequest
        {
            HttpMethod = "POST",
            Path = "/admin/disputes/escrow-9/resolve",
            Body = JsonSerializer.Serialize(DispositionBody("buyer_wins", "return_to_farmer")),
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };

        var response = await WithMirrorTables().FunctionHandler(request, _context);

        response.StatusCode.Should().Be(403);
        response.Body.Should().Contain("ESCROW_015");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_SettleNowBeforePickup_Returns422Admin016_NothingWritten()
    {
        // The farmer keeps the money only for goods already handed over.
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, OrderItem("accepted"));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("farmer_wins", "settle_now")), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_016").And.Contain("wait_for_delivery");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_NoDispositionFits_Returns422Admin016_NothingWritten()
    {
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, OrderItem("cancelled"));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(new { resolution = "farmer_wins", action = "release" }), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_016").And.Contain("order:mismatch:cancelled").And.Contain("choose the other verdict");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_ADispositionTheLegsDoNotNeed_IsNotRecorded()
    {
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, OrderItem("disputed"));
        OrderAdvanceReturns("dispute_resolved");

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("buyer_wins", "delivered_anyway")), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("No disposition was needed");
        var verdict = Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync)).Single(u => u.TableName == EscrowsTable);
        verdict.ExpressionAttributeValues.Should().NotContainKey(":disposition");
        Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync))
            .Should().NotContain(p => p.Item.ContainsKey("action") && p.Item["action"].S == "dispute_resolved_delivered_anyway");
    }

    [Fact]
    public async Task ResolveDispute_LegsUnreadable_Returns503_NothingRecorded()
    {
        TableReads(EscrowsTable, DisputedEscrow());
        _dynamoDb.QueryAsync(Arg.Is<QueryRequest>(q => q.TableName == OrdersTable), Arg.Any<CancellationToken>())
            .ThrowsAsync(new AmazonDynamoDBException("orders down"));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(503);
        response.Body.Should().Contain("ESCROW_012");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    private static Dictionary<string, AttributeValue> RecordedVerdict(string resolution, params (string Key, string Value)[] extra)
    {
        var escrow = DisputedEscrow(("status", "dispute_resolved"), ("disputeResolution", resolution),
            ("disputeResolvedAt", "2026-09-21T08:00:00.0000000Z"));
        foreach (var (key, value) in extra)
        {
            escrow[key] = S(value);
        }

        return escrow;
    }

    private void TheVerdictWriteFindsItDecided()
        => _dynamoDb.UpdateItemAsync(
                Arg.Is<UpdateItemRequest>(u => u.TableName == EscrowsTable && u.ConditionExpression.StartsWith("#status = :disputed")),
                Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("decided"));

    [Fact]
    public async Task ResolveDispute_ReplayOfAStuckVerdict_WithoutDisposition_Returns422Admin015()
    {
        // A verdict recorded before 1.21.0 whose goods are moving: the admin is asked to choose.
        TableReads(EscrowsTable, RecordedVerdict("buyer_wins"));
        TableReads(OrdersTable, OrderItem("in_transit"));
        TheVerdictWriteFindsItDecided();

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_015");
        await _dynamoDb.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_ReplayOfAVerdictNothingFits_SaysItCannotChange()
    {
        // A recorded verdict cannot become the other one: the message must not offer it.
        TableReads(EscrowsTable, RecordedVerdict("farmer_wins"));
        TableReads(OrdersTable, OrderItem("cancelled"));
        TheVerdictWriteFindsItDecided();

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("farmer_wins", "settle_now")), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_016").And.Contain("cannot change").And.NotContain("choose the other verdict");
        Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync))
            .Should().NotContain(u => u.TableName == EscrowsTable && u.ConditionExpression.StartsWith("#status = :resolved"));
    }

    // ===== FUP-64: settle_as_is, the admin exit of a verdict no goods disposition fits =====

    private static Dictionary<string, AttributeValue> DeliveryWithVerdict(string status, string verdict)
    {
        var delivery = DeliveryItem(status);
        delivery["disputeResolution"] = S(verdict);
        return delivery;
    }

    [Fact]
    public async Task ResolveDispute_NoGoodsChoiceFits_WithoutDisposition_Returns422Admin015_OfferingSettleAsIs()
    {
        // The order already shows a payout: no goods choice fits a buyer_wins, but its refund is safe.
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, OrderItem("settled"));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_015").And.Contain("\"field\":\"disposition\"").And.Contain("settle_as_is");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_SettleAsIs_RecordedWithTheVerdict_Audited_ClosesTheLiveOrder_LeavesTheDelivery()
    {
        // buyer_wins, but the delivery carries farmer_wins from an earlier verdict: no goods choice fits.
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, OrderItem("in_transit", "delivery-9"));
        TableReads(DeliveriesTable, DeliveryWithVerdict("disputed", "farmer_wins"));
        OrderAdvanceReturns("dispute_resolved");
        var writes = new List<string>();
        _dynamoDb.When(d => d.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>()))
            .Do(c => writes.Add(((UpdateItemRequest)c[0]).TableName));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("buyer_wins", "settle_as_is")), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"disposition\":\"settle_as_is\"").And.Contain("refunds the buyer");
        writes.Should().Equal(EscrowsTable, OrdersTable);
        var updates = Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync));
        var verdict = updates.Single(u => u.TableName == EscrowsTable);
        verdict.ConditionExpression.Should().Be("#status = :disputed AND attribute_not_exists(#manualPayout) AND attribute_not_exists(#lock)");
        verdict.ExpressionAttributeValues[":disposition"].S.Should().Be("settle_as_is");
        verdict.ExpressionAttributeValues[":dispositionReason"].S.Should().Be(Reason);
        var order = updates.Single(u => u.TableName == OrdersTable);
        order.ExpressionAttributeValues[":from"].S.Should().Be("in_transit");
        order.ExpressionAttributeValues[":to"].S.Should().Be("dispute_resolved");

        var puts = Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync));
        var choiceRow = puts.Single(p => p.TableName == AuditTable && p.Item["action"].S == "dispute_resolved_settled_as_is");
        choiceRow.Item["actor"].S.Should().Be("admin-1");
        choiceRow.Item["metadata"].S.Should().Be($"disposition=settle_as_is;reason={Reason};legs=delivery:verdict:farmer_wins");
        choiceRow.ConditionExpression.Should().Be("attribute_not_exists(escrowId)");
        puts.Should().ContainSingle(p => p.TableName == TxAuditTable && p.Item["entityType"].S == "escrow"
                                         && p.Item["action"].S == "dispute_resolved_settled_as_is" && p.Item["actor"].S == "admin-1");
        puts.Should().ContainSingle(p => p.TableName == TxAuditTable && p.Item["entityType"].S == "order"
                                         && p.Item["action"].S == "dispute_resolved" && p.Item["actor"].S == "system"
                                         && p.Item["metadata"].S == "resolution=buyer_wins;disposition=settle_as_is");
        puts.Should().NotContain(p => p.TableName == TxAuditTable && p.Item["entityType"].S == "delivery");
        LabelPuts.Should().ContainSingle().Subject.Item["disposition"].S.Should().Be("settle_as_is");
    }

    [Fact]
    public async Task ResolveDispute_ReplayTurnsAStuckWaitIntoSettleAsIs_OnceTheGoodsWereHandedOver()
    {
        // FUP-64: the wait's order was cancelled after its goods were delivered; the farmer_wins settles as it is.
        TableReads(EscrowsTable, RecordedVerdict("farmer_wins",
            ("disputeDisposition", "wait_for_delivery"), ("disputeDispositionAt", "2026-09-21T08:00:00.0000000Z")));
        TableReads(OrdersTable, OrderItem("cancelled", "delivery-9"));
        TableReads(DeliveriesTable, DeliveryItem("delivered"));
        TheVerdictWriteFindsItDecided();

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("farmer_wins", "settle_as_is")), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"disposition\":\"settle_as_is\"").And.Contain("releases the funds to the farmer");
        var updates = Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync));
        var choice = updates.Single(u => u.TableName == EscrowsTable && u.ConditionExpression.StartsWith("#status = :resolved"));
        choice.ExpressionAttributeValues[":disposition"].S.Should().Be("settle_as_is");
        choice.ConditionExpression.Should().EndWith("AND #disposition = :previous");
        choice.ExpressionAttributeValues[":previous"].S.Should().Be("wait_for_delivery");
        // The cancelled order stays as it is, and so does the delivery.
        updates.Should().NotContain(u => u.TableName == OrdersTable || u.TableName == DeliveriesTable);
        Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync))
            .Should().ContainSingle(p => p.TableName == AuditTable && p.Item["action"].S == "dispute_resolved_settled_as_is");
    }

    [Fact]
    public async Task ResolveDispute_ReplayOfARecordedSettleAsIs_RecordsNothingNew()
    {
        TableReads(EscrowsTable, RecordedVerdict("buyer_wins",
            ("disputeDisposition", "settle_as_is"), ("disputeDispositionReason", Reason),
            ("disputeDispositionAt", "2026-09-21T08:00:00.0000000Z")));
        // The first run flagged the settled order already.
        var flagged = OrderItem("settled");
        flagged["disputeOverrideAt"] = S("2026-09-21T08:00:01.0000000Z");
        TableReads(OrdersTable, flagged);
        TheVerdictWriteFindsItDecided();
        // The choice's escrow-audit row is already there.
        _dynamoDb.PutItemAsync(
                Arg.Is<PutItemRequest>(p => p.TableName == AuditTable && p.Item["action"].S == "dispute_resolved_settled_as_is"),
                Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("exists"));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("buyer_wins", "settle_as_is")), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"disposition\":\"settle_as_is\"");
        Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync))
            .Should().NotContain(u => u.TableName == EscrowsTable && u.ConditionExpression.StartsWith("#status = :resolved"));
        Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync)).Should().NotContain(u => u.TableName == OrdersTable);
        Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync))
            .Should().NotContain(p => p.TableName == TxAuditTable && p.Item["action"].S == "dispute_resolved_settled_as_is");
    }

    [Fact]
    public async Task ResolveDispute_SettleAsIs_BuyerWinsOnASettledOrder_FlagsItSoItsContactCloses()
    {
        // FUP-64 review: the refund leaves the order at settled, whose contact is open; the removed override flagged it.
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, OrderItem("settled"));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("buyer_wins", "settle_as_is")), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var flag = Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync)).Single(u => u.TableName == OrdersTable);
        flag.ExpressionAttributeValues.Values.Select(v => v.S).Should().Contain(new[] { "admin-1", Reason, "escrow-9" });
        flag.ExpressionAttributeNames.Values.Should().Contain("disputeOverrideAt").And.NotContain("status");
    }

    /// <summary>A disputed ledger escrow (every leg held), so a split can be recorded on it.</summary>
    private static Dictionary<string, AttributeValue> LedgerDisputedEscrow(params (string Key, string Value)[] extra)
    {
        var item = DisputedEscrow(extra);
        item["buyerId"] = S("buyer-9");
        item["farmerId"] = S("farmer-9");
        item["truckerId"] = S("trucker-9");
        item["amount"] = Num("17250");
        item["farmerPayout"] = Num("15000");
        item["truckerPayout"] = Num("1500");
        item["commission"] = Num("750");
        item["version"] = Num("4");
        item["settlementModel"] = S("ledger");
        item["legStatus"] = new AttributeValue
        {
            M = new Dictionary<string, AttributeValue> { ["crop"] = S("held"), ["transport"] = S("held"), ["commission"] = S("held") }
        };
        item["refundedTotal"] = Num("0");
        item["releasedTotal"] = Num("0");
        return item;
    }

    private static object SplitBody(string? notes) => new
    {
        resolution = "partial_refund",
        action = "split",
        farmerAmount = 9000.00m,
        truckerAmount = 1500.00m,
        buyerRefund = 6000.00m,
        notes
    };

    [Fact]
    public async Task ResolveDispute_ANewSplitNoDispositionFits_Returns422Admin016_NeverOffersSettleAsIs()
    {
        // FUP-64 review: a split mirrors as farmer_wins, and this farmer_wins would take settle_as_is (the delivery was
        // confirmed, the order cancelled since). A split never does (400 ADMIN_014), so it must not be offered.
        TableReads(EscrowsTable, LedgerDisputedEscrow(("deliveryConfirmedAt", "2026-09-19T12:00:00Z")));
        TableReads(OrdersTable, OrderItem("cancelled"));

        var response = await WithMirrorTables().FunctionHandler(ResolveRequest(SplitBody(Reason)), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_016").And.Contain("a split is never settled as it is")
            .And.Contain("choose the other verdict").And.NotContain("ADMIN_015");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());

        // The same order as farmer_wins is offered the exit, so the split's answer is the split's own.
        var single = await WithMirrorTables().FunctionHandler(
            ResolveRequest(new { resolution = "farmer_wins", action = "release" }), _context);
        single.Body.Should().Contain("ADMIN_015").And.Contain("settle_as_is");
    }

    [Fact]
    public async Task ResolveDispute_ANewSplitWithTheEscrowsUnreadable_StillAnswersAdmin016_NotA503()
    {
        // FUP-64 delta review: a split never takes settle_as_is, so the order's other escrows are not read for it.
        TableReads(EscrowsTable, LedgerDisputedEscrow(("deliveryConfirmedAt", "2026-09-19T12:00:00Z")));
        TableReads(OrdersTable, OrderItem("cancelled"));
        _dynamoDb.QueryAsync(
                Arg.Is<QueryRequest>(q => q.TableName == EscrowsTable
                                          && (q.IndexName == "OrderIndex"
                                              || q.ExpressionAttributeValues.Values.Any(v => v.S == "escrow-order-order-9"))),
                Arg.Any<CancellationToken>())
            .ThrowsAsync(new AmazonDynamoDBException("escrows down"));

        var response = await WithMirrorTables().FunctionHandler(ResolveRequest(SplitBody(Reason)), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_016").And.Contain("a split is never settled as it is");
    }

    [Fact]
    public async Task ResolveDispute_SettleAsIs_FarmerWinsOnASecondEscrow_WhileTheOrdersOwnHoldsTheMoney_Returns422Admin016()
    {
        // FUP-64 delta review: FUP-41 refunds a double escrow, never releases it.
        TableReads(EscrowsTable, DisputedEscrow(("deliveryConfirmedAt", "2026-09-19T12:00:00Z")));
        TableReads(OrdersTable, OrderItem("cancelled"));
        _dynamoDb.QueryAsync(
                Arg.Is<QueryRequest>(q => q.TableName == EscrowsTable
                                          && q.ExpressionAttributeValues.Values.Any(v => v.S == "escrow-order-order-9")),
                Arg.Any<CancellationToken>())
            .Returns(new QueryResponse
            {
                Items = [new Dictionary<string, AttributeValue>
                {
                    { "escrowId", S("escrow-order-order-9") }, { "createdAt", S("2026-09-18T10:00:00Z") }, { "status", S("escrowed") },
                    { "orderId", S("order-9") }
                }]
            });

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("farmer_wins", "settle_as_is")), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_016").And.Contain("second payment").And.Contain("never released");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ResolveDispute_ARecordedSplitReplayedOverANoFitOrder_Returns422Admin016_ItCannotChange()
    {
        // FUP-174's replay of the recorded split, after the order was cancelled: no loop through ADMIN_015.
        var recorded = LedgerDisputedEscrow(("deliveryConfirmedAt", "2026-09-19T12:00:00Z"));
        recorded["status"] = S("dispute_resolved");
        recorded["disputeResolution"] = S("partial_refund");
        recorded["disputeResolvedAt"] = S("2026-09-21T08:00:00.0000000Z");
        recorded["verdictAmounts"] = new AttributeValue
        {
            M = new Dictionary<string, AttributeValue> { ["farmerAmount"] = Num("9000"), ["truckerAmount"] = Num("1500"), ["buyerRefund"] = Num("6000") }
        };
        TableReads(EscrowsTable, recorded);
        TableReads(OrdersTable, OrderItem("cancelled"));
        TheVerdictWriteFindsItDecided();

        var response = await WithMirrorTables().FunctionHandler(ResolveRequest(SplitBody(null)), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_016").And.Contain("a split is never settled as it is").And.Contain("cannot change");
        Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync))
            .Should().NotContain(u => u.TableName == EscrowsTable && u.ConditionExpression.StartsWith("#status = :resolved"));
        Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync)).Should().NotContain(u => u.TableName == OrdersTable);
    }

    [Fact]
    public async Task ResolveDispute_SettleAsIsWithASplit_Returns400Admin014_NothingRead()
    {
        var response = await WithMirrorTables().FunctionHandler(ResolveRequest(new
        {
            resolution = "partial_refund",
            action = "split",
            disposition = "settle_as_is",
            reason = Reason,
            farmerAmount = 10m,
            truckerAmount = 0m,
            buyerRefund = 0m
        }), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_014").And.Contain("\"field\":\"disposition\"").And.Contain("settle_as_is");
        await _dynamoDb.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
    }

    [Theory]
    // A goods choice fits: settle_as_is is not for this case.
    [InlineData("buyer_wins", "in_transit", null, null, "return_to_farmer or delivered_anyway")]
    // A farmer is never paid for goods nothing shows left the farm (no admin exit; escalate).
    [InlineData("farmer_wins", "cancelled", null, null, "nothing shows the goods left the farm")]
    // The goods went back to the farmer under the other verdict.
    [InlineData("farmer_wins", "dispute_resolved", "cancelled", "buyer_wins", "the goods went back to the farmer")]
    // The order shows a payout: a release could pay twice.
    [InlineData("farmer_wins", "settled", "delivered", null, "pay the farmer twice")]
    public async Task ResolveDispute_SettleAsIsThatDoesNotFit_Returns422Admin016_NothingWritten(
        string resolution, string orderStatus, string? deliveryStatus, string? deliveryVerdict, string says)
    {
        TableReads(EscrowsTable, DisputedEscrow());
        TableReads(OrdersTable, OrderItem(orderStatus, deliveryStatus == null ? null : "delivery-9"));
        if (deliveryStatus != null)
        {
            TableReads(DeliveriesTable, deliveryVerdict == null ? DeliveryItem(deliveryStatus) : DeliveryWithVerdict(deliveryStatus, deliveryVerdict));
        }

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody(resolution, "settle_as_is")), _context);

        response.StatusCode.Should().Be(422);
        response.Body.Should().Contain("ADMIN_016").And.Contain(says);
        await _dynamoDb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
        await _dynamoDb.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ListEscrows_ShowsTheRecordedDisposition()
    {
        var db = ListDb();
        var item = RecordedVerdict("farmer_wins", ("disputeId", "dispute-1"), ("disputeReason", "not_delivered"),
            ("disputeCreatedAt", "2026-09-20T10:00:00Z"), ("disputeDisposition", "wait_for_delivery"),
            ("disputeDispositionReason", Reason), ("disputeDispositionBy", "admin-1"),
            ("disputeDispositionAt", "2026-09-21T08:00:00.0000000Z"));
        item["buyerId"] = S("buyer-1");
        item["farmerId"] = S("farmer-1");
        item["amount"] = Num("100");
        // FUP-80: the awaiting-settlement tab reads the dispute_resolved partition of StatusExpiresIndex.
        db.QueryAsync(
                Arg.Is<QueryRequest>(q => q.IndexName == EscrowStatusIndex
                                          && q.ExpressionAttributeValues[":status"].S == "dispute_resolved"),
                Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = [item], LastEvaluatedKey = new Dictionary<string, AttributeValue>() });
        var fn = new AdminFunction(db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable);

        var response = await fn.FunctionHandler(AdminGetWithQuery("/admin/escrows",
            new Dictionary<string, string> { { "status", "dispute_resolved" } }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"disposition\":\"wait_for_delivery\"")
            .And.Contain($"\"dispositionReason\":\"{Reason}\"")
            .And.Contain("\"dispositionBy\":\"admin-1\"");
    }

    [Fact]
    public async Task ResolveDispute_ReplayTurnsAWaitIntoSettleNow_RecordsTheNewChoiceFirst()
    {
        TableReads(EscrowsTable, RecordedVerdict("farmer_wins",
            ("disputeDisposition", "wait_for_delivery"), ("disputeDispositionAt", "2026-09-21T08:00:00.0000000Z")));
        TableReads(OrdersTable, OrderItem("in_transit", "delivery-9"));
        TableReads(DeliveriesTable, DeliveryItem("inTransit"));
        TheVerdictWriteFindsItDecided();
        OrderAdvanceReturns("dispute_resolved");

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("farmer_wins", "settle_now")), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("\"disposition\":\"settle_now\"").And.Contain("\"status\":\"dispute_resolved\"");
        var updates = Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync));
        var choice = updates.Single(u => u.TableName == EscrowsTable && u.ConditionExpression.StartsWith("#status = :resolved"));
        choice.ConditionExpression.Should().Contain("attribute_not_exists(#lock)").And.Contain("attribute_not_exists(#manualPayout)");
        choice.ExpressionAttributeValues[":disposition"].S.Should().Be("settle_now");
        choice.ExpressionAttributeValues[":resolution"].S.Should().Be("farmer_wins");
        // Never last-writer-wins: the write requires the choice this request read.
        choice.ConditionExpression.Should().EndWith("AND #disposition = :previous");
        choice.ExpressionAttributeValues[":previous"].S.Should().Be("wait_for_delivery");
        // SIM-29: the admin reads return the disposition, so recording it adds to the version.
        choice.UpdateExpression.Should().EndWith(" ADD #version :one");
        choice.ExpressionAttributeNames["#version"].Should().Be("version");
        choice.ExpressionAttributeValues[":one"].N.Should().Be("1");
        updates.Single(u => u.TableName == DeliveriesTable).ExpressionAttributeValues[":cancelReason"].S
            .Should().Be("dispute_farmer_wins");
        updates.Single(u => u.TableName == OrdersTable).ExpressionAttributeValues[":to"].S.Should().Be("dispute_resolved");
        Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync))
            .Should().ContainSingle(p => p.TableName == AuditTable && p.Item["action"].S == "dispute_resolved_settled_early");
        // FRD-18: the replay re-ensures the verdict's label at the verdict's key, with the choice it applies.
        var label = LabelPuts.Should().ContainSingle().Subject.Item;
        label["timestamp"].S.Should().Be("2026-09-21T08:00:00.0000005Z");
        label["labelOutcome"].S.Should().Be("farmer_wins");
        label["disposition"].S.Should().Be("settle_now");
        label["labelReason"].S.Should().Be(Reason);
    }

    [Fact]
    public async Task ResolveDispute_ReplayWithADispositionWhileASettlementRuns_Returns409Admin010()
    {
        TableReads(EscrowsTable, RecordedVerdict("farmer_wins"));
        TableReads(OrdersTable, OrderItem("in_transit"));
        TheVerdictWriteFindsItDecided();
        _dynamoDb.UpdateItemAsync(
                Arg.Is<UpdateItemRequest>(u => u.TableName == EscrowsTable && u.ConditionExpression.StartsWith("#status = :resolved")),
                Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("locked"));

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(DispositionBody("farmer_wins", "settle_now")), _context);

        response.StatusCode.Should().Be(409);
        response.Body.Should().Contain("ADMIN_010").And.Contain("another admin");
        await _dynamoDb.DidNotReceive().UpdateItemAsync(
            Arg.Is<UpdateItemRequest>(u => u.TableName == OrdersTable || u.TableName == DeliveriesTable), Arg.Any<CancellationToken>());
        // Nothing was recorded when this request read the escrow: a concurrent first choice wins.
        Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync))
            .Single(u => u.TableName == EscrowsTable && u.ConditionExpression.StartsWith("#status = :resolved"))
            .ConditionExpression.Should().EndWith("AND attribute_not_exists(#disposition)");
    }

    [Fact]
    public async Task ResolveDispute_ReplayOfTheSameDisposition_FinishesTheLegs_WithoutASecondChoiceRow()
    {
        // The first run recorded the choice and cancelled the delivery, then the order write failed.
        TableReads(EscrowsTable, RecordedVerdict("buyer_wins",
            ("disputeDisposition", "return_to_farmer"), ("disputeDispositionReason", Reason),
            ("disputeDispositionAt", "2026-09-21T08:00:00.0000000Z")));
        TableReads(OrdersTable, OrderItem("in_transit", "delivery-9"));
        var cancelled = DeliveryItem("cancelled");
        cancelled["disputeResolution"] = S("buyer_wins");
        TableReads(DeliveriesTable, cancelled);
        TheVerdictWriteFindsItDecided();
        OrderAdvanceReturns("dispute_resolved");

        var response = await WithMirrorTables().FunctionHandler(
            ResolveRequest(new { resolution = "buyer_wins", action = "refund" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var updates = Calls<UpdateItemRequest>(nameof(IAmazonDynamoDB.UpdateItemAsync));
        updates.Should().NotContain(u => u.TableName == DeliveriesTable);
        updates.Should().NotContain(u => u.TableName == EscrowsTable && u.ConditionExpression.StartsWith("#status = :resolved"));
        updates.Single(u => u.TableName == OrdersTable).ExpressionAttributeValues[":to"].S.Should().Be("dispute_resolved");
        // The choice row is re-ensured at its deterministic key: a conditional put, never a second row.
        var choiceRow = Calls<PutItemRequest>(nameof(IAmazonDynamoDB.PutItemAsync))
            .Single(p => p.TableName == AuditTable && p.Item["action"].S == "dispute_resolved_goods_returned");
        choiceRow.Item["timestamp"].S.Should().Be("2026-09-21T08:00:00.0000004Z");
        choiceRow.ConditionExpression.Should().Be("attribute_not_exists(escrowId)");
    }

    // ──────────────────────────────────────────────
    // Manual payout queue (ESC-02)
    // ──────────────────────────────────────────────

    private static APIGatewayProxyRequest AdminGroupRequest(
        string method, string path, string? body = null, Dictionary<string, string>? query = null)
    {
        // Admin-pool tokens carry cognito:groups; money-affecting routes require the group.
        var authorizer = new APIGatewayCustomAuthorizerContext
        {
            { "sub", "admin-1" },
            { "cognito:groups", "admin" },
        };
        return new APIGatewayProxyRequest
        {
            HttpMethod = method,
            Path = path,
            Body = body,
            QueryStringParameters = query,
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };
    }

    private static Dictionary<string, AttributeValue> QueuedRefundEscrowItem() => new()
    {
        ["escrowId"] = S("escrow-order-ord-7"),
        ["createdAt"] = S("2026-10-01T10:00:00Z"),
        ["orderId"] = S("ord-7"),
        ["buyerId"] = S("buyer-7"),
        ["farmerId"] = S("farmer-7"),
        ["status"] = S("escrowed"),
        ["amount"] = Num("20000"),
        ["farmerPayout"] = Num("19500"),
        ["commission"] = Num("500"),
        ["currency"] = S("ETB"),
        ["settlementLock"] = S("refund"),
        ["manualPayout"] = S("open"),
        ["manualPayoutQueuedAt"] = S("2026-10-02T09:00:00Z"),
        ["manualPayoutOp"] = S("refund"),
        ["manualPayoutReason"] = S("PAYOUT_NOT_SUPPORTED"),
        ["manualPayoutFromStatus"] = S("escrowed"),
        ["manualBuyerStatus"] = S("pending"),
    };

    private static Dictionary<string, AttributeValue> BuyerUserItem() => new()
    {
        ["userId"] = S("buyer-7"),
        ["phoneNumber"] = S("+251911000007"),
        ["displayName"] = S("Sara"),
        ["role"] = S("buyer"),
        ["woreda"] = S("w"),
        ["isPhoneVerified"] = new AttributeValue { BOOL = true },
        ["createdAt"] = S("2026-01-01T00:00:00Z"),
        ["updatedAt"] = S("2026-01-01T00:00:00Z"),
    };

    private static AdminFunction PayoutFunction(IAmazonDynamoDB db) =>
        new(db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, TxAuditTable, IdempotencyTable);

    [Fact]
    public async Task ManualPayouts_List_QueriesTheIndexAndMapsLegs()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        db.QueryAsync(Arg.Is<QueryRequest>(q => q.IndexName == "ManualPayoutIndex"), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = new List<Dictionary<string, AttributeValue>> { QueuedRefundEscrowItem() } });
        db.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse { Item = BuyerUserItem() });

        var response = await PayoutFunction(db).FunctionHandler(
            AdminGroupRequest("GET", "/admin/payouts/manual", query: new Dictionary<string, string> { { "limit", "10" } }),
            _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("\"payouts\"")
            .And.Contain("escrow-order-ord-7")
            .And.Contain("\"op\":\"refund\"")
            .And.Contain("\"ref\":\"buyer\"")
            .And.Contain("251911000007")
            .And.Contain("\"payeeVerified\":true");
        await db.Received(1).QueryAsync(
            Arg.Is<QueryRequest>(q => q.IndexName == "ManualPayoutIndex" && q.ScanIndexForward == true && q.Limit == 10),
            Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ManualPayouts_Complete_ClosesRefundAndEmitsAudits()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = new List<Dictionary<string, AttributeValue>> { QueuedRefundEscrowItem() } });
        db.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse { Item = BuyerUserItem() });
        db.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>()).Returns(new UpdateItemResponse());
        db.PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>()).Returns(new PutItemResponse());
        db.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .Returns(new TransactWriteItemsResponse());

        var response = await PayoutFunction(db).FunctionHandler(
            AdminGroupRequest("POST", "/admin/payouts/escrow-order-ord-7/buyer/complete",
                JsonSerializer.Serialize(new { externalRef = "TB-REF-0009" })),
            _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("\"escrowStatus\":\"refunded\"").And.Contain("TB-REF-0009");
        // FUP-05: the close and the reference item commit together.
        await db.Received(1).TransactWriteItemsAsync(
            Arg.Is<TransactWriteItemsRequest>(t =>
                t.TransactItems.Count == 2
                && t.TransactItems[0].Update.TableName == EscrowsTable
                && t.TransactItems[0].Update.ExpressionAttributeValues[":newStatus"].S == "refunded"
                && t.TransactItems[0].Update.ExpressionAttributeValues[":ref"].S == "TB-REF-0009"
                && t.TransactItems[0].Update.ExpressionAttributeValues[":paidBy"].S == "admin-1"
                && t.TransactItems[0].Update.UpdateExpression.Contains("REMOVE #marker")
                && t.TransactItems[1].Put.TableName == IdempotencyTable
                && t.TransactItems[1].Put.Item["idempotencyKey"].S == "payout-ref#TB-REF-0009"),
            Arg.Any<CancellationToken>());
        await db.Received().PutItemAsync(
            Arg.Is<PutItemRequest>(p => p.TableName == AuditTable && p.Item["action"].S == "manual_payout_paid"),
            Arg.Any<CancellationToken>());
        await db.Received().PutItemAsync(
            Arg.Is<PutItemRequest>(p => p.TableName == AuditTable && p.Item["action"].S == "refund"
                                        && p.Item["metadata"].S == "manual"),
            Arg.Any<CancellationToken>());
        await db.Received().PutItemAsync(
            Arg.Is<PutItemRequest>(p => p.TableName == TxAuditTable && p.Item["action"].S == "admin_manual_payout"
                                        && p.Item["transactionId"].S == "ord-7"),
            Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ManualPayouts_Complete_Replay_ReEnsuresAuditRows_NoSecondTxAudit()
    {
        // The refund already closed (marker gone, refunded) with this reference, but the audit
        // writes after the close may have failed: the replay re-ensures them with conditional
        // puts at deterministic keys and writes no second transaction-audit row.
        var closed = QueuedRefundEscrowItem();
        closed.Remove("manualPayout");
        closed["status"] = S("refunded");
        closed["manualBuyerStatus"] = S("paid");
        closed["manualBuyerRef"] = S("TB-REF-0009");
        closed["manualBuyerPaidBy"] = S("admin-1");
        closed["manualBuyerPaidAt"] = S("2026-10-02T10:00:00.0000000Z");
        var db = Substitute.For<IAmazonDynamoDB>();
        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = new List<Dictionary<string, AttributeValue>> { closed } });
        db.PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>()).Returns(new PutItemResponse());

        var response = await PayoutFunction(db).FunctionHandler(
            AdminGroupRequest("POST", "/admin/payouts/escrow-order-ord-7/buyer/complete",
                JsonSerializer.Serialize(new { externalRef = "TB-REF-0009" })),
            _context);

        response.StatusCode.Should().Be(200);
        response.Body.Should().Contain("\"alreadyRecorded\":true").And.Contain("\"escrowStatus\":\"refunded\"");
        await db.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
        await db.Received(1).PutItemAsync(
            Arg.Is<PutItemRequest>(p => p.TableName == AuditTable && p.Item["action"].S == "manual_payout_paid"
                                        && p.Item["timestamp"].S == "2026-10-02T10:00:00.0000000Z"
                                        && p.ConditionExpression == "attribute_not_exists(escrowId)"),
            Arg.Any<CancellationToken>());
        await db.Received(1).PutItemAsync(
            Arg.Is<PutItemRequest>(p => p.TableName == AuditTable && p.Item["action"].S == "refund"
                                        && p.Item["timestamp"].S == "2026-10-02T10:00:00.0000001Z"
                                        && p.ConditionExpression == "attribute_not_exists(escrowId)"),
            Arg.Any<CancellationToken>());
        await db.DidNotReceive().PutItemAsync(
            Arg.Is<PutItemRequest>(p => p.TableName == TxAuditTable), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ManualPayouts_Complete_RoleClaimOnly_Returns403_NoWrite()
    {
        // A marketplace token that merely claims role=admin is not in the admin group and is
        // not an admin profile either: refused before the escrow is even read.
        var db = Substitute.For<IAmazonDynamoDB>();
        db.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse { Item = new Dictionary<string, AttributeValue>() });
        var authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "role", "admin" } };
        var request = new APIGatewayProxyRequest
        {
            HttpMethod = "POST",
            Path = "/admin/payouts/escrow-order-ord-7/buyer/complete",
            Body = JsonSerializer.Serialize(new { externalRef = "TB-REF-0009" }),
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer },
        };

        var response = await PayoutFunction(db).FunctionHandler(request, _context);

        response.StatusCode.Should().Be(403);
        response.Body.Should().Contain("ESCROW_015");
        await db.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
        await db.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ManualPayouts_Complete_BadJson_Returns400()
    {
        var db = Substitute.For<IAmazonDynamoDB>();

        var response = await PayoutFunction(db).FunctionHandler(
            AdminGroupRequest("POST", "/admin/payouts/escrow-order-ord-7/buyer/complete", "{not json"), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_005");
    }

    [Fact]
    public async Task ManualPayouts_Complete_EmptyReference_Returns400Escrow037_NoRead()
    {
        var db = Substitute.For<IAmazonDynamoDB>();

        var response = await PayoutFunction(db).FunctionHandler(
            AdminGroupRequest("POST", "/admin/payouts/escrow-order-ord-7/buyer/complete",
                JsonSerializer.Serialize(new { externalRef = "" })),
            _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ESCROW_037");
        await db.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
    }

    [Theory]
    [InlineData("/admin/payouts/escrow-order-ord-7/platform/complete")]
    [InlineData("/admin/payouts/bad%20id/buyer/complete")]
    public async Task ManualPayouts_Complete_UnknownLegOrBadId_Returns404(string path)
    {
        var db = Substitute.For<IAmazonDynamoDB>();

        var response = await PayoutFunction(db).FunctionHandler(
            AdminGroupRequest("POST", path, JsonSerializer.Serialize(new { externalRef = "TB-REF-0009" })), _context);

        response.StatusCode.Should().Be(404);
        response.Body.Should().Contain("ESCROW_035");
        await db.DidNotReceive().QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ManualPayouts_Complete_UnknownEscrow_Returns404Escrow016()
    {
        var db = Substitute.For<IAmazonDynamoDB>();
        db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = new List<Dictionary<string, AttributeValue>>() });

        var response = await PayoutFunction(db).FunctionHandler(
            AdminGroupRequest("POST", "/admin/payouts/escrow-e2e-missing/farmer/complete",
                JsonSerializer.Serialize(new { externalRef = "E2E-NOT-A-REAL-REF" })),
            _context);

        response.StatusCode.Should().Be(404);
        response.Body.Should().Contain("ESCROW_016");
        await db.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task ManualPayouts_WithoutEscrowTables_Returns503()
    {
        var response = await _function.FunctionHandler(AdminGroupRequest("GET", "/admin/payouts/manual"), _context);

        response.StatusCode.Should().Be(503);
        response.Body.Should().Contain("ADMIN_004");
    }
}
