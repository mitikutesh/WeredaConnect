import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/buyer_intent.dart';
import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_bloc.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_event.dart';
import 'package:wereda_connect/features/order/domain/repositories/base_order_repository.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_event.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';
import 'package:wereda_connect/features/order/presentation/screens/place_order_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class _MockOrderBloc extends Mock implements OrderBloc {}

class _MockAuthBloc extends Mock implements AuthBloc {}

class _MockBuyerIntentBloc extends Mock implements BuyerIntentBloc {}

class _MockOrderRepository extends Mock implements BaseOrderRepository {}

class _FakeBuyerIntentEvent extends Fake implements BuyerIntentEvent {}

class _FakeOrderEvent extends Fake implements OrderEvent {}

/// WC-281: "Place Order" is "Send request" in Lite: no commission, no
/// escrow note, no transport, and the disclaimer on the page.
void main() {
  late _MockOrderBloc orderBloc;
  late _MockAuthBloc authBloc;
  late List<CreateOrder> created;
  final en = lookupAppLocalizations(const Locale('en'));

  setUpAll(() {
    registerFallbackValue(_FakeOrderEvent());
    registerFallbackValue(_FakeBuyerIntentEvent());
  });

  setUp(() {
    orderBloc = _MockOrderBloc();
    authBloc = _MockAuthBloc();
    created = [];
    when(() => orderBloc.state).thenReturn(const OrderInitial());
    when(() => orderBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => orderBloc.add(any())).thenAnswer((inv) {
      final event = inv.positionalArguments.first;
      if (event is CreateOrder) created.add(event);
    });
    when(() => authBloc.state).thenReturn(
      const AuthAuthenticated(
        userId: 'buyer-001',
        tokens: AuthTokens(
          accessToken: 'access',
          refreshToken: 'refresh',
          idToken: 'id',
        ),
        role: UserRole.buyer,
        userName: 'Meron Alemu',
      ),
    );
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
  });

  Future<void> open(
    WidgetTester tester, {
    Trip? trip,
    bool lite = true,
    BuyerIntent? intent,
    BuyerIntentBloc? intents,
    String? ownerTier,
  }) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<OrderBloc>.value(value: orderBloc),
          BlocProvider<AuthBloc>.value(value: authBloc),
          if (intents != null)
            BlocProvider<BuyerIntentBloc>.value(value: intents),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: PlaceOrderScreen(
            lite: lite,
            listing: CropListing()
              ..listingId = 'listing-001'
              ..farmerId = 'farmer-001'
              ..ownerTier = ownerTier
              ..cropType = 'lentils'
              ..quantity = 5
              ..pricePerKg = 60
              ..locationName = 'Bahir Dar',
            farmerName: 'Kedir',
            selectedTrip: trip,
            intent: intent,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('place_order_all')));
    await tester.pump();
  }

  Trip trip() => Trip()
    ..tripId = 'trip-001'
    ..truckerId = 'trucker-001'
    ..truckerName = 'Abebe'
    ..fromWoreda = 'Adama'
    ..toWoreda = 'Bishoftu'
    ..departureDate = DateTime.now().toUtc().add(const Duration(days: 2))
    ..capacity = 200
    ..remainingQuintals = 120
    ..pricePerQuintal = 150
    ..status = TripStatus.open;

  testWidgets('shows the request, its value and the disclaimer, no money rows',
      (tester) async {
    await open(tester);

    expect(find.text(en.liteSendRequest), findsNWidgets(2));
    expect(find.text(en.placeOrder), findsNothing);
    expect(find.text(en.liteEstimatedValue), findsOneWidget);
    expect(find.text('30,000 ETB'), findsOneWidget);
    expect(find.text(en.liteSendRequestNote), findsOneWidget);
    expect(find.text(en.liteDisclaimer), findsOneWidget);
    expect(find.text(en.placeOrderEscrowNote), findsNothing);
    expect(find.text(en.cropCost), findsNothing);
    expect(find.text(en.orderTotal), findsNothing);
    expect(find.textContaining('ommission'), findsNothing);
    expect(find.textContaining('scrow'), findsNothing);
  });

  testWidgets('a trip passed by the caller is left out', (tester) async {
    await open(tester, trip: trip());

    expect(find.textContaining('Abebe'), findsNothing);
    expect(find.text(en.transportCost), findsNothing);
    expect(find.text('30,000 ETB'), findsOneWidget);

    await tester.tap(find.byType(FilledButton));
    await tester.pump();

    final event = created.single;
    expect(event.tripId, isNull);
    expect(event.truckerId, isNull);
    expect(event.transportCost, isNull);
    expect(event.commissionRate, 0);
    expect(event.dropoffNote, isNull);
    expect(event.quantity, 500);
  });

  // On web inside the shell a snackbar is drawn by the outer scaffold, on
  // top of Send request, and it had no label for a screen reader.
  testWidgets('a send that failed is said over the button, with a label',
      (tester) async {
    final states = StreamController<OrderState>.broadcast();
    addTearDown(states.close);
    when(() => orderBloc.stream).thenAnswer((_) => states.stream);
    final handle = tester.ensureSemantics();
    await open(tester);

    states.add(
      const OrderError(message: 'offline', code: AppErrorCode.network),
    );
    await tester.pumpAndSettle();

    final error = find.byKey(const Key('place_order_send_error'));
    expect(error, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      tester.getSemantics(error),
      matchesSemantics(label: en.noInternetConnection, isLiveRegion: true),
    );
    // The button is under it, not covered, and can be tapped again.
    final button = find.byType(FilledButton);
    expect(
      tester.getRect(error).bottom,
      lessThanOrEqualTo(tester.getRect(button).top),
    );
    await tester.tap(button);
    await tester.pump();
    expect(created, hasLength(1));
    expect(error, findsNothing);
    handle.dispose();
  });

  testWidgets('the full app keeps the snackbar', (tester) async {
    final states = StreamController<OrderState>.broadcast();
    addTearDown(states.close);
    when(() => orderBloc.stream).thenAnswer((_) => states.stream);
    await open(tester, lite: false);

    states.add(
      const OrderError(message: 'offline', code: AppErrorCode.network),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('place_order_send_error')), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  // Its dialog speaks of paid orders, which Lite does not have.
  testWidgets('a farmer with a low reputation is not asked about in Lite',
      (tester) async {
    await open(tester, ownerTier: 'low');

    await tester.tap(find.byType(FilledButton));
    await tester.pump();

    expect(find.byType(AlertDialog), findsNothing);
    expect(created, hasLength(1));
  });

  testWidgets('the full app still asks before ordering from one',
      (tester) async {
    await open(tester, lite: false, ownerTier: 'low');

    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(created, isEmpty);
  });

  // The farmer may still decline: what the buyer looks for stays open.
  testWidgets('sending a request does not close the wanted crop it came from',
      (tester) async {
    Environment.debugLiteOverride = true;
    addTearDown(() => Environment.debugLiteOverride = null);
    final states = StreamController<OrderState>.broadcast();
    addTearDown(states.close);
    when(() => orderBloc.stream).thenAnswer((_) => states.stream);
    final repository = _MockOrderRepository();
    when(() => orderBloc.repository).thenReturn(repository);
    final order = Order()
      ..orderId = 'order-001'
      ..listingId = 'listing-001'
      ..buyerId = 'buyer-001'
      ..farmerId = 'farmer-001'
      ..buyerName = 'Meron Alemu'
      ..farmerName = 'Kedir'
      ..cropType = 'lentils'
      ..quantity = 500
      ..pricePerUnit = 60
      ..totalPrice = 30000
      ..status = OrderStatus.created
      ..createdAt = DateTime.utc(2026, 12, 20)
      ..version = 1;
    when(() => repository.getOrderById(any())).thenAnswer((_) async => order);
    final intents = _MockBuyerIntentBloc();
    when(() => intents.stream).thenAnswer((_) => const Stream.empty());
    final sent = <BuyerIntentEvent>[];
    when(() => intents.add(any())).thenAnswer(
      (inv) => sent.add(inv.positionalArguments.first as BuyerIntentEvent),
    );
    final intent = BuyerIntent()
      ..intentId = 'intent-1'
      ..buyerId = 'buyer-001'
      ..cropType = 'lentils'
      ..quantityNeeded = 5
      ..maxPricePerKg = 80
      ..deliveryWoreda = 'Adama'
      ..status = BuyerIntentStatus.active
      ..createdAt = DateTime.utc(2026, 12)
      ..updatedAt = DateTime.utc(2026, 12)
      ..version = 1;

    await open(tester, intent: intent, intents: intents);
    states.add(OrderCreated(order: order));
    await tester.pumpAndSettle();

    expect(sent.whereType<FulfillIntent>(), isEmpty);
    expect(sent.whereType<LogMatchOrderCreated>(), hasLength(1));
    expect(find.text(en.requestFulfilled), findsNothing);
  });

  testWidgets('the full app keeps Place Order and its money rows',
      (tester) async {
    await open(tester, lite: false);

    expect(find.text(en.placeOrder), findsNWidgets(2));
    expect(find.text(en.liteSendRequest), findsNothing);
    expect(find.text(en.placeOrderEscrowNote), findsOneWidget);
    expect(find.text(en.cropCost), findsOneWidget);
    expect(find.byKey(const Key('lite_disclaimer')), findsNothing);
  });
}
