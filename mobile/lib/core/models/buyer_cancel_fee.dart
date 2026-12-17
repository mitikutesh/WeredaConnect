import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/order_check_in.dart';
import 'package:wereda_connect/core/models/order_commitment.dart';

/// What the buyer loses by cancelling a paid order the farmer accepted
/// (order-lifecycle.md 2.36.0), in ETB: a share of each part of the payment,
/// for the farmer, the trucker who accepted and the platform. The client's
/// copy of the server's `BuyerCancelFee.SharesOf`, so the buyer sees the
/// exact amounts before confirming; the server refuses a cancel that agreed
/// to another total.
class BuyerCancelFee {
  const BuyerCancelFee({
    required this.farmer,
    required this.trucker,
    required this.platform,
  });

  final double farmer;

  /// 0 while the trucker has not accepted, and on a self-pickup order.
  final double trucker;

  final double platform;

  double get total =>
      (_santim(farmer) + _santim(trucker) + _santim(platform)) / 100;

  /// What comes back of [paid].
  double refundOf(double paid) => (_santim(paid) - _santim(total)) / 100;
}

/// Whether [order] was created under the cancel fee. The terms are the
/// order's own: one without a rate keeps the rules from before the fee.
bool orderHasCancelFee(Order order) => (order.cancelFeeRate ?? 0) > 0;

/// The fee of cancelling [order] as it is now, or null when it is free: the
/// order has no fee, or the farmer has not accepted.
BuyerCancelFee? buyerCancelFeeOf(Order order) {
  // An accepted order is one the farmer accepted, also where the answer was
  // not stamped (the commitments switched off meanwhile).
  final farmerAccepted = order.status == OrderStatus.accepted ||
      (order.status == OrderStatus.funded &&
          farmerResponseOf(order) == CommitmentResponse.accepted);
  if (!orderHasCancelFee(order) || !farmerAccepted) return null;
  final rateMillionths = (order.cancelFeeRate! * 1000000).round();
  // Whole santim and halves up, as the server rounds its exact decimals.
  double share(double? leg) =>
      ((_santim(leg ?? 0) * rateMillionths + 500000) ~/ 1000000) / 100;
  final truckerAccepted = orderHasTrip(order) &&
      truckerResponseOf(order) == CommitmentResponse.accepted;
  return BuyerCancelFee(
    farmer: share(order.cropCost),
    trucker: truckerAccepted ? share(order.transportCost) : 0,
    platform: share(order.commissionAmount),
  );
}

/// Whether the buyer may end a paid [order] by their own choice now: until
/// the farmer accepted for free, then against the fee. A truck order until
/// the server's [Order.buyerCancelUntil] (the crops may be loaded after it);
/// a self-pickup order until the pickup judgement decides it. Never once the
/// transport failed, which is free (`isTransportFailureCancelOpen`).
bool isBuyerOwnCancelOpen(Order order, DateTime nowUtc) {
  if (!orderHasCancelFee(order)) return false;
  if (order.status == OrderStatus.funded) return true;
  if (order.status != OrderStatus.accepted) return false;
  if (orderHasTrip(order)) {
    final until = order.buyerCancelUntil;
    return until != null && nowUtc.isBefore(until);
  }
  final deadline = order.pickupDeadlineAt;
  return !isPickupJudgementStamped(order) ||
      deadline == null ||
      nowUtc.isBefore(deadline);
}

/// Whether the buyer of an accepted truck [order] is past the time to cancel
/// it, while the truck still has time to come.
bool isBuyerOwnCancelClosed(Order order, DateTime nowUtc) {
  final deadline = order.pickupDeadlineAt;
  return orderHasCancelFee(order) &&
      order.status == OrderStatus.accepted &&
      orderHasTrip(order) &&
      !isBuyerOwnCancelOpen(order, nowUtc) &&
      (deadline == null || nowUtc.isBefore(deadline));
}

/// What a payee gets of a cancelled order: their [share] of the cancel fee
/// ([Order.cancelFeeFarmer] or [Order.cancelFeeTrucker]), null for none.
double? cancelFeeShare(double? share) => (share ?? 0) > 0 ? share : null;

int _santim(double etb) => (etb * 100).round();
