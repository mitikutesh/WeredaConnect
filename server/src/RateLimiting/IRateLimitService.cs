using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.RateLimiting;

/// <summary>
/// Application-level rate limiting per auth-api.md contract.
/// Complements API Gateway throttling with per-user tracking in DynamoDB.
/// </summary>
public interface IRateLimitService
{
    /// <summary>
    /// Check if login is allowed for this phone number.
    /// Returns failure with AUTH_015 (403) if account is locked.
    /// </summary>
    Task<AuthResult<bool>> CheckLoginAllowedAsync(string phoneNumber);

    /// <summary>
    /// Record a failed login attempt. Locks account after 3 consecutive failures (15-min lockout).
    /// Returns the new failure count.
    /// </summary>
    Task<int> RecordFailedLoginAsync(string phoneNumber);

    /// <summary>
    /// Reset login failure counter on successful login.
    /// </summary>
    Task ResetLoginAttemptsAsync(string phoneNumber);

    /// <summary>
    /// Check if registration is allowed for this phone number (max 5 per day).
    /// Returns failure with AUTH_006 (429) if limit exceeded.
    /// </summary>
    Task<AuthResult<bool>> CheckRegistrationAllowedAsync(string phoneNumber);

    /// <summary>
    /// Record a successful registration for flood tracking.
    /// </summary>
    Task RecordRegistrationAsync(string phoneNumber);

    /// <summary>
    /// Check if OTP verification attempt is allowed (max 3 per code).
    /// Returns failure with AUTH_012 (400) if limit exceeded.
    /// </summary>
    Task<AuthResult<bool>> CheckOtpAttemptAllowedAsync(string phoneNumber);

    /// <summary>
    /// Record a failed OTP attempt.
    /// </summary>
    Task RecordFailedOtpAttemptAsync(string phoneNumber);

    /// <summary>
    /// Check if a password reset code attempt is allowed (max 3 per window), counted apart
    /// from the registration OTP so one cannot block the other (WC-281).
    /// Returns failure with AUTH_012 (400) if limit exceeded.
    /// </summary>
    Task<AuthResult<bool>> CheckResetAttemptAllowedAsync(string phoneNumber);

    /// <summary>
    /// Record a failed password reset code attempt.
    /// </summary>
    Task RecordFailedResetAttemptAsync(string phoneNumber);

    /// <summary>
    /// Reset OTP attempt counter on successful verification.
    /// </summary>
    Task ResetOtpAttemptsAsync(string phoneNumber);

    /// <summary>
    /// Check if another OTP may be sent to this phone today (max 10 per day).
    /// Returns failure with AUTH_006 (429) if limit exceeded.
    /// </summary>
    Task<AuthResult<bool>> CheckOtpSendAllowedAsync(string phoneNumber);

    /// <summary>
    /// Record an OTP send for the daily cap.
    /// </summary>
    Task RecordOtpSendAsync(string phoneNumber);

    /// <summary>
    /// Per-source-IP limit for the public auth routes (no WAF on an HTTP API).
    /// <paramref name="bucket"/> names the route family ("login", "register", ...).
    /// Returns failure with AUTH_006 (429) when the window's cap is reached.
    /// </summary>
    Task<AuthResult<bool>> CheckIpAllowedAsync(string? sourceIp, string bucket, int maxPerWindow, int windowSeconds);

    /// <summary>Count one request from the IP in the bucket's window.</summary>
    Task RecordIpAsync(string? sourceIp, string bucket, int windowSeconds);

    /// <summary>
    /// Check if sync is allowed for this user (max 10 per minute).
    /// Returns failure with SYNC_RATE_LIMITED (429) if limit exceeded.
    /// </summary>
    Task<AuthResult<bool>> CheckSyncAllowedAsync(string userId);

    /// <summary>
    /// Record a sync request for rate tracking.
    /// </summary>
    Task RecordSyncAsync(string userId);
}
