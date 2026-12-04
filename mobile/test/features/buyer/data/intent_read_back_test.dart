import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/database/schemas/buyer_intent.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/buyer/data/intent_wire.dart';
import 'package:wereda_connect/features/buyer/data/repositories/buyer_intent_repository.dart';
import 'package:wereda_connect/features/buyer/data/repositories/web_buyer_intent_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

/// A `GET /intents` row (push-alerts-api.md 1.6.0).
Map<String, dynamic> _row(
  String intentId, {
  String cropType = 'teff',
  String createdAt = '2026-11-01T08:00:00.0000000Z',
}) =>
    {
      'intentId': intentId,
      'cropType': cropType,
      'quantityNeeded': 12.5,
      'maxPricePerKg': 95,
      'deliveryWoreda': 'Adama',
      'deliveryLatitude': 8.54,
      'deliveryLongitude': 39.27,
      'neededByDate': '2026-12-01T00:00:00.000Z',
      'status': 'active',
      'createdAt': createdAt,
      'updatedAt': createdAt,
      'version': 2,
    };

/// A body as the server sends it. [complete] is left out as a server before
/// 1.6.0 does.
Map<String, dynamic> _body(
  List<Map<String, dynamic>> rows, {
  bool? complete = true,
}) =>
    {
      'intents': rows,
      'count': rows.length,
      if (complete != null) 'complete': complete,
    };

