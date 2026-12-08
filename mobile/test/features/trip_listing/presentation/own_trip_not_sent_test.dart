import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:wereda_connect/core/auth/models/auth_tokens.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/auth/bloc/auth_bloc.dart';
import 'package:wereda_connect/features/auth/bloc/auth_state.dart';
import 'package:wereda_connect/features/trip_listing/data/repositories/web_trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/domain/repositories/base_trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/domain/trip_change_waiting.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_event.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/browse_trips_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/screens/trip_detail_screen.dart';
import 'package:wereda_connect/features/trip_listing/presentation/widgets/trip_card.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';

class _MockAuthBloc extends Mock implements AuthBloc {}

class _MockTripListingBloc extends Mock implements TripListingBloc {}

class _MockTripRepository extends Mock implements BaseTripListingRepository {}

class _MockSyncQueue extends Mock implements SyncQueue {}

class _MockApiClient extends Mock implements ApiClient {}

class _FakeTripListingEvent extends Fake implements TripListingEvent {}

const _tokens = AuthTokens(
  accessToken: 'fake-access-token',
  refreshToken: 'fake-refresh-token',
  idToken: 'fake-id-token',
);

const _notSent = 'Not sent yet';
const _listNote = 'Trips marked "Not sent yet" are saved on this phone only. '
    'Buyers see them once they are sent.';
const _detailNote =
    'Saved on this phone only. Buyers will see it once it is sent.';
const _privacyNote =
    'Only you see your trips here. Buyers find them in the Market.';
const _changeListNote = 'Changes marked "Not sent yet" are saved on this '
    'phone. They are sent when the phone has network.';
const _changeDetailNote =
    'Saved on your phone. It will be sent when you have network.';

const _create = TripChangeWaiting.create;
const _change = TripChangeWaiting.statusChange;

// FUP-693: a create refused for good that the phone kept.
const _refused = TripChangeWaiting.refused;
const _notAccepted = 'Not accepted';
const _refusedListNote = 'Buyers do not see trips marked "Not accepted". '
    'Cancel such a trip and post it again.';
const _refusedDetailNote = 'This trip was not accepted, so buyers do not see '
    'it. Cancel it and post it again.';

Trip _trip(
  String id, {
  String truckerId = 'trucker-001',
  TripStatus status = TripStatus.open,
}) =>
    Trip()
      ..tripId = id
      ..truckerId = truckerId
      ..truckerName = 'Trucker Tesfaye'
      ..truckerPhone = ''
      ..fromWoreda = 'Adama'
      ..toWoreda = 'Addis Ababa'
      // Ahead, so an open trip reads Open (a passed day reads Date passed).
      ..departureDate = DateTime.now().add(const Duration(days: 2))
      ..capacity = 50
      ..pricePerQuintal = 100
      ..status = status
      ..matchedListings = <String>[]
      ..createdAt = DateTime.utc(2026, 12)
      ..updatedAt = DateTime.utc(2026, 12)
      ..version = 1;

