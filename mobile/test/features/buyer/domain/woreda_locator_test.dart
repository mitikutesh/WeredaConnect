import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/models/crop_listing.dart' show LatLng;
import 'package:wereda_connect/core/models/place.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/features/buyer/domain/services/match_scorer.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_centroids.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_locator.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';

/// Counts the place list lookups, to see each name looked up once.
class _CountingPlaces extends PlaceRepository {
  final lookups = <String>[];

  @override
  Place? findByWoreda(String name) {
    lookups.add(name);
    return super.findByWoreda(name);
  }
}

/// FUP-227: the MATCH-01 trip pairing places a woreda with the curated
/// centroids, then the bundled place list (3,860 places), offline.
void main() {
  late PlaceRepository bundled;
  const scorer = MatchScorer();

  setUpAll(() {
    final json = File('assets/data/ethiopia_woredas.json').readAsStringSync();
    bundled = PlaceRepository()..loadFromStringForTest(json);
  });

  (double, double)? at(LatLng? point) =>
      point == null ? null : (point.latitude, point.longitude);

  final now = DateTime.utc(2026, 12, 3, 9);

  Trip trip(String id, String from, String to) => Trip()
    ..tripId = id
    ..truckerId = 't-$id'
    ..truckerName = 'Trucker'
    ..truckerPhone = ''
    ..fromWoreda = from
    ..toWoreda = to
    ..departureDate = DateTime.utc(2026, 12, 4, 21)
    ..capacity = 50
    ..pricePerQuintal = 150
    ..status = TripStatus.open
    ..matchedListings = <String>[]
    ..createdAt = now
    ..updatedAt = now
    ..version = 1;

  group('placeListLocator', () {
    test('a woreda the centroid table knows keeps its curated point', () {
      final locate = placeListLocator(bundled);
      // The place list has Addis Ababa at 9.025, 38.7469; the 40 km radius
      // was tuned on the table, so the table wins.
      expect(at(locate('Addis Ababa')), (9.03, 38.74));
      expect(at(locate('Bishoftu')), (8.75, 38.98));
      // "Jima" is three villages in the list; the table means Jimma.
      expect(at(locate('Jima')), (7.67, 36.83));
    });

    test('a rural woreda the table does not know comes from the list', () {
      final locate = placeListLocator(bundled);
      expect(WoredaCentroids.lookup('Wonji'), isNull);
      expect(at(locate('Wonji')), (8.4541, 39.2175));
      expect(at(locate('Mojo')), (8.5868, 39.1211));
      expect(at(locate('ሞጆ')), (8.5868, 39.1211));
    });

    test('a name neither knows, or one shared by equal places, is null', () {
      final locate = placeListLocator(bundled);
      expect(locate('Nowhereville'), isNull);
      expect(locate('Jarso'), isNull);
      expect(locate(''), isNull);
    });

    test('without the list loaded only the table answers', () {
      final locate = placeListLocator(PlaceRepository());
      expect(at(locate('Hawassa')), (7.05, 38.47));
      expect(locate('Wonji'), isNull);
    });

    test('each name is looked up in the list once', () {
      final places = _CountingPlaces()
        ..loadFromStringForTest(
          '[{"id": "gn-wonji", "en": "Wonji", "lat": 8.4541, "lng": 39.2175}]',
        );
      final locate = placeListLocator(places);
      for (var i = 0; i < 3; i++) {
        locate('Wonji');
        locate('Nowhereville');
        locate('Hawassa'); // the table's, never asked of the list
      }
      expect(places.lookups, ['Wonji', 'Nowhereville']);
    });
  });

  group('trip pairing with the place list', () {
    // A crop in Wonji going to Addis Ababa; the trip leaves Mojo, 18.2 km
    // away. Neither town is in the centroid table.
    test('a trip from a rural woreda about 20 km away is suggested', () {
      final locate = placeListLocator(bundled);
      expect(scorer.tripEndKm(locate('Mojo'), locate('Wonji')), 18.2);
      List<String> ids(WoredaLocator locate) => scorer
          .suggestTrips(
            [
              trip('mojo', 'Mojo', 'Addis Ababa'),
              trip('reverse', 'Addis Ababa', 'Mojo'),
            ],
            listingWoreda: 'Wonji',
            deliveryWoreda: 'Addis Ababa',
            quantityNeeded: 10,
            now: now,
            locate: locate,
          )
          .map((t) => t.tripId)
          .toList();
      expect(ids(locate), ['mojo']);
      // The centroid table alone only had the names, which differ.
      expect(ids(WoredaCentroids.lookup), isEmpty);
    });

    test('the tuned distances of the table do not move', () {
      final locate = placeListLocator(bundled);
      expect(scorer.tripEndKm(locate('Addis Ababa'), locate('Bishoftu')), 40.8);
      expect(scorer.tripEndKm(locate('Hawassa'), locate('Shashemene')), 22.0);
      expect(
        scorer.tripRouteScore(
          trip('to-bishoftu', 'Hawassa', 'Bishoftu'),
          listingWoreda: 'Hawassa',
          deliveryWoreda: 'Addis Ababa',
          locate: locate,
        ),
        isNull,
      );
    });
  });

  group('loadWoredaLocator', () {
    setUp(() {
      PlaceRepository.instance.loadFromStringForTest(
        '[{"id": "gn-wonji", "en": "Wonji", "lat": 8.4541, "lng": 39.2175}]',
      );
    });

    test('uses the list the app already holds, with the table first', () async {
      final locate = await loadWoredaLocator();
      expect(at(locate('Wonji')), (8.4541, 39.2175));
      expect(at(locate('Adama')), (8.54, 39.27));
    });
  });
}
