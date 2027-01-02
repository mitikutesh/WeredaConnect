using System.Globalization;

namespace WeredaConnect.Server.RateLimiting;

/// <summary>
/// WC-281 (lite-mode.md section 9): the one ceiling on the SMS the whole system sends in a UTC day,
/// whatever the phone, the IP or the flow. Every path that makes an SMS leave takes a unit first.
/// </summary>
public interface ISmsDailyCap
{
    /// <summary>
    /// Take one unit of today's ceiling. Null when the ceiling is reached (or cannot be checked):
    /// the caller sends nothing. Otherwise the reservation, which names the day the unit was
    /// taken from; hand it to <see cref="ReleaseAsync"/> if the SMS does not leave.
    /// </summary>
    Task<string?> TryReserveAsync();

    /// <summary>
    /// Give the unit back: the SMS it was taken for did not leave. Takes the reservation
    /// <see cref="TryReserveAsync"/> returned, so a send that straddles 00:00 UTC gives back to the
    /// day it took from and never to the new one.
    /// </summary>
    Task ReleaseAsync(string reservation);
}

/// <summary>
/// The ceiling as one row of the rate-limits table, <c>SMS_DAY#{yyyy-MM-dd}</c> (UTC), moved by a
/// conditional update so Lambdas running in parallel cannot pass it together.
///
/// <c>SMS_DAILY_CAP</c>: unset, empty, not a whole number or below zero means
/// <see cref="DefaultCap"/>; <c>0</c> means no SMS at all.
///
/// Fails closed: when the counter cannot be read or written no SMS is sent, because the ceiling
/// is a cost limit and an SMS nobody counted is the thing it exists to prevent.
/// </summary>
public sealed class SmsDailyCap : ISmsDailyCap
{
    public const string EnvironmentVariable = "SMS_DAILY_CAP";
    public const int DefaultCap = 500;

    /// <summary>The log token of a send refused by the ceiling. One line per refused SMS; a metric filter can count it.</summary>
    public const string ReachedToken = "SMS_DAILY_CAP_REACHED";

    /// <summary>The log token of a send refused because the counter could not be moved.</summary>
    public const string UncheckedToken = "SMS_DAILY_CAP_UNCHECKED";

    /// <summary>Past the end of its day, so the row is still there to refuse until the day is over.</summary>
    internal const int TtlSeconds = 2 * 24 * 60 * 60;

    private readonly IRateLimitRepository _repository;
    private readonly int _cap;
    private readonly Func<DateTime> _clock;
    private readonly Action<string> _log;

    public SmsDailyCap(IRateLimitRepository repository, int cap, Func<DateTime>? clock = null, Action<string>? log = null)
    {
        _repository = repository ?? throw new ArgumentNullException(nameof(repository));
        _cap = cap;
        _clock = clock ?? (() => DateTime.UtcNow);
        _log = log ?? Console.Error.WriteLine;
    }

    /// <summary>The ceiling of this container, read from <c>SMS_DAILY_CAP</c>.</summary>
    public static SmsDailyCap FromEnvironment(IRateLimitRepository repository)
        => new(repository, ParseCap(Environment.GetEnvironmentVariable(EnvironmentVariable)));

    internal static int ParseCap(string? value)
        => int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out var cap) ? cap : DefaultCap;

    internal static string Key(DateTime nowUtc)
        => $"SMS_DAY#{nowUtc.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)}";

    public async Task<string?> TryReserveAsync()
    {
        var day = Key(_clock());
        if (_cap <= 0)
        {
            _log($"ERROR {ReachedToken} cap=0 key={day}: SMS sending is turned off ({EnvironmentVariable}=0). No SMS sent.");
            return null;
        }

        try
        {
            if (await _repository.TryIncrementBelowAsync(day, _cap, TtlSeconds))
            {
                return day;
            }
        }
        catch (Exception ex)
        {
            _log($"ERROR {UncheckedToken} key={day}: the SMS counter could not be moved [{ex.GetType().Name}]. No SMS sent.");
            return null;
        }

        _log($"ERROR {ReachedToken} cap={_cap} key={day}: the daily SMS ceiling is reached. No SMS sent until the next UTC day.");
        return null;
    }

    public async Task ReleaseAsync(string reservation)
    {
        if (_cap <= 0 || string.IsNullOrEmpty(reservation))
        {
            return;
        }

        try
        {
            await _repository.DecrementAsync(reservation);
        }
        catch (Exception ex)
        {
            // The unit stays counted: the ceiling errs on the side of sending less.
            _log($"WARN SMS_DAILY_CAP_RELEASE_FAILED [{ex.GetType().Name}]");
        }
    }
}
