import 'package:flutter/foundation.dart';

import 'package:wereda_connect/core/models/crop_listing.dart' show LatLng;
import 'package:wereda_connect/features/buyer/domain/services/match_scorer.dart'
    show WoredaLocator;
import 'package:wereda_connect/features/buyer/domain/woreda_centroids.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';

/// FUP-227: the [WoredaLocator] the trip matching runs with (MATCH-01), on
/// the phone and on web: the crop detail's suggested transport, the intent
/// matches and the market board's transport pill.
///
/// The curated [WoredaCentroids] first, then the bundled place list
/// ([PlaceRepository.findByWoreda], about 3,860 places with coordinates) for
/// every name the table does not know, so a rural woreda gets a position and
/// a trip from about 20 km away is paired. The table stays first because the
/// 40 km radius was tuned on it: from the place list, Addis Ababa and
/// Bishoftu are 39.6 km apart instead of 40.8, which would pair them. Each
/// name is looked up once per locator. Offline: both ship in the app.
WoredaLocator placeListLocator(PlaceRepository places) {
  final known = <String, LatLng?>{};
  return (woreda) => known.putIfAbsent(
        woreda,
        () => WoredaCentroids.lookup(woreda) ?? _fromPlaceList(places, woreda),
      );
}

LatLng? _fromPlaceList(PlaceRepository places, String woreda) {
  final place = places.findByWoreda(woreda);
  final lat = place?.lat;
  final lng = place?.lng;
  if (lat == null || lng == null) return null;
  return LatLng()
    ..latitude = lat
    ..longitude = lng;
}

/// Gives the [WoredaLocator] for one matching run ([loadWoredaLocator] in
/// the app; a test passes its own).
typedef WoredaLocatorLoader = Future<WoredaLocator> Function();

/// [placeListLocator] over [PlaceRepository.instance] once its list is in
/// memory: the same one load the place picker and the crop detail use, never
/// a second one. When the list cannot be read the curated table still works.
Future<WoredaLocator> loadWoredaLocator() async {
  final places = PlaceRepository.instance;
  try {
    await places.ensureLoaded();
  } on Object catch (e) {
    debugPrint('[WoredaLocator] place list not read, centroids only: $e');
  }
  return placeListLocator(places);
}
