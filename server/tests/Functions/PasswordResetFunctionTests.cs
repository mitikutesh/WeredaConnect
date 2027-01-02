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

public class PasswordResetFunctionTests
{
    private readonly ICognitoAuthService _mockAuth;
    private readonly IRateLimitService _mockRateLimit;
    private readonly PasswordResetFunction _function;
    private readonly TestLambdaContext _context;

    public PasswordResetFunctionTests()
    {
        _mockAuth = Substitute.For<ICognitoAuthService>();
        _mockRateLimit = Substitute.For<IRateLimitService>();
        _function = new PasswordResetFunction(_mockAuth, _mockRateLimit);
        _context = new TestLambdaContext();

        // Default: the source IP is under its cap
        _mockRateLimit.CheckIpAllowedAsync(Arg.Any<string?>(), Arg.Any<string>(), Arg.Any<int>(), Arg.Any<int>())
            .Returns(AuthResult<bool>.Success(true));

        // Default: rate limit allows OTP attempts
        _mockRateLimit.CheckResetAttemptAllowedAsync(Arg.Any<string>())
            .Returns(AuthResult<bool>.Success(true));
    }

    private static readonly JsonSerializerOptions SerializerOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    private static APIGatewayProxyRequest MakeRequest(string path, object body) => new()
    {
        Path = path,
        Body = JsonSerializer.Serialize(body, SerializerOptions)
    };

    // ─── FunctionHandler routing ─────────────────────────────────────────────

    [Fact]
    public async Task FunctionHandler_UnknownPath_Returns404()
    {
        var request = new APIGatewayProxyRequest { Path = "/auth/unknown" };

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(404, response.StatusCode);
        Assert.Contains("AUTH_020", response.Body);
    }

    [Fact]
    public async Task FunctionHandler_NullPath_Returns404()
    {
        var request = new APIGatewayProxyRequest { Path = null };

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(404, response.StatusCode);
    }

    // ─── ForgotPassword: success ─────────────────────────────────────────────

