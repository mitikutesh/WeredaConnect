import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/contact/data/contact_reveal_repository.dart';
import 'package:wereda_connect/features/contact/data/revealed_contact_store.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_event.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';
import 'package:wereda_connect/features/order/presentation/screens/order_detail_screen.dart';
import 'package:wereda_connect/features/rating/domain/repositories/base_rating_repository.dart';
import 'package:wereda_connect/features/rating/presentation/bloc/rating_bloc.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/l10n/fallback_material_localizations.dart';

class _MockOrderBloc extends Mock implements OrderBloc {}

class _MockAuthBloc extends Mock implements AuthBloc {}

class _MockRatingBloc extends Mock implements RatingBloc {}

class _MockRatingRepository extends Mock implements BaseRatingRepository {}

class _MockRevealRepository extends Mock implements ContactRevealRepository {}

class _FakeOrderEvent extends Fake implements OrderEvent {}

const _tokens = AuthTokens(
  accessToken: 'access',
  refreshToken: 'refresh',
  idToken: 'id',
);

Order _request(OrderStatus status, {String? cancelReason}) => Order()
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
  ..cancelReason = cancelReason
  ..createdAt = DateTime.utc(2026, 12, 20)
  ..version = 3
  ..buyerPhone = '+251911000001'
  ..farmerPhone = '+251911000002';

/// Words that belong to the full app only: money held by the platform,
/// identity checks, deliveries and codes.
const _fullAppWords = [
  'escrow',
  'Escrow',
  'Fayda',
  'Pay ',
  'Payment',
  'payment is',
  'Wallet',
  'refund',
  'money back',
  'Delivery',
  'delivery',
  'QR',
  'commission',
  'Commission',
  'Collect it myself',
];

