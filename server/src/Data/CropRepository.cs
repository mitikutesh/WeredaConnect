using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Data;

/// <summary>
/// DynamoDB crop listing repository using low-level API for AOT compatibility.
/// Manual marshalling — no Document Model or reflection.
/// Version-based optimistic concurrency for sync conflict detection.
///
/// Table schema (Crops):
///   PK: cropId (STRING)
///   SK: createdAt (STRING)
///   GSI FarmerIdCreatedAtIndex: farmerId + createdAt
///   GSI StatusCreatedAtIndex: status + createdAt
///   GSI CropTypeCreatedAtIndex: cropType + createdAt
/// </summary>
public sealed class CropRepository : ICropRepository
{
    /// <summary>ESC-01: tries for the funding stock decrement before it reports Failed.</summary>
    private const int DecrementAttempts = 4;

    private readonly IAmazonDynamoDB _dynamoDb;
    private readonly string _tableName;

    public CropRepository(IAmazonDynamoDB dynamoDb, string tableName)
    {
        _dynamoDb = dynamoDb ?? throw new ArgumentNullException(nameof(dynamoDb));
        _tableName = tableName ?? throw new ArgumentNullException(nameof(tableName));
    }

    /// <inheritdoc />
    public async Task<AuthResult<Dictionary<string, object>>> CreateAsync(
        string cropId,
        Dictionary<string, object> data)
    {
        var now = DateTime.UtcNow.ToString("o");

        var item = new Dictionary<string, AttributeValue>
        {
            { "cropId", new AttributeValue { S = cropId } },
            { "createdAt", new AttributeValue { S = now } },
            { "updatedAt", new AttributeValue { S = now } },
            { "version", new AttributeValue { N = "1" } }
        };

        // Copy data fields into the item
        foreach (var kvp in data)
        {
            if (kvp.Key is "cropId" or "version" or "createdAt" or "updatedAt")
            {
                continue;
            }

            item[kvp.Key] = ToAttributeValue(kvp.Value);
        }

        var request = new PutItemRequest
        {
            TableName = _tableName,
            Item = item,
            ConditionExpression = "attribute_not_exists(cropId)"
        };

        try
        {
            if (await DynamoDbHelper.PartitionExistsAsync(_dynamoDb, _tableName, "cropId", cropId))
            {
                throw new ConditionalCheckFailedException("Crop listing already exists.");
            }

            await _dynamoDb.PutItemAsync(request);

            var result = FromItem(item);
            return AuthResult<Dictionary<string, object>>.Success(result);
        }
        catch (ConditionalCheckFailedException)
        {
            return AuthResult<Dictionary<string, object>>.Failure(
                409, "SYNC_CONFLICT", "Crop listing already exists.", "cropId");
        }
    }

    private const string DeletedStatus = "deleted";
    private const string SoldStatus = "sold";

    /// <summary>
    /// FUP-152: the error code of an <see cref="UpdateAsync"/> refused because the listing is
    /// deleted, and (FUP-494) of a <see cref="DeleteAsync"/> refused for the same reason. Nothing
    /// was written and the version did not move.
    /// </summary>
    public const string AlreadyDeletedCode = "CROP_ALREADY_DELETED";

    /// <summary>
    /// FUP-495: the error code of an <see cref="UpdateAsync"/> refused because the listing is
    /// sold. Nothing was written and the version did not move.
    /// </summary>
    public const string SoldCode = "CROP_SOLD";

    /// <summary>
    /// FUP-132: a listing is deleted when it carries <c>deletedAt</c> or its status is
    /// <c>deleted</c>. Rows deleted by an update before the stamp was written have only the status.
    /// </summary>
    public static bool IsDeleted(IReadOnlyDictionary<string, object> crop)
        => (crop.TryGetValue("deletedAt", out var deletedAt) && !string.IsNullOrEmpty(deletedAt?.ToString()))
           || (crop.TryGetValue("status", out var status)
               && string.Equals(status?.ToString(), DeletedStatus, StringComparison.OrdinalIgnoreCase));

    /// <summary>
    /// FUP-495: a listing is sold when its status is <c>sold</c>. Sold is terminal: no transition
    /// leaves it and a stock restore does not reopen it.
    /// </summary>
    public static bool IsSold(IReadOnlyDictionary<string, object> crop)
        => crop.TryGetValue("status", out var status)
           && string.Equals(status?.ToString(), SoldStatus, StringComparison.OrdinalIgnoreCase);

