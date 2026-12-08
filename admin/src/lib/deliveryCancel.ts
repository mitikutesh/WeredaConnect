/**
 * FUP-19 (spec E9, delivery-verification-api.md 2.9.0): when the transaction page offers an admin the cancel of a
 * delivery after pickup. The server checks every rule again (the order's status and every escrow behind the
 * delivery); the page only avoids offering what it would refuse.
 */

/** Picked up and not delivered: the only deliveries an admin cancels. */
const CANCELLABLE_DELIVERY_STATUSES = new Set(["pickedUp", "inTransit"]);

/** Escrow statuses that hold and govern no money any more. */
const SETTLED_ESCROW_STATUSES = new Set(["completed", "cancelled", "refunded"]);

/**
 * Whether the page offers the cancel for this delivery status. FUP-352: a delivery whose order row is missing (left by a
 * `settle_as_is` verdict) may also be `pending`, the goods still at the farm.
 */
export function canAdminCancelDelivery(status: string, orderMissing = false): boolean {
  return CANCELLABLE_DELIVERY_STATUSES.has(status) || (orderMissing && status === "pending");
}

/** The money behind the delivery is decided: no escrow on the page, or one that is settled. */
export function deliveryMoneyDecided(escrowStatus: string | null | undefined): boolean {
  return !escrowStatus || SETTLED_ESCROW_STATUSES.has(escrowStatus);
}

/**
 * FUP-352: the dispute's delivery when its order row is missing (a `settle_as_is` verdict leaves such a delivery
 * `pending`, `pickedUp` or `inTransit`): the escrow names an order, the evidence is loaded and carries the delivery
 * but no order. Null otherwise, and while the evidence is still loading.
 */
export function orphanDeliveryOf(
  escrow: Record<string, unknown>,
  evidence: { order?: Record<string, unknown>; delivery?: Record<string, unknown> } | undefined,
): Record<string, unknown> | null {
  if (!escrow.orderId || !evidence || evidence.order || !evidence.delivery) return null;
  return evidence.delivery.deliveryId ? evidence.delivery : null;
}

/** A reason for the cancel, 10 to 500 characters once trimmed (the server's rule). */
export function isValidDeliveryCancelReason(value: string): boolean {
  const length = value.trim().length;
  return length >= 10 && length <= 500;
}
