import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/trip_listing/data/repositories/web_trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/trip_detail_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/widgets/low_reputation_pill.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

class _MockTripListingBloc extends Mock implements TripListingBloc {}

class _MockApiClient extends Mock implements ApiClient {}

const _tokens = AuthTokens(
  accessToken: 'fake-access-token',
  refreshToken: 'fake-refresh-token',
  idToken: 'fake-id-token',
);

const _lowInfo = 'Recently cancelled or missed several paid orders.';
const _rating = Key('trip_detail_trucker_rating');

/// The trucker's public reputation copy as the server sends it on a trip
/// row (reputation-api.md section 7); empty when the flag is off.
Map<String, dynamic> _copy({String? tier, double? rating, int? count}) => {
      if (tier != null) 'ownerTier': tier,
      if (rating != null) 'ownerEffectiveRating': rating,
      if (count != null) 'ownerRatingCount': count,
      if (tier != null) 'ownerReputationAt': '2026-11-07T09:00:00.000Z',
    };

/// A departure day that stays ahead of the clock. The screen marks an open
/// trip whose day is over with its own error_outline pill, so a fixed date
/// turns these tests red the day after it.
final _departure = DateTime.now().toUtc().add(const Duration(days: 30));

/// The trip as the phone caches it (the marketplace pull's Isar row).
Future<Trip> _mobileTrip(Map<String, dynamic> copy) async => Trip()
  ..tripId = 'trip-001'
  ..truckerId = 'trucker-001'
  ..truckerName = 'Trucker Tesfaye'
  ..truckerPhone = ''
  ..fromWoreda = 'Adama'
  ..toWoreda = 'Addis Ababa'
  ..departureDate = _departure
  ..capacity = 50
  ..pricePerQuintal = 100
  ..ownerTier = copy['ownerTier'] as String?
  ..ownerEffectiveRating = copy['ownerEffectiveRating'] as double?
  ..ownerRatingCount = copy['ownerRatingCount'] as int?
  ..ownerReputationAt =
      DateTime.tryParse(copy['ownerReputationAt'] as String? ?? '')
  ..status = TripStatus.open
  ..matchedListings = <String>[]
  ..createdAt = DateTime.utc(2026, 12)
  ..updatedAt = DateTime.utc(2026, 12)
  ..version = 1;

/// The trip as the web app reads it (`GET /trips/{id}` through the web
/// repository, no Isar).
Future<Trip> _webTrip(Map<String, dynamic> copy) async {
  final api = _MockApiClient();
  when(() => api.get<Map<String, dynamic>>('/trips/trip-001')).thenAnswer(
    (_) async => {
      'trip': {
        'tripId': 'trip-001',
        'truckerId': 'trucker-001',
        'truckerName': 'Trucker Tesfaye',
        'fromWoreda': 'Adama',
        'toWoreda': 'Addis Ababa',
        'departureDate': _departure.toIso8601String(),
        'capacity': 50,
        'pricePerQuintal': 100,
        'status': 'open',
        'createdAt': '2026-12-01T00:00:00.000Z',
        'updatedAt': '2026-12-01T00:00:00.000Z',
        'version': 1,
        ...copy,
      },
    },
  );
  return (await WebTripListingRepository(api: api).getTripById('trip-001'))!;
}

