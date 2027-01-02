using System.Globalization;
using Amazon.DynamoDBv2.Model;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md): what the sync Lambda does differently when
/// <c>PAYMENTS_ENABLED</c> is <c>false</c> ("Lite"). Requests are orders without money, crop and trip
/// chat is open to buyers, a buyer asks for one listing phone at a time (<c>POST /contact/reveal</c>),
/// and the abuse controls (message caps, block user, report user) run. With the flag at its default
/// nothing in this file is reached.
/// </summary>
public partial class SyncFunction
{
    /// <summary>
    /// <c>PAYMENTS_ENABLED</c>. Defaults to the env flag (<see cref="LiteFlags.PaymentsEnabled"/>, true
    /// when unset); tests set it. Lite paths never depend on the escrow tables being unset: they are
    /// set in Lite too (account deletion reads them) and simply stay empty.
    /// </summary>
    public bool PaymentsEnabled { get; init; } = LiteFlags.PaymentsEnabled;

    /// <summary>Lite mode: payments are off.</summary>
    private bool Lite => !PaymentsEnabled;

    /// <summary>Section 4: in Lite listing, trip, profile and note text may hold a phone number, so no field is refused.</summary>
    private List<string> ContactScreen(List<string> fieldsWithPhoneNumber)
        => Lite ? new List<string>() : fieldsWithPhoneNumber;

    private static SyncOperationResult LiteError(SyncOperationRequest operation, string message) => new()
    {
        OperationId = operation.OperationId,
        Status = "error",
        Message = message
    };

    // ──────────────────────────────────────────────
    // Section 2: requests
    // ──────────────────────────────────────────────

    /// <summary>Section 2: a delivery create, update or delete in Lite. Nothing is read or written.</summary>
    private static SyncOperationResult LiteDeliveryRefusal(SyncOperationRequest operation) => LiteError(operation,
        $"{LiteRequests.DeliveryNotAvailableCode}: Deliveries are not available. Arrange the handover with the other party directly.");

    /// <summary>
    /// Section 2, create: a request names no trip (<c>ORDER_TRIP_NOT_ALLOWED</c>) and carries no payment
    /// field (dropped, so the row keeps the full app's shape with those fields empty). Null when the
    /// create may go on.
    /// </summary>
    private static SyncOperationResult? ApplyLiteOrderCreateRules(SyncOperationRequest operation)
    {
        var data = operation.Data!;
        var namesTrip = HasValue(data, "tripId") || HasValue(data, "truckerId")
                        || (ParseDoubleOrNull(data, "transportCost") is double cost && cost != 0.0);
        if (namesTrip)
        {
            return LiteError(operation,
                $"{LiteRequests.TripNotAllowedCode}: A request cannot name a trip. Contact the trucker directly.");
        }

        data.Remove("tripId");
        data.Remove("truckerId");
        data.Remove("truckerName");
        data.Remove("transportCost");
        data.Remove(OrderPaymentMethod.Field);
        data.Remove("cbeTransactionId");
        return null;
    }

    internal static string LiteRequestDayKey(string buyerId, DateTime nowUtc) => $"ORDER_REQUEST_DAY#{buyerId}#{LiteDay(nowUtc)}";

    /// <summary>The retryable answer (no permanent prefix) of a request that could not be checked.</summary>
    private const string LiteRequestUncheckedMessage = "The request could not be checked right now. Please try again later.";

    /// <summary>
    /// Section 2, create, last step before the write (so a request refused for any other reason costs
    /// no quota): a farmer who blocked the buyer gets no request from them (<c>ORDER_BLOCKED</c>), and
    /// a buyer sends at most <see cref="LiteRequests.DailyRequestLimit"/> requests a UTC day
    /// (<c>ORDER_RATE_LIMITED</c>, an atomic counter). A resend of a request already stored is let
    /// through to the create, which answers it as today, at no quota. Fails closed: when the farmer's
    /// row or the counter cannot be read, nothing is written and the client retries. Null when the
    /// request may be written.
    /// </summary>
    private async Task<SyncOperationResult?> CheckLiteRequestAbuseAsync(
        SyncOperationRequest operation, string buyerId, string farmerId, ILambdaContext context)
    {
        var limits = ReportRateLimits;
        if (_userRepo == null || limits == null)
        {
            context.Logger.LogError("Request create refused: the users or rate-limits table is not configured.");
            return LiteError(operation, LiteRequestUncheckedMessage);
        }

        try
        {
            if (await _orderRepo.GetByIdAsync(operation.EntityId) != null)
            {
                return null;
            }

            var farmer = await _userRepo.GetUserByIdAsync(farmerId, consistentRead: true);
            if (farmer != null && farmer.BlockedUserIds.Contains(buyerId))
            {
                return LiteError(operation, $"{LiteRequests.BlockedCode}: This farmer does not accept requests from you.");
            }

            var sent = await limits.IncrementAsync(LiteRequestDayKey(buyerId, ReportClock()), LiteDayCounterTtlSeconds);
            return sent > LiteRequests.DailyRequestLimit
                ? LiteError(operation,
                    $"{LiteRequests.RateLimitedCode}: You can send at most {LiteRequests.DailyRequestLimit} requests a day. Try again tomorrow.")
                : null;
        }
        catch (Exception ex)
        {
            context.Logger.LogWarning(
                $"Request create {MoneyAlarmLog.LogId(operation.EntityId)} could not be checked: [{ex.GetType().Name}]");
            return LiteError(operation, LiteRequestUncheckedMessage);
        }
    }

    private static bool HasValue(Dictionary<string, object> data, string key)
        => data.TryGetValue(key, out var value) && !string.IsNullOrWhiteSpace(value?.ToString());

