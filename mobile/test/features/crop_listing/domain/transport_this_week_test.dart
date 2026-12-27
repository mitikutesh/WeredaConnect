import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/features/buyer/domain/services/match_scorer.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_locator.dart';
import 'package:wereda_connect/features/crop_listing/domain/transport_this_week.dart';
import 'package:wereda_connect/features/trip_listing/data/repositories/web_trip_listing_repository.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

/// Buyer · Find crops board: which open trips could carry a listing this
/// week ("Transport Thu, 18 q room", "2 trips this week", "No trip yet").
void main() {
  // Wednesday 29 Oct 2026, 09:00 in Addis Ababa.
  final now = DateTime.utc(2026, 10, 29, 6);

  CropListing listing({String from = 'Meki'}) => CropListing()
    ..listingId = 'l1'
    ..farmerId = 'f1'
    ..farmerName = 'Almaz'
    ..cropType = 'wheat'
    ..quantity = 28
    ..pricePerKg = 42
    ..location = (LatLng()
      ..latitude = 8.15
      ..longitude = 38.82)
    ..locationName = from
    ..description = ''
    ..status = ListingStatus.active
    ..createdAt = now
    ..updatedAt = now
    ..version = 1;

  Trip trip(
    String id, {
    String from = 'Meki',
    String to = 'Addis Ababa',
    int inDays = 1,
    double? remaining,
    TripStatus status = TripStatus.open,
  }) =>
      Trip()
        ..tripId = id
        ..truckerId = 't1'
        ..fromWoreda = from
        ..toWoreda = to
        // Local midnight of the day, as the app stores departure dates.
        ..departureDate = DateTime.utc(2026, 10, 28, 21).add(
          Duration(days: inDays),
        )
        ..capacity = 50
        ..remainingQuintals = remaining
        ..pricePerQuintal = 150
        ..status = status
        ..matchedListings = <String>[]
        ..createdAt = now
        ..updatedAt = now
        ..version = 1;

  test('keeps open trips from the wereda to the buyer, soonest first', () {
    final found = tripsThisWeekFor(
      listing(),
      [
        trip('later', inDays: 3),
        trip('sooner'),
        trip('other-route', to: 'Bahir Dar'),
        trip('other-origin', from: 'Gonder'),
      ],
      'Addis Ababa',
      now,
    );
    expect(found.map((t) => t.tripId), ['sooner', 'later']);
  });

  test('today counts; past, next week, full or not open do not', () {
    final found = tripsThisWeekFor(
      listing(),
      [
        trip('today', inDays: 0),
        trip('yesterday', inDays: -1),
        trip('in-a-week', inDays: 7),
        trip('full', remaining: 0),
        trip('started', status: TripStatus.inTransit),
      ],
      'Addis Ababa',
      now,
    );
    expect(found.map((t) => t.tripId), ['today']);
  });

  test('without a buyer wereda any destination counts', () {
    final found = tripsThisWeekFor(
      listing(),
      [trip('a', to: 'Bahir Dar'), trip('b')],
      null,
      now,
    );
    expect(found, hasLength(2));
  });

  test('a listing without a place has none', () {
    expect(
      tripsThisWeekFor(listing(from: ''), [trip('a')], null, now),
      isEmpty,
    );
  });

  // Market board: "Every farmer's listing, sorted by the best match for
  // Merkato."
  group('transportMatchRank', () {
    final trips = [
      trip('meki-this-week'),
      trip('koka-later', from: 'Koka', inDays: 12),
      trip('bichena-elsewhere', from: 'Bichena', to: 'Adama'),
    ];

    test('a trip this week to the buyer first, any other open trip next', () {
      expect(transportMatchRank(listing(), trips, 'Addis Ababa', now), 0);
      expect(
        transportMatchRank(listing(from: 'Koka'), trips, 'Addis Ababa', now),
        1,
      );
      expect(
        transportMatchRank(listing(from: 'Bichena'), trips, 'Addis Ababa', now),
        1,
      );
      expect(
        transportMatchRank(listing(from: 'Dessie'), trips, 'Addis Ababa', now),
        2,
      );
    });

    test('without a buyer place any destination this week ranks first', () {
      expect(
        transportMatchRank(listing(from: 'Bichena'), trips, null, now),
        0,
      );
    });

    test('past, full or started trips and a listing without a place rank last',
        () {
      final useless = [
        trip('yesterday', from: 'Koka', inDays: -1),
        trip('full', from: 'Koka', remaining: 0),
        trip('started', from: 'Koka', status: TripStatus.inTransit),
      ];
      expect(
        transportMatchRank(listing(from: 'Koka'), useless, 'Addis Ababa', now),
        2,
      );
      expect(transportMatchRank(listing(from: ''), trips, null, now), 2);
    });

    test('the sort keeps every listing, best first, the order inside a rank',
        () {
      final given = [
        listing(from: 'Dessie')..listingId = 'a',
        listing(from: 'Koka')..listingId = 'b',
        listing()..listingId = 'c',
        listing(from: 'Dessie')..listingId = 'd',
        listing()..listingId = 'e',
        listing(from: 'Bichena')..listingId = 'f',
      ];
      final sorted = sortedByTransportMatch(given, trips, 'Addis Ababa', now);
      expect(
        sorted.map((l) => l.listingId),
        ['c', 'e', 'b', 'f', 'a', 'd'],
      );
      // Unchanged input: the screen keeps the server's list as it was.
      expect(given.map((l) => l.listingId), ['a', 'b', 'c', 'd', 'e', 'f']);
    });
  });

  // FUP-226: the pill uses the crop detail's route rule (MATCH-01), so a
  // trip the crop detail suggests from a neighbouring woreda is no longer
  // "No trip yet" on the board.
  group('the crop detail route rule', () {
    final hawassa = listing(from: 'Hawassa');
    List<String> ids(Iterable<Trip> trips) => [for (final t in trips) t.tripId];

    test('a trip from Shashemene, 22 km away, carries a Hawassa crop', () {
      final found = tripsThisWeekFor(
        hawassa,
        [
          trip('shashemene', from: 'Shashemene'),
          trip('exact', from: 'Hawassa', inDays: 2),
          trip('jimma', from: 'Jimma'), // 193.6 km
          trip('reverse', from: 'Addis Ababa', to: 'Shashemene'),
        ],
        'Addis Ababa',
        now,
      );
      expect(ids(found), ['shashemene', 'exact']);
    });

    test('the board and the crop detail suggest the same trips', () {
      const scorer = MatchScorer();
      final trips = [
        trip('shashemene', from: 'Shashemene'),
        trip('exact', from: 'Hawassa', inDays: 2),
        trip('zuria', from: 'Hawassa Zuria', inDays: 3), // name match
        trip('jimma', from: 'Jimma'),
        trip('to-bishoftu', from: 'Hawassa', to: 'Bishoftu'), // 40.8 km
        trip('reverse', from: 'Addis Ababa', to: 'Hawassa'),
      ];
      final board = tripsThisWeekFor(hawassa, trips, 'Addis Ababa', now);
      // The crop detail: MatchingService.findTripsForListing for the
      // listing's quantity.
      final detail = scorer.suggestTrips(
        trips,
        listingWoreda: hawassa.locationName,
        deliveryWoreda: 'Addis Ababa',
        quantityNeeded: hawassa.quantity,
        now: now,
      );
      expect(ids(board)..sort(), ids(detail)..sort());
      expect(ids(board), ['shashemene', 'exact', 'zuria']);
    });

    test('a trip running the other way does not count', () {
      final found = tripsThisWeekFor(
        hawassa,
        [
          trip('forward', from: 'Hawassa', to: 'Shashemene'),
          trip('reverse', from: 'Shashemene', to: 'Hawassa'),
        ],
        'Shashemene',
        now,
      );
      expect(ids(found), ['forward']);
    });

    test('without a buyer place a trip from a neighbouring woreda counts', () {
      final found = tripsThisWeekFor(
        hawassa,
        [trip('a', from: 'Shashemene', to: 'Bahir Dar'), trip('b')],
        null,
        now,
      );
      expect(ids(found), ['a']);
    });

    test('a later trip from a neighbouring woreda ranks the listing second',
        () {
      final later = [trip('shashemene-later', from: 'Shashemene', inDays: 9)];
      expect(transportMatchRank(hawassa, later, 'Addis Ababa', now), 1);
      expect(transportMatchRank(listing(), later, 'Addis Ababa', now), 2);
    });

    // FUP-227: with the place list, a rural woreda the centroid table does
    // not know (a crop in Chiko, a trip from Dila, 18.6 km).
    group('with the place list locator', () {
      final places = PlaceRepository()..loadFromStringForTest('''[
          {"id": "gn-dila", "en": "Dila", "lat": 6.4167, "lng": 38.3167,
           "population": 158800},
          {"id": "gn-chiko", "en": "Chiko", "lat": 6.5833, "lng": 38.3333,
           "population": 49500}
        ]''');
      final chiko = listing(from: 'Chiko');
      final trips = [trip('dila', from: 'Dila')];

      test('the pill and the sort see the trip; the table alone did not', () {
        final locate = placeListLocator(places);
        final found = tripsThisWeekFor(
          chiko,
          trips,
          'Addis Ababa',
          now,
          locate: locate,
        );
        expect(ids(found), ['dila']);
        expect(tripsThisWeekFor(chiko, trips, 'Addis Ababa', now), isEmpty);
        final sorted = sortedByTransportMatch(
          [listing(from: 'Dessie')..listingId = 'a', chiko..listingId = 'b'],
          trips,
          'Addis Ababa',
          now,
          locate: locate,
        );
        expect(sorted.map((l) => l.listingId), ['b', 'a']);
      });
    });

    // Web: the board reads GET /trips through WebTripListingRepository, not
    // the phone's cache; the rows reach the same shared rule.
    test('the web trip rows give the same pill', () async {
      final api = _MockApiClient();
      Map<String, dynamic> row(String id, String from) => {
            'tripId': id,
            'truckerId': 'trucker-1',
            'fromWoreda': from,
            'toWoreda': 'Addis Ababa',
            'departureDate': '2026-10-29T21:00:00.000Z',
            'capacity': 50,
            'pricePerQuintal': 150,
            'status': 'open',
            'createdAt': '2026-10-28T00:00:00.000Z',
            'updatedAt': '2026-10-28T00:00:00.000Z',
            'version': 1,
          };
      when(
        () => api.get<Map<String, dynamic>>(
          '/trips',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer(
        (_) async => {
          'trips': [row('shashemene', 'Shashemene'), row('jimma', 'Jimma')],
        },
      );
      final repository = WebTripListingRepository(api: api, clock: () => now);

      final open = await repository.getOpenTrips();

      expect(
        ids(tripsThisWeekFor(hawassa, open, 'Addis Ababa', now)),
        ['shashemene'],
      );
    });
  });

  // WC-281: the Lite market's order, no transport in it.
  group('sortedByNearness', () {
    LatLng at(double lat, double lng) => LatLng()
      ..latitude = lat
      ..longitude = lng;
    LatLng? locate(String woreda) => switch (woreda.trim().toLowerCase()) {
          'addis ababa' => at(9.0, 38.75),
          'bishoftu' => at(8.75, 38.98),
          'meki' => at(8.15, 38.82),
          _ => null,
        };
    CropListing listing(String id, String place, int day) => CropListing()
      ..listingId = id
      ..locationName = place
      ..createdAt = DateTime.utc(2026, 12, day);

    final listings = [
      listing('meki-old', 'Meki', 2),
      listing('unknown', 'Nowhere', 9),
      listing('bishoftu', 'Bishoftu', 3),
      listing('meki-new', 'Meki', 5),
    ];
    List<String> ids(List<CropListing> sorted) =>
        [for (final l in sorted) l.listingId];

    test('nearest first, newest among equally near, unplaced last', () {
      expect(
        ids(sortedByNearness(listings, ' Addis Ababa ', locate: locate)),
        ['bishoftu', 'meki-new', 'meki-old', 'unknown'],
      );
      expect(liteNearnessPlace(' Addis Ababa ', locate: locate), 'Addis Ababa');
    });

    test('no place, or one that cannot be located: newest first', () {
      for (final place in [null, '', 'Atlantis']) {
        expect(
          ids(sortedByNearness(listings, place, locate: locate)),
          ['unknown', 'meki-new', 'bishoftu', 'meki-old'],
        );
        expect(liteNearnessPlace(place, locate: locate), isNull);
      }
    });

    test('the given list is left as it was', () {
      sortedByNearness(listings, 'Addis Ababa', locate: locate);
      expect(ids(listings), ['meki-old', 'unknown', 'bishoftu', 'meki-new']);
    });
  });
}
