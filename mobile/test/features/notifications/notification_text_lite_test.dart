import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/app_notification.dart';
import 'package:wereda_connect/core/utils/ethiopian_clock.dart';
import 'package:wereda_connect/features/notifications/presentation/notification_text.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

AppNotification _entry(String type) => AppNotification()
  ..notificationId = 'id-$type'
  ..userId = 'user-1'
  ..type = type
  ..entity = 'order'
  ..entityId = 'ord-1'
  ..orderId = 'ord-1'
  ..params = jsonEncode({'buyerName': 'Meron', 'farmerName': 'Kedir'})
  ..createdAt = DateTime.utc(2026, 12, 20, 8);

/// WC-281, `specs/contracts/lite-mode.md` section 6: a Lite inbox entry
/// speaks of a request, never of payment, a refund, a payout or escrow.
void main() {
  const requestTypes = [
    'order_request',
    'farmer_accepted',
    'order_confirmed',
    'order_rejected',
    'order_cancelled',
    'order_settled',
    'request_expired',
  ];
  const moneyWords = [
    'paid',
    'money',
    'refund',
    'escrow',
    'payout',
    'trucker',
    'returned',
  ];

  setUp(() => Environment.debugLiteOverride = true);
  tearDown(() => Environment.debugLiteOverride = null);

  final en = lookupAppLocalizations(const Locale('en'));

  test('the request types carry no money words in English', () {
    for (final type in requestTypes) {
      final text = notificationText(en, _entry(type));
      final all = '${text.title} ${text.body}'.toLowerCase();
      for (final word in moneyWords) {
        expect(all.contains(word), isFalse, reason: '$type: $word in "$all"');
      }
    }
  });

  test('the texts name the other person', () {
    expect(
      notificationText(en, _entry('order_request')).body,
      'Meron wants your crop. Accept or decline.',
    );
    expect(
      notificationText(en, _entry('farmer_accepted')).body,
      contains('Kedir accepted your request'),
    );
    expect(
      notificationText(en, _entry('order_rejected')).body,
      'Kedir declined your request.',
    );
    expect(
      notificationText(en, _entry('order_settled')).title,
      en.liteNotifCompletedTitle,
    );
  });

  test('every request type has a Lite text in am and om', () {
    for (final code in ['am', 'om']) {
      final l10n = lookupAppLocalizations(Locale(code));
      for (final type in requestTypes) {
        final text = notificationText(l10n, _entry(type));
        expect(text.title, isNotEmpty, reason: '$code $type');
        expect(text.body, isNotEmpty, reason: '$code $type');
        expect(text.title, isNot(l10n.notifGenericTitle));
      }
    }
  });

  // Entries written by the full app before Lite stay in the shared inbox.
  group('an entry of the full app', () {
    const fullAppWords = [
      'pay',
      'money',
      'refund',
      'escrow',
      'payout',
      'dispute',
      'deliver',
      'truck',
      'pickup',
      'transport',
      'commission',
      'wallet',
    ];

    AppNotification legacy(String type, {String? reason}) => _entry(type)
      ..params = jsonEncode({
        'buyerName': 'Meron',
        'farmerName': 'Kedir',
        'truckerName': 'Tadesse',
        'cropType': 'teff',
        'quantityKg': '500',
        'amountEtb': '22500',
        'deadlineAt': '2026-12-21T08:00:00Z',
        if (reason != null) 'reason': reason,
      });

    test('reads as an older order, with no full-app word', () {
      for (final type in liteLegacyNotificationTypes) {
        final text = notificationText(en, legacy(type));
        expect(text.title, en.liteOlderOrder, reason: type);
        expect(text.body, en.liteOlderOrderNote, reason: type);
        final all = '${text.title} ${text.body}'.toLowerCase();
        for (final word in fullAppWords) {
          expect(all.contains(word), isFalse, reason: '$type: $word');
        }
      }
    });

    test('a judged one too', () {
      for (final (type, reason) in [
        ('transport_failed', 'trucker_no_show'),
        ('delivered', 'auto_confirmed'),
        ('dispute_opened', 'silent_buyer'),
        ('pickup_missed', 'both_present_no_scan'),
      ]) {
        final text = notificationText(en, legacy(type, reason: reason));
        expect(text.title, en.liteOlderOrder, reason: type);
        expect(text.body, en.liteOlderOrderNote, reason: type);
      }
    });

    test('every known type is a Lite type, a full-app type or reputation', () {
      const liteTypes = {
        ...requestTypes,
        'request_reminder',
        'rating_reminder',
      };
      for (final type in notificationTypes) {
        final sets = [
          liteTypes.contains(type),
          liteLegacyNotificationTypes.contains(type),
          reputationNotificationTypes.contains(type),
        ].where((hit) => hit).length;
        expect(sets, 1, reason: type);
      }
    });

    test('shows no amount and no due time, only the crop', () {
      final line = notificationDetailLine(
        en,
        ClockFormat.resolve(en, ClockPreference.international),
        legacy('payment_failed'),
      );
      expect(line, isNotNull);
      // No due time: the line is plain text.
      expect(line!.time, isEmpty);
      expect(line.after, isEmpty);
      expect(line.before.contains('22,500'), isFalse);
      expect(line.before.contains('ETB'), isFalse);
      expect(line.before, contains('500'));
    });

    test('has am and om text', () {
      for (final code in ['am', 'om']) {
        final l10n = lookupAppLocalizations(Locale(code));
        final text = notificationText(l10n, legacy('refund_sent'));
        expect(text.title, l10n.liteOlderOrder);
        expect(text.body, l10n.liteOlderOrderNote);
      }
    });

    test('keeps its full-app wording in the full app', () {
      Environment.debugLiteOverride = null;
      expect(
        notificationText(en, legacy('payment_confirmed')).title,
        en.notifPaymentConfirmedTitle,
      );
      expect(isLiteLegacyNotification('payment_confirmed'), false);
    });
  });

  test('the full app keeps its own wording', () {
    Environment.debugLiteOverride = null;
    expect(
      notificationText(en, _entry('order_request')).body,
      en.notifOrderRequestBody('Meron'),
    );
    expect(
      notificationText(en, _entry('order_rejected')).body,
      en.notifOrderRejectedBody('Kedir'),
    );
  });
}
