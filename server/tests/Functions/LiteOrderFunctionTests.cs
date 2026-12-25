using System.Text.Json;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 3): in Lite the buyer and the farmer of a request
/// read each other's phone on the order from <c>created</c> on, until it is rejected or cancelled.
/// </summary>
public class LiteOrderFunctionTests
{
    private const string BuyerPhone = "+251911000001";
    private const string FarmerPhone = "+251911000002";

    private readonly IOrderRepository _orders = Substitute.For<IOrderRepository>();
    private readonly IUserRepository _users = Substitute.For<IUserRepository>();
    private readonly TestLambdaContext _context = new();

    private readonly Dictionary<string, UserContactCard> _cards = new()
    {
        ["buyer-001"] = new UserContactCard(BuyerPhone, new HashSet<string>()),
        ["farmer-001"] = new UserContactCard(FarmerPhone, new HashSet<string>())
    };

    public LiteOrderFunctionTests()
    {
        _users.GetContactCardsAsync(Arg.Any<IReadOnlyCollection<string>>())
            .Returns(call => (IReadOnlyDictionary<string, UserContactCard>)call.Arg<IReadOnlyCollection<string>>()
                .Where(_cards.ContainsKey)
                .ToDictionary(id => id, id => _cards[id]));
    }

    private OrderFunction Function(bool paymentsEnabled = false) => new(_orders, _users) { PaymentsEnabled = paymentsEnabled };

    private static Dictionary<string, object> Request(string status) => new()
    {
        { "orderId", "order-001" }, { "listingId", "listing-001" }, { "createdAt", "2026-12-18T08:00:00Z" },
        { "buyerId", "buyer-001" }, { "farmerId", "farmer-001" },
        { "buyerName", "Abebe Kebede" }, { "farmerName", "Mulu Tadesse" },
        { "cropType", "teff" }, { "quantity", "500" }, { "pricePerUnit", "45" },
        { "cropCost", "22500" }, { "commissionRate", "0" }, { "commissionAmount", "0" }, { "orderTotal", "22500" },
        { "status", status }, { "version", "2" }, { "updatedAt", "2026-12-18T08:00:00Z" }
    };

