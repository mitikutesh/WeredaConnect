import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wereda_connect/shared/services/place_repository.dart';

/// Answers [PlaceRepository.assetPath] with [json] when [release] completes,
/// counting the reads; [fail] makes the next read throw.
class _CountingBundle extends AssetBundle {
  _CountingBundle(this.json);

  final String json;
  int reads = 0;
  bool fail = false;
  Completer<void> release = Completer<void>()..complete();

  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    reads++;
    await release.future;
    if (fail) throw StateError('asset missing');
    return json;
  }
}

/// A [CachingAssetBundle] whose first read fails, counting the reads.
class _FlakyCachingBundle extends CachingAssetBundle {
  _FlakyCachingBundle(this.json);

  final String json;
  int loads = 0;

  @override
  Future<ByteData> load(String key) async {
    loads++;
    if (loads == 1) throw StateError('download dropped');
    return ByteData.sublistView(utf8.encode(json));
  }
}

void main() {
  late PlaceRepository repo;

  setUp(() {
    final json = File('test/fixtures/woredas_sample.json').readAsStringSync();
    repo = PlaceRepository()..loadFromStringForTest(json);
  });

  group('search', () {
    test('returns empty list for empty query', () {
      expect(repo.search(''), isEmpty);
      expect(repo.search('   '), isEmpty);
    });

    test('ranks prefix matches above substring matches', () {
      // "Robe" (en) is a prefix match; "Goba" matches only via its alt
      // "Goba Robe" (substring). Goba has a far larger population, so this also
      // proves prefix beats substring regardless of the population tiebreaker.
      final results = repo.search('robe');
      expect(results.first.id, 'gn-robe');
      expect(results.map((p) => p.id), contains('gn-goba'));
      expect(
        results.indexWhere((p) => p.id == 'gn-robe'),
        lessThan(results.indexWhere((p) => p.id == 'gn-goba')),
      );
    });

    test('ranks more-populous places first within prefix matches', () {
      final results = repo.search('a'); // Addis Ababa, Adama, Assosa
      expect(results.first.id, 'gn-addis');
      expect(results[1].id, 'gn-adama');
    });

    test('matches Amharic (Geʼez) names directly', () {
      final results = repo.search('ጋምቤላ');
      expect(results.map((p) => p.id), contains('gn-gambela'));
    });

    test('matches Afaan Oromo names', () {
      final results = repo.search('Bishooftuu');
      expect(results.map((p) => p.id), contains('gn-bishoftu'));
    });

    test('matches alternate spellings', () {
      expect(repo.search('Nazret').map((p) => p.id), contains('gn-adama'));
      expect(
        repo.search('Debre Zeit').map((p) => p.id),
        contains('gn-bishoftu'),
      );
    });

    test('matches accented Latin alternates after folding', () {
      // Query "adis abeba" should match the accented alt "Ādīs Ābeba".
      expect(repo.search('adis abeba').map((p) => p.id), contains('gn-addis'));
    });

    test('caps results at the given limit', () {
      expect(repo.search('a', limit: 2), hasLength(2));
    });

    test('matches the cleaned name and the old marked spellings', () {
      for (final query in ['Meki', 'meki', 'Mek’ī', "Mek'i"]) {
        expect(repo.search(query).first.id, 'gn-meki', reason: query);
      }
    });

    test('matches the curated display name and the old name', () {
      expect(repo.search('Batu').first.id, 'gn-ziway');
      expect(repo.search('Ziway').first.id, 'gn-ziway');
      expect(repo.search('Baatuu').first.id, 'gn-ziway');
    });
  });

  group('findByDisplayName', () {
    test('resolves an exact name (case/space-insensitive)', () {
      expect(repo.findByDisplayName('Addis Ababa')?.id, 'gn-addis');
      expect(repo.findByDisplayName('  addis   ababa ')?.id, 'gn-addis');
    });

    test('resolves the most-populous place when a name is shared', () {
      // "Bure" exists in Amhara (20000) and Oromia (5000).
      expect(repo.findByDisplayName('Bure')?.id, 'gn-bure-amhara');
    });

    test('resolves the cleaned and the curated display names', () {
      expect(repo.findByDisplayName('Meki')?.id, 'gn-meki');
      expect(repo.findByDisplayName('Batu')?.id, 'gn-ziway');
    });

    test('returns null for an off-list value', () {
      expect(repo.findByDisplayName('Nowhereville'), isNull);
      expect(repo.findByDisplayName(''), isNull);
    });
  });

  // FUP-227: the trip matching places a free-text woreda name with it.
  group('placesForWoreda', () {
    List<String> ids(String name) =>
        [for (final place in repo.placesForWoreda(name)) place.id];

    test('finds one place by its stored spellings', () {
      for (final name in [
        'Addis Ababa',
        'addis  ababa ',
        'AddisAbaba',
        'Addis Ababa, Ethiopia',
        'Ādīs Ābeba',
        'አዲስ አበባ',
      ]) {
        expect(ids(name), ['gn-addis'], reason: name);
      }
      expect(ids('Mek’ī'), ['gn-meki']);
      expect(ids('Meki'), ['gn-meki']);
      expect(ids('Batu'), ['gn-ziway']);
      expect(ids('Bishooftuu'), ['gn-bishoftu']);
    });

    test('a shared name gives every place, in the list order', () {
      expect(ids('Bure'), ['gn-bure-amhara', 'gn-bure-oromia']);
    });

    test('an off-list or blank name, or a list not loaded, gives none', () {
      expect(ids('Nowhereville'), isEmpty);
      expect(ids(''), isEmpty);
      expect(ids(' , Oromia'), isEmpty);
      expect(PlaceRepository().placesForWoreda('Addis Ababa'), isEmpty);
    });

    test('a place without coordinates is left out', () {
      final places = PlaceRepository()
        ..loadFromStringForTest('[{"id": "gn-x", "en": "Gimbi"}]');
      expect(places.placesForWoreda('Gimbi'), isEmpty);
    });

    test('a new list replaces the old index', () {
      repo.prepareWoredaIndex();
      expect(ids('Assosa'), ['gn-assosa']);
      repo.loadFromStringForTest(
        '[{"id": "gn-other", "en": "Assosa", "lat": 1, "lng": 1}]',
      );
      expect(ids('Assosa'), ['gn-other']);
      expect(ids('Adama'), isEmpty);
    });

    test('preparing the index before a load does nothing', () {
      final places = PlaceRepository()..prepareWoredaIndex();
      places.loadFromStringForTest(
        File('test/fixtures/woredas_sample.json').readAsStringSync(),
      );
      expect(places.placesForWoreda('Adama').single.id, 'gn-adama');
    });
  });

  // FUP-227: the screens and the trip matching ask for the list at the same
  // time; it is read and decoded once.
  group('ensureLoaded', () {
    late String json;

    setUpAll(() {
      json = File('test/fixtures/woredas_sample.json').readAsStringSync();
    });

    test('callers at the same time share one read', () async {
      final bundle = _CountingBundle(json)..release = Completer<void>();
      final places = PlaceRepository();
      final first = places.ensureLoaded(bundle: bundle);
      final second = places.ensureLoaded(bundle: bundle);
      bundle.release.complete();
      await Future.wait([first, second]);
      await places.ensureLoaded(bundle: bundle);
      expect(bundle.reads, 1);
      expect(places.isLoaded, isTrue);
      expect(places.placesForWoreda('Adama').single.id, 'gn-adama');
    });

    test('a failed read can be asked for again', () async {
      final bundle = _CountingBundle(json)..fail = true;
      final places = PlaceRepository();
      await expectLater(places.ensureLoaded(bundle: bundle), throwsA(anything));
      expect(places.isLoaded, isFalse);
      bundle.fail = false;
      await places.ensureLoaded(bundle: bundle);
      expect(bundle.reads, 2);
      expect(places.isLoaded, isTrue);
    });

    test('a caching bundle does not keep the failed read', () async {
      // rootBundle caches loadString by default, a failed one included: one
      // dropped download on web would leave the list unread all session.
      final bundle = _FlakyCachingBundle(json);
      final places = PlaceRepository();
      await expectLater(places.ensureLoaded(bundle: bundle), throwsA(anything));
      await places.ensureLoaded(bundle: bundle);
      expect(bundle.loads, 2);
      expect(places.isLoaded, isTrue);
    });
  });

  group('byId', () {
    test('returns the matching place', () {
      expect(repo.byId('gn-adama')?.en, 'Adama');
    });

    test('returns null for an unknown id', () {
      expect(repo.byId('does-not-exist'), isNull);
    });
  });

  // LT-10: the live trip map labels its towns from the whole list.
  group('places', () {
    test('is empty until loaded', () {
      expect(PlaceRepository().places, isEmpty);
    });

    test('lists every place in the dataset order, read-only', () {
      expect(repo.places, hasLength(12));
      expect(repo.places.first.id, 'gn-addis');
      expect(() => repo.places.removeLast(), throwsUnsupportedError);
    });
  });

  // The real bundled asset, regenerated with the overrides merged
  // (scripts/build_ethiopia_places.py --apply-overrides).
  group('bundled asset', () {
    late PlaceRepository bundled;

    setUpAll(() {
      final json = File('assets/data/ethiopia_woredas.json').readAsStringSync();
      bundled = PlaceRepository()..loadFromStringForTest(json);
    });

    test('loads every place', () {
      expect(bundled.isLoaded, isTrue);
      expect(bundled.byId('gn-330186')?.en, 'Nazrēt'); // en is never changed
      expect(bundled.search('a', limit: 1000).length, greaterThan(100));
    });

    test('finds the right town for the current and old names', () {
      const expected = {
        'Adama': 'gn-330186', // Oromia city, not the Amhara village "Ādama"
        'Nazret': 'gn-330186',
        'Batu': 'gn-325579',
        'Ziway': 'gn-325579',
        'Debre Zeyit': 'gn-339666', // Bishoftu, not the Benishangul village
        'Debre Zeit': 'gn-339666',
        'Bishoftu': 'gn-339666',
        'Meki': 'gn-331163',
        'Mek’ī': 'gn-331163',
        'Hawassa': 'gn-343137',
        'Awasa': 'gn-343137',
        'Ādīs Ābeba': 'gn-344979',
        'Finfinnee': 'gn-344979',
        'አዳማ': 'gn-330186',
      };
      expected.forEach((query, id) {
        expect(bundled.search(query).first.id, id, reason: query);
      });
    });

    test('shows display names in en, am and om', () {
      final adama = bundled.byId('gn-330186')!;
      expect(adama.displayName('en'), 'Adama');
      expect(adama.displayName('am'), 'አዳማ');
      expect(adama.displayName('om'), 'Adaamaa');

      final meki = bundled.byId('gn-331163')!;
      expect(meki.displayName('en'), 'Meki');
      expect(meki.displayName('am'), 'መቂ');
      expect(meki.displayName('om'), 'Meki'); // no Oromo name curated yet

      final alemTena = bundled.byId('gn-344267')!;
      expect(alemTena.displayName('en'), 'Alem Tena');
      expect(bundled.byId('gn-332917')!.displayName('en'), 'Koka');
    });

    test('finds the places the trip matching chooses from (FUP-227)', () {
      List<String> ids(String name) =>
          [for (final place in bundled.placesForWoreda(name)) place.id];
      expect(ids('Dila'), ['gn-338998']);
      expect(ids('Dīla'), ['gn-338998']);
      expect(ids('Chiko'), ['gn-340787']);
      expect(ids('Ch’iko, Sidama'), ['gn-340787']);
      // Three places are called Mojo; only the town has the alt "Modjo".
      expect(ids('Mojo').toSet(), {'gn-330491', 'gn-330489', 'gn-330490'});
      expect(ids('Modjo'), ['gn-330491']);
      expect(ids('ሞጆ'), ['gn-330491']);
      expect(ids('Jarso'), hasLength(4));
    });
  });
}
