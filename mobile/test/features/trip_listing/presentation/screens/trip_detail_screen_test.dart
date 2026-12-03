import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/trip_listing/domain/repositories/base_trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_event.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/trip_detail_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class MockAuthBloc extends Mock implements AuthBloc {}

class MockTripListingBloc extends Mock implements TripListingBloc {}

class FakeAuthEvent extends Fake implements AuthEvent {}

class FakeAuthState extends Fake implements AuthState {}

class FakeTripListingEvent extends Fake implements TripListingEvent {}

class FakeTripListingState extends Fake implements TripListingState {}

/// The trucker's stored trips, for the real bloc, and the cancels it was
/// asked for. Each read gives new rows, as Isar does, so a read after a
/// pull is a new list state and not one equal to the shown one.
class _TripRepository extends Fake implements BaseTripListingRepository {
  final List<String> cancelled = [];

  @override
  Future<List<Trip>> getTripsByTrucker(String truckerId) async => [_trip()];

  @override
  Future<void> cancelTrip({
    required String tripId,
    required String truckerId,
  }) async =>
      cancelled.add(tripId);
}

/// An own-trip pull that answers when the test says so.
class _HeldOwnTripSync extends Fake implements MarketplaceSync {
  final answer = Completer<bool>();

  @override
  Future<bool> pullOwnTrips({required String truckerId}) => answer.future;
}

const _testTokens = AuthTokens(
  accessToken: 'fake-access-token',
  refreshToken: 'fake-refresh-token',
  idToken: 'fake-id-token',
);

Trip _trip({String truckerPhone = '+251911000003'}) => Trip()
  ..tripId = 'trip-001'
  ..truckerId = 'trucker-001'
  ..truckerName = 'Trucker Tesfaye'
  ..truckerPhone = truckerPhone
  ..fromWoreda = 'Adama'
  ..toWoreda = 'Addis Ababa'
  ..departureDate = DateTime(2026, 10, 20)
  ..capacity = 50
  ..pricePerQuintal = 100
  ..status = TripStatus.open
  ..matchedListings = <String>[]
  ..createdAt = DateTime(2026, 10)
  ..updatedAt = DateTime(2026, 10)
  ..version = 1;

