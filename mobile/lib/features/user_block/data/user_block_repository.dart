import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'package:wereda_connect/core/models/sync_operation.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/core/sync/user_block_rules.dart';
import 'package:wereda_connect/features/user_block/domain/base_user_block_repository.dart';

/// The phone's side of [BaseUserBlockRepository]: the block or unblock is
/// queued and sent by the sync queue, so one made offline goes out later.
class UserBlockRepository extends BaseUserBlockRepository {
  UserBlockRepository({
    required SyncQueue syncQueue,
    super.api,
    super.preferences,
  }) : _syncQueue = syncQueue;

  final SyncQueue _syncQueue;

  static const _uuid = Uuid();

  @override
  Future<void> send({
    required String userId,
    required String otherUserId,
    required bool blocked,
  }) async {
    // A full queue throws: nothing was saved, and the screen says so.
    await _syncQueue.enqueue(
      userId: userId,
      entityType: userBlockEntityType,
      entityId: otherUserId,
      action: blocked ? 'create' : 'delete',
      data: jsonEncode(userBlockData()),
      operationId: _uuid.v4(),
    );
  }

  /// The user's `user_block` operations not sent yet: waiting, on their
  /// way, or failed and tried again. One the server took, or refused for
  /// good (its change was put back, [revertRefused]), is not among them.
  @override
  Future<List<({String otherUserId, bool blocked})>> unsentChanges(
    String userId,
  ) async {
    final operations = await _syncQueue.unrejectedOperationsFor(
      userBlockEntityType,
      entityIdPrefix: '',
      userId: userId,
    );
    return [
      for (final op in operations)
        if (op.status != SyncStatus.synced)
          (otherUserId: op.entityId, blocked: op.action != 'delete'),
    ];
  }
}
