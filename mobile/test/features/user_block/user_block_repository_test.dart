import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/user_block/data/user_block_repository.dart';
import 'package:wereda_connect/features/user_block/data/web_user_block_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

/// WC-281, `specs/contracts/lite-mode.md` section 5: the `user_block` sync
/// entity. The phone queues it, web posts it, both remember the list.
void main() {
  late _MockApiClient api;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = _MockApiClient();
  });

  group('phone', () {
    late Isar isar;
    late Directory tempDir;
    late SyncQueue queue;
    late UserBlockRepository repo;

    setUpAll(() async {
      await Isar.initializeIsarCore(download: true);
    });

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('user_block_test_');
      isar = await Isar.open(
        [SyncOperationSchema],
        directory: tempDir.path,
        name: 'user_block_${DateTime.now().microsecondsSinceEpoch}',
      );
      queue = SyncQueue(isar);
      repo = UserBlockRepository(syncQueue: queue, api: api);
    });

    tearDown(() async {
      queue.dispose();
      await isar.close(deleteFromDisk: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('a block is queued as a user_block create and remembered', () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );

      final op = (await isar.syncOperations.where().findAll()).single;
      expect(op.entityType, 'user_block');
      expect(op.entityId, 'buyer-9');
      expect(op.action, 'create');
      expect(op.idempotencyKey, startsWith('farmer-1:user_block:buyer-9:'));
      expect(jsonDecode(op.data), isEmpty);
      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isTrue,
      );
      expect(
        await repo.isBlocked(userId: 'farmer-2', otherUserId: 'buyer-9'),
        isFalse,
      );
      verifyZeroInteractions(api);
    });

    test('an unblock is queued as a delete and forgotten', () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: false,
      );

      final ops = await isar.syncOperations.where().findAll();
      expect([for (final op in ops) op.action], ['create', 'delete']);
      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isFalse,
      );
    });

    test('a refused block or unblock puts the list back', () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      await repo.revertRefused(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isFalse,
      );

      // A refused unblock: the user is still blocked.
      await repo.revertRefused(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: false,
      );
      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isTrue,
      );
    });

    Map<String, dynamic> serverList(List<String> ids) =>
        {'userId': 'farmer-1', 'blockedUserIds': ids};

    Future<void> markAll(Future<void> Function(String operationId) mark) async {
      for (final op in await isar.syncOperations.where().findAll()) {
        await mark(op.operationId);
      }
    }

    test('a block queued offline survives a refresh', () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      // The server has not seen it yet.
      when(() => api.get<Map<String, dynamic>>('/user/profile'))
          .thenAnswer((_) async => serverList(['buyer-3']));

      await repo.refresh('farmer-1');

      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isTrue,
      );
      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-3'),
        isTrue,
      );
    });

    test('an unblock queued offline survives a refresh', () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      await markAll(queue.markAsSynced);
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: false,
      );
      // The server still lists the user: the unblock has not gone out.
      when(() => api.get<Map<String, dynamic>>('/user/profile'))
          .thenAnswer((_) async => serverList(['buyer-9']));

      await repo.refresh('farmer-1');

      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isFalse,
      );
    });

    test('a block then an unblock, both waiting: the last one stands',
        () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: false,
      );
      when(() => api.get<Map<String, dynamic>>('/user/profile'))
          .thenAnswer((_) async => serverList([]));

      await repo.refresh('farmer-1');

      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isFalse,
      );
    });

    test('a block the server refused for good is not applied again', () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      await markAll(queue.markAsRejected);
      when(() => api.get<Map<String, dynamic>>('/user/profile'))
          .thenAnswer((_) async => serverList([]));

      await repo.refresh('farmer-1');

      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isFalse,
      );
    });

    test("another user's queued block on the same phone is not applied",
        () async {
      await repo.setBlocked(
        userId: 'farmer-2',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      when(() => api.get<Map<String, dynamic>>('/user/profile'))
          .thenAnswer((_) async => serverList([]));

      await repo.refresh('farmer-1');

      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isFalse,
      );
    });

    test('the server list replaces what the phone holds', () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      // That block reached the server, which has since dropped it.
      await markAll(queue.markAsSynced);
      when(() => api.get<Map<String, dynamic>>('/user/profile')).thenAnswer(
        (_) async => {
          'userId': 'farmer-1',
          'blockedUserIds': ['buyer-3'],
        },
      );

      await repo.refresh('farmer-1');

      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-3'),
        isTrue,
      );
      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isFalse,
      );
    });

    test('offline, or a profile without the list, keeps the phone list',
        () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );
      when(() => api.get<Map<String, dynamic>>('/user/profile'))
          .thenAnswer((_) async => throw const NetworkException());
      await repo.refresh('farmer-1');
      when(() => api.get<Map<String, dynamic>>('/user/profile'))
          .thenAnswer((_) async => {'userId': 'farmer-1'});
      await repo.refresh('farmer-1');

      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isTrue,
      );
    });

    test('signing out forgets the list', () async {
      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );

      await repo.forgetUser('farmer-1');

      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isFalse,
      );
    });
  });

  group('web', () {
    late WebUserBlockRepository repo;

    setUp(() => repo = WebUserBlockRepository(api: api));

    void syncAnswers(Map<String, dynamic> result) {
      when(
        () => api.post<Map<String, dynamic>>(
          '/sync',
          data: any<dynamic>(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => {
          'results': [result],
        },
      );
    }

    Map<String, dynamic> sentOperation() {
      final body = verify(
        () => api.post<Map<String, dynamic>>(
          '/sync',
          data: captureAny<dynamic>(named: 'data'),
        ),
      ).captured.single as Map<String, dynamic>;
      return (body['operations'] as List).single as Map<String, dynamic>;
    }

    test('a block goes straight to /sync and is remembered', () async {
      syncAnswers({'status': 'success'});

      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: true,
      );

      final op = sentOperation();
      expect(op['entityType'], 'user_block');
      expect(op['entityId'], 'buyer-9');
      expect(op['action'], 'create');
      expect(op['data'], isEmpty);
      expect(
        op['idempotencyKey'],
        startsWith('farmer-1:user_block:buyer-9:create:'),
      );
      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isTrue,
      );
    });

    test('an unblock is a delete', () async {
      syncAnswers({'status': 'success'});

      await repo.setBlocked(
        userId: 'farmer-1',
        otherUserId: 'buyer-9',
        blocked: false,
      );

      expect(sentOperation()['action'], 'delete');
    });

    test('a refused block throws and is not remembered', () async {
      syncAnswers({
        'status': 'error',
        'error': 'SYNC_VALIDATION: block limit reached',
      });

      await expectLater(
        repo.setBlocked(
          userId: 'farmer-1',
          otherUserId: 'buyer-9',
          blocked: true,
        ),
        throwsA(isA<SyncRejectedException>()),
      );
      expect(
        await repo.isBlocked(userId: 'farmer-1', otherUserId: 'buyer-9'),
        isFalse,
      );
    });
  });
}
