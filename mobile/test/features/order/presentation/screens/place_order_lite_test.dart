import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_event.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';
import 'package:wereda_connect/features/order/presentation/screens/place_order_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class _MockOrderBloc extends Mock implements OrderBloc {}

class _MockAuthBloc extends Mock implements AuthBloc {}

class _FakeOrderEvent extends Fake implements OrderEvent {}

/// WC-281: "Place Order" is "Send request" in Lite: no commission, no
/// escrow note, no transport, and the disclaimer on the page.
void main() {
  late _MockOrderBloc orderBloc;
  late _MockAuthBloc authBloc;
  late List<CreateOrder> created;
  final en = lookupAppLocalizations(const Locale('en'));

  setUpAll(() => registerFallbackValue(_FakeOrderEvent()));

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

  Future<void> open(WidgetTester tester, {Trip? trip, bool lite = true}) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<OrderBloc>.value(value: orderBloc),
          BlocProvider<AuthBloc>.value(value: authBloc),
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
              ..cropType = 'lentils'
              ..quantity = 5
              ..pricePerKg = 60
              ..locationName = 'Bahir Dar',
            farmerName: 'Kedir',
            selectedTrip: trip,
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
