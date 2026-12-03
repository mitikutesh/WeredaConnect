using System.Globalization;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;

namespace WeredaConnect.Server.Services;

/// <summary>
/// FUP-215 (escrow-protocol.md 2.14.0, 2.34.0): the one-off escrow-cron action <c>backfill_payout_references</c>.
/// Since 2.12.0 (FUP-05) every admin record of a manual payout leg writes a <c>payout-ref#{REFERENCE}</c> item in
/// escrow-idempotency, and since 2.34.0 (FUP-216) so does the FUP-02 manual refund of an unapplied payment, so one
/// Telebirr portal reference records one leg or one refund. References recorded before have no item, so a new
/// record of one of them was not refused. This action writes the missing items:
/// <list type="bullet">
/// <item>each admin-recorded 1.x leg: <c>manual{Leg}Ref</c> with <c>manual{Leg}PaidBy</c> other than
/// <c>gateway</c>, recorded at <c>manual{Leg}PaidAt</c>;</item>
/// <item>each ledger row <c>done</c> with a <c>paidBy</c> other than <c>gateway</c> (an admin), with its
/// <c>telebirrRef</c> at its <c>doneAt</c>;</item>
/// <item>each escrow-audit row <c>order_payment_refunded_manual</c>, with its <c>telebirrRef</c>, its admin and its
/// time (ref <c>unapplied-refund#{paymentOrderId}</c>, FUP-216).</item>
/// </list>
/// The item is the record path's own (<see cref="PayoutReferenceFields.BuildPut"/>: the key trimmed and upper
/// case, 400 day TTL from the record), put with <c>attribute_not_exists</c>. FUP-311: a leg's or a ledger row's item
/// goes in a transaction with a ConditionCheck that the leg still carries the reference it was read with, so a
/// correction (FUP-218) that commits after the run read the leg never leaves an item naming the leg under its old
/// reference (<see cref="ChangedToken"/>). The reverse order (the correction read no item, then this put commits,
/// then the correction) is not closed here: that needs a check in the correction's transaction (FUP-638). A refund
/// row is append-only and never corrected, so its item is a plain conditional put. An item already held by the same place is a no-op; one held by another place is never overwritten: it logs
/// <see cref="ConflictToken"/> with both places for a person. Reads the escrows table and then the escrow-audit
/// table with one filtered Scan each (no index lists recorded legs or refunds) and the ledger rows of each ledger
/// escrow with a Query. Nothing about money, a status or an amount changes. Manual only (no schedule, no deploy
/// step), bounded by a marker and safe to run again.
/// </summary>
internal sealed class PayoutReferenceBackfill
{
    public const string Action = "backfill_payout_references";

    /// <summary>
    /// The marker in escrow-idempotency (30 day TTL): <c>done</c> once a run read both tables with no failure,
    /// after which a run reads nothing; <c>retry</c> after a run with a failure, so a chain resumed with
    /// <c>scanFrom</c> cannot write <c>done</c>; <c>pending</c> once a run from the start (no <c>scanFrom</c>)
    /// began a new chain after a <c>retry</c>, so that chain can write <c>done</c> when none of its runs fails.
    /// Deleting it makes the next run read again. Its key changed in 2.34.0 (it was
    /// <c>migration:fup-215:backfill_payout_references</c>): a run that finished before read no refunds.
    /// </summary>
    public const string MarkerKey = "migration:fup-216:backfill_payout_references";
    public const string MarkerDone = "done";
    public const string MarkerRetry = "retry";
    public const string MarkerPending = "pending";

    /// <summary>The summary line of every run.</summary>
    public const string SummaryToken = "PAYOUT_REF_BACKFILL";

    /// <summary>A reference recorded on two places before its item existed: a person decides (not alarmed).</summary>
    public const string ConflictToken = "PAYOUT_REF_BACKFILL_CONFLICT";

    /// <summary>A read or write that failed; the next run tries again (not alarmed).</summary>
    public const string FailedToken = "PAYOUT_REF_BACKFILL_FAILED";

    /// <summary>A recorded leg whose record time cannot be read, so no item can be dated (bad data only).</summary>
    public const string SkippedToken = "PAYOUT_REF_BACKFILL_SKIPPED";

