using System.Text;
using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Runtime;
using WeredaConnect.Server.Data;
using Xunit;

namespace WeredaConnect.Server.Tests.Integration;

/// <summary>
/// WC-281: the tables of a Lite deployment for <see cref="LiteJourneyDynamoDbTests"/>, with the
/// deployed key schemas and indexes (<c>infra/lib/stacks/database-stack.ts</c>). The shared
/// <see cref="LocalDynamoDbFixture"/> has no messages, sync-metadata, rate-limits, listing-reports,
/// notifications, device-tokens or match-events table and lacks some indexes the read handlers
/// query (the orders' farmer index, the crops' crop type index), so the journey has its own set.
/// It is also its own set because the order cron reads whole status partitions. Uniquely named per
/// run and deleted afterwards; the names keep the deployed suffixes (the stream handlers tell the
/// table from the ARN's suffix).
/// </summary>
public sealed class LiteJourneyTables : IAsyncLifetime
{
    private readonly string _prefix = $"lj{Guid.NewGuid().ToString("N")[..8]}";
    private readonly List<string> _created = new();

    public IAmazonDynamoDB Client { get; private set; } = null!;

    public string Users => $"{_prefix}-users";
    public string RateLimits => $"{_prefix}-rate-limits";
    public string Crops => $"{_prefix}-crops";
    public string Trips => $"{_prefix}-trips";
    public string SyncMetadata => $"{_prefix}-sync-metadata";
    public string Deliveries => $"{_prefix}-deliveries";
    public string Escrows => $"{_prefix}-escrows";
    public string EscrowAudit => $"{_prefix}-escrow-audit";
    public string EscrowLedger => $"{_prefix}-escrow-ledger";
    public string EscrowIdempotency => $"{_prefix}-escrow-idempotency";
    public string TransactionAudit => $"{_prefix}-transaction-audit";
    public string FraudSignals => $"{_prefix}-fraud-signals";
    public string Orders => $"{_prefix}-orders";
    public string Intents => $"{_prefix}-intents";
    public string DeviceTokens => $"{_prefix}-device-tokens";
    public string MatchEvents => $"{_prefix}-match-events";
    public string Ratings => $"{_prefix}-ratings";
    public string Messages => $"{_prefix}-messages";
    public string Notifications => $"{_prefix}-notifications";
    public string ListingReports => $"{_prefix}-listing-reports";
    public string ReputationEvents => $"{_prefix}-reputation-events";
    public string TripLocations => $"{_prefix}-trip-locations";
    public string QrSecrets => $"{_prefix}-delivery-qr-secrets";

    /// <summary>The stream ARN a record of <paramref name="table"/> carries.</summary>
    public static string StreamArn(string table) => $"arn:aws:dynamodb:eu-north-1:000000000000:table/{table}/stream/2026-12-25T00:00:00.000";

    public AccountDeletionTables DeletionTables => new()
    {
        Users = Users,
        Crops = Crops,
        Trips = Trips,
        Orders = Orders,
        Deliveries = Deliveries,
        Escrows = Escrows,
        EscrowAudit = EscrowAudit,
        EscrowIdempotency = EscrowIdempotency,
        Ratings = Ratings,
        Messages = Messages,
        Intents = Intents,
        MatchEvents = MatchEvents,
        DeviceTokens = DeviceTokens,
        Notifications = Notifications,
        ReputationEvents = ReputationEvents
    };

