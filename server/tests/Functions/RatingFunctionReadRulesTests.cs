using System.Text.Json;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using WeredaConnect.Server.Tests.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// ESC-29 (rating-api.md 1.2.0 "Read rules"): a buyer reads any farmer's or trucker's ratings, a
/// farmer or trucker only their own; the list and the summary are for one <c>rateeRole</c>; the
/// summary comes from the users row once the sum is exact; the effective rating and the public
/// reputation appear only with <c>reputationPublicTags</c> on.
/// </summary>
public class RatingFunctionReadRulesTests
{
    private static readonly DateTime T0 = new(2026, 11, 7, 9, 0, 0, DateTimeKind.Utc);

    private readonly IRatingRepository _ratings = Substitute.For<IRatingRepository>();
    private readonly FakeReputationRepository _repo = new();
    private readonly ManualClock _clock = new(T0);
    private readonly TestLambdaContext _ctx = new();

    public RatingFunctionReadRulesTests()
    {
        var farmer = _repo.AddUser("farmer-1");
        farmer.RatingSum = 46;
        farmer.RatingCount = 10;
        _repo.AddUser("farmer-2");
        _repo.AddUser("trucker-1", "trucker");
        _repo.AddUser("buyer-2", "buyer");
        _ratings.QueryByRateeAsync(Arg.Any<string>(), Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>(), Arg.Any<string?>())
            .Returns((new List<Dictionary<string, object>> { Rating("order-1:farmer-1", "farmer-1", "farmer") },
                (Dictionary<string, AttributeValue>?)null));
        _ratings.GetSummaryAsync(Arg.Any<string>(), Arg.Any<string?>()).Returns((3.0, 2));
        _ratings.GetByIdAsync("order-1:farmer-1").Returns(Rating("order-1:farmer-1", "farmer-1", "farmer"));
        _ratings.GetByIdAsync("order-2:trucker-1").Returns(Rating("order-2:trucker-1", "trucker-1", "trucker"));
    }

    private ReputationService Service()
        => new(_repo, ReputationPolicySettings.Defaults, Substitute.For<IFraudDetectionService>(), _clock, _ => Task.CompletedTask);

    private RatingFunction Function(bool publicTags = false) => new(_ratings, Service()) { PublicTags = publicTags };

    // ===== GET /ratings?rateeId= : who may read =====

    [Theory]
    [InlineData("buyer-1", "buyer", "farmer-1", 200)]
    [InlineData("buyer-1", "buyer", "trucker-1", 200)]
    [InlineData("farmer-1", "farmer", "farmer-1", 200)]
    [InlineData("trucker-1", "trucker", "trucker-1", 200)]
    [InlineData("farmer-1", "farmer", "farmer-2", 403)]
    [InlineData("farmer-1", "farmer", "trucker-1", 403)]
    [InlineData("trucker-1", "trucker", "farmer-1", 403)]
    [InlineData("farmer-1", "farmer", "ghost", 403)]
    [InlineData("admin-1", "admin", "farmer-1", 403)]
    [InlineData("someone", null, "farmer-1", 403)]
    public async Task List_FollowsTheReadRules(string caller, string? role, string ratee, int status)
    {
        var response = await Function().FunctionHandler(List(caller, role, ratee), _ctx);

        response.StatusCode.Should().Be(status, response.Body);
        if (status == 403)
        {
            response.Body.Should().Contain("RATING_FORBIDDEN");
            await _ratings.DidNotReceiveWithAnyArgs().QueryByRateeAsync(default!);
            _repo.Committed.Should().BeEmpty();
        }
    }

