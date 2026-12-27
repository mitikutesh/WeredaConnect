using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Data;

/// <summary>
/// DynamoDB user repository using low-level API for AOT compatibility.
/// Manual ToItem/FromItem marshalling — no Document Model or reflection.
/// Optimistic concurrency via version condition expressions.
/// </summary>
public sealed class UserRepository : IUserRepository
{
    private readonly IAmazonDynamoDB _dynamoDb;
    private readonly string _tableName;

    /// <summary>FUP-317: where <see cref="UpdateUserWithAuditAsync"/> puts its row; null or empty, it writes none.</summary>
    private readonly string? _transactionAuditTable;

    public UserRepository(IAmazonDynamoDB dynamoDb, string tableName, string? transactionAuditTable = null)
    {
        _dynamoDb = dynamoDb ?? throw new ArgumentNullException(nameof(dynamoDb));
        _tableName = tableName ?? throw new ArgumentNullException(nameof(tableName));
        _transactionAuditTable = transactionAuditTable;
    }

    public async Task<AuthResult<UserDto>> CreateUserAsync(UserDto user)
    {
        var item = ToItem(user);

        // ESC-28 (rating-api.md 1.2.0, user-entity.md 2.0.0 section 2): a new account starts with an
        // exact, empty rating aggregate, so the one-time backfill skips it. Only the rating create
        // transaction, the backfill and the role-change rebuild write these afterwards.
        item["ratingSum"] = new AttributeValue { N = "0" };
        item["ratingCount"] = new AttributeValue { N = "0" };
        item["ratingsAggregatedAt"] = new AttributeValue { S = string.IsNullOrEmpty(user.CreatedAt) ? DateTime.UtcNow.ToString("o") : user.CreatedAt };

        var request = new PutItemRequest
        {
            TableName = _tableName,
            Item = item,
            ConditionExpression = "attribute_not_exists(userId)"
        };

        try
        {
            await _dynamoDb.PutItemAsync(request);
            return AuthResult<UserDto>.Success(user);
        }
        catch (ConditionalCheckFailedException)
        {
            return AuthResult<UserDto>.Failure(409, "AUTH_005",
                "A user with this ID already exists.", "userId");
        }
    }

    public Task<UserDto?> GetUserByIdAsync(string userId) => GetUserByIdAsync(userId, consistentRead: false);

    public async Task<UserDto?> GetUserByIdAsync(string userId, bool consistentRead)
    {
        var request = new GetItemRequest
        {
            TableName = _tableName,
            Key = new Dictionary<string, AttributeValue>
            {
                { "userId", new AttributeValue { S = userId } }
            },
            ConsistentRead = consistentRead
        };

        var response = await _dynamoDb.GetItemAsync(request);

        if (response.Item == null || response.Item.Count == 0)
        {
            return null;
        }

        return FromItem(response.Item);
    }

