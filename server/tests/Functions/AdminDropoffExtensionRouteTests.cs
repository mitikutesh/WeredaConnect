using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// FUP-339 (spec E7): <c>POST /admin/orders/{orderId}/extend-dropoff</c> through the admin Lambda with the DynamoDB
/// requests captured: one transaction (the order with the new T8, its stamp, the deadline index the repository derives,
/// and the audit row), its conditions, once only, the bound, the refusals before any write, the replay, and the
/// extension on <c>GET /admin/transactions/{orderId}</c>.
/// </summary>
public class AdminDropoffExtensionRouteTests
{
    private const string UsersTable = "users-test";
    private const string OrdersTable = "orders-test";
    private const string EscrowsTable = "escrows-test";
    private const string DeliveriesTable = "deliveries-test";
    private const string AuditTable = "escrow-audit-test";
    private const string TxAuditTable = "transaction-audit-test";
    private const string OrderId = "ord-339";
    private const string Deadline = "2026-12-09T04:00:00.0000000Z";
    private const string Reason = "Trucker called: the axle broke near Adama, a mechanic comes tomorrow.";
    private static readonly DateTime Now = new(2026, 12, 8, 8, 0, 0, DateTimeKind.Utc);

    private readonly IAmazonDynamoDB _db = Substitute.For<IAmazonDynamoDB>();
    private readonly TestLambdaContext _context = new();
    private readonly List<TransactWriteItemsRequest> _transactions = new();
    private Dictionary<string, AttributeValue> _order = OnTheRoad();