    [Fact]
    public async Task ForgotPassword_ValidPhone_Returns200WithMessage()
    {
        _mockAuth.ForgotPasswordAsync(Arg.Any<string>())
            .Returns(AuthResult<string>.Success("SMS"));

        var request = MakeRequest("/auth/forgot-password", new
        {
            phoneNumber = "+251912345678"
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(200, response.StatusCode);
        Assert.Contains("verification code", response.Body);
    }

    [Fact]
    public async Task ForgotPassword_NormalizesEthiopianPhonePrefix()
    {
        _mockAuth.ForgotPasswordAsync("+251912345678")
            .Returns(AuthResult<string>.Success("SMS"));

        // 0-prefix should be normalised to +251
        var request = MakeRequest("/auth/forgot-password", new
        {
            phoneNumber = "0912345678"
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(200, response.StatusCode);
        await _mockAuth.Received(1).ForgotPasswordAsync("+251912345678");
    }

    // ─── ForgotPassword: validation errors ───────────────────────────────────

    [Fact]
    public async Task ForgotPassword_InvalidJson_Returns400()
    {
        var request = new APIGatewayProxyRequest
        {
            Path = "/auth/forgot-password",
            Body = "{{bad"
        };

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(400, response.StatusCode);
        Assert.Contains("AUTH_007", response.Body);
    }

    [Fact]
    public async Task ForgotPassword_MissingPhoneNumber_Returns400()
    {
        var request = MakeRequest("/auth/forgot-password", new { });

        var response = await _function.FunctionHandler(request, _context);

        // SIM-27 (auth-api 2.13.0): AUTH_001 like a malformed phone; it was AUTH_007.
        Assert.Equal(400, response.StatusCode);
        Assert.Contains("\"code\":\"AUTH_001\"", response.Body);
        Assert.Contains("\"field\":\"phoneNumber\"", response.Body);
    }

    [Theory]
    [InlineData("{\"confirmationCode\":\"123456\",\"newPassword\":\"newpass12\"}", "AUTH_001", "phoneNumber")]
    [InlineData("{\"phoneNumber\":\"+251912345678\",\"newPassword\":\"newpass12\"}", "AUTH_022", "confirmationCode")]
    [InlineData("{\"phoneNumber\":\"+251912345678\",\"confirmationCode\":\"123456\"}", "AUTH_024", "newPassword")]
    public async Task ResetPassword_MissingField_AnswersThatFieldsCode(string body, string code, string field)
    {
        // SIM-27: the code a wrong value of the field gets, not AUTH_007.
        var response = await _function.FunctionHandler(
            new APIGatewayProxyRequest { Path = "/auth/reset-password", Body = body }, _context);

        Assert.Equal(400, response.StatusCode);
        Assert.Contains($"\"code\":\"{code}\"", response.Body);
        Assert.Contains($"\"field\":\"{field}\"", response.Body);
    }

    [Fact]
    public async Task ForgotPassword_InvalidPhoneFormat_Returns400()
    {
        var request = MakeRequest("/auth/forgot-password", new
        {
            phoneNumber = "notaphone"
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(400, response.StatusCode);
    }

    // ─── ForgotPassword: rate limiting ───────────────────────────────────────

    [Fact]
    public async Task ForgotPassword_RateLimited_Returns429WithoutCallingCognito()
    {
        _mockRateLimit.CheckResetAttemptAllowedAsync(Arg.Any<string>())
            .Returns(AuthResult<bool>.Failure(429, "AUTH_006", "Too many attempts.", retryAfterSeconds: 600));

        var request = MakeRequest("/auth/forgot-password", new
        {
            phoneNumber = "+251912345678"
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(429, response.StatusCode);
        Assert.Contains("AUTH_006", response.Body);
        await _mockAuth.DidNotReceive().ForgotPasswordAsync(Arg.Any<string>());
    }

    [Fact]
    public async Task ForgotPassword_UserNotFound_Returns200ToPreventEnumeration()
    {
        // UserNotFound must not be distinguishable from success — prevents phone enumeration.
        _mockAuth.ForgotPasswordAsync(Arg.Any<string>())
            .Returns(AuthResult<string>.Failure(404, "AUTH_013", "User not found.", "phoneNumber"));

        var request = MakeRequest("/auth/forgot-password", new
        {
            phoneNumber = "+251900000000"
        });

        var response = await _function.FunctionHandler(request, _context);

        // Must be 200, not 404 — client cannot tell whether the number is registered
        Assert.Equal(200, response.StatusCode);
        Assert.DoesNotContain("AUTH_013", response.Body);
        Assert.DoesNotContain("not found", response.Body);
        await _mockRateLimit.Received(1).RecordFailedResetAttemptAsync("+251900000000");
    }

    [Fact]
    public async Task ForgotPassword_CognitoFailure_RecordsFailedOtpAttempt()
    {
        _mockAuth.ForgotPasswordAsync(Arg.Any<string>())
            .Returns(AuthResult<string>.Failure(500, "AUTH_008", "Service unavailable."));

        var request = MakeRequest("/auth/forgot-password", new
        {
            phoneNumber = "+251912345678"
        });

        await _function.FunctionHandler(request, _context);

        await _mockRateLimit.Received(1).RecordFailedResetAttemptAsync("+251912345678");
    }

    // ─── ResetPassword: success ──────────────────────────────────────────────

    [Fact]
    public async Task ResetPassword_ValidRequest_Returns200()
    {
        _mockAuth.ConfirmForgotPasswordAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .Returns(AuthResult<bool>.Success(true));

        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "+251912345678",
            confirmationCode = "123456",
            newPassword = "NewPass1dev"
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(200, response.StatusCode);
        Assert.Contains("passwordReset", response.Body);
    }

    [Fact]
    public async Task ResetPassword_NormalizesPhonePrefix()
    {
        _mockAuth.ConfirmForgotPasswordAsync("+251912345678", Arg.Any<string>(), Arg.Any<string>())
            .Returns(AuthResult<bool>.Success(true));

        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "0912345678",
            confirmationCode = "123456",
            newPassword = "NewPass1dev"
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(200, response.StatusCode);
        await _mockAuth.Received(1)
            .ConfirmForgotPasswordAsync("+251912345678", Arg.Any<string>(), Arg.Any<string>());
    }

    // ─── ResetPassword: validation errors ────────────────────────────────────

    [Fact]
    public async Task ResetPassword_InvalidJson_Returns400()
    {
        var request = new APIGatewayProxyRequest
        {
            Path = "/auth/reset-password",
            Body = "{{bad"
        };

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(400, response.StatusCode);
        Assert.Contains("AUTH_007", response.Body);
    }

    [Fact]
    public async Task ResetPassword_MissingConfirmationCode_Returns400()
    {
        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "+251912345678",
            confirmationCode = "",
            newPassword = "NewPass1dev"
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(400, response.StatusCode);
        Assert.Contains("confirmationCode", response.Body);
    }

    [Fact]
    public async Task ResetPassword_MissingNewPassword_Returns400()
    {
        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "+251912345678",
            confirmationCode = "123456",
            newPassword = ""
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(400, response.StatusCode);
        Assert.Contains("newPassword", response.Body);
    }

    // ─── ResetPassword: wrong code increments OTP counter ────────────────────

    [Fact]
    public async Task ResetPassword_WrongCode_RecordsFailedOtpAttemptAndReturns400()
    {
        _mockAuth.ConfirmForgotPasswordAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .Returns(AuthResult<bool>.Failure(400, "AUTH_022", "Invalid or expired code.", "confirmationCode"));

        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "+251912345678",
            confirmationCode = "wrong",
            newPassword = "NewPass1dev"
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(400, response.StatusCode);
        Assert.Contains("AUTH_022", response.Body);
        await _mockRateLimit.Received(1).RecordFailedResetAttemptAsync("+251912345678");
    }

    [Fact]
    public async Task ResetPassword_ExpiredCode_RecordsFailedOtpAttempt()
    {
        _mockAuth.ConfirmForgotPasswordAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .Returns(AuthResult<bool>.Failure(400, "AUTH_023", "Code expired.", "confirmationCode"));

        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "+251912345678",
            confirmationCode = "expired",
            newPassword = "NewPass1dev"
        });

        await _function.FunctionHandler(request, _context);

        await _mockRateLimit.Received(1).RecordFailedResetAttemptAsync("+251912345678");
    }

    [Fact]
    public async Task ResetPassword_UserNotFound_NormalizesToCodeMismatchToPreventEnumeration()
    {
        // UserNotFound must be indistinguishable from a wrong code — prevents phone enumeration.
        _mockAuth.ConfirmForgotPasswordAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .Returns(AuthResult<bool>.Failure(404, "AUTH_013", "User not found.", "phoneNumber"));

        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "+251900000000",
            confirmationCode = "123456",
            newPassword = "NewPass1dev"
        });

        var response = await _function.FunctionHandler(request, _context);

        // Must return AUTH_022 (code mismatch), not 404/AUTH_013
        Assert.Equal(400, response.StatusCode);
        Assert.Contains("AUTH_022", response.Body);
        Assert.DoesNotContain("AUTH_013", response.Body);
        await _mockRateLimit.Received(1).RecordFailedResetAttemptAsync("+251900000000");
    }

    [Fact]
    public async Task ResetPassword_PasswordPolicyFailure_DoesNotRecordFailedOtpAttempt()
    {
        _mockAuth.ConfirmForgotPasswordAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .Returns(AuthResult<bool>.Failure(400, "AUTH_008", "Password does not meet requirements.", "newPassword"));

        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "+251912345678",
            confirmationCode = "123456",
            newPassword = "weak"
        });

        await _function.FunctionHandler(request, _context);

        await _mockRateLimit.DidNotReceive().RecordFailedResetAttemptAsync(Arg.Any<string>());
    }

    [Fact]
    public async Task ResetPassword_ServiceError_DoesNotRecordFailedOtpAttempt()
    {
        _mockAuth.ConfirmForgotPasswordAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .Returns(AuthResult<bool>.Failure(503, "AUTH_008", "Service unavailable."));

        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "+251912345678",
            confirmationCode = "123456",
            newPassword = "NewPass1dev"
        });

        await _function.FunctionHandler(request, _context);

        await _mockRateLimit.DidNotReceive().RecordFailedResetAttemptAsync(Arg.Any<string>());
    }

