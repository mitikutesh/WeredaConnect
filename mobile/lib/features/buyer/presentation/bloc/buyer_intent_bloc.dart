import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/buyer_intent.dart';
import 'package:wereda_connect/core/sync/marketplace_sync.dart';
import 'package:wereda_connect/features/buyer/domain/repositories/base_buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/domain/services/base_matching_service.dart';
import 'package:wereda_connect/features/buyer/domain/services/base_match_event_logger.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_event.dart';
import 'package:wereda_connect/features/buyer/presentation/bloc/buyer_intent_state.dart';

/// BLoC for managing buyer intent state.
///
/// Handles creating intents, loading active intents for the home screen,
/// running on-device matching, and refreshing match counts after sync.
class BuyerIntentBloc extends Bloc<BuyerIntentEvent, BuyerIntentState> {
  final BaseBuyerIntentRepository _repository;
  final BaseMatchingService _matchingService;

  /// Mobile-only: pulls the marketplace into Isar before matching so the
  /// on-device matcher has data to read. Null on web, where matching queries
  /// the API directly. See [MarketplaceSync].
  final MarketplaceSync? _marketplaceSync;

  /// Optional match-interaction telemetry (shown/opened/order_created). Null
  /// disables logging entirely (web, tests). Best-effort by contract — the
  /// logger swallows its own failures.
  final BaseMatchEventLogger? _eventLogger;

  BuyerIntentBloc({
    required BaseBuyerIntentRepository repository,
    required BaseMatchingService matchingService,
    MarketplaceSync? marketplaceSync,
    BaseMatchEventLogger? eventLogger,
  })  : _repository = repository,
        _matchingService = matchingService,
        _marketplaceSync = marketplaceSync,
        _eventLogger = eventLogger,
        super(const BuyerIntentInitial()) {
    on<CreateBuyerIntent>(_onCreateBuyerIntent);
    on<LoadActiveIntents>(_onLoadActiveIntents);
    on<LoadMatchResults>(_onLoadMatchResults);
    on<FulfillIntent>(_onFulfillIntent);
    on<DeleteIntent>(_onDeleteIntent);
    on<RefreshAllMatches>(_onRefreshAllMatches);
    on<LogMatchOpened>(_onLogMatchOpened);
    on<LogMatchOrderCreated>(_onLogMatchOrderCreated);
  }

  Future<void> _onCreateBuyerIntent(
    CreateBuyerIntent event,
    Emitter<BuyerIntentState> emit,
  ) async {
    emit(const BuyerIntentLoading());

    // Step 1: persist the intent. Only a genuine failure to SAVE the intent is
    // a hard error worth blocking the buyer with.
    final BuyerIntent intent;
    try {
      intent = await _repository.createIntent(
        buyerId: event.buyerId,
        cropType: event.cropType,
        quantityNeeded: event.quantityNeeded,
        maxPricePerKg: event.maxPricePerKg,
        deliveryWoreda: event.deliveryWoreda,
        placeId: event.placeId,
        neededByDate: event.neededByDate,
      );
    } on Object catch (e) {
      emit(BuyerIntentError(message: e.toString(), code: mapErrorToCode(e)));
      return;
    }

    // Step 2: refresh + match. The intent is already saved, so a network
    // failure here must NOT be surfaced as an error — that would tell the buyer
    // the intent failed when it didn't (and it would then "reappear" later,
    // confusingly). Instead we land them on the results screen with cached/empty
    // matches flagged stale, which the UI shows with a "cached results" banner.
    try {
      // Refresh the local marketplace from the server so matching sees other
      // users' crops/trips, then run matching against the cached data.
      final refreshed = await _refreshMarketplace();
      final matches = await _matchingService.matchListingsForIntent(intent);

      // Only persist the count/viewed snapshot when we matched against FRESH
      // data. A failed offline pull would otherwise overwrite a good count with
      // a stale/zero value and wrongly clear the "new matches" badge. We still
      // show the cached matches (flagged stale) so the buyer isn't blocked.
      if (refreshed) {
        await _repository.updateMatchCount(
          intent.intentId,
          matches.length,
          DateTime.now().toUtc(),
        );
        await _repository.updateLastViewed(intent.intentId);
      }

      // Telemetry: the buyer is about to see these matches (best-effort).
      await _eventLogger?.logShown(intent, matches);

      emit(
        BuyerIntentCreated(
          intent: intent,
          matches: matches,
          isStale: !refreshed,
        ),
      );
    } on Object catch (e) {
      debugPrint('[BuyerIntentBloc] intent saved but matching failed, '
          'showing empty/stale results: $e');
      emit(
        BuyerIntentCreated(
          intent: intent,
          matches: const [],
          isStale: true,
        ),
      );
    }
  }