    public AdminDropoffExtensionRouteTests()
    {
        _db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>()).Returns(ci =>
        {
            var request = ci.Arg<QueryRequest>();
            var row = request.TableName == OrdersTable && request.IndexName == null ? _order : null;
            return new QueryResponse
            {
                Items = row == null ? new List<Dictionary<string, AttributeValue>>() : new List<Dictionary<string, AttributeValue>> { new(row) },
                LastEvaluatedKey = new Dictionary<string, AttributeValue>()
            };
        });
        _db.TransactWriteItemsAsync(Arg.Do<TransactWriteItemsRequest>(_transactions.Add), Arg.Any<CancellationToken>())
            .Returns(new TransactWriteItemsResponse());
        _db.BatchGetItemAsync(Arg.Any<BatchGetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new BatchGetItemResponse
            {
                Responses = new Dictionary<string, List<Dictionary<string, AttributeValue>>>(),
                UnprocessedKeys = new Dictionary<string, KeysAndAttributes>()
            });
    }

    private static AttributeValue S(string value) => new() { S = value };

    private static AttributeValue N(string value) => new() { N = value };

    /// <summary>Picked up, on the road, waiting for its drop-off judgement at T8 (20 hours from now), never extended.</summary>
    private static Dictionary<string, AttributeValue> OnTheRoad() => new()
    {
        ["orderId"] = S(OrderId),
        ["createdAt"] = S("2026-12-01T09:00:00.0000000Z"),
        ["status"] = S("in_transit"),
        ["version"] = N("9"),
        ["buyerId"] = S("buyer-9"),
        ["farmerId"] = S("farmer-9"),
        ["truckerId"] = S("trucker-9"),
        ["tripId"] = S("trip-9"),
        ["activeDeliveryId"] = S("del-9"),
        [OrderCommitment.FulfillmentField] = S(OrderCommitment.Fulfillment.Trucker),
        [DropoffJudgement.Field] = S(DropoffJudgement.Outcome.Pending),
        [DropoffJudgement.DeadlineField] = S(Deadline),
        [OrderDeadlines.AtField] = S("2026-12-09T04:01:00.0000000Z"),
        [OrderDeadlines.KindField] = S(OrderDeadlines.Kind.DeliveryOverdue),
        [OrderDeadlines.ShardField] = S(OrderDeadlines.Shard)
    };

    private static AttributeValue Extended(int fromVersion = 9) => new()
    {
        M = new Dictionary<string, AttributeValue>
        {
            [DropoffExtension.StampAt] = S("2026-12-08T07:00:00.0000000Z"),
            [DropoffExtension.StampHours] = N("24"),
            [DropoffExtension.StampFromDeadlineAt] = S("2026-12-08T04:00:00.0000000Z"),
            [DropoffExtension.StampToDeadlineAt] = S(Deadline),
            [DropoffExtension.StampFromVersion] = N(fromVersion.ToString())
        }
    };

    private AdminFunction Function(bool judgementOn = true, string txAuditTable = TxAuditTable) =>
        new(_db, UsersTable, OrdersTable, EscrowsTable, DeliveriesTable, AuditTable, txAuditTable)
        {
            Clock = () => Now,
            DropoffJudgementOn = judgementOn
        };

    private static string Body(string? reason = Reason, int? expectedVersion = 9, int? hours = 24)
        => JsonSerializer.Serialize(new Dictionary<string, object?> { ["reason"] = reason, ["expectedVersion"] = expectedVersion, ["hours"] = hours });

    private static APIGatewayProxyRequest Post(string? body = null, bool adminGroup = true) => new()
    {
        HttpMethod = "POST",
        Path = $"/admin/orders/{OrderId}/extend-dropoff",
        Body = body ?? Body(),
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = adminGroup
                ? new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "cognito:groups", "admin" } }
                : new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "role", "admin" } }
        }
    };

    private static APIGatewayProxyRequest Get() => new()
    {
        HttpMethod = "GET",
        Path = $"/admin/transactions/{OrderId}",
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "role", "admin" } }
        }
    };

    private static JsonElement Json(APIGatewayProxyResponse response) => JsonDocument.Parse(response.Body).RootElement;

    private static string ErrorCode(APIGatewayProxyResponse response) => Json(response).GetProperty("error").GetProperty("code").GetString()!;

    private static string ErrorMessage(APIGatewayProxyResponse response)
        => Json(response).GetProperty("error").GetProperty("message").GetString()!;

    /// <summary>The alias of an attribute the update sets (<c>#f</c>).</summary>
    private static string Name(Update update, string attribute, string prefix = "#f")
        => update.ExpressionAttributeNames.Single(n => n.Value == attribute && n.Key.StartsWith(prefix, StringComparison.Ordinal)).Key;

    // ===== the extension =====

    [Fact]
    public async Task AnAdmin_ExtendsT8Once_InOneTransaction_WithTheIndexMovedAndTheAuditRow()
    {
        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var body = Json(response);
        body.GetProperty("orderId").GetString().Should().Be(OrderId);
        body.GetProperty("status").GetString().Should().Be("in_transit");
        body.GetProperty("dropoffDeadlineAt").GetString().Should().Be("2026-12-10T04:00:00.0000000Z");
        body.GetProperty("version").GetInt32().Should().Be(10);
        body.GetProperty("alreadyApplied").GetBoolean().Should().BeFalse();
        var extension = body.GetProperty("extension");
        extension.GetProperty("hours").GetInt32().Should().Be(24);
        extension.GetProperty("fromDeadlineAt").GetString().Should().Be(Deadline);
        extension.GetProperty("toDeadlineAt").GetString().Should().Be("2026-12-10T04:00:00.0000000Z");
        extension.GetProperty("at").GetString().Should().Be(OrderCommitment.Iso(Now));

        var items = _transactions.Should().ContainSingle().Subject.TransactItems;
        items.Should().HaveCount(2, "the order and its audit row; no delivery, escrow or reputation row");
        var update = items[0].Update;
        update.TableName.Should().Be(OrdersTable);
        var values = update.ExpressionAttributeValues;
        values[":expectedVersion"].N.Should().Be("9");
        values[":newVersion"].N.Should().Be("10");
        values[":" + Name(update, DropoffJudgement.DeadlineField)[1..]].S.Should().Be("2026-12-10T04:00:00.0000000Z");
        var stamp = values[":" + Name(update, DropoffExtension.Field)[1..]].M;
        stamp[DropoffExtension.StampHours].N.Should().Be("24");
        stamp[DropoffExtension.StampFromVersion].N.Should().Be("9");
        stamp[DropoffExtension.StampFromDeadlineAt].S.Should().Be(Deadline);
        stamp.Should().NotContainKey("reason", "the reason goes only to the audit trail");

        // The deadline index moved by the same write: the cron judges T8 a minute after the new deadline.
        values[":ndAt"].S.Should().Be("2026-12-10T04:01:00.0000000Z");
        values[":ndKind"].S.Should().Be(OrderDeadlines.Kind.DeliveryOverdue);
        values[":ndShard"].S.Should().Be(OrderDeadlines.Shard);

        // Landed only while the order is as read, never extended, and with no drop-off check-in since.
        update.ConditionExpression.Should().Contain("#v = :expectedVersion");
        var conditioned = update.ExpressionAttributeNames.Where(n => n.Key.StartsWith("#c", StringComparison.Ordinal))
            .ToDictionary(n => n.Value, n => values[":" + n.Key[1..]].S);
        conditioned.Should().Equal(new Dictionary<string, string>
        {
            { "status", "in_transit" },
            { DropoffJudgement.Field, DropoffJudgement.Outcome.Pending },
            { DropoffJudgement.DeadlineField, Deadline }
        });
        var absent = update.ExpressionAttributeNames.Where(n => n.Key.StartsWith("#a", StringComparison.Ordinal)).Select(n => n.Value);
        absent.Should().BeEquivalentTo(DropoffExtension.Field, DropoffJudgement.CheckInField);

        var audit = items[1].Put;
        audit.TableName.Should().Be(TxAuditTable);
        audit.ConditionExpression.Should().Be("attribute_not_exists(transactionId)");
        audit.Item["transactionId"].S.Should().Be(OrderId);
        audit.Item["entityType"].S.Should().Be("order");
        audit.Item["action"].S.Should().Be(DropoffExtension.AuditAction);
        audit.Item["actor"].S.Should().Be("admin-1");
        audit.Item["fromState"].S.Should().Be("in_transit");
        audit.Item["toState"].S.Should().Be("in_transit");
        audit.Item["metadata"].S.Should().Be($"from={Deadline};to=2026-12-10T04:00:00.0000000Z;hours=24;reason={Reason}");

        await _db.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
        await _db.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
        Assert.Contains($"{DropoffExtension.LogToken} orderId=", ((TestLambdaLogger)_context.Logger).Buffer.ToString());
    }

    [Theory]
    [InlineData(1)]
    [InlineData(DropoffExtension.MaxHours)]
    public async Task TheBound_IsOneTo48Hours(int hours)
    {
        var response = await Function().FunctionHandler(Post(Body(hours: hours)), _context);

        response.StatusCode.Should().Be(200, response.Body);
        Json(response).GetProperty("extension").GetProperty("hours").GetInt32().Should().Be(hours);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-3)]
    [InlineData(DropoffExtension.MaxHours + 1)]
    [InlineData(168)]
    [InlineData(null)]
    public async Task HoursOutsideTheBound_Is400_AndNothingIsWritten(int? hours)
    {
        var response = await Function().FunctionHandler(Post(Body(hours: hours)), _context);

        response.StatusCode.Should().Be(400);
        ErrorCode(response).Should().Be(DropoffExtension.InvalidCode);
        Json(response).GetProperty("error").GetProperty("field").GetString().Should().Be("hours");
        _transactions.Should().BeEmpty();
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("too short")]
    public async Task AReasonIsRequired_TenTo500Characters(string? reason)
    {
        var response = await Function().FunctionHandler(Post(Body(reason: reason)), _context);

        response.StatusCode.Should().Be(400);
        ErrorCode(response).Should().Be(DropoffExtension.InvalidCode);
        Json(response).GetProperty("error").GetProperty("field").GetString().Should().Be("reason");
        _transactions.Should().BeEmpty();
    }

    [Fact]
    public async Task AReasonOver500Characters_Is400()
    {
        var response = await Function().FunctionHandler(Post(Body(reason: new string('a', 501))), _context);

        response.StatusCode.Should().Be(400);
        Json(response).GetProperty("error").GetProperty("field").GetString().Should().Be("reason");
    }

    [Fact]
    public async Task NoExpectedVersion_Is400()
    {
        var response = await Function().FunctionHandler(Post(Body(expectedVersion: null)), _context);

        response.StatusCode.Should().Be(400);
        Json(response).GetProperty("error").GetProperty("field").GetString().Should().Be("expectedVersion");
    }

    // ===== once only, and the replay =====

    [Fact]
    public async Task ASecondExtension_IsRefused_OnceOnly()
    {
        _order[DropoffExtension.Field] = Extended(fromVersion: 8);

        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(409);
        ErrorCode(response).Should().Be(DropoffExtension.NotAllowedCode);
        ErrorMessage(response).Should().Contain("only once");
        _transactions.Should().BeEmpty();
    }

    [Fact]
    public async Task TheSameRequestAgain_AnswersAlreadyApplied_AndWritesNothing()
    {
        _order[DropoffExtension.Field] = Extended(fromVersion: 9);
        _order["version"] = N("10");

        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(200, response.Body);
        Json(response).GetProperty("alreadyApplied").GetBoolean().Should().BeTrue();
        Json(response).GetProperty("dropoffDeadlineAt").GetString().Should().Be(Deadline);
        _transactions.Should().BeEmpty();
    }

    [Fact]
    public async Task AnotherAdminsExtension_FromTheSamePage_WithOtherHours_IsNoReplay()
    {
        // The stamp says 24 hours from version 9; this admin asked for 48 from the same page: not applied, so no 200.
        _order[DropoffExtension.Field] = Extended(fromVersion: 9);
        _order["version"] = N("10");

        var response = await Function().FunctionHandler(Post(Body(hours: 48)), _context);

        response.StatusCode.Should().Be(409);
        ErrorCode(response).Should().Be(DropoffExtension.ChangedCode);
        _transactions.Should().BeEmpty();
    }

    [Fact]
    public async Task AStalePage_Is409Changed()
    {
        var response = await Function().FunctionHandler(Post(Body(expectedVersion: 8)), _context);

        response.StatusCode.Should().Be(409);
        ErrorCode(response).Should().Be(DropoffExtension.ChangedCode);
        _transactions.Should().BeEmpty();
    }

    [Fact]
    public async Task ACheckInThatLandedUnderTheWrite_Is409Changed()
    {
        _db.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .Returns<TransactWriteItemsResponse>(_ => throw new TransactionCanceledException("cancelled")
            {
                CancellationReasons = new List<CancellationReason> { new() { Code = "ConditionalCheckFailed" }, new() { Code = "None" } }
            });

        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(409);
        ErrorCode(response).Should().Be(DropoffExtension.ChangedCode);
    }

    // ===== the refusals =====

    [Fact]
    public async Task APassedT8_IsRefused_TheOverdueDisputeDecides()
    {
        _order[DropoffJudgement.DeadlineField] = S("2026-12-08T07:59:00.0000000Z");

        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(409);
        ErrorCode(response).Should().Be(DropoffExtension.NotAllowedCode);
        ErrorMessage(response).Should().Contain("passed");
        _transactions.Should().BeEmpty();
    }

    [Fact]
    public async Task ACountedDropoffCheckIn_IsRefused_T9Decides()
    {
        _order[DropoffJudgement.CheckInField] = new AttributeValue
        {
            M = new Dictionary<string, AttributeValue>
            {
                [PickupJudgement.EntryReceivedAt] = S("2026-12-08T06:00:00.0000000Z"),
                [PickupJudgement.EntryDistanceChecked] = new AttributeValue { BOOL = true },
                [PickupJudgement.EntryLate] = new AttributeValue { BOOL = false }
            }
        };

        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(409);
        ErrorCode(response).Should().Be(DropoffExtension.NotAllowedCode);
        ErrorMessage(response).Should().Contain("already checked in");
    }

    [Theory]
    [InlineData("accepted")]
    [InlineData("delivered")]
    [InlineData("disputed")]
    [InlineData("cancelled")]
    public async Task AnOrderNotOnTheRoad_IsRefused(string status)
    {
        _order["status"] = S(status);

        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(409);
        ErrorCode(response).Should().Be(DropoffExtension.NotAllowedCode);
        _transactions.Should().BeEmpty();
    }

    [Theory]
    [InlineData(DropoffJudgement.Outcome.DeliveryOverdue)]
    [InlineData(DropoffJudgement.Outcome.Queued)]
    [InlineData(DropoffJudgement.Outcome.Closed)]
    public async Task AJudgedDropoff_IsRefused(string judgement)
    {
        _order[DropoffJudgement.Field] = S(judgement);

        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(409);
        ErrorCode(response).Should().Be(DropoffExtension.NotAllowedCode);
        ErrorMessage(response).Should().Contain("already judged");
    }

    [Fact]
    public async Task AnOrderNeverStamped_IsRefused()
    {
        _order.Remove(DropoffJudgement.Field);
        _order.Remove(DropoffJudgement.DeadlineField);

        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(409);
        ErrorMessage(response).Should().Contain("not judged at the drop-off");
    }

    [Fact]
    public async Task WithTheDropoffJudgementOff_IsRefused()
    {
        var response = await Function(judgementOn: false).FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(409);
        ErrorCode(response).Should().Be(DropoffExtension.NotAllowedCode);
        ErrorMessage(response).Should().Contain("off");
        _transactions.Should().BeEmpty();
    }

    [Fact]
    public async Task AnUnknownOrder_Is404()
    {
        _db.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = new List<Dictionary<string, AttributeValue>>() });

        var response = await Function().FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(404);
        ErrorCode(response).Should().Be("ADMIN_012");
    }

    [Fact]
    public async Task ARoleClaimAdminOutsideTheAdminGroup_Is403_AndNothingIsWritten()
    {
        var response = await Function().FunctionHandler(Post(adminGroup: false), _context);

        response.StatusCode.Should().Be(403);
        _transactions.Should().BeEmpty();
    }

    [Fact]
    public async Task WithoutTheTransactionAuditTable_Is503_SoNoExtensionGoesUnaudited()
    {
        var response = await Function(txAuditTable: "").FunctionHandler(Post(), _context);

        response.StatusCode.Should().Be(503);
        _transactions.Should().BeEmpty();
    }

    // ===== the transaction view =====

    [Fact]
    public async Task TheTransactionView_SaysT8MayBeExtended_WithTheBound()
    {
        var response = await Function().FunctionHandler(Get(), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var dropoff = Json(response).GetProperty("dropoffEvidence");
        dropoff.GetProperty("deadlineAt").GetString().Should().Be(Deadline);
        dropoff.GetProperty("extendable").GetBoolean().Should().BeTrue();
        dropoff.GetProperty("extensionMaxHours").GetInt32().Should().Be(DropoffExtension.MaxHours);
        dropoff.TryGetProperty("extension", out _).Should().BeFalse();
        // The parties' order never carries the stamp.
        Json(response).GetProperty("order").TryGetProperty(DropoffExtension.Field, out _).Should().BeFalse();
    }

    [Fact]
    public async Task TheTransactionView_OfAnExtendedOrder_ShowsTheExtension_AndNoSecondOne()
    {
        _order[DropoffExtension.Field] = Extended();

        var response = await Function().FunctionHandler(Get(), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var dropoff = Json(response).GetProperty("dropoffEvidence");
        dropoff.TryGetProperty("extendable", out _).Should().BeFalse();
        dropoff.TryGetProperty("extensionMaxHours", out _).Should().BeFalse();
        var extension = dropoff.GetProperty("extension");
        extension.GetProperty("hours").GetInt32().Should().Be(24);
        extension.GetProperty("toDeadlineAt").GetString().Should().Be(Deadline);
    }
}
