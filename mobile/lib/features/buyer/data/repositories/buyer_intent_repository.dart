import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:isar/isar.dart';
import 'package:uuid/uuid.dart';

import 'package:wereda_connect/core/models/buyer_intent.dart';
import 'package:wereda_connect/core/models/sync_operation.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/buyer/data/intent_wire.dart';
import 'package:wereda_connect/features/buyer/domain/repositories/base_buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/domain/woreda_centroids.dart';

/// Offline-first repository for buyer intent CRUD operations.
///
/// Intents are stored locally in Isar (the on-device matcher reads them) AND,
/// when a [SyncQueue] is provided, synced to the server as `buyer_intent`
/// operations so the backend can match new crop listings against them for push
/// alerts. Sync is additive: local writes never depend on it. With an
/// [ApiClient], [refreshFromServer] brings back the requests the server holds
/// and this phone lacks (SIM-56: a new phone, or a cleared store), and drops
/// the ones the server no longer holds (FUP-305).
class BuyerIntentRepository extends BaseBuyerIntentRepository {
  final Isar _isar;
  final SyncQueue? _syncQueue;
  final ApiClient? _api;
  static const _uuid = Uuid();

  BuyerIntentRepository({
    required Isar isar,
    SyncQueue? syncQueue,
    ApiClient? api,
  })  : _isar = isar,
        _syncQueue = syncQueue,
        _api = api;

  /// Adds the server's rows this phone does not have. A row the phone has is
  /// left as it is (the phone's own changes win, and it keeps the match
  /// count) but marked [BuyerIntent.serverListed], and a row with a
  /// `buyer_intent` operation the server has not accepted yet (a delete or a
  /// fulfil still queued, or failed) is not brought back.
  ///
  /// FUP-305: only when the answer is complete ([IntentWire.isComplete]),
  /// an active request of this buyer it no longer lists (deleted or
  /// fulfilled on another device) is removed. Kept: one with an operation
  /// still waiting to be sent, and one the server was not known to hold
  /// before the read (no read-back listed it and no `create` of it was
  /// accepted), such as a create still queued, refused, or never enqueued.
  @override
  Future<List<String>> refreshFromServer(String buyerId) async {
    final api = _api;
    if (api == null) return const [];
    // Settled before the read: a create the server accepts while the read
    // is on its way may be missing from the answer, and must not be taken
    // for a request deleted elsewhere.
    final removable = await _knownOnServer(buyerId);
    final body = await api.get<Map<String, dynamic>>(IntentWire.path);
    final listed = IntentWire.parseList(body, buyerId: buyerId);
    final missing = <BuyerIntent>[];
    final held = <String>[];
    for (final intent in listed) {
      final local = await _isar.buyerIntents
          .filter()
          .intentIdEqualTo(intent.intentId)
          .findFirst();
      if (local != null) {
        if (!local.serverListed) held.add(local.intentId);
        continue;
      }
      if (await _hasUnsentChange(intent.intentId)) continue;
      missing.add(intent);
    }
    final gone = <String>[];
    if (IntentWire.isComplete(body)) {
      final listedIds = {for (final intent in listed) intent.intentId};
      for (final intentId in removable) {
        if (listedIds.contains(intentId)) continue;
        // A change queued while the read was on its way keeps it too.
        if (await _hasUnsentChange(intentId)) continue;
        gone.add(intentId);
      }
    }
    if (missing.isEmpty && held.isEmpty && gone.isEmpty) return const [];
    await _isar.writeTxn(() async {
      await _isar.buyerIntents.putAll(missing);
      // Read again inside the write: a change made meanwhile (a new match
      // count, a fulfil) is kept, not overwritten with the copy read above.
      for (final intentId in held) {
        final row = await _byIntentId(intentId);
        if (row == null || row.serverListed) continue;
        await _isar.buyerIntents.put(row..serverListed = true);
      }
      for (final intentId in gone) {
        final row = await _byIntentId(intentId);
        if (row == null || row.status != BuyerIntentStatus.active) continue;
        await _isar.buyerIntents.delete(row.id);
      }
    });
    return [for (final intent in missing) intent.intentId];
  }

  /// The buyer's active requests the server is known to hold, with no
  /// change still to send: listed by a read-back, or created here with a
  /// `create` the server accepted.
  Future<List<String>> _knownOnServer(String buyerId) async {
    final known = <String>[];
    for (final local in await getActiveIntents(buyerId)) {
      if (await _hasUnsentChange(local.intentId)) continue;
      if (local.serverListed || await _createAccepted(local.intentId)) {
        known.add(local.intentId);
      }
    }
    return known;
  }

  Future<BuyerIntent?> _byIntentId(String intentId) =>
      _isar.buyerIntents.filter().intentIdEqualTo(intentId).findFirst();

  /// A `buyer_intent` operation of the request still waits to reach the
  /// server (pending, on its way, or failed with retries left).
  Future<bool> _hasUnsentChange(String intentId) async =>
      await _syncQueue?.hasWaitingOperationsFor('buyer_intent', intentId) ??
      false;

  /// The server accepted the request's `create` (the queue keeps a sent
  /// operation for [SyncQueue.purgeThreshold]). A refused or unsent one is
  /// no proof the server holds it.
  Future<bool> _createAccepted(String intentId) async {
    final queue = _syncQueue;
    if (queue == null) return false;
    final ops = await queue.operationsFor('buyer_intent', intentId);
    return ops.any(
      (op) => op.action == 'create' && op.status == SyncStatus.synced,
    );
  }