    public async Task<UserDto?> GetUserByPhoneAsync(string phone)
    {
        var request = new QueryRequest
        {
            TableName = _tableName,
            IndexName = "PhoneIndex",
            KeyConditionExpression = "phoneNumber = :phone",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":phone", new AttributeValue { S = phone } }
            },
            Limit = 1
        };

        var response = await _dynamoDb.QueryAsync(request);

        if (response.Items == null || response.Items.Count == 0)
        {
            return null;
        }

        return FromItem(response.Items[0]);
    }

    public Task<AuthResult<UserDto>> UpdateUserAsync(UserDto user, int expectedVersion)
        => WriteUserAsync(user, expectedVersion, auditEntry: null);

    /// <inheritdoc />
    public Task<AuthResult<UserDto>> UpdateUserWithAuditAsync(
        UserDto user, int expectedVersion, Dictionary<string, object> auditEntry)
        => WriteUserAsync(user, expectedVersion, string.IsNullOrEmpty(_transactionAuditTable) ? null : auditEntry);

    /// <summary>
    /// The profile write. With <paramref name="auditEntry"/> (FUP-317) the same update and the transaction-audit row go
    /// in one <c>TransactWriteItems</c>: both land or neither does.
    /// </summary>
    private async Task<AuthResult<UserDto>> WriteUserAsync(
        UserDto user, int expectedVersion, Dictionary<string, object>? auditEntry)
    {
        var now = DateTime.UtcNow.ToString("o");
        var newVersion = expectedVersion + 1;

        // SIM-56: a company buyer's companyName is written from the copy too (the profile edit
        // changes it). Only when the copy has one: no writer clears it, and a farmer's or trucker's
        // row never gets the attribute.
        var companySet = user.CompanyName != null ? ", #company = :company" : "";

        // SIM-56: faydaId is the key of FaydaIdIndex and woreda the sort key of RoleWaredaIndex, and
        // DynamoDB refuses a NULL or empty index key ("Invalid attribute value type"). A row without a
        // Fayda ID, or without a woreda (FromItem reads a missing one as "", FUP-162), gets the
        // attribute removed (a no-op when absent) instead (user-entity.md 2.2.0).
        var hasFayda = !string.IsNullOrEmpty(user.FaydaId);
        var hasWoreda = !string.IsNullOrEmpty(user.Woreda);
        var optionalSets = (hasFayda ? ", #fayda = :fayda" : "") + (hasWoreda ? ", #woreda = :woreda" : "");
        var removes = new List<string>();
        if (!hasFayda)
        {
            removes.Add("#fayda");
        }

        if (!hasWoreda)
        {
            removes.Add("#woreda");
        }

        var removeClause = removes.Count > 0 ? " REMOVE " + string.Join(", ", removes) : "";

        var request = new UpdateItemRequest
        {
            TableName = _tableName,
            Key = new Dictionary<string, AttributeValue>
            {
                { "userId", new AttributeValue { S = user.UserId } }
            },
            UpdateExpression = "SET #phone = :phone, #name = :name, #fullName = :fullName, #role = :role, " +
                               "#lang = :lang, #verified = :verified, " +
                               "#photo = :photo, #faydaV = :faydaV, #faydaVAt = :faydaVAt, #faydaAuthAt = :faydaAuthAt, " +
                               "#devices = :devices, #updated = :updated, #v = :newVersion" + companySet + optionalSets + removeClause,
            // ACC-02: never on a deleting or deleted account, so no profile write can put the
            // personal data back on a tombstone.
            ConditionExpression = "#v = :expectedVersion AND attribute_not_exists(#deletionState)",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                { "#deletionState", "deletionState" },
                { "#phone", "phoneNumber" },
                { "#name", "displayName" },
                { "#fullName", "fullName" },
                { "#role", "role" },
                { "#woreda", "woreda" },
                { "#lang", "preferredLanguage" },
                { "#verified", "isPhoneVerified" },
                { "#photo", "profilePhotoRef" },
                { "#fayda", "faydaId" },
                { "#faydaV", "faydaVerified" },
                { "#faydaVAt", "faydaVerifiedAt" },
                { "#faydaAuthAt", "faydaAuthenticatedAt" },
                { "#devices", "knownDevices" },
                { "#updated", "updatedAt" },
                { "#v", "version" }
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":phone", new AttributeValue { S = user.PhoneNumber } },
                { ":name", user.DisplayName != null ? new AttributeValue { S = user.DisplayName } : new AttributeValue { NULL = true } },
                { ":fullName", user.FullName != null ? new AttributeValue { S = user.FullName } : new AttributeValue { NULL = true } },
                { ":role", new AttributeValue { S = user.Role } },
                { ":lang", new AttributeValue { S = user.PreferredLanguage } },
                { ":verified", new AttributeValue { BOOL = user.IsPhoneVerified } },
                { ":photo", user.ProfilePhotoRef != null ? new AttributeValue { S = user.ProfilePhotoRef } : new AttributeValue { NULL = true } },
                { ":faydaV", new AttributeValue { BOOL = user.FaydaVerified } },
                { ":faydaVAt", user.FaydaVerifiedAt != null ? new AttributeValue { S = user.FaydaVerifiedAt } : new AttributeValue { NULL = true } },
                { ":faydaAuthAt", user.FaydaAuthenticatedAt != null ? new AttributeValue { S = user.FaydaAuthenticatedAt } : new AttributeValue { NULL = true } },
                { ":devices", user.KnownDevices.Count > 0 ? new AttributeValue { SS = [.. user.KnownDevices] } : new AttributeValue { NULL = true } },
                { ":updated", new AttributeValue { S = now } },
                { ":newVersion", new AttributeValue { N = newVersion.ToString() } },
                { ":expectedVersion", new AttributeValue { N = expectedVersion.ToString() } }
            }
        };

        if (user.CompanyName != null)
        {
            request.ExpressionAttributeNames["#company"] = "companyName";
            request.ExpressionAttributeValues[":company"] = new AttributeValue { S = user.CompanyName };
        }

        if (hasFayda)
        {
            request.ExpressionAttributeValues[":fayda"] = new AttributeValue { S = user.FaydaId };
        }

        if (hasWoreda)
        {
            request.ExpressionAttributeValues[":woreda"] = new AttributeValue { S = user.Woreda };
        }

        try
        {
            if (auditEntry == null)
            {
                await _dynamoDb.UpdateItemAsync(request);
            }
            else
            {
                await _dynamoDb.TransactWriteItemsAsync(WithAuditRow(request, auditEntry));
            }

            var updatedUser = user with
            {
                UpdatedAt = now,
                Version = newVersion
            };

            return AuthResult<UserDto>.Success(updatedUser);
        }
        catch (ConditionalCheckFailedException)
        {
            return AuthResult<UserDto>.Failure(409, "AUTH_019",
                "User was modified by another request. Please retry.", "version");
        }
        catch (TransactionCanceledException ex) when (IsConflict(ex))
        {
            // FUP-317: the version or deletion condition, the audit key, or a concurrent transaction on either row.
            return AuthResult<UserDto>.Failure(409, "AUTH_019",
                "User was modified by another request. Please retry.", "version");
        }
    }

    /// <summary>
    /// FUP-317: the users update of <paramref name="update"/> and the audit row's put, in that order. The put is
    /// conditional, so a row at the same key is never overwritten (the audit table is append-only).
    /// </summary>
    private TransactWriteItemsRequest WithAuditRow(UpdateItemRequest update, Dictionary<string, object> auditEntry)
        => new()
        {
            TransactItems =
            [
                new TransactWriteItem
                {
                    Update = new Update
                    {
                        TableName = update.TableName,
                        Key = update.Key,
                        UpdateExpression = update.UpdateExpression,
                        ConditionExpression = update.ConditionExpression,
                        ExpressionAttributeNames = update.ExpressionAttributeNames,
                        ExpressionAttributeValues = update.ExpressionAttributeValues
                    }
                },
                new TransactWriteItem
                {
                    Put = new Put
                    {
                        // Set: UpdateUserWithAuditAsync passes no row without it.
                        TableName = _transactionAuditTable!,
                        Item = auditEntry
                            .Where(kv => kv.Value != null)
                            .ToDictionary(kv => kv.Key, kv => DynamoDbHelper.ToAttributeValue(kv.Value)),
                        ConditionExpression = "attribute_not_exists(transactionId)"
                    }
                }
            ]
        };

    /// <summary>
    /// A cancelled transaction that a retry can get through: a failed condition or a concurrent transaction. A
    /// validation error or throttling is thrown, as <see cref="UpdateUserAsync"/> throws it.
    /// </summary>
    private static bool IsConflict(TransactionCanceledException ex)
        => ex.CancellationReasons is { Count: > 0 } reasons
           && reasons.Any(r => r?.Code is "ConditionalCheckFailed" or "TransactionConflict")
           && reasons.All(r => r?.Code is null or "None" or "ConditionalCheckFailed" or "TransactionConflict");

    public Task DeleteUserAsync(string userId)
        => _dynamoDb.DeleteItemAsync(new DeleteItemRequest
        {
            TableName = _tableName,
            Key = new Dictionary<string, AttributeValue>
            {
                { "userId", new AttributeValue { S = userId } }
            }
        });

    /// <summary>Rounds of BatchGetItem for the keys DynamoDB left unprocessed (throttling, size cap).</summary>
    private const int MaxBatchGetAttempts = 3;

    /// <summary>WC-281: the users-row attribute of the block list (a string set, absent when empty).</summary>
    public const string BlockedUserIdsAttribute = "blockedUserIds";

    public async Task<UserBlockResult> BlockUserAsync(string userId, string blockedUserId, int maxBlocked)
    {
        try
        {
            await _dynamoDb.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _tableName,
                Key = new Dictionary<string, AttributeValue> { { "userId", new AttributeValue { S = userId } } },
                UpdateExpression = "ADD #blocked :one",
                ConditionExpression =
                    "attribute_exists(userId) AND attribute_not_exists(#deletionState) "
                    + "AND (attribute_not_exists(#blocked) OR size(#blocked) < :max OR contains(#blocked, :id))",
                ExpressionAttributeNames = new Dictionary<string, string>
                {
                    { "#blocked", BlockedUserIdsAttribute },
                    { "#deletionState", "deletionState" }
                },
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    { ":one", new AttributeValue { SS = [blockedUserId] } },
                    { ":id", new AttributeValue { S = blockedUserId } },
                    { ":max", new AttributeValue { N = maxBlocked.ToString(System.Globalization.CultureInfo.InvariantCulture) } }
                },
                ReturnValuesOnConditionCheckFailure = ReturnValuesOnConditionCheckFailure.ALL_OLD
            });
            return UserBlockResult.Blocked;
        }
        catch (ConditionalCheckFailedException ex)
        {
            // A live row whose list is full, or no live row at all.
            var live = ex.Item is { Count: > 0 } old
                       && !(old.TryGetValue("deletionState", out var state) && !string.IsNullOrEmpty(state.S));
            return live ? UserBlockResult.ListFull : UserBlockResult.AccountGone;
        }
    }

    public async Task<bool> UnblockUserAsync(string userId, string blockedUserId)
    {
        try
        {
            await _dynamoDb.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _tableName,
                Key = new Dictionary<string, AttributeValue> { { "userId", new AttributeValue { S = userId } } },
                UpdateExpression = "DELETE #blocked :one",
                ConditionExpression = "attribute_exists(userId) AND attribute_not_exists(#deletionState)",
                ExpressionAttributeNames = new Dictionary<string, string>
                {
                    { "#blocked", BlockedUserIdsAttribute },
                    { "#deletionState", "deletionState" }
                },
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    { ":one", new AttributeValue { SS = [blockedUserId] } }
                }
            });
            return true;
        }
        catch (ConditionalCheckFailedException)
        {
            return false;
        }
    }

    public Task<IReadOnlyDictionary<string, string>> GetPhoneNumbersAsync(IReadOnlyCollection<string> userIds)
        => GetStringAttributeAsync(userIds, "phoneNumber");

    public Task<IReadOnlyDictionary<string, string>> GetPreferredLanguagesAsync(IReadOnlyCollection<string> userIds)
        => GetStringAttributeAsync(userIds, "preferredLanguage");

    /// <summary>
    /// One string attribute of many users by userId (BatchGetItem, that attribute only). Users with
    /// no row or no value are left out, and so are keys DynamoDB still left unprocessed after a few
    /// retries: callers degrade (no phone shown, default language) rather than fail.
    /// </summary>
    private async Task<IReadOnlyDictionary<string, string>> GetStringAttributeAsync(
        IReadOnlyCollection<string> userIds, string attribute)
    {
        var values = new Dictionary<string, string>(StringComparer.Ordinal);
        await BatchReadAsync(userIds, $"userId, {attribute}", (id, item) =>
        {
            var value = item.TryGetValue(attribute, out var av) ? av.S : null;
            if (!string.IsNullOrEmpty(value))
            {
                values[id] = value;
            }
        });
        return values;
    }

    public async Task<IReadOnlyDictionary<string, UserContactCard>> GetContactCardsAsync(IReadOnlyCollection<string> userIds)
    {
        var cards = new Dictionary<string, UserContactCard>(StringComparer.Ordinal);
        await BatchReadAsync(userIds, $"userId, phoneNumber, {BlockedUserIdsAttribute}", (id, item) =>
        {
            var phone = item.TryGetValue("phoneNumber", out var av) ? av.S : null;
            if (!string.IsNullOrEmpty(phone))
            {
                cards[id] = new UserContactCard(
                    phone,
                    item.TryGetValue(BlockedUserIdsAttribute, out var blocked) && blocked.SS is { Count: > 0 }
                        ? new HashSet<string>(blocked.SS, StringComparer.Ordinal)
                        : new HashSet<string>(StringComparer.Ordinal));
            }
        });
        return cards;
    }

    /// <summary>
    /// BatchGetItem of many users by userId with one projection; <paramref name="read"/> gets each
    /// row found. Keys DynamoDB still leaves unprocessed after a few retries are left out.
    /// </summary>
    private async Task BatchReadAsync(
        IReadOnlyCollection<string> userIds, string projection, Action<string, Dictionary<string, AttributeValue>> read)
    {
        var distinct = userIds.Where(id => !string.IsNullOrEmpty(id)).Distinct(StringComparer.Ordinal).ToList();

        // BatchGetItem takes at most 100 keys per request.
        foreach (var batch in distinct.Chunk(100))
        {
            var requestItems = new Dictionary<string, KeysAndAttributes>
            {
                [_tableName] = new KeysAndAttributes
                {
                    Keys = batch.Select(id => new Dictionary<string, AttributeValue>
                    {
                        { "userId", new AttributeValue { S = id } }
                    }).ToList(),
                    ProjectionExpression = projection
                }
            };

            // The low-level client does not retry UnprocessedKeys by itself.
            for (var attempt = 0; requestItems.Count > 0 && attempt < MaxBatchGetAttempts; attempt++)
            {
                if (attempt > 0)
                {
                    await Task.Delay(TimeSpan.FromMilliseconds(50 << attempt));
                }

                var response = await _dynamoDb.BatchGetItemAsync(new BatchGetItemRequest { RequestItems = requestItems });
                if (response.Responses != null && response.Responses.TryGetValue(_tableName, out var items))
                {
                    foreach (var item in items)
                    {
                        var id = item.TryGetValue("userId", out var uid) ? uid.S : null;
                        if (!string.IsNullOrEmpty(id))
                        {
                            read(id, item);
                        }
                    }
                }

                requestItems = response.UnprocessedKeys is { Count: > 0 }
                    ? response.UnprocessedKeys
                    : new Dictionary<string, KeysAndAttributes>();
            }
        }
    }

    public async Task<UserDto?> GetUserByFaydaIdAsync(string faydaId)
    {
        // Use FaydaIdIndex GSI — efficient key-based lookup instead of table scan.
        var request = new QueryRequest
        {
            TableName = _tableName,
            IndexName = "FaydaIdIndex",
            KeyConditionExpression = "faydaId = :fid",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                { ":fid", new AttributeValue { S = faydaId } }
            },
            Limit = 1
        };

        var response = await _dynamoDb.QueryAsync(request);

        if (response.Items == null || response.Items.Count == 0)
        {
            return null;
        }

        return FromItem(response.Items[0]);
    }

    /// <summary>
    /// Marshal a UserDto to a DynamoDB item (Dictionary).
    /// </summary>
    internal static Dictionary<string, AttributeValue> ToItem(UserDto user)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            { "userId", new AttributeValue { S = user.UserId } },
            { "phoneNumber", new AttributeValue { S = user.PhoneNumber } },
            { "role", new AttributeValue { S = user.Role } },
            { "woreda", new AttributeValue { S = user.Woreda } },
            { "preferredLanguage", new AttributeValue { S = user.PreferredLanguage } },
            { "isPhoneVerified", new AttributeValue { BOOL = user.IsPhoneVerified } },
            { "faydaVerified", new AttributeValue { BOOL = user.FaydaVerified } },
            { "createdAt", new AttributeValue { S = user.CreatedAt } },
            { "updatedAt", new AttributeValue { S = user.UpdatedAt } },
            { "version", new AttributeValue { N = user.Version.ToString() } }
        };

        if (user.DisplayName != null)
        {
            item["displayName"] = new AttributeValue { S = user.DisplayName };
        }

        if (user.FullName != null)
        {
            item["fullName"] = new AttributeValue { S = user.FullName };
        }

        if (user.FaydaId != null)
        {
            item["faydaId"] = new AttributeValue { S = user.FaydaId };
        }

        if (user.KnownDevices.Count > 0)
        {
            item["knownDevices"] = new AttributeValue { SS = [.. user.KnownDevices] };
        }

        if (user.FaydaVerifiedAt != null)
        {
            item["faydaVerifiedAt"] = new AttributeValue { S = user.FaydaVerifiedAt };
        }

        if (user.FaydaAuthenticatedAt != null)
        {
            item["faydaAuthenticatedAt"] = new AttributeValue { S = user.FaydaAuthenticatedAt };
        }

        if (user.ProfilePhotoRef != null)
        {
            item["profilePhotoRef"] = new AttributeValue { S = user.ProfilePhotoRef };
        }

        if (user.BuyerType != null)
        {
            item["buyerType"] = new AttributeValue { S = user.BuyerType };
        }

        if (user.CompanyName != null)
        {
            item["companyName"] = new AttributeValue { S = user.CompanyName };
        }

        return item;
    }

    /// <summary>
    /// Unmarshal a DynamoDB item to a UserDto. A deleted account's tombstone (ACC-02) has no
    /// phone and no woreda: both map to an empty string.
    /// </summary>
    internal static UserDto FromItem(Dictionary<string, AttributeValue> item)
    {
        return new UserDto
        {
            UserId = item["userId"].S,
            PhoneNumber = item.TryGetValue("phoneNumber", out var pn) && pn.S != null ? pn.S : "",
            DisplayName = item.TryGetValue("displayName", out var dn) && dn.S != null ? dn.S : null,
            FullName = item.TryGetValue("fullName", out var fn) && fn.S != null ? fn.S : null,
            Role = item["role"].S,
            Woreda = item.TryGetValue("woreda", out var wd) && wd.S != null ? wd.S : "",
            FaydaId = item.TryGetValue("faydaId", out var fid) && fid.S != null ? fid.S : null,
            FaydaVerified = item.TryGetValue("faydaVerified", out var fv) && fv.BOOL == true,
            FaydaVerifiedAt = item.TryGetValue("faydaVerifiedAt", out var fva) && fva.S != null ? fva.S : null,
            FaydaAuthenticatedAt = item.TryGetValue("faydaAuthenticatedAt", out var faa) && faa.S != null ? faa.S : null,
            PreferredLanguage = item.TryGetValue("preferredLanguage", out var lang) ? lang.S : "am",
            IsPhoneVerified = item.TryGetValue("isPhoneVerified", out var verified) && verified.BOOL == true,
            Suspended = item.TryGetValue("suspended", out var susp) && susp.BOOL == true,
            SuspendReason = item.TryGetValue("suspendReason", out var sr) && sr.S != null ? sr.S : null,
            KnownDevices = item.TryGetValue("knownDevices", out var kd) && kd.SS is { Count: > 0 } ? [.. kd.SS] : [],
            BlockedUserIds = item.TryGetValue(BlockedUserIdsAttribute, out var blocked) && blocked.SS is { Count: > 0 } ? [.. blocked.SS] : [],
            ProfilePhotoRef = item.TryGetValue("profilePhotoRef", out var photo) && photo.S != null ? photo.S : null,
            BuyerType = item.TryGetValue("buyerType", out var bt) && bt.S != null ? bt.S : null,
            CompanyName = item.TryGetValue("companyName", out var cn) && cn.S != null ? cn.S : null,
            DeletionState = item.TryGetValue("deletionState", out var ds) && ds.S != null ? ds.S : null,
            DeletionRequestedAt = item.TryGetValue("deletionRequestedAt", out var dra) && dra.S != null ? dra.S : null,
            DeletedAt = item.TryGetValue("deletedAt", out var da) && da.S != null ? da.S : null,
            Reputation = ReputationEventRepository.SnapshotFromItem(item),
            RatingSum = item.TryGetValue("ratingSum", out var rs) && long.TryParse(rs.N, out var sum) ? sum : 0,
            RatingCount = item.TryGetValue("ratingCount", out var rc) && long.TryParse(rc.N, out var count) ? count : 0,
            RatingsAggregatedAt = item.TryGetValue("ratingsAggregatedAt", out var raa) && raa.S != null ? raa.S : null,
            CreatedAt = item["createdAt"].S,
            UpdatedAt = item["updatedAt"].S,
            Version = item.TryGetValue("version", out var ver) && ver.N != null ? int.Parse(ver.N) : 1
        };
    }
}
