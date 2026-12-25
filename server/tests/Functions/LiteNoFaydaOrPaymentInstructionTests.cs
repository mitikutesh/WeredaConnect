using System.Text.Json;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md invariants): every entry point a Lite client can reach, run
/// with <c>PAYMENTS_ENABLED=false</c> and <c>FAYDA_REQUIRED=false</c> by accounts that never did
/// Fayda and hold no fresh sign-in. None answers with a Fayda or payment instruction
/// (<c>ORDER_KYC_REQUIRED</c>, <c>AUTH_041</c>, a checkout, a payment status), and no status that
/// belongs to a payment is ever accepted.
/// </summary>
public class LiteNoFaydaOrPaymentInstructionTests : LiteSyncTestBase
{
    /// <summary>What a Lite answer must never carry: the codes and words that send a user to Fayda or to a payment.</summary>
    private static readonly string[] Forbidden =
    {
        "ORDER_KYC_REQUIRED", "KYC", "AUTH_021", "AUTH_041",
        "pending_payment", "payment_submitted", "payment_failed", "funded", "disbursing",
        "checkout", "paymentUrl", "telebirr", "Telebirr", "escrow", "Escrow", "refund", "payout",
        "Fayda verification", "verify with Fayda", "Fayda login", "verify your identity"
    };

    private static readonly string[] PaymentStatuses =
    {
        "pending_payment", "payment_submitted", "payment_failed", "funded", "awaiting_transport",
        "pickup_confirmed", "in_transit", "delivered", "disbursing", "disputed", "dispute_resolved"
    };

    /// <summary>A request worth 40,950 ETB: far above every KYC and step-up threshold of the full app.</summary>
    private static Dictionary<string, object> BigRequest() => new()
    {
        { "buyerId", BuyerId }, { "farmerId", FarmerId }, { "listingId", CropId },
        { "buyerName", "Selam Traders" }, { "farmerName", "Abebe Kebede" },
        { "cropType", "teff" }, { "quantity", 900 }, { "pricePerUnit", 45.5 }
    };

    private Dictionary<string, object> BigStored(string status)
        => RequestIn(status, o =>
        {
            o["quantity"] = 900.0;
            o["cropCost"] = 40950.0;
            o["orderTotal"] = 40950.0;
        });

    private async Task<string> SyncBody(string caller, string role, SyncOperationRequest operation)
        => (await RunAsync(caller, role, operation)).ToString();

    private async Task<string> Transition(string from, string to, string caller, string role)
    {
        BigStored(from);
        var result = await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", to } }));
        StatusOf(result).Should().Be("success", result.ToString());
        return result.ToString();
    }