    private static APIGatewayProxyRequest Detail(string userId) => new()
    {
        HttpMethod = "GET",
        Path = "/orders/order-001",
        PathParameters = new Dictionary<string, string> { { "id", "order-001" } },
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", userId } }
        }
    };

    private static JsonElement OrderOf(string body)
    {
        using var doc = JsonDocument.Parse(body);
        var root = doc.RootElement;
        return (root.TryGetProperty("order", out var single) ? single : root.GetProperty("orders")[0]).Clone();
    }

    private static string? Text(JsonElement order, string field)
        => order.TryGetProperty(field, out var value) ? value.GetString() : null;

    [Theory]
    [InlineData("accepted")]
    [InlineData("settled")]
    public async Task AnAcceptedOrCompletedRequest_GivesTheBuyerAndTheFarmerEachOthersPhone(string status)
    {
        _orders.GetByIdAsync("order-001").Returns(Request(status));

        foreach (var caller in new[] { "buyer-001", "farmer-001" })
        {
            var response = await Function().FunctionHandler(Detail(caller), _context);

            response.StatusCode.Should().Be(200, response.Body);
            var order = OrderOf(response.Body);
            order.GetProperty("contactOpen").GetBoolean().Should().BeTrue();
            Text(order, "buyerPhone").Should().Be(BuyerPhone);
            Text(order, "farmerPhone").Should().Be(FarmerPhone);
            Text(order, "truckerPhone").Should().BeNull();
        }
    }

    [Theory]
    [InlineData("created")]
    [InlineData("rejected")]
    [InlineData("cancelled")]
    public async Task APendingRejectedOrCancelledRequest_GivesNoPhone_AndReadsNone(string status)
    {
        _orders.GetByIdAsync("order-001").Returns(Request(status));

        foreach (var caller in new[] { "buyer-001", "farmer-001" })
        {
            var response = await Function().FunctionHandler(Detail(caller), _context);

            response.StatusCode.Should().Be(200, response.Body);
            var order = OrderOf(response.Body);
            order.GetProperty("contactOpen").GetBoolean().Should().BeFalse();
            Text(order, "buyerPhone").Should().BeNull();
            Text(order, "farmerPhone").Should().BeNull();
            response.Body.Should().NotContain("+251");
        }

        await _users.DidNotReceive().GetContactCardsAsync(Arg.Any<IReadOnlyCollection<string>>());
        await _users.DidNotReceive().GetPhoneNumbersAsync(Arg.Any<IReadOnlyCollection<string>>());
    }

    [Theory]
    [InlineData("buyer-001", "farmer-001")]
    [InlineData("farmer-001", "buyer-001")]
    public async Task WhenEitherPartyBlockedTheOther_AnAcceptedRequestGivesNoPhone(string blocker, string blocked)
    {
        _cards[blocker] = _cards[blocker] with { BlockedUserIds = new HashSet<string> { blocked } };
        _orders.GetByIdAsync("order-001").Returns(Request("accepted"));

        foreach (var caller in new[] { "buyer-001", "farmer-001" })
        {
            var response = await Function().FunctionHandler(Detail(caller), _context);

            OrderOf(response.Body).GetProperty("contactOpen").GetBoolean().Should().BeFalse();
            response.Body.Should().NotContain("+251");
        }
    }

    [Fact]
    public async Task WhenAPartysRowCannotBeRead_NoPhoneIsGiven()
    {
        _cards.Remove("farmer-001");
        _orders.GetByIdAsync("order-001").Returns(Request("accepted"));

        var response = await Function().FunctionHandler(Detail("farmer-001"), _context);

        OrderOf(response.Body).GetProperty("contactOpen").GetBoolean().Should().BeFalse();
        response.Body.Should().NotContain("+251");
    }

    [Fact]
    public async Task InTheFullApp_ACreatedOrderGivesNoPhone()
    {
        _orders.GetByIdAsync("order-001").Returns(Request("created"));

        var response = await Function(paymentsEnabled: true).FunctionHandler(Detail("buyer-001"), _context);

        response.StatusCode.Should().Be(200, response.Body);
        var order = OrderOf(response.Body);
        order.GetProperty("contactOpen").GetBoolean().Should().BeFalse();
        Text(order, "farmerPhone").Should().BeNull();
    }

    [Fact]
    public async Task TheList_OpensEachRequestOnItsOwnStatus()
    {
        var open = Request("accepted");
        var closed = Request("created");
        closed["orderId"] = "order-002";
        _orders.QueryOrdersAsync(
                Arg.Any<string?>(), Arg.Any<string?>(), Arg.Any<string?>(), Arg.Any<string?>(),
                Arg.Any<string?>(), Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>())
            .Returns((new List<Dictionary<string, object>> { open, closed }, (Dictionary<string, AttributeValue>?)null));

        var response = await Function().FunctionHandler(new APIGatewayProxyRequest
        {
            HttpMethod = "GET",
            Path = "/orders",
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
            {
                Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "farmer-001" }, { "custom:role", "farmer" } }
            }
        }, _context);

        response.StatusCode.Should().Be(200, response.Body);
        var orders = JsonDocument.Parse(response.Body).RootElement.GetProperty("orders");
        Text(orders[0], "buyerPhone").Should().Be(BuyerPhone);
        Text(orders[1], "buyerPhone").Should().BeNull();
    }

    [Fact]
    public async Task ACompletedRequest_CarriesWhenItWasCompleted()
    {
        var request = Request("settled");
        request["settledAt"] = "2026-12-19T10:00:00.0000000Z";
        _orders.GetByIdAsync("order-001").Returns(request);

        var lite = await Function().FunctionHandler(Detail("buyer-001"), _context);
        var full = await Function(paymentsEnabled: true).FunctionHandler(Detail("buyer-001"), _context);

        Text(OrderOf(lite.Body), "settledAt").Should().Be("2026-12-19T10:00:00.0000000Z");
        full.Body.Should().NotContain("settledAt");
    }
}