    public async Task InitializeAsync()
    {
        var endpoint = LocalDynamoDbEnvironment.Endpoint;
        if (endpoint == null)
        {
            if (LocalDynamoDbEnvironment.Required)
            {
                throw new InvalidOperationException("REQUIRE_LOCALSTACK is set but AWS_ENDPOINT_URL is not.");
            }

            return; // every test of the class is skipped
        }

        Client = new AmazonDynamoDBClient(new BasicAWSCredentials("test", "test"), new AmazonDynamoDBConfig
        {
            ServiceURL = endpoint,
            AuthenticationRegion = Environment.GetEnvironmentVariable("AWS_DEFAULT_REGION") ?? "us-east-1"
        });

        await Task.WhenAll(
            CreateAsync(Users, ("userId", null),
                ("PhoneIndex", "phoneNumber", null), ("RoleWaredaIndex", "role", "woreda"), ("FaydaIdIndex", "faydaId", null)),
            CreateAsync(RateLimits, ("pk", "sk")),
            CreateAsync(Crops, ("cropId", "createdAt"),
                ("StatusCreatedAtIndex", "status", "createdAt"), ("FarmerIdCreatedAtIndex", "farmerId", "createdAt"),
                ("CropTypeCreatedAtIndex", "cropType", "createdAt")),
            CreateAsync(Trips, ("tripId", "createdAt"),
                ("StatusDepartureDateIndex", "status", "departureDate"), ("TruckerIdCreatedAtIndex", "truckerId", "createdAt")),
            CreateAsync(SyncMetadata, ("idempotencyKey", "timestamp")),
            CreateAsync(Deliveries, ("deliveryId", "tripId"),
                ("ListingIndex", "listingId", "createdAt"), ("StatusIndex", "status", "confirmedAt"),
                ("StatusCreatedAtIndex", "status", "createdAt"), ("TripIdIndex", "tripId", "createdAt"),
                ("ParticipantIndex", "participantId", "createdAt"), ("FarmerIdCreatedAtIndex", "farmerId", "createdAt"),
                ("TruckerIdCreatedAtIndex", "truckerId", "createdAt")),
            CreateAsync(Escrows, ("escrowId", "createdAt"),
                ("DeliveryIndex", "deliveryId", "createdAt"), ("BuyerStatusIndex", "buyerId", "createdAt"),
                ("FarmerStatusIndex", "farmerId", "createdAt"), ("TruckerStatusIndex", "truckerId", "createdAt"),
                ("StatusExpiresIndex", "status", "expiresAt"), ("OrderIndex", "orderId", "createdAt"),
                ("ManualPayoutIndex", "manualPayout", "manualPayoutQueuedAt")),
            CreateAsync(EscrowAudit, ("escrowId", "timestamp")),
            CreateAsync(EscrowLedger, ("escrowId", "ref"), ("LedgerOpenIndex", "openStatus", "dueAt")),
            CreateAsync(EscrowIdempotency, ("idempotencyKey", null), ("InboxReplayIndex", "inboxReplay", "inboxReplayAt")),
            CreateAsync(TransactionAudit, ("transactionId", "timestamp"), ("EntityIndex", "entityId", "timestamp")),
            CreateAsync(FraudSignals, ("userId", "signalKey"), ("StatusCreatedAtIndex", "status", "createdAt")),
            CreateAsync(Orders, ("orderId", "createdAt"),
                ("BuyerIdCreatedAtIndex", "buyerId", "createdAt"), ("FarmerIdCreatedAtIndex", "farmerId", "createdAt"),
                ("StatusCreatedAtIndex", "status", "createdAt"), ("ListingIdIndex", "listingId", "createdAt"),
                ("TripIdIndex", "tripId", "createdAt"), ("TruckerIdCreatedAtIndex", "truckerId", "createdAt"),
                ("AdminQueueIndex", "adminQueue", "adminQueuedAt"), ("DeadlineIndex", "deadlineShard", "nextDeadlineAt")),
            CreateAsync(Intents, ("buyerId", "intentId"), ("CropTypeStatusIndex", "cropType", "intentId")),
            CreateAsync(DeviceTokens, ("userId", "endpointArn")),
            CreateAsync(MatchEvents, ("intentId", "eventId")),
            CreateAsync(Ratings, ("ratingId", null), ("RateeIdCreatedAtIndex", "rateeId", "createdAt")),
            CreateAsync(Messages, ("messageId", null),
                ("ConversationIdCreatedAtIndex", "conversationId", "createdAt"),
                ("RecipientIdCreatedAtIndex", "recipientId", "createdAt"), ("SenderIdCreatedAtIndex", "senderId", "createdAt")),
            CreateNotificationsAsync(),
            CreateAsync(ListingReports, ("listingId", "reporterId"), ("StatusCreatedAtIndex", "status", "createdAt")),
            CreateAsync(ReputationEvents, ("userId", "eventId"),
                ("AppealStatusIndex", "appealStatus", "appealedAt"), ("DueIndex", "dueDay", "dueAt")),
            CreateAsync(TripLocations, ("tripId", "sortKey")),
            CreateAsync(QrSecrets, ("deliveryId", null)));
    }