    /// <summary>
    /// Section 2, update: the whole status machine of a request.
    /// <code>
    /// created  -> accepted | rejected (farmer), cancelled (buyer)
    /// accepted -> settled | cancelled (buyer or farmer)
    /// </code>
    /// Any other status a client asks for is <c>ORDER_STATUS_NOT_AVAILABLE</c>. No payment, KYC,
    /// step-up, escrow, stock, trip, pickup deadline or reputation step runs. The field rules of the
    /// full app's update (the echo keys, the immutable fields, the version) are kept.
    /// </summary>
    private async Task<SyncOperationResult> ProcessLiteOrderUpdateAsync(
        SyncOperationRequest operation, string? authenticatedUserId, ILambdaContext context)
    {
        if (operation.Data == null || operation.Data.Count == 0)
        {
            return LiteError(operation, "Update operation requires data payload.");
        }

        var existingOrder = await _orderRepo.GetByIdAsync(operation.EntityId, consistentRead: true);
        if (existingOrder == null)
        {
            return LiteError(operation, "Order not found.");
        }

        // Only the buyer and the farmer are parties of a request.
        var orderBuyerId = ItemString(existingOrder, "buyerId");
        var orderFarmerId = ItemString(existingOrder, "farmerId");
        var isParty = !string.IsNullOrEmpty(authenticatedUserId)
                      && (authenticatedUserId == orderBuyerId || authenticatedUserId == orderFarmerId);
        if (!isParty)
        {
            return await RefuseWithSignalAsync(
                LiteError(operation, "ORDER_UNAUTHORIZED: You can only update orders you are a participant in."),
                FraudDetectionService.RoleForbiddenSignal, operation, "order", authenticatedUserId, context);
        }

        // An order of the full app that may hold money (tables shared with a deployment that took
        // payments) is not a request: no Lite write moves it, as the cron and the deletions leave it alone.
        // Closing it here would strand the money with no refund and no payout.
        // 1.1.2: one that never took money (pending_payment, payment_failed) can be cancelled by its
        // buyer, and by nothing else.
        if (LiteRequests.IsLegacyMoneyOrder(existingOrder))
        {
            return LiteRequests.IsLegacyUnpaidOrder(existingOrder)
                ? await CancelLegacyUnpaidOrderAsync(operation, existingOrder, authenticatedUserId, orderBuyerId, context)
                : LegacyOrderRefusal(operation);
        }

        if (operation.Data.ContainsKey(OrderDropoffNote.Field))
        {
            var noteRefusal = await CheckDropoffNoteChangeAsync(
                operation, existingOrder, authenticatedUserId, orderBuyerId, context);
            if (noteRefusal != null)
            {
                return noteRefusal;
            }
        }

        if (OrderDeliveryLocation.Sent(operation.Data))
        {
            var locationRefusal = await CheckDeliveryLocationChangeAsync(
                operation, existingOrder, authenticatedUserId, orderBuyerId, context);
            if (locationRefusal != null)
            {
                return locationRefusal;
            }
        }

        // No trucker is asked for anything in Lite.
        if (operation.Data.ContainsKey(OrderCommitment.TruckerResponseField))
        {
            return LiteError(operation,
                $"{LiteRequests.StatusNotAvailableCode}: Transport requests are not available.");
        }

        // The farmer's command is the plain status write, as with commitments off in the full app.
        var farmerCommand = CommitmentCommandOf(operation.Data, OrderCommitment.FarmerResponseField);
        if (farmerCommand != null)
        {
            if (authenticatedUserId != orderFarmerId)
            {
                return await RefuseWithSignalAsync(
                    LiteError(operation, "ORDER_UNAUTHORIZED: Only the farmer can accept or decline the order."),
                    FraudDetectionService.RoleForbiddenSignal, operation, "order", authenticatedUserId, context);
            }

            operation.Data["status"] = farmerCommand == OrderCommitment.AcceptCommand
                ? LiteRequests.Accepted
                : LiteRequests.Rejected;
        }

        operation.Data.Remove(OrderCommitment.FarmerResponseField);
        operation.Data.Remove(OrderCommitment.DeclineReasonField);

        foreach (var field in OrderServerOnlyFields)
        {
            operation.Data.Remove(field);
        }

        // Stamped by this handler only.
        operation.Data.Remove(LiteRequests.SettledAtField);
        operation.Data.Remove(LiteRequests.SettledByField);

        if (operation.Data.TryGetValue("orderId", out var echoedOrderId))
        {
            if (!string.Equals(echoedOrderId?.ToString(), operation.EntityId, StringComparison.Ordinal))
            {
                return await RefuseWithSignalAsync(
                    OrderValidationError(operation, "orderId does not match the operation entityId."),
                    FraudDetectionService.ImmutableFieldChangeSignal, operation, "order", authenticatedUserId, context);
            }

            operation.Data.Remove("orderId");
        }

        operation.Data.Remove("updatedAt");

        // A status that does not exist in Lite is refused before any other field rule, so every
        // payload that asks for it gets the same answer.
        var newStatus = operation.Data.TryGetValue("status", out var newStatusObj) ? newStatusObj?.ToString() ?? "" : null;
        if (newStatus != null && newStatus != LiteRequests.Created && !LiteRequests.ClientStatuses.Contains(newStatus))
        {
            return LiteError(operation,
                $"{LiteRequests.StatusNotAvailableCode}: The status '{newStatus}' is not available.");
        }

        var unknownUpdateFields = operation.Data.Keys
            .Where(k => !AllowedOrderFields.Contains(k) && !OrderUpdateEchoFields.Contains(k))
            .ToList();
        if (unknownUpdateFields.Count > 0)
        {
            return OrderValidationError(operation, $"Unknown fields: {string.Join(", ", unknownUpdateFields)}");
        }

        // The payment fields stay empty on a request: a value a client sends is dropped, not stored.
        operation.Data.Remove(OrderPaymentMethod.Field);
        operation.Data.Remove("cbeTransactionId");

        var immutableOrderFields = AllowedOrderFields.Where(f => !UpdatableOrderFields.Contains(f)).ToHashSet();
        var immutableError = RejectImmutableFieldChanges(
            operation.Data,
            immutableOrderFields,
            key => existingOrder.TryGetValue(key, out var stored) ? stored?.ToString() : null);
        if (immutableError != null)
        {
            return await RefuseWithSignalAsync(
                OrderValidationError(operation, immutableError),
                FraudDetectionService.ImmutableFieldChangeSignal, operation, "order", authenticatedUserId, context);
        }

        var currentStatus = ItemString(existingOrder, "status");
        if (newStatus != null)
        {
            if (!LiteRequests.Transitions.TryGetValue(currentStatus, out var allowed) || !allowed.Contains(newStatus))
            {
                // The loser of a status race is behind, not wrong, when it may ask for this status at all.
                if (StaleClientVersion(operation, OrderVersionOf(existingOrder)) is int raceVersion
                    && LiteRequests.TransitionAuthError(
                        currentStatus, newStatus, authenticatedUserId, orderBuyerId, orderFarmerId) == null)
                {
                    return OrderConflict(operation, existingOrder, raceVersion);
                }

                return LiteError(operation,
                    $"ORDER_VALIDATION: Invalid status transition from '{currentStatus}' to '{newStatus}'.");
            }

            var authError = LiteRequests.TransitionAuthError(
                currentStatus, newStatus, authenticatedUserId, orderBuyerId, orderFarmerId);
            if (authError != null)
            {
                return await RefuseWithSignalAsync(
                    LiteError(operation, authError),
                    FraudDetectionService.RoleForbiddenSignal, operation, "order", authenticatedUserId, context);
            }

            KeepLiteCancelCodesReserved(operation.Data);
            var now = DateTime.UtcNow.ToString("o");
            var actor = authenticatedUserId == orderBuyerId ? OrderCommitment.Party.Buyer : OrderCommitment.Party.Farmer;
            switch (newStatus)
            {
                case LiteRequests.Accepted:
                case LiteRequests.Rejected:
                    operation.Data["respondedAt"] = now;
                    break;
                case LiteRequests.Settled:
                    operation.Data[LiteRequests.SettledAtField] = now;
                    operation.Data[LiteRequests.SettledByField] = actor;
                    break;
                case LiteRequests.Cancelled:
                    operation.Data["cancelledAt"] = now;
                    operation.Data[OrderCommitment.CancelledByField] = actor;
                    if (currentStatus == LiteRequests.Accepted)
                    {
                        operation.Data[OrderCommitment.FaultPartyField] = OrderCommitment.Party.None;
                    }
                    else if (!HasValue(operation.Data, "cancelReason"))
                    {
                        operation.Data["cancelReason"] = LiteRequests.BuyerWithdrewReason;
                    }

                    break;
            }
        }
        else
        {
            KeepLiteCancelCodesReserved(operation.Data);
        }

        var updateValidationErrors = ValidateOrderFields(operation.Data, isCreate: false);
        if (updateValidationErrors.Count > 0)
        {
            return OrderValidationError(operation, string.Join(" ", updateValidationErrors));
        }

        if (!TryGetClientVersion(operation, out var version))
        {
            return OrderValidationError(operation,
                "version is required for order updates (send clientVersion or data.version).");
        }

        operation.Data.Remove("version");

        if (operation.Data.Count == 0)
        {
            return version != OrderVersionOf(existingOrder)
                ? OrderConflict(operation, existingOrder, version)
                : new SyncOperationResult
                {
                    OperationId = operation.OperationId,
                    Status = "success",
                    ServerVersion = OrderVersionOf(existingOrder),
                    ServerData = existingOrder
                };
        }

        var updateResult = await _orderRepo.UpdateAsync(operation.EntityId, operation.Data, version);
        if (updateResult.IsSuccess)
        {
            if (newStatus != null)
            {
                await EmitTxAuditAsync(context, operation.EntityId, "order", operation.EntityId,
                    LiteOrderActionFor(newStatus), currentStatus, newStatus);
            }

            return new SyncOperationResult
            {
                OperationId = operation.OperationId,
                Status = "success",
                ServerVersion = version + 1,
                ServerData = updateResult.Value
            };
        }

        var serverData = await _orderRepo.GetByIdAsync(operation.EntityId, consistentRead: true);
        return new SyncOperationResult
        {
            OperationId = operation.OperationId,
            Status = "conflict",
            ServerVersion = serverData != null ? OrderVersionOf(serverData) : version,
            ServerData = serverData,
            Message = updateResult.Error?.Message ?? "Version conflict."
        };
    }

