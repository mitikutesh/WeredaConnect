using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// GET /orders and GET /orders/{id} Lambda handler.
/// Provides read-only access to orders.
/// Create/update operations are handled through /sync endpoint.
///
/// Endpoints:
/// - GET /orders - Query orders with optional filters (buyerId, farmerId, truckerId, status, listingId)
/// - GET /orders/{id} - Get a single order by ID
///
/// Error codes:
/// - 400: ORDER_VALIDATION - Invalid query parameters
/// - 404: ORDER_NOT_FOUND - Order does not exist
/// - 500: ORDER_SERVER_ERROR - Unexpected server failure
///
/// ESC-48: every order carries <c>contactOpen</c>, and a party of an order whose contact is open
/// also gets the parties' phone numbers, read from the users table at request time (orders store
/// none). A failed phone read leaves the numbers out; it never fails the order read.
///
/// FUP-370: a party of an order whose drop-off waits for T9 also gets <c>dropoffConfirmAt</c>, computed
/// with this container's order timings (<see cref="DropoffJudgement.ConfirmAtFor"/>).
/// </summary>
public class OrderFunction
{
    private readonly IOrderRepository _orderRepo;
    private readonly IUserRepository? _userRepo;

    // FUP-111: a party filter naming another user writes ROLE_FORBIDDEN. Null without FRAUD_SIGNALS_TABLE.
    private readonly IFraudDetectionService? _fraudService;

    private static readonly IReadOnlyDictionary<string, string> NoPhones = new Dictionary<string, string>();

    /// <summary>
    /// FUP-370: the drop-off judgement runs (<c>dropoffClassification</c> with <c>COMMITMENTS_ENABLED</c>, as in
    /// the sync and the order cron). Off, no order carries <c>dropoffConfirmAt</c>.
    /// </summary>
    internal bool DropoffJudgementOn { get; init; } = OrderCommitment.IsEnabled && DropoffJudgement.IsEnabled;

    /// <summary>FUP-370: the order timings T9 is computed with; this container's SSM values (tests set others).</summary>
    internal Func<OrderTimings> OrderTimingsSource { get; init; } = static () => OrderTimings.Current;

    /// <summary>
    /// WC-281 (lite-mode.md section 3): <c>PAYMENTS_ENABLED</c>. Off, the buyer and the farmer of a
    /// request get each other's phone only while it is accepted or settled, and never when either
    /// has blocked the other (<see cref="MapLiteOrder"/>). Defaults to the env flag; tests set it.
    /// </summary>
    internal bool PaymentsEnabled { get; init; } = LiteFlags.PaymentsEnabled;

    /// <summary>The timings for <c>dropoffConfirmAt</c>, or null while the judgement is off.</summary>
    private Func<OrderTimings>? DropoffTimings => DropoffJudgementOn ? OrderTimingsSource : null;

    /// <summary>
    /// Default constructor for Lambda runtime.
    /// Reads table names from environment variables.
    /// </summary>
    public OrderFunction()
    {
        var ordersTable = Environment.GetEnvironmentVariable("ORDERS_TABLE")
                          ?? throw new InvalidOperationException("ORDERS_TABLE is not set.");

        var dynamoDb = new AmazonDynamoDBClient();
        _orderRepo = new OrderRepository(dynamoDb, ordersTable);

        // Without the users table no phone is ever returned (fail closed), and orders still load.
        var usersTable = Environment.GetEnvironmentVariable("USERS_TABLE");
        _userRepo = string.IsNullOrEmpty(usersTable) ? null : new UserRepository(dynamoDb, usersTable);

        var fraudSignalsTable = Environment.GetEnvironmentVariable("FRAUD_SIGNALS_TABLE");
        _fraudService = string.IsNullOrEmpty(fraudSignalsTable)
            ? null
            : new FraudDetectionService(dynamoDb, "", fraudSignalsTable, new RateLimitRepository(dynamoDb, ""));
    }

    /// <summary>
    /// Constructor for testing with mocked dependencies.
    /// </summary>
    public OrderFunction(
        IOrderRepository orderRepo, IUserRepository? userRepo = null, IFraudDetectionService? fraudService = null)
    {
        _orderRepo = orderRepo ?? throw new ArgumentNullException(nameof(orderRepo));
        _userRepo = userRepo;
        _fraudService = fraudService;
    }