    public async Task DisposeAsync()
    {
        if (Client == null)
        {
            return;
        }

        foreach (var table in _created)
        {
            try
            {
                await Client.DeleteTableAsync(table);
            }
            catch (AmazonServiceException)
            {
                // Best-effort cleanup of a throwaway table.
            }
        }

        Client.Dispose();
    }

    /// <summary>Every row of a table (the journey's tables are small).</summary>
    public async Task<List<Dictionary<string, AttributeValue>>> ScanAsync(string table)
    {
        var rows = new List<Dictionary<string, AttributeValue>>();
        Dictionary<string, AttributeValue>? startKey = null;
        do
        {
            var page = await Client.ScanAsync(new ScanRequest { TableName = table, ExclusiveStartKey = startKey, ConsistentRead = true });
            rows.AddRange(page.Items);
            startKey = page.LastEvaluatedKey is { Count: > 0 } key ? key : null;
        }
        while (startKey != null);

        return rows;
    }

    private Task CreateAsync(
        string table, (string Hash, string? Range) key, params (string Name, string Hash, string? Range)[] indexes)
    {
        var attributes = new Dictionary<string, ScalarAttributeType>(StringComparer.Ordinal);
        var request = new CreateTableRequest
        {
            TableName = table,
            KeySchema = KeySchema(attributes, key.Hash, key.Range),
            BillingMode = BillingMode.PAY_PER_REQUEST
        };
        if (indexes.Length > 0)
        {
            request.GlobalSecondaryIndexes = indexes.Select(i => new GlobalSecondaryIndex
            {
                IndexName = i.Name,
                KeySchema = KeySchema(attributes, i.Hash, i.Range),
                Projection = new Projection { ProjectionType = ProjectionType.ALL }
            }).ToList();
        }

        request.AttributeDefinitions = attributes.Select(a => new AttributeDefinition(a.Key, a.Value)).ToList();
        return CreateAndWaitAsync(request);
    }

    /// <summary>The notifications table: its incremental pull reads a local index, which only exists from creation.</summary>
    private Task CreateNotificationsAsync()
    {
        var attributes = new Dictionary<string, ScalarAttributeType>(StringComparer.Ordinal);
        var request = new CreateTableRequest
        {
            TableName = Notifications,
            KeySchema = KeySchema(attributes, "userId", "sortKey"),
            BillingMode = BillingMode.PAY_PER_REQUEST,
            LocalSecondaryIndexes = new List<LocalSecondaryIndex>
            {
                new()
                {
                    IndexName = "WrittenAtIndex",
                    KeySchema = KeySchema(attributes, "userId", "writtenAt"),
                    Projection = new Projection { ProjectionType = ProjectionType.ALL }
                }
            }
        };
        request.AttributeDefinitions = attributes.Select(a => new AttributeDefinition(a.Key, a.Value)).ToList();
        return CreateAndWaitAsync(request);
    }

    private static List<KeySchemaElement> KeySchema(Dictionary<string, ScalarAttributeType> attributes, string hash, string? range)
    {
        attributes[hash] = ScalarAttributeType.S;
        var schema = new List<KeySchemaElement> { new(hash, KeyType.HASH) };
        if (range != null)
        {
            attributes[range] = ScalarAttributeType.S;
            schema.Add(new KeySchemaElement(range, KeyType.RANGE));
        }

        return schema;
    }

