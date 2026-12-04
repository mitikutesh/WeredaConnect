import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';

import 'package:wereda_connect/core/database/schemas/crop_listing.dart';
import 'package:wereda_connect/core/database/schemas/delivery.dart';
import 'package:wereda_connect/core/database/schemas/payment.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/database/schemas/user.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/trip_listing/data/repositories/trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/domain/trip_change_waiting.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';

void main() {
  group('TripListingRepository', () {
    late Isar isar;
    late Directory tempDir;
    late SyncQueue syncQueue;
    late TripListingRepository repository;

    setUpAll(() async {
      await Isar.initializeIsarCore(download: true);
    });

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('trip_repo_test_');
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
        name: 'test_trip_repo_${DateTime.now().millisecondsSinceEpoch}',
      );
      syncQueue = SyncQueue(isar);
      repository = TripListingRepository(
        isar: isar,
        syncQueue: syncQueue,
      );
    });

    tearDown(() async {
      await isar.close(deleteFromDisk: true);
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('createTrip saves to Isar with correct fields', () async {
      final departureDate = DateTime.now().add(const Duration(days: 2)).toUtc();

      final trip = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: departureDate,
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );

      expect(trip.truckerId, 'trucker-001');
      expect(trip.fromWoreda, 'Bishoftu');
      expect(trip.toWoreda, 'Addis Ababa');
      expect(trip.capacity, 150.0);
      expect(trip.pricePerQuintal, 120.0);
      expect(trip.status, TripStatus.open);
      expect(trip.version, 1);
      expect(trip.matchedListings, isEmpty);
      expect(trip.tripId, isNotEmpty);

      // Verify persisted in Isar
      final fromDb =
          await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
      expect(fromDb, isNotNull);
      expect(fromDb!.fromWoreda, 'Bishoftu');
    });

    test('getTripById returns the trip or null when absent', () async {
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

      final found = await repository.getTripById(trip.tripId);
      expect(found, isNotNull);
      expect(found!.fromWoreda, 'Bishoftu');

      expect(await repository.getTripById('missing-id'), isNull);
    });

    test('createTrip enqueues sync operation', () async {
      await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );

      final pendingCount = await syncQueue.getPendingCount();
      expect(pendingCount, 1);

      final pending = await syncQueue.getPendingOperations();
      expect(pending.first.entityType, 'trip');
      expect(pending.first.action, 'create');
    });

    // trip-listing-api 2.1.0: the queued create carries the picked
    // destination's point (the live track's drop-off).
    test('createTrip queues the picked destination point', () async {
      PlaceRepository.instance.loadFromStringForTest(
        File('test/fixtures/woredas_sample.json').readAsStringSync(),
      );
      await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Adama',
        departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
        capacity: 150.0,
        pricePerQuintal: 120.0,
        toPlaceId: 'gn-adama',
      );

      final pending = await syncQueue.getPendingOperations();
      final data = jsonDecode(pending.first.data) as Map<String, dynamic>;
      expect(data['destinationLatitude'], 8.54);
      expect(data['destinationLongitude'], 39.27);
    });

    test('getTripsByTrucker returns only that trucker trips', () async {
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
      await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Debre Birhan',
        toWoreda: 'Adama',
        departureDate: departure,
        capacity: 200.0,
        pricePerQuintal: 100.0,
      );

      final trips = await repository.getTripsByTrucker('trucker-001');
      expect(trips.length, 2);
      expect(
        trips.every((t) => t.truckerId == 'trucker-001'),
        isTrue,
      );
    });

    test('getOpenTrips returns only open trips', () async {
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
      final tripToCancel = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Adama',
        toWoreda: 'Hawassa',
        departureDate: departure,
        capacity: 100.0,
        pricePerQuintal: 80.0,
      );

      // Cancel one trip
      await repository.cancelTrip(
        tripId: tripToCancel.tripId,
        truckerId: 'trucker-001',
      );

      final openTrips = await repository.getOpenTrips();
      expect(openTrips.length, 1);
      expect(openTrips.first.fromWoreda, 'Bishoftu');
    });

    test('getOpenTrips with fromWoreda filter', () async {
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

      final filtered = await repository.getOpenTrips(fromWoreda: 'Bishoftu');
      expect(filtered.length, 1);
      expect(filtered.first.fromWoreda, 'Bishoftu');
    });

    test('getOpenTrips with toWoreda filter', () async {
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

      final filtered = await repository.getOpenTrips(toWoreda: 'Hawassa');
      expect(filtered.length, 1);
      expect(filtered.first.toWoreda, 'Hawassa');
    });

    test('cancelTrip marks as cancelled and enqueues sync', () async {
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

      await repository.cancelTrip(
        tripId: trip.tripId,
        truckerId: 'trucker-001',
      );

      final fromDb =
          await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
      expect(fromDb!.status, TripStatus.cancelled);
      expect(fromDb.version, 2);

      // Should have 2 sync ops: create + the cancel. ESC-17: the cancel is an
      // update to cancelled, the one cancel path web sends too
      // (trip-listing-api.md 2.4.0), not the delete older builds queued.
      final pending = await syncQueue.getPendingOperations();
      expect(pending.length, 2);
      expect(pending.last.action, 'update');
      expect(pending.last.entityType, 'trip');

      // The cancel must carry the version the server still holds (1, the
      // pre-increment value), not the locally-bumped 2. Sending 2 fails the
      // server's optimistic-concurrency check and the cancel silently reverts.
      final cancelData = jsonDecode(pending.last.data) as Map<String, dynamic>;
      expect(cancelData, {'status': 'cancelled', 'version': 1});
    });

    test('start and mark delivered queue an update too', () async {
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
      await isar.writeTxn(() async {
        final row =
            await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
        row!.status = TripStatus.matched;
        await isar.trips.put(row);
      });

      await repository.startTrip(tripId: trip.tripId, truckerId: 'trucker-001');
      await repository.markDelivered(
        tripId: trip.tripId,
        truckerId: 'trucker-001',
      );

      final pending = await syncQueue.getPendingOperations();
      expect(
        [for (final op in pending.skip(1)) op.action],
        ['update', 'update'],
      );
    });

    // ESC-15 (trip-listing-api.md 2.0.0): `matched` means full, so a partly
    // booked open trip may start; the server allows `open -> inTransit` with
    // bookings and the trip detail screen offers Start for it.
    group('startTrip from open', () {
      Future<Trip> openTrip({double? bookedQuintals}) async {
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
        await isar.writeTxn(() async {
          final row =
              await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
          row!
            ..bookedQuintals = bookedQuintals
            ..remainingQuintals =
                bookedQuintals == null ? null : 150.0 - bookedQuintals;
          await isar.trips.put(row);
        });
        return trip;
      }

      test('with bookings, it starts and queues inTransit', () async {
        final trip = await openTrip(bookedQuintals: 20);

        final started = await repository.startTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        );

        expect(started.status, TripStatus.inTransit);
        expect(started.version, 2);
        final op = (await syncQueue.getPendingOperations()).last;
        expect(op.action, 'update');
        expect(
          jsonDecode(op.data),
          {'status': 'inTransit', 'version': 1},
        );
      });

      for (final booked in [null, 0.0]) {
        test('without bookings ($booked), it is refused and nothing queued',
            () async {
          final trip = await openTrip(bookedQuintals: booked);

          await expectLater(
            repository.startTrip(tripId: trip.tripId, truckerId: 'trucker-001'),
            throwsA(isA<TripValidationException>()),
          );

          final row =
              await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
          expect(row!.status, TripStatus.open);
          expect(await syncQueue.getPendingOperations(), hasLength(1));
        });
      }
    });

    // --- Contract Edge Cases: Capacity Boundaries ---

    test('createTrip with minimum capacity 0.1 quintals', () async {
      final trip = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
        capacity: 0.1,
        pricePerQuintal: 120.0,
      );

      expect(trip.capacity, 0.1);
      final fromDb =
          await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
      expect(fromDb!.capacity, closeTo(0.1, 0.001));
    });

    test('createTrip with maximum capacity 1000 quintals', () async {
      final trip = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
        capacity: 1000.0,
        pricePerQuintal: 120.0,
      );

      expect(trip.capacity, 1000.0);
    });

    test('createTrip with decimal precision in capacity', () async {
      final trip = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
        capacity: 150.75,
        pricePerQuintal: 120.50,
      );

      expect(trip.capacity, closeTo(150.75, 0.001));
      expect(trip.pricePerQuintal, closeTo(120.50, 0.001));
    });

    // --- Contract Edge Cases: Multilingual Woreda Names ---

    test('createTrip with Amharic woreda names', () async {
      final trip = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'ታደሰ ወርቁ',
        truckerPhone: '+251911000000',
        fromWoreda: 'ቢሾፍቱ',
        toWoreda: 'አዲስ አበባ',
        departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );

      expect(trip.fromWoreda, 'ቢሾፍቱ');
      expect(trip.toWoreda, 'አዲስ አበባ');

      final fromDb =
          await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
      expect(fromDb!.fromWoreda, 'ቢሾፍቱ');
      expect(fromDb.toWoreda, 'አዲስ አበባ');
    });

    test('getOpenTrips filters by Amharic woreda name', () async {
      final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

      await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'ቢሾፍቱ',
        toWoreda: 'አዲስ አበባ',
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

      final filtered = await repository.getOpenTrips(fromWoreda: 'ቢሾፍቱ');
      expect(filtered.length, 1);
      expect(filtered.first.fromWoreda, 'ቢሾፍቱ');
    });

    // --- Contract Edge Cases: Version Control ---

    test('createTrip always starts at version 1', () async {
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

      expect(trip.version, 1);
    });

    test('cancelTrip increments version to 2', () async {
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

      await repository.cancelTrip(
        tripId: trip.tripId,
        truckerId: 'trucker-001',
      );

      final fromDb =
          await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
      expect(fromDb!.version, 2);
    });

    // --- Contract Edge Cases: Cancel Behavior ---

    test('cancelTrip on non-existent trip throws TripValidationException',
        () async {
      expect(
        () => repository.cancelTrip(
          tripId: 'nonexistent-trip-id',
          truckerId: 'trucker-001',
        ),
        throwsA(isA<TripValidationException>()),
      );
    });

    test('cancelled trip excluded from getOpenTrips', () async {
      final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

      final trip1 = await repository.createTrip(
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
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: departure,
        capacity: 100.0,
        pricePerQuintal: 80.0,
      );

      // Cancel first trip
      await repository.cancelTrip(
        tripId: trip1.tripId,
        truckerId: 'trucker-001',
      );

      final openTrips = await repository.getOpenTrips(fromWoreda: 'Bishoftu');
      expect(openTrips.length, 1);
      expect(openTrips.first.truckerId, 'trucker-002');
    });

    // --- Contract Edge Cases: Sync Queue Integration ---

    test('createTrip sync operation contains correct entityType', () async {
      await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );

      final pending = await syncQueue.getPendingOperations();
      expect(pending.length, 1);
      expect(pending.first.entityType, 'trip');
      expect(pending.first.action, 'create');
      expect(pending.first.data, contains('"truckerId":"trucker-001"'));
      expect(pending.first.data, contains('"fromWoreda":"Bishoftu"'));
      expect(pending.first.data, contains('"capacity":150.0'));
    });

    test('multiple trips create separate sync operations', () async {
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
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Adama',
        toWoreda: 'Hawassa',
        departureDate: departure,
        capacity: 200.0,
        pricePerQuintal: 80.0,
      );

      final pending = await syncQueue.getPendingOperations();
      expect(pending.length, 2);

      // Each should have unique operation and entity IDs
      expect(pending[0].entityId, isNot(pending[1].entityId));
      expect(pending[0].operationId, isNot(pending[1].operationId));
    });

    // --- Contract Edge Cases: UUID Generation ---

    test('createTrip generates unique tripId for each trip', () async {
      final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

      final trip1 = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: departure,
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );
      final trip2 = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Adama',
        toWoreda: 'Hawassa',
        departureDate: departure,
        capacity: 100.0,
        pricePerQuintal: 80.0,
      );

      expect(trip1.tripId, isNot(trip2.tripId));
      expect(trip1.tripId.length, greaterThan(0));
      expect(trip2.tripId.length, greaterThan(0));
    });

    // --- Contract Edge Cases: Status Starts as Open ---

    test('createTrip always sets status to open', () async {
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

      expect(trip.status, TripStatus.open);
      expect(trip.matchedListings, isEmpty);
    });

    // --- Contract Edge Cases: Timestamp Handling ---

    test('createTrip sets createdAt and updatedAt to current UTC time',
        () async {
      final before = DateTime.now().toUtc();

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

      final after = DateTime.now().toUtc();

      expect(
        trip.createdAt.isAfter(before.subtract(const Duration(seconds: 1))),
        isTrue,
      );
      expect(
        trip.createdAt.isBefore(after.add(const Duration(seconds: 1))),
        isTrue,
      );
      expect(trip.updatedAt, trip.createdAt);
    });

    // --- Contract Edge Cases: Both fromWoreda and toWoreda Filters ---

    test('getOpenTrips with both fromWoreda and toWoreda filters', () async {
      final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

      await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'T1',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: departure,
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );
      await repository.createTrip(
        truckerId: 'trucker-002',
        truckerName: 'T2',
        truckerPhone: '+251911000001',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Hawassa',
        departureDate: departure,
        capacity: 100.0,
        pricePerQuintal: 80.0,
      );
      await repository.createTrip(
        truckerId: 'trucker-003',
        truckerName: 'T3',
        truckerPhone: '+251911000002',
        fromWoreda: 'Adama',
        toWoreda: 'Addis Ababa',
        departureDate: departure,
        capacity: 200.0,
        pricePerQuintal: 100.0,
      );

      final filtered = await repository.getOpenTrips(
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
      );
      expect(filtered.length, 1);
      expect(filtered.first.truckerId, 'trucker-001');
    });

    // --- Contract Edge Cases: getTripsByTrucker Includes All Statuses ---

    test('getTripsByTrucker includes cancelled trips', () async {
      final departure = DateTime.now().add(const Duration(days: 2)).toUtc();

      final trip = await repository.createTrip(
        truckerId: 'trucker-001',
        truckerName: 'Test Trucker',
        truckerPhone: '+251911000000',
        fromWoreda: 'Bishoftu',
        toWoreda: 'Addis Ababa',
        departureDate: departure,
        capacity: 150.0,
        pricePerQuintal: 120.0,
      );

      await repository.cancelTrip(
        tripId: trip.tripId,
        truckerId: 'trucker-001',
      );

      final trips = await repository.getTripsByTrucker('trucker-001');
      expect(trips.length, 1);
      expect(trips.first.status, TripStatus.cancelled);
    });

    test('getTripsByTrucker returns empty list for unknown trucker', () async {
      final trips = await repository.getTripsByTrucker('nonexistent-trucker');
      expect(trips, isEmpty);
    });

    test('getOpenTrips returns empty when no trips exist', () async {
      final trips = await repository.getOpenTrips();
      expect(trips, isEmpty);
    });

    // L-7: a cache from before a sync must not offer a truck whose
    // departure day is over in Ethiopia; the trucker still sees it.
    group('open trips from the start of today in Ethiopia', () {
      Trip cached(String id, DateTime departure) => Trip()
        ..tripId = id
        ..truckerId = 'trucker-001'
        ..truckerName = 'Test Trucker'
        ..truckerPhone = '+251911000000'
        ..fromWoreda = 'Meki'
        ..toWoreda = 'Addis Ababa'
        ..departureDate = departure
        ..capacity = 40
        ..pricePerQuintal = 90
        ..status = TripStatus.open
        ..matchedListings = <String>[]
        ..createdAt = DateTime.utc(2026, 10, 28)
        ..updatedAt = DateTime.utc(2026, 10, 28)
        ..version = 1;

      // Each trip is stored as Ethiopia midnight of its day (21:00 UTC).
      setUp(() async {
        await isar.writeTxn(() async {
          await isar.trips.putAll([
            cached('yesterday', DateTime.utc(2026, 11, 2, 21)), // 3 Nov
            cached('today', DateTime.utc(2026, 11, 3, 21)), // 4 Nov
            cached('tomorrow', DateTime.utc(2026, 11, 4, 21)), // 5 Nov
          ]);
        });
      });

      TripListingRepository at(DateTime now) => TripListingRepository(
            isar: isar,
            syncQueue: syncQueue,
            clock: () => now,
          );

      test('drops yesterday, keeps a trip leaving today all day', () async {
        for (final now in [
          DateTime.utc(2026, 11, 3, 21, 0, 1), // 00:00:01 in Addis Ababa
          DateTime.utc(2026, 11, 4, 20, 59, 59), // 23:59:59
        ]) {
          final open = await at(now).getOpenTrips();
          expect(
            open.map((t) => t.tripId).toSet(),
            {'today', 'tomorrow'},
            reason: 'at $now',
          );
        }
      });

      test('from the next Ethiopia midnight today has left too', () async {
        final open = await at(DateTime.utc(2026, 11, 4, 21)).getOpenTrips();
        expect(open.map((t) => t.tripId), ['tomorrow']);
      });

      test('the route filters keep the cutoff', () async {
        final open = await at(DateTime.utc(2026, 11, 4, 12))
            .getOpenTrips(fromWoreda: 'Meki', toWoreda: 'Addis Ababa');
        expect(open.map((t) => t.tripId).toSet(), {'today', 'tomorrow'});
      });

      test("the trucker's own trips and a read by id keep every departure",
          () async {
        final repo = at(DateTime.utc(2026, 11, 4, 21));
        final own = await repo.getTripsByTrucker('trucker-001');
        expect(
          own.map((t) => t.tripId).toSet(),
          {'yesterday', 'today', 'tomorrow'},
        );
        expect((await repo.getTripById('yesterday'))?.tripId, 'yesterday');
      });
    });

    // --- F-SEC-04: Client-side Validation Tests ---

    group('_validateTripData via createTrip', () {
      final validDeparture =
          DateTime.now().add(const Duration(days: 2)).toUtc();

      test('same fromWoreda and toWoreda throws TripValidationException',
          () async {
        expect(
          () => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Bishoftu',
            departureDate: validDeparture,
            capacity: 150.0,
            pricePerQuintal: 120.0,
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'toWoreda'),
          ),
        );
      });

      test('capacity below 0.1 throws TripValidationException', () async {
        expect(
          () => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Addis Ababa',
            departureDate: validDeparture,
            capacity: 0.05,
            pricePerQuintal: 120.0,
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'capacity'),
          ),
        );
      });

      test('capacity above 1000 throws TripValidationException', () async {
        expect(
          () => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Addis Ababa',
            departureDate: validDeparture,
            capacity: 1001.0,
            pricePerQuintal: 120.0,
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'capacity'),
          ),
        );
      });

      test('price below 0.01 throws TripValidationException', () async {
        expect(
          () => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Addis Ababa',
            departureDate: validDeparture,
            capacity: 150.0,
            pricePerQuintal: 0.005,
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'pricePerQuintal'),
          ),
        );
      });

      test('price above 10000 throws TripValidationException', () async {
        expect(
          () => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Addis Ababa',
            departureDate: validDeparture,
            capacity: 150.0,
            pricePerQuintal: 10001.0,
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'pricePerQuintal'),
          ),
        );
      });

      test('past departure date throws TripValidationException', () async {
        expect(
          () => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Addis Ababa',
            departureDate: DateTime.now().subtract(const Duration(hours: 1)),
            capacity: 150.0,
            pricePerQuintal: 120.0,
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'departureDate'),
          ),
        );
      });

      test('departure date over 30 days throws TripValidationException',
          () async {
        expect(
          () => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Addis Ababa',
            departureDate: DateTime.now().add(const Duration(days: 31)).toUtc(),
            capacity: 150.0,
            pricePerQuintal: 120.0,
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'departureDate'),
          ),
        );
      });

      test('invalid phone format throws TripValidationException', () async {
        final invalidPhones = [
          '+251abc123456',
          '+2519110000',
          '+252911000000',
          '+25191100000000',
          '091100000', // only 8 digits after 0
        ];

        for (final phone in invalidPhones) {
          expect(
            () => repository.createTrip(
              truckerId: 'trucker-001',
              truckerName: 'Test Trucker',
              truckerPhone: phone,
              fromWoreda: 'Bishoftu',
              toWoreda: 'Addis Ababa',
              departureDate: validDeparture,
              capacity: 150.0,
              pricePerQuintal: 120.0,
            ),
            throwsA(
              isA<TripValidationException>()
                  .having((e) => e.field, 'field', 'truckerPhone'),
            ),
            reason: 'Phone "$phone" should fail validation',
          );
        }
      });

      test('empty trucker name throws TripValidationException', () async {
        expect(
          () => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: '',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Addis Ababa',
            departureDate: validDeparture,
            capacity: 150.0,
            pricePerQuintal: 120.0,
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'truckerName'),
          ),
        );
      });

      test('trucker name over 100 chars throws TripValidationException',
          () async {
        expect(
          () => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'A' * 101,
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Addis Ababa',
            departureDate: validDeparture,
            capacity: 150.0,
            pricePerQuintal: 120.0,
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'truckerName'),
          ),
        );
      });
    });

    // --- F-SEC-04: cancelTrip Terminal State Validation ---

    group('cancelTrip terminal state validation', () {
      // ESC-17: the cancel is an update, so it follows the server's
      // transitions: only open or matched. A trip in transit is refused
      // locally, never queued.
      test('cancel an inTransit trip throws and queues nothing', () async {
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
        await isar.writeTxn(() async {
          trip.status = TripStatus.inTransit;
          await isar.trips.put(trip);
        });

        await expectLater(
          repository.cancelTrip(tripId: trip.tripId, truckerId: 'trucker-001'),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'status'),
          ),
        );
        final row =
            await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
        expect(row!.status, TripStatus.inTransit);
        expect(await syncQueue.getPendingOperations(), hasLength(1));
      });

      test('cancel a matched trip is allowed', () async {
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
        await isar.writeTxn(() async {
          trip.status = TripStatus.matched;
          await isar.trips.put(trip);
        });

        await repository.cancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        );

        final row =
            await isar.trips.filter().tripIdEqualTo(trip.tripId).findFirst();
        expect(row!.status, TripStatus.cancelled);
      });

      test('cancel a delivered trip throws TripValidationException', () async {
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

        // Simulate delivered status directly in Isar
        await isar.writeTxn(() async {
          trip.status = TripStatus.delivered;
          trip.updatedAt = DateTime.now().toUtc();
          await isar.trips.put(trip);
        });

        expect(
          () => repository.cancelTrip(
            tripId: trip.tripId,
            truckerId: 'trucker-001',
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'status')
                .having(
                  (e) => e.message,
                  'message',
                  contains('cannot be cancelled'),
                ),
          ),
        );
      });

      test('cancel an already cancelled trip throws TripValidationException',
          () async {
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

        await repository.cancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        );

        expect(
          () => repository.cancelTrip(
            tripId: trip.tripId,
            truckerId: 'trucker-001',
          ),
          throwsA(
            isA<TripValidationException>()
                .having((e) => e.field, 'field', 'status')
                .having(
                  (e) => e.message,
                  'message',
                  contains('cancelled'),
                ),
          ),
        );
      });
    });

    // FUP-541: My Trips and the trip detail mark the trucker's trip whose
    // change is still in the phone's queue, a create apart from a status
    // change.
    group('a change still waiting to reach the server', () {
      Future<Trip> create() => repository.createTrip(
            truckerId: 'trucker-001',
            truckerName: 'Test Trucker',
            truckerPhone: '+251911000000',
            fromWoreda: 'Bishoftu',
            toWoreda: 'Addis Ababa',
            departureDate: DateTime.now().add(const Duration(days: 2)).toUtc(),
            capacity: 150.0,
            pricePerQuintal: 120.0,
          );

      Future<void> sendAll() async {
        for (final op in await syncQueue.getPendingOperations()) {
          await syncQueue.markAsSynced(op.operationId);
        }
      }

      test('a trip created on this phone waits as a create until it was sent',
          () async {
        final trip = await create();
        expect(
          await repository.changeWaiting(trip.tripId),
          TripChangeWaiting.create,
        );

        final op = (await syncQueue.getPendingOperations()).single;
        await syncQueue.markAsSyncing(op.operationId);
        expect(
          await repository.changeWaiting(trip.tripId),
          TripChangeWaiting.create,
        );

        await syncQueue.markAsSynced(op.operationId);
        expect(await repository.changeWaiting(trip.tripId), isNull);
      });

      test('a cancel of a trip the server holds waits as a status change',
          () async {
        final trip = await create();
        await sendAll();

        await repository.cancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        );

        expect(
          await repository.changeWaiting(trip.tripId),
          TripChangeWaiting.statusChange,
        );
        expect(
          await repository.changesWaiting([trip.tripId]),
          {trip.tripId: TripChangeWaiting.statusChange},
        );
      });

      test('a trip created and cancelled offline still waits as a create',
          () async {
        final trip = await create();
        await repository.cancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        );

        expect(
          await repository.changeWaiting(trip.tripId),
          TripChangeWaiting.create,
        );
      });

      // FUP-693: a create refused for good no longer waits; it reads
      // refused instead.
      test(
          'a change failed out of retries still waits, a refused create '
          'reads refused', () async {
        final failed = await create();
        final refused = await create();
        final ops = await syncQueue.getPendingOperations();
        final failedOp = ops.singleWhere((o) => o.entityId == failed.tripId);
        final refusedOp = ops.singleWhere((o) => o.entityId == refused.tripId);
        for (var i = 0; i < SyncQueue.maxRetries; i++) {
          await syncQueue.markAsFailed(failedOp.operationId);
        }
        await syncQueue.markAsRejected(refusedOp.operationId);

        expect(
          await repository.changeWaiting(failed.tripId),
          TripChangeWaiting.create,
        );
        expect(
          await repository.changeWaiting(refused.tripId),
          TripChangeWaiting.refused,
        );
        expect(
          await repository.changesWaiting([failed.tripId, refused.tripId]),
          {
            failed.tripId: TripChangeWaiting.create,
            refused.tripId: TripChangeWaiting.refused,
          },
        );
      });

      test('the batch read answers only for the trips asked, and only trips',
          () async {
        final created = await create();
        final sent = await create();
        final cancelled = await create();
        final other = await create();
        for (final op in await syncQueue.getPendingOperations()) {
          if (op.entityId != created.tripId && op.entityId != other.tripId) {
            await syncQueue.markAsSynced(op.operationId);
          }
        }
        await repository.cancelTrip(
          tripId: cancelled.tripId,
          truckerId: 'trucker-001',
        );
        // A crop listing operation with the same id is not a trip's.
        await syncQueue.enqueue(
          userId: 'farmer-001',
          entityType: 'crop_listing',
          entityId: sent.tripId,
          action: 'create',
          data: '{}',
          operationId: 'crop-op-1',
        );

        expect(
          await repository.changesWaiting(
            [created.tripId, sent.tripId, cancelled.tripId],
          ),
          {
            created.tripId: TripChangeWaiting.create,
            cancelled.tripId: TripChangeWaiting.statusChange,
          },
        );
        expect(await repository.changesWaiting(const []), isEmpty);
        expect(
          await repository.changesWaiting([other.tripId, 'unknown']),
          {other.tripId: TripChangeWaiting.create},
        );
      });
    });

    // FUP-693: a trip create the server refused for good by a code that
    // says nothing it holds (TRIP_VALIDATION) stays on the phone, reads
    // refused, and its cancel only takes it off the phone.
    group('a create refused for good', () {
      Future<Trip> createRefused() async {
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
        final op =
            (await syncQueue.waitingOperationsFor('trip', trip.tripId)).single;
        await syncQueue.markAsRejected(op.operationId);
        return trip;
      }

      test('wins over a change queued on top of it', () async {
        final trip = await createRefused();
        // A status change an earlier build queued after the refusal.
        await syncQueue.enqueue(
          userId: 'trucker-001',
          entityType: 'trip',
          entityId: trip.tripId,
          action: 'update',
          data: jsonEncode({'status': 'cancelled', 'version': 1}),
          operationId: 'op-late-cancel',
        );

        expect(
          await repository.changeWaiting(trip.tripId),
          TripChangeWaiting.refused,
        );
      });

      test('cancel takes it off the phone and sends nothing', () async {
        final trip = await createRefused();
        await syncQueue.enqueue(
          userId: 'trucker-001',
          entityType: 'trip',
          entityId: trip.tripId,
          action: 'update',
          data: jsonEncode({'status': 'cancelled', 'version': 1}),
          operationId: 'op-late-cancel',
        );
        expect(await syncQueue.getFailedCount(), 1);

        await repository.cancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        );

        expect(await isar.trips.getByTripId(trip.tripId), isNull);
        // Nothing waits or counts as "Not sent", and nothing new was queued.
        expect(await syncQueue.getPendingOperations(), isEmpty);
        expect(
          await syncQueue.hasWaitingOperationsFor('trip', trip.tripId),
          isFalse,
        );
        expect(await syncQueue.getFailedCount(), 0);
        expect(await repository.changeWaiting(trip.tripId), isNull);
        expect(
          await isar.syncOperations
              .filter()
              .entityIdEqualTo(trip.tripId)
              .count(),
          2,
        );
      });

      test(
          'a trip cancelled offline before its create was refused reads '
          'refused, and a second cancel takes it off the phone', () async {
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
        // Idempotency keys have millisecond resolution.
        await Future<void>.delayed(const Duration(milliseconds: 2));
        await repository.cancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        );
        final ops = await syncQueue.waitingOperationsFor('trip', trip.tripId);
        expect(ops.map((o) => o.action), ['create', 'update']);
        // The sync refuses the create and rejects the cancel behind it.
        await syncQueue.markAsRejected(ops.first.operationId);
        await syncQueue.rejectOpenOperationsFor('trip', trip.tripId);
        expect(
          (await isar.trips.getByTripId(trip.tripId))!.status,
          TripStatus.cancelled,
        );
        expect(
          await repository.changeWaiting(trip.tripId),
          TripChangeWaiting.refused,
        );

        await repository.cancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        );

        expect(await isar.trips.getByTripId(trip.tripId), isNull);
        expect(await syncQueue.getPendingOperations(), isEmpty);
        expect(await syncQueue.getFailedCount(), 0);
      });

      test("another trucker's cancel is refused as before", () async {
        final trip = await createRefused();

        await expectLater(
          () => repository.cancelTrip(
            tripId: trip.tripId,
            truckerId: 'trucker-002',
          ),
          throwsA(isA<TripValidationException>()),
        );
        expect(await isar.trips.getByTripId(trip.tripId), isNotNull);
        expect(
          await repository.changeWaiting(trip.tripId),
          TripChangeWaiting.refused,
        );
      });

      test('a refused cancel of a trip the server holds is not one', () async {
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
        final create = (await syncQueue.getPendingOperations()).single;
        await syncQueue.markAsSynced(create.operationId);
        await repository.cancelTrip(
          tripId: trip.tripId,
          truckerId: 'trucker-001',
        );
        final cancel = (await syncQueue.getPendingOperations()).single;
        await syncQueue.markAsRejected(cancel.operationId);

        expect(await repository.changeWaiting(trip.tripId), isNull);
        expect(await isar.trips.getByTripId(trip.tripId), isNotNull);
      });
    });
  });
}
