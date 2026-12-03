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
/// counts) and the <c>inAggregate</c> flags that must change. The last transaction <c>SET</c>s the role,
/// <c>ratingSum</c>, <c>ratingCount</c> and <c>ratingsAggregatedAt</c> on the users row, conditioned on the
/// role and the count it read, so a rating created meanwhile cancels it and the change starts again from a
/// fresh read. Each flip is conditioned on the flag it read, so a concurrent heal or backfill cancels it
/// too. Up to <see cref="RatingsPerTransaction"/> flips go with the users row, which covers any account
/// in practice; more go in earlier flip-only transactions. The sum never depends on the flags, so a change
/// that stops between them leaves the old role's exact aggregate on the row and the next change rebuilds
/// it from the ratings again.
/// </summary>
public sealed class RatingRoleRebuild
{
    /// <summary>Reads and writes before a change that keeps losing races gives up (the admin retries).</summary>
    public const int MaxAttempts = 3;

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
    /// that role. False when the user has no row. Throws <see cref="TransactionCanceledException"/> when
    /// <see cref="MaxAttempts"/> attempts all lost a race; nothing of the last attempt was written.
    /// </summary>
    public async Task<bool> ChangeRoleAsync(string userId, string newRole, string now)
    {
        for (var attempt = 1; ; attempt++)
        {
            var user = await ReadUserAsync(userId);
            if (user == null)
            {
                return false;
            }

            var plan = Plan(await QueryRatingsAsync(userId), newRole);
            try
            {
                await WriteAsync(userId, newRole, now, user.Value.Role, user.Value.RatingCount, plan);
                return true;
            }
            catch (TransactionCanceledException) when (attempt < MaxAttempts)
            {
                // A rating created, a flag set or the role changed since the read, or the row is gone: read again.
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

    private async Task WriteAsync(
        string userId, string newRole, string now, string? readRole, long? readCount,
        (long Sum, long Count, List<(string RatingId, bool? Was, bool Target)> Flips) plan)
    {
        var chunks = plan.Flips.Chunk(RatingsPerTransaction).ToList();
        var last = chunks.Count == 0 ? Array.Empty<(string, bool?, bool)>() : chunks[^1];

        // More flips than one transaction holds: the earlier ones first, the users row last.
        foreach (var chunk in chunks.Take(Math.Max(0, chunks.Count - 1)))
        {
            await _dynamoDb.TransactWriteItemsAsync(new TransactWriteItemsRequest
            {
                TransactItems = chunk.Select(Flip).ToList()
            });
        }

        var values = new Dictionary<string, AttributeValue>
        {
            [":newRole"] = new() { S = newRole },
            [":now"] = new() { S = now },
            [":sum"] = new() { N = plan.Sum.ToString(CultureInfo.InvariantCulture) },
            [":count"] = new() { N = plan.Count.ToString(CultureInfo.InvariantCulture) }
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

        var items = last.Select(Flip).ToList();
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
