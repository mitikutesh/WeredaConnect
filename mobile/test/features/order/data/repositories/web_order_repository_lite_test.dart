import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/features/order/data/repositories/web_order_repository.dart';

class _MockApiClient extends Mock implements ApiClient {}

/// WC-281, `specs/contracts/lite-mode.md` section 2: the web side of the
/// request rules. Web keeps no copy: every change goes straight to `/sync`.
void main() {
  late _MockApiClient api;
  late WebOrderRepository repo;

  setUp(() {
    Environment.debugLiteOverride = true;
    api = _MockApiClient();
    repo = WebOrderRepository(
      api: api,
      securityEvents: SecurityEvents.forTesting(),
    );
    when(
      () => api.post<Map<String, dynamic>>(
        '/sync',
        data: any<dynamic>(named: 'data'),
      ),
    ).thenAnswer(
      (_) async => {
        'results': [
          {'status': 'success'},
        ],
      },
    );
  });

  tearDown(() => Environment.debugLiteOverride = null);

  void serverHas(String status) {
    when(() => api.get<Map<String, dynamic>>('/orders/ord-1')).thenAnswer(
      (_) async => {
        'order': {
          'orderId': 'ord-1',
          'listingId': 'listing-1',
          'buyerId': 'buyer-1',
          'farmerId': 'farmer-1',
          'buyerName': 'Buyer',
          'farmerName': 'Farmer',
          'cropType': 'teff',
          'quantity': 5.0,
          'pricePerUnit': 60.0,
          'totalPrice': 300.0,
          'status': status,
          'createdAt': '2026-12-20T10:00:00Z',
          'version': 7,
        },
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

  test('a request is sent with no trip and has no commission', () async {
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

    expect(order.tripId, isNull);
    expect(order.commissionAmount, 0);
    expect(order.orderTotal, 300);
    final data = sentOperation()['data'] as Map<String, dynamic>;
    expect(data.containsKey('tripId'), isFalse);
    expect(data.containsKey('truckerId'), isFalse);
    expect(data.containsKey('transportCost'), isFalse);
    expect(data['status'], 'created');
  });

  test('marking an accepted request as completed sends settled', () async {
    serverHas('accepted');

    await repo.completeOrder('ord-1', 'farmer-1');

    final op = sentOperation();
    expect(op['entityType'], 'order');
    expect(op['action'], 'update');
    expect(op['entityId'], 'ord-1');
    expect(op['data'], {'status': 'settled', 'version': 7});
  });

  test('a created request cannot be completed', () async {
    serverHas('created');

    await expectLater(
      repo.completeOrder('ord-1', 'buyer-1'),
      throwsA(isA<OrderActionNotAllowedException>()),
    );
    verifyNever(
      () => api.post<Map<String, dynamic>>(
        '/sync',
        data: any<dynamic>(named: 'data'),
      ),
    );
  });

  test('an already completed request sends nothing', () async {
    serverHas('settled');

    await repo.completeOrder('ord-1', 'buyer-1');

    verifyNever(
      () => api.post<Map<String, dynamic>>(
        '/sync',
        data: any<dynamic>(named: 'data'),
      ),
    );
  });

  test('the buyer withdraws a created request', () async {
    serverHas('created');

    await repo.cancelOrder('ord-1', 'buyer-1');

    final data = sentOperation()['data'] as Map<String, dynamic>;
    expect(data['status'], 'cancelled');
    expect(data['version'], 7);
  });

  test('the farmer cancels an accepted request', () async {
    serverHas('accepted');

    await repo.cancelOrder('ord-1', 'farmer-1');

    expect(
      (sentOperation()['data'] as Map<String, dynamic>)['status'],
      'cancelled',
    );
  });

  test('the farmer cannot cancel a created request', () async {
    serverHas('created');

    await expectLater(
      repo.cancelOrder('ord-1', 'farmer-1'),
      throwsA(isA<OrderCancelNotAllowedException>()),
    );
  });

  test('the parsed order is the request', () async {
    serverHas('settled');
    expect((await repo.getOrderById('ord-1'))!.status, OrderStatus.settled);
  });
}
