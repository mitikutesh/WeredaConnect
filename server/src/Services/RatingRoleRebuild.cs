using System.Globalization;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;

namespace WeredaConnect.Server.Services;

/// <summary>
/// FUP-196 (rating-api.md 1.8.0 "Stored aggregate" step 5, reputation-architecture.md R19): the admin
/// <c>change_role</c> write with the stored rating aggregate rebuilt for the new role. One consistent read
/// of the users row (its role and <c>ratingCount</c>) and a walk of the ratee index give the stars of the
/// ratings received in the new role (a rating kept out on purpose, <c>aggregateExclusion</c>, never
/// counts) and the <c>inAggregate</c> flags that must change. The first transaction <c>SET</c>s the role,
/// <c>ratingSum</c>, <c>ratingCount</c> and <c>ratingsAggregatedAt</c> on the users row, conditioned on the
/// role and the count it read, so a rating created meanwhile cancels it and the change starts again from a
/// fresh read after a short jittered wait (the ratee index lags its table). Each flip is conditioned on the
/// flag it read, so a concurrent heal or backfill cancels it too. Up to <see cref="RatingsPerTransaction"/>
/// flips go with the users row, which covers any account in practice. More go after it, in flip-only
/// transactions: the row then already holds the new role's exact aggregate and its stamp, so no heal or
/// backfill can count those ratings again, and a flip that keeps losing its race only leaves a flag for the
/// next change of that user to set (<see cref="RoleChangeOutcome.ChangedFlagsLeft"/>). Nothing is ever
/// written before the users row, so a change that gives up leaves an unstamped row unstamped, for the
/// backfill to count from the flags it finds.
/// </summary>
public sealed class RatingRoleRebuild
{
    /// <summary>Reads and writes before a change that keeps losing races gives up (the admin retries).</summary>
    public const int MaxAttempts = 3;

    /// <summary>Logged by the caller when <see cref="RoleChangeOutcome.ChangedFlagsLeft"/>.</summary>
    public const string FlagsLeftToken = "RATING_ROLE_FLAGS_LEFT";

    /// <summary>Flips per transaction (with the users row: 100 items).</summary>
    public const int RatingsPerTransaction = RatingAggregateBackfill.RatingsPerChunk;

    private readonly IAmazonDynamoDB _dynamoDb;
    private readonly string _usersTable;
    private readonly string _ratingsTable;

    public RatingRoleRebuild(IAmazonDynamoDB dynamoDb, string usersTable, string ratingsTable)
    {
        _dynamoDb = dynamoDb ?? throw new ArgumentNullException(nameof(dynamoDb));
        _usersTable = usersTable ?? throw new ArgumentNullException(nameof(usersTable));
        _ratingsTable = ratingsTable ?? throw new ArgumentNullException(nameof(ratingsTable));
    }

    /// <summary>
    /// The wait before attempt <c>n + 1</c> (given <c>n</c>): 250 ms times <c>n</c> plus up to 250 ms of jitter,
    /// so a read right after a lost race does not see the same stale index page and two admins do not retry in
    /// step. Tests replace it.
    /// </summary>
    internal Func<int, Task> Delay { get; init; } = DefaultDelay;

    /// <summary>The default <see cref="Delay"/>.</summary>
    internal static Task DefaultDelay(int attempt) => Task.Delay(DelayFor(attempt, Random.Shared.Next(0, MaxJitterMs)));

    /// <summary>The jitter of <see cref="DefaultDelay"/> stays under this many milliseconds.</summary>
    internal const int MaxJitterMs = 250;

    /// <summary>The wait after lost attempt <paramref name="attempt"/> with <paramref name="jitterMs"/> of jitter.</summary>
    internal static TimeSpan DelayFor(int attempt, int jitterMs) => TimeSpan.FromMilliseconds((250 * attempt) + jitterMs);

    /// <summary>A rating of the ratee as the rebuild reads it.</summary>
    internal readonly record struct RatingRow(string RatingId, int Stars, string RateeRole, bool? InAggregate, bool Excluded)
    {
        /// <summary>Whether the stars belong in the aggregate of <paramref name="role"/>.</summary>
        public bool CountsFor(string role) => !Excluded && string.Equals(RateeRole, role, StringComparison.Ordinal);
    }

    /// <summary>The aggregate of <paramref name="role"/> and the flags that differ from it.</summary>
    internal static (long Sum, long Count, List<(string RatingId, bool? Was, bool Target)> Flips) Plan(
        IReadOnlyList<RatingRow> ratings, string role)
    {
        long sum = 0, count = 0;
        var flips = new List<(string, bool?, bool)>();
        foreach (var rating in ratings)
        {
            var target = rating.CountsFor(role);
            if (target)
            {
                sum += rating.Stars;
                count++;
            }

            if (rating.InAggregate != target)
            {
                flips.Add((rating.RatingId, rating.InAggregate, target));
            }
        }

        return (sum, count, flips);
    }