    private static SyncOperationResult LegacyOrderRefusal(SyncOperationRequest operation) => LiteError(operation,
        $"{LiteRequests.StatusNotAvailableCode}: This order cannot be changed here.");

    /// <summary>
    /// Section 2 (1.1.2): the only write Lite takes on an order of the full app, and only on one that
    /// never took money (<see cref="LiteRequests.IsLegacyUnpaidOrder"/>): its buyer cancels it. The
    /// payload must ask for <c>cancelled</c>; every field but <c>cancelReason</c> is ignored, so the
    /// row moves nowhere else and nothing else on it changes. No refund runs: there is no money.
    /// </summary>
    private async Task<SyncOperationResult> CancelLegacyUnpaidOrderAsync(
        SyncOperationRequest operation, Dictionary<string, object> existingOrder,
        string? authenticatedUserId, string orderBuyerId, ILambdaContext context)
    {
        var asked = operation.Data!.TryGetValue("status", out var askedStatus) ? askedStatus?.ToString() : null;
        if (asked != LiteRequests.Cancelled)
        {
            return LegacyOrderRefusal(operation);
        }

        if (authenticatedUserId != orderBuyerId)
        {
            return await RefuseWithSignalAsync(
                LiteError(operation, "ORDER_UNAUTHORIZED: Only the buyer can cancel an order that was not paid."),
                FraudDetectionService.RoleForbiddenSignal, operation, "order", authenticatedUserId, context);
        }

        if (!TryGetClientVersion(operation, out var version))
        {
            return OrderValidationError(operation,
                "version is required for order updates (send clientVersion or data.version).");
        }

        var currentStatus = ItemString(existingOrder, "status");
        var update = new Dictionary<string, object>();
        if (operation.Data.TryGetValue("cancelReason", out var reason) && reason != null)
        {
            update["cancelReason"] = reason;
        }

        KeepLiteCancelCodesReserved(update);
        var errors = ValidateOrderFields(update, isCreate: false);
        if (errors.Count > 0)
        {
            return OrderValidationError(operation, string.Join(" ", errors));
        }

        if (!HasValue(update, "cancelReason"))
        {
            update["cancelReason"] = LiteRequests.BuyerWithdrewReason;
        }

        update["status"] = LiteRequests.Cancelled;
        update["cancelledAt"] = DateTime.UtcNow.ToString("o");
        update[OrderCommitment.CancelledByField] = OrderCommitment.Party.Buyer;

        var result = await _orderRepo.UpdateAsync(operation.EntityId, update, version);
        if (result.IsSuccess)
        {
            await EmitTxAuditAsync(context, operation.EntityId, "order", operation.EntityId,
                OrderActionFor(LiteRequests.Cancelled), currentStatus, LiteRequests.Cancelled);
            return new SyncOperationResult
            {
                OperationId = operation.OperationId,
                Status = "success",
                ServerVersion = version + 1,
                ServerData = result.Value
            };
        }

        var serverData = await _orderRepo.GetByIdAsync(operation.EntityId, consistentRead: true);
        return new SyncOperationResult
        {
            OperationId = operation.OperationId,
            Status = "conflict",
            ServerVersion = serverData != null ? OrderVersionOf(serverData) : version,
            ServerData = serverData,
            Message = result.Error?.Message ?? "Version conflict."
        };
    }

    /// <summary>The timeline action of a request's status write (the admin app's vocabulary, plus the completion).</summary>
    private static string LiteOrderActionFor(string toStatus)
        => toStatus == LiteRequests.Settled ? "order_completed" : OrderActionFor(toStatus);

    /// <summary>
    /// A client <c>cancelReason</c> that spells a code only the server writes (the full app's, plus
    /// the two expiry codes of Lite) is kept as <c>cancelNote</c>, so no cancel passes for a server decision.
    /// </summary>
    private static void KeepLiteCancelCodesReserved(Dictionary<string, object> data)
    {
        KeepServerCancelCodesReserved(data);
        if (data.TryGetValue("cancelReason", out var raw)
            && raw?.ToString()?.Trim() is { Length: > 0 } text
            && LiteRequests.ReservedCancelReasons.Contains(text))
        {
            data.Remove("cancelReason");
            data["cancelNote"] = text;
        }
    }

