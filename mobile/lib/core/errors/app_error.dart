import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/core/sync/handoff_check_in_rules.dart';
import 'package:wereda_connect/core/sync/listing_report_rules.dart';
import 'package:wereda_connect/core/utils/date_locale.dart';
import 'package:wereda_connect/core/utils/ethiopia_time.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

/// Stable, localizable error categories surfaced by BLoCs to the UI.
///
/// BLoCs have no [BuildContext], so they cannot resolve localized strings. They
/// instead map a caught exception to one of these codes via [mapErrorToCode];
/// screens then render a localized, actionable message via [localizeErrorCode].
/// This keeps raw exception text (Dio internals, stack info, server codes) out
/// of the user-facing UI for the 3-language, low-literacy audience.
enum AppErrorCode {
  network,
  timeout,

  /// 401: the session is gone.
  auth,

  /// 403: signed in, but this role may not read the resource (SIM-23).
  forbidden,

  /// TLS/certificate failure while online (SIM-23).
  secureConnection,
  validation,
  notFound,
  conflict,
  server,

  /// The server wants the user to re-enter their password (AUTH_040).
  stepUpRequired,

  /// AUTH_040 on an action that is not a payment: a farmer cancelling an
  /// order they accepted, or a trucker dropping out of one (FUP-552). On web
  /// it is sent at once, so the screen asks for the password in neutral
  /// words and sends it again; the text says the same without the payment.
  stepUpOtherRequired,

  /// A higher-risk payment needs a fresh Fayda login (AUTH_041); at MEDIUM risk
  /// above 10,000 ETB or at HIGH risk (FRD-04). A password prompt may follow.
  faydaStepUpRequired,

  /// The payment needs the buyer's own Fayda KYC (ORDER_KYC_REQUIRED
  /// `buyer_fayda`), so the buyer can fix it by verifying with Fayda.
  kycRequired,

  /// The payment needs the buyer's own phone verified (ORDER_KYC_REQUIRED
  /// `buyer_phone`). Fixed with Fayda like [kycRequired], but the text names
  /// the phone, not the 10,000 ETB Fayda rule (FUP-83).
  kycPhoneRequired,

  /// A KYC refusal with a reason token this build does not know
  /// (ORDER_KYC_REQUIRED `<new token>`). Explained only: nobody is sent to
  /// verify, because it may be another party's check (FUP-83).
  kycUnknownReason,

  /// The payment needs the farmer's verified phone or Fayda ID
  /// (ORDER_KYC_REQUIRED `farmer_phone`, `farmer_fayda`). The buyer cannot
  /// fix it, so the text names the farmer and offers no Fayda (SIM-49).
  kycFarmerRequired,

  /// The KYC gate could not read the parties' profiles (ORDER_KYC_REQUIRED
  /// `unavailable`). Nobody has to verify; the buyer tries again later.
  kycUnavailable,

  /// The account is under review (`FRAUD_ACCOUNT_HELD`): a create or a
  /// payment was refused and nothing was written. Only support can lift it,
  /// so it is never retried.
  accountHeld,

  /// The server refused an order change for good (any other `ORDER_*`
  /// rejection), or a local guard refused it; nothing was changed.
  orderRefused,

  /// The live gateway refused the payment: one Telebirr payment takes 100 to
  /// 500,000 ETB and the order total is outside that (ESC-44).
  paymentTotalOutOfRange,

  /// The live gateway refused the chosen payment method (a bank transfer, or
  /// anything but Telebirr): `ORDER_PAYMENT_METHOD_UNAVAILABLE`, FUP-20;
  /// nothing was changed.
  paymentMethodUnavailable,

  /// The server refused a queued order create, so the local order was
  /// removed (mobile).
  orderNotPlaced,

  /// The rating already exists on the server (web create conflict).
  alreadyRated,

  /// The server refused a delivery cancel because the delivery was already
  /// picked up (`DELIVERY_CANCEL_NOT_ALLOWED`); the local cancel was undone.
  deliveryCancelNotAllowed,

  /// The server refused a delivery dispute because the payment could not be
  /// frozen (`DELIVERY_DISPUTE_REFUSED`, ESC-07); the local dispute was undone.
  deliveryDisputeRefused,

  /// The server refused a delivery dispute raised after the 48-hour window
  /// (`DELIVERY_DISPUTE_EXPIRED`); the local dispute was undone.
  deliveryDisputeExpired,

  /// T-1: the server refused a typed handoff code (`DELIVERY_CODE_MISMATCH`,
  /// `DELIVERY_CODE_LOCKED`, `DELIVERY_CODE_GPS_REQUIRED`); the local pickup
  /// or delivery was undone.
  deliveryCodeMismatch,
  deliveryCodeLocked,
  deliveryCodeLockedDropoff,
  deliveryCodeGpsRequired,

  /// FUP-439: the server refused a handoff for its GPS
  /// (`DELIVERY_GPS_PROXIMITY`), one per reason ([DeliveryGpsRefusal]); the
  /// local pickup or delivery was undone. The trucker's pickup more than
  /// 5 km from the farm, a self-pickup without a location, on a listing
  /// without a farm point or more than 5 km from the farm, and a delivery
  /// confirm more than 5 km from the drop-off point.
  deliveryGpsPickupFar,
  deliveryGpsSelfPickupNoFix,
  deliveryGpsSelfPickupNoFarmPoint,
  deliveryGpsSelfPickupFar,
  deliveryGpsDropoffFar,

  /// ESC-06: an accepted order may be cancelled only after a transport
  /// failure (`ORDER_CANCEL_NOT_ALLOWED`, or the local guard); nothing changed.
  orderCancelNotAllowed,

  /// A cancel refused because of the order's money: a dispute froze or
  /// decided the payment, or it is being settled (FUP-77; `payment_disputed`,
  /// `payment_settling`, FUP-180). Nothing changed.
  orderCancelPaymentBusy,

