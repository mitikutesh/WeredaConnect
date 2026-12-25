import 'dart:convert';

import 'package:uuid/uuid.dart';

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
      data: jsonEncode(userBlockData(otherUserId)),
      operationId: _uuid.v4(),
    );
  }
}
