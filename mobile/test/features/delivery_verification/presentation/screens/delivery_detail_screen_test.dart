import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/database/schemas/crop_listing.dart';
import 'package:wereda_connect/core/database/schemas/delivery.dart';
import 'package:wereda_connect/features/delivery_verification/domain/repositories/base_delivery_repository.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_bloc.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_event.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_state.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/screens/delivery_detail_screen.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/screens/dispute_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';

class MockDeliveryBloc extends Mock implements DeliveryBloc {}

class MockDeliveryRepository extends Mock implements BaseDeliveryRepository {}

class FakeDeliveryEvent extends Fake implements DeliveryEvent {}

class FakeDeliveryState extends Fake implements DeliveryState {}

Delivery _makeDelivery({
  String deliveryId = 'delivery-001-abcd-efgh',
  DeliveryStatus status = DeliveryStatus.pending,
  LatLng? gpsPickup,
  LatLng? gpsDropoff,
  DateTime? pickedUpAt,
  DateTime? confirmedAt,
  String? disputeReason,
  String farmerId = 'farmer-001',
  String truckerId = 'trucker-001',
  String buyerId = 'buyer-001',
  String? deliveryType,
}) {
  return Delivery()
    ..deliveryId = deliveryId
    ..tripId = 'trip-001'
    ..listingId = 'listing-001'
    ..farmerId = farmerId
    ..farmerName = 'Abebe Kebede'
    ..truckerId = truckerId
    ..truckerName = 'Tadesse Worku'
    ..buyerId = buyerId
    ..buyerName = 'Mekonnen Tadesse'
    ..qrToken = 'test-token'
    ..deliveryType = deliveryType
    ..status = status
    ..gpsPickup = gpsPickup
    ..gpsDropoff = gpsDropoff
    ..pickedUpAt = pickedUpAt
    ..confirmedAt = confirmedAt
    ..disputeReason = disputeReason
    ..createdAt = DateTime(2026, 2, 20)
    ..updatedAt = DateTime(2026, 2, 20)
    ..version = 1;
}