    [Theory]
    [InlineData("ghost")]
    [InlineData("farmer-deleted")]
    public async Task List_ARateeWithoutAUsableUsersRow_ReadsAsBefore_TheStoredRatingsAndTheWalk(string ratee)
    {
        // An id with no users row (unknown, or a legacy account whose row sits under another id)
        // and a deleted account keep the 1.1.0 read: no farmer or trucker filter, the walked
        // summary, no reputation. WC-281: for someone else's id, less the buyer-ratee rows.
        _repo.AddUser("farmer-deleted").DeletionState = "completed";

        var body = await Ok(List("buyer-1", "buyer", ratee), publicTags: true);

        await _ratings.Received(1).QueryByRateeAsync(ratee, 20, null, RatingRepository.ExceptBuyerRole);
        await _ratings.Received(1).GetSummaryAsync(ratee, RatingRepository.ExceptBuyerRole);
        await _ratings.DidNotReceive().GetSummaryAsync(ratee, null);
        body.GetProperty("ratings").GetArrayLength().Should().Be(1);
        body.GetProperty("summary").GetProperty("count").GetInt32().Should().Be(2);
        body.GetProperty("summary").TryGetProperty("rateeRole", out _).Should().BeFalse();
        body.GetProperty("summary").TryGetProperty("effectiveRating", out _).Should().BeFalse();
        body.TryGetProperty("reputation", out _).Should().BeFalse();
    }

    [Fact]
    public async Task List_AnIdWithNoRatingsAndNoRow_StillReadsEmpty()
    {
        _ratings.QueryByRateeAsync("ghost", Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>(), Arg.Any<string?>())
            .Returns((new List<Dictionary<string, object>>(), (Dictionary<string, AttributeValue>?)null));
        _ratings.GetSummaryAsync("ghost", Arg.Any<string?>()).Returns((0.0, 0));

        var body = await Ok(List("buyer-1", "buyer", "ghost"));

        body.GetProperty("ratings").GetArrayLength().Should().Be(0);
        body.GetProperty("summary").GetProperty("count").GetInt32().Should().Be(0);
    }

    [Fact]
    public async Task List_WithTheRoleFilter_FillsThePage_PastAnEmptyFilteredRead()
    {
        // A ratee rated in two roles: the first Query holds only the other role's rows.
        var behind = new Dictionary<string, AttributeValue> { ["ratingId"] = new() { S = "order-0:farmer-1" } };
        _ratings.QueryByRateeAsync("farmer-1", Arg.Any<int>(), null, "farmer")
            .Returns((new List<Dictionary<string, object>>(), behind));
        _ratings.QueryByRateeAsync("farmer-1", Arg.Any<int>(), behind, "farmer")
            .Returns((new List<Dictionary<string, object>> { Rating("order-1:farmer-1", "farmer-1", "farmer") },
                (Dictionary<string, AttributeValue>?)null));

        var body = await Ok(List("buyer-1", "buyer", "farmer-1"));

        body.GetProperty("ratings").GetArrayLength().Should().Be(1);
        body.TryGetProperty("nextToken", out _).Should().BeFalse();
    }

    // ===== the role filter and the summary source =====

    [Fact]
    public async Task List_DefaultsToTheCurrentRole_AndTakesTheSummaryFromTheUsersRow()
    {
        var body = await Ok(List("buyer-1", "buyer", "farmer-1"));

        await _ratings.Received(1).QueryByRateeAsync("farmer-1", 20, null, "farmer");
        await _ratings.DidNotReceiveWithAnyArgs().GetSummaryAsync(default!);
        var summary = body.GetProperty("summary");
        summary.GetProperty("average").GetDouble().Should().Be(4.6);
        summary.GetProperty("count").GetInt32().Should().Be(10);
        summary.GetProperty("rateeRole").GetString().Should().Be("farmer");
    }

    [Fact]
    public async Task List_AnotherRole_IsFiltered_AndWalked_WithNoReputation()
    {
        var body = await Ok(List("buyer-1", "buyer", "farmer-1", "trucker"), publicTags: true);

        await _ratings.Received(1).QueryByRateeAsync("farmer-1", 20, null, "trucker");
        await _ratings.Received(1).GetSummaryAsync("farmer-1", "trucker");
        body.GetProperty("summary").GetProperty("rateeRole").GetString().Should().Be("trucker");
        body.GetProperty("summary").TryGetProperty("effectiveRating", out _).Should().BeFalse();
        body.TryGetProperty("reputation", out _).Should().BeFalse();
    }