  /// A cancel refused because the payment is held for review
  /// (`payment_held`, FUP-180). Nothing changed.
  orderCancelPaymentHeld,

  /// ESC-48: a message went into a thread whose contact is not open
  /// (`MESSAGE_CONTACT_LOCKED`); it was not sent.
  contactLocked,

  /// WC-281: a Lite message was refused and not sent: the sender is over the
  /// daily cap (`MESSAGE_RATE_LIMITED`), the recipient blocked the sender
  /// (`MESSAGE_BLOCKED`), or, on web, the sender may not write in that
  /// thread yet (`MESSAGE_FORBIDDEN`).
  messageRateLimited,
  messageBlocked,
  messageForbidden,

  /// WC-281 (lite-mode.md 1.1.0): a Lite request was not sent: the farmer
  /// blocked the buyer (`ORDER_BLOCKED`), or the buyer reached the daily
  /// limit of requests (`ORDER_RATE_LIMITED`).
  orderBlocked,
  orderRateLimited,

  /// WC-281: a Lite buyer's first message on a listing that is no longer
  /// available (`MESSAGE_VALIDATION`); it was not sent.
  messageListingGone,

  /// A response to an order came after its deadline
  /// (`ORDER_DEADLINE_PASSED`); nothing changed, or the local change was
  /// undone.
  deadlinePassed,

  /// ESC-15: the farmer's or trucker's answer is not open
  /// (`ORDER_RESPONSE_NOT_PENDING`): the farmer has not accepted yet, or the
  /// request was already answered; the local change was undone.
  responseNotPending,

  /// The trip an order names cannot take it (`ORDER_TRIP_NOT_ELIGIBLE`): the
  /// buyer chooses again.
  tripNotEligible,

  /// No more trucks may be tried for the order
  /// (`ORDER_TRANSPORT_ATTEMPTS_EXCEEDED`): collect or cancel.
  transportAttemptsExceeded,

  /// The trip an order names has no room left (`TRIP_CAPACITY_EXCEEDED`).
  tripCapacityExceeded,

  /// The acting account is restricted by reputation (`REPUTATION_RESTRICTED`
  /// on a crop create, trip create or order accept); the change was not saved.
  reputationRestricted,

  /// The listing's farmer or the trip's trucker is restricted
  /// (`REPUTATION_RESTRICTED` on a buyer's order create, spec A7): the order
  /// was not placed, choose another.
  counterpartyRestricted,

  /// A trip with booked orders cannot change its date, price, route or drop
  /// its capacity (`TRIP_HAS_BOOKINGS`); the local change was undone.
  tripHasBookings,

  /// The trucker already has an open trip on this route, departure day and
  /// vehicle (`FRAUD_DUPLICATE_LISTING` on a trip create, trip-listing-api
  /// 2.10.0); the new trip was not posted and its local copy was removed.
  duplicateTrip,

  /// A listing with active orders cannot be removed or reduced
  /// (`CROP_HAS_ACTIVE_ORDERS`); the local change was undone.
  cropHasActiveOrders,

  /// This app build is below the server's minimum (`APP_UPDATE_REQUIRED`,
  /// ESC-25); the change was not saved and the user must update (an order
  /// command on mobile, anything on web).
  appUpdateRequired,

  /// `APP_UPDATE_REQUIRED` on a queued change other than an order command
  /// (mobile): it is kept on the phone and sent after the update.
  appUpdateRequiredKept,

  /// FUP-49: crop or trip text that buyers read held a phone number
  /// (`CROP_CONTACT_IN_TEXT` / `TRIP_CONTACT_IN_TEXT`), and since LT-12 an
  /// order's drop-off note (`ORDER_CONTACT_IN_TEXT`); nothing was saved.
  contactInText,

  /// LT-12: the drop-off note changes only before pickup
  /// (`ORDER_DROPOFF_NOTE_LOCKED`); the local change was undone.
  dropoffNoteLocked,

  /// FUP-67: the server refused a buyer's listing report for good (for
  /// example the listing is gone); it was not sent.
  reportNotSent,

  /// WC-281: a report about a user was refused: the two never exchanged a
  /// message or a request.
  reportUserNoContact,

  /// FUP-67: the buyer reached the daily report limit
  /// (`SYNC_VALIDATION: report limit reached`); the report was not sent.
  reportLimitReached,

  /// LT-14: the drop-off place changes only before pickup
  /// (`ORDER_DELIVERY_LOCATION_LOCKED`); the local change was undone.
  deliveryLocationLocked,

  /// ESC-34 (FUP-285): the server refused an arrival check-in for good; the
  /// local mark went back. `CHECKIN_NOT_OPEN`, or a server that takes no
  /// check-ins (`pickupClassification` off).
  checkInNotOpen,

  /// `CHECKIN_NOT_PARTY`: not this user's check-in to give.
  checkInNotParty,

  /// `CHECKIN_TOO_EARLY`: before `pickupDate` minus 24 hours.
  checkInTooEarly,

  /// `CHECKIN_TOO_FAR`: an arrival more than 5 km from the listing's pickup
  /// point (the farmer's own pin, so the text blames neither side, FUP-390).
  checkInTooFar,

  /// `CHECKIN_TOO_LATE`: it reached the server after the deadline; kept on
  /// the order for review, never counted.
  checkInTooLate,

  /// `CHECKIN_VALIDATION`, or a `CHECKIN_*` code this build does not know.
  checkInNotSaved,

  /// The local guard: the pickup deadline passed on the device clock, so
  /// no button is offered any more (FUP-285).
  checkInClosed,

  /// The local guard: an arrival without a usable GPS fix (FUP-285).
  checkInNeedsLocation,

  /// ESC-36 (FUP-336): the trucker's drop-off check-in, refused for good
  /// (its local mark went back). `CHECKIN_PHOTO_REQUIRED`: the arrival photo
  /// never reached the delivery; take it, then check in again.
  checkInPhotoRequired,

