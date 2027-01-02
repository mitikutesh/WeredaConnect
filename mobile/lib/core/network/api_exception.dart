/// Network and API exceptions for error handling
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/network/json_body.dart';
import 'package:wereda_connect/core/security/security_events.dart';

/// Base exception for all API errors
sealed class ApiException implements Exception {
  const ApiException(this.message, [this.statusCode, this.code, this.reason]);

  final String message;
  final int? statusCode;

  /// The server's machine-readable error code (for example `ESCROW_024`) from
  /// the `{"error": {"code": ..., "message": ...}}` envelope, when the
  /// response carried one. Clients key their copy on it: a status alone
  /// cannot tell "already paid for this delivery" from "funds already held
  /// for this order" (SIM-24).
  final String? code;

  /// Which refusal a shared [code] is (`error.reason`, FUP-180), for example
  /// `refund_scheduled` under `ESCROW_INVALID_TRANSITION`
  /// (escrow-protocol.md 2.39.0). Null when the server sent none, which every
  /// server before that version does.
  final String? reason;

  @override
  String toString() =>
      'ApiException: $message${statusCode != null ? ' (HTTP $statusCode)' : ''}';
}

/// Network connectivity error (no internet, timeout, etc.)
final class NetworkException extends ApiException {
  const NetworkException([super.message = 'Network error occurred']);
}

/// Server returned an error response (4xx, 5xx)
final class ServerException extends ApiException {
  const ServerException(
    super.message,
    super.statusCode, [
    super.code,
    super.reason,
  ]);
}

/// Authentication/authorization error (401, 403)
final class AuthException extends ApiException {
  const AuthException([
    super.message = 'Authentication failed',
    super.statusCode = 401,
    super.code,
    super.reason,
  ]);
}

/// Server error code for "step-up required": the ID token's `auth_time` is
/// older than the freshness window for a money action (payments up to
/// 10,000 ETB, large disputes).
const String stepUpRequiredCode = 'AUTH_040';

/// Server error code for "Fayda step-up required": a payment above 10,000 ETB
/// needs a Fayda login within the freshness window (a password is not enough).
const String faydaStepUpRequiredCode = 'AUTH_041';

/// Sync rejection prefix when a payment needs Fayda KYC or a verified phone.
const String orderKycRequiredCode = 'ORDER_KYC_REQUIRED';

/// REST error code (HTTP 410) for a write from an account that is being or
/// has been deleted (account-deletion.md, sync-protocol.md 1.26.0). The body
/// carries the server's `deletionState`.
const String accountGoneCode = 'ACCOUNT_004';

/// The `deletionState` of a deletion the server started but did not finish.
/// It can still abort, so it is the one state the client does not wipe for.
const String deletionInProgressState = 'in_progress';

/// The `deletionState` of a `410 ACCOUNT_004` answer
/// (`{"error":{"code":"ACCOUNT_004","deletionState":"completed",...}}`), or
/// null for any other answer. A refusal without a state reads as `''`.
String? accountGoneState(int? statusCode, Object? body) {
  if (statusCode != 410) return null;
  final error = decodeJsonMap(body)?['error'];
  if (error is! Map || error['code'] != accountGoneCode) return null;
  final state = error['deletionState'];
  return state is String ? state : '';
}

/// REST error code (HTTP 403) for a suspended account. Sign-in, OTP and token
/// refresh answer it, and since sync-protocol.md 1.48.0 so do `/sync` and the
/// other write endpoints (reputation-api.md 8.4).
const String accountSuspendedCode = 'AUTH_025';

/// True for a `403 AUTH_025` answer
/// (`{"error":{"code":"AUTH_025","message":"Account suspended."}}`).
bool isAccountSuspended(int? statusCode, Object? body) {
  if (statusCode != 403) return false;
  final error = decodeJsonMap(body)?['error'];
  return error is Map && error['code'] == accountSuspendedCode;
}

/// The server wants the user to confirm it is them before a money action
/// (REST 403 `AUTH_040` for the password, `AUTH_041` for Fayda). Not an
/// [AuthException]: the session is still valid, so callers must
/// re-authenticate and retry instead of logging out.
final class StepUpRequiredException extends ApiException {
  const StepUpRequiredException([
    super.message = 'Please confirm it is you',
    super.statusCode = 403,
    super.code = stepUpRequiredCode,
  ]);

  /// True when only a fresh Fayda login satisfies the server (AUTH_041).
  bool get requiresFayda => code == faydaStepUpRequiredCode;
}

/// Whether a /sync per-operation error message is a step-up rejection of
/// either kind (`AUTH_040: ...` password, `AUTH_041: ...` Fayda).
bool isStepUpRequiredMessage(String? message) =>
    message != null &&
    (message.startsWith(stepUpRequiredCode) ||
        message.startsWith(faydaStepUpRequiredCode));

/// Whether a /sync per-operation error message asks for a Fayda login
/// (`AUTH_041: ...`).
bool isFaydaStepUpRequiredMessage(String? message) =>
    message != null && message.startsWith(faydaStepUpRequiredCode);

/// Whether a /sync per-operation error message is a KYC gate rejection
/// (`ORDER_KYC_REQUIRED: ...`).
bool isKycRequiredMessage(String? message) =>
    message != null && message.startsWith(orderKycRequiredCode);

/// Sync rejection prefix, and REST error code (`403` on `/escrow/initiate`
/// and `/escrow/order-checkout`), when the account is under review (risk
/// tier CRITICAL, fraud-detection-architecture.md section 17.3): a crop, trip
/// or order create or a payment is refused and nothing is written. The same
/// command gets the same answer until support clears the account.
const String fraudAccountHeldCode = 'FRAUD_ACCOUNT_HELD';

/// Whether a /sync per-operation error message refuses the action because
/// the account is under review (`FRAUD_ACCOUNT_HELD: ...`). Permanent like
/// every `FRAUD_*` rejection.
bool isFraudAccountHeldMessage(String? message) =>
    message != null && message.startsWith(fraudAccountHeldCode);

/// Whether a /sync per-operation error message is a permanent order
/// rejection whose local change the client must undo: every `ORDER_*` code
/// except `ORDER_KYC_REQUIRED`, which keeps its own revert and Fayda prompt
/// (specs/contracts/sync-protocol.md 1.10.0), and the refusals of an order
/// create for the buyer's profile ([isOrderProfileRefusalMessage], 1.73.0),
/// which a retry can pass. Replaying the same payload gets the same answer,
/// so these are never retried.
bool isRevertableRejectionMessage(String? message) =>
    message != null &&
    message.startsWith('ORDER_') &&
    !isKycRequiredMessage(message) &&
    !isOrderProfileRefusalMessage(message);