    private async Task CreateAndWaitAsync(CreateTableRequest request)
    {
        await Client.CreateTableAsync(request);
        lock (_created)
        {
            _created.Add(request.TableName);
        }

        for (var i = 0; i < 50; i++)
        {
            var described = await Client.DescribeTableAsync(request.TableName);
            if (described.Table.TableStatus == TableStatus.ACTIVE)
            {
                return;
            }

            await Task.Delay(100);
        }
    }
}

/// <summary>
/// WC-281: a DynamoDB stream event made from the rows a test read back from the table, in the JSON
/// the stream Lambdas receive (<c>{"S": ...}</c>, <c>{"N": ...}</c>, ...). The engine has no stream
/// to Lambda wiring locally, so the test hands the handler the record the stream would have carried.
/// </summary>
internal static class LiteStreamRecords
{
    public static Stream Batch(params string[] records)
        => new MemoryStream(Encoding.UTF8.GetBytes($"{{\"Records\":[{string.Join(",", records)}]}}"));

    /// <summary>One record: INSERT when <paramref name="oldImage"/> is null, else MODIFY.</summary>
    public static string Record(
        string table, string keyName, Dictionary<string, AttributeValue>? oldImage, Dictionary<string, AttributeValue> newImage, int sequence)
    {
        var sb = new StringBuilder();
        sb.Append("{\"eventID\":\"e-").Append(sequence).Append("\",\"eventName\":\"")
            .Append(oldImage == null ? "INSERT" : "MODIFY")
            .Append("\",\"eventSourceARN\":\"").Append(LiteJourneyTables.StreamArn(table)).Append("\",\"dynamodb\":{")
            .Append("\"Keys\":{\"").Append(keyName).Append("\":");
        Append(sb, newImage[keyName]);
        sb.Append("},\"SequenceNumber\":\"").Append(sequence).Append("\",\"ApproximateCreationDateTime\":")
            .Append(DateTimeOffset.UtcNow.ToUnixTimeSeconds());
        if (oldImage != null)
        {
            sb.Append(",\"OldImage\":");
            AppendMap(sb, oldImage);
        }

        sb.Append(",\"NewImage\":");
        AppendMap(sb, newImage);
        return sb.Append("}}").ToString();
    }

    private static void AppendMap(StringBuilder sb, Dictionary<string, AttributeValue> map)
    {
        sb.Append('{');
        var first = true;
        foreach (var (key, member) in map)
        {
            sb.Append(first ? "" : ",").Append(Quote(key)).Append(':');
            Append(sb, member);
            first = false;
        }

        sb.Append('}');
    }

    // The SDK may hand back empty collections for members that are not set, so the scalars go first.
    private static void Append(StringBuilder sb, AttributeValue value)
    {
        if (value.S != null)
        {
            sb.Append("{\"S\":").Append(Quote(value.S)).Append('}');
        }
        else if (value.N != null)
        {
            sb.Append("{\"N\":").Append(Quote(value.N)).Append('}');
        }
        else if (value.BOOL != null)
        {
            sb.Append("{\"BOOL\":").Append(value.BOOL == true ? "true" : "false").Append('}');
        }
        else if (value.NULL == true)
        {
            sb.Append("{\"NULL\":true}");
        }
        else if (value.L is { Count: > 0 })
        {
            sb.Append("{\"L\":[");
            for (var i = 0; i < value.L.Count; i++)
            {
                sb.Append(i == 0 ? "" : ",");
                Append(sb, value.L[i]);
            }

            sb.Append("]}");
        }
        else if (value.SS is { Count: > 0 })
        {
            sb.Append("{\"SS\":[").Append(string.Join(",", value.SS.Select(Quote))).Append("]}");
        }
        else
        {
            sb.Append("{\"M\":");
            AppendMap(sb, value.M ?? new Dictionary<string, AttributeValue>());
            sb.Append('}');
        }
    }

    private static string Quote(string text) => JsonSerializer.Serialize(text, AppJsonContext.Default.String);
}
