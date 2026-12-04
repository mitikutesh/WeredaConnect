import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/models/delivery.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/gps_capture_service.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/features/live_trip/domain/check_in_engine.dart';
import 'package:wereda_connect/features/live_trip/domain/check_in_rules.dart';
import 'package:wereda_connect/features/live_trip/domain/models/delivery_track.dart';
import 'package:wereda_connect/features/live_trip/domain/sharing_state.dart';
import 'package:wereda_connect/features/live_trip/presentation/screens/trip_mode_screen.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';
import 'package:wereda_connect/shared/widgets/clock_text.dart';

import 'live_trip_ui_fixtures.dart';

/// LT-09: trip mode, the trucker's own screen for the trip on the road, in
/// each sharing state.
void main() {
  late EngineRig rig;

  // Each test builds its engine in its own body: the engine's queue must
  // live in the widget test's fake async zone (one built in setUp never
  // runs there). It runs on fake timers and is not disposed.

  // 05:00 UTC, 08:00 in Ethiopia.
  final pickedUpAt = startTime.subtract(const Duration(hours: 1));

  List<Delivery> oneOnBoard() => [
        deliveryFixture(
          'd-1',
          status: DeliveryStatus.pickedUp,
          farmer: 'Almaz Bekele',
          buyer: 'Hawi Flour Mill',
          pickedUpAt: pickedUpAt,
        ),
        deliveryFixture(
          'd-2',
          status: DeliveryStatus.pending,
          farmer: 'Tolosa Gemechu',
          buyer: 'Selam Traders',
        ),
      ];

  List<Order> orders() => [
        orderFixture('d-1', crop: 'wheat', kg: 2000, transportCost: 3000),
        orderFixture('d-2', crop: 'maize', kg: 1000, transportCost: 1500),
      ];

  Future<FakeConnectivity> pump(
    WidgetTester tester, {
    List<Delivery>? deliveries,
    List<Order>? orderList,
    bool online = true,
    bool failLoad = false,
    String locale = 'en',
    TripStopAction? onScanPickup,
    TripStopAction? onShowDropoffQr,
    String? shownTripId,
    Trip? trip,
    TripStopTrackReader? trackOf,
  }) async {
    final net = FakeConnectivity(online: online);
    await pumpApp(
      tester,
      TripModeScreen(
        tripId: shownTripId,
        engine: rig.engine,
        loader: loaderFor(
          deliveries: deliveries ?? oneOnBoard(),
          orders: orderList ?? orders(),
          failDeliveries: failLoad,
          trip: trip,
        ),
        // No track repository in the tests: no estimate unless one is given.
        trackOf: trackOf ?? (_) async => null,
        connectivity: net,
        now: () => rig.clock.now,
        onScanPickup: onScanPickup ?? (_, __) async {},
        onShowDropoffQr: onShowDropoffQr ?? (_, __) async {},
      ),
      locale: locale,
    );
    await tester.pumpAndSettle();
    return net;
  }

  // Design canvas page M (TruckerTripModeM).
  group('page M', () {
    testWidgets('the header leads with kilograms, quintals in parentheses',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(
        tester,
        trip: tripFixture()
          ..bookedQuintals = 30
          ..remainingQuintals = 20,
      );
      final l10n = lookup('en');

      final header = tester.widget<Text>(
        find.byKey(const Key('trip_mode_header_load')),
      );
      expect(
        header.data,
        endsWith('${l10n.tripModeOrders(2)} · 3,000 of 5,000 kg '
            '(30 of 50 quintals)'),
      );
    });

    testWidgets('Check in now says what it sends and when the next is due',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester);
      final l10n = lookup('en');

      // The engine's own next cadence fix: an hour after the 09:00 start.
      expect(rig.engine.status.nextCheckInAt, isNotNull);
      final note = find.byKey(const Key('trip_mode_check_in_note'));
      expect(
        tester.widget<Text>(note).data,
        '${l10n.tripModeCheckInSends} ${l10n.tripModeNextDueBy('10:00')}',
      );
      // Under the button it explains.
      expect(
        tester.getTopLeft(note).dy,
        greaterThan(
          tester.getBottomLeft(find.byKey(const Key('trip_mode_check_in'))).dy,
        ),
      );
    });

    testWidgets('the due time is on the Ethiopian clock in Amharic',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester, locale: 'am');
      final l10n = lookup('am');

      // 10:00 in Ethiopia is 4:00 in the morning hours of the local clock.
      final note = tester.widget<Text>(
        find.byKey(const Key('trip_mode_check_in_note')),
      );
      expect(note.data, contains(l10n.clockMorning('4:00')));
      expect(note.data, isNot(contains('10:00')));
    });

    testWidgets('while paused no due time is promised', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await rig.engine.pause(rig.clock.now.add(const Duration(minutes: 30)));
      await pump(tester);
      final l10n = lookup('en');

      final note = tester.widget<Text>(
        find.byKey(const Key('trip_mode_check_in_note')),
      );
      expect(note.data, l10n.tripModeCheckInSends);
    });

    testWidgets('the next stop has a Call button once contact is open',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester);
      final l10n = lookup('en');

      final call = find.byKey(const Key('trip_mode_call'));
      expect(call, findsOneWidget);
      expect(
        find.descendant(of: call, matching: find.text(l10n.call)),
        findsOneWidget,
      );
      expect(tester.getSize(call).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(call).width, greaterThanOrEqualTo(48));
      // A screen reader hears who is called.
      expect(
        tester
            .widget<Text>(
              find.descendant(of: call, matching: find.text(l10n.call)),
            )
            .semanticsLabel,
        l10n.detailCallParty('Tolosa Gemechu'),
      );
    });

    testWidgets("a drop-off shows the server's distance and arrival time",
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      final deliveries = oneOnBoard();
      deliveries[1]
        ..status = DeliveryStatus.inTransit
        ..pickedUpAt = pickedUpAt.add(const Duration(minutes: 40));
      final asked = <String>[];
      await pump(
        tester,
        deliveries: deliveries,
        trackOf: (deliveryId) async {
          asked.add(deliveryId);
          return DeliveryTrack(
            deliveryId: deliveryId,
            sharing: TrackSharing.live,
            asOf: startTime,
            remainingKm: 16,
            // 09:35 UTC, 12:35 in Ethiopia.
            eta: TrackEta(
              from: DateTime.utc(2026, 10, 27, 9, 35),
              to: DateTime.utc(2026, 10, 27, 10, 15),
            ),
          );
        },
      );
      final l10n = lookup('en');

      // One request per drop-off whose load is on the truck, no more.
      expect(asked, ['d-1', 'd-2']);
      final facts = tester.widget<Text>(
        find.byKey(const Key('trip_mode_next_facts')),
      );
      expect(
        facts.textSpan!.toPlainText(),
        '${l10n.cropTypeWheat} · ${l10n.quantityKg('2,000')} · '
        '${l10n.tripModeAboutKm('16')} · 12:35',
      );
      // The time is split out: its own bold span.
      final time = (facts.textSpan! as TextSpan).children!.single as TextSpan;
      expect(time.text, '12:35');
      expect(time.style!.fontWeight, FontWeight.w800);
      expect(
        find.text('${l10n.tripModeNextLabel} · '
            '${l10n.tripModeAboutTime('12:35')}'),
        findsOneWidget,
      );
    });

    // TruckerTripModeM: a later drop-off shows its arrival window.
    group('arrival windows on later stops', () {
      DeliveryTrack trackWith(String deliveryId, int hour) => DeliveryTrack(
            deliveryId: deliveryId,
            sharing: TrackSharing.live,
            asOf: startTime,
            remainingKm: 16,
            eta: TrackEta(
              from: DateTime.utc(2026, 10, 27, hour, 20),
              to: DateTime.utc(2026, 10, 27, hour + 1),
            ),
          );

      List<Delivery> bothOnBoard() {
        final deliveries = oneOnBoard();
        deliveries[1]
          ..status = DeliveryStatus.inTransit
          ..pickedUpAt = pickedUpAt.add(const Duration(minutes: 40));
        return deliveries;
      }

      const window = Key('trip_mode_stop_window_d-2');

      testWidgets('the later drop-off shows the window, the next one a time',
          (tester) async {
        rig = await EngineRig.signedIn();
        await rig.engine.start(tripId);
        await pump(
          tester,
          deliveries: bothOnBoard(),
          // 09:20 to 10:00 UTC for d-1, 10:20 to 11:00 UTC for d-2.
          trackOf: (id) async => trackWith(id, id == 'd-1' ? 9 : 10),
        );
        final l10n = lookup('en');

        expect(
          tester.widget<ClockText>(find.byKey(window)).label.toString(),
          contains('13:20-14:00'),
        );
        expect(find.textContaining('13:20-14:00'), findsOneWidget);
        // The next stop keeps "Next · about 12:20"; it has no window line.
        expect(
          find.text('${l10n.tripModeNextLabel} · '
              '${l10n.tripModeAboutTime('12:20')}'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('trip_mode_stop_window_d-1')),
          findsNothing,
        );
        // The window stands in for the later stop's cargo line.
        expect(
          find.text('${l10n.cropTypeMaize} · ${l10n.quantityKg('1,000')}'),
          findsNothing,
        );
      });

      testWidgets('a load not picked up yet is not asked about',
          (tester) async {
        rig = await EngineRig.signedIn();
        await rig.engine.start(tripId);
        final deliveries = oneOnBoard();
        // d-2 is picked up later: its pickup is the next stop.
        final asked = <String>[];
        await pump(
          tester,
          deliveries: deliveries,
          trackOf: (id) async {
            asked.add(id);
            return trackWith(id, 10);
          },
        );
        // Only the load on the truck; its drop-off is a later stop.
        expect(asked, ['d-1']);
        expect(
          find.byKey(const Key('trip_mode_stop_window_d-1')),
          findsOneWidget,
        );
        expect(find.byKey(window), findsNothing);
      });

      testWidgets('offline or no estimate: the cargo alone, no window',
          (tester) async {
        rig = await EngineRig.signedIn();
        await rig.engine.start(tripId);
        await pump(
          tester,
          deliveries: bothOnBoard(),
          trackOf: (id) async {
            if (id == 'd-2') throw Exception('offline');
            return null;
          },
        );
        final l10n = lookup('en');
        expect(find.byKey(window), findsNothing);
        expect(
          find.text('${l10n.cropTypeMaize} · ${l10n.quantityKg('1,000')}'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('one failed read does not hide the other', (tester) async {
        rig = await EngineRig.signedIn();
        await rig.engine.start(tripId);
        await pump(
          tester,
          deliveries: bothOnBoard(),
          trackOf: (id) async {
            if (id == 'd-1') throw Exception('offline');
            return trackWith(id, 10);
          },
        );
        expect(find.byKey(window), findsOneWidget);
      });

      testWidgets('a done drop-off is not asked about and shows no window',
          (tester) async {
        rig = await EngineRig.signedIn();
        await rig.engine.start(tripId);
        final deliveries = bothOnBoard();
        deliveries[0]
          ..status = DeliveryStatus.delivered
          ..confirmedAt = pickedUpAt.add(const Duration(hours: 2));
        final asked = <String>[];
        await pump(
          tester,
          deliveries: deliveries,
          trackOf: (id) async {
            asked.add(id);
            return trackWith(id, 10);
          },
        );
        expect(asked, ['d-2']);
        expect(
          find.byKey(const Key('trip_mode_stop_window_d-1')),
          findsNothing,
        );
      });

      testWidgets('am: the window is on the Ethiopian clock', (tester) async {
        rig = await EngineRig.signedIn();
        await rig.engine.start(tripId);
        await pump(
          tester,
          deliveries: bothOnBoard(),
          locale: 'am',
          trackOf: (id) async => trackWith(id, id == 'd-1' ? 9 : 10),
        );
        final label = tester.widget<ClockText>(find.byKey(window)).label;
        // 13:20 is 7:20 on the Ethiopian clock; the 24 hour range rides
        // along for the small text.
        expect(label.time, contains('7:20'));
        expect(label.time24, '13:20-14:00');
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('without an estimate the stop shows its cargo alone',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      final deliveries = oneOnBoard();
      deliveries[1]
        ..status = DeliveryStatus.inTransit
        ..pickedUpAt = pickedUpAt.add(const Duration(minutes: 40));
      await pump(tester, deliveries: deliveries);
      final l10n = lookup('en');

      final facts = tester.widget<Text>(
        find.byKey(const Key('trip_mode_next_facts')),
      );
      expect(
        facts.textSpan!.toPlainText(),
        '${l10n.cropTypeWheat} · ${l10n.quantityKg('2,000')}',
      );
      expect(find.text(l10n.tripModeNextLabel), findsOneWidget);
    });
  });

  group('sharing', () {
    testWidgets('shows the trip, the last and next check-in, stops and pay',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester);
      final l10n = lookup('en');

      expect(
        find.byKey(const Key('trip_mode_sharing_live')),
        findsOneWidget,
      );
      expect(find.text('Meki → Addis Ababa'), findsOneWidget);
      expect(find.text(l10n.tripModeSharingLive), findsOneWidget);
      expect(
        find.text('${l10n.tripModeLastCheckIn('09:00')} · '
            '${l10n.tripModeNextBy('10:00')}'),
        findsOneWidget,
      );
      expect(find.text(l10n.tripModePrivacy), findsOneWidget);

      // The next stop is the pickup still waiting.
      // The next stop label is set in capitals (the board).
      expect(
        find.text(l10n.tripModeNextPickup.toUpperCase()),
        findsOneWidget,
      );
      expect(find.byKey(const Key('trip_mode_scan')), findsOneWidget);
      expect(find.byKey(const Key('trip_mode_arrived')), findsOneWidget);

      // The stop list names every party; the scanned pickup has its time.
      expect(
        find.text(l10n.tripModeStopPickup('Almaz Bekele')),
        findsOneWidget,
      );
      expect(
        find.text('${l10n.cropTypeWheat} · ${l10n.quantityKg('2,000')}'
            ' · ${l10n.tripModeScannedAt('08:00')}'),
        findsOneWidget,
      );
      expect(
        find.text(l10n.tripModeStopDropoff('Hawi Flour Mill, Addis Ababa')),
        findsOneWidget,
      );
      expect(
        find.text(l10n.tripModeStopDropoff('Selam Traders, Addis Ababa')),
        findsOneWidget,
      );
      expect(find.text(l10n.tripModeNextLabel), findsOneWidget);

      expect(find.text(l10n.etbCurrency('4,500')), findsOneWidget);
      expect(find.byKey(const Key('trip_mode_offline')), findsNothing);
    });

    testWidgets('Check in now records a manual fix', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester);
      final l10n = lookup('en');

      await tester.tap(find.byKey(const Key('trip_mode_check_in')));
      await tester.pumpAndSettle();

      expect(rig.pings.fixes.last.source, CheckInSource.manual);
      expect(find.text(l10n.tripModeCheckInSaved), findsOneWidget);
    });

    testWidgets('no fix in time says so', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      rig.location.answers.add(null);
      await pump(tester);
      final l10n = lookup('en');

      await tester.tap(find.byKey(const Key('trip_mode_check_in')));
      await tester.pumpAndSettle();

      expect(rig.pings.fixes, hasLength(1));
      expect(find.text(l10n.tripModeNoFix), findsOneWidget);
    });

    // FUP-447 (SPK-01 1.5): the snackbar names why there is no fix; only a
    // permission denied for good offers the app settings.
    for (final (cause, text) in [
      (GpsUnavailableCause.locationOff, lookup('en').tripModeLocationOff),
      (
        GpsUnavailableCause.permissionDenied,
        lookup('en').tripModeLocationNotAllowed,
      ),
      (GpsUnavailableCause.deniedForever, lookup('en').tripModeLocationBlocked),
      (GpsUnavailableCause.noSignal, lookup('en').tripModeNoFix),
    ]) {
      testWidgets('no fix ($cause) says why', (tester) async {
        rig = await EngineRig.signedIn();
        await rig.engine.start(tripId);
        rig.location
          ..cause = cause
          ..answers.add(null);
        await pump(tester);

        await tester.tap(find.byKey(const Key('trip_mode_check_in')));
        await tester.pumpAndSettle();

        expect(find.text(text), findsOneWidget);
        expect(
          find.byKey(const Key('trip_mode_location_settings')),
          cause == GpsUnavailableCause.deniedForever
              ? findsOneWidget
              : findsNothing,
        );
      });
    }

    testWidgets('blocked for good: Open settings opens the app settings',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      rig.location
        ..cause = GpsUnavailableCause.deniedForever
        ..answers.add(null);
      await pump(tester);

      await tester.tap(find.byKey(const Key('trip_mode_arrived')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trip_mode_location_settings')));
      await tester.pump();

      expect(rig.location.settingsOpened, 1);
      expect(rig.pings.fixes, hasLength(1), reason: 'only the start fix');
    });

    testWidgets("I've arrived records an arrived fix", (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester);

      await tester.tap(find.byKey(const Key('trip_mode_arrived')));
      await tester.pumpAndSettle();

      expect(rig.pings.fixes.last.source, CheckInSource.arrived);
    });

    testWidgets('Pause opens the sheet; the pause shows its end; Resume',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester);
      final l10n = lookup('en');

      await tester.tap(find.byKey(const Key('trip_mode_pause')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.pauseSheetTitle), findsOneWidget);
      await tester.tap(find.byKey(const Key('pause_confirm')));
      await tester.pumpAndSettle();

      expect(rig.engine.status.mode, SharingMode.paused);
      expect(
        rig.engine.status.pausedUntil,
        startTime.add(const Duration(minutes: 30)),
      );
      expect(find.byKey(const Key('trip_mode_sharing_paused')), findsOneWidget);
      expect(find.text(l10n.tripModePausedUntil('09:30')), findsOneWidget);
      // Check in now still works while paused.
      expect(find.byKey(const Key('trip_mode_check_in')), findsOneWidget);

      await tester.tap(find.byKey(const Key('trip_mode_resume')));
      await tester.pumpAndSettle();

      expect(rig.engine.status.mode, SharingMode.live);
      expect(rig.pings.events.last.kind, PingKind.resumed);
    });

    testWidgets('Keep sharing leaves sharing on', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester);

      await tester.tap(find.byKey(const Key('trip_mode_pause')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pause_keep')));
      await tester.pumpAndSettle();

      expect(rig.engine.status.mode, SharingMode.live);
      expect(rig.pings.events, isEmpty);
    });

    testWidgets('offline: how many check-ins wait on the phone',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await rig.engine.checkInNow();
      final net = await pump(tester, online: false);
      final l10n = lookup('en');

      expect(find.byKey(const Key('trip_mode_offline')), findsOneWidget);
      expect(find.text(l10n.tripModeOfflineTitle), findsOneWidget);
      expect(find.text(l10n.tripModeOfflineWaiting(2)), findsOneWidget);

      net.set(online: true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trip_mode_offline')), findsNothing);
    });

    testWidgets('a pickup opens the QR scan', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      final scanned = <String>[];
      await pump(
        tester,
        onScanPickup: (_, d) async => scanned.add(d.deliveryId),
      );
      await tester.tap(find.byKey(const Key('trip_mode_scan')));
      await tester.pumpAndSettle();
      expect(scanned, ['d-2']);
    });

    testWidgets('with every load on the truck the next stop is a drop-off',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      final opened = <String>[];
      final deliveries = oneOnBoard();
      deliveries[1]
        ..status = DeliveryStatus.inTransit
        ..pickedUpAt = pickedUpAt.add(const Duration(minutes: 40));
      await pump(
        tester,
        deliveries: deliveries,
        onShowDropoffQr: (_, d) async => opened.add(d.deliveryId),
      );
      final l10n = lookup('en');

      expect(
        find.text(l10n.tripModeNextDropoff.toUpperCase()),
        findsOneWidget,
      );
      expect(find.text('Hawi Flour Mill, Addis Ababa'), findsOneWidget);
      expect(find.byKey(const Key('trip_mode_arrived')), findsOneWidget);

      // T-3: the drop-off shows the QR the buyer scans.
      expect(find.text(l10n.deliveryShowDropoffQr), findsOneWidget);
      expect(find.text(l10n.orderOpenDelivery), findsNothing);
      await tester.tap(find.byKey(const Key('trip_mode_dropoff_qr')));
      await tester.pumpAndSettle();
      expect(opened, ['d-1']);
    });

    // LT-12: the buyer's landmark where the town says too little.
    testWidgets('the buyer\'s landmark shows at the drop-offs still to do',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      final deliveries = oneOnBoard();
      deliveries[1]
        ..status = DeliveryStatus.inTransit
        ..pickedUpAt = pickedUpAt.add(const Duration(minutes: 40));
      await pump(
        tester,
        deliveries: deliveries,
        orderList: [
          orderFixture(
            'd-1',
            crop: 'wheat',
            kg: 2000,
            transportCost: 3000,
            dropoffNote: 'Merkato, near Anwar Mosque',
          ),
          orderFixture('d-2', crop: 'maize', kg: 1000, transportCost: 1500),
        ],
      );

      // The next stop (d-1's drop-off) and its row in the stop list.
      expect(
        find.descendant(
          of: find.byKey(const Key('trip_mode_next_dropoff_note')),
          matching: find.text('Merkato, near Anwar Mosque'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('trip_mode_dropoff_note')), findsOneWidget);
      // d-2 has none; pickups never show one.
      expect(find.text('Merkato, near Anwar Mosque'), findsNWidgets(2));
    });

    // LT-14: each drop-off is named by its order's own place.
    testWidgets(
        "each drop-off names its order's own place, else the trip's "
        'destination', (tester) async {
      PlaceRepository.instance.loadFromStringForTest(
        jsonEncode([
          {'id': 'gn-a', 'en': 'Addis Ababa', 'lat': 9.025, 'lng': 38.747},
          {'id': 'gn-b', 'en': 'Adama', 'lat': 8.54, 'lng': 39.27},
        ]),
      );
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      final deliveries = oneOnBoard();
      deliveries[1]
        ..status = DeliveryStatus.inTransit
        ..pickedUpAt = pickedUpAt.add(const Duration(minutes: 40));
      await pump(
        tester,
        deliveries: deliveries,
        orderList: [
          orderFixture('d-1', crop: 'wheat', kg: 2000, transportCost: 3000)
            ..deliveryLatitude = 8.54
            ..deliveryLongitude = 39.27,
          orderFixture('d-2', crop: 'maize', kg: 1000, transportCost: 1500),
        ],
      );

      expect(find.textContaining('Hawi Flour Mill, Adama'), findsWidgets);
      expect(find.textContaining('Hawi Flour Mill, Addis Ababa'), findsNothing);
      expect(
        find.textContaining('Selam Traders, Addis Ababa'),
        findsOneWidget,
      );
    });

    testWidgets('Amharic: times on the Ethiopian clock', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester, locale: 'am');
      final l10n = lookup('am');

      expect(
        find.text('${l10n.tripModeLastCheckIn('ከጠዋቱ 3:00')} · '
            '${l10n.tripModeNextBy('ከጠዋቱ 4:00')}'),
        findsOneWidget,
      );
      expect(find.text(l10n.tripModeCheckInNow), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Afaan Oromo: times on the Ethiopian clock', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester, locale: 'om');
      final l10n = lookup('om');

      expect(
        find.text('${l10n.tripModeLastCheckIn('3:00 ganama')} · '
            '${l10n.tripModeNextBy('4:00 ganama')}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the stops that cannot be read offer a retry', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester, failLoad: true);
      final l10n = lookup('en');

      expect(find.text(l10n.tripModeLoadFailed), findsOneWidget);
      expect(find.text(l10n.retry), findsOneWidget);
      // The sharing card still works without the stops.
      expect(find.byKey(const Key('trip_mode_check_in')), findsOneWidget);
    });
  });

  testWidgets('scans only: no check-ins; Share trip location starts sharing',
      (tester) async {
    rig = await EngineRig.signedIn();
    await rig.engine.decline(tripId);
    await pump(tester);
    final l10n = lookup('en');

    expect(find.byKey(const Key('trip_mode_sharing_declined')), findsOneWidget);
    expect(find.text(l10n.tripModeScansOnlyText), findsOneWidget);
    expect(find.byKey(const Key('trip_mode_check_in')), findsNothing);
    expect(find.byKey(const Key('trip_mode_arrived')), findsNothing);
    // The next pickup's scan still works.
    expect(find.byKey(const Key('trip_mode_scan')), findsOneWidget);

    await tester.tap(find.byKey(const Key('trip_mode_share')));
    await tester.pumpAndSettle();

    expect(rig.engine.sharingFor(tripId)?.answer, SharingAnswer.shared);
    expect(find.byKey(const Key('trip_mode_sharing_live')), findsOneWidget);
    expect(find.text(l10n.liveTripSharingStarted), findsOneWidget);
  });

  // FUP-447: Share trip location without a fix says why, not "started".
  for (final (cause, text) in [
    (GpsUnavailableCause.deniedForever, lookup('en').tripModeLocationBlocked),
    (GpsUnavailableCause.noSignal, lookup('en').tripModeNoFix),
  ]) {
    testWidgets('scans only: Share trip location without a fix ($cause)',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.decline(tripId);
      rig.location
        ..cause = cause
        ..answers.add(null);
      await pump(tester);
      final l10n = lookup('en');

      await tester.tap(find.byKey(const Key('trip_mode_share')));
      await tester.pumpAndSettle();

      expect(rig.engine.sharingFor(tripId)?.answer, SharingAnswer.shared);
      expect(find.text(text), findsOneWidget);
      expect(find.text(l10n.liveTripSharingStarted), findsNothing);
      final settings = find.byKey(const Key('trip_mode_location_settings'));
      if (cause == GpsUnavailableCause.deniedForever) {
        await tester.tap(settings);
        await tester.pump();
        expect(rig.location.settingsOpened, 1);
      } else {
        expect(settings, findsNothing);
      }
    });
  }

  testWidgets('ended: sharing stopped, no actions', (tester) async {
    rig = await EngineRig.signedIn();
    await rig.engine.start(tripId);
    await rig.engine.onSharingEnded(tripId);
    await pump(tester);
    final l10n = lookup('en');

    expect(find.byKey(const Key('trip_mode_sharing_ended')), findsOneWidget);
    expect(find.text(l10n.tripModeEndedText), findsOneWidget);
    expect(find.byKey(const Key('trip_mode_check_in')), findsNothing);
    expect(find.byKey(const Key('trip_mode_pause')), findsNothing);
  });

  testWidgets('no trip on the road: says when trip mode starts',
      (tester) async {
    rig = await EngineRig.signedIn();
    await pump(tester);
    final l10n = lookup('en');

    expect(find.byKey(const Key('trip_mode_sharing_off')), findsOneWidget);
    expect(find.text(l10n.tripModeNoTrip), findsOneWidget);
    expect(find.text(l10n.tripModeStops.toUpperCase()), findsNothing);
  });

  group('Stop sharing (T-5)', () {
    testWidgets('asks first; Cancel keeps sharing', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester);
      final l10n = lookup('en');

      await tester.ensureVisible(find.byKey(const Key('trip_mode_stop')));
      await tester.tap(find.byKey(const Key('trip_mode_stop')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.tripModeStopSharingTitle), findsOneWidget);
      expect(find.text(l10n.tripModeStopSharingBody), findsOneWidget);

      await tester.tap(find.byKey(const Key('trip_mode_stop_cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trip_mode_sharing_live')), findsOneWidget);
      expect(rig.engine.sharingFor(tripId)?.ended, isFalse);
    });

    testWidgets('confirmed: the engine stops and the card says so',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await pump(tester);
      final l10n = lookup('en');

      await tester.ensureVisible(find.byKey(const Key('trip_mode_stop')));
      await tester.tap(find.byKey(const Key('trip_mode_stop')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trip_mode_stop_confirm')));
      await tester.pumpAndSettle();

      expect(rig.engine.sharingFor(tripId)?.stopped, isTrue);
      expect(rig.pings.events.map((e) => e.kind), [PingKind.declined]);
      expect(find.byKey(const Key('trip_mode_sharing_ended')), findsOneWidget);
      expect(find.text(l10n.tripModeStoppedText), findsOneWidget);
      expect(find.text(l10n.tripModeEndedText), findsNothing);
      expect(find.byKey(const Key('trip_mode_check_in')), findsNothing);
      expect(find.byKey(const Key('trip_mode_stop')), findsNothing);
    });

    testWidgets('offered while paused too', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await rig.engine.pause(rig.clock.now.add(const Duration(hours: 1)));
      await pump(tester);

      expect(find.byKey(const Key('trip_mode_stop')), findsOneWidget);
    });

    testWidgets('not for scans only or an ended trip', (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.decline(tripId);
      await pump(tester);

      expect(find.byKey(const Key('trip_mode_stop')), findsNothing);
    });
  });

  group('a trip the phone does not share for (T-2)', () {
    testWidgets('shows its stops and that nothing is shared yet',
        (tester) async {
      rig = await EngineRig.signedIn();
      await pump(tester, shownTripId: tripId);
      final l10n = lookup('en');

      expect(find.byKey(const Key('trip_mode_sharing_off')), findsOneWidget);
      expect(find.text(l10n.tripModeNotSharingYet), findsOneWidget);
      expect(find.text(l10n.tripModeNoTrip), findsNothing);
      expect(find.text(l10n.tripModeStops.toUpperCase()), findsOneWidget);
      // The pickup can be scanned from here; no check-in without sharing.
      expect(find.byKey(const Key('trip_mode_scan')), findsOneWidget);
      expect(find.byKey(const Key('trip_mode_arrived')), findsNothing);
      expect(find.byKey(const Key('trip_mode_check_in')), findsNothing);
    });

    testWidgets('a trip stopped earlier still reads as stopped',
        (tester) async {
      rig = await EngineRig.signedIn();
      await rig.engine.start(tripId);
      await rig.engine.stop();
      await pump(tester, shownTripId: tripId);
      final l10n = lookup('en');

      expect(find.text(l10n.tripModeStoppedText), findsOneWidget);
    });
  });
}
