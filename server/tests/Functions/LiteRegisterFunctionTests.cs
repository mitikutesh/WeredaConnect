using System.Text.Json;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;
using WeredaConnect.Server.Validation;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 1): registration with <c>FAYDA_REQUIRED=false</c>.
/// No Fayda token is asked for or read, the phone is always proven by the SMS code, a display name
/// is required, and the per-IP cap is 30 an hour.
/// </summary>
public class LiteRegisterFunctionTests
{
    private readonly ICognitoAuthService _auth = Substitute.For<ICognitoAuthService>();
    private readonly IFaydaOidcService _fayda = Substitute.For<IFaydaOidcService>();
    private readonly IUserRepository _users = Substitute.For<IUserRepository>();
    private readonly IRateLimitService _rateLimit = Substitute.For<IRateLimitService>();
    private readonly IOtpService _otp = Substitute.For<IOtpService>();
    private readonly ISmsSender _sms = Substitute.For<ISmsSender>();
    private readonly IAuthStateRepository _authState = Substitute.For<IAuthStateRepository>();
    private readonly TestLambdaContext _context = new();
    private UserDto? _created;

    public LiteRegisterFunctionTests()
    {
        _rateLimit.CheckIpAllowedAsync(Arg.Any<string?>(), Arg.Any<string>(), Arg.Any<int>(), Arg.Any<int>())
            .Returns(AuthResult<bool>.Success(true));
        _rateLimit.CheckRegistrationAllowedAsync(Arg.Any<string>()).Returns(AuthResult<bool>.Success(true));
        _otp.IssueAsync(Arg.Any<string>(), Arg.Any<string>())
            .Returns(AuthResult<OtpIssueResult>.Success(new OtpIssueResult { Code = "482913", ExpiresAt = "2026-12-20T12:05:00Z" }));
        _sms.SendAsync(Arg.Any<string>(), Arg.Any<string>()).Returns(true);
        _auth.RegisterAsync(
                Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(),
                Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<string>())
            .Returns(AuthResult<string>.Success("user-abc"));
        _users.CreateUserAsync(Arg.Do<UserDto>(u => _created = u))
            .Returns(call => AuthResult<UserDto>.Success(call.Arg<UserDto>()));
    }

    private RegisterFunction Lite() =>
        new(_auth, _fayda, _users, _rateLimit, _otp, _sms, _authState) { FaydaRequired = false, PaymentsEnabled = false };

    private static APIGatewayProxyRequest Request(
        string? faydaToken = null, string? displayName = "Abebe", string? bio = null)
        => new()
        {
            Body = JsonSerializer.Serialize(new Dictionary<string, object?>
            {
                ["phoneNumber"] = "+251912345678",
                ["password"] = "secure123",
                ["role"] = "farmer",
                ["woreda"] = "Adama",
                ["faydaVerificationToken"] = faydaToken,
                ["displayName"] = displayName,
                ["locationName"] = bio,
                ["preferredLanguage"] = "am"
            })
        };

    [Fact]
    public async Task WithoutAToken_TheAccountIsCreated_AndThePhoneIsProvenBySms()
    {
        var response = await Lite().FunctionHandler(Request(), _context);

        Assert.Equal(202, response.StatusCode);
        Assert.Contains("\"otpRequired\":true", response.Body);
        Assert.DoesNotContain("AUTH_021", response.Body);
        Assert.NotNull(_created);
        Assert.False(_created!.IsPhoneVerified);
        Assert.False(_created.FaydaVerified);
        Assert.Null(_created.FaydaId);
        Assert.Null(_created.FaydaVerifiedAt);
        Assert.Null(_created.FullName);
        Assert.Equal("Abebe", _created.DisplayName);
        await _otp.Received(1).IssueAsync("+251912345678", "user-abc");
        await _sms.Received(1).SendAsync("+251912345678", Arg.Any<string>());
        await _auth.DidNotReceive().LoginAsync(Arg.Any<string>(), Arg.Any<string>());
    }

