import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:isar/isar.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/delivery.dart';
import 'package:wereda_connect/core/database/schemas/order.dart';
import 'package:wereda_connect/core/database/schemas/rating.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/core/sync/connectivity_monitor.dart';
import 'package:wereda_connect/core/sync/isar_marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_executor.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';

import '../../helpers/wait_for.dart';

class _MockApiClient extends Mock implements ApiClient {}

class _FakeConnectivitySource implements ConnectivitySource {
  // Closed in tearDown.
  // ignore: close_sinks
  final controller = StreamController<List<ConnectivityResult>>.broadcast();

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      controller.stream;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      [ConnectivityResult.wifi];
}

/// ESC-12: permanent rejections stop retrying, undo the local change once per
/// entity, tell the UI why, and never leave the queue stuck.
void main() {
  late Isar isar;
  late Directory tempDir;
  late SyncQueue syncQueue;
  late _FakeConnectivitySource source;
  late Dio dio;
  late DioAdapter adapter;
  late ConnectivityMonitor monitor;
  late SecurityEvents events;
  late List<SecurityEvent> emitted;
  late StreamSubscription<SecurityEvent> sub;
  late List<(SyncOperation, String)> reverts;
  late List<(SyncOperation, String)> kycCalls;
  late SyncExecutor executor;
  late int syncPosts;
  late List<List<String>> sentOperationIds;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  SyncExecutor buildExecutor({
    required SecurityEvents securityEvents,
    PermanentRejectionHandler? onPermanentRejection,
    RefusalRecovery? recoverRefused,
    RatingDeliveryCheck? ratingAwaitsDelivery,
  }) =>
      SyncExecutor(
        syncQueue: syncQueue,
        connectivityMonitor: monitor,
        dio: dio,
        clientId: 'test-device',
        securityEvents: securityEvents,
        onKycRequired: (op, message) async => kycCalls.add((op, message)),
        onPermanentRejection: onPermanentRejection ??
            (op, message) async => reverts.add((op, message)),
        recoverRefused: recoverRefused,
        ratingAwaitsDelivery: ratingAwaitsDelivery,
      );

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('sync_rejection_test_');
    isar = await Isar.open(
      [SyncOperationSchema, OrderSchema, DeliverySchema, RatingSchema],
      directory: tempDir.path,
      name: 'sync_rejection_${DateTime.now().microsecondsSinceEpoch}',
    );
    syncQueue = SyncQueue(isar);
    source = _FakeConnectivitySource();
    dio = Dio(BaseOptions(baseUrl: 'https://api.test.com'));
    adapter = DioAdapter(dio: dio);
    syncPosts = 0;
    sentOperationIds = [];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/sync') {
            syncPosts++;
            final body = options.data as Map<String, dynamic>;
            sentOperationIds.add([
              for (final op in body['operations'] as List)
                (op as Map<String, dynamic>)['operationId'] as String,
            ]);
          }
          handler.next(options);
        },
      ),
    );
    monitor = ConnectivityMonitor(source: source, dio: dio);
    events = SecurityEvents.forTesting();
    emitted = [];
    sub = events.events.listen(emitted.add);
    reverts = [];
    kycCalls = [];
    executor = buildExecutor(securityEvents: events);
  });

  tearDown(() async {
    await sub.cancel();
    executor.dispose();
    monitor.dispose();
    await source.controller.close();
    await isar.close(deleteFromDisk: true);
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<void> enqueue(
    String operationId, {
    String entityType = 'order',
    String entityId = 'order-1',
    String action = 'update',
    String data = '{"status":"accepted","version":2}',
  }) {
    return syncQueue.enqueue(
      userId: 'farmer-1',
      entityType: entityType,
      entityId: entityId,
      // Ops for one entity use distinct actions: the idempotency key has
      // millisecond resolution.
      action: action,
      data: data,
      operationId: operationId,
    );
  }

  void replyWith(List<Map<String, dynamic>> results) {
    adapter.onPost(
      '/sync',
      (server) => server.reply(200, {'syncBatchId': 'b', 'results': results}),
      data: Matchers.any,
    );
  }

  Map<String, dynamic> error(String operationId, String message) =>
      {'operationId': operationId, 'status': 'error', 'message': message};

  List<SyncOperationRejected> rejections() =>
      emitted.whereType<SyncOperationRejected>().toList();

  Future<bool> isRejected(String operationId) async =>
      SyncQueue.isRejected((await syncQueue.getOperation(operationId))!);

  group('every ORDER_* code but KYC is permanent and reverted', () {
    for (final code in [
      'ORDER_VALIDATION',
      'ORDER_UNAUTHORIZED',
      'ORDER_DEADLINE_PASSED',
      'ORDER_CANCEL_NOT_ALLOWED',
      'ORDER_ACTION_NOT_ALLOWED',
      'ORDER_TRIP_NOT_ELIGIBLE',
      'ORDER_TRANSPORT_ATTEMPTS_EXCEEDED',
      'ORDER_PAYMENT_TOTAL_OUT_OF_RANGE', // FUP-22
    ]) {
      test(code, () async {
        final message = '$code: refused';
        await enqueue('op-1');
        replyWith([error('op-1', message)]);

        final result = await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(result.failed, 1);
        expect(result.operationErrors['op-1'], message);
        final op = await syncQueue.getOperation('op-1');
        expect(op!.status, SyncStatus.failed);
        expect(op.retryCount, greaterThan(SyncQueue.maxRetries));
        // A reconnect never resends it.
        expect(await syncQueue.retryFailed(), 0);
        expect(await syncQueue.getFailedCount(), 0);

        expect(reverts, hasLength(1));
        expect(reverts.single.$1.operationId, 'op-1');
        expect(reverts.single.$2, message);
        final event = rejections().single;
        expect(event.entityType, 'order');
        expect(event.entityId, 'order-1');
        expect(event.action, 'update');
        expect(event.message, message);
        expect(kycCalls, isEmpty);
      });
    }
  });

  group('transient failures keep retrying', () {
    for (final message in ['Validation failed', 'Order not found.']) {
      test('unprefixed "$message"', () async {
        await enqueue('op-1');
        replyWith([error('op-1', message)]);

        await executor.executeBatch();

        final op = await syncQueue.getOperation('op-1');
        expect(op!.status, SyncStatus.pending);
        expect(op.retryCount, 1);
        expect(reverts, isEmpty);
        await Future<void>.delayed(Duration.zero);
        expect(rejections(), isEmpty);
      });
    }

    test('HTTP 500 burns a retry, nothing is reverted', () async {
      await enqueue('op-1');
      adapter.onPost(
        '/sync',
        (server) => server.reply(500, {'error': 'boom'}),
        data: Matchers.any,
      );

      await executor.executeBatch();

      final op = await syncQueue.getOperation('op-1');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 1);
      expect(reverts, isEmpty);
    });

    test('a network error burns no retry, nothing is reverted', () async {
      await enqueue('op-1');
      adapter.onPost(
        '/sync',
        (server) => server.throws(
          0,
          DioException(
            requestOptions: RequestOptions(path: '/sync'),
            type: DioExceptionType.connectionError,
          ),
        ),
        data: Matchers.any,
      );

      await executor.executeBatch();

      final op = await syncQueue.getOperation('op-1');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 0);
      expect(reverts, isEmpty);
    });
  });

  // ESC-08: a cancel after pickup is refused for good, including the legacy
  // `delete` an older app version left in the queue; the local cancel is
  // undone and explained. Other DELIVERY_* refusals keep retrying.
  group('a delivery cancel refused after pickup is permanent and reverted', () {
    const message = 'DELIVERY_CANCEL_NOT_ALLOWED: A delivery can be cancelled '
        'only before pickup (status: pickedUp).';
    for (final (action, data) in [
      ('update', '{"status":"cancelled","version":1}'),
      (
        'delete',
        '{"deliveryId":"del-1","status":"cancelled",'
            '"updatedAt":"2026-10-09T08:00:00Z","version":1}',
      ),
    ]) {
      test(action, () async {
        await enqueue(
          'op-1',
          entityType: 'delivery',
          entityId: 'del-1',
          action: action,
          data: data,
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts, hasLength(1));
        expect(reverts.single.$1.entityType, 'delivery');
        expect(reverts.single.$2, message);
        // FUP-25: put back and explained, so it leaves the failed count.
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        final event = rejections().single;
        expect(event.entityType, 'delivery');
        expect(event.entityId, 'del-1');
        expect(event.message, message);
      });
    }

    // FUP-110: a non-participant's cancel can never pass, so it is not
    // resent; the honest app never sends it, so there is nothing to undo.
    test('DELIVERY_UNAUTHORIZED is permanent, not reverted, still counted',
        () async {
      await enqueue(
        'op-1',
        entityType: 'delivery',
        entityId: 'del-1',
        data: '{"status":"cancelled","version":1}',
      );
      replyWith([
        error('op-1', 'DELIVERY_UNAUTHORIZED: Only participants can cancel.'),
      ]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      expect(await syncQueue.retryFailed(), 0);
      expect(reverts, isEmpty);
      expect((await syncQueue.getOperation('op-1'))!.reverted, isFalse);
      expect(await syncQueue.getFailedCount(), 1);
    });
  });

  // T-1: a typed code the server refused is never sent again (a retry would
  // only spend more of the five tries); the local pickup is undone and
  // explained.
  group('a refused typed handoff code is permanent and reverted', () {
    for (final message in [
      'DELIVERY_CODE_MISMATCH: The typed code does not match this delivery.',
      'DELIVERY_CODE_LOCKED: Too many wrong codes for this delivery. Scan the '
          'QR code, or ask the farmer for a new code.',
      'DELIVERY_CODE_LOCKED_DROPOFF: Too many wrong codes for this drop-off. '
          "Scan the trucker's drop-off QR, or contact support.",
      'DELIVERY_CODE_GPS_REQUIRED: Location is required to confirm a paid '
          'delivery with a typed code.',
    ]) {
      test(message.split(':').first, () async {
        await enqueue(
          'op-1',
          entityType: 'delivery',
          entityId: 'del-1',
          data: '{"status":"pickedUp","scannedQrCode":"757555978","version":1}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts, hasLength(1));
        expect(reverts.single.$1.entityType, 'delivery');
        expect(await syncQueue.getFailedCount(), 0);
        expect(rejections().single.message, message);
      });
    }
  });

  // FUP-128: a change sent at the cancelled version (one queued behind the
  // change that lost the race and got the conflict) is refused the same way
  // every time, so it is never resent and the delivery goes back to the
  // server's view. The same for a trip that is over.
  group('a change to a cancelled delivery is permanent and reverted', () {
    for (final (who, data) in [
      ('trucker pickup', '{"status":"pickedUp","version":3}'),
      ('buyer confirmation', '{"status":"delivered","version":3}'),
      ('farmer dispute', '{"status":"disputed","version":3}'),
    ]) {
      test(who, () async {
        const message =
            'DELIVERY_ALREADY_CANCELLED: Cannot update a cancelled delivery.';
        await enqueue(
          'op-1',
          entityType: 'delivery',
          entityId: 'del-1',
          data: data,
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts.single.$1.operationId, 'op-1');
        expect(reverts.single.$2, message);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        expect(rejections().single.message, message);
        // A reconnect sends nothing.
        await executor.syncNow();
        expect(syncPosts, 1);
      });
    }
  });

  group('a change to a trip that is over is permanent and reverted', () {
    for (final (action, data, message) in [
      (
        'update',
        '{"status":"inTransit","version":4}',
        'TRIP_TERMINAL_STATE: Cannot update a terminal-state trip.',
      ),
      (
        'update',
        '{"capacity":90,"version":4}',
        'TRIP_ALREADY_CANCELLED: Cannot update a deleted trip.',
      ),
      (
        'delete',
        '{"tripId":"trip-1","version":4}',
        'TRIP_TERMINAL_STATE: Cannot delete a terminal-state trip.',
      ),
    ]) {
      test('$action: ${message.split(':').first}', () async {
        await enqueue(
          'op-1',
          entityType: 'trip',
          entityId: 'trip-1',
          action: action,
          data: data,
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts.single.$1.entityType, 'trip');
        expect(reverts.single.$2, message);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        expect(rejections().single.message, message);
        await executor.syncNow();
        expect(syncPosts, 1);
      });
    }
  });

  // ESC-34, FUP-147 (sync-protocol.md 1.55.0): a pickup scan that reaches an
  // order whose pickup was already judged is refused ORDER_DEADLINE_PASSED on
  // a delivery operation. Like every ORDER_* refusal it is permanent: never
  // resent, the local pickup goes back to the server's view (the handler gets
  // the delivery operation), its waiting photo is rejected with it, and the
  // user is told why.
  group('a pickup refused after the pickup judgement', () {
    for (final (status, message) in [
      (
        'pickedUp',
        'ORDER_DEADLINE_PASSED: The pickup of this order was already judged, '
            'so the scan was not applied. It was sent to support to review.',
      ),
      (
        'delivered',
        'ORDER_DEADLINE_PASSED: The pickup of this order was already judged, '
            'so the scan was not applied. Contact support if the crops '
            'changed hands.',
      ),
    ]) {
      test('$status is permanent and reverted', () async {
        await enqueue(
          'op-1',
          entityType: 'delivery',
          entityId: 'del-1',
          data: '{"status":"$status","scannedQrNonce":"n","version":1}',
        );
        await enqueue(
          'op-photo',
          entityType: 'delivery_photo',
          entityId: status == 'pickedUp' ? 'del-1#pickup' : 'del-1#dropoff',
          data: '{"photoRef":"uploads/photos/del-1/pickup-1.webp"}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await isRejected('op-photo'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts.single.$1.operationId, 'op-1');
        expect(reverts.single.$1.entityType, 'delivery');
        expect(reverts.single.$2, message);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        expect(rejections().single.message, message);
        // A reconnect sends nothing.
        await executor.syncNow();
        expect(syncPosts, 1);
      });
    }
  });

  // FUP-138: a handoff without the farmer's QR nonce gets the same answer
  // every time (the op carries none, or the farmer's never reached the
  // server in 14 days), so it is never resent; the local pickup or delivery
  // goes back to the server's view and leaves the failed count.
  group('a handoff refused without the QR nonce is permanent and reverted', () {
    for (final (status, message) in [
      (
        'pickedUp',
        'DELIVERY_NONCE_MISSING: QR nonce verification required for this '
            'transition.',
      ),
      (
        'pickedUp',
        "DELIVERY_NONCE_MISSING: The farmer's QR code never reached the "
            'server for this pickup. Contact support.',
      ),
      (
        'delivered',
        'DELIVERY_NONCE_MISSING: QR verification could not be completed for '
            'this payment. Contact support.',
      ),
    ]) {
      test('$status: ${message.substring(24, 60)}', () async {
        await enqueue(
          'op-1',
          entityType: 'delivery',
          entityId: 'del-1',
          data: '{"status":"$status","version":1}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts.single.$1.operationId, 'op-1');
        expect(reverts.single.$2, message);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        expect(rejections().single.message, message);
        // A reconnect sends nothing.
        await executor.syncNow();
        expect(syncPosts, 1);
      });
    }

    test('DELIVERY_NONCE_MISMATCH still retries (a new QR may sync)', () async {
      await enqueue(
        'op-1',
        entityType: 'delivery',
        entityId: 'del-1',
        data: '{"status":"pickedUp","scannedQrNonce":"n","version":1}',
      );
      replyWith([
        error(
          'op-1',
          'DELIVERY_NONCE_MISMATCH: Scanned QR nonce does not match '
              "generator's nonce.",
        ),
      ]);

      await executor.executeBatch();

      final op = await syncQueue.getOperation('op-1');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 1);
      expect(reverts, isEmpty);
    });
  });

  // FUP-439 (sync-protocol.md 1.62.0): a pickup or delivery confirm refused
  // for its GPS gets the same answer every time, so it is never resent (it
  // was retried three times and again on every reconnect); the local pickup
  // or delivery goes back to the server's view, its waiting photo goes with
  // it, it leaves the failed count, and the user is told why. A server
  // without the reason token (before FUP-439) is handled the same way.
  group('a handoff refused for its GPS is permanent and reverted', () {
    for (final (who, status, photo, message) in [
      (
        'trucker pickup',
        'pickedUp',
        'del-1#pickup',
        'DELIVERY_GPS_PROXIMITY: pickup_far: Pickup GPS is 11.1km from '
            'listing location (max 5km).',
      ),
      (
        'self-pickup without a fix',
        'delivered',
        'del-1#dropoff',
        'DELIVERY_GPS_PROXIMITY: self_pickup_no_fix: Location is required to '
            'confirm self-pickup at the farm.',
      ),
      (
        'self-pickup on a listing without a point',
        'delivered',
        'del-1#dropoff',
        'DELIVERY_GPS_PROXIMITY: self_pickup_no_farm_point: This listing has '
            'no registered location, so self-pickup cannot be verified.',
      ),
      (
        'self-pickup far from the farm',
        'delivered',
        'del-1#dropoff',
        'DELIVERY_GPS_PROXIMITY: self_pickup_far: You are 11.1km from the '
            'farm location (max 5km).',
      ),
      (
        'drop-off far from both points',
        'delivered',
        'del-1#dropoff',
        'DELIVERY_GPS_PROXIMITY: dropoff_far: Dropoff GPS is 16.2km from the '
            'drop-off point (max 5km).',
      ),
      (
        'a server without the reason',
        'pickedUp',
        'del-1#pickup',
        'DELIVERY_GPS_PROXIMITY: Pickup GPS is 11.1km from listing location '
            '(max 5km).',
      ),
    ]) {
      test(who, () async {
        await enqueue(
          'op-1',
          entityType: 'delivery',
          entityId: 'del-1',
          data: '{"status":"$status","scannedQrNonce":"n","version":1}',
        );
        await enqueue(
          'op-photo',
          entityType: 'delivery_photo',
          entityId: photo,
          data: '{"photoRef":"uploads/photos/del-1/handoff-1.webp"}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await isRejected('op-photo'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts.single.$1.operationId, 'op-1');
        expect(reverts.single.$1.entityType, 'delivery');
        expect(reverts.single.$2, message);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        expect(rejections().single.message, message);
        // A reconnect sends nothing.
        await executor.syncNow();
        expect(syncPosts, 1);
      });
    }
  });

  // The trucker's phone queues its drop-off code behind every pickup
  // (ESC-35). The server holds it back (`deferred`) while the delivery is
  // pending, so it would wait, and the revert skips a delivery with an
  // upload on its way: a pickup refused by a code that undoes it rejects the
  // registration first, and the revert flags both (FUP-439).
  group('the drop-off code queued behind a refused pickup', () {
    Future<void> enqueueHandoff(String data) async {
      await enqueue(
        'op-1',
        entityType: 'delivery',
        entityId: 'del-1',
        data: data,
      );
      await enqueue(
        'op-dropoff-code',
        entityType: 'delivery',
        entityId: 'del-1',
        action: 'update-dropoff',
        data: '{"dropoffQrNonce":"d.abc","version":2}',
      );
    }

    void replyWithRegistrationHeldBack(Map<String, dynamic> handoffAnswer) {
      replyWith([
        handoffAnswer,
        {
          'operationId': 'op-dropoff-code',
          'status': 'deferred',
          'message': 'DELIVERY_NONCE_PENDING: Waiting for the pickup to sync. '
              'Will retry automatically.',
        },
      ]);
    }

    const pickup = '{"status":"pickedUp","scannedQrNonce":"n","version":1}';

    for (final message in [
      'DELIVERY_GPS_PROXIMITY: pickup_far: Pickup GPS is 11.1km from '
          'listing location (max 5km).',
      'DELIVERY_CODE_MISMATCH: The typed code does not match this delivery.',
      "DELIVERY_NONCE_MISSING: The farmer's QR code never reached the server "
          'for this pickup. Contact support.',
    ]) {
      test('is rejected before the revert: ${message.split(':').first}',
          () async {
        final waitingAtRevert = <int>[];
        executor.dispose();
        executor = buildExecutor(
          securityEvents: events,
          onPermanentRejection: (op, message) async {
            waitingAtRevert.add(
              (await syncQueue.waitingOperationsFor('delivery', 'del-1'))
                  .length,
            );
            reverts.add((op, message));
          },
        );
        await enqueueHandoff(pickup);
        replyWithRegistrationHeldBack(error('op-1', message));

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-dropoff-code'), isTrue);
        expect(waitingAtRevert, [0]);
        expect(reverts.single.$1.operationId, 'op-1');
        // Flagged with the pickup: neither counts as "Sync failed".
        expect(
          (await syncQueue.getOperation('op-dropoff-code'))!.reverted,
          isTrue,
        );
        expect(await syncQueue.getFailedCount(), 0);
        // One announcement for the delivery.
        expect(rejections(), hasLength(1));
        await executor.syncNow();
        expect(syncPosts, 1);
      });
    }

    // Nothing is reverted, so nothing would flag a rejected registration:
    // the user would see a "Sync failed" operation they never made.
    test('a permanent refusal that undoes nothing leaves it waiting', () async {
      await enqueueHandoff(pickup);
      replyWithRegistrationHeldBack(
        error(
          'op-1',
          'DELIVERY_UNAUTHORIZED: Only the trucker can mark as pickedUp.',
        ),
      );

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      expect(reverts, isEmpty);
      final registration = await syncQueue.getOperation('op-dropoff-code');
      expect(SyncQueue.isRejected(registration!), isFalse);
      expect(registration.status, SyncStatus.pending);
      // Only the refused pickup counts, as before.
      expect(await syncQueue.getFailedCount(), 1);
    });

    test('a transient pickup failure keeps it', () async {
      await enqueueHandoff(pickup);
      replyWithRegistrationHeldBack(error('op-1', 'Internal server error.'));

      await executor.executeBatch();

      final refused = await syncQueue.getOperation('op-1');
      expect(SyncQueue.isRejected(refused!), isFalse);
      expect(refused.retryCount, 1);
      final registration = await syncQueue.getOperation('op-dropoff-code');
      expect(SyncQueue.isRejected(registration!), isFalse);
      expect(registration.status, SyncStatus.pending);
      expect(reverts, isEmpty);
    });

    test('a refused delivery confirm leaves it waiting', () async {
      await enqueueHandoff(
        '{"status":"delivered","scannedQrNonce":"n","version":2}',
      );
      replyWithRegistrationHeldBack(
        error(
          'op-1',
          'DELIVERY_GPS_PROXIMITY: dropoff_far: Dropoff GPS is 16.2km from '
              'the drop-off point (max 5km).',
        ),
      );

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      final registration = await syncQueue.getOperation('op-dropoff-code');
      expect(SyncQueue.isRejected(registration!), isFalse);
      expect(registration.status, SyncStatus.pending);
    });
  });

  // FUP-456: the trucker's "Mark in transit" queued offline behind a pickup
  // is sent at the pickup's version plus one. While the server holds the
  // delivery `pending` it answers `DELIVERY_INVALID_TRANSITION`, which
  // retries, and the revert skips a delivery with an upload on its way, so
  // the phone stayed in transit. A pickup refused by a code that undoes it
  // now rejects the same user's status changes queued after it, before the
  // revert, which flags them with the pickup.
  group('status changes queued behind a refused pickup', () {
    const pickup = '{"status":"pickedUp","scannedQrNonce":"n","version":1}';
    const gpsRefusal = 'DELIVERY_GPS_PROXIMITY: pickup_far: Pickup GPS is '
        '11.1km from listing location (max 5km).';
    const invalidTransition = 'DELIVERY_INVALID_TRANSITION: Cannot transition '
        "from 'pending' to 'inTransit'.";

    // Ops of one user for one entity use distinct actions: the idempotency
    // key has millisecond resolution.
    Future<void> enqueueAs(
      String userId,
      String operationId, {
      required String action,
      required String data,
      String entityId = 'del-1',
    }) =>
        syncQueue.enqueue(
          userId: userId,
          entityType: 'delivery',
          entityId: entityId,
          action: action,
          data: data,
          operationId: operationId,
        );

    Future<void> enqueuePickup() =>
        enqueueAs('trucker-1', 'op-1', action: 'update', data: pickup);

    Future<void> enqueueInTransit({String entityId = 'del-1'}) => enqueueAs(
          'trucker-1',
          'op-transit',
          action: 'update-transit',
          data: '{"status":"inTransit","version":2}',
          entityId: entityId,
        );

    Map<String, dynamic> transient(String operationId) =>
        error(operationId, 'Internal server error.');

    for (final message in [
      gpsRefusal,
      'DELIVERY_CODE_MISMATCH: The typed code does not match this delivery.',
      "DELIVERY_NONCE_MISSING: The farmer's QR code never reached the server "
          'for this pickup. Contact support.',
    ]) {
      test(
          'the in-transit mark is rejected before the revert: '
          '${message.split(':').first}', () async {
        final waitingAtRevert = <int>[];
        executor.dispose();
        executor = buildExecutor(
          securityEvents: events,
          onPermanentRejection: (op, message) async {
            waitingAtRevert.add(
              (await syncQueue.waitingOperationsFor('delivery', 'del-1'))
                  .length,
            );
            reverts.add((op, message));
          },
        );
        // The phone's queue: the pickup, the drop-off code the scan screen
        // queues behind it (ESC-35), then the trucker's "Mark in transit".
        await enqueuePickup();
        await enqueueAs(
          'trucker-1',
          'op-dropoff-code',
          action: 'update-dropoff',
          data: '{"dropoffQrNonce":"d.abc","version":2}',
        );
        await enqueueInTransit();
        replyWith([
          error('op-1', message),
          {
            'operationId': 'op-dropoff-code',
            'status': 'deferred',
            'message': 'DELIVERY_NONCE_PENDING: Waiting for the pickup to '
                'sync. Will retry automatically.',
          },
          error('op-transit', invalidTransition),
        ]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-transit'), isTrue);
        expect(await isRejected('op-dropoff-code'), isTrue);
        expect(waitingAtRevert, [0]);
        expect(reverts.single.$1.operationId, 'op-1');
        // Flagged with the pickup: none counts as "Sync failed".
        expect((await syncQueue.getOperation('op-transit'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        // One announcement for the delivery: the pickup's refusal.
        expect(rejections().single.message, message);
        // A reconnect sends nothing.
        expect(await syncQueue.retryFailed(), 0);
        await executor.syncNow();
        expect(syncPosts, 1);
      });
    }

    // A build before FUP-439 retried a GPS refusal: the mark may already be
    // out of retries when the pickup is refused for good. A reconnect would
    // send it again (SyncQueue.retryFailed).
    test('a mark out of retries is rejected too', () async {
      await enqueuePickup();
      await enqueueInTransit();
      for (var i = 0; i < SyncQueue.maxRetries; i++) {
        await syncQueue.markAsFailed('op-transit');
      }
      replyWith([error('op-1', gpsRefusal)]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(sentOperationIds.single, ['op-1']);
      expect(await isRejected('op-transit'), isTrue);
      expect((await syncQueue.getOperation('op-transit'))!.reverted, isTrue);
      expect(await syncQueue.retryFailed(), 0);
      expect(await syncQueue.getFailedCount(), 0);
    });

    // Never another user's operation: the farmer's QR nonce and the buyer's
    // confirm on a shared phone settle on their own answers.
    test("another user's operations stay", () async {
      await enqueuePickup();
      await enqueueAs(
        'farmer-2',
        'op-farmer-nonce',
        action: 'update',
        data: '{"qrNonce":"q","version":1}',
      );
      await enqueueAs(
        'buyer-1',
        'op-buyer-confirm',
        action: 'update',
        data: '{"status":"delivered","scannedQrNonce":"n","version":2}',
      );
      replyWith([
        error('op-1', gpsRefusal),
        transient('op-farmer-nonce'),
        transient('op-buyer-confirm'),
      ]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      for (final id in ['op-farmer-nonce', 'op-buyer-confirm']) {
        final op = await syncQueue.getOperation(id);
        expect(SyncQueue.isRejected(op!), isFalse, reason: id);
        expect(op.status, SyncStatus.pending, reason: id);
      }
    });

    // Only what the pickup carries: the delivery's create is queued before
    // it, and another delivery's mark is not built on it.
    test(
        'an operation queued before the pickup, or of another delivery, '
        'stays', () async {
      await enqueueAs(
        'trucker-1',
        'op-create',
        action: 'create',
        data: '{"status":"pending","version":1}',
      );
      await enqueuePickup();
      await enqueueInTransit(entityId: 'del-2');
      replyWith([
        transient('op-create'),
        error(
            'op-1',
            'DELIVERY_CODE_MISMATCH: The typed code does not match '
                'this delivery.'),
        error('op-transit', invalidTransition),
      ]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      for (final id in ['op-create', 'op-transit']) {
        final op = await syncQueue.getOperation(id);
        expect(SyncQueue.isRejected(op!), isFalse, reason: id);
        expect(op.status, SyncStatus.pending, reason: id);
      }
    });

    // Nothing is reverted, so nothing would flag a rejected mark: the user
    // would see a "Sync failed" operation for a change still on the phone.
    test('a permanent refusal that undoes nothing leaves it waiting', () async {
      await enqueuePickup();
      await enqueueInTransit();
      replyWith([
        error(
          'op-1',
          'DELIVERY_UNAUTHORIZED: Only the trucker can mark as pickedUp.',
        ),
        error('op-transit', invalidTransition),
      ]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      expect(reverts, isEmpty);
      final mark = await syncQueue.getOperation('op-transit');
      expect(SyncQueue.isRejected(mark!), isFalse);
      expect(mark.status, SyncStatus.pending);
    });

    test('a transient pickup failure keeps it', () async {
      await enqueuePickup();
      await enqueueInTransit();
      replyWith([transient('op-1'), error('op-transit', invalidTransition)]);

      await executor.executeBatch();

      for (final id in ['op-1', 'op-transit']) {
        final op = await syncQueue.getOperation(id);
        expect(SyncQueue.isRejected(op!), isFalse, reason: id);
        expect(op.status, SyncStatus.pending, reason: id);
      }
      expect(reverts, isEmpty);
    });

    // Only a pickup: the buyer's dispute behind a refused delivery confirm
    // is left to its own answer (FUP-479).
    test('a refused delivery confirm leaves a dispute behind it', () async {
      await enqueueAs(
        'buyer-1',
        'op-1',
        action: 'update',
        data: '{"status":"delivered","scannedQrNonce":"n","version":2}',
      );
      await enqueueAs(
        'buyer-1',
        'op-dispute',
        action: 'update-dispute',
        data: '{"status":"disputed","disputeReason":"Short","version":3}',
      );
      replyWith([
        error(
          'op-1',
          'DELIVERY_GPS_PROXIMITY: dropoff_far: Dropoff GPS is 16.2km from '
              'the drop-off point (max 5km).',
        ),
        error(
          'op-dispute',
          'DELIVERY_INVALID_TRANSITION: Cannot transition from '
              "'pickedUp' to 'disputed'.",
        ),
      ]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      final dispute = await syncQueue.getOperation('op-dispute');
      expect(SyncQueue.isRejected(dispute!), isFalse);
      expect(dispute.status, SyncStatus.pending);
    });
  });

  // ESC-07: a dispute the server could not freeze the payment for, or one
  // after the 48-hour window, is refused for good; the local dispute is undone
  // and explained. A dispute whose freeze was undecided keeps retrying.
  group('a refused or late delivery dispute is permanent and reverted', () {
    for (final message in [
      'DELIVERY_DISPUTE_REFUSED: The payment for this delivery is being '
          'settled, so it can no longer be disputed. Contact support.',
      'DELIVERY_DISPUTE_EXPIRED: Dispute window (48 hours) has expired.',
    ]) {
      test(message.split(':').first, () async {
        await enqueue(
          'op-1',
          entityType: 'delivery',
          entityId: 'del-1',
          data: '{"deliveryId":"del-1","status":"disputed",'
              '"disputeReason":"wet bags","version":3}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts, hasLength(1));
        expect(reverts.single.$1.entityType, 'delivery');
        expect(reverts.single.$2, message);
        expect(rejections().single.message, message);
      });
    }

    test('DELIVERY_DISPUTE_RETRY keeps retrying and is not reverted', () async {
      await enqueue(
        'op-1',
        entityType: 'delivery',
        entityId: 'del-1',
        data: '{"status":"disputed","disputeReason":"wet bags","version":3}',
      );
      replyWith([
        error(
          'op-1',
          'DELIVERY_DISPUTE_RETRY: The dispute could not be recorded right '
              'now. It will be sent again.',
        ),
      ]);

      await executor.executeBatch();

      final op = await syncQueue.getOperation('op-1');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 1);
      expect(reverts, isEmpty);
    });
  });

  // ESC-48: a message into a thread whose contact is not open was never
  // stored; it is refused for good, its local copy removed, and explained.
  group('a message refused because contact is not open', () {
    const message = 'MESSAGE_CONTACT_LOCKED: Contact opens after payment is '
        'held in escrow and the farmer accepts the order.';

    test('is permanent, undone and announced', () async {
      await enqueue(
        'op-1',
        entityType: 'message',
        entityId: 'msg-1',
        action: 'create',
        data: '{"messageId":"msg-1","contextType":"crop"}',
      );
      replyWith([error('op-1', message)]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      expect(await syncQueue.retryFailed(), 0);
      expect(reverts, hasLength(1));
      expect(reverts.single.$1.entityType, 'message');
      expect(reverts.single.$2, message);
      // Its local copy was removed: nothing is left to act on.
      expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
      expect(await syncQueue.getFailedCount(), 0);
      expect(rejections().single.entityType, 'message');
      expect(rejections().single.message, message);
    });

    // WC-281 (lite-mode.md sections 4 and 5): the Lite refusals are handled
    // the same way.
    for (final refusal in [
      'MESSAGE_RATE_LIMITED: daily message limit reached',
      'MESSAGE_BLOCKED: the recipient blocked the sender',
    ]) {
      test('${refusal.split(':').first} is permanent, undone and announced',
          () async {
        await enqueue(
          'op-1',
          entityType: 'message',
          entityId: 'msg-1',
          action: 'create',
          data: '{"messageId":"msg-1","contextType":"crop"}',
        );
        replyWith([error('op-1', refusal)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts.single.$1.entityType, 'message');
        expect(reverts.single.$2, refusal);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        expect(rejections().single.message, refusal);
      });
    }

    test('a refused user_block is undone and leaves no failed count', () async {
      await enqueue(
        'op-1',
        entityType: 'user_block',
        entityId: 'buyer-9',
        action: 'create',
        data: '{}',
      );
      const refusal = 'SYNC_VALIDATION: block list is full';
      replyWith([error('op-1', refusal)]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      expect(reverts.single.$1.entityType, 'user_block');
      expect(reverts.single.$1.entityId, 'buyer-9');
      expect(reverts.single.$1.action, 'create');
      expect(await syncQueue.getFailedCount(), 0);
    });

    // WC-281 (lite-mode.md section 7): a held account's first crop or trip
    // message is refused and never stored. The local copy goes and the
    // failed count stays clear.
    test('a message refused with FRAUD_ACCOUNT_HELD is undone and announced',
        () async {
      await enqueue(
        'op-1',
        entityType: 'message',
        entityId: 'msg-1',
        action: 'create',
        data: '{"messageId":"msg-1","contextType":"crop"}',
      );
      const refusal = 'FRAUD_ACCOUNT_HELD: Your account is under review.';
      replyWith([error('op-1', refusal)]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      expect(await syncQueue.retryFailed(), 0);
      expect(reverts.single.$1.entityType, 'message');
      expect(reverts.single.$2, refusal);
      expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
      expect(await syncQueue.getFailedCount(), 0);
      expect(rejections().single.message, refusal);
      expect(
        syncRejectionErrorCode(
          entityType: 'message',
          action: 'create',
          message: refusal,
        ),
        AppErrorCode.accountHeld,
      );
    });

    // WC-281: a refused report has no local row and can never be sent
    // again, so once announced it must not stay in the "Sync failed" count.
    for (final refusal in [
      'SYNC_VALIDATION: You can only report a user who has sent you a '
          'message or a request.',
      'SYNC_VALIDATION: report limit reached (10 per day)',
    ]) {
      test(
          'a refused listing_report leaves no failed count: '
          '${refusal.substring(17, 40)}', () async {
        await enqueue(
          'op-1',
          entityType: 'listing_report',
          entityId: 'user#buyer-9',
          action: 'create',
          data: '{"listingType":"user","listingId":"buyer-9","reason":"scam"}',
        );
        replyWith([error('op-1', refusal)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        // The user is still told why.
        expect(rejections().single.entityType, 'listing_report');
        expect(rejections().single.message, refusal);
      });
    }

    test('Lite: MESSAGE_VALIDATION is permanent, undone and announced',
        () async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      await enqueue(
        'op-1',
        entityType: 'message',
        entityId: 'msg-1',
        action: 'create',
        data: '{"messageId":"msg-1","contextType":"crop"}',
      );
      const refusal =
          'MESSAGE_VALIDATION: This listing is no longer available.';
      replyWith([error('op-1', refusal)]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      expect(reverts.single.$1.entityType, 'message');
      expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
      expect(await syncQueue.getFailedCount(), 0);
    });

    test('Lite: MESSAGE_VALIDATION "Order not found" is retried, not undone',
        () async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      await enqueue(
        'op-1',
        entityType: 'message',
        entityId: 'msg-1',
        action: 'create',
        data: '{"messageId":"msg-1","contextType":"order"}',
      );
      replyWith([error('op-1', 'MESSAGE_VALIDATION: Order not found.')]);

      await executor.executeBatch();

      expect(await isRejected('op-1'), isFalse);
      expect(reverts, isEmpty);
    });

    for (final context in ['crop', 'trip']) {
      test(
          'Lite: MESSAGE_FORBIDDEN on a $context thread is refused for '
          'good, undone and not counted', () async {
        Environment.debugLiteOverride = true;
        addTearDown(() => Environment.debugLiteOverride = null);
        await enqueue(
          'op-1',
          entityType: 'message',
          entityId: 'msg-1',
          action: 'create',
          data: '{"messageId":"msg-1","contextType":"$context"}',
        );
        const refusal = 'MESSAGE_FORBIDDEN: the owner replies only';
        replyWith([error('op-1', refusal)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(reverts.single.$1.entityId, 'msg-1');
        expect(await syncQueue.getFailedCount(), 0);
        expect(
          syncRejectionErrorCode(
            entityType: 'message',
            action: 'create',
            message: refusal,
          ),
          AppErrorCode.messageForbidden,
        );
      });
    }

    test('Lite: MESSAGE_FORBIDDEN on an order thread keeps retrying', () async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      await enqueue(
        'op-1',
        entityType: 'message',
        entityId: 'msg-1',
        action: 'create',
        data: '{"messageId":"msg-1","contextType":"order"}',
      );
      replyWith([error('op-1', 'MESSAGE_FORBIDDEN: not a participant')]);

      await executor.executeBatch();

      expect(await isRejected('op-1'), isFalse);
      expect(reverts, isEmpty);
    });

    test('the full app retries MESSAGE_FORBIDDEN on a crop thread', () async {
      await enqueue(
        'op-1',
        entityType: 'message',
        entityId: 'msg-1',
        action: 'create',
        data: '{"messageId":"msg-1","contextType":"crop"}',
      );
      replyWith([error('op-1', 'MESSAGE_FORBIDDEN: the owner replies only')]);

      await executor.executeBatch();

      expect(await isRejected('op-1'), isFalse);
      expect(reverts, isEmpty);
    });

    test('MESSAGE_FORBIDDEN keeps retrying and is not undone', () async {
      await enqueue(
        'op-1',
        entityType: 'message',
        entityId: 'msg-1',
        action: 'create',
        data: '{"messageId":"msg-1"}',
      );
      replyWith([error('op-1', 'MESSAGE_FORBIDDEN: not a participant')]);

      await executor.executeBatch();

      final op = await syncQueue.getOperation('op-1');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 1);
      expect(reverts, isEmpty);
    });
  });

  group('a queue inherited from a full-app install (WC-281)', () {
    test('Lite: DELIVERY_NOT_AVAILABLE removes the operation, silently',
        () async {
      Environment.debugLiteOverride = true;
      addTearDown(() => Environment.debugLiteOverride = null);
      await enqueue(
        'op-1',
        entityType: 'delivery',
        entityId: 'del-1',
        data: '{"status":"picked_up","version":2}',
      );
      await enqueue('op-2');
      replyWith([
        error('op-1', 'DELIVERY_NOT_AVAILABLE: deliveries are not available'),
        {'operationId': 'op-2', 'status': 'success'},
      ]);

      final result = await executor.executeBatch();

      expect(await syncQueue.getOperation('op-1'), isNull);
      // Not a failure the user should see: no partial batch, no error kept.
      expect(result.failed, 0);
      expect(result.succeeded, 1);
      expect(result.status, SyncBatchStatus.success);
      expect(result.hasErrors, isFalse);
      expect(result.operationErrors, isEmpty);
      // The rest of the queue went through.
      expect(
        (await syncQueue.getOperation('op-2'))!.status,
        SyncStatus.synced,
      );
      expect(await syncQueue.getFailedCount(), 0);
      expect(rejections(), isEmpty);
      expect(reverts, isEmpty);
    });

    for (final code in [
      'ORDER_STATUS_NOT_AVAILABLE',
      'ORDER_TRIP_NOT_ALLOWED',
    ]) {
      test('Lite: $code is refused for good and the order is put back',
          () async {
        Environment.debugLiteOverride = true;
        addTearDown(() => Environment.debugLiteOverride = null);
        await enqueue('op-1', data: '{"status":"funded","version":2}');
        replyWith([error('op-1', '$code: not in this version')]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(reverts.single.$1.operationId, 'op-1');
        expect(await syncQueue.getFailedCount(), 0);
      });
    }

    test('the full app keeps retrying DELIVERY_NOT_AVAILABLE', () async {
      await enqueue(
        'op-1',
        entityType: 'delivery',
        entityId: 'del-1',
        data: '{"status":"picked_up","version":2}',
      );
      replyWith([error('op-1', 'DELIVERY_NOT_AVAILABLE: x')]);

      await executor.executeBatch();

      final op = await syncQueue.getOperation('op-1');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 1);
    });
  });

  test('ORDER_KYC_REQUIRED keeps its own path', () async {
    await enqueue('op-1', data: '{"status":"payment_submitted","version":2}');
    replyWith([error('op-1', 'ORDER_KYC_REQUIRED: buyer_fayda: Verify')]);

    await executor.executeBatch();
    await waitFor(() => emitted.isNotEmpty);

    expect(kycCalls, hasLength(1));
    expect(reverts, isEmpty);
    expect(emitted.single, isA<KycRequired>());
  });

  test('AUTH_040 stays pending and is not reverted', () async {
    await enqueue('op-1', data: '{"status":"payment_submitted","version":2}');
    replyWith([error('op-1', 'AUTH_040: step-up required')]);

    await executor.executeBatch();

    expect(
      (await syncQueue.getOperation('op-1'))!.status,
      SyncStatus.pending,
    );
    expect(reverts, isEmpty);
  });

  test(
      'a refused order create rejects the ops queued behind it, in this batch '
      'and later ones, and is reverted once', () async {
    await enqueue('op-create', action: 'create');
    await enqueue('op-pay', data: '{"status":"payment_submitted"}');
    // Queued earlier, ran out of retries: not in this batch, but a reconnect
    // would reset and resend it.
    await enqueue('op-later', action: 'update-later');
    await syncQueue.markAsSyncing('op-later');
    for (var i = 0; i < SyncQueue.maxRetries; i++) {
      await syncQueue.markAsFailed('op-later');
    }
    replyWith([
      error('op-create', 'ORDER_VALIDATION: Insufficient stock.'),
      error('op-pay', 'Order not found.'),
    ]);

    await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);

    for (final id in ['op-create', 'op-pay', 'op-later']) {
      expect(await isRejected(id), isTrue, reason: id);
    }
    expect(await syncQueue.retryFailed(), 0);
    expect(reverts, hasLength(1));
    expect(reverts.single.$1.action, 'create');
    expect(rejections().single.action, 'create');
  });

  test(
      'any refused create rejects its queued ops: a FRAUD_ crop create is '
      'announced (with its owner) and still counted, not reverted', () async {
    await enqueue(
      'op-crop',
      entityType: 'crop_listing',
      entityId: 'crop-1',
      action: 'create',
    );
    await enqueue(
      'op-crop-delete',
      entityType: 'crop_listing',
      entityId: 'crop-1',
      action: 'delete',
    );
    replyWith([
      error('op-crop', 'FRAUD_DUPLICATE_LISTING: duplicate'),
      error('op-crop-delete', 'Crop listing not found.'),
    ]);

    await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);

    expect(await isRejected('op-crop'), isTrue);
    expect(await isRejected('op-crop-delete'), isTrue);
    expect(reverts, isEmpty);
    final event = rejections().single;
    expect(event.entityType, 'crop_listing');
    expect(event.action, 'create');
    expect(event.message, 'FRAUD_DUPLICATE_LISTING: duplicate');
    expect(event.userId, 'farmer-1');
    // The listing stays on the phone but never reached the server: Home
    // keeps showing it as failed.
    expect(await syncQueue.getFailedCount(), 2);
  });

  test('a refused background match event is not announced', () async {
    await enqueue(
      'op-match',
      entityType: 'match_event',
      entityId: 'match-1',
      action: 'create',
    );
    replyWith([error('op-match', 'SYNC_VALIDATION: bad payload')]);

    await executor.executeBatch();
    await Future<void>.delayed(Duration.zero);

    expect(await isRejected('op-match'), isTrue);
    expect(reverts, isEmpty);
    expect(rejections(), isEmpty);
    // Not a "Sync failed" item either: Retry could never send it.
    expect(await syncQueue.getFailedCount(), 0);
  });

  test(
      'a batch is announced together after every revert, even when each '
      'revert waits on a slow read', () async {
    const readDelay = Duration(milliseconds: 400);
    final seenByHandlers = <int>[];
    executor.dispose();
    executor = buildExecutor(
      securityEvents: events,
      onPermanentRejection: (op, message) async {
        seenByHandlers.add(rejections().length);
        await Future<void>.delayed(readDelay); // a 3G GET /orders/{id}
      },
    );
    final arrivals = <DateTime>[];
    final timing = events.events.listen((_) => arrivals.add(DateTime.now()));
    addTearDown(timing.cancel);
    for (final id in ['op-1', 'op-2', 'op-3']) {
      await enqueue(id, entityId: 'order-$id');
    }
    replyWith([
      for (final id in ['op-1', 'op-2', 'op-3'])
        error(id, 'ORDER_VALIDATION: no'),
    ]);

    await executor.executeBatch();
    await waitFor(() => arrivals.length >= 3);

    // No handler ran after an announcement went out.
    expect(seenByHandlers, [0, 0, 0]);
    expect(rejections(), hasLength(3));
    // The three arrive well inside the listener's 300ms burst window, so
    // they read as one message.
    expect(
      arrivals.last.difference(arrivals.first),
      lessThan(const Duration(milliseconds: 100)),
    );
  });

  test('a FRAUD_ rejection of an order op is reverted and announced', () async {
    await enqueue('op-1', data: '{"status":"payment_submitted","version":2}');
    replyWith([error('op-1', 'FRAUD_PAYMENT: blocked')]);

    await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);

    expect(await isRejected('op-1'), isTrue);
    expect(reverts.single.$2, 'FRAUD_PAYMENT: blocked');
    expect(rejections().single.entityId, 'order-1');
  });

  // sync-protocol.md 1.38.0 (SIM-28): a key the server already holds for
  // another payload is refused under SYNC_VALIDATION, so it is never resent
  // and the order goes back to the server's row.
  test('a reused idempotency key is rejected for good and reverted', () async {
    const message = 'SYNC_VALIDATION: idempotency key already used for a '
        'different operation payload; send this change with a new '
        'idempotency key.';
    await enqueue('op-1');
    replyWith([error('op-1', message)]);

    await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);

    expect(await isRejected('op-1'), isTrue);
    expect(await syncQueue.retryFailed(), 0);
    expect(reverts.single.$2, message);
  });

  test(
      'an HTTP 400 batch rejects everything, reverts the order op and the '
      'ops queued behind a refused create', () async {
    await enqueue('op-order');
    await enqueue(
      'op-trip',
      entityType: 'trip',
      entityId: 'trip-1',
      action: 'create',
    );
    await enqueue(
      'op-trip-later',
      entityType: 'trip',
      entityId: 'trip-1',
      action: 'delete',
    );
    await syncQueue.markAsSyncing('op-trip-later');
    for (var i = 0; i < SyncQueue.maxRetries; i++) {
      await syncQueue.markAsFailed('op-trip-later');
    }
    adapter.onPost(
      '/sync',
      (server) => server.reply(400, {'error': 'bad request'}),
      data: Matchers.any,
    );

    await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);

    await waitFor(() => rejections().length >= 2);

    for (final id in ['op-order', 'op-trip', 'op-trip-later']) {
      expect(await isRejected(id), isTrue, reason: id);
    }
    expect(reverts, hasLength(1));
    expect(reverts.single.$1.operationId, 'op-order');
    expect(reverts.single.$2, isEmpty);
    expect(rejections().map((e) => e.entityId), ['order-1', 'trip-1']);
    // The order was reverted, so only the two trip ops still count.
    expect(await syncQueue.getFailedCount(), 2);
  });

  test('two refused ops for one order are reverted and announced once',
      () async {
    await enqueue('op-1');
    await enqueue('op-2', action: 'update-2');
    replyWith([
      error('op-1', 'ORDER_VALIDATION: no'),
      error('op-2', 'ORDER_VALIDATION: no'),
    ]);

    await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);
    await Future<void>.delayed(Duration.zero);

    expect(reverts, hasLength(1));
    expect(reverts.single.$1.operationId, 'op-1');
    expect(rejections(), hasLength(1));
  });

  test('a handler that throws is logged; the reason is still announced',
      () async {
    executor.dispose();
    executor = buildExecutor(
      securityEvents: events,
      onPermanentRejection: (op, message) async => throw StateError('boom'),
    );
    await enqueue('op-1');
    replyWith([error('op-1', 'ORDER_VALIDATION: no')]);

    final result = await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);

    expect(result.failed, 1);
    expect(await isRejected('op-1'), isTrue);
    expect(rejections(), hasLength(1));
  });

  test(
      'a rejection raised before the UI listens is delivered when it does '
      '(act offline, relaunch online)', () async {
    final quiet = SecurityEvents.forTesting();
    executor.dispose();
    executor = buildExecutor(securityEvents: quiet);
    await enqueue('op-1');
    replyWith([error('op-1', 'ORDER_VALIDATION: no')]);

    await executor.executeBatch();

    final delivered = <SecurityEvent>[];
    final lateSub = quiet.events.listen(delivered.add);
    await waitFor(() => delivered.isNotEmpty);
    await lateSub.cancel();

    expect(delivered.single, isA<SyncOperationRejected>());
  });

  test('the queue never gets stuck: no backoff, no resend on reconnect',
      () async {
    adapter.onGet('/health', (server) => server.reply(200, {'status': 'ok'}));
    await enqueue('op-bad');
    await enqueue('op-good', entityId: 'order-2');
    replyWith([
      error('op-bad', 'ORDER_VALIDATION: Invalid status transition.'),
      {'operationId': 'op-good', 'status': 'success', 'serverVersion': 3},
    ]);

    // Without the early stop this call would back off 5 seconds first.
    final result = await executor.syncNow().timeout(const Duration(seconds: 4));

    expect(result.succeeded, 1);
    expect(result.failed, 1);
    expect(syncPosts, 1);
    expect(await syncQueue.getPendingCount(), 0);
    expect(await syncQueue.getFailedCount(), 0);

    // A reconnect resets failed ops, then syncs: nothing goes out again.
    expect(await syncQueue.retryFailed(), 0);
    final again = await executor.syncNow();
    expect(again.total, 0);
    expect(syncPosts, 1);
  });

  // ESC-12 part B (sync-protocol.md 1.17.0): the five commitment codes are
  // permanent; a refused crop listing or trip is reverted and leaves the
  // "Sync failed" count.
  group('part B: a refused crop listing is permanent and reverted', () {
    for (final code in [
      'REPUTATION_RESTRICTED',
      'CROP_HAS_ACTIVE_ORDERS',
    ]) {
      for (final (action, data) in [
        ('create', '{"listingId":"crop-1","version":1}'),
        ('delete', '{"listingId":"crop-1","status":"expired","version":2}'),
      ]) {
        test('$code on $action', () async {
          final message = '$code: refused';
          await enqueue(
            'op-1',
            entityType: 'crop_listing',
            entityId: 'crop-1',
            action: action,
            data: data,
          );
          replyWith([error('op-1', message)]);

          final result = await executor.executeBatch();
          await waitFor(() => rejections().isNotEmpty);

          expect(result.failed, 1);
          expect(await isRejected('op-1'), isTrue);
          expect(await syncQueue.retryFailed(), 0);
          expect(reverts, hasLength(1));
          expect(reverts.single.$1.operationId, 'op-1');
          expect(reverts.single.$2, message);
          expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
          expect(await syncQueue.getFailedCount(), 0);
          final event = rejections().single;
          expect(event.entityType, 'crop_listing');
          expect(event.entityId, 'crop-1');
          expect(event.action, action);
          expect(event.message, message);
        });
      }
    }
  });

  group('part B: a refused trip is permanent and reverted', () {
    for (final code in [
      'REPUTATION_RESTRICTED',
      'TRIP_HAS_BOOKINGS',
    ]) {
      for (final (action, data) in [
        ('create', '{"tripId":"trip-1","version":1}'),
        ('update', '{"status":"cancelled","version":2}'),
      ]) {
        test('$code on $action', () async {
          final message = '$code: refused';
          await enqueue(
            'op-1',
            entityType: 'trip',
            entityId: 'trip-1',
            action: action,
            data: data,
          );
          replyWith([error('op-1', message)]);

          final result = await executor.executeBatch();
          await waitFor(() => rejections().isNotEmpty);

          expect(result.failed, 1);
          expect(await isRejected('op-1'), isTrue);
          expect(await syncQueue.retryFailed(), 0);
          expect(reverts, hasLength(1));
          expect(reverts.single.$1.entityType, 'trip');
          expect(reverts.single.$2, message);
          expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
          expect(await syncQueue.getFailedCount(), 0);
          final event = rejections().single;
          expect(event.entityType, 'trip');
          expect(event.entityId, 'trip-1');
          expect(event.action, action);
          expect(event.message, message);
        });
      }
    }
  });

  group('part B: a refused order is permanent and reverted', () {
    for (final (code, action) in [
      ('REPUTATION_RESTRICTED', 'create'), // the owner is restricted
      ('REPUTATION_RESTRICTED', 'update'), // the farmer's accept
      ('TRIP_CAPACITY_EXCEEDED', 'create'),
      ('TRIP_CAPACITY_EXCEEDED', 'update'), // a replacement truck
      ('APP_UPDATE_REQUIRED', 'create'),
      ('APP_UPDATE_REQUIRED', 'update'),
    ]) {
      test('$code on $action', () async {
        final message = '$code: refused';
        await enqueue('op-1', action: action);
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts.single.$1.entityType, 'order');
        expect(reverts.single.$2, message);
        expect(await syncQueue.getFailedCount(), 0);
        expect(rejections().single.message, message);
        expect(kycCalls, isEmpty);
      });
    }
  });

  test(
      'part B: a refused crop create also rejects and flags the ops queued '
      'behind it, reverted once', () async {
    await enqueue(
      'op-create',
      entityType: 'crop_listing',
      entityId: 'crop-1',
      action: 'create',
    );
    await enqueue(
      'op-delete',
      entityType: 'crop_listing',
      entityId: 'crop-1',
      action: 'delete',
    );
    replyWith([
      error('op-create', 'REPUTATION_RESTRICTED: restricted'),
      error('op-delete', 'Crop listing not found.'),
    ]);

    await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);

    for (final id in ['op-create', 'op-delete']) {
      expect(await isRejected(id), isTrue, reason: id);
      expect((await syncQueue.getOperation(id))!.reverted, isTrue, reason: id);
    }
    expect(reverts, hasLength(1));
    expect(reverts.single.$1.action, 'create');
    expect(await syncQueue.getFailedCount(), 0);
  });

  // FUP-74 (sync-protocol.md 1.72.0): the owner's profile decides these, not
  // the operation, so a retry can pass them; an older server still sends
  // them under CROP_VALIDATION and TRIP_VALIDATION.
  group('part B: CROP_* and TRIP_* codes the client cannot trust keep retrying',
      () {
    for (final (entityType, entityId, message) in [
      (
        'crop_listing',
        'crop-1',
        'CROP_PROFILE_UNAVAILABLE: Your profile could not be read. Please try '
            'again later.',
      ),
      (
        'crop_listing',
        'crop-1',
        'CROP_PROFILE_INCOMPLETE: Add your name to your profile before '
            'creating a listing.',
      ),
      (
        'trip',
        'trip-1',
        'TRIP_PROFILE_UNAVAILABLE: Your profile could not be read. Please try '
            'again later.',
      ),
      (
        'trip',
        'trip-1',
        'TRIP_PROFILE_INCOMPLETE: Add your name to your profile before '
            'creating a listing.',
      ),
      // An older server.
      (
        'crop_listing',
        'crop-1',
        'CROP_VALIDATION: Your profile could not be read. Please try again '
            'later.',
      ),
      (
        'crop_listing',
        'crop-1',
        'CROP_VALIDATION: Add your name to your profile before creating a '
            'listing.',
      ),
      (
        'trip',
        'trip-1',
        'TRIP_VALIDATION: Your profile could not be read. Please try again '
            'later.',
      ),
      (
        'trip',
        'trip-1',
        'TRIP_VALIDATION: Add your name to your profile before creating a '
            'listing.',
      ),
    ]) {
      test(message, () async {
        await enqueue(
          'op-1',
          entityType: entityType,
          entityId: entityId,
          action: 'create',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();

        final op = await syncQueue.getOperation('op-1');
        expect(op!.status, SyncStatus.pending);
        expect(op.retryCount, 1);
        expect(op.reverted, isFalse);
        expect(reverts, isEmpty);
        expect(rejections(), isEmpty);
      });
    }
  });

  // FUP-74 (sync-protocol.md 1.72.0): with the profile refusals out of them,
  // CROP_VALIDATION and TRIP_VALIDATION judge only the operation. Never
  // resent, not reverted (they say nothing the server holds), still counted,
  // explained with the details texts.
  group('CROP_VALIDATION and TRIP_VALIDATION are permanent, not reverted', () {
    for (final (entityType, entityId, action, message, code) in [
      (
        'crop_listing',
        'crop-1',
        'create',
        'CROP_VALIDATION: Invalid cropType.',
        AppErrorCode.listingDetailsNotAccepted,
      ),
      (
        'crop_listing',
        'crop-1',
        'update',
        'CROP_VALIDATION: Unknown fields: photos',
        AppErrorCode.listingDetailsNotAccepted,
      ),
      (
        'trip',
        'trip-1',
        'create',
        'TRIP_VALIDATION: capacity is required and must be a number.',
        AppErrorCode.tripDetailsNotAccepted,
      ),
      (
        'trip',
        'trip-1',
        'update',
        'TRIP_VALIDATION: departureDate must be in the future when changed.',
        AppErrorCode.tripDetailsNotAccepted,
      ),
    ]) {
      test('$entityType $action: $message', () async {
        await enqueue(
          'op-1',
          entityType: entityType,
          entityId: entityId,
          action: action,
          data: '{"version":2}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        await executor.syncNow();
        expect(syncPosts, 1, reason: 'never resent');
        expect(reverts, isEmpty);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isFalse);
        expect(await syncQueue.getFailedCount(), 1);
        expect(rejections().single.message, message);
        expect(
          syncRejectionErrorCode(
            entityType: entityType,
            action: action,
            message: message,
          ),
          code,
        );
      });
    }
  });

  // FUP-553 (sync-protocol.md 1.73.0): the buyer's or a delivery party's
  // profile decides these, not the operation, so a retry can pass them; an
  // older server still sends them under ORDER_VALIDATION and
  // DELIVERY_VALIDATION. A refused order create keeps its local order.
  group('order and delivery profile refusals keep retrying', () {
    for (final (entityType, entityId, message) in [
      (
        'order',
        'order-1',
        'ORDER_PROFILE_UNAVAILABLE: Your profile could not be read. Please '
            'try again later.',
      ),
      (
        'order',
        'order-1',
        'ORDER_PROFILE_INCOMPLETE: Add your name to your profile before '
            'placing an order.',
      ),
      (
        'delivery',
        'del-1',
        'DELIVERY_PROFILE_UNAVAILABLE: The farmer profile could not be read. '
            'Please try again later.',
      ),
      (
        'delivery',
        'del-1',
        'DELIVERY_PROFILE_INCOMPLETE: The buyer has no name on their profile. '
            'Ask them to add one before creating a delivery.',
      ),
      // An older server.
      (
        'order',
        'order-1',
        'ORDER_VALIDATION: Your profile could not be read. Please try again '
            'later.',
      ),
      (
        'order',
        'order-1',
        'ORDER_VALIDATION: Add your name to your profile before placing an '
            'order.',
      ),
      (
        'delivery',
        'del-1',
        'DELIVERY_VALIDATION: The trucker profile could not be read. Please '
            'try again later.',
      ),
      (
        'delivery',
        'del-1',
        'DELIVERY_VALIDATION: The farmer has no name on their profile. Ask '
            'them to add one before creating a delivery.',
      ),
    ]) {
      test(message, () async {
        await enqueue(
          'op-1',
          entityType: entityType,
          entityId: entityId,
          action: 'create',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();

        final op = await syncQueue.getOperation('op-1');
        expect(op!.status, SyncStatus.pending);
        expect(op.retryCount, 1);
        expect(op.reverted, isFalse);
        // The local order or delivery stays: nothing is undone or removed.
        expect(reverts, isEmpty);
        await Future<void>.delayed(Duration.zero);
        expect(rejections(), isEmpty);
      });
    }
  });

  // FUP-553 (sync-protocol.md 1.73.0): with the party profile refusals out of
  // it, DELIVERY_VALIDATION judges only the operation and the rows it names.
  // Never resent, not reverted, still counted, explained as not saved.
  group('DELIVERY_VALIDATION is permanent, not reverted', () {
    for (final (action, message) in [
      ('create', 'DELIVERY_VALIDATION: Unknown fields: gpsStatus'),
      (
        'create',
        'DELIVERY_VALIDATION: Order is funded; no delivery can be created '
            'until the farmer has accepted it (accepted, pickup_confirmed or '
            'in_transit).',
      ),
      ('create', 'DELIVERY_VALIDATION: farmerId is required.'),
      (
        'update',
        'DELIVERY_VALIDATION: gpsPickup requires numeric latitude and '
            'longitude.',
      ),
    ]) {
      test('$action: $message', () async {
        await enqueue(
          'op-1',
          entityType: 'delivery',
          entityId: 'del-1',
          action: action,
          data: '{"version":2}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        await executor.syncNow();
        expect(syncPosts, 1, reason: 'never resent');
        expect(reverts, isEmpty);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isFalse);
        expect(await syncQueue.getFailedCount(), 1);
        expect(rejections().single.message, message);
        expect(
          syncRejectionErrorCode(
            entityType: 'delivery',
            action: action,
            message: message,
          ),
          AppErrorCode.changeNotSaved,
        );
      });
    }
  });

  // FUP-315 (sync-protocol.md 1.72.0): a profile edit refused for its values
  // gets the same answer every time. Never resent, the handler puts the
  // server's profile back, and it leaves the "Sync failed" count.
  group('a profile edit refused for its values', () {
    for (final message in [
      'USER_PROFILE_VALIDATION: displayName must be at most 100 characters.',
      'AUTH_027: Remove the phone number from displayName, woreda. Contact '
          'opens after payment is held in escrow.',
    ]) {
      test('${message.split(':').first} is permanent and reverted', () async {
        await enqueue(
          'op-1',
          entityType: 'user',
          entityId: 'farmer-1',
          data: '{"displayName":"Abebe 0911223344"}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        await executor.syncNow();
        expect(syncPosts, 1, reason: 'never resent');
        expect(reverts, hasLength(1));
        expect(reverts.single.$1.operationId, 'op-1');
        expect(reverts.single.$2, message);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        final event = rejections().single;
        expect(event.entityType, 'user');
        expect(event.entityId, 'farmer-1');
        expect(event.message, message);
      });
    }

    test('a revert that threw keeps it counted', () async {
      executor.dispose();
      executor = buildExecutor(
        securityEvents: events,
        onPermanentRejection: (op, message) async => throw StateError('x'),
      );
      await enqueue(
        'op-1',
        entityType: 'user',
        entityId: 'farmer-1',
        data: '{"woreda":"Meki"}',
      );
      replyWith([error('op-1', 'USER_PROFILE_VALIDATION: woreda is empty.')]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-1'), isTrue);
      expect((await syncQueue.getOperation('op-1'))!.reverted, isFalse);
      expect(await syncQueue.getFailedCount(), 1);
    });

    for (final (entityType, entityId, message) in [
      // A rare concurrent write and a failed read: the same edit can pass.
      ('user', 'farmer-1', 'USER_PROFILE_CONFLICT: try again.'),
      ('user', 'farmer-1', 'USER_PROFILE_UNAVAILABLE: try again.'),
      // The codes mean nothing to the queue on another entity.
      ('crop_listing', 'crop-1', 'AUTH_027: Remove the phone number.'),
      ('order', 'order-1', 'USER_PROFILE_VALIDATION: x'),
    ]) {
      test('$entityType "${message.split(':').first}" keeps retrying',
          () async {
        await enqueue('op-1', entityType: entityType, entityId: entityId);
        replyWith([error('op-1', message)]);

        await executor.executeBatch();

        final op = await syncQueue.getOperation('op-1');
        expect(op!.status, SyncStatus.pending);
        expect(op.retryCount, 1);
        expect(reverts, isEmpty);
        expect(rejections(), isEmpty);
      });
    }
  });

  group(
      'part B: a code meant for another entity is permanent but not reverted '
      'and keeps counting', () {
    for (final (entityType, entityId, message) in [
      ('crop_listing', 'crop-1', 'TRIP_HAS_BOOKINGS: x'),
      ('trip', 'trip-1', 'CROP_HAS_ACTIVE_ORDERS: x'),
      ('trip', 'trip-1', 'TRIP_CAPACITY_EXCEEDED: x'),
      ('crop_listing', 'crop-1', 'FRAUD_VELOCITY_EXCEEDED: slow down'),
    ]) {
      test('$entityType $message', () async {
        await enqueue(
          'op-1',
          entityType: entityType,
          entityId: entityId,
          data: '{"version":2}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(reverts, isEmpty);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isFalse);
        expect(await syncQueue.getFailedCount(), 1);
        expect(rejections().single.message, message);
      });
    }
  });

  // Lead decision (spec K1, ESC-25): the minimum-version gate is for order
  // commands. Any other operation is valid as it is, so it waits for the
  // updated build instead of being refused for good.
  group('part B: APP_UPDATE_REQUIRED on anything but an order is held', () {
    const message = 'APP_UPDATE_REQUIRED: minimum 2.0.0';
    for (final (entityType, entityId, action) in [
      ('crop_listing', 'crop-1', 'create'),
      ('crop_listing', 'crop-1', 'delete'),
      ('trip', 'trip-1', 'create'),
      ('trip', 'trip-1', 'update'),
      ('delivery', 'del-1', 'create'),
      ('delivery', 'del-1', 'update'),
      ('message', 'msg-1', 'create'),
      ('rating', 'rating-1', 'create'),
      ('buyer_intent', 'intent-1', 'create'),
    ]) {
      test('$entityType $action: kept pending, never reverted, told once',
          () async {
        await enqueue(
          'op-1',
          entityType: entityType,
          entityId: entityId,
          action: action,
          data: '{"version":1}',
        );
        replyWith([error('op-1', message)]);

        final result = await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        final op = (await syncQueue.getOperation('op-1'))!;
        expect(op.status, SyncStatus.pending);
        expect(op.retryCount, 0);
        expect(op.reverted, isFalse);
        expect(result.failed, 0);
        expect(result.deferred, 1);
        expect(reverts, isEmpty);
        expect(await syncQueue.getFailedCount(), 0);
        expect(await syncQueue.getPendingCount(), 1);
        final event = rejections().single;
        expect(event.entityType, entityType);
        expect(event.action, action);
        expect(event.message, message);
        expect(events.appUpdateRequired, isTrue);

        // This build does not send it again.
        final again = await executor.executeBatch();
        expect(again.status, SyncBatchStatus.empty);
        expect(syncPosts, 1);
        expect(rejections(), hasLength(1));
      });
    }

    test('a background match event is held without a message', () async {
      await enqueue(
        'op-match',
        entityType: 'match_event',
        entityId: 'match-1',
        action: 'create',
      );
      replyWith([error('op-match', message)]);

      await executor.executeBatch();
      await Future<void>.delayed(Duration.zero);

      expect(
        (await syncQueue.getOperation('op-match'))!.status,
        SyncStatus.pending,
      );
      expect(rejections(), isEmpty);
      expect(
        (await executor.executeBatch()).status,
        SyncBatchStatus.empty,
      );
      expect(syncPosts, 1);
    });

    test(
        'other operations keep syncing: only the held one is left out of the '
        'next batch', () async {
      await enqueue(
        'op-crop',
        entityType: 'crop_listing',
        entityId: 'crop-1',
        action: 'create',
      );
      replyWith([error('op-crop', message)]);
      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      await enqueue(
        'op-pickup',
        entityType: 'delivery',
        entityId: 'del-1',
        data: '{"status":"pickedUp","version":1}',
      );
      replyWith([
        {'operationId': 'op-pickup', 'status': 'success', 'serverVersion': 2},
      ]);
      final next = await executor.executeBatch();

      expect(next.succeeded, 1);
      expect(sentOperationIds.last, ['op-pickup']);
      expect(
        (await syncQueue.getOperation('op-pickup'))!.status,
        SyncStatus.synced,
      );
      expect(
        (await syncQueue.getOperation('op-crop'))!.status,
        SyncStatus.pending,
      );
    });

    test(
        'operations queued behind a held one for the same entity wait too; '
        'others are sent', () async {
      await enqueue(
        'op-create',
        entityType: 'crop_listing',
        entityId: 'crop-1',
        action: 'create',
      );
      replyWith([error('op-create', message)]);
      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      await enqueue(
        'op-update',
        entityType: 'crop_listing',
        entityId: 'crop-1',
        data: '{"version":1}',
      );
      await enqueue(
        'op-trip',
        entityType: 'trip',
        entityId: 'trip-1',
        action: 'create',
      );
      replyWith([
        {'operationId': 'op-trip', 'status': 'success', 'serverVersion': 1},
      ]);
      final next = await executor.executeBatch();

      expect(sentOperationIds.last, ['op-trip']);
      expect(next.succeeded, 1);
      final update = (await syncQueue.getOperation('op-update'))!;
      expect(update.status, SyncStatus.pending);
      expect(update.retryCount, 0);
      expect((await executor.executeBatch()).status, SyncBatchStatus.empty);
      expect(syncPosts, 2);
    });

    test('a held entity\'s queued operations cannot starve newer ones',
        () async {
      await enqueue(
        'op-create',
        entityType: 'crop_listing',
        entityId: 'crop-1',
        action: 'create',
      );
      replyWith([error('op-create', message)]);
      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      // More queued behind it than one batch holds, all older than the trip.
      for (var i = 0; i < SyncExecutor.batchSize + 5; i++) {
        await enqueue(
          'op-update-$i',
          entityType: 'crop_listing',
          entityId: 'crop-1',
          action: 'update-$i',
          data: '{"version":1}',
        );
      }
      await enqueue(
        'op-trip',
        entityType: 'trip',
        entityId: 'trip-1',
        action: 'create',
      );
      replyWith([
        {'operationId': 'op-trip', 'status': 'success', 'serverVersion': 1},
      ]);
      await executor.executeBatch();

      expect(sentOperationIds.last, ['op-trip']);
      expect(
        (await syncQueue.getOperation('op-trip'))!.status,
        SyncStatus.synced,
      );
    });

    test('syncNow stops at once when only held operations remain', () async {
      adapter.onGet('/health', (server) => server.reply(200, {'status': 'ok'}));
      await enqueue(
        'op-1',
        entityType: 'trip',
        entityId: 'trip-1',
        action: 'create',
      );
      replyWith([error('op-1', message)]);

      // A backoff would take 5 seconds first.
      final result =
          await executor.syncNow().timeout(const Duration(seconds: 4));

      expect(result.deferred, 1);
      expect(result.failed, 0);
      expect(syncPosts, 1);
      // Triggers in the same session (enqueue, reconnect) send nothing.
      expect(await syncQueue.retryFailed(), 0);
      await executor.syncNow().timeout(const Duration(seconds: 4));
      expect(syncPosts, 1);
    });

    test('a new build (a new executor) sends it again', () async {
      await enqueue(
        'op-1',
        entityType: 'trip',
        entityId: 'trip-1',
        action: 'create',
      );
      replyWith([error('op-1', message)]);
      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      executor.dispose();
      executor = buildExecutor(securityEvents: SecurityEvents.forTesting());
      replyWith([
        {'operationId': 'op-1', 'status': 'success', 'serverVersion': 1},
      ]);
      final result = await executor.executeBatch();

      expect(result.succeeded, 1);
      expect(syncPosts, 2);
      expect(
        (await syncQueue.getOperation('op-1'))!.status,
        SyncStatus.synced,
      );
    });
  });

  test(
      'part B: a later op of the entity with a reverting code still reverts '
      'it; the first refusal is what the user is told', () async {
    await enqueue(
      'op-1',
      entityType: 'crop_listing',
      entityId: 'crop-1',
      data: '{"version":2}',
    );
    await enqueue(
      'op-2',
      entityType: 'crop_listing',
      entityId: 'crop-1',
      action: 'delete',
      data: '{"version":2}',
    );
    replyWith([
      error('op-1', 'SYNC_VALIDATION: bad field'),
      error('op-2', 'CROP_HAS_ACTIVE_ORDERS: open orders'),
    ]);

    await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);

    expect(reverts, hasLength(1));
    expect(reverts.single.$1.operationId, 'op-2');
    expect(reverts.single.$2, 'CROP_HAS_ACTIVE_ORDERS: open orders');
    expect(rejections().single.message, 'SYNC_VALIDATION: bad field');
    expect(await syncQueue.getFailedCount(), 0);
  });

  test('part B: APP_UPDATE_REQUIRED raises the app update flag', () async {
    final updates = <void>[];
    final flagSub = events.onAppUpdateRequired.listen(updates.add);
    addTearDown(flagSub.cancel);
    expect(events.appUpdateRequired, isFalse);
    await enqueue(
      'op-1',
      entityType: 'trip',
      entityId: 'trip-1',
      action: 'create',
    );
    replyWith([error('op-1', 'APP_UPDATE_REQUIRED: minimum 2.0.0')]);

    await executor.executeBatch();
    await waitFor(() => updates.isNotEmpty);

    expect(events.appUpdateRequired, isTrue);
    expect(updates, hasLength(1));
  });

  group('ESC-25: the server minimum-build gate refuses an order for good', () {
    // The exact text the server sends (sync-protocol.md 1.41.0).
    const message = 'APP_UPDATE_REQUIRED: This version of the app is too old '
        'for orders. Update WeredaConnect to continue.';

    for (final action in ['create', 'update']) {
      test('on $action: rejected, reverted, not counted, flag raised',
          () async {
        final updates = <void>[];
        final flagSub = events.onAppUpdateRequired.listen(updates.add);
        addTearDown(flagSub.cancel);
        await enqueue('op-1', action: action);
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty && updates.isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        expect(reverts.single.$1.entityType, 'order');
        expect(reverts.single.$2, message);
        expect(await syncQueue.getFailedCount(), 0);
        expect(rejections().single.message, message);
        expect(
          syncRejectionErrorCode(
            entityType: 'order',
            action: action,
            message: message,
          ),
          AppErrorCode.appUpdateRequired,
        );
        expect(events.appUpdateRequired, isTrue);
      });
    }
  });

  // FUP-75: the gate runs first on every order operation, so an accepted one
  // proves this build passes it (a minimum raised by mistake, rolled back).
  group('FUP-75: an accepted order clears the app update flag', () {
    for (final status in ['success', 'duplicate']) {
      test('on $status', () async {
        events.reportAppUpdateRequired();
        final updates = <bool>[];
        final flagSub = events.onAppUpdateRequired.listen(updates.add);
        addTearDown(flagSub.cancel);
        await enqueue('op-1');
        replyWith([
          {'operationId': 'op-1', 'status': status, 'serverVersion': 3},
        ]);

        await executor.executeBatch();
        await waitFor(() => updates.isNotEmpty);

        expect(events.appUpdateRequired, isFalse);
        expect(updates, [false]);
      });
    }

    test('any other entity accepted leaves it set', () async {
      events.reportAppUpdateRequired();
      await enqueue(
        'op-1',
        entityType: 'trip',
        entityId: 'trip-1',
        action: 'create',
      );
      replyWith([
        {'operationId': 'op-1', 'status': 'success', 'serverVersion': 1},
      ]);

      await executor.executeBatch();
      await waitFor(() async => await syncQueue.getPendingCount() == 0);

      expect(await syncQueue.getPendingCount(), 0);
      expect(events.appUpdateRequired, isTrue);
    });
  });

  test(
      'part B: a revert handler that throws leaves the crop op counted as '
      'failed', () async {
    executor.dispose();
    executor = buildExecutor(
      securityEvents: events,
      onPermanentRejection: (op, message) async => throw StateError('boom'),
    );
    await enqueue(
      'op-1',
      entityType: 'crop_listing',
      entityId: 'crop-1',
      action: 'delete',
      data: '{"version":2}',
    );
    replyWith([error('op-1', 'CROP_HAS_ACTIVE_ORDERS: open orders')]);

    await executor.executeBatch();
    await waitFor(() => rejections().isNotEmpty);

    expect(await isRejected('op-1'), isTrue);
    expect((await syncQueue.getOperation('op-1'))!.reverted, isFalse);
    expect(await syncQueue.getFailedCount(), 1);
    expect(rejections(), hasLength(1));
  });

  // FUP-110 (sync-protocol.md 1.27.0, FRD-08): refusals no retry can pass
  // are never resent, so a reconnect does not score the caller again. The
  // honest apps never send them: not reverted, still counted, explained.
  group('FRD-08 refusals no retry can pass are permanent', () {
    for (final (entityType, entityId, action, message) in [
      (
        'crop_listing',
        'crop-1',
        'create',
        'CROP_UNAUTHORIZED: farmerId must match authenticated user.',
      ),
      (
        'crop_listing',
        'crop-1',
        'update',
        'CROP_UNAUTHORIZED: You can only update your own crop listings.',
      ),
      (
        'trip',
        'trip-1',
        'create',
        'TRIP_UNAUTHORIZED: truckerId must match authenticated user.',
      ),
      (
        'trip',
        'trip-1',
        'delete',
        'TRIP_UNAUTHORIZED: You can only delete your own trips.',
      ),
      (
        'delivery',
        'del-1',
        'update',
        'DELIVERY_UNAUTHORIZED: Only the buyer can confirm delivery.',
      ),
      (
        'buyer_intent',
        'intent-1',
        'create',
        'INTENT_UNAUTHORIZED: buyerId must match authenticated user.',
      ),
      (
        'rating',
        'rating-1',
        'create',
        'RATING_UNAUTHORIZED: raterId must match authenticated user.',
      ),
      (
        'message',
        'msg-1',
        'create',
        'MESSAGE_UNAUTHORIZED: senderId must match authenticated user.',
      ),
      (
        'user',
        'farmer-1',
        'update',
        'USER_PROFILE_UNAUTHORIZED: A user can only update their own '
            'profile.',
      ),
      (
        'crop_listing',
        'crop-1',
        'update',
        'CROP_VALIDATION: farmerId is immutable and cannot be changed on '
            'update.',
      ),
      (
        'trip',
        'trip-1',
        'update',
        'TRIP_VALIDATION: truckerPhone is immutable and cannot be changed on '
            'update.',
      ),
      (
        'delivery',
        'del-1',
        'update',
        'DELIVERY_VALIDATION: orderId is immutable and cannot be changed on '
            'update.',
      ),
    ]) {
      test('$entityType $action: ${message.split(':').first}', () async {
        await enqueue(
          'op-1',
          entityType: entityType,
          entityId: entityId,
          action: action,
          data: '{"version":2}',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0);
        await executor.syncNow();
        expect(syncPosts, 1, reason: 'never resent');
        expect(reverts, isEmpty);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isFalse);
        expect(await syncQueue.getFailedCount(), 1);
        expect(rejections().single.message, message);
        expect(
          syncRejectionErrorCode(
            entityType: entityType,
            action: action,
            message: message,
          ),
          AppErrorCode.changeNotSaved,
        );
      });
    }

    test('a refused background match event is permanent and not announced',
        () async {
      await enqueue(
        'op-1',
        entityType: 'match_event',
        entityId: 'match-1',
        action: 'create',
        data: '{"buyerId":"buyer-2"}',
      );
      replyWith([
        error(
          'op-1',
          'MATCH_EVENT_UNAUTHORIZED: buyerId must match authenticated user.',
        ),
      ]);

      await executor.executeBatch();
      await Future<void>.delayed(Duration.zero);

      expect(await isRejected('op-1'), isTrue);
      expect(rejections(), isEmpty);
    });

    for (final (entityType, entityId, message) in [
      // CROP_VALIDATION, TRIP_VALIDATION (1.72.0, FUP-74) and
      // DELIVERY_VALIDATION (1.73.0, FUP-553) are permanent; a party's
      // profile has its own code, which retries.
      (
        'delivery',
        'del-1',
        'DELIVERY_PROFILE_UNAVAILABLE: The farmer profile could not be read. '
            'Please try again later.',
      ),
      // Not an _UNAUTHORIZED code, only text that contains the word.
      ('delivery', 'del-1', 'Delivery update was UNAUTHORIZED somehow.'),
      // A role gate also answers a token without the role claim (a client
      // set-up problem): the same operation passes with the right token.
      (
        'crop_listing',
        'crop-1',
        'CROP_UNAUTHORIZED: Only farmers can create crop listings.',
      ),
      (
        'trip',
        'trip-1',
        'TRIP_UNAUTHORIZED: Only truckers can create trip listings.',
      ),
      (
        'buyer_intent',
        'intent-1',
        'INTENT_UNAUTHORIZED: Only buyers can create purchase intents.',
      ),
      (
        'rating',
        'rating-1',
        'RATING_UNAUTHORIZED: Only buyers can rate counterparties.',
      ),
    ]) {
      test('$entityType "${message.split(':').first}" keeps retrying',
          () async {
        await enqueue(
          'op-1',
          entityType: entityType,
          entityId: entityId,
          action: 'create',
        );
        replyWith([error('op-1', message)]);

        await executor.executeBatch();

        final op = await syncQueue.getOperation('op-1');
        expect(op!.status, SyncStatus.pending);
        expect(op.retryCount, 1);
        expect(reverts, isEmpty);
      });
    }
  });

  // FUP-546 (sync-protocol.md 1.78.0, rating-api.md 1.9.0): a rating refused
  // for its order is never resent. The handler removes the phone's copy, the
  // rating leaves the "Sync failed" count, and the user is told why.
  group('RATING_FORBIDDEN is permanent and removes the rating', () {
    for (final (message, code) in [
      (
        'RATING_FORBIDDEN: This order is in dispute and cannot be rated.',
        AppErrorCode.ratingInDispute,
      ),
      (
        'RATING_FORBIDDEN: You can only rate a delivered order (delivered, '
            'disbursing or settled).',
        AppErrorCode.ratingNotDelivered,
      ),
      // FRD-08: the honest app never sends it; permanent as before, now
      // removed too.
      (
        'RATING_FORBIDDEN: You can only rate your own orders.',
        AppErrorCode.changeNotSaved,
      ),
      // WC-281 (lite-mode.md section 9): over the rater's daily cap. Not
      // stored, so it is removed and the user rates again another day.
      (
        "RATING_RATE_LIMITED: You have reached today's limit of ratings. "
            'Try again tomorrow.',
        AppErrorCode.ratingRateLimited,
      ),
    ]) {
      test(message, () async {
        await enqueue(
          'op-1',
          entityType: 'rating',
          entityId: 'order-1:farmer-2',
          action: 'create',
          data: '{"stars":4,"version":1}',
        );
        replyWith([error('op-1', message)]);

        final result = await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        expect(result.failed, 1);
        expect(await isRejected('op-1'), isTrue);
        expect(await syncQueue.retryFailed(), 0, reason: 'never resent');
        expect(reverts, hasLength(1));
        expect(reverts.single.$1.entityType, 'rating');
        expect(reverts.single.$1.entityId, 'order-1:farmer-2');
        expect(reverts.single.$2, message);
        expect((await syncQueue.getOperation('op-1'))!.reverted, isTrue);
        expect(await syncQueue.getFailedCount(), 0);
        final event = rejections().single;
        expect(event.entityType, 'rating');
        expect(event.message, message);
        expect(
          syncRejectionErrorCode(
            entityType: 'rating',
            action: 'create',
            message: message,
          ),
          code,
        );
      });
    }

    test('a payment that could not be read keeps retrying', () async {
      const message =
          "The order's payment could not be read. Please try again later.";
      await enqueue(
        'op-1',
        entityType: 'rating',
        entityId: 'order-1:farmer-2',
        action: 'create',
      );
      replyWith([error('op-1', message)]);

      await executor.executeBatch();

      final op = await syncQueue.getOperation('op-1');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 1);
      expect(reverts, isEmpty);
    });
  });

  // FUP-570 (sync-protocol.md 1.78.0): a create refused for a profile
  // without a name keeps retrying (a retry passes once the name is there),
  // is explained once, when its last retry is spent, and gets its retries
  // back once a profile edit saved a name.
  group('a profile without a name', () {
    const cropMessage = 'CROP_PROFILE_INCOMPLETE: Add your name to your '
        'profile before creating a listing.';

    Future<void> spendRetries(String message) async {
      replyWith([error('op-1', message)]);
      for (var attempt = 1; attempt <= SyncQueue.maxRetries; attempt++) {
        await executor.executeBatch();
      }
    }

    for (final (entityType, entityId, message) in [
      ('crop_listing', 'crop-1', cropMessage),
      (
        'trip',
        'trip-1',
        'TRIP_PROFILE_INCOMPLETE: Add your name to your profile before '
            'creating a listing.',
      ),
      (
        'order',
        'order-1',
        'ORDER_PROFILE_INCOMPLETE: Add your name to your profile before '
            'placing an order.',
      ),
      (
        'delivery',
        'del-1',
        'DELIVERY_PROFILE_INCOMPLETE: The farmer has no name on their '
            'profile. Ask them to add one before creating a delivery.',
      ),
    ]) {
      test('$entityType: told once, when its retries run out', () async {
        await enqueue(
          'op-1',
          entityType: entityType,
          entityId: entityId,
          action: 'create',
        );
        replyWith([error('op-1', message)]);

        for (var attempt = 1; attempt < SyncQueue.maxRetries; attempt++) {
          await executor.executeBatch();
          await Future<void>.delayed(Duration.zero);
          expect(rejections(), isEmpty, reason: 'attempt $attempt');
        }
        await executor.executeBatch();
        await waitFor(() => rejections().isNotEmpty);

        final op = await syncQueue.getOperation('op-1');
        expect(op!.status, SyncStatus.failed);
        expect(SyncQueue.isRejected(op), isFalse, reason: 'not for good');
        expect(reverts, isEmpty, reason: 'the local row stays');
        final event = rejections().single;
        expect(event.entityType, entityType);
        expect(event.entityId, entityId);
        expect(event.message, message);
        expect(event.userId, 'farmer-1');

        // Out of retries it is not sent again, so not told again; a
        // reconnect resends it.
        await executor.executeBatch();
        await Future<void>.delayed(Duration.zero);
        expect(rejections(), hasLength(1));
        expect(await syncQueue.retryFailed(), 1);
      });
    }

    test('told once while the app runs, again only after a name is saved',
        () async {
      await enqueue(
        'op-1',
        entityType: 'crop_listing',
        entityId: 'crop-1',
        action: 'create',
      );
      await spendRetries(cropMessage);
      await waitFor(() => rejections().isNotEmpty);
      expect(rejections(), hasLength(1));

      // A reconnect gives the retries back; they run out again, untold.
      expect(await syncQueue.retryFailed(), 1);
      await spendRetries(cropMessage);
      await Future<void>.delayed(Duration.zero);
      expect(
        (await syncQueue.getOperation('op-1'))!.status,
        SyncStatus.failed,
      );
      expect(rejections(), hasLength(1));

      // A saved name clears what was told: a refusal after it is told.
      await enqueue(
        'op-name',
        entityType: 'user',
        entityId: 'farmer-1',
        data: '{"displayName":"Abebe Kebede"}',
      );
      replyWith([
        {'operationId': 'op-name', 'status': 'success', 'serverVersion': 2},
      ]);
      await executor.executeBatch();
      await spendRetries(cropMessage);
      await waitFor(() => rejections().length == 2);
      expect(rejections().last.entityId, 'crop-1');
    });

    test('a profile that could not be read is not told', () async {
      await enqueue(
        'op-1',
        entityType: 'crop_listing',
        entityId: 'crop-1',
        action: 'create',
      );
      await spendRetries(
        'CROP_PROFILE_UNAVAILABLE: Your profile could not be read. Please try '
        'again later.',
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        (await syncQueue.getOperation('op-1'))!.status,
        SyncStatus.failed,
      );
      expect(rejections(), isEmpty);
    });

    test('a saved name gives the waiting creates their retries back', () async {
      await enqueue(
        'op-1',
        entityType: 'crop_listing',
        entityId: 'crop-1',
        action: 'create',
      );
      await spendRetries(cropMessage);
      expect(
        (await syncQueue.getOperation('op-1'))!.status,
        SyncStatus.failed,
      );

      await enqueue(
        'op-name',
        entityType: 'user',
        entityId: 'farmer-1',
        data: '{"displayName":"Abebe Kebede"}',
      );
      replyWith([
        {'operationId': 'op-name', 'status': 'success', 'serverVersion': 2},
      ]);
      await executor.executeBatch();

      final op = await syncQueue.getOperation('op-1');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 0);
    });

    test('a profile edit without a name gives nothing back', () async {
      await enqueue(
        'op-1',
        entityType: 'crop_listing',
        entityId: 'crop-1',
        action: 'create',
      );
      await spendRetries(cropMessage);

      await enqueue(
        'op-language',
        entityType: 'user',
        entityId: 'farmer-1',
        data: '{"preferredLanguage":"am"}',
      );
      replyWith([
        {'operationId': 'op-language', 'status': 'success'},
      ]);
      await executor.executeBatch();

      expect(
        (await syncQueue.getOperation('op-1'))!.status,
        SyncStatus.failed,
      );
    });

    test(
        'a refusal answered before the name in the same batch is not told; '
        'it goes again', () async {
      await enqueue(
        'op-1',
        entityType: 'crop_listing',
        entityId: 'crop-1',
        action: 'create',
      );
      replyWith([error('op-1', cropMessage)]);
      for (var attempt = 1; attempt < SyncQueue.maxRetries; attempt++) {
        await executor.executeBatch();
      }
      await enqueue(
        'op-name',
        entityType: 'user',
        entityId: 'farmer-1',
        data: '{"displayName":"Abebe Kebede"}',
      );
      replyWith([
        error('op-1', cropMessage),
        {'operationId': 'op-name', 'status': 'success', 'serverVersion': 2},
      ]);

      await executor.executeBatch();
      await Future<void>.delayed(Duration.zero);

      expect(sentOperationIds.last, ['op-1', 'op-name']);
      expect(rejections(), isEmpty);
      final op = await syncQueue.getOperation('op-1');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 0);
    });
  });

  // FUP-406 (sync-protocol.md 1.78.0): a refusal the phone can mend once goes
  // back to pending; a hook that says no, or throws, leaves it to the rules.
  group('a refusal recovery hook', () {
    const refused = 'DELIVERY_PHOTO_MISSING: The photo was not uploaded.';

    Future<void> enqueuePhoto([String operationId = 'op-photo']) => enqueue(
          operationId,
          entityType: 'delivery_photo',
          entityId: 'delivery-1#$operationId',
          action: 'create',
          data: '{"photoRef":"uploads/photos/delivery-1/pickup-1.webp"}',
        );

    test('a mended refusal stays pending without using a retry', () async {
      final asked = <(String, String)>[];
      executor.dispose();
      executor = buildExecutor(
        securityEvents: events,
        recoverRefused: (op, message) async {
          asked.add((op.operationId, message));
          return true;
        },
      );
      await enqueuePhoto();
      replyWith([error('op-photo', refused)]);

      final result = await executor.executeBatch();

      expect(asked, [('op-photo', refused)]);
      final op = await syncQueue.getOperation('op-photo');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 0);
      expect(await isRejected('op-photo'), isFalse);
      expect(result.deferred, 1);
      expect(result.failed, 0);
      expect(reverts, isEmpty);
      expect(rejections(), isEmpty);
    });

    test('a hook that says no or throws leaves the refusal final', () async {
      final answers = <String, Future<bool> Function()>{
        'op-no': () async => false,
        'op-throws': () async => throw StateError('disk full'),
      };
      for (final MapEntry(key: id, value: answer) in answers.entries) {
        executor.dispose();
        executor = buildExecutor(
          securityEvents: events,
          recoverRefused: (_, __) => answer(),
        );
        await enqueuePhoto(id);
        replyWith([error(id, refused)]);

        await executor.executeBatch();

        expect(await isRejected(id), isTrue, reason: id);
      }
    });

    test('a success or a deferral never asks the hook', () async {
      var asked = 0;
      executor.dispose();
      executor = buildExecutor(
        securityEvents: events,
        recoverRefused: (_, __) async {
          asked++;
          return true;
        },
      );
      await enqueue('op-a');
      await enqueue('op-b', entityId: 'order-2');
      replyWith([
        {'operationId': 'op-a', 'status': 'success'},
        {
          'operationId': 'op-b',
          'status': 'deferred',
          'message': 'ORDER_PENDING: later.',
        },
      ]);

      await executor.executeBatch();

      expect(asked, 0);
    });
  });

  // FUP-546 review (sync-protocol.md 1.78.0): the server can answer
  // "not delivered" to a rating that will pass (a confirm it held back in
  // the same batch, its eventually consistent order read). While the phone
  // holds that the order is or is about to be delivered, the rating is
  // retried and kept, as before 1.78.0.
  group('a rating refused as not delivered', () {
    const notDelivered = 'RATING_FORBIDDEN: You can only rate a delivered '
        'order (delivered, disbursing or settled).';
    const inDispute =
        'RATING_FORBIDDEN: This order is in dispute and cannot be rated.';
    const deliveryId = 'del-1';
    const ratingId = 'order-1:farmer-1';
    late IsarMarketplaceSync sync;

    setUp(() {
      sync = IsarMarketplaceSync(api: _MockApiClient(), isar: isar);
      executor.dispose();
      executor = buildExecutor(
        securityEvents: events,
        onPermanentRejection: (op, message) async {
          reverts.add((op, message));
          await sync.revertRejected(op, message);
        },
        ratingAwaitsDelivery: sync.ratingAwaitsDelivery,
      );
    });

    Future<void> putDelivery(DeliveryStatus status) => isar.writeTxn(() async {
          await isar.deliverys.put(
            Delivery()
              ..deliveryId = deliveryId
              ..orderId = 'order-1'
              ..tripId = 'trip-1'
              ..listingId = 'listing-1'
              ..farmerId = 'farmer-1'
              ..farmerName = 'Farmer'
              ..truckerId = 'trucker-1'
              ..truckerName = 'Trucker'
              ..buyerId = 'buyer-1'
              ..buyerName = 'Buyer'
              ..qrToken = 'qr'
              ..status = status
              ..createdAt = DateTime.utc(2026, 11)
              ..updatedAt = DateTime.utc(2026, 11)
              ..version = 2,
          );
        });

    /// The buyer rated: the phone's rating and its queued create.
    Future<void> rate() async {
      await isar.writeTxn(() async {
        await isar.ratings.put(
          Rating()
            ..ratingId = ratingId
            ..orderId = 'order-1'
            ..raterId = 'buyer-1'
            ..rateeId = 'farmer-1'
            ..rateeRole = 'farmer'
            ..stars = 4
            ..createdAt = DateTime.utc(2026, 11)
            ..updatedAt = DateTime.utc(2026, 11)
            ..version = 1,
        );
      });
      await enqueue(
        'op-rating',
        entityType: 'rating',
        entityId: ratingId,
        action: 'create',
        data: '{"orderId":"order-1","stars":4}',
      );
    }

    Future<void> enqueueConfirm() => enqueue(
          'op-confirm',
          entityType: 'delivery',
          entityId: deliveryId,
          data: '{"status":"delivered","version":2}',
        );

    Future<bool> ratingKept() async =>
        await isar.ratings.filter().ratingIdEqualTo(ratingId).findFirst() !=
        null;

    test('behind a confirm held back in the same batch: kept and retried',
        () async {
      // The confirm is saved on the phone, so the live trip offers Rate.
      await putDelivery(DeliveryStatus.delivered);
      await enqueueConfirm();
      await rate();
      replyWith([
        {
          'operationId': 'op-confirm',
          'status': 'deferred',
          'message': 'DELIVERY_NONCE_PENDING: Waiting for the pickup code.',
        },
        error('op-rating', notDelivered),
      ]);

      await executor.executeBatch();
      await Future<void>.delayed(Duration.zero);

      final op = await syncQueue.getOperation('op-rating');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 1);
      expect(SyncQueue.isRejected(op), isFalse);
      expect(await ratingKept(), isTrue);
      expect(reverts, isEmpty);
      expect(rejections(), isEmpty, reason: 'not told');

      // The confirm lands, then the rating.
      replyWith([
        {'operationId': 'op-confirm', 'status': 'success', 'serverVersion': 3},
        {'operationId': 'op-rating', 'status': 'success', 'serverVersion': 1},
      ]);
      await executor.executeBatch();
      expect(
        (await syncQueue.getOperation('op-rating'))!.status,
        SyncStatus.synced,
      );
      expect(await ratingKept(), isTrue);
    });

    test("the server's stale order read after a confirm that landed: kept",
        () async {
      await putDelivery(DeliveryStatus.delivered);
      await enqueueConfirm();
      await syncQueue.markAsSynced('op-confirm');
      await rate();
      replyWith([error('op-rating', notDelivered)]);

      await executor.executeBatch();
      await Future<void>.delayed(Duration.zero);

      final op = await syncQueue.getOperation('op-rating');
      expect(op!.status, SyncStatus.pending);
      expect(op.retryCount, 1);
      expect(await ratingKept(), isTrue);
      expect(rejections(), isEmpty);
    });

    test('after the confirm was refused and reverted: removed and told',
        () async {
      // The refused confirm went back to the server's delivery.
      await putDelivery(DeliveryStatus.inTransit);
      await enqueueConfirm();
      await syncQueue.markAsRejected('op-confirm');
      await rate();
      replyWith([error('op-rating', notDelivered)]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-rating'), isTrue);
      expect(await ratingKept(), isFalse);
      expect(
        (await syncQueue.getOperation('op-rating'))!.reverted,
        isTrue,
      );
      final event = rejections().single;
      expect(
        syncRejectionErrorCode(
          entityType: event.entityType,
          action: 'create',
          message: event.message,
        ),
        AppErrorCode.ratingNotDelivered,
      );
    });

    test('a dispute is final even with the delivery confirmed here', () async {
      await putDelivery(DeliveryStatus.delivered);
      await rate();
      replyWith([error('op-rating', inDispute)]);

      await executor.executeBatch();
      await waitFor(() => rejections().isNotEmpty);

      expect(await isRejected('op-rating'), isTrue);
      expect(await ratingKept(), isFalse);
    });

    test('a check that throws keeps the rating', () async {
      executor.dispose();
      executor = buildExecutor(
        securityEvents: events,
        ratingAwaitsDelivery: (_) async => throw StateError('isar closed'),
      );
      await rate();
      replyWith([error('op-rating', notDelivered)]);

      await executor.executeBatch();

      final op = await syncQueue.getOperation('op-rating');
      expect(op!.status, SyncStatus.pending);
      expect(SyncQueue.isRejected(op), isFalse);
      expect(reverts, isEmpty);
    });
  });
}
