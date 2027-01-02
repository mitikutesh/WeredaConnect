using Amazon.CognitoIdentityProvider;
using Amazon.DynamoDBv2;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;
using WeredaConnect.Server.Validation;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// Password reset Lambda handler.
/// POST /auth/forgot-password — initiates password reset, sends verification code via SMS.
/// POST /auth/reset-password — confirms password reset with verification code.
/// Rate limiting: 3 requests per phone per 10 minutes.
/// </summary>
public class PasswordResetFunction
{
    internal const int IpMaxPer15Min = 10;
    private const int IpWindowSeconds = 900;

    private readonly ICognitoAuthService _authService;
    private readonly IRateLimitService _rateLimitService;

    /// <summary>
    /// WC-281: the system-wide daily SMS ceiling. Cognito sends the reset code itself, outside
    /// <c>SnsSmsSender</c> and whatever <c>SMS_ENABLED</c> says, so this path takes its unit here.
    /// </summary>
    private readonly ISmsDailyCap? _smsDailyCap;

    /// <summary>
    /// WC-281: tells a phone of a real user from any other before a unit of the ceiling is taken.
    /// The app client hides unknown users (<c>preventUserExistenceErrors</c>), so Cognito answers
    /// success for a phone nobody registered and sends nothing: its answer cannot say whether an
    /// SMS left.
    /// </summary>
    private readonly IUserRepository? _userRepository;

    // Cognito error codes that burn the OTP attempt counter. These MUST match the
    // codes CognitoAuthService.ConfirmForgotPasswordAsync actually returns
    // (AUTH_022 code mismatch, AUTH_023 expired) — AUTH_018/019 are login-side codes
    // it never emits, so the old values disabled rate limiting on wrong codes and
    // left the enumeration-normalization target mismatched.
    // UserNotFound is included to prevent phone number enumeration via the reset endpoint.
    private const string CodeMismatchCode = "AUTH_022";
    private const string CodeExpiredCode = "AUTH_023";
    private const string UserNotFoundCode = "AUTH_013";

    // What CognitoAuthService.ConfirmForgotPasswordAsync answers to a password Cognito refuses;
    // a missing new password gets it too (SIM-27).
    private const string PasswordRequirementsCode = "AUTH_024";

    /// <summary>
    /// Default constructor for Lambda runtime.
    /// </summary>
    public PasswordResetFunction()
    {
        var clientId = Environment.GetEnvironmentVariable("COGNITO_CLIENT_ID")
                       ?? throw new InvalidOperationException("COGNITO_CLIENT_ID is not set.");
        var rateLimitTable = Environment.GetEnvironmentVariable("RATE_LIMITS_TABLE")
                             ?? throw new InvalidOperationException("RATE_LIMITS_TABLE is not set.");
        var usersTable = Environment.GetEnvironmentVariable("USERS_TABLE")
                         ?? throw new InvalidOperationException("USERS_TABLE is not set.");

        var cognito = new AmazonCognitoIdentityProviderClient();
        var dynamoDb = new AmazonDynamoDBClient();

        _authService = new CognitoAuthService(cognito, clientId);
        _userRepository = new UserRepository(dynamoDb, usersTable);
        var rateLimits = new RateLimitRepository(dynamoDb, rateLimitTable);
        _rateLimitService = new RateLimitService(rateLimits);
        _smsDailyCap = SmsDailyCap.FromEnvironment(rateLimits);
    }

    /// <summary>
    /// Constructor for testing.
    /// </summary>
    public PasswordResetFunction(
        ICognitoAuthService authService, IRateLimitService rateLimitService,
        ISmsDailyCap? smsDailyCap = null, IUserRepository? userRepository = null)
    {
        _smsDailyCap = smsDailyCap;
        _userRepository = userRepository;
        _authService = authService ?? throw new ArgumentNullException(nameof(authService));
        _rateLimitService = rateLimitService ?? throw new ArgumentNullException(nameof(rateLimitService));
    }

