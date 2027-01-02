import 'package:wereda_connect/core/config/environment.dart';
import 'package:wereda_connect/core/models/order.dart';
import 'package:wereda_connect/core/models/order_check_in.dart';
import 'package:wereda_connect/core/models/order_commitment.dart';

/// Shared order-status semantics (specs/contracts/order-lifecycle.md),
/// consumed by the dashboard overview tiles and the profile
/// "In Escrow (ETB)" stat so the web and Isar paths cannot drift.

/// Statuses where the buyer's money is held in escrow — funded through
/// delivered, plus disputed and (ESC-15) a funded order whose transport fell
/// through. Excludes disbursing and later: the money is already leaving escrow.
const Set<OrderStatus> escrowHeldOrderStatuses = {
  OrderStatus.funded,
  OrderStatus.awaitingTransport,
  OrderStatus.accepted,
  OrderStatus.pickupConfirmed,
  OrderStatus.inTransit,
  OrderStatus.delivered,
  OrderStatus.disputed,
};

/// Statuses whose quantity the server took off the crop listing when the
/// order was funded (a reject or cancel puts it back; a resolved dispute does
/// not, order-lifecycle.md). My Crops counts these as ordered.
const Set<OrderStatus> listingStockTakenOrderStatuses = {
  ...escrowHeldOrderStatuses,
  OrderStatus.disbursing,
  OrderStatus.settled,
  OrderStatus.disputeResolved,
};

/// Statuses of an order that still needs its crop listing: the server refuses
/// to delete a listing while one of its orders is in one (crop-listing-api.md
/// 1.7.0 rule 10, `CROP_HAS_ACTIVE_ORDERS`). The farmer's Delete checks the
/// orders this device knows against them first (SIM-56), so a listing is not
/// removed from under a paid order where the server's check is off.
const Set<OrderStatus> listingRemovalBlockingOrderStatuses = {
  OrderStatus.paymentSubmitted,
  OrderStatus.funded,
  OrderStatus.awaitingTransport,
  OrderStatus.accepted,
};

/// Buyer-facing "active" orders: in flight from creation through acceptance.
const Set<OrderStatus> activeOrderStatuses = {
  OrderStatus.created,
  OrderStatus.pendingPayment,
  OrderStatus.paymentSubmitted,
  OrderStatus.funded,
  OrderStatus.awaitingTransport,
  OrderStatus.accepted,
};

/// The goods arrived: delivered, and the money stages after it. ESC-09: after
/// delivered the order follows its money to disbursing (which can last days
/// while a manual payout waits) and settled. The buyer may rate the farmer and
/// trucker at any of them (rating-api.md 1.1.0).
const Set<OrderStatus> deliveredOrderStatuses = {
  OrderStatus.delivered,
  OrderStatus.disbursing,
  OrderStatus.settled,
};

/// ESC-48: statuses at which the parties of an order may reach each other
/// (order-lifecycle.md 2.0.0): from the farmer's accept until the money goes
/// back. In `funded` and `awaitingTransport` the farmer's answer decides
/// (ESC-15, [isOrderContactOpen]). Only the fallback for an order the server
/// has not judged yet ([Order.contactOpen] null); the server's flag also
/// closes contact after an admin override refund, which the status alone does
/// not show, and for a trucker who has not committed.
const Set<OrderStatus> contactOpenOrderStatuses = {
  OrderStatus.funded,
  OrderStatus.awaitingTransport,
  OrderStatus.accepted,
  OrderStatus.pickupConfirmed,
  OrderStatus.inTransit,
  OrderStatus.delivered,
  OrderStatus.disbursing,
  OrderStatus.settled,
  OrderStatus.disputed,
};

/// Lite (WC-281, `specs/contracts/lite-mode.md` sections 3 and 4): the buyer
/// and the farmer of a request write to each other from `created` on, until
/// it is rejected or cancelled. A completed (`settled`) request stays open.
const Set<OrderStatus> liteContactOpenOrderStatuses = {
  OrderStatus.created,
  OrderStatus.accepted,
  OrderStatus.settled,
};

/// Lite: every status a request can have. A Lite client can still hold an
/// order in another one (paid, in delivery, disputed: made in the full app
/// before Lite was installed over it, or old data on the server). Such an
/// order is shown as an older order, with nothing to do
/// ([isLiteLegacyOrderStatus]).
const Set<OrderStatus> liteOrderStatuses = {
  OrderStatus.created,
  OrderStatus.accepted,
  OrderStatus.rejected,
  OrderStatus.cancelled,
  OrderStatus.settled,
};

/// Lite: the requests My Crops counts against a listing, those still open
/// (waiting for the farmer, or accepted). A request reserves no stock, so
/// one that is completed, rejected or cancelled no longer asks for any.
const Set<OrderStatus> liteListingRequestedOrderStatuses = {
  OrderStatus.created,
  OrderStatus.accepted,
};

/// The statuses My Crops counts per listing in this build:
/// [liteListingRequestedOrderStatuses] in Lite, else
/// [listingStockTakenOrderStatuses].
Set<OrderStatus> currentListingCountedOrderStatuses() => Environment.lite
    ? liteListingRequestedOrderStatuses
    : listingStockTakenOrderStatuses;

/// Whether this is a Lite build looking at a full-app [status].
bool isLiteLegacyOrderStatus(OrderStatus status, {bool? lite}) =>
    (lite ?? Environment.lite) && !liteOrderStatuses.contains(status);