    // ──────────────────────────────────────────────
    // Section 2: ratings
    // ──────────────────────────────────────────────

    private static readonly HashSet<string> LiteRateeRoles = new(StringComparer.Ordinal) { "farmer", "buyer" };

    /// <summary>
    /// Section 2: a rating in Lite. The buyer and the farmer of a <c>settled</c> request rate each
    /// other (<c>rateeRole</c> <c>farmer</c> or <c>buyer</c>); a trucker is no party of a request and is
    /// never rated. One rating per request and ratee, as in the full app. No escrow is read and no
    /// conduct stamp is evaluated.
    /// </summary>
    private async Task<SyncOperationResult> ProcessLiteRatingAsync(
        SyncOperationRequest operation, string? authenticatedUserId, string? authenticatedRole, ILambdaContext context)
    {
        if (_ratingRepo == null)
        {
            return LiteError(operation, "RATING_UNAVAILABLE: Rating sync is not enabled on this environment.");
        }

        if (!string.Equals(authenticatedRole, "buyer", StringComparison.OrdinalIgnoreCase)
            && !string.Equals(authenticatedRole, "farmer", StringComparison.OrdinalIgnoreCase))
        {
            return await RefuseWithSignalAsync(
                LiteError(operation, "RATING_UNAUTHORIZED: Only the buyer and the farmer of a request can rate each other."),
                RoleGateSignal(authenticatedRole), operation, "rating", authenticatedUserId, context);
        }

        if (!string.Equals(operation.Action, "create", StringComparison.OrdinalIgnoreCase))
        {
            return LiteError(operation,
                $"RATING_VALIDATION: Unsupported action '{operation.Action}'. Ratings are immutable.");
        }

        if (operation.Data == null || operation.Data.Count == 0)
        {
            return LiteError(operation, "Operation requires data payload.");
        }

        if (!operation.Data.TryGetValue("raterId", out var raterIdObj) || raterIdObj?.ToString() != authenticatedUserId)
        {
            return await RefuseWithSignalAsync(
                LiteError(operation, "RATING_UNAUTHORIZED: raterId must match authenticated user."),
                FraudDetectionService.RoleForbiddenSignal, operation, "rating", authenticatedUserId, context);
        }

        var unknownFields = operation.Data.Keys.Where(k => !AllowedRatingFields.Contains(k) && k != "version").ToList();
        if (unknownFields.Count > 0)
        {
            return LiteError(operation, $"RATING_VALIDATION: Unknown fields: {string.Join(", ", unknownFields)}");
        }

        var validationErrors = ValidateRatingFields(operation.Data, LiteRateeRoles, "rateeRole must be 'farmer' or 'buyer'.");
        if (validationErrors.Count > 0)
        {
            return LiteError(operation, $"RATING_VALIDATION: {string.Join(" ", validationErrors)}");
        }

        var orderId = operation.Data["orderId"].ToString()!;
        var rateeId = operation.Data["rateeId"].ToString()!;
        var rateeRole = operation.Data["rateeRole"].ToString()!;

        var order = await _orderRepo.GetByIdAsync(orderId);
        if (order == null)
        {
            return LiteError(operation, "RATING_VALIDATION: Order not found.");
        }

        var orderBuyerId = ItemString(order, "buyerId");
        var orderFarmerId = ItemString(order, "farmerId");
        var raterIsBuyer = authenticatedUserId == orderBuyerId;
        var raterIsFarmer = authenticatedUserId == orderFarmerId;
        if (!raterIsBuyer && !raterIsFarmer)
        {
            return await RefuseWithSignalAsync(
                LiteError(operation, "RATING_FORBIDDEN: You can only rate your own orders."),
                FraudDetectionService.RoleForbiddenSignal, operation, "rating", authenticatedUserId, context);
        }

        if (ItemString(order, "status") != LiteRequests.Settled)
        {
            return LiteError(operation, "RATING_FORBIDDEN: You can only rate a completed request.");
        }

        var validRatee = raterIsBuyer
            ? rateeRole == "farmer" && rateeId == orderFarmerId
            : rateeRole == "buyer" && rateeId == orderBuyerId;
        if (!validRatee || string.IsNullOrEmpty(rateeId))
        {
            return LiteError(operation, "RATING_VALIDATION: ratee must be the other party of the request.");
        }

        if (operation.EntityId != $"{orderId}:{rateeId}")
        {
            return LiteError(operation, "RATING_VALIDATION: ratingId must equal '{orderId}:{rateeId}'.");
        }

        var ratee = _userRepo != null ? await _userRepo.GetUserByIdAsync(rateeId) : null;
        if (!string.IsNullOrEmpty(ratee?.DeletionState))
        {
            return LiteError(operation, "SYNC_VALIDATION: The rated user has deleted their account.");
        }

        var linkedReason = await RatingLinkedAccountsReasonAsync(authenticatedUserId!, rateeId, ratee, context);

        // WC-281: the rater's daily cap, the last step before the write, so a rating refused above
        // (or a linked-accounts read that fails) costs no quota.
        if (await CheckRatingDailyCapAsync(operation, authenticatedUserId!, context) is { } overCap)
        {
            return overCap;
        }

        var createResult = linkedReason == null
            ? await _ratingRepo.CreateAsync(operation.EntityId, operation.Data)
            : await _ratingRepo.CreateOutsideAggregateAsync(
                operation.EntityId, operation.Data, RatingRepository.LinkedAccountsExclusion);
        if (!createResult.IsSuccess)
        {
            return new SyncOperationResult
            {
                OperationId = operation.OperationId,
                Status = "conflict",
                Message = createResult.Error?.Message ?? "Rating already exists."
            };
        }

        if (linkedReason != null)
        {
            context.Logger.LogWarning(
                $"RATING_OUTSIDE_AGGREGATE orderId={MoneyAlarmLog.LogId(orderId)} reason={linkedReason}");
        }

        // The farmer's listings carry their owner's rating; a buyer has no listing to refresh.
        if (rateeRole == "farmer")
        {
            await HealRateeAggregateAsync(rateeId, ratee, rateeRole, context);
            await RefreshRateeReputationAsync(rateeId, context);
        }

        return new SyncOperationResult
        {
            OperationId = operation.OperationId,
            Status = "success",
            ServerVersion = 1,
            ServerData = createResult.Value
        };
    }

    // ──────────────────────────────────────────────
    // Section 4: chat
    // ──────────────────────────────────────────────