/// Sync rejection prefix when the buyer cancels an accepted order before its
/// pickup deadline passed, or after the crops were picked up (ESC-06,
/// sync-protocol.md 1.13.0).
const String orderCancelNotAllowedCode = 'ORDER_CANCEL_NOT_ALLOWED';

/// Whether a /sync per-operation error message refuses an order cancel
/// (`ORDER_CANCEL_NOT_ALLOWED: ...`). Permanent like every `ORDER_*` refusal:
/// the local cancel is undone and the buyer may cancel again once allowed.
bool isOrderCancelNotAllowedMessage(String? message) =>
    message != null && message.startsWith(orderCancelNotAllowedCode);

/// The reason tokens of an order cancel refused for the order's money
/// (FUP-180, sync-protocol.md 1.81.0), sent before the 1.49.0 sentence:
/// `ORDER_CANCEL_NOT_ALLOWED: payment_held: The payment is ...`. A dispute
/// froze or decided it, a settlement owns it, or it is held for review.
const String orderCancelPaymentDisputedReason = 'payment_disputed';
const String orderCancelPaymentSettlingReason = 'payment_settling';
const String orderCancelPaymentHeldReason = 'payment_held';

const Set<String> _orderCancelPaymentReasons = {
  orderCancelPaymentDisputedReason,
  orderCancelPaymentSettlingReason,
  orderCancelPaymentHeldReason,
};

/// The sentence of the payment refusal that servers before sync-protocol.md
/// 1.81.0 send with no reason token (1.49.0 pins it). Read only when no token
/// this build knows is there.
const String _orderCancelPaymentPhrase = 'payment is being settled or reviewed';

final RegExp _orderCancelReasonPattern =
    RegExp('^$orderCancelNotAllowedCode: ([a-z]+(?:_[a-z]+)*): ');

/// The reason token of an `ORDER_CANCEL_NOT_ALLOWED` refusal (1.81.0), or
/// null when it carries none: a refusal that is not about the payment, or
/// any refusal of an older server.
String? orderCancelRefusalReason(String? message) =>
    isOrderCancelNotAllowedMessage(message)
        ? _orderCancelReasonPattern.firstMatch(message!)?.group(1)
        : null;

/// Whether an order cancel was refused because of the order's money, not
/// its pickup (FUP-32): keyed on the reason token (FUP-180), so the buyer is
/// told about the payment instead of the pickup rule (FUP-77). An answer
/// without a token this build knows (an older server, or a reason added
/// later) falls back to the 1.49.0 phrase.
bool isOrderCancelPaymentBusyMessage(String? message) {
  if (!isOrderCancelNotAllowedMessage(message)) return false;
  if (_orderCancelPaymentReasons.contains(orderCancelRefusalReason(message))) {
    return true;
  }
  // An older server, or a reason this build does not know.
  return message!.contains(_orderCancelPaymentPhrase);
}

/// Whether an order cancel was refused because its payment is held for review
/// (`ORDER_CANCEL_NOT_ALLOWED: payment_held: ...`, FUP-180). Only the token
/// says it: an older server's answer reads as [isOrderCancelPaymentBusyMessage].
bool isOrderCancelPaymentHeldMessage(String? message) =>
    orderCancelRefusalReason(message) == orderCancelPaymentHeldReason;

/// Sync rejection prefix when a party tries to cancel a delivery after pickup
/// (ESC-08, sync-protocol.md 1.11.0).
const String deliveryCancelNotAllowedCode = 'DELIVERY_CANCEL_NOT_ALLOWED';

/// Whether a /sync per-operation error message refuses a delivery cancel
/// (`DELIVERY_CANCEL_NOT_ALLOWED: ...`). Permanent: the delivery was picked
/// up, so the client undoes its local cancel instead of retrying.
bool isDeliveryCancelRefusalMessage(String? message) =>
    message != null && message.startsWith(deliveryCancelNotAllowedCode);

/// Sync rejection prefix when a delivery dispute cannot freeze the payment
/// (ESC-07, sync-protocol.md 1.12.0): it is queued for an admin payout, being
/// settled, no longer held, or not on record. Nothing was written.
const String deliveryDisputeRefusedCode = 'DELIVERY_DISPUTE_REFUSED';

/// Sync rejection prefix when a delivery dispute comes after the 48-hour
/// window.
const String deliveryDisputeExpiredCode = 'DELIVERY_DISPUTE_EXPIRED';

/// Whether a /sync per-operation error message refuses a delivery dispute
/// (`DELIVERY_DISPUTE_REFUSED: ...`). Permanent: the client undoes its local
/// dispute instead of retrying.
bool isDeliveryDisputeRefusalMessage(String? message) =>
    message != null && message.startsWith(deliveryDisputeRefusedCode);

/// Whether a /sync per-operation error message refuses a delivery dispute
/// raised after the 48-hour window (`DELIVERY_DISPUTE_EXPIRED: ...`).
/// Permanent since ESC-07: the client undoes its local dispute.
bool isDeliveryDisputeExpiredMessage(String? message) =>
    message != null && message.startsWith(deliveryDisputeExpiredCode);

/// Sync rejection prefix when a message goes into a thread whose contact is
/// not open (ESC-48, sync-protocol.md 1.15.0): any crop or trip thread, or an
/// order or delivery thread before the farmer accepted the paid order or after
/// the money went back. The server never stored the message.
const String contactLockedCode = 'MESSAGE_CONTACT_LOCKED';

/// Whether a /sync per-operation error message refuses a message because the
/// thread's contact is not open (`MESSAGE_CONTACT_LOCKED: ...`). Permanent:
/// the client removes its local copy instead of retrying.
bool isContactLockedMessage(String? message) =>
    message != null && message.startsWith(contactLockedCode);

/// WC-281 (lite-mode.md sections 4 and 5): sync rejection prefixes of a
/// message the Lite server refuses: the sender is over the daily cap, or
/// the recipient blocked the sender.
const String messageRateLimitedCode = 'MESSAGE_RATE_LIMITED';
const String messageBlockedCode = 'MESSAGE_BLOCKED';

/// The sender may not write in that thread: in Lite a listing's owner before
/// the buyer wrote. In the full app, and on a Lite order thread, the phone
/// keeps retrying it as it always has.
const String messageForbiddenCode = 'MESSAGE_FORBIDDEN';

/// WC-281: in Lite a `MESSAGE_FORBIDDEN` on a crop or trip thread
/// ([contextType] `crop` or `trip`) is for good: the same message gets the
/// same answer, so it is removed and explained (the owner replies only)
/// instead of being resent on every reconnect.
bool isLiteListingMessageForbidden(String? message, String? contextType) =>
    Environment.lite &&
    message != null &&
    message.startsWith(messageForbiddenCode) &&
    (contextType == 'crop' || contextType == 'trip');