    // ─── ResetPassword: rate limiting ────────────────────────────────────────

    [Fact]
    public async Task ResetPassword_RateLimited_Returns429WithoutCallingCognito()
    {
        _mockRateLimit.CheckResetAttemptAllowedAsync(Arg.Any<string>())
            .Returns(AuthResult<bool>.Failure(429, "AUTH_006", "Too many attempts.", retryAfterSeconds: 600));

        var request = MakeRequest("/auth/reset-password", new
        {
            phoneNumber = "+251912345678",
            confirmationCode = "123456",
            newPassword = "NewPass1dev"
        });

        var response = await _function.FunctionHandler(request, _context);

        Assert.Equal(429, response.StatusCode);
        await _mockAuth.DidNotReceive()
            .ConfirmForgotPasswordAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
    }

    // ===== Per-IP caps =====

    [Fact]
    public async Task ForgotPassword_IpCapReached_Returns429WithoutSendingCode()
    {
        _mockRateLimit.CheckIpAllowedAsync(Arg.Any<string?>(), "forgot", Arg.Any<int>(), Arg.Any<int>())
            .Returns(AuthResult<bool>.Failure(429, "AUTH_006", "Too many requests from this network.", retryAfterSeconds: 60));

        var response = await _function.FunctionHandler(
            MakeRequest("/auth/forgot-password", new { phoneNumber = "+251912345678" }), _context);

        Assert.Equal(429, response.StatusCode);
        await _mockAuth.DidNotReceive().ForgotPasswordAsync(Arg.Any<string>());
    }

