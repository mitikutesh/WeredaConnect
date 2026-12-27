import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/app_notification.dart';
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