/// The `contextType` of a queued message operation's payload, or null.
String? messageContextTypeOf(String operationData) {
  try {
    final data = jsonDecode(operationData);
    return data is Map ? data['contextType'] as String? : null;
  } on Object {
    return null;
  }
}

/// WC-281: the Lite server's answer to a delivery, handoff or check-in
/// operation (a queue inherited from a full-app install). For good in a
/// Lite build: the operation is removed, not retried and not counted.
const String deliveryNotAvailableCode = 'DELIVERY_NOT_AVAILABLE';

bool isLiteDeliveryNotAvailableMessage(String? message) =>
    Environment.lite &&
    message != null &&
    message.startsWith(deliveryNotAvailableCode);

/// Whether a /sync per-operation error message refuses a message for good:
/// its thread is closed ([isContactLockedMessage]) or one of the Lite
/// refusals above. The server never stored it, and the same message always
/// gets the same answer, so the client removes its local copy and says why
/// instead of retrying.
bool isMessageRefusedMessage(String? message) =>
    message != null &&
    (message.startsWith(contactLockedCode) ||
        message.startsWith(messageRateLimitedCode) ||
        message.startsWith(messageBlockedCode) ||
        isLiteMessageValidationMessage(message));

/// WC-281: in Lite a buyer's first message on a listing that is sold, closed
/// or deleted is refused with `MESSAGE_VALIDATION`, for good. Only a Lite
/// build treats the code this way: the full app keeps its handling.
const String messageValidationCode = 'MESSAGE_VALIDATION';

/// The server's sentences under [messageValidationCode] that mean the
/// listing is gone. The code has other uses (`Order not found.` for a
/// message sent before its request's create went up, unknown fields, a
/// missing user): those are not this refusal and keep the queue's ordinary
/// retries, so a message written offline on a new request still goes once
/// the request is up.
const List<String> _listingGoneSentences = [
  'This listing is no longer available',
  'Listing not found',
  'Trip not found',
];

bool isLiteMessageValidationMessage(String? message) {
  if (!Environment.lite || message == null) return false;
  if (!message.startsWith(messageValidationCode)) return false;
  return _listingGoneSentences.any(message.contains);
}

/// Sync rejection prefixes when crop or trip text that buyers read carries a
/// phone number (FUP-49, sync-protocol.md 1.23.0), or an order's drop-off
/// note does (LT-12, sync-protocol.md 1.36.0). Nothing was written.
const String cropContactInTextCode = 'CROP_CONTACT_IN_TEXT';
const String tripContactInTextCode = 'TRIP_CONTACT_IN_TEXT';
const String orderContactInTextCode = 'ORDER_CONTACT_IN_TEXT';

/// Whether a /sync per-operation error message refuses a crop listing, a
/// trip or an order's drop-off note because its text holds a phone number.
/// Permanent: the same payload always gets the same answer, so it is never
/// resent (the order code is also an `ORDER_*` refusal, so the order is put
/// back to the server's view).
bool isContactInTextMessage(String? message) =>
    message != null &&
    (message.startsWith(cropContactInTextCode) ||
        message.startsWith(tripContactInTextCode) ||
        message.startsWith(orderContactInTextCode));

/// Sync rejection prefix when the buyer's drop-off note changes after pickup
/// (LT-12, sync-protocol.md 1.36.0). Permanent like every `ORDER_*` refusal:
/// the order is put back to the server's view.
const String orderDropoffNoteLockedCode = 'ORDER_DROPOFF_NOTE_LOCKED';

/// Whether a /sync per-operation error message refuses a drop-off note change
/// because the goods were picked up (`ORDER_DROPOFF_NOTE_LOCKED: ...`).
bool isDropoffNoteLockedMessage(String? message) =>
    message != null && message.startsWith(orderDropoffNoteLockedCode);

/// Sync rejection prefix when the order's drop-off point changes after
/// pickup (LT-14, sync-protocol.md 1.42.0). Permanent like every `ORDER_*`
/// refusal: the order is put back to the server's view.
const String orderDeliveryLocationLockedCode = 'ORDER_DELIVERY_LOCATION_LOCKED';

/// Whether a /sync per-operation error message refuses a drop-off point
/// change because the goods were picked up
/// (`ORDER_DELIVERY_LOCATION_LOCKED: ...`).
bool isDeliveryLocationLockedMessage(String? message) =>
    message != null && message.startsWith(orderDeliveryLocationLockedCode);

/// Sync rejection prefixes for a pickup or drop-off confirmed with a typed
/// handoff code (T-1, sync-protocol.md 1.33.0): the code is not the
/// delivery's, typed codes are locked for that step after five wrong ones
/// (a scanned QR still works; before pickup the farmer's Regenerate
/// unlocks, a trucker's drop-off has its own code because nothing can renew
/// it), or a paid delivery's typed code came without a location. Nothing was
/// written. `DELIVERY_CODE_LOCKED_DROPOFF` starts with
/// `DELIVERY_CODE_LOCKED`: check it first.
const String deliveryCodeMismatchCode = 'DELIVERY_CODE_MISMATCH';
const String deliveryCodeLockedCode = 'DELIVERY_CODE_LOCKED';
const String deliveryCodeLockedDropoffCode = 'DELIVERY_CODE_LOCKED_DROPOFF';
const String deliveryCodeGpsRequiredCode = 'DELIVERY_CODE_GPS_REQUIRED';

/// Whether a /sync per-operation error message refuses a typed handoff code
/// (`DELIVERY_CODE_MISMATCH`, `DELIVERY_CODE_LOCKED`,
/// `DELIVERY_CODE_LOCKED_DROPOFF` or `DELIVERY_CODE_GPS_REQUIRED`). Permanent: resending the same code gets the
/// same answer, so the client undoes its local pickup or delivery instead of
/// retrying (and never spends more of the five tries by itself).
bool isDeliveryCodeRejectionMessage(String? message) =>
    message != null &&
    (message.startsWith(deliveryCodeMismatchCode) ||
        message.startsWith(deliveryCodeLockedCode) ||
        message.startsWith(deliveryCodeGpsRequiredCode));

/// The buyer's confirm at a trucker's drop-off whose own code (ESC-35,
/// sync-protocol.md 1.58.0) is involved, told apart from the farmer's code
/// by the server's text, not by the code alone: the wait for the trucker's
/// code to sync (`DELIVERY_NONCE_PENDING` also waits for the farmer's QR or
/// a payment check), and the lock of the trucker's code, which the trucker
/// renews (`DELIVERY_CODE_LOCKED` also locks the farmer's code).
const String deliveryDropoffCodePendingText =
    "DELIVERY_NONCE_PENDING: Waiting for the trucker's drop-off QR code";

