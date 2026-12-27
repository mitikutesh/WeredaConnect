using System.Text.Json;
using Amazon.Lambda.APIGatewayEvents;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.RateLimiting;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 3): <c>POST /contact/reveal</c>. A buyer gets the
/// phone of one listing's owner, 30 different listings a UTC day, every reveal audited; nobody else
/// gets a number, and the route does not exist in the full app.
/// </summary>
public class LiteContactRevealTests : LiteSyncTestBase
{
    private static APIGatewayProxyRequest Reveal(
        string? caller, string role, string listingType, string listingId, string? rawBody = null)
    {
        APIGatewayCustomAuthorizerContext? authorizer = null;
        if (caller != null)
        {
            authorizer = new APIGatewayCustomAuthorizerContext { { "userId", caller }, { "custom:role", role } };
        }

        return new APIGatewayProxyRequest
        {
            HttpMethod = "POST",
            Path = "/contact/reveal",
            Body = rawBody ?? JsonSerializer.Serialize(new { listingType, listingId }),
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer }
        };
    }

    private static string CodeOf(APIGatewayProxyResponse response)
        => JsonDocument.Parse(response.Body).RootElement.GetProperty("error").GetProperty("code").GetString()!;

    private Task<APIGatewayProxyResponse> RevealAsync(
        string listingType = "crop", string listingId = CropId, string caller = BuyerId, string role = "buyer")
        => Build().FunctionHandler(Reveal(caller, role, listingType, listingId), Context);

    private async Task NothingRevealed(APIGatewayProxyResponse response)
    {
        response.Body.Should().NotContain("+251");
        await Audit.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    // ===== 200 =====

    [Fact]
    public async Task ABuyer_GetsTheFarmersPhoneOfACrop()
    {
        var response = await RevealAsync();

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.EnumerateObject().Select(p => p.Name).Should().BeEquivalentTo(
            "listingType", "listingId", "ownerId", "displayName", "phone");
        body.GetProperty("listingType").GetString().Should().Be("crop");
        body.GetProperty("listingId").GetString().Should().Be(CropId);
        body.GetProperty("ownerId").GetString().Should().Be(FarmerId);
        body.GetProperty("displayName").GetString().Should().Be("Abebe Kebede");
        body.GetProperty("phone").GetString().Should().Be(FarmerPhone);
    }

    [Fact]
    public async Task ABuyer_GetsTheTruckersPhoneOfATrip()
    {
        var response = await RevealAsync("trip", TripId);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("ownerId").GetString().Should().Be(TruckerId);
        body.GetProperty("phone").GetString().Should().Be(TruckerPhone);
    }

    [Fact]
    public async Task EveryReveal_WritesOneAuditRow_WithoutThePhone()
    {
        await RevealAsync();

        var row = AuditRows.Should().ContainSingle().Subject;
        row["action"].Should().Be("contact_revealed");
        row["entityType"].Should().Be("crop");
        row["entityId"].Should().Be(CropId);
        var text = string.Join(" ", row.Values.Select(v => v?.ToString()));
        text.Should().Contain(BuyerId).And.Contain(FarmerId).And.Contain(CropId);
        text.Should().NotContain(FarmerPhone);
    }

    [Fact]
    public async Task WithoutTheAuditRow_NoNumberIsReturned()
    {
        Audit.AppendAsync(Arg.Any<Dictionary<string, object>>()).ThrowsAsync(new InvalidOperationException("throttled"));

        var response = await RevealAsync();

        response.StatusCode.Should().Be(503);
        CodeOf(response).Should().Be("CONTACT_UNAVAILABLE");
        response.Body.Should().NotContain("+251");
    }

    [Fact]
    public async Task WithoutAnAuditTable_NoNumberIsReturned()
    {
        var function = new SyncFunction(SyncMeta, Crops, Dynamo, TripsTable, DeliveriesTable, userRepo: Users, orderRepo: Orders)
        {
            PaymentsEnabled = false,
            ReportRateLimits = Limits
        };

        var response = await function.FunctionHandler(Reveal(BuyerId, "buyer", "crop", CropId), Context);

        response.StatusCode.Should().Be(503);
        response.Body.Should().NotContain("+251");
    }

    // ===== 404 in the full app, 401, 400 =====

    [Fact]
    public async Task InTheFullApp_TheRouteDoesNotExist()
    {
        var response = await Build(paymentsEnabled: true).FunctionHandler(Reveal(BuyerId, "buyer", "crop", CropId), Context);

        response.StatusCode.Should().Be(404);
        await NothingRevealed(response);
        await Crops.DidNotReceive().GetByIdAsync(Arg.Any<string>());
    }

    [Fact]
    public async Task WithoutACaller_ItIs401()
    {
        var response = await Build().FunctionHandler(Reveal(null, "buyer", "crop", CropId), Context);

        response.StatusCode.Should().Be(401);
        await NothingRevealed(response);
    }

    [Theory]
    [InlineData("{\"listingType\":\"order\",\"listingId\":\"crop-1\"}")]
    [InlineData("{\"listingType\":\"user\",\"listingId\":\"farmer-1\"}")]
    [InlineData("{\"listingType\":\"crop\"}")]
    [InlineData("{\"listingType\":\"crop\",\"listingId\":\"  \"}")]
    [InlineData("{\"listingId\":\"crop-1\"}")]
    [InlineData("not json")]
    [InlineData("")]
    public async Task ABodyThatNamesNoListing_Is400(string body)
    {
        var response = await Build().FunctionHandler(Reveal(BuyerId, "buyer", "", "", body), Context);

        response.StatusCode.Should().Be(400);
        CodeOf(response).Should().Be("CONTACT_VALIDATION");
        await NothingRevealed(response);
    }

    // ===== 403 CONTACT_FORBIDDEN =====

    [Theory]
    [InlineData(OtherFarmerId, "farmer", "crop", CropId)]
    [InlineData(TruckerId, "trucker", "crop", CropId)]
    [InlineData(OtherTruckerId, "trucker", "trip", TripId)]
    [InlineData(FarmerId, "farmer", "trip", TripId)]
    public async Task OnlyABuyer_MayAsk(string caller, string role, string listingType, string listingId)
    {
        var response = await RevealAsync(listingType, listingId, caller, role);

        response.StatusCode.Should().Be(403);
        CodeOf(response).Should().Be("CONTACT_FORBIDDEN");
        await NothingRevealed(response);
    }

    [Fact]
    public async Task ARoleClaimOfBuyer_DoesNotMakeAFarmerABuyer()
    {
        var response = await RevealAsync(caller: OtherFarmerId, role: "buyer");

        response.StatusCode.Should().Be(403);
        CodeOf(response).Should().Be("CONTACT_FORBIDDEN");
        await NothingRevealed(response);
    }

    [Fact]
    public async Task TheOwnerOfTheListing_IsRefused()
    {
        CropRow!["farmerId"] = BuyerId;

        var response = await RevealAsync();

        response.StatusCode.Should().Be(403);
        CodeOf(response).Should().Be("CONTACT_FORBIDDEN");
        await NothingRevealed(response);
    }

    // ===== 404 CONTACT_NOT_FOUND =====

    [Fact]
    public async Task AListingThatDoesNotExist_IsNotFound()
    {
        CropRow = null;
        TripRow = null;

        var crop = await RevealAsync();
        var trip = await RevealAsync("trip", TripId);

        crop.StatusCode.Should().Be(404);
        CodeOf(crop).Should().Be("CONTACT_NOT_FOUND");
        trip.StatusCode.Should().Be(404);
        CodeOf(trip).Should().Be("CONTACT_NOT_FOUND");
        await NothingRevealed(crop);
    }

    [Theory]
    [InlineData("deleted")]
    [InlineData("sold")]
    [InlineData("reserved")]
    public async Task ACropThatIsNotAvailable_IsNotFound(string status)
    {
        CropRow!["status"] = status;

        var response = await RevealAsync();

        response.StatusCode.Should().Be(404);
        CodeOf(response).Should().Be("CONTACT_NOT_FOUND");
        await NothingRevealed(response);
    }

    [Fact]
    public async Task ASoftDeletedCrop_IsNotFound()
    {
        CropRow!["deletedAt"] = "2026-12-19T00:00:00Z";

        var response = await RevealAsync();

        response.StatusCode.Should().Be(404);
    }

    [Theory]
    [InlineData("full")]
    [InlineData("departed")]
    [InlineData("completed")]
    [InlineData("cancelled")]
    public async Task ATripThatIsNotOpen_IsNotFound(string status)
    {
        TripRow!["status"] = new() { S = status };

        var response = await RevealAsync("trip", TripId);

        response.StatusCode.Should().Be(404);
        CodeOf(response).Should().Be("CONTACT_NOT_FOUND");
        await NothingRevealed(response);
    }

    [Fact]
    public async Task AnOwnerWhoIsDeletingTheirAccount_IsNotFound()
    {
        UserRows[FarmerId] = UserRows[FarmerId] with { DeletionState = "in_progress" };

        var response = await RevealAsync();

        response.StatusCode.Should().Be(404);
        await NothingRevealed(response);
    }

    [Fact]
    public async Task AnOwnerWithoutAnAccount_IsNotFound()
    {
        UserRows.Remove(FarmerId);

        var response = await RevealAsync();

        response.StatusCode.Should().Be(404);
        CodeOf(response).Should().Be("CONTACT_NOT_FOUND");
    }

    // ===== 403 CONTACT_BLOCKED =====

    [Fact]
    public async Task AnOwnerWhoBlockedTheBuyer_SharesNoNumber()
    {
        Blocks(FarmerId, BuyerId);

        var response = await RevealAsync();

        response.StatusCode.Should().Be(403);
        CodeOf(response).Should().Be("CONTACT_BLOCKED");
        await NothingRevealed(response);
        await Limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    // ===== 429 CONTACT_RATE_LIMITED =====

    [Fact]
    public async Task The30thListingOfTheDay_IsRevealed_The31stIsNot()
    {
        Limits.IncrementAsync($"CONTACT_REVEAL_DAY#{BuyerId}#2026-12-20", Arg.Any<int>()).Returns(30, 31);

        var last = await RevealAsync();
        var over = await RevealAsync("trip", TripId);

        last.StatusCode.Should().Be(200, last.Body);
        over.StatusCode.Should().Be(429);
        CodeOf(over).Should().Be("CONTACT_RATE_LIMITED");
        over.Body.Should().NotContain("+251");
        AuditRows.Should().ContainSingle();
    }

    [Fact]
    public async Task AFirstReveal_CountsTheListing_AndMarksItForTheDay()
    {
        await RevealAsync();

        await Limits.Received(1).IncrementAsync($"CONTACT_REVEAL_DAY#{BuyerId}#2026-12-20", 2 * 24 * 60 * 60);
        await Limits.Received(1).IncrementAsync($"CONTACT_REVEAL#{BuyerId}#2026-12-20#crop#{CropId}", 2 * 24 * 60 * 60);
    }

    [Fact]
    public async Task TheSameListingAgainTheSameDay_CostsNothing_EvenOverTheLimit()
    {
        Limits.GetAsync($"CONTACT_REVEAL#{BuyerId}#2026-12-20#crop#{CropId}")
            .Returns(new RateLimitEntry { Pk = "marker", Count = 1, Ttl = 1797800000 });
        Limits.IncrementAsync(Arg.Any<string>(), Arg.Any<int>()).Returns(99);

        var response = await RevealAsync();

        response.StatusCode.Should().Be(200, response.Body);
        await Limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
        // Still audited: every number that leaves is on the record.
        AuditRows.Should().ContainSingle();
    }

    // ===== account state =====

    [Fact]
    public async Task ASuspendedBuyer_IsRefusedAsOnSync()
    {
        UserRows[BuyerId] = UserRows[BuyerId] with { Suspended = true };

        var response = await RevealAsync();

        response.StatusCode.Should().Be(403);
        await NothingRevealed(response);
    }

    [Fact]
    public void OnlyPostOfTheRevealPath_IsAReveal()
    {
        SyncFunction.IsContactReveal(new APIGatewayProxyRequest { HttpMethod = "POST", Path = "/contact/reveal/" }).Should().BeTrue();
        SyncFunction.IsContactReveal(new APIGatewayProxyRequest { HttpMethod = "GET", Path = "/contact/reveal" }).Should().BeFalse();
        SyncFunction.IsContactReveal(new APIGatewayProxyRequest { HttpMethod = "POST", Path = "/sync" }).Should().BeFalse();
    }

    // ===== GET /user/profile carries the block list =====

    private static APIGatewayProxyRequest ProfileRead(string caller) => new()
    {
        HttpMethod = "GET",
        Path = "/user/profile",
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = new APIGatewayCustomAuthorizerContext { { "userId", caller } }
        }
    };

    [Fact]
    public async Task TheProfile_CarriesTheCallersBlockList()
    {
        Blocks(FarmerId, BuyerId, OtherBuyerId);

        var response = await Build().FunctionHandler(ProfileRead(FarmerId), Context);

        response.StatusCode.Should().Be(200, response.Body);
        var blocked = JsonDocument.Parse(response.Body).RootElement.GetProperty("user").GetProperty("blockedUserIds");
        blocked.EnumerateArray().Select(e => e.GetString()).Should().BeEquivalentTo(BuyerId, OtherBuyerId);
    }

    [Fact]
    public async Task TheProfile_CarriesAnEmptyBlockList_WhenNobodyIsBlocked()
    {
        var response = await Build().FunctionHandler(ProfileRead(FarmerId), Context);

        JsonDocument.Parse(response.Body).RootElement.GetProperty("user").GetProperty("blockedUserIds")
            .GetArrayLength().Should().Be(0);
    }

    [Fact]
    public async Task InTheFullApp_TheProfileHasNoBlockList()
    {
        Blocks(FarmerId, BuyerId);

        var response = await Build(paymentsEnabled: true).FunctionHandler(ProfileRead(FarmerId), Context);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().NotContain("blockedUserIds");
    }

    // ===== 1.1.2: the holds a request respects =====

    [Theory]
    [InlineData("crop", CropId)]
    [InlineData("trip", TripId)]
    public async Task ABuyerHeldForReview_GetsNoNumber(string listingType, string listingId)
    {
        HeldForReview(BuyerId);

        var response = await RevealAsync(listingType, listingId);

        response.StatusCode.Should().Be(403, response.Body);
        CodeOf(response).Should().Be("FRAUD_ACCOUNT_HELD");
        await NothingRevealed(response);
        await Limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    [Fact]
    public async Task ABuyerWhoIsNotHeld_StillGetsTheNumber_WithTheRiskGateOn()
    {
        HeldForReview(OtherBuyerId);

        var response = await RevealAsync();

        response.StatusCode.Should().Be(200, response.Body);
    }

    [Theory]
    [InlineData("crop", CropId, FarmerId)]
    [InlineData("trip", TripId, TruckerId)]
    public async Task ARestrictedOwnersPhone_IsNotRevealed_AndTheAnswerDoesNotSayWhy(
        string listingType, string listingId, string ownerId)
    {
        ReputationGates = true;
        Restricted(ownerId);

        var response = await RevealAsync(listingType, listingId);

        response.StatusCode.Should().Be(404, response.Body);
        CodeOf(response).Should().Be("CONTACT_NOT_FOUND");
        await NothingRevealed(response);
        await Limits.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
    }

    [Fact]
    public async Task ARestriction_IsNotLookedAt_WhileTheReputationGatesAreOff()
    {
        Restricted(FarmerId);

        var response = await RevealAsync();

        response.StatusCode.Should().Be(200, response.Body);
    }
}