    /// <inheritdoc />
    public async Task<AuthResult<Dictionary<string, object>>> UpdateAsync(
        string cropId,
        Dictionary<string, object> data,
        int expectedVersion)
    {
        // First, get the current item to know its sort key
        var existing = await GetItemAsync(cropId);
        if (existing == null)
        {
            return AuthResult<Dictionary<string, object>>.Failure(
                404, "SYNC_VALIDATION", "Crop listing not found.", "cropId");
        }

        var createdAt = existing["createdAt"].S;
        var now = DateTime.UtcNow.ToString("o");
        var newVersion = expectedVersion + 1;

        // Build update expression from data fields
        var updateParts = new List<string> { "#updated = :updated", "#v = :newVersion" };
        var attrNames = new Dictionary<string, string>
        {
            { "#updated", "updatedAt" },
            { "#v", "version" },
            { "#deleted", "deletedAt" },
            { "#st", "status" }
        };
        var attrValues = new Dictionary<string, AttributeValue>
        {
            { ":updated", new AttributeValue { S = now } },
            { ":newVersion", new AttributeValue { N = newVersion.ToString() } },
            { ":expectedVersion", new AttributeValue { N = expectedVersion.ToString() } },
            { ":deletedStatus", new AttributeValue { S = DeletedStatus } },
            { ":soldStatus", new AttributeValue { S = SoldStatus } }
        };

        var i = 0;
        foreach (var kvp in data)
        {
            if (kvp.Key is "cropId" or "version" or "createdAt" or "updatedAt")
            {
                continue;
            }

            var nameAlias = $"#f{i}";
            var valueAlias = $":f{i}";
            attrNames[nameAlias] = kvp.Key;
            attrValues[valueAlias] = ToAttributeValue(kvp.Value);
            updateParts.Add($"{nameAlias} = {valueAlias}");
            i++;
        }

        // FUP-132: an update to 'deleted' is a delete, so it carries the stamp DeleteAsync
        // writes. Every list filters on deletedAt; without it the row stayed in the farmer's list.
        if (data.TryGetValue("status", out var newStatus)
            && string.Equals(newStatus?.ToString(), DeletedStatus, StringComparison.Ordinal))
        {
            updateParts.Add("#deleted = if_not_exists(#deleted, :updated)");
        }

        var request = new UpdateItemRequest
        {
            TableName = _tableName,
            Key = new Dictionary<string, AttributeValue>
            {
                { "cropId", new AttributeValue { S = cropId } },
                { "createdAt", new AttributeValue { S = createdAt } }
            },
            UpdateExpression = "SET " + string.Join(", ", updateParts),
            // FUP-152: never onto a deleted listing (IsDeleted: the stamp or the status), checked in
            // the write itself, so a delete that lands after the caller's read still wins. The status
            // test is exact while IsDeleted ignores case: every writer stores "deleted" in lower case,
            // and the stamp, which every delete writes, is checked first. FUP-495: nor onto a sold
            // listing, so a "mark sold" that lands after the caller's read wins too. That test is exact
            // as well: only the /sync transition table writes "sold", in lower case. The stock writes
            // of the order flow (TryDecrementStockAsync, RestoreStockAsync) have their own conditions.
            ConditionExpression = "#v = :expectedVersion AND attribute_not_exists(#deleted)"
                + " AND (attribute_not_exists(#st) OR (#st <> :deletedStatus AND #st <> :soldStatus))",
            ExpressionAttributeNames = attrNames,
            ExpressionAttributeValues = attrValues,
            ReturnValues = ReturnValue.ALL_NEW,
            ReturnValuesOnConditionCheckFailure = ReturnValuesOnConditionCheckFailure.ALL_OLD
        };

        try
        {
            var response = await _dynamoDb.UpdateItemAsync(request);
            var result = FromItem(response.Attributes);
            return AuthResult<Dictionary<string, object>>.Success(result);
        }
        catch (ConditionalCheckFailedException ex)
        {
            // The row the condition saw; the read above when DynamoDB does not return it.
            var stored = ex.Item is { Count: > 0 } ? ex.Item : existing;
            var storedRow = FromItem(stored);
            if (IsDeleted(storedRow))
            {
                return AuthResult<Dictionary<string, object>>.Failure(
                    409, AlreadyDeletedCode, "The listing is already deleted.", "status");
            }

            if (IsSold(storedRow))
            {
                return AuthResult<Dictionary<string, object>>.Failure(
                    409, SoldCode, "The listing is sold.", "status");
            }

            return AuthResult<Dictionary<string, object>>.Failure(
                new AuthResultError
                {
                    HttpStatus = 409,
                    Code = "SYNC_CONFLICT",
                    Message = $"Version conflict: server has version {existing["version"].N}, client expected {expectedVersion}."
                });
        }
    }