    /// <summary>
    /// FUP-311: the leg no longer carries the reference it was read with (a correction landed during the run), so
    /// nothing was written; the correction wrote the item of its new reference itself (not alarmed).
    /// </summary>
    public const string ChangedToken = "PAYOUT_REF_BACKFILL_CHANGED";

    /// <summary>The start of a cursor in the second table, the escrow-audit refund rows (FUP-216).</summary>
    internal const string RefundsCursorPrefix = "refunds|";

    private readonly IAmazonDynamoDB _dynamoDb;
    private readonly string _escrowsTable;
    private readonly string _referenceTable;
    private readonly string _auditTable;
    private readonly IEscrowLedgerRepository? _ledger;
    private readonly string? _ledgerTable;
    private readonly IEscrowIdempotencyRepository _markers;
    private readonly IManualPayoutClaimRepository _holders;

    /// <param name="ledger">The ledger rows of ledger escrows; null where the ledger table is not wired.</param>
    /// <param name="ledgerTable">The ledger table, for the FUP-311 ConditionCheck; required with <paramref name="ledger"/>.</param>
    public PayoutReferenceBackfill(
        IAmazonDynamoDB dynamoDb, string escrowsTable, string referenceTable, string auditTable,
        IEscrowLedgerRepository? ledger, string? ledgerTable)
    {
        _dynamoDb = dynamoDb ?? throw new ArgumentNullException(nameof(dynamoDb));
        _escrowsTable = string.IsNullOrEmpty(escrowsTable) ? throw new ArgumentNullException(nameof(escrowsTable)) : escrowsTable;
        _referenceTable = string.IsNullOrEmpty(referenceTable) ? throw new ArgumentNullException(nameof(referenceTable)) : referenceTable;
        _auditTable = string.IsNullOrEmpty(auditTable) ? throw new ArgumentNullException(nameof(auditTable)) : auditTable;
        if (ledger != null && string.IsNullOrEmpty(ledgerTable))
        {
            throw new ArgumentNullException(nameof(ledgerTable), "The ledger rows need their table for the ConditionCheck.");
        }

        _ledger = ledger;
        _ledgerTable = ledger == null ? null : ledgerTable;
        _markers = new EscrowIdempotencyRepository(dynamoDb, referenceTable);
        _holders = new ManualPayoutClaimRepository(dynamoDb, escrowsTable, null, referenceTable);
    }

    /// <summary>Rows the escrows Scan evaluates per page (before its filter).</summary>
    internal int PageSize { get; init; } = 100;

    /// <summary>Rows the escrow-audit Scan evaluates per page (before its filter): the table holds many rows per escrow.</summary>
    internal int AuditPageSize { get; init; } = 1000;

    /// <summary>
    /// One recorded leg or refund: where it is, the reference item it should have (the reference trimmed, as the
    /// record stores it) and, for a leg, the ConditionCheck that it still carries the reference as read.
    /// </summary>
    private sealed record RecordedLeg(
        string EscrowId, string Ref, string ExternalRef, string RecordedBy, string? RecordedAt, ConditionCheck? StillCarries);

    private enum LegOutcome
    {
        Written,
        Present,
        Conflict,
        Failed,
        Skipped,
        Changed
    }

    /// <summary>What one run did; <see cref="Cursor"/> is where a Scan stopped on time resumes.</summary>
    internal sealed class Counts
    {
        public int Escrows { get; set; }
        public int Legs { get; set; }
        public int LedgerRows { get; set; }
        public int Refunds { get; set; }
        public int Written { get; set; }
        public int Present { get; set; }
        public int Conflicts { get; set; }
        public int Failed { get; set; }
        public int Skipped { get; set; }
        public int Changed { get; set; }

        /// <summary>Both tables were read to their end in this run or the chain it resumes.</summary>
        public bool ScanDone { get; set; }

        public bool SkippedRun { get; set; }
        public string? Cursor { get; set; }
        public string? Marker { get; set; }

        /// <summary><c>ok</c> once both tables are read with no failure and the marker says done; else <c>partial</c>.</summary>
        public string Outcome => SkippedRun || (ScanDone && Failed == 0 && Marker == MarkerDone) ? "ok" : "partial";
    }

