using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md 1.1.3), the admin side of Lite after the 2027-01-01 audit:
/// the money routes answer 404, no user is marked Fayda verified, the users list fills its page and
/// finds a user whatever the case, a suspension takes the user's listings out of the browse, and a
/// reported listing can be taken down with an audit row.
/// </summary>
public class LiteAdminModerationTests
{
    private const string UsersTable = "users-test";
    private const string OrdersTable = "orders-test";
    private const string CropsTable = "crops-test";
    private const string TripsTable = "trips-test";
    private const string TxAuditTable = "transaction-audit-test";
    private const string CropId = "crop-1";
    private const string TripId = "trip-1";

    private static readonly DateTime Now = new(2027, 1, 1, 12, 0, 0, DateTimeKind.Utc);

    private readonly IAmazonDynamoDB _ddb = Substitute.For<IAmazonDynamoDB>();
    private readonly IListingReportRepository _reports = Substitute.For<IListingReportRepository>();
    private readonly IReputationCopyWriter _copies = Substitute.For<IReputationCopyWriter>();
    private readonly TestLambdaContext _context = new();

    /// <summary>The DynamoDB writes in the order they were made: "audit" (a transaction-audit row) or "update:{table}".</summary>
    private readonly List<string> _writes = new();

    public LiteAdminModerationTests()
    {
        _ddb.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = new List<Dictionary<string, AttributeValue>>() });
        _ddb.UpdateItemAsync(Arg.Do<UpdateItemRequest>(r => _writes.Add($"update:{r.TableName}")), Arg.Any<CancellationToken>())
            .Returns(new UpdateItemResponse());
        _ddb.PutItemAsync(Arg.Do<PutItemRequest>(r => _writes.Add(r.TableName == TxAuditTable ? "audit" : $"put:{r.TableName}")),
                Arg.Any<CancellationToken>())
            .Returns(new PutItemResponse());
        _reports.TryReviewAsync(
                Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>())
            .Returns(true);
        _reports.ListByListingAsync(Arg.Any<string>()).Returns(new List<ListingReportRow>());
    }

    // ===== the money routes =====

    [Theory]
    [InlineData("POST", "/admin/orders/order-1/commission")]
    [InlineData("POST", "/admin/orders/order-1/reopen-pickup")]
    [InlineData("POST", "/admin/orders/order-1/reopen-no-show")]
    [InlineData("POST", "/admin/orders/order-1/extend-dropoff")]
    [InlineData("POST", "/admin/deliveries/delivery-1/cancel")]
    [InlineData("GET", "/admin/escrows")]
    [InlineData("GET", "/admin/escrows/held")]
    [InlineData("GET", "/admin/disputes")]
    [InlineData("POST", "/admin/disputes/escrow-1/resolve")]
    [InlineData("GET", "/admin/payouts/manual")]
    [InlineData("POST", "/admin/payouts/escrow-1/crop/complete")]
    [InlineData("GET", "/admin/payments/unapplied")]
    [InlineData("POST", "/admin/payments/order-1/refund-manual")]
    [InlineData("GET", "/admin/analytics/revenue")]
    public async Task InLite_AMoneyRoute_Is404_AndTouchesNothing(string method, string path)
    {
        var response = await Build().FunctionHandler(
            Request(method, path, """{"commissionRate":0.05,"reason":"test","expectedVersion":1}"""), _context);

        response.StatusCode.Should().Be(404);
        response.Body.Should().Contain("ADMIN_002");
        _ddb.ReceivedCalls().Should().BeEmpty();
    }

    [Fact]
    public async Task InTheFullApp_TheCommissionRoute_StillReachesItsHandler()
    {
        var response = await Build(paymentsEnabled: true).FunctionHandler(
            Request("POST", "/admin/orders/order-1/commission", "{}"), _context);

        response.Body.Should().NotContain("ADMIN_002");
    }

    [Theory]
    [InlineData("GET", "/admin/users")]
    [InlineData("GET", "/admin/transactions")]
    [InlineData("GET", "/admin/orders/queue")]
    [InlineData("GET", "/admin/deliveries/delivery-1/trail")]
    [InlineData("POST", "/admin/users/user-1/action")]
    [InlineData("POST", "/admin/listing-reports/crop-1/review")]
    [InlineData("GET", "/admin/analytics/transactions")]
    public void TheRoutesLiteKeeps_AreNotMoneyRoutes(string method, string path)
        => AdminFunction.IsMoneyRoute(method, path.Split('/', StringSplitOptions.RemoveEmptyEntries)).Should().BeFalse();

    // ===== the verify action =====

    [Fact]
    public async Task WithoutFayda_VerifyIsRefused_AndNothingIsWritten()
    {
        var response = await Build().FunctionHandler(
            Request("POST", "/admin/users/user-1/action", """{"action":"verify"}"""), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_009");
        await _ddb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task WithFayda_VerifyStillWritesTheFlag()
    {
        var response = await Build(paymentsEnabled: true, faydaRequired: true).FunctionHandler(
            Request("POST", "/admin/users/user-1/action", """{"action":"verify"}"""), _context);

        response.StatusCode.Should().Be(200, response.Body);
        await _ddb.Received(1).UpdateItemAsync(
            Arg.Is<UpdateItemRequest>(r => r.UpdateExpression.Contains("#faydaVerified")), Arg.Any<CancellationToken>());
    }

    // ===== the users list =====

    [Fact]
    public async Task UsersList_ReadsOn_UntilASearchFindsItsMatches()
    {
        // The match sits on the third read: one Scan of the first rows used to answer an empty page.
        ScanPages(
            Page(new[] { User("u-1", "Meron Alemu", "+251911000001") }, lastKey: "u-1"),
            Page(Array.Empty<Dictionary<string, AttributeValue>>(), lastKey: "u-2"),
            Page(new[] { User("u-3", "Abebe Kebede", "+251900100001") }, lastKey: null));

        var response = await Build().FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["search"] = "abebe" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("users").GetArrayLength().Should().Be(1);
        body.GetProperty("users")[0].GetProperty("userId").GetString().Should().Be("u-3");
        body.GetProperty("total").GetInt32().Should().Be(1);
        body.TryGetProperty("nextToken", out _).Should().BeFalse();
        await _ddb.Received(3).ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>());
        // The search is matched in code, so no contains() filter (which is case-sensitive) goes to DynamoDB.
        await _ddb.DidNotReceive().ScanAsync(
            Arg.Is<ScanRequest>(r => r.FilterExpression != null), Arg.Any<CancellationToken>());
    }

    [Theory]
    [InlineData("0900100001")]
    [InlineData("+251 900 100 001")]
    [InlineData("900100001")]
    [InlineData("KEBEDE")]
    [InlineData("u-3")]
    public async Task UsersList_FindsAUser_ByPhoneAsTyped_NameInAnyCase_OrId(string search)
    {
        ScanPages(Page(new[]
        {
            User("u-1", "Meron Alemu", "+251911000001"),
            User("u-3", "Abebe Kebede", "+251900100001")
        }, lastKey: null));

        var response = await Build().FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["search"] = search }), _context);

        var users = JsonDocument.Parse(response.Body).RootElement.GetProperty("users");
        users.GetArrayLength().Should().Be(1);
        users[0].GetProperty("userId").GetString().Should().Be("u-3");
    }

    [Fact]
    public async Task UsersList_AFullPage_HandsBackTheRowItStoppedAt()
    {
        ScanPages(Page(new[]
        {
            User("u-1", "Abebe One", "+251911000001"),
            User("u-2", "Abebe Two", "+251911000002"),
            User("u-3", "Abebe Three", "+251911000003")
        }, lastKey: "u-3"));

        var response = await Build().FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["limit"] = "2" }), _context);

        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("users").GetArrayLength().Should().Be(2);
        // The third row of the read was not shown: the next page starts after the second.
        var next = PaginationTokenHelper.DecodeNextToken(body.GetProperty("nextToken").GetString()!);
        next!["userId"].S.Should().Be("u-2");
        await _ddb.Received(1).ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task UsersList_AFullLastPage_WithNoMatchLeftAndTheTableEnded_HasNoNextToken()
    {
        // The page fills at the second match, the rest of the read does not match and the table ends
        // here: a token would make the admin's "Load more" open an empty page.
        ScanPages(Page(new[]
        {
            User("u-1", "Abebe One", "+251911000001"),
            User("u-2", "Abebe Two", "+251911000002"),
            User("u-3", "Meron Alemu", "+251911000003")
        }, lastKey: null));

        var response = await Build().FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["search"] = "abebe", ["limit"] = "2" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("users").GetArrayLength().Should().Be(2);
        body.TryGetProperty("nextToken", out _).Should().BeFalse();
        await _ddb.Received(1).ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task UsersList_AFullPage_WithALaterMatchInTheSameRead_GivesAToken_AndTheNextPageHasThatMatch()
    {
        var rows = new[]
        {
            User("u-1", "Abebe One", "+251911000001"),
            User("u-2", "Abebe Two", "+251911000002"),
            User("u-3", "Meron Alemu", "+251911000003"),
            User("u-4", "Abebe Four", "+251911000004")
        };
        // The table as DynamoDB would serve it: the rows after the start key, and no key at its end.
        _ddb.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>()).Returns(call =>
        {
            var start = call.Arg<ScanRequest>().ExclusiveStartKey is { Count: > 0 } key ? key["userId"].S : null;
            var from = start == null ? 0 : Array.FindIndex(rows, row => row["userId"].S == start) + 1;
            return Page(rows.Skip(from).ToArray(), lastKey: null);
        });
        var function = Build();

        var first = JsonDocument.Parse((await function.FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["search"] = "abebe", ["limit"] = "2" }), _context)).Body).RootElement;

        first.GetProperty("users").GetArrayLength().Should().Be(2);
        var token = first.GetProperty("nextToken").GetString()!;
        PaginationTokenHelper.DecodeNextToken(token)!["userId"].S.Should().Be("u-2");

        var second = JsonDocument.Parse((await function.FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["search"] = "abebe", ["limit"] = "2", ["nextToken"] = token }), _context)).Body).RootElement;

        second.GetProperty("users").GetArrayLength().Should().Be(1);
        second.GetProperty("users")[0].GetProperty("userId").GetString().Should().Be("u-4");
        second.TryGetProperty("nextToken", out _).Should().BeFalse();
    }

    [Fact]
    public async Task UsersList_AFullPage_WithNoMatchLeftInTheRead_AndMoreTable_GivesTheReadsKey()
    {
        ScanPages(Page(new[]
        {
            User("u-1", "Abebe One", "+251911000001"),
            User("u-2", "Abebe Two", "+251911000002"),
            User("u-3", "Meron Alemu", "+251911000003")
        }, lastKey: "u-3"));

        var response = await Build().FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["search"] = "abebe", ["limit"] = "2" }), _context);

        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("users").GetArrayLength().Should().Be(2);
        // The row left in the read does not match, so the next page skips it: it starts after the read.
        var next = PaginationTokenHelper.DecodeNextToken(body.GetProperty("nextToken").GetString()!);
        next!["userId"].S.Should().Be("u-3");
        await _ddb.Received(1).ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task UsersList_FollowsANextToken_AndKeepsTheRoleFilter()
    {
        ScanPages(Page(new[] { User("u-9", "Selam", "+251911000009") }, lastKey: null));
        var token = PaginationTokenHelper.EncodeNextToken(new Dictionary<string, AttributeValue> { ["userId"] = new() { S = "u-8" } });

        var response = await Build().FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["nextToken"] = token, ["role"] = "farmer" }), _context);

        response.StatusCode.Should().Be(200, response.Body);
        await _ddb.Received(1).ScanAsync(Arg.Is<ScanRequest>(r =>
            r.ExclusiveStartKey["userId"].S == "u-8"
            && r.FilterExpression == "#role = :role"
            && r.ExpressionAttributeValues[":role"].S == "farmer"), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task UsersList_StopsAfterItsReads_AndAnswersATokenToGoOn()
    {
        // A table where nothing matches and every read has more behind it.
        _ddb.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>())
            .Returns(Page(new[] { User("u-1", "Meron", "+251911000001") }, lastKey: "u-1"));

        var response = await Build().FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["search"] = "nobody" }), _context);

        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("users").GetArrayLength().Should().Be(0);
        body.GetProperty("nextToken").GetString().Should().NotBeNullOrEmpty();
        await _ddb.Received(AdminFunction.UserListMaxReads).ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task UsersList_ABadNextToken_Is400()
    {
        var response = await Build().FunctionHandler(
            Request("GET", "/admin/users", query: new() { ["nextToken"] = "not-a-token" }), _context);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ADMIN_005");
    }

    // ===== a suspension and the user's listings =====

    [Theory]
    [InlineData("suspend", ReputationTiers.Restricted)]
    [InlineData("unsuspend", ReputationTiers.Good)]
    public async Task InLite_ASuspension_IsCopiedOntoTheUsersCropsAndTrips(string action, string tier)
    {
        var response = await Build().FunctionHandler(
            Request("POST", "/admin/users/user-1/action", JsonSerializer.Serialize(new { action })), _context);

        response.StatusCode.Should().Be(200, response.Body);
        await _copies.Received(1).RefreshOwnerRowsAsync("user-1", "farmer", Arg.Is<OwnerReputationFields>(f => f.Tier == tier));
        await _copies.Received(1).RefreshOwnerRowsAsync("user-1", "trucker", Arg.Is<OwnerReputationFields>(f => f.Tier == tier));
        response.Body.Should().NotContain("listings could not be updated");
        response.Body.Should().NotContain("listingsLeft");
    }

    [Fact]
    public async Task InLite_AFailedCopy_LeavesTheSuspension_AndTellsTheAdmin()
    {
        _copies.RefreshOwnerRowsAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<OwnerReputationFields>())
            .ThrowsAsync(new AmazonDynamoDBException("throttled"));

        var response = await Build().FunctionHandler(
            Request("POST", "/admin/users/user-1/action", """{"action":"suspend"}"""), _context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().Contain("listings could not be updated");
        // The flag the admin app warns on and offers the same action again for.
        JsonDocument.Parse(response.Body).RootElement.GetProperty("listingsLeft").GetBoolean().Should().BeTrue();
        _context.Logger.As<TestLambdaLogger>().Buffer.ToString().Should().Contain(AdminFunction.LiteSuspensionCopyFailedToken);
    }

    [Theory]
    [InlineData(true, "suspend")]
    [InlineData(false, "change_role")]
    public async Task OutsideLite_OrForAnotherAction_NoListingIsTouched(bool paymentsEnabled, string action)
    {
        await Build(paymentsEnabled).FunctionHandler(
            Request("POST", "/admin/users/user-1/action", JsonSerializer.Serialize(new { action, newRole = "buyer" })), _context);

        await _copies.DidNotReceive().RefreshOwnerRowsAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<OwnerReputationFields>());
    }

    // ===== the takedown of a reported listing =====

    [Fact]
    public async Task Takedown_SoftDeletesTheCrop_AuditsFirst_AndDecidesTheReports()
    {
        _reports.ListByListingAsync(CropId).Returns(new List<ListingReportRow> { Report(CropId, "crop") });
        Listing(CropsTable, "cropId", CropId, "available");

        var response = await Build().FunctionHandler(TakedownRequest(CropId, note: "Scam listing"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("takenDown").GetBoolean().Should().BeTrue();
        body.GetProperty("reviewed").GetInt32().Should().Be(1);
        await _ddb.Received(1).UpdateItemAsync(Arg.Is<UpdateItemRequest>(r =>
            r.TableName == CropsTable
            && r.Key["cropId"].S == CropId
            && r.Key["createdAt"].S == "2026-12-30T08:00:00.000Z"
            && r.UpdateExpression.Contains("#deleted = :now")
            && r.ExpressionAttributeValues[":to"].S == "deleted"
            && r.ConditionExpression.Contains("attribute_not_exists(#deleted)")), Arg.Any<CancellationToken>());
        await _ddb.Received(1).PutItemAsync(Arg.Is<PutItemRequest>(r =>
            r.TableName == TxAuditTable
            && r.Item["action"].S == AdminFunction.ListingTakenDownAction
            && r.Item["entityType"].S == "crop"
            && r.Item["entityId"].S == CropId
            && r.Item["transactionId"].S == $"listing-report-{CropId}"
            && r.Item["metadata"].S.Contains("ownerId=owner-1")
            && r.Item["metadata"].S.Contains("note=Scam listing")), Arg.Any<CancellationToken>());
        // The takedown's audit row lands before the listing is written.
        _writes.Take(2).Should().Equal("audit", $"update:{CropsTable}");
        await _reports.Received(1).TryReviewAsync(CropId, "buyer-1", "actioned", "admin-1", Arg.Any<string>(), "Scam listing");
    }

    [Fact]
    public async Task Takedown_CancelsAnOpenTrip_WithItsReason()
    {
        _reports.ListByListingAsync(TripId).Returns(new List<ListingReportRow> { Report(TripId, "trip") });
        Listing(TripsTable, "tripId", TripId, "open");

        var response = await Build().FunctionHandler(TakedownRequest(TripId), _context);

        JsonDocument.Parse(response.Body).RootElement.GetProperty("takenDown").GetBoolean().Should().BeTrue();
        await _ddb.Received(1).UpdateItemAsync(Arg.Is<UpdateItemRequest>(r =>
            r.TableName == TripsTable
            && r.ExpressionAttributeValues[":to"].S == "cancelled"
            && r.ExpressionAttributeValues[":reason"].S == AdminFunction.AdminTakedownCancelReason
            && r.ConditionExpression.Contains("#status = :open")), Arg.Any<CancellationToken>());
    }

    [Theory]
    [InlineData("matched")]
    [InlineData("in_transit")]
    public async Task Takedown_OfABookedTrip_IsRefused_AndDecidesNothing(string status)
    {
        _reports.ListByListingAsync(TripId).Returns(new List<ListingReportRow> { Report(TripId, "trip") });
        Listing(TripsTable, "tripId", TripId, status);

        var response = await Build().FunctionHandler(TakedownRequest(TripId), _context);

        response.StatusCode.Should().Be(409);
        response.Body.Should().Contain("ADMIN_023");
        await NothingWrittenOrDecided();
    }

    [Fact]
    public async Task Takedown_OfACropAFullAppOrderDependsOn_IsRefused()
    {
        _reports.ListByListingAsync(CropId).Returns(new List<ListingReportRow> { Report(CropId, "crop") });
        Listing(CropsTable, "cropId", CropId, "available");
        _ddb.QueryAsync(Arg.Is<QueryRequest>(q => q.TableName == OrdersTable), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse
            {
                Items = new List<Dictionary<string, AttributeValue>>
                {
                    new()
                    {
                        ["orderId"] = new() { S = "order-1" },
                        ["listingId"] = new() { S = CropId },
                        ["status"] = new() { S = "funded" },
                        ["paymentVerifiedAt"] = new() { S = "2026-12-01T08:00:00Z" }
                    }
                }
            });

        var response = await Build().FunctionHandler(TakedownRequest(CropId), _context);

        response.StatusCode.Should().Be(409);
        response.Body.Should().Contain("ADMIN_023");
        await NothingWrittenOrDecided();
    }

    [Fact]
    public async Task Takedown_OfACropWithOnlyLiteRequests_GoesThrough()
    {
        _reports.ListByListingAsync(CropId).Returns(new List<ListingReportRow> { Report(CropId, "crop") });
        Listing(CropsTable, "cropId", CropId, "available");
        _ddb.QueryAsync(Arg.Is<QueryRequest>(q => q.TableName == OrdersTable), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse
            {
                Items = new List<Dictionary<string, AttributeValue>>
                {
                    new()
                    {
                        ["orderId"] = new() { S = "order-1" },
                        ["listingId"] = new() { S = CropId },
                        ["status"] = new() { S = "accepted" }
                    }
                }
            });

        var response = await Build().FunctionHandler(TakedownRequest(CropId), _context);

        JsonDocument.Parse(response.Body).RootElement.GetProperty("takenDown").GetBoolean().Should().BeTrue();
    }

    [Theory]
    [InlineData("deleted")]
    [InlineData(null)]
    public async Task Takedown_OfAListingAlreadyGone_WritesNothing_AndStillDecidesTheReports(string? status)
    {
        _reports.ListByListingAsync(CropId).Returns(new List<ListingReportRow> { Report(CropId, "crop") });
        if (status != null)
        {
            Listing(CropsTable, "cropId", CropId, status);
        }

        var response = await Build().FunctionHandler(TakedownRequest(CropId), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("takenDown").GetBoolean().Should().BeFalse();
        body.GetProperty("reviewed").GetInt32().Should().Be(1);
        await _ddb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
        await _ddb.DidNotReceive().PutItemAsync(
            Arg.Is<PutItemRequest>(r => r.Item["action"].S == AdminFunction.ListingTakenDownAction), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task Takedown_OfAListingItsOwnerDeletedMeanwhile_AnswersNotTakenDown()
    {
        _reports.ListByListingAsync(CropId).Returns(new List<ListingReportRow> { Report(CropId, "crop") });
        Listing(CropsTable, "cropId", CropId, "available");
        _ddb.UpdateItemAsync(Arg.Is<UpdateItemRequest>(r => r.TableName == CropsTable), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("gone"));

        var response = await Build().FunctionHandler(TakedownRequest(CropId), _context);

        response.StatusCode.Should().Be(200, response.Body);
        JsonDocument.Parse(response.Body).RootElement.GetProperty("takenDown").GetBoolean().Should().BeFalse();
    }

    [Fact]
    public async Task Takedown_IsRefused_OutsideLite_WithDismissed_AndForAUserReport()
    {
        _reports.ListByListingAsync("user-9").Returns(new List<ListingReportRow> { Report("user-9", ListingReportRules.ListingUser) });
        _reports.ListByListingAsync(CropId).Returns(new List<ListingReportRow> { Report(CropId, "crop") });
        Listing(CropsTable, "cropId", CropId, "available");

        var fullApp = await Build(paymentsEnabled: true).FunctionHandler(TakedownRequest(CropId), _context);
        var dismissed = await Build().FunctionHandler(TakedownRequest(CropId, decision: "dismissed"), _context);
        var user = await Build().FunctionHandler(TakedownRequest("user-9"), _context);
        var unreported = await Build().FunctionHandler(TakedownRequest("crop-never-reported"), _context);

        foreach (var response in new[] { fullApp, dismissed, user, unreported })
        {
            response.StatusCode.Should().Be(400, response.Body);
            response.Body.Should().Contain("ADMIN_005");
        }

        await NothingWrittenOrDecided();
    }

    [Fact]
    public async Task AReviewWithoutTakeDown_AnswersAsBefore()
    {
        _reports.ListByListingAsync(CropId).Returns(new List<ListingReportRow> { Report(CropId, "crop") });

        var response = await Build().FunctionHandler(
            Request("POST", $"/admin/listing-reports/{CropId}/review", """{"decision":"actioned"}"""), _context);

        response.StatusCode.Should().Be(200, response.Body);
        JsonDocument.Parse(response.Body).RootElement.TryGetProperty("takenDown", out _).Should().BeFalse();
        await _ddb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
    }

    // ===== Helpers =====

    private AdminFunction Build(bool paymentsEnabled = false, bool faydaRequired = false) =>
        new(_ddb, UsersTable, OrdersTable, "", "", "", TxAuditTable, tripsTable: TripsTable, cropsTable: CropsTable)
        {
            PaymentsEnabled = paymentsEnabled,
            FaydaRequired = faydaRequired,
            ReputationPenaltiesEnabled = false,
            ListingReportRepo = _reports,
            LiteListingCopies = _copies,
            Clock = () => Now
        };

    private async Task NothingWrittenOrDecided()
    {
        await _ddb.DidNotReceive().UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>());
        await _ddb.DidNotReceive().PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>());
        await _reports.DidNotReceive().TryReviewAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>());
    }

    private void Listing(string table, string idAttribute, string id, string status)
        => _ddb.QueryAsync(Arg.Is<QueryRequest>(q => q.TableName == table), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse
            {
                Items = new List<Dictionary<string, AttributeValue>>
                {
                    new()
                    {
                        [idAttribute] = new() { S = id },
                        ["createdAt"] = new() { S = "2026-12-30T08:00:00.000Z" },
                        ["status"] = new() { S = status },
                        ["version"] = new() { N = "1" }
                    }
                }
            });

    private static ListingReportRow Report(string listingId, string listingType) =>
        new(listingId, "buyer-1", listingType, "owner-1", "scam", ListingReportRules.StatusOpen,
            "2026-12-31T08:00:00.000Z", 1_800_000_000);

    private static APIGatewayProxyRequest TakedownRequest(string listingId, string decision = "actioned", string? note = null) =>
        Request("POST", $"/admin/listing-reports/{listingId}/review",
            JsonSerializer.Serialize(new { decision, note, takeDown = true }));

    private static Dictionary<string, AttributeValue> User(string id, string name, string phone) => new()
    {
        ["userId"] = new() { S = id },
        ["displayName"] = new() { S = name },
        ["phoneNumber"] = new() { S = phone },
        ["role"] = new() { S = "farmer" },
        ["createdAt"] = new() { S = "2026-12-01T08:00:00Z" },
        ["updatedAt"] = new() { S = "2026-12-01T08:00:00Z" }
    };

    private static ScanResponse Page(Dictionary<string, AttributeValue>[] items, string? lastKey) => new()
    {
        Items = items.ToList(),
        LastEvaluatedKey = lastKey == null
            ? new Dictionary<string, AttributeValue>()
            : new Dictionary<string, AttributeValue> { ["userId"] = new() { S = lastKey } }
    };

    private void ScanPages(params ScanResponse[] pages)
        => _ddb.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>()).Returns(pages[0], pages.Skip(1).ToArray());

    private static APIGatewayProxyRequest Request(
        string method, string path, string? body = null, Dictionary<string, string>? query = null) =>
        new()
        {
            HttpMethod = method,
            Path = path,
            Body = body,
            QueryStringParameters = query,
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
            {
                Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "cognito:groups", "admin" } }
            }
        };
}