/// The wait for the farmer's pickup QR to reach the server: like the
/// trucker's above, a wait for a code (the payment check and the wait for
/// the pickup share `DELIVERY_NONCE_PENDING` and are not about a code).
const String deliveryPickupCodePendingText =
    "DELIVERY_NONCE_PENDING: Waiting for the farmer's QR code";
const String deliveryDropoffCodeLockedText =
    'DELIVERY_CODE_LOCKED: Too many wrong codes for this drop-off.';

/// A trucker's drop-off code the server answered `success` for but did not
/// keep (ESC-35): another drop-off code is on record (made on another phone
/// or browser), or the delivery has no pickup code on the server.
const String dropoffCodeSupersededCode = 'DROPOFF_CODE_SUPERSEDED';
const String dropoffCodeNotStoredCode = 'DROPOFF_CODE_NOT_STORED';

/// Sync rejection prefix when a change reaches a delivery that is already
/// cancelled (sync-protocol.md 1.45.0, FUP-128). A party who is behind the
/// cancel gets a `conflict` with the row; the error is left for a change
/// sent at the cancelled version (one queued behind the change that lost).
const String deliveryAlreadyCancelledCode = 'DELIVERY_ALREADY_CANCELLED';

/// Whether a /sync per-operation error message refuses a change to a
/// cancelled delivery (`DELIVERY_ALREADY_CANCELLED: ...`). Permanent: a
/// cancelled delivery never leaves that status, so the client puts the
/// delivery back from the server instead of retrying.
bool isDeliveryAlreadyCancelledMessage(String? message) =>
    message != null && message.startsWith(deliveryAlreadyCancelledCode);

/// The start of the server's refusal of a delivery status change while the
/// delivery is `pending` (`SyncFunction`, delivery update): it holds the
/// delivery where a refused pickup left it (FUP-493, FUP-672).
const String deliveryTransitionFromPendingText =
    "DELIVERY_INVALID_TRANSITION: Cannot transition from 'pending'";

/// Sync rejection prefixes when a change reaches a trip that is over
/// (`cancelled`, `delivered` or deleted; trip-listing-api.md 2.4.0). A
/// trucker who is behind gets a `conflict` with the row; the error is left
/// for a change sent at the stored version.
const String tripTerminalStateCode = 'TRIP_TERMINAL_STATE';
const String tripAlreadyCancelledCode = 'TRIP_ALREADY_CANCELLED';

/// Whether a /sync per-operation error message refuses a change to a trip
/// that is over (`TRIP_TERMINAL_STATE: ...` or `TRIP_ALREADY_CANCELLED:
/// ...`, sync-protocol.md 1.45.0). Permanent: a finished trip never changes
/// again, so the client puts the trip back from the server instead of
/// retrying.
bool isTripOverMessage(String? message) =>
    message != null &&
    (message.startsWith(tripTerminalStateCode) ||
        message.startsWith(tripAlreadyCancelledCode));

/// Sync rejection prefix of a pickup or delivery confirm refused for its GPS
/// (F12-SEC-05): `DELIVERY_GPS_PROXIMITY: <reason>: <text>` (FUP-439,
/// sync-protocol.md 1.62.0). Nothing was written. Permanent: the same payload
/// always gets the same answer, so the client undoes its local pickup or
/// delivery instead of retrying. The reason ([DeliveryGpsRefusal]), never the
/// text, picks what the user is told.
const String deliveryGpsProximityCode = 'DELIVERY_GPS_PROXIMITY';

/// Whether a /sync per-operation error message refuses a handoff for its GPS
/// (`DELIVERY_GPS_PROXIMITY: ...`), whatever the reason.
bool isDeliveryGpsProximityMessage(String? message) =>
    message != null && message.startsWith(deliveryGpsProximityCode);

/// Why a handoff was refused for its GPS: the reason token right after
/// [deliveryGpsProximityCode].
enum DeliveryGpsRefusal {
  /// `pickup_far`: the trucker's pickup is more than 5 km from the listing.
  pickupFar,

  /// `self_pickup_no_fix`: a self-pickup confirm sent no location.
  selfPickupNoFix,

  /// `self_pickup_no_farm_point`: the listing has no point to check a
  /// self-pickup against.
  selfPickupNoFarmPoint,

  /// `self_pickup_far`: a self-pickup confirm more than 5 km from the farm.
  selfPickupFar,

  /// `dropoff_far`: a delivery confirm more than 5 km from both drop-off
  /// points.
  dropoffFar,

  /// No reason this build knows: a server before FUP-439 (its text comes
  /// right after the code) or a reason added later.
  unknown;

  /// The reason of a [deliveryGpsProximityCode] refusal [message].
  static DeliveryGpsRefusal fromMessage(String message) {
    if (!isDeliveryGpsProximityMessage(message)) return unknown;
    final rest = message.substring(deliveryGpsProximityCode.length);
    final token = rest.startsWith(':')
        ? rest.substring(1).trimLeft().split(':').first.trim()
        : '';
    return switch (token) {
      'pickup_far' => pickupFar,
      'self_pickup_no_fix' => selfPickupNoFix,
      'self_pickup_no_farm_point' => selfPickupNoFarmPoint,
      'self_pickup_far' => selfPickupFar,
      'dropoff_far' => dropoffFar,
      _ => unknown,
    };
  }
}

/// Whether a /sync per-operation error message refuses a delivery change for
/// good and the client must put the delivery back from the server: a cancel
/// after pickup (ESC-08), a dispute that was refused or too late (ESC-07), a
/// typed handoff code that was refused (T-1), a handoff without the
/// farmer's QR nonce (FUP-138), a change to a delivery that is already
/// cancelled (FUP-128), or a handoff refused for its GPS (FUP-439).
bool isRevertableDeliveryRejectionMessage(String? message) =>
    isDeliveryAlreadyCancelledMessage(message) ||
    isDeliveryCancelRefusalMessage(message) ||
    isDeliveryDisputeRefusalMessage(message) ||
    isDeliveryDisputeExpiredMessage(message) ||
    isDeliveryCodeRejectionMessage(message) ||
    isDeliveryNonceMissingMessage(message) ||
    isDeliveryGpsProximityMessage(message);

/// WC-281 (lite-mode.md 1.1.0): a Lite request create the farmer's block
/// refuses. Permanent under the `ORDER_*` rule; has its own text.
const String orderBlockedCode = 'ORDER_BLOCKED';

/// WC-281 (lite-mode.md 1.1.0): a Lite request create over the buyer's
/// daily limit (20 requests). Permanent under the `ORDER_*` rule: the
/// request is removed and the buyer sends it again another day.
const String orderRateLimitedCode = 'ORDER_RATE_LIMITED';

bool isOrderBlockedMessage(String? message) =>
    message != null && message.startsWith(orderBlockedCode);

