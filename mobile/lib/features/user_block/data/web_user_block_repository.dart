import 'package:uuid/uuid.dart';

import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/sync/user_block_rules.dart';
import 'package:wereda_connect/features/user_block/domain/base_user_block_repository.dart';

/// The web side of [BaseUserBlockRepository]: web has no queue, so the
/// block or unblock goes straight to `/sync`.
class WebUserBlockRepository extends BaseUserBlockRepository {
  WebUserBlockRepository({required ApiClient api, super.preferences})
      : _sync = api,
        super(api: api);

  final ApiClient _sync;

  static const _uuid = Uuid();

  @override
  Future<void> send({
    required String userId,
    required String otherUserId,
    required bool blocked,
  }) async {
    final now = DateTime.now().toUtc();
    final action = blocked ? 'create' : 'delete';
    final response = await _sync.post<Map<String, dynamic>>(
      '/sync',
      data: {
        'syncBatchId': _uuid.v4(),
        'clientId': 'web',
        'operations': [
          {
            'operationId': _uuid.v4(),
            'idempotencyKey':
                '$userId:$userBlockEntityType:$otherUserId:$action:'
                    '${now.millisecondsSinceEpoch}',
            'entityType': userBlockEntityType,
            'entityId': otherUserId,
            'action': action,
            'timestamp': now.toIso8601String(),
            'data': userBlockData(otherUserId),
          },
        ],
      },
    );
    ensureSyncSucceeded(response);
  }
}
