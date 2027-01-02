using System.Collections.Concurrent;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.RateLimiting;
using Xunit;

namespace WeredaConnect.Server.Tests.RateLimiting;

/// <summary>WC-281 (lite-mode.md section 9): the system-wide daily SMS ceiling.</summary>
public class SmsDailyCapTests
{
    private static readonly DateTime Day1 = new(2027, 1, 2, 23, 59, 30, DateTimeKind.Utc);

    private readonly List<string> _log = new();

    /// <summary>The counter table in memory, with the conditional update's all-or-nothing rule.</summary>
    private sealed class CounterTable : IRateLimitRepository
    {
        private readonly object _gate = new();
        public ConcurrentDictionary<string, int> Counts { get; } = new();

        public Task<bool> TryIncrementBelowAsync(string key, int limit, int ttlSeconds)
        {
            lock (_gate)
            {
                var current = Counts.GetValueOrDefault(key);
                if (current >= limit)
                {
                    return Task.FromResult(false);
                }

                Counts[key] = current + 1;
                return Task.FromResult(true);
            }
        }

        public Task DecrementAsync(string key)
        {
            lock (_gate)
            {
                if (Counts.GetValueOrDefault(key) > 0)
                {
                    Counts[key]--;
                }
            }

            return Task.CompletedTask;
        }

        public Task<RateLimitEntry?> GetAsync(string key) => throw new NotSupportedException();
        public Task<int> IncrementAsync(string key, int ttlSeconds) => throw new NotSupportedException();
        public Task SetLockAsync(string key, string lockedUntil, int ttlSeconds) => throw new NotSupportedException();
        public Task DeleteAsync(string key) => throw new NotSupportedException();
    }

    private SmsDailyCap Cap(IRateLimitRepository repo, int cap, Func<DateTime>? clock = null)
        => new(repo, cap, clock ?? (() => Day1), _log.Add);

    [Fact]
    public async Task UnderTheCeiling_EverySmsTakesAUnit()
    {
        var table = new CounterTable();
        var cap = Cap(table, 3);

        (await cap.TryReserveAsync()).Should().NotBeNull();
        (await cap.TryReserveAsync()).Should().NotBeNull();

        table.Counts["SMS_DAY#2027-01-02"].Should().Be(2);
        _log.Should().BeEmpty();
    }

    [Fact]
    public async Task TheLastUnitPasses_TheNextIsRefused_WithOneErrorLine()
    {
        var table = new CounterTable();
        var cap = Cap(table, 2);

        (await cap.TryReserveAsync()).Should().NotBeNull();
        (await cap.TryReserveAsync()).Should().NotBeNull("the second of two is the ceiling itself");
        (await cap.TryReserveAsync()).Should().BeNull();

        table.Counts["SMS_DAY#2027-01-02"].Should().Be(2, "a refused send moves nothing");
        _log.Should().ContainSingle()
            .Which.Should().Contain("ERROR").And.Contain(SmsDailyCap.ReachedToken).And.Contain("cap=2");
    }

    [Fact]
    public async Task ANewUtcDay_StartsFromZero()
    {
        var table = new CounterTable();
        var now = Day1;
        var cap = Cap(table, 1, () => now);

        (await cap.TryReserveAsync()).Should().NotBeNull();
        (await cap.TryReserveAsync()).Should().BeNull();

        now = Day1.AddSeconds(31); // 00:00:01 UTC of the next day
        (await cap.TryReserveAsync()).Should().NotBeNull();

        table.Counts.Should().Contain("SMS_DAY#2027-01-02", 1).And.Contain("SMS_DAY#2027-01-03", 1);
    }

    [Fact]
    public async Task ParallelSenders_NeverPassTheCeiling()
    {
        var table = new CounterTable();
        var cap = Cap(table, 10);

        var results = await Task.WhenAll(Enumerable.Range(0, 64).Select(_ => Task.Run(() => cap.TryReserveAsync())));

        results.Count(reservation => reservation != null).Should().Be(10);
        table.Counts["SMS_DAY#2027-01-02"].Should().Be(10);
    }

