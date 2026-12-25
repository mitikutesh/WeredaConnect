import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/crop_listing.dart';
import 'package:wereda_connect/core/database/schemas/order.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/security/app_lock_service.dart';
import 'package:wereda_connect/core/security/local_auth_gate.dart';
import 'package:wereda_connect/core/sync/sync_executor.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/auth/screens/registration/fayida_id_screen.dart';
import 'package:wereda_connect/features/auth/screens/registration/registration_flow.dart';
import 'package:wereda_connect/features/auth/screens/registration/role_details_screen.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_bloc.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_state.dart';
import 'package:wereda_connect/features/contact/presentation/listing_contact_actions.dart';
import 'package:wereda_connect/features/crop_listing/presentation/screens/crop_listing_detail_screen.dart';
import 'package:wereda_connect/features/live_trip/presentation/widgets/on_the_road_card.dart';
import 'package:wereda_connect/features/live_trip/presentation/widgets/trucker_hero_card.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_bloc.dart';
import 'package:wereda_connect/features/messaging/presentation/bloc/inbox_state.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';
import 'package:wereda_connect/features/order/presentation/screens/order_detail_screen.dart';
import 'package:wereda_connect/features/order/presentation/screens/place_order_screen.dart';
import 'package:wereda_connect/features/rating/domain/repositories/base_rating_repository.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/trip_detail_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/widgets/trip_bookings_section.dart';
import 'package:wereda_connect/features/trip_listing/presentation/widgets/trip_buyer_actions.dart';
import 'package:wereda_connect/screens/home_screen.dart';
import 'package:wereda_connect/screens/orders_tab_screen.dart';
import 'package:wereda_connect/screens/profile_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/l10n/fallback_material_localizations.dart';
import 'package:wereda_connect/shared/providers/language_provider.dart';
import 'package:wereda_connect/shared/providers/settings_provider.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';

import '../features/live_trip/live_trip_harness.dart';
import '../helpers/pump_until.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

class _MockBuyerIntentBloc extends Mock implements BuyerIntentBloc {}

class _MockInboxBloc extends Mock implements InboxBloc {}

class _MockSyncExecutor extends Mock implements SyncExecutor {}

class _MockSecureStorage extends Mock implements FlutterSecureStorage {}

class _FakeAuthEvent extends Fake implements AuthEvent {}

class _FakeGate implements LocalAuthGate {
  @override
  Future<LocalAuthOutcome> authenticate(String reason) async =>
      LocalAuthOutcome.authenticated;

  @override
  Future<bool> isAvailable() async => false;
}

const _tokens = AuthTokens(
  accessToken: 'access',
  refreshToken: 'refresh',
  idToken: 'id',
);

/// What a Lite screen must never offer or name: identity checks, money held
/// or moved by the platform, deliveries and their codes. "payment" alone is
/// allowed: the Lite notes tell the two people to agree on it themselves.
/// So is "deliver goods", what a trucker does, in the role picker.
final _fullAppOnly = RegExp(
  r'fayda|escrow|wallet|deliver|\bqr\b|commission|refund|dispute|'
  r'payout|find truckers|can book|no orders|\breject\b|'
  r'\bpay\b|pay now|payments|payment history|under review|national id|'
  r'licen[cs]e|place order|in transit',
  caseSensitive: false,
);

/// Every piece of text on screen, with tooltips.
List<String> _textsOnScreen(WidgetTester tester) => [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        text.data ?? text.textSpan?.toPlainText() ?? '',
      for (final rich in tester.widgetList<RichText>(find.byType(RichText)))
        rich.text.toPlainText(),
      for (final tip in tester.widgetList<Tooltip>(find.byType(Tooltip)))
        tip.message ?? '',
    ];

void _expectLiteOnly(WidgetTester tester, String where) {
  final texts = _textsOnScreen(tester);
  expect(texts, isNotEmpty, reason: '$where: nothing on screen');
  for (final text in texts) {
    final hit = _fullAppOnly.firstMatch(text);
    expect(
      hit,
      isNull,
      reason: '$where shows "${hit?.group(0)}" in "$text"',
    );
  }
}

String _userIdOf(UserRole role) => switch (role) {
      UserRole.farmer => farmerId,
      UserRole.trucker => truckerId,
      UserRole.buyer => buyerId,
    };

