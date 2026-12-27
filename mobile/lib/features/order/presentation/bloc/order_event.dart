import 'package:equatable/equatable.dart';

import 'package:wereda_connect/core/models/order_check_in.dart';
import 'package:wereda_connect/core/models/order_delivery_location.dart';

/// Base class for order events.
abstract class OrderEvent extends Equatable {
  const OrderEvent();

  @override
  List<Object?> get props => [];
}

/// Load orders for the authenticated user.
class LoadUserOrders extends OrderEvent {
  final String userId;
  final String? role;

  const LoadUserOrders({required this.userId, this.role});

  @override
  List<Object?> get props => [userId, role];
}

/// Filter orders by status.
class FilterOrders extends OrderEvent {
  final String userId;
  final String? role;
  final String? statusFilter;

  const FilterOrders({
    required this.userId,
    this.role,
    this.statusFilter,
  });

  @override
  List<Object?> get props => [userId, role, statusFilter];
}

/// Accept an order (farmer action).
class AcceptOrder extends OrderEvent {
  final String orderId;
  final String farmerId;

  const AcceptOrder({required this.orderId, required this.farmerId});

  @override
  List<Object?> get props => [orderId, farmerId];
}

/// Reject an order (farmer action).
class RejectOrder extends OrderEvent {
  final String orderId;
  final String farmerId;
  final String? reason;

  /// Why the farmer declines, one of `farmerDeclineReasons`.
  final String? declineReason;

  const RejectOrder({
    required this.orderId,
    required this.farmerId,
    this.reason,
    this.declineReason,
  });

  @override
  List<Object?> get props => [orderId, farmerId, reason, declineReason];
}

/// ESC-15: the trucker accepts the transport request of an order whose
/// farmer accepted.
class TruckerAcceptOrder extends OrderEvent {
  final String orderId;
  final String truckerId;

  const TruckerAcceptOrder({required this.orderId, required this.truckerId});

  @override
  List<Object?> get props => [orderId, truckerId];
}

/// ESC-15: the trucker declines the transport request, or drops out of an
/// accepted order before pickup. [declineReason] is a reason code.
class TruckerDeclineOrder extends OrderEvent {
  final String orderId;
  final String truckerId;
  final String? declineReason;

  const TruckerDeclineOrder({
    required this.orderId,
    required this.truckerId,
    this.declineReason,
  });

  @override
  List<Object?> get props => [orderId, truckerId, declineReason];
}

/// Create a new order (buyer action).
class CreateOrder extends OrderEvent {
  final String listingId;
  final String buyerId;
  final String farmerId;
  final String buyerName;
  final String farmerName;
  final String cropType;
  final double quantity;
  final double pricePerUnit;
  final String? tripId;
  final String? truckerId;
  final String? truckerName;
  final double? transportCost;
  final double? commissionRate;

  /// LT-12: the buyer's optional drop-off landmark.
  final String? dropoffNote;

  /// LT-14: the order's own drop-off point (the picked place's point).
  final DeliveryPoint? deliveryPoint;

  const CreateOrder({
    required this.listingId,
    required this.buyerId,
    required this.farmerId,
    required this.buyerName,
    required this.farmerName,
    required this.cropType,
    required this.quantity,
    required this.pricePerUnit,
    this.tripId,
    this.truckerId,
    this.truckerName,
    this.transportCost,
    this.commissionRate,
    this.dropoffNote,
    this.deliveryPoint,
  });

  @override
  List<Object?> get props => [
        listingId,
        buyerId,
        farmerId,
        buyerName,
        farmerName,
        cropType,
        quantity,
        pricePerUnit,
        tripId,
        truckerId,
        truckerName,
        transportCost,
        commissionRate,
        dropoffNote,
        deliveryPoint,
      ];
}