bool isOrderRateLimitedMessage(String? message) =>
    message != null && message.startsWith(orderRateLimitedCode);

/// Sync rejection prefix when a farmer's or trucker's response to an order
/// comes after its deadline (three-party commitments, spec section 8).
/// Permanent under the `ORDER_*` rule; has its own text.
const String orderDeadlinePassedCode = 'ORDER_DEADLINE_PASSED';

/// Sync rejection prefix when the trip an order names cannot take it
/// (route, date, room or owner). Permanent under the `ORDER_*` rule.
const String orderTripNotEligibleCode = 'ORDER_TRIP_NOT_ELIGIBLE';

/// Sync rejection prefix when no more replacement trucks may be tried for an
/// order after transport failures. Permanent under the `ORDER_*` rule.
const String orderTransportAttemptsExceededCode =
    'ORDER_TRANSPORT_ATTEMPTS_EXCEEDED';

/// Sync rejection prefix when a farmer's or trucker's answer is not open:
/// the farmer has not accepted yet (the trucker waits), or the request was
/// already answered or closed (ESC-15, sync-protocol.md 1.29.0). Permanent
/// under the `ORDER_*` rule; has its own text.
const String orderResponseNotPendingCode = 'ORDER_RESPONSE_NOT_PENDING';

/// Whether a /sync per-operation error message refuses an answer that is not
/// open (`ORDER_RESPONSE_NOT_PENDING: ...`).
bool isOrderResponseNotPendingMessage(String? message) =>
    message != null && message.startsWith(orderResponseNotPendingCode);

/// Whether a /sync per-operation error message is a response after the
/// order's deadline (`ORDER_DEADLINE_PASSED: ...`).
bool isOrderDeadlinePassedMessage(String? message) =>
    message != null && message.startsWith(orderDeadlinePassedCode);

/// Whether a /sync per-operation error message says the named trip cannot
/// take the order (`ORDER_TRIP_NOT_ELIGIBLE: ...`).
bool isOrderTripNotEligibleMessage(String? message) =>
    message != null && message.startsWith(orderTripNotEligibleCode);

/// Whether a /sync per-operation error message says no more trucks may be
/// tried for the order (`ORDER_TRANSPORT_ATTEMPTS_EXCEEDED: ...`).
bool isOrderTransportAttemptsExceededMessage(String? message) =>
    message != null && message.startsWith(orderTransportAttemptsExceededCode);

/// Sync rejection prefix when the acting account, or on a buyer's order
/// create the listing's or trip's owner, is restricted by reputation
/// (ESC-29, sync-protocol.md 1.17.0): crop create, trip create, order accept
/// and order create. Permanent; the local change is undone.
const String reputationRestrictedCode = 'REPUTATION_RESTRICTED';

/// Sync rejection prefix when a trip with booked orders is changed in a way
/// its bookings forbid (ESC-17): date, price, route or a capacity below what
/// is booked. Permanent; the local trip goes back to the server's row.
const String tripHasBookingsCode = 'TRIP_HAS_BOOKINGS';

/// Sync rejection prefix when an order names a trip that has no room left
/// (ESC-17). An order refusal: permanent, the local order is undone.
const String tripCapacityExceededCode = 'TRIP_CAPACITY_EXCEEDED';

/// Sync rejection prefix when a listing with funded or accepted orders is
/// removed, or its quantity dropped below what those orders hold (ESC-18).
/// Permanent; the local listing goes back to the server's row.
const String cropHasActiveOrdersCode = 'CROP_HAS_ACTIVE_ORDERS';

/// Sync rejection prefix when this app build is below the server's minimum
/// (ESC-25, the minimum-version gate on order commands, spec K1). Permanent
/// for an order: the local order is undone like any order refusal. Any other
/// operation is still valid, so it is kept pending for the updated build and
/// never undone. Either way the user is asked to update.
const String appUpdateRequiredCode = 'APP_UPDATE_REQUIRED';

/// Whether a /sync per-operation error message is a reputation refusal
/// (`REPUTATION_RESTRICTED: ...`).
bool isReputationRestrictedMessage(String? message) =>
    message != null && message.startsWith(reputationRestrictedCode);

/// ESC-31: when the restriction of a `REPUTATION_RESTRICTED: until=...:`
/// refusal ends (reputation-api.md 8.1), read from anywhere in [message] (a
/// bloc keeps the exception's text, not the bare message). Null when the
/// text carries no date: `until=review` (an admin review is open, no end
/// date yet), the `counterparty` form of a refused order create, the
/// wording for old builds, or anything that does not parse.
DateTime? reputationRestrictedUntil(String? message) {
  if (message == null) return null;
  final match = _reputationRestrictedUntilPattern.firstMatch(message);
  if (match == null) return null;
  return DateTime.tryParse(match.group(1)!)?.toUtc();
}

final RegExp _reputationRestrictedUntilPattern =
    RegExp('$reputationRestrictedCode: until=(\\S+): ');

/// Whether a /sync per-operation error message refuses a trip change because
/// of its bookings (`TRIP_HAS_BOOKINGS: ...`).
bool isTripHasBookingsMessage(String? message) =>
    message != null && message.startsWith(tripHasBookingsCode);

/// Whether a /sync per-operation error message refuses an order because its
/// trip is full (`TRIP_CAPACITY_EXCEEDED: ...`).
bool isTripCapacityExceededMessage(String? message) =>
    message != null && message.startsWith(tripCapacityExceededCode);

/// Whether a /sync per-operation error message refuses a listing change
/// because of its active orders (`CROP_HAS_ACTIVE_ORDERS: ...`).
bool isCropHasActiveOrdersMessage(String? message) =>
    message != null && message.startsWith(cropHasActiveOrdersCode);

/// Whether a /sync per-operation error message says the app is too old
/// (`APP_UPDATE_REQUIRED: ...`).
bool isAppUpdateRequiredMessage(String? message) =>
    message != null && message.startsWith(appUpdateRequiredCode);

/// Whether a /sync per-operation error message refuses a crop listing change
/// for good and the client must put the listing back from the server (or
/// remove a refused create): the farmer is restricted or the listing has
/// active orders (sync-protocol.md 1.17.0), its text holds a phone number, or
/// the account is under review (FUP-51). Only these codes: a `CROP_` prefix
/// alone says nothing the server holds (`CROP_VALIDATION` is permanent but not
/// undone since 1.72.0, and `CROP_PROFILE_UNAVAILABLE` keeps retrying).
/// `APP_UPDATE_REQUIRED` is not one either: the same listing goes through once
/// the app is updated.
bool isRevertableListingRejectionMessage(String? message) =>
    isReputationRestrictedMessage(message) ||
    isCropHasActiveOrdersMessage(message) ||
    (message != null && message.startsWith(cropContactInTextCode)) ||
    isFraudAccountHeldMessage(message);