    private Dictionary<string, Func<Task<string>>> Cases() => new()
    {
        ["register without a Fayda token"] = async () =>
        {
            var auth = Substitute.For<ICognitoAuthService>();
            var users = Substitute.For<IUserRepository>();
            var rateLimit = Substitute.For<IRateLimitService>();
            var otp = Substitute.For<IOtpService>();
            var sms = Substitute.For<ISmsSender>();
            rateLimit.CheckIpAllowedAsync(Arg.Any<string?>(), Arg.Any<string>(), Arg.Any<int>(), Arg.Any<int>())
                .Returns(AuthResult<bool>.Success(true));
            rateLimit.CheckRegistrationAllowedAsync(Arg.Any<string>()).Returns(AuthResult<bool>.Success(true));
            otp.IssueAsync(Arg.Any<string>(), Arg.Any<string>())
                .Returns(AuthResult<OtpIssueResult>.Success(new OtpIssueResult { Code = "482913", ExpiresAt = "2026-12-20T12:05:00Z" }));
            sms.SendAsync(Arg.Any<string>(), Arg.Any<string>()).Returns(true);
            auth.RegisterAsync(
                    Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(),
                    Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<string>())
                .Returns(AuthResult<string>.Success("user-abc"));
            users.CreateUserAsync(Arg.Any<UserDto>()).Returns(call => AuthResult<UserDto>.Success(call.Arg<UserDto>()));
            var function = new RegisterFunction(
                auth, Substitute.For<IFaydaOidcService>(), users, rateLimit, otp, sms, Substitute.For<IAuthStateRepository>())
            {
                FaydaRequired = false,
                PaymentsEnabled = false
            };

            var response = await function.FunctionHandler(new APIGatewayProxyRequest
            {
                Body = JsonSerializer.Serialize(new
                {
                    phoneNumber = "+251912345678",
                    password = "secure123",
                    role = "buyer",
                    woreda = "Adama",
                    displayName = "Selam",
                    preferredLanguage = "am"
                })
            }, new TestLambdaContext());

            response.StatusCode.Should().Be(202, response.Body);
            return response.Body;
        },
        ["create a request above every threshold"] = async () =>
        {
            var result = await RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", BigRequest()));
            StatusOf(result).Should().Be("success", result.ToString());
            return result.ToString();
        },
        ["farmer accepts"] = () => Transition("created", "accepted", FarmerId, "farmer"),
        ["farmer rejects"] = () => Transition("created", "rejected", FarmerId, "farmer"),
        ["buyer withdraws"] = () => Transition("created", "cancelled", BuyerId, "buyer"),
        ["buyer completes"] = () => Transition("accepted", "settled", BuyerId, "buyer"),
        ["farmer completes"] = () => Transition("accepted", "settled", FarmerId, "farmer"),
        ["buyer cancels an accepted request"] = () => Transition("accepted", "cancelled", BuyerId, "buyer"),
        ["farmer cancels an accepted request"] = () => Transition("accepted", "cancelled", FarmerId, "farmer"),
        ["a delivery is refused"] = () => SyncBody(BuyerId, "buyer", Op("delivery", "delivery-1", "create",
            new Dictionary<string, object> { { "orderId", OrderId }, { "deliveryType", "self_pickup" } })),
        ["buyer messages a crop's farmer"] = () => SyncBody(BuyerId, "buyer", MessageOp("crop", CropId, BuyerId, FarmerId)),
        ["buyer messages a trip's trucker"] = () => SyncBody(BuyerId, "buyer", MessageOp("trip", TripId, BuyerId, TruckerId)),
        ["farmer messages on a pending request"] = () =>
        {
            BigStored("created");
            return SyncBody(FarmerId, "farmer", MessageOp("order", OrderId, FarmerId, BuyerId));
        },
        ["a message on a closed request"] = () =>
        {
            BigStored("cancelled");
            return SyncBody(BuyerId, "buyer", MessageOp("order", OrderId, BuyerId, FarmerId));
        },
        ["a message on a delivery thread"] = ()
            => SyncBody(BuyerId, "buyer", MessageOp("delivery", "delivery-1", BuyerId, FarmerId)),
        ["buyer rates the farmer"] = () =>
        {
            BigStored("settled");
            return SyncBody(BuyerId, "buyer", Op("rating", $"{OrderId}:{FarmerId}", "create", new Dictionary<string, object>
            {
                { "ratingId", $"{OrderId}:{FarmerId}" }, { "orderId", OrderId }, { "raterId", BuyerId },
                { "rateeId", FarmerId }, { "rateeRole", "farmer" }, { "stars", 4 }
            }));
        },
        ["a rating before completion"] = () =>
        {
            BigStored("accepted");
            return SyncBody(BuyerId, "buyer", Op("rating", $"{OrderId}:{FarmerId}", "create", new Dictionary<string, object>
            {
                { "ratingId", $"{OrderId}:{FarmerId}" }, { "orderId", OrderId }, { "raterId", BuyerId },
                { "rateeId", FarmerId }, { "rateeRole", "farmer" }, { "stars", 4 }
            }));
        },
        ["block a user"] = () =>
        {
            Users.BlockUserAsync(FarmerId, BuyerId, 200).Returns(UserBlockResult.Blocked);
            return SyncBody(FarmerId, "farmer", Op("user_block", BuyerId, "create", new Dictionary<string, object>(), FarmerId));
        },
        ["report a user"] = () =>
        {
            Stored("crop", CropId, BuyerId, FarmerId);
            return SyncBody(FarmerId, "farmer", Op("listing_report", $"user#{BuyerId}", "create", new Dictionary<string, object>
            {
                { "listingType", "user" }, { "listingId", BuyerId }, { "reason", "scam" }
            }, FarmerId));
        },
        ["reveal a crop's phone"] = async () =>
        {
            var response = await Build().FunctionHandler(new APIGatewayProxyRequest
            {
                HttpMethod = "POST",
                Path = "/contact/reveal",
                Body = "{\"listingType\":\"crop\",\"listingId\":\"crop-1\"}",
                RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
                {
                    Authorizer = new APIGatewayCustomAuthorizerContext { { "userId", BuyerId }, { "custom:role", "buyer" } }
                }
            }, Context);
            response.StatusCode.Should().Be(200, response.Body);
            return response.Body;
        },
        ["read a request"] = async () =>
        {
            Orders.GetByIdAsync(OrderId).Returns(BigStored("accepted"));
            var response = await new OrderFunction(Orders, Users) { PaymentsEnabled = false }.FunctionHandler(
                new APIGatewayProxyRequest
                {
                    HttpMethod = "GET",
                    Path = $"/orders/{OrderId}",
                    PathParameters = new Dictionary<string, string> { { "id", OrderId } },
                    RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
                    {
                        Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", BuyerId } }
                    }
                }, Context);
            response.StatusCode.Should().Be(200, response.Body);
            return response.Body;
        },
        ["the expiry cron"] = async () =>
        {
            Orders.QueryByStatusForCronAsync(Arg.Any<string>(), Arg.Any<string?>()).Returns(new List<Dictionary<string, object>>
            {
                new() { { "orderId", OrderId }, { "status", "created" }, { "version", "2" }, { "createdAt", "2026-11-01T00:00:00Z" } }
            });
            BigStored("created");
            var response = await new OrderCronFunction(Orders, Audit) { PaymentsEnabled = false, LiteClock = () => Now }
                .FunctionHandler(new APIGatewayProxyRequest { HttpMethod = "POST", Body = "{\"action\":\"auto_cancel_expired\"}" }, Context);
            response.StatusCode.Should().Be(200, response.Body);
            return response.Body + " " + string.Join(" ", WrittenOrder!.Select(kv => $"{kv.Key}={kv.Value}"));
        }
    };