    /// <summary>
    /// The cursor text of an escrows key, <c>{escrowId}|{createdAt}</c>, or null. Escrow ids are server-made and
    /// never hold a <c>|</c>.
    /// </summary>
    internal static string? CursorOf(Dictionary<string, AttributeValue>? key)
        => key != null && key.TryGetValue("escrowId", out var id) && !string.IsNullOrEmpty(id.S)
           && key.TryGetValue("createdAt", out var at) && !string.IsNullOrEmpty(at.S)
            ? $"{id.S}|{at.S}"
            : null;

    /// <summary>The escrows key of a cursor, or null when the text is not one.</summary>
    internal static Dictionary<string, AttributeValue>? KeyOf(string? cursor) => PairOf(cursor, "createdAt");

    /// <summary>
    /// FUP-216: the cursor of the escrow-audit Scan, <c>refunds|</c> (its start: the escrows table is read) or
    /// <c>refunds|{escrowId}|{timestamp}</c> (the last refund row handled).
    /// </summary>
    internal static string RefundsCursorOf(Dictionary<string, AttributeValue>? key)
        => key != null && key.TryGetValue("escrowId", out var id) && !string.IsNullOrEmpty(id.S)
           && key.TryGetValue("timestamp", out var at) && !string.IsNullOrEmpty(at.S)
            ? $"{RefundsCursorPrefix}{id.S}|{at.S}"
            : RefundsCursorPrefix;

    /// <summary>A <c>scanFrom</c> this action can resume from: an escrows cursor or a refunds cursor.</summary>
    internal static bool IsCursor(string? cursor) => cursor != null
        && (cursor.StartsWith(RefundsCursorPrefix, StringComparison.Ordinal)
            ? cursor.Length == RefundsCursorPrefix.Length || PairOf(cursor[RefundsCursorPrefix.Length..], "timestamp") != null
            : KeyOf(cursor) != null);

    private static Dictionary<string, AttributeValue>? PairOf(string? cursor, string sortKey)
    {
        var bar = cursor?.IndexOf('|') ?? -1;
        if (cursor == null || bar <= 0 || bar == cursor.Length - 1 || cursor.IndexOf('|', bar + 1) >= 0)
        {
            return null;
        }

        return new Dictionary<string, AttributeValue>
        {
            ["escrowId"] = new() { S = cursor[..bar] },
            [sortKey] = new() { S = cursor[(bar + 1)..] }
        };
    }

    /// <summary>
    /// One run: the marker, then the escrows Scan from <paramref name="scanFrom"/> (a cursor of an earlier run that
    /// stopped on time) or from the start, then the escrow-audit Scan of the refund rows, until the end or the end of
    /// <paramref name="slice"/>. A refunds cursor resumes the second Scan. Never throws for a row or a page: a failure
    /// is counted, logged and left for the next run.
    /// </summary>
    public async Task<Counts> RunAsync(string? scanFrom, CronRunSlice slice, ILambdaContext context)
    {
        var counts = new Counts();
        var marker = await ReadMarkerAsync(context);
        counts.Marker = marker;
        if (marker == MarkerDone)
        {
            counts.SkippedRun = true;
            context.Logger.LogInformation($"{SummaryToken} marker=done, nothing read.");
            return counts;
        }

        if (scanFrom == null && marker == MarkerRetry)
        {
            // A run from the start after a failure begins a new chain: it and the runs resumed from its cursor
            // re-read every row the failed run left behind, so that chain may write done (a failure in it writes
            // retry again). If this write fails the marker stays retry and only this run can write done.
            marker = await WriteMarkerAsync(marker, MarkerPending, context) ?? marker;
            counts.Marker = marker;
        }

        var inRefunds = scanFrom != null && scanFrom.StartsWith(RefundsCursorPrefix, StringComparison.Ordinal);
        var escrowsDone = inRefunds || await ScanEscrowsAsync(KeyOf(scanFrom), slice, context, counts);
        if (escrowsDone)
        {
            var refundsFrom = inRefunds ? PairOf(scanFrom![RefundsCursorPrefix.Length..], "timestamp") : null;
            counts.ScanDone = await ScanRefundsAsync(refundsFrom, slice, context, counts);
        }

        if (counts.Failed > 0)
        {
            counts.Marker = await WriteMarkerAsync(marker, MarkerRetry, context) ?? marker;
        }
        else if (counts.ScanDone && (scanFrom == null || marker != MarkerRetry))
        {
            // A chain resumed with scanFrom after a run that failed somewhere cannot vouch for the rows that run
            // left behind: after a retry only a new chain (a run from the start, marker pending) writes done.
            counts.Marker = await WriteMarkerAsync(marker, MarkerDone, context) ?? marker;
        }

        context.Logger.LogInformation(
            $"{SummaryToken} escrows={counts.Escrows} legs={counts.Legs} ledgerRows={counts.LedgerRows} written={counts.Written} "
            + $"present={counts.Present} conflicts={counts.Conflicts} failed={counts.Failed} skipped={counts.Skipped} "
            + $"refunds={counts.Refunds} changed={counts.Changed} scanDone={(counts.ScanDone ? "true" : "false")} "
            + $"marker={counts.Marker ?? "none"} from={(scanFrom == null ? "start" : "scanFrom")}");
        return counts;
    }

