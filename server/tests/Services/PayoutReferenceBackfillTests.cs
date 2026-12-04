using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Services;
using WeredaConnect.Server.Tests.Services.Ledger;
using Xunit;

namespace WeredaConnect.Server.Tests.Services;

/// <summary>
/// FUP-215: the one-off <c>backfill_payout_references</c> action over a small in-memory DynamoDB (Scan pages,
/// conditional puts, the FUP-311 transactions with their ConditionCheck, and the reference reads), so each decision
/// is visible: which legs and (FUP-216) refunds get an item, which are a no-op, which conflict, which changed during
/// the run, the marker and the cursor. The real conditions run in <c>PayoutReferenceBackfillDynamoDbTests</c>.
/// </summary>
public sealed class PayoutReferenceBackfillTests
{
    private const string EscrowsTable = "escrows-test";
    private const string ReferenceTable = "escrow-idempotency-test";
    private const string AuditTable = "escrow-audit-test";
    private const string LedgerTable = "escrow-ledger-test";

    private readonly IAmazonDynamoDB _ddb = Substitute.For<IAmazonDynamoDB>();
    private readonly InMemoryLedger _ledger = new();
    private readonly List<Dictionary<string, AttributeValue>> _escrows = new();
    private readonly List<Dictionary<string, AttributeValue>> _refunds = new();
    private readonly List<TransactWriteItemsRequest> _transactions = new();
    private readonly Dictionary<string, Dictionary<string, AttributeValue>> _references = new(StringComparer.Ordinal);
    private readonly List<ScanRequest> _scans = new();
    private readonly TestLambdaContext _context = new();
    private TimeSpan _elapsed = TimeSpan.Zero;
    private Func<PutItemRequest, Exception?> _putFails = _ => null;

    /// <summary>Runs before each transaction is judged: a write that lands between the backfill's read and its put.</summary>
    private Action<TransactWriteItemsRequest> _beforeTransaction = _ => { };

