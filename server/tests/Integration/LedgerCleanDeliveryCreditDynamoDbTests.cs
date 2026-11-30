using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using WeredaConnect.Server.Tests.Services.Ledger;
using Xunit;

namespace WeredaConnect.Server.Tests.Integration;

/// <summary>
/// FUP-154 against real DynamoDB (LocalStack in CI): the admin's close of a ledger escrow's manual
/// <c>release#farmer</c> row, through the admin Lambda, writes the clean-delivery credit of fraud spec section 20
/// when the hourly auto-release decided the release (the <c>releaseOrigin</c> the decision stored), once per
/// party however often the close is replayed, and never for a release the auto-release did not decide.
/// </summary>
[Collection(LocalDynamoDbCollection.Name)]
[Trait("Category", "Integration")]
public sealed class LedgerCleanDeliveryCreditDynamoDbTests
{
    private const string CreatedAt = "2026-11-01T10:00:00.0000000Z";
    private const string Buyer = "buyer-f154";
    private const string Farmer = "farmer-f154";
    private const string Trucker = "trucker-f154";

    private readonly LocalDynamoDbFixture _db;

    public LedgerCleanDeliveryCreditDynamoDbTests(LocalDynamoDbFixture db)
    {
        _db = db;
    }

    private IAmazonDynamoDB Ddb => _db.Client;
    private EscrowRepository Escrows => new(Ddb, _db.Escrows);
    private EscrowLedgerRepository Ledger => new(Ddb, _db.EscrowLedger, _db.Escrows, _db.EscrowAudit);

    private EscrowService Service(ITelebirrGateway gateway) => new(
        Escrows, new EscrowAuditRepository(Ddb, _db.EscrowAudit), new EscrowIdempotencyRepository(Ddb, _db.Idempotency), gateway)
    {
        AlarmLog = _ => { },
        LedgerRepo = Ledger,
        ManualPayoutClaims = new ManualPayoutClaimRepository(Ddb, _db.Escrows, _db.EscrowLedger, _db.Idempotency),
        PayoutReferenceTable = _db.Idempotency
    };

    private AdminFunction Admin() => new(Ddb, _db.Users, ordersTable: "", escrowsTable: _db.Escrows, deliveriesTable: "",
        escrowAuditTable: _db.EscrowAudit, transactionAuditTable: _db.TransactionAudit,
        escrowIdempotencyTable: _db.Idempotency, fraudSignalsTable: _db.FraudSignals)
    {
        LedgerTable = _db.EscrowLedger
    };

    private static string NewId(string label) => $"escrow-order-f154{label}-{Guid.NewGuid():N}"[..48];

    private static string NewRef() => $"TBF154{Guid.NewGuid():N}"[..20].ToUpperInvariant();

    /// <summary>
    /// A ledger escrow whose hourly auto-release (the system, <c>delivery_confirmed</c>, from <c>escrowed</c>) the
    /// live gateway could not make (<c>PAYOUT_NOT_SUPPORTED</c>): both rows wait as manual.
    /// </summary>
    private async Task<string> SeedManualReleaseAsync(string label)
    {
        var escrowId = NewId(label);
        await Escrows.CreateAsync(new Dictionary<string, object>
        {
            ["escrowId"] = escrowId,
            ["createdAt"] = CreatedAt,
            ["updatedAt"] = CreatedAt,
            ["status"] = "escrowed",
            ["buyerId"] = Buyer,
            ["farmerId"] = Farmer,
            ["truckerId"] = Trucker,
            ["amount"] = 17_250m,
            ["farmerPayout"] = 15_000m,
            ["truckerPayout"] = 1_500m,
            ["commission"] = 750m,
            ["currency"] = "ETB",
            ["source"] = "order",
            ["telebirrHoldRef"] = "HOLD-F154",
            ["expiresAt"] = "2026-11-08T10:00:00.0000000Z",
            ["version"] = 3,
            [LedgerEscrowFields.SettlementModel] = LedgerEscrowFields.ModelLedger,
            [LedgerEscrowFields.LegStatus] = EscrowLedgerBook.BirthLegs(15_000m, 1_500m, 750m),
            [LedgerEscrowFields.RefundedTotal] = 0m,
            [LedgerEscrowFields.ReleasedTotal] = 0m
        });
        var gateway = new ScriptedGateway();
        gateway.Script.Enqueue((false, TelebirrGatewayErrors.PayoutNotSupported, null));
        gateway.Script.Enqueue((false, TelebirrGatewayErrors.PayoutNotSupported, null));
        await Service(gateway).ReleaseAsync(new ReleaseEscrowRequest
        {
            EscrowId = escrowId,
            Trigger = "delivery_confirmed",
            DeliveryId = "",
            IdempotencyKey = $"system:{escrowId}:release:1"
        }, "system");
        var rows = await Ledger.GetRowsAsync(escrowId);
        rows.Should().HaveCount(2);
        rows.Select(r => r.Status).Should().AllBe(LedgerFields.StatusManual);
        return escrowId;
    }

