using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;
using WeredaConnect.Server.Tests.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md 1.1.0 section 7): with <c>PAYMENTS_ENABLED=false</c> the
/// reputation stream writes nothing. A <c>settled</c> request moved no money, so it earns no
/// completion credit and no conduct stamp, and no other record writes an event either.
/// </summary>
public class LiteReputationStreamTests
{
    private readonly FakeReputationRepository _repo = new();
    private readonly FakeConductStamps _stamps = new();
    private readonly IDeliveryRepository _deliveries = Substitute.For<IDeliveryRepository>();
    private readonly TestLambdaContext _context = new();
    private readonly List<string> _reachabilityReads = new();

    public LiteReputationStreamTests()
    {
        _repo.AddUser("farmer-1");
        _repo.AddUser("buyer-1", "buyer");
    }

    private ReputationStreamFunction Function(bool paymentsEnabled) =>
        new(
            new ReputationRecordProcessor(
                new ReputationService(_repo, ReputationPolicySettings.Defaults, Substitute.For<IFraudDetectionService>(),
                    new ManualClock(new DateTime(2026, 12, 20, 9, 5, 0, DateTimeKind.Utc)), _ => Task.CompletedTask),
                userId =>
                {
                    _reachabilityReads.Add(userId);
                    return Task.FromResult(true);
                },
                true),
            null, null, penaltiesEnabled: true,
            conduct: new ConductStampService(_stamps, _deliveries, null, null, null, Substitute.For<IFraudDetectionService>(),
                new ManualClock(new DateTime(2026, 12, 20, 9, 5, 0, DateTimeKind.Utc)), _ => Task.CompletedTask))
        {
            PaymentsEnabled = paymentsEnabled
        };

    private static Dictionary<string, object> Order(string status, params (string Key, object Value)[] fields)
    {
        var image = new Dictionary<string, object>
        {
            ["orderId"] = "order-1",
            ["farmerId"] = "farmer-1",
            ["buyerId"] = "buyer-1",
            ["orderTotal"] = 1200m,
            ["status"] = status,
            ["updatedAt"] = "2026-12-20T09:00:00.000Z"
        };
        foreach (var (key, value) in fields)
        {
            image[key] = value;
        }

        return image;
    }

    private static readonly string Completed = OrderRecords.Modify(
        Order("accepted"), Order("settled", ("settledAt", "2026-12-20T09:00:00.000Z"), ("settledBy", "buyer")), "100");

    private static readonly string CancelledAfterAccept = OrderRecords.Modify(
        Order("accepted"), Order("cancelled", ("cancelledBy", "farmer"), ("faultParty", "none")), "101");

    private static readonly string FarmerDecline = OrderRecords.Modify(
        Order("funded", ("farmerResponse", "pending"), ("paymentVerifiedAt", "2026-12-19T09:00:00.000Z")),
        Order("cancelled", ("farmerResponse", "declined"), ("paymentVerifiedAt", "2026-12-19T09:00:00.000Z")), "102");

    private Task<WeredaConnect.Server.Models.StreamBatchResponse> Run(ReputationStreamFunction function, params string[] records)
        => function.ProcessBatchAsync(OrderRecords.AsStream(OrderRecords.Batch(records)), _context);

    [Fact]
    public async Task InLite_NoRecordWritesAnEventOrAStamp()
    {
        var response = await Run(Function(paymentsEnabled: false), Completed, CancelledAfterAccept, FarmerDecline);

        response.BatchItemFailures.Should().BeEmpty();
        _repo.Rows.Values.Sum(rows => rows.Count).Should().Be(0);
        _repo.Attempts.Should().Be(0);
        _stamps.Rows.Should().BeEmpty();
        _reachabilityReads.Should().BeEmpty();
        _deliveries.ReceivedCalls().Should().BeEmpty();
        ((TestLambdaLogger)_context.Logger).Buffer.ToString().Should().Contain(ReputationStreamFunction.LiteToken);
    }

    [Fact]
    public async Task InTheFullApp_TheSameRecordsStillWrite()
    {
        await Run(Function(paymentsEnabled: true), Completed, FarmerDecline);

        // The control: these records do reach the writers when payments are on.
        (_repo.Rows.Values.Sum(rows => rows.Count) + _stamps.Rows.Count).Should().BeGreaterThan(0);
    }

    [Fact]
    public void TheFlag_DefaultsToTheEnvironment()
    {
        new ReputationStreamFunction(null, null, null, penaltiesEnabled: false).PaymentsEnabled
            .Should().Be(LiteFlags.PaymentsEnabled);
    }
}
