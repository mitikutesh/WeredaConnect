import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/buyer/domain/services/match_scorer.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_locator.dart';
import 'package:wereda_connect/features/crop_listing/domain/repositories/base_crop_listing_repository.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_bloc.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_event.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_state.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/browse_listings_screen.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/crop_listing_detail_screen.dart';
import 'package:wereda_connect/features/crop_listing/presentation/widgets/own_listing_card.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/features/order/domain/repositories/base_order_repository.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/features/trip_listing/domain/repositories/base_trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';
import 'package:wereda_connect/features/rating/domain/repositories/base_rating_repository.dart';
import 'package:wereda_connect/features/rating/presentation/bloc/rating_bloc.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/layout/breakpoints.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/role_sketch.dart';
import 'package:wereda_connect/shared/widgets/listing_card.dart';
import 'package:wereda_connect/shared/widgets/crop_glyph.dart';

class MockAuthBloc extends Mock implements AuthBloc {}

class MockCropListingBloc extends Mock implements CropListingBloc {}

class MockCropListingRepository extends Mock
    implements BaseCropListingRepository {}

class MockRatingRepository extends Mock implements BaseRatingRepository {}

class MockOrderBloc extends Mock implements OrderBloc {}

class MockOrderRepository extends Mock implements BaseOrderRepository {}

class MockTripListingBloc extends Mock implements TripListingBloc {}

class MockTripListingRepository extends Mock
    implements BaseTripListingRepository {}

class FakeAuthEvent extends Fake implements AuthEvent {}

class FakeAuthState extends Fake implements AuthState {}

class FakeCropListingEvent extends Fake implements CropListingEvent {}

class FakeCropListingState extends Fake implements CropListingState {}

const _testTokens = AuthTokens(
  accessToken: 'fake-access-token',
  refreshToken: 'fake-refresh-token',
  idToken: 'fake-id-token',
);

CropListing _listing({
  String id = 'listing-1',
  String farmerId = 'farmer-1',
  String farmerName = 'Abebe',
}) =>
    CropListing()
      ..listingId = id
      ..farmerId = farmerId
      ..farmerName = farmerName
      ..cropType = 'teff'
      ..quantity = 10
      ..pricePerKg = 45
      ..location = (LatLng()
        ..latitude = 9.0
        ..longitude = 38.7)
      ..locationName = 'Bishoftu'
      ..description = ''
      ..status = ListingStatus.active
      ..createdAt = DateTime.now()
      ..updatedAt = DateTime.now()
      ..version = 1;

/// A listing of the signed-in farmer (`farmer-001`): My Crops shows only
/// the farmer's own (FUP-608).
CropListing _own({String id = 'listing-1'}) =>
    _listing(id: id, farmerId: 'farmer-001');

/// Counts the screens pushed over the one under test.
class _PushObserver extends NavigatorObserver {
  int pushed = -1; // the first route is the screen itself

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed++;
  }
}