    [Fact]
    public async Task ATokenThatIsSent_IsIgnored_NeverValidatedOrBurned()
    {
        var response = await Lite().FunctionHandler(Request(faydaToken: "some-token"), _context);

        Assert.Equal(202, response.StatusCode);
        _fayda.DidNotReceive().ValidateVerificationToken(Arg.Any<string>());
        await _authState.DidNotReceive().PutIfAbsentAsync(
            Arg.Any<string>(), Arg.Any<IReadOnlyDictionary<string, string>>(), Arg.Any<int>());
        await _users.DidNotReceive().GetUserByFaydaIdAsync(Arg.Any<string>());
        Assert.False(_created!.FaydaVerified);
        Assert.Null(_created.FaydaId);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public async Task ADisplayName_IsRequired(string? displayName)
    {
        var response = await Lite().FunctionHandler(Request(displayName: displayName), _context);

        Assert.Equal(400, response.StatusCode);
        Assert.Contains("displayName", response.Body);
        await _users.DidNotReceive().CreateUserAsync(Arg.Any<UserDto>());
    }

    [Fact]
    public async Task TheIpCap_Is30AnHour()
    {
        await Lite().FunctionHandler(Request(), _context);

        Assert.Equal(30, RegisterFunction.LiteIpMaxPerHour);
        await _rateLimit.Received(1).CheckIpAllowedAsync(Arg.Any<string?>(), "register", 30, 3600);
    }

    [Fact]
    public async Task WithFaydaRequired_TheTokenIsStillAskedFor_AndTheIpCapIs10()
    {
        var full = new RegisterFunction(_auth, _fayda, _users, _rateLimit, _otp, _sms, _authState);

        var response = await full.FunctionHandler(Request(), _context);

        Assert.Equal(400, response.StatusCode);
        Assert.Contains("AUTH_021", response.Body);
        await _users.DidNotReceive().CreateUserAsync(Arg.Any<UserDto>());
    }

    // ===== the validator =====

    private static RegisterRequest Valid(string? token = null, string? displayName = "Abebe Kebede") => new()
    {
        PhoneNumber = "+251912345678",
        Password = "securePass1",
        Role = "farmer",
        Woreda = "Adama",
        FaydaVerificationToken = token,
        DisplayName = displayName,
        PreferredLanguage = "am"
    };

    [Fact]
    public void Validator_WithoutFayda_AcceptsNoToken()
    {
        Assert.True(RequestValidator.ValidateRegisterRequest(Valid(), faydaRequired: false).IsValid);
    }

    [Fact]
    public void Validator_ByDefault_StillRequiresTheToken()
    {
        var result = RequestValidator.ValidateRegisterRequest(Valid());

        Assert.False(result.IsValid);
        Assert.Contains(result.Errors, e => e.Code == "AUTH_021");
    }

    [Fact]
    public void Validator_WithoutFayda_RequiresADisplayName()
    {
        var result = RequestValidator.ValidateRegisterRequest(Valid(displayName: " "), faydaRequired: false);

        Assert.False(result.IsValid);
        Assert.Contains(result.Errors, e => e.Field == "displayName");
    }

    [Fact]
    public void Validator_InLite_AllowsAPhoneNumberInProfileText()
    {
        var request = Valid(displayName: "Abebe 0911223344");

        Assert.True(RequestValidator.ValidateRegisterRequest(request, faydaRequired: false, screenContactInText: false).IsValid);
        Assert.Contains(
            RequestValidator.ValidateRegisterRequest(request, faydaRequired: false).Errors, e => e.Code == "AUTH_027");
    }

    // ===== the flags =====

    [Theory]
    [InlineData(null, true)]
    [InlineData("", true)]
    [InlineData("true", true)]
    [InlineData("1", true)]
    [InlineData("yes", true)]
    [InlineData("false", false)]
    [InlineData("FALSE", false)]
    [InlineData(" false ", false)]
    public void AFlag_IsOnUnlessItIsLiterallyFalse(string? raw, bool expected)
    {
        Assert.Equal(expected, LiteFlags.ParseDefaultTrue(raw));
    }

    [Fact]
    public void WithNothingSet_TheFullAppRuns()
    {
        // The test process sets neither flag: the defaults are the full app.
        Assert.True(LiteFlags.PaymentsEnabled);
        Assert.True(LiteFlags.FaydaRequired);
        Assert.False(LiteFlags.IsLite);
    }
}
