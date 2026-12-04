import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/models/delivery.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/routing/app_router.dart';
import 'package:wereda_connect/core/utils/party_name.dart';
import 'package:wereda_connect/core/sync/connectivity_monitor.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_event.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_bloc.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_event.dart';
import 'package:wereda_connect/features/delivery_verification/domain/repositories/base_delivery_repository.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_state.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/screens/delivery_detail_screen.dart';
import 'package:wereda_connect/features/order/domain/repositories/base_order_repository.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_event.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';
import 'package:wereda_connect/features/order/presentation/screens/order_detail_screen.dart';
import 'package:wereda_connect/features/rating/domain/repositories/base_rating_repository.dart';
import 'package:wereda_connect/features/rating/presentation/bloc/rating_bloc.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/features/order/presentation/screens/payment_instructions_screen.dart';
import 'package:wereda_connect/shared/widgets/fw_detail_header.dart';

class MockOrderBloc extends Mock implements OrderBloc {}

class MockOrderRepository extends Mock implements BaseOrderRepository {}

class MockAuthBloc extends Mock implements AuthBloc {}

class MockDeliveryBloc extends Mock implements DeliveryBloc {}

class MockDeliveryRepository extends Mock implements BaseDeliveryRepository {}

class MockRatingBloc extends Mock implements RatingBloc {}

class MockRatingRepository extends Mock implements BaseRatingRepository {}

class MockMarketplaceSync extends Mock implements MarketplaceSync {}

class MockConnectivityMonitor extends Mock implements ConnectivityMonitor {}

class FakeOrderEvent extends Fake implements OrderEvent {}

class FakeOrderState extends Fake implements OrderState {}

class FakeAuthEvent extends Fake implements AuthEvent {}

class FakeAuthState extends Fake implements AuthState {}

class FakeDeliveryEvent extends Fake implements DeliveryEvent {}

class FakeDeliveryState extends Fake implements DeliveryState {}

const _testTokens = AuthTokens(
  accessToken: 'fake-access-token',
  refreshToken: 'fake-refresh-token',
  idToken: 'fake-id-token',
);

const _farmerId = 'farmer-001';
const _buyerId = 'buyer-001';
const _truckerId = 'trucker-001';
const _tripId = 'trip-001';

/// Build an accepted order. Callers toggle whether it carries a trip/trucker
/// to exercise the two delivery-creation paths.
Order _makeOrder({
  OrderStatus status = OrderStatus.accepted,
  String? tripId,
  String? truckerId,
  String? truckerName,
  DateTime? pickupDeadlineAt,
}) {
  return Order()
    ..orderId = 'order-001'
    ..listingId = 'listing-001'
    ..buyerId = _buyerId
    ..farmerId = _farmerId
    ..buyerName = 'Buyer Bee'
    ..farmerName = 'Farmer Fikru'
    ..cropType = 'teff'
    ..quantity = 100
    ..pricePerUnit = 85
    ..totalPrice = 8500
    ..status = status
    ..createdAt = DateTime(2026, 3, 10)
    ..version = 1
    ..tripId = tripId
    ..truckerId = truckerId
    ..truckerName = truckerName
    ..pickupDeadlineAt = pickupDeadlineAt;
}

/// A delivery of order-001 (self-pickup unless a trucker is given).
Delivery _makeDelivery({
  DeliveryStatus status = DeliveryStatus.pending,
  String orderId = 'order-001',
  String truckerId = '',
}) {
  return Delivery()
    ..deliveryId = 'delivery-001-abcd'
    ..tripId = 'delivery-001-abcd'
    ..orderId = orderId
    ..listingId = 'listing-001'
    ..farmerId = _farmerId
    ..farmerName = 'Farmer Fikru'
    ..truckerId = truckerId
    ..truckerName = ''
    ..buyerId = _buyerId
    ..buyerName = 'Buyer Bee'
    ..qrToken = ''
    ..deliveryType = truckerId.isEmpty ? 'self_pickup' : null
    ..status = status
    ..createdAt = DateTime(2026, 9, 29)
    ..updatedAt = DateTime(2026, 9, 29)
    ..version = 1;
}