  /// `CHECKIN_NOT_OPEN` of a drop-off check-in (not stamped, judged, or the
  /// delivery no longer on the road), the `CHECKIN_VALIDATION` of a server
  /// that takes no drop-off check-ins now (FUP-373), or the local guard.
  dropoffCheckInNotOpen,

  /// `CHECKIN_NOT_PARTY` of a drop-off check-in: only the order's trucker.
  dropoffCheckInNotParty,

  /// `CHECKIN_TOO_FAR` at the drop-off: more than 5 km from it; check in
  /// again closer.
  dropoffCheckInTooFar,

  /// `CHECKIN_TOO_FAR` at the drop-off whose attempt the server kept for
  /// review (the first one with its photo, before T8).
  dropoffCheckInTooFarKept,

  /// `CHECKIN_TOO_LATE` at the drop-off: after T8, kept for review.
  dropoffCheckInTooLate,

  /// The local guard: T8 passed on the device clock.
  dropoffCheckInClosed,

  /// The local guard: a drop-off check-in without a usable GPS fix.
  dropoffCheckInNeedsLocation,

  /// The server refused a queued change (not an order) for good, so it was
  /// never saved there.
  changeNotSaved,

  /// `CROP_VALIDATION` on a queued crop listing change: the details the
  /// farmer entered were not accepted (BUG-L9).
  listingDetailsNotAccepted,

  /// `TRIP_VALIDATION` on a queued trip change: the details the trucker
  /// entered were not accepted (BUG-L9).
  tripDetailsNotAccepted,

  /// FUP-570: a crop listing, trip or order create refused because the
  /// user's profile has no name (`CROP_PROFILE_INCOMPLETE`,
  /// `TRIP_PROFILE_INCOMPLETE`, `ORDER_PROFILE_INCOMPLETE`). Web sends it at
  /// once, so nothing was saved.
  profileNameMissing,

  /// The same on the phone once its retries ran out: the change stays queued
  /// and goes again when the name is saved.
  profileNameMissingKept,

  /// FUP-570: a queued delivery create refused because one of its parties
  /// has no name on their profile (`DELIVERY_PROFILE_INCOMPLETE`), once the
  /// phone's retries ran out; the delivery stays queued. Web keeps the
  /// delivery screens' own code (`DeliveryErrorCode.partyNameMissing`).
  deliveryPartyNameMissingKept,

  /// FUP-546: a rating refused because the order is in dispute
  /// (`RATING_FORBIDDEN`); it was not saved, and the phone removed its copy.
  ratingInDispute,

  /// FUP-546: a rating refused because the order is not delivered yet
  /// (`RATING_FORBIDDEN`); it was not saved, and the phone removed its copy.
  ratingNotDelivered,

  /// WC-281: a rating refused because the account reached the ratings it
  /// may give in a day (`RATING_RATE_LIMITED`); it was not saved, and the
  /// phone removed its copy.
  ratingRateLimited,
  unknown,
}

/// A local guard refused an order action before anything was written or
/// queued: the caller is not the right party, or the order is in a status
/// that does not allow it. Surfaced as [AppErrorCode.orderRefused].
class OrderActionNotAllowedException implements Exception {
  const OrderActionNotAllowedException(this.message);

  final String message;

  @override
  String toString() => 'OrderActionNotAllowedException: $message';
}

/// ESC-06: the local guard refused to cancel an accepted order whose pickup
/// deadline has not passed. Surfaced as [AppErrorCode.orderCancelNotAllowed].
class OrderCancelNotAllowedException extends OrderActionNotAllowedException {
  const OrderCancelNotAllowedException(super.message);
}

/// FUP-285: the local guard refused an arrival check-in before anything was
/// queued or sent. Surfaced as [code], one of the check-in texts (not the
/// generic [AppErrorCode.orderRefused]).
class CheckInNotAllowedException extends OrderActionNotAllowedException {
  const CheckInNotAllowedException(super.message, this.code);

  final AppErrorCode code;
}

/// The server already holds this rating (one per order and ratee), so the
/// create changed nothing. Surfaced as [AppErrorCode.alreadyRated].
class AlreadyRatedException implements Exception {
  const AlreadyRatedException();

  @override
  String toString() => 'AlreadyRatedException';
}