    public static IEnumerable<object[]> EntryPoints()
        => new LiteNoFaydaOrPaymentInstructionTests().Cases().Keys.Select(name => new object[] { name });

    [Theory]
    [MemberData(nameof(EntryPoints))]
    public async Task ALiteEntryPoint_NeverAnswersWithAFaydaOrPaymentInstruction(string entryPoint)
    {
        var answer = await Cases()[entryPoint]();

        answer.Should().NotBeNullOrWhiteSpace();
        foreach (var marker in Forbidden)
        {
            answer.Should().NotContain(marker, $"'{entryPoint}' must not send a Lite user to Fayda or to a payment");
        }
    }

    public static IEnumerable<object[]> PaymentStatusAttempts()
        => from status in PaymentStatuses
           from current in new[] { "created", "accepted", "rejected", "cancelled", "settled" }
           from caller in new[] { (BuyerId, "buyer"), (FarmerId, "farmer") }
           select new object[] { current, status, caller.Item1, caller.Item2 };

    [Theory]
    [MemberData(nameof(PaymentStatusAttempts))]
    public async Task APaymentStatus_IsNeverAccepted(string current, string status, string caller, string role)
    {
        BigStored(current);

        var result = await RunAsync(caller, role, OrderUpdate(caller, new()
        {
            { "status", status }, { "paymentMethod", "telebirr" }, { "cbeTransactionId", "FT123456" }
        }));

        StatusOf(result).Should().Be("error");
        MessageOf(result).Should().StartWith("ORDER_STATUS_NOT_AVAILABLE:");
        MessageOf(result).Should().NotContain("KYC").And.NotContain("AUTH_04");
        await NoOrderWritten();
        Escrows.ReceivedCalls().Should().BeEmpty();
    }

    [Fact]
    public async Task NoLiteWrite_EverStoresAPaymentStatus()
    {
        // Every status a Lite order write can store, across the whole machine and the cron.
        var stored = new HashSet<string>();
        foreach (var (from, to, caller, role) in new[]
                 {
                     ("created", "accepted", FarmerId, "farmer"), ("created", "rejected", FarmerId, "farmer"),
                     ("created", "cancelled", BuyerId, "buyer"), ("accepted", "settled", BuyerId, "buyer"),
                     ("accepted", "cancelled", FarmerId, "farmer")
                 })
        {
            BigStored(from);
            await RunAsync(caller, role, OrderUpdate(caller, new() { { "status", to } }));
            stored.Add(WrittenOrder!["status"].ToString()!);
            WrittenOrder.Keys.Should().NotContain(k => k.StartsWith("payment", StringComparison.OrdinalIgnoreCase)
                                                       || k.StartsWith("telebirr", StringComparison.OrdinalIgnoreCase));
        }

        stored.Should().BeSubsetOf(new[] { "accepted", "rejected", "cancelled", "settled" });
        stored.Should().NotIntersectWith(PaymentStatuses);
    }

    [Fact]
    public async Task ARequestAboveEveryThreshold_NeedsNoIdentityCheck()
    {
        // Neither party is Fayda-verified and the total is 40,950 ETB.
        UserRows[BuyerId].FaydaVerified.Should().BeFalse();
        UserRows[FarmerId].FaydaVerified.Should().BeFalse();

        var result = await RunAsync(BuyerId, "buyer", Op("order", OrderId, "create", BigRequest()));

        StatusOf(result).Should().Be("success", result.ToString());
        Convert.ToDouble(CreatedOrder!["orderTotal"]).Should().Be(40950);
    }
}
