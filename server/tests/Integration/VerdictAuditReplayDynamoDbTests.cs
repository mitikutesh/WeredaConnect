using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Integration;

/// <summary>
/// FUP-271 (escrow-protocol.md 2.36.0) against real DynamoDB: the verdict's escrow-audit row
/// <c>admin_dispute_resolved</c> is put once at the verdict's own key (the escrow's <c>disputeResolvedAt</c>,
/// conditional put), the split's reason is stored on the escrow with the split (<c>verdictReason</c>), and a replay of
/// the verdict puts the row again from what the escrow stored. A row the first write lost (here the first admin's
/// escrow-audit table does not exist) is written by the next replay with the split's reason; a row already there,
/// also one written before 2.36.0 with a random <c>auditId</c>, is never written twice.
/// </summary>
[Collection(LocalDynamoDbCollection.Name)]
[Trait("Category", "Integration")]
public sealed class VerdictAuditReplayDynamoDbTests
{
    private const string CreatedAt = "2026-11-01T10:00:00.0000000Z";
    private const string Reason = "Two of the ten bags arrived wet; the rest was fine.";

    private readonly LocalDynamoDbFixture _db;

    public VerdictAuditReplayDynamoDbTests(LocalDynamoDbFixture db)
    {
        _db = db;
    }

    private IAmazonDynamoDB Ddb => _db.Client;
    private EscrowRepository Escrows => new(Ddb, _db.Escrows);

    private static string NewId(string prefix) => $"{prefix}-{Guid.NewGuid():N}";

    private AdminFunction Admin(string? escrowAuditTable = null) => new(
        Ddb, _db.Users, _db.Orders, _db.Escrows, _db.Deliveries, escrowAuditTable ?? _db.EscrowAudit, _db.TransactionAudit);