    /// <inheritdoc />
    public async Task<AuthResult<Dictionary<string, object>>> DeleteAsync(
        string cropId,
        int expectedVersion)
    {
        var existing = await GetItemAsync(cropId);
        if (existing == null)
        {
            return AuthResult<Dictionary<string, object>>.Failure(
                404, "SYNC_VALIDATION", "Crop listing not found.", "cropId");
        }

        var createdAt = existing["createdAt"].S;
        var now = DateTime.UtcNow.ToString("o");
        var newVersion = expectedVersion + 1;

        // Soft delete: set deletedAt timestamp and status to deleted
        var request = new UpdateItemRequest
        {
            TableName = _tableName,
            Key = new Dictionary<string, AttributeValue>
            {
                { "cropId", new AttributeValue { S = cropId } },
                { "createdAt", new AttributeValue { S = createdAt } }
            },
            UpdateExpression = "SET #deleted = :deleted, #status = :status, #updated = :updated, #v = :newVersion",
            // FUP-494: never onto a listing already deleted (IsDeleted: the stamp or the status),
            // checked in the write itself as UpdateAsync does, so the first delete's deletedAt and
            // version stay and a delete that lands after the caller's read still wins.
            ConditionExpression = "#v = :expectedVersion AND attribute_not_exists(#deleted)"
                + " AND (attribute_not_exists(#status) OR #status <> :status)",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                { "#deleted", "deletedAt" },
                { "#status", "status" },
                { "#updated", "updatedAt" },
                { "#v", "version" }
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":deleted", new AttributeValue { S = now } },
                { ":status", new AttributeValue { S = "deleted" } },
                { ":updated", new AttributeValue { S = now } },
                { ":newVersion", new AttributeValue { N = newVersion.ToString() } },
                { ":expectedVersion", new AttributeValue { N = expectedVersion.ToString() } }
            },
            ReturnValues = ReturnValue.ALL_NEW,
            ReturnValuesOnConditionCheckFailure = ReturnValuesOnConditionCheckFailure.ALL_OLD
        };

        try
        {
            var response = await _dynamoDb.UpdateItemAsync(request);
            var result = FromItem(response.Attributes);
            return AuthResult<Dictionary<string, object>>.Success(result);
        }
        catch (ConditionalCheckFailedException ex)
        {
            // The row the condition saw; the read above when DynamoDB does not return it.
            var stored = ex.Item is { Count: > 0 } ? ex.Item : existing;
            if (IsDeleted(FromItem(stored)))
            {
                return AuthResult<Dictionary<string, object>>.Failure(
                    409, AlreadyDeletedCode, "The listing is already deleted.", "status");
            }

            return AuthResult<Dictionary<string, object>>.Failure(
                409, "SYNC_CONFLICT", "Version conflict on delete.", "version");
        }
    }

    /// <inheritdoc />
    public async Task<Dictionary<string, object>?> GetByIdAsync(string cropId)
    {
        var item = await GetItemAsync(cropId);
        return item != null ? FromItem(item) : null;
    }

    /// <inheritdoc />
    public async Task<Dictionary<string, object>?> GetByIdConsistentAsync(string cropId)
    {
        var item = await GetItemAsync(cropId, consistentRead: true);
        return item != null ? FromItem(item) : null;
    }

    /// <summary>
    /// Query for an item by cropId (partition key). Since sort key is createdAt,
    /// we query with limit 1 to get the single matching item.
    /// </summary>
    private async Task<Dictionary<string, AttributeValue>?> GetItemAsync(string cropId, bool consistentRead = false)
    {
        var request = new QueryRequest
        {
            TableName = _tableName,
            KeyConditionExpression = "cropId = :id",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":id", new AttributeValue { S = cropId } }
            },
            Limit = 1,
            ConsistentRead = consistentRead
        };

        var response = await _dynamoDb.QueryAsync(request);
        return response.Items.Count > 0 ? response.Items[0] : null;
    }

    /// <summary>
    /// Convert an object value to a DynamoDB AttributeValue.
    /// Delegates to <see cref="DynamoDbHelper.ToAttributeValue"/>.
    /// </summary>
    internal static AttributeValue ToAttributeValue(object value)
        => DynamoDbHelper.ToAttributeValue(value);

    /// <summary>
    /// Convert a DynamoDB item to a plain dictionary.
    /// Delegates to <see cref="DynamoDbHelper.FromItem"/>.
    /// </summary>
    internal static Dictionary<string, object> FromItem(Dictionary<string, AttributeValue> item)
        => DynamoDbHelper.FromItem(item);

    /// <summary>
    /// Convert a DynamoDB List attribute to a plain list.
    /// Delegates to <see cref="DynamoDbHelper.FromList"/>.
    /// </summary>
    internal static List<object> FromList(List<AttributeValue> list)
        => DynamoDbHelper.FromList(list);

    /// <summary>
    /// SIM-13: give a listing back the stock a funded order took, when that order is
    /// rejected, cancelled or refunded. Idempotent per order (the listing keeps the set
    /// of order ids already restored in <c>stockRestoredFor</c>) and race-safe (version
    /// CAS with a bounded retry): two concurrent restores for different orders both
    /// land, a repeat for the same order is a no-op. A listing that went
    /// <c>reserved</c> when it hit zero comes back as <c>available</c>; other statuses
    /// (sold, deleted) are left alone. Returns true only when this call added stock.
    /// </summary>
    public async Task<bool> TryRestoreStockAsync(string cropId, string orderId, double quintals)
        => await RestoreStockAsync(cropId, orderId, quintals) == StockRestoreResult.Restored;

    /// <inheritdoc />
    public async Task<StockRestoreResult> RestoreStockAsync(string cropId, string orderId, double quintals)
    {
        if (!(quintals > 0) || double.IsInfinity(quintals))
        {
            return StockRestoreResult.Failed;
        }

        // ESC-18: the exact amount the funding took (StockUnits), added back without rounding.
        var amount = StockUnits(quintals);

        for (var attempt = 0; attempt < 3; attempt++)
        {
            var existing = await GetItemAsync(cropId);
            if (existing == null)
            {
                return StockRestoreResult.ListingNotFound;
            }

            if (existing.TryGetValue("stockRestoredFor", out var restored)
                && restored.SS != null
                && restored.SS.Contains(orderId))
            {
                return StockRestoreResult.AlreadyRestored;
            }

            // ESC-18: an order whose funding was refused for lack of stock took nothing, so it has
            // nothing to give back (unless a later funding attempt for it did take stock).
            if (HasOrder(existing, StockRefusedForAttribute, orderId)
                && !HasOrder(existing, StockDecrementedForAttribute, orderId))
            {
                return StockRestoreResult.AlreadyRestored;
            }

            var current = ReadStock(existing);
            var version = existing.TryGetValue("version", out var v)
                && int.TryParse(v.N, out var parsedVersion) ? parsedVersion : 1;
            var status = existing.TryGetValue("status", out var s) ? s.S : null;
            var newQuantity = current + amount;

            var attrNames = new Dictionary<string, string>
            {
                { "#q", "quantity" }, { "#v", "version" }, { "#updated", "updatedAt" },
                { "#restored", "stockRestoredFor" },
                { "#refused", StockRefusedForAttribute }, { "#decremented", StockDecrementedForAttribute }
            };
            var attrValues = new Dictionary<string, AttributeValue>
            {
                { ":q", new AttributeValue { N = FormatStock(newQuantity) } },
                { ":newVersion", new AttributeValue { N = (version + 1).ToString() } },
                { ":expectedVersion", new AttributeValue { N = version.ToString() } },
                { ":updated", new AttributeValue { S = DateTime.UtcNow.ToString("o") } },
                { ":orderIdSet", new AttributeValue { SS = new List<string> { orderId } } },
                { ":orderId", new AttributeValue { S = orderId } }
            };
            var setExpression = "SET #q = :q, #v = :newVersion, #updated = :updated";
            if (status == "reserved")
            {
                attrNames["#status"] = "status";
                attrValues[":available"] = new AttributeValue { S = "available" };
                setExpression += ", #status = :available";
            }

            var request = new UpdateItemRequest
            {
                TableName = _tableName,
                Key = new Dictionary<string, AttributeValue>
                {
                    { "cropId", new AttributeValue { S = cropId } },
                    { "createdAt", new AttributeValue { S = existing["createdAt"].S } }
                },
                UpdateExpression = setExpression + " ADD #restored :orderIdSet",
                // ESC-18: the refusal of a funding does not move the version, so the write itself
                // also requires that this order was not refused (or did take stock later).
                ConditionExpression = "#v = :expectedVersion AND (attribute_not_exists(#restored) OR NOT contains(#restored, :orderId))"
                    + " AND (attribute_not_exists(#refused) OR NOT contains(#refused, :orderId) OR contains(#decremented, :orderId))",
                ExpressionAttributeNames = attrNames,
                ExpressionAttributeValues = attrValues
            };

            try
            {
                await _dynamoDb.UpdateItemAsync(request);
                return StockRestoreResult.Restored;
            }
            catch (ConditionalCheckFailedException)
            {
                // The version moved (another funding or restore landed) or this order was
                // restored concurrently: re-read and decide again.
            }
        }

        return StockRestoreResult.Failed;
    }

    /// <inheritdoc />
    public async Task<StockDecrementResult> TryDecrementStockAsync(string cropId, string orderId, double quintals)
    {
        if (!(quintals > 0) || double.IsInfinity(quintals))
        {
            return StockDecrementResult.Failed;
        }

        // ESC-18: compared and written as exact decimals, never rounded to whole kilograms: 1.00
        // quintal covers a 33.6 kg order and then a 66.4 kg one, and 0.30 quintals covers 30 kg.
        var need = StockUnits(quintals);

        for (var attempt = 0; attempt < DecrementAttempts; attempt++)
        {
            if (attempt > 0)
            {
                // Concurrent fundings of one listing: back off a little, with jitter, before
                // re-reading, so retries do not collide again immediately.
                await Task.Delay(Random.Shared.Next(25, 75) * attempt);
            }

            // Strongly consistent: the version and the order set must be current, or the CAS
            // keeps failing on a stale copy.
            var existing = await GetItemAsync(cropId, consistentRead: true);
            if (existing == null)
            {
                return StockDecrementResult.ListingNotFound;
            }

            if (HasOrder(existing, StockDecrementedForAttribute, orderId))
            {
                return StockDecrementResult.AlreadyApplied;
            }

            existing.TryGetValue("quantity", out var q);
            var current = ReadStock(existing);
            var version = existing.TryGetValue("version", out var v)
                && int.TryParse(v.N, out var parsedVersion) ? parsedVersion : 1;

            if (current < need)
            {
                // ESC-18: this funding lost the stock (another order took it first, or there never
                // was enough). Nothing is taken. The refusal is recorded against the version just
                // read, so it is never decided on a stale copy, and a later restore for this order
                // gives nothing back.
                if (await TryRecordRefusalAsync(cropId, existing["createdAt"].S, orderId, version))
                {
                    return StockDecrementResult.InsufficientStock;
                }

                continue;
            }

            var newQuantity = current - need;

            var attrNames = new Dictionary<string, string>
            {
                { "#q", "quantity" }, { "#v", "version" }, { "#updated", "updatedAt" },
                { "#decremented", StockDecrementedForAttribute }
            };
            var attrValues = new Dictionary<string, AttributeValue>
            {
                { ":q", new AttributeValue { N = FormatStock(newQuantity) } },
                { ":newVersion", new AttributeValue { N = (version + 1).ToString() } },
                { ":expectedVersion", new AttributeValue { N = version.ToString() } },
                { ":updated", new AttributeValue { S = DateTime.UtcNow.ToString("o") } },
                { ":orderIdSet", new AttributeValue { SS = new List<string> { orderId } } },
                { ":orderId", new AttributeValue { S = orderId } }
            };
            var setExpression = "SET #q = :q, #v = :newVersion, #updated = :updated";
            if (newQuantity <= 0)
            {
                // Same rule as the funding decrement always had: a listing sold out by
                // funded orders leaves the market.
                attrNames["#status"] = "status";
                attrValues[":reserved"] = new AttributeValue { S = "reserved" };
                setExpression += ", #status = :reserved";
            }

            // ESC-18: the write itself requires the stock (quantity >= q) next to the version, so
            // no write can take more than the listing holds. A listing whose quantity is still the
            // old string form relies on the version alone (a number compared with a string fails).
            var condition = "#v = :expectedVersion AND (attribute_not_exists(#decremented) OR NOT contains(#decremented, :orderId))";
            if (q?.N != null)
            {
                attrValues[":need"] = new AttributeValue { N = FormatStock(need) };
                condition += " AND #q >= :need";
            }

            var request = new UpdateItemRequest
            {
                TableName = _tableName,
                Key = new Dictionary<string, AttributeValue>
                {
                    { "cropId", new AttributeValue { S = cropId } },
                    { "createdAt", new AttributeValue { S = existing["createdAt"].S } }
                },
                UpdateExpression = setExpression + " ADD #decremented :orderIdSet",
                ConditionExpression = condition,
                ExpressionAttributeNames = attrNames,
                ExpressionAttributeValues = attrValues
            };

            try
            {
                await _dynamoDb.UpdateItemAsync(request);
                return StockDecrementResult.Decremented;
            }
            catch (ConditionalCheckFailedException)
            {
                // Another write moved the version (often another funding taking stock), or this
                // order's decrement landed concurrently: re-read and decide again.
            }
        }

        return StockDecrementResult.Failed;
    }

    /// <summary>The listing's set of orders whose funding took stock (ESC-01).</summary>
    internal const string StockDecrementedForAttribute = "stockDecrementedFor";

    /// <summary>
    /// ESC-18: the listing's set of orders whose funding found too little stock and took none. A
    /// restore for such an order gives nothing back (<see cref="RestoreStockAsync"/>).
    /// </summary>
    internal const string StockRefusedForAttribute = "stockRefusedFor";

    private static bool HasOrder(Dictionary<string, AttributeValue> item, string attribute, string orderId)
        => item.TryGetValue(attribute, out var set) && set.SS != null && set.SS.Contains(orderId);

    /// <summary>
    /// ESC-18: an order's quintals as an exact decimal. Orders are kilograms with up to 2 decimals,
    /// so quintals have up to 4; the double they travel in is read back at 6 decimals, which drops
    /// only binary noise. Decrement and restore use the same value, so they stay symmetric.
    /// </summary>
    internal static decimal StockUnits(double quintals) => Math.Round((decimal)quintals, 6);

    /// <summary>
    /// ESC-18: listing stock as written to the table, exact and culture-free, never rounded: at
    /// least 2 decimals for reading (<c>55.00</c>), more when the stock has them (<c>0.664</c>).
    /// </summary>
    internal static string FormatStock(decimal quintals)
        => quintals.ToString("0.00##########################", System.Globalization.CultureInfo.InvariantCulture);

    /// <summary>The listing's stock as stored (number, or the old string form); 0 when missing or unreadable.</summary>
    private static decimal ReadStock(Dictionary<string, AttributeValue> item)
        => item.TryGetValue("quantity", out var q)
           && decimal.TryParse(q.N ?? q.S, System.Globalization.NumberStyles.Float,
               System.Globalization.CultureInfo.InvariantCulture, out var stock)
            ? stock
            : 0m;

    /// <summary>
    /// ESC-18: add <paramref name="orderId"/> to <see cref="StockRefusedForAttribute"/> while the
    /// listing is still at <paramref name="version"/> and the order has taken no stock. The version
    /// is not bumped and nothing else changes, so concurrent fundings are not disturbed and the
    /// farmer's copy stays current. False when the listing moved: the caller reads it again.
    /// </summary>
    private async Task<bool> TryRecordRefusalAsync(string cropId, string createdAt, string orderId, int version)
    {
        var request = new UpdateItemRequest
        {
            TableName = _tableName,
            Key = new Dictionary<string, AttributeValue>
            {
                { "cropId", new AttributeValue { S = cropId } },
                { "createdAt", new AttributeValue { S = createdAt } }
            },
            UpdateExpression = "ADD #refused :orderIdSet",
            ConditionExpression = "#v = :expectedVersion AND (attribute_not_exists(#decremented) OR NOT contains(#decremented, :orderId))",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                { "#v", "version" }, { "#refused", StockRefusedForAttribute }, { "#decremented", StockDecrementedForAttribute }
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":expectedVersion", new AttributeValue { N = version.ToString() } },
                { ":orderIdSet", new AttributeValue { SS = new List<string> { orderId } } },
                { ":orderId", new AttributeValue { S = orderId } }
            }
        };

        try
        {
            await _dynamoDb.UpdateItemAsync(request);
            return true;
        }
        catch (ConditionalCheckFailedException)
        {
            return false;
        }
    }

    /// <inheritdoc />
    public async Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastEvaluatedKey)> QueryCropsAsync(
        string? farmerId = null,
        string? woreda = null,
        string? cropType = null,
        string? status = null,
        int limit = 20,
        Dictionary<string, AttributeValue>? exclusiveStartKey = null,
        double? maxPricePerKg = null)
    {
        // Validate limit
        if (limit < 1 || limit > 100)
        {
            limit = 20;
        }

        // Route to the best GSI based on which filter is provided.
        // Priority: farmerId > status > cropType > fallback SCAN.
        // Each GSI path uses KeyConditionExpression for the partition key
        // and pushes remaining filters into FilterExpression.
        (List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastEvaluatedKey) page;
        if (!string.IsNullOrEmpty(farmerId) && status != "available")
        {
            page = await QueryByFarmerIdAsync(farmerId, woreda, cropType, status, limit, exclusiveStartKey);
        }
        else if (!string.IsNullOrEmpty(status))
        {
            page = await QueryByStatusAsync(status, woreda, cropType, limit, exclusiveStartKey);
        }
        else if (!string.IsNullOrEmpty(cropType))
        {
            page = await QueryByCropTypeAsync(cropType, woreda, limit, exclusiveStartKey, maxPricePerKg);
        }
        else
        {
            // Fallback: unfiltered browse, a SCAN
            page = await ScanFallbackAsync(woreda, limit, exclusiveStartKey);
        }

        // FUP-132: each path filters on deletedAt in DynamoDB; a row with status 'deleted' and no
        // stamp (deleted by an update before the stamp was written) is dropped here, for every
        // caller: the farmer's own list, the buyer browse and matching.
        page.Items.RemoveAll(item => IsDeleted(item));
        return page;
    }

    /// <summary>
    /// Query FarmerIdCreatedAtIndex GSI: PK=farmerId, SK=createdAt (descending).
    /// GSI uses INCLUDE projection (only cropType, pricePerKg, deletedAt), so we
    /// do a two-step query: GSI for keys → BatchGetItem for full items.
    /// Remaining filters (woreda, cropType, status) applied as FilterExpression on GSI.
    /// </summary>
    private async Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastEvaluatedKey)> QueryByFarmerIdAsync(
        string farmerId,
        string? woreda,
        string? cropType,
        string? status,
        int limit,
        Dictionary<string, AttributeValue>? exclusiveStartKey)
    {
        var filterParts = new List<string>();
        var attrNames = new Dictionary<string, string>();
        var attrValues = new Dictionary<string, AttributeValue>
        {
            { ":farmerId", new AttributeValue { S = farmerId } }
        };

        // Always exclude soft-deleted items
        filterParts.Add("attribute_not_exists(#deletedAt)");
        attrNames["#deletedAt"] = "deletedAt";

        // These filters use attributes available in the GSI INCLUDE projection
        if (!string.IsNullOrEmpty(cropType))
        {
            filterParts.Add("#cropType = :cropType");
            attrNames["#cropType"] = "cropType";
            attrValues[":cropType"] = new AttributeValue { S = cropType };
        }

        var request = new QueryRequest
        {
            TableName = _tableName,
            IndexName = "FarmerIdCreatedAtIndex",
            KeyConditionExpression = "farmerId = :farmerId",
            ScanIndexForward = false, // newest first
            Limit = limit,
            ExpressionAttributeValues = attrValues
        };

        if (filterParts.Count > 0)
        {
            request.FilterExpression = string.Join(" AND ", filterParts);
            request.ExpressionAttributeNames = attrNames;
        }

        if (exclusiveStartKey != null)
        {
            request.ExclusiveStartKey = exclusiveStartKey;
        }

        var gsiResponse = await _dynamoDb.QueryAsync(request);
        var lastKey = gsiResponse.LastEvaluatedKey.Count > 0 ? gsiResponse.LastEvaluatedKey : null;

        if (gsiResponse.Items.Count == 0)
        {
            return (new List<Dictionary<string, object>>(), lastKey);
        }

        // Step 2: BatchGetItem from main table for full items
        var fullItems = await BatchGetFullItemsAsync(gsiResponse.Items);

        // Apply remaining filters that weren't in the GSI projection
        if (!string.IsNullOrEmpty(woreda) || !string.IsNullOrEmpty(status))
        {
            fullItems = fullItems.Where(item =>
            {
                if (!string.IsNullOrEmpty(woreda) && GetStringOrNull(item, "woreda") != woreda)
                {
                    return false;
                }

                if (!string.IsNullOrEmpty(status) && GetStringOrNull(item, "status") != status)
                {
                    return false;
                }

                return true;
            }).ToList();
        }

        return (fullItems, lastKey);
    }

    private static string? GetStringOrNull(Dictionary<string, object> item, string key)
        => item.TryGetValue(key, out var val) ? val?.ToString() : null;

    /// <summary>
    /// Fetch full items from the main table given GSI result items (which contain primary keys).
    /// </summary>
    private async Task<List<Dictionary<string, object>>> BatchGetFullItemsAsync(
        List<Dictionary<string, AttributeValue>> gsiItems)
    {
        // Build keys from GSI items (main table PK=cropId, SK=createdAt)
        var keys = gsiItems
            .Select(item => new Dictionary<string, AttributeValue>
            {
                { "cropId", item.ContainsKey("cropId") ? item["cropId"] : new AttributeValue { S = "" } },
                { "createdAt", item.ContainsKey("createdAt") ? item["createdAt"] : new AttributeValue { S = "" } }
            })
            .Where(k => k["cropId"].S != "")
            .ToList();

        if (keys.Count == 0)
        {
            return new List<Dictionary<string, object>>();
        }

        // BatchGetItem (max 100 items per call, our limit is at most 100)
        var batchRequest = new BatchGetItemRequest
        {
            RequestItems = new Dictionary<string, KeysAndAttributes>
            {
                {
                    _tableName, new KeysAndAttributes { Keys = keys }
                }
            }
        };

        var batchResponse = await _dynamoDb.BatchGetItemAsync(batchRequest);
        var results = new List<Dictionary<string, object>>();

        if (batchResponse.Responses.TryGetValue(_tableName, out var tableItems))
        {
            results = tableItems.Select(FromItem).ToList();
        }

        return results;
    }

    /// <summary>
    /// Query StatusCreatedAtIndex GSI: PK=status, SK=createdAt (descending).
    /// Remaining filters (woreda, cropType) applied as FilterExpression.
    /// </summary>
    private async Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastEvaluatedKey)> QueryByStatusAsync(
        string status,
        string? woreda,
        string? cropType,
        int limit,
        Dictionary<string, AttributeValue>? exclusiveStartKey)
    {
        var filterParts = new List<string>();
        var attrNames = new Dictionary<string, string>();
        var attrValues = new Dictionary<string, AttributeValue>
        {
            { ":status", new AttributeValue { S = status } }
        };

        // Always exclude soft-deleted items
        filterParts.Add("attribute_not_exists(#deletedAt)");
        attrNames["#deletedAt"] = "deletedAt";

        if (!string.IsNullOrEmpty(woreda))
        {
            filterParts.Add("#woreda = :woreda");
            attrNames["#woreda"] = "woreda";
            attrValues[":woreda"] = new AttributeValue { S = woreda };
        }

        if (!string.IsNullOrEmpty(cropType))
        {
            filterParts.Add("#cropType = :cropType");
            attrNames["#cropType"] = "cropType";
            attrValues[":cropType"] = new AttributeValue { S = cropType };
        }

        var request = new QueryRequest
        {
            TableName = _tableName,
            IndexName = "StatusCreatedAtIndex",
            KeyConditionExpression = "#st = :status",
            ScanIndexForward = false, // newest first
            Limit = limit,
            ExpressionAttributeNames = new Dictionary<string, string>(attrNames)
            {
                { "#st", "status" }
            },
            ExpressionAttributeValues = attrValues
        };

        if (filterParts.Count > 0)
        {
            request.FilterExpression = string.Join(" AND ", filterParts);
        }

        if (exclusiveStartKey != null)
        {
            request.ExclusiveStartKey = exclusiveStartKey;
        }

        var response = await _dynamoDb.QueryAsync(request);
        var items = response.Items.Select(FromItem).ToList();
        return (items, response.LastEvaluatedKey.Count > 0 ? response.LastEvaluatedKey : null);
    }

    /// <summary>
    /// Query CropTypeCreatedAtIndex GSI: PK=cropType, SK=createdAt (descending).
    /// GSI uses INCLUDE projection (only pricePerKg, deletedAt), so we do a
    /// two-step query: GSI for keys → BatchGetItem for full items.
    /// The price ceiling (when given) is filtered on the projected pricePerKg
    /// BEFORE the full-item fetch, so over-budget crops cost no BatchGet reads
    /// and candidate pages contain only price-eligible listings.
    /// Remaining filter (woreda) applied post-fetch on full items.
    /// </summary>
    private async Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastEvaluatedKey)> QueryByCropTypeAsync(
        string cropType,
        string? woreda,
        int limit,
        Dictionary<string, AttributeValue>? exclusiveStartKey,
        double? maxPricePerKg = null)
    {
        var filterParts = new List<string>();
        var attrNames = new Dictionary<string, string>();
        var attrValues = new Dictionary<string, AttributeValue>
        {
            { ":cropType", new AttributeValue { S = cropType } }
        };

        // Always exclude soft-deleted items
        filterParts.Add("attribute_not_exists(#deletedAt)");
        attrNames["#deletedAt"] = "deletedAt";

        if (maxPricePerKg is double maxPrice && maxPrice > 0)
        {
            filterParts.Add("#pricePerKg <= :maxPrice");
            attrNames["#pricePerKg"] = "pricePerKg";
            attrValues[":maxPrice"] = new AttributeValue
            {
                N = maxPrice.ToString(System.Globalization.CultureInfo.InvariantCulture)
            };
        }

        var request = new QueryRequest
        {
            TableName = _tableName,
            IndexName = "CropTypeCreatedAtIndex",
            KeyConditionExpression = "cropType = :cropType",
            ScanIndexForward = false, // newest first
            Limit = limit,
            ExpressionAttributeValues = attrValues
        };

        if (filterParts.Count > 0)
        {
            request.FilterExpression = string.Join(" AND ", filterParts);
            request.ExpressionAttributeNames = attrNames;
        }

        if (exclusiveStartKey != null)
        {
            request.ExclusiveStartKey = exclusiveStartKey;
        }

        var gsiResponse = await _dynamoDb.QueryAsync(request);
        var lastKey = gsiResponse.LastEvaluatedKey.Count > 0 ? gsiResponse.LastEvaluatedKey : null;

        if (gsiResponse.Items.Count == 0)
        {
            return (new List<Dictionary<string, object>>(), lastKey);
        }

        // Step 2: BatchGetItem from main table for full items
        var fullItems = await BatchGetFullItemsAsync(gsiResponse.Items);

        // Apply remaining filters that weren't in the GSI projection
        if (!string.IsNullOrEmpty(woreda))
        {
            fullItems = fullItems.Where(item =>
                GetStringOrNull(item, "woreda") == woreda).ToList();
        }

        return (fullItems, lastKey);
    }

    /// <summary>
    /// Fallback SCAN for unfiltered browse (no farmerId, status, or cropType).
    /// Only woreda filter may be applied. Excludes soft-deleted items.
    /// </summary>
    private async Task<(List<Dictionary<string, object>> Items, Dictionary<string, AttributeValue>? LastEvaluatedKey)> ScanFallbackAsync(
        string? woreda,
        int limit,
        Dictionary<string, AttributeValue>? exclusiveStartKey)
    {
        var filterParts = new List<string>();
        var attrNames = new Dictionary<string, string>();
        var attrValues = new Dictionary<string, AttributeValue>();

        // Exclude deleted items by default
        filterParts.Add("attribute_not_exists(#deletedAt)");
        attrNames["#deletedAt"] = "deletedAt";

        if (!string.IsNullOrEmpty(woreda))
        {
            filterParts.Add("#woreda = :woreda");
            attrNames["#woreda"] = "woreda";
            attrValues[":woreda"] = new AttributeValue { S = woreda };
        }

        var request = new ScanRequest
        {
            TableName = _tableName,
            Limit = limit,
            FilterExpression = string.Join(" AND ", filterParts),
            ExpressionAttributeNames = attrNames
        };

        if (attrValues.Count > 0)
        {
            request.ExpressionAttributeValues = attrValues;
        }

        if (exclusiveStartKey != null)
        {
            request.ExclusiveStartKey = exclusiveStartKey;
        }

        var response = await _dynamoDb.ScanAsync(request);
        var items = response.Items.Select(FromItem).ToList();
        return (items, response.LastEvaluatedKey.Count > 0 ? response.LastEvaluatedKey : null);
    }
}