    public PayoutReferenceBackfillTests()
    {
        _ddb.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>()).Returns(call => Scan(call.Arg<ScanRequest>()));
        _ddb.PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>()).Returns(call => Put(call.Arg<PutItemRequest>()));
        _ddb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .Returns(call => Transact(call.Arg<TransactWriteItemsRequest>()));
        _ddb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>()).Returns(call =>
        {
            var key = call.Arg<GetItemRequest>().Key["idempotencyKey"].S;
            return new GetItemResponse
            {
                Item = _references.TryGetValue(key, out var item) ? item : new Dictionary<string, AttributeValue>()
            };
        });
        _ddb.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>()).Returns(call =>
        {
            var request = call.Arg<UpdateItemRequest>();
            var key = request.Key["idempotencyKey"].S;
            if (!_references.TryGetValue(key, out var item))
            {
                item = new Dictionary<string, AttributeValue> { ["idempotencyKey"] = S(key) };
                _references[key] = item;
            }

            item["status"] = request.ExpressionAttributeValues[":status"];
            return new UpdateItemResponse();
        });
    }

    private static AttributeValue S(string value) => new() { S = value };

    private PayoutReferenceBackfill Backfill(bool withLedger = true, int pageSize = 2)
        => new(_ddb, EscrowsTable, ReferenceTable, AuditTable, withLedger ? _ledger : null, withLedger ? LedgerTable : null)
        {
            PageSize = pageSize,
            AuditPageSize = pageSize
        };

    /// <summary>A 4 minute slice on a hand-driven clock; each Scan page moves it by <paramref name="perPage"/>.</summary>
    private CronRunSlice Slice() => new CronRunBudget(() => _elapsed).Slice(TimeSpan.FromMinutes(4));

    private TimeSpan _perPage = TimeSpan.Zero;

    private Task<ScanResponse> Scan(ScanRequest request)
    {
        // A copy: the backfill sends the same request object again with the next start key.
        _scans.Add(new ScanRequest
        {
            TableName = request.TableName,
            FilterExpression = request.FilterExpression,
            ExpressionAttributeNames = new Dictionary<string, string>(request.ExpressionAttributeNames),
            ExpressionAttributeValues = request.ExpressionAttributeValues == null
                ? null
                : new Dictionary<string, AttributeValue>(request.ExpressionAttributeValues),
            ExclusiveStartKey = request.ExclusiveStartKey == null ? null : new Dictionary<string, AttributeValue>(request.ExclusiveStartKey),
            Limit = request.Limit
        });
        _elapsed += _perPage;
        if (request.TableName == AuditTable)
        {
            return Task.FromResult(ScanRefunds(request));
        }

        var start = 0;
        if (request.ExclusiveStartKey is { Count: > 0 } after)
        {
            start = _escrows.FindIndex(e => e["escrowId"].S == after["escrowId"].S && e["createdAt"].S == after["createdAt"].S) + 1;
        }

        var page = _escrows.Skip(start).Take(request.Limit is int lim && lim > 0 ? lim : 100).ToList();
        var last = start + page.Count < _escrows.Count && page.Count > 0
            ? new Dictionary<string, AttributeValue> { ["escrowId"] = page[^1]["escrowId"], ["createdAt"] = page[^1]["createdAt"] }
            : new Dictionary<string, AttributeValue>();
        // The filter as DynamoDB applies it: a recorded 1.x reference, or (when asked) a ledger escrow.
        var matching = page.Where(e => e.Keys.Any(k => k.StartsWith("manual", StringComparison.Ordinal) && k.EndsWith("Ref", StringComparison.Ordinal))
                                       || (request.FilterExpression.Contains(":ledger", StringComparison.Ordinal)
                                           && e.TryGetValue(LedgerEscrowFields.SettlementModel, out var m) && m.S == LedgerEscrowFields.ModelLedger))
            .ToList();
        return Task.FromResult(new ScanResponse { Items = matching, LastEvaluatedKey = last });
    }

    /// <summary>The escrow-audit Scan: every row on a page, the refund rows returned (the filter as DynamoDB applies it).</summary>
    private ScanResponse ScanRefunds(ScanRequest request)
    {
        request.FilterExpression.Should().Be("#action = :refunded");
        request.ExpressionAttributeValues[":refunded"].S.Should().Be(UnappliedPayments.RefundedManual);
        var start = 0;
        if (request.ExclusiveStartKey is { Count: > 0 } after)
        {
            start = _refunds.FindIndex(r => r["escrowId"].S == after["escrowId"].S && r["timestamp"].S == after["timestamp"].S) + 1;
        }

        var page = _refunds.Skip(start).Take(request.Limit is int lim && lim > 0 ? lim : 100).ToList();
        var last = start + page.Count < _refunds.Count && page.Count > 0
            ? new Dictionary<string, AttributeValue> { ["escrowId"] = page[^1]["escrowId"], ["timestamp"] = page[^1]["timestamp"] }
            : new Dictionary<string, AttributeValue>();
        return new ScanResponse
        {
            Items = page.Where(r => r["action"].S == UnappliedPayments.RefundedManual).ToList(),
            LastEvaluatedKey = last
        };
    }

    /// <summary>
    /// FUP-311: a ConditionCheck on the leg's row and the reference put, judged together. Codes per item, as DynamoDB
    /// reports a cancelled transaction.
    /// </summary>
    private Task<TransactWriteItemsResponse> Transact(TransactWriteItemsRequest request)
    {
        _transactions.Add(request);
        _beforeTransaction(request);
        var check = request.TransactItems[0].ConditionCheck;
        var put = request.TransactItems[1].Put;
        var checkCode = StillCarries(check) ? "None" : "ConditionalCheckFailed";
        var putRequest = new PutItemRequest { TableName = put.TableName, Item = put.Item, ConditionExpression = put.ConditionExpression };
        if (_putFails(putRequest) is { } failure)
        {
            throw failure;
        }

        var putCode = _references.ContainsKey(put.Item["idempotencyKey"].S) ? "ConditionalCheckFailed" : "None";
        if (checkCode != "None" || putCode != "None")
        {
            throw new TransactionCanceledException("cancelled")
            {
                CancellationReasons = new List<CancellationReason> { new() { Code = checkCode }, new() { Code = putCode } }
            };
        }

        _references[put.Item["idempotencyKey"].S] = put.Item;
        return Task.FromResult(new TransactWriteItemsResponse());
    }

    private bool StillCarries(ConditionCheck check)
    {
        var stored = check.ExpressionAttributeValues[":stored"].S;
        if (check.TableName == EscrowsTable)
        {
            check.ConditionExpression.Should().Be("#legRef = :stored");
            var escrow = _escrows.Single(e => e["escrowId"].S == check.Key["escrowId"].S && e["createdAt"].S == check.Key["createdAt"].S);
            return escrow.TryGetValue(check.ExpressionAttributeNames["#legRef"], out var value) && value.S == stored;
        }

        check.TableName.Should().Be(LedgerTable);
        check.ConditionExpression.Should().Be("#status = :done AND #tref = :stored");
        return _ledger.Rows.TryGetValue((check.Key[LedgerFields.EscrowId].S, check.Key[LedgerFields.Ref].S), out var row)
               && row.Status == LedgerFields.StatusDone && row.TelebirrRef == stored;
    }

    /// <summary>A FUP-02 refund row as <c>UnappliedPaymentService</c> writes it.</summary>
    private void Refund(string orderId, string timestamp, string? telebirrRef, string? actor, string metadata)
    {
        var row = new Dictionary<string, AttributeValue>
        {
            ["escrowId"] = S($"escrow-order-{orderId}"),
            ["timestamp"] = S(timestamp),
            ["action"] = S(UnappliedPayments.RefundedManual),
            ["metadata"] = S(metadata)
        };
        if (telebirrRef != null)
        {
            row["telebirrRef"] = S(telebirrRef);
        }

        if (actor != null)
        {
            row["actor"] = S(actor);
        }

        _refunds.Add(row);
    }

    private Task<PutItemResponse> Put(PutItemRequest request)
    {
        if (_putFails(request) is { } failure)
        {
            throw failure;
        }

        var key = request.Item["idempotencyKey"].S;
        if (request.ConditionExpression != null && _references.ContainsKey(key))
        {
            throw new ConditionalCheckFailedException("taken");
        }

        _references[key] = request.Item;
        return Task.FromResult(new PutItemResponse());
    }

    private void Escrow(string escrowId, params (string Leg, string Ref, string PaidBy, string? PaidAt)[] legs)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            ["escrowId"] = S(escrowId),
            ["createdAt"] = S("2026-10-01T08:00:00.0000000Z")
        };
        foreach (var (leg, reference, paidBy, paidAt) in legs)
        {
            item[ManualPayoutFields.RefAttr(leg)] = S(reference);
            item[ManualPayoutFields.PaidByAttr(leg)] = S(paidBy);
            if (paidAt != null)
            {
                item[ManualPayoutFields.PaidAtAttr(leg)] = S(paidAt);
            }
        }

        _escrows.Add(item);
    }

    private void LedgerEscrow(string escrowId, params LedgerRow[] rows)
    {
        _escrows.Add(new Dictionary<string, AttributeValue>
        {
            ["escrowId"] = S(escrowId),
            ["createdAt"] = S("2026-10-02T08:00:00.0000000Z"),
            [LedgerEscrowFields.SettlementModel] = S(LedgerEscrowFields.ModelLedger)
        });
        foreach (var row in rows)
        {
            _ledger.Rows[(row.EscrowId, row.Ref)] = row;
        }
    }

    private static LedgerRow Row(string escrowId, string reference, string status, string? paidBy, string? telebirrRef) => new()
    {
        EscrowId = escrowId,
        Ref = reference,
        Kind = LedgerFields.KindRelease,
        Amount = 100m,
        Status = status,
        GatewayRef = "WCL0",
        Reason = "test",
        Actor = "system",
        PaidBy = paidBy,
        TelebirrRef = telebirrRef,
        CreatedAt = "2026-10-02T08:00:00.0000000Z",
        UpdatedAt = "2026-10-02T09:00:00.0000000Z",
        DoneAt = status == LedgerFields.StatusDone ? "2026-10-02T09:00:00.0000000Z" : null
    };

    private void ReferenceHeldBy(string reference, string escrowId, string leg) => _references[PayoutReferenceFields.Key(reference)] =
        new Dictionary<string, AttributeValue>
        {
            ["idempotencyKey"] = S(PayoutReferenceFields.Key(reference)),
            [PayoutReferenceFields.EscrowId] = S(escrowId),
            [PayoutReferenceFields.Ref] = S(leg),
            [PayoutReferenceFields.RecordedBy] = S("admin-b")
        };

    private string Logs => ((TestLambdaLogger)_context.Logger).Buffer.ToString();

    private Dictionary<string, AttributeValue>? Item(string reference)
        => _references.TryGetValue(PayoutReferenceFields.Key(reference), out var item) ? item : null;

    private string? MarkerStatus()
        => _references.TryGetValue(PayoutReferenceBackfill.MarkerKey, out var marker) && marker.TryGetValue("status", out var s) ? s.S : null;

    [Fact]
    public async Task AdminRecordedLegs_GetTheRecordsOwnItem_GatewayLegsNone()
    {
        Escrow("escrow-a",
            ("farmer", " tb-001 ", "admin-a", "2026-10-03T10:00:00.0000000Z"),
            ("trucker", "GW-REF-1", ManualPayoutFields.PaidByGateway, "2026-10-03T09:00:00.0000000Z"));
        Escrow("escrow-b", ("buyer", "TB-002", "admin-b", "2026-10-04T10:00:00.0000000Z"));

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Legs.Should().Be(2);
        counts.Written.Should().Be(2);
        counts.Conflicts.Should().Be(0);
        counts.Failed.Should().Be(0);
        counts.ScanDone.Should().BeTrue();
        counts.Outcome.Should().Be("ok");
        // The record path's own item: key trimmed and upper case, the reference as stored, 400 days from the record.
        var item = Item("TB-001")!;
        item["idempotencyKey"].S.Should().Be("payout-ref#TB-001");
        item["kind"].S.Should().Be(PayoutReferenceFields.Kind);
        item[PayoutReferenceFields.EscrowId].S.Should().Be("escrow-a");
        item[PayoutReferenceFields.Ref].S.Should().Be("farmer");
        item[PayoutReferenceFields.ExternalRef].S.Should().Be("tb-001");
        item[PayoutReferenceFields.RecordedBy].S.Should().Be("admin-a");
        item[PayoutReferenceFields.RecordedAt].S.Should().Be("2026-10-03T10:00:00.0000000Z");
        item["expiresAt"].N.Should().Be(new DateTimeOffset(2026, 10, 3, 10, 0, 0, TimeSpan.Zero).AddDays(400).ToUnixTimeSeconds().ToString());
        Item("GW-REF-1").Should().BeNull();
        Item("TB-002")![PayoutReferenceFields.Ref].S.Should().Be("buyer");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
        Logs.Should().Contain("PAYOUT_REF_BACKFILL escrows=2 legs=2 ledgerRows=0 written=2 present=0 conflicts=0 failed=0");
    }

    [Fact]
    public async Task ReferenceAlreadyHeldByTheSameLeg_IsANoOp()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        ReferenceHeldBy("tb-001", "escrow-a", "farmer");
        var before = Item("TB-001");

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Present.Should().Be(1);
        counts.Written.Should().Be(0);
        counts.Conflicts.Should().Be(0);
        Item("TB-001").Should().BeSameAs(before);
        counts.Outcome.Should().Be("ok");
    }

    [Fact]
    public async Task ReferenceHeldByAnotherLeg_IsLoggedWithBothPlaces_NeverOverwritten()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        Escrow("escrow-b", ("buyer", "tb-001", "admin-b", "2026-10-05T10:00:00.0000000Z"));
        LedgerEscrow("escrow-order-l1", Row("escrow-order-l1", "release#farmer", LedgerFields.StatusDone, "admin-c", "TB-001"));

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Written.Should().Be(1);
        counts.Conflicts.Should().Be(2);
        var item = Item("TB-001")!;
        item[PayoutReferenceFields.EscrowId].S.Should().Be("escrow-a");
        item[PayoutReferenceFields.Ref].S.Should().Be("farmer");
        Logs.Should().Contain(
            "PAYOUT_REF_BACKFILL_CONFLICT reference=TB-001 heldBy=escrow-a/farmer recordedBy=admin-a alsoOn=escrow-b/buyer alsoRecordedBy=admin-b");
        Logs.Should().Contain(
            "PAYOUT_REF_BACKFILL_CONFLICT reference=TB-001 heldBy=escrow-a/farmer recordedBy=admin-a alsoOn=escrow-order-l1/release:farmer alsoRecordedBy=admin-c");
        // A conflict is for a person, not for a rerun: the read is complete.
        counts.Outcome.Should().Be("ok");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
    }

    [Fact]
    public async Task LedgerRowsDoneByAnAdmin_GetAnItem_OtherRowsNone()
    {
        LedgerEscrow("escrow-order-l1",
            Row("escrow-order-l1", "release#farmer", LedgerFields.StatusDone, "admin-a", "TBL-1"),
            Row("escrow-order-l1", "release#trucker#t-1", LedgerFields.StatusDone, LedgerFields.PaidByGateway, "GW-2"),
            Row("escrow-order-l1", "refund#duplicate#p-1", LedgerFields.StatusManual, null, null),
            Row("escrow-order-l1", "refund#all", LedgerFields.StatusDone, "admin-b", null));

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.LedgerRows.Should().Be(1);
        counts.Written.Should().Be(1);
        var item = Item("TBL-1")!;
        item[PayoutReferenceFields.Ref].S.Should().Be("release#farmer");
        item[PayoutReferenceFields.RecordedBy].S.Should().Be("admin-a");
        item[PayoutReferenceFields.RecordedAt].S.Should().Be("2026-10-02T09:00:00.0000000Z");
        Item("GW-2").Should().BeNull();
    }

    [Fact]
    public async Task WithoutTheLedgerTable_TheScanAsksFor1xLegsOnly()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        LedgerEscrow("escrow-order-l1", Row("escrow-order-l1", "release#farmer", LedgerFields.StatusDone, "admin-a", "TBL-1"));

        var counts = await Backfill(withLedger: false).RunAsync(null, Slice(), _context);

        _scans.Should().OnlyContain(s => !s.FilterExpression.Contains(":ledger"));
        counts.Escrows.Should().Be(1);
        Item("TBL-1").Should().BeNull();
    }

    [Fact]
    public async Task TheScanReadsTheEscrowsTableOnce_WithTheRecordedLegFilter()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));

        await Backfill().RunAsync(null, Slice(), _context);

        // Then (FUP-216) one Scan of escrow-audit for the refund rows.
        _scans.Select(s => s.TableName).Should().Equal(EscrowsTable, AuditTable);
        var scan = _scans[0];
        scan.FilterExpression.Should().Be("attribute_exists(#r0) OR attribute_exists(#r1) OR attribute_exists(#r2) OR #model = :ledger");
        scan.ExpressionAttributeNames["#r0"].Should().Be("manualFarmerRef");
        scan.ExpressionAttributeNames["#r1"].Should().Be("manualTruckerRef");
        scan.ExpressionAttributeNames["#r2"].Should().Be("manualBuyerRef");
        scan.ExpressionAttributeValues[":ledger"].S.Should().Be("ledger");
    }

    [Fact]
    public async Task ALegWithoutARecordTime_IsSkippedAndLogged_WithoutHoldingTheMarker()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", null));

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Skipped.Should().Be(1);
        Item("TB-001").Should().BeNull();
        Logs.Should().Contain("PAYOUT_REF_BACKFILL_SKIPPED escrowId=escrow-a ref=farmer reason=no_record_time");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
    }

    [Fact]
    public async Task ADoneMarker_ReadsNothing()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        _references[PayoutReferenceBackfill.MarkerKey] = new Dictionary<string, AttributeValue>
        {
            ["idempotencyKey"] = S(PayoutReferenceBackfill.MarkerKey),
            ["status"] = S(PayoutReferenceBackfill.MarkerDone)
        };

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.SkippedRun.Should().BeTrue();
        counts.Outcome.Should().Be("ok");
        _scans.Should().BeEmpty();
        Item("TB-001").Should().BeNull();
    }

    [Fact]
    public async Task AFailedWrite_KeepsTheMarkerFromDone_AndARerunFromTheStartFinishes()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        Escrow("escrow-b", ("buyer", "TB-002", "admin-b", "2026-10-04T10:00:00.0000000Z"));
        _putFails = put => put.Item["idempotencyKey"].S == "payout-ref#TB-002"
            ? new ProvisionedThroughputExceededException("slow down")
            : null;

        var first = await Backfill().RunAsync(null, Slice(), _context);

        first.Failed.Should().Be(1);
        first.Written.Should().Be(1);
        first.Outcome.Should().Be("partial");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerRetry);
        Logs.Should().Contain("PAYOUT_REF_BACKFILL_FAILED step=put escrowId=escrow-b ref=buyer reason=[ProvisionedThroughputExceededException]");

        _putFails = _ => null;
        var second = await Backfill().RunAsync(null, Slice(), _context);

        second.Written.Should().Be(1);
        second.Present.Should().Be(1);
        second.Outcome.Should().Be("ok");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
    }

    [Fact]
    public async Task ARunOutOfTime_AnswersACursor_AndTheResumedRunNeitherSkipsNorRepeats()
    {
        for (var i = 1; i <= 5; i++)
        {
            Escrow($"escrow-{i}", ("farmer", $"TB-00{i}", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        }

        // Two escrows per page, and each page takes 2.5 minutes of the 4 minute slice: the first run reads one page.
        _perPage = TimeSpan.FromMinutes(2.5);
        var first = await Backfill().RunAsync(null, Slice(), _context);

        first.ScanDone.Should().BeFalse();
        first.Written.Should().Be(2);
        first.Cursor.Should().Be("escrow-2|2026-10-01T08:00:00.0000000Z");
        first.Outcome.Should().Be("partial");
        MarkerStatus().Should().BeNull();

        _elapsed = TimeSpan.Zero;
        _perPage = TimeSpan.Zero;
        var second = await Backfill().RunAsync(first.Cursor, Slice(), _context);

        second.ScanDone.Should().BeTrue();
        second.Written.Should().Be(3);
        second.Present.Should().Be(0);
        second.Outcome.Should().Be("ok");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
        // The resumed run starts right after the last escrow the first one handled.
        _scans[2].ExclusiveStartKey["escrowId"].S.Should().Be("escrow-2");
    }

    [Fact]
    public async Task AResumedChainAfterAFailure_DoesNotWriteDone_OnlyARunFromTheStartDoes()
    {
        Escrow("escrow-1", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        Escrow("escrow-2", ("farmer", "TB-002", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        _references[PayoutReferenceBackfill.MarkerKey] = new Dictionary<string, AttributeValue>
        {
            ["idempotencyKey"] = S(PayoutReferenceBackfill.MarkerKey),
            ["status"] = S(PayoutReferenceBackfill.MarkerRetry)
        };

        var resumed = await Backfill().RunAsync("escrow-1|2026-10-01T08:00:00.0000000Z", Slice(), _context);

        resumed.ScanDone.Should().BeTrue();
        resumed.Written.Should().Be(1);
        resumed.Outcome.Should().Be("partial");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerRetry);

        var fromStart = await Backfill().RunAsync(null, Slice(), _context);

        fromStart.Outcome.Should().Be("ok");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
    }

    [Fact]
    public async Task ANewChainAfterAFailure_ThatRunsOutOfTime_IsFinishedByItsResumedRun()
    {
        for (var i = 1; i <= 5; i++)
        {
            Escrow($"escrow-{i}", ("farmer", $"TB-00{i}", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        }

        _references[PayoutReferenceBackfill.MarkerKey] = new Dictionary<string, AttributeValue>
        {
            ["idempotencyKey"] = S(PayoutReferenceBackfill.MarkerKey),
            ["status"] = S(PayoutReferenceBackfill.MarkerRetry)
        };

        // The run from the start reads one page of two escrows, then runs out of time.
        _perPage = TimeSpan.FromMinutes(2.5);
        var first = await Backfill().RunAsync(null, Slice(), _context);

        first.ScanDone.Should().BeFalse();
        first.Outcome.Should().Be("partial");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerPending);

        _elapsed = TimeSpan.Zero;
        _perPage = TimeSpan.Zero;
        var resumed = await Backfill().RunAsync(first.Cursor, Slice(), _context);

        resumed.ScanDone.Should().BeTrue();
        resumed.Written.Should().Be(3);
        resumed.Outcome.Should().Be("ok");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
    }

    [Fact]
    public async Task ANewChainAfterAFailure_ThatFailsAgain_GoesBackToRetry()
    {
        Escrow("escrow-1", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        _references[PayoutReferenceBackfill.MarkerKey] = new Dictionary<string, AttributeValue>
        {
            ["idempotencyKey"] = S(PayoutReferenceBackfill.MarkerKey),
            ["status"] = S(PayoutReferenceBackfill.MarkerRetry)
        };
        _ddb.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>())
            .Returns<ScanResponse>(_ => throw new ProvisionedThroughputExceededException("slow down"));

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Failed.Should().Be(1);
        counts.Outcome.Should().Be("partial");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerRetry);
    }

    [Fact]
    public async Task AScanPageThatFails_StopsWithTheCursor_AndNeverThrows()
    {
        Escrow("escrow-1", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        Escrow("escrow-2", ("farmer", "TB-002", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        Escrow("escrow-3", ("farmer", "TB-003", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        var pages = 0;
        _ddb.ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>()).Returns(call =>
            ++pages == 2 ? throw new ProvisionedThroughputExceededException("slow down") : Scan(call.Arg<ScanRequest>()));

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Failed.Should().Be(1);
        counts.Written.Should().Be(2);
        counts.Cursor.Should().Be("escrow-2|2026-10-01T08:00:00.0000000Z");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerRetry);
        Logs.Should().Contain("PAYOUT_REF_BACKFILL_FAILED step=scan reason=[ProvisionedThroughputExceededException]");
    }

    [Theory]
    [InlineData("escrow-1|2026-10-01T08:00:00Z", true)]
    [InlineData("escrow-1", false)]
    [InlineData("|2026-10-01T08:00:00Z", false)]
    [InlineData("escrow-1|", false)]
    [InlineData("a|b|c", false)]
    public void TheCursorIsTheEscrowsKey(string cursor, bool valid)
    {
        var key = PayoutReferenceBackfill.KeyOf(cursor);
        (key != null).Should().Be(valid);
        if (valid)
        {
            PayoutReferenceBackfill.CursorOf(key).Should().Be(cursor);
        }
    }

    [Theory]
    [InlineData("escrow-1|2026-10-01T08:00:00Z", true)]
    [InlineData("refunds|", true)]
    [InlineData("refunds|escrow-order-o1|2026-10-01T08:00:00Z", true)]
    [InlineData("refunds|escrow-order-o1", false)]
    [InlineData("refunds|escrow-order-o1|", false)]
    [InlineData("refunds|a|b|c", false)]
    [InlineData("refunds", false)]
    [InlineData("not-a-cursor", false)]
    public void AScanFromIsAnEscrowsCursorOrARefundsCursor(string cursor, bool valid)
        => PayoutReferenceBackfill.IsCursor(cursor).Should().Be(valid);

    // ── FUP-311: a correction during the run ─────────────────────────────────

    [Fact]
    public async Task ALegsItem_GoesInATransactionWithAConditionCheckThatTheLegStillCarriesTheReference()
    {
        Escrow("escrow-a", ("farmer", " tb-001 ", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        LedgerEscrow("escrow-order-l1", Row("escrow-order-l1", "release#farmer", LedgerFields.StatusDone, "admin-a", "TBL-1"));

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Written.Should().Be(2);
        _transactions.Should().HaveCount(2);
        var leg = _transactions[0].TransactItems;
        leg.Should().HaveCount(2);
        // The stored value exactly as read (untrimmed): the condition compares the attribute itself.
        leg[0].ConditionCheck.TableName.Should().Be(EscrowsTable);
        leg[0].ConditionCheck.Key["escrowId"].S.Should().Be("escrow-a");
        leg[0].ConditionCheck.Key["createdAt"].S.Should().Be("2026-10-01T08:00:00.0000000Z");
        leg[0].ConditionCheck.ExpressionAttributeNames["#legRef"].Should().Be("manualFarmerRef");
        leg[0].ConditionCheck.ExpressionAttributeValues[":stored"].S.Should().Be(" tb-001 ");
        leg[1].Put.Item["idempotencyKey"].S.Should().Be("payout-ref#TB-001");
        leg[1].Put.ConditionExpression.Should().Be("attribute_not_exists(#key)");
        var ledger = _transactions[1].TransactItems;
        ledger[0].ConditionCheck.TableName.Should().Be(LedgerTable);
        ledger[0].ConditionCheck.Key[LedgerFields.EscrowId].S.Should().Be("escrow-order-l1");
        ledger[0].ConditionCheck.Key[LedgerFields.Ref].S.Should().Be("release#farmer");
        ledger[0].ConditionCheck.ExpressionAttributeValues[":done"].S.Should().Be(LedgerFields.StatusDone);
        ledger[0].ConditionCheck.ExpressionAttributeValues[":stored"].S.Should().Be("TBL-1");
        ledger[1].Put.Item["idempotencyKey"].S.Should().Be("payout-ref#TBL-1");
    }

    [Fact]
    public async Task ALegCorrectedDuringTheRun_WritesNothing_IsCountedChanged_AndDoesNotHoldTheMarker()
    {
        Escrow("escrow-a", ("farmer", "TB-WRONG", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        // The correction lands between the Scan's read of the leg and the backfill's put: it writes the leg's new
        // reference and that reference's item, and finds no item under the old one (none existed yet).
        _beforeTransaction = _ =>
        {
            _escrows[0][ManualPayoutFields.RefAttr("farmer")] = S("TB-RIGHT");
            ReferenceHeldBy("TB-RIGHT", "escrow-a", "farmer");
        };

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Changed.Should().Be(1);
        counts.Written.Should().Be(0);
        counts.Failed.Should().Be(0);
        Item("TB-WRONG").Should().BeNull("an item naming the corrected leg under its old reference would refuse the real leg");
        Logs.Should().Contain("PAYOUT_REF_BACKFILL_CHANGED escrowId=escrow-a ref=farmer: the leg no longer carries the reference");
        Logs.Should().NotContain("TB-WRONG", "the line names no reference");
        Logs.Should().Contain("changed=1");
        counts.Outcome.Should().Be("ok");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
    }

    [Fact]
    public async Task ALedgerRowCorrectedDuringTheRun_WritesNothing_IsCountedChanged()
    {
        LedgerEscrow("escrow-order-l1", Row("escrow-order-l1", "release#farmer", LedgerFields.StatusDone, "admin-a", "TBL-WRONG"));
        _beforeTransaction = _ =>
        {
            var row = _ledger.Rows[("escrow-order-l1", "release#farmer")];
            _ledger.Rows[("escrow-order-l1", "release#farmer")] = row with { TelebirrRef = "TBL-RIGHT" };
        };

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Changed.Should().Be(1);
        Item("TBL-WRONG").Should().BeNull();
        Logs.Should().Contain("PAYOUT_REF_BACKFILL_CHANGED escrowId=escrow-order-l1 ref=release:farmer");
    }

    [Fact]
    public async Task ALegCorrectedAndItsKeyTaken_IsChanged_NotAConflict()
    {
        // Both conditions fail: the leg's change decides (the item, whoever holds it, is not this leg's business now).
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        ReferenceHeldBy("TB-001", "escrow-b", "buyer");
        _beforeTransaction = _ => _escrows[0][ManualPayoutFields.RefAttr("farmer")] = S("TB-002");

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Changed.Should().Be(1);
        counts.Conflicts.Should().Be(0);
        Logs.Should().NotContain("PAYOUT_REF_BACKFILL_CONFLICT");
    }

    [Fact]
    public async Task ATransactionConflict_IsAFailure_LeftForTheNextRun()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        _putFails = put => put.Item["idempotencyKey"].S == "payout-ref#TB-001"
            ? new TransactionCanceledException("busy")
            {
                CancellationReasons = new List<CancellationReason> { new() { Code = "TransactionConflict" }, new() { Code = "None" } }
            }
            : null;

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Failed.Should().Be(1);
        counts.Changed.Should().Be(0);
        Item("TB-001").Should().BeNull();
        Logs.Should().Contain("PAYOUT_REF_BACKFILL_FAILED step=put escrowId=escrow-a ref=farmer reason=[TransactionCanceledException]");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerRetry);
    }

    // ── FUP-216: the unapplied refunds ───────────────────────────────────────

    [Fact]
    public async Task UnappliedRefunds_GetTheRecordsOwnItem_WithAPlainConditionalPut()
    {
        Refund("ord-1", "2026-10-21T09:00:00.0000000Z", " tb-r1 ", "admin-r", "paymentOrderId=TBP-1;amount=1500;merchOrderId=WCO1");

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Refunds.Should().Be(1);
        counts.Written.Should().Be(1);
        counts.Outcome.Should().Be("ok");
        var item = Item("TB-R1")!;
        item[PayoutReferenceFields.EscrowId].S.Should().Be("escrow-order-ord-1");
        item[PayoutReferenceFields.Ref].S.Should().Be("unapplied-refund#TBP-1");
        item[PayoutReferenceFields.ExternalRef].S.Should().Be("tb-r1");
        item[PayoutReferenceFields.RecordedBy].S.Should().Be("admin-r");
        item[PayoutReferenceFields.RecordedAt].S.Should().Be("2026-10-21T09:00:00.0000000Z");
        // An append-only row is never corrected: no ConditionCheck.
        _transactions.Should().BeEmpty();
        _scans.Last().TableName.Should().Be(AuditTable);
        Logs.Should().Contain("PAYOUT_REF_BACKFILL escrows=0 legs=0 ledgerRows=0 written=1 present=0 conflicts=0 failed=0 skipped=0 refunds=1 changed=0");
    }

    [Fact]
    public async Task ARefundWhoseReferenceALegHolds_IsAConflict_TheLegKeepsTheItem()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        Refund("ord-1", "2026-10-21T09:00:00.0000000Z", "tb-001", "admin-r", "paymentOrderId=TBP-1;amount=1500");
        Refund("ord-1", "2026-10-22T09:00:00.0000000Z", "TB-002", "admin-r", "paymentOrderId=TBP-2;amount=900");

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Written.Should().Be(2);
        counts.Conflicts.Should().Be(1);
        Item("TB-001")![PayoutReferenceFields.EscrowId].S.Should().Be("escrow-a");
        Logs.Should().Contain(
            "PAYOUT_REF_BACKFILL_CONFLICT reference=TB-001 heldBy=escrow-a/farmer recordedBy=admin-a alsoOn=escrow-order-ord-1/unapplied-refund:TBP-1 alsoRecordedBy=admin-r");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
    }

    [Fact]
    public async Task ARefundAlreadyHoldingItsItem_IsANoOp()
    {
        Refund("ord-1", "2026-10-21T09:00:00.0000000Z", "TB-R1", "admin-r", "paymentOrderId=TBP-1;amount=1500");
        ReferenceHeldBy("TB-R1", "escrow-order-ord-1", "unapplied-refund#TBP-1");

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Present.Should().Be(1);
        counts.Written.Should().Be(0);
    }

    [Theory]
    [InlineData(null, "admin-r", "paymentOrderId=TBP-1;amount=1500")]
    [InlineData("TB-R1", null, "paymentOrderId=TBP-1;amount=1500")]
    [InlineData("TB-R1", "admin-r", "amount=1500")]
    public async Task AnIncompleteRefundRow_IsSkippedAndLogged_WithoutHoldingTheMarker(string? telebirrRef, string? actor, string metadata)
    {
        Refund("ord-1", "2026-10-21T09:00:00.0000000Z", telebirrRef, actor, metadata);

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Skipped.Should().Be(1);
        counts.Written.Should().Be(0);
        Logs.Should().Contain("PAYOUT_REF_BACKFILL_SKIPPED escrowId=escrow-order-ord-1 ref=unapplied-refund reason=incomplete_refund_row");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
    }

    [Fact]
    public async Task ARunOutOfTimeInTheRefunds_AnswersARefundsCursor_AndTheResumedRunReadsOnlyTheRest()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        for (var i = 1; i <= 3; i++)
        {
            Refund($"o{i}", $"2026-10-2{i}T09:00:00.0000000Z", $"TB-R{i}", "admin-r", $"paymentOrderId=TBP-{i};amount=100");
        }

        // Each page takes 1.5 minutes: the escrows page, then one page of two refunds, then the next page is cut.
        _perPage = TimeSpan.FromMinutes(1.5);
        var first = await Backfill().RunAsync(null, Slice(), _context);

        first.ScanDone.Should().BeFalse();
        first.Written.Should().Be(3);
        first.Cursor.Should().Be("refunds|escrow-order-o2|2026-10-22T09:00:00.0000000Z");
        first.Outcome.Should().Be("partial");

        _elapsed = TimeSpan.Zero;
        _perPage = TimeSpan.Zero;
        var scansBefore = _scans.Count;
        var resumed = await Backfill().RunAsync(first.Cursor, Slice(), _context);

        resumed.ScanDone.Should().BeTrue();
        resumed.Escrows.Should().Be(0, "the escrows table was read by the first run");
        resumed.Refunds.Should().Be(1);
        resumed.Written.Should().Be(1);
        resumed.Outcome.Should().Be("ok");
        _scans.Skip(scansBefore).Should().OnlyContain(scan => scan.TableName == AuditTable);
        _scans[scansBefore].ExclusiveStartKey["escrowId"].S.Should().Be("escrow-order-o2");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerDone);
    }

    [Fact]
    public async Task ARunThatReadTheEscrowsButHasNoTimeForTheRefunds_AnswersTheRefundsStart()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        Refund("o1", "2026-10-21T09:00:00.0000000Z", "TB-R1", "admin-r", "paymentOrderId=TBP-1;amount=100");

        // The escrows page takes 2.5 of the 4 minutes, the refunds page as long again: its row is never started.
        _perPage = TimeSpan.FromMinutes(2.5);
        var first = await Backfill().RunAsync(null, Slice(), _context);

        first.Cursor.Should().Be("refunds|");
        first.ScanDone.Should().BeFalse();

        _elapsed = TimeSpan.Zero;
        _perPage = TimeSpan.Zero;
        var resumed = await Backfill().RunAsync(first.Cursor, Slice(), _context);

        resumed.Refunds.Should().Be(1);
        resumed.Outcome.Should().Be("ok");
    }

    [Fact]
    public async Task ARefundsScanPageThatFails_StopsWithTheCursor_AndHoldsTheMarker()
    {
        Refund("o1", "2026-10-21T09:00:00.0000000Z", "TB-R1", "admin-r", "paymentOrderId=TBP-1;amount=100");
        _ddb.ScanAsync(Arg.Is<ScanRequest>(r => r.TableName == AuditTable), Arg.Any<CancellationToken>())
            .Returns<ScanResponse>(_ => throw new ProvisionedThroughputExceededException("slow down"));

        var counts = await Backfill().RunAsync(null, Slice(), _context);

        counts.Failed.Should().Be(1);
        counts.Cursor.Should().Be("refunds|");
        Logs.Should().Contain("PAYOUT_REF_BACKFILL_FAILED step=refunds reason=[ProvisionedThroughputExceededException]");
        MarkerStatus().Should().Be(PayoutReferenceBackfill.MarkerRetry);
    }

    // ── The escrow-cron action ──────────────────────────────────────────────

    private EscrowCronFunction Cron(PayoutReferenceBackfill? backfill)
    {
        var escrows = Substitute.For<IEscrowRepository>();
        var audit = Substitute.For<IEscrowAuditRepository>();
        var gateway = Substitute.For<ITelebirrGateway>();
        var service = new EscrowService(escrows, audit, Substitute.For<IEscrowIdempotencyRepository>(), gateway);
        return new EscrowCronFunction(service, escrows, audit, gateway) { PayoutReferences = backfill };
    }

    private async Task<APIGatewayProxyResponse> InvokeAsync(EscrowCronFunction cron, Dictionary<string, string> body)
        => await cron.FunctionHandler(new APIGatewayProxyRequest { Body = JsonSerializer.Serialize(body) }, _context);

    [Fact]
    public async Task TheAction_AnswersTheCounts()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));

        var response = await InvokeAsync(Cron(Backfill()), new() { ["action"] = "backfill_payout_references" });

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonSerializer.Deserialize<Dictionary<string, string>>(response.Body)!;
        body["action"].Should().Be("backfill_payout_references");
        body["outcome"].Should().Be("ok");
        body["written"].Should().Be("1");
        body["refunds"].Should().Be("0");
        body["changed"].Should().Be("0");
        body["conflicts"].Should().Be("0");
        body["marker"].Should().Be("done");
        body["skipped"].Should().Be("false");
        body.Should().NotContainKey("scanCursor");
        // It moves no money: never a settlement-failure line.
        Logs.Should().NotContain("ESCROW_SETTLEMENT_FAILED");
    }

    [Fact]
    public async Task TheAction_RefusesACursorItCannotRead()
    {
        var response = await InvokeAsync(Cron(Backfill()),
            new() { ["action"] = "backfill_payout_references", ["scanFrom"] = "not-a-cursor" });

        response.StatusCode.Should().Be(400);
        response.Body.Should().Contain("ESCROW_CRON_VALIDATION");
        _scans.Should().BeEmpty();
    }

    [Fact]
    public async Task TheAction_WithoutTheBackfillWired_Answers503()
    {
        var response = await InvokeAsync(Cron(null), new() { ["action"] = "backfill_payout_references" });

        response.StatusCode.Should().Be(503);
    }

    [Fact]
    public async Task TheAction_AFailureOfItsOwn_IsNeverASettlementFailure()
    {
        Escrow("escrow-a", ("farmer", "TB-001", "admin-a", "2026-10-03T10:00:00.0000000Z"));
        _ddb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ProvisionedThroughputExceededException("slow down"));
        _ddb.PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ProvisionedThroughputExceededException("slow down"));
        _ddb.TransactWriteItemsAsync(Arg.Any<TransactWriteItemsRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ProvisionedThroughputExceededException("slow down"));

        var response = await InvokeAsync(Cron(Backfill()), new() { ["action"] = "backfill_payout_references" });

        response.StatusCode.Should().Be(200, response.Body);
        JsonSerializer.Deserialize<Dictionary<string, string>>(response.Body)!["outcome"].Should().Be("partial");
        Logs.Should().NotContain("ESCROW_SETTLEMENT_FAILED");
    }
}