    [Fact]
    public async Task ResetPassword_IpCapReached_Returns429WithoutResetting()
    {
        _mockRateLimit.CheckIpAllowedAsync(Arg.Any<string?>(), "reset", Arg.Any<int>(), Arg.Any<int>())
            .Returns(AuthResult<bool>.Failure(429, "AUTH_006", "Too many requests from this network.", retryAfterSeconds: 60));

        var response = await _function.FunctionHandler(
            MakeRequest("/auth/reset-password", new { phoneNumber = "+251912345678", confirmationCode = "123456", newPassword = "NewPass1dev!" }), _context);

        Assert.Equal(429, response.StatusCode);
        await _mockAuth.DidNotReceive().ConfirmForgotPasswordAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
    }

    // ─── ForgotPassword: the daily SMS ceiling (WC-281) ─────────────────────
    //
    // The app client hides unknown users (preventUserExistenceErrors), so Cognito answers a
    // success for a phone nobody registered and sends nothing. These tests mock that answer.

    private const string KnownPhone = "+251912345678";
    private const string UnknownPhone = "+251999000111";
    private const string Reservation = "SMS_DAY#2027-01-02";

    private (PasswordResetFunction Function, ISmsDailyCap Cap, IUserRepository Users) WithSmsCap(bool atCeiling = false)
    {
        var cap = Substitute.For<ISmsDailyCap>();
        cap.TryReserveAsync().Returns(atCeiling ? null : Reservation);
        var users = Substitute.For<IUserRepository>();
        users.GetUserByPhoneAsync(KnownPhone).Returns(new UserDto
        {
            UserId = "user-1",
            PhoneNumber = KnownPhone,
            Role = "farmer",
            Woreda = "Debre Birhan",
            IsPhoneVerified = true,
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1,
        });
        _mockAuth.ForgotPasswordAsync(Arg.Any<string>()).Returns(AuthResult<string>.Success("SMS"));
        return (new PasswordResetFunction(_mockAuth, _mockRateLimit, cap, users), cap, users);
    }

    private static APIGatewayProxyRequest Forgot(string phone = KnownPhone) => MakeRequest("/auth/forgot-password",
        new ForgotPasswordRequest { PhoneNumber = phone });

    [Fact]
    public async Task ForgotPassword_ARegisteredPhone_TakesExactlyOneUnit_AndKeepsItWhenTheCodeIsSent()
    {
        var (function, cap, _) = WithSmsCap();

        var response = await function.FunctionHandler(Forgot(), _context);

        Assert.Equal(200, response.StatusCode);
        await cap.Received(1).TryReserveAsync();
        await cap.DidNotReceive().ReleaseAsync(Arg.Any<string>());
        await _mockAuth.Received(1).ForgotPasswordAsync(KnownPhone);
    }

    [Fact]
    public async Task ForgotPassword_AnUnknownPhone_TakesNoUnit_ThoughCognitoAnswersSuccess()
    {
        var (function, cap, _) = WithSmsCap();

        var response = await function.FunctionHandler(Forgot(UnknownPhone), _context);

        Assert.Equal(200, response.StatusCode);
        cap.ReceivedCalls().Should().BeEmpty();
        // Cognito is still asked, as before the ceiling: it sends nothing for this phone.
        await _mockAuth.Received(1).ForgotPasswordAsync(UnknownPhone);
    }

    [Fact]
    public async Task ForgotPassword_ManyUnknownPhones_LeaveTheCeilingUntouched()
    {
        var (function, cap, _) = WithSmsCap();

        for (var i = 0; i < 25; i++)
        {
            await function.FunctionHandler(Forgot($"+2519110000{i:D2}"), _context);
        }

        cap.ReceivedCalls().Should().BeEmpty();
    }