/// SIM-56: My Requests reads the buyer's own requests back from the server.
/// FUP-305: a complete answer also drops the ones the server no longer holds.
void main() {
  group('IntentWire.parseList', () {
    test('reads every field and owns each row by the caller', () {
      final intents = IntentWire.parseList(
        _body([_row('i-1')]),
        buyerId: 'buyer-1',
      );

      expect(intents, hasLength(1));
      final intent = intents.single;
      expect(intent.intentId, 'i-1');
      expect(intent.buyerId, 'buyer-1');
      expect(intent.cropType, 'teff');
      expect(intent.quantityNeeded, 12.5);
      expect(intent.maxPricePerKg, 95);
      expect(intent.deliveryWoreda, 'Adama');
      expect(intent.neededByDate, DateTime.utc(2026, 12));
      expect(intent.status, BuyerIntentStatus.active);
      expect(intent.createdAt, DateTime.utc(2026, 11, 1, 8));
      expect(intent.version, 2);
      expect(intent.matchCount, 0);
      expect(intent.lastSeenMatchCount, 0);
      expect(intent.placeId, isNull);
      expect(intent.serverListed, isTrue);
    });

    test('skips a row without an id or a crop, and any other shape', () {
      expect(
        IntentWire.parseList(
          _body([
            _row('ok'),
            {..._row('no-crop'), 'cropType': ''},
            {..._row('x')}..remove('intentId'),
            {'not': 'a row'},
          ]),
          buyerId: 'b',
        ).map((i) => i.intentId),
        ['ok'],
      );
      expect(IntentWire.parseList(null, buyerId: 'b'), isEmpty);
      expect(IntentWire.parseList({'intents': 'x'}, buyerId: 'b'), isEmpty);
    });
  });

  group('IntentWire.isComplete (FUP-305)', () {
    test('only when the server says so and every row is readable', () {
      expect(IntentWire.isComplete(_body([_row('a')])), isTrue);
      expect(IntentWire.isComplete(_body([])), isTrue);
    });

    test('an older server, or one cut short by its page cap, is not', () {
      expect(
        IntentWire.isComplete(_body([_row('a')], complete: null)),
        isFalse,
      );
      expect(
        IntentWire.isComplete(_body([_row('a')], complete: false)),
        isFalse,
      );
      expect(
        IntentWire.isComplete({..._body([]), 'complete': 'true'}),
        isFalse,
      );
    });

    test('a row this app cannot read, or a body of another shape, is not', () {
      expect(
        IntentWire.isComplete(
          _body([
            _row('a'),
            {..._row('b'), 'cropType': ''},
          ]),
        ),
        isFalse,
      );
      expect(
        IntentWire.isComplete({..._body([]), 'intents': 'x'}),
        isFalse,
      );
      expect(IntentWire.isComplete(null), isFalse);
      expect(IntentWire.isComplete({'complete': true}), isFalse);
    });
  });

  group('BuyerIntentRepository.refreshFromServer (Isar)', () {
    late Isar isar;
    late Directory tempDir;
    late _MockApiClient api;
    late SyncQueue queue;
    late BuyerIntentRepository repo;

    setUpAll(() async {
      await Isar.initializeIsarCore(download: true);
    });

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('intent_read_back_');
      isar = await Isar.open(
        [BuyerIntentSchema, SyncOperationSchema],
        directory: tempDir.path,
        name: 'read_back_${DateTime.now().microsecondsSinceEpoch}',
      );
      api = _MockApiClient();
      queue = SyncQueue(isar);
      repo = BuyerIntentRepository(isar: isar, syncQueue: queue, api: api);
    });

    tearDown(() async {
      queue.dispose();
      await isar.close(deleteFromDisk: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    void serverHas(List<Map<String, dynamic>> rows, {bool? complete = true}) {
      when(() => api.get<Map<String, dynamic>>('/intents'))
          .thenAnswer((_) async => _body(rows, complete: complete));
    }

    Future<List<String>> activeIds([String buyerId = 'buyer-1']) async =>
        (await repo.getActiveIntents(buyerId)).map((i) => i.intentId).toList();

    /// A request a read-back brought to this phone.
    Future<void> restored(String intentId, {String buyerId = 'buyer-1'}) async {
      serverHas([_row(intentId)]);
      expect(await repo.refreshFromServer(buyerId), [intentId]);
    }

    /// A request created on this phone; its `create` waits in the queue.
    Future<String> createdHere() async => (await repo.createIntent(
          buyerId: 'buyer-1',
          cropType: 'maize',
          quantityNeeded: 3,
          maxPricePerKg: 50,
          deliveryWoreda: 'Meki',
        ))
            .intentId;

    Future<String> createOpOf(String intentId) async =>
        (await queue.operationsFor('buyer_intent', intentId))
            .singleWhere((op) => op.action == 'create')
            .operationId;

    test('an empty phone gets the server rows, newest first, active', () async {
      serverHas([
        _row('new', createdAt: '2026-11-05T08:00:00Z'),
        _row('old', createdAt: '2026-10-01T08:00:00Z'),
      ]);

      expect(await repo.refreshFromServer('buyer-1'), ['new', 'old']);

      final active = await repo.getActiveIntents('buyer-1');
      expect(active.map((i) => i.intentId), ['new', 'old']);
      expect(active.first.buyerId, 'buyer-1');
      expect(active.every((i) => i.serverListed), isTrue);
    });

    test('a row the phone has is never overwritten, only marked as listed',
        () async {
      final local = await createdHere();
      await repo.updateMatchCount(local, 4, DateTime.now().toUtc());
      expect((await repo.getIntentById(local))!.serverListed, isFalse);
      serverHas([_row(local, cropType: 'wheat')]);

      expect(await repo.refreshFromServer('buyer-1'), isEmpty);

      final kept = await repo.getIntentById(local);
      expect(kept!.cropType, 'maize');
      expect(kept.matchCount, 4);
      expect(kept.serverListed, isTrue);
    });

    test('a request with a change not yet accepted is not brought back',
        () async {
      await queue.enqueue(
        userId: 'buyer-1',
        entityType: 'buyer_intent',
        entityId: 'deleted',
        action: 'delete',
        data: '{"buyerId":"buyer-1"}',
        operationId: 'op-delete',
      );
      serverHas([_row('deleted'), _row('kept')]);

      expect(await repo.refreshFromServer('buyer-1'), ['kept']);
      expect(await activeIds(), ['kept']);
    });

    group('FUP-305: a request the server no longer holds', () {
      test('leaves the phone when a read-back had listed it', () async {
        await restored('gone');
        await restored('stays');
        serverHas([_row('stays')]);

        expect(await repo.refreshFromServer('buyer-1'), isEmpty);

        expect(await activeIds(), ['stays']);
        expect(await repo.getIntentById('gone'), isNull);
      });

      test('leaves the phone when the server accepted its create', () async {
        final mine = await createdHere();
        await queue.markAsSynced(await createOpOf(mine));
        serverHas([]);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), isEmpty);
      });

      test('stays when the server accepts its create while the read is out',
          () async {
        // The answer was read before the create landed, so it lacks it.
        final mine = await createdHere();
        final create = await createOpOf(mine);
        when(() => api.get<Map<String, dynamic>>('/intents'))
            .thenAnswer((_) async {
          await queue.markAsSynced(create);
          return _body([]);
        });

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), [mine]);
      });

      test('stays when a change of it is queued while the read is out',
          () async {
        await restored('a');
        when(() => api.get<Map<String, dynamic>>('/intents'))
            .thenAnswer((_) async {
          await queue.enqueue(
            userId: 'buyer-1',
            entityType: 'buyer_intent',
            entityId: 'a',
            action: 'update',
            data: '{"buyerId":"buyer-1"}',
            operationId: 'op-update',
          );
          return _body([]);
        });

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), ['a']);
      });

      test('stays while its create is still queued', () async {
        final mine = await createdHere();
        serverHas([]);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), [mine]);
      });

      test('stays when the server refused its create', () async {
        final mine = await createdHere();
        await queue.markAsRejected(await createOpOf(mine));
        serverHas([]);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), [mine]);
      });

      test('stays when its create was never queued', () async {
        await isar.writeTxn(() async {
          await isar.buyerIntents.put(
            BuyerIntent()
              ..intentId = 'only-here'
              ..buyerId = 'buyer-1'
              ..cropType = 'wheat'
              ..quantityNeeded = 1
              ..maxPricePerKg = 1
              ..deliveryWoreda = 'Adama'
              ..status = BuyerIntentStatus.active
              ..createdAt = DateTime.now().toUtc()
              ..updatedAt = DateTime.now().toUtc()
              ..version = 1,
          );
        });
        serverHas([]);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), ['only-here']);
      });

      test('stays while a buyer_intent operation of it is unsynced', () async {
        // The create reached the server and was listed, but its answer was
        // lost: it waits to be sent again, and will store the request again.
        final mine = await createdHere();
        serverHas([_row(mine)]);
        await repo.refreshFromServer('buyer-1');
        await queue.markAsFailed(await createOpOf(mine));
        serverHas([]);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), [mine]);
      });

      test('stays when the answer does not say it is complete (old server)',
          () async {
        await restored('a');
        serverHas([], complete: null);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), ['a']);
      });

      test('stays when the server says its page cap cut the answer short',
          () async {
        await restored('a');
        serverHas([], complete: false);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), ['a']);
      });

      test('stays when the answer holds a row this app cannot read', () async {
        await restored('a');
        serverHas([
          {..._row('b'), 'cropType': ''},
        ]);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), ['a']);
      });

      test('stays when the read fails, which throws and changes nothing',
          () async {
        await restored('a');
        when(() => api.get<Map<String, dynamic>>('/intents'))
            .thenThrow(Exception('offline'));

        await expectLater(repo.refreshFromServer('buyer-1'), throwsException);
        expect(await activeIds(), ['a']);
      });

      test("another buyer's requests on a shared phone are not touched",
          () async {
        await restored('theirs', buyerId: 'buyer-2');
        serverHas([]);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds('buyer-2'), ['theirs']);
      });

      test('a request fulfilled while the read is out keeps its record',
          () async {
        // Settled as removable before the read; the write reads it again
        // and leaves a request that is no longer active.
        await restored('a');
        when(() => api.get<Map<String, dynamic>>('/intents'))
            .thenAnswer((_) async {
          await repo.fulfillIntent('a');
          final delete = (await queue.operationsFor('buyer_intent', 'a'))
              .single
              .operationId;
          await queue.markAsSynced(delete);
          return _body([]);
        });

        await repo.refreshFromServer('buyer-1');

        final kept = await repo.getIntentById('a');
        expect(kept!.status, BuyerIntentStatus.fulfilled);
      });

      test('a request fulfilled on this phone keeps its local record',
          () async {
        await restored('done');
        await repo.fulfillIntent('done');
        final delete = (await queue.operationsFor('buyer_intent', 'done'))
            .single
            .operationId;
        await queue.markAsSynced(delete);
        serverHas([]);

        await repo.refreshFromServer('buyer-1');

        final kept = await repo.getIntentById('done');
        expect(kept!.status, BuyerIntentStatus.fulfilled);
      });
    });

    test('without an API client there is no request', () async {
      final offline = BuyerIntentRepository(isar: isar);
      expect(await offline.refreshFromServer('buyer-1'), isEmpty);
      verifyNever(() => api.get<Map<String, dynamic>>(any()));
    });
  });

  group('WebBuyerIntentRepository.refreshFromServer', () {
    late _MockApiClient api;
    late WebBuyerIntentRepository repo;

    setUp(() {
      api = _MockApiClient();
      when(
        () => api.post<dynamic>(any(), data: any<dynamic>(named: 'data')),
      ).thenAnswer((_) async => <String, dynamic>{});
      repo = WebBuyerIntentRepository(api: api);
    });

    void serverHas(List<Map<String, dynamic>> rows, {bool? complete = true}) {
      when(() => api.get<Map<String, dynamic>>('/intents'))
          .thenAnswer((_) async => _body(rows, complete: complete));
    }

    Future<List<String>> activeIds() async =>
        (await repo.getActiveIntents('buyer-1'))
            .map((i) => i.intentId)
            .toList();

    test('after a reload the list comes back from the server', () async {
      serverHas([_row('a'), _row('b', createdAt: '2026-11-09T08:00:00Z')]);

      expect(await repo.getActiveIntents('buyer-1'), isEmpty);
      expect(await repo.refreshFromServer('buyer-1'), ['a', 'b']);

      expect(await activeIds(), ['b', 'a']);
    });

    test('a request deleted or fulfilled in this session does not come back',
        () async {
      serverHas([_row('a'), _row('b'), _row('c')]);
      await repo.refreshFromServer('buyer-1');

      await repo.deleteIntent('a');
      await repo.fulfillIntent('b');
      expect(await repo.refreshFromServer('buyer-1'), isEmpty);

      expect(await activeIds(), ['c']);
    });

    test('a request created in this session is kept as it is', () async {
      final mine = await repo.createIntent(
        buyerId: 'buyer-1',
        cropType: 'maize',
        quantityNeeded: 2,
        maxPricePerKg: 40,
        deliveryWoreda: 'Meki',
      );
      serverHas([_row(mine.intentId, cropType: 'wheat')]);

      expect(await repo.refreshFromServer('buyer-1'), isEmpty);
      final kept = await repo.getIntentById(mine.intentId);
      expect(kept!.cropType, 'maize');
      expect(kept.serverListed, isTrue);
    });

    group('FUP-305: a request the server no longer holds', () {
      test('leaves the session when a read-back had listed it', () async {
        serverHas([_row('gone'), _row('stays')]);
        await repo.refreshFromServer('buyer-1');
        serverHas([_row('stays')]);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), ['stays']);
      });

      test('stays when it was created in this session and never listed',
          () async {
        final mine = await repo.createIntent(
          buyerId: 'buyer-1',
          cropType: 'maize',
          quantityNeeded: 2,
          maxPricePerKg: 40,
          deliveryWoreda: 'Meki',
        );
        serverHas([]);

        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), [mine.intentId]);
      });

      test('stays when the answer is not complete', () async {
        serverHas([_row('a')]);
        await repo.refreshFromServer('buyer-1');

        serverHas([], complete: null);
        await repo.refreshFromServer('buyer-1');
        serverHas([], complete: false);
        await repo.refreshFromServer('buyer-1');

        expect(await activeIds(), ['a']);
      });

      test('stays when the read fails', () async {
        serverHas([_row('a')]);
        await repo.refreshFromServer('buyer-1');
        when(() => api.get<Map<String, dynamic>>('/intents'))
            .thenThrow(Exception('offline'));

        await expectLater(repo.refreshFromServer('buyer-1'), throwsException);
        expect(await activeIds(), ['a']);
      });
    });
  });
}