    /// <summary>The refusal of a message on a request that was rejected or cancelled (the code clients already handle).</summary>
    internal const string LiteRequestClosedMessage = ContactReveal.LockedCode + ": This request is closed.";

    /// <summary>The refusal of a message on a delivery thread, which takes none in Lite.</summary>
    internal const string LiteDeliveryThreadMessage = ContactReveal.LockedCode + ": Delivery conversations are not available.";

    private const string LiteNotParticipantMessage = "MESSAGE_FORBIDDEN: You are not a participant in this conversation.";

    /// <summary>
    /// Section 4: who may write where in Lite. Null when the message may go on, else the refusal.
    /// <list type="bullet">
    /// <item>crop and trip: a buyer who does not own the listing writes to its owner (the buyer
    /// starts); the owner writes to someone who already wrote in this conversation (the owner
    /// replies). Anything else is <c>MESSAGE_FORBIDDEN</c>, so a farmer never writes on another
    /// farmer's listing, a trucker never on another trucker's trip, and the two never to each other.</item>
    /// <item>order: the buyer and the farmer, from <c>created</c> until <c>rejected</c> or
    /// <c>cancelled</c>; a <c>settled</c> request stays open.</item>
    /// <item>delivery: no new message.</item>
    /// </list>
    /// </summary>
    private async Task<string?> VerifyLiteMessageContextAsync(
        string contextType, string contextId, string senderId, string recipientId, string? senderRole, string conversationId)
    {
        switch (contextType)
        {
            case "crop":
                {
                    var listing = await _cropRepo.GetByIdAsync(contextId);
                    if (listing == null)
                    {
                        return "MESSAGE_VALIDATION: Listing not found.";
                    }

                    return await VerifyLiteListingThreadAsync(
                        ItemString(listing, "farmerId"), IsActiveCrop(listing), senderId, recipientId, senderRole, conversationId);
                }

            case "trip":
                {
                    var trip = await GetTripItemAsync(contextId);
                    if (trip == null)
                    {
                        return "MESSAGE_VALIDATION: Trip not found.";
                    }

                    return await VerifyLiteListingThreadAsync(
                        AttrString(trip, "truckerId"), IsActiveTrip(trip), senderId, recipientId, senderRole, conversationId);
                }

            case "order":
                {
                    var order = await _orderRepo.GetByIdAsync(contextId);
                    if (order == null)
                    {
                        return "MESSAGE_VALIDATION: Order not found.";
                    }

                    var participants = new HashSet<string>(StringComparer.Ordinal);
                    AddIfPresent(participants, ItemString(order, "buyerId"));
                    AddIfPresent(participants, ItemString(order, "farmerId"));
                    return VerifyDistinctParticipants(participants, senderId, recipientId)
                           ?? (LiteRequests.IsContactOpen(order) ? null : LiteRequestClosedMessage);
                }

            case "delivery":
                return LiteDeliveryThreadMessage;

            default:
                return "MESSAGE_VALIDATION: Unknown contextType.";
        }
    }

    /// <summary>The refusal of a buyer's first message on a listing that is deleted or no longer active (permanent on clients).</summary>
    internal const string LiteListingInactiveMessage = "MESSAGE_VALIDATION: This listing is no longer available.";

    private async Task<string?> VerifyLiteListingThreadAsync(
        string ownerId, bool listingActive, string senderId, string recipientId, string? senderRole, string conversationId)
    {
        // The stored role wins over the token's claim (an admin role change outlives the token).
        senderRole = _batchCaller?.Role ?? senderRole;
        if (string.IsNullOrEmpty(ownerId))
        {
            return LiteNotParticipantMessage;
        }

        if (senderId != ownerId)
        {
            // Only a buyer starts contact, and only with the listing's owner.
            if (!string.Equals(senderRole, "buyer", StringComparison.OrdinalIgnoreCase) || recipientId != ownerId)
            {
                return LiteNotParticipantMessage;
            }

            // Section 3: the first message needs an active listing, as a reveal does. A thread that
            // already holds a message goes on after the listing is sold, closed or deleted.
            if (!listingActive)
            {
                var (existing, _) = await _messageRepo!.QueryByConversationAsync(conversationId, 1);
                if (existing.Count == 0)
                {
                    return LiteListingInactiveMessage;
                }
            }

            return null;
        }

        // The owner replies: only to someone who already wrote in this same conversation.
        return await ConversationHasMessageFromAsync(conversationId, recipientId) ? null : LiteNotParticipantMessage;
    }

    /// <summary>
    /// Whether <paramref name="userId"/> wrote in the conversation: one read of the marker written
    /// when a listing conversation is opened (<see cref="CheckLiteMessageAbuseAsync"/>), whatever the
    /// thread's length. A message's <c>createdAt</c> is the sender's phone clock, so where the
    /// buyer's first message sorts in the thread says nothing: a phone with a wrong clock never
    /// changes the answer.
    /// </summary>
    private Task<bool> ConversationHasMessageFromAsync(string conversationId, string userId)
        => _messageRepo!.HasWrittenInConversationAsync(conversationId, userId);

    // ──────────────────────────────────────────────
    // Section 5: abuse controls
    // ──────────────────────────────────────────────

    /// <summary>Messages one sender may send per UTC day.</summary>
    internal const int LiteDailyMessageLimit = 200;

    /// <summary>New crop or trip conversations one buyer may open per UTC day.</summary>
    internal const int LiteDailyNewConversationLimit = 20;

    /// <summary>The most users one account may block.</summary>
    internal const int LiteMaxBlockedUsers = 200;

    internal const string MessageRateLimitedCode = "MESSAGE_RATE_LIMITED";
    internal const string MessageBlockedCode = "MESSAGE_BLOCKED";

    /// <summary>The sync entity of a block (<c>entityId</c> is the blocked user's id; create and delete).</summary>
    internal const string UserBlockEntityType = "user_block";

    /// <summary>TTL of the day counters: past the end of their day, so the window never slides.</summary>
    private const int LiteDayCounterTtlSeconds = 2 * 24 * 60 * 60;

    private static string LiteDay(DateTime nowUtc) => nowUtc.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    internal static string LiteMessageDayKey(string senderId, DateTime nowUtc) => $"MSG_DAY#{senderId}#{LiteDay(nowUtc)}";

    internal static string LiteNewConversationDayKey(string senderId, DateTime nowUtc)
        => $"MSG_NEW_CONVERSATION#{senderId}#{LiteDay(nowUtc)}";

    /// <summary>
    /// Section 7 (1.1.3): the refusal of a first listing message to a suspended owner. <c>SYNC_VALIDATION</c>
    /// is permanent on every client, like the refusal of a message to a deleted account.
    /// </summary>
    internal const string LiteOwnerUnavailableMessage = "SYNC_VALIDATION: This listing is no longer available.";

