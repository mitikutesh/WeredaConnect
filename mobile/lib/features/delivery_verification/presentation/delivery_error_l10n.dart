import 'package:wereda_connect/features/delivery_verification/data/delivery_validation_exception.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

/// Map delivery error codes to localized user-facing messages.
///
/// Used by delivery screens to display localized error messages
/// instead of raw English strings from the BLoC.
String localizeDeliveryError(AppLocalizations l10n, String? code) {
  return switch (code) {
    DeliveryErrorCode.invalidId => l10n.deliveryErrorInvalidId,
    DeliveryErrorCode.statusInvalid => l10n.deliveryErrorStatusInvalid,
    DeliveryErrorCode.unauthorized => l10n.deliveryErrorUnauthorized,
    DeliveryErrorCode.disputeExpired => l10n.deliveryErrorDisputeExpired,
    DeliveryErrorCode.disputeReasonRequired =>
      l10n.deliveryErrorDisputeReasonRequired,
    DeliveryErrorCode.gpsInvalid => l10n.deliveryErrorGpsInvalid,
    DeliveryErrorCode.notFound => l10n.deliveryErrorNotFound,
    DeliveryErrorCode.qrPending => l10n.deliveryErrorQrPending,
    DeliveryErrorCode.cancelNotAllowed => l10n.deliveryErrorCancelNotAllowed,
    DeliveryErrorCode.disputeRefused => l10n.deliveryErrorDisputeRefused,
    DeliveryErrorCode.codeMismatch => l10n.deliveryErrorCodeMismatch,
    DeliveryErrorCode.codeLocked => l10n.deliveryErrorCodeLocked,
    DeliveryErrorCode.codeLockedDropoff => l10n.deliveryErrorCodeLockedDropoff,
    DeliveryErrorCode.codeGpsRequired => l10n.deliveryErrorCodeGpsRequired,
    DeliveryErrorCode.gpsPickupFar => l10n.deliveryErrorGpsPickupFar,
    DeliveryErrorCode.gpsSelfPickupNoFix =>
      l10n.deliveryErrorGpsSelfPickupNoFix,
    DeliveryErrorCode.gpsSelfPickupNoFarmPoint =>
      l10n.deliveryErrorGpsSelfPickupNoFarmPoint,
    DeliveryErrorCode.gpsSelfPickupFar => l10n.deliveryErrorGpsSelfPickupFar,
    DeliveryErrorCode.gpsDropoffFar => l10n.deliveryErrorGpsDropoffFar,
    DeliveryErrorCode.stepUpRequired => l10n.deliveryDisputeNotConfirmed,
    DeliveryErrorCode.partyNameMissing => l10n.deliveryErrorPartyNameMissing,
    _ => l10n.deliveryErrorGeneric,
  };
}
