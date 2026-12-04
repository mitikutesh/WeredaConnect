import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'package:wereda_connect/core/models/place.dart';
import 'package:wereda_connect/shared/services/place_normalizer.dart';

/// In-memory index over the bundled Ethiopian places dataset.
///
/// Loads `assets/data/ethiopia_woredas.json` once (lazily, on first use) and
/// answers typeahead queries. Pure Dart + `rootBundle`, so it works identically
/// on mobile and web (no Isar, no `dart:io`). The dataset is small (~3.9k rows),
/// so a linear scan per query is well under a frame budget; no isolate needed.
class PlaceRepository {
  PlaceRepository();

  /// Shared instance used by the UI. Tests construct their own with
  /// [loadFromStringForTest] to avoid coupling to the bundled asset.
  static final PlaceRepository instance = PlaceRepository();

  static const String assetPath = 'assets/data/ethiopia_woredas.json';

  /// The credit the GeoNames licence (CC BY 4.0) asks for, shown in the About
  /// dialog. A proper name and a licence, so it is never translated.
  static const String attribution = '\u00A9 GeoNames (CC BY 4.0)';

  List<_IndexedPlace>? _index;
  Map<String, Place> _byId = const {};
  Map<String, Place> _byNormalizedName = const {};

  /// [placesForWoreda]'s index, built once per load.
  Map<String, List<Place>>? _byWoredaKey;

  /// The load in flight, so callers that ask at the same time share it.
  Future<void>? _loading;

  bool get isLoaded => _index != null;

  /// Every place, in the dataset's order; empty until loaded. The live trip
  /// map labels its towns from it (LT-10).
  List<Place> get places => _places;
  List<Place> _places = const [];

  /// Loads and indexes the dataset if not already loaded. Safe to call
  /// repeatedly, and at the same time: the screens and the trip matching
  /// share one load (FUP-227), so the list is never decoded twice. A failed
  /// load can be asked for again.
  Future<void> ensureLoaded({AssetBundle? bundle}) {
    if (_index != null) return Future<void>.value();
    return _loading ??= _load(bundle).whenComplete(() => _loading = null);
  }

  Future<void> _load(AssetBundle? bundle) async {
    // Not the bundle's string cache: it would keep a failed read (a dropped
    // download on web) for the whole session, and a second copy of the raw
    // text next to the decoded list on a 2 GB phone.
    final raw =
        await (bundle ?? rootBundle).loadString(assetPath, cache: false);
    if (_index == null) _loadFromString(raw);
  }

  /// Test seam: load from a raw JSON string instead of the bundled asset.
  @visibleForTesting
  void loadFromStringForTest(String rawJson) => _loadFromString(rawJson);

  void _loadFromString(String rawJson) {
    final decoded = (jsonDecode(rawJson) as List).cast<Map<String, dynamic>>();
    final places = decoded.map(Place.fromJson).toList(growable: false);

    final index = <_IndexedPlace>[];
    final byId = <String, Place>{};
    for (final place in places) {
      byId[place.id] = place;
      // Keys drop transliteration marks, so "Meki" finds "Mek’ī"; the
      // curated display name ("Adama" for "Nazrēt") is a term too.
      final terms = <String>{
        placeSearchKey(place.en),
        if (place.display.isNotEmpty) placeSearchKey(place.display),
        if (place.am.isNotEmpty) placeSearchKey(place.am),
        if (place.om.isNotEmpty) placeSearchKey(place.om),
        for (final alt in place.alts)
          if (alt.isNotEmpty) placeSearchKey(alt),
      }.toList()
        ..removeWhere((t) => t.isEmpty);
      index.add(_IndexedPlace(place, terms));
    }

    // Build the display-name lookup from most- to least-populous so that a
    // shared name (e.g. "Addis Ababa") resolves to the largest place.
    final byName = <String, Place>{};
    final sortedByPop = [...index]
      ..sort((a, b) => b.place.population.compareTo(a.place.population));
    for (final item in sortedByPop) {
      for (final term in item.terms) {
        byName.putIfAbsent(term, () => item.place);
      }
    }

    _index = index;
    _places = List.unmodifiable(places);
    _byId = byId;
    _byNormalizedName = byName;
    _byWoredaKey = null;
  }

