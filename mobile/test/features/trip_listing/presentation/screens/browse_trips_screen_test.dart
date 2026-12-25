import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_event.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/browse_trips_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/features/trip_listing/presentation/widgets/trip_card.dart';
import 'package:wereda_connect/shared/layout/breakpoints.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/fieldway.dart';
import 'package:wereda_connect/shared/widgets/place_selector.dart';

class MockAuthBloc extends Mock implements AuthBloc {}

class MockTripListingBloc extends Mock implements TripListingBloc {}

class FakeAuthEvent extends Fake implements AuthEvent {}

class FakeAuthState extends Fake implements AuthState {}

class FakeTripListingEvent extends Fake implements TripListingEvent {}

class FakeTripListingState extends Fake implements TripListingState {}

const _testTokens = AuthTokens(
  accessToken: 'fake-access-token',
  refreshToken: 'fake-refresh-token',
  idToken: 'fake-id-token',
);

void main() {
  late MockAuthBloc authBloc;
  late MockTripListingBloc tripListingBloc;

  setUpAll(() {
    registerFallbackValue(FakeAuthEvent());
    registerFallbackValue(FakeAuthState());
    registerFallbackValue(FakeTripListingEvent());
    registerFallbackValue(FakeTripListingState());
  });

  setUp(() {
    authBloc = MockAuthBloc();
    tripListingBloc = MockTripListingBloc();

    when(() => authBloc.state).thenReturn(
      const AuthAuthenticated(
        userId: 'trucker-001',
        tokens: _testTokens,
        role: UserRole.trucker,
      ),
    );
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
  });

  Widget buildTestWidget() {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>.value(value: authBloc),
        BlocProvider<TripListingBloc>.value(value: tripListingBloc),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: BrowseTripsScreen()),
      ),
    );
  }

  group('BrowseTripsScreen', () {
    testWidgets('shows empty state when no trips', (tester) async {
      when(() => tripListingBloc.state).thenReturn(
        const TripsLoaded(trips: []),
      );
      when(() => tripListingBloc.stream).thenAnswer(
        (_) => Stream.value(const TripsLoaded(trips: [])),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('No trips found'), findsOneWidget);
    });

    testWidgets('shows loading indicator', (tester) async {
      when(() => tripListingBloc.state).thenReturn(const TripListingLoading());
      when(() => tripListingBloc.stream).thenAnswer(
        (_) => Stream.value(const TripListingLoading()),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows trip card when trips loaded', (tester) async {
      final trip = Trip()
        ..tripId = 'trip-001'
        ..truckerId = 'trucker-001'
        ..fromWoreda = 'Bishoftu'
        ..toWoreda = 'Addis Ababa'
        // Ahead, so it reads Open (a passed day reads Date passed, L-7).
        ..departureDate = DateTime.now().add(const Duration(days: 2))
        ..capacity = 150.0
        ..pricePerQuintal = 120.0
        ..status = TripStatus.open
        ..matchedListings = []
        ..createdAt = DateTime(2026, 2, 16)
        ..updatedAt = DateTime(2026, 2, 16)
        ..version = 1;

      when(() => tripListingBloc.state).thenReturn(
        TripsLoaded(trips: [trip]),
      );
      when(() => tripListingBloc.stream).thenAnswer(
        (_) => Stream.value(TripsLoaded(trips: [trip])),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Route should be displayed
      expect(find.textContaining('Bishoftu'), findsOneWidget);
      expect(find.textContaining('Addis Ababa'), findsOneWidget);
      // Status badge
      expect(find.text('Open'), findsOneWidget);

      // LT-01: the list ends clear of the floating create button.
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

    testWidgets('shows filter fields', (tester) async {
      when(() => tripListingBloc.state).thenReturn(
        const TripsLoaded(trips: []),
      );
      when(() => tripListingBloc.stream).thenAnswer(
        (_) => Stream.value(const TripsLoaded(trips: [])),
      );

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // From/To filters are place-autocomplete pickers (with a square
      // search button beside them, the boards' action square).
      expect(find.byType(PlaceSelector), findsNWidgets(2));
      expect(
        find.widgetWithIcon(FwSquareButton, Icons.search),
        findsOneWidget,
      );
    });

    Trip openTrip(String id, String from, {int inDays = 2}) => Trip()
      ..tripId = id
      ..truckerId = 'trucker-$id'
      ..truckerName = 'Trucker $id'
      ..truckerPhone = '+251900100002'
      ..fromWoreda = from
      ..toWoreda = 'Addis Ababa'
      ..departureDate = DateTime.now().add(Duration(days: inDays))
      ..capacity = 150.0
      ..pricePerQuintal = 120.0
      ..status = TripStatus.open
      ..matchedListings = []
      ..createdAt = DateTime(2026, 2, 16)
      ..updatedAt = DateTime(2026, 2, 16)
      ..version = 1;

    /// A trip of the signed-in trucker (`trucker-001`): My Trips shows only
    /// the trucker's own (FUP-608).
    Trip ownTrip(String id, String from, {int inDays = 2}) =>
        openTrip(id, from, inDays: inDays)..truckerId = 'trucker-001';

    testWidgets('trucker: My Trips header, own trips, Cancel Trip asks first',
        (tester) async {
      final trips = [
        ownTrip('t1', 'Meki'),
        ownTrip('t2', 'Ziway', inDays: 3),
      ];
      when(() => tripListingBloc.state).thenReturn(TripsLoaded(trips: trips));
      when(() => tripListingBloc.stream)
          .thenAnswer((_) => Stream.value(TripsLoaded(trips: trips)));

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('My Trips'), findsOneWidget);
      verify(
        () => tripListingBloc.add(const LoadTrips(truckerId: 'trucker-001')),
      ).called(1);
      expect(find.text('Cancel Trip'), findsNWidgets(2));
      // Their own trips: no name on every card (SIM-33).
      expect(find.textContaining('Trucker: '), findsNothing);

      await tester.tap(find.text('Cancel Trip').first);
      await tester.pumpAndSettle();
      // The confirmation names the trip action and offers to keep it.
      expect(find.text('Keep trip'), findsOneWidget);
      verifyNever(() => tripListingBloc.add(any(that: isA<CancelTrip>())));

      await tester.tap(find.widgetWithText(TextButton, 'Cancel Trip'));
      await tester.pumpAndSettle();
      final sent = verify(
        () => tripListingBloc.add(captureAny(that: isA<CancelTrip>())),
      ).captured.single as CancelTrip;
      expect(sent.tripId, 't1');
      expect(sent.truckerId, 'trucker-001');
    });

    // Design canvas page M: the My Crops language on My Trips.
    testWidgets(
        'trucker: the status pills narrow the list, the first card '
        'leads', (tester) async {
      tester.view.physicalSize = const Size(500, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final trips = [
        ownTrip('t1', 'Meki'),
        ownTrip('t2', 'Ziway', inDays: 3),
        ownTrip('t3', 'Adama')..status = TripStatus.inTransit,
        ownTrip('t4', 'Mojo')..status = TripStatus.delivered,
      ];
      when(() => tripListingBloc.state).thenReturn(TripsLoaded(trips: trips));
      when(() => tripListingBloc.stream)
          .thenAnswer((_) => Stream.value(TripsLoaded(trips: trips)));

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('my_trips_status_switch')), findsOneWidget);
      expect(find.text('Open · 2'), findsOneWidget);
      expect(find.text('In Transit · 1'), findsOneWidget);
      // All by default: nothing the trucker had on the list is hidden.
      expect(find.byType(TripCard), findsNWidgets(4));
      final cards = tester.widgetList<TripCard>(find.byType(TripCard)).toList();
      expect(cards.first.lead, isTrue);
      expect(cards.skip(1).every((c) => !c.lead), isTrue);

      await tester.tap(find.text('In Transit · 1'));
      await tester.pumpAndSettle();
      expect(find.byType(TripCard), findsOneWidget);
      expect(find.text('Adama → Addis Ababa'), findsOneWidget);

      await tester.tap(find.text('Open · 2'));
      await tester.pumpAndSettle();
      expect(find.byType(TripCard), findsNWidgets(2));
      // The pills only narrow the view: nothing new is asked of the bloc.
      verifyNever(
        () => tripListingBloc.add(any(that: isA<FilterTrips>())),
      );
    });

    // WC-281: a Lite trip is never booked, on the road or delivered.
    testWidgets('Lite trucker: the pills are All, Open and Closed',
        (tester) async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      tester.view.physicalSize = const Size(500, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final trips = [
        ownTrip('t1', 'Meki'),
        ownTrip('t2', 'Ziway', inDays: 3),
        ownTrip('t3', 'Adama')..status = TripStatus.inTransit,
        ownTrip('t4', 'Mojo')..status = TripStatus.cancelled,
      ];
      when(() => tripListingBloc.state).thenReturn(TripsLoaded(trips: trips));
      when(() => tripListingBloc.stream)
          .thenAnswer((_) => Stream.value(TripsLoaded(trips: trips)));

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Open · 2'), findsOneWidget);
      expect(find.textContaining('In Transit'), findsNothing);
      expect(find.textContaining('Delivered'), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('my_trips_status_switch')),
          matching: find.text('Closed'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TripCard), findsNWidgets(2));
      expect(find.textContaining('In Transit'), findsNothing);
    });

    testWidgets('buyer: every open trip, in the buyer colour, no status pills',
        (tester) async {
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'buyer-001',
          tokens: _testTokens,
          role: UserRole.buyer,
          userName: 'Selam Traders',
          woreda: 'Merkato',
        ),
      );
      final trips = [
        openTrip('t1', 'Meki')
          ..bookedQuintals = 30
          ..remainingQuintals = 120,
        openTrip('t2', 'Ziway'),
      ];
      when(() => tripListingBloc.state).thenReturn(TripsLoaded(trips: trips));
      when(() => tripListingBloc.stream)
          .thenAnswer((_) => Stream.value(TripsLoaded(trips: trips)));

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: authBloc),
            BlocProvider<TripListingBloc>.value(value: tripListingBloc),
          ],
          child: MaterialApp(
            theme: AppTheme.light(role: UserRole.buyer),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: BrowseTripsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Every trucker's trips, none filtered away.
      expect(find.byType(TripCard), findsNWidgets(2));
      expect(find.byKey(const Key('my_trips_status_switch')), findsNothing);
      // The load bar and the price take the viewer's colour (buyer green).
      final bars = tester.widgetList<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      for (final bar in bars) {
        expect(
          (bar.valueColor! as AlwaysStoppedAnimation<Color>).value,
          RoleColors.buyer.primary,
        );
      }
      expect(
        find.text('3,000 of 15,000 kg booked (30 of 150 quintals)'),
        findsOneWidget,
      );
      expect(find.text('15,000 kg free (150 quintals)'), findsOneWidget);
    });

    testWidgets('buyer: Trips header, every open trip, no Cancel Trip',
        (tester) async {
      when(() => authBloc.state).thenReturn(
        const AuthAuthenticated(
          userId: 'buyer-001',
          tokens: _testTokens,
          role: UserRole.buyer,
          userName: 'Selam Traders',
          woreda: 'Merkato',
        ),
      );
      final trips = [openTrip('t1', 'Meki'), openTrip('t2', 'Ziway')];
      when(() => tripListingBloc.state).thenReturn(TripsLoaded(trips: trips));
      when(() => tripListingBloc.stream)
          .thenAnswer((_) => Stream.value(TripsLoaded(trips: trips)));

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // The buyer sees ALL trips (CLAUDE.md): the open-trips read, both
      // truckers' routes, and no owner actions.
      verify(() => tripListingBloc.add(const LoadOpenTrips())).called(1);
      expect(find.text('Trips'), findsOneWidget);
      expect(find.text('Selam Traders · Merkato'), findsOneWidget);
      expect(find.text('Meki → Addis Ababa'), findsOneWidget);
      expect(find.text('Ziway → Addis Ababa'), findsOneWidget);
      expect(find.text('Cancel Trip'), findsNothing);
      // SIM-33: each card names whose truck it is.
      expect(find.text('Trucker: Trucker t1'), findsOneWidget);
      expect(find.text('Trucker: Trucker t2'), findsOneWidget);
    });

    // L-7: buyers are no longer sent an open trip whose day is over; the
    // trucker still sees it, marked and after the trips still ahead.
    testWidgets('trucker: a passed date reads Date passed, after the rest',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final trips = [
        ownTrip('t-past', 'Meki', inDays: -3),
        ownTrip('t-later', 'Ziway', inDays: 5),
        ownTrip('t-soon', 'Adama', inDays: 1),
      ];
      when(() => tripListingBloc.state).thenReturn(TripsLoaded(trips: trips));
      when(() => tripListingBloc.stream)
          .thenAnswer((_) => Stream.value(TripsLoaded(trips: trips)));

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Date passed'), findsOneWidget);
      expect(find.text('Open'), findsNWidgets(2));
      final routes = tester
          .widgetList<Text>(find.textContaining('→ Addis Ababa'))
          .map((t) => t.data)
          .toList();
      expect(routes, [
        'Adama → Addis Ababa',
        'Ziway → Addis Ababa',
        'Meki → Addis Ababa',
      ]);
      // Still the trucker's to cancel.
      expect(find.text('Cancel Trip'), findsNWidgets(3));
    });

    // FUP-608: the list bloc is app-wide. Right after an admin changed a
    // buyer to a trucker it still holds the buyer's list of every trucker's
    // open trips until My Trips' own load lands (here it never does): My
    // Trips must show only the trucker's own, never another trucker's.
    group('My Trips right after a buyer became a trucker', () {
      void stale(List<Trip> trips) {
        when(() => tripListingBloc.state).thenReturn(TripsLoaded(trips: trips));
        when(() => tripListingBloc.stream)
            .thenAnswer((_) => Stream.value(TripsLoaded(trips: trips)));
      }

      testWidgets("shows only the trucker's own trip, from the first frame",
          (tester) async {
        stale([
          openTrip('other-a', 'Meki'),
          ownTrip('mine', 'Ziway'),
          openTrip('other-b', 'Adama'),
        ]);

        await tester.pumpWidget(buildTestWidget());
        expect(find.byType(TripCard), findsOneWidget);

        await tester.pumpAndSettle();
        expect(find.byType(TripCard), findsOneWidget);
        expect(find.text('Ziway → Addis Ababa'), findsOneWidget);
        expect(find.text('Meki → Addis Ababa'), findsNothing);
        expect(find.text('Adama → Addis Ababa'), findsNothing);
      });

      testWidgets("only other truckers' trips: the empty state, no card",
          (tester) async {
        stale([openTrip('other-a', 'Meki'), openTrip('other-b', 'Adama')]);

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        expect(find.byType(TripCard), findsNothing);
        expect(find.text('No trips found'), findsOneWidget);
      });
    });
  });
}
