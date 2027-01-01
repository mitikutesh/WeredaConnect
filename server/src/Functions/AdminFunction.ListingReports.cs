using System.Globalization;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// FUP-67: the admin queue of listing reports (listing-report-api.md 1.0.0 section 2).
///
/// - GET  /admin/listing-reports?status=open|dismissed|actioned&amp;limit=&amp;nextToken= : one page of reports
///   from the <c>StatusCreatedAtIndex</c> (open: oldest first), with what each reported listing holds now.
/// - POST /admin/listing-reports/{listingId}/review with <c>{decision, note?}</c>: decides every open report
///   of the listing (<c>dismissed</c> or <c>actioned</c>). Acting on the owner (suspend) stays on the user
///   page; this records the decision and the audit rows.
/// </summary>
public partial class AdminFunction
{
    private const int DefaultReportPage = 50;
    private const int MaxReportPage = 100;

    private IListingReportRepository? _listingReportRepo;

    /// <summary>
    /// The listing-reports table (<c>LISTING_REPORTS_TABLE</c>); null when the env is absent, and the routes
    /// answer 503. Tests set it.
    /// </summary>
    internal IListingReportRepository? ListingReportRepo
    {
        get
        {
            if (_listingReportRepo != null)
            {
                return _listingReportRepo;
            }

            var table = Environment.GetEnvironmentVariable("LISTING_REPORTS_TABLE");
            return _listingReportRepo = string.IsNullOrEmpty(table) ? null : new ListingReportRepository(_dynamoDb, table);
        }
        init => _listingReportRepo = value;
    }

    private async Task<APIGatewayProxyResponse> HandleListListingReportsAsync(
        APIGatewayProxyRequest request, ILambdaContext context)
    {
        var reports = ListingReportRepo;
        if (reports == null)
        {
            return LambdaResponse.Error(503, "ADMIN_004", "Listing reports table not configured.");
        }

        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();
        var status = queryParams.TryGetValue("status", out var s) && !string.IsNullOrEmpty(s)
            ? s
            : ListingReportRules.StatusOpen;
        if (!ListingReportRules.Statuses.Contains(status))
        {
            return LambdaResponse.Error(400, "ADMIN_005", "status must be open, dismissed or actioned.");
        }

        var limit = Math.Min(ParseLimit(queryParams, DefaultReportPage), MaxReportPage);

        Dictionary<string, AttributeValue>? startKey = null;
        if (queryParams.TryGetValue("nextToken", out var nextToken) && !string.IsNullOrEmpty(nextToken))
        {
            startKey = PaginationTokenHelper.DecodeNextToken(nextToken);
            if (startKey == null)
            {
                return LambdaResponse.Error(400, "ADMIN_005", "Invalid nextToken.");
            }
        }

        var (rows, lastKey) = await reports.ListByStatusAsync(status, limit, startKey);

        // What each reported listing holds now: one read per distinct listing on the page.
        var listings = new List<ListingReportListingDto>();
        foreach (var listing in rows
                     .Select(r => (r.ListingType, r.ListingId))
                     .Distinct())
        {
            listings.Add(await ReadReportedListingAsync(listing.ListingType, listing.ListingId, context));
        }

        var response = new ListingReportListResponse
        {
            Reports = rows.Select(ToReportDto).ToList(),
            Listings = listings,
            NextToken = lastKey == null ? null : PaginationTokenHelper.EncodeNextToken(lastKey)
        };
        return LambdaResponse.Ok(response, AppJsonContext.Default.ListingReportListResponse);
    }

    private async Task<APIGatewayProxyResponse> HandleReviewListingReportsAsync(
        string listingId, APIGatewayProxyRequest request, ILambdaContext context)
    {
        var reports = ListingReportRepo;
        if (reports == null)
        {
            return LambdaResponse.Error(503, "ADMIN_004", "Listing reports table not configured.");
        }

        if (string.IsNullOrWhiteSpace(listingId)
            || listingId.Length > ListingReportRules.MaxListingIdLength
            || listingId.Contains('#'))
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid listing id.");
        }