void main() {
  late MockOrderBloc orderBloc;
  late MockAuthBloc authBloc;
  late MockDeliveryBloc deliveryBloc;
  late MockDeliveryRepository deliveryRepo;
  late StreamController<DeliveryState> deliveryStream;
  late Delivery? activeDelivery;
  late MockRatingBloc ratingBloc;

  setUpAll(() {
    registerFallbackValue(FakeOrderEvent());
    registerFallbackValue(FakeOrderState());
    registerFallbackValue(FakeAuthEvent());
    registerFallbackValue(FakeAuthState());
    registerFallbackValue(FakeDeliveryEvent());
    registerFallbackValue(FakeDeliveryState());
  });

  setUp(() {
    // The buyer's rate section reads what was already rated (nothing yet).
    ratingBloc = MockRatingBloc();
    final ratingRepo = MockRatingRepository();
    when(() => ratingBloc.repository).thenReturn(ratingRepo);
    when(() => ratingBloc.stream).thenAnswer((_) => const Stream.empty());
    when(
      () => ratingRepo.hasRated(
        orderId: any(named: 'orderId'),
        rateeId: any(named: 'rateeId'),
      ),
    ).thenAnswer((_) async => false);

    orderBloc = MockOrderBloc();
    authBloc = MockAuthBloc();
    deliveryBloc = MockDeliveryBloc();
    deliveryStream = StreamController<DeliveryState>.broadcast();

    when(() => orderBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => orderBloc.add(any())).thenReturn(null);

    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());

    when(() => deliveryBloc.state).thenReturn(const DeliveryInitial());
    when(() => deliveryBloc.stream).thenAnswer((_) => deliveryStream.stream);
    when(() => deliveryBloc.add(any())).thenReturn(null);

    // The order's delivery is looked up among the user's own deliveries.
    deliveryRepo = MockDeliveryRepository();
    activeDelivery = null;
    when(() => deliveryBloc.repository).thenReturn(deliveryRepo);
    when(
      () => deliveryRepo.findActiveDeliveryForOrder(
        any(),
        userId: any(named: 'userId'),
        role: any(named: 'role'),
        orderCreatedAt: any(named: 'orderCreatedAt'),
      ),
    ).thenAnswer((_) async => activeDelivery);
    when(
      () => deliveryRepo.persistQrNonce(
        deliveryId: any(named: 'deliveryId'),
        qrNonce: any(named: 'qrNonce'),
        userId: any(named: 'userId'),
      ),
    ).thenAnswer((_) async {});
  });

  tearDown(() {
    deliveryStream.close();
  });

  void stubAuth(UserRole role, String userId) {
    when(() => authBloc.state).thenReturn(
      AuthAuthenticated(
        userId: userId,
        tokens: _testTokens,
        role: role,
        userName: 'Signed-in User',
      ),
    );
  }

  Widget buildScreen(Order order, {Locale locale = const Locale('en')}) {
    when(() => orderBloc.state).thenReturn(SingleOrderLoaded(order: order));
    return MultiBlocProvider(
      providers: [
        BlocProvider<OrderBloc>.value(value: orderBloc),
        BlocProvider<AuthBloc>.value(value: authBloc),
        BlocProvider<DeliveryBloc>.value(value: deliveryBloc),
        BlocProvider<RatingBloc>.value(value: ratingBloc),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: const OrderDetailScreen(orderId: 'order-001'),
      ),
    );
  }

  group('OrderDetailScreen delivery-creation gating', () {
    testWidgets(
        'trucker sees "Create Delivery" and tapping dispatches CreateDelivery',
        (tester) async {
      stubAuth(UserRole.trucker, _truckerId);
      await tester.pumpWidget(
        buildScreen(
          _makeOrder(
            tripId: _tripId,
            truckerId: _truckerId,
            truckerName: 'Trucker Tesfaye',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Match on the label text, not the button type: `FilledButton.icon`'s
      // concrete runtime type differs across Flutter versions, so
      // `find.byType(FilledButton)` (exact-type) is not portable.
      final button = find.text('Create Delivery');
      expect(button, findsOneWidget);

      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();

      verify(() => deliveryBloc.add(any(that: isA<CreateDelivery>())))
          .called(1);
    });

    // FUP-130: an order without a real farmer name (empty, or an old row
    // holding the id) never sends the id as the delivery's farmerName.
    for (final stored in ['', '3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b']) {
      testWidgets(
          'trucker create with farmerName "$stored" sends an empty name, '
          'not an id', (tester) async {
        stubAuth(UserRole.trucker, _truckerId);
        await tester.pumpWidget(
          buildScreen(
            _makeOrder(
              tripId: _tripId,
              truckerId: _truckerId,
              truckerName: 'Trucker Tesfaye',
            )..farmerName = stored,
          ),
        );
        await tester.pumpAndSettle();

        final button = find.text('Create Delivery');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pump();

        final sent = verify(() => deliveryBloc.add(captureAny()))
            .captured
            .whereType<CreateDelivery>()
            .single;
        expect(sent.farmerName, '');
        expect(sent.farmerId, _farmerId);
      });
    }

    testWidgets(
        'buyer with no trucker sees "Collect it myself" once accepted '
        'and tapping dispatches CreateSelfPickupDelivery', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(_makeOrder()));
      await tester.pumpAndSettle();

      final button = find.text('Collect it myself');
      expect(button, findsOneWidget);

      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();

      verify(
        () => deliveryBloc.add(
          const CreateSelfPickupDelivery(
            orderId: 'order-001',
            listingId: 'listing-001',
            farmerId: _farmerId,
            farmerName: 'Farmer Fikru',
            buyerId: _buyerId,
            buyerName: 'Buyer Bee',
          ),
        ),
      ).called(1);
    });

    testWidgets('buyer does NOT see self-pickup when a trucker is assigned',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(
          _makeOrder(
            tripId: _tripId,
            truckerId: _truckerId,
            truckerName: 'Trucker Tesfaye',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Collect it myself'), findsNothing);
      expect(find.text('Create Delivery'), findsNothing);
    });

    testWidgets('trucker does NOT see "Create Delivery" without a trip',
        (tester) async {
      stubAuth(UserRole.trucker, _truckerId);
      // No trip on the order, so this trucker is not the assigned carrier and
      // cannot be authorized anyway — but assert the button is absent.
      await tester.pumpWidget(
        buildScreen(_makeOrder(truckerId: _truckerId)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Create Delivery'), findsNothing);
    });

    testWidgets('buyer sees no self-pickup before the farmer accepts',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(_makeOrder(status: OrderStatus.funded)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Collect it myself'), findsNothing);
    });
  });

  group('OrderDetailScreen with the order\'s delivery', () {
    testWidgets(
        'farmer of an accepted self-pickup order can show the pickup QR '
        'and open the delivery', (tester) async {
      stubAuth(UserRole.farmer, _farmerId);
      activeDelivery = _makeDelivery();
      await tester.pumpWidget(buildScreen(_makeOrder()));
      await tester.pumpAndSettle();

      expect(find.text('Show QR Code'), findsOneWidget);
      expect(find.text('Open delivery'), findsOneWidget);
      verify(
        () => deliveryRepo.findActiveDeliveryForOrder(
          'order-001',
          userId: _farmerId,
          role: 'farmer',
          // Lets web stop paging at deliveries older than the order.
          orderCreatedAt: DateTime(2026, 3, 10),
        ),
      ).called(1);
    });

    testWidgets('farmer sees no QR once the delivery is past pending',
        (tester) async {
      stubAuth(UserRole.farmer, _farmerId);
      activeDelivery =
          _makeDelivery(status: DeliveryStatus.pickedUp, truckerId: _truckerId);
      await tester.pumpWidget(
        buildScreen(_makeOrder(status: OrderStatus.pickupConfirmed)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Show QR Code'), findsNothing);
      expect(find.text('Open delivery'), findsOneWidget);
    });

    testWidgets(
        'buyer with a delivery already created sees "Open delivery", '
        'not "Collect it myself"', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      activeDelivery = _makeDelivery();
      await tester.pumpWidget(buildScreen(_makeOrder()));
      await tester.pumpAndSettle();

      expect(find.text('Collect it myself'), findsNothing);
      expect(find.text('Show QR Code'), findsNothing);
      expect(find.text('Open delivery'), findsOneWidget);

      await tester.ensureVisible(find.text('Open delivery'));
      await tester.tap(find.text('Open delivery'));
      await tester.pumpAndSettle();
      expect(find.byType(DeliveryDetailScreen), findsOneWidget);
    });

    testWidgets('trucker with a delivery already created cannot create another',
        (tester) async {
      stubAuth(UserRole.trucker, _truckerId);
      activeDelivery = _makeDelivery(truckerId: _truckerId);
      await tester.pumpWidget(
        buildScreen(
          _makeOrder(
            tripId: _tripId,
            truckerId: _truckerId,
            truckerName: 'Trucker Tesfaye',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Create Delivery'), findsNothing);
      expect(find.text('Open delivery'), findsOneWidget);
    });

    testWidgets('no live delivery for the order: the create is offered',
        (tester) async {
      // Cancelled and other orders' deliveries are filtered by the
      // repository (delivery_repository_test, web_delivery_repository_test).
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(_makeOrder()));
      await tester.pumpAndSettle();

      expect(find.text('Collect it myself'), findsOneWidget);
      expect(find.text('Open delivery'), findsNothing);
    });

    testWidgets(
        'a created delivery opens, and back on the order it is '
        '"Open delivery"', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(_makeOrder()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Collect it myself'));
      await tester.tap(find.text('Collect it myself'));
      await tester.pump();
      activeDelivery = _makeDelivery();
      deliveryStream.add(DeliveryCreated(delivery: _makeDelivery()));
      await tester.pumpAndSettle();
      expect(find.byType(DeliveryDetailScreen), findsOneWidget);

      // The delivery detail has no app bar: its back is the square button.
      await tester.tap(
        find.descendant(
          of: find.byType(DeliveryDetailScreen),
          matching: find.byType(FwBackButton),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Collect it myself'), findsNothing);
      expect(find.text('Open delivery'), findsOneWidget);
    });

    testWidgets(
        'the farmer\'s "Show QR Code" opens the QR, worded for the buyer',
        (tester) async {
      stubAuth(UserRole.farmer, _farmerId);
      activeDelivery = _makeDelivery();
      await tester.pumpWidget(buildScreen(_makeOrder()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Show QR Code'));
      await tester.tap(find.text('Show QR Code'));
      // Not pumpAndSettle: the QR spinner keeps animating while the device
      // key (secure storage) never answers in a widget test.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.text('Show this QR code to the buyer when they collect'),
        findsOneWidget,
      );
    });

    testWidgets(
        'a create refused because the order already has a delivery '
        'opens that delivery instead of doing nothing', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(_makeOrder()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Collect it myself'));
      await tester.tap(find.text('Collect it myself'));
      await tester.pump();
      // Created meanwhile (first tap, another device): the server refuses.
      activeDelivery = _makeDelivery();
      deliveryStream.add(
        const DeliveryError(
          message: 'SyncRejectedException: DELIVERY_VALIDATION: '
              'The order already has an active delivery.',
          code: 'generic',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DeliveryDetailScreen), findsOneWidget);
    });

    testWidgets('any other create failure shows an error', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(_makeOrder()));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Collect it myself'));
      await tester.tap(find.text('Collect it myself'));
      await tester.pump();
      deliveryStream.add(
        const DeliveryError(message: 'boom', code: 'generic'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Delivery operation failed'), findsOneWidget);
      expect(find.byType(DeliveryDetailScreen), findsNothing);
      // Still offered, so the buyer can try again.
      expect(find.text('Collect it myself'), findsOneWidget);
    });

    testWidgets(
        'delivery states from other screens are ignored until this '
        'screen creates one', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(_makeOrder()));
      await tester.pumpAndSettle();

      deliveryStream.add(const DeliveryError(message: 'x', code: 'generic'));
      await tester.pumpAndSettle();

      expect(find.text('Delivery operation failed'), findsNothing);
    });
  });

  group('OrderDetailScreen buyer payment actions (ESC-44)', () {
    const payLabels = ['Pay Now', 'Pay again', 'Continue payment'];

    for (final (status, label) in [
      (OrderStatus.created, 'Pay Now'),
      (OrderStatus.pendingPayment, 'Pay Now'),
      (OrderStatus.paymentFailed, 'Pay again'),
      (OrderStatus.paymentSubmitted, 'Continue payment'),
    ]) {
      testWidgets('buyer sees "$label" on a ${status.name} order',
          (tester) async {
        stubAuth(UserRole.buyer, _buyerId);
        await tester.pumpWidget(buildScreen(_makeOrder(status: status)));
        await tester.pumpAndSettle();

        expect(find.text(label), findsOneWidget);
        for (final other in payLabels.where((l) => l != label)) {
          expect(find.text(other), findsNothing);
        }
      });

      for (final (role, userId) in [
        (UserRole.farmer, _farmerId),
        (UserRole.trucker, _truckerId),
      ]) {
        testWidgets(
            '${role.name} sees no payment action on a ${status.name} '
            'order', (tester) async {
          stubAuth(role, userId);
          await tester.pumpWidget(
            buildScreen(
              _makeOrder(
                status: status,
                tripId: _tripId,
                truckerId: _truckerId,
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final label in payLabels) {
            expect(find.text(label), findsNothing);
          }
        });
      }
    }

    testWidgets('a funded order offers the buyer no payment action',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(_makeOrder(status: OrderStatus.funded)),
      );
      await tester.pumpAndSettle();

      for (final label in payLabels) {
        expect(find.text(label), findsNothing);
      }
    });

    // BUG-17: the payment knows the order's page is under it, so a paid
    // order closes the payment only (never the order's page too).
    testWidgets('Pay Now opens the payment over this page', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(_makeOrder(status: OrderStatus.created)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pay Now'));
      await tester.pumpAndSettle();

      final payment = tester.widget<PaymentInstructionsScreen>(
        find.byType(PaymentInstructionsScreen),
      );
      expect(payment.fromOrderDetail, isTrue);
    });
  });

  // BUG-22: the buyer sees what the total is made of, from the order's own
  // server fields. The farmer and the trucker keep their own card and never
  // see the buyer's commission.
  group('OrderDetailScreen price breakdown (BUG-22)', () {
    Order pricedOrder({bool withTrip = true}) => _makeOrder(
          status: OrderStatus.funded,
          tripId: withTrip ? _tripId : null,
          truckerId: withTrip ? _truckerId : null,
          truckerName: withTrip ? 'Trucker Tesfaye' : null,
        )
          ..cropCost = 2800
          ..transportCost = withTrip ? 120 : null
          ..commissionRate = 0.05
          ..commissionAmount = 140
          ..orderTotal = withTrip ? 3060 : 2940;

    const cropKey = Key('order_buyer_crop_cost');
    const transportKey = Key('order_buyer_transport_cost');
    const commissionKey = Key('order_buyer_commission');

    String amountOf(WidgetTester tester, Key key) =>
        tester.widget<FwMoneyRow>(find.byKey(key)).amount;

    testWidgets('buyer: crop, transport, commission and the total',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(pricedOrder()));
      await tester.pumpAndSettle();

      expect(amountOf(tester, cropKey), '2,800 ETB');
      expect(amountOf(tester, transportKey), '120 ETB');
      expect(amountOf(tester, commissionKey), '140 ETB');
      expect(
        find.descendant(
          of: find.byKey(const Key('order_buyer_total')),
          matching: find.text('3,060 ETB'),
        ),
        findsOneWidget,
      );
    });

    // The rate is negotiable per order: the label carries the order's own
    // rate, never a fixed 5%.
    testWidgets('the commission row names the order\'s own rate',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(
          pricedOrder()
            ..commissionRate = 0.025
            ..commissionAmount = 70
            ..orderTotal = 2990,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<FwMoneyRow>(find.byKey(commissionKey)).label,
        'Platform Commission · 2.5%',
      );
      expect(amountOf(tester, commissionKey), '70 ETB');
      expect(find.textContaining('5%)'), findsNothing);
    });

    testWidgets('buyer of a self-pickup order: no transport row',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(pricedOrder(withTrip: false)));
      await tester.pumpAndSettle();

      expect(find.byKey(cropKey), findsOneWidget);
      expect(find.byKey(transportKey), findsNothing);
      expect(find.byKey(commissionKey), findsOneWidget);
    });

    testWidgets('an order without the server split shows the total alone',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(_makeOrder(status: OrderStatus.funded)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('order_buyer_total')), findsOneWidget);
      expect(find.byKey(cropKey), findsNothing);
      expect(find.byKey(commissionKey), findsNothing);
    });

    for (final (role, userId) in [
      (UserRole.farmer, _farmerId),
      (UserRole.trucker, _truckerId),
    ]) {
      testWidgets('${role.name} sees no buyer breakdown and no commission',
          (tester) async {
        stubAuth(role, userId);
        await tester.pumpWidget(buildScreen(pricedOrder()));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('order_buyer_total')), findsNothing);
        expect(find.byKey(commissionKey), findsNothing);
        expect(find.text('140 ETB'), findsNothing);
        expect(find.text('3,060 ETB'), findsNothing);
      });
    }
  });

  group('OrderDetailScreen load failures', () {
    Widget failed(AppErrorCode code) {
      when(() => orderBloc.state)
          .thenReturn(OrderError(message: 'x', code: code));
      return MultiBlocProvider(
        providers: [
          BlocProvider<OrderBloc>.value(value: orderBloc),
          BlocProvider<AuthBloc>.value(value: authBloc),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: OrderDetailScreen(orderId: 'order-001'),
        ),
      );
    }

    // BUG-30: the server answers 403 for someone else's order.
    testWidgets("someone else's order says so, not \"an error occurred\"",
        (tester) async {
      stubAuth(UserRole.trucker, 'another-trucker');
      await tester.pumpWidget(failed(AppErrorCode.forbidden));
      await tester.pumpAndSettle();

      expect(
        find.text('You are not authorized to view this order.'),
        findsOneWidget,
      );
      expect(find.text('An error occurred'), findsNothing);
    });

    testWidgets('no connection says so', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(failed(AppErrorCode.network));
      await tester.pumpAndSettle();

      expect(find.text('No internet connection'), findsOneWidget);
    });
  });

  group('OrderDetailScreen cancel after a transport failure (ESC-06)', () {
    final passed = DateTime.now().toUtc().subtract(const Duration(hours: 1));
    final ahead = DateTime.now().toUtc().add(const Duration(days: 2));
    const buyerHint = 'The crops were not collected in time. You can cancel '
        'this order and get all your money back.';
    const partyHint = 'The crops were not collected in time. The buyer can '
        'now cancel this order.';

    Order truckOrder(DateTime? deadline) => _makeOrder(
          tripId: _tripId,
          truckerId: _truckerId,
          truckerName: 'Trucker Tesfaye',
          pickupDeadlineAt: deadline,
        );

    for (final (name, order) in [
      ('trucker order', () => truckOrder(passed)),
      ('self-pickup order', () => _makeOrder(pickupDeadlineAt: passed)),
    ]) {
      testWidgets('buyer of an accepted $name past its deadline can cancel',
          (tester) async {
        stubAuth(UserRole.buyer, _buyerId);
        await tester.pumpWidget(buildScreen(order()));
        await tester.pumpAndSettle();

        expect(find.text('Collect by'), findsOneWidget);
        expect(find.text(buyerHint), findsOneWidget);
        final cancel = find.text('Cancel Order');
        expect(cancel, findsOneWidget);

        await tester.ensureVisible(cancel);
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        expect(
          find.text('You get back everything you paid, including transport '
              'and the platform commission.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel Order').last);
        await tester.pump();

        verify(
          () => orderBloc.add(
            any(
              that: isA<CancelOrder>()
                  .having((e) => e.orderId, 'orderId', 'order-001'),
            ),
          ),
        ).called(1);
      });
    }

    testWidgets('buyer sees no Cancel before the pickup deadline',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(truckOrder(ahead)));
      await tester.pumpAndSettle();

      expect(find.text('Collect by'), findsOneWidget);
      expect(find.text('Cancel Order'), findsNothing);
      expect(find.text(buyerHint), findsNothing);
    });

    testWidgets('an accepted order without a deadline offers no Cancel',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(truckOrder(null)));
      await tester.pumpAndSettle();

      expect(find.text('Collect by'), findsNothing);
      expect(find.text('Cancel Order'), findsNothing);
    });

    for (final (role, userId) in [
      (UserRole.farmer, _farmerId),
      (UserRole.trucker, _truckerId),
    ]) {
      testWidgets(
          '${role.name} is told the buyer can cancel, but gets no Cancel',
          (tester) async {
        stubAuth(role, userId);
        await tester.pumpWidget(buildScreen(truckOrder(passed)));
        await tester.pumpAndSettle();

        expect(find.text('Collect by'), findsOneWidget);
        expect(find.text(partyHint), findsOneWidget);
        expect(find.text('Cancel Order'), findsNothing);
      });
    }

    testWidgets('a funded order still offers the buyer Cancel', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(_makeOrder(status: OrderStatus.funded)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cancel Order'), findsOneWidget);
      expect(find.text('Collect by'), findsNothing);
    });
  });

  group('OrderDetailScreen rating (ESC-09)', () {
    // The order follows its money after delivery; disbursing can last days
    // while a manual payout waits, so the buyer may rate during it.
    // Tall enough that the whole detail list is built (it is lazy).
    void tallView(WidgetTester tester) {
      tester.view.physicalSize = const Size(1000, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }

    for (final status in [
      OrderStatus.delivered,
      OrderStatus.disbursing,
      OrderStatus.settled,
    ]) {
      testWidgets('buyer can rate the farmer on a ${status.name} order',
          (tester) async {
        tallView(tester);
        stubAuth(UserRole.buyer, _buyerId);
        await tester.pumpWidget(buildScreen(_makeOrder(status: status)));
        await tester.pumpAndSettle();

        expect(find.text('Rate Farmer'), findsOneWidget);
      });
    }

    for (final status in [
      OrderStatus.inTransit,
      OrderStatus.disputed,
      OrderStatus.disputeResolved,
    ]) {
      testWidgets('buyer cannot rate a ${status.name} order', (tester) async {
        tallView(tester);
        stubAuth(UserRole.buyer, _buyerId);
        await tester.pumpWidget(buildScreen(_makeOrder(status: status)));
        await tester.pumpAndSettle();

        expect(find.text('Rate Farmer'), findsNothing);
      });
    }

    // ACC-03 + FUP-105: a deleted farmer reads as the localized "Deleted user"
    // on the order, and the buyer gets no Rate button for them (the server
    // refuses a rating of a deleted party).
    testWidgets('am: a deleted farmer reads in Amharic and cannot be rated',
        (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(
          _makeOrder(status: OrderStatus.settled)
            ..farmerName = deletedUserSentinel,
          locale: const Locale('am'),
        ),
      );
      await tester.pumpAndSettle();
      final am = lookupAppLocalizations(const Locale('am'));

      expect(find.text(am.deletedUser), findsOneWidget);
      expect(find.text(am.rateFarmer), findsNothing);
      expect(find.text(deletedUserSentinel), findsNothing);
    });

    // FUP-105: hide the Rate button for a deleted party on the order.
    testWidgets('buyer gets no Rate Farmer button for a deleted farmer',
        (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(
          _makeOrder(status: OrderStatus.settled)
            ..farmerName = deletedUserSentinel,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rate Farmer'), findsNothing);
    });

    // FUP-105: only the deleted party's button goes; a live party is still rated.
    testWidgets(
        'buyer gets no Rate Trucker button for a deleted trucker but still '
        'rates the farmer', (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(
          _makeOrder(
            status: OrderStatus.settled,
            truckerId: _truckerId,
            truckerName: deletedUserSentinel,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rate Trucker'), findsNothing);
      expect(find.text('Rate Farmer'), findsOneWidget);
    });

    testWidgets('the farmer never sees the rate section on a disbursing order',
        (tester) async {
      tallView(tester);
      stubAuth(UserRole.farmer, _farmerId);
      await tester.pumpWidget(
        buildScreen(_makeOrder(status: OrderStatus.disbursing)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rate Farmer'), findsNothing);
    });
  });

  // ESC-48: the parties reach each other here once the farmer accepted the
  // paid order, never before and never after the money went back.
  group('OrderDetailScreen contact (ESC-48)', () {
    void tallView(WidgetTester tester) {
      tester.view.physicalSize = const Size(1000, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }

    Order openOrder({
      OrderStatus status = OrderStatus.accepted,
      bool? contactOpen = true,
      bool withTrucker = true,
      bool withPhones = true,
    }) {
      final order = _makeOrder(
        status: status,
        tripId: withTrucker ? _tripId : null,
        truckerId: withTrucker ? _truckerId : null,
        truckerName: withTrucker ? 'Trucker Tesfaye' : null,
      )..contactOpen = contactOpen;
      if (withPhones) {
        order
          ..buyerPhone = '+251911000001'
          ..farmerPhone = '+251911000002'
          ..truckerPhone = withTrucker ? '+251911000003' : null;
      }
      return order;
    }

    // The contact card's rows (the board's name, role, Message and Call).
    const allButtons = ['Contact Buyer', 'Contact Farmer', 'Contact Trucker'];
    Finder contactRow(String label) => find.byKey(
          Key('order_contact_${label.split(' ').last.toLowerCase()}'),
        );
    const escrowNote = 'Contact opens after payment is held in escrow.';
    const acceptNote = 'Contact opens once the farmer accepts the order.';

    for (final (role, userId, expected) in [
      (UserRole.buyer, _buyerId, ['Contact Farmer', 'Contact Trucker']),
      (UserRole.farmer, _farmerId, ['Contact Buyer', 'Contact Trucker']),
      (UserRole.trucker, _truckerId, ['Contact Buyer', 'Contact Farmer']),
    ]) {
      testWidgets('${role.name} sees the other two parties on an open order',
          (tester) async {
        tallView(tester);
        stubAuth(role, userId);
        await tester.pumpWidget(buildScreen(openOrder()));
        await tester.pumpAndSettle();

        for (final label in allButtons) {
          expect(
            contactRow(label),
            expected.contains(label) ? findsOneWidget : findsNothing,
            reason: label,
          );
        }
        expect(find.text(escrowNote), findsNothing);
      });
    }

    testWidgets('the sheet offers Call with the number and Message',
        (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(openOrder(status: OrderStatus.inTransit)),
      );
      await tester.pumpAndSettle();

      await tester.tap(contactRow('Contact Farmer'));
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      expect(find.text('+251911000002'), findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Call')),
        findsOneWidget,
      );
      expect(find.text('Send a message'), findsOneWidget);
    });

    testWidgets('open but no number on the device yet: Message only',
        (tester) async {
      tallView(tester);
      stubAuth(UserRole.farmer, _farmerId);
      await tester.pumpWidget(
        buildScreen(openOrder(contactOpen: null, withPhones: false)),
      );
      await tester.pumpAndSettle();

      await tester.tap(contactRow('Contact Buyer'));
      await tester.pumpAndSettle();

      expect(find.text('Phone number not available'), findsOneWidget);
      expect(find.text('Call'), findsNothing);
      expect(find.text('Send a message'), findsOneWidget);
    });

    // BuyerOrderDetailM: Message and Call on the party rows, by the rules
    // contact already follows (ESC-48). Call shows only with a number.
    group('Message and Call on the rows', () {
      final message = find.byKey(const Key('order_contact_message'));
      final call = find.byKey(const Key('order_contact_call'));

      for (final (role, userId) in [
        (UserRole.buyer, _buyerId),
        (UserRole.farmer, _farmerId),
        (UserRole.trucker, _truckerId),
      ]) {
        testWidgets('${role.name}, contact open with numbers: both, per party',
            (tester) async {
          tallView(tester);
          stubAuth(role, userId);
          await tester.pumpWidget(
            buildScreen(openOrder(status: OrderStatus.inTransit)),
          );
          await tester.pumpAndSettle();

          expect(message, findsNWidgets(2));
          expect(call, findsNWidgets(2));
          // The words under the round buttons; never a number on the page.
          expect(find.text('Message'), findsNWidgets(2));
          expect(find.text('Call'), findsNWidgets(2));
          expect(find.textContaining('+2519'), findsNothing);
        });

        testWidgets('${role.name}, contact open, no number yet: Message only',
            (tester) async {
          tallView(tester);
          stubAuth(role, userId);
          await tester.pumpWidget(
            buildScreen(openOrder(contactOpen: null, withPhones: false)),
          );
          await tester.pumpAndSettle();

          expect(message, findsNWidgets(2));
          expect(call, findsNothing);
        });

        testWidgets('${role.name}, paid but not accepted: neither',
            (tester) async {
          tallView(tester);
          stubAuth(role, userId);
          await tester.pumpWidget(
            buildScreen(
              openOrder(status: OrderStatus.funded, contactOpen: false),
            ),
          );
          await tester.pumpAndSettle();

          expect(message, findsNothing);
          expect(call, findsNothing);
          expect(find.textContaining('+2519'), findsNothing);
        });

        testWidgets('${role.name}, after a cancel: neither', (tester) async {
          tallView(tester);
          stubAuth(role, userId);
          await tester.pumpWidget(
            buildScreen(
              openOrder(status: OrderStatus.cancelled, contactOpen: false),
            ),
          );
          await tester.pumpAndSettle();

          expect(message, findsNothing);
          expect(call, findsNothing);
        });
      }

      testWidgets('Message opens the thread, Call the sheet with the number',
          (tester) async {
        tallView(tester);
        stubAuth(UserRole.buyer, _buyerId);
        await tester.pumpWidget(
          buildScreen(openOrder(withTrucker: false)),
        );
        await tester.pumpAndSettle();

        await tester.tap(call);
        await tester.pumpAndSettle();
        expect(find.text('+251911000002'), findsOneWidget);
      });
    });

    // SIM-33: a name field holding the user's id shows the role instead.
    testWidgets('a party whose name is an id reads as its role',
        (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      const id = '3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b';
      await tester.pumpWidget(
        buildScreen(openOrder(withTrucker: false)..farmerName = id),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining(id), findsNothing);
      expect(
        find.descendant(
          of: contactRow('Contact Farmer'),
          matching: find.text('Farmer'),
        ),
        findsWidgets,
      );

      await tester.tap(contactRow('Contact Farmer'));
      await tester.pumpAndSettle();
      expect(find.textContaining(id), findsNothing);
    });

    testWidgets('a self-pickup order has no trucker to contact',
        (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(buildScreen(openOrder(withTrucker: false)));
      await tester.pumpAndSettle();

      expect(contactRow('Contact Farmer'), findsOneWidget);
      expect(contactRow('Contact Trucker'), findsNothing);
    });

    for (final (status, note) in [
      (OrderStatus.created, escrowNote),
      (OrderStatus.pendingPayment, escrowNote),
      (OrderStatus.paymentSubmitted, escrowNote),
      (OrderStatus.paymentFailed, escrowNote),
      (OrderStatus.funded, acceptNote),
    ]) {
      testWidgets('a ${status.name} order shows the note, no contact',
          (tester) async {
        tallView(tester);
        stubAuth(UserRole.farmer, _farmerId);
        // Even numbers left on the device stay hidden before the accept.
        await tester.pumpWidget(
          buildScreen(openOrder(status: status, contactOpen: null)),
        );
        await tester.pumpAndSettle();

        expect(find.text(note), findsOneWidget);
        for (final label in allButtons) {
          expect(contactRow(label), findsNothing, reason: label);
        }
      });
    }

    for (final status in [
      OrderStatus.cancelled,
      OrderStatus.rejected,
      OrderStatus.disputeResolved,
    ]) {
      testWidgets('a ${status.name} order shows no contact and no note',
          (tester) async {
        tallView(tester);
        stubAuth(UserRole.buyer, _buyerId);
        await tester.pumpWidget(
          buildScreen(openOrder(status: status, contactOpen: null)),
        );
        await tester.pumpAndSettle();

        for (final label in allButtons) {
          expect(contactRow(label), findsNothing, reason: label);
        }
        expect(find.text(escrowNote), findsNothing);
        expect(find.text(acceptNote), findsNothing);
      });
    }

    testWidgets(
        'an open order without numbers on the device is read once from the '
        'server, then reloaded', (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      final order = openOrder(contactOpen: null, withPhones: false);
      final sync = MockMarketplaceSync();
      when(() => sync.pullOrder('order-001'))
          .thenAnswer((_) async => openOrder());
      final states = StreamController<OrderState>.broadcast();
      addTearDown(states.close);
      when(() => orderBloc.stream).thenAnswer((_) => states.stream);
      when(() => orderBloc.isClosed).thenReturn(false);

      await tester.pumpWidget(
        Provider<MarketplaceSync?>.value(
          value: sync,
          child: buildScreen(order),
        ),
      );
      states.add(SingleOrderLoaded(order: order));
      await tester.pumpAndSettle();
      states.add(SingleOrderLoaded(order: order));
      await tester.pumpAndSettle();

      // ESC-23: the read on open is that one read.
      verify(() => sync.pullOrder('order-001')).called(1);
      // initState's load, then the reload after the pull.
      verify(() => orderBloc.add(any(that: isA<LoadOrderById>()))).called(2);
    });

    testWidgets(
        'an open order without numbers is read again once an unsent change '
        'that held the first read back is gone', (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      final order = openOrder(contactOpen: null, withPhones: false);
      final sync = MockMarketplaceSync();
      // The read on open sends nothing while a change waits (null).
      final answers = <Order?>[null, openOrder()];
      when(() => sync.pullOrder('order-001'))
          .thenAnswer((_) async => answers.removeAt(0));
      final states = StreamController<OrderState>.broadcast();
      addTearDown(states.close);
      when(() => orderBloc.stream).thenAnswer((_) => states.stream);
      when(() => orderBloc.isClosed).thenReturn(false);

      await tester.pumpWidget(
        Provider<MarketplaceSync?>.value(
          value: sync,
          child: buildScreen(order),
        ),
      );
      await tester.pumpAndSettle();
      states.add(SingleOrderLoaded(order: order));
      await tester.pumpAndSettle();
      states.add(SingleOrderLoaded(order: order));
      await tester.pumpAndSettle();

      verify(() => sync.pullOrder('order-001')).called(2);
      expect(answers, isEmpty);
    });

    testWidgets('an open order with its numbers is read once, on open (ESC-23)',
        (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      final sync = MockMarketplaceSync();
      when(() => sync.pullOrder('order-001'))
          .thenAnswer((_) async => openOrder());
      when(() => orderBloc.isClosed).thenReturn(false);
      final states = StreamController<OrderState>.broadcast();
      addTearDown(states.close);
      when(() => orderBloc.stream).thenAnswer((_) => states.stream);

      await tester.pumpWidget(
        Provider<MarketplaceSync?>.value(
          value: sync,
          child: buildScreen(openOrder()),
        ),
      );
      states.add(SingleOrderLoaded(order: openOrder()));
      await tester.pumpAndSettle();

      verify(() => sync.pullOrder('order-001')).called(1);
    });

    testWidgets('an admin override refund closes an open status',
        (tester) async {
      tallView(tester);
      stubAuth(UserRole.buyer, _buyerId);
      await tester.pumpWidget(
        buildScreen(
          openOrder(status: OrderStatus.inTransit, contactOpen: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Contact Farmer'), findsNothing);
      expect(find.textContaining('911000002'), findsNothing);
    });
  });

  // LT-11: the buyer and the farmer follow the truck from the order; the
  // trucker never gets the buyer's map here.
  group('OrderDetailScreen live trip (LT-11)', () {
    Order tripOrder({OrderStatus status = OrderStatus.inTransit}) => _makeOrder(
          status: status,
          tripId: _tripId,
          truckerId: _truckerId,
          truckerName: 'Trucker Tesfaye',
        );

    for (final (role, userId) in [
      (UserRole.buyer, _buyerId),
      (UserRole.farmer, _farmerId),
    ]) {
      testWidgets('${role.name} sees Live trip once the truck has the crop',
          (tester) async {
        stubAuth(role, userId);
        activeDelivery = _makeDelivery(
          status: DeliveryStatus.inTransit,
          truckerId: _truckerId,
        );
        await tester.pumpWidget(buildScreen(tripOrder()));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('order_delivery_live_trip')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('order_live_trip_hint')), findsNothing);
      });

      testWidgets('${role.name} is told where the map will be before pickup',
          (tester) async {
        stubAuth(role, userId);
        await tester.pumpWidget(
          buildScreen(tripOrder(status: OrderStatus.accepted)),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('order_live_trip_hint')), findsOneWidget);
        expect(
          find.byKey(const Key('order_delivery_live_trip')),
          findsNothing,
        );
      });
    }

    testWidgets('the trucker gets neither the button nor the hint',
        (tester) async {
      stubAuth(UserRole.trucker, _truckerId);
      activeDelivery = _makeDelivery(
        status: DeliveryStatus.inTransit,
        truckerId: _truckerId,
      );
      await tester.pumpWidget(buildScreen(tripOrder()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('order_delivery_live_trip')), findsNothing);
      expect(find.byKey(const Key('order_live_trip_hint')), findsNothing);
    });

    testWidgets('a self-pickup has no truck to follow', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      activeDelivery = _makeDelivery(status: DeliveryStatus.delivered);
      await tester.pumpWidget(
        buildScreen(_makeOrder(status: OrderStatus.delivered)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('order_delivery_live_trip')), findsNothing);
    });
  });

  // E-5 and E-6: an answer says whether it was sent or waits on the phone,
  // and an action that fails keeps the order on screen.
  group('OrderDetailScreen answers and failures', () {
    late StreamController<OrderState> orderStream;
    late MockConnectivityMonitor monitor;

    setUp(() {
      orderStream = StreamController<OrderState>.broadcast();
      when(() => orderBloc.stream).thenAnswer((_) => orderStream.stream);
      monitor = MockConnectivityMonitor();
      when(() => monitor.isConnected()).thenAnswer((_) async => true);
    });

    tearDown(() => orderStream.close());

    /// The detail pushed over a home page, as the orders list opens it.
    Future<void> openDetail(WidgetTester tester, Order order) async {
      when(() => orderBloc.state).thenReturn(SingleOrderLoaded(order: order));
      await tester.pumpWidget(
        Provider<ConnectivityMonitor>.value(
          value: monitor,
          child: MultiBlocProvider(
            providers: [
              BlocProvider<OrderBloc>.value(value: orderBloc),
              BlocProvider<AuthBloc>.value(value: authBloc),
              BlocProvider<DeliveryBloc>.value(value: deliveryBloc),
              BlocProvider<RatingBloc>.value(value: ratingBloc),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const OrderDetailScreen(orderId: 'order-001'),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    final en = lookupAppLocalizations(const Locale('en'));
    final hero = find.byKey(const Key('order_summary_hero'));

    testWidgets('a failed accept keeps the order and says why', (tester) async {
      stubAuth(UserRole.farmer, _farmerId);
      await openDetail(tester, _makeOrder(status: OrderStatus.funded));
      expect(hero, findsOneWidget);

      orderStream.add(const OrderLoading());
      await tester.pump();
      await tester.pump();
      expect(hero, findsOneWidget);
      expect(find.byKey(const Key('order_detail_busy')), findsOneWidget);

      orderStream.add(
        const OrderError(message: 'offline', code: AppErrorCode.network),
      );
      await tester.pump();
      await tester.pump();
      expect(hero, findsOneWidget);
      expect(find.byKey(const Key('order_detail_busy')), findsNothing);
      expect(
        find.text(localizeErrorCode(AppErrorCode.network, en)),
        findsOneWidget,
      );
    });

    testWidgets('while an action runs: no second answer, Back still works',
        (tester) async {
      stubAuth(UserRole.farmer, _farmerId);
      await openDetail(tester, _makeOrder(status: OrderStatus.funded));

      orderStream.add(const OrderLoading());
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('order_detail_busy')), findsOneWidget);

      clearInteractions(orderBloc);
      await tester.tap(find.text(en.acceptOrder), warnIfMissed: false);
      await tester.tap(find.text(en.rejectOrder), warnIfMissed: false);
      await tester.pump();
      verifyNever(() => orderBloc.add(any(that: isA<AcceptOrder>())));
      expect(find.text(en.farmerRejectRefundNote), findsNothing);

      await tester.tap(find.byType(FwBackButton).first);
      await tester.pumpAndSettle();
      expect(find.byType(OrderDetailScreen), findsNothing);
    });

    for (final (online, accepted, message) in [
      (true, true, en.orderAcceptedSent),
      (true, false, en.orderRejectedSent),
      (false, true, en.savedOnPhoneWillSend),
      (false, false, en.savedOnPhoneWillSend),
    ]) {
      testWidgets(
          '${accepted ? 'accept' : 'reject'} ${online ? 'online' : 'offline'}'
          ': "$message", back on the list', (tester) async {
        when(() => monitor.isConnected()).thenAnswer((_) async => online);
        stubAuth(UserRole.farmer, _farmerId);
        await openDetail(tester, _makeOrder(status: OrderStatus.funded));

        orderStream.add(
          accepted ? const OrderAccepted() : const OrderRejected(),
        );
        await tester.pumpAndSettle();

        expect(find.byType(OrderDetailScreen), findsNothing);
        expect(find.text(message), findsOneWidget);
      });
    }

    testWidgets('a trucker answer saved offline says it waits', (tester) async {
      when(() => monitor.isConnected()).thenAnswer((_) async => false);
      stubAuth(UserRole.trucker, _truckerId);
      await openDetail(
        tester,
        _makeOrder(
          status: OrderStatus.funded,
          tripId: _tripId,
          truckerId: _truckerId,
          truckerName: 'Trucker Tesfaye',
        ),
      );

      orderStream.add(const TruckerResponded(accepted: true));
      await tester.pumpAndSettle();

      expect(find.byType(OrderDetailScreen), findsOneWidget);
      expect(find.text(en.savedOnPhoneWillSend), findsOneWidget);
    });
  });

  // ESC-23: the order detail shows what the device holds at once and reads
  // the server's copy once behind it (mobile; web has no MarketplaceSync and
  // its order load is the server read).
  group('ESC-23 server read on open', () {
    late MockMarketplaceSync sync;

    setUp(() {
      sync = MockMarketplaceSync();
      when(() => orderBloc.isClosed).thenReturn(false);
    });

    Widget withSync(Widget child) =>
        Provider<MarketplaceSync?>.value(value: sync, child: child);

    Order trucked({OrderStatus status = OrderStatus.funded, int version = 1}) =>
        _makeOrder(
          status: status,
          tripId: _tripId,
          truckerId: _truckerId,
          truckerName: 'Trucker Tesfaye',
        )..version = version;

    List<LoadOrderById> loads() => verify(() => orderBloc.add(captureAny()))
        .captured
        .whereType<LoadOrderById>()
        .toList();

    for (final (role, userId) in [
      (UserRole.buyer, _buyerId),
      (UserRole.farmer, _farmerId),
      (UserRole.trucker, _truckerId),
    ]) {
      testWidgets(
          '${role.name}: the stored order shows while the read runs, then a '
          'quiet reload follows it', (tester) async {
        stubAuth(role, userId);
        final answer = Completer<Order?>();
        when(() => sync.pullOrder('order-001'))
            .thenAnswer((_) => answer.future);

        await tester.pumpWidget(withSync(buildScreen(trucked())));
        await tester.pump();

        // The read has not answered: the order is on screen, not a spinner,
        // and nothing is marked busy.
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byKey(const Key('order_detail_busy')), findsNothing);
        expect(
          find.byKey(const Key('order_detail_refresh')),
          findsOneWidget,
        );
        verify(() => sync.pullOrder('order-001')).called(1);

        answer.complete(trucked(status: OrderStatus.accepted, version: 2));
        await tester.pumpAndSettle();

        final added = loads();
        expect(added, hasLength(2));
        expect(added.first.quiet, isFalse, reason: 'the load on open');
        expect(added.last.quiet, isTrue, reason: 'the reload after the read');
        expect(added.last.orderId, 'order-001');
      });
    }

    testWidgets('the server row replaces the stored one on screen',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      final en = lookupAppLocalizations(const Locale('en'));
      final repo = MockOrderRepository();
      var stored = trucked();
      when(() => repo.getOrderById('order-001'))
          .thenAnswer((_) async => stored);
      final answer = Completer<Order?>();
      when(() => sync.pullOrder('order-001')).thenAnswer((_) async {
        final server = await answer.future;
        if (server != null) stored = server;
        return server;
      });
      final bloc = OrderBloc(repository: repo);
      addTearDown(bloc.close);

      await tester.pumpWidget(
        withSync(
          MultiBlocProvider(
            providers: [
              BlocProvider<OrderBloc>.value(value: bloc),
              BlocProvider<AuthBloc>.value(value: authBloc),
              BlocProvider<DeliveryBloc>.value(value: deliveryBloc),
              BlocProvider<RatingBloc>.value(value: ratingBloc),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: OrderDetailScreen(orderId: 'order-001'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('order_detail_refresh')),
        findsOneWidget,
      );
      expect(find.text(en.statusInTransit), findsNothing);

      answer.complete(trucked(status: OrderStatus.inTransit, version: 2));
      await tester.pumpAndSettle();

      expect(find.text(en.statusInTransit), findsWidgets);
      verify(() => sync.pullOrder('order-001')).called(1);
      // The load on open, then the quiet reload.
      verify(() => repo.getOrderById('order-001')).called(2);
    });

    testWidgets('an unsent change of the order: nothing is reloaded over it',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      // The pull answers null, without a request, while a change waits.
      when(() => sync.pullOrder('order-001')).thenAnswer((_) async => null);

      await tester.pumpWidget(withSync(buildScreen(trucked())));
      await tester.pumpAndSettle();

      verify(() => sync.pullOrder('order-001')).called(1);
      expect(loads().where((e) => e.quiet), isEmpty);
      expect(
        find.byKey(const Key('order_detail_refresh')),
        findsOneWidget,
      );
    });

    for (final (name, error) in <(String, Object)>[
      ('offline', const NetworkException()),
      ('a timeout', const TimeoutException()),
      ('a server error', const ServerException('boom', 500)),
      ('404, not on the server', const NotFoundException()),
      ('403, not a party', const AuthException('Forbidden', 403)),
    ]) {
      testWidgets('$name: the stored order stays, nothing is said',
          (tester) async {
        stubAuth(UserRole.farmer, _farmerId);
        when(() => sync.pullOrder('order-001')).thenThrow(error);

        await tester.pumpWidget(withSync(buildScreen(trucked())));
        await tester.pumpAndSettle();

        verify(() => sync.pullOrder('order-001')).called(1);
        expect(tester.takeException(), isNull);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(OrderDetailScreen), findsOneWidget);
        expect(
          find.byKey(const Key('order_detail_refresh')),
          findsOneWidget,
        );
        expect(loads().where((e) => e.quiet), isEmpty);
      });
    }

    testWidgets('one read per open, however often the order is loaded again',
        (tester) async {
      stubAuth(UserRole.buyer, _buyerId);
      final order = trucked();
      final states = StreamController<OrderState>.broadcast();
      addTearDown(states.close);
      when(() => orderBloc.stream).thenAnswer((_) => states.stream);
      when(() => sync.pullOrder('order-001')).thenAnswer((_) async => order);

      await tester.pumpWidget(withSync(buildScreen(order)));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        states.add(const OrderLoading());
        await tester.pump();
        states.add(SingleOrderLoaded(order: trucked()));
        await tester.pumpAndSettle();
      }

      verify(() => sync.pullOrder('order-001')).called(1);
    });

    testWidgets('pull to refresh reads the server again', (tester) async {
      stubAuth(UserRole.trucker, _truckerId);
      when(() => sync.pullOrder('order-001'))
          .thenAnswer((_) async => trucked());

      await tester.pumpWidget(withSync(buildScreen(trucked())));
      await tester.pumpAndSettle();
      verify(() => sync.pullOrder('order-001')).called(1);

      await tester.fling(
        find.byKey(const Key('order_detail_refresh')),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();

      verify(() => sync.pullOrder('order-001')).called(1);
      expect(loads().where((e) => e.quiet), hasLength(2));
    });

    testWidgets(
        'web (no MarketplaceSync): no extra read on open, pull to refresh '
        'loads the order again', (tester) async {
      stubAuth(UserRole.buyer, _buyerId);

      await tester.pumpWidget(
        Provider<MarketplaceSync?>.value(
          value: null,
          child: buildScreen(trucked()),
        ),
      );
      await tester.pumpAndSettle();
      expect(loads(), hasLength(1));

      await tester.fling(
        find.byKey(const Key('order_detail_refresh')),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();

      final added = loads();
      expect(added, hasLength(1));
      expect(added.single.quiet, isTrue);
    });
  });

  // FUP-687: the order's answers (accepted, rejected, cancelled) leave it.
  // On web its page may be under a route pushed over it meanwhile: the page
  // then stays, and reads the order again, so Back shows it as it is now.
  group('OrderDetailScreen answered on its web page under another route', () {
    for (final (name, answer) in [
      ('accepted', const OrderAccepted()),
      ('rejected', const OrderRejected()),
      ('cancelled', const OrderCancelled()),
    ]) {
      testWidgets('$name: the page stays and reads the order again',
          (tester) async {
        stubAuth(UserRole.farmer, _farmerId);
        final order = _makeOrder(status: OrderStatus.created);
        when(() => orderBloc.state).thenReturn(SingleOrderLoaded(order: order));
        final states = StreamController<OrderState>.broadcast();
        addTearDown(states.close);
        when(() => orderBloc.stream).thenAnswer((_) => states.stream);
        when(() => orderBloc.isClosed).thenReturn(false);
        final router = GoRouter(
          initialLocation: '/orders/order-001',
          routes: [
            GoRoute(
              path: '/orders',
              pageBuilder: (context, state) =>
                  webPageFor(state, const Text('orders')),
            ),
            GoRoute(
              path: '/orders/:orderId',
              pageBuilder: (context, state) => webPageFor(
                state,
                const OrderDetailScreen(orderId: 'order-001'),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider<OrderBloc>.value(value: orderBloc),
              BlocProvider<AuthBloc>.value(value: authBloc),
              BlocProvider<DeliveryBloc>.value(value: deliveryBloc),
              BlocProvider<RatingBloc>.value(value: ratingBloc),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final navigator =
            Navigator.of(tester.element(find.byType(OrderDetailScreen)));
        unawaited(
          navigator.push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('thread')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        clearInteractions(orderBloc);

        states.add(answer);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('thread'), findsOneWidget);
        verify(() => orderBloc.add(any(that: isA<LoadOrderById>()))).called(1);
        navigator.pop();
        await tester.pumpAndSettle();
        expect(find.byType(OrderDetailScreen), findsOneWidget);
        expect(router.state.matchedLocation, '/orders/order-001');
      });
    }
  });
}