    /// <summary>
    /// Section 5, after the context and both user rows passed: the recipient's block list
    /// (<c>MESSAGE_BLOCKED</c>) and the two day caps (<c>MESSAGE_RATE_LIMITED</c>). Null when the
    /// message may be stored. A message this sender already stored answers <c>duplicate</c> before any
    /// counter moves, so a resend costs no quota and is never refused. Fails closed: without the
    /// rate-limits table no message is stored and the client retries (an unprefixed error). The
    /// counters move before the message is stored, so a message whose write then fails still costs
    /// one: counting after the write would let parallel sends pass the cap. A buyer whose risk tier
    /// is CRITICAL opens no new listing conversation (<c>FRAUD_ACCOUNT_HELD</c>); threads that exist go on.
    /// </summary>
    private async Task<SyncOperationResult?> CheckLiteMessageAbuseAsync(
        SyncOperationRequest operation, UserDto recipient, string messageId, string senderId,
        string contextType, string conversationId, ILambdaContext context)
    {
        var stored = await _messageRepo!.GetByIdAsync(messageId);
        if (stored != null && ItemString(stored, "senderId") == senderId)
        {
            return MessageError(operation, "duplicate", "Message already exists.");
        }

        if (recipient.BlockedUserIds.Contains(senderId))
        {
            return MessageError(operation, "error", $"{MessageBlockedCode}: This user does not accept messages from you.");
        }

        var limits = ReportRateLimits;
        if (limits == null)
        {
            return MessageError(operation, "error", "Messages cannot be sent right now. Please try again later.");
        }

        var now = ReportClock();
        var opensConversation = false;
        if (contextType is "crop" or "trip")
        {
            var (existing, _) = await _messageRepo.QueryByConversationAsync(conversationId, 1);
            opensConversation = existing.Count == 0;
            if (opensConversation)
            {
                // Section 7 (1.1.3): a suspended owner gets no new conversation, as they get no request
                // and no reveal. The text never says why. Threads that exist go on.
                if (recipient.Suspended)
                {
                    return MessageError(operation, "error", LiteOwnerUnavailableMessage);
                }

                // Section 7 (1.1.2): an account held for review starts no new contact, as it sends no request.
                if (await CallerRiskTierAsync(senderId) == RiskTier.Critical)
                {
                    return AccountHeldResult(operation);
                }

                var opened = await limits.IncrementAsync(LiteNewConversationDayKey(senderId, now), LiteDayCounterTtlSeconds);
                if (opened > LiteDailyNewConversationLimit)
                {
                    return MessageError(operation, "error",
                        $"{MessageRateLimitedCode}: You can start at most {LiteDailyNewConversationLimit} new conversations a day. Try again tomorrow.");
                }
            }
        }

        var sent = await limits.IncrementAsync(LiteMessageDayKey(senderId, now), LiteDayCounterTtlSeconds);
        if (sent > LiteDailyMessageLimit)
        {
            return MessageError(operation, "error",
                $"{MessageRateLimitedCode}: You can send at most {LiteDailyMessageLimit} messages a day. Try again tomorrow.");
        }

        // Only a buyer opens a listing conversation. The marker lands before the message, so the
        // owner's reply check never has to find that message by its client timestamp.
        if (opensConversation)
        {
            try
            {
                await _messageRepo.MarkConversationWriterAsync(conversationId, senderId);
            }
            catch (Exception ex)
            {
                context.Logger.LogWarning($"Conversation marker could not be written: [{ex.GetType().Name}]");
                return MessageError(operation, "error", "Messages cannot be sent right now. Please try again later.");
            }
        }

        return null;
    }

    /// <summary>
    /// Section 5: the <c>user_block</c> entity. <c>create</c> puts <c>entityId</c> on the caller's block
    /// list, <c>delete</c> takes it off; both are idempotent. Any role may block any other user. The
    /// blocked user is never told. Refusals are <c>SYNC_VALIDATION</c> (permanent on every client); a
    /// users table that cannot be reached answers an unprefixed error, which clients retry.
    /// </summary>
    private async Task<SyncOperationResult> ProcessUserBlockAsync(
        SyncOperationRequest operation, string? authenticatedUserId, ILambdaContext context)
    {
        if (_userRepo == null || string.IsNullOrEmpty(authenticatedUserId))
        {
            return LiteError(operation, "Blocking is not enabled on this server yet.");
        }

        if (operation.Action is not ("create" or "delete"))
        {
            return LiteError(operation,
                $"SYNC_VALIDATION: Unsupported action '{operation.Action}'. A block is created or deleted.");
        }

        var blockedId = operation.EntityId;
        if (blockedId == authenticatedUserId)
        {
            return LiteError(operation, "SYNC_VALIDATION: You cannot block yourself.");
        }

        if (blockedId.Length > ListingReportRules.MaxListingIdLength)
        {
            return LiteError(operation, "SYNC_VALIDATION: entityId must be a user id.");
        }

        if (operation.Action == "delete")
        {
            if (!await _userRepo.UnblockUserAsync(authenticatedUserId, blockedId))
            {
                return LiteError(operation, "Your account could not be updated. Please try again later.");
            }

            return new SyncOperationResult { OperationId = operation.OperationId, Status = "success", ServerVersion = 1 };
        }

        // An id with no account answers success too and stores nothing: the answer never says
        // whether an id exists.
        if (await _userRepo.GetUserByIdAsync(blockedId) == null)
        {
            return new SyncOperationResult { OperationId = operation.OperationId, Status = "success", ServerVersion = 1 };
        }

        switch (await _userRepo.BlockUserAsync(authenticatedUserId, blockedId, LiteMaxBlockedUsers))
        {
            case UserBlockResult.Blocked:
                // No ids on the line: who blocked whom stays out of the logs.
                context.Logger.LogInformation("USER_BLOCKED");
                return new SyncOperationResult { OperationId = operation.OperationId, Status = "success", ServerVersion = 1 };
            case UserBlockResult.ListFull:
                return LiteError(operation,
                    $"SYNC_VALIDATION: block limit reached. An account can block at most {LiteMaxBlockedUsers} users.");
            default:
                return LiteError(operation, "Your account could not be updated. Please try again later.");
        }
    }

    /// <summary>The reporter's newest received messages looked at to find one from the reported user.</summary>
    internal const int LiteReportMessagesEvaluated = 500;

    /// <summary>Pages of the reporter's orders read to find a request from the reported user (50 a page).</summary>
    private const int LiteReportOrderPages = 10;

