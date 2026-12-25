import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/database/schemas/order.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/order/data/repositories/order_repository.dart';

/// WC-281, `specs/contracts/lite-mode.md` section 2: the phone's request
/// rules. Every change is written locally first, then queued for `/sync`.
void main() {
  late Isar isar;
  late Directory tempDir;
  late SyncQueue queue;
  late OrderRepository repo;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    Environment.debugLiteOverride = true;
    tempDir = Directory.systemTemp.createTempSync('order_lite_test_');
    isar = await Isar.open(
      [OrderSchema, SyncOperationSchema],
      directory: tempDir.path,
      name: 'order_lite_${DateTime.now().microsecondsSinceEpoch}',
    );
    queue = SyncQueue(isar);
    repo = OrderRepository(isar: isar, syncQueue: queue);
  });

  tearDown(() async {
    Environment.debugLiteOverride = null;
    queue.dispose();
    await isar.close(deleteFromDisk: true);
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<void> putOrder(OrderStatus status) => isar.writeTxn(() async {
        await isar.orders.put(
          Order()
            ..orderId = 'order-1'
            ..listingId = 'listing-1'
            ..buyerId = 'buyer-1'
            ..farmerId = 'farmer-1'
            ..buyerName = 'Buyer'
            ..farmerName = 'Farmer'
            ..cropType = 'teff'
            ..quantity = 5
            ..pricePerUnit = 60
            ..totalPrice = 300
            ..status = status
            ..createdAt = DateTime.utc(2026, 12)
            ..version = 3,
        );
      });

  Future<Order> load() async =>
      (await isar.orders.filter().orderIdEqualTo('order-1').findFirst())!;

  Future<List<Map<String, dynamic>>> queuedData() async => [
        for (final op in await isar.syncOperations.where().findAll())
          jsonDecode(op.data) as Map<String, dynamic>,
      ];

  test('a request is created with no trip and no commission', () async {
    final order = await repo.createOrder(
      listingId: 'listing-1',
      buyerId: 'buyer-1',
      farmerId: 'farmer-1',
      buyerName: 'Buyer',
      farmerName: 'Farmer',
      cropType: 'teff',
      quantity: 5,
      pricePerUnit: 60,
      tripId: 'trip-1',
      truckerId: 'trucker-1',
      truckerName: 'Trucker',
      transportCost: 100,
      commissionRate: 0.05,
    );

    expect(order.status, OrderStatus.created);
    expect(order.tripId, isNull);
    expect(order.truckerId, isNull);
    expect(order.transportCost, isNull);
    expect(order.commissionRate, 0);
    expect(order.commissionAmount, 0);
    expect(order.orderTotal, 300);

    final sent = (await queuedData()).single;
    expect(sent.containsKey('tripId'), isFalse);
    expect(sent.containsKey('truckerId'), isFalse);
    expect(sent['transportCost'], isNull);
    expect(sent['commissionRate'], 0);
    expect(sent['commissionAmount'], 0);
    expect(sent['orderTotal'], 300);
    expect(sent['status'], 'created');
  });

  test('the farmer accepts a created request', () async {
    await putOrder(OrderStatus.created);

    await repo.acceptOrder('order-1', 'farmer-1');

    final order = await load();
    expect(order.status, OrderStatus.accepted);
    expect(order.version, 4);
    final sent = (await queuedData()).single;
    expect(sent['farmerResponse'], 'accept');
    expect(sent['version'], 3);
  });

  test('the farmer declines a created request', () async {
    await putOrder(OrderStatus.created);

    await repo.rejectOrder('order-1', 'farmer-1', declineReason: 'price');

    expect((await load()).status, OrderStatus.rejected);
    final sent = (await queuedData()).single;
    expect(sent['farmerResponse'], 'decline');
    expect(sent['declineReason'], 'price');
  });

  test('the farmer cannot answer once the request is accepted', () async {
    await putOrder(OrderStatus.accepted);

    await expectLater(
      repo.rejectOrder('order-1', 'farmer-1'),
      throwsA(isA<OrderActionNotAllowedException>()),
    );
    expect((await load()).status, OrderStatus.accepted);
    expect(await queuedData(), isEmpty);
  });

  test('the buyer withdraws a created request', () async {
    await putOrder(OrderStatus.created);

    await repo.cancelOrder('order-1', 'buyer-1');

    expect((await load()).status, OrderStatus.cancelled);
    expect((await queuedData()).single['status'], 'cancelled');
  });

  test('the farmer cannot cancel a created request', () async {
    await putOrder(OrderStatus.created);

    await expectLater(
      repo.cancelOrder('order-1', 'farmer-1'),
      throwsA(isA<OrderCancelNotAllowedException>()),
    );
    expect(await queuedData(), isEmpty);
  });

  for (final userId in ['buyer-1', 'farmer-1']) {
    test('$userId cancels an accepted request', () async {
      await putOrder(OrderStatus.accepted);

      await repo.cancelOrder('order-1', userId);

      expect((await load()).status, OrderStatus.cancelled);
    });

    test('$userId marks an accepted request as completed', () async {
      await putOrder(OrderStatus.accepted);

      await repo.completeOrder('order-1', userId);

      final order = await load();
      expect(order.status, OrderStatus.settled);
      expect(order.version, 4);
      final sent = (await queuedData()).single;
      expect(sent['status'], 'settled');
      expect(sent['version'], 3);
      expect(sent['orderId'], 'order-1');
    });
  }

  test('completing twice sends one change', () async {
    await putOrder(OrderStatus.accepted);

    await repo.completeOrder('order-1', 'buyer-1');
    await repo.completeOrder('order-1', 'buyer-1');

    expect(await queuedData(), hasLength(1));
  });

  test('a created request cannot be completed', () async {
    await putOrder(OrderStatus.created);

    await expectLater(
      repo.completeOrder('order-1', 'buyer-1'),
      throwsA(isA<OrderActionNotAllowedException>()),
    );
    expect((await load()).status, OrderStatus.created);
    expect(await queuedData(), isEmpty);
  });

  test('a stranger cannot complete a request', () async {
    await putOrder(OrderStatus.accepted);

    await expectLater(
      repo.completeOrder('order-1', 'trucker-1'),
      throwsA(isA<OrderActionNotAllowedException>()),
    );
    expect(await queuedData(), isEmpty);
  });

  test('the full app refuses a completion from the client', () async {
    Environment.debugLiteOverride = null;
    await putOrder(OrderStatus.accepted);

    await expectLater(
      repo.completeOrder('order-1', 'buyer-1'),
      throwsA(isA<OrderActionNotAllowedException>()),
    );
    expect((await load()).status, OrderStatus.accepted);
    expect(await queuedData(), isEmpty);
  });
}