    [Fact]
    public async Task ForgotPassword_ARegisteredAndAnUnknownPhone_GetTheSameAnswer()
    {
        var (function, _, _) = WithSmsCap();

        var known = await function.FunctionHandler(Forgot(), _context);
        var unknown = await function.FunctionHandler(Forgot(UnknownPhone), _context);

        Assert.Equal(known.StatusCode, unknown.StatusCode);
        Assert.Equal(known.Body, unknown.Body);
    }

    [Fact]
    public async Task ForgotPassword_AtTheSmsCeiling_AsksCognitoForNothing_AndAnswersTheSameBody()
    {
        var (open, _, _) = WithSmsCap();
        var (capped, cap, _) = WithSmsCap(atCeiling: true);
        var sent = await open.FunctionHandler(Forgot(), _context);
        _mockAuth.ClearReceivedCalls();

        var atCeiling = await capped.FunctionHandler(Forgot(), _context);

        Assert.Equal(200, atCeiling.StatusCode);
        Assert.Equal(sent.Body, atCeiling.Body);
        await _mockAuth.DidNotReceive().ForgotPasswordAsync(Arg.Any<string>());
        await cap.DidNotReceive().ReleaseAsync(Arg.Any<string>());
    }

    [Theory]
    [InlineData(429, "AUTH_006")]
    [InlineData(503, "AUTH_008")]
    public async Task ForgotPassword_WhenCognitoRefuses_GivesBackTheUnitItTook(int status, string code)
    {
        var (function, cap, _) = WithSmsCap();
        _mockAuth.ForgotPasswordAsync(Arg.Any<string>())
            .Returns(AuthResult<string>.Failure(status, code, "no code sent"));

        var response = await function.FunctionHandler(Forgot(), _context);

        Assert.Equal(status, response.StatusCode);
        await cap.Received(1).ReleaseAsync(Reservation);
    }

    public static TheoryData<Exception> UnexpectedFailures => new()
    {
        new TaskCanceledException("timed out"),
        new HttpRequestException("connection reset"),
        new InvalidOperationException("anything else")
    };

    [Theory]
    [MemberData(nameof(UnexpectedFailures))]
    public async Task ForgotPassword_WhenTheCognitoCallThrows_GivesTheUnitBack_AndTheFailureSurfacesAsBefore(Exception failure)
    {
        var (function, cap, _) = WithSmsCap();
        _mockAuth.ForgotPasswordAsync(Arg.Any<string>()).Returns<AuthResult<string>>(_ => throw failure);

        var thrown = await Record.ExceptionAsync(() => function.FunctionHandler(Forgot(), _context));

        Assert.Same(failure, thrown);
        await cap.Received(1).ReleaseAsync(Reservation);
    }

    [Fact]
    public async Task ForgotPassword_WhenThePhoneCannotBeLookedUp_SendsNothing_TakesNoUnit_AndAnswersTheSameBody()
    {
        var (function, cap, users) = WithSmsCap();
        var sent = await function.FunctionHandler(Forgot(), _context);
        _mockAuth.ClearReceivedCalls();
        cap.ClearReceivedCalls();
        users.GetUserByPhoneAsync(Arg.Any<string>()).Returns<UserDto?>(_ => throw new InvalidOperationException("dynamo down"));

        var response = await function.FunctionHandler(Forgot(), _context);

        Assert.Equal(200, response.StatusCode);
        Assert.Equal(sent.Body, response.Body);
        cap.ReceivedCalls().Should().BeEmpty();
        await _mockAuth.DidNotReceive().ForgotPasswordAsync(Arg.Any<string>());
        Assert.Contains("SMS_DAILY_CAP_UNCHECKED", ((TestLambdaLogger)_context.Logger).Buffer.ToString());
    }

    [Fact]
    public async Task ForgotPassword_RefusedByAnEarlierLimit_LooksNothingUp_AndTakesNoUnit()
    {
        _mockRateLimit.CheckIpAllowedAsync(Arg.Any<string?>(), Arg.Any<string>(), Arg.Any<int>(), Arg.Any<int>())
            .Returns(AuthResult<bool>.Failure(429, "AUTH_006", "Too many requests from this network."));
        var (function, cap, users) = WithSmsCap();

        var response = await function.FunctionHandler(Forgot(), _context);

        Assert.Equal(429, response.StatusCode);
        cap.ReceivedCalls().Should().BeEmpty();
        users.ReceivedCalls().Should().BeEmpty();
    }
}
