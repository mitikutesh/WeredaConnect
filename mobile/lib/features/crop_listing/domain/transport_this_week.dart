import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/core/models/trip.dart';
import 'package:wereda_connect/core/models/trip_capacity.dart';
import 'package:wereda_connect/core/utils/ethiopia_time.dart';
import 'package:wereda_connect/features/buyer/domain/services/match_scorer.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_centroids.dart';
import 'package:wereda_connect/features/delivery_verification/data/services/gps_distance_service.dart';
import 'package:wereda_connect/shared/services/place_normalizer.dart';

const MatchScorer _scorer = MatchScorer();

/// Lite (WC-281) arranges no transport, so its market is not sorted by a
/// transport match: [listings] nearest to the buyer's [buyerWoreda] first
/// (the straight distance between the two woredas as [locate] places
/// them), the newest first among equally near ones. A listing whose place
/// cannot be located comes after those that can. Without a buyer place
/// [locate] knows: newest first. Every listing stays.
List<CropListing> sortedByNearness(
  List<CropListing> listings,
  String? buyerWoreda, {
  WoredaLocator locate = WoredaCentroids.lookup,
}) {
  final home = liteNearnessPlace(buyerWoreda, locate: locate) == null
      ? null
      : locate(buyerWoreda!);
  final kmOfWoreda = <String, double>{};
  double km(CropListing listing) => kmOfWoreda.putIfAbsent(
        listing.locationName,
        () {
          final at = home == null ? null : locate(listing.locationName);
          return at == null
              ? double.infinity
              : GpsDistanceService.haversineDistance(
                  home!.latitude,
                  home.longitude,
                  at.latitude,
                  at.longitude,
                );
        },
      );
  return [...listings]..sort((a, b) {
      final near = km(a).compareTo(km(b));
      return near != 0 ? near : b.createdAt.compareTo(a.createdAt);
    });
}

/// The buyer's place when [sortedByNearness] can sort by it: [buyerWoreda]
/// if it is set and [locate] places it, else null (newest first).
String? liteNearnessPlace(
  String? buyerWoreda, {
  WoredaLocator locate = WoredaCentroids.lookup,
}) {
  final place = buyerWoreda?.trim() ?? '';
  return place.isEmpty || locate(place) == null ? null : place;
}

/// Open trips that could carry [listing] this week (Buyer · Find crops board:
/// "Transport Thu, 18 q room", "2 trips this week", "No trip yet"): leaving
/// the listing's wereda, going to [deliveryWoreda] when the buyer has one,
/// departing today or within the next 7 days in Ethiopia, with room left.
/// Soonest first.
///
/// The route is the crop detail's (MATCH-01, FUP-226): with a buyer place,
/// [MatchScorer.tripRouteScore], so a trip from a neighbouring woreda
/// (Shashemene for a crop in Hawassa, 22 km) counts and one running the
/// other way does not; without one, the trip's start against the listing's
/// wereda ([MatchScorer.tripEndScore]). [locate] places the woredas; the
/// board passes the crop detail's locator (`loadWoredaLocator`).
List<Trip> tripsThisWeekFor(
  CropListing listing,
  Iterable<Trip> trips,
  String? deliveryWoreda,
  DateTime now, {
  WoredaLocator locate = WoredaCentroids.lookup,
}) {
  final from = listing.locationName;
  if (normalizeWoreda(from).isEmpty) return const [];
  final to = deliveryWoreda ?? '';
  final anyDestination = normalizeWoreda(to).isEmpty;
  final today = startOfDayInEthiopia(now.toUtc());
  final weekEnd = today.add(const Duration(days: 7));

  final fitting = trips.where((trip) {
    if (!_isOpenWithRoom(trip, today)) return false;
    final day = startOfDayInEthiopia(trip.departureDate);
    if (!day.isBefore(weekEnd)) return false;
    if (anyDestination) return _leavesFrom(trip, from, locate);
    return _scorer.tripRouteScore(
          trip,
          listingWoreda: from,
          deliveryWoreda: to,
          locate: locate,
        ) !=
        null;
  }).toList()
    ..sort((a, b) => a.departureDate.compareTo(b.departureDate));
  return fitting;
}

/// An open trip with room left that departs on [today] or later.
bool _isOpenWithRoom(Trip trip, DateTime today) {
  if (trip.status != TripStatus.open) return false;
  if (startOfDayInEthiopia(trip.departureDate).isBefore(today)) return false;
  return tripRoomLeft(trip) > 0;
}

/// Whether [trip] starts at the woreda [from] or one that serves it
/// ([MatchScorer.tripEndScore]), whatever its destination.
bool _leavesFrom(Trip trip, String from, WoredaLocator locate) =>
    _scorer.tripEndScore(
      trip.fromWoreda,
      from,
      tripPoint: locate(trip.fromWoreda),
      wantedPoint: locate(from),
    ) !=
    null;

/// How well the open [trips] serve [listing] for a buyer who takes delivery
/// at [deliveryWoreda] (Market board: "sorted by the best match for
/// Merkato"). Lower is better: 0 when a trip this week can carry it there
/// ([tripsThisWeekFor], the amber transport pill), 1 when some open trip
/// with room still leaves its wereda (or a neighbouring one), later or for
/// another place, 2 when none does.
int transportMatchRank(
  CropListing listing,
  Iterable<Trip> trips,
  String? deliveryWoreda,
  DateTime now, {
  WoredaLocator locate = WoredaCentroids.lookup,
}) {
  final thisWeek =
      tripsThisWeekFor(listing, trips, deliveryWoreda, now, locate: locate);
  if (thisWeek.isNotEmpty) return 0;
  final from = listing.locationName;
  if (normalizeWoreda(from).isEmpty) return 2;
  final today = startOfDayInEthiopia(now.toUtc());
  return trips.any(
    (trip) => _isOpenWithRoom(trip, today) && _leavesFrom(trip, from, locate),
  )
      ? 1
      : 2;
}

/// [listings] by [transportMatchRank], best first, the given order kept
/// inside each rank. Every listing stays: the buyer sees them all, only the
/// order changes. The rank depends only on the listing's wereda, so it is
/// worked out once per wereda (low-end phones).
List<CropListing> sortedByTransportMatch(
  List<CropListing> listings,
  Iterable<Trip> trips,
  String? deliveryWoreda,
  DateTime now, {
  WoredaLocator locate = WoredaCentroids.lookup,
}) {
  final ranks = [<CropListing>[], <CropListing>[], <CropListing>[]];
  final rankOfWoreda = <String, int>{};
  for (final listing in listings) {
    final rank = rankOfWoreda.putIfAbsent(
      listing.locationName,
      () => transportMatchRank(
        listing,
        trips,
        deliveryWoreda,
        now,
        locate: locate,
      ),
    );
    ranks[rank].add(listing);
  }
  return [for (final rank in ranks) ...rank];
}