/// Sync rejection prefix of a create the server refused as a duplicate. On a
/// crop listing: a similar listing, or the same lot, is already listed
/// (crop-listing-api.md rule 13). On a trip: the trucker already has an open
/// trip on that route, departure day and vehicle (trip-listing-api.md rule
/// 14). Nothing was written.
const String fraudDuplicateListingCode = 'FRAUD_DUPLICATE_LISTING';

/// Whether a /sync per-operation error message refuses a create as a
/// duplicate (`FRAUD_DUPLICATE_LISTING: ...`). The entity type says which
/// kind: the code is one for crop listings and trips.
bool isDuplicateListingMessage(String? message) =>
    message != null && message.startsWith(fraudDuplicateListingCode);

/// Whether a /sync per-operation error message refuses a trip change for
/// good and the client must put the trip back from the server (or remove a
/// refused create): the trucker is restricted or the trip has bookings
/// (sync-protocol.md 1.17.0), its text holds a phone number, the account
/// is under review (FUP-51), the trip is already over (FUP-128), or the
/// create is a duplicate of a trip the trucker already has (trip-listing-api
/// 2.10.0: only a create gets it, so the local copy is removed and My Trips
/// shows the trip that is on the server). Only these codes, for the same
/// reasons as [isRevertableListingRejectionMessage].
bool isRevertableTripRejectionMessage(String? message) =>
    isTripOverMessage(message) ||
    isReputationRestrictedMessage(message) ||
    isTripHasBookingsMessage(message) ||
    (message != null && message.startsWith(tripContactInTextCode)) ||
    isFraudAccountHeldMessage(message) ||
    isDuplicateListingMessage(message);

/// Sync rejection prefix when the live gateway refuses a payment whose order
/// total one Telebirr payment cannot take (FUP-22, sync-protocol.md 1.24.0).
/// Nothing was written.
const String orderPaymentTotalOutOfRangeCode =
    'ORDER_PAYMENT_TOTAL_OUT_OF_RANGE';

/// Whether a /sync per-operation error message is the live gateway's refusal
/// of a payment whose order total one Telebirr payment cannot take
/// (`ORDER_PAYMENT_TOTAL_OUT_OF_RANGE: ...`, sync-protocol.md 1.24.0). The
/// `ORDER_VALIDATION` text servers sent before 1.24.0 is no longer matched
/// (FUP-84): it reads as a generic order refusal.
bool isPaymentTotalOutOfRangeMessage(String? message) =>
    message != null && message.startsWith(orderPaymentTotalOutOfRangeCode);

/// Sync rejection prefix when the live gateway refuses a payment method it
/// cannot fund (FUP-20, sync-protocol.md 1.16.0): a bank transfer
/// (`cbe_transfer`) until ESC-46 builds CBE verification, or any method other
/// than `telebirr`. Nothing was written; the buyer pays with Telebirr.
const String orderPaymentMethodUnavailableCode =
    'ORDER_PAYMENT_METHOD_UNAVAILABLE';

/// Whether a /sync per-operation error message refuses the payment method
/// (`ORDER_PAYMENT_METHOD_UNAVAILABLE: ...`). Permanent like every `ORDER_*`
/// refusal: the local payment is undone.
bool isPaymentMethodUnavailableMessage(String? message) =>
    message != null && message.startsWith(orderPaymentMethodUnavailableCode);

/// Prefix of every `location_ping` refusal (live-trip-api.md section 1,
/// sync-protocol.md 1.31.0).
const String locationCodePrefix = 'LOCATION_';

/// The one `location_ping` answer that is not a refusal: the server sends it
/// with status `deferred` while no delivery of the trip is on the road yet, so
/// the client re-queues the ping without spending a retry.
const String locationNotActiveCode = 'LOCATION_NOT_ACTIVE';

/// Refusal of a ping captured after every delivery of the trip left the road:
/// the phone also stops sharing for that trip.
const String locationSharingEndedCode = 'LOCATION_SHARING_ENDED';

/// Whether a /sync per-operation error message refuses a check-in for good
/// (`LOCATION_VALIDATION`, `LOCATION_NOT_TRUCKER`, `LOCATION_SHARING_ENDED`,
/// `LOCATION_RATE_LIMITED`, `LOCATION_STALE`). Every `LOCATION_*` code is
/// permanent except `LOCATION_NOT_ACTIVE`; an unprefixed error (a failed read
/// on the server) is retried.
bool isLocationRejectionMessage(String? message) =>
    message != null &&
    message.startsWith(locationCodePrefix) &&
    !message.startsWith(locationNotActiveCode);

/// Whether a /sync per-operation error message ends sharing for the ping's
/// trip (`LOCATION_SHARING_ENDED: ...`).
bool isLocationSharingEndedMessage(String? message) =>
    message != null && message.startsWith(locationSharingEndedCode);

/// Sync rejection prefix when a pickup or drop-off goes without the farmer's
/// QR nonce (FRD-11, `delivery-verification-api.md` 1.24.0): the operation
/// carries no scanned nonce or typed code while the server holds one, or the
/// farmer's nonce never reached the server within 14 days. Permanent and
/// reverted (FUP-138): the same operation always gets the same answer, so the
/// delivery goes back to the server's view. `DELIVERY_NONCE_PENDING` (the
/// nonce may still sync) comes as `deferred`, not as this error.
const String deliveryNonceMissingCode = 'DELIVERY_NONCE_MISSING';

/// Whether a /sync per-operation error message refuses a handoff without the
/// farmer's QR nonce (`DELIVERY_NONCE_MISSING: ...`).
bool isDeliveryNonceMissingMessage(String? message) =>
    message != null && message.startsWith(deliveryNonceMissingCode);

/// FRD-08 refusals no retry can pass (FUP-110, sync-protocol.md 1.27.0):
/// every `*_UNAUTHORIZED` code but a role gate (a row or field that is not
/// the caller's), a rating of another user's order, and a changed identity
/// or money field. Permanent, not reverted: the honest apps never send these.
final RegExp _unauthorizedCodePattern = RegExp(
  r'^[A-Z][A-Z_]*_UNAUTHORIZED(:|$)',
);

/// A role gate (`CROP_UNAUTHORIZED: Only farmers can create crop listings.`
/// and the like) also answers a token without the role claim, a client
/// set-up problem the server does not score: the same operation passes once
/// the app sends a token with the role, so it keeps retrying.
final RegExp _roleGatePattern = RegExp(
  r'^[A-Z_]+_UNAUTHORIZED: Only (farmers|truckers|buyers) can ',
);
const String _ratingOfOthersOrderText =
    'RATING_FORBIDDEN: You can only rate your own orders.';