    /// <summary>
    /// The filtered Scan of the escrows table: the rows that carry a recorded 1.x leg reference, and the ledger
    /// escrows. It reads the whole table once (read capacity for every row, matching or not: about one read unit
    /// per 8 KB, eventually consistent). Before each page and each escrow the time budget is checked; on a stop the
    /// cursor is the last escrow handled (or where this run started), so a resumed Scan neither skips nor repeats one.
    /// True when the Scan reached the end of the table.
    /// </summary>
    private async Task<bool> ScanEscrowsAsync(Dictionary<string, AttributeValue>? startKey, CronRunSlice slice, ILambdaContext context, Counts counts)
    {
        var names = new Dictionary<string, string>
        {
            ["#id"] = "escrowId",
            ["#created"] = "createdAt",
            ["#model"] = LedgerEscrowFields.SettlementModel
        };
        var projection = new List<string> { "#id", "#created", "#model" };
        var filters = new List<string>();
        var i = 0;
        foreach (var leg in ManualPayoutFields.AllLegs)
        {
            names[$"#r{i}"] = ManualPayoutFields.RefAttr(leg);
            names[$"#b{i}"] = ManualPayoutFields.PaidByAttr(leg);
            names[$"#a{i}"] = ManualPayoutFields.PaidAtAttr(leg);
            projection.AddRange(new[] { $"#r{i}", $"#b{i}", $"#a{i}" });
            filters.Add($"attribute_exists(#r{i})");
            i++;
        }

        var values = new Dictionary<string, AttributeValue>();
        if (_ledger != null)
        {
            filters.Add("#model = :ledger");
            values[":ledger"] = new AttributeValue { S = LedgerEscrowFields.ModelLedger };
        }

        var request = new ScanRequest
        {
            TableName = _escrowsTable,
            ProjectionExpression = string.Join(", ", projection),
            FilterExpression = string.Join(" OR ", filters),
            ExpressionAttributeNames = names,
            ExpressionAttributeValues = values.Count > 0 ? values : null,
            Limit = Math.Clamp(PageSize, 1, 1000)
        };

        return await ScanAsync(request, startKey, slice, context, counts, "scan", "createdAt", BackfillEscrowAsync, CursorOf);
    }

