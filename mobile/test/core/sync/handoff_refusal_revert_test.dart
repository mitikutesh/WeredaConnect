import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:isar/isar.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/database/schemas/crop_listing.dart';
import 'package:wereda_connect/core/database/schemas/delivery.dart';
import 'package:wereda_connect/core/database/schemas/message.dart';
import 'package:wereda_connect/core/database/schemas/order.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/core/sync/connectivity_monitor.dart';
import 'package:wereda_connect/core/sync/isar_marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_executor.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/delivery_verification/data/repositories/delivery_repository.dart';
import 'package:wereda_connect/features/order/presentation/widgets/action_needed_list.dart';

import '../../helpers/wait_for.dart';

class _OnlineSource implements ConnectivitySource {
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

class _MockApiClient extends Mock implements ApiClient {}

const _deliveryId = '7c9e6679-7425-40de-944b-e07fc1f90ae7';

/// FUP-439 on the phone, the whole chain: the trucker's pickup is queued with
/// the drop-off code registration the scan screen queues behind it (ESC-35),
/// the server refuses the pickup for its GPS and holds the registration back
/// while the delivery is pending. The queue, the revert and the delivery row
/// together must end with the server's `pending` on the phone, nothing left
/// to resend and nothing counted as "Sync failed". Before FUP-439 the code
/// was retried; with it permanent but the registration still waiting, the
/// revert skipped the delivery and the phone kept `pickedUp`. FUP-456 adds
/// the trucker's "Mark in transit" queued behind the pickup, which the server
/// answers with a retried `DELIVERY_INVALID_TRANSITION` and which held the
/// revert back the same way, so the phone stayed `inTransit`.
void main() {
  late Isar isar;
  late Directory tempDir;
  late SyncQueue queue;
  late DeliveryRepository deliveries;
  late _OnlineSource source;
  late Dio dio;
  late DioAdapter adapter;
  late ConnectivityMonitor monitor;
  late SecurityEvents events;
  late List<SecurityEvent> emitted;
  late StreamSubscription<SecurityEvent> sub;
  late _MockApiClient api;
  late SyncExecutor executor;
  late int syncPosts;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('handoff_refusal_test_');
    isar = await Isar.open(
      [
        OrderSchema,
        DeliverySchema,
        SyncOperationSchema,
        MessageSchema,
        CropListingSchema,
        TripSchema,
      ],
      directory: tempDir.path,
      name: 'handoff_refusal_${DateTime.now().microsecondsSinceEpoch}',
    );
    queue = SyncQueue(isar);
    deliveries = DeliveryRepository(isar: isar, syncQueue: queue);
    source = _OnlineSource();
    dio = Dio(BaseOptions(baseUrl: 'https://api.test.com'));
    adapter = DioAdapter(dio: dio);
    syncPosts = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/sync') syncPosts++;
          handler.next(options);
        },
      ),
    );
    monitor = ConnectivityMonitor(source: source, dio: dio);
    events = SecurityEvents.forTesting();
    emitted = [];
    sub = events.events.listen(emitted.add);
    api = _MockApiClient();
    executor = SyncExecutor(
      syncQueue: queue,
      connectivityMonitor: monitor,
      dio: dio,
      clientId: 'mobile-1',
      securityEvents: events,
      onPermanentRejection:
          IsarMarketplaceSync(api: api, isar: isar).revertRejected,
    );

    await isar.writeTxn(
      () => isar.deliverys.put(
        Delivery()
          ..deliveryId = _deliveryId
          ..tripId = 'trip-1'
          ..listingId = 'listing-1'
          ..farmerId = 'farmer-1'
          ..farmerName = 'Farmer'
          ..truckerId = 'trucker-1'
          ..truckerName = 'Trucker'
          ..buyerId = 'buyer-1'
          ..buyerName = 'Buyer'
          ..qrToken = 'qr'
          ..status = DeliveryStatus.pending
          ..createdAt = DateTime.utc(2026, 11, 12)
          ..updatedAt = DateTime.utc(2026, 11, 12)
          ..version = 1,
      ),
    );
    when(() => api.get<Map<String, dynamic>>('/deliveries/$_deliveryId'))
        .thenAnswer(
      (_) async => {
        'delivery': {
          'deliveryId': _deliveryId,
          'farmerId': 'farmer-1',
          'truckerId': 'trucker-1',
          'buyerId': 'buyer-1',
          'status': 'pending',
          'version': 1,
        },
      },
    );
  });

  tearDown(() async {
    await sub.cancel();
    executor.dispose();
    monitor.dispose();
    await source.controller.close();
    queue.dispose();
    await isar.close(deleteFromDisk: true);
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<Delivery> loadDelivery() async => (await isar.deliverys
      .filter()
      .deliveryIdEqualTo(_deliveryId)
      .findFirst())!;

  test(
      "a pickup refused for its GPS puts the trucker's phone back to pending, "
      'with the drop-off code behind it', () async {
    await deliveries.confirmPickup(
      deliveryId: _deliveryId,
      truckerId: 'trucker-1',
      gpsPickup: LatLng()
        ..latitude = 9.1
        ..longitude = 38.7,
      scannedQrNonce: 'n',
    );
    // The scan screen's PickupConfirmed queues the trucker's drop-off code.
    await deliveries.persistDropoffQrNonce(
      deliveryId: _deliveryId,
      nonce: 'd.abc',
      truckerId: 'trucker-1',
    );
    expect((await loadDelivery()).status, DeliveryStatus.pickedUp);

    final ops = await queue.waitingOperationsFor('delivery', _deliveryId);
    expect(ops, hasLength(2));
    final pickup = ops.firstWhere((op) => op.data.contains('pickedUp'));
    final registration =
        ops.firstWhere((op) => op.data.contains('dropoffQrNonce'));
    const refusal = 'DELIVERY_GPS_PROXIMITY: pickup_far: Pickup GPS is 11.1km '
        'from listing location (max 5km).';
    adapter.onPost(
      '/sync',
      (server) => server.reply(200, {
        'syncBatchId': 'b',
        'results': [
          {
            'operationId': pickup.operationId,
            'status': 'error',
            'message': refusal,
          },
          {
            'operationId': registration.operationId,
            'status': 'deferred',
            'message': 'DELIVERY_NONCE_PENDING: Waiting for the pickup to '
                'sync. Will retry automatically.',
          },
        ],
      }),
      data: Matchers.any,
    );

    await executor.executeBatch();
    await waitFor(() => emitted.whereType<SyncOperationRejected>().isNotEmpty);

    final delivery = await loadDelivery();
    expect(delivery.status, DeliveryStatus.pending);
    expect(delivery.version, 1);
    expect(await queue.waitingOperationsFor('delivery', _deliveryId), isEmpty);
    expect(await queue.getFailedCount(), 0);
    expect(
      emitted.whereType<SyncOperationRejected>().single.message,
      refusal,
    );
    // A reconnect sends nothing.
    await executor.syncNow();
    expect(syncPosts, 1);
  });

  test(
      'a pickup refused for its GPS with "Mark in transit" queued behind it '
      'puts the phone back to pending and sends the mark no more', () async {
    await deliveries.confirmPickup(
      deliveryId: _deliveryId,
      truckerId: 'trucker-1',
      gpsPickup: LatLng()
        ..latitude = 9.1
        ..longitude = 38.7,
      scannedQrNonce: 'n',
    );
    // Idempotency keys have millisecond resolution.
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await deliveries.persistDropoffQrNonce(
      deliveryId: _deliveryId,
      nonce: 'd.abc',
      truckerId: 'trucker-1',
    );
    await Future<void>.delayed(const Duration(milliseconds: 2));
    // Still offline, the trucker drives off.
    await deliveries.markInTransit(
      deliveryId: _deliveryId,
      truckerId: 'trucker-1',
    );
    expect((await loadDelivery()).status, DeliveryStatus.inTransit);

    final ops = await queue.waitingOperationsFor('delivery', _deliveryId);
    expect(ops, hasLength(3));
    final pickup = ops.firstWhere((op) => op.data.contains('pickedUp'));
    final registration =
        ops.firstWhere((op) => op.data.contains('dropoffQrNonce'));
    final mark = ops.firstWhere((op) => op.data.contains('inTransit'));
    // Sent at the pickup's version plus one.
    expect(mark.data, contains('"version":2'));
    const refusal = 'DELIVERY_GPS_PROXIMITY: pickup_far: Pickup GPS is 11.1km '
        'from listing location (max 5km).';
    adapter.onPost(
      '/sync',
      (server) => server.reply(200, {
        'syncBatchId': 'b',
        'results': [
          {
            'operationId': pickup.operationId,
            'status': 'error',
            'message': refusal,
          },
          {
            'operationId': registration.operationId,
            'status': 'deferred',
            'message': 'DELIVERY_NONCE_PENDING: Waiting for the pickup to '
                'sync. Will retry automatically.',
          },
          {
            'operationId': mark.operationId,
            'status': 'error',
            'message': 'DELIVERY_INVALID_TRANSITION: Cannot transition from '
                "'pending' to 'inTransit'.",
          },
        ],
      }),
      data: Matchers.any,
    );

    await executor.executeBatch();
    await waitFor(() => emitted.whereType<SyncOperationRejected>().isNotEmpty);

    final delivery = await loadDelivery();
    expect(delivery.status, DeliveryStatus.pending);
    expect(delivery.version, 1);
    expect(
      SyncQueue.isRejected((await queue.getOperation(mark.operationId))!),
      isTrue,
    );
    expect(await queue.waitingOperationsFor('delivery', _deliveryId), isEmpty);
    expect(await queue.getFailedCount(), 0);
    // Told once, with the pickup's own text.
    expect(
      emitted.whereType<SyncOperationRejected>().single.message,
      refusal,
    );
    // A reconnect sends nothing.
    expect(await queue.retryFailed(), 0);
    await executor.syncNow();
    expect(syncPosts, 1);
  });

  // FUP-672: the refusal arrives, then the phone loses the network before
  // the revert reads the delivery back. Before, only the version went back
  // and the phone kept pickedUp, so Home hid "I have arrived" until a later
  // delivery pull. The server holds pending, and the phone says so at once.
  test(
      'a pickup refused for its GPS whose revert read fails is pending at '
      'once, and Home offers "I have arrived" again (FUP-672)', () async {
    await deliveries.confirmPickup(
      deliveryId: _deliveryId,
      truckerId: 'trucker-1',
      gpsPickup: LatLng()
        ..latitude = 9.1
        ..longitude = 38.7,
      scannedQrNonce: 'n',
    );
    final pickup =
        (await queue.waitingOperationsFor('delivery', _deliveryId)).single;
    when(() => api.get<Map<String, dynamic>>('/deliveries/$_deliveryId'))
        .thenThrow(const NetworkException());
    const refusal = 'DELIVERY_GPS_PROXIMITY: pickup_far: Pickup GPS is 11.1km '
        'from listing location (max 5km).';
    adapter.onPost(
      '/sync',
      (server) => server.reply(200, {
        'syncBatchId': 'b',
        'results': [
          {
            'operationId': pickup.operationId,
            'status': 'error',
            'message': refusal,
          },
        ],
      }),
      data: Matchers.any,
    );

    await executor.executeBatch();
    await waitFor(() => emitted.whereType<SyncOperationRejected>().isNotEmpty);

    final delivery = await loadDelivery();
    expect(delivery.status, DeliveryStatus.pending);
    expect(delivery.version, 1);
    expect(await queue.getFailedCount(), 0);

    // Home's Action needed card reads that status (FUP-411, _pastPickup).
    final now = DateTime.now().toUtc();
    final order = Order()
      ..orderId = 'order-1'
      ..listingId = 'listing-1'
      ..buyerId = 'buyer-1'
      ..farmerId = 'farmer-1'
      ..buyerName = 'Buyer'
      ..farmerName = 'Farmer'
      ..cropType = 'teff'
      ..quantity = 500
      ..pricePerUnit = 45
      ..totalPrice = 22500
      ..status = OrderStatus.accepted
      ..createdAt = DateTime.utc(2026, 11, 10)
      ..version = 4
      ..tripId = 'trip-1'
      ..truckerId = 'trucker-1'
      ..fulfillment = 'trucker'
      ..farmerResponse = 'accepted'
      ..truckerResponse = 'accepted'
      ..pickupDate = now.subtract(const Duration(hours: 2))
      ..pickupDeadlineAt = now.add(const Duration(hours: 6))
      ..pickupJudgement = 'pending';
    final items = actionNeededItems(
      orders: [order],
      userId: 'trucker-1',
      role: UserRole.trucker,
      liveDeliveries: {order.orderId: delivery.status},
      now: now,
    );
    expect(items.single.kind, ActionNeededKind.checkInAtFarm);
  });

  const gpsRefusal = 'DELIVERY_GPS_PROXIMITY: pickup_far: Pickup GPS is '
      '11.1km from listing location (max 5km).';
  const fromPending = 'DELIVERY_INVALID_TRANSITION: Cannot transition from '
      "'pending' to 'inTransit'.";

  Future<void> queuePickupAndCode() async {
    await deliveries.confirmPickup(
      deliveryId: _deliveryId,
      truckerId: 'trucker-1',
      gpsPickup: LatLng()
        ..latitude = 9.1
        ..longitude = 38.7,
      scannedQrNonce: 'n',
    );
    // Idempotency keys have millisecond resolution.
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await deliveries.persistDropoffQrNonce(
      deliveryId: _deliveryId,
      nonce: 'd.abc',
      truckerId: 'trucker-1',
    );
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }

  Future<void> markInTransit() => deliveries.markInTransit(
        deliveryId: _deliveryId,
        truckerId: 'trucker-1',
      );

  /// Answers each `/sync` with [answer] applied to the operations sent.
  void answerSync(
    List<Map<String, dynamic>> Function(List<dynamic> sent) answer,
  ) {
    adapter.onPost(
      '/sync',
      (server) => server.replyCallback(200, (options) {
        final body = options.data as Map<String, dynamic>;
        return {
          'syncBatchId': body['syncBatchId'],
          'results': answer(body['operations'] as List<dynamic>),
        };
      }),
      data: Matchers.any,
    );
  }

  Map<String, dynamic> answerFor(dynamic sent) {
    final op = sent as Map<String, dynamic>;
    final data = op['data'];
    final dataText = data is Map ? data.toString() : '$data';
    if (dataText.contains('pickedUp')) {
      return {
        'operationId': op['operationId'],
        'status': 'error',
        'message': gpsRefusal,
      };
    }
    if (dataText.contains('dropoffQrNonce')) {
      return {
        'operationId': op['operationId'],
        'status': 'deferred',
        'message': 'DELIVERY_NONCE_PENDING: Waiting for the pickup to sync. '
            'Will retry automatically.',
      };
    }
    return {
      'operationId': op['operationId'],
      'status': 'error',
      'message': fromPending,
    };
  }

  test(
      '"Mark in transit" tapped while the refused pickup is being undone is '
      'refused with it on its next send: pending, not resent, not failed '
      '(FUP-493)', () async {
    await queuePickupAndCode();
    // The trucker taps "Mark in transit" while the revert reads the
    // delivery, after the queue looked for operations behind the pickup.
    var tapped = false;
    when(() => api.get<Map<String, dynamic>>('/deliveries/$_deliveryId'))
        .thenAnswer((_) async {
      if (!tapped) {
        tapped = true;
        await markInTransit();
      }
      return {
        'delivery': {
          'deliveryId': _deliveryId,
          'farmerId': 'farmer-1',
          'truckerId': 'trucker-1',
          'buyerId': 'buyer-1',
          'status': 'pending',
          'version': 1,
        },
      };
    });
    answerSync((sent) => [for (final op in sent) answerFor(op)]);

    await executor.executeBatch();
    await waitFor(() => emitted.whereType<SyncOperationRejected>().isNotEmpty);
    // The revert met the new mark and left the phone as it was.
    expect(tapped, isTrue);
    expect((await loadDelivery()).status, DeliveryStatus.inTransit);
    final waiting = await queue.waitingOperationsFor('delivery', _deliveryId);
    expect(waiting, hasLength(1));
    final mark = waiting.single;

    await executor.executeBatch();

    final delivery = await loadDelivery();
    expect(delivery.status, DeliveryStatus.pending);
    expect(delivery.version, 1);
    expect(
      SyncQueue.isRejected((await queue.getOperation(mark.operationId))!),
      isTrue,
    );
    expect(await queue.waitingOperationsFor('delivery', _deliveryId), isEmpty);
    expect(await queue.getFailedCount(), 0);
    // Told once, with the pickup's own text.
    expect(
      emitted.whereType<SyncOperationRejected>().single.message,
      gpsRefusal,
    );
    expect(await queue.retryFailed(), 0);
    await executor.syncNow();
    expect(syncPosts, 2);
  });

  test(
      '"Mark in transit" left waiting by an app killed after the pickup was '
      'refused, before it was settled, is refused with it: pending, not '
      'resent, not failed (FUP-493)', () async {
    await queuePickupAndCode();
    await markInTransit();
    final ops = await queue.waitingOperationsFor('delivery', _deliveryId);
    expect(ops, hasLength(3));
    final pickup = ops.firstWhere((op) => op.data.contains('pickedUp'));
    final registration =
        ops.firstWhere((op) => op.data.contains('dropoffQrNonce'));
    final mark = ops.firstWhere((op) => op.data.contains('inTransit'));
    // The pickup's refusal was written, then the app died: nothing behind
    // it was rejected and the phone was never put back.
    await queue.markAsRejected(pickup.operationId);
    expect((await loadDelivery()).status, DeliveryStatus.inTransit);
    answerSync((sent) => [for (final op in sent) answerFor(op)]);

    await executor.executeBatch();

    final delivery = await loadDelivery();
    expect(delivery.status, DeliveryStatus.pending);
    expect(delivery.version, 1);
    for (final op in [mark, registration]) {
      expect(
        SyncQueue.isRejected((await queue.getOperation(op.operationId))!),
        isTrue,
      );
    }
    expect(await queue.waitingOperationsFor('delivery', _deliveryId), isEmpty);
    expect(await queue.getFailedCount(), 0);
    // The pickup's refusal is what the user is told; nothing new here.
    expect(emitted.whereType<SyncOperationRejected>(), isEmpty);
    expect(await queue.retryFailed(), 0);
    await executor.syncNow();
    expect(syncPosts, 1);
  });

  test(
      'a status change refused from pending with no refused pickup before it '
      'is retried as before (FUP-493)', () async {
    await isar.writeTxn(() async {
      final row = await loadDelivery();
      await isar.deliverys.put(row..status = DeliveryStatus.pickedUp);
    });
    await markInTransit();
    final mark =
        (await queue.waitingOperationsFor('delivery', _deliveryId)).single;
    answerSync((sent) => [for (final op in sent) answerFor(op)]);

    await executor.executeBatch();

    final stored = (await queue.getOperation(mark.operationId))!;
    // A retried failure, as before: one try used, not rejected.
    expect(SyncQueue.isRejected(stored), isFalse);
    expect(stored.retryCount, 1);
    expect((await loadDelivery()).status, DeliveryStatus.inTransit);
    verifyNever(
      () => api.get<Map<String, dynamic>>('/deliveries/$_deliveryId'),
    );
  });
}