    [Fact]
    public async Task TheCounterIsMovedByOneConditionalUpdate_WithTheCeilingAsItsLimit()
    {
        var repo = Substitute.For<IRateLimitRepository>();
        repo.TryIncrementBelowAsync(Arg.Any<string>(), Arg.Any<int>(), Arg.Any<int>()).Returns(true);

        (await Cap(repo, 500).TryReserveAsync()).Should().NotBeNull();

        await repo.Received(1).TryIncrementBelowAsync("SMS_DAY#2027-01-02", 500, SmsDailyCap.TtlSeconds);
        await repo.DidNotReceive().IncrementAsync(Arg.Any<string>(), Arg.Any<int>());
        await repo.DidNotReceive().GetAsync(Arg.Any<string>());
    }

    [Fact]
    public async Task Zero_MeansNoSmsAtAll_AndTouchesNoCounter()
    {
        var repo = Substitute.For<IRateLimitRepository>();
        var cap = Cap(repo, 0);

        (await cap.TryReserveAsync()).Should().BeNull();
        await cap.ReleaseAsync("SMS_DAY#2027-01-02");

        repo.ReceivedCalls().Should().BeEmpty();
        _log.Should().ContainSingle().Which.Should().Contain(SmsDailyCap.ReachedToken).And.Contain("cap=0");
    }

    [Fact]
    public async Task ACounterThatCannotBeMoved_SendsNothing()
    {
        var repo = Substitute.For<IRateLimitRepository>();
        repo.TryIncrementBelowAsync(Arg.Any<string>(), Arg.Any<int>(), Arg.Any<int>())
            .ThrowsAsync(new InvalidOperationException("dynamo down"));

        (await Cap(repo, 500).TryReserveAsync()).Should().BeNull();

        _log.Should().ContainSingle().Which.Should().Contain(SmsDailyCap.UncheckedToken);
    }

    [Fact]
    public async Task ReleasingGivesTheUnitBack_AndNeverThrows()
    {
        var table = new CounterTable();
        var cap = Cap(table, 1);
        var reservation = await cap.TryReserveAsync();
        reservation.Should().Be("SMS_DAY#2027-01-02");

        await cap.ReleaseAsync(reservation!);

        (await cap.TryReserveAsync()).Should().NotBeNull("the SMS that failed did not use the ceiling");

        var failing = Substitute.For<IRateLimitRepository>();
        failing.DecrementAsync(Arg.Any<string>()).ThrowsAsync(new InvalidOperationException("dynamo down"));
        await Cap(failing, 5).Invoking(c => c.ReleaseAsync("SMS_DAY#2027-01-02")).Should().NotThrowAsync();
    }

    [Fact]
    public async Task ASendThatFailsAfterMidnight_GivesBackToTheDayItTookFrom()
    {
        var table = new CounterTable();
        var now = Day1; // 23:59:30 UTC
        var cap = Cap(table, 5, () => now);
        var reservation = await cap.TryReserveAsync();

        now = Day1.AddSeconds(45); // the send failed at 00:00:15 of the next day
        (await cap.TryReserveAsync()).Should().Be("SMS_DAY#2027-01-03");
        await cap.ReleaseAsync(reservation!);

        table.Counts["SMS_DAY#2027-01-02"].Should().Be(0, "the unit goes back where it was taken");
        table.Counts["SMS_DAY#2027-01-03"].Should().Be(1, "the new day's SMS stays counted");
    }

    [Theory]
    [InlineData(null, 500)]
    [InlineData("", 500)]
    [InlineData("  ", 500)]
    [InlineData("abc", 500)]
    [InlineData("-1", 500)]
    [InlineData("12.5", 500)]
    [InlineData("0", 0)]
    [InlineData("1", 1)]
    [InlineData("2000", 2000)]
    public void TheEnvironmentValue_UnsetOrUnreadableIsTheDefault_ZeroIsZero(string? value, int expected)
        => SmsDailyCap.ParseCap(value).Should().Be(expected);
}