    /// <summary>
    /// Section 5: a <c>listing_report</c> with <c>listingType: "user"</c>. Any role may send it, but
    /// only about a user who has sent the reporter a message or a request. Same reason codes, same
    /// day limit (the counter is shared with listing reports) and same admin queue; the row's
    /// <c>listingId</c> and <c>ownerId</c> are the reported user's id.
    /// </summary>
    private async Task<SyncOperationResult> ProcessLiteUserReportAsync(
        SyncOperationRequest operation, string authenticatedUserId, IListingReportRepository reports,
        RateLimiting.IRateLimitRepository limits, ILambdaContext context)
    {
        var errors = ListingReportRules.Parse(operation.EntityId, operation.Data!, out var input, allowUser: true);
        if (errors.Count > 0 || input == null)
        {
            return ReportResult(operation, "error", $"SYNC_VALIDATION: {string.Join(" ", errors)}");
        }

        var reportedId = input.ListingId;
        if (string.Equals(reportedId, authenticatedUserId, StringComparison.Ordinal))
        {
            return ReportResult(operation, "error", "SYNC_VALIDATION: You cannot report yourself.");
        }

        if (await reports.ExistsAsync(reportedId, authenticatedUserId))
        {
            return ReportResult(operation, "duplicate", "This user is already reported.");
        }

        if (!await HasContactedAsync(reportedId, authenticatedUserId))
        {
            return ReportResult(operation, "error",
                "SYNC_VALIDATION: You can only report a user who has sent you a message or a request.");
        }

        var now = ReportClock();
        var count = await limits.IncrementAsync(
            ListingReportRules.RateLimitKey(authenticatedUserId, now), ListingReportRules.RateLimitTtlSeconds);
        if (count > ListingReportRules.DailyLimit)
        {
            return ReportResult(operation, "error",
                $"SYNC_VALIDATION: report limit reached. You can send at most {ListingReportRules.DailyLimit} reports a day.");
        }

        var created = await reports.TryCreateAsync(new ListingReportRow(
            reportedId,
            authenticatedUserId,
            ListingReportRules.ListingUser,
            reportedId,
            input.Reason,
            ListingReportRules.StatusOpen,
            now.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture),
            ListingReportRules.ExpiresAt(now)));
        if (!created)
        {
            return ReportResult(operation, "duplicate", "This user is already reported.");
        }

