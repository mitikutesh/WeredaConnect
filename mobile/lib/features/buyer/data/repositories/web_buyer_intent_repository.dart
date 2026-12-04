import 'package:uuid/uuid.dart';
import 'package:wereda_connect/core/models/buyer_intent.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/features/buyer/data/intent_wire.dart';
import 'package:wereda_connect/features/buyer/domain/repositories/base_buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_centroids.dart';

/// Web-only buyer intent repository.
///
/// Unlike the earlier in-memory-only version, this syncs mutations to the server
/// (POST /sync, entityType 'buyer_intent') so the matching backend and the mobile
/// app see the buyer's intents — the mobile repo does the same. An in-memory cache
/// backs reads within a session.
///
/// SIM-56: after a page reload the cache is empty, so [refreshFromServer]
/// fills it from `GET /intents` (the buyer's own active requests,
/// push-alerts-api.md 1.6.0), skipping the requests deleted or fulfilled in
/// this session, and drops the ones the server no longer holds (FUP-305).
class WebBuyerIntentRepository extends BaseBuyerIntentRepository {
  static const _uuid = Uuid();
  final ApiClient? _api;
  final Map<String, BuyerIntent> _intents = {};

  /// Requests deleted or fulfilled in this session: the server may still list
  /// one when its delete did not go through, and it must not come back.
  final Set<String> _removedIds = {};

  WebBuyerIntentRepository({ApiClient? api}) : _api = api;

  Future<void> _syncIntent(
    String action,
    String intentId,
    Map<String, dynamic> data,
  ) async {
    final api = _api;
    if (api == null) return;
    // The in-memory write is authoritative for this session; a sync failure must
    // not surface as an operation error (matches the mobile repo's enqueue guard).
    try {
      await api.post<dynamic>(
        '/sync',
        data: {
          'syncBatchId': _uuid.v4(),
          'clientId': 'web',
          'operations': [
            {
              'operationId': _uuid.v4(),
              'entityType': 'buyer_intent',
              'action': action,
              'entityId': intentId,
              'timestamp': DateTime.now().toUtc().toIso8601String(),
              'idempotencyKey': 'web_${action}_$intentId',
              'data': data,
            },
          ],
        },
      );
    } on Object {
      // Swallow: the session cache still reflects the change.
    }
  }

  @override
  Future<BuyerIntent> createIntent({
    required String buyerId,
    required String cropType,
    required double quantityNeeded,
    required double maxPricePerKg,
    required String deliveryWoreda,
    String? placeId,
    DateTime? neededByDate,
  }) async {
    // UUID like the mobile repositories: the server rejects other id
    // shapes (for example a delivery's tripId must be a UUID).
    final intentId = _uuid.v4();
    final now = DateTime.now().toUtc();
    final intent = BuyerIntent()
      ..intentId = intentId
      ..buyerId = buyerId
      ..cropType = cropType
      ..quantityNeeded = quantityNeeded
      ..maxPricePerKg = maxPricePerKg
      ..deliveryWoreda = deliveryWoreda
      ..placeId = placeId
      ..neededByDate = neededByDate
      ..status = BuyerIntentStatus.active
      ..createdAt = now
      ..updatedAt = now
      ..matchCount = 0
      ..version = 1;
    _intents[intentId] = intent;

    final coord = WoredaCentroids.lookup(deliveryWoreda);
    await _syncIntent('create', intentId, {
      'intentId': intentId,
      'buyerId': buyerId,
      'cropType': cropType,
      'quantityNeeded': quantityNeeded,
      'maxPricePerKg': maxPricePerKg,
      'deliveryWoreda': deliveryWoreda,
      if (coord != null) 'deliveryLatitude': coord.latitude,
      if (coord != null) 'deliveryLongitude': coord.longitude,
      if (neededByDate != null)
        'neededByDate': neededByDate.toUtc().toIso8601String(),
      'status': 'active',
      'version': 1,
    });
    return intent;
  }

  /// Adds the server's rows the session does not hold. A row the session
  /// holds keeps its match count and its own changes, and is marked
  /// [BuyerIntent.serverListed]; a request created in this session whose
  /// sync failed stays. FUP-305: when the answer is complete
  /// ([IntentWire.isComplete]), an active request a read-back listed before
  /// and this one no longer lists (deleted or fulfilled elsewhere) leaves the
  /// session. The web sends each change at once, so none waits in a queue.
  @override
  Future<List<String>> refreshFromServer(String buyerId) async {
    final api = _api;
    if (api == null) return const [];
    // Settled before the read, as on the phone.
    final removable = {
      for (final MapEntry(key: intentId, value: intent) in _intents.entries)
        if (intent.buyerId == buyerId &&
            intent.status == BuyerIntentStatus.active &&
            intent.serverListed)
          intentId,
    };
    final body = await api.get<Map<String, dynamic>>(IntentWire.path);
    final listed = IntentWire.parseList(body, buyerId: buyerId);
    final added = <String>[];
    for (final intent in listed) {
      if (_removedIds.contains(intent.intentId)) continue;
      final held = _intents[intent.intentId];
      if (held != null) {
        held.serverListed = true;
        continue;
      }
      _intents[intent.intentId] = intent;
      added.add(intent.intentId);
    }
    if (IntentWire.isComplete(body)) {
      final listedIds = {for (final intent in listed) intent.intentId};
      _intents.removeWhere(
        (intentId, intent) =>
            removable.contains(intentId) &&
            intent.status == BuyerIntentStatus.active &&
            !listedIds.contains(intentId),
      );
    }
    return added;
  }

  @override
  Future<List<BuyerIntent>> getActiveIntents(String buyerId) async {
    final list = _intents.values
        .where(
          (i) => i.buyerId == buyerId && i.status == BuyerIntentStatus.active,
        )
        .toList()
      // Newest first, matching the mobile repo's ordering.
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<BuyerIntent?> getIntentById(String intentId) async {
    return _intents[intentId];
  }

  @override
  Future<void> updateMatchCount(
    String intentId,
    int count,
    DateTime lastMatchedAt,
  ) async {
    final intent = _intents[intentId];
    if (intent != null) {
      intent
        ..matchCount = count
        ..lastMatchedAt = lastMatchedAt;
    }
  }

  @override
  Future<void> updateLastViewed(String intentId) async {
    final intent = _intents[intentId];
    if (intent != null) {
      intent
        ..lastViewedAt = DateTime.now().toUtc()
        ..lastSeenMatchCount = intent.matchCount;
    }
  }

  @override
  Future<void> fulfillIntent(String intentId) async {
    _removedIds.add(intentId);
    final intent = _intents[intentId];
    if (intent != null) {
      intent
        ..status = BuyerIntentStatus.fulfilled
        ..updatedAt = DateTime.now().toUtc();
    }
    // Mirror the mobile repo: a fulfilled intent should stop triggering alerts, so
    // remove the server copy (delete is idempotent even if create hasn't synced).
    await _syncIntent('delete', intentId, {'buyerId': intent?.buyerId ?? ''});
  }

  @override
  Future<void> deleteIntent(String intentId) async {
    _removedIds.add(intentId);
    final intent = _intents.remove(intentId);
    await _syncIntent('delete', intentId, {'buyerId': intent?.buyerId ?? ''});
  }
}
