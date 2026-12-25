import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_executor.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/order/domain/repositories/base_order_repository.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/screens/order_detail_screen.dart';
import 'package:wereda_connect/features/rating/domain/repositories/base_rating_repository.dart';
import 'package:wereda_connect/features/rating/presentation/bloc/rating_bloc.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class _MockOrderRepository extends Mock implements BaseOrderRepository {}

class _MockAuthBloc extends Mock implements AuthBloc {}

class _MockRatingBloc extends Mock implements RatingBloc {}

class _MockRatingRepository extends Mock implements BaseRatingRepository {}

class _MockSyncExecutor extends Mock implements SyncExecutor {}

class _MockMarketplaceSync extends Mock implements MarketplaceSync {}

Order _request(OrderStatus status, {bool phones = false}) => Order()
  ..orderId = 'order-001'
  ..listingId = 'listing-001'
  ..buyerId = 'buyer-001'
  ..farmerId = 'farmer-001'
  ..buyerName = 'Buyer Bee'
  ..farmerName = 'Farmer Fikru'
  ..cropType = 'teff'
  ..quantity = 100
  ..pricePerUnit = 85
  ..totalPrice = 8500
  ..status = status
  ..createdAt = DateTime.utc(2026, 12, 20)
  ..version = 3
  ..contactOpen = phones ? true : null
  ..buyerPhone = phones ? '+251911000001' : null
  ..farmerPhone = phones ? '+251911000002' : null;

/// WC-281: on the phone the request page follows the sync queue. A request
/// whose create the server refused (the farmer blocked the buyer, the daily
/// limit) is removed from the phone, so its page closes instead of showing
/// a dead request; an accept that went up brings the buyer's number.
void main() {
  late _MockOrderRepository repository;
  late OrderBloc orderBloc;
  late _MockAuthBloc authBloc;
  late _MockRatingBloc ratingBloc;
  late _MockSyncExecutor executor;
  late _MockMarketplaceSync sync;
  late StreamController<SyncBatchResult> syncResults;
  Order? stored;

  setUp(() {
    Environment.debugLiteOverride = true;
    repository = _MockOrderRepository();
    stored = _request(OrderStatus.created);
    when(() => repository.getOrderById(any())).thenAnswer((_) async => stored);
    authBloc = _MockAuthBloc();
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
    ratingBloc = _MockRatingBloc();
    final ratings = _MockRatingRepository();
    when(() => ratingBloc.repository).thenReturn(ratings);
    when(() => ratingBloc.stream).thenAnswer((_) => const Stream.empty());
    executor = _MockSyncExecutor();
    syncResults = StreamController<SyncBatchResult>.broadcast();
    when(() => executor.onSyncResult).thenAnswer((_) => syncResults.stream);
    sync = _MockMarketplaceSync();
    when(() => sync.pullOrder(any())).thenAnswer((_) async => null);
  });

  tearDown(() async {
    Environment.debugLiteOverride = null;
    await syncResults.close();
  });

  Future<void> open(WidgetTester tester, UserRole role, String userId) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // Made inside the test's zone, so its events run under pump.
    orderBloc = OrderBloc(repository: repository);
    addTearDown(orderBloc.close);
    when(() => authBloc.state).thenReturn(
      AuthAuthenticated(
        userId: userId,
        tokens: const AuthTokens(
          accessToken: 'a',
          refreshToken: 'r',
          idToken: 'i',
        ),
        role: role,
      ),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<SyncExecutor>.value(value: executor),
          Provider<MarketplaceSync?>.value(value: sync),
          BlocProvider<OrderBloc>.value(value: orderBloc),
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<RatingBloc>.value(value: ratingBloc),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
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

  testWidgets('a request whose create was refused leaves its page',
      (tester) async {
    await open(tester, UserRole.buyer, 'buyer-001');
    expect(find.byKey(const Key('lite_request_cancel')), findsOneWidget);

    // ORDER_BLOCKED: the queue removed the request from the phone.
    stored = null;
    syncResults.add(
      const SyncBatchResult(
        total: 1,
        failed: 1,
        status: SyncBatchStatus.partial,
        operationErrors: {'op-1': 'ORDER_BLOCKED: not accepting requests'},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(OrderDetailScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a refused change puts the request back as the phone holds it',
      (tester) async {
    stored = _request(OrderStatus.accepted);
    await open(tester, UserRole.buyer, 'buyer-001');
    expect(find.byKey(const Key('lite_request_complete')), findsOneWidget);

    stored = _request(OrderStatus.created);
    syncResults.add(
      const SyncBatchResult(
        total: 1,
        failed: 1,
        status: SyncBatchStatus.partial,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(OrderDetailScreen), findsOneWidget);
    expect(find.byKey(const Key('lite_request_complete')), findsNothing);
  });

  testWidgets('the farmer gets Call once the accept has gone up',
      (tester) async {
    await open(tester, UserRole.farmer, 'farmer-001');
    expect(find.byKey(const Key('order_contact_call')), findsNothing);
    clearInteractions(sync);

    // Accepted on the phone: no number yet, the server holds it.
    stored = _request(OrderStatus.accepted);
    when(() => sync.pullOrder('order-001')).thenAnswer((_) async {
      stored = _request(OrderStatus.accepted, phones: true);
      return stored;
    });
    syncResults.add(
      const SyncBatchResult(total: 1, succeeded: 1),
    );
    await tester.pumpAndSettle();

    verify(() => sync.pullOrder('order-001')).called(1);
    expect(find.byKey(const Key('order_contact_call')), findsOneWidget);
  });

  testWidgets('an empty sync changes nothing', (tester) async {
    await open(tester, UserRole.buyer, 'buyer-001');
    clearInteractions(repository);

    syncResults.add(const SyncBatchResult());
    await tester.pumpAndSettle();

    verifyNever(() => repository.getOrderById(any()));
    expect(find.byType(OrderDetailScreen), findsOneWidget);
  });
}