/// Classify a caught error into a stable [AppErrorCode].
///
/// Ordering matters: [ApiException] is sealed, so the specific subtypes are
/// checked before the generic fallback.
AppErrorCode mapErrorToCode(Object error) {
  return switch (error) {
    StepUpRequiredException(requiresFayda: true) =>
      AppErrorCode.faydaStepUpRequired,
    StepUpRequiredException() => AppErrorCode.stepUpRequired,
    SyncRejectedException(:final message)
        when isFaydaStepUpRequiredMessage(message) =>
      AppErrorCode.faydaStepUpRequired,
    SyncRejectedException(:final message)
        when isStepUpRequiredMessage(message) =>
      AppErrorCode.stepUpRequired,
    SyncRejectedException(:final message) when isKycRequiredMessage(message) =>
      _kycErrorCode(message),
    SyncRejectedException(:final message)
        when isFraudAccountHeldMessage(message) =>
      AppErrorCode.accountHeld,
    // REST answers it as a 403 with the code (escrow routes).
    ApiException(code: fraudAccountHeldCode) => AppErrorCode.accountHeld,
    SyncRejectedException(:final message)
        when isListingReportLimitMessage(message) =>
      AppErrorCode.reportLimitReached,
    SyncRejectedException(:final message)
        when isListingReportUserNoContactMessage(message) =>
      AppErrorCode.reportUserNoContact,
    SyncRejectedException(:final message)
        when isPaymentTotalOutOfRangeMessage(message) =>
      AppErrorCode.paymentTotalOutOfRange,
    SyncRejectedException(:final message)
        when isPaymentMethodUnavailableMessage(message) =>
      AppErrorCode.paymentMethodUnavailable,
    SyncConflictException() => AppErrorCode.conflict,
    // Codes with their own text (spec section 8) come before the ORDER_
    // prefix rule. There is no entity or action here, so REPUTATION_RESTRICTED
    // reads as the actor's restriction; the web order create maps it to the
    // owner's (OrderBloc).
    SyncRejectedException(:final message)
        when isAppUpdateRequiredMessage(message) =>
      AppErrorCode.appUpdateRequired,
    // FUP-570: a create refused for the user's own profile, which has no
    // name.
    SyncRejectedException(:final message)
        when isOwnProfileIncompleteMessage(message) =>
      AppErrorCode.profileNameMissing,
    // FUP-546: a rating refused for its order.
    SyncRejectedException(:final message)
        when isRatingInDisputeMessage(message) =>
      AppErrorCode.ratingInDispute,
    SyncRejectedException(:final message)
        when isRatingNotDeliveredMessage(message) =>
      AppErrorCode.ratingNotDelivered,
    SyncRejectedException(:final message)
        when isRatingRateLimitedMessage(message) =>
      AppErrorCode.ratingRateLimited,
    SyncRejectedException(:final message)
        when isReputationRestrictedMessage(message) =>
      AppErrorCode.reputationRestricted,
    SyncRejectedException(:final message)
        when isTripHasBookingsMessage(message) =>
      AppErrorCode.tripHasBookings,
    SyncRejectedException(:final message)
        when isTripCapacityExceededMessage(message) =>
      AppErrorCode.tripCapacityExceeded,
    SyncRejectedException(:final message)
        when isCropHasActiveOrdersMessage(message) =>
      AppErrorCode.cropHasActiveOrders,
    SyncRejectedException(:final message) when isOrderBlockedMessage(message) =>
      AppErrorCode.orderBlocked,
    SyncRejectedException(:final message)
        when isOrderRateLimitedMessage(message) =>
      AppErrorCode.orderRateLimited,
    SyncRejectedException(:final message)
        when isOrderDeadlinePassedMessage(message) =>
      AppErrorCode.deadlinePassed,
    SyncRejectedException(:final message)
        when isOrderResponseNotPendingMessage(message) =>
      AppErrorCode.responseNotPending,
    SyncRejectedException(:final message)
        when isOrderTripNotEligibleMessage(message) =>
      AppErrorCode.tripNotEligible,
    SyncRejectedException(:final message)
        when isOrderTransportAttemptsExceededMessage(message) =>
      AppErrorCode.transportAttemptsExceeded,
    SyncRejectedException(:final message)
        when isOrderCancelPaymentHeldMessage(message) =>
      AppErrorCode.orderCancelPaymentHeld,
    SyncRejectedException(:final message)
        when isOrderCancelPaymentBusyMessage(message) =>
      AppErrorCode.orderCancelPaymentBusy,
    SyncRejectedException(:final message)
        when isOrderCancelNotAllowedMessage(message) =>
      AppErrorCode.orderCancelNotAllowed,
    // LT-12: the drop-off note codes are ORDER_* too, with their own text.
    SyncRejectedException(:final message)
        when isDropoffNoteLockedMessage(message) =>
      AppErrorCode.dropoffNoteLocked,
    SyncRejectedException(:final message)
        when isDeliveryLocationLockedMessage(message) =>
      AppErrorCode.deliveryLocationLocked,
    SyncRejectedException(:final message)
        when isContactInTextMessage(message) =>
      AppErrorCode.contactInText,
    // FUP-285: a check-in refused on web (sent at once).
    SyncRejectedException(:final message)
        when isCheckInRefusalMessage(message) =>
      checkInErrorCode(message),
    SyncRejectedException(:final message)
        when isRevertableRejectionMessage(message) =>
      AppErrorCode.orderRefused,
    SyncRejectedException(:final message)
        when isDeliveryDisputeRefusalMessage(message) =>
      AppErrorCode.deliveryDisputeRefused,
    SyncRejectedException(:final message)
        when isDeliveryDisputeExpiredMessage(message) =>
      AppErrorCode.deliveryDisputeExpired,
    SyncRejectedException(:final message)
        when isDeliveryCodeRejectionMessage(message) =>
      _deliveryCodeErrorCode(message),
    SyncRejectedException(:final message)
        when isDeliveryGpsProximityMessage(message) =>
      _deliveryGpsErrorCode(message),
    SyncRejectedException(:final message)
        when isMessageRefusedMessage(message) =>
      _messageRefusalErrorCode(message),
    // WC-281: only a Lite listing thread has this refusal to explain (web
    // sends at once and shows it).
    SyncRejectedException(:final message)
        when Environment.lite && message.startsWith(messageForbiddenCode) =>
      AppErrorCode.messageForbidden,
    OrderCancelNotAllowedException() => AppErrorCode.orderCancelNotAllowed,
    CheckInNotAllowedException(:final code) => code,
    OrderActionNotAllowedException() => AppErrorCode.orderRefused,
    AlreadyRatedException() => AppErrorCode.alreadyRated,
    TimeoutException() => AppErrorCode.timeout,
    NetworkException() => AppErrorCode.network,
    SecureConnectionException() => AppErrorCode.secureConnection,
    AuthException(:final statusCode) when statusCode == 403 =>
      AppErrorCode.forbidden,
    AuthException() => AppErrorCode.auth,
    ValidationException() => AppErrorCode.validation,
    NotFoundException() => AppErrorCode.notFound,
    ConflictException() => AppErrorCode.conflict,
    ServerException() => AppErrorCode.server,
    ApiException() => AppErrorCode.server, // any other typed API failure
    _ => AppErrorCode.unknown,
  };
}

