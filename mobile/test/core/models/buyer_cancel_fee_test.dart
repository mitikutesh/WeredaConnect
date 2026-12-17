import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/errors/app_error.dart';
import 'package:wereda_connect/core/models/buyer_cancel_fee.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/order_commitment.dart';
import 'package:wereda_connect/core/models/order_status_sets.dart';

/// Order-lifecycle 2.36.0: the client's copy of the server's BuyerCancelFee.
/// The server refuses a cancel whose agreed fee differs by one cent, so the
/// amounts here must be the server's.
void main() {
  final now = DateTime.utc(2026, 12, 17, 8);

  Order order({
    OrderStatus status = OrderStatus.accepted,
    bool trip = true,
    String farmer = 'accepted',
    String trucker = 'accepted',
    double? rate = 0.01,
    double crop = 85,
    double transport = 10,
    double commission = 5,
  }) =>
      Order()
        ..orderId = 'order-1'
        ..listingId = 'listing-1'
        ..buyerId = 'buyer-1'
        ..farmerId = 'farmer-1'
        ..cropType = 'teff'
        ..quantity = 1
        ..pricePerUnit = crop
        ..totalPrice = crop
        ..cropCost = crop
        ..transportCost = trip ? transport : null
        ..commissionAmount = commission
        ..orderTotal = crop + (trip ? transport : 0) + commission
        ..status = status
        ..createdAt = DateTime.utc(2026, 12)
        ..version = 1
        ..tripId = trip ? 'trip-1' : null
        ..truckerId = trip ? 'trucker-1' : null
        ..fulfillment = trip ? 'trucker' : 'self_pickup'
        ..farmerResponse = farmer
        ..truckerResponse = trip ? trucker : 'none'
        ..cancelFeeRate = rate
        ..buyerCancelUntil = trip ? now.add(const Duration(days: 1)) : null
        ..pickupDeadlineAt = now.add(const Duration(days: 3));

  group('the fee', () {
    test('1% of each part: 85, 10 and 5 birr give 0.85, 0.10 and 0.05', () {
      final fee = buyerCancelFeeOf(order())!;
      expect(fee.farmer, 0.85);
      expect(fee.trucker, 0.1);
      expect(fee.platform, 0.05);
      expect(fee.total, 1);
      expect(fee.refundOf(100), 99);
    });

    test('the trucker has a share only once they accepted', () {
      for (final answer in ['not_asked', 'pending']) {
        final fee = buyerCancelFeeOf(
          order(status: OrderStatus.funded, trucker: answer),
        )!;
        expect(fee.trucker, 0, reason: answer);
        expect(fee.total, 0.9, reason: answer);
      }
      expect(buyerCancelFeeOf(order(trip: false))!.trucker, 0);
    });

    test('free before the farmer accepted, and without a rate', () {
      expect(
        buyerCancelFeeOf(order(status: OrderStatus.funded, farmer: 'pending')),
        isNull,
      );
      expect(buyerCancelFeeOf(order(rate: null)), isNull);
      expect(buyerCancelFeeOf(order(rate: 0)), isNull);
    });

    test('free at every other status', () {
      for (final status in OrderStatus.values) {
        if (status == OrderStatus.funded || status == OrderStatus.accepted) {
          continue;
        }
        expect(
          buyerCancelFeeOf(order(status: status)),
          isNull,
          reason: status.name,
        );
      }
    });

    // Halves of a cent go up, as decimal MidpointRounding.AwayFromZero does,
    // also where the double sits just below the half (1.005 * 100).
    test('half a cent rounds up, as on the server', () {
      for (final (leg, share) in [
        (0.49, 0.0),
        (0.50, 0.01),
        (1.50, 0.02),
        (100.50, 1.01),
        (33.33, 0.33),
        (1234567.89, 12345.68),
      ]) {
        expect(
          buyerCancelFeeOf(order(crop: leg))!.farmer,
          share,
          reason: '$leg',
        );
      }
    });

    test('a rate with a part of a percent', () {
      final fee = buyerCancelFeeOf(order(rate: 0.005))!;
      expect(fee.farmer, 0.43); // 0.425
      expect(fee.trucker, 0.05);
      expect(fee.platform, 0.03); // 0.025
      expect(fee.total, 0.51);
    });
  });

  group('when the buyer may cancel', () {
    test('a paid order while the parties decide', () {
      final waiting = order(
        status: OrderStatus.funded,
        farmer: 'pending',
        trucker: 'not_asked',
      );
      expect(canCancelOrder(waiting, 'buyer-1', now), isTrue);
      expect(
        canCancelOrder(waiting..cancelFeeRate = null, 'buyer-1', now),
        isFalse,
      );
    });

    test('an accepted truck order until the server closes it', () {
      final accepted = order();
      final until = accepted.buyerCancelUntil!;
      expect(canCancelOrder(accepted, 'buyer-1', now), isTrue);
      expect(isBuyerOwnCancelClosed(accepted, now), isFalse);
      expect(canCancelOrder(accepted, 'buyer-1', until), isFalse);
      expect(isBuyerOwnCancelClosed(accepted, until), isTrue);
    });

    test('a truck order without a closing time stays closed', () {
      final accepted = order()..buyerCancelUntil = null;
      expect(isBuyerOwnCancelOpen(accepted, now), isFalse);
      expect(isBuyerOwnCancelClosed(accepted, now), isTrue);
    });

    test('after the truck failed to come the cancel is the free one', () {
      final late = order()
        ..pickupDeadlineAt = now.subtract(const Duration(minutes: 1))
        ..buyerCancelUntil = now.subtract(const Duration(days: 2));
      expect(isBuyerOwnCancelOpen(late, now), isFalse);
      expect(isBuyerOwnCancelClosed(late, now), isFalse);
      expect(isTransportFailureCancelOpen(late, now), isTrue);
      expect(canCancelOrder(late, 'buyer-1', now), isTrue);
    });

    test('a cancel kept open on screen past the limit says the trip is near',
        () {
      final order_ = order();
      expect(
        () => checkOrderCancelAllowed(
          order_,
          'buyer-1',
          order_.buyerCancelUntil!,
        ),
        throwsA(
          isA<OrderCancelNotAllowedException>().having(
            mapErrorToCode,
            'code',
            AppErrorCode.orderCancelTripClose,
          ),
        ),
      );
    });

    test('an accepted order whose answer was not stamped has the fee', () {
      final fee = buyerCancelFeeOf(
        order(farmer: 'pending', trucker: 'not_asked'),
      )!;
      expect(fee.farmer, greaterThan(0));
      expect(fee.trucker, 0);
    });

    test('a self-pickup order the buyer did not collect is not a free one', () {
      final late = order(trip: false)
        ..pickupDeadlineAt = now.subtract(const Duration(minutes: 1));
      expect(isTransportFailureCancelOpen(late, now), isFalse);
      expect(isBuyerOwnCancelOpen(late, now), isTrue);
      late.cancelFeeRate = null;
      expect(isTransportFailureCancelOpen(late, now), isTrue);
    });

    test('never the farmer or the trucker by this rule', () {
      final waiting = order(status: OrderStatus.funded, farmer: 'pending');
      expect(canCancelOrder(waiting, 'farmer-1', now), isFalse);
      expect(canCancelOrder(waiting, 'trucker-1', now), isFalse);
    });

    test('not once the crops are picked up', () {
      for (final status in [
        OrderStatus.pickupConfirmed,
        OrderStatus.inTransit,
        OrderStatus.delivered,
        OrderStatus.disputed,
      ]) {
        expect(
          canCancelOrder(order(status: status), 'buyer-1', now),
          isFalse,
          reason: status.name,
        );
      }
    });
  });

  test('the fields are read from a server row', () {
    final read = order(rate: null);
    applyOrderCommitmentFields(read, {
      'cancelFeeRate': 0.01,
      'buyerCancelUntil': '2026-12-20T06:00:00Z',
      'buyerCancels90d': 2,
      'cancelFeeTotal': 1,
      'cancelFeeFarmer': 0.85,
      'cancelFeeTrucker': '0.10',
    });
    expect(read.cancelFeeRate, 0.01);
    expect(read.buyerCancelUntil, DateTime.utc(2026, 12, 20, 6));
    expect(read.buyerCancels90d, 2);
    expect(read.cancelFeeTotal, 1);
    expect(read.cancelFeeFarmer, 0.85);
    expect(read.cancelFeeTrucker, 0.1);
    applyOrderCommitmentFields(read, const {});
    expect(read.cancelFeeRate, isNull);
    expect(read.buyerCancels90d, isNull);
  });
}
