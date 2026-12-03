import 'package:flutter/foundation.dart';

import 'package:wereda_connect/core/models/crop_listing.dart' show LatLng;
import 'package:wereda_connect/core/models/place.dart';
import 'package:wereda_connect/features/buyer/domain/services/match_scorer.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_centroids.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';

/// FUP-227: the [WoredaLocator] the trip matching runs with (MATCH-01), on
/// the phone and on web: the crop detail's suggested transport, the intent
/// matches and the market board's transport pill.
///
/// The curated [WoredaCentroids] first, then the bundled place list
/// ([PlaceRepository.placesForWoreda], about 3,860 places with coordinates)
/// for every name the table does not know, so a rural woreda gets a position
/// and a trip from about 20 km away is paired. The table stays first because
/// the 40 km radius was tuned on it: from the list, Addis Ababa and Bishoftu
/// are 39.6 km apart instead of 40.8, which would pair them. A name the list
/// places on a town the table knows under another spelling ("Finfinnee",
/// "አዲስ አበባ", "Bishooftuu") gets the table's point too. Each name is looked
/// up once per locator. Offline: both ship in the app.
WoredaLocator placeListLocator(PlaceRepository places) {
  final known = <String, LatLng?>{};
  return (woreda) => known.putIfAbsent(
        woreda,
        () => WoredaCentroids.lookup(woreda) ?? _fromPlaceList(places, woreda),
      );
}

/// Farther than this from the place a name is taken to mean, another place
/// of the same name could be the real one and pair a trip that is not near:
/// twice the pairing radius (80 km). The decision of 2026-12-03 (match-api
/// 1.7.0): "Gedeb", "Dera" and "Kersa" each have a namesake over 500 km away.
const double _namesakeLimitKm = 2 * MatchScorer.tripNearRadiusKm;

LatLng? _fromPlaceList(PlaceRepository places, String woreda) {
  final place = _placeMeant(places.placesForWoreda(woreda));
  if (place == null) return null;
  for (final name in [place.en, place.display, ...place.alts]) {
    if (name.isEmpty) continue;
    final curated = WoredaCentroids.lookup(name);
    if (curated != null) return curated;
  }
  return _point(place);
}

/// The place of [named] a woreda name is taken to mean: the most populous
/// one, or null when two share the top population or another is more than
/// [_namesakeLimitKm] from it. Without a place the name keeps the name rules.
Place? _placeMeant(List<Place> named) {
  if (named.isEmpty) return null;
  var best = named.first;
  var tied = false;
  for (final place in named.skip(1)) {
    if (place.population > best.population) {
      best = place;
      tied = false;
    } else if (place.population == best.population) {
      tied = true;
    }
  }
  if (tied) return null;
  const scorer = MatchScorer();
  final at = _point(best);
  for (final place in named) {
    if (identical(place, best)) continue;
    final km = scorer.tripEndKm(at, _point(place));
    if (km == null || km > _namesakeLimitKm) return null;
  }
  return best;
}

LatLng _point(Place place) => LatLng()
  ..latitude = place.lat!
  ..longitude = place.lng!;

/// Gives the [WoredaLocator] for one matching run ([loadWoredaLocator] in
/// the app; a test passes its own).
typedef WoredaLocatorLoader = Future<WoredaLocator> Function();

/// [placeListLocator] over [places] ([PlaceRepository.instance] by default)
/// once its list is in memory and indexed: the same one load the place
/// picker and the crop detail use, never a second one. When the list cannot
/// be read the curated table still works.
Future<WoredaLocator> loadWoredaLocator({PlaceRepository? places}) async {
  final repository = places ?? PlaceRepository.instance;
  try {
    await repository.ensureLoaded();
  } on Object catch (e) {
    debugPrint('[WoredaLocator] place list not read, centroids only: $e');
  }
  repository.prepareWoredaIndex();
  return placeListLocator(repository);
}
