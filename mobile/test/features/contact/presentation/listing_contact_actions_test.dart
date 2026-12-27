import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/features/contact/data/contact_reveal_repository.dart';
import 'package:wereda_connect/features/contact/data/revealed_contact_store.dart';
import 'package:wereda_connect/features/contact/presentation/listing_contact_actions.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class _MockRevealRepository extends Mock implements ContactRevealRepository {}

const _contact = RevealedContact(
  ownerId: 'farmer-1',
  displayName: 'Kedir',
  phone: '+251911000002',
);

/// WC-281: Call on a listing shows the disclaimer before a first reveal,
/// then the number; a kept number needs neither; a refusal says why.
void main() {
  late _MockRevealRepository repo;
  final en = lookupAppLocalizations(const Locale('en'));

  setUp(() {
    repo = _MockRevealRepository();
    when(
      () => repo.cached(
        userId: any(named: 'userId'),
        listingType: any(named: 'listingType'),
        listingId: any(named: 'listingId'),
      ),
    ).thenAnswer((_) async => null);
    when(() => repo.disclaimerSeen(any())).thenAnswer((_) async => false);
    when(() => repo.markDisclaimerSeen(any())).thenAnswer((_) async {});
    when(
      () => repo.reveal(
        userId: any(named: 'userId'),
        listingType: any(named: 'listingType'),
        listingId: any(named: 'listingId'),
      ),
    ).thenAnswer((_) async => _contact);
  });

  Future<void> show(WidgetTester tester, {String type = 'crop'}) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: ListingContactActions(
            listingType: type,
            listingId: 'listing-1',
            ownerId: 'farmer-1',
            ownerName: 'Kedir',
            buyerId: 'buyer-1',
            repository: repo,
          ),
        ),
      ),
    );
  }

  void verifyNoReveal() => verifyNever(
        () => repo.reveal(
          userId: any(named: 'userId'),
          listingType: any(named: 'listingType'),
          listingId: any(named: 'listingId'),
        ),
      );

  testWidgets('names the owner by listing type and never shows a number',
      (tester) async {
    await show(tester);
    expect(find.text(en.liteCallFarmer), findsOneWidget);
    expect(find.text(en.sendMessage), findsOneWidget);
    expect(find.textContaining('+251'), findsNothing);

    await show(tester, type: 'trip');
    expect(find.text(en.liteCallTrucker), findsOneWidget);
  });

  testWidgets('a first reveal shows the disclaimer, then the number',
      (tester) async {
    await show(tester);

    await tester.tap(find.byKey(const Key('lite_listing_call')));
    await tester.pumpAndSettle();
    expect(find.text(en.liteDisclaimer), findsOneWidget);
    verifyNoReveal();

    await tester.tap(find.byKey(const Key('lite_contact_show_number')));
    await tester.pumpAndSettle();

    verify(() => repo.markDisclaimerSeen('buyer-1')).called(1);
    verify(
      () => repo.reveal(
        userId: 'buyer-1',
        listingType: 'crop',
        listingId: 'listing-1',
      ),
    ).called(1);
    expect(find.textContaining('+251911000002'), findsWidgets);
    expect(find.text('Kedir'), findsOneWidget);
  });

  testWidgets('cancelling the disclaimer reveals nothing', (tester) async {
    await show(tester);

    await tester.tap(find.byKey(const Key('lite_listing_call')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.cancel));
    await tester.pumpAndSettle();

    verifyNoReveal();
    verifyNever(() => repo.markDisclaimerSeen(any()));
    expect(find.textContaining('+251'), findsNothing);
  });

  testWidgets('a later reveal skips the disclaimer', (tester) async {
    when(() => repo.disclaimerSeen(any())).thenAnswer((_) async => true);
    await show(tester);

    await tester.tap(find.byKey(const Key('lite_listing_call')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('lite_contact_disclaimer')), findsNothing);
    expect(find.textContaining('+251911000002'), findsWidgets);
  });

  testWidgets('a number kept on the device needs no disclaimer and no call',
      (tester) async {
    when(
      () => repo.cached(
        userId: any(named: 'userId'),
        listingType: any(named: 'listingType'),
        listingId: any(named: 'listingId'),
      ),
    ).thenAnswer((_) async => _contact);
    await show(tester);

    await tester.tap(find.byKey(const Key('lite_listing_call')));
    await tester.pumpAndSettle();

    expect(find.textContaining('+251911000002'), findsWidgets);
    verifyNoReveal();
    verifyNever(() => repo.disclaimerSeen(any()));
  });

  final failures = <ContactRevealFailure, String>{
    ContactRevealFailure.offline: en.liteContactOfflineFirst,
    ContactRevealFailure.rateLimited: en.liteContactRateLimited,
    ContactRevealFailure.blocked: en.liteContactBlocked,
    ContactRevealFailure.notFound: en.liteContactNotFound,
    ContactRevealFailure.forbidden: en.liteChatBuyersOnly,
    ContactRevealFailure.accountHeld: en.fraudAccountHeld,
    ContactRevealFailure.failed: en.liteContactFailed,
  };
  for (final entry in failures.entries) {
    testWidgets('${entry.key.name} says why and shows no number',
        (tester) async {
      when(() => repo.disclaimerSeen(any())).thenAnswer((_) async => true);
      when(
        () => repo.reveal(
          userId: any(named: 'userId'),
          listingType: any(named: 'listingType'),
          listingId: any(named: 'listingId'),
        ),
      ).thenAnswer((_) async => throw ContactRevealException(entry.key));
      await show(tester);

      await tester.tap(find.byKey(const Key('lite_listing_call')));
      await tester.pumpAndSettle();

      expect(find.text(entry.value), findsOneWidget);
      expect(find.textContaining('+251'), findsNothing);
      // The button is usable again.
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('lite_listing_call')))
            .onPressed,
        isNotNull,
      );
    });
  }
}