    [Fact]
    public async Task List_ARowTheBackfillSkipped_KeepsTheWalk()
    {
        _repo.Users["farmer-1"].RatingsAggregatedAt = null;

        var body = await Ok(List("buyer-1", "buyer", "farmer-1"));

        await _ratings.Received(1).GetSummaryAsync("farmer-1", "farmer");
        body.GetProperty("summary").GetProperty("count").GetInt32().Should().Be(2);
    }

    [Fact]
    public async Task List_ABadRole_IsRefused()
    {
        var response = await Function().FunctionHandler(List("buyer-1", "buyer", "farmer-1", "buyer"), _ctx);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("RATING_VALIDATION");
    }

    // ===== reputationPublicTags =====

    [Fact]
    public async Task List_PublicTagsOn_AddsTheEffectiveRating_AndThePublicReputation_NeverThePoints()
    {
        await Service().RecordAsync(new ReputationCandidate
        {
            UserId = "farmer-1",
            EventId = "CANCEL#o1",
            Code = ReputationCodes.LateCancel,
            Party = "farmer",
            OrderId = "o1",
            BuyerId = "buyer-9",
            OccurredAt = T0.AddDays(-1)
        }, timeoutPenaltiesOn: true, new TestLambdaLogger());

        var response = await Function(publicTags: true).FunctionHandler(List("buyer-1", "buyer", "farmer-1"), _ctx);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("summary").GetProperty("effectiveRating").GetDecimal().Should().Be(4.2m);
        var reputation = body.GetProperty("reputation");
        reputation.GetProperty("userId").GetString().Should().Be("farmer-1");
        reputation.GetProperty("tier").GetString().Should().Be("good", "warning reads as good");
        reputation.GetProperty("effectiveRating").GetDecimal().Should().Be(4.2m);
        response.Body.Should().NotContain("activePoints").And.NotContain("warning");
    }

    [Fact]
    public async Task List_PublicTagsOff_HasNeither()
    {
        var body = await Ok(List("buyer-1", "buyer", "farmer-1"), publicTags: false);

        body.GetProperty("summary").TryGetProperty("effectiveRating", out _).Should().BeFalse();
        body.TryGetProperty("reputation", out _).Should().BeFalse();
    }

    // ===== GET /ratings/{id} =====

    [Theory]
    [InlineData("buyer-1", "buyer", "order-1:farmer-1", 200)]
    [InlineData("buyer-1", "buyer", "order-2:trucker-1", 200)]
    [InlineData("buyer-1", "buyer", "order-9:nobody", 404)]
    [InlineData("farmer-1", "farmer", "order-1:farmer-1", 200)]
    [InlineData("trucker-1", "trucker", "order-2:trucker-1", 200)]
    [InlineData("farmer-2", "farmer", "order-1:farmer-1", 403)]
    [InlineData("trucker-1", "trucker", "order-1:farmer-1", 403)]
    [InlineData("farmer-1", "farmer", "order-9:nobody", 403)]
    [InlineData("admin-1", "admin", "order-1:farmer-1", 403)]
    [InlineData("someone", null, "order-1:farmer-1", 403)]
    public async Task ById_FollowsTheReadRules(string caller, string? role, string ratingId, int status)
    {
        var request = Request(caller, role);
        request.PathParameters = new Dictionary<string, string> { { "id", ratingId } };

        var response = await Function().FunctionHandler(request, _ctx);

        response.StatusCode.Should().Be(status, response.Body);
    }

    // ===== WC-281: Lite, a farmer rates the buyer =====