/// Whose verification the KYC refusal [message] says is missing, as a code:
/// only a buyer-side reason may tell the buyer to verify (SIM-49).
AppErrorCode _kycErrorCode(String message) =>
    switch (KycReason.fromMessage(message)) {
      KycReason.buyerFayda => AppErrorCode.kycRequired,
      KycReason.buyerPhone => AppErrorCode.kycPhoneRequired,
      KycReason.unknown => AppErrorCode.kycUnknownReason,
      KycReason.farmerPhone ||
      KycReason.farmerFayda =>
        AppErrorCode.kycFarmerRequired,
      KycReason.unavailable => AppErrorCode.kycUnavailable,
    };

/// Whether [code] is a KYC gate refusal (ORDER_KYC_REQUIRED) of any party.
/// The payment screen explains these in the KYC dialog, which reads the exact
/// reason from the message.
bool isKycErrorCode(AppErrorCode code) =>
    code == AppErrorCode.kycRequired ||
    code == AppErrorCode.kycPhoneRequired ||
    code == AppErrorCode.kycUnknownReason ||
    code == AppErrorCode.kycFarmerRequired ||
    code == AppErrorCode.kycUnavailable;

/// A localized, user-facing, actionable message for an [AppErrorCode].
///
/// Codes are collapsed onto a small set of phrased messages: connectivity and
/// auth/conflict get their own actionable text; everything else falls back to
/// the generic [AppLocalizations.errorOccurred].
///
/// [message] is the raw refusal text when the caller has it (a bloc's error
/// state, a sync rejection). It is never shown; it only fills in a detail a
/// code alone cannot carry: the end date of a reputation restriction
/// (`REPUTATION_RESTRICTED: until=...`, ESC-31).
String localizeErrorCode(
  AppErrorCode code,
  AppLocalizations l10n, {
  String? message,
}) {
  if (code == AppErrorCode.reputationRestricted) {
    final until = reputationRestrictedUntil(message);
    if (until != null) {
      return l10n.errorReputationRestrictedUntil(
        formatDate(dayInEthiopia(until)),
      );
    }
  }
  return switch (code) {
    AppErrorCode.network || AppErrorCode.timeout => l10n.noInternetConnection,
    AppErrorCode.auth => l10n.errorSessionExpired,
    AppErrorCode.forbidden => l10n.errorNoPermission,
    AppErrorCode.secureConnection => l10n.errorSecureConnectionFailed,
    AppErrorCode.conflict => l10n.errorConflict,
    AppErrorCode.stepUpRequired => l10n.stepUpRequiredMessage,
    AppErrorCode.stepUpOtherRequired => l10n.stepUpOtherMessage,
    AppErrorCode.faydaStepUpRequired => l10n.faydaStepUpMessage,
    AppErrorCode.kycRequired => l10n.kycRequiredFaydaMessage,
    AppErrorCode.kycPhoneRequired => l10n.kycRequiredPhoneMessage,
    AppErrorCode.kycUnknownReason => l10n.kycUnknownReasonMessage,
    AppErrorCode.kycFarmerRequired => l10n.kycFarmerNotVerifiedMessage,
    AppErrorCode.kycUnavailable => l10n.kycUnavailableMessage,
    AppErrorCode.accountHeld => l10n.fraudAccountHeld,
    AppErrorCode.orderRefused =>
      Environment.lite ? l10n.liteErrorRequestRefused : l10n.errorOrderRefused,
    AppErrorCode.paymentTotalOutOfRange => l10n.paymentTotalOutOfRange,
    AppErrorCode.paymentMethodUnavailable => l10n.paymentMethodUnavailable,
    AppErrorCode.orderNotPlaced => Environment.lite
        ? l10n.liteErrorRequestNotSent
        : l10n.errorOrderNotPlaced,
    AppErrorCode.alreadyRated => l10n.alreadyRated,
    AppErrorCode.deliveryCancelNotAllowed => l10n.deliveryErrorCancelNotAllowed,
    AppErrorCode.deliveryDisputeRefused => l10n.deliveryErrorDisputeRefused,
    AppErrorCode.deliveryDisputeExpired => l10n.deliveryErrorDisputeExpired,
    AppErrorCode.deliveryCodeMismatch => l10n.deliveryErrorCodeMismatch,
    AppErrorCode.deliveryCodeLocked => l10n.deliveryErrorCodeLocked,
    AppErrorCode.deliveryCodeLockedDropoff =>
      l10n.deliveryErrorCodeLockedDropoff,
    AppErrorCode.deliveryCodeGpsRequired => l10n.deliveryErrorCodeGpsRequired,
    AppErrorCode.deliveryGpsPickupFar => l10n.deliveryErrorGpsPickupFar,
    AppErrorCode.deliveryGpsSelfPickupNoFix =>
      l10n.deliveryErrorGpsSelfPickupNoFix,
    AppErrorCode.deliveryGpsSelfPickupNoFarmPoint =>
      l10n.deliveryErrorGpsSelfPickupNoFarmPoint,
    AppErrorCode.deliveryGpsSelfPickupFar => l10n.deliveryErrorGpsSelfPickupFar,
    AppErrorCode.deliveryGpsDropoffFar => l10n.deliveryErrorGpsDropoffFar,
    AppErrorCode.orderCancelNotAllowed => Environment.lite
        ? l10n.liteErrorRequestCancelNotAllowed
        : l10n.errorOrderCancelNotAllowed,
    AppErrorCode.orderCancelPaymentBusy => l10n.errorOrderCancelPaymentBusy,
    AppErrorCode.orderCancelPaymentHeld => l10n.errorOrderCancelPaymentHeld,
    AppErrorCode.contactLocked => l10n.contactClosedNote,
    AppErrorCode.messageRateLimited => l10n.liteMessageRateLimited,
    AppErrorCode.messageBlocked => l10n.liteMessageBlocked,
    AppErrorCode.messageForbidden => l10n.liteChatOwnerRepliesOnly,
    AppErrorCode.deadlinePassed => l10n.errorDeadlinePassed,
    AppErrorCode.responseNotPending => l10n.errorResponseNotPending,
    AppErrorCode.tripNotEligible => l10n.errorTripNotEligible,
    AppErrorCode.messageListingGone => l10n.liteMessageListingGone,
    AppErrorCode.orderBlocked => l10n.liteOrderBlocked,
    AppErrorCode.orderRateLimited => l10n.liteOrderRateLimited,
    AppErrorCode.transportAttemptsExceeded =>
      l10n.errorTransportAttemptsExceeded,
    AppErrorCode.tripCapacityExceeded => l10n.errorTripCapacityExceeded,
    AppErrorCode.reputationRestricted => l10n.errorReputationRestricted,
    AppErrorCode.counterpartyRestricted => l10n.errorCounterpartyRestricted,
    AppErrorCode.tripHasBookings => l10n.errorTripHasBookings,
    AppErrorCode.duplicateTrip => l10n.errorDuplicateTrip,
    AppErrorCode.cropHasActiveOrders => Environment.lite
        ? l10n.liteErrorCropHasOpenRequests
        : l10n.errorCropHasActiveOrders,
    AppErrorCode.appUpdateRequired => l10n.errorAppUpdateRequired,
    AppErrorCode.appUpdateRequiredKept => l10n.errorAppUpdateRequiredKept,
    AppErrorCode.contactInText => l10n.errorContactInText,
    AppErrorCode.dropoffNoteLocked => l10n.errorDropoffNoteLocked,
    AppErrorCode.reportNotSent => l10n.errorReportNotSent,
    AppErrorCode.reportUserNoContact => l10n.liteReportUserNoContact,
    AppErrorCode.reportLimitReached => l10n.errorReportLimitReached(
        listingReportDailyLimit,
      ),
    AppErrorCode.deliveryLocationLocked => l10n.errorDeliveryLocationLocked,
    AppErrorCode.checkInNotOpen => l10n.errorCheckInNotOpen,
    AppErrorCode.checkInNotParty => l10n.errorCheckInNotParty,
    AppErrorCode.checkInTooEarly => l10n.errorCheckInTooEarly,
    AppErrorCode.checkInTooFar => l10n.errorCheckInTooFar,
    AppErrorCode.checkInTooLate => l10n.errorCheckInTooLate,
    AppErrorCode.checkInNotSaved => l10n.errorCheckInValidation,
    AppErrorCode.checkInClosed => l10n.errorCheckInClosed,
    AppErrorCode.checkInNeedsLocation => l10n.checkInNeedsLocation,
    AppErrorCode.checkInPhotoRequired => l10n.errorCheckInPhotoRequired,
    AppErrorCode.dropoffCheckInNotOpen => l10n.errorDropoffCheckInNotOpen,
    AppErrorCode.dropoffCheckInNotParty => l10n.errorDropoffCheckInNotParty,
    AppErrorCode.dropoffCheckInTooFar => l10n.errorDropoffCheckInTooFar,
    AppErrorCode.dropoffCheckInTooFarKept => l10n.errorDropoffCheckInTooFarKept,
    AppErrorCode.dropoffCheckInTooLate => l10n.errorDropoffCheckInTooLate,
    AppErrorCode.dropoffCheckInClosed => l10n.errorDropoffCheckInClosed,
    AppErrorCode.dropoffCheckInNeedsLocation =>
      l10n.dropoffCheckInNeedsLocation,
    AppErrorCode.changeNotSaved => l10n.errorChangeNotSaved,
    AppErrorCode.listingDetailsNotAccepted =>
      l10n.errorListingDetailsNotAccepted,
    AppErrorCode.tripDetailsNotAccepted => l10n.errorTripDetailsNotAccepted,
    AppErrorCode.profileNameMissing => l10n.errorProfileNameMissing,
    AppErrorCode.profileNameMissingKept => l10n.errorProfileNameMissingKept,
    AppErrorCode.deliveryPartyNameMissingKept =>
      l10n.errorDeliveryPartyNameMissingKept,
    AppErrorCode.ratingInDispute => l10n.errorRatingInDispute,
    AppErrorCode.ratingNotDelivered => Environment.lite
        ? l10n.liteErrorRatingNotCompleted
        : l10n.errorRatingNotDelivered,
    AppErrorCode.ratingRateLimited => l10n.errorRatingRateLimited,
    AppErrorCode.validation ||
    AppErrorCode.notFound ||
    AppErrorCode.server ||
    AppErrorCode.unknown =>
      l10n.errorOccurred,
  };
}