/// Submit payment proof for an order (buyer action).
///
/// [paymentMethod] selects the rail: `cbe_transfer` or `telebirr`. In demo
/// builds [cbeTransactionId] carries the payment reference for either rail (a
/// mock reference is generated when the buyer doesn't enter a real one). Live
/// Telebirr payments send none: the server's checkout matches them (ESC-44).
class SubmitPayment extends OrderEvent {
  final String orderId;
  final String? cbeTransactionId;
  final String paymentMethod;

  const SubmitPayment({
    required this.orderId,
    this.cbeTransactionId,
    this.paymentMethod = 'cbe_transfer',
  });

  @override
  List<Object?> get props => [orderId, cbeTransactionId, paymentMethod];
}

/// Cancel an order (buyer or farmer action).
class CancelOrder extends OrderEvent {
  final String orderId;
  final String userId;
  final String? reason;

  const CancelOrder({
    required this.orderId,
    required this.userId,
    this.reason,
  });

  @override
  List<Object?> get props => [orderId, userId, reason];
}

/// Lite: the buyer or the farmer marks an accepted request as completed.
class CompleteOrder extends OrderEvent {
  final String orderId;
  final String userId;

  const CompleteOrder({required this.orderId, required this.userId});

  @override
  List<Object?> get props => [orderId, userId];
}

/// LT-12: the buyer adds, changes or clears (null or blank) the drop-off
/// landmark of an order before pickup.
class UpdateDropoffNote extends OrderEvent {
  final String orderId;
  final String buyerId;
  final String? dropoffNote;

  const UpdateDropoffNote({
    required this.orderId,
    required this.buyerId,
    this.dropoffNote,
  });

  @override
  List<Object?> get props => [orderId, buyerId, dropoffNote];
}

/// LT-14: the buyer changes the order's drop-off point before pickup.
class UpdateDeliveryLocation extends OrderEvent {
  final String orderId;
  final String buyerId;
  final DeliveryPoint point;

  const UpdateDeliveryLocation({
    required this.orderId,
    required this.buyerId,
    required this.point,
  });

  @override
  List<Object?> get props => [orderId, buyerId, point];
}

/// ESC-34 (FUP-285): [userId]'s arrival check-in of [kind] at the farm: the
/// trucker's (or self-pickup buyer's) "I have arrived" with its GPS [fix],
/// or the farmer's "Crops are ready", whose fix is optional.
class CheckInAtPickup extends OrderEvent {
  final String orderId;
  final String userId;
  final String kind;
  final HandoffCheckInFix? fix;

  const CheckInAtPickup({
    required this.orderId,
    required this.userId,
    required this.kind,
    this.fix,
  });

  @override
  List<Object?> get props => [
        orderId,
        userId,
        kind,
        fix?.latitude,
        fix?.longitude,
        fix?.accuracyM,
      ];
}

/// ESC-36 (FUP-336): the trucker's "Arrived at drop-off" on [orderId]: the
/// arrival photo of [deliveryId] first ([arrivalPhotoRef], null when the
/// delivery has it already), then the check-in with its GPS [fix].
class CheckInAtDropoff extends OrderEvent {
  final String orderId;
  final String userId;
  final String deliveryId;
  final HandoffCheckInFix fix;
  final String? arrivalPhotoRef;

  const CheckInAtDropoff({
    required this.orderId,
    required this.userId,
    required this.deliveryId,
    required this.fix,
    this.arrivalPhotoRef,
  });

  @override
  List<Object?> get props => [
        orderId,
        userId,
        deliveryId,
        fix.latitude,
        fix.longitude,
        fix.accuracyM,
        arrivalPhotoRef,
      ];
}

/// Load a single order by its ID.
class LoadOrderById extends OrderEvent {
  final String orderId;

  /// ESC-23: a reload behind an order already on screen (the server's copy
  /// just reached the device). No loading state, and a failed or empty read
  /// changes nothing, so the screen and its actions are never blocked.
  final bool quiet;

  const LoadOrderById({required this.orderId, this.quiet = false});

  @override
  List<Object?> get props => [orderId, quiet];
}