    private void AFarmerRatedBuyer2()
    {
        var row = Rating("order-7:buyer-2", "buyer-2", "buyer");
        row["raterId"] = "farmer-1";
        _ratings.GetByIdAsync("order-7:buyer-2").Returns(row);
        _ratings.QueryByRateeAsync("buyer-2", Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>(), Arg.Any<string?>())
            .Returns((new List<Dictionary<string, object>> { row }, (Dictionary<string, AttributeValue>?)null));
        _ratings.GetSummaryAsync("buyer-2", Arg.Any<string?>()).Returns((5.0, 1));
    }

    [Theory]
    [InlineData("farmer-1", "farmer", 200)] // the rater: the app's "already rated" check
    [InlineData("buyer-2", "buyer", 200)] // the ratee
    [InlineData("buyer-1", "buyer", 403)] // another buyer
    [InlineData("farmer-2", "farmer", 403)] // another farmer
    [InlineData("trucker-1", "trucker", 403)]
    public async Task ById_ARatingOfABuyer_IsReadByItsRaterAndItsRateeOnly(string caller, string role, int status)
    {
        AFarmerRatedBuyer2();
        var request = Request(caller, role);
        request.PathParameters = new Dictionary<string, string> { { "id", "order-7:buyer-2" } };

        var response = await Function().FunctionHandler(request, _ctx);

        response.StatusCode.Should().Be(status, response.Body);
    }

    [Fact]
    public async Task ById_ABuyerReadsTheRatingTheyGave_AsBefore()
    {
        // Rating() rows are written by buyer-1.
        var request = Request("buyer-1", "buyer");
        request.PathParameters = new Dictionary<string, string> { { "id", "order-1:farmer-1" } };

        var response = await Function().FunctionHandler(request, _ctx);

        response.StatusCode.Should().Be(200, response.Body);
    }

    [Fact]
    public async Task List_AnotherBuyersReceivedRatings_ReadEmpty_AndAreNotQueried()
    {
        AFarmerRatedBuyer2();

        var body = await Ok(List("buyer-1", "buyer", "buyer-2"));

        body.GetProperty("ratings").GetArrayLength().Should().Be(0);
        body.GetProperty("summary").GetProperty("count").GetInt32().Should().Be(0);
        await _ratings.DidNotReceive().QueryByRateeAsync(
            "buyer-2", Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>(), Arg.Any<string?>());
        await _ratings.DidNotReceive().GetSummaryAsync("buyer-2", Arg.Any<string?>());
    }