    /// <summary>
    /// FUP-216: the filtered Scan of the escrow-audit table for the FUP-02 refund rows
    /// (<c>order_payment_refunded_manual</c>). The table has no index on the action, so it reads the whole table once
    /// (eventually consistent, as the admin's unapplied queue does). Bounded and resumable like the escrows Scan. True
    /// when it reached the end of the table.
    /// </summary>
    private async Task<bool> ScanRefundsAsync(Dictionary<string, AttributeValue>? startKey, CronRunSlice slice, ILambdaContext context, Counts counts)
    {
        var request = new ScanRequest
        {
            TableName = _auditTable,
            ProjectionExpression = "#id, #ts, #tref, #actor, #meta",
            FilterExpression = "#action = :refunded",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                ["#id"] = "escrowId",
                ["#ts"] = "timestamp",
                ["#action"] = "action",
                ["#tref"] = "telebirrRef",
                ["#actor"] = "actor",
                ["#meta"] = "metadata"
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":refunded"] = new() { S = UnappliedPayments.RefundedManual }
            },
            Limit = Math.Clamp(AuditPageSize, 1, 1000)
        };

        return await ScanAsync(request, startKey, slice, context, counts, "refunds", "timestamp", BackfillRefundAsync, RefundsCursorOf);
    }

    /// <summary>
    /// One paged Scan, each matching row handed to <paramref name="handle"/>. On a stop (time, or a page that
    /// failed, logged with <paramref name="step"/>) the cursor is the last row handled, or where this Scan started.
    /// True when the table's end was reached.
    /// </summary>
    private async Task<bool> ScanAsync(
        ScanRequest request, Dictionary<string, AttributeValue>? startKey, CronRunSlice slice, ILambdaContext context,
        Counts counts, string step, string sortKey, Func<Dictionary<string, AttributeValue>, ILambdaContext, Counts, Task> handle,
        Func<Dictionary<string, AttributeValue>?, string?> cursorOf)
    {
        var position = startKey;
        while (true)
        {
            if (!slice.MayStartRow(context))
            {
                counts.Cursor = cursorOf(position);
                return false;
            }

            ScanResponse page;
            try
            {
                request.ExclusiveStartKey = position;
                page = await _dynamoDb.ScanAsync(request);
            }
            catch (Exception ex)
            {
                // The next run starts again where this one stopped (the cursor) or from the start.
                counts.Failed++;
                counts.Cursor = cursorOf(position);
                context.Logger.LogWarning($"{FailedToken} step={step} reason=[{ex.GetType().Name}]");
                return false;
            }

            foreach (var item in page.Items ?? new List<Dictionary<string, AttributeValue>>())
            {
                if (!slice.MayStartRow(context))
                {
                    counts.Cursor = cursorOf(position);
                    return false;
                }

                await handle(item, context, counts);
                position = new Dictionary<string, AttributeValue>
                {
                    ["escrowId"] = item["escrowId"],
                    [sortKey] = item[sortKey]
                };
            }

            if (page.LastEvaluatedKey is not { Count: > 0 } next)
            {
                return true;
            }

            position = next;
        }
    }

    /// <summary>One escrow from the Scan: its admin-recorded 1.x legs, then the admin-done rows of its ledger.</summary>
    private async Task BackfillEscrowAsync(Dictionary<string, AttributeValue> item, ILambdaContext context, Counts counts)
    {
        counts.Escrows++;
        var escrowId = item["escrowId"].S;
        foreach (var leg in ManualPayoutFields.AllLegs)
        {
            var reference = Str(item, ManualPayoutFields.RefAttr(leg));
            var paidBy = Str(item, ManualPayoutFields.PaidByAttr(leg));
            if (string.IsNullOrWhiteSpace(reference) || string.IsNullOrEmpty(paidBy)
                || paidBy == ManualPayoutFields.PaidByGateway)
            {
                continue;
            }

            counts.Legs++;
            Count(counts, await EnsureItemAsync(
                new RecordedLeg(escrowId, leg, reference.Trim(), paidBy, Str(item, ManualPayoutFields.PaidAtAttr(leg)),
                    LegStillCarries(escrowId, item["createdAt"].S, leg, reference)), context));
        }

        if (_ledger == null || Str(item, LedgerEscrowFields.SettlementModel) != LedgerEscrowFields.ModelLedger)
        {
            return;
        }

        List<LedgerRow> rows;
        try
        {
            rows = await _ledger.GetRowsAsync(escrowId);
        }
        catch (Exception ex)
        {
            counts.Failed++;
            context.Logger.LogWarning(
                $"{FailedToken} step=ledger escrowId={MoneyAlarmLog.LogId(escrowId)} reason=[{ex.GetType().Name}]");
            return;
        }

        foreach (var row in rows)
        {
            if (row.Status != LedgerFields.StatusDone || string.IsNullOrWhiteSpace(row.TelebirrRef)
                || string.IsNullOrEmpty(row.PaidBy) || row.PaidBy == LedgerFields.PaidByGateway)
            {
                continue;
            }

            counts.LedgerRows++;
            Count(counts, await EnsureItemAsync(
                new RecordedLeg(escrowId, row.Ref, row.TelebirrRef.Trim(), row.PaidBy, row.DoneAt ?? row.UpdatedAt,
                    LedgerRowStillCarries(escrowId, row.Ref, row.TelebirrRef)), context));
        }
    }

    /// <summary>
    /// FUP-216: one FUP-02 refund row from the escrow-audit Scan. Its item names the order's escrow key and the
    /// refunded payment, as the record writes it since 2.34.0. A row without a reference, an admin or the payment it
    /// refunded is bad data (the record writes all three): skipped and logged.
    /// </summary>
    private async Task BackfillRefundAsync(Dictionary<string, AttributeValue> item, ILambdaContext context, Counts counts)
    {
        var escrowId = item["escrowId"].S;
        var reference = Str(item, "telebirrRef");
        var actor = Str(item, "actor");
        var paymentOrderId = UnappliedPayments.RefundedPaymentOrderId(Str(item, "metadata"));
        counts.Refunds++;
        if (string.IsNullOrWhiteSpace(reference) || string.IsNullOrEmpty(actor) || paymentOrderId == null)
        {
            counts.Skipped++;
            context.Logger.LogWarning(
                $"{SkippedToken} escrowId={MoneyAlarmLog.LogId(escrowId)} ref=unapplied-refund reason=incomplete_refund_row");
            return;
        }

        Count(counts, await EnsureItemAsync(
            new RecordedLeg(escrowId, PayoutReferenceFields.UnappliedRefundRef(paymentOrderId), reference.Trim(), actor,
                Str(item, "timestamp"), StillCarries: null), context));
    }

    /// <summary>FUP-311: the 1.x leg still carries the reference exactly as the Scan read it.</summary>
    private ConditionCheck LegStillCarries(string escrowId, string createdAt, string leg, string storedRef) => new()
    {
        TableName = _escrowsTable,
        Key = new Dictionary<string, AttributeValue>
        {
            ["escrowId"] = new() { S = escrowId },
            ["createdAt"] = new() { S = createdAt }
        },
        ConditionExpression = "#legRef = :stored",
        ExpressionAttributeNames = new Dictionary<string, string> { ["#legRef"] = ManualPayoutFields.RefAttr(leg) },
        ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":stored"] = new() { S = storedRef } }
    };

    /// <summary>FUP-311: the ledger row is still done with the reference exactly as the Query read it.</summary>
    private ConditionCheck LedgerRowStillCarries(string escrowId, string reference, string storedRef) => new()
    {
        TableName = _ledgerTable,
        Key = new Dictionary<string, AttributeValue>
        {
            [LedgerFields.EscrowId] = new() { S = escrowId },
            [LedgerFields.Ref] = new() { S = reference }
        },
        ConditionExpression = "#status = :done AND #tref = :stored",
        ExpressionAttributeNames = new Dictionary<string, string>
        {
            ["#status"] = LedgerFields.Status,
            ["#tref"] = LedgerFields.TelebirrRef
        },
        ExpressionAttributeValues = new Dictionary<string, AttributeValue>
        {
            [":done"] = new() { S = LedgerFields.StatusDone },
            [":stored"] = new() { S = storedRef }
        }
    };

    private static void Count(Counts counts, LegOutcome outcome)
    {
        switch (outcome)
        {
            case LegOutcome.Written:
                counts.Written++;
                break;
            case LegOutcome.Present:
                counts.Present++;
                break;
            case LegOutcome.Conflict:
                counts.Conflicts++;
                break;
            case LegOutcome.Skipped:
                counts.Skipped++;
                break;
            case LegOutcome.Changed:
                counts.Changed++;
                break;
            default:
                counts.Failed++;
                break;
        }
    }

    /// <summary>
    /// The reference item of one recorded leg or refund, put only when its key is free and (for a leg) the leg still
    /// carries the reference. A key that is taken is read (strongly consistent): the same escrow and ref is a no-op,
    /// anything else a conflict for a person.
    /// </summary>
    private async Task<LegOutcome> EnsureItemAsync(RecordedLeg leg, ILambdaContext context)
    {
        var where = $"escrowId={MoneyAlarmLog.LogId(leg.EscrowId)} ref={LogRef(leg.Ref)}";
        if (!DateTime.TryParse(leg.RecordedAt, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out _))
        {
            context.Logger.LogWarning($"{SkippedToken} {where} reason=no_record_time");
            return LegOutcome.Skipped;
        }

        var put = PayoutReferenceFields.BuildPut(new PayoutReferenceRecord(
            _referenceTable, leg.ExternalRef, leg.EscrowId, leg.Ref, leg.RecordedBy, leg.RecordedAt!));
        try
        {
            if (leg.StillCarries == null)
            {
                await _dynamoDb.PutItemAsync(new PutItemRequest
                {
                    TableName = put.Put.TableName,
                    Item = put.Put.Item,
                    ConditionExpression = put.Put.ConditionExpression,
                    ExpressionAttributeNames = put.Put.ExpressionAttributeNames
                });
            }
            else
            {
                await _dynamoDb.TransactWriteItemsAsync(new TransactWriteItemsRequest
                {
                    TransactItems = new List<TransactWriteItem> { new() { ConditionCheck = leg.StillCarries }, put }
                });
            }

            return LegOutcome.Written;
        }
        catch (ConditionalCheckFailedException)
        {
            // Taken: by this place (a rerun, or a record since the item exists) or by another one.
        }
        catch (TransactionCanceledException ex) when (Code(ex, 0) == "ConditionalCheckFailed")
        {
            // The leg changed since it was read: a correction owns its reference items now. Nothing was written.
            context.Logger.LogWarning(
                $"{ChangedToken} {where}: the leg no longer carries the reference it was read with (corrected during the run); "
                + "nothing written (escrow-protocol.md 2.34.0).");
            return LegOutcome.Changed;
        }
        catch (TransactionCanceledException ex) when (Code(ex, 1) == "ConditionalCheckFailed")
        {
            // The leg still carries the reference and the key is taken, as for a plain put.
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning($"{FailedToken} step=put {where} reason=[{ex.GetType().Name}]");
            return LegOutcome.Failed;
        }

        PayoutReferenceHolder? holder;
        try
        {
            holder = await _holders.GetReferenceHolderAsync(leg.ExternalRef);
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning($"{FailedToken} step=read {where} reason=[{ex.GetType().Name}]");
            return LegOutcome.Failed;
        }

        if (holder == null)
        {
            // Gone between the put and the read (its TTL passed, or a correction moved it): the next run writes it.
            context.Logger.LogWarning($"{FailedToken} step=read {where} reason=item_gone");
            return LegOutcome.Failed;
        }

        if (holder.EscrowId == leg.EscrowId && holder.Ref == leg.Ref)
        {
            return LegOutcome.Present;
        }

        context.Logger.LogWarning(
            $"{ConflictToken} reference={MoneyAlarmLog.LogId(PayoutReferenceFields.Normalize(leg.ExternalRef))} "
            + $"heldBy={MoneyAlarmLog.LogId(holder.EscrowId)}/{LogRef(holder.Ref)} recordedBy={MoneyAlarmLog.LogId(holder.RecordedBy)} "
            + $"alsoOn={MoneyAlarmLog.LogId(leg.EscrowId)}/{LogRef(leg.Ref)} alsoRecordedBy={MoneyAlarmLog.LogId(leg.RecordedBy)}: "
            + "one portal reference recorded twice; a person checks the portal (escrow-protocol.md 2.14.0).");
        return LegOutcome.Conflict;
    }

    /// <summary>A transaction item's cancellation code (0 the ConditionCheck, 1 the put).</summary>
    private static string? Code(TransactionCanceledException ex, int index)
        => ex.CancellationReasons is { } reasons && reasons.Count > index ? reasons[index]?.Code : null;

    /// <summary>A 1.x leg name or a ledger ref for a log line (<c>#</c> becomes <c>:</c>, as <see cref="MoneyAlarmLog.LogId"/> drops it).</summary>
    private static string LogRef(string? reference) => MoneyAlarmLog.LogId(reference?.Replace('#', ':'));

    private async Task<string?> ReadMarkerAsync(ILambdaContext context)
    {
        try
        {
            var marker = await _markers.GetAsync(MarkerKey);
            return marker != null && marker.TryGetValue("status", out var status) ? status?.ToString() : null;
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning($"{SummaryToken} marker read failed [{ex.GetType().Name}]; running the read.");
            return null;
        }
    }

    /// <summary>Writes the marker; returns the status written, or null when the write failed (the next run reads again).</summary>
    private async Task<string?> WriteMarkerAsync(string? current, string status, ILambdaContext context)
    {
        try
        {
            if (current != null || !await _markers.StoreAsync(MarkerKey, "-", status))
            {
                await _markers.UpdateAsync(MarkerKey, status);
            }

            return status;
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning($"{SummaryToken} marker write failed [{ex.GetType().Name}].");
            return null;
        }
    }

    private static string? Str(Dictionary<string, AttributeValue> item, string name)
        => item.TryGetValue(name, out var value) ? value.S : null;
}