/// FUP-541: the trucker's own trip whose create is still in the phone's
/// queue says "Not sent yet" in place of its status on My Trips and on its
/// detail, as an own crop listing does on My Crops (BUG-36), and buyers do
/// not see it yet. A waiting cancel keeps the trip's status and adds a small
/// "Not sent yet" with a neutral note. Never for a buyer, and never on web,
/// which keeps no queue.
void main() {
  late _MockAuthBloc authBloc;
  late _MockTripListingBloc tripBloc;
  late _MockTripRepository trips;

  setUpAll(() => registerFallbackValue(_FakeTripListingEvent()));

  setUp(() {
    authBloc = _MockAuthBloc();
    tripBloc = _MockTripListingBloc();
    trips = _MockTripRepository();
    when(() => authBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => tripBloc.repository).thenReturn(trips);
    when(() => tripBloc.state).thenReturn(const TripListingInitial());
    when(() => tripBloc.stream).thenAnswer((_) => const Stream.empty());
    when(() => trips.changeWaiting(any())).thenAnswer((_) async => null);
    when(() => trips.changesWaiting(any()))
        .thenAnswer((_) async => <String, TripChangeWaiting>{});
  });

  void signIn(String userId, UserRole role) {
    when(() => authBloc.state).thenReturn(
      AuthAuthenticated(userId: userId, tokens: _tokens, role: role),
    );
  }

  /// The queue holds these waiting changes, by trip id.
  void waiting(Map<String, TripChangeWaiting> changes) {
    when(() => trips.changesWaiting(any())).thenAnswer(
      (call) async => {
        for (final id in call.positionalArguments.single as Iterable)
          if (changes[id] case final change?) id as String: change,
      },
    );
    when(() => trips.changeWaiting(any())).thenAnswer(
      (call) async => changes[call.positionalArguments.single],
    );
  }

  void loaded(List<Trip> list) {
    final state = TripsLoaded(trips: list);
    when(() => tripBloc.state).thenReturn(state);
    when(() => tripBloc.stream).thenAnswer((_) => Stream.value(state));
  }

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    SyncQueue? queue,
    Locale locale = const Locale('en'),
    TripListingBloc? bloc,
  }) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Widget app = MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: home,
    );
    if (queue != null) {
      app = Provider<SyncQueue>.value(value: queue, child: app);
    }
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: authBloc),
          BlocProvider<TripListingBloc>.value(value: bloc ?? tripBloc),
        ],
        child: app,
      ),
    );
    await tester.pumpAndSettle();
  }

  group('TripCard', () {
    Future<void> card(WidgetTester tester, TripCard child) => tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        );

    testWidgets(
        'a waiting create: "Not sent yet" with an upload icon '
        'replaces Open', (tester) async {
      await card(tester, TripCard(trip: _trip('t1'), notSent: _create));

      expect(find.byKey(const Key('trip_card_not_sent')), findsOneWidget);
      expect(find.text(_notSent), findsOneWidget);
      expect(find.byIcon(Icons.cloud_upload_outlined), findsOneWidget);
      expect(find.text('Open'), findsNothing);
      expect(find.byKey(const Key('trip_card_change_not_sent')), findsNothing);
    });

    testWidgets('a waiting cancel keeps Cancelled and adds a small mark',
        (tester) async {
      await card(
        tester,
        TripCard(
          trip: _trip('t1', status: TripStatus.cancelled),
          notSent: _change,
        ),
      );

      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.byKey(const Key('trip_card_not_sent')), findsNothing);
      final mark = find.byKey(const Key('trip_card_change_not_sent'));
      expect(mark, findsOneWidget);
      expect(
        find.descendant(of: mark, matching: find.text(_notSent)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: mark,
          matching: find.byIcon(Icons.cloud_upload_outlined),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a waiting start keeps In Transit', (tester) async {
      await card(
        tester,
        TripCard(
          trip: _trip('t1', status: TripStatus.inTransit),
          notSent: _change,
        ),
      );

      expect(find.text('In Transit'), findsOneWidget);
      expect(
        find.byKey(const Key('trip_card_change_not_sent')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('trip_card_not_sent')), findsNothing);
    });

    testWidgets(
        'a refused create: "Not accepted" with an error icon replaces Open '
        '(FUP-693)', (tester) async {
      await card(
        tester,
        TripCard(trip: _trip('t1'), notSent: _refused, onCancel: () {}),
      );

      expect(find.byKey(const Key('trip_card_not_accepted')), findsOneWidget);
      expect(find.text(_notAccepted), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Open'), findsNothing);
      expect(find.text(_notSent), findsNothing);
      expect(find.byKey(const Key('trip_card_not_sent')), findsNothing);
      // The way off the phone stays.
      expect(find.text('Cancel Trip'), findsOneWidget);
    });

    testWidgets(
        'a refused create cancelled offline before the refusal keeps Cancel '
        'Trip, its way off the phone (FUP-693)', (tester) async {
      var cancels = 0;
      await card(
        tester,
        TripCard(
          trip: _trip('t1', status: TripStatus.cancelled),
          notSent: _refused,
          onCancel: () => cancels++,
        ),
      );

      expect(find.text(_notAccepted), findsOneWidget);
      expect(find.text('Cancelled'), findsNothing);
      await tester.tap(find.text('Cancel Trip'));
      expect(cancels, 1);
    });

    testWidgets('a cancelled trip that was not refused offers no cancel',
        (tester) async {
      await card(
        tester,
        TripCard(
          trip: _trip('t1', status: TripStatus.cancelled),
          onCancel: () {},
        ),
      );

      expect(find.text('Cancel Trip'), findsNothing);
    });

    testWidgets('no mark by default', (tester) async {
      await card(tester, TripCard(trip: _trip('t1')));

      expect(find.text(_notSent), findsNothing);
      expect(find.byKey(const Key('trip_card_change_not_sent')), findsNothing);
      expect(find.byIcon(Icons.cloud_upload_outlined), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });
  });

  group('My Trips', () {
    setUp(() => signIn('trucker-001', UserRole.trucker));

    testWidgets(
        'the waiting create says "Not sent yet", the sent one stays Open, '
        'and a note says buyers do not see it yet', (tester) async {
      waiting({'queued': _create});
      loaded([_trip('queued'), _trip('sent')]);

      await pump(tester, const Scaffold(body: BrowseTripsScreen()));

      final cards = tester.widgetList<TripCard>(find.byType(TripCard));
      expect(cards.map((c) => c.notSent), [_create, null]);
      expect(find.text(_notSent), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(find.byKey(const Key('my_trips_not_sent_note')), findsOneWidget);
      expect(find.text(_listNote), findsOneWidget);
      expect(
        find.byKey(const Key('my_trips_change_not_sent_note')),
        findsNothing,
      );
      expect(find.text(_privacyNote), findsOneWidget);
    });

    testWidgets(
        'a waiting cancel keeps Cancelled with a small mark and a neutral '
        'note, not the buyers one', (tester) async {
      waiting({'cancelled': _change});
      loaded([_trip('cancelled', status: TripStatus.cancelled)]);

      await pump(tester, const Scaffold(body: BrowseTripsScreen()));

      final cards = tester.widgetList<TripCard>(find.byType(TripCard));
      expect(cards.map((c) => c.notSent), [_change]);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(
        find.byKey(const Key('trip_card_change_not_sent')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('trip_card_not_sent')), findsNothing);
      expect(
        find.byKey(const Key('my_trips_change_not_sent_note')),
        findsOneWidget,
      );
      expect(find.text(_changeListNote), findsOneWidget);
      expect(find.byKey(const Key('my_trips_not_sent_note')), findsNothing);
      expect(find.text(_listNote), findsNothing);
      expect(find.text(_privacyNote), findsOneWidget);
    });

    testWidgets(
        'a refused create says "Not accepted" with a note to cancel and post '
        'it again, never that buyers see it once sent (FUP-693)',
        (tester) async {
      waiting({'refused': _refused, 'queued': _create});
      loaded([_trip('refused'), _trip('queued'), _trip('sent')]);

      await pump(tester, const Scaffold(body: BrowseTripsScreen()));

      final cards = tester.widgetList<TripCard>(find.byType(TripCard));
      expect(cards.map((c) => c.notSent), [_refused, _create, null]);
      expect(find.text(_notAccepted), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(
        find.byKey(const Key('my_trips_not_accepted_note')),
        findsOneWidget,
      );
      expect(find.text(_refusedListNote), findsOneWidget);
      // The waiting create keeps its own note.
      expect(find.text(_listNote), findsOneWidget);
      expect(find.text(_privacyNote), findsOneWidget);
    });

    testWidgets('a waiting create and a waiting cancel show both notes',
        (tester) async {
      waiting({'new': _create, 'cancelled': _change});
      loaded([
        _trip('new'),
        _trip('cancelled', status: TripStatus.cancelled),
      ]);

      await pump(tester, const Scaffold(body: BrowseTripsScreen()));

      final cards = tester.widgetList<TripCard>(find.byType(TripCard));
      expect(cards.map((c) => c.notSent), [_create, _change]);
      expect(find.text(_listNote), findsOneWidget);
      expect(find.text(_changeListNote), findsOneWidget);
      expect(find.text(_privacyNote), findsOneWidget);
    });

    testWidgets('one read of the queue for the list, own trips only',
        (tester) async {
      waiting({'b': _create});
      // FUP-608: the app-wide bloc can still hold another trucker's trip.
      loaded([
        _trip('a'),
        _trip('b'),
        _trip('other', truckerId: 'trucker-002'),
      ]);

      await pump(tester, const Scaffold(body: BrowseTripsScreen()));

      final asked = verify(() => trips.changesWaiting(captureAny())).captured;
      expect(asked, isNotEmpty);
      for (final ids in asked) {
        expect((ids as Iterable).toSet(), {'a', 'b'});
      }
      verifyNever(() => trips.changeWaiting(any()));
      final cards = tester.widgetList<TripCard>(find.byType(TripCard));
      expect(cards.map((c) => c.notSent), [null, _create]);
    });

    testWidgets('nothing waiting: no mark and no note', (tester) async {
      loaded([_trip('sent')]);

      await pump(tester, const Scaffold(body: BrowseTripsScreen()));

      expect(find.text(_notSent), findsNothing);
      expect(find.byKey(const Key('my_trips_not_sent_note')), findsNothing);
      expect(
        find.byKey(const Key('my_trips_change_not_sent_note')),
        findsNothing,
      );
      expect(find.text(_privacyNote), findsOneWidget);
    });

    testWidgets('a queue that cannot be read leaves the cards unmarked',
        (tester) async {
      when(() => trips.changesWaiting(any())).thenThrow(Exception('isar'));
      loaded([_trip('queued')]);

      await pump(tester, const Scaffold(body: BrowseTripsScreen()));

      expect(find.text(_notSent), findsNothing);
      expect(find.byType(TripCard), findsOneWidget);
    });

    testWidgets('the mark goes once the queue sent the trip', (tester) async {
      final counts = StreamController<({int pending, int failed})>.broadcast();
      addTearDown(counts.close);
      final queue = _MockSyncQueue();
      when(() => queue.watchCounts()).thenAnswer((_) => counts.stream);
      waiting({'queued': _create});
      loaded([_trip('queued')]);

      await pump(
        tester,
        const Scaffold(body: BrowseTripsScreen()),
        queue: queue,
      );
      expect(find.text(_notSent), findsOneWidget);

      waiting(const {});
      counts.add((pending: 0, failed: 0));
      await tester.pumpAndSettle();

      expect(find.text(_notSent), findsNothing);
      expect(find.byKey(const Key('my_trips_not_sent_note')), findsNothing);
    });

    testWidgets('the marks and both notes are translated', (tester) async {
      waiting({'queued': _create, 'cancelled': _change});
      loaded([
        _trip('queued'),
        _trip('cancelled', status: TripStatus.cancelled),
      ]);
      final am = await AppLocalizations.delegate.load(const Locale('am'));
      final om = await AppLocalizations.delegate.load(const Locale('om'));

      await pump(
        tester,
        const Scaffold(body: BrowseTripsScreen()),
        locale: const Locale('am'),
      );

      expect(find.text(am.listingNotSentYet), findsNWidgets(2));
      expect(find.text(am.myTripsNotSentNote), findsOneWidget);
      expect(find.text(am.myTripsChangeNotSentNote), findsOneWidget);
      for (final l10n in [am, om]) {
        expect(l10n.myTripsNotSentNote, contains(l10n.listingNotSentYet));
        expect(
          l10n.myTripsChangeNotSentNote,
          contains(l10n.listingNotSentYet),
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'am: the refused mark and its note; om names the same mark '
        '(FUP-693)', (tester) async {
      waiting({'refused': _refused});
      loaded([_trip('refused')]);
      final am = await AppLocalizations.delegate.load(const Locale('am'));
      final om = await AppLocalizations.delegate.load(const Locale('om'));

      await pump(
        tester,
        const Scaffold(body: BrowseTripsScreen()),
        locale: const Locale('am'),
      );

      expect(find.text(am.listingNotAccepted), findsOneWidget);
      expect(find.text(am.myTripsNotAcceptedNote), findsOneWidget);
      for (final l10n in [am, om]) {
        expect(
          l10n.myTripsNotAcceptedNote,
          contains(l10n.listingNotAccepted),
        );
      }
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a buyer browsing every trip never reads the queue',
      (tester) async {
    signIn('buyer-001', UserRole.buyer);
    waiting({'queued': _create});
    loaded([_trip('queued')]);

    await pump(tester, const Scaffold(body: BrowseTripsScreen()));

    expect(find.byType(TripCard), findsOneWidget);
    expect(find.text(_notSent), findsNothing);
    verifyNever(() => trips.changesWaiting(any()));
    verifyNever(() => trips.changeWaiting(any()));
  });

  group('the trip detail', () {
    testWidgets(
        'a waiting create: the owner sees "Not sent yet" with the '
        'buyers note', (tester) async {
      signIn('trucker-001', UserRole.trucker);
      waiting({'queued': _create});

      await pump(tester, TripDetailScreen(trip: _trip('queued')));

      expect(find.byKey(const Key('trip_not_sent_pill')), findsOneWidget);
      expect(find.text(_notSent), findsOneWidget);
      expect(find.text(_detailNote), findsOneWidget);
      expect(find.byKey(const Key('trip_change_not_sent_note')), findsNothing);
      verify(() => trips.changeWaiting('queued')).called(1);
    });

    testWidgets(
        'a waiting cancel keeps the Cancelled chip with a neutral not-sent '
        'note', (tester) async {
      signIn('trucker-001', UserRole.trucker);
      waiting({'cancelled': _change});

      await pump(
        tester,
        TripDetailScreen(
          trip: _trip('cancelled', status: TripStatus.cancelled),
        ),
      );

      expect(find.text('Cancelled'), findsWidgets);
      expect(find.byKey(const Key('trip_not_sent_pill')), findsNothing);
      final note = find.byKey(const Key('trip_change_not_sent_note'));
      expect(note, findsOneWidget);
      expect(
        find.descendant(of: note, matching: find.text(_notSent)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: note, matching: find.text(_changeDetailNote)),
        findsOneWidget,
      );
      expect(find.text(_detailNote), findsNothing);
    });

    testWidgets(
        'a refused create: the owner sees "Not accepted" with a note to '
        'cancel and post it again (FUP-693)', (tester) async {
      signIn('trucker-001', UserRole.trucker);
      waiting({'refused': _refused});

      await pump(tester, TripDetailScreen(trip: _trip('refused')));

      expect(find.byKey(const Key('trip_not_accepted_pill')), findsOneWidget);
      expect(find.text(_notAccepted), findsOneWidget);
      expect(find.byKey(const Key('trip_not_accepted_note')), findsOneWidget);
      expect(find.text(_refusedDetailNote), findsOneWidget);
      expect(find.byKey(const Key('trip_not_sent_pill')), findsNothing);
      expect(find.text(_detailNote), findsNothing);
      // Cancel is still there: it takes the trip off the phone.
      expect(find.text('Cancel Trip'), findsOneWidget);
    });

    testWidgets(
        'a refused create cancelled offline before the refusal: Cancel Trip '
        'is offered and sends the cancel; a cancelled trip that was not '
        'refused has none (FUP-693)', (tester) async {
      signIn('trucker-001', UserRole.trucker);
      waiting({'refused': _refused});

      await pump(
        tester,
        TripDetailScreen(trip: _trip('refused', status: TripStatus.cancelled)),
      );

      expect(find.text(_notAccepted), findsOneWidget);
      await tester.tap(find.text('Cancel Trip'));
      await tester.pumpAndSettle();
      // The confirm dialog's own Cancel Trip.
      await tester.tap(find.text('Cancel Trip').last);
      await tester.pumpAndSettle();
      final sent = verify(() => tripBloc.add(captureAny())).captured;
      expect(
        sent.whereType<CancelTrip>().map((e) => (e.tripId, e.truckerId)),
        [('refused', 'trucker-001')],
      );
    });

    testWidgets('a cancelled trip that was not refused has no Cancel Trip',
        (tester) async {
      signIn('trucker-001', UserRole.trucker);

      await pump(
        tester,
        TripDetailScreen(trip: _trip('gone', status: TripStatus.cancelled)),
      );

      expect(find.text('Cancel Trip'), findsNothing);
    });

    testWidgets('a sent trip shows neither', (tester) async {
      signIn('trucker-001', UserRole.trucker);

      await pump(tester, TripDetailScreen(trip: _trip('sent')));

      expect(find.text(_notSent), findsNothing);
      expect(find.text(_detailNote), findsNothing);
    });

    testWidgets('the mark goes once the queue sent the trip', (tester) async {
      final counts = StreamController<({int pending, int failed})>.broadcast();
      addTearDown(counts.close);
      final queue = _MockSyncQueue();
      when(() => queue.watchCounts()).thenAnswer((_) => counts.stream);
      signIn('trucker-001', UserRole.trucker);
      waiting({'queued': _create});

      await pump(tester, TripDetailScreen(trip: _trip('queued')), queue: queue);
      expect(find.text(_notSent), findsOneWidget);

      waiting(const {});
      counts.add((pending: 0, failed: 0));
      await tester.pumpAndSettle();

      expect(find.text(_notSent), findsNothing);
      expect(find.text(_detailNote), findsNothing);
    });

    for (final viewer in [
      ('buyer-001', UserRole.buyer),
      ('farmer-001', UserRole.farmer),
      ('trucker-002', UserRole.trucker),
    ]) {
      testWidgets('${viewer.$1} never reads the queue', (tester) async {
        signIn(viewer.$1, viewer.$2);
        waiting({'queued': _create});

        await pump(tester, TripDetailScreen(trip: _trip('queued')));

        expect(find.text(_notSent), findsNothing);
        verifyNever(() => trips.changeWaiting(any()));
      });

      testWidgets('${viewer.$1} never sees "Not accepted" (FUP-693)',
          (tester) async {
        signIn(viewer.$1, viewer.$2);
        waiting({'refused': _refused});

        await pump(tester, TripDetailScreen(trip: _trip('refused')));

        expect(find.text(_notAccepted), findsNothing);
        verifyNever(() => trips.changeWaiting(any()));
      });
    }

    testWidgets('on web nothing waits, so the owner sees no mark',
        (tester) async {
      signIn('trucker-001', UserRole.trucker);
      final api = _MockApiClient();
      final bloc = TripListingBloc(
        repository: WebTripListingRepository(api: api),
      );
      addTearDown(bloc.close);

      await pump(tester, TripDetailScreen(trip: _trip('queued')), bloc: bloc);

      expect(find.text(_notSent), findsNothing);
      expect(find.text(_detailNote), findsNothing);
      verifyZeroInteractions(api);
    });
  });
}