  /// Enqueue a `buyer_intent` sync operation (no-op when there's no queue, e.g.
  /// in tests or environments without server intent sync).
  Future<void> _enqueueIntent(
    String action,
    String intentId,
    Map<String, dynamic> data,
  ) async {
    final queue = _syncQueue;
    if (queue == null) return;
    await queue.enqueue(
      userId: data['buyerId'] as String,
      entityType: 'buyer_intent',
      entityId: intentId,
      action: action,
      data: jsonEncode(data),
      operationId: _uuid.v4(),
    );
  }

  /// Create a new buyer intent.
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

    await _isar.writeTxn(() async {
      await _isar.buyerIntents.put(intent);
    });

    // Sync to server so the backend can match new crops against this intent.
    // Resolve the delivery woreda to coordinates client-side (single source of
    // centroid data) so the server can score geo-distance.
    final coord = WoredaCentroids.lookup(deliveryWoreda);
    // The local Isar write above is authoritative (offline-first). Enqueue
    // failures (queue full / duplicate idempotency key) must NOT surface as a
    // save failure — the intent is persisted; the sync layer reconciles later.
    try {
      await _enqueueIntent('create', intentId, {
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
    } on Object catch (e) {
      debugPrint(
        '[BuyerIntentRepository] intent saved locally but sync enqueue '
        'failed: $e',
      );
    }

    return intent;
  }

  /// Get all active intents for a buyer, sorted by most recent first.
  @override
  Future<List<BuyerIntent>> getActiveIntents(String buyerId) async {
    return _isar.buyerIntents
        .filter()
        .buyerIdEqualTo(buyerId)
        .statusEqualTo(BuyerIntentStatus.active)
        .sortByCreatedAtDesc()
        .findAll();
  }

  /// Get a single intent by its intentId.
  @override
  Future<BuyerIntent?> getIntentById(String intentId) async {
    return _isar.buyerIntents.filter().intentIdEqualTo(intentId).findFirst();
  }

  /// Update the cached match count and last matched timestamp.
  @override
  Future<void> updateMatchCount(
    String intentId,
    int count,
    DateTime lastMatchedAt,
  ) async {
    final intent =
        await _isar.buyerIntents.filter().intentIdEqualTo(intentId).findFirst();

    if (intent == null) return;

    await _isar.writeTxn(() async {
      intent.matchCount = count;
      intent.lastMatchedAt = lastMatchedAt;
      intent.updatedAt = DateTime.now().toUtc();
      await _isar.buyerIntents.put(intent);
    });
  }

  /// Mark an intent's match results as viewed (clears "new matches" badge).
  ///
  /// Snapshots the current [BuyerIntent.matchCount] into
  /// [BuyerIntent.lastSeenMatchCount] so the badge reflects only matches that
  /// appear *after* this view.
  @override
  Future<void> updateLastViewed(String intentId) async {
    final intent =
        await _isar.buyerIntents.filter().intentIdEqualTo(intentId).findFirst();

    if (intent == null) return;

    await _isar.writeTxn(() async {
      intent.lastViewedAt = DateTime.now().toUtc();
      intent.lastSeenMatchCount = intent.matchCount;
      intent.updatedAt = intent.lastViewedAt!;
      await _isar.buyerIntents.put(intent);
    });
  }

  /// Mark an intent as fulfilled (buyer placed an order).
  @override
  Future<void> fulfillIntent(String intentId) async {
    final intent =
        await _isar.buyerIntents.filter().intentIdEqualTo(intentId).findFirst();

    if (intent == null) return;

    await _isar.writeTxn(() async {
      intent.status = BuyerIntentStatus.fulfilled;
      intent.updatedAt = DateTime.now().toUtc();
      intent.version += 1;
      await _isar.buyerIntents.put(intent);
    });

    // A fulfilled intent should no longer trigger alerts — remove the server
    // copy (the local record is kept for the buyer's history). We deliberately
    // enqueue a `delete` rather than an `update status=fulfilled`: delete is
    // idempotent (a no-op if the create op hasn't synced yet), whereas an update
    // would 404 against a not-yet-created server row. The app has no intent-edit
    // path, so the server row is never needed again once fulfilled.
    // Local write above is authoritative; a sync-enqueue failure must not surface
    // as an operation error (matches createIntent). The sync layer reconciles later.
    try {
      await _enqueueIntent(
        'delete',
        intent.intentId,
        {'buyerId': intent.buyerId},
      );
    } on Object catch (e) {
      debugPrint(
        '[BuyerIntentRepository] intent fulfilled locally but sync enqueue '
        'failed: $e',
      );
    }
  }

  /// Delete an intent.
  @override
  Future<void> deleteIntent(String intentId) async {
    final intent =
        await _isar.buyerIntents.filter().intentIdEqualTo(intentId).findFirst();

    if (intent == null) return;

    final buyerId = intent.buyerId;
    await _isar.writeTxn(() async {
      await _isar.buyerIntents.delete(intent.id);
    });

    try {
      await _enqueueIntent('delete', intentId, {'buyerId': buyerId});
    } on Object catch (e) {
      debugPrint(
        '[BuyerIntentRepository] intent deleted locally but sync enqueue '
        'failed: $e',
      );
    }
  }
}
