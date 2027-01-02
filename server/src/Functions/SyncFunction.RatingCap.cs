using System.Globalization;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// WC-281 (lite-mode.md section 9): the ratings one account may give in a UTC
/// day. A rating needs no identity check in Lite, so without a ceiling two phone-only accounts could
/// rate each other on every settled request. The rule holds in the full app too: one counter, one
/// code, whatever the mode.
/// </summary>
public partial class SyncFunction
{
    /// <summary>The permanent refusal of a rating create over the rater's daily cap.</summary>
    internal const string RatingRateLimitedCode = "RATING_RATE_LIMITED";

    /// <summary><c>RATINGS_DAILY_CAP</c>: ratings an account may give per UTC day. Tests set it.</summary>
    internal int RatingsDailyCap { get; init; } = RatingRules.DailyCapFromEnvironment();

    private const int RatingDayCounterTtlSeconds = 2 * 24 * 60 * 60;

    /// <summary>The rate-limits key counting the ratings a rater gave on one UTC day.</summary>
    internal static string RatingDayKey(string raterId, DateTime nowUtc)
        => $"RATING_DAY#{raterId}#{nowUtc.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)}";

    /// <summary>The retryable answer (no permanent prefix) of a rating whose cap could not be checked.</summary>
    private const string RatingUncheckedMessage = "Ratings cannot be saved right now. Please try again later.";

    /// <summary>
    /// Last step before the write, so a rating refused for any other reason costs no quota: the
    /// rater gives at most <see cref="RatingsDailyCap"/> ratings a UTC day (an atomic counter, as
    /// the Lite request and message caps). A resend of a rating already stored goes through to the
    /// create, which answers <c>conflict</c> as before, at no quota. No fraud signal is written (none
    /// of the daily caps writes one). Fails closed: when the counter cannot be moved nothing is
    /// written and the client retries. Null when the rating may be written.
    /// </summary>
    private async Task<SyncOperationResult?> CheckRatingDailyCapAsync(
        SyncOperationRequest operation, string raterId, ILambdaContext context)
    {
        SyncOperationResult Refuse(string message) => new()
        {
            OperationId = operation.OperationId,
            Status = "error",
            Message = message
        };

        var limits = ReportRateLimits;
        if (limits == null)
        {
            context.Logger.LogError("Rating create refused: the rate-limits table is not configured.");
            return Refuse(RatingUncheckedMessage);
        }

        try
        {
            // A consistent read: a resend right behind the first create must see the stored rating,
            // or it would be charged a second unit before the create answers conflict.
            if (await _ratingRepo!.GetByIdAsync(operation.EntityId, consistentRead: true) != null)
            {
                return null;
            }

            var given = await limits.IncrementAsync(RatingDayKey(raterId, ReportClock()), RatingDayCounterTtlSeconds);
            return given > RatingsDailyCap
                ? Refuse($"{RatingRateLimitedCode}: You have reached today's limit of ratings. Try again tomorrow.")
                : null;
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"Rating create {MoneyAlarmLog.LogId(operation.EntityId)} could not be checked: [{ex.GetType().Name}]");
            return Refuse(RatingUncheckedMessage);
        }
    }
}
