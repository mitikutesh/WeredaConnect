import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/buyer_intent.dart';
import 'package:wereda_connect/core/database/schemas/crop_listing.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/sync/order_lead_store.dart';
import 'package:wereda_connect/features/buyer/data/repositories/buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/domain/services/match_scorer.dart';
import 'package:wereda_connect/features/buyer/domain/services/matching_service.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_centroids.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_locator.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';

/// The centroid table only: these tests never read the bundled place list,
/// so no load fails in the background (FUP-227).
Future<WoredaLocator> _tableOnly() async => WoredaCentroids.lookup;

/// Direct tests for the Isar-backed on-device [MatchingService] — the trip
/// filtering, capacity boundary, tie-break ordering, and count/results
/// consistency that are NOT covered by the shared scorer tests.
void main() {
  group('MatchingService (Isar-backed)', () {
    late Isar isar;
    late Directory tempDir;
    late MatchingService service;
    late BuyerIntentRepository repository;

    setUpAll(() async {
      await Isar.initializeIsarCore(download: true);
    });

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('matching_service_');
      isar = await Isar.open(
        [BuyerIntentSchema, CropListingSchema, TripSchema],
        directory: tempDir.path,
        name: 'match_svc_${DateTime.now().microsecondsSinceEpoch}',
      );
      service = MatchingService(isar: isar, woredaLocator: _tableOnly);
      repository = BuyerIntentRepository(isar: isar);
    });

    tearDown(() async {
      await isar.close(deleteFromDisk: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    Future<void> putCrop({
      required String id,
      String cropType = 'wheat',
      double quantity = 10,
      double pricePerKg = 100,
      String locationName = 'Assosa',
      int? ownerReliabilityPct,
    }) async {
      await isar.writeTxn(() async {
        await isar.cropListings.putByListingId(
          CropListing()
            ..listingId = id
            ..farmerId = 'farmer-1'
            ..farmerName = 'Farmer'
            ..cropType = cropType
            ..quantity = quantity
            ..pricePerKg = pricePerKg
            ..location = (LatLng()
              ..latitude = 0
              ..longitude = 0)
            ..locationName = locationName
            ..description = ''
            ..ownerReliabilityPct = ownerReliabilityPct
            ..status = ListingStatus.active
            ..createdAt = DateTime.now().toUtc()
            ..updatedAt = DateTime.now().toUtc()
            ..version = 1,
        );
      });
    }

    Future<void> putTrip({
      required String id,
      required String fromWoreda,
      String toWoreda = 'AddisAbeba',
      double capacity = 100,
      double pricePerQuintal = 10,
      Duration departsIn = const Duration(days: 2),
      DateTime? departureDate,
      int? ownerReliabilityPct,
      double? remainingQuintals,
    }) async {
      await isar.writeTxn(() async {
        await isar.trips.putByTripId(
          Trip()
            ..tripId = id
            ..truckerId = 'trucker-1'
            ..truckerName = 'Trucker'
            ..truckerPhone = '+251900000000'
            ..fromWoreda = fromWoreda
            ..toWoreda = toWoreda
            ..departureDate =
                departureDate ?? DateTime.now().toUtc().add(departsIn)
            ..capacity = capacity
            ..remainingQuintals = remainingQuintals
            ..pricePerQuintal = pricePerQuintal
            ..ownerReliabilityPct = ownerReliabilityPct
            ..status = TripStatus.open
            ..matchedListings = <String>[]
            ..createdAt = DateTime.now().toUtc()
            ..updatedAt = DateTime.now().toUtc()
            ..version = 1,
        );
      });
    }

    BuyerIntent buildIntent({
      String cropType = 'wheat',
      double quantityNeeded = 5,
      double maxPricePerKg = 150,
      String deliveryWoreda = 'AddisAbeba',
      DateTime? neededByDate,
    }) {
      return BuyerIntent()
        ..intentId = 'i1'
        ..buyerId = 'buyer-1'
        ..cropType = cropType
        ..quantityNeeded = quantityNeeded
        ..maxPricePerKg = maxPricePerKg
        ..deliveryWoreda = deliveryWoreda
        ..neededByDate = neededByDate
        ..status = BuyerIntentStatus.active
        ..createdAt = DateTime.now().toUtc()
        ..updatedAt = DateTime.now().toUtc()
        ..version = 1;
    }

    test('a crop with a blank location does not leak onto every open trip',
        () async {
      // Regression: an empty needle in `String.contains('')` is always true,
      // which would match the crop to every open trip.
      await putCrop(id: 'crop-blank', locationName: '');
      await putTrip(id: 'trip-1', fromWoreda: 'Assosa');

      final results = await service.matchListingsForIntent(buildIntent());

      expect(results, hasLength(1), reason: 'the crop is still a candidate');
      expect(
        results.single.suggestedTrips,
        isEmpty,
        reason: 'a blank crop location must not match any trip',
      );
    });

    test('a trip with capacity exactly equal to the need is included',
        () async {
      // capacityGreaterThan(need - 0.01) → inclusive >= at the boundary.
      // Crop defaults to woreda 'Assosa' (matching the trip); need defaults to 5.
      await putCrop(id: 'crop-1');
      await putTrip(id: 'trip-eq', fromWoreda: 'Assosa', capacity: 5);

      final results = await service.matchListingsForIntent(buildIntent());

      expect(results, hasLength(1));
      expect(
        results.single.suggestedTrips,
        hasLength(1),
        reason: 'capacity == need must be accepted',
      );
    });

    test('neededByDate drops trips departing after the deadline', () async {
      await putCrop(id: 'crop-1'); // woreda 'Assosa'
      // In-time trip departs in 3 days; late trip departs in 10 days.
      await putTrip(
        id: 'trip-intime',
        fromWoreda: 'Assosa',
        departsIn: const Duration(days: 3),
      );
      await putTrip(
        id: 'trip-late',
        fromWoreda: 'Assosa',
        departsIn: const Duration(days: 10),
      );

      final results = await service.matchListingsForIntent(
        buildIntent(
          neededByDate: DateTime.now().toUtc().add(const Duration(days: 5)),
        ),
      );

      expect(results, hasLength(1));
      final tripIds =
          results.single.suggestedTrips.map((t) => t.tripId).toList();
      expect(
        tripIds,
        ['trip-intime'],
        reason: 'the trip departing after the deadline must be dropped',
      );
    });

    test('no neededByDate keeps all otherwise-matching trips', () async {
      await putCrop(id: 'crop-1');
      await putTrip(
        id: 'trip-far-out',
        fromWoreda: 'Assosa',
        departsIn: const Duration(days: 40),
      );

      final results = await service.matchListingsForIntent(buildIntent());

      expect(results.single.suggestedTrips, hasLength(1));
    });

    test('FUP-85: a trip departing today is still suggested later the same day',
        () async {
      // A trip leaving today stores its departureDate as the instant of
      // Ethiopia local midnight (UTC+3), which is already in the past by
      // mid-morning. The old instant filter dropped it; it must now stay
      // eligible until Ethiopia midnight, while yesterday's trip is dropped.
      final nowEat = DateTime.now().toUtc().add(const Duration(hours: 3));
      final todayStart = DateTime.utc(nowEat.year, nowEat.month, nowEat.day)
          .subtract(const Duration(hours: 3));
      final yesterdayStart = todayStart.subtract(const Duration(days: 1));

      await putCrop(id: 'crop-1'); // woreda 'Assosa'
      await putTrip(
        id: 'trip-today',
        fromWoreda: 'Assosa',
        departureDate: todayStart,
      );
      await putTrip(
        id: 'trip-yesterday',
        fromWoreda: 'Assosa',
        departureDate: yesterdayStart,
      );

      final trips = await service.findTripsForListing(
        (await isar.cropListings.getByListingId('crop-1'))!,
        'AddisAbeba',
        5,
      );

      expect(
        trips.map((t) => t.tripId),
        ['trip-today'],
        reason: 'today stays eligible all day; a past day is dropped',
      );
    });

    group('FUP-122: the commitments order lead', () {
      // One fixed clock for the service and the trips, so the 24 hour
      // boundary is exact (the server refuses departureDate < now + 24h).
      final now = DateTime.now().toUtc();
      final nowEat = now.add(const Duration(hours: 3));
      final todayStart = DateTime.utc(nowEat.year, nowEat.month, nowEat.day)
          .subtract(const Duration(hours: 3));
      const allTrips = ['trip-today', 'trip-23h', 'trip-24h', 'trip-30h'];
      const pastTheLead = ['trip-24h', 'trip-30h'];

      Future<void> putLeadTrips() async {
        await putCrop(id: 'crop-1'); // woreda 'Assosa'
        // Cheapest first, so the expected order is the order of departure.
        await putTrip(
          id: 'trip-today',
          fromWoreda: 'Assosa',
          departureDate: todayStart,
          pricePerQuintal: 5,
        );
        await putTrip(
          id: 'trip-23h',
          fromWoreda: 'Assosa',
          departureDate: now.add(const Duration(hours: 23)),
          pricePerQuintal: 6,
        );
        await putTrip(
          id: 'trip-24h',
          fromWoreda: 'Assosa',
          departureDate: now.add(const Duration(hours: 24)),
          pricePerQuintal: 7,
        );
        await putTrip(
          id: 'trip-30h',
          fromWoreda: 'Assosa',
          departureDate: now.add(const Duration(hours: 30)),
          pricePerQuintal: 8,
        );
      }

      MatchingService serviceWithLead(int? hours) => MatchingService(
            isar: isar,
            orderLeadHours: () async => hours,
            clock: () => now,
            woredaLocator: _tableOnly,
          );

      Future<List<String>> suggestedIds(MatchingService svc) async {
        final trips = await svc.findTripsForListing(
          (await isar.cropListings.getByListingId('crop-1'))!,
          'AddisAbeba',
          5,
        );
        return trips.map((t) => t.tripId).toList();
      }

      test('on: a trip leaving in under 24 hours is not suggested', () async {
        await putLeadTrips();

        expect(
          await suggestedIds(serviceWithLead(24)),
          pastTheLead,
          reason: 'today and +23h are refused by the order create; '
              '+24h exactly is still taken',
        );
      });

      test('on: the match results suggest the same trips', () async {
        await putLeadTrips();

        final results =
            await serviceWithLead(24).matchListingsForIntent(buildIntent());

        expect(results, hasLength(1));
        expect(
          results.single.suggestedTrips.map((t) => t.tripId),
          pastTheLead,
        );
      });

      test('off (lead 0): FUP-85 holds, a trip today is still suggested',
          () async {
        await putLeadTrips();

        expect(await suggestedIds(serviceWithLead(0)), allTrips);
      });

      test('unknown lead: FUP-85 holds', () async {
        await putLeadTrips();

        expect(await suggestedIds(serviceWithLead(null)), allTrips);
      });

      test('by default it reads the lead the last trip pull cached', () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await putLeadTrips();
        final svc = MatchingService(
          isar: isar,
          clock: () => now,
          woredaLocator: _tableOnly,
        );

        expect(await suggestedIds(svc), allTrips, reason: 'nothing cached');

        await OrderLeadStore().write(24);
        expect(await suggestedIds(svc), pastTheLead);
      });
    });

    test('equal-score crops are tie-broken by cheaper crop price', () async {
      // Two identical-scoring crops (both within budget → equal price score;
      // both in woredas disjoint from the delivery woreda → equal geoNeutral).
      // The cheaper crop ranks first — the SAME tie-break as the server's
      // GET /match (score DESC, then pricePerKg ASC), so the ranking does not
      // reorder when the buyer switches between online and offline.
      await putCrop(id: 'crop-pricey', locationName: 'Gambela');
      await putCrop(id: 'crop-cheap', pricePerKg: 90);

      final results = await service.matchListingsForIntent(buildIntent());

      expect(results, hasLength(2));
      expect(
        results.first.matchScore,
        closeTo(results.last.matchScore, 1e-9),
        reason: 'both crops score identically (both within budget)',
      );
      expect(
        results.first.listing.listingId,
        'crop-cheap',
        reason: 'cheaper crop price wins the tie-break (server parity)',
      );
    });

    test('estimated total charges commission on the crop only (SIM-53)',
        () async {
      // 5 quintals at 100 ETB/kg on a 100 ETB/quintal trip: crop 50000,
      // transport 500, commission 5% of the crop (2500). The server total is
      // 53000; commission on crop plus transport would give 53025.
      await putCrop(id: 'crop-1'); // 100 ETB/kg in 'Assosa'
      await putTrip(id: 'trip-1', fromWoreda: 'Assosa', pricePerQuintal: 100);

      final results = await service.matchListingsForIntent(buildIntent());

      expect(results.single.suggestedTrips, hasLength(1));
      expect(results.single.estimatedTotalMin, 53000);

      final listing = results.single.listing;
      final trip = results.single.suggestedTrips.single;
      expect(service.computeEstimatedTotal(listing, trip, 5), 53000);
      // WC-281: a Lite request has no commission and no transport.
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      expect(service.computeEstimatedTotal(listing, trip, 5), 50000);
      Environment.debugLiteOverride = null;
      expect(
        service.computeEstimatedTotal(listing, null, 5),
        52500,
        reason: 'no trip: crop plus 5% of the crop',
      );
    });

    test('trips are suggested across spelling variants of a woreda (SIM-52)',
        () async {
      // Crop and intent carry the picker spelling; the trucker typed the
      // route with a region suffix and a different case.
      await putCrop(id: 'crop-adama', locationName: 'Ādama');
      await putTrip(
        id: 'trip-typed',
        fromWoreda: 'Adama, Oromia',
        toWoreda: 'addis ababa, Addis Ababa',
      );
      await putTrip(id: 'trip-other', fromWoreda: 'Mekelle');

      final results = await service.matchListingsForIntent(
        buildIntent(deliveryWoreda: 'Addis Ababa'),
      );

      expect(results, hasLength(1));
      expect(
        results.single.suggestedTrips.map((t) => t.tripId),
        ['trip-typed'],
        reason: '"Adama, Oromia" names the same place as "Ādama"',
      );
    });

    test('a trip whose woreda merely contains the crop woreda is not suggested',
        () async {
      await putCrop(id: 'crop-ambo', locationName: 'Ambo');
      await putTrip(id: 'trip-gambo', fromWoreda: 'Gambo');
      await putTrip(id: 'trip-ambo-zone', fromWoreda: 'Ambo Zone');

      final trips = await service.findTripsForListing(
        (await isar.cropListings.getByListingId('crop-ambo'))!,
        'AddisAbeba',
        5,
      );

      expect(
        trips.map((t) => t.tripId),
        ['trip-ambo-zone'],
        reason: 'whole-word overlap matches, a raw substring does not',
      );
    });

    test('refreshMatchCounts persists exactly the match-list length', () async {
      // The badge count must never drift from what matchListingsForIntent
      // returns. Seed 2 candidates + 1 non-candidate (over-budget).
      await putCrop(id: 'cand-1'); // defaults to woreda 'Assosa'
      await putCrop(id: 'cand-2', locationName: 'Gambela');
      await putCrop(id: 'too-pricey', pricePerKg: 1000); // beyond +15% band

      final intent = await repository.createIntent(
        buyerId: 'buyer-1',
        cropType: 'wheat',
        quantityNeeded: 5,
        maxPricePerKg: 100,
        deliveryWoreda: 'AddisAbeba',
      );

      final matches = await service.matchListingsForIntent(intent);
      await service.refreshMatchCounts('buyer-1', repository);
      final persisted = await repository.getIntentById(intent.intentId);

      expect(matches, hasLength(2));
      expect(
        persisted?.matchCount,
        matches.length,
        reason: 'persisted badge count == visible match count',
      );
    });

    test('refreshMatchCounts with intentIds counts only those (FUP-306)',
        () async {
      await putCrop(id: 'cand-1');
      Future<String> request() async => (await repository.createIntent(
            buyerId: 'buyer-1',
            cropType: 'wheat',
            quantityNeeded: 5,
            maxPricePerKg: 100,
            deliveryWoreda: 'AddisAbeba',
          ))
              .intentId;
      final restored = await request();
      final other = await request();

      await service.refreshMatchCounts(
        'buyer-1',
        repository,
        intentIds: {restored},
      );

      expect((await repository.getIntentById(restored))!.matchCount, 1);
      expect((await repository.getIntentById(other))!.matchCount, 0);
    });

    group('ESC-30: reliability from the cached rows', () {
      test('a more reliable farmer outranks an equal listing, offline',
          () async {
        await putCrop(id: 'crop-flaky', ownerReliabilityPct: 20);
        await putCrop(id: 'crop-unknown');
        await putCrop(id: 'crop-proven', ownerReliabilityPct: 100);

        final results = await service.matchListingsForIntent(buildIntent());

        expect(
          results.map((r) => r.listing.listingId),
          ['crop-proven', 'crop-unknown', 'crop-flaky'],
        );
        // 0.10 * (1.0 - 0.7) and 0.10 * (0.7 - 0.2).
        expect(
          results[0].matchScore - results[1].matchScore,
          closeTo(0.03, 1e-9),
        );
        expect(
          results[1].matchScore - results[2].matchScore,
          closeTo(0.05, 1e-9),
        );
      });

      test('no reliability on any row: equal scores, the old price tie-break',
          () async {
        await putCrop(id: 'crop-pricey');
        await putCrop(id: 'crop-cheap', pricePerKg: 90);

        final results = await service.matchListingsForIntent(buildIntent());

        expect(
          results.first.matchScore,
          closeTo(results.last.matchScore, 1e-9),
        );
        expect(results.first.listing.listingId, 'crop-cheap');
      });

      test('trip suggestions: price first, then the more reliable trucker',
          () async {
        // The golden vector of rankTripSuggestions, through Isar. One
        // departure for all, so equal trips fall to the trip id (MATCH-01).
        final departs = DateTime.now().toUtc().add(const Duration(days: 2));
        await putCrop(id: 'crop-1');
        Future<void> trip(String id, double price, [int? pct]) => putTrip(
              id: id,
              fromWoreda: 'Assosa',
              pricePerQuintal: price,
              ownerReliabilityPct: pct,
              departureDate: departs,
            );
        await trip('pricey-proven', 15, 100);
        await trip('mid-unknown', 12);
        await trip('mid-low', 12, 40);
        await trip('mid-proven', 12, 95);
        await trip('mid-seventy', 12, 70);
        await trip('cheap-flaky', 10, 20);

        final results = await service.matchListingsForIntent(buildIntent());
        final suggested =
            results.single.suggestedTrips.map((t) => t.tripId).toList();

        expect(suggested, [
          'cheap-flaky',
          'mid-proven',
          'mid-seventy',
          'mid-unknown',
          'mid-low',
          'pricey-proven',
        ]);

        final listing = (await isar.cropListings.where().findAll()).single;
        final direct = await service.findTripsForListing(
          listing,
          'AddisAbeba',
          5,
        );
        expect(direct.map((t) => t.tripId), suggested);
      });

      test(
          'no reliability on any trip: price, then the earlier departure, '
          'then the trip id', () async {
        // MATCH-01: not the order Isar stores them in, so web (API pages)
        // and the phone agree.
        final soon = DateTime.now().toUtc().add(const Duration(days: 2));
        final later = soon.add(const Duration(days: 1));
        await putCrop(id: 'crop-1');
        await putTrip(
          id: 'b',
          fromWoreda: 'Assosa',
          pricePerQuintal: 12,
          departureDate: soon,
        );
        await putTrip(id: 'c', fromWoreda: 'Assosa', departureDate: later);
        await putTrip(
          id: 'a',
          fromWoreda: 'Assosa',
          pricePerQuintal: 12,
          departureDate: soon,
        );
        await putTrip(id: 'd', fromWoreda: 'Assosa', departureDate: soon);

        final results = await service.matchListingsForIntent(buildIntent());

        expect(
          results.single.suggestedTrips.map((t) => t.tripId),
          ['d', 'c', 'a', 'b'],
        );
      });
    });

    group('MATCH-01: trips by centroid distance', () {
      // The same scenario runs through WebMatchingService in its own test.
      final now = DateTime.now().toUtc();
      final departs = now.add(const Duration(days: 3));

      MatchingService clocked() => MatchingService(
            isar: isar,
            orderLeadHours: () async => null,
            clock: () => now,
            woredaLocator: _tableOnly,
          );

      Future<void> putScenario() async {
        await putCrop(id: 'crop-hawassa', locationName: 'Hawassa');
        Future<void> trip(
          String id,
          String from,
          String to,
          double price, {
          int? pct,
          double? remaining,
          DateTime? departure,
        }) =>
            putTrip(
              id: id,
              fromWoreda: from,
              toWoreda: to,
              pricePerQuintal: price,
              ownerReliabilityPct: pct,
              remainingQuintals: remaining,
              departureDate: departure ?? departs,
            );
        await trip('exact', 'Hawassa', 'Addis Ababa', 12);
        await trip('spelling', 'Hawassa', 'Addis Abeba', 12);
        await trip('adjacent', 'Shashemene', 'Addis Ababa', 12, pct: 100);
        await trip('fallback', 'Hawassa Zuria', 'Addis Ababa', 12);
        await trip('far', 'Jimma', 'Addis Ababa', 9);
        await trip('full', 'Hawassa', 'Addis Ababa', 9, remaining: 0);
        await trip(
          'late',
          'Hawassa',
          'Addis Ababa',
          9,
          departure: now.add(const Duration(days: 10)),
        );
      }

      const expected = ['exact', 'spelling', 'adjacent', 'fallback'];

      test(
          'an adjacent woreda appears below the exact route; far, full and '
          'late trips are dropped', () async {
        await putScenario();

        final results = await clocked().matchListingsForIntent(
          buildIntent(
            deliveryWoreda: 'Addis Ababa',
            neededByDate: now.add(const Duration(days: 5)),
          ),
        );

        expect(results, hasLength(1));
        expect(
          results.single.suggestedTrips.map((t) => t.tripId),
          expected,
          reason: 'Shashemene is 22 km from Hawassa, Jimma 193.6; '
              '"Addis Abeba" is the Addis Ababa centroid; Hawassa Zuria has '
              'no centroid and matches by name',
        );
        // The estimated total uses the first suggested trip: crop 50000,
        // commission 2500, transport 5 quintals at 12.
        expect(results.single.estimatedTotalMin, 52560);
      });

      test('findTripsForListing returns the same trips', () async {
        await putScenario();
        final listing = (await isar.cropListings.getByListingId(
          'crop-hawassa',
        ))!;

        final trips = await clocked().findTripsForListing(
          listing,
          'Addis Ababa',
          5,
          neededByDate: now.add(const Duration(days: 5)),
        );

        expect(trips.map((t) => t.tripId), expected);
      });

      test('a trip running the other way is not suggested, even when cheapest',
          () async {
        // Hawassa and Shashemene are 22 km apart, so each end of the reverse
        // trip is near a wanted place; the swapped route fits better, so it
        // is dropped and does not set the estimated total.
        await putCrop(id: 'crop-hawassa', locationName: 'Hawassa');
        await putTrip(
          id: 'forward',
          fromWoreda: 'Hawassa',
          toWoreda: 'Shashemene',
          pricePerQuintal: 12,
          departureDate: departs,
        );
        await putTrip(
          id: 'reverse',
          fromWoreda: 'Shashemene',
          toWoreda: 'Hawassa',
          pricePerQuintal: 9,
          departureDate: departs,
        );

        final results = await clocked().matchListingsForIntent(
          buildIntent(deliveryWoreda: 'Shashemene'),
        );

        expect(results.single.suggestedTrips.map((t) => t.tripId), [
          'forward',
        ]);
        expect(results.single.estimatedTotalMin, 52560);
      });

      // FUP-227: the same scenario as the WebMatchingService test of this
      // name. Chiko and Dila (18.6 km apart) are not in the centroid table.
      test('a trip from a rural woreda 19 km away is placed by the place list',
          () async {
        final places = PlaceRepository()..loadFromStringForTest('''[
            {"id": "gn-dila", "en": "Dila", "lat": 6.4167, "lng": 38.3167},
            {"id": "gn-chiko", "en": "Chiko", "lat": 6.5833, "lng": 38.3333}
          ]''');
        MatchingService withLocator(WoredaLocatorLoader locator) =>
            MatchingService(
              isar: isar,
              orderLeadHours: () async => null,
              clock: () => now,
              woredaLocator: locator,
            );
        await putCrop(id: 'crop-chiko', locationName: 'Chiko');
        await putTrip(
          id: 'dila',
          fromWoreda: 'Dila',
          toWoreda: 'Addis Ababa',
          pricePerQuintal: 12,
          departureDate: departs,
        );
        await putTrip(
          id: 'reverse',
          fromWoreda: 'Addis Ababa',
          toWoreda: 'Dila',
          pricePerQuintal: 9,
          departureDate: departs,
        );
        final service = withLocator(() async => placeListLocator(places));

        final results = await service.matchListingsForIntent(
          buildIntent(deliveryWoreda: 'Addis Ababa'),
        );
        expect(results.single.suggestedTrips.map((t) => t.tripId), ['dila']);
        final listing = (await isar.cropListings.getByListingId(
          'crop-chiko',
        ))!;
        final direct = await service.findTripsForListing(
          listing,
          'Addis Ababa',
          5,
        );
        expect(direct.map((t) => t.tripId), ['dila']);

        // The centroid table alone only had the two names, which differ.
        final tableOnly = withLocator(() async => WoredaCentroids.lookup);
        expect(
          await tableOnly.findTripsForListing(listing, 'Addis Ababa', 5),
          isEmpty,
        );
      });

      test('no open trip: the place list is not read', () async {
        var reads = 0;
        final service = MatchingService(
          isar: isar,
          orderLeadHours: () async => null,
          clock: () => now,
          woredaLocator: () async {
            reads++;
            return placeListLocator(PlaceRepository());
          },
        );
        await putCrop(id: 'crop-chiko', locationName: 'Chiko');

        final results = await service.matchListingsForIntent(
          buildIntent(deliveryWoreda: 'Addis Ababa'),
        );

        expect(results.single.suggestedTrips, isEmpty);
        expect(reads, 0);
      });
    });
  });
}
