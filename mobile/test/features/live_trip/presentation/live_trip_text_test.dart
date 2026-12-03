import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/features/live_trip/domain/check_in_engine.dart';
import 'package:wereda_connect/features/live_trip/presentation/live_trip_text.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

/// The boards write long distances in whole km ("47 km to go", "134 km
/// driven") and short ones with one decimal ("3.2 km away").
void main() {
  group('kmText', () {
    test('whole km from 10 km', () {
      expect(kmText(166.3), '166');
      expect(kmText(47.2), '47');
      expect(kmText(96.5), '97');
      expect(kmText(10), '10');
      expect(kmText(1234.4), '1,234');
    });

    test('one decimal below 10 km, none when it is whole', () {
      expect(kmText(3.2), '3.2');
      expect(kmText(0.8), '0.8');
      expect(kmText(5), '5');
      expect(kmText(9.96), '10');
      expect(kmText(0), '0');
    });
  });

  // FUP-447: why a check-in the driver asked for has no fix.
  group('checkInResultMessage', () {
    final en = lookupAppLocalizations(const Locale('en'));

    ({String text, bool offerSettings}) message(
      CheckInResult result, {
      bool isWeb = false,
      AppLocalizations? l10n,
    }) =>
        checkInResultMessage(
          l10n ?? en,
          result,
          recorded: 'saved',
          isWeb: isWeb,
        );

    test('each result has its text; only blocked offers the settings', () {
      final texts = {
        CheckInResult.recorded: 'saved',
        CheckInResult.noFix: en.tripModeNoFix,
        CheckInResult.locationOff: en.tripModeLocationOff,
        CheckInResult.locationNotAllowed: en.tripModeLocationNotAllowed,
        CheckInResult.locationBlocked: en.tripModeLocationBlocked,
        CheckInResult.notSharing: en.tripModeNotSharing,
      };
      for (final MapEntry(key: result, value: text) in texts.entries) {
        expect(message(result).text, text, reason: '$result');
        expect(
          message(result).offerSettings,
          result == CheckInResult.locationBlocked,
          reason: '$result',
        );
      }
    });

    test('on web blocked names the site settings, no action', () {
      final blocked = message(CheckInResult.locationBlocked, isWeb: true);
      expect(blocked.text, en.tripModeLocationBlockedWeb);
      expect(blocked.offerSettings, isFalse);
    });

    test('the permission texts no longer say to check location is on', () {
      for (final result in [
        CheckInResult.locationNotAllowed,
        CheckInResult.locationBlocked,
      ]) {
        for (final isWeb in [false, true]) {
          expect(
            message(result, isWeb: isWeb).text,
            isNot(contains('location is on')),
          );
        }
      }
    });

    test('am and om have their own texts', () {
      for (final code in ['am', 'om']) {
        final l10n = lookupAppLocalizations(Locale(code));
        for (final result in CheckInResult.values) {
          if (result == CheckInResult.recorded) continue;
          for (final isWeb in [false, true]) {
            final text = message(result, isWeb: isWeb, l10n: l10n).text;
            expect(text, isNotEmpty);
            expect(
              text,
              isNot(message(result, isWeb: isWeb).text),
              reason: '$code $result',
            );
          }
        }
      }
    });
  });
}