/// The reason to show for an operation the sync queue rejected for good
/// (mobile background sync, `SyncOperationRejected`). A refused order create
/// removed the local order; any other refused order change was undone; a
/// delivery cancel refused after pickup was undone (ESC-08), and so was a
/// delivery dispute that was refused or too late (ESC-07); a crop or trip
/// change refused by reputation, bookings or active orders was undone (ESC-12
/// part B); any other refused change was not saved on the server. A create
/// refused for a profile with no name ran out of its retries and stays
/// queued (FUP-570); a refused rating was removed (FUP-546).
///
/// A code with its own text wins over the generic create text: "choose
/// another truck" or "update the app" already says the order must be placed
/// again.
AppErrorCode syncRejectionErrorCode({
  required String entityType,
  required String action,
  required String message,
  String? entityId,
}) {
  if (isAppUpdateRequiredMessage(message)) {
    // Only an order command is refused for the app version; anything else
    // stays queued for the updated build (sync-protocol.md 1.17.0).
    return entityType == 'order'
        ? AppErrorCode.appUpdateRequired
        : AppErrorCode.appUpdateRequiredKept;
  }
  // FUP-570: the order is kept too, unlike any other refused order create.
  if (isOwnProfileIncompleteMessage(message)) {
    return AppErrorCode.profileNameMissingKept;
  }
  if (isDeliveryProfileIncompleteMessage(message)) {
    return AppErrorCode.deliveryPartyNameMissingKept;
  }
  if (isRatingInDisputeMessage(message)) return AppErrorCode.ratingInDispute;
  if (isRatingNotDeliveredMessage(message)) {
    return AppErrorCode.ratingNotDelivered;
  }
  if (isRatingRateLimitedMessage(message)) {
    return AppErrorCode.ratingRateLimited;
  }
  // The real reason for any entity and action: the account is under review.
  if (isFraudAccountHeldMessage(message)) return AppErrorCode.accountHeld;
  // FUP-67: a refused report says so; nothing local was changed.
  if (entityType == listingReportEntityType) {
    if (isListingReportUserNoContactMessage(message)) {
      return AppErrorCode.reportUserNoContact;
    }
    return isListingReportLimitMessage(message)
        ? AppErrorCode.reportLimitReached
        : AppErrorCode.reportNotSent;
  }
  // FUP-285: a refused arrival check-in says why; its mark went back. The
  // kind in [entityId] picks the drop-off texts (FUP-336).
  if (entityType == handoffCheckInEntityType &&
      isCheckInRefusalMessage(message)) {
    return checkInErrorCode(
      message,
      kind:
          entityId == null ? null : parseHandoffCheckInEntityId(entityId)?.kind,
    );
  }
  if (entityType == 'order') {
    if (isReputationRestrictedMessage(message)) {
      // On a create the restricted party is the listing's or trip's owner
      // (spec A7), not the buyer who ordered.
      return action == 'create'
          ? AppErrorCode.counterpartyRestricted
          : AppErrorCode.reputationRestricted;
    }
    if (isTripCapacityExceededMessage(message)) {
      return AppErrorCode.tripCapacityExceeded;
    }
    if (isOrderTripNotEligibleMessage(message)) {
      return AppErrorCode.tripNotEligible;
    }
    if (isOrderBlockedMessage(message)) return AppErrorCode.orderBlocked;
    if (isOrderRateLimitedMessage(message)) {
      return AppErrorCode.orderRateLimited;
    }
    if (action == 'create') return AppErrorCode.orderNotPlaced;
    if (isOrderCancelPaymentHeldMessage(message)) {
      return AppErrorCode.orderCancelPaymentHeld;
    }
    if (isOrderCancelPaymentBusyMessage(message)) {
      return AppErrorCode.orderCancelPaymentBusy;
    }
    if (isOrderCancelNotAllowedMessage(message)) {
      return AppErrorCode.orderCancelNotAllowed;
    }
    if (isPaymentMethodUnavailableMessage(message)) {
      return AppErrorCode.paymentMethodUnavailable;
    }
    if (isOrderDeadlinePassedMessage(message)) {
      return AppErrorCode.deadlinePassed;
    }
    if (isOrderResponseNotPendingMessage(message)) {
      return AppErrorCode.responseNotPending;
    }
    if (isOrderTransportAttemptsExceededMessage(message)) {
      return AppErrorCode.transportAttemptsExceeded;
    }
    // LT-12: a drop-off note change (a refused create already said the
    // order was not placed above).
    if (isDropoffNoteLockedMessage(message)) {
      return AppErrorCode.dropoffNoteLocked;
    }
    if (isDeliveryLocationLockedMessage(message)) {
      return AppErrorCode.deliveryLocationLocked;
    }
    if (isContactInTextMessage(message)) return AppErrorCode.contactInText;
    return isPaymentTotalOutOfRangeMessage(message)
        ? AppErrorCode.paymentTotalOutOfRange
        : AppErrorCode.orderRefused;
  }
  if (isReputationRestrictedMessage(message)) {
    return AppErrorCode.reputationRestricted;
  }
  if (isTripHasBookingsMessage(message)) {
    return AppErrorCode.tripHasBookings;
  }
  // The code is shared with crop listings, which keep the listing wording.
  if (entityType == 'trip' && isDuplicateListingMessage(message)) {
    return AppErrorCode.duplicateTrip;
  }
  if (isCropHasActiveOrdersMessage(message)) {
    return AppErrorCode.cropHasActiveOrders;
  }
  if (isDeliveryCancelRefusalMessage(message)) {
    return AppErrorCode.deliveryCancelNotAllowed;
  }
  if (isDeliveryDisputeRefusalMessage(message)) {
    return AppErrorCode.deliveryDisputeRefused;
  }
  if (isDeliveryDisputeExpiredMessage(message)) {
    return AppErrorCode.deliveryDisputeExpired;
  }
  if (isDeliveryCodeRejectionMessage(message)) {
    return _deliveryCodeErrorCode(message);
  }
  if (isDeliveryGpsProximityMessage(message)) {
    return _deliveryGpsErrorCode(message);
  }
  if (isMessageRefusedMessage(message)) {
    return _messageRefusalErrorCode(message);
  }
  // WC-281: the queue removes this one on a Lite listing thread only.
  if (Environment.lite &&
      entityType == 'message' &&
      message.startsWith(messageForbiddenCode)) {
    return AppErrorCode.messageForbidden;
  }
  if (isContactInTextMessage(message)) {
    return AppErrorCode.contactInText;
  }
  // BUG-L9: the listing or trip itself was refused; say what to check.
  if (_isDetailsRefusal(message, 'CROP_VALIDATION')) {
    return AppErrorCode.listingDetailsNotAccepted;
  }
  if (_isDetailsRefusal(message, 'TRIP_VALIDATION')) {
    return AppErrorCode.tripDetailsNotAccepted;
  }
  return isRevertableRejectionMessage(message)
      ? AppErrorCode.orderRefused
      : AppErrorCode.changeNotSaved;
}

