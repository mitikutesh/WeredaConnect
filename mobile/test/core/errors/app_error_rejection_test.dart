import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

/// ESC-12: permanent order rejections, web conflicts and local guard refusals
/// each get a code the screens can explain in all three languages.
void main() {
  // Emitted today, plus ORDER_ACTION_NOT_ALLOWED (spec section 8), whose
  // meaning is the generic text. ORDER_CANCEL_NOT_ALLOWED (ESC-06) and the
  // part B codes have their own texts (below).
  const orderCodes = [
    'ORDER_VALIDATION',
    'ORDER_UNAUTHORIZED',
    'ORDER_ACTION_NOT_ALLOWED',
  ];

  group('mapErrorToCode', () {
    for (final code in orderCodes) {
      test('$code is orderRefused', () {
        expect(
          mapErrorToCode(SyncRejectedException('$code: refused')),
          AppErrorCode.orderRefused,
        );
      });
    }

    test('a web conflict is a conflict, whatever its message', () {
      expect(
        mapErrorToCode(const SyncConflictException('Version conflict.')),
        AppErrorCode.conflict,
      );
      expect(
        mapErrorToCode(const SyncConflictException('ORDER_VALIDATION: x')),
        AppErrorCode.conflict,
      );
    });

    test('local guard refusals and an existing rating have their own codes',
        () {
      expect(
        mapErrorToCode(const OrderActionNotAllowedException('not yours')),
        AppErrorCode.orderRefused,
      );
      expect(
        mapErrorToCode(const AlreadyRatedException()),
        AppErrorCode.alreadyRated,
      );
    });

    test('KYC, step-up and other prefixes keep their codes', () {
      expect(
        mapErrorToCode(
          const SyncRejectedException('ORDER_KYC_REQUIRED: buyer_fayda: x'),
        ),
        AppErrorCode.kycRequired,
      );
      expect(
        mapErrorToCode(const SyncRejectedException('AUTH_040: step-up')),
        AppErrorCode.stepUpRequired,
      );
      expect(
        mapErrorToCode(const SyncRejectedException('Order not found.')),
        AppErrorCode.server,
      );
      expect(
        mapErrorToCode(const SyncRejectedException('FRAUD_VELOCITY_EXCEEDED')),
        AppErrorCode.server,
      );
      expect(
        mapErrorToCode(const SyncDeferredException('DELIVERY_NONCE_PENDING')),
        AppErrorCode.server,
      );
    });
  });

  group('syncRejectionErrorCode', () {
    test(
        'a duplicate trip has its own text; the same code on a crop '
        'listing does not take it', () {
      const message =
          'FRAUD_DUPLICATE_LISTING: You already have a trip on this route on '
          'that day. Please update your existing trip instead.';
      expect(
        syncRejectionErrorCode(
          entityType: 'trip',
          action: 'create',
          message: message,
        ),
        AppErrorCode.duplicateTrip,
      );
      expect(
        syncRejectionErrorCode(
          entityType: 'crop_listing',
          action: 'create',
          message: 'FRAUD_DUPLICATE_LISTING: A similar listing already exists.',
        ),
        AppErrorCode.changeNotSaved,
      );
      for (final locale in ['en', 'am', 'om']) {
        final l10n = lookupAppLocalizations(Locale(locale));
        expect(
          localizeErrorCode(AppErrorCode.duplicateTrip, l10n),
          l10n.errorDuplicateTrip,
        );
        expect(l10n.errorDuplicateTrip, isNot(l10n.fraudDuplicateListing));
      }
    });

    test('a refused order create removed the order', () {
      expect(
        syncRejectionErrorCode(
          entityType: 'order',
          action: 'create',
          message: 'ORDER_VALIDATION: Insufficient stock.',
        ),
        AppErrorCode.orderNotPlaced,
      );
    });

    // WC-281, lite-mode.md 1.1.0.
    test('a Lite request refused for a block or the daily limit says so',
        () async {
      for (final (message, code) in [
        ('ORDER_BLOCKED: not accepting requests', AppErrorCode.orderBlocked),
        ('ORDER_RATE_LIMITED: 20 a day', AppErrorCode.orderRateLimited),
      ]) {
        expect(
          syncRejectionErrorCode(
            entityType: 'order',
            action: 'create',
            message: message,
          ),
          code,
        );
        expect(mapErrorToCode(SyncRejectedException(message)), code);
        expect(isRevertableRejectionMessage(message), isTrue);
      }
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = await AppLocalizations.delegate.load(locale);
        expect(
          localizeErrorCode(AppErrorCode.orderBlocked, l10n),
          l10n.liteOrderBlocked,
        );
        expect(
          localizeErrorCode(AppErrorCode.orderRateLimited, l10n),
          l10n.liteOrderRateLimited,
        );
      }
    });

    test('any other refused order change was undone', () {
      for (final message in [
        'ORDER_VALIDATION: Invalid status transition.',
        'FRAUD_PAYMENT: blocked',
        '', // the whole batch was refused (HTTP 400/422)
      ]) {
        expect(
          syncRejectionErrorCode(
            entityType: 'order',
            action: 'update',
            message: message,
          ),
          AppErrorCode.orderRefused,
          reason: message,
        );
      }
    });

    // ESC-06: an accepted order may be cancelled only after a transport failure.
    test(
        'an order cancel refused before the pickup deadline has its own reason',
        () {
      expect(
        syncRejectionErrorCode(
          entityType: 'order',
          action: 'update',
          message: 'ORDER_CANCEL_NOT_ALLOWED: The crops can still be collected '
              'until 2026-10-12T08:00:00.0000000Z.',
        ),
        AppErrorCode.orderCancelNotAllowed,
      );
    });

    // FUP-77: a dispute froze the money (or it is being settled), so the
    // pickup rule is the wrong explanation. This is how a server before
    // sync-protocol.md 1.81.0 says it: the phrase, no reason token.
    test('an order cancel refused for its payment names the payment', () {
      const message =
          'ORDER_CANCEL_NOT_ALLOWED: The payment is being settled or reviewed.';
      expect(
        syncRejectionErrorCode(
          entityType: 'order',
          action: 'update',
          message: message,
        ),
        AppErrorCode.orderCancelPaymentBusy,
      );
      // Web: /sync answers the screen directly.
      expect(
        mapErrorToCode(const SyncRejectedException(message)),
        AppErrorCode.orderCancelPaymentBusy,
      );
      // Still a permanent order refusal: the queue reverts the local cancel.
      expect(isRevertableRejectionMessage(message), isTrue);
      expect(isOrderCancelNotAllowedMessage(message), isTrue);
      // Only a cancel refusal reads this way.
      expect(
        isOrderCancelPaymentBusyMessage(
          'ORDER_REFUSED: The payment is being settled or reviewed.',
        ),
        isFalse,
      );
      expect(isOrderCancelPaymentBusyMessage(null), isFalse);
      // No token, so it is never read as held.
      expect(orderCancelRefusalReason(message), isNull);
      expect(isOrderCancelPaymentHeldMessage(message), isFalse);
    });

    // FUP-180: the server names the reason before the sentence.
    group('the payment reason tokens (sync-protocol.md 1.81.0)', () {
      String refusal(String reason) => 'ORDER_CANCEL_NOT_ALLOWED: $reason: '
          'The payment is being settled or reviewed.';

      for (final (reason, code) in [
        ('payment_disputed', AppErrorCode.orderCancelPaymentBusy),
        ('payment_settling', AppErrorCode.orderCancelPaymentBusy),
        ('payment_held', AppErrorCode.orderCancelPaymentHeld),
      ]) {
        test('$reason is read from its token on the phone and on web', () {
          final message = refusal(reason);
          expect(orderCancelRefusalReason(message), reason);
          expect(
            syncRejectionErrorCode(
              entityType: 'order',
              action: 'update',
              message: message,
            ),
            code,
          );
          expect(mapErrorToCode(SyncRejectedException(message)), code);
          // Still a permanent order refusal: the queue reverts the local
          // cancel.
          expect(isRevertableRejectionMessage(message), isTrue);
        });
      }

      test('the token decides, not the sentence', () {
        // A later server may reword the sentence; the token still says it.
        const held = 'ORDER_CANCEL_NOT_ALLOWED: payment_held: Under review.';
        const disputed = 'ORDER_CANCEL_NOT_ALLOWED: payment_disputed: Frozen.';
        expect(isOrderCancelPaymentHeldMessage(held), isTrue);
        expect(isOrderCancelPaymentBusyMessage(held), isTrue);
        expect(isOrderCancelPaymentBusyMessage(disputed), isTrue);
        expect(isOrderCancelPaymentHeldMessage(disputed), isFalse);
      });

      test('a reason this build does not know falls back to the phrase', () {
        expect(
          syncRejectionErrorCode(
            entityType: 'order',
            action: 'update',
            message: refusal('payment_reversed'),
          ),
          AppErrorCode.orderCancelPaymentBusy,
        );
        expect(
          syncRejectionErrorCode(
            entityType: 'order',
            action: 'update',
            message: 'ORDER_CANCEL_NOT_ALLOWED: pickup_judged: Wait.',
          ),
          AppErrorCode.orderCancelNotAllowed,
        );
      });

      test('the pickup refusals carry no token', () {
        for (final message in [
          'ORDER_CANCEL_NOT_ALLOWED: The crops were already picked up.',
          'ORDER_CANCEL_NOT_ALLOWED: The crops can still be collected until '
              '2026-10-12 08:00 UTC.',
        ]) {
          expect(orderCancelRefusalReason(message), isNull, reason: message);
          expect(isOrderCancelPaymentBusyMessage(message), isFalse);
        }
        // Only a cancel refusal has these tokens.
        expect(
          orderCancelRefusalReason(
            'ORDER_REFUSED: payment_held: The payment is being settled or '
            'reviewed.',
          ),
          isNull,
        );
        expect(orderCancelRefusalReason(null), isNull);
      });

      test('the held refusal has its own text in en, am and om', () async {
        for (final locale in ['en', 'am', 'om']) {
          final l10n = await AppLocalizations.delegate.load(Locale(locale));
          final text =
              localizeErrorCode(AppErrorCode.orderCancelPaymentHeld, l10n);
          expect(text, l10n.errorOrderCancelPaymentHeld, reason: locale);
          expect(text.trim(), isNotEmpty, reason: locale);
          expect(text, isNot(l10n.errorOrderCancelPaymentBusy), reason: locale);
          expect(text, isNot(l10n.errorOrderCancelNotAllowed), reason: locale);
        }
      });
    });

    test('the payment refusal has its own text in en, am and om', () async {
      for (final locale in ['en', 'am', 'om']) {
        final l10n = await AppLocalizations.delegate.load(Locale(locale));
        final text =
            localizeErrorCode(AppErrorCode.orderCancelPaymentBusy, l10n);
        expect(text, l10n.errorOrderCancelPaymentBusy, reason: locale);
        expect(text.trim(), isNotEmpty, reason: locale);
        expect(text, isNot(l10n.errorOrderCancelNotAllowed), reason: locale);
        expect(text, isNot(l10n.errorOccurred), reason: locale);
      }
    });

    // ESC-08: the local cancel was undone, so say why, not "not saved".
    test('a delivery cancel refused after pickup has its own reason', () {
      for (final action in ['update', 'delete']) {
        expect(
          syncRejectionErrorCode(
            entityType: 'delivery',
            action: action,
            message: 'DELIVERY_CANCEL_NOT_ALLOWED: only before pickup.',
          ),
          AppErrorCode.deliveryCancelNotAllowed,
          reason: action,
        );
      }
    });

    // ESC-07: the local dispute was undone, so say why, not "not saved".
    test('a refused or late delivery dispute has its own reason', () {
      expect(
        syncRejectionErrorCode(
          entityType: 'delivery',
          action: 'update',
          message: 'DELIVERY_DISPUTE_REFUSED: The payment for this delivery '
              'is being settled, so it can no longer be disputed.',
        ),
        AppErrorCode.deliveryDisputeRefused,
      );
      expect(
        syncRejectionErrorCode(
          entityType: 'delivery',
          action: 'update',
          message: 'DELIVERY_DISPUTE_EXPIRED: Dispute window (48 hours) has '
              'expired.',
        ),
        AppErrorCode.deliveryDisputeExpired,
      );
    });

    test('web: a refused or late dispute maps to its own code', () {
      expect(
        mapErrorToCode(
          const SyncRejectedException('DELIVERY_DISPUTE_REFUSED: settled.'),
        ),
        AppErrorCode.deliveryDisputeRefused,
      );
      expect(
        mapErrorToCode(
          const SyncRejectedException('DELIVERY_DISPUTE_EXPIRED: too late.'),
        ),
        AppErrorCode.deliveryDisputeExpired,
      );
    });

    // T-1: a typed code refused for good undid the local pickup or delivery.
    test('a refused typed code has its own reason, mobile and web', () {
      for (final (message, code) in [
        (
          'DELIVERY_CODE_MISMATCH: The typed code does not match.',
          AppErrorCode.deliveryCodeMismatch,
        ),
        (
          'DELIVERY_CODE_LOCKED: Too many wrong codes.',
          AppErrorCode.deliveryCodeLocked,
        ),
        (
          'DELIVERY_CODE_LOCKED_DROPOFF: Too many wrong codes for this '
              'drop-off.',
          AppErrorCode.deliveryCodeLockedDropoff,
        ),
        (
          'DELIVERY_CODE_GPS_REQUIRED: Location is required.',
          AppErrorCode.deliveryCodeGpsRequired,
        ),
      ]) {
        expect(
          syncRejectionErrorCode(
            entityType: 'delivery',
            action: 'update',
            message: message,
          ),
          code,
          reason: message,
        );
        expect(mapErrorToCode(SyncRejectedException(message)), code);
      }
    });

    // FUP-439: a handoff refused for its GPS undid the local pickup or
    // delivery; the reason token, never the text, picks what is said.
    group('a handoff refused for its GPS', () {
      const gpsRefusals = [
        (
          'DELIVERY_GPS_PROXIMITY: pickup_far: Pickup GPS is 11.1km from '
              'listing location (max 5km).',
          DeliveryGpsRefusal.pickupFar,
          AppErrorCode.deliveryGpsPickupFar,
        ),
        (
          'DELIVERY_GPS_PROXIMITY: self_pickup_no_fix: Location is required '
              'to confirm self-pickup at the farm.',
          DeliveryGpsRefusal.selfPickupNoFix,
          AppErrorCode.deliveryGpsSelfPickupNoFix,
        ),
        (
          'DELIVERY_GPS_PROXIMITY: self_pickup_no_farm_point: This listing '
              'has no registered location, so self-pickup cannot be verified.',
          DeliveryGpsRefusal.selfPickupNoFarmPoint,
          AppErrorCode.deliveryGpsSelfPickupNoFarmPoint,
        ),
        (
          'DELIVERY_GPS_PROXIMITY: self_pickup_far: You are 11.1km from the '
              'farm location (max 5km).',
          DeliveryGpsRefusal.selfPickupFar,
          AppErrorCode.deliveryGpsSelfPickupFar,
        ),
        (
          'DELIVERY_GPS_PROXIMITY: dropoff_far: Dropoff GPS is 16.2km from '
              'the drop-off point (max 5km).',
          DeliveryGpsRefusal.dropoffFar,
          AppErrorCode.deliveryGpsDropoffFar,
        ),
      ];

      test('each reason has its own code, mobile and web', () {
        for (final (message, reason, code) in gpsRefusals) {
          expect(DeliveryGpsRefusal.fromMessage(message), reason);
          expect(isDeliveryGpsProximityMessage(message), isTrue);
          // Permanent, and the local delivery goes back to the server's.
          expect(isRevertableDeliveryRejectionMessage(message), isTrue);
          expect(
            syncRejectionErrorCode(
              entityType: 'delivery',
              action: 'update',
              message: message,
            ),
            code,
            reason: message,
          );
          expect(mapErrorToCode(SyncRejectedException(message)), code);
        }
      });

      test('the reason is read, not the text', () {
        // The same wording under another reason reads as that reason.
        expect(
          DeliveryGpsRefusal.fromMessage(
            'DELIVERY_GPS_PROXIMITY: dropoff_far: You are 11.1km from the '
            'farm location (max 5km).',
          ),
          DeliveryGpsRefusal.dropoffFar,
        );
      });

      test('a server without the reason, or a later reason, is not saved', () {
        for (final message in [
          'DELIVERY_GPS_PROXIMITY: Pickup GPS is 11.1km from listing location '
              '(max 5km).',
          'DELIVERY_GPS_PROXIMITY: Location is required to confirm '
              'self-pickup at the farm.',
          'DELIVERY_GPS_PROXIMITY: farm_moved: A later reason.',
          'DELIVERY_GPS_PROXIMITY',
        ]) {
          expect(
            DeliveryGpsRefusal.fromMessage(message),
            DeliveryGpsRefusal.unknown,
            reason: message,
          );
          // Still permanent and reverted.
          expect(isRevertableDeliveryRejectionMessage(message), isTrue);
          expect(
            syncRejectionErrorCode(
              entityType: 'delivery',
              action: 'update',
              message: message,
            ),
            AppErrorCode.changeNotSaved,
            reason: message,
          );
        }
        expect(isDeliveryGpsProximityMessage(null), isFalse);
        expect(
          isDeliveryGpsProximityMessage('DELIVERY_VALIDATION: gpsPickup x'),
          isFalse,
        );
      });

      test('each reason has its own text in en, am and om', () async {
        for (final locale in ['en', 'am', 'om']) {
          final l10n = await AppLocalizations.delegate.load(Locale(locale));
          final texts = {
            for (final (_, _, code) in gpsRefusals)
              localizeErrorCode(code, l10n),
          };
          expect(texts, hasLength(gpsRefusals.length), reason: locale);
          for (final text in texts) {
            expect(text.trim(), isNotEmpty, reason: locale);
            expect(text, isNot(l10n.errorChangeNotSaved), reason: locale);
            expect(text, isNot(l10n.errorOccurred), reason: locale);
          }
        }
      });

      // FUP-667: about the scan and the listing's pickup point, never that
      // the user was far from the farm (the farmer's own pin may be wrong),
      // with support as the way out of a refusal every rescan repeats.
      test('a far pickup names the listing point and support', () async {
        final en = await AppLocalizations.delegate.load(const Locale('en'));
        for (final code in [
          AppErrorCode.deliveryGpsPickupFar,
          AppErrorCode.deliveryGpsSelfPickupFar,
        ]) {
          final text = localizeErrorCode(code, en);
          expect(
            text,
            contains("the scan was more than 5 km from the listing's pickup "
                'point'),
          );
          expect(
            text,
            contains('If you are at the farm already, contact support.'),
          );
          expect(text, isNot(contains('your location was')));
          expect(text, isNot(contains('from the farm')));
        }
      });
    });

    test('any other refused change was not saved', () {
      for (final (entityType, message) in [
        ('crop_listing', 'FRAUD_VELOCITY_EXCEEDED: slow down'),
        ('trip', ''),
        ('delivery', 'DELIVERY_ORDER_REQUIRED: missing orderId'),
        ('rating', 'SYNC_VALIDATION: bad'),
      ]) {
        expect(
          syncRejectionErrorCode(
            entityType: entityType,
            action: 'create',
            message: message,
          ),
          AppErrorCode.changeNotSaved,
          reason: entityType,
        );
      }
    });
  });

  // FUP-67: a refused listing report says it was not sent, or names the
  // daily limit; a held account still reads as held.
  group('listing reports', () {
    String? limitText;

    test('a refused report was not sent', () {
      expect(
        syncRejectionErrorCode(
          entityType: 'listing_report',
          action: 'create',
          message: 'SYNC_VALIDATION: The reported listing does not exist.',
        ),
        AppErrorCode.reportNotSent,
      );
    });

    // WC-281: a report about a user the reporter never heard from.
    test('a refused user report says why, on the queue and on web', () async {
      const message = 'SYNC_VALIDATION: You can only report a user who has '
          'sent you a message or a request.';
      expect(
        syncRejectionErrorCode(
          entityType: 'listing_report',
          action: 'create',
          message: message,
        ),
        AppErrorCode.reportUserNoContact,
      );
      expect(
        mapErrorToCode(const SyncRejectedException(message)),
        AppErrorCode.reportUserNoContact,
      );
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = await AppLocalizations.delegate.load(locale);
        expect(
          localizeErrorCode(AppErrorCode.reportUserNoContact, l10n),
          l10n.liteReportUserNoContact,
        );
      }
    });

    test('the daily limit has its own code, on the queue and on web', () {
      const message = 'SYNC_VALIDATION: report limit reached. A buyer can '
          'send at most 10 reports a day.';
      expect(
        syncRejectionErrorCode(
          entityType: 'listing_report',
          action: 'create',
          message: message,
        ),
        AppErrorCode.reportLimitReached,
      );
      expect(
        mapErrorToCode(const SyncRejectedException(message)),
        AppErrorCode.reportLimitReached,
      );
    });

    test('a held account reads as held', () {
      expect(
        syncRejectionErrorCode(
          entityType: 'listing_report',
          action: 'create',
          message: 'FRAUD_ACCOUNT_HELD: held',
        ),
        AppErrorCode.accountHeld,
      );
    });

    test('both texts read in en, am and om with the limit in them', () async {
      for (final locale in ['en', 'am', 'om']) {
        final l10n = await AppLocalizations.delegate.load(Locale(locale));
        expect(
          localizeErrorCode(AppErrorCode.reportNotSent, l10n),
          l10n.errorReportNotSent,
        );
        limitText = localizeErrorCode(AppErrorCode.reportLimitReached, l10n);
        expect(limitText, contains('10'), reason: locale);
        expect(limitText, isNot(l10n.errorOccurred), reason: locale);
      }
    });
  });

  // BUG-L9: "This change could not be saved on the server." told a farmer
  // nothing about a listing the server would not take.
  group('a listing or trip refused for its details', () {
    test('says which details to check', () {
      for (final (entityType, action, message, code) in [
        (
          'crop_listing',
          'create',
          'CROP_VALIDATION: pricePerKg must be between 0.01 and 1000.',
          AppErrorCode.listingDetailsNotAccepted,
        ),
        (
          'crop_listing',
          'update',
          'CROP_VALIDATION: Invalid cropType.',
          AppErrorCode.listingDetailsNotAccepted,
        ),
        (
          'trip',
          'create',
          'TRIP_VALIDATION: capacity must be between 0.1 and 1000.',
          AppErrorCode.tripDetailsNotAccepted,
        ),
        (
          'trip',
          'update',
          'TRIP_VALIDATION: departureDate must be in the future.',
          AppErrorCode.tripDetailsNotAccepted,
        ),
      ]) {
        expect(
          syncRejectionErrorCode(
            entityType: entityType,
            action: action,
            message: message,
          ),
          code,
          reason: message,
        );
      }
    });

    test('not a refusal no correction on the form can pass', () {
      for (final (entityType, message) in [
        // A field the app never lets the user change.
        (
          'crop_listing',
          'CROP_VALIDATION: farmerId is immutable and cannot be changed on '
              'update.',
        ),
        (
          'trip',
          'TRIP_VALIDATION: truckerPhone is immutable and cannot be changed '
              'on update.',
        ),
        // The server could not read the profile.
        (
          'crop_listing',
          'CROP_VALIDATION: The farmer profile could not be read. Please try '
              'again later.',
        ),
        (
          'trip',
          'TRIP_VALIDATION: Your profile could not be read. Please try again '
              'later.',
        ),
        // Another entity's validation keeps the generic text.
        ('delivery', 'DELIVERY_VALIDATION: Invalid gpsPickup.'),
      ]) {
        expect(
          syncRejectionErrorCode(
            entityType: entityType,
            action: 'update',
            message: message,
          ),
          AppErrorCode.changeNotSaved,
          reason: message,
        );
      }
    });

    test('a phone number in the text keeps its own reason', () {
      expect(
        syncRejectionErrorCode(
          entityType: 'crop_listing',
          action: 'create',
          message: 'CROP_CONTACT_IN_TEXT: x',
        ),
        AppErrorCode.contactInText,
      );
    });

    test('reads in en, am and om, without the word server', () async {
      const serverWords = ['server', 'sarvar', 'አገልጋ', 'ሰርቨ'];
      for (final locale in ['en', 'am', 'om']) {
        final l10n = await AppLocalizations.delegate.load(Locale(locale));
        final listing = localizeErrorCode(
          AppErrorCode.listingDetailsNotAccepted,
          l10n,
        );
        final trip = localizeErrorCode(
          AppErrorCode.tripDetailsNotAccepted,
          l10n,
        );
        final generic = localizeErrorCode(AppErrorCode.changeNotSaved, l10n);
        expect(listing, l10n.errorListingDetailsNotAccepted);
        expect(trip, l10n.errorTripDetailsNotAccepted);
        expect(listing, isNot(trip), reason: locale);
        expect(listing, isNot(generic), reason: locale);
        expect(listing, isNot(l10n.errorOccurred), reason: locale);
        for (final text in [listing, trip, generic]) {
          for (final word in serverWords) {
            expect(
              text.toLowerCase(),
              isNot(contains(word)),
              reason: '$locale: $text',
            );
          }
        }
      }
    });
  });

  test('the new codes read in en, am and om, never as the generic error',
      () async {
    for (final locale in ['en', 'am', 'om']) {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      for (final code in [
        AppErrorCode.orderRefused,
        AppErrorCode.orderNotPlaced,
        AppErrorCode.alreadyRated,
        AppErrorCode.changeNotSaved,
        AppErrorCode.deliveryCancelNotAllowed,
        AppErrorCode.deliveryDisputeRefused,
        AppErrorCode.deliveryDisputeExpired,
        AppErrorCode.orderCancelNotAllowed,
        AppErrorCode.paymentMethodUnavailable,
      ]) {
        final text = localizeErrorCode(code, l10n);
        expect(text, isNotEmpty, reason: '$locale $code');
        expect(text, isNot(l10n.errorOccurred), reason: '$locale $code');
      }
      expect(
        localizeErrorCode(AppErrorCode.orderRefused, l10n),
        l10n.errorOrderRefused,
      );
      expect(
        localizeErrorCode(AppErrorCode.orderNotPlaced, l10n),
        l10n.errorOrderNotPlaced,
      );
      expect(
        localizeErrorCode(AppErrorCode.alreadyRated, l10n),
        l10n.alreadyRated,
      );
      expect(
        localizeErrorCode(AppErrorCode.changeNotSaved, l10n),
        l10n.errorChangeNotSaved,
      );
      expect(
        localizeErrorCode(AppErrorCode.deliveryCancelNotAllowed, l10n),
        l10n.deliveryErrorCancelNotAllowed,
      );
      expect(
        localizeErrorCode(AppErrorCode.deliveryDisputeRefused, l10n),
        l10n.deliveryErrorDisputeRefused,
      );
      expect(
        localizeErrorCode(AppErrorCode.deliveryDisputeExpired, l10n),
        l10n.deliveryErrorDisputeExpired,
      );
      expect(
        localizeErrorCode(AppErrorCode.orderCancelNotAllowed, l10n),
        l10n.errorOrderCancelNotAllowed,
      );
    }
  });

  group('order cancel refusal (ESC-06)', () {
    test('web: the refused cancel and the local guard read the same', () {
      expect(
        mapErrorToCode(
          const SyncRejectedException(
            'ORDER_CANCEL_NOT_ALLOWED: The crops were already picked up.',
          ),
        ),
        AppErrorCode.orderCancelNotAllowed,
      );
      expect(
        mapErrorToCode(const OrderCancelNotAllowedException('not yet')),
        AppErrorCode.orderCancelNotAllowed,
      );
      // Still a permanent order refusal: the queue reverts it like any ORDER_*.
      expect(
        isRevertableRejectionMessage('ORDER_CANCEL_NOT_ALLOWED: not yet'),
        isTrue,
      );
    });
  });

  group('live Telebirr total refusal (ESC-44)', () {
    // The code since sync-protocol.md 1.24.0 (FUP-22); the old
    // ORDER_VALIDATION text is no longer matched (FUP-84).
    const message = 'ORDER_PAYMENT_TOTAL_OUT_OF_RANGE: This order total '
        '(50.00 ETB) is outside what one Telebirr payment can take (100 to '
        '500000 ETB).';

    test('web: the inline error has its own code', () {
      expect(
        mapErrorToCode(const SyncRejectedException(message)),
        AppErrorCode.paymentTotalOutOfRange,
      );
      expect(
        mapErrorToCode(const SyncRejectedException('ORDER_VALIDATION: other')),
        AppErrorCode.orderRefused,
      );
    });

    test('mobile: the rejection snackbar has its own code', () {
      expect(
        syncRejectionErrorCode(
          entityType: 'order',
          action: 'update',
          message: message,
        ),
        AppErrorCode.paymentTotalOutOfRange,
      );
      expect(
        syncRejectionErrorCode(
          entityType: 'order',
          action: 'create',
          message: message,
        ),
        AppErrorCode.orderNotPlaced,
      );
    });

    test('says why in all three languages', () async {
      for (final locale in ['en', 'am', 'om']) {
        final l10n = await AppLocalizations.delegate.load(Locale(locale));
        final text =
            localizeErrorCode(AppErrorCode.paymentTotalOutOfRange, l10n);
        expect(text, l10n.paymentTotalOutOfRange, reason: locale);
        expect(text, isNot(l10n.errorOrderRefused), reason: locale);
      }
    });
  });

  group('live payment method refusal (FUP-20)', () {
    const message = 'ORDER_PAYMENT_METHOD_UNAVAILABLE: Bank transfer '
        '(cbe_transfer) is not available yet. Pay with Telebirr.';

    test('web: the inline error has its own code', () {
      expect(
        mapErrorToCode(const SyncRejectedException(message)),
        AppErrorCode.paymentMethodUnavailable,
      );
    });

    test('mobile: the rejection snackbar has its own code', () {
      expect(
        syncRejectionErrorCode(
          entityType: 'order',
          action: 'update',
          message: message,
        ),
        AppErrorCode.paymentMethodUnavailable,
      );
      // Only a payment gets this code; a refused create still reads as
      // "not placed".
      expect(
        syncRejectionErrorCode(
          entityType: 'order',
          action: 'create',
          message: message,
        ),
        AppErrorCode.orderNotPlaced,
      );
    });

    test('still a permanent order refusal the queue reverts', () {
      expect(isRevertableRejectionMessage(message), isTrue);
    });

    test('says to pay with Telebirr in all three languages', () async {
      for (final locale in ['en', 'am', 'om']) {
        final l10n = await AppLocalizations.delegate.load(Locale(locale));
        final text =
            localizeErrorCode(AppErrorCode.paymentMethodUnavailable, l10n);
        expect(text, l10n.paymentMethodUnavailable, reason: locale);
        expect(text, isNot(l10n.errorOrderRefused), reason: locale);
        expect(text, isNot(l10n.paymentTotalOutOfRange), reason: locale);
      }
    });
  });

  group('message refused because contact is not open (ESC-48)', () {
    const message = 'MESSAGE_CONTACT_LOCKED: Contact opens after payment is '
        'held in escrow and the farmer accepts the order.';

    test('web: the refused send has its own code', () {
      expect(
        mapErrorToCode(const SyncRejectedException(message)),
        AppErrorCode.contactLocked,
      );
    });

    test('mobile: the rejection snackbar has its own code', () {
      expect(
        syncRejectionErrorCode(
          entityType: 'message',
          action: 'create',
          message: message,
        ),
        AppErrorCode.contactLocked,
      );
    });

    test(
        'says contact is closed (the refusal does not say why) in all three '
        'languages', () async {
      for (final locale in ['en', 'am', 'om']) {
        final l10n = await AppLocalizations.delegate.load(Locale(locale));
        final text = localizeErrorCode(AppErrorCode.contactLocked, l10n);
        expect(text, l10n.contactClosedNote, reason: locale);
        expect(text, isNot(l10n.contactAfterEscrowNote), reason: locale);
        expect(text, isNot(l10n.errorChangeNotSaved), reason: locale);
      }
    });
  });

  // WC-281 (lite-mode.md sections 4 and 5): the Lite message refusals.
  group('Lite message refusals', () {
    const limited = 'MESSAGE_RATE_LIMITED: daily message limit reached';
    const blocked = 'MESSAGE_BLOCKED: the recipient blocked the sender';
    const forbidden = 'MESSAGE_FORBIDDEN: the buyer has not written yet';

    test('a first message on a listing that is gone has its own code in Lite',
        () {
      const gone = 'MESSAGE_VALIDATION: This listing is no longer available.';
      expect(isMessageRefusedMessage(gone), isFalse, reason: 'full app');

      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      expect(isMessageRefusedMessage(gone), isTrue);
      expect(
        mapErrorToCode(const SyncRejectedException(gone)),
        AppErrorCode.messageListingGone,
      );
      expect(
        syncRejectionErrorCode(
          entityType: 'message',
          action: 'create',
          message: gone,
        ),
        AppErrorCode.messageListingGone,
      );
      for (final listing in [
        'MESSAGE_VALIDATION: Listing not found.',
        'MESSAGE_VALIDATION: Trip not found.',
      ]) {
        expect(isMessageRefusedMessage(listing), isTrue, reason: listing);
      }
      // The code's other uses are not "the listing is gone": a message
      // written before its request went up is retried, not removed.
      for (final other in [
        'MESSAGE_VALIDATION: Order not found.',
        'MESSAGE_VALIDATION: sender or recipient user not found.',
        'MESSAGE_VALIDATION: Unknown fields: x',
      ]) {
        expect(isMessageRefusedMessage(other), isFalse, reason: other);
        expect(
          mapErrorToCode(SyncRejectedException(other)),
          isNot(AppErrorCode.messageListingGone),
          reason: other,
        );
      }
    });

    test('web: the refused send has its own code', () {
      expect(
        mapErrorToCode(const SyncRejectedException(limited)),
        AppErrorCode.messageRateLimited,
      );
      expect(
        mapErrorToCode(const SyncRejectedException(blocked)),
        AppErrorCode.messageBlocked,
      );
    });

    test('mobile: the rejection snackbar has its own code', () {
      expect(
        syncRejectionErrorCode(
          entityType: 'message',
          action: 'create',
          message: limited,
        ),
        AppErrorCode.messageRateLimited,
      );
      expect(
        syncRejectionErrorCode(
          entityType: 'message',
          action: 'create',
          message: blocked,
        ),
        AppErrorCode.messageBlocked,
      );
    });

    test('MESSAGE_FORBIDDEN is explained on web in Lite only', () {
      final before = mapErrorToCode(const SyncRejectedException(forbidden));
      expect(before, isNot(AppErrorCode.messageForbidden));

      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      expect(
        mapErrorToCode(const SyncRejectedException(forbidden)),
        AppErrorCode.messageForbidden,
      );
    });

    test('each says why in all three languages', () async {
      for (final locale in ['en', 'am', 'om']) {
        final l10n = await AppLocalizations.delegate.load(Locale(locale));
        expect(
          localizeErrorCode(AppErrorCode.messageRateLimited, l10n),
          l10n.liteMessageRateLimited,
        );
        expect(
          localizeErrorCode(AppErrorCode.messageBlocked, l10n),
          l10n.liteMessageBlocked,
        );
        expect(
          localizeErrorCode(AppErrorCode.messageForbidden, l10n),
          l10n.liteChatOwnerRepliesOnly,
        );
      }
    });
  });

  // ESC-12 part B (sync-protocol.md 1.17.0): every spec section 8 code has a
  // text that says what happened and what to do.
  group('part B codes (FUP-01)', () {
    test('web: each refusal maps to its own code', () {
      for (final (message, code) in [
        (
          'REPUTATION_RESTRICTED: restricted',
          AppErrorCode.reputationRestricted
        ),
        ('TRIP_HAS_BOOKINGS: booked', AppErrorCode.tripHasBookings),
        ('TRIP_CAPACITY_EXCEEDED: full', AppErrorCode.tripCapacityExceeded),
        ('CROP_HAS_ACTIVE_ORDERS: open', AppErrorCode.cropHasActiveOrders),
        ('APP_UPDATE_REQUIRED: 1.0.0', AppErrorCode.appUpdateRequired),
        ('ORDER_DEADLINE_PASSED: late', AppErrorCode.deadlinePassed),
        (
          'ORDER_RESPONSE_NOT_PENDING: not yet',
          AppErrorCode.responseNotPending,
        ),
        ('ORDER_TRIP_NOT_ELIGIBLE: route', AppErrorCode.tripNotEligible),
        // L-7: the server's refusal of an order on a truck that left.
        (
          'ORDER_TRIP_NOT_ELIGIBLE: This trip has already left; '
              'choose another trip.',
          AppErrorCode.tripNotEligible,
        ),
        (
          'ORDER_TRANSPORT_ATTEMPTS_EXCEEDED: 3',
          AppErrorCode.transportAttemptsExceeded,
        ),
        ('ORDER_ACTION_NOT_ALLOWED: no', AppErrorCode.orderRefused),
      ]) {
        expect(
          mapErrorToCode(SyncRejectedException(message)),
          code,
          reason: message,
        );
      }
    });

    test('web: a conflict stays a conflict', () {
      expect(
        mapErrorToCode(const SyncConflictException('TRIP_HAS_BOOKINGS: x')),
        AppErrorCode.conflict,
      );
    });

    test('mobile: the snackbar code depends on the entity and action', () {
      for (final (entityType, action, message, code) in [
        // The actor is restricted: a new listing, a new trip, an accept.
        (
          'crop_listing',
          'create',
          'REPUTATION_RESTRICTED: x',
          AppErrorCode.reputationRestricted,
        ),
        (
          'trip',
          'create',
          'REPUTATION_RESTRICTED: x',
          AppErrorCode.reputationRestricted,
        ),
        (
          'order',
          'update',
          'REPUTATION_RESTRICTED: x',
          AppErrorCode.reputationRestricted,
        ),
        // On a buyer's create the owner is restricted (spec A7).
        (
          'order',
          'create',
          'REPUTATION_RESTRICTED: x',
          AppErrorCode.counterpartyRestricted,
        ),
        (
          'trip',
          'update',
          'TRIP_HAS_BOOKINGS: x',
          AppErrorCode.tripHasBookings
        ),
        (
          'trip',
          'delete',
          'TRIP_HAS_BOOKINGS: x',
          AppErrorCode.tripHasBookings
        ),
        (
          'order',
          'create',
          'TRIP_CAPACITY_EXCEEDED: x',
          AppErrorCode.tripCapacityExceeded,
        ),
        (
          'order',
          'update',
          'TRIP_CAPACITY_EXCEEDED: x',
          AppErrorCode.tripCapacityExceeded,
        ),
        (
          'crop_listing',
          'delete',
          'CROP_HAS_ACTIVE_ORDERS: x',
          AppErrorCode.cropHasActiveOrders,
        ),
        (
          'order',
          'update',
          'ORDER_DEADLINE_PASSED: x',
          AppErrorCode.deadlinePassed,
        ),
        (
          'order',
          'update',
          'ORDER_RESPONSE_NOT_PENDING: x',
          AppErrorCode.responseNotPending,
        ),
        (
          'order',
          'create',
          'ORDER_TRIP_NOT_ELIGIBLE: x',
          AppErrorCode.tripNotEligible,
        ),
        (
          'order',
          'update',
          'ORDER_TRIP_NOT_ELIGIBLE: x',
          AppErrorCode.tripNotEligible,
        ),
        (
          'order',
          'update',
          'ORDER_TRANSPORT_ATTEMPTS_EXCEEDED: x',
          AppErrorCode.transportAttemptsExceeded,
        ),
        (
          'order',
          'update',
          'ORDER_ACTION_NOT_ALLOWED: x',
          AppErrorCode.orderRefused
        ),
        // A deadline on a create says the order was removed.
        (
          'order',
          'create',
          'ORDER_DEADLINE_PASSED: x',
          AppErrorCode.orderNotPlaced
        ),
      ]) {
        expect(
          syncRejectionErrorCode(
            entityType: entityType,
            action: action,
            message: message,
          ),
          code,
          reason: '$entityType $action $message',
        );
      }
    });

    // An order command is refused for the app version (undone); anything
    // else is kept queued for the updated build, so it says so.
    test('mobile: APP_UPDATE_REQUIRED says whether the change was kept', () {
      for (final (entityType, action, code) in [
        ('order', 'create', AppErrorCode.appUpdateRequired),
        ('order', 'update', AppErrorCode.appUpdateRequired),
        ('crop_listing', 'create', AppErrorCode.appUpdateRequiredKept),
        ('crop_listing', 'delete', AppErrorCode.appUpdateRequiredKept),
        ('trip', 'update', AppErrorCode.appUpdateRequiredKept),
        ('delivery', 'update', AppErrorCode.appUpdateRequiredKept),
        ('message', 'create', AppErrorCode.appUpdateRequiredKept),
        ('rating', 'create', AppErrorCode.appUpdateRequiredKept),
        ('buyer_intent', 'create', AppErrorCode.appUpdateRequiredKept),
      ]) {
        expect(
          syncRejectionErrorCode(
            entityType: entityType,
            action: action,
            message: 'APP_UPDATE_REQUIRED: minimum 2.0.0',
          ),
          code,
          reason: '$entityType $action',
        );
      }
    });

    test('only the named codes revert a crop listing or a trip', () {
      for (final message in [
        'REPUTATION_RESTRICTED: x',
        'CROP_HAS_ACTIVE_ORDERS: x',
        // FUP-51
        'CROP_CONTACT_IN_TEXT: x',
        'FRAUD_ACCOUNT_HELD: x',
      ]) {
        expect(isRevertableListingRejectionMessage(message), isTrue);
      }
      for (final message in [
        'REPUTATION_RESTRICTED: x',
        'TRIP_HAS_BOOKINGS: x',
        // FUP-51
        'TRIP_CONTACT_IN_TEXT: x',
        'FRAUD_ACCOUNT_HELD: x',
        // trip-listing-api 2.10.0: a duplicate of a trip the trucker has.
        'FRAUD_DUPLICATE_LISTING: You already have a trip on this route.',
      ]) {
        expect(isRevertableTripRejectionMessage(message), isTrue);
      }
      // The same code on a crop listing keeps the local listing, as before.
      expect(
        isRevertableListingRejectionMessage('FRAUD_DUPLICATE_LISTING: dup'),
        isFalse,
      );
      // CROP_VALIDATION and TRIP_VALIDATION say nothing the server holds
      // (permanent, not undone, since 1.72.0) and an older server's carry a
      // failed profile read, and the same payload goes through once the app
      // is updated.
      for (final message in [
        null,
        '',
        'APP_UPDATE_REQUIRED: x',
        'CROP_VALIDATION: The farmer profile could not be read.',
        'CROP_UNAUTHORIZED: not yours',
        'TRIP_VALIDATION: bad',
        'TRIP_UNAUTHORIZED: not yours',
        'FRAUD_VELOCITY_EXCEEDED: x',
        'TRIP_CAPACITY_EXCEEDED: x',
        'ORDER_CONTACT_IN_TEXT: x',
      ]) {
        expect(
          isRevertableListingRejectionMessage(message),
          isFalse,
          reason: '$message',
        );
        expect(
          isRevertableTripRejectionMessage(message),
          isFalse,
          reason: '$message',
        );
      }
      expect(
        isRevertableListingRejectionMessage('TRIP_HAS_BOOKINGS: x'),
        isFalse,
      );
      expect(
        isRevertableTripRejectionMessage('CROP_HAS_ACTIVE_ORDERS: x'),
        isFalse,
      );
      // A code meant for the other entity does not undo the change.
      expect(
        isRevertableListingRejectionMessage('TRIP_CONTACT_IN_TEXT: x'),
        isFalse,
      );
      expect(
        isRevertableTripRejectionMessage('CROP_CONTACT_IN_TEXT: x'),
        isFalse,
      );
    });

    // FUP-110 and FUP-138: refusals no retry can pass.
    test('the FRD-08 refusals no retry can pass are matched exactly', () {
      for (final message in [
        'CROP_UNAUTHORIZED: farmerId must match authenticated user.',
        'TRIP_UNAUTHORIZED: You can only update your own trips.',
        'DELIVERY_UNAUTHORIZED: Only participants can dispute a delivery.',
        'INTENT_UNAUTHORIZED: buyerId must match authenticated user.',
        'RATING_UNAUTHORIZED: raterId must match authenticated user.',
        'MESSAGE_UNAUTHORIZED: senderId must match authenticated user.',
        'MATCH_EVENT_UNAUTHORIZED: buyerId must match authenticated user.',
        'USER_PROFILE_UNAUTHORIZED: A user can only update their own profile.',
        'ORDER_UNAUTHORIZED: buyerId must match authenticated user.',
        'DELIVERY_UNAUTHORIZED',
        'RATING_FORBIDDEN: You can only rate your own orders.',
        'CROP_VALIDATION: farmerPhone is immutable and cannot be changed on '
            'update.',
        'TRIP_VALIDATION: truckerId is immutable and cannot be changed on '
            'update.',
        'DELIVERY_VALIDATION: buyerId is immutable and cannot be changed on '
            'update.',
      ]) {
        expect(
          isUnretryableFraudSignalMessage(message),
          isTrue,
          reason: message,
        );
      }
      for (final message in [
        null,
        '',
        'RATING_FORBIDDEN: You can only rate a delivered order (delivered, '
            'disbursing or settled).',
        'CROP_VALIDATION: The farmer profile could not be read.',
        'TRIP_VALIDATION: capacity is required.',
        'DELIVERY_VALIDATION: Invalid gpsPickup.',
        'MESSAGE_VALIDATION: farmerId is immutable and cannot be changed on '
            'update.',
        'DELIVERY_NONCE_MISMATCH: no match',
        'DELIVERY_NONCE_REPLAY: used',
        'Not UNAUTHORIZED: plain text',
        // Role gates: a token without the role claim gets them too.
        'CROP_UNAUTHORIZED: Only farmers can create crop listings.',
        'TRIP_UNAUTHORIZED: Only truckers can create trip listings.',
        'INTENT_UNAUTHORIZED: Only buyers can create purchase intents.',
        'RATING_UNAUTHORIZED: Only buyers can rate counterparties.',
        'MATCH_EVENT_UNAUTHORIZED: Only buyers can log match events.',
        // (permanent anyway under the ORDER_* rule)
        'ORDER_UNAUTHORIZED: Only buyers can create orders.',
        'unauthorized',
        'AUTH_040: Confirm it is you',
      ]) {
        expect(
          isUnretryableFraudSignalMessage(message),
          isFalse,
          reason: '$message',
        );
      }
    });

    // FUP-74 (sync-protocol.md 1.72.0): the profile refusals left
    // CROP_VALIDATION and TRIP_VALIDATION; an older server's still keep
    // retrying.
    test('CROP_VALIDATION and TRIP_VALIDATION but the profile texts', () {
      for (final message in [
        'CROP_VALIDATION: Invalid cropType.',
        'CROP_VALIDATION: Unknown fields: photos',
        'CROP_VALIDATION: farmerId is immutable and cannot be changed on '
            'update.',
        'TRIP_VALIDATION: capacity is required and must be a number.',
        "TRIP_VALIDATION: 'matched' is set by the server when the trip is "
            'fully booked.',
      ]) {
        expect(isListingValidationMessage(message), isTrue, reason: message);
      }
      for (final message in [
        null,
        '',
        'CROP_VALIDATION: Your profile could not be read. Please try again '
            'later.',
        'CROP_VALIDATION: The farmer profile could not be read.',
        'CROP_VALIDATION: Add your name to your profile before creating a '
            'listing.',
        'TRIP_VALIDATION: Your profile could not be read. Please try again '
            'later.',
        'TRIP_VALIDATION: Add your name to your profile before creating a '
            'listing.',
        'CROP_PROFILE_UNAVAILABLE: Your profile could not be read. Please '
            'try again later.',
        'TRIP_PROFILE_INCOMPLETE: Add your name to your profile before '
            'creating a listing.',
        'DELIVERY_VALIDATION: Invalid gpsPickup.',
        'ORDER_VALIDATION: x',
        'CROP_VALIDATION',
      ]) {
        expect(
          isListingValidationMessage(message),
          isFalse,
          reason: '$message',
        );
      }
    });

    // FUP-553 (sync-protocol.md 1.73.0): the party profile refusals left
    // DELIVERY_VALIDATION; an older server's still keep retrying.
    test('DELIVERY_VALIDATION but the profile texts', () {
      for (final message in [
        'DELIVERY_VALIDATION: Unknown fields: gpsStatus',
        'DELIVERY_VALIDATION: farmerId is required.',
        'DELIVERY_VALIDATION: Referenced order not found.',
        'DELIVERY_VALIDATION: buyerId does not reference a valid user.',
        'DELIVERY_VALIDATION: The order already has an active delivery.',
        'DELIVERY_VALIDATION: orderId is immutable and cannot be changed on '
            'update.',
      ]) {
        expect(isDeliveryValidationMessage(message), isTrue, reason: message);
      }
      for (final message in [
        null,
        '',
        'DELIVERY_VALIDATION: The buyer profile could not be read. Please '
            'try again later.',
        'DELIVERY_VALIDATION: The farmer has no name on their profile. Ask '
            'them to add one before creating a delivery.',
        'DELIVERY_PROFILE_UNAVAILABLE: The trucker profile could not be read. '
            'Please try again later.',
        'DELIVERY_PROFILE_INCOMPLETE: The farmer has no name on their '
            'profile. Ask them to add one before creating a delivery.',
        'DELIVERY_INVALID_TRANSITION: no',
        'CROP_VALIDATION: Invalid cropType.',
        'DELIVERY_VALIDATION',
      ]) {
        expect(
          isDeliveryValidationMessage(message),
          isFalse,
          reason: '$message',
        );
      }
    });

    // FUP-553 (sync-protocol.md 1.73.0): the order create's profile
    // refusals are the ORDER_* codes a retry can pass.
    test('an order create refused for the buyer profile is not reverted', () {
      for (final message in [
        'ORDER_PROFILE_UNAVAILABLE: Your profile could not be read. Please '
            'try again later.',
        'ORDER_PROFILE_INCOMPLETE: Add your name to your profile before '
            'placing an order.',
        // An older server.
        'ORDER_VALIDATION: Your profile could not be read. Please try again '
            'later.',
        'ORDER_VALIDATION: Add your name to your profile before placing an '
            'order.',
      ]) {
        expect(isOrderProfileRefusalMessage(message), isTrue, reason: message);
        expect(
          isRevertableRejectionMessage(message),
          isFalse,
          reason: message,
        );
        // Web: not "this order action isn't allowed". A failure like any
        // refusal, but the no-name code, which says what to do (FUP-570).
        expect(
          mapErrorToCode(SyncRejectedException(message)),
          message.startsWith(orderProfileIncompleteCode)
              ? AppErrorCode.profileNameMissing
              : AppErrorCode.server,
          reason: message,
        );
      }
      for (final message in [
        null,
        '',
        'ORDER_VALIDATION: Listing not found.',
        'ORDER_KYC_REQUIRED: unavailable: The parties could not be read.',
        'CROP_PROFILE_UNAVAILABLE: Your profile could not be read.',
        'USER_PROFILE_UNAVAILABLE: try again.',
      ]) {
        expect(
          isOrderProfileRefusalMessage(message),
          isFalse,
          reason: '$message',
        );
      }
      expect(
        isRevertableRejectionMessage('ORDER_VALIDATION: Listing not found.'),
        isTrue,
      );
    });

    // FUP-315 (sync-protocol.md 1.72.0).
    test('a profile edit refused for its values', () {
      for (final message in [
        'USER_PROFILE_VALIDATION: displayName must not be empty.',
        'AUTH_027: Remove the phone number from woreda. Contact opens after '
            'payment is held in escrow.',
      ]) {
        expect(isProfileEditRefusalMessage(message), isTrue, reason: message);
      }
      for (final message in [
        null,
        '',
        'USER_PROFILE_CONFLICT: try again.',
        'USER_PROFILE_UNAVAILABLE: try again.',
        'USER_PROFILE_NOT_FOUND: x',
        'USER_PROFILE_UNAUTHORIZED: A user can only update their own profile.',
        'AUTH_025: suspended',
      ]) {
        expect(
          isProfileEditRefusalMessage(message),
          isFalse,
          reason: '$message',
        );
      }
    });

    // FUP-128: a party behind the cancel gets a conflict; the error is left
    // for a change sent at the stored version, and no retry can pass it.
    test('a cancelled delivery or a finished trip undoes the change', () {
      const delivery =
          'DELIVERY_ALREADY_CANCELLED: Cannot update a cancelled delivery.';
      expect(isDeliveryAlreadyCancelledMessage(delivery), isTrue);
      expect(isRevertableDeliveryRejectionMessage(delivery), isTrue);
      expect(isRevertableTripRejectionMessage(delivery), isFalse);
      for (final message in [
        'TRIP_TERMINAL_STATE: Cannot update a terminal-state trip.',
        'TRIP_TERMINAL_STATE: Cannot delete a terminal-state trip.',
        'TRIP_ALREADY_CANCELLED: Cannot update a deleted trip.',
        'TRIP_ALREADY_CANCELLED: Trip is already deleted.',
      ]) {
        expect(isTripOverMessage(message), isTrue, reason: message);
        expect(
          isRevertableTripRejectionMessage(message),
          isTrue,
          reason: message,
        );
        expect(isRevertableListingRejectionMessage(message), isFalse);
        expect(isRevertableDeliveryRejectionMessage(message), isFalse);
        // No text of its own: the generic one.
        expect(
          syncRejectionErrorCode(
            entityType: 'trip',
            action: 'update',
            message: message,
          ),
          AppErrorCode.changeNotSaved,
        );
      }
      for (final message in [
        'TRIP_INVALID_TRANSITION: Cannot transition',
        'DELIVERY_INVALID_TRANSITION: Cannot transition',
        null,
      ]) {
        expect(isTripOverMessage(message), isFalse);
        expect(isDeliveryAlreadyCancelledMessage(message), isFalse);
      }
    });

    test('DELIVERY_NONCE_MISSING undoes the delivery, the others do not', () {
      for (final message in [
        'DELIVERY_NONCE_MISSING: QR nonce verification required for this '
            'transition.',
        "DELIVERY_NONCE_MISSING: The farmer's QR code never reached the "
            'server for this pickup. Contact support.',
      ]) {
        expect(isDeliveryNonceMissingMessage(message), isTrue);
        expect(isRevertableDeliveryRejectionMessage(message), isTrue);
      }
      for (final message in [
        'DELIVERY_NONCE_PENDING: Waiting for the farmer',
        'DELIVERY_NONCE_MISMATCH: no match',
        'DELIVERY_NONCE_EXPIRED: old',
        null,
      ]) {
        expect(isDeliveryNonceMissingMessage(message), isFalse);
        expect(isRevertableDeliveryRejectionMessage(message), isFalse);
      }
    });

    test('each code reads its own text in en, am and om', () async {
      for (final locale in ['en', 'am', 'om']) {
        final l10n = await AppLocalizations.delegate.load(Locale(locale));
        final expected = {
          AppErrorCode.deadlinePassed: l10n.errorDeadlinePassed,
          AppErrorCode.responseNotPending: l10n.errorResponseNotPending,
          AppErrorCode.tripNotEligible: l10n.errorTripNotEligible,
          AppErrorCode.transportAttemptsExceeded:
              l10n.errorTransportAttemptsExceeded,
          AppErrorCode.tripCapacityExceeded: l10n.errorTripCapacityExceeded,
          AppErrorCode.reputationRestricted: l10n.errorReputationRestricted,
          AppErrorCode.counterpartyRestricted: l10n.errorCounterpartyRestricted,
          AppErrorCode.tripHasBookings: l10n.errorTripHasBookings,
          AppErrorCode.cropHasActiveOrders: l10n.errorCropHasActiveOrders,
          AppErrorCode.appUpdateRequired: l10n.errorAppUpdateRequired,
          AppErrorCode.appUpdateRequiredKept: l10n.errorAppUpdateRequiredKept,
        };
        for (final MapEntry(key: code, value: text) in expected.entries) {
          final localized = localizeErrorCode(code, l10n);
          expect(localized, text, reason: '$locale $code');
          expect(localized, isNotEmpty, reason: '$locale $code');
          for (final generic in [
            l10n.errorOccurred,
            l10n.errorOrderRefused,
            l10n.errorOrderNotPlaced,
            l10n.errorChangeNotSaved,
          ]) {
            expect(localized, isNot(generic), reason: '$locale $code');
          }
        }
        // No two codes share a sentence.
        expect(expected.values.toSet(), hasLength(expected.length));
      }
    });
  });

  // FUP-570 (sync-protocol.md 1.78.0): a create refused for a profile without
  // a name says what to do, on web at once and on the phone once its retries
  // are spent (the change stays queued there).
  group('a profile without a name', () {
    const own = [
      'CROP_PROFILE_INCOMPLETE: Add your name to your profile before creating '
          'a listing.',
      'TRIP_PROFILE_INCOMPLETE: Add your name to your profile before creating '
          'a listing.',
      'ORDER_PROFILE_INCOMPLETE: Add your name to your profile before placing '
          'an order.',
    ];
    const party = 'DELIVERY_PROFILE_INCOMPLETE: The trucker has no name on '
        'their profile. Ask them to add one before creating a delivery.';

    test('the codes are matched, nothing else', () {
      for (final message in own) {
        expect(isOwnProfileIncompleteMessage(message), isTrue, reason: message);
        expect(isDeliveryProfileIncompleteMessage(message), isFalse);
      }
      expect(isDeliveryProfileIncompleteMessage(party), isTrue);
      expect(isOwnProfileIncompleteMessage(party), isFalse);
      for (final message in [
        null,
        '',
        'CROP_PROFILE_UNAVAILABLE: Your profile could not be read. Please try '
            'again later.',
        'ORDER_PROFILE_UNAVAILABLE: Your profile could not be read.',
        'DELIVERY_PROFILE_UNAVAILABLE: The farmer profile could not be read.',
        // An older server's texts keep retrying, unexplained, as before.
        'CROP_VALIDATION: Add your name to your profile before creating a '
            'listing.',
        'ORDER_VALIDATION: Add your name to your profile before placing an '
            'order.',
        'DELIVERY_VALIDATION: The farmer has no name on their profile.',
      ]) {
        expect(
          isOwnProfileIncompleteMessage(message),
          isFalse,
          reason: '$message',
        );
        expect(
          isDeliveryProfileIncompleteMessage(message),
          isFalse,
          reason: '$message',
        );
      }
    });

    test('web: the refused create says to add a name', () {
      for (final message in own) {
        expect(
          mapErrorToCode(SyncRejectedException(message)),
          AppErrorCode.profileNameMissing,
          reason: message,
        );
      }
      // The profile that could not be read stays the generic failure.
      expect(
        mapErrorToCode(
          const SyncRejectedException('CROP_PROFILE_UNAVAILABLE: try again.'),
        ),
        AppErrorCode.server,
      );
    });

    test('phone: the kept change says to add a name, for every entity', () {
      for (final (entityType, message) in [
        ('crop_listing', own[0]),
        ('trip', own[1]),
        // Not "the order was removed": it stays queued.
        ('order', own[2]),
      ]) {
        expect(
          syncRejectionErrorCode(
            entityType: entityType,
            action: 'create',
            message: message,
          ),
          AppErrorCode.profileNameMissingKept,
          reason: entityType,
        );
      }
      expect(
        syncRejectionErrorCode(
          entityType: 'delivery',
          action: 'create',
          message: party,
        ),
        AppErrorCode.deliveryPartyNameMissingKept,
      );
    });

    test('each has its own text in en, am and om, naming nobody', () {
      for (final locale in ['en', 'am', 'om']) {
        final l10n = lookupAppLocalizations(Locale(locale));
        final texts = {
          localizeErrorCode(AppErrorCode.profileNameMissing, l10n):
              l10n.errorProfileNameMissing,
          localizeErrorCode(AppErrorCode.profileNameMissingKept, l10n):
              l10n.errorProfileNameMissingKept,
          localizeErrorCode(AppErrorCode.deliveryPartyNameMissingKept, l10n):
              l10n.errorDeliveryPartyNameMissingKept,
        };
        expect(texts, hasLength(3), reason: locale);
        for (final MapEntry(key: localized, value: text) in texts.entries) {
          expect(localized, text, reason: locale);
          expect(localized.trim(), isNotEmpty, reason: locale);
          expect(localized, isNot(l10n.errorOccurred), reason: locale);
          expect(localized, isNot(l10n.errorOrderNotPlaced), reason: locale);
        }
      }
      // The delivery text names no party: whoever reads it may not be the
      // one without a name.
      final en = lookupAppLocalizations(const Locale('en'));
      for (final role in ['farmer', 'trucker', 'buyer']) {
        expect(
          en.errorDeliveryPartyNameMissingKept.toLowerCase(),
          isNot(contains(role)),
        );
        expect(
          en.deliveryErrorPartyNameMissing.toLowerCase(),
          isNot(contains(role)),
        );
      }
    });
  });

  // FUP-546 (rating-api.md 1.9.0): a rating refused for its order is keyed on
  // RATING_FORBIDDEN; the sentence only picks the words.
  group('a refused rating', () {
    const dispute =
        'RATING_FORBIDDEN: This order is in dispute and cannot be rated.';
    const notDelivered = 'RATING_FORBIDDEN: You can only rate a delivered '
        'order (delivered, disbursing or settled).';
    const othersOrder = 'RATING_FORBIDDEN: You can only rate your own orders.';

    test('every RATING_FORBIDDEN is a refusal; the texts tell two apart', () {
      for (final message in [dispute, notDelivered, othersOrder]) {
        expect(isRatingRefusalMessage(message), isTrue, reason: message);
      }
      expect(isRatingInDisputeMessage(dispute), isTrue);
      expect(isRatingInDisputeMessage(notDelivered), isFalse);
      expect(isRatingNotDeliveredMessage(notDelivered), isTrue);
      expect(isRatingNotDeliveredMessage(dispute), isFalse);
      expect(isRatingInDisputeMessage(othersOrder), isFalse);
      expect(isRatingNotDeliveredMessage(othersOrder), isFalse);
      for (final message in [
        null,
        '',
        'RATING_UNAVAILABLE: Ratings are not available.',
        "The order's payment could not be read. Please try again later.",
        'RATING_UNAUTHORIZED: Only buyers can rate counterparties.',
      ]) {
        expect(isRatingRefusalMessage(message), isFalse, reason: '$message');
        expect(isRatingInDisputeMessage(message), isFalse, reason: '$message');
      }
    });

    // WC-281 (lite-mode.md section 9): the rater's daily cap.
    test('RATING_RATE_LIMITED is a refused rating with its own words', () {
      const limited = "RATING_RATE_LIMITED: You have reached today's limit "
          'of ratings. Try again tomorrow.';
      expect(isRatingRefusalMessage(limited), isTrue);
      expect(isRatingRateLimitedMessage(limited), isTrue);
      expect(isRatingRateLimitedMessage(dispute), isFalse);
      expect(isRatingRateLimitedMessage(null), isFalse);
      expect(isRatingInDisputeMessage(limited), isFalse);
      expect(isRatingNotDeliveredMessage(limited), isFalse);
      expect(
        mapErrorToCode(const SyncRejectedException(limited)),
        AppErrorCode.ratingRateLimited,
      );
      expect(
        syncRejectionErrorCode(
          entityType: 'rating',
          action: 'create',
          message: limited,
        ),
        AppErrorCode.ratingRateLimited,
      );
      final texts = <String>{};
      for (final locale in ['en', 'am', 'om']) {
        final l10n = lookupAppLocalizations(Locale(locale));
        final text = localizeErrorCode(AppErrorCode.ratingRateLimited, l10n);
        expect(text, l10n.errorRatingRateLimited, reason: locale);
        expect(text, isNot(l10n.errorOccurred), reason: locale);
        expect(text, isNot(l10n.errorRatingInDispute), reason: locale);
        texts.add(text);
      }
      expect(texts, hasLength(3), reason: 'each language has its own text');
    });

    test('web and phone say why, in en, am and om', () {
      for (final (message, code) in [
        (dispute, AppErrorCode.ratingInDispute),
        (notDelivered, AppErrorCode.ratingNotDelivered),
      ]) {
        expect(mapErrorToCode(SyncRejectedException(message)), code);
        expect(
          syncRejectionErrorCode(
            entityType: 'rating',
            action: 'create',
            message: message,
          ),
          code,
        );
      }
      // Another buyer's order: the honest app never sends it.
      expect(
        syncRejectionErrorCode(
          entityType: 'rating',
          action: 'create',
          message: othersOrder,
        ),
        AppErrorCode.changeNotSaved,
      );
      for (final locale in ['en', 'am', 'om']) {
        final l10n = lookupAppLocalizations(Locale(locale));
        final inDispute = localizeErrorCode(AppErrorCode.ratingInDispute, l10n);
        final early = localizeErrorCode(AppErrorCode.ratingNotDelivered, l10n);
        expect(inDispute, l10n.errorRatingInDispute, reason: locale);
        expect(early, l10n.errorRatingNotDelivered, reason: locale);
        expect(inDispute, isNot(early), reason: locale);
        expect(inDispute, isNot(l10n.errorOccurred), reason: locale);
        expect(early, isNot(l10n.errorOccurred), reason: locale);
      }
    });
  });
}