    [Theory]
    [InlineData(true)] // a legacy buyer whose users row sits under another id
    [InlineData(false)] // no users or reputation table wired
    public async Task List_AnotherBuyersReceivedRatings_WithNoUsersRow_AreLeftOutOfTheListAndTheSummary(bool withReputation)
    {
        // The repository substitute ignores the filter on purpose: the handler must drop the rows too.
        var received = Rating("order-8:buyer-legacy", "buyer-legacy", "buyer");
        received["raterId"] = "farmer-1";
        _ratings.QueryByRateeAsync("buyer-legacy", Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>(), Arg.Any<string?>())
            .Returns((new List<Dictionary<string, object>> { received }, (Dictionary<string, AttributeValue>?)null));
        _ratings.GetSummaryAsync("buyer-legacy", null).Returns((5.0, 1));
        _ratings.GetSummaryAsync("buyer-legacy", RatingRepository.ExceptBuyerRole).Returns((0.0, 0));
        var function = withReputation ? Function() : new RatingFunction(_ratings);

        var response = await function.FunctionHandler(List("buyer-1", "buyer", "buyer-legacy"), _ctx);

        response.StatusCode.Should().Be(200, response.Body);
        response.Body.Should().NotContain("order-8").And.NotContain("farmer-1");
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("ratings").GetArrayLength().Should().Be(0);
        body.GetProperty("summary").GetProperty("count").GetInt32().Should().Be(0);
        await _ratings.DidNotReceive().QueryByRateeAsync(
            "buyer-legacy", Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>(), null);
        await _ratings.DidNotReceive().GetSummaryAsync("buyer-legacy", null);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task List_ABuyerWithNoUsersRow_StillReadsTheirOwnReceivedRatings(bool withReputation)
    {
        var received = Rating("order-8:buyer-legacy", "buyer-legacy", "buyer");
        _ratings.QueryByRateeAsync("buyer-legacy", Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>(), null)
            .Returns((new List<Dictionary<string, object>> { received }, (Dictionary<string, AttributeValue>?)null));
        _ratings.GetSummaryAsync("buyer-legacy", null).Returns((5.0, 1));
        var function = withReputation ? Function() : new RatingFunction(_ratings);

        var response = await function.FunctionHandler(List("buyer-legacy", "buyer", "buyer-legacy"), _ctx);

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        body.GetProperty("ratings").GetArrayLength().Should().Be(1);
        body.GetProperty("summary").GetProperty("count").GetInt32().Should().Be(1);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("buyer")]
    public async Task List_ABuyerReadsTheirOwnReceivedRatings(string? rateeRole)
    {
        AFarmerRatedBuyer2();

        var body = await Ok(List("buyer-2", "buyer", "buyer-2", rateeRole));

        body.GetProperty("ratings").GetArrayLength().Should().Be(1);
        body.GetProperty("ratings")[0].GetProperty("raterId").GetString().Should().Be("farmer-1");
        body.GetProperty("summary").GetProperty("count").GetInt32().Should().Be(1);
        body.TryGetProperty("reputation", out _).Should().BeFalse();
    }

    [Theory]
    [InlineData("farmer-1", "farmer")]
    [InlineData("trucker-1", "trucker")]
    public async Task List_AFarmerOrTrucker_StillCannotListABuyersRatings(string caller, string role)
    {
        AFarmerRatedBuyer2();

        var response = await Function().FunctionHandler(List(caller, role, "buyer-2"), _ctx);

        response.StatusCode.Should().Be(403, response.Body);
    }

    [Fact]
    public async Task List_TheBuyerRole_ForSomeoneElse_IsStillABadRole()
    {
        var response = await Function().FunctionHandler(List("buyer-1", "buyer", "buyer-2", "buyer"), _ctx);

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("RATING_VALIDATION");
    }

    // ===== helpers =====

    private async Task<JsonElement> Ok(APIGatewayProxyRequest request, bool publicTags = false)
    {
        var response = await Function(publicTags).FunctionHandler(request, _ctx);
        response.StatusCode.Should().Be(200, response.Body);
        return JsonDocument.Parse(response.Body).RootElement.Clone();
    }

    private static APIGatewayProxyRequest List(string caller, string? role, string ratee, string? rateeRole = null)
    {
        var request = Request(caller, role);
        request.QueryStringParameters = new Dictionary<string, string> { { "rateeId", ratee } };
        if (rateeRole != null)
        {
            request.QueryStringParameters["rateeRole"] = rateeRole;
        }

        return request;
    }

    private static APIGatewayProxyRequest Request(string caller, string? role)
    {
        var authorizer = new APIGatewayCustomAuthorizerContext { { "sub", caller } };
        if (role != null)
        {
            authorizer["custom:role"] = role;
        }

        return new APIGatewayProxyRequest
        {
            HttpMethod = "GET",
            Path = "/ratings",
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer }
        };
    }

    private static Dictionary<string, object> Rating(string id, string ratee, string role) => new()
    {
        { "ratingId", id }, { "orderId", id.Split(':')[0] }, { "raterId", "buyer-1" }, { "rateeId", ratee },
        { "rateeRole", role }, { "stars", "5" }, { "createdAt", "2026-07-09T10:00:00Z" },
        { "updatedAt", "2026-07-09T10:00:00Z" }, { "version", "1" }
    };
}