/// Whether [message] is a [code] refusal (`CROP_VALIDATION`,
/// `TRIP_VALIDATION`) for the details the user entered. Not the two the same
/// codes also carry and no correction on the form can pass: a field the app
/// never lets the user change, and the server failing to read the profile.
bool _isDetailsRefusal(String message, String code) =>
    message.startsWith('$code:') &&
    !message.contains('is immutable and cannot be changed') &&
    !message.contains('profile could not be read');

/// The code of an arrival check-in refusal ([isCheckInRefusalMessage],
/// FUP-285): one per `CHECKIN_*` code; the unsupported-entity answer of a
/// server without check-ins reads as not open; an unknown code as not saved.
/// A drop-off check-in ([kind] `arrived_dropoff`, ESC-36, FUP-336) has its own
/// texts: the drop-off, not the farm.
AppErrorCode checkInErrorCode(String message, {String? kind}) {
  if (message.startsWith(CheckInRefusal.photoRequired)) {
    return AppErrorCode.checkInPhotoRequired;
  }
  if (kind == dropoffCheckInKind) return _dropoffCheckInErrorCode(message);
  if (isCheckInUnsupportedMessage(message) ||
      message.startsWith(CheckInRefusal.notOpen)) {
    return AppErrorCode.checkInNotOpen;
  }
  if (message.startsWith(CheckInRefusal.tooLate)) {
    return AppErrorCode.checkInTooLate;
  }
  if (message.startsWith(CheckInRefusal.tooFar)) {
    return AppErrorCode.checkInTooFar;
  }
  if (message.startsWith(CheckInRefusal.tooEarly)) {
    return AppErrorCode.checkInTooEarly;
  }
  if (message.startsWith(CheckInRefusal.notParty)) {
    return AppErrorCode.checkInNotParty;
  }
  return AppErrorCode.checkInNotSaved;
}

