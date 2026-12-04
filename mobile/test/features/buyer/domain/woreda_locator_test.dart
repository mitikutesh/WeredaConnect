import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/models/crop_listing.dart' show LatLng;
import 'package:wereda_connect/core/models/place.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/features/buyer/domain/services/match_scorer.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_centroids.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_locator.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';

/// Counts the place list lookups and the index builds.
class _CountingPlaces extends PlaceRepository {
  final lookups = <String>[];
  int prepared = 0;

  @override
  List<Place> placesForWoreda(String name) {
    lookups.add(name);
    return super.placesForWoreda(name);
  }

  @override
  void prepareWoredaIndex() {
    prepared++;
    super.prepareWoredaIndex();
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

    test('another spelling of a table town gets the table point', () {
      final locate = placeListLocator(bundled);
      for (final name in ['Finfinnee', 'አዲስ አበባ', 'Adis Abeba']) {
        expect(WoredaCentroids.lookup(name), isNull, reason: name);
        expect(at(locate(name)), (9.03, 38.74), reason: name);
      }
      for (final name in ['Bishooftuu', 'ቢሾፍቱ']) {
        expect(at(locate(name)), (8.75, 38.98), reason: name);
      }
    });

    test('those spellings keep Addis Ababa and Bishoftu apart', () {
      final locate = placeListLocator(bundled);
      for (final (delivery, end) in [
        ('Finfinnee', 'Bishoftu'),
        ('አዲስ አበባ', 'Bishoftu'),
        ('Addis Ababa', 'Bishooftuu'),
        ('Finfinnee', 'ቢሾፍቱ'),
      ]) {
        final reason = '$end for $delivery';
        expect(
          scorer.tripEndKm(locate(end), locate(delivery)),
          40.8,
          reason: reason,
        );
        expect(
          scorer.tripEndScore(
            end,
            delivery,
            tripPoint: locate(end),
            wantedPoint: locate(delivery),
          ),
          isNull,
          reason: reason,
        );
      }
    });

    test('a rural woreda the table does not know comes from the list', () {
      final locate = placeListLocator(bundled);
      expect(WoredaCentroids.lookup('Dila'), isNull);
      expect(at(locate('Dila')), (6.4167, 38.3167));
      expect(at(locate('Ch’iko')), (6.5833, 38.3333));
      expect(at(locate('Chiko')), (6.5833, 38.3333));
      // Only the town of Mojo has the alt "Modjo" and the Amharic name.
      expect(at(locate('Modjo')), (8.5868, 39.1211));
      expect(at(locate('ሞጆ')), (8.5868, 39.1211));
    });

    test('a name with a namesake over 80 km away is not placed', () {
      // The decision of 2026-12-03: these fall back to the name rules.
      final locate = placeListLocator(bundled);
      for (final name in ['Gedeb', 'Dera', 'Kersa', 'Mojo']) {
        expect(
          bundled.placesForWoreda(name).length,
          greaterThan(1),
          reason: name,
        );
        expect(locate(name), isNull, reason: name);
      }
    });

    test('a name neither knows, or one shared by equal places, is null', () {
      final locate = placeListLocator(bundled);
      expect(locate('Nowhereville'), isNull);
      expect(locate('Jarso'), isNull);
      expect(locate(''), isNull);
    });

    test('which of several places a name means', () {
      final places = PlaceRepository()..loadFromStringForTest('''[
          {"id": "a1", "en": "Alpha", "lat": 8.0, "lng": 38.0, "population": 10},
          {"id": "a2", "en": "Alpha", "lat": 8.5, "lng": 38.0, "population": 900},
          {"id": "b1", "en": "Beta", "lat": 8.0, "lng": 38.0, "population": 900},
          {"id": "b2", "en": "Beta", "lat": 9.0, "lng": 38.0, "population": 10},
          {"id": "c1", "en": "Gamma", "lat": 8.0, "lng": 38.0, "population": 500},
          {"id": "c2", "en": "Gamma", "lat": 8.1, "lng": 38.0, "population": 500},
          {"id": "c3", "en": "Gamma", "lat": 8.2, "lng": 38.0}
        ]''');
      final locate = placeListLocator(places);
      // The most populous, its namesake 55.6 km away: placed.
      expect(at(locate('Alpha')), (8.5, 38.0));
      // The namesake is 111.2 km away, more than twice the radius.
      expect(locate('Beta'), isNull);
      // Two share the top population: which is meant is unknown.
      expect(locate('Gamma'), isNull);
    });

    test('without the list loaded only the table answers', () {
      final locate = placeListLocator(PlaceRepository());
      expect(at(locate('Hawassa')), (7.05, 38.47));
      expect(locate('Dila'), isNull);
    });

    test('each name is looked up in the list once', () {
      final places = _CountingPlaces()
        ..loadFromStringForTest(
          '[{"id": "gn-dila", "en": "Dila", "lat": 6.4167, "lng": 38.3167}]',
        );
      final locate = placeListLocator(places);
      for (var i = 0; i < 3; i++) {
        locate('Dila');
        locate('Nowhereville');
        locate('Hawassa'); // the table's, never asked of the list
      }
      expect(places.lookups, ['Dila', 'Nowhereville']);
    });
  });

  group('trip pairing with the place list', () {
    // A crop in Chiko going to Addis Ababa; the trip leaves Dila, 18.6 km
    // away. Neither town is in the centroid table.
    test('a trip from a rural woreda about 20 km away is suggested', () {
      final locate = placeListLocator(bundled);
      expect(scorer.tripEndKm(locate('Dila'), locate('Chiko')), 18.6);
      List<String> ids(WoredaLocator locate) => scorer
          .suggestTrips(
            [
              trip('dila', 'Dila', 'Addis Ababa'),
              trip('reverse', 'Addis Ababa', 'Dila'),
            ],
            listingWoreda: 'Chiko',
            deliveryWoreda: 'Addis Ababa',
            quantityNeeded: 10,
            now: now,
            locate: locate,
          )
          .map((t) => t.tripId)
          .toList();
      expect(ids(locate), ['dila']);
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
    test('uses the list the app already holds, with the table first', () async {
      PlaceRepository.instance.loadFromStringForTest(
        '[{"id": "gn-dila", "en": "Dila", "lat": 6.4167, "lng": 38.3167}]',
      );
      final locate = await loadWoredaLocator();
      expect(at(locate('Dila')), (6.4167, 38.3167));
      expect(at(locate('Adama')), (8.54, 39.27));
    });

    test('builds the name index before it returns', () async {
      final places = _CountingPlaces()..loadFromStringForTest('[]');
      await loadWoredaLocator(places: places);
      expect(places.prepared, 1);
      expect(places.lookups, isEmpty);
    });
  });
}
