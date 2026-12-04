import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/database/schemas/delivery.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_bloc.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_event.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/bloc/delivery_state.dart';
import 'package:wereda_connect/features/delivery_verification/presentation/screens/dispute_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class MockDeliveryBloc extends Mock implements DeliveryBloc {}

class FakeDeliveryEvent extends Fake implements DeliveryEvent {}

class FakeDeliveryState extends Fake implements DeliveryState {}

Delivery _delivery({DateTime? confirmedAt}) {
  return Delivery()
    ..deliveryId = 'delivery-001-abcd-efgh'
    ..tripId = 'trip-001'
    ..listingId = 'listing-001'
    ..farmerId = 'farmer-001'
    ..farmerName = 'Abebe Kebede'
    ..truckerId = 'trucker-001'
    ..truckerName = 'Tadesse Worku'
    ..buyerId = 'buyer-001'
    ..buyerName = 'Mekonnen Tadesse'
    ..qrToken = 'test-token'
    ..status = DeliveryStatus.delivered
    ..confirmedAt = confirmedAt
    ..createdAt = DateTime(2026, 2, 20)
    ..updatedAt = DateTime(2026, 2, 20)
    ..version = 1;
}

void main() {
  late MockDeliveryBloc bloc;

  setUpAll(() {
    registerFallbackValue(FakeDeliveryEvent());
    registerFallbackValue(FakeDeliveryState());
  });

  setUp(() {
    bloc = MockDeliveryBloc();
    when(() => bloc.state).thenReturn(const DeliveryInitial());
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
  });

  Widget build(Delivery delivery) {
    return BlocProvider<DeliveryBloc>.value(
      value: bloc,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: DisputeScreen(delivery: delivery, userId: 'buyer-001'),
      ),
    );
  }

  group('DisputeScreen', () {
    testWidgets('names the delivery and the time left while the window is open',
        (tester) async {
      await tester.pumpWidget(
        build(
          _delivery(
            confirmedAt:
                DateTime.now().toUtc().subtract(const Duration(hours: 1)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Raise Dispute'), findsOneWidget);
      expect(find.textContaining('Delivery #delivery'), findsOneWidget);
      expect(find.byIcon(Icons.timer), findsOneWidget);
      expect(find.textContaining('Time remaining'), findsOneWidget);
      expect(find.text('REASON FOR DISPUTE'), findsOneWidget);
      final submit = find.widgetWithText(FilledButton, 'Submit Dispute');
      expect(submit, findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    });

    testWidgets('an empty reason is refused', (tester) async {
      await tester.pumpWidget(
        build(
          _delivery(
            confirmedAt:
                DateTime.now().toUtc().subtract(const Duration(hours: 1)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Submit Dispute'));
      await tester.pumpAndSettle();

      expect(find.text('Please enter a reason'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('an expired window disables the form and Submit',
        (tester) async {
      await tester.pumpWidget(
        build(
          _delivery(
            confirmedAt:
                DateTime.now().toUtc().subtract(const Duration(hours: 49)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.timer_off), findsOneWidget);
      expect(find.text('Dispute window expired'), findsOneWidget);
      final submit = find.widgetWithText(FilledButton, 'Submit Dispute');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    });
  });

  // FUP-687: the dispute screen closes itself on its answer (DisputeRaised),
  // once, and says so once. The app's DeliveryBloc reads the trip's
  // deliveries after it; that load is not its answer.
  group('DisputeScreen closing on its answer', () {
    late StreamController<DeliveryState> states;
    late NavigatorState navigator;

    setUp(() {
      states = StreamController<DeliveryState>.broadcast();
      when(() => bloc.stream).thenAnswer((_) => states.stream);
    });

    tearDown(() => states.close());

    /// The live trip, with the dispute opened over it (its Report a problem).
    Future<void> openOverLiveTrip(WidgetTester tester) async {
      await tester.pumpWidget(
        BlocProvider<DeliveryBloc>.value(
          value: bloc,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Builder(
              builder: (context) {
                navigator = Navigator.of(context);
                return const Scaffold(body: Text('live trip'));
              },
            ),
          ),
        ),
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => DisputeScreen(
              delivery: _delivery(
                confirmedAt:
                    DateTime.now().toUtc().subtract(const Duration(hours: 1)),
              ),
              userId: 'buyer-001',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DisputeScreen), findsOneWidget);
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

    testWidgets('raised: it closes once, the live trip stays, said once',
        (tester) async {
      await openOverLiveTrip(tester);

      states.add(const DisputeRaised());
      await tester.pump();
      states.add(const DeliveriesLoaded(deliveries: []));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(DisputeScreen), findsNothing);
      expect(find.text('live trip'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
      expect(await snackBarsShown(tester, 'Submit Dispute'), 1);
    });

    testWidgets('a deliveries load while it is open leaves it open',
        (tester) async {
      await openOverLiveTrip(tester);

      states.add(const DeliveriesLoaded(deliveries: []));
      await tester.pumpAndSettle();

      expect(find.byType(DisputeScreen), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets(
        'raised after a role change closed it: the page under it stays, '
        'nothing said', (tester) async {
      await openOverLiveTrip(tester);

      navigator.popUntil((route) => route.isFirst);
      await tester.pump();
      expect(find.byType(DisputeScreen), findsOneWidget);
      states.add(const DisputeRaised());
      await tester.pump();
      states.add(const DeliveriesLoaded(deliveries: []));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(DisputeScreen), findsNothing);
      expect(find.text('live trip'), findsOneWidget);
      expect(navigator.canPop(), isFalse);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
