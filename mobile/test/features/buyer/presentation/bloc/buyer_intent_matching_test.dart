import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/database/schemas/buyer_intent.dart';
import 'package:wereda_connect/core/database/schemas/crop_listing.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/features/buyer/data/repositories/buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/data/repositories/web_buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/domain/models/match_result.dart';
import 'package:wereda_connect/features/buyer/domain/new_matches.dart';
import 'package:wereda_connect/features/buyer/domain/repositories/base_buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/domain/services/base_matching_service.dart';
import 'package:wereda_connect/features/buyer/domain/services/matching_service.dart';
import 'package:wereda_connect/features/buyer/domain/services/web_matching_service.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_centroids.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_bloc.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_event.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_state.dart';

import '../../../../helpers/wait_for.dart';

/// Fake [MarketplaceSync] that seeds Isar with one matching crop + trip,
/// standing in for the real API-backed pull. Verifies that the BLoC pulls the
/// marketplace before matching.
class _FakeMarketplaceSync implements MarketplaceSync {
  _FakeMarketplaceSync(this._isar);

  final Isar _isar;
  int pullAllCount = 0;

  @override
  Future<void> pullAll() async {
    pullAllCount++;
    await _seed();
  }

  @override
  Future<void> pullCrops() => _seed();

  @override
  Future<void> pullTrips() async {}

  @override
  Future<bool> pullOwnTrips({required String truckerId}) async => false;

  @override
  Future<bool> pullOwnCrops({required String farmerId}) async => false;

  @override
  Future<void> pullDeliveries() async {}

  @override
  Future<void> pullOrders({required String userId, String? role}) async {}

  @override
  Future<Order?> pullOrder(String orderId) async => null;

  Future<void> _seed() async {
    await _isar.writeTxn(() async {
      await _isar.cropListings.putByListingId(
        CropListing()
          ..listingId = 'crop-1'
          ..farmerId = 'farmer-1'
          ..farmerName = 'Mitiku'
          ..cropType = 'wheat'
          ..quantity = 10 // quintals
          ..pricePerKg = 100
          ..location = (LatLng()
            ..latitude = 0
            ..longitude = 0)
          ..locationName = 'Assosa'
          ..description = ''
          ..status = ListingStatus.active
          ..createdAt = DateTime.now().toUtc()
          ..updatedAt = DateTime.now().toUtc()
          ..version = 1,
      );
      await _isar.trips.putByTripId(
        Trip()
          ..tripId = 'trip-1'
          ..truckerId = 'trucker-1'
          ..truckerName = 'Geleta'
          ..truckerPhone = '+251931831670'
          ..fromWoreda = 'Assosa'
          ..toWoreda = 'AddisAbeba'
          ..departureDate = DateTime.now().toUtc().add(const Duration(days: 2))
          ..capacity = 100
          ..pricePerQuintal = 10
          ..status = TripStatus.open
          ..matchedListings = <String>[]
          ..createdAt = DateTime.now().toUtc()
          ..updatedAt = DateTime.now().toUtc()
          ..version = 1,
      );
    });
  }
}

/// Fake [MarketplaceSync] whose pull always fails (offline/transient) — used to
/// verify the C1 fix: a failed refresh must NOT overwrite cached match counts
/// and must flag the result as stale.
class _FailingMarketplaceSync implements MarketplaceSync {
  int pullAllCount = 0;

  @override
  Future<void> pullAll() async {
    pullAllCount++;
    throw Exception('offline');
  }

  @override
  Future<void> pullCrops() async => throw Exception('offline');

  @override
  Future<void> pullTrips() async => throw Exception('offline');

  @override
  Future<bool> pullOwnTrips({required String truckerId}) async =>
      throw Exception('offline');

  @override
  Future<bool> pullOwnCrops({required String farmerId}) async =>
      throw Exception('offline');

  @override
  Future<void> pullDeliveries() async => throw Exception('offline');

  @override
  Future<void> pullOrders({required String userId, String? role}) async =>
      throw Exception('offline');

  @override
  Future<Order?> pullOrder(String orderId) async => throw Exception('offline');
}

/// Fake [BaseMatchingService] whose match call always throws — stands in for the
/// web `/match` network call failing AFTER the intent has already been saved.
/// The BLoC must still emit [BuyerIntentCreated] (empty + stale), never
/// [BuyerIntentError], so the buyer is not told a saved intent "failed" (and
/// then confusingly finds it later).
class _ThrowingMatchingService implements BaseMatchingService {
  @override
  Future<List<CropMatchResult>> matchListingsForIntent(
    BuyerIntent intent,
  ) async {
    throw Exception('no internet');
  }