    public async Task<APIGatewayProxyResponse> FunctionHandler(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        context.Logger.LogInformation($"OrderFunction invoked: {request.HttpMethod} {request.Path}");

        return request.HttpMethod switch
        {
            "GET" when request.PathParameters?.ContainsKey("id") == true
                => await HandleGetOrderByIdAsync(request, context),
            "GET" => await HandleGetOrdersAsync(request, context),
            _ => LambdaResponse.Error(405, "ORDER_VALIDATION", "Method not allowed.")
        };
    }

    /// <summary>
    /// GET /orders - Query orders with optional filters.
    /// Query parameters: buyerId, farmerId, truckerId, status, listingId, limit, nextToken.
    /// Without a party filter the list is scoped to the caller by their role claim.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleGetOrdersAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        var queryParams = request.QueryStringParameters ?? new Dictionary<string, string>();

        queryParams.TryGetValue("buyerId", out var buyerId);
        queryParams.TryGetValue("farmerId", out var farmerId);
        queryParams.TryGetValue("truckerId", out var truckerId);
        queryParams.TryGetValue("status", out var status);
        queryParams.TryGetValue("listingId", out var listingId);

        // Parse limit (default 20, max 50)
        var limit = 20;
        if (queryParams.TryGetValue("limit", out var limitStr))
        {
            if (!int.TryParse(limitStr, out limit) || limit < 1 || limit > 50)
            {
                return LambdaResponse.Error(400, "ORDER_VALIDATION",
                    "Invalid limit parameter. Must be between 1 and 50.");
            }
        }

        // Parse nextToken
        Dictionary<string, AttributeValue>? exclusiveStartKey = null;
        if (queryParams.TryGetValue("nextToken", out var nextToken) && !string.IsNullOrEmpty(nextToken))
        {
            exclusiveStartKey = PaginationTokenHelper.DecodeNextToken(nextToken);
            if (exclusiveStartKey == null)
            {
                return LambdaResponse.Error(400, "ORDER_VALIDATION", "Invalid or tampered nextToken parameter.");
            }
        }

        // Authorization: user must be authenticated
        var authenticatedUserId = AuthHelper.GetUserId(request);
        if (string.IsNullOrEmpty(authenticatedUserId))
        {
            return LambdaResponse.Error(401, "UNAUTHORIZED", "Authentication required.");
        }

        // Security: users can only query orders they participate in
        foreach (var (name, value) in new[] { ("buyerId", buyerId), ("farmerId", farmerId), ("truckerId", truckerId) })
        {
            if (!string.IsNullOrEmpty(value) && value != authenticatedUserId)
            {
                // FUP-111: the apps send the caller's own id here, so another user's is a probe. A refused
                // GET /orders/{id} is not a source: a push for another account on a shared phone reads it.
                await ReadRefusalSignal.RecordAsync(_fraudService, request, value, "user",
                    $"ORDER_FORBIDDEN: GET /orders named another user's id as {name}.", context);
                return LambdaResponse.Error(403, "ORDER_FORBIDDEN",
                    "You can only query your own orders.");
            }
        }

        // Default: no party filter given, so scope by the caller's role claim
        // (SIM-16). This used to assume buyer, so a farmer or trucker reading
        // GET /orders without farmerId=/truckerId= silently got [].
        if (string.IsNullOrEmpty(buyerId) && string.IsNullOrEmpty(farmerId) && string.IsNullOrEmpty(truckerId))
        {
            switch (AuthHelper.GetRole(request))
            {
                case "farmer":
                    farmerId = authenticatedUserId;
                    break;
                case "trucker":
                    truckerId = authenticatedUserId;
                    break;
                default:
                    buyerId = authenticatedUserId;
                    break;
            }
        }