    /// <summary>
    /// Writes <paramref name="newRole"/> (and <c>updatedAt</c> = <paramref name="now"/>) with the aggregate of
    /// that role. <see cref="RoleChangeOutcome.NoUser"/> when the user has no row. Throws
    /// <see cref="TransactionCanceledException"/> when the users row lost its race <see cref="MaxAttempts"/>
    /// times; nothing was written then.
    /// </summary>
    public async Task<RoleChangeOutcome> ChangeRoleAsync(string userId, string newRole, string now)
    {
        for (var attempt = 1; ; attempt++)
        {
            var user = await ReadUserAsync(userId);
            if (user == null)
            {
                return RoleChangeOutcome.NoUser;
            }

            var plan = Plan(await QueryRatingsAsync(userId), newRole);
            try
            {
                await WriteUserAsync(
                    userId, newRole, now, user.Value.Role, user.Value.RatingCount, plan.Sum, plan.Count,
                    plan.Flips.Take(RatingsPerTransaction));
            }
            catch (TransactionCanceledException) when (attempt < MaxAttempts)
            {
                // A rating created, a flag set or the role changed since the read, or the row is gone: read again.
                await Delay(attempt);
                continue;
            }

            return plan.Flips.Count <= RatingsPerTransaction
                ? RoleChangeOutcome.Changed
                : await WriteRemainingFlipsAsync(userId, newRole, plan.Flips.Skip(RatingsPerTransaction).ToList());
        }
    }

    /// <summary>
    /// The flips beyond the users row's transaction, written after it. A lost race reads the flags again (the
    /// row already holds the new role, so the plan is only the flags still differing) up to
    /// <see cref="MaxAttempts"/> times. Never throws: the role change stands either way.
    /// </summary>
    private async Task<RoleChangeOutcome> WriteRemainingFlipsAsync(
        string userId, string role, List<(string RatingId, bool? Was, bool Target)> flips)
    {
        for (var attempt = 1; ; attempt++)
        {
            try
            {
                if (attempt > 1)
                {
                    await Delay(attempt - 1);
                    flips = Plan(await QueryRatingsAsync(userId), role).Flips;
                }

                foreach (var chunk in flips.Chunk(RatingsPerTransaction))
                {
                    await _dynamoDb.TransactWriteItemsAsync(new TransactWriteItemsRequest
                    {
                        TransactItems = chunk.Select(Flip).ToList()
                    });
                }

                return RoleChangeOutcome.Changed;
            }
            catch (TransactionCanceledException) when (attempt < MaxAttempts)
            {
                // A heal, an exclusion or a lagging index page: read the flags again.
            }
            catch (Exception)
            {
                // The role change stands; the caller logs the flags left for the next change to set.
                return RoleChangeOutcome.ChangedFlagsLeft;
            }
        }
    }

    private async Task<(string? Role, long? RatingCount)?> ReadUserAsync(string userId)
    {
        var response = await _dynamoDb.GetItemAsync(new GetItemRequest
        {
            TableName = _usersTable,
            Key = new Dictionary<string, AttributeValue> { ["userId"] = new() { S = userId } },
            ProjectionExpression = "userId, #role, #rc",
            ExpressionAttributeNames = new Dictionary<string, string> { ["#role"] = "role", ["#rc"] = "ratingCount" },
            ConsistentRead = true
        });
        if (response.Item is not { Count: > 0 } item)
        {
            return null;
        }

        var role = item.TryGetValue("role", out var r) ? r.S : null;
        long? ratingCount = item.TryGetValue("ratingCount", out var c)
                            && long.TryParse(c.N, NumberStyles.Integer, CultureInfo.InvariantCulture, out var n)
            ? n
            : null;
        return (role, ratingCount);
    }

