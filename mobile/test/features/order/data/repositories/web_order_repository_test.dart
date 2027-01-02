import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/security/security_events.dart';
import 'package:wereda_connect/features/order/data/repositories/web_order_repository.dart';

class MockApiClient extends Mock implements ApiClient {}

void main() {
  late MockApiClient api;
  late SecurityEvents events;
  late WebOrderRepository repo;

  setUp(() {
    api = MockApiClient();
    events = SecurityEvents.forTesting();
    repo = WebOrderRepository(api: api, securityEvents: events);
  });

  Map<String, dynamic> orderDto({
    String orderId = 'ord-1',
    String status = 'created',
  }) =>
      {
        'orderId': orderId,
        'listingId': 'listing-1',
        'buyerId': 'buyer-1',
        'farmerId': 'farmer-1',
        'buyerName': 'Buyer',
        'farmerName': 'Farmer',
        'cropType': 'teff',
        'quantity': 2900.0,
        'pricePerUnit': 1050.0,
        'totalPrice': 3045000.0,
        'status': status,
        'createdAt': '2026-06-19T10:00:00Z',
        'version': 1,
      };

  group('WebOrderRepository.getOrderById response-shape handling', () {
    // Regression: the server returns GetOrderResponse as {"order": {...}}
    // (camelCase). The old client only checked for a top-level `orderId` or
    // `item` key, so it returned null → the detail screen showed
    // "An error occurred" for every order.
    test('parses the {"order": {...}} envelope the server actually returns',
        () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1'))
          .thenAnswer((_) async => {'order': orderDto()});

      final order = await repo.getOrderById('ord-1');

      expect(order, isNotNull);
      expect(order!.orderId, 'ord-1');
      expect(order.cropType, 'teff');
    });

    test('parses the server pickup deadline (ESC-06)', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-pd')).thenAnswer(
        (_) async => {
          'order': orderDto(orderId: 'ord-pd', status: 'accepted')
            ..['pickupDeadlineAt'] = '2026-10-12T08:00:00.0000000Z',
        },
      );

      final order = await repo.getOrderById('ord-pd');

      expect(order!.pickupDeadlineAt, DateTime.utc(2026, 10, 12, 8));
    });

    test('parses the contact flag and the parties\' phones (ESC-48)', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-c')).thenAnswer(
        (_) async => {
          'order': orderDto(orderId: 'ord-c', status: 'accepted')
            ..['contactOpen'] = true
            ..['buyerPhone'] = '+251911000001'
            ..['farmerPhone'] = '+251911000002'
            ..['truckerPhone'] = '+251911000003',
        },
      );

      final order = await repo.getOrderById('ord-c');

      expect(order!.contactOpen, isTrue);
      expect(order.buyerPhone, '+251911000001');
      expect(order.farmerPhone, '+251911000002');
      expect(order.truckerPhone, '+251911000003');
    });

    test('a closed order carries no phones (ESC-48)', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-f')).thenAnswer(
        (_) async => {
          'order': orderDto(orderId: 'ord-f', status: 'funded')
            ..['contactOpen'] = false,
        },
      );

      final order = await repo.getOrderById('ord-f');

      expect(order!.contactOpen, isFalse);
      expect(order.farmerPhone, isNull);
    });

    test('still accepts the legacy {"item": {...}} envelope', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-2'))
          .thenAnswer((_) async => {'item': orderDto(orderId: 'ord-2')});

      final order = await repo.getOrderById('ord-2');

      expect(order?.orderId, 'ord-2');
    });

    test('still accepts a bare order object', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-3'))
          .thenAnswer((_) async => orderDto(orderId: 'ord-3'));

      final order = await repo.getOrderById('ord-3');

      expect(order?.orderId, 'ord-3');
    });

    test('returns null for an unrecognizable response', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-4'))
          .thenAnswer((_) async => {'unexpected': true});

      expect(await repo.getOrderById('ord-4'), isNull);
    });
  });

  group('WebOrderRepository order-status wire mapping', () {
    // Regression: the client sent camelCase `paymentSubmitted`, but the server
    // vocabulary is snake_case (`payment_submitted`) and rejected the transition
    // inside an HTTP-200 batch → "An error occurred" on Submit Payment.
    test('submitPayment sends snake_case payment_submitted to /sync', () async {
      Map<String, dynamic>? sentBody;
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1'))
          .thenAnswer((_) async => {'order': orderDto()});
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

      await repo.submitPayment(
        'ord-1',
        'MOCK-TBR-1',
        paymentMethod: 'telebirr',
      );

      final op =
          (sentBody!['operations'] as List).first as Map<String, dynamic>;
      final data = op['data'] as Map<String, dynamic>;
      expect(data['status'], 'payment_submitted');
      expect(data['paymentMethod'], 'telebirr');
    });

    // SIM-08: the server rejects a versionless order update, so every web
    // order transition reads the current version first and sends it.
    test('order updates send the current server version', () async {
      Map<String, dynamic>? sentBody;
      when(() => api.get<Map<String, dynamic>>('/orders/ord-7')).thenAnswer(
        (_) async => {
          'order': {...orderDto(orderId: 'ord-7'), 'version': 4},
        },
      );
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

      await repo.cancelOrder('ord-7', 'buyer-1', reason: 'late');

      final op =
          (sentBody!['operations'] as List).first as Map<String, dynamic>;
      final data = op['data'] as Map<String, dynamic>;
      expect(data['status'], 'cancelled');
      expect(data['version'], 4);
    });

    test('parses a snake_case payment_submitted status from the server',
        () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-ps')).thenAnswer(
        (_) async =>
            {'order': orderDto(orderId: 'ord-ps', status: 'payment_submitted')},
      );

      final order = await repo.getOrderById('ord-ps');

      expect(order?.status, OrderStatus.paymentSubmitted);
    });

    // Regression: the multi-word status FILTER was sent as the camelCase enum
    // name, but the server matches stored snake_case, so the "In Transit" tab
    // returned nothing on web. It must be translated to the wire token.
    test('list status filter is sent to the server as a snake_case wire token',
        () async {
      Map<String, dynamic>? sentParams;
      when(
        () => api.get<Map<String, dynamic>>(
          '/orders',
          queryParameters: any<Map<String, dynamic>>(named: 'queryParameters'),
        ),
      ).thenAnswer((invocation) async {
        sentParams =
            invocation.namedArguments[#queryParameters] as Map<String, dynamic>;
        return {'orders': <dynamic>[]};
      });

      await repo.getOrdersByBuyer('buyer-1', statusFilter: 'inTransit');

      expect(sentParams!['status'], 'in_transit');
    });
  });

  // WC-281 audit: the server pages GET /orders (20 rows by default) and
  // filters by status after cutting the page, so one request showed only the
  // newest 20 and a status tab could be empty while the request sat on a
  // later page. The list follows nextToken.
  group('WebOrderRepository list paging', () {
    late List<Map<String, dynamic>> sent;

    void answerPages(List<Map<String, dynamic>> pages) {
      sent = [];
      when(
        () => api.get<Map<String, dynamic>>(
          '/orders',
          queryParameters: any<Map<String, dynamic>>(named: 'queryParameters'),
        ),
      ).thenAnswer((invocation) async {
        sent.add(
          invocation.namedArguments[#queryParameters] as Map<String, dynamic>,
        );
        return pages[sent.length - 1];
      });
    }

    test('a status tab finds a request that sits on a later page', () async {
      answerPages([
        {'orders': <dynamic>[], 'nextToken': 't1'},
        {'orders': <dynamic>[], 'nextToken': 't2'},
        {
          'orders': [orderDto(orderId: 'waiting')],
        },
      ]);

      final created =
          await repo.getOrdersByFarmer('farmer-1', statusFilter: 'created');

      expect(created.map((o) => o.orderId), ['waiting']);
      expect(sent.length, 3);
      expect(sent.map((p) => p['nextToken']), [null, 't1', 't2']);
      for (final params in sent) {
        expect(params['farmerId'], 'farmer-1');
        expect(params['status'], 'created');
        expect(params['limit'], 50);
      }
    });

    test('All lists every page, for the buyer and through getOrdersByUser',
        () async {
      final pages = [
        {
          'orders': [orderDto(orderId: 'a'), orderDto(orderId: 'b')],
          'nextToken': 't1',
        },
        {
          'orders': [orderDto(orderId: 'c', status: 'accepted')],
          'nextToken': '',
        },
      ];
      answerPages(pages);
      final all = await repo.getOrdersByBuyer('buyer-1');
      expect(all.map((o) => o.orderId), ['a', 'b', 'c']);
      expect(sent.length, 2);
      expect(sent.first['buyerId'], 'buyer-1');

      answerPages(pages);
      final forTrucker =
          await repo.getOrdersByUser('trucker-1', role: 'trucker');
      expect(forTrucker.length, 3);
      expect(sent.first['truckerId'], 'trucker-1');
    });

    test('a server that never stops sending a token ends the read', () async {
      sent = [];
      when(
        () => api.get<Map<String, dynamic>>(
          '/orders',
          queryParameters: any<Map<String, dynamic>>(named: 'queryParameters'),
        ),
      ).thenAnswer((invocation) async {
        sent.add(
          invocation.namedArguments[#queryParameters] as Map<String, dynamic>,
        );
        return {'orders': <dynamic>[], 'nextToken': 'again'};
      });

      expect(await repo.getOrdersByBuyer('buyer-1'), isEmpty);
      expect(sent.length, 40);
    });
  });

  group('WebOrderRepository status filtering (defensive, client-side)', () {
    // Regression: a lagging server that ignores the `status` query param
    // returns the user's full order list for every tab, so "Pending" orders
    // also appeared under "Accepted". The client must filter regardless.
    test('drops orders whose status does not match the requested filter',
        () async {
      when(
        () => api.get<Map<String, dynamic>>(
          '/orders',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer(
        (_) async => {
          'orders': [
            orderDto(orderId: 'a'),
            orderDto(orderId: 'b', status: 'accepted'),
            orderDto(orderId: 'c'),
          ],
        },
      );

      final accepted =
          await repo.getOrdersByFarmer('farmer-1', statusFilter: 'accepted');

      expect(accepted.map((o) => o.orderId), ['b']);
    });

    test('returns everything when no filter is supplied', () async {
      when(
        () => api.get<Map<String, dynamic>>(
          '/orders',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer(
        (_) async => {
          'orders': [
            orderDto(orderId: 'a'),
            orderDto(orderId: 'b', status: 'accepted'),
          ],
        },
      );

      final all = await repo.getOrdersByFarmer('farmer-1');

      expect(all.length, 2);
    });
  });

  // ESC-12: web has no queue, so a refused action or a version race must fail
  // instead of looking done.
  group('WebOrderRepository refused actions', () {
    void answerSync(Map<String, dynamic> result) {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1'))
          .thenAnswer((_) async => {'order': orderDto(status: 'funded')});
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

    test('a version race on accept throws SyncConflictException', () async {
      answerSync({
        'status': 'conflict',
        'serverVersion': 2,
        'message': 'Version conflict.',
      });

      await expectLater(
        repo.acceptOrder('ord-1', 'farmer-1'),
        throwsA(isA<SyncConflictException>()),
      );
    });

    test('an ORDER_* refusal throws with the server message', () async {
      answerSync({
        'status': 'error',
        'message': 'ORDER_VALIDATION: This order is under review and cannot '
            'be accepted. Contact support.',
      });

      await expectLater(
        repo.acceptOrder('ord-1', 'farmer-1'),
        throwsA(
          isA<SyncRejectedException>().having(
            (e) => e.message,
            'message',
            startsWith('ORDER_VALIDATION'),
          ),
        ),
      );
    });

    test(
        'ESC-25: the minimum-build refusal throws and reads as '
        '"update the app"', () async {
      // The exact text the server sends (sync-protocol.md 1.41.0).
      const message = 'APP_UPDATE_REQUIRED: This version of the app is too '
          'old for orders. Update WeredaConnect to continue.';
      answerSync({'status': 'error', 'message': message});

      final error = await repo
          .acceptOrder('ord-1', 'farmer-1')
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(
        error,
        isA<SyncRejectedException>()
            .having((e) => e.message, 'message', message),
      );
      expect(mapErrorToCode(error!), AppErrorCode.appUpdateRequired);
      // FUP-75: the shell's banner reads it.
      expect(events.appUpdateRequired, isTrue);
    });

    // FUP-75: the gate runs first on every order operation, so an accepted
    // one proves this build passes it.
    for (final status in ['success', 'duplicate']) {
      test('an accepted order ($status) clears the app update flag', () async {
        events.reportAppUpdateRequired();
        answerSync({'status': status, 'serverVersion': 2});

        await repo.acceptOrder('ord-1', 'farmer-1');

        expect(events.appUpdateRequired, isFalse);
      });
    }

    test('a refused order leaves the app update flag set', () async {
      events.reportAppUpdateRequired();
      answerSync({'status': 'error', 'message': 'ORDER_VALIDATION: no'});

      await expectLater(
        repo.acceptOrder('ord-1', 'farmer-1'),
        throwsA(isA<SyncRejectedException>()),
      );

      expect(events.appUpdateRequired, isTrue);
    });
  });

  // FUP-75: every web order path raises the update flag on the minimum-build
  // refusal and clears it once the server accepts the order operation.
  group('WebOrderRepository app update flag on every order path', () {
    final paths = <String, Future<void> Function(WebOrderRepository)>{
      'createOrder': (r) => r.createOrder(
            listingId: 'listing-1',
            buyerId: 'buyer-1',
            farmerId: 'farmer-1',
            buyerName: 'Buyer',
            farmerName: 'Farmer',
            cropType: 'teff',
            quantity: 100,
            pricePerUnit: 1050,
          ),
      'submitPayment': (r) =>
          r.submitPayment('ord-1', null, paymentMethod: 'telebirr'),
      'cancelOrder': (r) => r.cancelOrder('ord-1', 'buyer-1'),
      'acceptOrder (update)': (r) => r.acceptOrder('ord-1', 'farmer-1'),
    };

    void answerSync(Map<String, dynamic> result) {
      // A created order: the buyer may cancel it and still has to pay.
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1'))
          .thenAnswer((_) async => {'order': orderDto()});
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

    paths.forEach((name, send) {
      test('$name accepted: cleared', () async {
        events.reportAppUpdateRequired();
        answerSync({'status': 'success', 'serverVersion': 2});

        await send(repo);

        expect(events.appUpdateRequired, isFalse);
      });

      test('$name refused for the build: raised', () async {
        answerSync({
          'status': 'error',
          'message': 'APP_UPDATE_REQUIRED: This version of the app is too '
              'old for orders. Update WeredaConnect to continue.',
        });

        await expectLater(send(repo), throwsA(isA<SyncRejectedException>()));

        expect(events.appUpdateRequired, isTrue);
      });
    });
  });

  group('WebOrderRepository commitments (ESC-15)', () {
    Map<String, dynamic>? sentBody;

    void stub(Map<String, dynamic> order) {
      sentBody = null;
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1'))
          .thenAnswer((_) async => {'order': order});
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
    }

    Map<String, dynamic> sentData() => ((sentBody!['operations'] as List).single
        as Map<String, dynamic>)['data'] as Map<String, dynamic>;

    Map<String, dynamic> tripOrder(
      String status, {
      String farmer = 'accepted',
      String trucker = 'pending',
    }) =>
        orderDto(status: status)
          ..['tripId'] = 'trip-1'
          ..['truckerId'] = 'trucker-1'
          ..['fulfillment'] = 'trucker'
          ..['farmerResponse'] = farmer
          ..['truckerResponse'] = trucker;

    test('the farmer accepts and declines with the command', () async {
      stub(tripOrder('funded', farmer: 'pending', trucker: 'not_asked'));

      await repo.acceptOrder('ord-1', 'farmer-1');
      expect(sentData(), {'farmerResponse': 'accept', 'version': 1});

      await repo.rejectOrder('ord-1', 'farmer-1', reason: 'No stock');
      expect(sentData(), {
        'farmerResponse': 'decline',
        'rejectionReason': 'No stock',
        'version': 1,
      });

      // Farmer · Answer a new order board: the reject says why.
      await repo.rejectOrder('ord-1', 'farmer-1', declineReason: 'price');
      expect(sentData(), {
        'farmerResponse': 'decline',
        'declineReason': 'price',
        'version': 1,
      });
    });

    test('the trucker accepts or declines with a reason', () async {
      stub(tripOrder('funded'));

      await repo.respondAsTrucker('ord-1', 'trucker-1', accept: true);
      expect(sentData(), {'truckerResponse': 'accept', 'version': 1});

      await repo.respondAsTrucker(
        'ord-1',
        'trucker-1',
        accept: false,
        declineReason: 'route',
      );
      expect(sentData(), {
        'truckerResponse': 'decline',
        'declineReason': 'route',
        'version': 1,
      });
    });

    test('the trucker cannot answer before the farmer accepted', () async {
      stub(tripOrder('funded', farmer: 'pending', trucker: 'not_asked'));

      await expectLater(
        repo.respondAsTrucker('ord-1', 'trucker-1', accept: true),
        throwsA(isA<OrderActionNotAllowedException>()),
      );
      expect(sentBody, isNull);
    });

    test('the buyer cannot cancel a funded order while they decide', () async {
      stub(tripOrder('funded', farmer: 'pending', trucker: 'not_asked'));

      await expectLater(
        repo.cancelOrder('ord-1', 'buyer-1'),
        throwsA(isA<OrderCancelNotAllowedException>()),
      );
      expect(sentBody, isNull);
    });

    test('the buyer cancels after the transport fell through', () async {
      stub(tripOrder('awaiting_transport', trucker: 'declined'));

      await repo.cancelOrder('ord-1', 'buyer-1');

      expect(sentData()['status'], 'cancelled');
    });

    test('the commitment fields and the new status are read', () async {
      stub(
        tripOrder('awaiting_transport', trucker: 'declined')
          ..['buyerChoiceDeadlineAt'] = '2026-10-29T08:00:00Z'
          ..['transportFailure'] = 'trucker_declined',
      );

      final order = (await repo.getOrderById('ord-1'))!;

      expect(order.status, OrderStatus.awaitingTransport);
      expect(order.truckerResponse, 'declined');
      expect(order.transportFailure, 'trucker_declined');
      expect(order.buyerChoiceDeadlineAt, DateTime.utc(2026, 10, 29, 8));
    });

    test('the order id is encoded in the path', () async {
      when(
        () => api.get<Map<String, dynamic>>('/orders/..%2Fescrow%2Fhistory'),
      ).thenAnswer((_) async => {'order': orderDto()});

      await repo.fetchOrder('../escrow/history');

      verify(
        () => api.get<Map<String, dynamic>>('/orders/..%2Fescrow%2Fhistory'),
      ).called(1);
    });

    test('a status this build does not know reads as unknown', () async {
      stub(orderDto(status: 'some_new_status'));

      expect((await repo.getOrderById('ord-1'))!.status, OrderStatus.unknown);
    });
  });

  group('WebOrderRepository payments (ESC-44)', () {
    Map<String, dynamic>? sentBody;

    void stubSync() {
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
    }

    List<Map<String, dynamic>> sentOps() => [
          for (final op in sentBody!['operations'] as List)
            op as Map<String, dynamic>,
        ];

    test('a live Telebirr payment sends no reference', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1'))
          .thenAnswer((_) async => {'order': orderDto()});
      stubSync();

      await repo.submitPayment('ord-1', null, paymentMethod: 'telebirr');

      final data = sentOps().single['data'] as Map<String, dynamic>;
      expect(data['status'], 'payment_submitted');
      expect(data.containsKey('cbeTransactionId'), isFalse);
    });

    test('a retry after payment_failed is one payment_submitted change',
        () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1')).thenAnswer(
        (_) async => {
          'order': {...orderDto(status: 'payment_failed'), 'version': 6},
        },
      );
      stubSync();

      await repo.submitPayment('ord-1', null, paymentMethod: 'telebirr');

      final ops = sentOps();
      expect(ops, hasLength(1));
      final data = ops.single['data'] as Map<String, dynamic>;
      expect(data['status'], 'payment_submitted');
      expect(data['version'], 6);
    });

    test('already payment_submitted on the server: nothing is sent', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1')).thenAnswer(
        (_) async => {'order': orderDto(status: 'payment_submitted')},
      );
      stubSync();

      await repo.submitPayment('ord-1', null, paymentMethod: 'telebirr');

      expect(sentBody, isNull);
    });

    test('fetchOrder lets errors through; getOrderById only hides a 404',
        () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1'))
          .thenThrow(const NotFoundException());

      await expectLater(
        repo.fetchOrder('ord-1'),
        throwsA(isA<NotFoundException>()),
      );
      expect(await repo.getOrderById('ord-1'), isNull);
    });

    // BUG-19: "no connection" used to read as "no such order", which the
    // screens showed as "An error occurred".
    test('offline, getOrderById and submitPayment say so and send nothing',
        () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1'))
          .thenThrow(const NetworkException('offline'));
      stubSync();

      await expectLater(
        repo.getOrderById('ord-1'),
        throwsA(isA<NetworkException>()),
      );
      await expectLater(
        repo.submitPayment(
          'ord-1',
          'MOCK-TBR-ord-1',
          paymentMethod: 'telebirr',
        ),
        throwsA(isA<NetworkException>()),
      );
      expect(sentBody, isNull);
    });

    // BUG-30: someone else's order.
    test('a 403 on the order read is not hidden', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1'))
          .thenThrow(const AuthException('Forbidden', 403));

      await expectLater(
        repo.getOrderById('ord-1'),
        throwsA(
          isA<AuthException>().having((e) => e.statusCode, 'status', 403),
        ),
      );
    });

    // BUG-19: the first submit reached the server, its answer was lost, and
    // the buyer retries: no second payment.
    test('already funded on the server: a retry sends nothing', () async {
      when(() => api.get<Map<String, dynamic>>('/orders/ord-1')).thenAnswer(
        (_) async => {'order': orderDto(status: 'funded')},
      );
      stubSync();

      await repo.submitPayment('ord-1', null, paymentMethod: 'telebirr');

      expect(sentBody, isNull);
    });
  });
}
