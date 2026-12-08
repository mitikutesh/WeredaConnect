import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/database/schemas/order.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/order/data/repositories/order_repository.dart';
import 'package:wereda_connect/features/order/data/repositories/web_order_repository.dart';
import 'package:wereda_connect/features/order/domain/repositories/base_order_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

/// FUP-71: a new order names no payment method (the create used to write
/// `cbe_transfer` on every order, mobile only); the buyer's checkout names it
/// on `payment_submitted`, on mobile and on web.
void main() {
  Future<Order> create(BaseOrderRepository repo) => repo.createOrder(
        listingId: 'listing-1',
        buyerId: 'buyer-1',
        farmerId: 'farmer-1',
        buyerName: 'Buyer',
        farmerName: 'Farmer',
        cropType: 'teff',
        quantity: 100,
        pricePerUnit: 50,
      );

  group('mobile (Isar)', () {
    late Isar isar;
    late Directory tempDir;
    late SyncQueue queue;
    late OrderRepository repo;

    setUpAll(() async {
      await Isar.initializeIsarCore(download: true);
    });

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('order_pay_method_test_');
      isar = await Isar.open(
        [OrderSchema, SyncOperationSchema],
        directory: tempDir.path,
        name: 'order_pay_method_${DateTime.now().microsecondsSinceEpoch}',
      );
      queue = SyncQueue(isar);
      repo = OrderRepository(isar: isar, syncQueue: queue);
    });

    tearDown(() async {
      queue.dispose();
      await isar.close(deleteFromDisk: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    Future<Map<String, dynamic>> queued(String action) async {
      final ops = await isar.syncOperations.where().findAll();
      return jsonDecode(ops.singleWhere((op) => op.action == action).data)
          as Map<String, dynamic>;
    }

    test(
      'the local order and the queued create carry no payment method',
      () async {
        final order = await create(repo);

        expect(order.paymentMethod, isNull);
        final stored = await isar.orders
            .filter()
            .orderIdEqualTo(order.orderId)
            .findFirst();
        expect(stored!.paymentMethod, isNull);
        expect((await queued('create')).containsKey('paymentMethod'), isFalse);
      },
    );

    test('the payment names the method the checkout picked', () async {
      final order = await create(repo);

      await repo.submitPayment(order.orderId, null, paymentMethod: 'telebirr');

      final stored =
          await isar.orders.filter().orderIdEqualTo(order.orderId).findFirst();
      expect(stored!.paymentMethod, 'telebirr');
      expect((await queued('update'))['paymentMethod'], 'telebirr');
    });
  });

  group('web', () {
    late _MockApiClient api;
    late WebOrderRepository repo;
    Map<String, dynamic>? sentBody;

    setUp(() {
      api = _MockApiClient();
      repo = WebOrderRepository(api: api);
      sentBody = null;
      when(
        () => api.post<Map<String, dynamic>>(
          '/sync',
          data: any<dynamic>(named: 'data'),
        ),
      ).thenAnswer((invocation) async {
        sentBody = invocation.namedArguments[#data] as Map<String, dynamic>;
        return {
          'results': [
            {'status': 'success'},
          ],
        };
      });
    });

    test('the create sends no payment method', () async {
      final order = await create(repo);

      expect(order.paymentMethod, isNull);
      final op =
          (sentBody!['operations'] as List).single as Map<String, dynamic>;
      expect(op['action'], 'create');
      expect(
        (op['data'] as Map<String, dynamic>).containsKey('paymentMethod'),
        isFalse,
      );
    });
  });
}