        context.Logger.LogInformation($"LISTING_REPORTED listingType={input.ListingType} reason={input.Reason}");
        return new SyncOperationResult { OperationId = operation.OperationId, Status = "success", ServerVersion = 1 };
    }

    /// <summary>
    /// Whether <paramref name="fromUserId"/> has sent <paramref name="toUserId"/> a message or a
    /// request. Bounded: the reporter's newest <see cref="LiteReportMessagesEvaluated"/> received
    /// messages (counted in the index, none loaded) and newest
    /// <see cref="LiteReportOrderPages"/> pages of requests, never a whole inbox.
    /// </summary>
    private async Task<bool> HasContactedAsync(string fromUserId, string toUserId)
    {
        if (_messageRepo != null
            && await _messageRepo.HasRecentMessageFromAsync(toUserId, fromUserId, LiteReportMessagesEvaluated))
        {
            return true;
        }

        // A request is sent by its buyer to its farmer.
        Dictionary<string, AttributeValue>? startKey = null;
        for (var page = 0; page < LiteReportOrderPages; page++)
        {
            var (orders, lastKey) = await _orderRepo.QueryOrdersAsync(farmerId: toUserId, limit: 50, exclusiveStartKey: startKey);
            if (orders.Any(o => ItemString(o, "buyerId") == fromUserId))
            {
                return true;
            }

            if (lastKey == null)
            {
                break;
            }

            startKey = lastKey;
        }

        return false;
    }

    // ──────────────────────────────────────────────
    // Section 3: POST /contact/reveal
    // ──────────────────────────────────────────────

    internal const string ContactRevealPath = "/contact/reveal";

    /// <summary>Different listings one buyer may reveal per UTC day; a listing already revealed that day is free.</summary>
    internal const int LiteDailyRevealLimit = 30;

    /// <summary>The transaction-audit action of a reveal that returned a number.</summary>
    internal const string ContactRevealedAction = "contact_revealed";

    internal static string LiteRevealDayKey(string buyerId, DateTime nowUtc) => $"CONTACT_REVEAL_DAY#{buyerId}#{LiteDay(nowUtc)}";

    internal static string LiteRevealListingKey(string buyerId, string listingType, string listingId, DateTime nowUtc)
        => $"CONTACT_REVEAL#{buyerId}#{LiteDay(nowUtc)}#{listingType}#{listingId}";

    /// <summary>Whether the request is <c>POST /contact/reveal</c>, which shares this Lambda (it has every table the reveal reads).</summary>
    internal static bool IsContactReveal(APIGatewayProxyRequest request) =>
        string.Equals(request.HttpMethod, "POST", StringComparison.OrdinalIgnoreCase)
        && (request.Path ?? request.Resource ?? "").TrimEnd('/')
            .EndsWith(ContactRevealPath, StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// Section 3: a buyer asks for the phone of one listing's owner.
    /// <list type="bullet">
    /// <item>404 <c>NOT_FOUND</c> in the full app (the route does not exist there).</item>
    /// <item>401 without a caller; 410 and 403 for a deleting or suspended account, as <c>/sync</c>.</item>
    /// <item>400 <c>CONTACT_VALIDATION</c> for a body that names no crop or trip.</item>
    /// <item>403 <c>CONTACT_FORBIDDEN</c>: not a buyer, or the caller owns the listing.</item>
    /// <item>403 <c>FRAUD_ACCOUNT_HELD</c>: the caller's risk tier is CRITICAL.</item>
    /// <item>404 <c>CONTACT_NOT_FOUND</c>: no such listing, a deleted or inactive one, or an owner without a live account or phone, or one who is restricted.</item>
    /// <item>403 <c>CONTACT_BLOCKED</c>: the owner blocked the caller.</item>
    /// <item>429 <c>CONTACT_RATE_LIMITED</c>: more than 30 different listings today (UTC).</item>
    /// <item>503 <c>CONTACT_UNAVAILABLE</c>: a table could not be reached or the audit row could not be written; no number is returned.</item>
    /// </list>
    /// Every reveal that returns a number writes one <c>contact_revealed</c> transaction-audit row
    /// first (buyer, listing type and id, owner; never the phone).
    /// </summary>
    private async Task<APIGatewayProxyResponse> HandleContactRevealAsync(APIGatewayProxyRequest request, ILambdaContext context)
    {
        if (!Lite)
        {
            return LambdaResponse.Error(404, "NOT_FOUND", "Not found.");
        }

        var callerId = AuthHelper.GetUserId(request);
        if (string.IsNullOrEmpty(callerId))
        {
            return LambdaResponse.Error(401, "UNAUTHORIZED", "Authentication required.");
        }

        ContactRevealRequest? body;
        try
        {
            body = JsonSerializer.Deserialize(request.Body ?? "", AppJsonContext.Default.ContactRevealRequest);
        }
        catch (JsonException)
        {
            body = null;
        }

        var listingType = body?.ListingType;
        var listingId = body?.ListingId;
        if (listingType is not (ListingReportRules.ListingCrop or ListingReportRules.ListingTrip)
            || string.IsNullOrWhiteSpace(listingId) || listingId.Length > ListingReportRules.MaxListingIdLength
            || listingId.Contains('#'))
        {
            return LambdaResponse.Error(400, "CONTACT_VALIDATION", "listingType must be crop or trip and listingId is required.");
        }

        // The same per-user, per-minute limiter as /sync (one shared window).
        if (_rateLimitService != null)
        {
            var allowed = await _rateLimitService.CheckSyncAllowedAsync(callerId);
            if (!allowed.IsSuccess)
            {
                return LambdaResponse.RateLimited(allowed.Error!.Code, allowed.Error.Message, 60);
            }

            await _rateLimitService.RecordSyncAsync(callerId);
        }

        var limits = ReportRateLimits;
        if (_userRepo == null || _transactionAuditRepo == null || limits == null)
        {
            context.Logger.LogError("Contact reveal unavailable: the users, transaction-audit or rate-limits table is not configured.");
            return ContactUnavailable();
        }

        try
        {
            var caller = await _userRepo.GetUserByIdAsync(callerId, consistentRead: true);
            if (AccountDeletionGuard.RefusalFor(caller) is { } refused)
            {
                return refused;
            }

            var role = caller?.Role ?? AuthHelper.GetClaim(request, "custom:role");
            if (caller == null || !string.Equals(role, "buyer", StringComparison.OrdinalIgnoreCase))
            {
                return LambdaResponse.Error(403, "CONTACT_FORBIDDEN", "Only buyers can ask for a listing's phone number.");
            }

            // Section 7 (1.1.2): an account held for review gets no number, as it sends no request.
            if (_fraudService != null
                && RiskGatePolicy.TierAtUserGate(await _fraudService.GetUserRiskScoreAsync(callerId)) == RiskTier.Critical)
            {
                return LambdaResponse.Error(403, RiskGatePolicy.AccountHeldCode, RiskGatePolicy.AccountHeldMessage);
            }

            var ownerId = await ReadActiveListingOwnerAsync(listingType, listingId);
            if (ownerId == null)
            {
                return ContactNotFound();
            }

            if (ownerId == callerId)
            {
                return LambdaResponse.Error(403, "CONTACT_FORBIDDEN", "This is your own listing.");
            }

            var owner = await _userRepo.GetUserByIdAsync(ownerId, consistentRead: true);
            // A restricted owner takes no new request (reputation-api.md 8.2), so their number is not
            // given out either; the answer never says why.
            if (owner == null || !string.IsNullOrEmpty(owner.DeletionState) || owner.Suspended
                || string.IsNullOrWhiteSpace(owner.PhoneNumber)
                || (ReputationGatesEnabled && ReputationGate.CheckCounterparty(owner, DateTime.UtcNow) != null))
            {
                return ContactNotFound();
            }

            if (owner.BlockedUserIds.Contains(callerId))
            {
                return LambdaResponse.Error(403, "CONTACT_BLOCKED", "This user does not share their phone number with you.");
            }

            // A listing already revealed today costs no quota.
            var now = ReportClock();
            var listingKey = LiteRevealListingKey(callerId, listingType, listingId, now);
            var revealedToday = await limits.GetAsync(listingKey) != null;
            if (!revealedToday)
            {
                var count = await limits.IncrementAsync(LiteRevealDayKey(callerId, now), LiteDayCounterTtlSeconds);
                if (count > LiteDailyRevealLimit)
                {
                    return LambdaResponse.RateLimited("CONTACT_RATE_LIMITED",
                        $"You can ask for at most {LiteDailyRevealLimit} phone numbers a day. Try again tomorrow.");
                }
            }

            // The audit row must land before the number leaves.
            await TransactionAuditWriter.EmitRequiredAsync(
                _transactionAuditRepo, listingId, listingType, listingId, ContactRevealedAction,
                AuditContext.From(request, callerId, "buyer"),
                metadata: $"buyerId={callerId};listingType={listingType};listingId={listingId};ownerId={ownerId}");

            if (!revealedToday)
            {
                await limits.IncrementAsync(listingKey, LiteDayCounterTtlSeconds);
            }

            return LambdaResponse.Ok(new ContactRevealResponse
            {
                ListingType = listingType,
                ListingId = listingId,
                OwnerId = ownerId,
                DisplayName = owner.DisplayName ?? owner.FullName ?? "",
                Phone = owner.PhoneNumber
            }, AppJsonContext.Default.ContactRevealResponse);
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"Contact reveal failed for {MoneyAlarmLog.LogId(callerId)} [{ex.GetType().Name}].");
            return ContactUnavailable();
        }
    }

    private static APIGatewayProxyResponse ContactNotFound()
        => LambdaResponse.Error(404, "CONTACT_NOT_FOUND", "This listing is not available.");

    private static APIGatewayProxyResponse ContactUnavailable()
        => LambdaResponse.Error(503, "CONTACT_UNAVAILABLE", "The phone number could not be read. Please try again.");

    /// <summary>A crop listing buyers can still act on: not deleted, and <c>available</c>.</summary>
    private static bool IsActiveCrop(Dictionary<string, object> crop)
        => !CropRepository.IsDeleted(crop)
           && string.Equals(ItemString(crop, "status") is { Length: > 0 } status ? status : "available",
               "available", StringComparison.OrdinalIgnoreCase);

    /// <summary>A trip buyers can still act on: <c>open</c>.</summary>
    private static bool IsActiveTrip(Dictionary<string, AttributeValue> trip)
        => string.Equals(AttrString(trip, "status") is { Length: > 0 } status ? status : "open",
            "open", StringComparison.OrdinalIgnoreCase);

    /// <summary>The owner of a listing buyers can still act on (an available crop, an open trip), else null.</summary>
    private async Task<string?> ReadActiveListingOwnerAsync(string listingType, string listingId)
    {
        if (listingType == ListingReportRules.ListingCrop)
        {
            var crop = await _cropRepo.GetByIdAsync(listingId);
            if (crop == null || !IsActiveCrop(crop))
            {
                return null;
            }

            var farmerId = ItemString(crop, "farmerId");
            return farmerId.Length == 0 ? null : farmerId;
        }

        var trip = await GetTripItemAsync(listingId);
        if (trip == null || !IsActiveTrip(trip))
        {
            return null;
        }

        var truckerId = AttrString(trip, "truckerId");
        return truckerId.Length == 0 ? null : truckerId;
    }
}