/// Whether this is a Lite build looking at an order of the full app
/// (lite-mode.md section 2, 1.1.1): one in a full-app status
/// ([isLiteLegacyOrderStatus]) or one that carries a payment mark. A paid
/// order the farmer accepted is `accepted` like a Lite request, so the status
/// alone does not tell. The server never moves such a row
/// (`ORDER_STATUS_NOT_AVAILABLE`), so the client shows it read-only.
///
/// The client keeps two of the server's payment marks
/// ([Order.paymentVerifiedAt], [Order.cbeTransactionId]); no Lite write sets
/// either.
bool isLiteLegacyOrder(Order order, {bool? lite}) {
  if (!(lite ?? Environment.lite)) return false;
  return !liteOrderStatuses.contains(order.status) ||
      order.paymentVerifiedAt != null ||
      (order.cbeTransactionId?.trim().isNotEmpty ?? false);
}

/// Lite (lite-mode.md 1.1.0): the statuses at which a request carries the
/// two phone numbers. Not `created`: until the farmer accepts, the buyer
/// reveals the number from the crop listing and the farmer has no Call.
const Set<OrderStatus> litePhoneOpenOrderStatuses = {
  OrderStatus.accepted,
  OrderStatus.settled,
};

/// The statuses at which contact is open in this build:
/// [liteContactOpenOrderStatuses] in Lite, else [contactOpenOrderStatuses].
Set<OrderStatus> currentContactOpenOrderStatuses() =>
    Environment.lite ? liteContactOpenOrderStatuses : contactOpenOrderStatuses;

/// ESC-48: statuses before contact opens, when the order screens say when it
/// will open (`funded`: at the farmer's accept; earlier: after payment).
const Set<OrderStatus> contactNotYetOpenOrderStatuses = {
  OrderStatus.created,
  OrderStatus.pendingPayment,
  OrderStatus.paymentSubmitted,
  OrderStatus.paymentFailed,
  OrderStatus.funded,
};

/// ESC-48: whether the parties of [order] may call, copy and message each
/// other. The server's [Order.contactOpen] decides; a status outside the open
/// set always closes (a local cancel or reject not synced yet), and so does a
/// funded order the farmer has not accepted (ESC-15).
///
/// Lite: the thread is open in [liteContactOpenOrderStatuses], whatever
/// [Order.contactOpen] says: since lite-mode.md 1.1.0 that flag follows the
/// phones (absent at `created`, and when one side blocked the other), not the
/// thread. A message the server will not take comes back refused
/// (`MESSAGE_BLOCKED`, `MESSAGE_CONTACT_LOCKED`) and says why.
bool isOrderContactOpen(Order order) {
  if (Environment.lite) {
    // An order of the full app is read-only in Lite (lite-mode.md 1.1.1).
    return !isLiteLegacyOrder(order) &&
        liteContactOpenOrderStatuses.contains(order.status);
  }
  if (!contactOpenOrderStatuses.contains(order.status)) return false;
  if ((order.status == OrderStatus.funded ||
          order.status == OrderStatus.awaitingTransport) &&
      farmerResponseOf(order) != CommitmentResponse.accepted) {
    return false;
  }
  return order.contactOpen ?? true;
}

/// ESC-48: the phone of the party [userId] of [order], or null when the order
/// is closed for contact or the server sent no number.
String? orderPartyPhone(Order order, String userId) {
  if (!isOrderContactOpen(order)) return null;
  // Lite: numbers only once accepted, and never when the server closed
  // them (a block). A number kept from before is not shown either.
  if (Environment.lite &&
      (!litePhoneOpenOrderStatuses.contains(order.status) ||
          order.contactOpen == false)) {
    return null;
  }
  final phone = userId == order.buyerId
      ? order.buyerPhone
      : userId == order.farmerId
          ? order.farmerPhone
          : userId == order.truckerId
              ? order.truckerPhone
              : null;
  final trimmed = phone?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

/// Enum-name forms for O(1) matching of statuses parsed off the wire
/// (see order_status_wire.dart).
final Set<String> escrowHeldOrderStatusNames =
    escrowHeldOrderStatuses.map((s) => s.name).toSet();
final Set<String> activeOrderStatusNames =
    activeOrderStatuses.map((s) => s.name).toSet();

/// ESC-06: an accepted order nobody picked up by its server-stamped
/// [Order.pickupDeadlineAt] counts as a transport failure, and its buyer may
/// cancel it for a full refund (order-lifecycle.md 1.15.0). This uses the
/// device clock to show the action; the server decides with its own clock.
/// Never on an order stamped for the pickup judgement (ESC-34,
/// order-lifecycle.md 2.15.0): the check-ins decide it and the server
/// refuses that cancel.
bool isTransportFailureCancelOpen(Order order, DateTime nowUtc) {
  final deadline = order.pickupDeadlineAt;
  return order.status == OrderStatus.accepted &&
      !isPickupJudgementStamped(order) &&
      deadline != null &&
      !nowUtc.isBefore(deadline);
}

/// ETB locked in escrow on one order: the stored full total when present,
/// else the crop subtotal (quantity × price) for legacy orders created
/// before the cost breakdown existed.
double orderEscrowValue({required double subtotal, double? orderTotal}) {
  final total = orderTotal ?? 0;
  return total > 0 ? total : subtotal;
}

/// The farmer's own leg of an escrow-held order: the stored crop cost when
/// present, else the crop subtotal (quantity × price). Never the transport fee
/// or the platform commission, which belong to the trucker and the platform.
double farmerEscrowShare({required double subtotal, double? cropCost}) {
  final crop = cropCost ?? 0;
  return crop > 0 ? crop : subtotal;
}

/// Defensive double for wire JSON values (number or numeric string).
double wireDouble(dynamic value) => switch (value) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s) ?? 0,
      _ => 0,
    };
