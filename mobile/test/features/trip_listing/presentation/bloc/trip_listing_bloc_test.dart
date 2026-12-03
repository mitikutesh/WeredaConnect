import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';

import 'package:wereda_connect/core/database/schemas/crop_listing.dart';
import 'package:wereda_connect/core/database/schemas/delivery.dart';
import 'package:wereda_connect/core/database/schemas/payment.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/trip_listing/data/repositories/trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_event.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';

import '../../../../helpers/wait_for.dart';

/// FUP-414: an own-trip pull that answers when the test says so, as one on
/// flaky 3G.
class _HeldOwnTripSync extends Fake implements MarketplaceSync {
  final answer = Completer<bool>();
  final List<String> asked = [];

  @override
  Future<bool> pullOwnTrips({required String truckerId}) {
    asked.add(truckerId);
    return answer.future;
  }
}

/// Counts the trucker's list reads that completed.
class _CountingTripRepository extends TripListingRepository {
  _CountingTripRepository(Isar isar)
      : super(isar: isar, syncQueue: SyncQueue(isar));

  int reads = 0;

  @override
  Future<List<Trip>> getTripsByTrucker(String truckerId) async {
    final trips = await super.getTripsByTrucker(truckerId);
    reads++;
    return trips;
  }
}

void main() {
  group('TripListingBloc', () {
    late Isar isar;
    late Directory tempDir;
    late TripListingRepository repository;

    setUpAll(() async {
      await Isar.initializeIsarCore(download: true);
    });

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('trip_bloc_test_');
      isar = await Isar.open(
        [
          UserSchema,
          CropListingSchema,
          TripSchema,
          DeliverySchema,
          PaymentSchema,
          SyncOperationSchema,
        ],
        directory: tempDir.path,
        name: 'test_trip_bloc_${DateTime.now().millisecondsSinceEpoch}',
      );
      repository = TripListingRepository(
        isar: isar,
        syncQueue: SyncQueue(isar),
      );
    });

    tearDown(() async {
      await isar.close(deleteFromDisk: true);
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('initial state is TripListingInitial', () {
      final bloc = TripListingBloc(repository: repository);
      expect(bloc.state, const TripListingInitial());
      bloc.close();
    });

    test('emits [Loading, Loaded] on LoadTrips', () async {
      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      bloc.add(const LoadTrips(truckerId: 'trucker-001'));
      await waitForStates(states, 2);

      expect(states.length, 2);
      expect(states[0], isA<TripListingLoading>());
      expect(states[1], isA<TripsLoaded>());
      expect((states[1] as TripsLoaded).trips, isEmpty);
    });

    test('emits [Loading, Created] on CreateTrip', () async {
      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      bloc.add(
        CreateTrip(
          truckerId: 'trucker-001',
          truckerName: 'Test Trucker',
          truckerPhone: '+251911000000',
          fromWoreda: 'Bishoftu',
          toWoreda: 'Addis Ababa',
          departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
          capacity: 150.0,
          pricePerQuintal: 120.0,
        ),
      );
      await waitForStates(states, 2);

      expect(states.length, 2);
      expect(states[0], isA<TripListingLoading>());
      expect(states[1], isA<TripCreated>());
      expect((states[1] as TripCreated).trip.fromWoreda, 'Bishoftu');
    });

    test('emits [Loading, Loaded] on CancelTrip', () async {
      // Create a trip first
      final trip = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );

      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      // Load trips first so the BLoC has them in state for optimistic update
      bloc.add(const LoadTrips(truckerId: 'trucker-001'));
      await waitForStates(states, 2);

      states.clear();

      bloc.add(
        CancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        ),
      );
      await waitForStates(states, 2);

      expect(states.length, 2);
      expect(states[0], isA<TripListingLoading>());
      expect(states[1], isA<TripsLoaded>());
      // Trip should be cancelled now via optimistic update
      final loaded = states[1] as TripsLoaded;
      expect(loaded.trips.first.status, TripStatus.cancelled);
    });

    test('emits Loaded with filtered list on FilterTrips', () async {
      final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

      // Create some trips
      await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: departure,
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );
      await repository.createTrip(
        truckerId: 'trucker-002',
        truckerName: 'Test Trucker 2',
        truckerPhone: '+251911000001',
        fromWoreda: 'Adama',
        toWoreda: 'Hawassa',
        departureDate: departure,
        capacity: 100.0,
        pricePerQuintal: 80.0,
      );

      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      bloc.add(
        const FilterTrips(
          truckerId: 'trucker-001',
          fromWoreda: 'Bishoftu',
        ),
      );
      await waitForStates(states, 2);

      expect(states.length, 2);
      expect(states[0], isA<TripListingLoading>());
      expect(states[1], isA<TripsLoaded>());
      final loaded = states[1] as TripsLoaded;
      expect(loaded.fromWoredaFilter, 'Bishoftu');
      expect(loaded.trips.length, 1);
      expect(loaded.trips.first.fromWoreda, 'Bishoftu');
    });

    test('FilterTrips with no filters loads trucker trips', () async {
      final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

      await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: departure,
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );

      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      bloc.add(
        const FilterTrips(truckerId: 'trucker-001'),
      );
      await waitForStates(states, 2);

      expect(states.length, 2);
      expect(states[1], isA<TripsLoaded>());
      final loaded = states[1] as TripsLoaded;
      expect(loaded.trips.length, 1);
    });

    // --- Edge Case: Load Empty Trucker ---

    test('LoadTrips for nonexistent trucker emits empty list', () async {
      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      bloc.add(const LoadTrips(truckerId: 'nonexistent-trucker'));
      await waitForStates(states, 2);

      expect(states.length, 2);
      expect(states[0], isA<TripListingLoading>());
      expect(states[1], isA<TripsLoaded>());
      expect((states[1] as TripsLoaded).trips, isEmpty);
    });

    // --- Edge Case: Sequential Events ---

    test('Create then Load shows the created trip', () async {
      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      // Create a trip
      bloc.add(
        CreateTrip(
          truckerId: 'trucker-001',
          truckerName: 'Test Trucker',
          truckerPhone: '+251911000000',
          fromWoreda: 'Bishoftu',
          toWoreda: 'Addis Ababa',
          departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
          capacity: 150.0,
          pricePerQuintal: 120.0,
        ),
      );
      await waitForStates(states, 2);

      // Now load trips
      bloc.add(const LoadTrips(truckerId: 'trucker-001'));
      await waitForStates(states, 4);

      // Should have: Loading, Created, Loading, Loaded(1 trip)
      expect(states.length, 4);
      expect(states[1], isA<TripCreated>());
      expect(states[3], isA<TripsLoaded>());
      expect((states[3] as TripsLoaded).trips.length, 1);
      expect(
        (states[3] as TripsLoaded).trips.first.fromWoreda,
        'Bishoftu',
      );
    });

    // --- Edge Case: FilterTrips with toWoreda Only ---

    test('FilterTrips with toWoreda only filters correctly', () async {
      final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

      await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: departure,
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );
      await repository.createTrip(
        truckerId: 'trucker-002',
        truckerName: 'Test Trucker 2',
        truckerPhone: '+251911000001',
        fromWoreda: 'Adama',
        toWoreda: 'Hawassa',
        departureDate: departure,
        capacity: 100.0,
        pricePerQuintal: 80.0,
      );

      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      // NOTE: trucker-002's trip here goes to Hawassa, so the destination
      // filter excludes it either way — this case alone does NOT prove
      // trucker-scoping. The "scopes to the requesting trucker" tests below
      // (where trucker-002 shares the destination / there is no route filter)
      // are the discriminating proof for the Trucker visibility rule.
      bloc.add(
        const FilterTrips(
          truckerId: 'trucker-001',
          toWoreda: 'Addis Ababa',
        ),
      );
      await waitForStates(states, 2);

      expect(states.length, 2);
      expect(states[1], isA<TripsLoaded>());
      final loaded = states[1] as TripsLoaded;
      expect(loaded.toWoredaFilter, 'Addis Ababa');
      expect(loaded.trips.length, 1);
      expect(loaded.trips.first.toWoreda, 'Addis Ababa');
    });

    // --- Role visibility: Trucker MUST NOT see other truckers' trips ---

    test(
      'FilterTrips scopes to the requesting trucker even when another trucker '
      'shares the destination',
      () async {
        final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

        // Both truckers have a trip to the SAME destination trucker-001 filters
        // on. The old unscoped getOpenTrips would return BOTH; the scoped
        // getTripsByTrucker must return only trucker-001's. This test FAILS
        // under the pre-fix code, which is what makes it a real proof.
        await repository.createTrip(
          truckerId: 'trucker-001',
          truckerName: 'Test Trucker',
          truckerPhone: '+251911000000',
          fromWoreda: 'Bishoftu',
          toWoreda: 'Addis Ababa',
          departureDate: departure,
          capacity: 150.0,
          pricePerQuintal: 120.0,
        );
        await repository.createTrip(
          truckerId: 'trucker-002',
          truckerName: 'Test Trucker 2',
          truckerPhone: '+251911000001',
          fromWoreda: 'Adama',
          toWoreda: 'Addis Ababa',
          departureDate: departure,
          capacity: 100.0,
          pricePerQuintal: 80.0,
        );

        final bloc = TripListingBloc(repository: repository);
        addTearDown(bloc.close);
        final states = <TripListingState>[];
        final subscription = bloc.stream.listen(states.add);
        addTearDown(subscription.cancel);

        bloc.add(
          const FilterTrips(truckerId: 'trucker-001', toWoreda: 'Addis Ababa'),
        );
        await waitForStates(states, 2);

        expect(states.last, isA<TripsLoaded>());
        final loaded = states.last as TripsLoaded;
        expect(loaded.trips, isNotEmpty);
        expect(
          loaded.trips.every((t) => t.truckerId == 'trucker-001'),
          isTrue,
          reason: "trucker-002's trip to the same destination must not leak",
        );
        expect(loaded.trips.any((t) => t.truckerId == 'trucker-002'), isFalse);
      },
    );

    test(
      'FilterTrips with no route filter returns only the requesting '
      "trucker's trips",
      () async {
        final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

        await repository.createTrip(
          truckerId: 'trucker-001',
          truckerName: 'Test Trucker',
          truckerPhone: '+251911000000',
          fromWoreda: 'Bishoftu',
          toWoreda: 'Addis Ababa',
          departureDate: departure,
          capacity: 150.0,
          pricePerQuintal: 120.0,
        );
        await repository.createTrip(
          truckerId: 'trucker-002',
          truckerName: 'Test Trucker 2',
          truckerPhone: '+251911000001',
          fromWoreda: 'Adama',
          toWoreda: 'Hawassa',
          departureDate: departure,
          capacity: 100.0,
          pricePerQuintal: 80.0,
        );

        final bloc = TripListingBloc(repository: repository);
        addTearDown(bloc.close);
        final states = <TripListingState>[];
        final subscription = bloc.stream.listen(states.add);
        addTearDown(subscription.cancel);

        bloc.add(const FilterTrips(truckerId: 'trucker-001'));
        await waitForStates(states, 2);

        expect(states.last, isA<TripsLoaded>());
        final loaded = states.last as TripsLoaded;
        expect(loaded.trips.length, 1);
        expect(loaded.trips.every((t) => t.truckerId == 'trucker-001'), isTrue);
        expect(loaded.trips.any((t) => t.truckerId == 'trucker-002'), isFalse);
      },
    );

    // --- Edge Case: CancelTrip then LoadTrips Shows Cancelled ---

    test('CancelTrip then LoadTrips includes cancelled trip', () async {
      final trip = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );

      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      // Load trips first so the BLoC has them in state for optimistic update
      bloc.add(const LoadTrips(truckerId: 'trucker-001'));
      await waitForStates(states, 2);

      states.clear();

      bloc.add(
        CancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        ),
      );
      await waitForStates(states, 2);

      // CancelTrip uses optimistic update from loaded state
      expect(states.length, 2);
      expect(states[1], isA<TripsLoaded>());
      final loaded = states[1] as TripsLoaded;
      expect(loaded.trips.length, 1);
      expect(loaded.trips.first.status, TripStatus.cancelled);
    });

    // --- Edge Case: Multilingual Trip ---

    test('CreateTrip with Amharic names preserves characters', () async {
      final bloc = TripListingBloc(repository: repository);
      addTearDown(bloc.close);
      final states = <TripListingState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      bloc.add(
        CreateTrip(
          truckerId: 'trucker-001',
          truckerName: 'ታደሰ ወርቁ',
          truckerPhone: '+251911000000',
          fromWoreda: 'ቢሾፍቱ',
          toWoreda: 'አዲስ አበባ',
          departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
          capacity: 150.0,
          pricePerQuintal: 120.0,
        ),
      );
      await waitForStates(states, 2);

      expect(states[1], isA<TripCreated>());
      final created = states[1] as TripCreated;
      expect(created.trip.fromWoreda, 'ቢሾፍቱ');
      expect(created.trip.toWoreda, 'አዲስ አበባ');
    });

    // FUP-414: My trips waited for the own-trip pull before it showed the
    // stored trips: a spinner until the request timed out on flaky 3G.
    group('FUP-414: the stored trips first', () {
      late _HeldOwnTripSync sync;
      late _CountingTripRepository counting;
      late TripListingBloc bloc;
      late List<TripListingState> states;

      setUp(() {
        sync = _HeldOwnTripSync();
        counting = _CountingTripRepository(isar);
        bloc = TripListingBloc(repository: counting, marketplaceSync: sync);
        states = [];
        final subscription = bloc.stream.listen(states.add);
        addTearDown(subscription.cancel);
        addTearDown(bloc.close);
      });

      Future<Trip> createTrip({String toWoreda = 'Addis Ababa'}) =>
          repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: toWoreda,
            departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
            capacity: 150.0,
            pricePerQuintal: 120.0,
          );

      /// What a pull that brought a funding stores: [tripId] is matched.
      Future<void> pulledMatched(String tripId) => isar.writeTxn(() async {
            final trip =
                (await isar.trips.filter().tripIdEqualTo(tripId).findFirst())!
                  ..status = TripStatus.matched
                  ..version = 2;
            await isar.trips.put(trip);
          });

      test(
          'LoadTrips shows the stored trips while the pull is on its way, '
          'and the pulled status once the pull changed a trip', () async {
        final trip = await createTrip();

        bloc.add(const LoadTrips(truckerId: 'trucker-001'));
        await waitForStates(states, 2);

        expect(states[0], isA<TripListingLoading>());
        expect(
          (states[1] as TripsLoaded).trips.single.status,
          TripStatus.open,
        );
        expect(sync.answer.isCompleted, isFalse);
        expect(sync.asked, ['trucker-001']);

        await pulledMatched(trip.tripId);
        sync.answer.complete(true);
        await waitForStates(states, 3);

        expect(
          (states[2] as TripsLoaded).trips.single.status,
          TripStatus.matched,
        );
      });

      test('a pull that changed nothing paints nothing more', () async {
        await createTrip();
        bloc.add(const LoadTrips(truckerId: 'trucker-001'));
        await waitForStates(states, 2);

        sync.answer.complete(false);
        await pumpEventQueue();

        expect(states, hasLength(2));
        expect(counting.reads, 1);
      });

      test('a pull that fails offline leaves the stored trips, no error',
          () async {
        await createTrip();
        bloc.add(const LoadTrips(truckerId: 'trucker-001'));
        await waitForStates(states, 2);

        sync.answer.completeError(Exception('offline'));
        await pumpEventQueue();

        expect(states, hasLength(2));
        expect(bloc.state, isA<TripsLoaded>());
      });

      test(
          'a cancel made while the pull is on its way is not overwritten when '
          'the pull answers', () async {
        final trip = await createTrip();
        final other = await createTrip(toWoreda: 'Adama');
        bloc.add(const LoadTrips(truckerId: 'trucker-001'));
        await waitForStates(states, 2);

        bloc.add(CancelTrip(tripId: trip.tripId, truckerId: 'trucker-001'));
        await waitForStates(states, 4);
        final cancelled = states[3];
        expect(cancelled, isA<TripCancelled>());
        expect((cancelled as TripCancelled).tripId, trip.tripId);

        await pulledMatched(other.tripId);
        sync.answer.complete(true);
        // The load reads the pulled trips again, then finds the cancel's
        // state in place and leaves it.
        await waitFor(() => counting.reads == 2);
        await pumpEventQueue();

        expect(counting.reads, 2);
        expect(states, hasLength(4));
        expect(bloc.state, same(cancelled));
      });

      test(
          'with no trip stored (a fresh login) the spinner stays until the '
          'pull is done, then shows what it stored', () async {
        bloc.add(const LoadTrips(truckerId: 'trucker-001'));
        await waitFor(() => sync.asked.isNotEmpty);
        await pumpEventQueue();

        // Not "No trips found", which would invite a duplicate post.
        expect(states, [isA<TripListingLoading>()]);

        final trip = await createTrip();
        sync.answer.complete(true);
        await waitForStates(states, 2);

        expect((states[1] as TripsLoaded).trips.single.tripId, trip.tripId);
        expect(counting.reads, 2);
      });

      test(
          'with no trip stored, a pull that found none or failed ends the '
          'spinner with the empty list', () async {
        bloc.add(const LoadTrips(truckerId: 'trucker-001'));
        await waitFor(() => sync.asked.isNotEmpty);
        await pumpEventQueue();
        expect(states, hasLength(1));

        sync.answer.completeError(Exception('offline'));
        await waitForStates(states, 2);

        expect((states[1] as TripsLoaded).trips, isEmpty);
        expect(counting.reads, 1);
        expect(states, hasLength(2));
      });

      test(
          'with no trip stored, a create shown while the spinner waits is '
          'not overwritten when the pull answers', () async {
        bloc.add(const LoadTrips(truckerId: 'trucker-001'));
        await waitFor(() => sync.asked.isNotEmpty);

        bloc.add(
          CreateTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Adama',
            departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
            capacity: 150.0,
            pricePerQuintal: 120.0,
          ),
        );
        // The create's own Loading equals the one showing, so it is not
        // emitted again.
        await waitForStates(states, 2);
        final created = states[1];
        expect(created, isA<TripCreated>());

        sync.answer.complete(true);
        await waitFor(() => counting.reads == 2);
        await pumpEventQueue();

        expect(states, hasLength(2));
        expect(bloc.state, same(created));
      });

      test(
          'FilterTrips shows the stored trips of the route at once, and the '
          'pulled ones of the same route after', () async {
        final trip = await createTrip();
        await createTrip(toWoreda: 'Adama');

        bloc.add(
          const FilterTrips(truckerId: 'trucker-001', toWoreda: 'Addis Ababa'),
        );
        await waitForStates(states, 2);
        final shown = states[1] as TripsLoaded;
        expect(shown.trips.single.tripId, trip.tripId);
        expect(shown.toWoredaFilter, 'Addis Ababa');

        await pulledMatched(trip.tripId);
        sync.answer.complete(true);
        await waitForStates(states, 3);

        final pulled = states[2] as TripsLoaded;
        expect(pulled.trips.single.status, TripStatus.matched);
        expect(pulled.toWoredaFilter, 'Addis Ababa');
      });
    });
  });
}