    /// <summary>Every rating of the ratee (all pages of the ratee index). A row without valid stars is left alone, as the backfill does.</summary>
    private async Task<List<RatingRow>> QueryRatingsAsync(string userId)
    {
        var ratings = new List<RatingRow>();
        var request = new QueryRequest
        {
            TableName = _ratingsTable,
            IndexName = RatingAggregateBackfill.RateeIndex,
            KeyConditionExpression = "rateeId = :u",
            ProjectionExpression = "ratingId, stars, rateeRole, #ia, #ex",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                ["#ia"] = RatingRepository.InAggregateField,
                ["#ex"] = RatingRepository.AggregateExclusionField
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":u"] = new() { S = userId } }
        };

        Dictionary<string, AttributeValue>? startKey = null;
        do
        {
            request.ExclusiveStartKey = startKey;
            var page = await _dynamoDb.QueryAsync(request);
            foreach (var item in page.Items)
            {
                if (item.TryGetValue("ratingId", out var id) && !string.IsNullOrEmpty(id.S)
                    && item.TryGetValue("stars", out var stars)
                    && int.TryParse(stars.N, NumberStyles.Integer, CultureInfo.InvariantCulture, out var n)
                    && n is >= 1 and <= 5)
                {
                    ratings.Add(new RatingRow(
                        id.S,
                        n,
                        item.TryGetValue("rateeRole", out var role) ? role.S ?? string.Empty : string.Empty,
                        item.TryGetValue(RatingRepository.InAggregateField, out var flag) && flag.IsBOOLSet ? flag.BOOL : null,
                        item.ContainsKey(RatingRepository.AggregateExclusionField)));
                }
            }

            startKey = page.LastEvaluatedKey is { Count: > 0 } next ? next : null;
        }
        while (startKey != null);

        return ratings;
    }

    /// <summary>The users row with the new role and its aggregate, and the first flips, in one transaction.</summary>
    private async Task WriteUserAsync(
        string userId, string newRole, string now, string? readRole, long? readCount, long sum, long count,
        IEnumerable<(string RatingId, bool? Was, bool Target)> flips)
    {
        var values = new Dictionary<string, AttributeValue>
        {
            [":newRole"] = new() { S = newRole },
            [":now"] = new() { S = now },
            [":sum"] = new() { N = sum.ToString(CultureInfo.InvariantCulture) },
            [":count"] = new() { N = count.ToString(CultureInfo.InvariantCulture) }
        };
        var condition = "attribute_exists(userId)";
        if (readRole == null)
        {
            condition += " AND attribute_not_exists(#role)";
        }
        else
        {
            condition += " AND #role = :readRole";
            values[":readRole"] = new AttributeValue { S = readRole };
        }

        if (readCount == null)
        {
            condition += " AND attribute_not_exists(#rc)";
        }
        else
        {
            condition += " AND #rc = :readCount";
            values[":readCount"] = new AttributeValue { N = readCount.Value.ToString(CultureInfo.InvariantCulture) };
        }

        var items = flips.Select(Flip).ToList();
        items.Add(new TransactWriteItem
        {
            Update = new Update
            {
                TableName = _usersTable,
                Key = new Dictionary<string, AttributeValue> { ["userId"] = new() { S = userId } },
                UpdateExpression = "SET #role = :newRole, #updatedAt = :now, #rs = :sum, #rc = :count, #raa = :now",
                ConditionExpression = condition,
                ExpressionAttributeNames = new Dictionary<string, string>
                {
                    ["#role"] = "role",
                    ["#updatedAt"] = "updatedAt",
                    ["#rs"] = "ratingSum",
                    ["#rc"] = "ratingCount",
                    ["#raa"] = "ratingsAggregatedAt"
                },
                ExpressionAttributeValues = values
            }
        });

        await _dynamoDb.TransactWriteItemsAsync(new TransactWriteItemsRequest { TransactItems = items });
    }

    /// <summary>One flag change, conditioned on the flag read (absent stays absent until this write).</summary>
    private TransactWriteItem Flip((string RatingId, bool? Was, bool Target) flip)
    {
        var values = new Dictionary<string, AttributeValue>
        {
            [":ia"] = new() { BOOL = flip.Target, IsBOOLSet = true }
        };
        string condition;
        if (flip.Was is { } was)
        {
            condition = "attribute_exists(ratingId) AND #ia = :was";
            values[":was"] = new AttributeValue { BOOL = was, IsBOOLSet = true };
        }
        else
        {
            condition = "attribute_exists(ratingId) AND attribute_not_exists(#ia)";
        }

        return new TransactWriteItem
        {
            Update = new Update
            {
                TableName = _ratingsTable,
                Key = new Dictionary<string, AttributeValue> { ["ratingId"] = new() { S = flip.RatingId } },
                UpdateExpression = "SET #ia = :ia",
                ConditionExpression = condition,
                ExpressionAttributeNames = new Dictionary<string, string> { ["#ia"] = RatingRepository.InAggregateField },
                ExpressionAttributeValues = values
            }
        };
    }
}

/// <summary>What <see cref="RatingRoleRebuild.ChangeRoleAsync"/> did.</summary>
public enum RoleChangeOutcome
{
    /// <summary>The user has no row; nothing was written.</summary>
    NoUser,

    /// <summary>The role, its aggregate and every flag are written.</summary>
    Changed,

    /// <summary>
    /// The role and its exact aggregate are written; flips beyond the users row's transaction kept losing their
    /// races, so some ratings still hold the old role's <c>inAggregate</c>. The next change of the user sets them.
    /// </summary>
    ChangedFlagsLeft
}