/// ESC-48: a trip shows its trucker's number only to that trucker; a buyer
/// reaches the trucker from the order once the farmer accepted it.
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
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => tripListingBloc.state).thenReturn(const TripListingInitial());
    when(() => tripListingBloc.stream).thenAnswer((_) => const Stream.empty());
  });

  void signIn(String userId, UserRole role) {
    when(() => authBloc.state).thenReturn(
      AuthAuthenticated(userId: userId, tokens: _testTokens, role: role),
    );
  }

  Widget buildScreen(Trip trip) => MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<TripListingBloc>.value(value: tripListingBloc),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: TripDetailScreen(trip: trip),
        ),
      );

  void tallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('a buyer sees no number and no message button, only the note',
      (tester) async {
    tallView(tester);
    signIn('buyer-001', UserRole.buyer);

    await tester.pumpWidget(buildScreen(_trip()));
    await tester.pumpAndSettle();

    expect(find.text('Trucker Tesfaye'), findsOneWidget);
    expect(find.textContaining('911000003'), findsNothing);
    expect(find.text('Message Trucker'), findsNothing);
    expect(
      find.text('Contact opens after payment is held in escrow.'),
      findsOneWidget,
    );
  });

  // FUP-67: only a buyer may report someone's trip; a farmer or another
  // trucker reading it, and the owner, get no button.
  testWidgets('a buyer sees the report button', (tester) async {
    tallView(tester);
    signIn('buyer-001', UserRole.buyer);

    await tester.pumpWidget(buildScreen(_trip()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('report_listing_button')), findsOneWidget);
    expect(find.text('Report this listing'), findsOneWidget);
  });

  for (final viewer in [
    ('farmer-001', UserRole.farmer),
    ('trucker-002', UserRole.trucker),
    ('trucker-001', UserRole.trucker),
  ]) {
    testWidgets('${viewer.$1} sees no report button', (tester) async {
      tallView(tester);
      signIn(viewer.$1, viewer.$2);

      await tester.pumpWidget(buildScreen(_trip()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('report_listing_button')), findsNothing);
    });
  }

  testWidgets('the trip owner sees the bookings, not their own number',
      (tester) async {
    tallView(tester);
    signIn('trucker-001', UserRole.trucker);

    await tester.pumpWidget(buildScreen(_trip()));
    await tester.pumpAndSettle();

    // Trip and bookings board: the owner's page is the booked orders.
    expect(find.text('BOOKED ORDERS'), findsOneWidget);
    expect(find.textContaining('911000003'), findsNothing);
    expect(
      find.text('Contact opens after payment is held in escrow.'),
      findsNothing,
    );
  });

  // SIM-50: 25 Oct picked in Addis Ababa comes back from the server as
  // 2026-10-24T21:00:00.000Z; the trucker and every buyer see 25 Oct.
  for (final viewer in [
    ('trucker-001', UserRole.trucker),
    ('buyer-001', UserRole.buyer),
  ]) {
    testWidgets('${viewer.$2.name} sees the departure day the trucker picked',
        (tester) async {
      tallView(tester);
      signIn(viewer.$1, viewer.$2);

      await tester.pumpWidget(
        buildScreen(
          _trip()..departureDate = DateTime.parse('2026-10-24T21:00:00.000Z'),
        ),
      );
      await tester.pumpAndSettle();

      // The header reads "Sun 25 Oct · 100 ETB per 100 kg (quintal)".
      expect(find.textContaining('Sun 25 Oct'), findsOneWidget);
      expect(find.textContaining('Oct 24'), findsNothing);
    });
  }

  // Trucker · Trip and bookings board: what a booking means for the trip.
  group('booking notes', () {
    const terms = 'Booked trips keep their date, price and route.';
    const scan = "On the trip day, scan each farmer's QR at pickup. "
        'Live trip starts with the first scan.';
    const cancel = 'Cancelling hands booked orders back to their buyers, '
        'who can cancel for a full refund.';

    Trip booked() => _trip()
      ..bookedQuintals = 30
      ..remainingQuintals = 20;

    testWidgets('the owner of a booked trip sees all three', (tester) async {
      tallView(tester);
      signIn('trucker-001', UserRole.trucker);

      await tester.pumpWidget(buildScreen(booked()));
      await tester.pumpAndSettle();

      expect(find.text(terms), findsOneWidget);
      expect(find.text(scan), findsOneWidget);
      expect(find.text(cancel), findsOneWidget);
    });

    testWidgets('a buyer sees only that the terms are fixed', (tester) async {
      tallView(tester);
      signIn('buyer-001', UserRole.buyer);

      await tester.pumpWidget(buildScreen(booked()));
      await tester.pumpAndSettle();

      expect(find.text(terms), findsOneWidget);
      expect(find.text(scan), findsNothing);
      expect(find.text(cancel), findsNothing);
    });

    testWidgets('a trip without bookings has none', (tester) async {
      tallView(tester);
      signIn('trucker-001', UserRole.trucker);

      await tester.pumpWidget(buildScreen(_trip()));
      await tester.pumpAndSettle();

      expect(find.text(terms), findsNothing);
      expect(find.text(scan), findsNothing);
      expect(find.text(cancel), findsNothing);
    });

    testWidgets('the header shows how much of the truck is booked',
        (tester) async {
      tallView(tester);
      signIn('trucker-001', UserRole.trucker);

      await tester.pumpWidget(buildScreen(booked()));
      await tester.pumpAndSettle();

      expect(find.text('Booked'), findsOneWidget);
      // Kilograms lead; the quintals follow in parentheses.
      expect(find.text('3,000 of 5,000 kg · 2,000 kg left'), findsOneWidget);
      expect(find.text('(30 of 50 quintals · 20 left)'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(30 / 50, 0.001));
    });

    testWidgets('an empty truck shows the box with nothing booked',
        (tester) async {
      tallView(tester);
      signIn('trucker-001', UserRole.trucker);

      await tester.pumpWidget(buildScreen(_trip()));
      await tester.pumpAndSettle();

      expect(find.text('0 of 5,000 kg · 5,000 kg left'), findsOneWidget);
      expect(find.text('(0 of 50 quintals · 50 left)'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0);
      expect(find.text(terms), findsNothing);
    });
  });

  // FUP-414: the trip bloc is the app's one, and My trips paints twice (the
  // stored trips, then the pulled ones). The detail took any loaded list for
  // the outcome of its cancel: the second paint closed the page with a false
  // "Trip cancelled".
  group('the app-wide trip bloc', () {
    late _TripRepository repository;
    late _HeldOwnTripSync sync;
    late TripListingBloc bloc;
    late List<TripListingState> states;

    setUp(() => signIn('trucker-001', UserRole.trucker));

    /// My trips is loading; the trucker opens the trip's detail over it.
    /// The bloc is made here, in the test's fake async zone, so the pumps
    /// run its events. Each test answers the pull ([answerPull]); the
    /// teardown close waits for the load, so it is bounded for a test that
    /// failed first.
    Future<void> openDetailDuringPull(WidgetTester tester) async {
      repository = _TripRepository();
      sync = _HeldOwnTripSync();
      bloc = TripListingBloc(repository: repository, marketplaceSync: sync);
      addTearDown(
        () =>
            bloc.close().timeout(const Duration(seconds: 2), onTimeout: () {}),
      );
      states = [];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);
      tallView(tester);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: authBloc),
            BlocProvider<TripListingBloc>.value(value: bloc),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TripDetailScreen(trip: _trip()),
                    ),
                  ),
                  child: const Text('My trips'),
                ),
              ),
            ),
          ),
        ),
      );
      bloc.add(const LoadTrips(truckerId: 'trucker-001'));
      // The stored trips paint; the pull stays on its way.
      for (var i = 0; i < 20 && bloc.state is! TripsLoaded; i++) {
        await tester.pump();
      }
      expect(bloc.state, isA<TripsLoaded>());
      await tester.tap(find.text('My trips'));
      await tester.pumpAndSettle();
      expect(find.byType(TripDetailScreen), findsOneWidget);
    }

    Future<void> answerPull(WidgetTester tester) async {
      if (!sync.answer.isCompleted) sync.answer.complete(false);
      await tester.pumpAndSettle();
    }

    testWidgets(
        'the pulled trips painted while the detail is open leave it open, '
        'with no "Trip cancelled"', (tester) async {
      await openDetailDuringPull(tester);
      final shown = bloc.state;

      sync.answer.complete(true);
      await tester.pumpAndSettle();

      // My trips painted again.
      expect(states, hasLength(3));
      expect(bloc.state, isA<TripsLoaded>());
      expect(bloc.state, isNot(same(shown)));
      expect(bloc.state, isNot(isA<TripCancelled>()));
      expect(find.byType(TripDetailScreen), findsOneWidget);
      expect(find.text('Trip cancelled'), findsNothing);
      await answerPull(tester);
    });

    testWidgets('the cancel of another trip leaves the detail open',
        (tester) async {
      await openDetailDuringPull(tester);

      bloc.add(
        const CancelTrip(tripId: 'trip-002', truckerId: 'trucker-001'),
      );
      await tester.pumpAndSettle();

      expect(bloc.state, isA<TripCancelled>());
      expect(find.byType(TripDetailScreen), findsOneWidget);
      expect(find.text('Trip cancelled'), findsNothing);
      await answerPull(tester);
    });

    testWidgets(
        'the detail\'s own cancel closes it with "Trip cancelled", and the '
        'pull answering after it changes nothing', (tester) async {
      await openDetailDuringPull(tester);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel Trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel Trip'));
      await tester.pumpAndSettle();

      expect(repository.cancelled, ['trip-001']);
      expect(find.byType(TripDetailScreen), findsNothing);
      expect(find.text('Trip cancelled'), findsOneWidget);
      final cancelled = bloc.state;
      expect(cancelled, isA<TripCancelled>());

      sync.answer.complete(true);
      await tester.pumpAndSettle();
      expect(bloc.state, same(cancelled));
      await answerPull(tester);
    });
  });
}