Order _request(OrderStatus status) => Order()
  ..orderId = 'order-001'
  ..listingId = 'listing-001'
  ..buyerId = buyerId
  ..farmerId = farmerId
  ..buyerName = 'Meron Alemu'
  ..farmerName = 'Kedir Hassen'
  ..cropType = 'teff'
  ..quantity = 500
  ..pricePerUnit = 60
  ..totalPrice = 30000
  ..status = status
  ..createdAt = DateTime.utc(2026, 12, 20)
  ..version = 2
  ..buyerPhone = '+251911000001'
  ..farmerPhone = '+251911000002';

CropListing _listing() => CropListing()
  ..listingId = 'listing-001'
  ..farmerId = farmerId
  ..farmerName = 'Kedir Hassen'
  ..cropType = 'teff'
  ..quantity = 50
  ..pricePerKg = 60
  ..location = (LatLng()
    ..latitude = 9.0
    ..longitude = 38.7)
  ..locationName = 'Adama'
  ..description = 'Clean white teff'
  ..status = ListingStatus.active
  ..createdAt = DateTime(2026, 12, 20)
  ..updatedAt = DateTime(2026, 12, 20)
  ..version = 1;

Trip _trip() => Trip()
  ..tripId = 'trip-001'
  ..truckerId = truckerId
  ..truckerName = 'Dawit Tesfaye'
  ..truckerPhone = ''
  ..fromWoreda = 'Adama'
  ..toWoreda = 'Addis Ababa'
  ..departureDate = DateTime.now().toUtc().add(const Duration(days: 2))
  ..capacity = 50
  ..remainingQuintals = 50
  ..pricePerQuintal = 150
  ..status = TripStatus.open
  ..matchedListings = <String>[]
  ..createdAt = DateTime.utc(2026, 12, 20)
  ..updatedAt = DateTime.utc(2026, 12, 20)
  ..version = 1;