        ReviewListingReportsRequest? body;
        try
        {
            body = JsonSerializer.Deserialize(request.Body ?? "", AppJsonContext.Default.ReviewListingReportsRequest);
        }
        catch (JsonException)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Invalid JSON in request body.");
        }

        if (body == null)
        {
            return LambdaResponse.Error(400, "ADMIN_005", "Request body is required.");
        }

        if (body.Decision == null || !ListingReportRules.Decisions.Contains(body.Decision))
        {
            return LambdaResponse.Error(400, "ADMIN_009", "Unknown decision. Use dismissed or actioned.");
        }

        var note = string.IsNullOrWhiteSpace(body.Note) ? null : body.Note.Trim();
        if (note is { Length: > ListingReportRules.MaxReviewNoteLength })
        {
            return LambdaResponse.Error(400, "ADMIN_005",
                $"note must be at most {ListingReportRules.MaxReviewNoteLength} characters.");
        }

        // WC-281 (lite-mode.md 1.1.3 section 5): the takedown exists only in Lite and only as part of
        // an "actioned" decision.
        var takeDown = body.TakeDown == true;
        if (takeDown && (!Lite || body.Decision != ListingReportRules.StatusActioned))
        {
            return LambdaResponse.Error(400, "ADMIN_005", "takeDown is not available for this decision.", "takeDown");
        }

        var adminUserId = AuthHelper.GetUserId(request) ?? "admin";
        var now = Clock().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture);
        var listingReports = await reports.ListByListingAsync(listingId);

        // The listing goes first: when it cannot be taken down nothing is decided, and the admin tries again.
        bool? takenDown = null;
        if (takeDown)
        {
            var reported = listingReports.FirstOrDefault(
                r => r.ListingType is ListingReportRules.ListingCrop or ListingReportRules.ListingTrip);
            if (reported == null)
            {
                return LambdaResponse.Error(400, "ADMIN_005",
                    "Only a reported crop listing or trip can be taken down.", "takeDown");
            }

            var (refusal, done) = await TakeReportedListingDownAsync(
                reported.ListingType, listingId, reported.OwnerId, adminUserId, note, request);
            if (refusal != null)
            {
                return refusal;
            }

            takenDown = done;
        }

        // Every open report of the listing; a report decided by another admin meanwhile is left as it is.
        var reviewed = 0;
        foreach (var row in listingReports
                     .Where(r => r.Status == ListingReportRules.StatusOpen))
        {
            if (await reports.TryReviewAsync(row.ListingId, row.ReporterId, body.Decision, adminUserId, now, note))
            {
                reviewed++;
            }
        }

        if (reviewed > 0)
        {
            await TransactionAuditWriter.EmitAsync(
                TxAuditRepo(), context, $"listing-report-{listingId}", "listing_report", listingId,
                $"listing_report_{body.Decision}", ListingReportRules.StatusOpen, body.Decision,
                AuditContext.From(request, adminUserId, "admin"),
                metadata: note == null ? $"reports={reviewed}" : $"reports={reviewed};note={note}");
        }

        AuditLogger.LogAudit("ADMIN", "LISTING_REPORT_REVIEW",
            userId: adminUserId, correlationId: AuditLogger.GetCorrelationId(request),
            entityType: "listingReport", entityId: listingId,
            detail: takenDown == null
                ? $"{body.Decision};reports={reviewed}"
                : $"{body.Decision};reports={reviewed};takenDown={(takenDown.Value ? "true" : "false")}",
            outcome: "success");

        return LambdaResponse.Ok(new ReviewListingReportsResponse
        {
            ListingId = listingId,
            Decision = body.Decision,
            Reviewed = reviewed,
            ReviewedAt = now,
            TakenDown = takenDown
        }, AppJsonContext.Default.ReviewListingReportsResponse);
    }

    /// <summary>The transaction-audit action of an admin listing takedown (WC-281).</summary>
    internal const string ListingTakenDownAction = "listing_taken_down";

    /// <summary>The <c>cancelReason</c> of a trip an admin took down (WC-281).</summary>
    internal const string AdminTakedownCancelReason = "admin_takedown";

    /// <summary>
    /// WC-281 (lite-mode.md 1.1.3 section 5): takes a reported listing off the market the way its
    /// owner would, so every read that already hides a deleted crop or a cancelled trip (browse,
    /// detail, match, reveal, first message, request create) hides it with no rule of its own. A crop
    /// is soft-deleted (<c>status: deleted</c>, <c>deletedAt</c>); an <c>open</c> trip is cancelled
    /// (<c>cancelReason: admin_takedown</c>). Refused, with nothing written, for a crop that an order
    /// of the full app still depends on and for a trip that is booked or on the road. The audit row
    /// lands before the write, so no listing is ever taken down without one. Returns a refusal, or
    /// whether this call took the listing down (false: it was already gone or not active).
    /// </summary>
    private async Task<(APIGatewayProxyResponse? Refusal, bool TakenDown)> TakeReportedListingDownAsync(
        string listingType, string listingId, string ownerId, string adminUserId, string? note,
        APIGatewayProxyRequest request)
    {
        var isCrop = listingType == ListingReportRules.ListingCrop;
        var table = isCrop ? _cropsTable : _tripsTable;
        var audit = TxAuditRepo();
        if (string.IsNullOrEmpty(table) || audit == null || (isCrop && string.IsNullOrEmpty(_ordersTable)))
        {
            return (LambdaResponse.Error(503, "ADMIN_004", "Listing takedown is not configured."), false);
        }

        var idAttribute = isCrop ? "cropId" : "tripId";
        var read = await _dynamoDb.QueryAsync(new QueryRequest
        {
            TableName = table,
            KeyConditionExpression = "#id = :id",
            ExpressionAttributeNames = new Dictionary<string, string> { ["#id"] = idAttribute },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":id"] = new() { S = listingId } },
            ConsistentRead = true,
            Limit = 1
        });
        var item = read.Items is { Count: > 0 } items ? items[0] : null;
        if (item == null || !item.TryGetValue("createdAt", out var createdAt) || item.ContainsKey("deletedAt"))
        {
            return (null, false);
        }

        var status = item.TryGetValue("status", out var stored) ? stored.S ?? "" : "";
        if (isCrop)
        {
            if (string.Equals(status, "deleted", StringComparison.OrdinalIgnoreCase))
            {
                return (null, false);
            }

            // An order of the full app that may hold money keeps its listing, as it does for the farmer.
            var orders = await new OrderRepository(_dynamoDb, _ordersTable).QueryByListingAsync(listingId);
            if (orders.Any(o => SyncFunction.ListingHoldingOrderStatuses.Contains(o.TryGetValue("status", out var s) ? s?.ToString() ?? "" : "")
                                && LiteRequests.IsLegacyMoneyOrder(o)))
            {
                return (LambdaResponse.Error(409, "ADMIN_023",
                    "This listing has an order of the full app in progress and cannot be taken down."), false);
            }
        }
        else if (status is "matched" or "in_transit")
        {
            return (LambdaResponse.Error(409, "ADMIN_023",
                "This trip is booked or on the road and cannot be taken down."), false);
        }
        else if (status != "open")
        {
            return (null, false);
        }

        await TransactionAuditWriter.EmitRequiredAsync(
            audit, $"listing-report-{listingId}", listingType, listingId, ListingTakenDownAction,
            AuditContext.From(request, adminUserId, "admin"),
            metadata: note == null
                ? $"ownerId={ownerId};status={status}"
                : $"ownerId={ownerId};status={status};note={note}");

        var nowIso = Clock().ToString("o", CultureInfo.InvariantCulture);
        var names = new Dictionary<string, string>
        {
            ["#status"] = "status",
            ["#updated"] = "updatedAt",
            ["#v"] = "version",
            ["#deleted"] = "deletedAt"
        };
        var values = new Dictionary<string, AttributeValue>
        {
            [":now"] = new() { S = nowIso },
            [":one"] = new() { N = "1" }
        };
        string update;
        string condition;
        if (isCrop)
        {
            // The farmer's own delete (CropRepository.DeleteAsync), without the version check.
            update = "SET #deleted = :now, #status = :to, #updated = :now ADD #v :one";
            condition = "attribute_not_exists(#deleted) AND (attribute_not_exists(#status) OR #status <> :to)";
            values[":to"] = new AttributeValue { S = "deleted" };
        }
        else
        {
            update = "SET #status = :to, #cancelReason = :reason, #updated = :now ADD #v :one";
            condition = "#status = :open AND attribute_not_exists(#deleted)";
            names["#cancelReason"] = "cancelReason";
            values[":to"] = new AttributeValue { S = "cancelled" };
            values[":open"] = new AttributeValue { S = "open" };
            values[":reason"] = new AttributeValue { S = AdminTakedownCancelReason };
        }

        try
        {
            await _dynamoDb.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = table,
                Key = new Dictionary<string, AttributeValue>
                {
                    [idAttribute] = new() { S = listingId },
                    ["createdAt"] = createdAt
                },
                UpdateExpression = update,
                ConditionExpression = condition,
                ExpressionAttributeNames = names,
                ExpressionAttributeValues = values
            });
            return (null, true);
        }
        catch (ConditionalCheckFailedException)
        {
            // The owner deleted it, or the trip moved on, since the read: it is off the market or no
            // longer a plain open trip, and nothing was written here.
            return (null, false);
        }
    }

    /// <summary>
    /// The listing as it is now (crops or trips table, by partition key). Not found when the row is gone or
    /// the table is not configured; a failed read is logged and also shown as not found, so one bad listing
    /// does not hide the queue.
    /// </summary>
    private async Task<ListingReportListingDto> ReadReportedListingAsync(
        string listingType, string listingId, ILambdaContext context)
    {
        var isCrop = listingType == ListingReportRules.ListingCrop;
        var table = isCrop ? _cropsTable : _tripsTable;
        var notFound = new ListingReportListingDto { ListingId = listingId, ListingType = listingType, Found = false };

        // WC-281 (lite-mode.md section 5): a report about a user names no listing to read; the
        // report's ownerId is the user to open.
        if (listingType == ListingReportRules.ListingUser || string.IsNullOrEmpty(table))
        {
            return notFound;
        }

        Dictionary<string, AttributeValue>? item;
        try
        {
            var response = await _dynamoDb.QueryAsync(new QueryRequest
            {
                TableName = table,
                KeyConditionExpression = "#id = :id",
                ExpressionAttributeNames = new Dictionary<string, string> { ["#id"] = isCrop ? "cropId" : "tripId" },
                ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":id"] = new() { S = listingId } },
                Limit = 1
            });
            item = response.Items is { Count: > 0 } items ? items[0] : null;
        }
        catch (AmazonDynamoDBException ex)
        {
            context.Logger.LogWarning($"Reported listing read failed: [{ex.GetType().Name}]");
            return notFound;
        }

        if (item == null)
        {
            return notFound;
        }

        string? Text(string key) => item.TryGetValue(key, out var v) && !string.IsNullOrEmpty(v.S) ? v.S : null;

        return isCrop
            ? new ListingReportListingDto
            {
                ListingId = listingId,
                ListingType = listingType,
                Found = true,
                Status = Text("status"),
                OwnerName = Text("farmerName"),
                CropType = Text("cropType"),
                Description = Text("description"),
                AudioNoteRef = Text("audioNoteRef")
            }
            : new ListingReportListingDto
            {
                ListingId = listingId,
                ListingType = listingType,
                Found = true,
                Status = Text("status"),
                OwnerName = Text("truckerName"),
                FromWoreda = Text("fromWoreda"),
                ToWoreda = Text("toWoreda"),
                DepartureDate = Text("departureDate")
            };
    }

    private static ListingReportDto ToReportDto(ListingReportRow row) => new()
    {
        ListingId = row.ListingId,
        ListingType = row.ListingType,
        OwnerId = row.OwnerId,
        ReporterId = row.ReporterId,
        Reason = row.Reason,
        Status = row.Status,
        CreatedAt = row.CreatedAt,
        ReviewedAt = row.ReviewedAt,
        ReviewedBy = row.ReviewedBy,
        ReviewNote = row.ReviewNote
    };
}