  @override
  Future<void> refreshMatchCounts(
    String buyerId,
    BaseBuyerIntentRepository repository, {
    Set<String>? intentIds,
  }) async {}
}

class _MockApiClient extends Mock implements ApiClient {}

/// One wheat request as `GET /intents` returns it (push-alerts-api.md 1.6.0).
Map<String, dynamic> _serverRequest(String intentId) => {
      'intents': [
        {
          'intentId': intentId,
          'cropType': 'wheat',
          'quantityNeeded': 5,
          'maxPricePerKg': 150,
          'deliveryWoreda': 'AddisAbeba',
          'status': 'active',
          'createdAt': '2026-11-01T08:00:00.0000000Z',
          'version': 1,
        },
      ],
      'count': 1,
      'complete': true,
    };

void main() {
  group('BuyerIntentBloc marketplace-backed matching', () {
    late Isar isar;
    late Directory tempDir;
    late BuyerIntentRepository repository;
    late MatchingService matchingService;

    setUpAll(() async {
      await Isar.initializeIsarCore(download: true);
    });

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('buyer_match_test_');
      isar = await Isar.open(
        [BuyerIntentSchema, CropListingSchema, TripSchema],
        directory: tempDir.path,
        name: 'test_buyer_match_${DateTime.now().microsecondsSinceEpoch}',
      );
      repository = BuyerIntentRepository(isar: isar);
      // The centroid table only: the bundled place list is not read here.
      matchingService = MatchingService(
        isar: isar,
        woredaLocator: () async => WoredaCentroids.lookup,
      );
    });

    tearDown(() async {
      await isar.close(deleteFromDisk: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    Future<List<BuyerIntentState>> runCreate(BuyerIntentBloc bloc) async {
      final states = <BuyerIntentState>[];
      final sub = bloc.stream.listen(states.add);
      bloc.add(
        const CreateBuyerIntent(
          buyerId: 'buyer-1',
          cropType: 'wheat',
          quantityNeeded: 5,
          maxPricePerKg: 150,
          deliveryWoreda: 'AddisAbeba',
        ),
      );
      await waitForStates(states, 2);
      await sub.cancel();
      return states;
    }

    test('pulls the marketplace then returns matching crop + suggested trip',
        () async {
      final sync = _FakeMarketplaceSync(isar);
      final bloc = BuyerIntentBloc(
        repository: repository,
        matchingService: matchingService,
        marketplaceSync: sync,
      );
      addTearDown(bloc.close);

      final states = await runCreate(bloc);

      expect(sync.pullAllCount, 1, reason: 'pull must run before matching');
      final created = states.whereType<BuyerIntentCreated>().single;
      expect(created.matches, hasLength(1));
      expect(created.matches.first.listing.cropType, 'wheat');
      expect(created.matches.first.suggestedTrips, hasLength(1));
      // The persisted match-count cache is updated separately from the
      // in-memory intent object carried by the state.
      final persisted = await repository.getIntentById(created.intent.intentId);
      expect(persisted?.matchCount, 1);
    });

    test(
        'RefreshAllMatches pulls, recomputes match counts, and emits '
        'ActiveIntentsLoaded with the refreshed count', () async {
      final sync = _FakeMarketplaceSync(isar);
      final bloc = BuyerIntentBloc(
        repository: repository,
        matchingService: matchingService,
        marketplaceSync: sync,
      );
      addTearDown(bloc.close);

      // An intent exists, but its cached count is stale (0) until a refresh.
      final intent = await repository.createIntent(
        buyerId: 'buyer-1',
        cropType: 'wheat',
        quantityNeeded: 5,
        maxPricePerKg: 150,
        deliveryWoreda: 'AddisAbeba',
      );
      expect(intent.matchCount, 0);

      final states = <BuyerIntentState>[];
      final sub = bloc.stream.listen(states.add);
      bloc.add(const RefreshAllMatches(buyerId: 'buyer-1'));
      await waitForStates(states, 1);
      await sub.cancel();

      expect(sync.pullAllCount, 1);
      final loaded = states.whereType<ActiveIntentsLoaded>().last;
      expect(loaded.intents, hasLength(1));
      expect(
        loaded.intents.first.matchCount,
        1,
        reason: 'count recomputed against the freshly pulled marketplace',
      );
    });

    test(
        'without a marketplace pull (null sync) and empty Isar, matching '
        'returns nothing — the original bug', () async {
      final bloc = BuyerIntentBloc(
        repository: repository,
        matchingService: matchingService,
        // marketplaceSync intentionally omitted (mirrors the broken state).
      );
      addTearDown(bloc.close);

      final states = await runCreate(bloc);

      final created = states.whereType<BuyerIntentCreated>().single;
      expect(created.matches, isEmpty);
    });

    test(
        'C1: a failed pull on RefreshAllMatches preserves the cached count and '
        'flags the result stale', () async {
      // Seed an intent with a known good count, then view it (snapshot).
      final intent = await repository.createIntent(
        buyerId: 'buyer-1',
        cropType: 'wheat',
        quantityNeeded: 5,
        maxPricePerKg: 150,
        deliveryWoreda: 'AddisAbeba',
      );
      await repository.updateMatchCount(
        intent.intentId,
        3,
        DateTime.now().toUtc(),
      );
      await repository.updateLastViewed(intent.intentId);

      final failing = _FailingMarketplaceSync();
      final bloc = BuyerIntentBloc(
        repository: repository,
        matchingService: matchingService,
        marketplaceSync: failing,
      );
      addTearDown(bloc.close);

      final states = <BuyerIntentState>[];
      final sub = bloc.stream.listen(states.add);
      bloc.add(const RefreshAllMatches(buyerId: 'buyer-1'));
      await waitForStates(states, 1);
      await sub.cancel();

      expect(failing.pullAllCount, 1);
      final loaded = states.whereType<ActiveIntentsLoaded>().last;
      expect(loaded.isStale, isTrue, reason: 'pull failed → stale results');
      expect(
        loaded.intents.first.matchCount,
        3,
        reason: 'a failed pull must NOT overwrite the cached count (with 0)',
      );
    });

    test('C1: a failed pull on create still emits matches but flags them stale',
        () async {
      final failing = _FailingMarketplaceSync();
      final bloc = BuyerIntentBloc(
        repository: repository,
        matchingService: matchingService,
        marketplaceSync: failing,
      );
      addTearDown(bloc.close);

      final created =
          (await runCreate(bloc)).whereType<BuyerIntentCreated>().single;

      expect(failing.pullAllCount, 1);
      expect(created.isStale, isTrue);
    });

    test(
        'matching failure after the intent is saved emits BuyerIntentCreated '
        '(empty + stale), never BuyerIntentError', () async {
      // Mirrors the web bug: createIntent succeeds, but the /match network call
      // throws. The buyer must still land on the results screen with the saved
      // intent, not see a "no internet" error for an intent that was saved.
      final bloc = BuyerIntentBloc(
        repository: repository,
        matchingService: _ThrowingMatchingService(),
        marketplaceSync: _FakeMarketplaceSync(isar),
      );
      addTearDown(bloc.close);

      final states = await runCreate(bloc);

      expect(
        states.whereType<BuyerIntentError>(),
        isEmpty,
        reason: 'a matching failure must not be surfaced as an error',
      );
      final created = states.whereType<BuyerIntentCreated>().single;
      expect(created.matches, isEmpty);
      expect(created.isStale, isTrue);

      // The intent was genuinely persisted despite the matching failure.
      final active = await repository.getActiveIntents('buyer-1');
      expect(active, hasLength(1));
      expect(active.first.intentId, created.intent.intentId);
    });

    test(
        'LoadMatchResults: a matching failure on reopen degrades to '
        'MatchResultsLoaded (empty + stale), never BuyerIntentError', () async {
      // Reopening a SAVED intent must not show a scary "no internet" error
      // page when matching fails — it degrades to empty/stale results with the
      // "cached results" banner + browse fallbacks, exactly like create.
      final intent = await repository.createIntent(
        buyerId: 'buyer-1',
        cropType: 'wheat',
        quantityNeeded: 5,
        maxPricePerKg: 150,
        deliveryWoreda: 'AddisAbeba',
      );
      final bloc = BuyerIntentBloc(
        repository: repository,
        matchingService: _ThrowingMatchingService(),
        marketplaceSync: _FakeMarketplaceSync(isar),
      );
      addTearDown(bloc.close);

      final states = <BuyerIntentState>[];
      final sub = bloc.stream.listen(states.add);
      bloc.add(LoadMatchResults(intentId: intent.intentId));
      await waitForStates(states, 2);
      await sub.cancel();

      expect(
        states.whereType<BuyerIntentError>(),
        isEmpty,
        reason: 'reopening a saved intent must not error on a match failure',
      );
      final loaded = states.whereType<MatchResultsLoaded>().single;
      expect(loaded.matches, isEmpty);
      expect(loaded.isStale, isTrue);
      expect(loaded.intent.intentId, intent.intentId);
    });

    test('I5: FulfillIntent emits a terminal ActiveIntentsLoaded', () async {
      final intent = await repository.createIntent(
        buyerId: 'buyer-1',
        cropType: 'wheat',
        quantityNeeded: 5,
        maxPricePerKg: 150,
        deliveryWoreda: 'AddisAbeba',
      );
      final bloc = BuyerIntentBloc(
        repository: repository,
        matchingService: matchingService,
      );
      addTearDown(bloc.close);

      final states = <BuyerIntentState>[];
      final sub = bloc.stream.listen(states.add);
      bloc.add(FulfillIntent(intentId: intent.intentId, buyerId: 'buyer-1'));
      await waitForStates(states, 1);
      await sub.cancel();

      final loaded = states.whereType<ActiveIntentsLoaded>().last;
      expect(
        loaded.intents,
        isEmpty,
        reason: 'a fulfilled intent leaves the active list',
      );
    });

    test('I5: DeleteIntent emits a terminal ActiveIntentsLoaded', () async {
      final intent = await repository.createIntent(
        buyerId: 'buyer-1',
        cropType: 'wheat',
        quantityNeeded: 5,
        maxPricePerKg: 150,
        deliveryWoreda: 'AddisAbeba',
      );
      final bloc = BuyerIntentBloc(
        repository: repository,
        matchingService: matchingService,
      );
      addTearDown(bloc.close);

      final states = <BuyerIntentState>[];
      final sub = bloc.stream.listen(states.add);
      bloc.add(DeleteIntent(intentId: intent.intentId, buyerId: 'buyer-1'));
      await waitForStates(states, 1);
      await sub.cancel();

      final loaded = states.whereType<ActiveIntentsLoaded>().last;
      expect(loaded.intents, isEmpty);
    });

    test(
        'FUP-306: a request the first load restores shows its match count '
        'from the cached marketplace, as new, without a pull', () async {
      // The marketplace is already on the phone (an earlier pull).
      final sync = _FakeMarketplaceSync(isar);
      await sync.pullCrops();
      final api = _MockApiClient();
      when(() => api.get<Map<String, dynamic>>('/intents'))
          .thenAnswer((_) async => _serverRequest('restored'));
      final bloc = BuyerIntentBloc(
        repository: BuyerIntentRepository(isar: isar, api: api),
        matchingService: matchingService,
        marketplaceSync: sync,
      );
      addTearDown(bloc.close);

      final states = <BuyerIntentState>[];
      final sub = bloc.stream.listen(states.add);
      bloc.add(const LoadActiveIntents(buyerId: 'buyer-1'));
      await waitForStates(states, 2);
      await sub.cancel();

      final shown = (states[1] as ActiveIntentsLoaded).intents.single;
      expect(shown.intentId, 'restored');
      expect(shown.matchCount, 1);
      expect(shown.lastSeenMatchCount, 0);
      expect(newMatchCount(shown), 1);
      expect(sync.pullAllCount, 0, reason: 'no second pull');
    });
  });

  test(
      'FUP-306 (web): a request restored after a reload shows its match '
      'count, as new', () async {
    final api = _MockApiClient();
    when(() => api.get<Map<String, dynamic>>('/intents'))
        .thenAnswer((_) async => _serverRequest('restored'));
    when(
      () => api.get<Map<String, dynamic>>(
        '/crops',
        queryParameters: any(named: 'queryParameters'),
      ),
    ).thenAnswer(
      (_) async => {
        'crops': [
          {
            'cropId': 'crop-1',
            'farmerId': 'farmer-1',
            'farmerName': 'Farmer',
            'cropType': 'wheat',
            'woreda': 'Assosa',
            'quantityKg': 10,
            'pricePerKg': 100,
            'status': 'available',
            'createdAt': '2026-11-01T08:00:00Z',
          },
        ],
      },
    );
    final bloc = BuyerIntentBloc(
      repository: WebBuyerIntentRepository(api: api),
      matchingService: WebMatchingService(
        api: api,
        woredaLocator: () async => WoredaCentroids.lookup,
      ),
    );
    addTearDown(bloc.close);

    final states = <BuyerIntentState>[];
    final sub = bloc.stream.listen(states.add);
    bloc.add(const LoadActiveIntents(buyerId: 'buyer-1'));
    await waitForStates(states, 2);
    await sub.cancel();

    final shown = (states[1] as ActiveIntentsLoaded).intents.single;
    expect(shown.intentId, 'restored');
    expect(shown.matchCount, 1);
    expect(newMatchCount(shown), 1);
    // One catalogue read for the count; trips are not read for a badge.
    verify(
      () => api.get<Map<String, dynamic>>(
        '/crops',
        queryParameters: any(named: 'queryParameters'),
      ),
    ).called(1);
    verifyNever(
      () => api.get<Map<String, dynamic>>(
        '/trips',
        queryParameters: any(named: 'queryParameters'),
      ),
    );
  });
}
