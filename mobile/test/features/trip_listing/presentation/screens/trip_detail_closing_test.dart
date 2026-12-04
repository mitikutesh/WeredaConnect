import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/trip_detail_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

class _MockTripListingBloc extends Mock implements TripListingBloc {}

Trip _trip() => Trip()
  ..tripId = 'trip-001'
  ..truckerId = 'trucker-001'
  ..truckerName = 'Trucker Tesfaye'
  ..truckerPhone = '+251911000003'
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

/// FUP-687: the trucker's trip detail closes itself on its trip's answers
/// (cancelled, started, delivered), and only itself. A role change of the
/// session closes it while the answer is under way; the answer then comes
/// during its closing animation and must not close the page under it.
void main() {
  late _MockAuthBloc auth;
  late _MockTripListingBloc trips;
  late StreamController<TripListingState> states;
  late NavigatorState navigator;

  setUp(() {
    auth = _MockAuthBloc();
    trips = _MockTripListingBloc();
    states = StreamController<TripListingState>.broadcast();
    when(() => auth.state).thenReturn(
      const AuthAuthenticated(
        userId: 'trucker-001',
        tokens: AuthTokens(accessToken: 'a', refreshToken: 'r', idToken: 'i'),
        role: UserRole.trucker,
      ),
    );
    when(() => auth.stream).thenAnswer((_) => const Stream.empty());
    when(() => trips.state).thenReturn(const TripListingInitial());
    when(() => trips.stream).thenAnswer((_) => states.stream);
  });

  tearDown(() => states.close());

  /// My trips, with the trip's detail opened over it.
  Future<void> openOverMyTrips(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: auth),
          BlocProvider<TripListingBloc>.value(value: trips),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Builder(
            builder: (context) {
              navigator = Navigator.of(context);
              return const Scaffold(body: Text('my trips'));
            },
          ),
        ),
      ),
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => TripDetailScreen(trip: _trip()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TripDetailScreen), findsOneWidget);
  }

  for (final (name, answer, message) in [
    (
      'cancelled',
      TripCancelled(trips: const [], tripId: _trip().tripId),
      'Trip cancelled',
    ),
    ('started', TripStarted(trip: _trip()), 'Trip started! Drive safe.'),
    ('delivered', TripDelivered(trip: _trip()), 'Delivery confirmed!'),
  ]) {
    testWidgets('$name: it closes, back on the page under it', (tester) async {
      await openOverMyTrips(tester);

      states.add(answer);
      await tester.pumpAndSettle();

      expect(find.byType(TripDetailScreen), findsNothing);
      expect(find.text('my trips'), findsOneWidget);
      expect(find.text(message), findsOneWidget);
    });

    testWidgets('$name after a role change closed it: the page under it stays',
        (tester) async {
      await openOverMyTrips(tester);

      navigator.popUntil((route) => route.isFirst);
      await tester.pump();
      expect(find.byType(TripDetailScreen), findsOneWidget);
      states.add(answer);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(TripDetailScreen), findsNothing);
      expect(find.text('my trips'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
    });
  }
}
