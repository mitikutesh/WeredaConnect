import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/features/auth/screens/registration/role_selection_screen.dart';
import 'package:wereda_connect/features/messaging/domain/conversation_context_resolver.dart';
import 'package:wereda_connect/features/messaging/presentation/widgets/conversation_context_tag.dart';
import 'package:wereda_connect/features/reputation/domain/owner_reputation.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/browse_trips_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/widgets/trip_status_kind.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/l10n/fallback_material_localizations.dart';

/// WC-281: words of the full app that a Lite build must not show: trips
/// are open or closed (no transit, no delivery), an order is a request, a
/// farmer finds no truckers, and reputation is silent.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));

  setUp(() => Environment.debugLiteOverride = true);
  tearDown(() => Environment.debugLiteOverride = null);

  group('trips', () {
    test('a status reads open, closed or cancelled', () {
      expect(tripStatusLabel(TripStatus.open, en), en.tripStatusOpen);
      expect(tripStatusLabel(TripStatus.matched, en), en.tripStatusOpen);
      expect(tripStatusLabel(TripStatus.inTransit, en), en.liteTripsClosed);
      expect(tripStatusLabel(TripStatus.delivered, en), en.liteTripsClosed);
      expect(
        tripStatusLabel(TripStatus.cancelled, en),
        en.tripStatusCancelled,
      );
    });

    test('the full app keeps its statuses', () {
      Environment.debugLiteOverride = false;
      expect(
        tripStatusLabel(TripStatus.inTransit, en),
        en.tripStatusInTransit,
      );
      expect(
        tripStatusLabel(TripStatus.delivered, en),
        en.tripStatusDelivered,
      );
      expect(tripStatusLabel(TripStatus.matched, en), en.tripStatusMatched);
    });

    test('the Closed tab holds every trip that is no longer open', () {
      Trip trip(TripStatus status) => Trip()..status = status;
      for (final status in TripStatus.values) {
        final open = status == TripStatus.open || status == TripStatus.matched;
        expect(
          TripListFilter.closed.matches(trip(status)),
          !open,
          reason: status.name,
        );
        expect(TripListFilter.open.matches(trip(status)), open);
      }
    });
  });

  group('a request thread', () {
    const info = ConversationContextInfo(
      contextType: 'order',
      cropTypeKey: 'teff',
    );

    test('is tagged Request, not Order', () {
      final label = conversationContextLabel(en, 'order', info);
      expect(label, startsWith('${en.liteRequest} • '));
      expect(label, isNot(contains(en.messageContextOrder)));
      expect(conversationContextLabel(en, 'order', null), en.liteRequest);
    });

    test('the full app tags it Order', () {
      Environment.debugLiteOverride = false;
      expect(
        conversationContextLabel(en, 'order', info),
        startsWith('${en.messageContextOrder} • '),
      );
    });
  });

  group('reputation is silent', () {
    test('no row reads as low in Lite', () {
      for (final tier in ['low', 'restricted', 'good', null]) {
        expect(OwnerReputation(tier: tier).isLow, isFalse, reason: '$tier');
      }
    });

    test('the full app keeps the label', () {
      Environment.debugLiteOverride = false;
      expect(const OwnerReputation(tier: 'low').isLow, isTrue);
      expect(const OwnerReputation(tier: 'restricted').isLow, isTrue);
      expect(const OwnerReputation(tier: 'good').isLow, isFalse);
    });
  });

  group('role cards', () {
    Future<void> show(
      WidgetTester tester, {
      required bool lite,
      Locale? in_,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          // The app's delegates: om has no Material localizations.
          localizationsDelegates: const [
            AppLocalizations.delegate,
            FallbackMaterialLocalizationsDelegate(),
            GlobalWidgetsLocalizations.delegate,
            FallbackCupertinoLocalizationsDelegate(),
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: in_ ?? const Locale('en'),
          home: Scaffold(
            body: RoleSelectionScreen(lite: lite, onRoleSelected: (_) {}),
          ),
        ),
      );
      // The delegates load before the first real frame.
      await tester.pumpAndSettle();
    }

    testWidgets('promise no delivery, and no truckers to a farmer',
        (tester) async {
      await show(tester, lite: true);

      expect(find.text(en.liteFarmerDescription), findsOneWidget);
      expect(find.text(en.liteTruckerDescription), findsOneWidget);
      expect(find.textContaining('trucker'), findsNothing);
      expect(find.textContaining('deliver'), findsNothing);
    });

    for (final locale in [const Locale('am'), const Locale('om')]) {
      testWidgets('have the Lite lines in ${locale.languageCode}',
          (tester) async {
        final l10n = lookupAppLocalizations(locale);
        await show(tester, lite: true, in_: locale);

        expect(find.text(l10n.liteFarmerDescription), findsOneWidget);
        expect(find.text(l10n.liteTruckerDescription), findsOneWidget);
        expect(find.text(l10n.farmerDescription), findsNothing);
        expect(find.text(l10n.truckerDescription), findsNothing);
      });
    }

    testWidgets('the full app keeps its lines', (tester) async {
      await show(tester, lite: false);

      expect(find.text(en.farmerDescription), findsOneWidget);
      expect(find.text(en.truckerDescription), findsOneWidget);
    });
  });
}
