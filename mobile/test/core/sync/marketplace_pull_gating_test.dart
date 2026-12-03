import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';

import 'package:wereda_connect/core/database/schemas/crop_listing.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/crop_listing/data/repositories/crop_listing_repository.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_bloc.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_event.dart';
import 'package:wereda_connect/features/crop_listing/presentation/bloc/crop_listing_state.dart';
import 'package:wereda_connect/features/trip_listing/data/repositories/trip_listing_repository.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_bloc.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_event.dart';
import 'package:wereda_connect/features/trip_listing/presentation/bloc/trip_listing_state.dart';

import '../../helpers/wait_for.dart';
import '../../helpers/crop_photo_fixtures.dart';

/// Counts pull invocations so we can assert which BLoC events trigger a
/// marketplace pull. This guards the HARD CLAUDE.md role rule: only Buyer
/// marketplace-browse events may pull ALL crops/trips; owner-scoped
/// (Farmer/Trucker) events MUST NOT, or they would leak others' data.
class _SpyMarketplaceSync implements MarketplaceSync {
  int crops = 0;
  int trips = 0;
  int all = 0;
  int deliveries = 0;

  @override
  Future<void> pullCrops() async => crops++;

  @override
  Future<void> pullTrips() async => trips++;

  /// FUP-374: the trucker ids the own-trip pull was asked for.
  final List<String> ownTrips = [];

  @override
  Future<bool> pullOwnTrips({required String truckerId}) async {
    ownTrips.add(truckerId);
    return false;
  }

  /// FUP-498: the farmer ids the own-listing pull was asked for.
  final List<String> ownCrops = [];

  @override
  Future<bool> pullOwnCrops({required String farmerId}) async {
    ownCrops.add(farmerId);
    return false;
  }

  @override
  Future<void> pullDeliveries() async => deliveries++;

  int orders = 0;

  @override
  Future<void> pullOrders({required String userId, String? role}) async =>
      orders++;

  @override
  Future<Order?> pullOrder(String orderId) async => null;

  @override
  Future<void> pullAll() async => all++;
}

void main() {
  late Isar isar;
  late Directory tempDir;
  late _SpyMarketplaceSync spy;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('pull_gating_test_');
    isar = await Isar.open(
      [CropListingSchema, TripSchema, SyncOperationSchema],
      directory: tempDir.path,
      name: 'test_pull_gating_${DateTime.now().microsecondsSinceEpoch}',
    );
    spy = _SpyMarketplaceSync();
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('CropListingBloc marketplace-pull gating', () {
    CropListingBloc build() => CropListingBloc(
          repository: CropListingRepository(
            photoFiles: tempCropPhotoFileStore(),
            isar: isar,
            syncQueue: SyncQueue(isar),
          ),
          marketplaceSync: spy,
        );

    test('LoadActiveListings (Buyer marketplace) pulls crops', () async {
      final bloc = build();
      addTearDown(bloc.close);
      bloc.add(const LoadActiveListings());
      await waitFor(() => bloc.state is CropListingsLoaded);
      expect(spy.crops, 1);
      expect(spy.ownCrops, isEmpty);
    });

    // FUP-498: the farmer's list pulls the farmer's own list (to remove the
    // listings deleted elsewhere), never the market.
    test(
        'LoadCropListings (Farmer own listings) pulls only the farmer\'s own '
        'list, not the market', () async {
      final bloc = build();
      addTearDown(bloc.close);
      bloc.add(const LoadCropListings(farmerId: 'farmer-1'));
      await waitFor(() => bloc.state is CropListingsLoaded);
      await waitFor(() => spy.ownCrops.isNotEmpty);
      expect(spy.crops, 0, reason: 'a Farmer must not pull the whole market');
      expect(spy.all, 0);
      expect(spy.ownCrops, ['farmer-1']);
    });
  });

  group('TripListingBloc marketplace-pull gating', () {
    TripListingBloc build() => TripListingBloc(
          repository: TripListingRepository(
            isar: isar,
            syncQueue: SyncQueue(isar),
          ),
          marketplaceSync: spy,
        );

    test('LoadOpenTrips (Buyer marketplace) pulls trips', () async {
      final bloc = build();
      addTearDown(bloc.close);
      bloc.add(const LoadOpenTrips());
      await waitFor(() => bloc.state is TripsLoaded);
      expect(spy.trips, 1);
      expect(spy.ownTrips, isEmpty);
    });

    // FUP-374: the trucker's list pulls the trucker's own trips (every
    // status), never the market.
    test(
        'LoadTrips (Trucker own trips) pulls only the trucker\'s own trips, '
        'not the market', () async {
      final bloc = build();
      addTearDown(bloc.close);
      bloc.add(const LoadTrips(truckerId: 'trucker-1'));
      await waitFor(() => bloc.state is TripsLoaded);
      // FUP-414: the stored trips paint first, the pull runs after them.
      await waitFor(() => spy.ownTrips.isNotEmpty);
      expect(spy.trips, 0, reason: 'a Trucker must not pull the whole market');
      expect(spy.all, 0);
      expect(spy.ownTrips, ['trucker-1']);
    });

    test(
        'FilterTrips (Trucker own trips) pulls only the trucker\'s own trips, '
        'not the market', () async {
      final bloc = build();
      addTearDown(bloc.close);
      bloc.add(const FilterTrips(truckerId: 'trucker-1', fromWoreda: 'Adama'));
      await waitFor(() => bloc.state is TripsLoaded);
      await waitFor(() => spy.ownTrips.isNotEmpty);
      expect(spy.trips, 0);
      expect(spy.ownTrips, ['trucker-1']);
    });
  });
}