const String _immutableFieldText =
    'is immutable and cannot be changed on update.';

/// Whether a /sync per-operation error message is an FRD-08 refusal no retry
/// can pass. Not a role gate (see [_roleGatePattern]), not the other
/// `RATING_FORBIDDEN` texts (permanent since FUP-546 under their own rule,
/// [isRatingRefusalMessage]), and not the QR nonce codes other than
/// [deliveryNonceMissingCode] (a nonce regenerated offline passes once it
/// syncs).
bool isUnretryableFraudSignalMessage(String? message) =>
    message != null &&
    ((_unauthorizedCodePattern.hasMatch(message) &&
            !_roleGatePattern.hasMatch(message)) ||
        message.startsWith(_ratingOfOthersOrderText) ||
        ((message.startsWith('CROP_VALIDATION:') ||
                message.startsWith('TRIP_VALIDATION:') ||
                message.startsWith('DELIVERY_VALIDATION:')) &&
            message.contains(_immutableFieldText)));

/// Sync rejection prefix of every refused rating create the order decides
/// (rating-api.md Error Codes): not the caller's order, not delivered yet, or
/// in dispute.
const String ratingForbiddenCode = 'RATING_FORBIDDEN';

/// Whether a /sync per-operation error message refuses a rating create for
/// its order (`RATING_FORBIDDEN: ...`, FUP-546, sync-protocol.md 1.78.0).
/// Keyed on the code: the server sends the same operation the same answer
/// until the order moves on, so the rating is never resent, and the phone's
/// copy is removed. The text only picks the words
/// ([isRatingInDisputeMessage], [isRatingNotDeliveredMessage]).
///
/// WC-281 (lite-mode.md section 9): a create over the rater's daily cap
/// ([ratingRateLimitedCode]) is settled the same way. The rating was not
/// stored, so the phone's copy goes and the user rates again another day.
bool isRatingRefusalMessage(String? message) =>
    message != null &&
    (message.startsWith(ratingForbiddenCode) ||
        message.startsWith(ratingRateLimitedCode));

/// WC-281 (lite-mode.md section 9): sync rejection prefix of a rating create
/// over the ratings one account may give in a UTC day.
const String ratingRateLimitedCode = 'RATING_RATE_LIMITED';

bool isRatingRateLimitedMessage(String? message) =>
    message != null && message.startsWith(ratingRateLimitedCode);

/// Whether a rating was refused because the order's money is in dispute
/// (`RATING_FORBIDDEN: This order is in dispute and cannot be rated.`,
/// rating-api.md 1.6.0). The code is shared, so the sentence tells it apart.
bool isRatingInDisputeMessage(String? message) =>
    isRatingRefusalMessage(message) && message!.contains('in dispute');

/// Whether a rating was refused because the order is not delivered yet
/// (`RATING_FORBIDDEN: You can only rate a delivered order (delivered,
/// disbursing or settled).`, rating-api.md 1.1.0).
bool isRatingNotDeliveredMessage(String? message) =>
    isRatingRefusalMessage(message) &&
    message!.contains('only rate a delivered order');

/// What a server before sync-protocol.md 1.72.0 sent under `CROP_VALIDATION`
/// and `TRIP_VALIDATION`, and one before 1.73.0 under `ORDER_VALIDATION` and
/// `DELIVERY_VALIDATION`, when a profile could not be read or had no name: the
/// owner's or buyer's (`Your profile could not be read. ...`, `Add your name
/// to your profile before ...`) or a delivery party's (`The farmer profile
/// could not be read. ...`, `The farmer has no name on their profile. ...`).
/// A retry can pass all of them, so they keep retrying.
const List<String> _oldServerProfileTexts = [
  'profile could not be read',
  'Add your name to your profile',
  'has no name on their profile',
];

/// Sync rejection prefix when an order create's buyer profile cannot be read
/// (FUP-553, sync-protocol.md 1.73.0). Nothing was written; a retry can pass.
const String orderProfileUnavailableCode = 'ORDER_PROFILE_UNAVAILABLE';

/// Sync rejection prefix when an order create's buyer has no name on their
/// profile (FUP-553, sync-protocol.md 1.73.0). Nothing was written; the same
/// order passes once the buyer adds a name.
const String orderProfileIncompleteCode = 'ORDER_PROFILE_INCOMPLETE';

/// Whether a /sync per-operation error message refuses an order create for
/// the buyer's profile (FUP-553, sync-protocol.md 1.73.0):
/// [orderProfileUnavailableCode], [orderProfileIncompleteCode], or the same
/// texts under `ORDER_VALIDATION` from an older server
/// ([_oldServerProfileTexts]). The only `ORDER_*` refusals that are retried
/// besides `ORDER_KYC_REQUIRED`: the local order is kept and sent again.
bool isOrderProfileRefusalMessage(String? message) =>
    message != null &&
    (message.startsWith(orderProfileUnavailableCode) ||
        message.startsWith(orderProfileIncompleteCode) ||
        (message.startsWith('ORDER_VALIDATION:') &&
            _oldServerProfileTexts.any(message.contains)));

/// Whether a /sync per-operation error message refuses a crop listing, trip
/// or order create because the sender's own profile has no name
/// (`CROP_PROFILE_INCOMPLETE`, `TRIP_PROFILE_INCOMPLETE`, sync-protocol.md
/// 1.72.0; [orderProfileIncompleteCode], 1.73.0). Retried: the same create
/// passes once the user adds a name. Since 1.78.0 (FUP-570) the user is told
/// so.
bool isOwnProfileIncompleteMessage(String? message) =>
    message != null &&
    (message.startsWith('CROP_PROFILE_INCOMPLETE') ||
        message.startsWith('TRIP_PROFILE_INCOMPLETE') ||
        message.startsWith(orderProfileIncompleteCode));

/// Whether a /sync per-operation error message refuses a delivery create
/// because no name is known for one of its parties (the buyer, the farmer or
/// the trucker; `DELIVERY_PROFILE_INCOMPLETE`, sync-protocol.md 1.73.0).
/// Retried like [isOwnProfileIncompleteMessage]; the texts do not say who.
bool isDeliveryProfileIncompleteMessage(String? message) =>
    message != null && message.startsWith('DELIVERY_PROFILE_INCOMPLETE');

/// Whether a /sync per-operation error message refuses a crop listing or trip
/// for its contents (FUP-74, sync-protocol.md 1.72.0): any `CROP_VALIDATION`
/// or `TRIP_VALIDATION`. Since the server sends `CROP_PROFILE_UNAVAILABLE`,
/// `CROP_PROFILE_INCOMPLETE` and their `TRIP_` twins for the owner's profile,
/// these codes judge only the operation, so the same one always gets the same
/// answer: permanent, not reverted. The profile texts of an older server
/// ([_oldServerProfileTexts]) are not among them.
bool isListingValidationMessage(String? message) =>
    message != null &&
    (message.startsWith('CROP_VALIDATION:') ||
        message.startsWith('TRIP_VALIDATION:')) &&
    !_oldServerProfileTexts.any(message.contains);