  /// FUP-227: every place a free-text woreda name (a trip's `fromWoreda`, a
  /// listing's `locationName`) could stand for, with coordinates, in the
  /// dataset's order, for the trip matching to place the name; empty when
  /// the list is not loaded or no place has the name. Which one the name
  /// means, if any, is the caller's choice (`placeListLocator`).
  ///
  /// The name goes through [normalizeWoreda], the rule every woreda
  /// comparison uses ("Adama, Oromia" is "Adama", "Mek’ī" is "Meki"), with
  /// the spaces taken out ("Arba Minch" is "Arbaminch"), and is matched
  /// across en/display/am/om/alts.
  List<Place> placesForWoreda(String name) {
    if (!isLoaded) return const [];
    final key = _woredaKey(name);
    if (key.isEmpty) return const [];
    return _woredaIndex()[key] ?? const [];
  }

  /// Builds [placesForWoreda]'s index now if it is not built yet (about
  /// 10,000 name normalisations), so the trip matching pays for it before
  /// a paint instead of inside one. Does nothing until the list is loaded.
  void prepareWoredaIndex() {
    if (isLoaded) _woredaIndex();
  }

  Map<String, List<Place>> _woredaIndex() =>
      _byWoredaKey ??= _buildWoredaIndex();

  static String _woredaKey(String name) =>
      normalizeWoreda(name).replaceAll(' ', '');

  Map<String, List<Place>> _buildWoredaIndex() {
    final byKey = <String, List<Place>>{};
    for (final place in _places) {
      if (place.lat == null || place.lng == null) continue;
      final keys = <String>{
        for (final name in [
          place.en,
          place.display,
          place.am,
          place.om,
          ...place.alts,
        ])
          _woredaKey(name),
      }..remove('');
      for (final key in keys) {
        (byKey[key] ??= <Place>[]).add(place);
      }
    }
    return byKey;
  }

  /// Returns the place with [id], or null.
  Place? byId(String id) => _byId[id];

  /// The place with coordinates nearest to ([latitude], [longitude]), or null
  /// when none is within [maxKm] (or the list is not loaded). Names a point
  /// that was taken from a place, such as an order's drop-off point (LT-14).
  /// Ranked on a flat approximation, exact enough at town distances.
  Place? nearestTo(double latitude, double longitude, {double maxKm = 30}) {
    final cosLatitude = math.cos(latitude * math.pi / 180);
    Place? best;
    var bestScore = double.infinity;
    for (final place in _places) {
      final lat = place.lat;
      final lng = place.lng;
      if (lat == null || lng == null) continue;
      final dx = (lng - longitude) * cosLatitude;
      final dy = lat - latitude;
      final score = dx * dx + dy * dy;
      if (score < bestScore) {
        bestScore = score;
        best = place;
      }
    }
    // One degree is about 111 km.
    if (best == null || math.sqrt(bestScore) * 111.2 > maxKm) return null;
    return best;
  }

  /// Resolves an existing free-text value (a legacy stored woreda, or
  /// `authState.woreda`) to a [Place] by exact normalized name match across
  /// en/display/am/om/alts. Returns null for off-list values.
  Place? findByDisplayName(String name) {
    final normalized = placeSearchKey(name);
    if (normalized.isEmpty) return null;
    return _byNormalizedName[normalized];
  }

  /// Up to [limit] places matching [query]. Prefix matches rank above substring
  /// matches; within each group, more-populous places rank first.
  List<Place> search(String query, {int limit = 8}) {
    final index = _index;
    if (index == null) return const [];
    final normalized = placeSearchKey(query);
    if (normalized.isEmpty) return const [];

    final prefix = <_IndexedPlace>[];
    final substring = <_IndexedPlace>[];
    for (final item in index) {
      switch (item.matchKind(normalized)) {
        case _MatchKind.prefix:
          prefix.add(item);
        case _MatchKind.substring:
          substring.add(item);
        case _MatchKind.none:
          break;
      }
    }

    int byPopulationDesc(_IndexedPlace a, _IndexedPlace b) =>
        b.place.population.compareTo(a.place.population);
    prefix.sort(byPopulationDesc);
    substring.sort(byPopulationDesc);

    final results = <Place>[];
    for (final item in prefix) {
      results.add(item.place);
      if (results.length >= limit) return results;
    }
    for (final item in substring) {
      results.add(item.place);
      if (results.length >= limit) return results;
    }
    return results;
  }
}

enum _MatchKind { none, substring, prefix }

class _IndexedPlace {
  _IndexedPlace(this.place, this.terms);

  final Place place;
  final List<String> terms; // placeSearchKey of en/display/am/om/alts

  _MatchKind matchKind(String normalizedQuery) {
    var substring = false;
    for (final term in terms) {
      if (term.startsWith(normalizedQuery)) return _MatchKind.prefix;
      if (!substring && term.contains(normalizedQuery)) substring = true;
    }
    return substring ? _MatchKind.substring : _MatchKind.none;
  }
}