void main() {
  late MockAuthBloc authBloc;
  late MockCropListingBloc cropListingBloc;
  late MockRatingRepository ratingRepo;
  late RatingBloc ratingBloc;

  setUpAll(() {
    registerFallbackValue(FakeAuthEvent());
    registerFallbackValue(FakeAuthState());
    registerFallbackValue(FakeCropListingEvent());
    registerFallbackValue(FakeCropListingState());
  });

  setUp(() {
    // The transport pill places the woredas with the app's place list
    // (FUP-227); an empty one keeps it to the centroid table here, and the
    // bundled asset is never read.
    PlaceRepository.instance.loadFromStringForTest('[]');
    authBloc = MockAuthBloc();
    cropListingBloc = MockCropListingBloc();
    ratingRepo = MockRatingRepository();
    when(() => ratingRepo.getRatingSummary(any()))
        .thenAnswer((_) async => RatingSummary.empty);
    ratingBloc = RatingBloc(repository: ratingRepo);

    when(() => authBloc.state).thenReturn(
      const AuthAuthenticated(
        userId: 'farmer-001',
        tokens: _testTokens,
        role: UserRole.farmer,
      ),
    );
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
  });

  Widget buildTestWidget({
    bool showHeader = true,
    bool ownerMode = false,
    bool embedded = false,
    Locale? locale,
    OrderBloc? orderBloc,
    TripListingBloc? tripBloc,
    List<NavigatorObserver> observers = const [],
    VoidCallback? onBackToHome,
    WoredaLocatorLoader? woredaLocator,
  }) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>.value(value: authBloc),
        BlocProvider<CropListingBloc>.value(value: cropListingBloc),
        BlocProvider<RatingBloc>.value(value: ratingBloc),
        if (orderBloc != null) BlocProvider<OrderBloc>.value(value: orderBloc),
        if (tripBloc != null)
          BlocProvider<TripListingBloc>.value(value: tripBloc),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        navigatorObservers: observers,
        home: Scaffold(
          body: BrowseListingsScreen(
            showHeader: showHeader,
            ownerMode: ownerMode,
            embedded: embedded,
            onBackToHome: onBackToHome,
            woredaLocator: woredaLocator,
          ),
        ),
      ),
    );
  }

  group('BrowseListingsScreen', () {
    testWidgets('shows empty state when no listings', (tester) async {
      when(() => cropListingBloc.state).thenReturn(
        const CropListingsLoaded(listings: []),
      );
      when(() => cropListingBloc.stream).thenAnswer(
        (_) => Stream.value(const CropListingsLoaded(listings: [])),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('No crop listings yet'), findsOneWidget);
    });

    testWidgets('shows loading indicator', (tester) async {
      when(() => cropListingBloc.state).thenReturn(const CropListingLoading());
      when(() => cropListingBloc.stream).thenAnswer(
        (_) => Stream.value(const CropListingLoading()),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows filter chips', (tester) async {
      when(() => cropListingBloc.state).thenReturn(
        const CropListingsLoaded(listings: []),
      );
      when(() => cropListingBloc.stream).thenAnswer(
        (_) => Stream.value(const CropListingsLoaded(listings: [])),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Crop type filter "All" chip
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Teff'), findsOneWidget);
      expect(find.text('Wheat'), findsOneWidget);

      // MarketM: each crop chip with its own glyph, "All" with none.
      final glyphs = tester
          .widgetList<CropGlyph>(find.byType(CropGlyph))
          .map((glyph) => glyph.cropKey)
          .toList();
      expect(glyphs, containsAllInOrder(['teff', 'wheat', 'barley']));
      expect(glyphs, isNot(contains(null)));
    });
  });

  // FarmerEmptyCrops board (design canvas page M): My Crops with no
  // listing at all.
  group('My Crops with no listing', () {
    void none() {
      const state = CropListingsLoaded(listings: []);
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));
    }

    testWidgets(
        'the large sketch, the title, the explanation and the orange action; '
        'no sketch in the header and no status switch', (tester) async {
      none();
      await tester.pumpWidget(buildTestWidget(ownerMode: true, embedded: true));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('my_crops_empty')), findsOneWidget);
      expect(find.text('No crops listed yet'), findsOneWidget);
      expect(
        find.text(
          'List your first crop so buyers can find it and send you orders.',
        ),
        findsOneWidget,
      );
      // FilledButton.icon is a private subclass on some Flutter versions
      // (CI's 3.38): match the subtype, not the exact type.
      expect(
        find.ancestor(
          of: find.text('List a crop'),
          matching: find.bySubtype<FilledButton>(),
        ),
        findsOneWidget,
      );
      // One sketch per screen: the large one, none beside the title.
      final sketches =
          tester.widgetList<RoleSketch>(find.byType(RoleSketch)).toList();
      expect(sketches, hasLength(1));
      expect(sketches.single.role, UserRole.farmer);
      expect(sketches.single.width, 200);
      expect(find.byType(FwSegmented<ListingStatus>), findsNothing);
      // The old icon-and-two-lines empty state is gone for the farmer.
      expect(find.text('No crop listings yet'), findsNothing);
      // As a phone tab, Home is in the bar: no "Back to Home" here.
      expect(find.text('Back to Home'), findsNothing);
      expect(find.text('My Crops'), findsOneWidget);
    });

    testWidgets('"List a crop" asks for a new listing, then reads the list',
        (tester) async {
      none();
      final observer = _PushObserver();
      await tester.pumpWidget(
        buildTestWidget(
          ownerMode: true,
          embedded: true,
          observers: [observer],
        ),
      );
      await tester.pumpAndSettle();
      clearInteractions(cropListingBloc);

      await tester.tap(find.byKey(const Key('my_crops_empty_list_crop')));
      await tester.pump();

      expect(observer.pushed, 1);
      // Create listing is on top; going back reads the farmer's own list.
      observer.navigator!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final events = verify(() => cropListingBloc.add(captureAny())).captured;
      expect(
        events.whereType<LoadCropListings>().single.farmerId,
        'farmer-001',
      );
    });

    testWidgets('pushed over Home, "Back to Home" goes back', (tester) async {
      none();
      await tester.pumpWidget(buildTestWidget(ownerMode: true));
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(OutlinedButton, 'Back to Home'),
        findsOneWidget,
      );
    });

    testWidgets('a given way home is used', (tester) async {
      none();
      var wentHome = 0;
      await tester.pumpWidget(
        buildTestWidget(
          ownerMode: true,
          embedded: true,
          onBackToHome: () => wentHome++,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('my_crops_empty_back_home')));
      expect(wentHome, 1);
    });

    testWidgets('with a listing the header has the sketch and the switch',
        (tester) async {
      final state = CropListingsLoaded(
        listings: [_listing(farmerId: 'farmer-001')],
      );
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));
      await tester.pumpWidget(buildTestWidget(ownerMode: true, embedded: true));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('my_crops_empty')), findsNothing);
      expect(find.byType(FwSegmented<ListingStatus>), findsOneWidget);
      final sketch = tester.widget<RoleSketch>(find.byType(RoleSketch));
      expect(sketch.width, lessThanOrEqualTo(84));
      // The lead card's tile is the black one.
      expect(
        tester.widget<OwnListingCard>(find.byType(OwnListingCard)).lead,
        isTrue,
      );
    });

    testWidgets('the buyer market keeps its own empty state', (tester) async {
      none();
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('my_crops_empty')), findsNothing);
      expect(find.text('List a crop'), findsNothing);
    });
  });

  group('BrowseListingsScreen seller ratings (SIM-19)', () {
    void loaded(List<CropListing> listings) {
      final state = CropListingsLoaded(listings: listings);
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));
    }

    testWidgets(
        'shows the seller real average and count, never the old placeholder',
        (tester) async {
      when(() => ratingRepo.getRatingSummary('farmer-1')).thenAnswer(
        (_) async => const RatingSummary(average: 4.6, count: 12),
      );
      loaded([_listing()]);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(
        find.textContaining('4.6\u00A0(12\u00A0ratings)'),
        findsOneWidget,
      );
      expect(find.text('4.5'), findsNothing);
      expect(find.text('Escrow'), findsNothing);
    });

    testWidgets('the list ends clear of the floating create button (LT-01)',
        (tester) async {
      loaded([_listing()]);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      final list = tester.widget<ListView>(
        find.descendant(
          of: find.byType(RefreshIndicator),
          matching: find.byType(ListView),
        ),
      );
      expect(
        list.padding!.resolve(TextDirection.ltr).bottom,
        Breakpoints.fabClearance,
      );
    });

    const privacyNote =
        'Only you see your listings here. Buyers see them in Find Crops.';

    // Buyer · Crop detail and transport board: a buyer browsing Find Crops
    // gets transport suggested to their own wereda.
    for (final (role, woreda, expected) in [
      (UserRole.buyer, 'Merkato', 'Merkato'),
      (UserRole.buyer, '  ', null),
      (UserRole.farmer, 'Meki', null),
    ]) {
      testWidgets(
          '${role.name} with wereda "$woreda" opens the detail with '
          'delivery wereda $expected', (tester) async {
        when(() => authBloc.state).thenReturn(
          AuthAuthenticated(
            userId: '${role.name}-001',
            tokens: _testTokens,
            role: role,
            woreda: woreda,
          ),
        );
        loaded([_listing()]);

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ListingCard).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final detail = tester.widget<CropListingDetailScreen>(
          find.byType(CropListingDetailScreen),
        );
        expect(detail.deliveryWoreda, expected);
      });
    }

    testWidgets('My Crops ends with who can see the listings', (tester) async {
      loaded([_own()]);

      await tester.pumpWidget(buildTestWidget(ownerMode: true));
      await tester.pumpAndSettle();

      expect(find.text(privacyNote), findsOneWidget);
    });

    // BUG-36: a listing saved offline looked the same as a synced one.
    group('BUG-36: My Crops marks a listing that is not sent yet', () {
      const notSentNote = Key('my_crops_not_sent_note');
      const pendingIcon = Key('listing_card_pending_icon');
      late MockCropListingRepository crops;

      /// The queue holds a waiting change for [ids] (FUP-541: one batch read
      /// for the whole list).
      void waiting(Set<String> ids) =>
          when(() => crops.listingsWithChangeWaiting(any())).thenAnswer(
            (call) async => {
              for (final id in call.positionalArguments.single as Iterable)
                if (ids.contains(id)) id as String,
            },
          );

      /// The queue holds a create of [ids] refused for good (FUP-693).
      void refused(Set<String> ids) =>
          when(() => crops.listingsWithCreateRefused(any())).thenAnswer(
            (call) async => {
              for (final id in call.positionalArguments.single as Iterable)
                if (ids.contains(id)) id as String,
            },
          );

      setUp(() {
        crops = MockCropListingRepository();
        when(() => cropListingBloc.repository).thenReturn(crops);
        waiting(const {});
        refused(const {});
      });

      testWidgets(
          'the waiting listing says "Not sent yet" with an upload icon, the '
          'sent one stays "Active", and a note says buyers do not see it yet',
          (tester) async {
        waiting({'queued'});
        loaded([_own(id: 'queued'), _own(id: 'sent')]);

        await tester.pumpWidget(buildTestWidget(ownerMode: true));
        await tester.pumpAndSettle();

        expect(find.text('Not sent yet'), findsOneWidget);
        expect(find.byKey(pendingIcon), findsOneWidget);
        final cards =
            tester.widgetList<OwnListingCard>(find.byType(OwnListingCard));
        expect(cards.map((c) => c.status), ['Not sent yet', 'Active']);
        expect(cards.map((c) => c.statusPending), [true, false]);
        expect(find.byKey(notSentNote), findsOneWidget);
        expect(
          find.text(
            'Listings marked "Not sent yet" are saved on this phone only. '
            'Buyers see them once they are sent.',
          ),
          findsOneWidget,
        );
        expect(find.text(privacyNote), findsOneWidget);
      });

      // FUP-541: one read of the queue for the list, not one per listing.
      testWidgets('the whole list is read from the queue at once',
          (tester) async {
        waiting({'b'});
        loaded([_own(id: 'a'), _own(id: 'b'), _own(id: 'c')]);

        await tester.pumpWidget(buildTestWidget(ownerMode: true));
        await tester.pumpAndSettle();

        final asked = verify(
          () => crops.listingsWithChangeWaiting(captureAny()),
        ).captured;
        expect(asked, isNotEmpty);
        for (final ids in asked) {
          expect((ids as Iterable).toSet(), {'a', 'b', 'c'});
        }
        verifyNever(() => crops.hasChangeWaiting(any()));
        final cards =
            tester.widgetList<OwnListingCard>(find.byType(OwnListingCard));
        expect(cards.map((c) => c.statusPending), [false, true, false]);
      });

      testWidgets('nothing waiting: no mark and no note', (tester) async {
        loaded([_own(id: 'sent')]);

        await tester.pumpWidget(buildTestWidget(ownerMode: true));
        await tester.pumpAndSettle();

        expect(find.text('Not sent yet'), findsNothing);
        expect(find.byKey(pendingIcon), findsNothing);
        expect(find.byKey(notSentNote), findsNothing);
      });

      testWidgets('a queue that cannot be read leaves the cards unmarked',
          (tester) async {
        when(() => crops.listingsWithChangeWaiting(any()))
            .thenThrow(Exception('isar'));
        loaded([_own(id: 'queued')]);

        await tester.pumpWidget(buildTestWidget(ownerMode: true));
        await tester.pumpAndSettle();

        expect(find.text('Not sent yet'), findsNothing);
        expect(find.byType(OwnListingCard), findsOneWidget);
      });

      testWidgets('the buyer market never reads the queue or shows the mark',
          (tester) async {
        waiting({'queued'});
        loaded([_listing(id: 'queued')]);

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        expect(find.text('Not sent yet'), findsNothing);
        expect(find.byKey(pendingIcon), findsNothing);
        verifyNever(() => crops.listingsWithChangeWaiting(any()));
        verifyNever(() => crops.hasChangeWaiting(any()));
      });

      testWidgets('the mark is translated', (tester) async {
        waiting({'queued'});
        loaded([_own(id: 'queued')]);

        await tester.pumpWidget(
          buildTestWidget(ownerMode: true, locale: const Locale('am')),
        );
        await tester.pumpAndSettle();

        expect(find.text('ገና አልተላከም'), findsOneWidget);
        final om = await AppLocalizations.delegate.load(const Locale('om'));
        expect(om.listingNotSentYet, 'Ammallee hin ergamne');
      });

      group('FUP-693: a create refused for good', () {
        const notAcceptedNote = Key('my_crops_not_accepted_note');
        const refusedIcon = Key('listing_card_refused_icon');
        const refusedNote = 'Buyers do not see listings marked "Not '
            'accepted". Delete such a listing and post it again.';

        testWidgets(
            'says "Not accepted" with an error icon, never "Not sent yet", '
            'with a note to delete it and post it again', (tester) async {
          // A refused create's later edit still waits in the queue: the
          // refusal wins.
          waiting({'refused', 'queued'});
          refused({'refused'});
          loaded([_own(id: 'refused'), _own(id: 'queued')]);

          await tester.pumpWidget(buildTestWidget(ownerMode: true));
          await tester.pumpAndSettle();

          final cards =
              tester.widgetList<OwnListingCard>(find.byType(OwnListingCard));
          expect(cards.map((c) => c.status), ['Not accepted', 'Not sent yet']);
          expect(cards.map((c) => c.statusRefused), [true, false]);
          expect(cards.map((c) => c.statusPending), [false, true]);
          expect(find.byKey(refusedIcon), findsOneWidget);
          expect(find.byKey(notAcceptedNote), findsOneWidget);
          expect(find.text(refusedNote), findsOneWidget);
          // The waiting listing keeps its own note.
          expect(find.byKey(notSentNote), findsOneWidget);
          expect(find.text(privacyNote), findsOneWidget);
        });

        testWidgets('only a refused create: no "Not sent yet" note',
            (tester) async {
          waiting({'refused'});
          refused({'refused'});
          loaded([_own(id: 'refused')]);

          await tester.pumpWidget(buildTestWidget(ownerMode: true));
          await tester.pumpAndSettle();

          expect(find.byKey(notAcceptedNote), findsOneWidget);
          expect(find.byKey(notSentNote), findsNothing);
          expect(find.text('Not sent yet'), findsNothing);
        });

        testWidgets('a refusal that cannot be read keeps the waiting mark',
            (tester) async {
          waiting({'queued'});
          when(() => crops.listingsWithCreateRefused(any()))
              .thenThrow(Exception('isar'));
          loaded([_own(id: 'queued')]);

          await tester.pumpWidget(buildTestWidget(ownerMode: true));
          await tester.pumpAndSettle();

          expect(find.text('Not sent yet'), findsOneWidget);
          expect(find.byKey(refusedIcon), findsNothing);
          expect(find.byKey(notAcceptedNote), findsNothing);
        });

        testWidgets('the buyer market never reads it', (tester) async {
          refused({'refused'});
          loaded([_listing(id: 'refused')]);

          await tester.pumpWidget(buildTestWidget());
          await tester.pumpAndSettle();

          expect(find.text('Not accepted'), findsNothing);
          expect(find.byKey(notAcceptedNote), findsNothing);
          verifyNever(() => crops.listingsWithCreateRefused(any()));
        });

        testWidgets('the mark and note are translated', (tester) async {
          refused({'refused'});
          loaded([_own(id: 'refused')]);
          final am = await AppLocalizations.delegate.load(const Locale('am'));
          final om = await AppLocalizations.delegate.load(const Locale('om'));

          await tester.pumpWidget(
            buildTestWidget(ownerMode: true, locale: const Locale('am')),
          );
          await tester.pumpAndSettle();

          expect(find.text(am.listingNotAccepted), findsOneWidget);
          expect(find.text(am.myCropsNotAcceptedNote), findsOneWidget);
          for (final l10n in [am, om]) {
            expect(
              l10n.myCropsNotAcceptedNote,
              contains(l10n.listingNotAccepted),
            );
          }
          expect(tester.takeException(), isNull);
        });
      });
    });

    group('ESC-31: the owner reputation copy on the cards', () {
      CropListing withCopy(String id, {String tier = 'good'}) =>
          _listing(id: id, farmerId: 'farmer-$id')
            ..ownerTier = tier
            ..ownerEffectiveRating = 4.4
            ..ownerRatingCount = 12
            ..ownerReputationAt = DateTime.utc(2026, 11, 7, 9);

      void asBuyer() => when(() => authBloc.state).thenReturn(
            const AuthAuthenticated(
              userId: 'buyer-001',
              tokens: _testTokens,
              role: UserRole.buyer,
            ),
          );

      testWidgets(
          'a listing without the copy reads the aggregate as before, one '
          'with it makes no call', (tester) async {
        asBuyer();
        when(() => ratingRepo.getRatingSummary('farmer-plain')).thenAnswer(
          (_) async => const RatingSummary(average: 4.8, count: 3),
        );
        loaded([
          _listing(id: 'plain', farmerId: 'farmer-plain'),
          withCopy('copied'),
        ]);

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        expect(
          find.textContaining('4.8\u00A0(3\u00A0ratings)'),
          findsOneWidget,
        );
        expect(
          find.textContaining('4.4\u00A0(12\u00A0ratings)'),
          findsOneWidget,
        );
        expect(find.text('Low reputation'), findsNothing);
        verify(() => ratingRepo.getRatingSummary('farmer-plain')).called(1);
        verifyNever(() => ratingRepo.getRatingSummary('farmer-copied'));
      });

      testWidgets('a buyer sees the Low reputation label', (tester) async {
        asBuyer();
        loaded([withCopy('low', tier: 'low'), withCopy('good')]);

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        expect(find.text('Low reputation'), findsOneWidget);
        verifyNever(() => ratingRepo.getRatingSummary(any()));
      });

      testWidgets('My Crops shows the farmer their rating, not the label',
          (tester) async {
        loaded([withCopy('low', tier: 'low')..farmerId = 'farmer-001']);

        await tester.pumpWidget(buildTestWidget(ownerMode: true));
        await tester.pumpAndSettle();

        expect(find.textContaining('4.4 (12)'), findsOneWidget);
        expect(find.text('Low reputation'), findsNothing);
        verifyNever(() => ratingRepo.getRatingSummary(any()));
      });
    });

    testWidgets('a price per kg of 1000 or more groups its thousands',
        (tester) async {
      loaded([_own()..pricePerKg = 1250]);

      await tester.pumpWidget(buildTestWidget(ownerMode: true));
      await tester.pumpAndSettle();

      expect(find.textContaining('1,250'), findsOneWidget);
    });

    // MyCrops board: "3,200 of 6,000 kg ordered (32 of 60 quintals)":
    // kilograms lead, quintals follow. Paid orders took their quantity off
    // the listing, so the total is what is left plus them.
    testWidgets('My Crops cards say how much is ordered', (tester) async {
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'farmer-001',
          tokens: _testTokens,
          role: UserRole.farmer,
        ),
      );
      final orderBloc = MockOrderBloc();
      final orders = MockOrderRepository();
      when(() => orderBloc.repository).thenReturn(orders);
      when(() => orderBloc.state).thenReturn(const OrderInitial());
      when(() => orderBloc.stream).thenAnswer((_) => const Stream.empty());
      Order order(String listingId, double kg, OrderStatus status) => Order()
        ..orderId = '$listingId-$kg-${status.name}'
        ..listingId = listingId
        ..buyerId = 'b'
        ..farmerId = 'farmer-001'
        ..cropType = 'teff'
        ..quantity = kg
        ..pricePerUnit = 40
        ..totalPrice = kg * 40
        ..status = status
        ..createdAt = DateTime(2026, 10)
        ..version = 1;
      when(() => orders.getOrdersByFarmer('farmer-001')).thenAnswer(
        (_) async => [
          order('wheat', 3000, OrderStatus.funded),
          order('wheat', 200, OrderStatus.inTransit),
          order('wheat', 500, OrderStatus.rejected), // stock put back
          order('wheat', 900, OrderStatus.pendingPayment), // not paid
        ],
      );
      final wheat = _listing(id: 'wheat', farmerId: 'farmer-001')
        ..quantity = 28;
      final chickpea = _listing(id: 'chickpea', farmerId: 'farmer-001')
        ..quantity = 8;
      loaded([wheat, chickpea]);

      await tester.pumpWidget(
        buildTestWidget(ownerMode: true, orderBloc: orderBloc),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('3,200 of 6,000 kg ordered (32 of 60 quintals)'),
        findsOneWidget,
      );
      expect(
        find.text('800 kg (8 quintals) · no orders yet'),
        findsOneWidget,
      );
      // The quintals are the smaller, muted part of the line.
      final line = tester.widget<Text>(
        find.text('3,200 of 6,000 kg ordered (32 of 60 quintals)'),
      );
      final spans = (line.textSpan! as TextSpan).children!.cast<TextSpan>();
      expect(spans.first.toPlainText(), '3,200 of 6,000 kg ordered');
      expect(spans.last.style!.fontSize, 13);
      expect(spans.last.style!.color, AppTheme.slate);
      // The bar is the share ordered: 32 of 60.
      final bars = tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .toList();
      expect(bars.first.value, closeTo(32 / 60, 1e-9));
      expect(bars.last.value, 0);
    });

    // WC-281: a Lite request reserves no stock. The total is the listing's
    // own quantity, and only the requests still open count: one waiting
    // for the farmer and one accepted, never a completed, rejected or
    // cancelled one.
    testWidgets('Lite: My Crops cards count the open requests of the listing',
        (tester) async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'farmer-001',
          tokens: _testTokens,
          role: UserRole.farmer,
        ),
      );
      final orderBloc = MockOrderBloc();
      final orders = MockOrderRepository();
      when(() => orderBloc.repository).thenReturn(orders);
      when(() => orderBloc.state).thenReturn(const OrderInitial());
      when(() => orderBloc.stream).thenAnswer((_) => const Stream.empty());
      Order order(String listingId, double kg, OrderStatus status) => Order()
        ..orderId = '$listingId-$kg-${status.name}'
        ..listingId = listingId
        ..buyerId = 'b'
        ..farmerId = 'farmer-001'
        ..cropType = 'teff'
        ..quantity = kg
        ..pricePerUnit = 40
        ..totalPrice = kg * 40
        ..status = status
        ..createdAt = DateTime(2026, 10)
        ..version = 1;
      when(() => orders.getOrdersByFarmer('farmer-001')).thenAnswer(
        (_) async => [
          order('wheat', 200, OrderStatus.created), // waiting for the farmer
          order('wheat', 100, OrderStatus.accepted),
          order('wheat', 400, OrderStatus.settled), // completed
          order('wheat', 500, OrderStatus.rejected),
          order('wheat', 600, OrderStatus.cancelled),
          order('wheat', 700, OrderStatus.funded), // an older full-app order
          order('teff', 150, OrderStatus.created),
          order('chickpea', 900, OrderStatus.settled),
        ],
      );
      final wheat = _listing(id: 'wheat', farmerId: 'farmer-001')
        ..quantity = 10;
      final teff = _listing(id: 'teff', farmerId: 'farmer-001')..quantity = 6;
      final chickpea = _listing(id: 'chickpea', farmerId: 'farmer-001')
        ..quantity = 8;
      loaded([wheat, teff, chickpea]);

      await tester.pumpWidget(
        buildTestWidget(ownerMode: true, orderBloc: orderBloc),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('300 of 1,000 kg requested (3 of 10 quintals)'),
        findsOneWidget,
      );
      // A request the farmer has not answered is not "no requests yet".
      expect(
        find.text('150 of 600 kg requested (1.5 of 6 quintals)'),
        findsOneWidget,
      );
      // Only a completed request: nothing is asked for any more.
      expect(
        find.text('800 kg (8 quintals) · no requests yet'),
        findsOneWidget,
      );
      expect(find.textContaining('ordered'), findsNothing);
      final bars = tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .toList();
      expect(bars[0].value, closeTo(3 / 10, 1e-9));
      expect(bars[1].value, closeTo(1.5 / 6, 1e-9));
      expect(bars[2].value, 0);
    });

    // MyCrops board: "Almaz Bekele · Meki" over "My Crops", and each card
    // says where and when it was listed instead of the farmer's own name.
    testWidgets('My Crops header and card lines', (tester) async {
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'farmer-001',
          tokens: _testTokens,
          role: UserRole.farmer,
          userName: 'Almaz Bekele',
          woreda: 'Meki',
        ),
      );
      loaded([
        _listing(id: 'a', farmerId: 'farmer-001', farmerName: 'Almaz Bekele')
          ..createdAt = DateTime.utc(2026, 1, 26, 9),
      ]);

      await tester.pumpWidget(buildTestWidget(ownerMode: true));
      await tester.pumpAndSettle();

      expect(find.text('My Crops'), findsOneWidget);
      expect(find.text('Almaz Bekele · Meki'), findsOneWidget);
      expect(find.text('Bishoftu · listed Jan 26'), findsOneWidget);
      // The board's "Farmer" pill beside the title.
      expect(find.text('Farmer'), findsOneWidget);
      expect(find.textContaining('Almaz Bekele, Bishoftu'), findsNothing);
    });

    // Buyer · Find crops board: each card says what transport there is
    // this week from the farm to the buyer's wereda.
    testWidgets('buyer cards show the transport this week', (tester) async {
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'buyer-001',
          tokens: _testTokens,
          role: UserRole.buyer,
          woreda: 'Addis Ababa',
        ),
      );
      final tripBloc = MockTripListingBloc();
      final trips = MockTripListingRepository();
      when(() => tripBloc.repository).thenReturn(trips);
      when(() => tripBloc.state).thenReturn(const TripListingInitial());
      when(() => tripBloc.stream).thenAnswer((_) => const Stream.empty());
      final today = DateTime.now().toUtc();
      Trip trip(String id, String from) => Trip()
        ..tripId = id
        ..truckerId = 't1'
        ..fromWoreda = from
        ..toWoreda = 'Addis Ababa'
        ..departureDate = today.add(const Duration(days: 1))
        ..capacity = 50
        ..remainingQuintals = 18
        ..pricePerQuintal = 150
        ..status = TripStatus.open
        ..matchedListings = <String>[]
        ..createdAt = today
        ..updatedAt = today
        ..version = 1;
      when(
        () => trips.getOpenTrips(
          fromWoreda: any(named: 'fromWoreda'),
          toWoreda: any(named: 'toWoreda'),
        ),
      ).thenAnswer(
        (_) async =>
            [trip('m1', 'Meki'), trip('k1', 'Koka'), trip('k2', 'Koka')],
      );
      loaded([
        _listing(id: 'meki')..locationName = 'Meki',
        _listing(id: 'koka')..locationName = 'Koka',
        _listing(id: 'bichena')..locationName = 'Bichena',
      ]);

      await tester.pumpWidget(buildTestWidget(tripBloc: tripBloc));
      await tester.pumpAndSettle();

      // The pill, not the footnote's "Transport is matched for ...".
      expect(find.textContaining(RegExp(r'^Transport ')), findsOneWidget);
      // Page M: the room in kilograms.
      expect(find.textContaining('1,800 kg room'), findsOneWidget);
      expect(find.text('2 trips this week'), findsOneWidget);
      expect(find.text('No trip yet'), findsOneWidget);
    });

    // WC-281: Lite arranges no transport, so its market cards carry no
    // transport pill, as its crop detail and match card carry none.
    testWidgets('Lite: buyer cards have no transport pill', (tester) async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'buyer-001',
          tokens: _testTokens,
          role: UserRole.buyer,
          woreda: 'Addis Ababa',
        ),
      );
      final tripBloc = MockTripListingBloc();
      final trips = MockTripListingRepository();
      when(() => tripBloc.repository).thenReturn(trips);
      when(() => tripBloc.state).thenReturn(const TripListingInitial());
      when(() => tripBloc.stream).thenAnswer((_) => const Stream.empty());
      final today = DateTime.now().toUtc();
      Trip trip(String id, String from) => Trip()
        ..tripId = id
        ..truckerId = 't1'
        ..fromWoreda = from
        ..toWoreda = 'Addis Ababa'
        ..departureDate = today.add(const Duration(days: 1))
        ..capacity = 50
        ..remainingQuintals = 18
        ..pricePerQuintal = 150
        ..status = TripStatus.open
        ..matchedListings = <String>[]
        ..createdAt = today
        ..updatedAt = today
        ..version = 1;
      when(
        () => trips.getOpenTrips(
          fromWoreda: any(named: 'fromWoreda'),
          toWoreda: any(named: 'toWoreda'),
        ),
      ).thenAnswer(
        (_) async =>
            [trip('m1', 'Meki'), trip('k1', 'Koka'), trip('k2', 'Koka')],
      );
      loaded([
        _listing(id: 'meki')..locationName = 'Meki',
        _listing(id: 'koka')..locationName = 'Koka',
        _listing(id: 'bichena')..locationName = 'Bichena',
      ]);

      await tester.pumpWidget(buildTestWidget(tripBloc: tripBloc));
      await tester.pumpAndSettle();

      // No trip is read for the Lite market.
      verifyNever(
        () => trips.getOpenTrips(
          fromWoreda: any(named: 'fromWoreda'),
          toWoreda: any(named: 'toWoreda'),
        ),
      );
      // Every farmer's listing is still there.
      expect(find.byType(ListingCard), findsNWidgets(3));
      expect(find.textContaining(RegExp(r'^Transport ')), findsNothing);
      expect(find.textContaining('kg room'), findsNothing);
      expect(find.text('2 trips this week'), findsNothing);
      expect(find.text('No trip yet'), findsNothing);
      for (final card
          in tester.widgetList<ListingCard>(find.byType(ListingCard))) {
        expect(card.detail, isNull);
        expect(card.detailHighlighted, isFalse);
      }
    });

    // WC-281: the Lite market is sorted by nearness to the buyer's place,
    // newest first among equally near ones, and says so. No transport.
    group('Lite market order', () {
      const points = {
        'addis ababa': (9.0, 38.75),
        'bishoftu': (8.75, 38.98),
        'meki': (8.15, 38.82),
        'hawassa': (7.05, 38.48),
      };
      Future<WoredaLocator> locator() async => (String woreda) {
            final at = points[woreda.trim().toLowerCase()];
            return at == null
                ? null
                : (LatLng()
                  ..latitude = at.$1
                  ..longitude = at.$2);
          };

      void buyerAt(String? woreda) => when(() => authBloc.state).thenReturn(
            AuthAuthenticated(
              userId: 'buyer-001',
              tokens: _testTokens,
              role: UserRole.buyer,
              woreda: woreda,
            ),
          );

      List<CropListing> market() => [
            _listing(id: 'hawassa')
              ..locationName = 'Hawassa'
              ..createdAt = DateTime.utc(2026, 12, 5),
            _listing(id: 'nowhere')
              ..locationName = 'Somewhere unknown'
              ..createdAt = DateTime.utc(2026, 12, 6),
            _listing(id: 'meki-old')
              ..locationName = 'Meki'
              ..createdAt = DateTime.utc(2026, 12, 3),
            _listing(id: 'bishoftu')
              ..locationName = 'Bishoftu'
              ..createdAt = DateTime.utc(2026, 12, 2),
            _listing(id: 'meki-new')
              ..locationName = 'Meki'
              ..createdAt = DateTime.utc(2026, 12, 4),
          ];

      List<String> shownPlaces(WidgetTester tester) => [
            for (final card
                in tester.widgetList<ListingCard>(find.byType(ListingCard)))
              card.location,
          ];

      testWidgets('with a place: nearest first, then newest, none lost',
          (tester) async {
        Environment.debugLiteOverride = true;
        addTearDown(() => Environment.debugLiteOverride = null);
        tester.view.physicalSize = const Size(1200, 6000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        buyerAt('Addis Ababa');
        loaded(market());

        await tester.pumpWidget(buildTestWidget(woredaLocator: locator));
        await tester.pumpAndSettle();

        expect(shownPlaces(tester), [
          'Bishoftu',
          'Meki',
          'Meki',
          'Hawassa',
          'Somewhere unknown',
        ]);
        expect(
          find.text("Every farmer's listing, nearest to Addis Ababa first."),
          findsOneWidget,
        );
        expect(find.textContaining('transport'), findsNothing);
        expect(find.textContaining('best match'), findsNothing);
      });

      for (final woreda in [null, 'A place nobody mapped']) {
        testWidgets('place ${woreda ?? 'not set'}: newest first',
            (tester) async {
          Environment.debugLiteOverride = true;
          addTearDown(() => Environment.debugLiteOverride = null);
          tester.view.physicalSize = const Size(1200, 6000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          buyerAt(woreda);
          loaded(market());

          await tester.pumpWidget(buildTestWidget(woredaLocator: locator));
          await tester.pumpAndSettle();

          expect(shownPlaces(tester), [
            'Somewhere unknown',
            'Hawassa',
            'Meki',
            'Meki',
            'Bishoftu',
          ]);
          expect(
            find.text("Every farmer's listing, newest first."),
            findsOneWidget,
          );
          expect(find.textContaining('transport'), findsNothing);
        });
      }

      testWidgets('the footnote is translated', (tester) async {
        Environment.debugLiteOverride = true;
        addTearDown(() => Environment.debugLiteOverride = null);
        buyerAt('Addis Ababa');
        loaded([_listing(id: 'a')]);

        await tester.pumpWidget(
          buildTestWidget(
            woredaLocator: locator,
            locale: const Locale('am'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'የሁሉም ገበሬዎች ዝርዝር፣ ለAddis Ababa ቅርብ የሆነው በመጀመሪያ።',
          ),
          findsOneWidget,
        );
      });

      testWidgets('the full app keeps its transport footnote', (tester) async {
        tester.view.physicalSize = const Size(1200, 6000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        buyerAt('Addis Ababa');
        loaded(market());

        await tester.pumpWidget(buildTestWidget(woredaLocator: locator));
        await tester.pumpAndSettle();

        expect(
          find.text(
            "Every farmer's listing, sorted by the best match for "
            'Addis Ababa.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('nearest to'), findsNothing);
      });
    });

    // Market board: "Every farmer's listing, sorted by the best match for
    // Merkato."
    testWidgets('buyer listings sort by the best transport match, none lost',
        (tester) async {
      // Tall enough for the four cards and the footnote under them.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'buyer-001',
          tokens: _testTokens,
          role: UserRole.buyer,
          woreda: 'Addis Ababa',
        ),
      );
      final tripBloc = MockTripListingBloc();
      final trips = MockTripListingRepository();
      when(() => tripBloc.repository).thenReturn(trips);
      when(() => tripBloc.state).thenReturn(const TripListingInitial());
      when(() => tripBloc.stream).thenAnswer((_) => const Stream.empty());
      final today = DateTime.now().toUtc();
      Trip trip(String id, String from, {int inDays = 1}) => Trip()
        ..tripId = id
        ..truckerId = 't1'
        ..fromWoreda = from
        ..toWoreda = 'Addis Ababa'
        ..departureDate = today.add(Duration(days: inDays))
        ..capacity = 50
        ..remainingQuintals = 18
        ..pricePerQuintal = 150
        ..status = TripStatus.open
        ..matchedListings = <String>[]
        ..createdAt = today
        ..updatedAt = today
        ..version = 1;
      when(
        () => trips.getOpenTrips(
          fromWoreda: any(named: 'fromWoreda'),
          toWoreda: any(named: 'toWoreda'),
        ),
      ).thenAnswer(
        // Meki: this week. Bichena: a later trip. Koka: none.
        (_) async => [trip('m1', 'Meki'), trip('b1', 'Bichena', inDays: 12)],
      );
      loaded([
        _listing(id: 'koka-1', farmerName: 'Kebede')..locationName = 'Koka',
        _listing(id: 'bichena', farmerName: 'Tolosa')..locationName = 'Bichena',
        _listing(id: 'koka-2', farmerName: 'Hawi')..locationName = 'Koka',
        _listing(id: 'meki', farmerName: 'Almaz')..locationName = 'Meki',
      ]);

      await tester.pumpWidget(buildTestWidget(tripBloc: tripBloc));
      await tester.pumpAndSettle();

      // Every listing stays (the buyer sees them all); the best transport
      // first, and the two Koka ones keep their order.
      expect(find.byType(ListingCard), findsNWidgets(4));
      final tops = [
        'Almaz, Meki',
        'Tolosa, Bichena',
        'Kebede, Koka',
        'Hawi, Koka',
      ].map((text) => tester.getTopLeft(find.text(text)).dy).toList();
      expect(tops, orderedEquals([...tops]..sort()));
      expect(
        find.text(
          "Every farmer's listing, sorted by the best match for Addis Ababa.",
        ),
        findsOneWidget,
      );
    });

    // FUP-226 and FUP-227: the pill agrees with the crop detail's
    // suggestions, a neighbouring woreda included.
    group('a trip from a neighbouring woreda', () {
      Future<void> pumpBoard(
        WidgetTester tester, {
        required String tripFrom,
        String? cropWoreda,
        List<CropListing>? listings,
        WoredaLocatorLoader? woredaLocator,
      }) async {
        when(() => authBloc.state).thenReturn(
          const AuthAuthenticated(
            userId: 'buyer-001',
            tokens: _testTokens,
            role: UserRole.buyer,
            woreda: 'Addis Ababa',
          ),
        );
        final tripBloc = MockTripListingBloc();
        final trips = MockTripListingRepository();
        when(() => tripBloc.repository).thenReturn(trips);
        when(() => tripBloc.state).thenReturn(const TripListingInitial());
        when(() => tripBloc.stream).thenAnswer((_) => const Stream.empty());
        final today = DateTime.now().toUtc();
        when(
          () => trips.getOpenTrips(
            fromWoreda: any(named: 'fromWoreda'),
            toWoreda: any(named: 'toWoreda'),
          ),
        ).thenAnswer(
          (_) async => [
            Trip()
              ..tripId = 'near'
              ..truckerId = 't1'
              ..fromWoreda = tripFrom
              ..toWoreda = 'Addis Ababa'
              ..departureDate = today.add(const Duration(days: 1))
              ..capacity = 50
              ..remainingQuintals = 18
              ..pricePerQuintal = 150
              ..status = TripStatus.open
              ..matchedListings = <String>[]
              ..createdAt = today
              ..updatedAt = today
              ..version = 1,
          ],
        );
        loaded(listings ?? [_listing(id: 'crop')..locationName = cropWoreda!]);

        await tester.pumpWidget(
          buildTestWidget(tripBloc: tripBloc, woredaLocator: woredaLocator),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('Shashemene, 22 km from a Hawassa crop, is on the pill',
          (tester) async {
        await pumpBoard(tester, cropWoreda: 'Hawassa', tripFrom: 'Shashemene');

        expect(find.textContaining(RegExp(r'^Transport ')), findsOneWidget);
        expect(find.text('No trip yet'), findsNothing);
      });

      testWidgets('a rural woreda the place list knows is on the pill',
          (tester) async {
        // Dila and Chiko are 18.6 km apart and not in the centroid table.
        PlaceRepository.instance.loadFromStringForTest('''[
          {"id": "gn-dila", "en": "Dila", "lat": 6.4167, "lng": 38.3167},
          {"id": "gn-chiko", "en": "Chiko", "lat": 6.5833, "lng": 38.3333}
        ]''');

        await pumpBoard(tester, cropWoreda: 'Chiko', tripFrom: 'Dila');

        expect(find.textContaining(RegExp(r'^Transport ')), findsOneWidget);
        expect(find.text('No trip yet'), findsNothing);
      });

      testWidgets('without the place list that rural trip is not',
          (tester) async {
        await pumpBoard(tester, cropWoreda: 'Chiko', tripFrom: 'Dila');

        expect(find.text('No trip yet'), findsOneWidget);
      });

      testWidgets('the pills and the order paint once, after the place list',
          (tester) async {
        final places = PlaceRepository()..loadFromStringForTest('''[
          {"id": "gn-dila", "en": "Dila", "lat": 6.4167, "lng": 38.3167},
          {"id": "gn-chiko", "en": "Chiko", "lat": 6.5833, "lng": 38.3333}
        ]''');
        final located = Completer<WoredaLocator>();
        var loads = 0;
        await pumpBoard(
          tester,
          tripFrom: 'Dila',
          listings: [
            _listing(id: 'koka', farmerName: 'Kebede')..locationName = 'Koka',
            _listing(id: 'chiko', farmerName: 'Almaz')..locationName = 'Chiko',
          ],
          woredaLocator: () {
            loads++;
            return located.future;
          },
        );
        double top(String text) => tester.getTopLeft(find.text(text)).dy;
        String board() => [
              'pills ${find.textContaining(RegExp(r'^Transport ')).evaluate().length}',
              'no trip ${find.text('No trip yet').evaluate().length}',
              if (top('Almaz, Chiko') < top('Kebede, Koka'))
                'Chiko first'
              else
                'Koka first',
            ].join(', ');

        // The trips are read, the place list not yet: no line and the
        // server's order. Then one change, straight to the final board: no
        // "No trip yet" on Chiko that turns, no card that moves twice.
        expect(loads, 1);
        final painted = [board()];
        located.complete(placeListLocator(places));
        for (var frame = 0; frame < 4; frame++) {
          await tester.pump();
          if (board() != painted.last) painted.add(board());
        }
        await tester.pumpAndSettle();
        if (board() != painted.last) painted.add(board());

        expect(painted, [
          'pills 0, no trip 0, Koka first',
          'pills 1, no trip 1, Chiko first', // Koka has no trip
        ]);
        expect(loads, 1);
      });
    });

    testWidgets('a buyer without a place reads the transport match footnote',
        (tester) async {
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'buyer-001',
          tokens: _testTokens,
          role: UserRole.buyer,
        ),
      );
      loaded([_listing()]);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(
        find.text(
          "Every farmer's listing, sorted by the best transport match.",
        ),
        findsOneWidget,
      );
    });

    testWidgets('a farmer reads no trips for the cards', (tester) async {
      final tripBloc = MockTripListingBloc();
      final trips = MockTripListingRepository();
      when(() => tripBloc.repository).thenReturn(trips);
      when(() => tripBloc.state).thenReturn(const TripListingInitial());
      when(() => tripBloc.stream).thenAnswer((_) => const Stream.empty());
      loaded([_listing()]);

      await tester.pumpWidget(buildTestWidget(tripBloc: tripBloc));
      await tester.pumpAndSettle();

      verifyNever(
        () => trips.getOpenTrips(
          fromWoreda: any(named: 'fromWoreda'),
          toWoreda: any(named: 'toWoreda'),
        ),
      );
      expect(find.text('No trip yet'), findsNothing);
    });

    testWidgets('buyer browse has no My Crops privacy note', (tester) async {
      loaded([_listing()]);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text(privacyNote), findsNothing);
    });

    testWidgets('hides the rating when the seller has none', (tester) async {
      loaded([_listing()]);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.star), findsNothing);
      expect(find.text('Escrow'), findsNothing);
      expect(find.text('Abebe'), findsNothing);
      expect(find.textContaining('Abebe'), findsOneWidget);
    });

    testWidgets('fetches each seller aggregate once for the whole list',
        (tester) async {
      loaded([
        _listing(id: 'l1'),
        _listing(id: 'l2'),
        _listing(id: 'l3', farmerId: 'farmer-2', farmerName: 'Kebede'),
      ]);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      verify(() => ratingRepo.getRatingSummary('farmer-1')).called(1);
      verify(() => ratingRepo.getRatingSummary('farmer-2')).called(1);
    });

    // SIM-33: a card showed the farmer's raw id as the seller and "105" as
    // the place.
    testWidgets('an unnamed seller reads Farmer, never the id or a junk place',
        (tester) async {
      const id = '3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b';
      loaded([
        _listing(farmerId: id, farmerName: '')..locationName = '105',
        _listing(id: 'l2', farmerId: 'farmer-2', farmerName: id),
      ]);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.textContaining(id), findsNothing);
      expect(find.textContaining('105'), findsNothing);
      // The first card has no place left; the second keeps Bishoftu.
      expect(find.text('Farmer'), findsOneWidget);
      expect(find.text('Farmer, Bishoftu'), findsOneWidget);
    });
  });

  group('BrowseListingsScreen load errors (SIM-23)', () {
    Future<AppLocalizations> pumpError(
      WidgetTester tester,
      AppErrorCode code,
    ) async {
      final state = CropListingError(message: 'x', code: code);
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      return AppLocalizations.delegate.load(const Locale('en'));
    }

    testWidgets('a 403 says no permission, not waiting for network',
        (tester) async {
      final l10n = await pumpError(tester, AppErrorCode.forbidden);
      expect(find.text(l10n.errorNoPermission), findsOneWidget);
      expect(find.text(l10n.dataWillSyncWhenOnline), findsNothing);
    });

    testWidgets('a connectivity failure keeps the offline copy',
        (tester) async {
      final l10n = await pumpError(tester, AppErrorCode.network);
      expect(find.text(l10n.dataWillSyncWhenOnline), findsOneWidget);
    });

    testWidgets('a TLS failure names the secure connection', (tester) async {
      final l10n = await pumpError(tester, AppErrorCode.secureConnection);
      expect(find.text(l10n.errorSecureConnectionFailed), findsOneWidget);
      expect(find.text(l10n.dataWillSyncWhenOnline), findsNothing);
    });
  });

  group('BrowseListingsScreen crop names (SIM-22)', () {
    testWidgets('card title is the localized crop name, not the stored key',
        (tester) async {
      final state = CropListingsLoaded(listings: [_listing()]);
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // MarketM board: "Teff · 1,000 kg left" with "(10 quintals)" after.
      expect(
        find.descendant(
          of: find.byType(ListingCard),
          matching: find.text('Teff · 1,000 kg left (10\u00A0quintals)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ListingCard),
          matching: find.textContaining('teff'),
        ),
        findsNothing,
      );
    });

    testWidgets('Amharic shows the Amharic crop name on the card',
        (tester) async {
      final state = CropListingsLoaded(listings: [_listing()]);
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));
      final am = await AppLocalizations.delegate.load(const Locale('am'));

      await tester.pumpWidget(buildTestWidget(locale: const Locale('am')));
      await tester.pumpAndSettle();

      final inCard = find.byType(ListingCard);
      expect(
        find.descendant(
          of: inCard,
          matching: find.textContaining(am.cropTypeTeff),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inCard, matching: find.textContaining('teff')),
        findsNothing,
      );
      expect(
        find.descendant(of: inCard, matching: find.textContaining('Teff')),
        findsNothing,
      );
    });
  });

  group('BrowseListingsScreen showHeader: false', () {
    setUp(() {
      when(() => cropListingBloc.state).thenReturn(
        const CropListingsLoaded(listings: []),
      );
      when(() => cropListingBloc.stream).thenAnswer(
        (_) => Stream.value(const CropListingsLoaded(listings: [])),
      );
    });

    testWidgets('hides the page header when showHeader is false',
        (tester) async {
      await tester.pumpWidget(
        buildTestWidget(showHeader: false, embedded: true),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FwPageHeader), findsNothing);
    });

    testWidgets('shows compact search bar when showHeader is false',
        (tester) async {
      await tester.pumpWidget(
        buildTestWidget(showHeader: false, embedded: true),
      );
      await tester.pumpAndSettle();

      // The compact search bar renders a TextField with the search hint.
      expect(find.byType(TextField), findsWidgets);
      expect(find.text('Search crops, farmers...'), findsOneWidget);
    });

    testWidgets('shows the page header by default (showHeader: true)',
        (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.byType(FwPageHeader), findsOneWidget);
      // The search box waits behind the header's button (Market board).
      expect(find.text('Search crops, farmers...'), findsNothing);
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      expect(find.text('Search crops, farmers...'), findsOneWidget);
    });

    testWidgets(
        'does not show compact search bar in ownerMode when showHeader is false',
        (tester) async {
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'farmer-001',
          tokens: _testTokens,
          role: UserRole.farmer,
        ),
      );

      await tester.pumpWidget(
        buildTestWidget(showHeader: false, ownerMode: true, embedded: true),
      );
      await tester.pumpAndSettle();

      // No header and no compact bar in ownerMode
      expect(find.byType(FwPageHeader), findsNothing);
      expect(find.text('Search crops, farmers...'), findsNothing);
    });
  });

  group('BrowseListingsScreen search (SIM-51)', () {
    late AppLocalizations l10n;

    setUp(() async {
      l10n = await AppLocalizations.delegate.load(const Locale('en'));
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'buyer-001',
          tokens: _testTokens,
          role: UserRole.buyer,
        ),
      );
    });

    void emptyLoaded() {
      const state = CropListingsLoaded(listings: []);
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));
    }

    /// Opens the search box and price range behind the header's button.
    Future<void> openFilters(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.search).first);
      await tester.pumpAndSettle();
    }

    /// Types into the search box and lets the 300 ms debounce fire.
    Future<void> search(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.pump(const Duration(milliseconds: 350));
    }

    testWidgets('the header search box sends the text as searchQuery',
        (tester) async {
      emptyLoaded();
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await openFilters(tester);

      await search(tester, 'Abebe');

      verify(
        () =>
            cropListingBloc.add(const LoadActiveListings(searchQuery: 'Abebe')),
      ).called(1);
    });

    testWidgets('the compact search box sends the text as searchQuery',
        (tester) async {
      emptyLoaded();
      await tester.pumpWidget(
        buildTestWidget(showHeader: false, embedded: true),
      );
      await tester.pumpAndSettle();

      await search(tester, 'teff');

      verify(
        () =>
            cropListingBloc.add(const LoadActiveListings(searchQuery: 'teff')),
      ).called(1);
    });

    testWidgets('a search with no hits says so, not that we are offline',
        (tester) async {
      emptyLoaded();
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await openFilters(tester);

      await search(tester, 'Abebe');
      await tester.pumpAndSettle();

      expect(find.text(l10n.noListingsMatchFilters), findsOneWidget);
      expect(find.text(l10n.noListingsMatchFiltersHint), findsOneWidget);
      expect(find.text(l10n.clearFilters), findsOneWidget);
      expect(find.text(l10n.dataWillSyncWhenOnline), findsNothing);
      expect(find.text(l10n.noCropListings), findsNothing);
    });

    testWidgets('Clear filters empties the box and reloads everything',
        (tester) async {
      emptyLoaded();
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await openFilters(tester);
      await search(tester, 'Abebe');
      await tester.pumpAndSettle();
      clearInteractions(cropListingBloc);

      await tester.tap(find.text(l10n.clearFilters));
      await tester.pumpAndSettle();

      final box = tester.widget<TextField>(find.byType(TextField).first);
      expect(box.controller!.text, isEmpty);
      verify(() => cropListingBloc.add(const LoadActiveListings())).called(1);
      expect(find.text(l10n.noCropListings), findsOneWidget);
      expect(find.text(l10n.clearFilters), findsNothing);
    });

    testWidgets('an empty list with no filter keeps the original empty state',
        (tester) async {
      emptyLoaded();
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text(l10n.noCropListings), findsOneWidget);
      expect(find.text(l10n.noListingsMatchFilters), findsNothing);
      expect(find.text(l10n.clearFilters), findsNothing);
    });

    // MyCrops board: the farmer filters their own listings with the
    // Active / Reserved / Sold / Drafts switch, with counts, on the phone
    // (no reload).
    testWidgets('owner mode: the status switch counts and filters the listings',
        (tester) async {
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'farmer-001',
          tokens: _testTokens,
          role: UserRole.farmer,
        ),
      );
      final active = _listing(id: 'a', farmerId: 'farmer-001');
      final reserved = _listing(id: 'r', farmerId: 'farmer-001')
        ..cropType = 'wheat'
        ..status = ListingStatus.reserved;
      final state = CropListingsLoaded(listings: [active, reserved]);
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));

      await tester.pumpWidget(buildTestWidget(ownerMode: true));
      await tester.pumpAndSettle();

      expect(find.byType(FwSegmented<ListingStatus>), findsOneWidget);
      expect(find.text('Active · 1'), findsOneWidget);
      expect(find.text('Reserved · 1'), findsOneWidget);
      expect(find.text('Sold'), findsOneWidget);
      expect(find.text('Drafts'), findsOneWidget);
      expect(find.text('Expired'), findsNothing);
      // Active is the first segment: only the active listing shows, and no
      // crop chips in My Crops.
      expect(find.text('Teff'), findsOneWidget); // the card title only
      expect(find.text('Wheat'), findsNothing);

      await tester.tap(find.text('Reserved · 1'));
      await tester.pumpAndSettle();
      expect(find.text('Wheat'), findsOneWidget);
      expect(find.text('Teff'), findsNothing);
      verifyNever(
        () => cropListingBloc.add(any(that: isA<FilterCropListings>())),
      );

      await tester.tap(find.text('Sold'));
      await tester.pumpAndSettle();
      // BUG-39: an empty tab is a plain empty state. Nobody searched, so
      // nothing says "no listings match your search".
      expect(find.text(l10n.myCropsSegmentEmpty), findsOneWidget);
      expect(find.text(l10n.myCropsSegmentEmptyHint), findsOneWidget);
      expect(find.text(l10n.noListingsMatchFilters), findsNothing);
      expect(find.byIcon(Icons.search_off), findsNothing);
      expect(find.text(l10n.clearFilters), findsNothing);

      await tester.tap(find.text('Active · 1'));
      await tester.pumpAndSettle();
      expect(find.text('Teff'), findsOneWidget);
    });

    testWidgets('Retry keeps the visible search', (tester) async {
      const state = CropListingError(message: 'x', code: AppErrorCode.network);
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();
      await openFilters(tester);
      await search(tester, 'abebe');
      clearInteractions(cropListingBloc);

      await tester.tap(find.text(l10n.retry));
      await tester.pump();

      verify(
        () =>
            cropListingBloc.add(const LoadActiveListings(searchQuery: 'abebe')),
      ).called(1);
    });
  });

  // FUP-608: the list bloc is app-wide. Right after an admin changed a buyer
  // to a farmer it still holds the buyer's list of every farmer's crops until
  // My Crops' own load lands (here it never does): My Crops must show only
  // the farmer's own, never another farmer's (role visibility).
  group('My Crops right after a buyer became a farmer', () {
    void stale(List<CropListing> listings) {
      final state = CropListingsLoaded(listings: listings);
      when(() => cropListingBloc.state).thenReturn(state);
      when(() => cropListingBloc.stream).thenAnswer((_) => Stream.value(state));
    }

    testWidgets("shows only the farmer's own listing, from the first frame",
        (tester) async {
      stale([
        _listing(id: 'other-a', farmerId: 'farmer-a', farmerName: 'Kebede'),
        _own(id: 'mine'),
        _listing(id: 'other-b', farmerId: 'farmer-b', farmerName: 'Tigist'),
      ]);

      await tester.pumpWidget(buildTestWidget(ownerMode: true, embedded: true));
      expect(find.byType(OwnListingCard), findsOneWidget);
      expect(find.byType(ListingCard), findsNothing);

      await tester.pumpAndSettle();
      expect(find.byType(OwnListingCard), findsOneWidget);
      expect(find.text('Kebede'), findsNothing);
      expect(find.text('Tigist'), findsNothing);
    });

    testWidgets("only other farmers' listings: the empty board, no card",
        (tester) async {
      stale([
        _listing(id: 'other-a', farmerId: 'farmer-a'),
        _listing(id: 'other-b', farmerId: 'farmer-b'),
      ]);

      await tester.pumpWidget(buildTestWidget(ownerMode: true, embedded: true));
      await tester.pumpAndSettle();

      expect(find.byType(OwnListingCard), findsNothing);
      expect(find.byKey(const Key('my_crops_empty')), findsOneWidget);
    });

    testWidgets("the buyer's market still shows every farmer's listing",
        (tester) async {
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'buyer-001',
          tokens: _testTokens,
          role: UserRole.buyer,
        ),
      );
      stale([
        _listing(id: 'other-a', farmerId: 'farmer-a'),
        _listing(id: 'other-b', farmerId: 'farmer-b'),
      ]);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.byType(ListingCard), findsNWidgets(2));
    });
  });

  // The quintals beside the kilograms keep two decimals and the singular:
  // 125 kg is "1.25 quintals" (never "1.3"), 4 kg "0.04" (never "0.0").
  group('OwnListingCard: the quintals after the kilograms', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required double free,
      double ordered = 0,
    }) =>
        tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: OwnListingCard(
                key: ValueKey('$free/$ordered'),
                crop: 'Teff',
                subtitle: 'Meki',
                price: '42',
                priceUnit: 'ETB/kg',
                status: 'Active',
                freeQuintals: free,
                orderedQuintals: ordered,
              ),
            ),
          ),
        );

    testWidgets('free stock', (tester) async {
      await pumpCard(tester, free: 1.25);
      expect(
        find.text('125 kg (1.25 quintals) · no orders yet'),
        findsOneWidget,
      );
      await pumpCard(tester, free: 0.04);
      expect(
        find.text('4 kg (0.04 quintals) · no orders yet'),
        findsOneWidget,
      );
      await pumpCard(tester, free: 1);
      expect(find.text('100 kg (1 quintal) · no orders yet'), findsOneWidget);
    });

    testWidgets('ordered of total', (tester) async {
      await pumpCard(tester, free: 48.75, ordered: 1.25);
      expect(
        find.text('125 of 5,000 kg ordered (1.25 of 50 quintals)'),
        findsOneWidget,
      );
    });

    testWidgets('Lite says requested, not ordered', (tester) async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      await pumpCard(tester, free: 20, ordered: 5);
      // A request takes nothing off the listing: the total is the listing.
      expect(
        find.text('500 of 2,000 kg requested (5 of 20 quintals)'),
        findsOneWidget,
      );
      expect(find.textContaining('ordered'), findsNothing);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(5 / 20, 1e-9));
    });

    testWidgets('Lite: 300 kg asked of a 1,000 kg listing', (tester) async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      await pumpCard(tester, free: 10, ordered: 3);
      expect(
        find.text('300 of 1,000 kg requested (3 of 10 quintals)'),
        findsOneWidget,
      );
    });

    testWidgets('Lite: more asked for than listed fills the bar, no more',
        (tester) async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      await pumpCard(tester, free: 10, ordered: 13);
      expect(
        find.text('1,300 of 1,000 kg requested (13 of 10 quintals)'),
        findsOneWidget,
      );
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 1);
    });

    testWidgets('Lite: no request yet', (tester) async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      await pumpCard(tester, free: 10);
      expect(
        find.text('1,000 kg (10 quintals) · no requests yet'),
        findsOneWidget,
      );
    });
  });
}