        try
        {
            var queryResult = await _orderRepo.QueryOrdersAsync(
                buyerId, farmerId, truckerId, status, listingId, limit, exclusiveStartKey);

            List<OrderDto> orders;
            if (PaymentsEnabled)
            {
                var phones = await ReadPartyPhonesAsync(queryResult.Items, authenticatedUserId, context);
                orders = queryResult.Items
                    .Select(i => IsParty(i, authenticatedUserId)
                        ? MapToOrderDto(i, phones, authenticatedUserId, DropoffTimings)
                        : MapToOrderDto(i, null))
                    .ToList();
            }
            else
            {
                var cards = await ReadLiteContactCardsAsync(queryResult.Items, authenticatedUserId, context);
                orders = queryResult.Items.Select(i => MapLiteOrder(i, cards, authenticatedUserId)).ToList();
            }

            string? nextTokenResponse = null;
            if (queryResult.LastEvaluatedKey != null)
            {
                nextTokenResponse = PaginationTokenHelper.EncodeNextToken(queryResult.LastEvaluatedKey);
            }

            var response = new GetOrdersResponse
            {
                Orders = orders,
                NextToken = nextTokenResponse
            };

            return LambdaResponse.Ok(response, AppJsonContext.Default.GetOrdersResponse);
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"Error querying orders: [{ex.GetType().Name}]");
            return LambdaResponse.Error(500, "ORDER_SERVER_ERROR", "Failed to query orders.");
        }
    }

    /// <summary>
    /// GET /orders/{id} - Get a single order by ID.
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleGetOrderByIdAsync(
        APIGatewayProxyRequest request,
        ILambdaContext context)
    {
        if (!request.PathParameters.TryGetValue("id", out var orderId) || string.IsNullOrEmpty(orderId))
        {
            return LambdaResponse.Error(400, "ORDER_VALIDATION", "Missing order ID in path.");
        }

        // Authorization
        var authenticatedUserId = AuthHelper.GetUserId(request);
        if (string.IsNullOrEmpty(authenticatedUserId))
        {
            return LambdaResponse.Error(401, "UNAUTHORIZED", "Authentication required.");
        }

        try
        {
            var order = await _orderRepo.GetByIdAsync(orderId);

            if (order == null)
            {
                return LambdaResponse.Error(404, "ORDER_NOT_FOUND", "Order not found.");
            }

            // Authorization: only participants of this order can view it
            var orderBuyerId = order.TryGetValue("buyerId", out var bid) ? bid?.ToString() : null;
            var orderFarmerId = order.TryGetValue("farmerId", out var fid) ? fid?.ToString() : null;
            var orderTruckerId = order.TryGetValue("truckerId", out var tid) ? tid?.ToString() : null;

            if (authenticatedUserId != orderBuyerId && authenticatedUserId != orderFarmerId
                && authenticatedUserId != orderTruckerId)
            {
                return LambdaResponse.Error(403, "ORDER_FORBIDDEN",
                    "You are not authorized to view this order.");
            }

            OrderDto orderDto;
            if (PaymentsEnabled)
            {
                var phones = await ReadPartyPhonesAsync(new[] { order }, authenticatedUserId, context);
                orderDto = MapToOrderDto(order, phones, authenticatedUserId, DropoffTimings);
            }
            else
            {
                orderDto = MapLiteOrder(
                    order, await ReadLiteContactCardsAsync(new[] { order }, authenticatedUserId, context), authenticatedUserId);
            }
            var response = new GetOrderResponse { Order = orderDto };

            return LambdaResponse.Ok(response, AppJsonContext.Default.GetOrderResponse);
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"Error getting order {orderId}: [{ex.GetType().Name}]");
            return LambdaResponse.Error(500, "ORDER_SERVER_ERROR", "Failed to retrieve order.");
        }
    }

    private static bool IsParty(Dictionary<string, object> order, string userId)
        => GetStringOrNull(order, "buyerId") == userId
           || GetStringOrNull(order, "farmerId") == userId
           || GetStringOrNull(order, "truckerId") == userId;

    /// <summary>
    /// ESC-48: the phone numbers of the parties the caller may reach on its orders whose contact is
    /// open, in one batched read (ESC-15: the trucker's number only once they committed, and a trucker
    /// caller gets any number only then). Empty when there is none, when the users table is not
    /// configured, or when the read fails (logged without any number).
    /// </summary>
    private async Task<IReadOnlyDictionary<string, string>> ReadPartyPhonesAsync(
        IEnumerable<Dictionary<string, object>> orders, string callerId, ILambdaContext context)
    {
        if (_userRepo == null)
        {
            return NoPhones;
        }

        var userIds = orders
            .Where(o => ContactReveal.IsOpenFor(o, callerId))
            .SelectMany(o => ContactReveal.IsTruckerOpen(o)
                ? new[] { GetStringOrNull(o, "buyerId"), GetStringOrNull(o, "farmerId"), GetStringOrNull(o, "truckerId") }
                : new[] { GetStringOrNull(o, "buyerId"), GetStringOrNull(o, "farmerId") })
            .OfType<string>()
            .Where(id => id.Length > 0)
            .Distinct(StringComparer.Ordinal)
            .ToList();
        if (userIds.Count == 0)
        {
            return NoPhones;
        }

        try
        {
            return await _userRepo.GetPhoneNumbersAsync(userIds);
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning($"Order contact phones could not be read: [{ex.GetType().Name}]");
            return NoPhones;
        }
    }

    private static readonly IReadOnlyDictionary<string, UserContactCard> NoCards = new Dictionary<string, UserContactCard>();

    /// <summary>
    /// WC-281 (lite-mode.md 1.1.0 section 3): the phone and the block list of the buyer and the farmer
    /// of the caller's requests that are <c>accepted</c> or <c>settled</c>, in one batched read. Empty
    /// when there is none, when the users table is not configured, or when the read fails (logged
    /// without any number): no phone is then shown.
    /// </summary>
    private async Task<IReadOnlyDictionary<string, UserContactCard>> ReadLiteContactCardsAsync(
        IEnumerable<Dictionary<string, object>> orders, string callerId, ILambdaContext context)
    {
        if (_userRepo == null)
        {
            return NoCards;
        }

        var userIds = orders
            .Where(o => LiteRequests.IsPhoneOpenFor(o, callerId))
            .SelectMany(o => new[] { GetStringOrNull(o, "buyerId"), GetStringOrNull(o, "farmerId") })
            .OfType<string>()
            .Where(id => id.Length > 0)
            .Distinct(StringComparer.Ordinal)
            .ToList();
        if (userIds.Count == 0)
        {
            return NoCards;
        }

        try
        {
            return await _userRepo.GetContactCardsAsync(userIds);
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning($"Request contact phones could not be read: [{ex.GetType().Name}]");
            return NoCards;
        }
    }

    /// <summary>
    /// WC-281 (lite-mode.md 1.1.0 section 3): a request as its caller reads it. The buyer and the
    /// farmer each get the other's phone (and <c>contactOpen</c>) only while the request is
    /// <c>accepted</c> or <c>settled</c>, only when both cards were read, and never when either has
    /// blocked the other. A <c>created</c> request carries no phone: the buyer uses the counted and
    /// audited reveal call on the listing. A trucker's phone is never returned.
    /// </summary>
    internal static OrderDto MapLiteOrder(
        Dictionary<string, object> item, IReadOnlyDictionary<string, UserContactCard> cards, string callerId)
    {
        var dto = MapToOrderDto(item, null, callerId, lite: true);
        var buyerId = GetStringOrNull(item, "buyerId") ?? "";
        var farmerId = GetStringOrNull(item, "farmerId") ?? "";
        var open = LiteRequests.IsPhoneOpenFor(item, callerId)
                   && cards.TryGetValue(buyerId, out var buyer)
                   && cards.TryGetValue(farmerId, out var farmer)
                   && !buyer.BlockedUserIds.Contains(farmerId)
                   && !farmer.BlockedUserIds.Contains(buyerId);
        return open
            ? dto with { ContactOpen = true, BuyerPhone = cards[buyerId].Phone, FarmerPhone = cards[farmerId].Phone }
            : dto with { ContactOpen = false };
    }

    /// <summary>
    /// Map a DynamoDB item dictionary to an OrderDto, without phone numbers (the admin transaction view).
    /// The admin reads the drop-off note (LT-12) and the order's own drop-off point (LT-14) as dispute
    /// evidence.
    /// </summary>
    internal static OrderDto MapToOrderDto(Dictionary<string, object> item)
        => MapToOrderDto(item, null) with
        {
            DropoffNote = OrderDropoffNote.Of(item),
            DeliveryLatitude = OrderDeliveryLocation.Of(item)?.Latitude,
            DeliveryLongitude = OrderDeliveryLocation.Of(item)?.Longitude
        };

    /// <summary>
    /// Map a DynamoDB item dictionary to an OrderDto. <paramref name="phones"/> (user id to phone) fills
    /// the parties' numbers only when the order's contact is open for <paramref name="callerId"/> (a
    /// party; pass null phones for a caller who is not one). ESC-15: the trucker's number is filled only
    /// once the trucker committed, and a trucker caller's <c>contactOpen</c> is their own
    /// (<see cref="ContactReveal.IsTruckerOpen"/>); without a caller it is the buyer-farmer contact.
    /// LT-12: the drop-off note only for a caller who may read it (<see cref="OrderDropoffNote.VisibleTo"/>),
    /// never without one; LT-14: the order's own drop-off point by the same rule. FUP-370: T9
    /// (<c>dropoffConfirmAt</c>) only for a party, computed with <paramref name="dropoffTimings"/> (null: the
    /// judgement is off, or the admin view).
    /// </summary>
    internal static OrderDto MapToOrderDto(
        Dictionary<string, object> item, IReadOnlyDictionary<string, string>? phones, string? callerId = null,
        Func<OrderTimings>? dropoffTimings = null, bool lite = false)
    {
        // WC-281: in Lite the phones and contactOpen are decided by MapLiteOrder (the block lists
        // are needed), so nothing is open here.
        var contactOpen = !lite
            && (callerId == null ? ContactReveal.IsOpen(item) : ContactReveal.IsOpenFor(item, callerId));
        var truckerOpen = !lite && ContactReveal.IsTruckerOpen(item);
        string? PhoneOf(string idKey)
            => contactOpen && phones != null
               && (idKey != "truckerId" || truckerOpen)
               && GetStringOrNull(item, idKey) is { Length: > 0 } id
               && phones.TryGetValue(id, out var phone)
                ? phone
                : null;

        return new OrderDto
        {
            OrderId = GetString(item, "orderId"),
            ListingId = GetString(item, "listingId"),
            BuyerId = GetString(item, "buyerId"),
            FarmerId = GetString(item, "farmerId"),
            BuyerName = GetString(item, "buyerName"),
            FarmerName = GetString(item, "farmerName"),
            CropType = GetString(item, "cropType"),
            Quantity = GetDouble(item, "quantity"),
            PricePerUnit = GetDouble(item, "pricePerUnit"),
            CropCost = GetDouble(item, "cropCost"),
            TripId = GetStringOrNull(item, "tripId"),
            TruckerId = GetStringOrNull(item, "truckerId"),
            TruckerName = GetStringOrNull(item, "truckerName"),
            PickupPlace = GetStringOrNull(item, "pickupPlace"),
            DropoffPlace = GetStringOrNull(item, "dropoffPlace"),
            DropoffNote = OrderDropoffNote.For(item, callerId),
            DeliveryLatitude = OrderDeliveryLocation.For(item, callerId)?.Latitude,
            DeliveryLongitude = OrderDeliveryLocation.For(item, callerId)?.Longitude,
            TransportCost = GetDoubleOrNull(item, "transportCost"),
            CommissionRate = GetDouble(item, "commissionRate"),
            CommissionAmount = GetDouble(item, "commissionAmount"),
            OrderTotal = GetDouble(item, "orderTotal"),
            PaymentMethod = GetStringOrNull(item, "paymentMethod"),
            CbeTransactionId = GetStringOrNull(item, "cbeTransactionId"),
            PaymentVerifiedAt = GetStringOrNull(item, "paymentVerifiedAt"),
            Status = GetString(item, "status"),
            CreatedAt = GetString(item, "createdAt"),
            UpdatedAt = GetString(item, "updatedAt"),
            Version = GetInt(item, "version"),
            RespondedAt = GetStringOrNull(item, "respondedAt"),
            RejectionReason = GetStringOrNull(item, "rejectionReason"),
            CancelledAt = GetStringOrNull(item, "cancelledAt"),
            CancelReason = GetStringOrNull(item, "cancelReason"),
            PickupDeadlineAt = GetStringOrNull(item, PickupDeadline.Field),
            AdminQueueReason = GetStringOrNull(item, AdminQueueFields.Reason),
            AdminQueuedAt = GetStringOrNull(item, AdminQueueFields.QueuedAt),
            Fulfillment = GetStringOrNull(item, OrderCommitment.FulfillmentField),
            PickupDate = GetStringOrNull(item, OrderCommitment.PickupDateField),
            FarmerResponse = GetStringOrNull(item, OrderCommitment.FarmerResponseField),
            FarmerRespondedAt = GetStringOrNull(item, OrderCommitment.FarmerRespondedAtField),
            FarmerDeadlineAt = GetStringOrNull(item, OrderCommitment.FarmerDeadlineAtField),
            TruckerResponse = GetStringOrNull(item, OrderCommitment.TruckerResponseField),
            TruckerAskedAt = GetStringOrNull(item, OrderCommitment.TruckerAskedAtField),
            TruckerRespondedAt = GetStringOrNull(item, OrderCommitment.TruckerRespondedAtField),
            TruckerDeadlineAt = GetStringOrNull(item, OrderCommitment.TruckerDeadlineAtField),
            BuyerChoiceDeadlineAt = GetStringOrNull(item, OrderCommitment.BuyerChoiceDeadlineAtField),
            TransportFailure = GetStringOrNull(item, OrderCommitment.TransportFailureField),
            DeclineReason = GetStringOrNull(item, OrderCommitment.DeclineReasonField),
            CancelledBy = GetStringOrNull(item, OrderCommitment.CancelledByField),
            SettledAt = lite ? GetStringOrNull(item, LiteRequests.SettledAtField) : null,
            FaultParty = GetStringOrNull(item, OrderCommitment.FaultPartyField),
            PickupJudgement = GetStringOrNull(item, PickupJudgement.Field),
            PickupJudgedAt = GetStringOrNull(item, PickupJudgement.JudgedAtField),
            CheckIns = PickupJudgement.ViewOf(item),
            DropoffJudgement = GetStringOrNull(item, DropoffJudgement.Field),
            DropoffJudgedAt = GetStringOrNull(item, DropoffJudgement.JudgedAtField),
            DropoffDeadlineAt = GetStringOrNull(item, DropoffJudgement.DeadlineField),
            DropoffConfirmAt = DropoffJudgement.ConfirmAtFor(item, callerId, dropoffTimings),
            DisputeReason = GetStringOrNull(item, DropoffJudgement.DisputeReasonField),
            ContactOpen = contactOpen,
            BuyerPhone = PhoneOf("buyerId"),
            FarmerPhone = PhoneOf("farmerId"),
            TruckerPhone = PhoneOf("truckerId")
        };
    }

    private static string GetString(Dictionary<string, object> item, string key)
        => item.TryGetValue(key, out var value) ? value.ToString() ?? "" : "";

    private static string? GetStringOrNull(Dictionary<string, object> item, string key)
        => item.TryGetValue(key, out var value) ? value.ToString() : null;

    private static int GetInt(Dictionary<string, object> item, string key)
    {
        if (!item.TryGetValue(key, out var value))
        {
            return 0;
        }

        return value switch
        {
            int i => i,
            string s => int.TryParse(s, out var result) ? result : 0,
            _ => 0
        };
    }

    private static double GetDouble(Dictionary<string, object> item, string key)
    {
        if (!item.TryGetValue(key, out var value))
        {
            return 0.0;
        }

        return value switch
        {
            double d => d,
            float f => f,
            decimal dec => (double)dec,
            string s => double.TryParse(s, System.Globalization.NumberStyles.Any,
                System.Globalization.CultureInfo.InvariantCulture, out var result) ? result : 0.0,
            _ => 0.0
        };
    }

    private static double? GetDoubleOrNull(Dictionary<string, object> item, string key)
    {
        if (!item.TryGetValue(key, out var value))
        {
            return null;
        }

        return value switch
        {
            double d => d,
            float f => f,
            decimal dec => (double)dec,
            string s => double.TryParse(s, System.Globalization.NumberStyles.Any,
                System.Globalization.CultureInfo.InvariantCulture, out var result) ? result : null,
            _ => null
        };
    }
}