    public async Task<APIGatewayProxyResponse> FunctionHandler(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        var path = request.Path?.ToLowerInvariant() ?? "";

        if (path.EndsWith("/forgot-password"))
        {
            return await HandleForgotPassword(request, context);
        }
        else if (path.EndsWith("/reset-password"))
        {
            return await HandleResetPassword(request, context);
        }

        return LambdaResponse.Error(404, "AUTH_020", "Endpoint not found.");
    }

    private async Task<APIGatewayProxyResponse> HandleForgotPassword(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        context.Logger.LogInformation("ForgotPassword invoked");

        // Parse
        ForgotPasswordRequest? fpRequest;
        try
        {
            fpRequest = JsonSerializer.Deserialize(
                request.Body ?? "",
                AppJsonContext.Default.ForgotPasswordRequest);
        }
        catch (JsonException)
        {
            return LambdaResponse.Error(400, "AUTH_007", "Invalid JSON in request body.");
        }

        if (fpRequest == null)
        {
            return LambdaResponse.Error(400, "AUTH_007", "Request body is required.", "body");
        }

        // Normalize phone number (accept +251, 00251, or 0 prefix). A missing phone is AUTH_001
        // from the validator below, like a malformed one (SIM-27).
        var normalizedPhone = RequestValidator.NormalizePhoneNumber(fpRequest.PhoneNumber);
        if (normalizedPhone != null)
        {
            fpRequest = fpRequest with { PhoneNumber = normalizedPhone };
        }

        // Validate phone format
        var phoneValidation = RequestValidator.ValidatePhoneNumber(fpRequest.PhoneNumber);
        if (!phoneValidation.IsValid)
        {
            return LambdaResponse.ValidationError(phoneValidation);
        }

        var correlationId = AuditLogger.GetCorrelationId(request);
        var sourceIp = AuditLogger.GetSourceIp(request);

        // Per-IP cap (10 per 15 minutes): SMS pumping and code guessing across many phones.
        var ipCheck = await _rateLimitService.CheckIpAllowedAsync(sourceIp, "forgot", IpMaxPer15Min, IpWindowSeconds);
        if (!ipCheck.IsSuccess)
        {
            return LambdaResponse.RateLimited(ipCheck.Error!.Code, ipCheck.Error.Message, ipCheck.Error.RetryAfterSeconds);
        }
        await _rateLimitService.RecordIpAsync(sourceIp, "forgot", IpWindowSeconds);

        var rateLimitResponse = await EnforceOtpRateLimitAsync(
            fpRequest.PhoneNumber, "FORGOT_PASSWORD_RATE_LIMITED", correlationId, sourceIp);
        if (rateLimitResponse != null)
        {
            return rateLimitResponse;
        }

        // WC-281: the daily SMS ceiling. A unit is taken only for the phone of a real user, before
        // Cognito is asked, so parallel requests cannot pass the ceiling. A phone nobody registered
        // takes none: Cognito answers it a simulated success and sends nothing, so counting it
        // would let anyone empty the ceiling with made-up numbers. Cognito is still called for it,
        // as before the ceiling existed, so that path keeps its shape and its timing.
        string? smsReservation = null;
        if (_smsDailyCap != null)
        {
            bool registered;
            try
            {
                registered = _userRepository != null
                    ? await _userRepository.GetUserByPhoneAsync(fpRequest.PhoneNumber) != null
                    : throw new InvalidOperationException("The users table is not configured.");
            }
            catch (Exception ex)
            {
                // Not knowing whether an SMS would leave, none may: no unit, no Cognito call.
                context.Logger.LogError(
                    $"{SmsDailyCap.UncheckedToken}: forgot-password could not look the phone up [{ex.GetType().Name}]. No SMS sent.");
                return SmsNotSent("sms lookup failed", correlationId, sourceIp);
            }

            if (registered)
            {
                smsReservation = await _smsDailyCap.TryReserveAsync();
                if (smsReservation == null)
                {
                    // At the ceiling Cognito is not called and no code is sent.
                    return SmsNotSent("sms daily cap", correlationId, sourceIp);
                }
            }
        }

        AuthResult<string> result;
        try
        {
            result = await _authService.ForgotPasswordAsync(fpRequest.PhoneNumber);
        }
        catch
        {
            // A timeout, the network, anything the service did not turn into a result: no code is
            // known to have left, so the unit goes back before the failure surfaces as before.
            await ReleaseSmsUnitAsync(smsReservation);
            throw;
        }

        if (!result.IsSuccess)
        {
            var error = result.Error!;
            // Cognito refused: no SMS left, the unit goes back.
            await ReleaseSmsUnitAsync(smsReservation);

            await _rateLimitService.RecordFailedResetAttemptAsync(fpRequest.PhoneNumber);
            AuditLogger.LogSecurity("FORGOT_PASSWORD",
                correlationId: correlationId, detail: error.Code,
                outcome: "failure", sourceIp: sourceIp);

            // Return a uniform 200 when the user doesn't exist to prevent phone number
            // enumeration — the client cannot tell whether the number is registered.
            // Infrastructure failures (5xx) still surface as errors.
            if (error.Code == UserNotFoundCode)
            {
                var uniformResponse = new ForgotPasswordResponse
                {
                    Message = "If this number is registered, a verification code has been sent.",
                    DeliveryMedium = "SMS"
                };
                return LambdaResponse.Ok(uniformResponse, AppJsonContext.Default.ForgotPasswordResponse);
            }

            return LambdaResponse.Error(error.HttpStatus, error.Code, error.Message, error.Field);
        }

        AuditLogger.LogSecurity("FORGOT_PASSWORD",
            correlationId: correlationId, detail: "code sent",
            outcome: "success", sourceIp: sourceIp);

        var response = new ForgotPasswordResponse
        {
            Message = "If this number is registered, a verification code has been sent.",
            DeliveryMedium = result.Value ?? "SMS"
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.ForgotPasswordResponse);
    }