/// [checkInErrorCode] of a drop-off check-in. `CHECKIN_TOO_FAR` says whether
/// the server kept the attempt for review; either way the trucker may check
/// in again closer. A server whose drop-off flag was rolled back (the kind not
/// taken, FUP-373) reads as not open, not as a fault of this build.
AppErrorCode _dropoffCheckInErrorCode(String message) {
  if (isCheckInUnsupportedMessage(message) ||
      isDropoffKindNotTakenMessage(message) ||
      message.startsWith(CheckInRefusal.notOpen)) {
    return AppErrorCode.dropoffCheckInNotOpen;
  }
  if (message.startsWith(CheckInRefusal.tooLate)) {
    return AppErrorCode.dropoffCheckInTooLate;
  }
  if (message.startsWith(CheckInRefusal.tooFar)) {
    return isCheckInAttemptKeptMessage(message)
        ? AppErrorCode.dropoffCheckInTooFarKept
        : AppErrorCode.dropoffCheckInTooFar;
  }
  if (message.startsWith(CheckInRefusal.notParty)) {
    return AppErrorCode.dropoffCheckInNotParty;
  }
  return AppErrorCode.checkInNotSaved;
}

/// The code of a typed handoff code refusal (T-1).
AppErrorCode _deliveryCodeErrorCode(String message) =>
    message.startsWith(deliveryCodeLockedDropoffCode)
        ? AppErrorCode.deliveryCodeLockedDropoff
        : message.startsWith(deliveryCodeLockedCode)
            ? AppErrorCode.deliveryCodeLocked
            : message.startsWith(deliveryCodeGpsRequiredCode)
                ? AppErrorCode.deliveryCodeGpsRequired
                : AppErrorCode.deliveryCodeMismatch;

/// The code of a handoff refused for its GPS (FUP-439), read from its reason
/// token, never its text. A reason this build does not know (a server before
/// FUP-439, or a later reason) says only that the change was not saved.
AppErrorCode _deliveryGpsErrorCode(String message) =>
    switch (DeliveryGpsRefusal.fromMessage(message)) {
      DeliveryGpsRefusal.pickupFar => AppErrorCode.deliveryGpsPickupFar,
      DeliveryGpsRefusal.selfPickupNoFix =>
        AppErrorCode.deliveryGpsSelfPickupNoFix,
      DeliveryGpsRefusal.selfPickupNoFarmPoint =>
        AppErrorCode.deliveryGpsSelfPickupNoFarmPoint,
      DeliveryGpsRefusal.selfPickupFar => AppErrorCode.deliveryGpsSelfPickupFar,
      DeliveryGpsRefusal.dropoffFar => AppErrorCode.deliveryGpsDropoffFar,
      DeliveryGpsRefusal.unknown => AppErrorCode.changeNotSaved,
    };

/// Convenience: classify and localize in one step from a caught error.
String localizeError(Object error, AppLocalizations l10n) =>
    localizeErrorCode(mapErrorToCode(error), l10n);

/// Subtitle for an offline-first list that failed to load. Only a genuine
/// connectivity failure earns the reassuring "will sync when online" copy;
/// a 403, a TLS failure or a server error says what actually happened
/// (SIM-23: a forbidden read was shown as "waiting for network").
String localizeLoadError(AppErrorCode code, AppLocalizations l10n) {
  return switch (code) {
    AppErrorCode.network || AppErrorCode.timeout => l10n.dataWillSyncWhenOnline,
    _ => localizeErrorCode(code, l10n),
  };
}

/// The code of a refused message ([isMessageRefusedMessage]).
AppErrorCode _messageRefusalErrorCode(String? message) {
  final text = message ?? '';
  if (text.startsWith(messageRateLimitedCode)) {
    return AppErrorCode.messageRateLimited;
  }
  if (text.startsWith(messageBlockedCode)) return AppErrorCode.messageBlocked;
  if (isLiteMessageValidationMessage(text)) {
    return AppErrorCode.messageListingGone;
  }
  return AppErrorCode.contactLocked;
}