/// FUP-207: the buyer's Trip detail shows the trucker's rating and the Low
/// reputation label from the trip's owner copy, as the trip card does
/// (ESC-31); nothing without the copy, and nothing for anyone but a buyer.
void main() {
  late _MockAuthBloc authBloc;
  late _MockTripListingBloc tripBloc;

  setUp(() {
    authBloc = _MockAuthBloc();
    tripBloc = _MockTripListingBloc();
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => tripBloc.state).thenReturn(const TripListingInitial());
    when(() => tripBloc.stream).thenAnswer((_) => const Stream.empty());
  });

  void signIn(String userId, UserRole role) {
    when(() => authBloc.state).thenReturn(
      AuthAuthenticated(userId: userId, tokens: _tokens, role: role),
    );
  }

  Future<void> open(WidgetTester tester, Trip trip) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<TripListingBloc>.value(value: tripBloc),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: TripDetailScreen(trip: trip),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final source in [
    ('mobile', _mobileTrip),
    ('web', _webTrip),
  ]) {
    final platform = source.$1;
    final tripWith = source.$2;

    group('$platform: ', () {
      testWidgets('a buyer sees the rating with its count', (tester) async {
        signIn('buyer-001', UserRole.buyer);
        final trip = await tester.runAsync(
          () => tripWith(_copy(tier: 'good', rating: 4.4, count: 12)),
        );

        await open(tester, trip!);

        expect(find.text('Trucker Tesfaye'), findsOneWidget);
        expect(find.byKey(_rating), findsOneWidget);
        expect(find.text('4.4 (12)'), findsOneWidget);
        expect(find.byIcon(Icons.star), findsOneWidget);
        expect(find.byType(LowReputationPill), findsNothing);
        expect(find.text(_lowInfo), findsNothing);
      });

      testWidgets('a buyer sees the Low reputation label with its line',
          (tester) async {
        signIn('buyer-001', UserRole.buyer);
        final trip = await tester.runAsync(
          () => tripWith(_copy(tier: 'low', rating: 3.9, count: 8)),
        );

        await open(tester, trip!);

        expect(find.text('3.9 (8)'), findsOneWidget);
        expect(find.text('Low reputation'), findsOneWidget);
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.text(_lowInfo), findsOneWidget);
      });

      // WC-281: reputation is silent in Lite.
      testWidgets('Lite shows neither the label nor its line', (tester) async {
        Environment.debugLiteOverride = true;
        addTearDown(() => Environment.debugLiteOverride = null);
        signIn('buyer-001', UserRole.buyer);
        final trip = await tester.runAsync(
          () => tripWith(_copy(tier: 'low', rating: 3.9, count: 8)),
        );

        await open(tester, trip!);

        expect(find.text('Low reputation'), findsNothing);
        expect(find.byType(LowReputationPill), findsNothing);
        expect(find.text(_lowInfo), findsNothing);
        expect(find.textContaining('paid'), findsNothing);
      });

      testWidgets('a low trucker without ratings shows the label alone',
          (tester) async {
        signIn('buyer-001', UserRole.buyer);
        final trip = await tester.runAsync(
          () => tripWith(_copy(tier: 'low', count: 0)),
        );

        await open(tester, trip!);

        expect(find.byKey(_rating), findsNothing);
        expect(find.byIcon(Icons.star), findsNothing);
        expect(find.text('Low reputation'), findsOneWidget);
      });

      testWidgets('a trip without the copy looks as before', (tester) async {
        signIn('buyer-001', UserRole.buyer);
        final trip = await tester.runAsync(() => tripWith(_copy()));

        await open(tester, trip!);

        expect(find.text('Trucker Tesfaye'), findsOneWidget);
        expect(find.text('Trucker'), findsOneWidget);
        expect(find.byKey(_rating), findsNothing);
        expect(find.byIcon(Icons.star), findsNothing);
        expect(find.byType(LowReputationPill), findsNothing);
        expect(find.text(_lowInfo), findsNothing);
      });

      // The trucker on their own trip reads their standing on My
      // reputation; a farmer or another trucker reading the trip is not
      // choosing a truck.
      for (final viewer in [
        ('trucker-001', UserRole.trucker, "the trucker's own trip"),
        ('trucker-002', UserRole.trucker, 'another trucker'),
        ('farmer-001', UserRole.farmer, 'a farmer'),
      ]) {
        testWidgets('${viewer.$3} sees neither', (tester) async {
          signIn(viewer.$1, viewer.$2);
          final trip = await tester.runAsync(
            () => tripWith(_copy(tier: 'low', rating: 3.9, count: 8)),
          );

          await open(tester, trip!);

          expect(find.byKey(_rating), findsNothing);
          expect(find.text('3.9 (8)'), findsNothing);
          expect(find.byType(LowReputationPill), findsNothing);
          expect(find.text(_lowInfo), findsNothing);
        });
      }
    });
  }

  testWidgets('the label and its line are translated', (tester) async {
    signIn('buyer-001', UserRole.buyer);
    final trip = await _mobileTrip(_copy(tier: 'low', rating: 3.9, count: 8));
    final am = await AppLocalizations.delegate.load(const Locale('am'));
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<TripListingBloc>.value(value: tripBloc),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('am'),
          home: TripDetailScreen(trip: trip),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(am.reputationLowTag), findsOneWidget);
    expect(find.text(am.reputationLowInfo), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
