using Amazon.SimpleNotificationService;
using Amazon.SimpleNotificationService.Model;
using WeredaConnect.Server.RateLimiting;

namespace WeredaConnect.Server.Services;

/// <summary>
/// Sends transactional SMS through Amazon SNS. Disabled (returns false without
/// calling SNS) when SMS_ENABLED is "false", which dev uses while the SNS
/// account is sandboxed; the OTP dev bypass covers that environment instead.
///
/// WC-281: every SMS takes a unit of the system-wide daily ceiling first
/// (<see cref="ISmsDailyCap"/>, <c>SMS_DAILY_CAP</c>). At the ceiling nothing is sent and the
/// answer is the false a failed send always gave, so no caller changes. A disabled sender takes
/// no unit (nothing leaves), and a publish that fails gives its unit back.
/// </summary>
public sealed class SnsSmsSender : ISmsSender
{
    private readonly IAmazonSimpleNotificationService _sns;
    private readonly bool _enabled;
    private readonly ISmsDailyCap? _dailyCap;

    public SnsSmsSender(IAmazonSimpleNotificationService sns, bool enabled, ISmsDailyCap? dailyCap = null)
    {
        _sns = sns ?? throw new ArgumentNullException(nameof(sns));
        _enabled = enabled;
        _dailyCap = dailyCap;
    }

    /// <summary>The sender of a Lambda container: <c>SMS_ENABLED</c> and the daily ceiling on the rate-limits table.</summary>
    public static SnsSmsSender FromEnvironment(IRateLimitRepository rateLimits) =>
        new(new AmazonSimpleNotificationServiceClient(), IsEnabledByEnvironment(), SmsDailyCap.FromEnvironment(rateLimits));

    public static bool IsEnabledByEnvironment() =>
        !string.Equals(Environment.GetEnvironmentVariable("SMS_ENABLED"), "false", StringComparison.OrdinalIgnoreCase);

    public async Task<bool> SendAsync(string phoneNumber, string message)
    {
        if (!_enabled)
        {
            return false;
        }

        string? reservation = null;
        if (_dailyCap != null)
        {
            reservation = await _dailyCap.TryReserveAsync();
            if (reservation == null)
            {
                return false;
            }
        }

        try
        {
            await _sns.PublishAsync(new PublishRequest
            {
                PhoneNumber = phoneNumber,
                Message = message,
                MessageAttributes = new Dictionary<string, MessageAttributeValue>
                {
                    {
                        "AWS.SNS.SMS.SMSType",
                        new MessageAttributeValue { DataType = "String", StringValue = "Transactional" }
                    }
                }
            });
            return true;
        }
        catch (Exception)
        {
            // Whatever went wrong (SNS refused, a timeout, the network), no SMS is known to have left.
            if (_dailyCap != null && reservation != null)
            {
                await _dailyCap.ReleaseAsync(reservation);
            }

            return false;
        }
    }
}