void main() {
  late MockDeliveryBloc deliveryBloc;

  setUpAll(() {
    registerFallbackValue(FakeDeliveryEvent());
    registerFallbackValue(FakeDeliveryState());
  });

  setUp(() {
    deliveryBloc = MockDeliveryBloc();
    when(() => deliveryBloc.state).thenReturn(const DeliveryInitial());
    when(() => deliveryBloc.stream).thenAnswer((_) => const Stream.empty());
  });

  Widget buildTestWidget({
    required Delivery delivery,
    String currentUserId = 'farmer-001',
    bool? telebirrLive,
  }) {
    return BlocProvider<DeliveryBloc>.value(
      value: deliveryBloc,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: DeliveryDetailScreen(
          delivery: delivery,
          currentUserId: currentUserId,
          telebirrLive: telebirrLive,
        ),
      ),
    );
  }

  group('DeliveryDetailScreen', () {
    testWidgets('renders delivery ID in the header', (tester) async {
      final delivery = _makeDelivery();

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      // deliveryId.substring(0, 8) = 'delivery'
      expect(find.textContaining('delivery'), findsAtLeastNWidgets(1));
    });

    testWidgets(
        'buyer sees the self-pickup scan action on a self_pickup pending delivery',
        (tester) async {
      final delivery = _makeDelivery(
        truckerId: '',
        deliveryType: 'self_pickup',
      );

      await tester.pumpWidget(
        buildTestWidget(delivery: delivery, currentUserId: 'buyer-001'),
      );
      await tester.pumpAndSettle();

      // Without a local Isar escrow record (widget test), the gate falls back to
      // enabled and shows the self-pickup collect action.
      expect(find.text("Scan farmer's QR to collect"), findsOneWidget);
    });

    testWidgets(
        'buyer does NOT see the self-pickup scan action on a normal delivery',
        (tester) async {
      final delivery = _makeDelivery();

      await tester.pumpWidget(
        buildTestWidget(delivery: delivery, currentUserId: 'buyer-001'),
      );
      await tester.pumpAndSettle();

      expect(find.text("Scan farmer's QR to collect"), findsNothing);
    });

    testWidgets('renders participant info', (tester) async {
      final delivery = _makeDelivery();

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      expect(find.text('Farmer'), findsOneWidget);
      expect(find.text('Abebe Kebede'), findsOneWidget);
      expect(find.text('Trucker'), findsOneWidget);
      expect(find.text('Tadesse Worku'), findsOneWidget);
      expect(find.text('Buyer'), findsOneWidget);
      expect(find.text('Mekonnen Tadesse'), findsOneWidget);
    });

    testWidgets(
        'each party wears its own role colour, whoever is looking (trucker)',
        (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          delivery: _makeDelivery(),
          currentUserId: 'trucker-001',
        ),
      );
      await tester.pumpAndSettle();

      Color iconColour(IconData icon) =>
          tester.widget<Icon>(find.byIcon(icon)).color!;
      expect(iconColour(Icons.agriculture), RoleColors.farmer.primary);
      expect(iconColour(Icons.local_shipping), RoleColors.trucker.primary);
      expect(iconColour(Icons.store), RoleColors.buyer.primary);
    });

    testWidgets('renders status timeline steps', (tester) async {
      final delivery = _makeDelivery(status: DeliveryStatus.inTransit);

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      // The header pill names the status too, so look inside the card.
      final timeline = find.byKey(const Key('delivery_timeline'));
      expect(timeline, findsOneWidget);
      for (final step in ['Pending', 'Picked Up', 'In Transit', 'Delivered']) {
        expect(
          find.descendant(of: timeline, matching: find.text(step)),
          findsOneWidget,
        );
      }
      expect(find.text('Delivery Timeline'), findsOneWidget);
    });

    testWidgets('names the status in the header pill', (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          delivery: _makeDelivery(status: DeliveryStatus.inTransit),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('In Transit'), findsNWidgets(2));
    });

    testWidgets('shows GPS coordinates when gpsPickup is set', (tester) async {
      final gps = LatLng()
        ..latitude = 9.0192
        ..longitude = 38.7525;
      final delivery = _makeDelivery(
        status: DeliveryStatus.pickedUp,
        gpsPickup: gps,
        pickedUpAt: DateTime(2026, 2, 21),
      );

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      expect(find.textContaining('9.0192'), findsOneWidget);
      expect(find.textContaining('38.7525'), findsOneWidget);
    });

    testWidgets('shows "Not captured" when GPS is null', (tester) async {
      final delivery = _makeDelivery(
        status: DeliveryStatus.pickedUp,
        pickedUpAt: DateTime(2026, 2, 21),
      );

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      expect(find.text('Not captured'), findsOneWidget);
    });

    testWidgets('shows Show QR Code button for farmer with pending delivery',
        (tester) async {
      final delivery = _makeDelivery();

      await tester.pumpWidget(
        buildTestWidget(delivery: delivery),
      );
      await tester.pumpAndSettle();

      expect(find.text('Show QR Code'), findsOneWidget);
      expect(find.byIcon(Icons.qr_code), findsOneWidget);
    });

    testWidgets(
        'farmer of a pending self-pickup gets the QR, worded for the buyer',
        (tester) async {
      final delivery =
          _makeDelivery(truckerId: '', deliveryType: 'self_pickup');
      final repository = MockDeliveryRepository();
      when(() => deliveryBloc.repository).thenReturn(repository);
      when(
        () => repository.persistQrNonce(
          deliveryId: any(named: 'deliveryId'),
          qrNonce: any(named: 'qrNonce'),
          userId: any(named: 'userId'),
        ),
      ).thenAnswer((_) async {});

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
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
      expect(find.text('Show this QR code to the trucker'), findsNothing);
    });

    testWidgets('shows Confirm Pickup button for trucker with pending delivery',
        (tester) async {
      final delivery = _makeDelivery();

      await tester.pumpWidget(
        buildTestWidget(delivery: delivery, currentUserId: 'trucker-001'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Confirm Pickup'), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_scanner), findsOneWidget);
    });

    testWidgets(
        'shows Mark In Transit button for trucker with pickedUp delivery',
        (tester) async {
      final delivery = _makeDelivery(
        status: DeliveryStatus.pickedUp,
        pickedUpAt: DateTime(2026, 2, 21),
      );

      await tester.pumpWidget(
        buildTestWidget(delivery: delivery, currentUserId: 'trucker-001'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mark In Transit'), findsOneWidget);
    });

    testWidgets(
        'shows Confirm Delivery button for buyer with inTransit delivery',
        (tester) async {
      final delivery = _makeDelivery(status: DeliveryStatus.inTransit);

      await tester.pumpWidget(
        buildTestWidget(delivery: delivery, currentUserId: 'buyer-001'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Confirm Delivery'), findsOneWidget);
    });

    // T-3: the trucker shows the buyer the drop-off QR from pickup on; the
    // farmer and the buyer never get it.
    for (final status in [DeliveryStatus.pickedUp, DeliveryStatus.inTransit]) {
      testWidgets('the trucker gets Show drop-off QR on ${status.name}',
          (tester) async {
        await tester.pumpWidget(
          buildTestWidget(
            delivery: _makeDelivery(status: status),
            currentUserId: 'trucker-001',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('delivery_dropoff_qr')), findsOneWidget);
        expect(find.text('Show drop-off QR'), findsOneWidget);
      });

      for (final userId in ['farmer-001', 'buyer-001']) {
        testWidgets('$userId gets no drop-off QR on ${status.name}',
            (tester) async {
          await tester.pumpWidget(
            buildTestWidget(
              delivery: _makeDelivery(status: status),
              currentUserId: userId,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('delivery_dropoff_qr')), findsNothing);
        });
      }
    }

    testWidgets('no drop-off QR before pickup', (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          delivery: _makeDelivery(),
          currentUserId: 'trucker-001',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('delivery_dropoff_qr')), findsNothing);
    });

    // ESC-08: every party may cancel before pickup (the same screen on mobile
    // and web), nobody after.
    for (final userId in ['farmer-001', 'trucker-001', 'buyer-001']) {
      testWidgets('shows Cancel Delivery to $userId while pending',
          (tester) async {
        await tester.pumpWidget(
          buildTestWidget(delivery: _makeDelivery(), currentUserId: userId),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cancel Delivery'), findsOneWidget);
        expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);
      });

      testWidgets('hides Cancel Delivery from $userId once picked up',
          (tester) async {
        await tester.pumpWidget(
          buildTestWidget(
            delivery: _makeDelivery(status: DeliveryStatus.pickedUp),
            currentUserId: userId,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cancel Delivery'), findsNothing);
      });
    }

    testWidgets('shows Cancel Delivery to the buyer of a pending self-pickup',
        (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          delivery: _makeDelivery(truckerId: '', deliveryType: 'self_pickup'),
          currentUserId: 'buyer-001',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cancel Delivery'), findsOneWidget);
    });

    testWidgets('shows dispute section when status is disputed',
        (tester) async {
      final delivery = _makeDelivery(
        status: DeliveryStatus.disputed,
        disputeReason: 'Wrong quantity delivered',
        confirmedAt: DateTime(2026, 2, 21),
      );

      await tester.pumpWidget(
        buildTestWidget(delivery: delivery),
      );
      await tester.pumpAndSettle();

      expect(find.text('Disputed'), findsAtLeastNWidgets(1));
      expect(find.text('Wrong quantity delivered'), findsOneWidget);
    });

    testWidgets('renders Delivery Details section title', (tester) async {
      final delivery = _makeDelivery();

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      expect(find.text('Delivery Details'), findsOneWidget);
    });

    testWidgets('shows Pickup and Delivery section labels', (tester) async {
      final delivery = _makeDelivery();

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      // The boards' section labels are uppercase.
      expect(find.text('PICKUP'), findsOneWidget);
      expect(find.text('DELIVERY'), findsOneWidget);
    });

    testWidgets('names the crop and weight when the row carries them',
        (tester) async {
      final delivery = _makeDelivery()
        ..cropType = 'teff'
        ..quantity = 1500;

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      expect(find.text('Teff · 1,500 kg'), findsOneWidget);
      expect(find.textContaining('Delivery #'), findsNothing);
    });

    testWidgets('shows "Not yet picked up" when pickedUpAt is null',
        (tester) async {
      final delivery = _makeDelivery();

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      expect(find.text('Not yet picked up'), findsOneWidget);
    });

    testWidgets('shows "Not yet delivered" when confirmedAt is null',
        (tester) async {
      final delivery = _makeDelivery();

      await tester.pumpWidget(buildTestWidget(delivery: delivery));
      await tester.pumpAndSettle();

      expect(find.text('Not yet delivered'), findsOneWidget);
    });
  });

  // LT-11: the buyer and the farmer open the live trip from the delivery;
  // the trucker never gets the buyer's map here.
  group('DeliveryDetailScreen live trip (LT-11)', () {
    for (final status in [
      DeliveryStatus.pickedUp,
      DeliveryStatus.inTransit,
      DeliveryStatus.delivered,
    ]) {
      for (final userId in ['buyer-001', 'farmer-001']) {
        testWidgets('$userId sees Live trip on a ${status.name} delivery',
            (tester) async {
          await tester.pumpWidget(
            buildTestWidget(
              delivery: _makeDelivery(status: status),
              currentUserId: userId,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('delivery_live_trip')), findsOneWidget);
        });
      }

      testWidgets('the trucker sees no Live trip on a ${status.name} delivery',
          (tester) async {
        await tester.pumpWidget(
          buildTestWidget(
            delivery: _makeDelivery(status: status),
            currentUserId: 'trucker-001',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('delivery_live_trip')), findsNothing);
      });
    }

    testWidgets('nobody gets it before pickup or on a self-pickup',
        (tester) async {
      for (final delivery in [
        _makeDelivery(),
        _makeDelivery(
          status: DeliveryStatus.delivered,
          truckerId: '',
          deliveryType: 'self_pickup',
        ),
      ]) {
        await tester.pumpWidget(
          buildTestWidget(delivery: delivery, currentUserId: 'buyer-001'),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('delivery_live_trip')), findsNothing);
      }
    });
  });

  // FUP-19: an admin cancels a delivery after pickup (or a dispute
  // disposition does). The row keeps its pickup time; every party sees it
  // cancelled and gets no handoff, drop-off, cancel or live trip action.
  group('DeliveryDetailScreen cancelled after pickup (FUP-19)', () {
    for (final userId in ['farmer-001', 'trucker-001', 'buyer-001']) {
      testWidgets('$userId sees it cancelled, with no action left',
          (tester) async {
        await tester.pumpWidget(
          buildTestWidget(
            delivery: _makeDelivery(
              status: DeliveryStatus.cancelled,
              pickedUpAt: DateTime(2026, 11, 11, 7),
              gpsPickup: LatLng()
                ..latitude = 9.68
                ..longitude = 39.53,
            ),
            currentUserId: userId,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cancelled'), findsAtLeastNWidgets(1));
        expect(find.byKey(const Key('delivery_dropoff_qr')), findsNothing);
        expect(find.byKey(const Key('delivery_live_trip')), findsNothing);
        for (final action in [
          'Show QR Code',
          'Confirm Pickup',
          'Mark In Transit',
          'Confirm Delivery',
          'Cancel Delivery',
        ]) {
          expect(find.text(action), findsNothing, reason: action);
        }
      });
    }
  });

  // FUP-69: the delivery payment (the screen that calls
  // `POST /escrow/initiate`) is the buyer's, on a pending delivery, and only
  // on a demo build. A live Telebirr build never offers it: the server
  // refuses the path there (ESCROW_039) and the order is paid from its page.
  // The same screen runs on mobile and web.
  group('DeliveryDetailScreen delivery payment (FUP-69)', () {
    const payEntry = Key('delivery_escrow_pay');

    testWidgets('a demo build offers it to the buyer of a pending delivery',
        (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          delivery: _makeDelivery(),
          currentUserId: 'buyer-001',
          telebirrLive: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(payEntry), findsOneWidget);
    });

    testWidgets('a live build never offers it to the buyer', (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          delivery: _makeDelivery(),
          currentUserId: 'buyer-001',
          telebirrLive: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(payEntry), findsNothing);
      expect(find.text('Pay for Delivery'), findsNothing);
      // The buyer's other step on a pending delivery stays.
      expect(find.text('Cancel Delivery'), findsOneWidget);
    });

    testWidgets(
        'a live build keeps the self-pickup scan and drops only the payment',
        (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          delivery: _makeDelivery(truckerId: '', deliveryType: 'self_pickup'),
          currentUserId: 'buyer-001',
          telebirrLive: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(payEntry), findsNothing);
      expect(find.text("Scan farmer's QR to collect"), findsOneWidget);
    });

    for (final live in [false, true]) {
      for (final userId in ['farmer-001', 'trucker-001']) {
        testWidgets('$userId never gets it (live: $live)', (tester) async {
          await tester.pumpWidget(
            buildTestWidget(
              delivery: _makeDelivery(),
              currentUserId: userId,
              telebirrLive: live,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(payEntry), findsNothing);
        });
      }

      testWidgets('the buyer does not get it after pickup (live: $live)',
          (tester) async {
        await tester.pumpWidget(
          buildTestWidget(
            delivery: _makeDelivery(status: DeliveryStatus.pickedUp),
            currentUserId: 'buyer-001',
            telebirrLive: live,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(payEntry), findsNothing);
      });
    }
  });

  // FUP-687: the detail and the dispute screen over it close themselves on
  // the app's DeliveryBloc answers, and only themselves.
  group('DeliveryDetailScreen closing on an answer', () {
    late StreamController<DeliveryState> states;
    late NavigatorState navigator;

    setUp(() {
      states = StreamController<DeliveryState>.broadcast();
      when(() => deliveryBloc.stream).thenAnswer((_) => states.stream);
    });

    tearDown(() => states.close());

    Future<void> open(WidgetTester tester, Delivery delivery) async {
      await tester.pumpWidget(
        BlocProvider<DeliveryBloc>.value(
          value: deliveryBloc,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Builder(
              builder: (context) {
                navigator = Navigator.of(context);
                return const Scaffold(body: Text('deliveries'));
              },
            ),
          ),
        ),
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => DeliveryDetailScreen(
              delivery: delivery,
              currentUserId: 'buyer-001',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// How many snack bars saying [text] show, one after the other.
    Future<int> snackBarsShown(WidgetTester tester, String text) async {
      var shown = 0;
      while (shown < 5 &&
          find.widgetWithText(SnackBar, text).evaluate().isNotEmpty) {
        shown++;
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      return shown;
    }

    void expectOnlyThePageUnder(WidgetTester tester) {
      expect(tester.takeException(), isNull);
      expect(find.byType(DeliveryDetailScreen), findsNothing);
      expect(find.byType(DisputeScreen), findsNothing);
      expect(find.text('deliveries'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
    }

    testWidgets(
        'a dispute raised over it: both close, the page under them stays',
        (tester) async {
      final delivery = _makeDelivery(
        status: DeliveryStatus.delivered,
        confirmedAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
      );
      await open(tester, delivery);
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                DisputeScreen(delivery: delivery, userId: 'buyer-001'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The bloc's answers to the dispute: raised, then the trip's
      // deliveries read again, while the two close.
      states.add(const DisputeRaised());
      await tester.pump();
      states.add(const DeliveriesLoaded(deliveries: []));
      await tester.pump();
      await tester.pumpAndSettle();

      expectOnlyThePageUnder(tester);
      // Said once, by the dispute screen: not again by the detail under it,
      // nor on the deliveries load after it.
      expect(await snackBarsShown(tester, 'Submit Dispute'), 1);
    });

    testWidgets(
        'closed by a role change while marked in transit: the page under '
        'it stays', (tester) async {
      await open(tester, _makeDelivery(status: DeliveryStatus.pickedUp));

      navigator.popUntil((route) => route.isFirst);
      await tester.pump();
      expect(find.byType(DeliveryDetailScreen), findsOneWidget);
      states.add(const MarkedInTransit());
      await tester.pump();
      await tester.pumpAndSettle();

      expectOnlyThePageUnder(tester);
    });
  });
}
