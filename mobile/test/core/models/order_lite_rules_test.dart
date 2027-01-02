import 'package:flutter_test/flutter_test.dart';

import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/order_commitment.dart';
import 'package:wereda_connect/core/models/order_status_sets.dart';

Order _request(OrderStatus status, {bool? contactOpen}) => Order()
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
  ..status = status
  ..createdAt = DateTime.utc(2026, 12)
  ..version = 1
  ..contactOpen = contactOpen
  ..buyerPhone = '+251911000001'
  ..farmerPhone = '+251911000002';

/// WC-281, `specs/contracts/lite-mode.md` section 2: a request is an order
/// with no money. created to accepted, rejected or cancelled; accepted to
/// settled or cancelled.
void main() {
  final now = DateTime.utc(2026, 12, 25, 8);

  group('Lite', () {
    setUp(() => Environment.debugLiteOverride = true);
    tearDown(() => Environment.debugLiteOverride = null);

    test('the farmer answers a created request, nobody else and no later', () {
      expect(farmerAnswerableOrderStatus(), OrderStatus.created);
      expect(canFarmerRespond(_request(OrderStatus.created), 'farmer-1'), true);
      expect(canFarmerRespond(_request(OrderStatus.created), 'buyer-1'), false);
      expect(
        canFarmerRespond(_request(OrderStatus.created), 'farmer-2'),
        false,
      );
      for (final status in [
        OrderStatus.accepted,
        OrderStatus.funded,
        OrderStatus.rejected,
        OrderStatus.cancelled,
        OrderStatus.settled,
      ]) {
        expect(canFarmerRespond(_request(status), 'farmer-1'), false);
      }
    });

    test('an unstamped created request has a pending farmer answer', () {
      expect(farmerResponseOf(_request(OrderStatus.created)), 'pending');
      expect(farmerResponseOf(_request(OrderStatus.accepted)), 'accepted');
    });

    test('a farmer accept leaves the request accepted', () {
      expect(
        farmerAcceptStatus(_request(OrderStatus.created)),
        OrderStatus.accepted,
      );
    });

    test('the buyer cancels created and accepted, the farmer accepted only',
        () {
      expect(
        canCancelOrder(_request(OrderStatus.created), 'buyer-1', now),
        true,
      );
      expect(
        canCancelOrder(_request(OrderStatus.accepted), 'buyer-1', now),
        true,
      );
      expect(
        canCancelOrder(_request(OrderStatus.created), 'farmer-1', now),
        false,
      );
      expect(
        canCancelOrder(_request(OrderStatus.accepted), 'farmer-1', now),
        true,
      );
      for (final status in [
        OrderStatus.rejected,
        OrderStatus.cancelled,
        OrderStatus.settled,
      ]) {
        expect(canCancelOrder(_request(status), 'buyer-1', now), false);
        expect(canCancelOrder(_request(status), 'farmer-1', now), false);
      }
      expect(
        canCancelOrder(_request(OrderStatus.accepted), 'trucker-1', now),
        false,
      );
    });

    test('the buyer or the farmer completes an accepted request', () {
      expect(canCompleteOrder(_request(OrderStatus.accepted), 'buyer-1'), true);
      expect(
        canCompleteOrder(_request(OrderStatus.accepted), 'farmer-1'),
        true,
      );
      expect(
        canCompleteOrder(_request(OrderStatus.accepted), 'trucker-1'),
        false,
      );
      expect(canCompleteOrder(_request(OrderStatus.accepted), ''), false);
      expect(
        canCompleteOrder(_request(OrderStatus.created), 'buyer-1'),
        false,
      );
      expect(
        canCompleteOrder(_request(OrderStatus.settled), 'buyer-1'),
        false,
      );
    });

    test('the thread is open from created until rejected or cancelled', () {
      for (final status in [
        OrderStatus.created,
        OrderStatus.accepted,
        OrderStatus.settled,
      ]) {
        expect(isOrderContactOpen(_request(status)), true, reason: status.name);
      }
      for (final status in [OrderStatus.rejected, OrderStatus.cancelled]) {
        expect(isOrderContactOpen(_request(status)), false);
        expect(orderPartyPhone(_request(status), 'farmer-1'), isNull);
      }
    });

    // lite-mode.md 1.1.0.
    test('the numbers come only once accepted', () {
      for (final status in [OrderStatus.accepted, OrderStatus.settled]) {
        expect(
          orderPartyPhone(_request(status), 'farmer-1'),
          '+251911000002',
        );
        expect(orderPartyPhone(_request(status), 'buyer-1'), '+251911000001');
      }
      // A number kept from before is not shown at created.
      final created = _request(OrderStatus.created);
      expect(orderPartyPhone(created, 'farmer-1'), isNull);
      expect(orderPartyPhone(created, 'buyer-1'), isNull);
    });

    test('the server flag closes the numbers (a block), not the thread', () {
      final blocked = _request(OrderStatus.accepted, contactOpen: false);
      expect(isOrderContactOpen(blocked), true);
      expect(orderPartyPhone(blocked, 'farmer-1'), isNull);
      expect(orderPartyPhone(blocked, 'buyer-1'), isNull);
    });

    test('the open set is the Lite one', () {
      expect(currentContactOpenOrderStatuses(), liteContactOpenOrderStatuses);
    });

    // lite-mode.md section 2 (1.1.1): a paid order of the full app can sit
    // in a status a request also has. The payment mark tells them apart.
    group('an order of the full app with a payment mark', () {
      Order paid(OrderStatus status) =>
          _request(status)..paymentVerifiedAt = DateTime.utc(2026, 11, 3);

      test('is an older order in every request status', () {
        for (final status in liteOrderStatuses) {
          expect(isLiteLegacyOrder(_request(status)), false, reason: '$status');
          expect(isLiteLegacyOrder(paid(status)), true, reason: '$status');
          expect(
            isLiteLegacyOrder(_request(status)..cbeTransactionId = 'FT123'),
            true,
            reason: '$status',
          );
          expect(
            isLiteLegacyOrder(_request(status)..cbeTransactionId = ' '),
            false,
            reason: '$status',
          );
        }
        expect(isLiteLegacyOrder(_request(OrderStatus.funded)), true);
      });

      test('cannot be answered, completed or cancelled', () {
        expect(canFarmerRespond(paid(OrderStatus.created), 'farmer-1'), false);
        for (final userId in ['buyer-1', 'farmer-1']) {
          expect(canCompleteOrder(paid(OrderStatus.accepted), userId), false);
          expect(
            canCancelOrder(paid(OrderStatus.accepted), userId, now),
            false,
          );
        }
        expect(
          canCancelOrder(paid(OrderStatus.created), 'buyer-1', now),
          false,
        );
      });

      test('has no contact', () {
        final order = paid(OrderStatus.accepted)..contactOpen = true;
        expect(isOrderContactOpen(order), false);
        expect(orderPartyPhone(order, 'farmer-1'), isNull);
        expect(orderPartyPhone(order, 'buyer-1'), isNull);
      });
    });
  });

  group('the full app is unchanged', () {
    test('the farmer answers a funded order, never a created one', () {
      expect(farmerAnswerableOrderStatus(), OrderStatus.funded);
      expect(
        canFarmerRespond(_request(OrderStatus.created), 'farmer-1'),
        false,
      );
      expect(canFarmerRespond(_request(OrderStatus.funded), 'farmer-1'), true);
    });

    test('nobody completes an order from the client', () {
      expect(
        canCompleteOrder(_request(OrderStatus.accepted), 'buyer-1'),
        false,
      );
    });

    test('a payment mark makes no older order', () {
      final paid = _request(OrderStatus.accepted)
        ..paymentVerifiedAt = DateTime.utc(2026, 11, 3);
      expect(isLiteLegacyOrder(paid), false);
      expect(isLiteLegacyOrder(_request(OrderStatus.funded)), false);
    });

    test('contact is closed on a created order', () {
      expect(isOrderContactOpen(_request(OrderStatus.created)), false);
      expect(currentContactOpenOrderStatuses(), contactOpenOrderStatuses);
    });
  });
}