    private Task ReleaseSmsUnitAsync(string? reservation)
        => _smsDailyCap != null && reservation != null ? _smsDailyCap.ReleaseAsync(reservation) : Task.CompletedTask;

    /// <summary>
    /// The answer when no code is sent for the ceiling's sake: the uniform 200 every phone gets,
    /// registered or not, so it tells nothing about the number or about the ceiling.
    /// </summary>
    private static APIGatewayProxyResponse SmsNotSent(string detail, string? correlationId, string? sourceIp)
    {
        AuditLogger.LogSecurity("FORGOT_PASSWORD",
            correlationId: correlationId, detail: detail,
            outcome: "not_sent", sourceIp: sourceIp);
        return LambdaResponse.Ok(new ForgotPasswordResponse
        {
            Message = "If this number is registered, a verification code has been sent.",
            DeliveryMedium = "SMS"
        }, AppJsonContext.Default.ForgotPasswordResponse);
    }

    private async Task<APIGatewayProxyResponse> HandleResetPassword(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        context.Logger.LogInformation("ResetPassword invoked");

        // Parse
        ResetPasswordRequest? rpRequest;
        try
        {
            rpRequest = JsonSerializer.Deserialize(
                request.Body ?? "",
                AppJsonContext.Default.ResetPasswordRequest);
        }
        catch (JsonException)
        {
            return LambdaResponse.Error(400, "AUTH_007", "Invalid JSON in request body.");
        }

        if (rpRequest == null)
        {
            return LambdaResponse.Error(400, "AUTH_007", "Request body is required.", "body");
        }

        // Normalize phone number (accept +251, 00251, or 0 prefix)
        var normalizedPhone = RequestValidator.NormalizePhoneNumber(rpRequest.PhoneNumber);
        if (normalizedPhone != null)
        {
            rpRequest = rpRequest with { PhoneNumber = normalizedPhone };
        }

        // Validate phone format
        var phoneValidation = RequestValidator.ValidatePhoneNumber(rpRequest.PhoneNumber);
        if (!phoneValidation.IsValid)
        {
            return LambdaResponse.ValidationError(phoneValidation);
        }

        // SIM-27: a missing field answers the code a wrong value of it gets, not AUTH_007.
        if (string.IsNullOrWhiteSpace(rpRequest.ConfirmationCode))
        {
            return LambdaResponse.Error(400, CodeMismatchCode, "Confirmation code is required.", "confirmationCode");
        }

        if (string.IsNullOrWhiteSpace(rpRequest.NewPassword))
        {
            return LambdaResponse.Error(400, PasswordRequirementsCode, "New password is required.", "newPassword");
        }

        var correlationId = AuditLogger.GetCorrelationId(request);
        var sourceIp = AuditLogger.GetSourceIp(request);

        // Per-IP cap (10 per 15 minutes): SMS pumping and code guessing across many phones.
        var ipCheck = await _rateLimitService.CheckIpAllowedAsync(sourceIp, "reset", IpMaxPer15Min, IpWindowSeconds);
        if (!ipCheck.IsSuccess)
        {
            return LambdaResponse.RateLimited(ipCheck.Error!.Code, ipCheck.Error.Message, ipCheck.Error.RetryAfterSeconds);
        }
        await _rateLimitService.RecordIpAsync(sourceIp, "reset", IpWindowSeconds);

        // Rate limit: check before calling Cognito so recorded failures have teeth.
        var rateLimitResponse = await EnforceOtpRateLimitAsync(
            rpRequest.PhoneNumber, "RESET_PASSWORD_RATE_LIMITED", correlationId, sourceIp);
        if (rateLimitResponse != null)
        {
            return rateLimitResponse;
        }

        var result = await _authService.ConfirmForgotPasswordAsync(
            rpRequest.PhoneNumber,
            rpRequest.ConfirmationCode,
            rpRequest.NewPassword);

        if (!result.IsSuccess)
        {
            var error = result.Error!;
            // Penalise wrong/expired codes and unknown users to prevent phone number
            // enumeration via the reset endpoint. Password-policy failures and
            // infrastructure errors do not burn the OTP budget.
            if (error.Code is CodeMismatchCode or CodeExpiredCode or UserNotFoundCode)
            {
                await _rateLimitService.RecordFailedResetAttemptAsync(rpRequest.PhoneNumber);
            }
            AuditLogger.LogSecurity("PASSWORD_RESET_FAILED",
                correlationId: correlationId, detail: error.Code,
                outcome: "failure", sourceIp: sourceIp);
            // Normalize UserNotFound to CodeMismatch so the client cannot distinguish
            // "phone not registered" from "wrong code" — prevents enumeration.
            var (httpStatus, code, message, field) = error.Code == UserNotFoundCode
                ? (400, CodeMismatchCode, "Invalid or expired verification code.", "confirmationCode")
                : (error.HttpStatus, error.Code, error.Message, error.Field);
            return LambdaResponse.Error(httpStatus, code, message, field);
        }

        AuditLogger.LogSecurity("PASSWORD_RESET",
            correlationId: correlationId,
            outcome: "success", sourceIp: sourceIp);

        var response = new ResetPasswordResponse
        {
            PasswordReset = true,
            Message = "Password reset successful. You can now log in with your new password."
        };

        return LambdaResponse.Ok(response, AppJsonContext.Default.ResetPasswordResponse);
    }

    /// <summary>
    /// Checks the OTP rate limit for [phone]. Returns an error response if the limit is
    /// exceeded (caller should return it immediately), or null if the request is allowed.
    /// </summary>
    private async Task<APIGatewayProxyResponse?> EnforceOtpRateLimitAsync(
        string phone, string auditAction, string correlationId, string? sourceIp)
    {
        var check = await _rateLimitService.CheckResetAttemptAllowedAsync(phone);
        if (check.IsSuccess)
        {
            return null;
        }

        var error = check.Error!;
        AuditLogger.LogSecurity(auditAction,
            correlationId: correlationId, outcome: "rate_limited", sourceIp: sourceIp);
        return LambdaResponse.Error(error.HttpStatus, error.Code, error.Message,
            retryAfterSeconds: error.RetryAfterSeconds);
    }
}