    private static APIGatewayProxyRequest CloseFarmerRow(string escrowId, string externalRef) => new()
    {
        HttpMethod = "POST",
        Path = $"/admin/payouts/{escrowId}/release%23farmer/complete",
        Body = JsonSerializer.Serialize(new { externalRef }),
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
        {
            Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-f154" }, { "cognito:groups", "admin" } }
        }
    };

    /// <summary>The clean-delivery rows of one escrow in a party's partition (strongly consistent).</summary>
    private async Task<List<Dictionary<string, AttributeValue>>> CreditsAsync(string userId, string escrowId)
    {
        var response = await Ddb.QueryAsync(new QueryRequest
        {
            TableName = _db.FraudSignals,
            KeyConditionExpression = "userId = :u",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":u"] = new() { S = userId } },
            ConsistentRead = true
        });
        return response.Items.Where(i => i["signalKey"].S.EndsWith($"#CLEAN_DELIVERY#{escrowId}", StringComparison.Ordinal)).ToList();
    }

    [LocalDynamoDbFact]
    public async Task TheAdminsCloseOfALedgerAutoReleaseRow_CreditsEachPartyOnce_AndAReplayWritesNothingMore()
    {
        var escrowId = await SeedManualReleaseAsync("auto");
        (await Escrows.GetByIdAsync(escrowId, true))![CleanDeliveryCreditService.OriginField]
            .Should().Be(CleanDeliveryCreditService.OriginAutoRelease);
        var reference = NewRef();

        var closed = await Admin().FunctionHandler(CloseFarmerRow(escrowId, reference), new TestLambdaContext());
        var replay = await Admin().FunctionHandler(CloseFarmerRow(escrowId, reference), new TestLambdaContext());

        closed.StatusCode.Should().Be(200, closed.Body);
        replay.StatusCode.Should().Be(200, replay.Body);
        var escrow = (await Escrows.GetByIdAsync(escrowId, true))!;
        escrow["status"].Should().Be("released");
        var releasedAt = (string)escrow["releasedAt"];
        foreach (var party in new[] { Buyer, Farmer, Trucker })
        {
            var rows = await CreditsAsync(party, escrowId);
            rows.Should().ContainSingle($"{party} is credited once")
                .Which["signalKey"].S.Should().Be($"{releasedAt}#CLEAN_DELIVERY#{escrowId}");
        }
    }

    [LocalDynamoDbFact]
    public async Task TheAdminsCloseOfALedgerReleaseTheAutoReleaseDidNotDecide_CreditsNobody()
    {
        // A later release decision by anyone else (an admin, a verdict) stores the other origin (ESC-20, FUP-137).
        var escrowId = await SeedManualReleaseAsync("other");
        await Ddb.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _db.Escrows,
            Key = new Dictionary<string, AttributeValue> { ["escrowId"] = new() { S = escrowId }, ["createdAt"] = new() { S = CreatedAt } },
            UpdateExpression = "SET #o = :o",
            ExpressionAttributeNames = new Dictionary<string, string> { ["#o"] = CleanDeliveryCreditService.OriginField },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":o"] = new() { S = CleanDeliveryCreditService.OriginOther } }
        });

        var closed = await Admin().FunctionHandler(CloseFarmerRow(escrowId, NewRef()), new TestLambdaContext());

        closed.StatusCode.Should().Be(200, closed.Body);
        (await Escrows.GetByIdAsync(escrowId, true))!["status"].Should().Be("released");
        foreach (var party in new[] { Buyer, Farmer, Trucker })
        {
            (await CreditsAsync(party, escrowId)).Should().BeEmpty();
        }
    }
}
