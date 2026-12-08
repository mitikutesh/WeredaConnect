using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// FUP-339 (spec E7, delivery-verification-api.md 2.31.0 P.4 "An admin's extension of T8", order-lifecycle.md 2.35.0):
/// an admin moves the drop-off deadline of an order on the road once, after the trucker reported a breakdown. The rules
/// are <see cref="DropoffExtension"/>; this file reads the order and writes one transaction: the order (version CAS,
/// the deadline index restamped by the same write) and its transaction-audit row. Admin group only, a reason of 10 to
/// 500 characters, 1 to <see cref="DropoffExtension.MaxHours"/> hours, the order version the page read.
/// </summary>
public partial class AdminFunction
{
    /// <summary>
    /// <c>POST /admin/orders/{orderId}/extend-dropoff</c> with <c>{reason, expectedVersion, hours}</c>. The order's
    /// <c>dropoffDeadlineAt</c> moves <c>hours</c> on from where it stood and <c>dropoffExtension</c> is stamped, in one
    /// transaction with the transaction-audit row <c>dropoff_deadline_extended</c> (the admin, the old and new T8, the
    /// hours and the reason), conditioned on the version, the status, the pending judgement and the deadline as read, no
    /// extension and no drop-off check-in stored. The repository derives the order's next deadline from the row as
    /// written, so the order cron judges it at the new T8. No money, delivery or reputation moves. The same request
    /// again answers <c>alreadyApplied</c> and writes nothing.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleDropoffExtensionAsync(
        string orderId, APIGatewayProxyRequest request, ILambdaContext context)
    {
        // It moves the judgement of a delivery behind money: the admin pool's admin group only, as the re-opens.
        if (!AdminAuthHelper.IsInAdminGroup(request))
        {
            return AdminAuthHelper.Forbidden();
        }

        if (string.IsNullOrEmpty(_ordersTable) || string.IsNullOrEmpty(_transactionAuditTable))
        {
            context.Logger.LogError("Drop-off extension is not configured (ORDERS_TABLE or TRANSACTION_AUDIT_TABLE missing).");
            return LambdaResponse.Error(503, "ADMIN_004", "Order tables not configured.");
        }

        DropoffExtensionRequest? body;
        try
        {
            body = JsonSerializer.Deserialize(request.Body ?? "", AppJsonContext.Default.DropoffExtensionRequest);
        }
        catch (JsonException)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid JSON in request body.");
        }

        if (body == null)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Request body is required.");
        }

        if (ExtensionRequestProblem(body) is { } invalid)
        {
            return invalid;
        }

        var reason = body.Reason!.Trim();
        var expectedVersion = body.ExpectedVersion!.Value;
        var hours = body.Hours!.Value;
        var adminUserId = AuthHelper.GetUserId(request) ?? "admin";
        var correlationId = AuditLogger.GetCorrelationId(request);

        var orders = new OrderRepository(_dynamoDb, _ordersTable);
        var order = await orders.GetByIdAsync(orderId, consistentRead: true);
        if (order == null)
        {
            return LambdaResponse.Error(404, "ADMIN_012", "Transaction not found.");
        }

        if (DropoffExtension.IsReplay(order, expectedVersion, hours))
        {
            LogExtension(adminUserId, correlationId, orderId, "replay", null);
            return ExtensionOk(orderId, order, alreadyApplied: true, "This extension was already applied.");
        }

        if (GetInt(order, "version") != expectedVersion)
        {
            LogExtension(adminUserId, correlationId, orderId, "failure", DropoffExtension.ChangedCode);
            return LambdaResponse.Error(409, DropoffExtension.ChangedCode,
                "The order changed since the page read it; nothing was written. Reload and check.");
        }

        var now = Clock();
        if (DropoffExtension.RefusalOf(order, now, DropoffJudgementOn) is { } refusal)
        {
            LogExtension(adminUserId, correlationId, orderId, "failure", DropoffExtension.NotAllowedCode);
            return LambdaResponse.Error(409, DropoffExtension.NotAllowedCode, refusal);
        }

        var status = GetString(order, "status");
        var fromDeadline = GetString(order, DropoffJudgement.DeadlineField);
        var toDeadline = OrderCommitment.Iso(DropoffExtension.ExtendedDeadline(DropoffJudgement.DeadlineOf(order)!.Value, hours));
        var nowIso = OrderCommitment.Iso(now);

        var set = new Dictionary<string, object>
        {
            { DropoffJudgement.DeadlineField, toDeadline },
            { DropoffExtension.Field, DropoffExtension.Stamp(nowIso, hours, fromDeadline, toDeadline, expectedVersion) }
        };
        var expected = new Dictionary<string, string>
        {
            { "status", status },
            { DropoffJudgement.Field, DropoffJudgement.Outcome.Pending },
            { DropoffJudgement.DeadlineField, fromDeadline }
        };
        // Once only; and a drop-off check-in landing after the read (it moves no version) ends T8, so the write refuses.
        var absent = new List<string> { DropoffExtension.Field, DropoffJudgement.CheckInField };

        var auditContext = AuditContext.From(request, adminUserId, "admin");
        var audit = TransactionAuditWriter.BuildOnceEntry(
            orderId, "order", orderId, DropoffExtension.AuditAction, status, status, auditContext, nowIso,
            metadata: $"from={fromDeadline};to={toDeadline};hours={hours};reason={reason}");
        var linked = new List<TransactWriteItem>
        {
            new()
            {
                Put = new Put
                {
                    TableName = _transactionAuditTable,
                    Item = audit.Where(kv => kv.Value != null)
                        .ToDictionary(kv => kv.Key, kv => DynamoDbHelper.ToAttributeValue(kv.Value)),
                    // Append-only: the row lands with the extension or not at all.
                    ConditionExpression = "attribute_not_exists(transactionId)"
                }
            }
        };

        var write = await orders.TryUpdateGuardedAsync(orderId, set, Array.Empty<string>(), expectedVersion, expected, absent, linked);
        switch (write.Outcome)
        {
            case OrderLinkedWriteOutcome.Written:
                break;
            case OrderLinkedWriteOutcome.OrderNotFound:
                return LambdaResponse.Error(404, "ADMIN_012", "Transaction not found.");
            default:
                // A replay that landed in between answers as one; anything else changed under the write.
                var fresh = await orders.GetByIdAsync(orderId, consistentRead: true);
                if (fresh != null && DropoffExtension.IsReplay(fresh, expectedVersion, hours))
                {
                    LogExtension(adminUserId, correlationId, orderId, "replay", null);
                    return ExtensionOk(orderId, fresh, alreadyApplied: true, "This extension was already applied.");
                }

                LogExtension(adminUserId, correlationId, orderId, "failure", DropoffExtension.ChangedCode);
                return LambdaResponse.Error(409, DropoffExtension.ChangedCode,
                    "The order changed since the page read it (a check-in at the drop-off, or another write); nothing was written. Reload and check.");
        }

        context.Logger.LogInformation(
            $"{DropoffExtension.LogToken} orderId={MoneyAlarmLog.LogId(orderId)} hours={hours} to={toDeadline}");
        LogExtension(adminUserId, correlationId, orderId, "success", null);
        return ExtensionOk(orderId, write.Order!, alreadyApplied: false,
            $"The drop-off deadline is now {toDeadline}. The delivery is judged then if the trucker has not checked in.");
    }

    /// <summary>400 <c>DROPOFF_EXTEND_INVALID</c> naming the first field that is missing or out of range, or null.</summary>
    private static APIGatewayProxyResponse? ExtensionRequestProblem(DropoffExtensionRequest body)
    {
        var reason = (body.Reason ?? "").Trim();
        if (reason.Length is < DropoffExtension.ReasonMinLength or > DropoffExtension.ReasonMaxLength)
        {
            return LambdaResponse.Error(400, DropoffExtension.InvalidCode,
                "reason is required: 10 to 500 characters saying what the trucker reported.", "reason");
        }

        if (body.ExpectedVersion is not > 0)
        {
            return LambdaResponse.Error(400, DropoffExtension.InvalidCode,
                "expectedVersion is required: the order version the page read.", "expectedVersion");
        }

        return body.Hours is >= DropoffExtension.MinHours and <= DropoffExtension.MaxHours
            ? null
            : LambdaResponse.Error(400, DropoffExtension.InvalidCode,
                $"hours is required: 1 to {DropoffExtension.MaxHours} hours added to the drop-off deadline.", "hours");
    }

    private static APIGatewayProxyResponse ExtensionOk(string orderId, Dictionary<string, object> order, bool alreadyApplied, string message)
        => LambdaResponse.Ok(new DropoffExtensionResponse
        {
            OrderId = orderId,
            Status = GetStringOrNull(order, "status"),
            DropoffDeadlineAt = GetStringOrNull(order, DropoffJudgement.DeadlineField),
            Extension = DropoffExtension.ViewOf(order),
            Version = GetInt(order, "version"),
            AlreadyApplied = alreadyApplied,
            Message = message
        }, AppJsonContext.Default.DropoffExtensionResponse);

    /// <summary>The structured audit log line of every answer; the reason goes only to the transaction-audit row.</summary>
    private static void LogExtension(string adminUserId, string? correlationId, string orderId, string outcome, string? errorCode)
        => AuditLogger.LogAudit("ADMIN", "DROPOFF_EXTEND",
            userId: adminUserId, correlationId: correlationId,
            entityType: "order", entityId: orderId, outcome: outcome, errorCode: errorCode);
}