/// WC-281, `specs/contracts/lite-mode.md` section 2: the request page shows
/// each side exactly what it can do, contact from the start, and no money.
void main() {
  late _MockOrderBloc orderBloc;
  late _MockRevealRepository reveal;
  late _MockAuthBloc authBloc;
  late _MockRatingBloc ratingBloc;
  late List<OrderEvent> sent;
  final en = lookupAppLocalizations(const Locale('en'));

  setUpAll(() => registerFallbackValue(_FakeOrderEvent()));

  setUp(() {
    Environment.debugLiteOverride = true;
    orderBloc = _MockOrderBloc();
    authBloc = _MockAuthBloc();
    ratingBloc = _MockRatingBloc();
    sent = [];
    final ratingRepo = _MockRatingRepository();
    when(() => ratingBloc.repository).thenReturn(ratingRepo);
    when(() => ratingBloc.stream).thenAnswer((_) => const Stream.empty());
    when(
      () => ratingRepo.hasRated(
        orderId: any(named: 'orderId'),
        rateeId: any(named: 'rateeId'),
      ),
    ).thenAnswer((_) async => false);
    when(() => orderBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => orderBloc.add(any())).thenAnswer((inv) {
      sent.add(inv.positionalArguments.first as OrderEvent);
    });
    when(() => orderBloc.isClosed).thenReturn(false);
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
  });

  tearDown(() => Environment.debugLiteOverride = null);

  setUp(() {
    reveal = _MockRevealRepository();
    when(
      () => reveal.cached(
        userId: any(named: 'userId'),
        listingType: any(named: 'listingType'),
        listingId: any(named: 'listingId'),
      ),
    ).thenAnswer((_) async => null);
    when(() => reveal.disclaimerSeen(any())).thenAnswer((_) async => true);
    when(
      () => reveal.reveal(
        userId: any(named: 'userId'),
        listingType: any(named: 'listingType'),
        listingId: any(named: 'listingId'),
      ),
    ).thenAnswer(
      (_) async => const RevealedContact(
        ownerId: 'farmer-001',
        displayName: 'Farmer Fikru',
        phone: '+251911000002',
      ),
    );
  });

  Future<void> show(
    WidgetTester tester,
    Order order,
    UserRole role,
    String userId,
  ) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    when(() => authBloc.state).thenReturn(
      AuthAuthenticated(userId: userId, tokens: _tokens, role: role),
    );
    when(() => orderBloc.state).thenReturn(SingleOrderLoaded(order: order));
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          RepositoryProvider<ContactRevealRepository>.value(value: reveal),
          BlocProvider<OrderBloc>.value(value: orderBloc),
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<RatingBloc>.value(value: ratingBloc),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            FallbackMaterialLocalizationsDelegate(),
            GlobalWidgetsLocalizations.delegate,
            FallbackCupertinoLocalizationsDelegate(),
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: OrderDetailScreen(orderId: 'order-001'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    sent.clear();
  }

  void expectNoFullAppWords() {
    for (final word in _fullAppWords) {
      expect(find.textContaining(word), findsNothing, reason: word);
    }
  }

  group('farmer', () {
    testWidgets('answers a new request and can call or message first',
        (tester) async {
      await show(
        tester,
        _request(OrderStatus.created),
        UserRole.farmer,
        'farmer-001',
      );

      expect(find.byKey(const Key('lite_request_accept')), findsOneWidget);
      expect(find.byKey(const Key('lite_request_decline')), findsOneWidget);
      // Lite says Decline, as its confirmation and notifications do.
      expect(
        find.descendant(
          of: find.byKey(const Key('lite_request_decline')),
          matching: find.text(en.truckerDeclineRequest),
        ),
        findsOneWidget,
      );
      expect(find.text(en.rejectOrder), findsNothing);
      expect(find.byKey(const Key('lite_request_cancel')), findsNothing);
      expect(find.byKey(const Key('lite_request_complete')), findsNothing);
      expect(find.text(en.liteRequestCreatedFarmerNote), findsOneWidget);
      expect(find.text(en.liteRequestWaitingForYourAnswer), findsOneWidget);
      // lite-mode.md 1.1.0: Message now, Call once accepted.
      expect(find.byKey(const Key('order_contact_buyer')), findsOneWidget);
      expect(find.byKey(const Key('order_contact_call')), findsNothing);
      expect(find.text('8,500 ETB'), findsOneWidget);
      expectNoFullAppWords();

      await tester.tap(find.byKey(const Key('lite_request_accept')));
      expect(sent.single, isA<AcceptOrder>());
    });

    testWidgets('declines with a reason', (tester) async {
      await show(
        tester,
        _request(OrderStatus.created),
        UserRole.farmer,
        'farmer-001',
      );

      await tester.tap(find.byKey(const Key('lite_request_decline')));
      await tester.pumpAndSettle();
      expect(find.text(en.liteDeclineRequestNote), findsOneWidget);
      expect(find.text(en.farmerRejectRefundNote), findsNothing);
      await tester.tap(find.text(en.declineReasonPrice));
      await tester.pumpAndSettle();

      final reject = sent.whereType<RejectOrder>().single;
      expect(reject.declineReason, 'price');
    });

    testWidgets('completes or cancels an accepted request', (tester) async {
      await show(
        tester,
        _request(OrderStatus.accepted),
        UserRole.farmer,
        'farmer-001',
      );

      expect(find.byKey(const Key('lite_request_accept')), findsNothing);
      expect(find.byKey(const Key('lite_request_cancel')), findsOneWidget);
      await tester.tap(find.byKey(const Key('lite_request_complete')));
      await tester.pumpAndSettle();
      expect(find.text(en.liteMarkCompletedConfirmBody), findsOneWidget);
      await tester.tap(find.byKey(const Key('lite_request_confirm')));
      await tester.pumpAndSettle();

      final complete = sent.whereType<CompleteOrder>().single;
      expect(complete.userId, 'farmer-001');
      expectNoFullAppWords();
    });

    testWidgets('rates the buyer of a completed request', (tester) async {
      await show(
        tester,
        _request(OrderStatus.settled),
        UserRole.farmer,
        'farmer-001',
      );

      expect(find.byKey(const Key('lite_rate_buyer')), findsOneWidget);
      expect(find.text(en.liteRequestCompletedNote), findsOneWidget);
      expect(find.byKey(const Key('order_contact_buyer')), findsOneWidget);
      expect(find.byKey(const Key('lite_request_cancel')), findsNothing);
      expectNoFullAppWords();
    });
  });

  group('buyer', () {
    testWidgets('withdraws a new request, and reaches the farmer',
        (tester) async {
      await show(
        tester,
        _request(OrderStatus.created),
        UserRole.buyer,
        'buyer-001',
      );

      expect(find.byKey(const Key('lite_request_accept')), findsNothing);
      expect(find.byKey(const Key('lite_request_complete')), findsNothing);
      expect(find.text(en.liteRequestCreatedBuyerNote), findsOneWidget);
      expect(find.text(en.liteRequestWaitingForFarmer), findsOneWidget);
      expect(find.byKey(const Key('order_contact_farmer')), findsOneWidget);
      expect(find.byKey(const Key('lite_disclaimer')), findsOneWidget);
      expectNoFullAppWords();

      // lite-mode.md 1.1.0: before the accept the request has no number;
      // Call reveals it from the request's crop listing.
      await tester.tap(find.byKey(const Key('order_contact_call')));
      await tester.pumpAndSettle();
      verify(
        () => reveal.reveal(
          userId: 'buyer-001',
          listingType: 'crop',
          listingId: 'listing-001',
        ),
      ).called(1);
      expect(find.text('+251911000002'), findsOneWidget);
      Navigator.of(tester.element(find.text('+251911000002'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('lite_request_cancel')));
      await tester.pumpAndSettle();
      // "Keep request" leaves it.
      await tester.tap(find.text(en.liteKeepRequest));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);

      await tester.tap(find.byKey(const Key('lite_request_cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lite_request_confirm')));
      await tester.pumpAndSettle();
      expect(sent.single, isA<CancelOrder>());
    });

    testWidgets('completes an accepted request', (tester) async {
      await show(
        tester,
        _request(OrderStatus.accepted),
        UserRole.buyer,
        'buyer-001',
      );

      expect(find.byKey(const Key('lite_request_complete')), findsOneWidget);
      expect(find.byKey(const Key('lite_request_cancel')), findsOneWidget);
      expect(find.text(en.liteRequestAcceptedNote), findsOneWidget);
      expectNoFullAppWords();
    });

    testWidgets('rates the farmer of a completed request', (tester) async {
      await show(
        tester,
        _request(OrderStatus.settled),
        UserRole.buyer,
        'buyer-001',
      );

      expect(find.text(en.liteRateFarmer), findsOneWidget);
      expect(find.text(en.rateFarmer), findsNothing);
      expect(find.text(en.rateTrucker), findsNothing);
      expect(find.byKey(const Key('lite_rate_buyer')), findsNothing);
    });

    final ended = <(OrderStatus, String?, String)>[
      (OrderStatus.rejected, null, en.liteRequestRejectedNote),
      (OrderStatus.cancelled, null, en.liteRequestCancelledNote),
      (OrderStatus.cancelled, 'request_expired', en.liteRequestExpiredNote),
      (
        OrderStatus.cancelled,
        'request_closed_unconfirmed',
        en.liteRequestClosedUnconfirmedNote,
      ),
      (
        OrderStatus.cancelled,
        'account_deleted',
        en.liteRequestAccountDeletedNote,
      ),
    ];
    for (final (status, reason, note) in ended) {
      testWidgets(
          'an ended request (${status.name}, $reason) says why, '
          'with no action and no contact', (tester) async {
        await show(
          tester,
          _request(status, cancelReason: reason),
          UserRole.buyer,
          'buyer-001',
        );

        expect(find.text(note), findsOneWidget);
        expect(find.byKey(const Key('order_contact_farmer')), findsNothing);
        expect(find.byKey(const Key('lite_request_cancel')), findsNothing);
        expect(find.byKey(const Key('lite_request_complete')), findsNothing);
        expectNoFullAppWords();
      });
    }
  });

  // An order made in the full app (dev data, or Lite installed over it).
  group('an older order', () {
    for (final status in [
      OrderStatus.pendingPayment,
      OrderStatus.funded,
      OrderStatus.delivered,
      OrderStatus.disputed,
    ]) {
      for (final (role, userId) in [
        (UserRole.buyer, 'buyer-001'),
        (UserRole.farmer, 'farmer-001'),
      ]) {
        testWidgets(
            '${status.name}, ${role.name}: a neutral note, no action, no '
            'contact, no escrow note', (tester) async {
          await show(tester, _request(status), role, userId);

          expect(find.text(en.liteOlderOrderNote), findsOneWidget);
          expect(find.text(en.liteRequestCancelledNote), findsNothing);
          expect(find.text(en.contactAfterEscrowNote), findsNothing);
          expect(find.text(en.contactAfterAcceptNote), findsNothing);
          for (final key in [
            'lite_request_accept',
            'lite_request_decline',
            'lite_request_complete',
            'lite_request_cancel',
            'order_contact_farmer',
            'order_contact_buyer',
            'lite_disclaimer',
          ]) {
            expect(find.byKey(Key(key)), findsNothing, reason: key);
          }
          expect(find.textContaining('scrow'), findsNothing);
        });
      }
    }
  });

  // lite-mode.md section 2 (1.1.1): a paid order of the full app that the
  // farmer accepted (or that was settled) has a request status. Its payment
  // mark makes it an older order: read-only, with the neutral note.
  group('an older order in a request status, with a payment mark', () {
    for (final status in [OrderStatus.accepted, OrderStatus.settled]) {
      for (final (role, userId) in [
        (UserRole.buyer, 'buyer-001'),
        (UserRole.farmer, 'farmer-001'),
      ]) {
        testWidgets(
            '${status.name}, ${role.name}: a neutral note, no action, no '
            'contact, no Lite disclaimer', (tester) async {
          await show(
            tester,
            _request(status)
              ..paymentVerifiedAt = DateTime.utc(2026, 11, 3)
              ..contactOpen = true,
            role,
            userId,
          );

          expect(find.text(en.liteOlderOrderNote), findsOneWidget);
          expect(find.text(en.liteOlderOrder), findsOneWidget);
          expect(find.text(en.liteRequestAcceptedNote), findsNothing);
          expect(find.text(en.liteRequestCompletedNote), findsNothing);
          for (final key in [
            'lite_request_accept',
            'lite_request_decline',
            'lite_request_complete',
            'lite_request_cancel',
            'order_contact_farmer',
            'order_contact_buyer',
            'lite_disclaimer',
          ]) {
            expect(find.byKey(Key(key)), findsNothing, reason: key);
          }
          expect(find.textContaining('scrow'), findsNothing);
        });
      }
    }
  });

  testWidgets('someone else sees no request', (tester) async {
    await show(
      tester,
      _request(OrderStatus.created),
      UserRole.farmer,
      'farmer-002',
    );

    expect(find.text(en.liteUnauthorizedRequest), findsOneWidget);
    expect(find.text(en.unauthorizedAccess), findsNothing);
    expect(find.byKey(const Key('lite_request_accept')), findsNothing);
  });
}