    private static APIGatewayProxyRequest Resolve(string escrowId, object body) => new()
    {
        HttpMethod = "POST",
        Path = $"/admin/disputes/{escrowId}/resolve",
        Body = JsonSerializer.Serialize(body),
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-it" }, { "cognito:groups", "admin" } }
        }
    };

    private static object Split(string? notes) => new
    {
        resolution = DisputeVerdicts.PartialRefund,
        action = "split",
        farmerAmount = 9000m,
        truckerAmount = 1500m,
        buyerRefund = 6000m,
        notes
    };

    /// <summary>A disputed ledger escrow (15,000 crop, 1,500 transport, 750 commission, every leg held), no order or delivery to mirror.</summary>
    private async Task<string> SeedDisputedLedgerEscrowAsync()
    {
        var escrowId = NewId("escrow-verdict-audit");
        await Escrows.CreateAsync(new Dictionary<string, object>
        {
            ["escrowId"] = escrowId,
            ["createdAt"] = CreatedAt,
            ["updatedAt"] = CreatedAt,
            ["status"] = "disputed",
            ["buyerId"] = "buyer-v",
            ["farmerId"] = "farmer-v",
            ["truckerId"] = "trucker-v",
            ["disputedBy"] = "buyer-v",
            ["amount"] = 17_250m,
            ["farmerPayout"] = 15_000m,
            ["truckerPayout"] = 1_500m,
            ["commission"] = 750m,
            ["currency"] = "ETB",
            ["telebirrHoldRef"] = "HOLD-V",
            ["version"] = 4,
            [LedgerEscrowFields.SettlementModel] = LedgerEscrowFields.ModelLedger,
            [LedgerEscrowFields.LegStatus] = EscrowLedgerBook.BirthLegs(15_000m, 1_500m, 750m),
            [LedgerEscrowFields.RefundedTotal] = 0m,
            [LedgerEscrowFields.ReleasedTotal] = 0m
        });
        return escrowId;
    }

    private async Task<Dictionary<string, object>> EscrowAsync(string escrowId) => (await Escrows.GetByIdAsync(escrowId, true))!;

    private async Task<List<Dictionary<string, object>>> VerdictRowsAsync(string escrowId)
        => (await new EscrowAuditRepository(Ddb, _db.EscrowAudit).GetAuditTrailAsync(escrowId, consistentRead: true))
            .Where(r => (string)r["action"] == "admin_dispute_resolved")
            .ToList();

    [LocalDynamoDbFact]
    public async Task ASplitsVerdictAuditRow_LostAfterTheVerdict_IsWrittenByTheNextReplay_WithTheSplitsReason_Once()
    {
        var escrowId = await SeedDisputedLedgerEscrowAsync();

        // The verdict is recorded; its escrow-audit write fails (the table this admin writes to does not exist).
        var verdict = await Admin($"escrow-audit-missing-{Guid.NewGuid():N}")
            .FunctionHandler(Resolve(escrowId, Split($"  {Reason}  ")), new TestLambdaContext());

        verdict.StatusCode.Should().Be(200, verdict.Body);
        var escrow = await EscrowAsync(escrowId);
        escrow["status"].Should().Be("dispute_resolved");
        escrow[LedgerEscrowFields.VerdictReason].Should().Be(Reason, "the trimmed reason is stored with the split");
        var resolvedAt = (string)escrow["disputeResolvedAt"];
        (await VerdictRowsAsync(escrowId)).Should().BeEmpty("the verdict's audit write was lost");

        // The same split again (the Disputes list replays a recorded split with its amounts and no notes), twice.
        for (var i = 0; i < 2; i++)
        {
            var replay = await Admin().FunctionHandler(Resolve(escrowId, Split(null)), new TestLambdaContext());
            replay.StatusCode.Should().Be(200, replay.Body);
            replay.Body.Should().Contain("Verdict already recorded.");
        }

        var row = (await VerdictRowsAsync(escrowId)).Should().ContainSingle("the first replay wrote it, the second found it").Subject;
        row["timestamp"].Should().Be(resolvedAt);
        row["auditId"].Should().Be(EscrowAuditRepository.DeterministicAuditId("admin_dispute_resolved", resolvedAt));
        row["actor"].Should().Be("admin-it");
        row["fromState"].Should().Be("disputed");
        row["toState"].Should().Be("dispute_resolved");
        row["metadata"].Should().Be($"partial_refund;farmerAmount=9000;truckerAmount=1500;buyerRefund=6000;reason={Reason}");
        // Nothing about the money moved: the same split, the legs still held for the sweep.
        VerdictAmounts.From(await EscrowAsync(escrowId)).Should().Be(new VerdictAmounts(9000m, 1500m, 6000m));
        LedgerEscrow.From(await EscrowAsync(escrowId)).IsHeld(LedgerEscrowFields.LegCrop).Should().BeTrue();
    }

    [LocalDynamoDbFact]
    public async Task AVerdictWhoseRowLanded_IsNotWrittenTwice_ByItsReplays()
    {
        var escrowId = await SeedDisputedLedgerEscrowAsync();

        (await Admin().FunctionHandler(Resolve(escrowId, Split(Reason)), new TestLambdaContext())).StatusCode.Should().Be(200);
        (await Admin().FunctionHandler(Resolve(escrowId, Split(null)), new TestLambdaContext())).StatusCode.Should().Be(200);

        (await VerdictRowsAsync(escrowId)).Should().ContainSingle()
            .Which["metadata"].Should().Be($"partial_refund;farmerAmount=9000;truckerAmount=1500;buyerRefund=6000;reason={Reason}");
    }

    [LocalDynamoDbFact]
    public async Task AVerdictAuditedBefore2360_WithARandomAuditId_IsNotWrittenTwice_ByAReplayAfterTheSettlement()
    {
        // A farmer_wins verdict from before 2.36.0, already released: its row sits at the verdict's time with a random id.
        const string resolvedAt = "2026-11-02T10:00:00.0000000Z";
        var escrowId = NewId("escrow-verdict-old");
        await Escrows.CreateAsync(new Dictionary<string, object>
        {
            ["escrowId"] = escrowId,
            ["createdAt"] = CreatedAt,
            ["status"] = "released",
            ["buyerId"] = "buyer-v",
            ["farmerId"] = "farmer-v",
            ["disputedBy"] = "buyer-v",
            ["amount"] = 8_000m,
            ["farmerPayout"] = 7_800m,
            ["commission"] = 200m,
            ["version"] = 6,
            ["disputeResolution"] = "farmer_wins",
            ["disputeResolvedAt"] = resolvedAt,
            ["disputeResolvedBy"] = "admin-old"
        });
        var oldId = $"audit-{Guid.NewGuid():N}";
        await new EscrowAuditRepository(Ddb, _db.EscrowAudit).AppendAsync(new Dictionary<string, object>
        {
            ["auditId"] = oldId,
            ["escrowId"] = escrowId,
            ["action"] = "admin_dispute_resolved",
            ["fromState"] = "disputed",
            ["toState"] = "dispute_resolved",
            ["actor"] = "admin-old",
            ["timestamp"] = resolvedAt,
            ["metadata"] = "farmer_wins"
        });

        var replay = await Admin().FunctionHandler(
            Resolve(escrowId, new { resolution = "farmer_wins", action = "release" }), new TestLambdaContext());

        replay.StatusCode.Should().Be(200, replay.Body);
        replay.Body.Should().Contain("Verdict already recorded.").And.Contain("\"status\":\"released\"");
        var row = (await VerdictRowsAsync(escrowId)).Should().ContainSingle().Subject;
        row["auditId"].Should().Be(oldId, "the row of before is left as it is");
        row["actor"].Should().Be("admin-old");
    }
}
