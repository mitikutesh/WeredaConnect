import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/features/order/domain/repositories/base_order_repository.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_bloc.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_event.dart';
import 'package:wereda_connect/features/order/presentation/bloc/order_state.dart';

import '../../../../helpers/wait_for.dart';

class _MockOrderRepository extends Mock implements BaseOrderRepository {}

Order _request(String id, OrderStatus status) => Order()
  ..orderId = id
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
  ..version = 1;

/// WC-281: the Lite request actions of the order bloc.
void main() {
  late _MockOrderRepository repo;

  setUp(() {
    Environment.debugLiteOverride = true;
    repo = _MockOrderRepository();
  });

  tearDown(() => Environment.debugLiteOverride = null);

  test('CompleteOrder calls the repository and ends in OrderCompleted',
      () async {
    when(() => repo.completeOrder(any(), any())).thenAnswer((_) async {});
    final bloc = OrderBloc(repository: repo);
    final states = <OrderState>[];
    final sub = bloc.stream.listen(states.add);

    bloc.add(const CompleteOrder(orderId: 'o-1', userId: 'buyer-1'));
    await waitForStates(states, 2);

    expect(states, [isA<OrderLoading>(), isA<OrderCompleted>()]);
    verify(() => repo.completeOrder('o-1', 'buyer-1')).called(1);
    await sub.cancel();
    await bloc.close();
  });

  test('a refused completion ends in an explained OrderError', () async {
    when(() => repo.completeOrder(any(), any())).thenAnswer(
      (_) async => throw const OrderActionNotAllowedException('refused'),
    );
    final bloc = OrderBloc(repository: repo);
    final states = <OrderState>[];
    final sub = bloc.stream.listen(states.add);

    bloc.add(const CompleteOrder(orderId: 'o-1', userId: 'buyer-1'));
    await waitForStates(states, 2);

    expect(states.last, isA<OrderError>());
    expect(states.whereType<OrderCompleted>(), isEmpty);
    await sub.cancel();
    await bloc.close();
  });

  test('"Waiting for you" reads the created requests of the farmer', () async {
    when(
      () => repo.getOrdersByUser(
        any(),
        role: any(named: 'role'),
        statusFilter: any(named: 'statusFilter'),
      ),
    ).thenAnswer(
      (_) async => [
        _request('o-1', OrderStatus.created),
        _request('o-2', OrderStatus.created)..farmerId = 'farmer-2',
      ],
    );
    final bloc = OrderBloc(repository: repo);
    final states = <OrderState>[];
    final sub = bloc.stream.listen(states.add);

    bloc.add(
      const FilterOrders(
        userId: 'farmer-1',
        role: 'farmer',
        statusFilter: 'yourTurn',
      ),
    );
    await waitForStates(states, 2);

    final loaded = states.last as OrdersLoaded;
    expect([for (final o in loaded.orders) o.orderId], ['o-1']);
    verify(
      () => repo.getOrdersByUser(
        'farmer-1',
        role: 'farmer',
        statusFilter: 'created',
      ),
    ).called(1);
    await sub.cancel();
    await bloc.close();
  });
}