/// WC-281: the Lite build's screens, pumped with `LITE` on. None of them
/// shows a Fayda, payment, escrow, wallet, delivery or QR entry point, for
/// any of the three roles, and each role still sees only what it may.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LiveTripDeps deps;
  late _MockAuthBloc auth;

  setUpAll(() => registerFallbackValue(_FakeAuthEvent()));

  setUp(() {
    Environment.debugLiteOverride = true;
    SharedPreferences.setMockInitialValues({});
    auth = _MockAuthBloc();
    when(() => auth.stream).thenAnswer((_) => const Stream.empty());
    when(() => auth.isClosed).thenReturn(false);

    deps = LiveTripDeps(order: _request(OrderStatus.created));
    when(
      () =>
          deps.orderRepository.getOrdersByUser(any(), role: any(named: 'role')),
    ).thenAnswer((_) async => [_request(OrderStatus.created)]);
    when(() => deps.orderRepository.ordersWithQueuedCheckIns(any(), any()))
        .thenAnswer((i) async => i.positionalArguments[0] as List<Order>);
    when(() => deps.tripRepository.getMostRelevantTrip(any()))
        .thenAnswer((_) async => _trip());
    when(() => deps.tripRepository.getRecentRoutes(any()))
        .thenAnswer((_) async => []);
    when(() => deps.tripRepository.getTripById(any()))
        .thenAnswer((_) async => _trip());
    when(() => deps.ratingRepository.getRatingSummary(any()))
        .thenAnswer((_) async => RatingSummary.empty);
  });

  tearDown(() => Environment.debugLiteOverride = null);

  void signIn(UserRole role, {String userName = 'Almaz Bekele'}) {
    when(() => auth.state).thenReturn(
      AuthAuthenticated(
        userId: _userIdOf(role),
        tokens: _tokens,
        role: role,
        userName: userName,
        phoneNumber: '+251911234567',
        woreda: 'Adama',
      ),
    );
  }

  void tallView(WidgetTester tester, {double width = 390}) {
    tester.view.physicalSize = Size(width, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget home, UserRole role) {
    final intents = _MockBuyerIntentBloc();
    when(() => intents.state).thenReturn(const BuyerIntentInitial());
    when(() => intents.stream).thenAnswer((_) => const Stream.empty());
    final inbox = _MockInboxBloc();
    when(() => inbox.state).thenReturn(const InboxInitial());
    when(() => inbox.stream).thenAnswer((_) => const Stream.empty());
    final executor = _MockSyncExecutor();
    when(() => executor.onSyncResult).thenAnswer((_) => const Stream.empty());
    when(() => executor.isSyncing).thenReturn(false);
    return MultiProvider(
      providers: [
        ...deps.providers(FakeTrackRepository(track: withEta(recentTrack()))),
        Provider<SyncExecutor>.value(value: executor),
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
        BlocProvider<AuthBloc>.value(value: auth),
        BlocProvider<BuyerIntentBloc>.value(value: intents),
        BlocProvider<InboxBloc>.value(value: inbox),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          FallbackMaterialLocalizationsDelegate(),
          GlobalWidgetsLocalizations.delegate,
          FallbackCupertinoLocalizationsDelegate(),
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        theme: AppTheme.light(role: role),
        home: home,
      ),
    );
  }

  group('registration', () {
    for (final role in ['Farmer', 'Trucker', 'Buyer']) {
      testWidgets('$role: the role, then its details, with no Fayda step',
          (tester) async {
        tester.view.physicalSize = const Size(500, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        when(() => auth.state).thenReturn(const AuthUnauthenticated());
        final states = StreamController<AuthState>.broadcast();
        addTearDown(states.close);
        when(() => auth.stream).thenAnswer((_) => states.stream);

        await tester.pumpWidget(
          BlocProvider<AuthBloc>.value(
            value: auth,
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: RegistrationFlow(),
            ),
          ),
        );
        await pumpUntilFound(tester, find.text(role));
        _expectLiteOnly(tester, 'registration, role step');

        await tester.tap(find.text(role));
        await pumpUntilFound(tester, find.text('Continue'));
        await tester.tap(find.text('Continue'));
        // The next step's page slides in: wait for it, not for the header.
        await pumpUntilFound(
          tester,
          role == 'Buyer'
              ? find.byType(RoleDetailsScreen)
              : find.byKey(const Key('register_phone')),
        );

        expect(find.byType(FayidaIdScreen), findsNothing);
        // A buyer says who they buy for first; the others go straight to
        // the personal details.
        expect(
          role == 'Buyer'
              ? find.byType(RoleDetailsScreen)
              : find.byKey(const Key('register_phone')),
          findsOneWidget,
        );
        _expectLiteOnly(tester, 'registration, $role details');
      });
    }
  });

  group('home', () {
    for (final role in UserRole.values) {
      testWidgets('${role.name}: counts and requests only', (tester) async {
        tallView(tester);
        signIn(role);

        await tester.pumpWidget(
          app(Scaffold(body: HomeScreen(onNavigateToTab: (_) {})), role),
        );
        await settleReads(tester);
        await pumpUntilGone(tester, find.byType(CircularProgressIndicator));

        expect(find.byType(TruckerHeroCard), findsNothing);
        expect(find.byType(OnTheRoadCard), findsNothing);
        expect(find.byKey(const Key('home_payments_row')), findsNothing);
        _expectLiteOnly(tester, '${role.name} home');
        // Lite never reads deliveries or the escrow for the home.
        verifyNever(
          () => deps.deliveryRepository.getDeliveriesByUser(
            any(),
            role: any(named: 'role'),
            statusFilter: any(named: 'statusFilter'),
          ),
        );
        verifyZeroInteractions(deps.escrowRepository);
      });
    }

    testWidgets('a trucker home reads no orders: a Lite trucker has none',
        (tester) async {
      tallView(tester);
      signIn(UserRole.trucker);

      await tester.pumpWidget(
        app(
          Scaffold(body: HomeScreen(onNavigateToTab: (_) {})),
          UserRole.trucker,
        ),
      );
      await settleReads(tester);

      verifyNever(
        () => deps.orderRepository
            .getOrdersByUser(any(), role: any(named: 'role')),
      );
    });
  });

  group('requests tab', () {
    for (final role in [UserRole.buyer, UserRole.farmer]) {
      testWidgets('${role.name}: requests with their value, no money state',
          (tester) async {
        tallView(tester);
        signIn(role);
        when(() => deps.orderBloc.state).thenReturn(
          OrdersLoaded(
            orders: [
              _request(OrderStatus.created),
              _request(OrderStatus.accepted)..orderId = 'order-002',
              _request(OrderStatus.settled)..orderId = 'order-003',
            ],
          ),
        );

        await tester.pumpWidget(
          app(const Scaffold(body: OrdersTabScreen()), role),
        );
        await settleReads(tester);

        expect(find.text('Requests'), findsWidgets);
        expect(find.text('Estimated value'), findsWidgets);
        _expectLiteOnly(tester, '${role.name} requests tab');
        verifyZeroInteractions(deps.escrowRepository);
      });
    }
  });

  group('requests tab eyebrow', () {
    // Shown when the session has no name to put there.
    for (final (role, text) in [
      (UserRole.buyer, 'Track your requests'),
      (UserRole.farmer, 'Answer incoming requests'),
    ]) {
      testWidgets('${role.name}: speaks of requests, not orders',
          (tester) async {
        tallView(tester);
        signIn(role, userName: '');
        when(() => deps.orderBloc.state)
            .thenReturn(const OrdersLoaded(orders: []));

        await tester.pumpWidget(
          app(const Scaffold(body: OrdersTabScreen()), role),
        );
        await settleReads(tester);

        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text && (w.data ?? '').toLowerCase() == text.toLowerCase(),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('rders'), findsNothing);
      });
    }
  });

  group('profile', () {
    for (final role in UserRole.values) {
      testWidgets('${role.name}: no Fayda row, no Money section',
          (tester) async {
        tallView(tester);
        signIn(role);
        final storage = _MockSecureStorage();
        when(() => storage.read(key: any(named: 'key')))
            .thenAnswer((_) async => null);

        await tester.pumpWidget(
          app(
            ProfileScreen(
              loadUser: (_) async => User()
                ..userId = _userIdOf(role)
                ..phoneNumber = '+251911234567'
                ..name = 'Almaz Bekele'
                ..role = role
                ..woreda = 'Adama'
                ..isVerified = true
                ..faydaVerified = true
                ..createdAt = DateTime.utc(2026, 9)
                ..updatedAt = DateTime.utc(2026, 9)
                ..version = 1,
              appLockService:
                  AppLockService(gate: _FakeGate(), storage: storage),
            ),
            role,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('profile_verify_fayda')), findsNothing);
        expect(find.text('Verified'), findsNothing);
        expect(find.byKey(const Key('profile_delete_account')), findsOneWidget);
        _expectLiteOnly(tester, '${role.name} profile');
      });
    }
  });

  group('crop detail', () {
    testWidgets('a buyer sends a request, calls or messages', (tester) async {
      tallView(tester);
      signIn(UserRole.buyer);

      await tester.pumpWidget(
        app(
          CropListingDetailScreen(
            listing: _listing(),
            currentUserId: buyerId,
            currentUserRole: UserRole.buyer,
            // What the full app uses to suggest transport: ignored in Lite.
            deliveryWoreda: 'Addis Ababa',
            preselectedTrip: _trip(),
          ),
          UserRole.buyer,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ListingContactActions), findsOneWidget);
      expect(find.byKey(const Key('lite_listing_call')), findsOneWidget);
      expect(find.byKey(const Key('lite_listing_message')), findsOneWidget);
      expect(find.text('Send request'), findsOneWidget);
      expect(
        find.byKey(const Key('crop_detail_place_order_no_transport')),
        findsNothing,
      );
      // The number is never on the page before a reveal.
      expect(find.textContaining('+251'), findsNothing);
      verifyNever(() => deps.tripRepository.getOpenTrips());
      _expectLiteOnly(tester, 'buyer crop detail');
    });

    testWidgets('a listing that is no longer active offers no contact',
        (tester) async {
      tallView(tester);
      signIn(UserRole.buyer);

      await tester.pumpWidget(
        app(
          CropListingDetailScreen(
            listing: _listing()..status = ListingStatus.sold,
            currentUserId: buyerId,
            currentUserRole: UserRole.buyer,
          ),
          UserRole.buyer,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ListingContactActions), findsNothing);
    });

    testWidgets('the farmer sees no Call or Message on their own listing',
        (tester) async {
      tallView(tester);
      signIn(UserRole.farmer);

      await tester.pumpWidget(
        app(
          CropListingDetailScreen(
            listing: _listing(),
            currentUserId: farmerId,
            currentUserRole: UserRole.farmer,
          ),
          UserRole.farmer,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ListingContactActions), findsNothing);
      expect(find.text('Send request'), findsNothing);
      _expectLiteOnly(tester, 'farmer crop detail');
    });
  });

  group('trip detail', () {
    Future<void> pumpTrip(WidgetTester tester, UserRole role) async {
      tallView(tester);
      signIn(role);
      await tester.pumpWidget(app(TripDetailScreen(trip: _trip()), role));
      await tester.pumpAndSettle();
    }

    testWidgets('a buyer calls or messages, with no booking action',
        (tester) async {
      await pumpTrip(tester, UserRole.buyer);

      expect(find.byType(ListingContactActions), findsOneWidget);
      expect(find.byType(TripBuyerActions), findsNothing);
      expect(find.textContaining('+251'), findsNothing);
      _expectLiteOnly(tester, 'buyer trip detail');
    });

    testWidgets('a trip that is no longer open offers no contact',
        (tester) async {
      tallView(tester);
      signIn(UserRole.buyer);
      await tester.pumpWidget(
        app(
          TripDetailScreen(trip: _trip()..status = TripStatus.cancelled),
          UserRole.buyer,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ListingContactActions), findsNothing);
    });

    testWidgets('the trucker can only cancel their own trip', (tester) async {
      await pumpTrip(tester, UserRole.trucker);

      expect(find.byType(ListingContactActions), findsNothing);
      expect(find.byType(TripBookingsSection), findsNothing);
      expect(find.text('Start Trip'), findsNothing);
      expect(find.text('Booked'), findsNothing);
      expect(find.text('Cancel Trip'), findsOneWidget);
      _expectLiteOnly(tester, 'trucker trip detail');
    });

    testWidgets('a farmer who opens a trip gets no contact', (tester) async {
      await pumpTrip(tester, UserRole.farmer);

      expect(find.byType(ListingContactActions), findsNothing);
      _expectLiteOnly(tester, 'farmer trip detail');
    });
  });

  testWidgets('send request: a value, the note and the disclaimer',
      (tester) async {
    tallView(tester, width: 1000);
    signIn(UserRole.buyer);
    when(() => deps.orderBloc.state).thenReturn(const OrderInitial());

    await tester.pumpWidget(
      app(
        PlaceOrderScreen(
          listing: _listing(),
          farmerName: 'Kedir Hassen',
          selectedTrip: _trip(),
        ),
        UserRole.buyer,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('place_order_all')));
    await tester.pump();

    expect(find.text('Send request'), findsNWidgets(2));
    expect(find.byKey(const Key('lite_disclaimer')), findsOneWidget);
    expect(find.textContaining('Dawit'), findsNothing);
    _expectLiteOnly(tester, 'send request');
  });

  group('request detail', () {
    Future<void> pumpRequest(
      WidgetTester tester,
      UserRole role,
      OrderStatus status,
    ) async {
      tallView(tester, width: 1000);
      signIn(role);
      when(() => deps.orderBloc.state)
          .thenReturn(SingleOrderLoaded(order: _request(status)));
      await tester.pumpWidget(
        app(const OrderDetailScreen(orderId: 'order-001'), role),
      );
      await tester.pumpAndSettle();
    }

    for (final status in [
      OrderStatus.created,
      OrderStatus.accepted,
      OrderStatus.settled,
      OrderStatus.rejected,
      OrderStatus.cancelled,
    ]) {
      for (final role in [UserRole.buyer, UserRole.farmer]) {
        testWidgets('${role.name}, ${status.name}', (tester) async {
          await pumpRequest(tester, role, status);

          expect(find.byKey(const Key('lite_request_note')), findsOneWidget);
          _expectLiteOnly(tester, '${role.name} request, ${status.name}');
          verifyZeroInteractions(deps.escrowRepository);
          verifyZeroInteractions(deps.deliveryRepository);
        });
      }
    }

    testWidgets('a trucker has no part in a request', (tester) async {
      await pumpRequest(tester, UserRole.trucker, OrderStatus.accepted);

      expect(find.byKey(const Key('lite_request_note')), findsNothing);
      expect(find.byKey(const Key('order_contact_farmer')), findsNothing);
      expect(find.byKey(const Key('order_contact_buyer')), findsNothing);
    });
  });
}