/// Whether a /sync per-operation error message refuses a delivery change for
/// its contents (FUP-553, sync-protocol.md 1.73.0): any `DELIVERY_VALIDATION`.
/// Since the server sends `DELIVERY_PROFILE_UNAVAILABLE` and
/// `DELIVERY_PROFILE_INCOMPLETE` for a party's profile, the code judges only
/// the operation and the rows it names (an order no longer accepted, a
/// listing deleted, a slot another delivery holds, none of which come back),
/// so the same one always gets the same answer: permanent, not reverted, as
/// [isListingValidationMessage]. The profile texts of an older server
/// ([_oldServerProfileTexts]) are not among them.
bool isDeliveryValidationMessage(String? message) =>
    message != null &&
    message.startsWith('DELIVERY_VALIDATION:') &&
    !_oldServerProfileTexts.any(message.contains);

/// Whether a /sync per-operation error message refuses a profile edit for its
/// values (FUP-315, sync-protocol.md 1.72.0): `USER_PROFILE_VALIDATION` (an
/// empty or too long field, the deleted-account name, a company name the
/// account cannot have) or the registration's `AUTH_027` (a phone number in
/// the text). The same values always get the same answer, so on a `user`
/// operation they are permanent and the phone's copy goes back to the
/// server's (`GET /user/profile`).
bool isProfileEditRefusalMessage(String? message) =>
    message != null &&
    (message.startsWith('USER_PROFILE_VALIDATION') ||
        message.startsWith('AUTH_027'));

/// Request validation error (400)
final class ValidationException extends ApiException {
  const ValidationException(
    super.message, [
    super.statusCode = 400,
    super.code,
    super.reason,
  ]);
}

/// Resource not found (404)
final class NotFoundException extends ApiException {
  const NotFoundException([
    super.message = 'Resource not found',
    super.statusCode = 404,
    super.code,
    super.reason,
  ]);
}

/// Conflict error (409) - used for sync conflicts
final class ConflictException extends ApiException {
  const ConflictException(
    super.message, [
    super.statusCode = 409,
    super.code,
    super.reason,
  ]);

  /// Server data that conflicts with local data
  final Map<String, dynamic>? serverData = null;
}

/// Rate limit exceeded (429)
final class RateLimitException extends ApiException {
  const RateLimitException([
    super.message = 'Rate limit exceeded',
    super.statusCode = 429,
    super.code,
    super.reason,
  ]);
}

/// Request timeout
final class TimeoutException extends ApiException {
  const TimeoutException([super.message = 'Request timeout']);
}

/// The TLS handshake failed: the server's certificate chain did not lead to
/// a bundled root (certificate pinning) or the connection was tampered with.
/// Deliberately not a [NetworkException]: the device IS online, so the UI
/// must not say "no internet" or offer offline mode (SIM-23).
final class SecureConnectionException extends ApiException {
  const SecureConnectionException([
    super.message = 'Secure connection to the server failed',
  ]);
}

/// Whether [error] (a Dio error, or the raw error it wrapped) is a TLS or
/// certificate failure. Dio reports a rejected pin as `badCertificate` only
/// when its own validator ran; a dart:io HandshakeException from the pinned
/// HttpClient arrives as `unknown` (or `connectionError`), so the wrapped
/// error is matched by name, which keeps this file free of dart:io for web.
bool isSecureConnectionFailure(Object error) {
  if (error is DioException) {
    if (error.type == DioExceptionType.badCertificate) return true;
    final inner = error.error;
    return inner != null && _looksLikeTlsFailure(inner);
  }
  return _looksLikeTlsFailure(error);
}

bool _looksLikeTlsFailure(Object error) {
  final text = '${error.runtimeType} $error';
  return text.contains('HandshakeException') ||
      text.contains('TlsException') ||
      text.contains('CertificateException') ||
      text.contains('CERTIFICATE_VERIFY_FAILED') ||
      text.contains('SSL certificate');
}

/// Generic unknown error
final class UnknownException extends ApiException {
  const UnknownException([super.message = 'Unknown error occurred']);
}

/// A /sync batch operation was rejected by the server.
///
/// The /sync endpoint returns HTTP 200 with a per-operation `results` array;
/// an individual operation can still fail (e.g. `CROP_UNAUTHORIZED`). Web
/// repositories POST directly to /sync, so they must surface these rejections
/// instead of silently treating the HTTP 200 as success.
final class SyncRejectedException extends ApiException {
  const SyncRejectedException(super.message);
}

/// The server postponed a /sync operation (`status == "deferred"`), e.g. a
/// pickup whose farmer QR nonce has not synced yet. Nothing was written. The
/// native sync queue retries these; web has no queue, so it is a failure there.
final class SyncDeferredException extends SyncRejectedException {
  const SyncDeferredException(super.message);
}

/// The server answered a /sync operation with `status == "conflict"`: the
/// version the client sent is behind (someone changed the entity first), or
/// a create named an entity that already exists. Nothing was written. The
/// native sync queue resolves these server-wins; web has no queue, so it is a
/// failure there.
final class SyncConflictException extends SyncRejectedException {
  const SyncConflictException(super.message);
}

/// Throws [SyncRejectedException] if any operation in a /sync batch response
/// reports `status == "error"`, [SyncDeferredException] for `"deferred"`, or
/// [SyncConflictException] for `"conflict"`.
///
/// No-op when the response shape is unexpected (e.g. an empty body) so it
/// never masks an otherwise-successful write.
///
/// An `APP_UPDATE_REQUIRED` refusal also raises the update flag the shell's
/// banner reads ([SecurityEvents.reportAppUpdateRequired], FUP-75); the
/// mobile queue raises it itself. [events] defaults to the app's.
void ensureSyncSucceeded(
  Map<String, dynamic> syncResponse, {
  SecurityEvents? events,
}) {
  final results = syncResponse['results'];
  if (results is! List) return;
  for (final result in results) {
    if (result is! Map) continue;
    final message = result['message'] as String?;
    if (result['status'] == 'error') {
      if (isAppUpdateRequiredMessage(message)) {
        (events ?? SecurityEvents.instance).reportAppUpdateRequired();
      }
      throw SyncRejectedException(message ?? 'Sync operation was rejected.');
    }
    if (result['status'] == 'deferred') {
      throw SyncDeferredException(message ?? 'Sync operation was deferred.');
    }
    if (result['status'] == 'conflict') {
      throw SyncConflictException(message ?? 'Sync operation conflicted.');
    }
  }
}