  /// SIM-56: what the device has shows first. The server's copy of the
  /// buyer's requests is read once per buyer while the app runs (and again on
  /// every pull to refresh): when the device has none (a web reload, a new
  /// phone) the list waits for it, else it follows, with the restored
  /// requests' match counts (FUP-306) and without the requests the server no
  /// longer holds (FUP-305). Either way the list is read again after it,
  /// whatever this read returned: another load running at the same time may
  /// be the one that added the requests (or this one's write may have lost
  /// to it), and the list must not stay empty then. It is shown again when
  /// the requests on it changed.
  Future<void> _onLoadActiveIntents(
    LoadActiveIntents event,
    Emitter<BuyerIntentState> emit,
  ) async {
    emit(const BuyerIntentLoading());
    try {
      final intents = await _repository.getActiveIntents(event.buyerId);
      if (_restoredFor.contains(event.buyerId)) {
        emit(ActiveIntentsLoaded(intents: intents));
        return;
      }
      if (intents.isNotEmpty) emit(ActiveIntentsLoaded(intents: intents));
      final restored = await _restoreFromServer(event.buyerId);
      // FUP-306: no pull on a load, so count them against what the device
      // already has.
      await _countRestored(event.buyerId, restored);
      final after = await _repository.getActiveIntents(event.buyerId);
      if (intents.isEmpty || !_sameRequests(intents, after)) {
        emit(ActiveIntentsLoaded(intents: after));
      }
    } on Object catch (e) {
      emit(BuyerIntentError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  static bool _sameRequests(List<BuyerIntent> a, List<BuyerIntent> b) =>
      a.length == b.length &&
      Iterable<int>.generate(a.length)
          .every((i) => a[i].intentId == b[i].intentId);

  /// Buyers whose requests were read back from the server in this run.
  final Set<String> _restoredFor = {};

  /// The read-back running now, per buyer: loads that overlap share it
  /// rather than each sending its own (and racing on the same rows).
  final Map<String, Future<List<String>>> _restoring = {};

  /// Reads the buyer's requests back from the server (SIM-56). Best effort:
  /// offline or on any error the device's own list stands, and the next load
  /// tries again. The ids of the requests it restored go to the caller that
  /// started the read, which counts their matches (FUP-306); one that joins
  /// a read already on its way gets none, so they are counted once.
  Future<List<String>> _restoreFromServer(String buyerId) {
    final running = _restoring[buyerId];
    if (running != null) return running.then((_) => const <String>[]);
    final read = _readBack(buyerId).whenComplete(() {
      // A block body: returning the removed future would make this wait
      // for itself.
      _restoring.remove(buyerId);
    });
    return _restoring[buyerId] = read;
  }

  Future<List<String>> _readBack(String buyerId) async {
    try {
      final added = await _repository.refreshFromServer(buyerId);
      _restoredFor.add(buyerId);
      return added;
    } on Object catch (e) {
      debugPrint('[BuyerIntentBloc] request read-back failed, showing the '
          'requests on this device: $e');
      return const [];
    }
  }

  /// FUP-306: a restored request comes with no match count, so its card
  /// would show none until a refresh. Counts the matches of [intentIds] only
  /// (on the phone against the marketplace it already has; the web matcher
  /// reads the catalogue it always reads), and leaves `lastSeenMatchCount`
  /// alone so the badge shows them as new. Best effort.
  Future<void> _countRestored(String buyerId, List<String> intentIds) async {
    if (intentIds.isEmpty) return;
    try {
      await _matchingService.refreshMatchCounts(
        buyerId,
        _repository,
        intentIds: intentIds.toSet(),
      );
    } on Object catch (e) {
      debugPrint('[BuyerIntentBloc] counting the matches of restored '
          'requests failed: $e');
    }
  }

  Future<void> _onLoadMatchResults(
    LoadMatchResults event,
    Emitter<BuyerIntentState> emit,
  ) async {
    emit(const BuyerIntentLoading());

    // Step 1: load the intent. Failing to READ the intent the buyer tapped is a
    // genuine error worth surfacing (not-found / storage failure).
    final BuyerIntent? intent;
    try {
      intent = await _repository.getIntentById(event.intentId);
    } on Object catch (e) {
      emit(BuyerIntentError(message: e.toString(), code: mapErrorToCode(e)));
      return;
    }
    if (intent == null) {
      emit(
        const BuyerIntentError(
          message: 'Intent not found',
          code: AppErrorCode.notFound,
        ),
      );
      return;
    }

    // Step 2: refresh + match. The intent already exists, so a network/matching
    // failure here must NOT be surfaced as a hard error — that would show the
    // buyer a scary "No internet connection" page for an intent that is safely
    // saved. Mirror _onCreateBuyerIntent: land on the results screen with
    // cached/empty matches flagged stale (the UI shows a "cached results"
    // banner + browse fallbacks) instead of an error.
    try {
      final refreshed = await _refreshMarketplace();
      final matches = await _matchingService.matchListingsForIntent(intent);

      // Only persist the count/viewed snapshot against FRESH data — a failed
      // offline pull must not overwrite a good count with a stale value or clear
      // the "new matches" badge. Cached matches are still shown (flagged stale).
      if (refreshed) {
        await _repository.updateMatchCount(
          intent.intentId,
          matches.length,
          DateTime.now().toUtc(),
        );
        await _repository.updateLastViewed(intent.intentId);
      }

      // Telemetry: the buyer is about to see these matches (best-effort).
      await _eventLogger?.logShown(intent, matches);

      emit(
        MatchResultsLoaded(
          intent: intent,
          matches: matches,
          isStale: !refreshed,
        ),
      );
    } on Object catch (e) {
      debugPrint('[BuyerIntentBloc] match load failed, showing empty/stale '
          'results: $e');
      emit(
        MatchResultsLoaded(
          intent: intent,
          matches: const [],
          isStale: true,
        ),
      );
    }
  }

  Future<void> _onFulfillIntent(
    FulfillIntent event,
    Emitter<BuyerIntentState> emit,
  ) async {
    try {
      await _repository.fulfillIntent(event.intentId);
      // Emit a terminal loaded state so callers awaiting the stream settle and
      // the list refreshes (the fulfilled intent drops out of active intents).
      final intents = await _repository.getActiveIntents(event.buyerId);
      emit(ActiveIntentsLoaded(intents: intents));
    } on Object catch (e) {
      emit(BuyerIntentError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onDeleteIntent(
    DeleteIntent event,
    Emitter<BuyerIntentState> emit,
  ) async {
    try {
      await _repository.deleteIntent(event.intentId);
      // Reload + emit so awaiters settle and the deleted intent leaves the list.
      final intents = await _repository.getActiveIntents(event.buyerId);
      emit(ActiveIntentsLoaded(intents: intents));
    } on Object catch (e) {
      emit(BuyerIntentError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  Future<void> _onRefreshAllMatches(
    RefreshAllMatches event,
    Emitter<BuyerIntentState> emit,
  ) async {
    try {
      // Deliberately no BuyerIntentLoading here: the caller is a
      // pull-to-refresh that shows its own spinner, so we keep the current
      // list on screen and just swap in fresh counts when done.
      // SIM-56: first any request the server holds and the device lacks, so
      // its matches are counted below too, and FUP-305: without the ones the
      // server no longer holds.
      final restored = await _restoreFromServer(event.buyerId);
      final refreshed = await _refreshMarketplace();
      // Only recompute persisted counts against fresh data — otherwise a failed
      // pull would overwrite good counts with stale values for every intent.
      if (refreshed) {
        await _matchingService.refreshMatchCounts(
          event.buyerId,
          _repository,
        );
      } else {
        // FUP-306: the restored ones have no count to lose, so they are
        // counted against the cached marketplace.
        await _countRestored(event.buyerId, restored);
      }
      final intents = await _repository.getActiveIntents(event.buyerId);
      emit(ActiveIntentsLoaded(intents: intents, isStale: !refreshed));
    } on Object catch (e) {
      emit(BuyerIntentError(message: e.toString(), code: mapErrorToCode(e)));
    }
  }

  /// Telemetry side effects — deliberately no state emission, so dispatching
  /// them can never disturb whatever screen is currently built.
  Future<void> _onLogMatchOpened(
    LogMatchOpened event,
    Emitter<BuyerIntentState> emit,
  ) async {
    await _eventLogger?.logOpened(event.intent, event.result, event.rank);
  }

  Future<void> _onLogMatchOrderCreated(
    LogMatchOrderCreated event,
    Emitter<BuyerIntentState> emit,
  ) async {
    await _eventLogger?.logOrderCreated(event.intent, event.listingId);
  }

  /// Pull the latest marketplace (all crops + trips) into local storage so the
  /// on-device matcher has fresh data.
  ///
  /// Returns true when fresh data was pulled (or when there is no sync to do, as
  /// on web where matching hits the API directly), and false when the pull
  /// failed. Failures (offline, transient network) are swallowed on purpose:
  /// matching then falls back to the last-cached data, preserving the
  /// offline-first guarantee — but the caller must NOT persist match counts off
  /// stale data, hence the boolean signal.
  Future<bool> _refreshMarketplace() async {
    final sync = _marketplaceSync;
    if (sync == null) return true;
    try {
      await sync.pullAll();
      return true;
    } on Object catch (e) {
      debugPrint('[BuyerIntentBloc] marketplace pull failed, '
          'matching against cached data: $e');
      return false;
    }
  }
}
