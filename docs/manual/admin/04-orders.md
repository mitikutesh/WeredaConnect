# Orders, commitments and deadlines

What this chapter covers: how a buyer orders crops, how the farmer and the trucker commit to a paid order, every order status and the moves between them, every deadline and the scheduled jobs that enforce them, the pickup and drop-off judgements, cancellations, the Stuck Orders queue and the admin actions on an order, and who is notified of what.
Money is covered in chapter 06 (payments, escrow, commission) and chapter 07 (disputes, refunds, manual payouts). Reputation points and restrictions are covered in chapter 08. This chapter only says when an order event creates money or reputation consequences.

---

## 1. Who does what

| Role | What they can do on an order |
|---|---|
| Buyer | Creates the order on a crop listing, optionally naming a trip (trucker transport) or no trip (self-pickup). Pays. Cancels an unpaid order. Cancels in some later cases (section 10). Confirms the delivery or disputes it. Only a user whose role is `buyer` can create an order. |
| Farmer | Accepts or declines a paid order (the "farmer response"). Prepares the crops. Can cancel an order they accepted (before pickup, with a fresh sign-in) or one whose transport fell through. Sends the "Crops are ready" check-in when the pickup judgement is on. |
| Trucker | Owns the trip the buyer named. Accepts or declines the transport request once the farmer has accepted. Can drop out of an accepted order before pickup (fresh sign-in). Creates the delivery, scans at pickup, checks in at pickup and drop-off. A trucker can never set an order status by name except the three logistics catch-ups (`pickup_confirmed`, `in_transit`, `delivered`). |
| System | Funds the order, moves it on deadlines, follows the delivery and the money, judges pickups and drop-offs. |
| Admin | Reads every order in the admin console. On an order: re-opens a judged pickup (`reopen-pickup`), re-opens a judged trucker no-show (`reopen-no-show`), changes the commission of an unpaid order (`commission`). Money actions are in chapter 06. |

Anyone who is not the order's buyer, farmer or trucker gets `ORDER_UNAUTHORIZED: You can only update orders you are a participant in.` and a role-forbidden fraud signal is recorded on them.

Sources: server/src/Functions/SyncFunction.cs (ProcessOrderCreateAsync, ProcessOrderUpdateAsync, ValidateOrderTransitionAuth), server/src/Functions/AdminFunction.PickupReopen.cs (HandleOrderActionAsync)

---

## 2. Feature flags and configuration

Most of the behaviour in this chapter depends on flags set per environment in `infra/lib/config/environments.ts` and passed to the Lambdas as environment variables by `infra/lib/stacks/api-stack.ts`.

| Flag (config name / env var) | dev | staging | prod | What it changes |
|---|---|---|---|---|
| `commitmentsEnabled` / `COMMITMENTS_ENABLED` | on | off | off | Sequential farmer then trucker commitments, the `awaiting_transport` status, trip bookings (capacity reservation), the deadlines T3, T4, T5, the 15 minute deadline sweep, the daily deadline repair, the order-create lead before departure, per-party contact. Off: the farmer's accept alone makes the order `accepted`, no trucker is asked, the buyer may cancel a `funded` order. Set on the sync, order-cron and Telebirr webhook Lambdas; escrow and escrow-cron read it to release trip bookings of orders they cancel, and the trips browse reads it to report the order lead time. |
| `pickupClassification` / `PICKUP_CLASSIFICATION_ENABLED` | off | off | off | The pickup judgement by arrival check-ins (section 8). Works only together with `COMMITMENTS_ENABLED`. Sync and order-cron Lambdas. |
| `dropoffClassification` / `DROPOFF_CLASSIFICATION_ENABLED` | off | off | off | The drop-off judgement at T8 and T9 (section 9). Works only together with `COMMITMENTS_ENABLED`. Sync, deliveries, order-cron, admin and orders Lambdas. |
| `buyerCancelFeeRate` / `BUYER_CANCEL_FEE_RATE` | 0.01 | off | off | The buyer's cancel fee (section 10.1): a fraction above 0 and at most 0.1. Orders created while it is set, with commitments and the escrow ledger on, carry `cancelFeeRate` and keep it. Sync Lambda only. Production needs the fee in the terms of service first. |
| `minOrderAppBuild` / `MIN_ORDER_APP_BUILD` | 3 | 3 | 3 | Every order operation from an app whose `X-App-Build` header is below 3 is refused: `APP_UPDATE_REQUIRED: This version of the app is too old for orders. Update WeredaConnect to continue.` With no header at all: the same text under `ORDER_VALIDATION`. 0 turns the gate off. Sync Lambda only. |
| `reputationPenalties` / `REPUTATION_PENALTIES_ENABLED` | off | off | off | Records reputation events from order changes and turns on the restriction gates (a restricted farmer or trucker cannot accept, a buyer cannot order from a restricted farmer or trucker). Chapter 08. |
| `timeoutPenalties` / `REPUTATION_TIMEOUT_PENALTIES_ENABLED` | off | off | off | Whether a missed response window (`RESPONSE_EXPIRED`) carries points. Chapter 08. |
| `fraudHoldEnabled` / `FRAUD_HOLD_ENABLED` | on | off | off | Escrow `held` for review. A held order escrow blocks the farmer's and the trucker's accept (section 6.4). Chapter 06. |
| `TELEBIRR_MOCK` (derived) | on | on | never | Set on the sync Lambda when the environment is not prod and the live Telebirr gateway is not enabled. A `payment_submitted` order is then funded at once by the server (mock auto-fund). |

The order timings are SSM parameters, listed in section 11.

Admin tip: in staging and prod today, `COMMITMENTS_ENABLED` is off. Sections 6 (commitments), 7.3 (`awaiting_transport`), the T3, T4, T5 deadlines and the 15 minute sweep do not act there. Read every statement below with that in mind.

Sources: infra/lib/config/environments.ts (commitmentsEnabled, pickupClassification, dropoffClassification, minOrderAppBuild, reputationPenalties, timeoutPenalties, fraudHoldEnabled), infra/lib/stacks/api-stack.ts (syncTelebirrMock, commitmentsEnabled, OrderCronFunction environment), server/src/Helpers/OrderAppBuildGate.cs, server/src/Services/OrderCommitment.cs (IsEnabled), server/src/Functions/SyncFunction.HandoffCheckIn.cs (PickupJudgementOn), server/src/Functions/SyncFunction.DropoffCheckIn.cs (DropoffJudgementOn)

---

## 3. Order statuses

Statuses travel `snake_case` on the wire (section 14). The contract describes three payment levels: Pending Payment means "the buyer has not paid yet", Payment Submitted means "the buyer says they paid, it is being checked", Funded means "the money is verified and held in escrow, safe for the farmer to act". The code follows these levels.

| Status (wire) | Meaning | Money | Set by |
|---|---|---|---|
| `created` | The buyer placed the order. | None paid. | Buyer (create). The server forces this status on create. |
| `pending_payment` | Waiting for the buyer to pay. The server stamps `pendingPaymentAt` each time the order enters it. | None paid. | Buyer |
| `payment_submitted` | The buyer started a payment. Not verified yet. The server stamps `paymentSubmittedAt` (the payment clock). | Claimed, not confirmed. | Buyer |
| `payment_failed` | No payment confirmed within T2. The buyer may pay again or cancel. | None confirmed. | System only (order cron) |
| `funded` | The payment is confirmed and held in escrow. With commitments on, the order also waits here for the farmer's answer and then the trucker's. | Held in escrow. | System only |
| `awaiting_transport` | Commitments on only. The money is held but the transport fell through; the buyer must decide within T5. | Held. | System only |
| `accepted` | Everyone committed. Commitments off: the farmer accepted. Commitments on: the farmer accepted a self-pickup order, or the trucker accepted a trip order. | Held. | Farmer (self-pickup, or flag off), trucker's accept (trip order, flag on), admin re-open of a no-show |
| `pickup_confirmed` | The crops were handed over (QR scan at pickup). | Held. | System, following the delivery. A party may request it only when the active delivery is already `pickedUp` or later. Admin re-open with `handoff_confirmed`. |
| `in_transit` | The crops are on the road. | Held. | System, following the delivery. A party may request it only when the delivery is already `inTransit` or later. |
| `delivered` | The buyer confirmed the delivery (or the system confirmed it for a silent buyer at T9). Opens the 48 hour dispute window. | Held, release pending. | System, following the delivery. A party may request it only when the active delivery is already `delivered`. A self-pickup order jumps here from `accepted`. |
| `disbursing` | The release is committed; payouts are under way. | Leaving escrow. | System only (follows the escrow, chapter 06) |
| `settled` | Every payout leg is paid. Terminal. | Paid out. | System only |
| `cancelled` | Cancelled by a party, a deadline, a judgement or an admin refund. Any held money is refunded. Terminal. | Refunded, or none was paid. | Buyer, farmer, system |
| `rejected` | The farmer declined the paid order. Refund scheduled. Terminal. | Refunded. | Farmer |
| `disputed` | A dispute froze the escrow. Ratings are blocked. | Frozen. | System only |
| `dispute_resolved` | An admin recorded a dispute verdict or disposition. Terminal. | Released or refunded per verdict. | System only |

The statuses a client can never request (answered `ORDER_UNAUTHORIZED: '<status>' is a system-managed transition.`): `funded`, `disbursing`, `settled`, `dispute_resolved`, `payment_failed`, `disputed`, `awaiting_transport`.

Sources: server/src/Functions/SyncFunction.cs (OrderTransitions, ValidateOrderTransitionAuth, ProcessOrderUpdateAsync), specs/contracts/order-lifecycle.md (Status Reference)

---

## 4. Placing an order (buyer)

### 4.1 What the buyer chooses

1. A crop listing and a quantity in kilograms. The place-order form names the most that can be ordered: the listing's stock (listing `quantity` in quintals times 100) or, when a truck is chosen and has less room, the truck's room.
2. Transport: either a trip (a trucker's open trip, which fixes the trucker and the transport price) or no trip (self-pickup: the buyer collects at the farm). The choice is fixed at create: `tripId` and `truckerId` cannot change later, in any status. There is no "replacement truck" and no switch to self-pickup after the order exists.
3. Optionally a drop-off landmark note and a drop-off point (trip orders only; for a self-pickup order a drop-off point is ignored).

### 4.2 The checks, in the order the server runs them

The order arrives as a `POST /sync` operation (`entityType: order`, `action: create`). Nothing is written unless every check passes.

| # | Check | Refusal |
|---|---|---|
| 1 | App build at least `MIN_ORDER_APP_BUILD` (3) | `APP_UPDATE_REQUIRED: ...` (no header: `ORDER_VALIDATION: ...`) |
| 2 | Caller's role is `buyer` | `ORDER_UNAUTHORIZED: Only buyers can create orders.` (fraud signal) |
| 3 | `buyerId` equals the signed-in user | `ORDER_UNAUTHORIZED: buyerId must match authenticated user.` (fraud signal) |
| 4 | No commitment command in the payload (`farmerResponse`, `truckerResponse`, `declineReason`) | `ORDER_VALIDATION: ... cannot be set when creating an order.` (fraud signal) |
| 5 | Only known fields | `ORDER_VALIDATION: Unknown fields: ...` |
| 6 | Field rules: `listingId`, `buyerId`, `farmerId`, `buyerName`, `farmerName`, `cropType`, `quantity`, `pricePerUnit` present; `quantity` 0.01 to 1,000,000 kg; `pricePerUnit` above 0 and at most 10,000; `cropType` one of the allowed crops; names at most 100 characters; `cancelReason` and `rejectionReason` at most 500; `cbeTransactionId` at most 100; `paymentMethod` `telebirr`, `cbe_transfer` or none (null or empty; none is not stored, and the server sets no default); drop-off note and point rules | `ORDER_VALIDATION: <the problems>` (an unknown method: `paymentMethod must be telebirr or cbe_transfer.`) |
| 7 | Drop-off note carries no phone number | refused (drop-off note rules) |
| 8 | The buyer's fraud risk tier is not CRITICAL | `FRAUD_ACCOUNT_HELD: Your account is under review. Some actions are paused. Contact support.` |
| 9 | The buyer's profile can be read and has a name (display name, else the Fayda legal name). The server stamps `buyerName` from the profile, never from the app. | `ORDER_PROFILE_UNAVAILABLE: Your profile could not be read. Please try again later.` or `ORDER_PROFILE_INCOMPLETE: Add your name to your profile before placing an order.` These two are retried by the app. |
| 10 | The listing exists | `ORDER_VALIDATION: Listing not found.` |
| 11 | The listing is `available` | `ORDER_VALIDATION: Listing is not available for orders (status: <x>).` |
| 12 | `farmerId` is the listing's farmer | `ORDER_VALIDATION: farmerId must be the farmer on the listing.` |
| 13 | The buyer is not the farmer (self-order prevention) | `ORDER_VALIDATION: Self-trading not allowed. Buyer and farmer must be different users.` |
| 14 | `cropType` matches the listing | `ORDER_VALIDATION: cropType must match the listing.` |
| 15 | `pricePerUnit` equals the listing's `pricePerKg` within 0.01 ETB | `ORDER_VALIDATION: pricePerUnit must equal the listing price (X ETB/kg).` |
| 16 | Quantity cap: `quantity` (kg) is at most listing `quantity` (quintals) times 100, with a 0.001 kg tolerance | `ORDER_VALIDATION: quantity (X kg) exceeds the listing stock (Y kg).` |
| 17 | `tripId` and `truckerId` both present or both absent | `ORDER_VALIDATION: tripId and truckerId must be provided together.` |
| 18 | Trip exists | `ORDER_VALIDATION: Trip not found.` |
| 19 | Trip is `open` or `matched` | `ORDER_VALIDATION: Trip is not open for orders (status: <x>).` |
| 20 | `truckerId` is the trip's trucker | `ORDER_VALIDATION: truckerId must be the trucker on the trip.` |
| 21 | The trip has not left (its departure day in Ethiopia is not over). Any flag setting. | `ORDER_TRIP_NOT_ELIGIBLE: This trip has already left; choose another trip.` |
| 22 | Commitments on: the trip departs more than the response window (24 h) from now | `ORDER_VALIDATION: This trip leaves within 24 hours; choose a later trip.` (the number follows SSM `response-window-hours`) |
| 23 | Commitments on: the order fits the trip's free room (`remainingQuintals`, else `capacity`) | `TRIP_CAPACITY_EXCEEDED: The trip has only X quintals free.` |
| 24 | The trip has a positive `pricePerQuintal` | `ORDER_VALIDATION: Trip has no valid pricePerQuintal.` |
| 25 | A `transportCost` sent by the app equals `quantity / 100 x pricePerQuintal` within 0.01; without a trip it is absent or 0 | `ORDER_VALIDATION: transportCost must equal ...` or `transportCost requires a tripId.` |
| 26 | `REPUTATION_PENALTIES_ENABLED` on: the listing's farmer and the trip's trucker are not restricted or suspended | `REPUTATION_RESTRICTED: counterparty: This farmer or trucker can't take new orders right now.` If their account cannot be read: `The seller's account could not be checked. Please try again later.` (retried) |

The server then overwrites `farmerName` from the listing and `truckerName` from the trip (never the app's copy), stamps `pickupPlace` (the listing's location name) and `dropoffPlace` (the buyer's registered woreda), forces `status: created` and writes the order. A buyer cannot place an order twice under the same order id: the second create answers `conflict` (and a create naming someone else's order id records a fraud signal on the caller).

A client's `cancelReason` that spells a server code (for example `farmer_no_show`) or starts with "Auto-cancelled" is moved to `cancelNote`, so no app can pretend a system decision.

### 4.3 The money fields

The app's money fields are discarded; the server computes them from its own listing and trip records:

```
cropCost         = round2(quantity_kg x pricePerUnit)
commissionAmount = round2(cropCost x commissionRate)    rate from SSM commission-rate, default 0.05
transportCost    = round2(quantity_kg / 100 x trip pricePerQuintal)    0 without a trip
orderTotal       = cropCost + transportCost + commissionAmount
```

`round2` rounds to the santim, halves away from zero. Commission is never charged on transport. The commission rate is read from SSM (`COMMISSION_RATE_PARAM`) and cached for 15 minutes; if it cannot be read the default 0.05 is used. An admin can change the rate of one unpaid order (section 15.5).

Worked example: 500 kg of a crop at 18.99 ETB/kg, on a trip at 150 ETB per quintal, commission 5 %.

| Field | Calculation | Value (ETB) |
|---|---|---|
| `cropCost` | 500 x 18.99 | 9,495.00 |
| `commissionAmount` | 9,495.00 x 0.05 | 474.75 |
| `transportCost` | 500 / 100 x 150 | 750.00 |
| `orderTotal` | 9,495.00 + 750.00 + 474.75 | 10,719.75 |

The buyer pays 10,719.75. The farmer's leg is 9,495.00, the trucker's 750.00, the platform keeps 474.75 (chapter 06).

Sources: server/src/Functions/SyncFunction.cs (ProcessOrderCreateAsync, BindOrderToListing, BindOrderToTrip, ValidateOrderFields, RoundEtb, GetCommissionRate, KeepServerCancelCodesReserved, MinOrderKg, MaxOrderKg, MoneyTolerance, QuantityTolerance, DefaultCommissionRate, CommissionRateCacheTtl), server/src/Functions/SyncFunction.Reputation.cs (RefuseRestrictedCounterpartyAsync), server/src/Helpers/ReputationGate.cs, server/src/Helpers/RiskGatePolicy.cs, server/src/Helpers/OrderAppBuildGate.cs

---

## 5. Paying and funding

Payment itself (Telebirr checkout, KYC, step-up, refunds) is chapter 06. This section covers what matters for the order.

### 5.1 Payment gates on the order

When the buyer moves the order to `payment_submitted`, the server checks, in this order, before any money moves:

1. Commitments on, trip order: the trip is still `open` or `matched`, not deleted, has room for the order (unless it already holds this order), and departs more than 12 hours from now (SSM `departure-margin-hours`). Else `ORDER_VALIDATION: This trip is no longer available; place a new order.`
2. The listing still has the stock (0.001 kg tolerance). Else `ORDER_VALIDATION: quantity (X kg) exceeds the listing stock (Y kg). Place a new order.` A listing that is gone or unreadable is not judged here.
3. The buyer's risk tier is not CRITICAL (`FRAUD_ACCOUNT_HELD`).
4. No party (buyer, farmer, trucker) is being or has been deleted.
5. KYC (`ORDER_KYC_REQUIRED`) and step-up (`AUTH_040`, `AUTH_041`), chapter 06.
6. Live gateway only: the total is 100 to 500,000 ETB (`ORDER_PAYMENT_TOTAL_OUT_OF_RANGE`), and only Telebirr is accepted (`ORDER_PAYMENT_METHOD_UNAVAILABLE: Bank transfer (cbe_transfer) is not available yet. Pay with Telebirr.`).

A `payment_submitted` order cannot be cancelled by the buyer (the transition is not in the status map): it waits for the funding or for T2.

### 5.2 How an order becomes `funded`

- Dev and staging (mock gateway): the server funds the order right after `payment_submitted`, as the system, and audits `payment_verified`.
- Live gateway: the Telebirr webhook funds the order in one write that only lands while the order is still `payment_submitted`.

Either way, the funding runs the same side effects, each idempotent per order:

1. The listing gives up the ordered stock (`quantity / 100` quintals, conditional on the listing still holding at least that much). At 0 the listing becomes `reserved`.
2. The order escrow `escrow-order-<orderId>` is created.
3. Commitments on: the funding write stamps `fulfillment` (`trucker` with a trip, else `self_pickup`), `pickupDate` (the trip's departure, trip orders only), `farmerResponse: pending`, `farmerDeadlineAt` (T3) and `truckerResponse: not_asked` (trip order) or `none` (self-pickup).
4. Commitments on, trip order: the order's quintals are reserved on the trip (atomic on `remainingQuintals`). A trip that is full sends the order straight to `awaiting_transport` (`transportFailure: trip_full`, `truckerResponse: failed_capacity`, nobody at fault). A trip that is cancelled or gone does the same with `trip_cancelled` and `truckerResponse: cancelled`. The farmer is not asked. A reservation that fails for a technical reason leaves the order `funded`; the trucker's accept reserves it later.

Out of stock at funding: if two orders race for the last stock and this one loses, nothing is taken from the listing, the escrow is still created, and the order goes `funded` to `cancelled` with `cancelReason: listing_out_of_stock`, `cancelledBy: system`, `faultParty: none`, and a full refund (commission included) is armed in the same transaction. No farmer penalty. An order whose farmer already accepted is never cancelled this way; it is logged with the alarm token `ORDER_STOCK_DECREMENT_FAILED` for a person to decide.

Sources: server/src/Functions/SyncFunction.cs (ProcessOrderUpdateAsync payment gates, TryAutoFundMockOrderAsync, LiveMinPaymentEtb, LiveMaxPaymentEtb), server/src/Functions/SyncFunction.Commitments.cs (CheckTripBookableForPaymentAsync, CheckListingStockForPaymentAsync), server/src/Services/OrderFundingService.cs (TryFundFromPaymentAsync, FundingStampsAsync, EnsureFundedSideEffectsAsync, EndOutOfStockAsync, ReserveTripCapacityAsync), server/src/Services/OrderCommitment.cs (FundingStamps)

---

## 6. Commitments (farmer, then trucker)

This whole section applies only with `COMMITMENTS_ENABLED` on (dev today). With it off, see 6.6.

### 6.1 The sequence

The rule is sequential: the farmer is asked first; the trucker is asked only after the farmer accepted. A trucker can never accept before the farmer.

1. Funding: the farmer is `pending` with a deadline (T3). The trucker is `not_asked` (trip order) or `none` (self-pickup).
2. The farmer answers.
   - Accept, self-pickup order: the order becomes `accepted`. `pickupDeadlineAt` (T7) is stamped.
   - Accept, trip order: the status stays `funded`. `farmerResponse: accepted`, `farmerRespondedAt`, `respondedAt` are stamped, and the trucker is asked: `truckerResponse: pending`, `truckerAskedAt`, `truckerDeadlineAt` (T4).
   - Accept, trip order whose trip already failed while the farmer was deciding (trip full, or trip cancelled): the order goes to `awaiting_transport` (`trip_full` with fault `none`, or `trip_cancelled` with fault `trucker`).
   - Decline: the order becomes `rejected` (`farmerResponse: declined`, `cancelledBy: farmer`, `faultParty: farmer`, the optional `declineReason` and `rejectionReason`). The refund is armed in the same transaction, the listing stock is restored and the trip capacity released.
3. The trucker answers (trip orders only, only the order's own trucker, only while the order is `funded`, the farmer has accepted and `truckerResponse` is `pending`).
   - Accept: the order becomes `accepted` (`truckerResponse: accepted`, `truckerRespondedAt`), `pickupDeadlineAt` is stamped, and the trip booking is confirmed in the same transaction. If the trip refuses because the funding never reserved the room, the server reserves it and retries once. If the trip is full the order goes to `awaiting_transport` (`trip_full`, `failed_capacity`, fault `none`); if the trip is cancelled or gone, `trip_cancelled`, `cancelled`, fault `trucker`. The trucker's command still answers `success` with that row.
   - Decline: `awaiting_transport` (`truckerResponse: declined`, `transportFailure: trucker_declined`, `faultParty: trucker`, `buyerChoiceDeadlineAt` = now + T5). Trip capacity released.
4. Drop-out (after accepting, before pickup):
   - The trucker sends a decline on an `accepted` order. It needs a fresh sign-in (a password entered in the last 300 seconds, `STEP_UP_MAX_AGE_SECONDS` default): else `AUTH_040: Please sign in again to cancel a delivery you accepted.` If the crops were already picked up: `ORDER_CANCEL_NOT_ALLOWED: The crops were already picked up.` Otherwise the pending delivery is cancelled first, then the order goes to `awaiting_transport` (`truckerResponse: cancelled`, `transportFailure: trucker_cancelled`, `faultParty: trucker`) and the capacity is released. A fraud pattern check (`cancel_after_fund`) runs on the trucker.
   - The farmer cancels an `accepted` order: see section 10.

The farmer's legacy request `status: accepted` or `status: rejected` on a `funded` order is treated as the accept or decline command.

### 6.2 Commands and refusals

Commands are `POST /sync` order updates with the client's `version`. Each is audited (`farmer_responded` or `trucker_responded`).

| Command | Who | Allowed when | Refusals |
|---|---|---|---|
| `farmerResponse: accept` | the order's farmer | `funded`, farmer `pending`, before `farmerDeadlineAt` | After the deadline: `ORDER_DEADLINE_PASSED: The time to answer this order has passed; the buyer is being refunded.` Already answered: `ORDER_RESPONSE_NOT_PENDING: This order was already answered.` A repeated accept (also on an order already `accepted` or `awaiting_transport` by this farmer) is a success with no write. Restricted farmer (penalties on): `REPUTATION_RESTRICTED`. Escrow held for review: `ORDER_VALIDATION: This order is under review and cannot be accepted. Contact support.` |
| `farmerResponse: decline` (+ optional `declineReason`) | the order's farmer | `funded`, farmer `pending`. Also accepted after the deadline until the cron cancels. | After accepting: `ORDER_RESPONSE_NOT_PENDING: You already accepted this order. Cancel it instead.` |
| `truckerResponse: accept` | the order's trucker | `funded`, farmer `accepted`, trucker `pending`, before `truckerDeadlineAt` | Farmer not yet accepted: `ORDER_RESPONSE_NOT_PENDING: The farmer has not accepted this order yet. You will be asked once they do.` After the deadline: `ORDER_DEADLINE_PASSED: The time to accept this transport request has passed.` Closed: `ORDER_RESPONSE_NOT_PENDING: This transport request is closed.` Repeat: success, no write. Restricted trucker (penalties on): `REPUTATION_RESTRICTED`. |
| `truckerResponse: decline` (+ optional `declineReason`) | the order's trucker | as accept; from `accepted` before pickup it is the drop-out | Drop-out without a fresh sign-in: `AUTH_040`. Goods picked up: `ORDER_CANCEL_NOT_ALLOWED`. In any other status: `ORDER_VALIDATION: The trucker cannot decline an order in status '<x>'.` |

Other refusals:

- A command value other than accept or decline: `ORDER_VALIDATION: Unknown command '<x>'. Send accept or decline.`
- `declineReason` must be one of `date`, `capacity`, `price`, `route`, `crop_not_ready`, `other`.
- A trucker command on a self-pickup order: `ORDER_UNAUTHORIZED: This order has no trucker.`
- A trucker command from anyone else: `ORDER_UNAUTHORIZED: Only the order's trucker can answer a transport request.`; a farmer command from anyone else: `ORDER_UNAUTHORIZED: Only the farmer can accept or decline the order.`
- A trucker command while commitments are off: `ORDER_VALIDATION: Transport requests are not enabled on this server yet.`
- A trip that cannot be read during a command: an unprefixed "The order's trip could not be read. Please try again later." (the app retries).

### 6.3 Server-only commitment fields an admin sees on an order

| Field | Values |
|---|---|
| `fulfillment` | `trucker`, `self_pickup` |
| `pickupDate` | the trip's departure (trip orders) |
| `farmerResponse` | `pending`, `accepted`, `declined`, `expired`, `no_show` |
| `truckerResponse` | `none` (self-pickup), `not_asked`, `pending`, `accepted`, `declined`, `expired`, `cancelled`, `failed_capacity`, `no_show` |
| `farmerDeadlineAt`, `truckerDeadlineAt`, `buyerChoiceDeadlineAt` | the deadlines T3, T4, T5 |
| `farmerRespondedAt`, `truckerAskedAt`, `truckerRespondedAt` | times |
| `transportFailure` | `trucker_declined`, `trucker_expired`, `trucker_cancelled`, `trip_cancelled`, `trip_full`, `trucker_no_show` |
| `declineReason` | the codes above |
| `cancelledBy` | `buyer`, `farmer`, `trucker`, `system` |
| `faultParty` | `farmer`, `trucker`, `buyer`, `none` (feeds reputation) |
| `farmerReminderAt`, `truckerReminderAt`, `buyerChoiceReminderAt`, `pickupOverdueNotifiedAt`, `pickupReminderAt`, `dropoffReminderAt`, `ratingReminderAt` | markers the cron stamps once |

An order funded before the commitments existed has no stamps. The server derives its answers: a `funded` or `awaiting_transport` row reads as farmer `pending`, any later status as `accepted`; a trip order reads as trucker `not_asked` while `funded` and `accepted` after.

### 6.4 Escrow held for review

If the order escrow is `held` (fraud review, chapter 06), the farmer's accept and the trucker's accept are refused with `ORDER_VALIDATION: This order is under review and cannot be accepted. Contact support.` Decline and cancel stay allowed. An escrow that cannot be read refuses the accept for now (retried by the app).

### 6.5 Contact between the parties

With commitments on, contact opens per party: the buyer and the farmer get each other's phone and chat once `farmerResponse: accepted`; anyone gets the trucker's phone and chat only once `truckerResponse: accepted`. A trucker who declined, expired or dropped out is removed from the phone list and the chat.

### 6.6 With commitments off (staging and prod today)

- No commitment stamps at funding; no trip capacity reserved; no lead time before departure at create.
- The farmer's accept (command or legacy status) moves `funded` to `accepted` directly and stamps `pickupDeadlineAt`. No trucker is asked; a trip order's trucker is considered committed.
- The buyer may cancel a `funded` order (full refund).
- The farmer may not cancel an `accepted` order (only the buyer cancels; the farmer gets `ORDER_UNAUTHORIZED: Only the buyer can transition to 'cancelled'.`).
- A farmer who never answers is not cancelled by a deadline. The order waits until the escrow's 7 day auto-refund sweep (chapter 06).

Sources: server/src/Services/OrderCommitment.cs (Decide, DecideFarmer, DecideTrucker, ResponseDeadline, TransportFailedFields, FarmerResponseOf, TruckerResponseOf, DeclineReasons), server/src/Functions/SyncFunction.Commitments.cs (ProcessCommitmentCommandAsync, WriteTruckerAcceptAsync, ParkTransportFailedAsync, CheckAcceptEscrowAsync, IsFreshSignIn), server/src/Functions/SyncFunction.cs (ProcessOrderUpdateAsync), server/src/Helpers/StepUpPolicy.cs, specs/contracts/order-lifecycle.md (Contact per party)

---

## 7. Transport

### 7.1 Trip order versus self-pickup

| | Trip order | Self-pickup |
|---|---|---|
| How chosen | The buyer names `tripId` and `truckerId` at create | No trip |
| `fulfillment` | `trucker` | `self_pickup` |
| Who commits | Farmer, then trucker | Farmer only |
| Who collects | The trucker (QR scan at the farm) | The buyer |
| `pickupDeadlineAt` (T7) | 48 h after the later of the trip's departure and the acceptance | 168 h (7 days) after the acceptance |
| Delivery | The trucker creates a delivery once the order is `accepted` | The buyer creates a self-pickup delivery |
| Order moves | `accepted` to `pickup_confirmed` to `in_transit` to `delivered` | `accepted` to `delivered` in one hop |

A delivery can only be created while the order is `accepted`, `pickup_confirmed` or `in_transit`; one created while a cancel is racing is refused (`DELIVERY_VALIDATION: The order no longer takes a delivery ...`). Delivery details are in [chapter 05 Delivery and live trip](./05-delivery-and-live-trip.md).

### 7.2 Trip bookings (commitments on)

- Reserved at funding (atomic on the trip's `remainingQuintals`), confirmed at the trucker's accept, released whenever the order leaves the trip: farmer decline, trucker decline, T4 expiry, drop-out, T3 expiry, cancels, no-show judgements.
- `matched` now means "fully booked" and only the server sets it (`TRIP_VALIDATION: 'matched' is set by the server when the trip is fully booked.`).
- Once a trip holds bookings, `departureDate`, `pricePerQuintal`, `fromWoreda`, `toWoreda` and the destination point are frozen, and `capacity` cannot drop below `bookedQuintals` (`TRIP_HAS_BOOKINGS: ...`).
- A trip with an order at `pickup_confirmed` or `in_transit` cannot be cancelled: `TRIP_HAS_BOOKINGS: Crops from this trip are already on the way; it can no longer be cancelled.`
- When a trip is cancelled, its orders cascade:
  - `funded` with the farmer still `pending`: only `truckerResponse: cancelled` is stamped. The farmer still decides; a later accept lands the order in `awaiting_transport`.
  - `funded` with the farmer accepted, or `accepted` before pickup: `awaiting_transport` with `transportFailure: trip_cancelled`, `faultParty: trucker`. The pending delivery is cancelled.
  - An `accepted` order whose delivery already left `pending` is left alone for the parties.
  - Failures are logged `TRIP_CANCEL_CASCADE_FAILED`. The deadline sweep re-checks the trip the next time the order is due, so a missed order heals.
- A trip that left (its Ethiopia day is over) with no booking and no live order is closed by the order cron as `cancelled` with `cancelReason: expired` (section 12.3).

### 7.3 `awaiting_transport`: the buyer decides

Entered when, with the money held, the transport failed: trucker decline, trucker deadline T4, drop-out, trip cancelled, trip full, or a judged trucker no-show. The farmer's commitment stands. The buyer has T5 (48 h, `buyerChoiceDeadlineAt`) and a reminder 6 h before.

The exits:

| Exit | Result |
|---|---|
| Buyer cancels | `cancelled`, `cancelReason: transport_failed_buyer_cancelled`, `cancelledBy: buyer`, fault as recorded. Full refund (`refundReason: order_transport_failed`), stock restored, booking released. |
| Farmer cancels (no sign-in needed) | `cancelled`, `cancelReason: farmer_cancelled`, `cancelledBy: farmer`, fault as recorded. Full refund (`order_transport_failed`), stock restored. Reputation records `CANCELLED_TRANSPORT_FAILED` with 0 points. |
| T5 passes | The cron cancels: `transport_not_arranged`, `cancelledBy: system`, `faultParty: none`. Full refund (`order_cancelled`), stock restored. |
| Admin re-opens a trucker no-show | Back to `accepted` or `pickup_confirmed` (section 15.4). |

There is no way today to pick another truck or switch to self-pickup from `awaiting_transport`.

Sources: server/src/Helpers/PickupDeadline.cs (Compute), server/src/Functions/SyncFunction.Commitments.cs (CheckBookedTripUpdate, CheckTripCancelAllowedAsync, CascadeTripCancelAsync, TryReleaseBookingAsync, CommittedCancelSpec, RouteCommittedCancelAsync), server/src/Functions/OrderCronFunction.cs (CloseDepartedTripsAsync, ExpireBuyerChoiceAsync), server/src/Helpers/ReputationPolicy.cs (BasePoints)

---

## 8. Pickup judgement (behind `pickupClassification`, off everywhere)

Applies only to orders that became `accepted` while `PICKUP_CLASSIFICATION_ENABLED` and `COMMITMENTS_ENABLED` were both on. Other orders keep the "pickup overdue" marker and the buyer's deadline cancel (section 10).

### 8.1 The stamp and the check-ins

The write that makes the order `accepted` also sets `pickupJudgement: pending`, an empty `checkIns` map and the farm's point (the listing's location at that moment, so a farmer who later moves the listing cannot push the trucker out of range).

Check-ins are `POST /sync` operations with `entityType: handoff_check_in`, entity id `<orderId>#<kind>`:

| Kind | Sent by | Location |
|---|---|---|
| `arrived_pickup` ("I have arrived") | the trucker, or the buyer on a self-pickup order | required; refused if more than 5 km from the farm point |
| `crops_ready` ("Crops are ready") | the farmer | optional; a fix more than 5 km away is kept but unmeasured |

Rules:

- Only the first check-in of each kind is kept. It does not change the order `version`.
- Every decision uses the server's receipt time (`receivedAt`), never the phone's clock. The phone's `capturedAt` is kept only if plausible (at most 5 minutes ahead of receipt and at most 30 days old).
- The window opens 24 hours before `pickupDate` (trip orders). A self-pickup order is open from the acceptance.
- A check-in received after `pickupDeadlineAt` is kept as late evidence and never counted (`CHECKIN_TOO_LATE: The pickup deadline passed before this check-in reached the server. It was kept for review.`).
- A fix flagged as a mock location is kept unmeasured and records `GPS_MOCKED` on the sender.
- A fix with accuracy coarser than 1,000 m is kept unmeasured too, with no signal. A check-in without an accuracy (older apps) is measured by its distance alone.

Check-in refusals: `CHECKIN_VALIDATION`, `CHECKIN_NOT_PARTY` ("Only the order's farmer says the crops are ready." or "Only the order's trucker (or the buyer collecting it) says they have arrived."), `CHECKIN_NOT_OPEN` (order not found, check-ins not open for this order, or no longer waiting for pickup), `CHECKIN_TOO_EARLY` (`Check-ins open at <time>, 24 hours before the pickup day.`), `CHECKIN_TOO_FAR` ("You are X km from the farm (at most 5 km)."), `CHECKIN_TOO_LATE`.

### 8.2 The judgement

At `pickupDeadlineAt` plus 1 minute (the settle margin), the order cron judges the order. Every outcome stamps `pickupJudgement`, `pickupJudgedAt` and `pickupOverdueNotifiedAt`.

| Situation at the deadline | Outcome | Order | Money | Reputation (chapter 08) |
|---|---|---|---|---|
| The delivery left `pending` (a scan reached the server) | `scanned` | unchanged (it lagged its delivery) | unchanged | none |
| No counted `arrived_pickup`, trip order | `trucker_no_show` | pending delivery cancelled first, then `awaiting_transport` (`transportFailure: trucker_no_show`, `truckerResponse: no_show`, `faultParty: trucker`, T5 starts). Trip capacity released. | held; the buyer chooses | `NO_SHOW` on the trucker (rule R10) |
| No counted `arrived_pickup`, self-pickup | `buyer_no_show` | `cancelled` (`cancelReason: buyer_no_show`, `cancelledBy: system`, `faultParty: buyer`), stock restored | full refund armed in the same transaction | none |
| Counted measured arrival, no counted `crops_ready` | `farmer_no_show` | `cancelled` (`farmer_no_show`, `farmerResponse: no_show`, `cancelledBy: system`, `faultParty: farmer`), stock and capacity back | full refund armed in the same transaction | `NO_SHOW` on the farmer (rule R11), the trucker or self-pickup buyer as reporter |
| Arrival not measurable (no farm point, a mocked fix, or a fix coarser than 1,000 m), no `crops_ready` | `unchecked_check_in` | stays `accepted`, admin queue | held | none automatic |
| Both counted, nothing scanned | `both_present_no_scan` | stays `accepted`, admin queue | held | none automatic |

If the absent party has a late check-in on record, the order also enters the admin queue as `late_pickup_evidence`.

After the judgement, a pickup scan on a judged order (not `scanned`) is refused `ORDER_DEADLINE_PASSED` and nothing is written. The buyer's deadline cancel is refused for a stamped order while the flag is on: `ORDER_CANCEL_NOT_ALLOWED: The pickup is judged from the arrival check-ins; you will be told the outcome.`

If the flag is turned off while orders wait, the cron clears `pickupJudgement` when the order falls due and stamps the ordinary overdue notice at the deadline.

Sources: server/src/Helpers/PickupJudgement.cs (Decide, CountedEntry, OpensAt, SettleMargin, RadiusKm, PlausibleCapturedAt, ReminderDueAt, HasLateEvidenceAgainst), server/src/Functions/OrderCronFunction.PickupJudgement.cs (JudgePickupAsync, JudgeTruckerNoShowAsync, JudgeCancelAsync, EnterJudgementQueueAsync, EndPickupJudgementAsync), server/src/Functions/SyncFunction.HandoffCheckIn.cs, server/src/Helpers/ReputationDerivation.cs (R10, R11)

---

## 9. Drop-off judgement (behind `dropoffClassification`, off everywhere)

Applies to trip orders picked up while `DROPOFF_CLASSIFICATION_ENABLED` and `COMMITMENTS_ENABLED` were both on. Self-pickups never take it.

### 9.1 The stamp and the drop-off check-in

The order's first move out of `accepted` after the trucker's pickup stamps `dropoffJudgement: pending`, `dropoffDeadlineAt` (T8 = the delivery's `pickedUpAt` + 72 h, never earlier than the stamp time + 24 h) and the drop-off points (the order's own point and the trip's destination).

The trucker's `arrived_dropoff` check-in (it needs GPS and the arrival photo, `CHECKIN_PHOTO_REQUIRED` otherwise) is stored as `dropoffCheckIn`. It counts when it is within 5 km of a drop-off point and received by T8. A counted check-in moves the judgement from T8 to T9 = its `receivedAt` + 48 h. A photo-backed attempt more than 5 km from every point before T8 is kept as `dropoffAttempt`.

The buyer, farmer and trucker see `dropoffConfirmAt` (T9) on the order while it waits for T9.

An admin may move T8 once, 1 to 48 hours later, after the trucker reported a breakdown (section 15.6). The parties see the new `dropoffDeadlineAt` on their next sync.

### 9.2 The judgement

Each judgement runs at its deadline plus 1 minute and stamps `dropoffJudgement` and `dropoffJudgedAt`.

| Outcome | When | Order | Money | Reputation |
|---|---|---|---|---|
| `delivery_overdue` | T8, no counted check-in, no attempt | escrow frozen first, then the delivery and the order `disputed` (`disputeReason: delivery_overdue`). Alarm `ORDER_DELIVERY_OVERDUE`. | frozen; an admin decides (chapter 06) | `DELIVERY_OVERDUE` on the trucker (rule R12) and a restriction pending review |
| `dropoff_out_of_range` | T8, the trucker made an out-of-range attempt | escrow frozen, `disputed` with that reason | frozen; an admin decides | none |
| `auto_confirmed` | T9, the check-in was measured, the delivery has its arrival photo, the trucker's reputation tier is neither `low` nor `restricted` and no restriction is active, and the escrow simply holds the money | the delivery is confirmed as the system (`autoConfirmedAt`), the order `delivered` | escrow stamped as if the buyer confirmed: 48 h dispute window from the confirm, payout delay (chapter 06) | none |
| `silent_buyer` | T9, any of the above missing | escrow frozen, `disputed` (`silent_buyer`) | frozen | none |
| `queued` | T8 or T9, the money can be neither frozen nor confirmed (no escrow, refund armed, manual payout queue, settlement in flight) | unchanged; admin queue with reason `delivery_overdue`, `dropoff_out_of_range` or `silent_buyer`. If the order is already queued for another reason, alarm `DROPOFF_QUEUE_NOT_WRITTEN`. The stamp tells the buyer, the farmer and the trucker once that the delivery is under review (`dispute_opened`, reason `queued`); the text says nothing of the money. | unchanged | none |
| `closed` | the buyer confirmed or a party disputed first | follows the delivery | as the confirm stamped it | none |

A reminder goes to the buyer 6 hours before T9 (`dropoffReminderAt`), only if that time is after the check-in's receipt. The cron reads the delivery first: when it is no longer `pickedUp` or `inTransit` (the buyer confirmed or disputed and the order has not followed yet, or an admin cancelled the delivery), no reminder goes, the log says `lags its delivery`, and the order follows the delivery at once, as at T9 (a confirmed delivery takes the order to `delivered`; a dispute or a cancel ends the judgement as `closed`). When the delivery cannot be read, the reminder goes as before.

If the flag is turned off while orders wait, the stamp is cleared when the order falls due and the order leaves the deadline index.

Sources: server/src/Helpers/DropoffJudgement.cs (PickupStamp, LateStampGrace, CountedCheckIn, CountedAttempt, Due, SilentBuyerDeadline, Decide, HoldsAutoConfirm, IsPlainForConfirm, ReminderDueAt), server/src/Functions/OrderCronFunction.DropoffJudgement.cs (JudgeDropoffAsync, AutoConfirmAsync, StampConfirmedEscrowAsync, OpenDropoffDisputeAsync, QueueDropoffAsync, EndDropoffJudgementAsync, RemindSilentBuyerAsync, DeliveryOffTheRoadAsync), server/src/Services/NotificationRules.cs (DropoffQueued), server/src/Helpers/ReputationDerivation.cs (R12)

---

## 10. Cancellations by stage and actor

"Refund" below means the escrow refund is armed (the escrow is expired with a `refundReason`) and the hourly escrow sweep pays it out (chapter 06). "Stock" is the listing quantity the funding took. "Booking" is the trip capacity.

| From | Who | How | `cancelReason` / `cancelledBy` / `faultParty` | Money | Stock | Booking | Reputation event (chapter 08) |
|---|---|---|---|---|---|---|---|
| `created`, `pending_payment`, `payment_failed` | Buyer | `status: cancelled` | the buyer's text (if any); no `cancelledBy` written | nothing paid | none taken | none | none |
| `created` (24 h after `createdAt`), `pending_payment` (24 h after `pendingPaymentAt`) | Order cron T1 | hourly | "Auto-cancelled: no payment within 24 hours."; no `cancelledBy` | nothing paid | none taken | none | none |
| `payment_submitted` | anyone | not allowed | `ORDER_VALIDATION: Invalid status transition ...` | waits for funding or T2 | | | |
| `funded`, commitments off | Buyer | `status: cancelled` | the buyer's text | full refund (`order_cancelled`) in the same transaction | restored | none exists | none |
| `funded`, commitments on | Buyer (order without `cancelFeeRate`) or farmer | refused | `ORDER_CANCEL_NOT_ALLOWED: The farmer and the trucker are deciding; you will be told as soon as they answer.` | | | | |
| `funded`, or `accepted` before pickup, order with `cancelFeeRate` | Buyer | `status: cancelled` with `cancelFeeAccepted` (section 10.1) | `buyer_cancelled` / `buyer` / `buyer`; the buyer's text in `cancelNote` | refund less the cancel fee (`order_buyer_cancelled`); no fee until the farmer accepted | restored | released | none; a fraud signal `CONTACT_THEN_TRANSPORT_CANCEL` on the buyer when contact was open |
| `funded` | Farmer | decline | status `rejected`; `cancelledBy: farmer`, `faultParty: farmer` | full refund (`order_rejected`) | restored | released | `DECLINED_REQUEST` (R1) |
| `funded` | Order cron T3 | farmer did not answer | `farmer_response_expired` / `system` / `farmer`; `farmerResponse: expired` | full refund (`order_cancelled`) | restored | released | `RESPONSE_EXPIRED` (R2); 0 points unless timeout penalties are on |
| `funded` | System at funding | lost the stock race | `listing_out_of_stock` / `system` / `none` | full refund (`listing_out_of_stock`) | nothing to restore | released | none |
| `funded`, `accepted` | Trucker | decline, T4, drop-out, trip cancel | not a cancel: goes to `awaiting_transport` | held | kept | released | `DECLINED_REQUEST`, `RESPONSE_EXPIRED`, `CANCELLED_AFTER_ACCEPT` (or `LATE_CANCEL`), `TRIP_CANCELLED_WITH_BOOKINGS` (R3 to R7) |
| `accepted`, before pickup, commitments on | Farmer | `status: cancelled`, fresh sign-in | `farmer_cancelled` / `farmer` / `farmer` | full refund (`order_cancelled`) | restored | released | `CANCELLED_AFTER_ACCEPT` (R8) |
| `accepted` | Buyer | only at or after `pickupDeadlineAt`, nothing picked up | `transport_failed_buyer_cancelled` / `buyer` / `trucker`; the buyer's text in `cancelNote` | full refund (`order_transport_failed`) | restored | released | none; a fraud signal `CONTACT_THEN_TRANSPORT_CANCEL` on the buyer when contact was open |
| `accepted` | Pickup judgement | farmer or self-pickup buyer no-show | `farmer_no_show` / `system` / `farmer`, or `buyer_no_show` / `system` / `buyer` | full refund (`order_cancelled`) | restored | released | `NO_SHOW` on the farmer (R11); none for the buyer |
| `awaiting_transport` | Buyer | `status: cancelled` | `transport_failed_buyer_cancelled` / `buyer` / as recorded | full refund (`order_transport_failed`) | restored | released | none; fraud signal if contact was open |
| `awaiting_transport` | Farmer | `status: cancelled`, no sign-in | `farmer_cancelled` / `farmer` / as recorded | full refund (`order_transport_failed`) | restored | released | `CANCELLED_TRANSPORT_FAILED`, 0 points (R9) |
| `awaiting_transport` | Order cron T5 | buyer did not choose | `transport_not_arranged` / `system` / `none` | full refund (`order_cancelled`) | restored | (already released) | none |
| `funded`, or `accepted` with no or a pending delivery | Admin | `POST /escrow/refund` (chapter 06) | `escrow_refunded` | refund | restored | released | none |
| `funded` 7 days, no delivery | Escrow cron | auto-refund sweep (chapter 06) | `escrow_refunded` | refund (`delivery_timeout`) | restored | released | none |
| `pickup_confirmed` and later | anyone | not allowed | a dispute is the only exit (chapter 07) | | | | |

Common rules of every paid cancel:

- The buyer's cancel of an `accepted` order, the cancels from `awaiting_transport` and the farmer's committed cancel go through one path. Its checks, in order: the client's version matches a strongly consistent read (else `conflict` with the server row); the pickup deadline (only for the buyer's cancel of an `accepted` order: else `ORDER_CANCEL_NOT_ALLOWED: The crops can still be collected until <time>.`); nothing picked up (else `ORDER_CANCEL_NOT_ALLOWED: The crops were already picked up.`); every escrow holding the money is plainly `escrowed` (else `ORDER_CANCEL_NOT_ALLOWED: <reason>: The payment is being settled or reviewed.`, the reason named after the first escrow that is not: `payment_disputed` for `disputed` or `dispute_resolved`, `payment_held` for `held`, `payment_settling` for anything else). Then the pending delivery is cancelled first, the order cancel and the refund arm are written in one transaction, the delivery slot is released, stock restored and booking released.
- A read or write that fails answers an unprefixed "... Please try again later." and writes nothing; the app retries.
- After a refund is armed, no dispute can freeze that escrow.
- A cancel whose money is frozen by a dispute or under settlement is refused (sync) or left for a later run (cron, `ORDER_DEADLINE_REFUND_WAITING`, looked at again after 1 hour). A funded order's reject or cancel names its reason the same way (`payment_disputed` or `payment_settling`; a `held` escrow does not refuse it, the close is fenced on the hold). On the one path of the first rule, if an escrow changed between the check and the write, the server reads it again for the reason; when it cannot tell, the refusal has no reason and the app shows the general payment text. A funded order's close in the same race plans again and names what the new plan finds; after 3 plans whose write an escrow refused, it answers an unprefixed "The order's payment changed while the order was updated. Please try again later." and the app retries.
- The app shows "This order can't be cancelled now because its payment is under dispute or being settled. Wait for the outcome or contact support." for `payment_disputed` and `payment_settling`, and "This order can't be cancelled now because our team is checking its payment. Wait until the check is done or contact support." for `payment_held`. Older apps show the first text for all three.

Sources: server/src/Functions/SyncFunction.cs (ProcessOrderUpdateAsync, ProcessTransportFailureCancelAsync, TryCloseOrderWithRefundAsync, ReleaseTransportCancelSlotAsync), server/src/Functions/SyncFunction.Commitments.cs (RouteCommittedCancelAsync, CommittedCancelSpec), server/src/Functions/OrderCronFunction.cs (CancelExpiredByStatusAsync, ExpireFarmerAsync, ExpireBuyerChoiceAsync, CancelWithRefundAsync), server/src/Services/OrderFundingService.cs (EndOutOfStockAsync), server/src/Helpers/ReputationDerivation.cs, server/src/Helpers/ReputationPolicy.cs, specs/contracts/order-lifecycle.md (Side Effects, escrow rows)

---

### 10.1 The buyer's cancel fee (`BUYER_CANCEL_FEE_RATE`, on in dev only at 1%)

A buyer who cancels a paid order the farmer accepted loses the rate on each part of the payment. Example, 1% of 100 ETB (85 crops, 10 transport, 5 commission): the farmer gets 0.85, the trucker 0.10 (only a trucker who accepted), WeredaConnect keeps 0.05, the buyer gets 99.00 back.

| Order | The buyer's cancel |
|---|---|
| `funded`, the farmer has not accepted | Free |
| `funded`, the farmer accepted, the trucker is being asked | Farmer and platform parts |
| `accepted`, trip order, until 24 hours before the trip leaves (`buyerCancelUntil`) | All three parts |
| `accepted`, trip order, from then to the pickup deadline | Refused: `ORDER_CANCEL_NOT_ALLOWED: trip_leaves_soon: ...`. Also when the trip could not be read at funding |
| `accepted`, trip order, after the pickup deadline | Free: the transport failed (the row above, `transport_failed_buyer_cancelled`) |
| `accepted`, self-pickup | Farmer and platform parts, also after the pickup deadline. Refused before the deadline once a delivery exists: `ORDER_CANCEL_NOT_ALLOWED: pickup_started: ...` |
| Self-pickup buyer no-show found by the pickup judgement | Farmer and platform parts, when the farmer sent "Crops are ready" by the deadline and the buyer sent no late check-in; otherwise, or when the escrow cannot pay the parts, a full refund |

- The buyer confirms the exact amount in the app. The server refuses any other amount (`ORDER_CANCEL_NOT_ALLOWED: cancel_fee_changed: The cancel fee is X ETB.`), for example when the farmer accepted in between. The app then shows the new amount. An app too old to send the amount cannot cancel against a fee.
- **There is no way to give the fee back.** A refund from the admin console after such a cancel pays the buyer the same reduced amount. If the farmer or the trucker did not do their part, the buyer must contact support before cancelling: refund the order from the Escrows page while it is still `accepted`, which is a full refund.
- The farmer and the trucker lose no reputation. The order tells them, before they answer, how many paid orders this buyer cancelled or did not collect in the 90 days before the payment (`buyerCancels90d`, free cancels too).
- The order stores `cancelFeeTotal`, `cancelFeeFarmer`, `cancelFeeTrucker` and `cancelFeePlatform`. The transaction page shows them as "Cancel fee". The payouts are the ledger rows `cancelfee#farmer` and `cancelfee#trucker` (chapter 07, section 7.1).
- The fee is smaller than the commission, so it does not stop a pair from finishing the sale outside WeredaConnect. The contact signals above are what shows that.

Sources: server/src/Services/BuyerCancelFee.cs, server/src/Functions/SyncFunction.Commitments.cs (BuyerOwnCancelSpecOf, BuyerCancelRefusal), server/src/Services/OrderFundingService.cs, server/src/Functions/OrderCronFunction.PickupJudgement.cs, specs/contracts/order-lifecycle.md (Buyer cancel fee).

## 11. Every transition

| From | To | Actor or job | Conditions |
|---|---|---|---|
| `created` | `pending_payment` | Buyer | stamps `pendingPaymentAt` |
| `created` | `payment_submitted` | Buyer | payment gates (5.1); stamps `paymentSubmittedAt` |
| `created` | `cancelled` | Buyer; order cron T1 | T1: 24 h after `createdAt` |
| `pending_payment` | `payment_submitted` | Buyer | payment gates |
| `pending_payment` | `cancelled` | Buyer; order cron T1 | T1: 24 h after `pendingPaymentAt` (or `createdAt` on older rows) |
| `payment_submitted` | `funded` | System: mock auto-fund (dev, staging) or Telebirr webhook (live) | write lands only while still `payment_submitted` |
| `payment_submitted` | `payment_failed` | Order cron T2 | 24 h after `paymentSubmittedAt`, no confirmed payment, no payment hold, nothing pending in the webhook inbox; live: the payment query has settled |
| `payment_failed` | `payment_submitted`, `pending_payment`, `cancelled` | Buyer | payment gates on a retry |
| `funded` | `accepted` | Farmer (flag off; or self-pickup with flag on); trucker accept (trip order, flag on) | before the response deadline; escrow not held; stamps `pickupDeadlineAt` |
| `funded` | `funded` (no status change) | Farmer accept on a trip order, flag on | asks the trucker (T4 starts) |
| `funded` | `rejected` | Farmer decline | farmer still `pending` |
| `funded` | `cancelled` | Buyer (flag off); order cron T3; system out-of-stock; admin refund; escrow 7 day sweep | see section 10 |
| `funded` | `awaiting_transport` | System | trucker decline; T4; trip full or cancelled at funding or at the trucker's accept; trip cancelled after the farmer accepted |
| `accepted` | `pickup_confirmed` | System following the delivery (`pickedUp`); a party's catch-up; admin `reopen-pickup` with `handoff_confirmed` | the active delivery is `pickedUp` or later; a judged order (not `scanned`) refuses a late scan |
| `accepted` | `delivered` | System | self-pickup delivery confirmed |
| `accepted` | `awaiting_transport` | Trucker drop-out; trip cancel; pickup judgement `trucker_no_show` | nothing picked up |
| `accepted` | `cancelled` | Buyer (after `pickupDeadlineAt`); farmer (fresh sign-in, flag on); pickup judgement (farmer or buyer no-show); admin refund | nothing picked up |
| `awaiting_transport` | `cancelled` | Buyer; farmer; order cron T5; out-of-stock repair | |
| `awaiting_transport` | `accepted` or `pickup_confirmed` | Admin `reopen-no-show` | judged `trucker_no_show`, buyer has not chosen, money held, trip can take the booking back |
| `pickup_confirmed` | `in_transit` | System following the delivery (including the automatic move when the truck is 2 km or more from the pickup, from a live-trip location check-in with accuracy of 1,000 m or better); a party's catch-up | delivery `inTransit` or later |
| `pickup_confirmed`, `in_transit` | `delivered` | System: the buyer's confirm; T9 auto-confirm | |
| `pickup_confirmed`, `in_transit` | `disputed` | Order cron T8 or T9 | escrow frozen first |
| `delivered` | `disbursing` | System (follows the escrow release) | chapter 06 |
| `disbursing` | `settled` | System (every payout leg paid) | chapter 06 |
| `delivered` | `disputed` | System after a delivery or escrow dispute froze the escrow | within the 48 h window; chapter 07 |
| `disputed` | `dispute_resolved` | System when the admin records the verdict | chapter 07 |
| `funded`, `awaiting_transport`, `accepted`, `pickup_confirmed`, `in_transit` | `dispute_resolved` | System, an admin dispute disposition | chapter 07 |

A party's status request outside the map gets `ORDER_VALIDATION: Invalid status transition from '<a>' to '<b>'.` When the party could have asked for that status but its version is behind, it gets `conflict` with the server's row instead.

Sources: server/src/Functions/SyncFunction.cs (OrderTransitions, ProcessOrderUpdateAsync, CheckOrderFollowsDeliveryAsync, StaleClientVersion), server/src/Functions/SyncFunction.CheckInEffects.cs, server/src/Services/OrderCommitment.cs, server/src/Functions/OrderCronFunction*.cs, server/src/Functions/AdminFunction.PickupReopen.cs, server/src/Functions/AdminFunction.NoShowReopen.cs

---

## 12. Deadlines and timers

### 12.1 The order timings (SSM)

The windows are SSM String parameters in hours under `/<prefix>/orders/` (`<prefix>` is the stack's resource prefix). Every Lambda that writes orders reads them once per container (`ORDER_TIMINGS_PARAM_PATH`), in one call bounded to 2 seconds with one retry. A missing or out-of-range value (valid range 1 to 720 hours) keeps its default and logs `ORDER_TIMINGS_DEFAULTED`; an SSM failure keeps all defaults. A change takes effect as containers recycle, not at once.

| Name | Parameter | Default | Floor | Used for |
|---|---|---|---|---|
| T1 | `unpaid-expiry-hours` | 24 | 1 | An unpaid order is cancelled this long after `createdAt` (`created`) or `pendingPaymentAt` (`pending_payment`). |
| T2 | `payment-verification-hours` | 24 | 22 h 10 min | A submitted payment not confirmed in this time fails. Raised to the floor if set lower (`ORDER_TIMINGS_CLAMPED`): the checkout opens new attempts for 20 h after submission, and the last one stays payable 2 h plus a 10 min margin. |
| T3 | `response-window-hours` | 24 | 1 | The farmer's time to answer, from funding. Also the order-create lead: a trip departing within it cannot be ordered on. |
| T4 | `response-window-hours` | 24 | 1 | The trucker's time to answer, from the farmer's accept. |
| (T3, T4 bound) | `departure-margin-hours` | 12 | 1 | T3 and T4 end at least this long before the trip departs. Also the payment gate: no payment for a trip departing within it. |
| T5 | `buyer-choice-window-hours` | 48 | 1 | The buyer's time to decide in `awaiting_transport`. |
| reminders | `reminder-lead-hours` | 6 | 1 | Every reminder is due this long before its deadline. |
| T7, trip order | `pickup-grace-hours` | 48 | 1 | `pickupDeadlineAt` = the later of trip departure and acceptance, plus this. |
| T7, self-pickup | `self-pickup-window-hours` | 168 | 1 | `pickupDeadlineAt` = acceptance plus this. |
| T8 | `delivery-overdue-hours` | 72 | 24 | The delivery is overdue this long after pickup with no drop-off check-in. |
| T9 | `silent-buyer-hours` | 48 | 24 | The buyer's time to confirm or dispute after the trucker's counted drop-off check-in. |

The escrow's own timers (the 7 day auto-refund in SSM `/<prefix>/escrow/timeout-days`, value 7; the 21 day hold cap, called T12 in the contract; the 48 h dispute window) are in chapter 06.

**Changing a timing.** Most windows are stored on the order when its clock starts (`farmerDeadlineAt`, `truckerDeadlineAt`, `buyerChoiceDeadlineAt`, `pickupDeadlineAt`, `dropoffDeadlineAt`), so a new value applies only to later orders. A changed `delivery-overdue-hours` (T8) is one of these. T1 and T2 are read live wherever they are checked (the hourly order-cron runs, and for T2 also the payment check) but are not in the deadline index, so they apply once the containers recycle (step 2 makes that at once) and need no repair. Two values decide for orders already in the deadline index: `silent-buyer-hours` (T9 is computed from the check-in's receipt on every read) and `reminder-lead-hours`. Every Lambda that writes an order stamps its next deadline (`nextDeadlineAt`) with its own container's values, and the order cron judges with its own. So after a change of either, an order-cron container that still holds the old value judges by it: after a raise of `silent-buyer-hours` it would judge at the old, earlier T9 (auto-confirm or a `silent_buyer` dispute) while the apps already show the later time. Once every container holds the new value, a deadline stamped too early is harmless (the sweep finds nothing due and moves it), but one stamped too late makes the judgement or the reminder late.

- Any change of `silent-buyer-hours` or `reminder-lead-hours`: steps 1 and 2 (step 2 at least on order-cron).
- After lowering `silent-buyer-hours` or raising `reminder-lead-hours`: also step 3.

1. Put the value: `aws ssm put-parameter --name /<prefix>/orders/<name> --value <hours> --type String --overwrite` (`<prefix>` is `wereda-connect-<env>`). This alone is not lasting: a later CDK deploy can write the value in the code back (chapter 13, section 1). The lasting change is the value in `infra/lib/stacks/api-stack.ts` (`orderTimings`), deployed in a reviewed pull request; after that deploy, run steps 2 and 3 as for a hand change.
2. Start new containers on every Lambda that reads the timings (chapter 13, section 3.1), so none judges or stamps another deadline with the old value. Any configuration change does it; the description is harmless. Do not run this while a CDK or CI deploy is running: a Lambda being updated answers `ResourceConflictException`.

   ```bash
   for fn in sync deliveries escrow escrow-cron telebirr-webhook orders messages order-cron admin trips order-notify-stream; do
     aws lambda update-function-configuration --function-name wereda-connect-<env>-$fn \
       --description "order timings changed $(date -u +%F)" > /dev/null &&
     aws lambda wait function-updated --function-name wereda-connect-<env>-$fn
   done
   ```

   `telebirr-webhook` exists only where Telebirr is live; its not-found error elsewhere can be ignored. The changed description stays until a deploy writes CDK's back. A server deploy that ships new server code (`deploy-server.yml`) also starts new containers on these Lambdas and leaves no such drift; use it instead when one is due anyway.
3. Invoke order-cron `deadline_repair` (chapter 13, section 5.1). `outcome` should be `ok` (`partial` means the run ran out of time: invoke it again); `stamped` is how many deadlines it moved.

Lowering `silent-buyer-hours` shortens the window of buyers whose check-in came before the change: the apps show the new, earlier time, and the order is judged at it. A reminder not yet sent goes at the new time. With `COMMITMENTS_ENABLED` off (staging and prod today) there is no deadline index: `deadline_repair` answers `disabled` and step 3 can be skipped.

### 12.2 How each deadline is computed and what happens

| Timer | Formula | At expiry | Who is told |
|---|---|---|---|
| T1 | `createdAt` or `pendingPaymentAt` + 24 h | `cancelled` (hourly cron) | Buyer: `order_expired_unpaid` |
| T2 | `paymentSubmittedAt` + 24 h | `payment_failed` (hourly cron) | Buyer: `payment_failed` |
| T3 | `farmerDeadlineAt` = min(funded + 24 h, departure - 12 h), never less than funded + 1 h. Self-pickup: funded + 24 h. | `cancelled` (`farmer_response_expired`), refund, stock and booking back | Buyer: `order_cancelled`; farmer: `request_expired` (the trucker was never asked, so is not told) |
| T4 | `truckerDeadlineAt` = min(farmer accept + 24 h, departure - 12 h), never less than + 1 h | `awaiting_transport` (`trucker_expired`), booking released | Buyer: `transport_failed`; farmer: `transport_failed_keep_crops`; trucker: `request_expired` |
| T5 | `buyerChoiceDeadlineAt` = entered `awaiting_transport` + 48 h | `cancelled` (`transport_not_arranged`), refund, stock back | Buyer and farmer: `order_cancelled` |
| T7 | `pickupDeadlineAt` (7.1) | Without the pickup judgement: the marker `pickupOverdueNotifiedAt` is stamped once; the buyer may now cancel. With the judgement: judged at deadline + 1 min (section 8). | Buyer: `pickup_overdue`; farmer and trucker: `pickup_missed` |
| T8 | `dropoffDeadlineAt` = `pickedUpAt` + 72 h (not before stamp + 24 h) | judged at + 1 min (section 9) | all three: `dispute_opened` with the reason (`queued`: under review) |
| T9 | counted drop-off check-in `receivedAt` + 48 h | judged at + 1 min | `delivered` notices, or `dispute_opened` (`queued`: under review) |

Reminders:

| Reminder | Due | Condition | Marker | Told |
|---|---|---|---|---|
| Farmer | T3 - 6 h | window from funding to T3 at least 12 h; row has a stored `farmerResponse` | `farmerReminderAt` | farmer: `request_reminder` |
| Trucker | T4 - 6 h | window from asked to T4 at least 12 h | `truckerReminderAt` | trucker: `request_reminder` |
| Buyer choice | T5 - 6 h | always (the window is always the full 48 h) | `buyerChoiceReminderAt` | buyer: `request_reminder` |
| Pickup check-in | T7 - 6 h, never before the check-in window opens | pickup judgement pending, a check-in kind missing, the order's delivery not picked up yet | `pickupReminderAt` | each party whose check-in is missing: `pickup_reminder` |
| Silent buyer | T9 - 6 h | after the check-in's receipt | `dropoffReminderAt` | buyer: `delivery_confirm_reminder` |
| Rating | 48 to 51 h after the delivery was confirmed | buyer has not rated a ratee, no dispute anywhere | `ratingReminderAt` | buyer: `rating_reminder` |

A marker stamped only after its deadline (the cron was down) tells nobody. Markers are written without changing the order `version`.

Both check-in reminders read the order's delivery first, because an order can lag its delivery (a scan whose order follow was lost). Pickup check-in: when the delivery is already `pickedUp` or later, no reminder goes, the log says `lags its delivery`, and the order is looked at again an hour later until the pickup judgement finds the pickup and the order follows it. Silent buyer: section 9.2. When the delivery cannot be read, the reminder goes as before.

Worked timeline (commitments on, trip order, times in UTC):

1. Monday 10:00: the order is funded. The trip departs Wednesday 06:00. T3 = min(Tuesday 10:00, Tuesday 18:00) = Tuesday 10:00. The window is 24 h, so the farmer's reminder is due Tuesday 04:00.
2. Monday 20:00: the farmer accepts. The order stays `funded`. T4 = min(Tuesday 20:00, Tuesday 18:00) = Tuesday 18:00. The window is 22 h, so the trucker's reminder is due Tuesday 12:00.
3. Tuesday 09:00: the trucker accepts. The order becomes `accepted`. `pickupDeadlineAt` = later of (Wednesday 06:00, Tuesday 09:00) + 48 h = Friday 06:00.
4. If nobody picks up by Friday 06:00: the overdue marker (or, with the judgement on, the judgement at Friday 06:01).

### 12.3 Deadlines are server time only

The apps only display deadlines. All decisions use the server clock and, for check-ins, the server's receipt time.

Sources: infra/lib/stacks/api-stack.ts (orderTimings, EscrowTimeout), server/src/Helpers/OrderTimings.cs (Load, MinHours, MaxHours, DropoffFloor, PaymentVerificationFloor), server/src/Services/EscrowService.cs (LastCheckoutClosesAfter, OrderPaymentAcceptWindow, OrderCheckoutWindow, OrderCheckoutSafetyMargin), server/src/Services/OrderCommitment.cs (ResponseDeadline, MinWindow, MinReminderWindow), server/src/Helpers/PickupDeadline.cs, server/src/Functions/OrderCronFunction.cs (ReminderDue, RemindFarmerAsync, RemindTruckerAsync, RemindBuyerAsync, MarkPickupOverdueAsync), server/src/Helpers/OrderDeadlines.cs, server/src/Services/NotificationRules.cs

---

## 13. Scheduled jobs: OrderCronFunction

One Lambda, `<prefix>-order-cron`, runs every order job. Timeout 5 minutes, 256 MB, reserved concurrency 7 (so one run of each scheduled rule can run at the same time). Each EventBridge rule sends `{"action": "..."}` in the body.

### 13.1 Actions and schedules

| Action | Schedule (EventBridge rule) | Flag | What it does |
|---|---|---|---|
| `auto_cancel_expired` | every 1 hour (`<prefix>-order-cron-hourly`) | none | T1: cancels `created` and `pending_payment` orders past 24 h. T2: moves `payment_submitted` past 24 h to `payment_failed`, skipping orders with a future `paymentHoldUntil`, orders with a pending row in the webhook inbox (if the inbox cannot be read, or has more than 2,000 pending rows, no order is failed that run), and on a live deployment orders whose payment query has not settled (alarm `ORDER_PAYMENT_QUERY_OVERDUE` when 2 h past the deadline). Every write is version-checked, so a funding that lands at the same time wins. |
| `commitment_deadlines` | every 15 minutes (`<prefix>-order-cron-commitments`) | `COMMITMENTS_ENABLED` (off: logs and returns `outcome: disabled`) | The deadline sweep (13.2), then the departed-trip close (13.3), then an automatic repair pass once a day per container (13.4). Judges pickups and drop-offs. |
| `deadline_repair` | every 1 day (`<prefix>-order-cron-deadline-repair`) | `COMMITMENTS_ENABLED` | Restamps a missing or wrong next deadline on every `funded`, `awaiting_transport`, `accepted` order (and `pickup_confirmed`, `in_transit` with the drop-off flag on), then checks the `watch` partition. Decides nothing. |
| `relationship_patterns` | every 1 hour | needs the fraud signals and users tables | Fraud signals on orders funded in the last 48 hours (self-trade, shared device, repeated pair). See [chapter 09 Fraud detection and review](./09-fraud-detection-and-review.md). |
| `reputation_daily` | daily at 00:00 UTC (03:00 Ethiopia) | `REPUTATION_PENALTIES_ENABLED` | Chapter 08. |
| `reputation_unpark` | every 1 hour | `REPUTATION_PENALTIES_ENABLED` | Chapter 08. |
| `rating_reminders` | every 1 hour | none | Stamps `ratingReminderAt` (12.2). |
| `reputation_recompute_all`, `reputation_backfill_ratings`, `reputation_stamp_owner_copies` | by hand only | various | Chapter 08. |
| `backfill_delivery_photo_copies` (the PhotoCopyBackfill part) | by hand, once per environment | none | Copies handoff photos attached before kept copies existed to `evidence/photos/`. Must answer `outcome: ok` before the `deliveryPhotoUploadExpiry` lifecycle rule is turned on. A stopped run resumes with `scanFrom` (the earlier run's `scanCursor`). Without `DELIVERIES_TABLE` or `UPLOADS_BUCKET` it logs `DELIVERY_PHOTO_BACKFILL_UNCONFIGURED`. |

The commitment sweep refuses to run (`ORDER_CRON_COMMITMENTS_UNCONFIGURED missing=...`, outcome `unconfigured`) if the escrow service, crops or trips table is missing: a cancel that cannot refund, restore stock or free the truck would strand money.

### 13.2 The deadline sweep (Deadlines part)

Every order write keeps its next deadline on the row: `nextDeadlineAt`, `nextDeadlineKind`, `deadlineShard`. These feed the sparse `DeadlineIndex` (partition `deadlineShard`, sort `nextDeadlineAt`). The sweep reads partition `0` for rows due before now, oldest first (a Query, never a Scan), and reads each order again (strongly consistent) before deciding.

| `nextDeadlineKind` | Status | Due at | Decision |
|---|---|---|---|
| `farmer_reminder` | `funded` | T3 - 6 h | stamp `farmerReminderAt` |
| `farmer_response` | `funded`, farmer pending, `farmerDeadlineAt` stamped | T3 | cancel `farmer_response_expired` |
| `trucker_reminder` | `funded` | T4 - 6 h | stamp `truckerReminderAt` |
| `trucker_response` | `funded`, trucker pending | T4 | `awaiting_transport` (`trucker_expired`) |
| `buyer_choice_reminder` | `awaiting_transport` | T5 - 6 h | stamp `buyerChoiceReminderAt` |
| `buyer_choice` | `awaiting_transport` | T5 (or `updatedAt` + 48 h on older rows) | cancel `transport_not_arranged` |
| `pickup_overdue` | `accepted`, no notice, not judgeable | T7 | stamp `pickupOverdueNotifiedAt` |
| `pickup_reminder` | `accepted`, judgement pending, a check-in missing | T7 - 6 h | stamp `pickupReminderAt` |
| `pickup_judgement` | `accepted`, judgement pending | T7 + 1 min | pickup judgement |
| `pickup_waiting` (partition `watch`) | `accepted`, notice already stamped | T7 | nothing: listed by Stuck Orders only |
| `delivery_overdue` | `pickup_confirmed`, `in_transit`, drop-off pending, no counted check-in | T8 + 1 min | drop-off judgement |
| `silent_buyer_reminder` | same, counted check-in | T9 - 6 h | stamp `dropoffReminderAt` |
| `silent_buyer` | same, counted check-in | T9 + 1 min | drop-off judgement |

On any due `funded` or `accepted` trip order, the sweep also checks whether the trip is gone (deleted or `cancelled`) and applies the trip-cancel cascade the inline path missed (one trip read per trip per run). A trip that cannot be read waits a run. On a funded order whose farmer has not answered, the order already `accepted` whose delivery left `pending`, or an unreadable delivery, the row waits.

Outcomes for each row:

- Applied or conflict (another write won): the write that changed the row stamped its next deadline.
- Must wait (an unreadable delivery, goods on the move under a cancelled trip, money frozen): the deadline moves 1 hour ahead (`retried`).
- Nothing to do: the correct deadline is restamped (`restamped`). If the row is still due by its own state but nothing could be applied, `ORDER_DEADLINE_STUCK` is logged and it is looked at again in 1 hour.
- An exception: `ORDER_DEADLINE_ROW_FAILED` is logged and the run goes on.
- A deadline cancel whose refund cannot be armed in the same transaction: `ORDER_DEADLINE_REFUND_WAITING` (money busy, retried in 1 hour) or `ORDER_ESCROW_REFUND_SCHEDULE_FAILED` (a read or write failed; alarmed).

The run summary returns: `farmerExpired`, `truckerExpired`, `tripCancelled`, `buyerChoiceExpired`, `farmerReminders`, `truckerReminders`, `buyerReminders`, `pickupOverdue`, `pickupJudged`, `dropoffJudged`, `pickupReminders`, `dropoffReminders`, `conflicts`, `tripReads`, `departedTripsClosed`, `departedTripsKept`, `due`, `restamped`, `retried`, `rowErrors`, `stopReason` (`time`, `lambda`, `pages`), `repairRead`, `repairStamped`, and `outcome` (`ok`, `partial`, `disabled`, `unconfigured`).

### 13.3 Departed trips

After the sweep, the run closes `open` trips whose Ethiopia departure day is over, that hold no booking and that no live order names: status `cancelled`, `cancelReason: expired`. Newest departures first, at most 10 pages of 100 trips and 200 closes per run. A trip that left with bookings stays for its trucker.

### 13.4 Run budget (CronRunBudget)

Each run measures elapsed time from its start. A step takes a slice and checks before each row whether it may start another; it stops at the end of its slice, or when the Lambda has less than its reserve left (30 seconds by default), whichever is first.

| Step | Slice | Other bounds |
|---|---|---|
| Deadline sweep | until 3 minutes into the run | 10 pages of 100 rows; reserve 30 s |
| Departed-trip close | no time slice | 10 pages, 200 closes |
| Automatic repair inside `commitment_deadlines` | 1 minute, counted from the run start (so in practice it only runs if time is left) | only when this container has not finished a pass in 24 hours; a partial or failed pass (`ORDER_DEADLINE_REPAIR_FAILED`) is not recorded |
| `deadline_repair` action | until 4 minutes into the run | none |
| `relationship_patterns`, reputation actions, photo backfill | 4 minutes each | |

A partial run is safe: the next run continues from the oldest due rows.

Sources: infra/lib/stacks/api-stack.ts (OrderCronFunction, OrderCronHourly, OrderCronCommitments, OrderCronDeadlineRepair, OrderCronRelationshipPatterns, OrderCronReputationDaily, OrderCronReputationUnpark, OrderCronRatingReminders), server/src/Functions/OrderCronFunction.cs (FunctionHandler, HandleAutoCancelExpiredAsync, FailStalePaymentsAsync, PaymentQuerySettledAsync, HandleCommitmentDeadlinesAsync, DecideFundedAsync, DecideAcceptedAsync, DecideAwaitingTransportAsync, TripIsGoneAsync, CloseDepartedTripsAsync, MaxDepartedTripPages, MaxDepartedTripCloses, CommitmentRun.Summary), server/src/Functions/OrderCronFunction.Deadlines.cs (SweepDueDeadlinesAsync, DeadlineMaxPages, DeadlineSweepTime, RepairWalkTime, DeadlineRetryAfter, AutoRepairEvery, AutoRepairTime, RunRepairPassAsync), server/src/Functions/OrderCronFunction.PhotoCopyBackfill.cs, server/src/Functions/CronRunBudget.cs, server/src/Helpers/OrderDeadlines.cs

---

## 14. Reading order data: wire quirks

- Status names are `snake_case` on the wire and in DynamoDB (`payment_submitted`, `awaiting_transport`). The mobile app's enum is camelCase and converts with `order_status_wire.dart`. Delivery and trip statuses stay camelCase (`pickedUp`, `inTransit`). An app that meets an unknown status shows it as "Updating" with no actions.
- `quantity` is kilograms; `pricePerUnit` is ETB per kg. Listing quantity and trip capacity are quintals (1 quintal = 100 kg).
- `version` is an integer moved by every status write. Every update must carry the client's version (`version is required for order updates ...`). The app sends the version it last read (the pre-increment version). A stale version gets `conflict` with the server's row, which the app adopts.
- Markers and check-ins are written without a version bump: `checkIns`, `dropoffCheckIn`, the reminder markers, `pickupOverdueNotifiedAt`, the judgement stamps that leave the status alone, and the admin queue fields. So an order can change without its version moving.
- An update that carries nothing writable answers `success` with the stored row at the stored version, and writes nothing.
- Immutable after create in every status: `listingId`, `buyerId`, `farmerId`, `buyerName`, `farmerName`, `cropType`, `quantity`, `pricePerUnit`, `tripId`, `truckerId`, `truckerName`, `transportCost`. A changed value: `ORDER_VALIDATION: <field> is immutable and cannot be changed on update.` (fraud signal). The money fields are always the server's.
- Server-only fields (never accepted from an app): every money field, every commitment field, `pickupDeadlineAt`, `cancelNote`, `pendingPaymentAt`, `paymentSubmittedAt`, the Telebirr references, `paymentHoldUntil`, the admin queue fields, the judgement fields, `pickupReopen`, `commissionChange`, and `nextDeadlineAt`, `nextDeadlineKind`, `deadlineShard`.
- `cancelReason` holds the buyer's free text on a plain cancel, or a server code (section 10). A code the server wrote is never a client's: a client text that spells a code is moved to `cancelNote`. The unpaid-order cron writes a sentence ("Auto-cancelled: no payment within 24 hours."), not a code.
- `respondedAt` is stamped by the farmer's accept or reject; `farmerRespondedAt` and `truckerRespondedAt` are the per-party times.
- The parties see `checkIns` per kind as `receivedAt`, `capturedAt`, `distanceChecked`, `late`; never the coordinates or the sender. The admin evidence view shows the coordinates, accuracy, distance, out-of-range flag and sender.

Sources: mobile/lib/core/models/order_status_wire.dart, server/src/Functions/SyncFunction.cs (AllowedOrderFields, OrderServerOnlyFields, UpdatableOrderFields, ProcessOrderUpdateAsync), server/src/Helpers/PickupJudgement.cs (ViewOf, ForClient), server/src/Helpers/PickupReopen.cs (EvidenceOf)

---

## 15. Stuck orders and admin actions

### 15.1 The Stuck Orders page

Admin console: Stuck Orders. It reads `GET /admin/orders/queue?source=queue|deadline`, oldest first, 20 per page (at most 50). The page itself moves nothing; each row links to the transaction page, where the actions are.

Tab "Admin queue" (`source=queue`) reads the `AdminQueueIndex`: orders whose row carries `adminQueue: open`. Reasons (`adminQueueReason`):

| Reason | Written by | Meaning |
|---|---|---|
| `hold_cap` | escrow cron | The order escrow was held 21 days after funding and the order is still not done. Nothing moves by itself (chapter 06). |
| `both_present_no_scan` | pickup judgement | Both checked in, nothing scanned. Order stays `accepted`, money held. |
| `unchecked_check_in` | pickup judgement | A farmer no-show rests on an arrival that could not be measured. The pickup card on the transaction page says when the fix was flagged as a mock location or was coarser than 1,000 m. |
| `late_pickup_evidence` | pickup judgement, late check-in or late scan | The absent party's evidence arrived after the judgement. |
| `delivery_overdue`, `dropoff_out_of_range`, `silent_buyer` | drop-off judgement (`queued`) | The money could be neither frozen nor confirmed. The buyer, farmer and trucker are told once that the delivery is under review (`dispute_opened`, reason `queued`). |

An entry is written without a version bump, only while the order is in the expected status and not already queued. Only one reason is kept at a time.

Tab "Missed deadlines" (`source=deadline`) reads the `DeadlineIndex`: first partition `0` (rows due before now + 1 hour), keeping only orders whose own deadline passed more than 30 minutes ago (reminders count as sent), then the `watch` partition (`pickup_waiting`: accepted orders past their pickup deadline whose notice went out, still waiting for a pickup or a cancel). At most 5 index pages are read per request, so a page can be short or empty with a "Load more" button. Reasons shown: `farmer_response`, `trucker_response`, `buyer_choice`, `pickup_overdue`, `pickup_judgement`, `pickup_waiting`, `delivery_overdue`, `silent_buyer`.

### 15.2 Admin actions on an order

All four are `POST /admin/orders/{orderId}/{action}`, admin pool, `admin` group only (else 403). Any other action: `404 ADMIN_002`. A missing body or bad JSON: `400 ADMIN_005`. No such order: `404 ADMIN_012`. Tables not configured: `503 ADMIN_004`.

### 15.3 Re-open a judged pickup (`reopen-pickup`)

Console: transaction page, pickup evidence card, "Re-open the pickup".

Request body: `exit` (`pending` or `handoff_confirmed`), `reason` (10 to 500 characters after trimming), `expectedVersion` (the order version the page read, above 0), `deadlineHours` (1 to 168, only with `pending`; refused with `handoff_confirmed`).

Preconditions:

1. The order version equals `expectedVersion`.
2. The pickup was judged `both_present_no_scan` or `unchecked_check_in`. Refused otherwise with a reason: not judged, judged `scanned`, a trucker no-show (use the no-show re-open), a farmer or buyer no-show (cannot be re-opened: its refund is armed; a wrong no-show is excused on reputation).
3. The order is still `accepted`.
4. The order escrow still simply holds the money: `escrowed`, no settlement lock, no refund armed, no delivery confirmed, never in the manual payout queue. A `held` escrow does not qualify.
5. For `handoff_confirmed`: not a self-pickup (settle that with a dispute verdict), and the order's active delivery exists, belongs to the order and is `pending`.

Effects, in one transaction:

| Exit | Order | Delivery | Deadline |
|---|---|---|---|
| `pending` | stays `accepted`, `version` + 1; `pickupJudgement: pending`; `pickupDeadlineAt` = now + `deadlineHours`; `pickupJudgedAt`, `pickupOverdueNotifiedAt`, `pickupReminderAt` removed; check-ins kept | unchanged | judged again 1 minute after the new deadline; a check-in reminder first if a check-in is missing |
| `handoff_confirmed` | `pickup_confirmed`, `version` + 1, `pickupJudgement: scanned`; with the drop-off flag on, the drop-off judgement is stamped | `pending` to `pickedUp` | T8 with the drop-off flag on |

Both remove the judgement's admin queue entry. Exception: if the escrow reached its 21 day hold cap while that entry stood, the entry is kept and becomes `hold_cap`. An entry for another reason stays. Both stamp `pickupReopen` (`at`, `exit`, `fromJudgement`, `fromVersion`, `deadlineAt`), audit `admin_pickup_reopened` with the reason, and log `PICKUP_REOPENED`. No money moves; no reputation event. The `pending` exit tells the collector (trucker, or buyer on self-pickup) and the farmer `pickup_reopened` with the new deadline, and the buyer of a trip order `pickup_reopened_info` (nothing to do); `handoff_confirmed` tells them through the status change (`picked_up`, `handoff_recorded`).

Answers: `400 PICKUP_REOPEN_INVALID` (with `field`), `409 PICKUP_REOPEN_NOT_ALLOWED`, `409 PICKUP_REOPEN_CHANGED` (the order, delivery or escrow changed since the page read it; reload), `409 PICKUP_REOPEN_MONEY_NOT_HELD`. Sending the same request again answers `alreadyApplied` and writes nothing.

### 15.4 Re-open a judged trucker no-show (`reopen-no-show`)

Console: transaction page, "Re-open the no-show". Use it when a real scan reached the server late. Same body as 15.3.

Preconditions:

1. The version matches.
2. `pickupJudgement: trucker_no_show`, judged.
3. The order is still `awaiting_transport` (the buyer has not chosen: a buyer's or farmer's cancel or T5 ends it), with `transportFailure: trucker_no_show` and `truckerResponse: no_show`.
4. The order names a trip and a trucker, is not self-pickup, and has a quantity.
5. The escrow still simply holds the money.
6. The trip can take the booking back: not gone, not cancelled by its trucker, not departed (`inTransit`, `delivered`), not full. A trip the order cron closed as `expired` after the judgement released it is opened again. Else `409 PICKUP_REOPEN_TRIP_UNAVAILABLE`.
7. For `handoff_confirmed`: the delivery to bring back is the one the judgement itself cancelled (stamped `cancelledByJudgementAt`), not one cancelled by a party, an admin or an earlier judgement.

Effects, in one transaction: `truckerResponse: accepted` restored; `transportFailure`, `faultParty`, `buyerChoiceDeadlineAt`, `buyerChoiceReminderAt` removed; the trip booking taken back; the queue entry answered as in 15.3; `pickupReopen` stamped.

| Exit | Order | Delivery |
|---|---|---|
| `pending` | `awaiting_transport` to `accepted`; `pickupJudgement: pending`, new `pickupDeadlineAt`; check-ins cleared (kept in the audit row) | none: the trucker creates a new delivery |
| `handoff_confirmed` | `awaiting_transport` to `pickup_confirmed`, judged `scanned` | the judged delivery `cancelled` to `pickedUp`, slot claimed |

Then the trucker's `NO_SHOW` is excused with the note "Excused: support re-opened this pickup after checking a scan that reached the server late." The answer's `noShowEvent` says what happened: `excused`, `already_excused`, `not_recorded` (none recorded, always the case while penalties are off), `not_counted`, `upheld` (an upheld event stays), `off`, `failed` (send again to retry). No money moves. The `pending` exit tells the trucker and the farmer `pickup_reopened` with the new deadline and the buyer `pickup_reopened_info` (not `order_confirmed`); `handoff_confirmed` tells them through the status change (`picked_up` and `handoff_recorded`).

### 15.5 Change the commission of an unpaid order (`commission`)

Body: `commissionRate` (0 to 0.20, at most 4 decimals), `reason` (10 to 500), `expectedVersion`. Only while the order is `created` or `pending_payment`, has no `paymentVerifiedAt` and no active payment hold. Recomputes `commissionAmount` and `orderTotal`; the farmer's and trucker's legs never change. The buyer is told (`order_commission_changed`). Errors: `COMMISSION_CHANGE_INVALID`, `COMMISSION_CHANGE_NOT_ALLOWED`, `COMMISSION_CHANGE_CHANGED`. Details are in chapter 06.

### 15.6 Extend the drop-off deadline once (`extend-dropoff`)

Console: transaction page, "Drop-off check-in" card, "Extend the drop-off deadline". Use it when the trucker reported a breakdown on the road (today they call support; there is no in-app report yet). The card shows the drop-off deadline as stored and, once made, the extension (hours, from, to, when).

Request body: `reason` (10 to 500 characters after trimming: write what the trucker reported, it is kept in the audit trail), `expectedVersion` (the order version the page read), `hours` (1 to 48). The console offers 12, 24 or 48 hours. The bound of 48 hours is a server constant (`DropoffExtension.MaxHours`); the spec names none, so the owner may set another.

Preconditions, in order (each refusal writes nothing):

1. Same request again (the stored extension was made from `expectedVersion`): `200` with `alreadyApplied: true`.
2. The order version equals `expectedVersion`, else `409 DROPOFF_EXTEND_CHANGED`.
3. The order is `pickup_confirmed` or `in_transit`, stamped for the drop-off judgement, not extended before (once only), `dropoffJudgement: pending`, with `dropoffClassification` on, a `dropoffDeadlineAt`, no counted drop-off check-in (that order waits for T9, not T8), and T8 not passed. Else `409 DROPOFF_EXTEND_NOT_ALLOWED` with the reason.

Effects, in one transaction: `dropoffDeadlineAt` moves to T8 plus `hours`, `version` + 1, the server-only stamp `dropoffExtension` (`at`, `hours`, `fromDeadlineAt`, `toDeadlineAt`, `fromVersion`), the next deadline re-derived from the written row (so the order is judged at the new T8 plus 1 minute), and the audit row `dropoff_deadline_extended` (metadata `from=..;to=..;hours=..;reason=..`; the timeline says "Drop-off deadline extended by an admin"). Log `DROPOFF_DEADLINE_EXTENDED`. No money, delivery, trip or reputation moves and nobody gets a push. Know this before you extend: the buyer can report the goods as not delivered only after the drop-off deadline (chapter 07), so the extension also makes the buyer wait up to the added hours longer, and the buyer's app only says "The goods are still on the way" with the new time. Tell the buyer by phone why. Answers: `400 DROPOFF_EXTEND_INVALID` (with `field`), `409 DROPOFF_EXTEND_NOT_ALLOWED`, `409 DROPOFF_EXTEND_CHANGED`.

Sources: server/src/Functions/AdminFunction.DropoffExtension.cs (HandleDropoffExtensionAsync, ExtensionRequestProblem), server/src/Helpers/DropoffExtension.cs (RefusalOf, MaxHours, ExtendedDeadline, IsReplay, ViewOf), server/src/Helpers/DropoffJudgement.cs (EvidenceOf), admin/src/components/transactions/ExtendDropoff.tsx, admin/src/components/transactions/DropoffEvidenceCard.tsx, admin/src/i18n/en.json (dropoffExtend, errors.DROPOFF_EXTEND_*)

Sources: admin/src/pages/StuckOrdersPage.tsx, admin/src/i18n/en.json (stuckOrders, pickup.reopen, pickup.noShowReopen), server/src/Functions/AdminFunction.Legs.cs (HandleListStuckOrdersAsync, OverdueDeadline, StuckOrderGrace, StuckOrderMaxPages), server/src/Data/AdminQueueFields.cs, server/src/Functions/AdminFunction.PickupReopen.cs (HandleOrderActionAsync, ReopenRequestProblem), server/src/Helpers/PickupReopen.cs (RefusalOf, HandoffRefusalOf, HoldsMoney, QueuePlanOf), server/src/Functions/AdminFunction.NoShowReopen.cs, server/src/Helpers/NoShowReopen.cs (RefusalOf, NoShowEvent, ExcuseNote, TripUnavailableCode), specs/contracts/order-lifecycle.md (Admin commission change)

---

## 16. Order notifications

`OrderNotifyStreamFunction` reads the orders, deliveries, escrows and reputation-events streams. Every notification becomes an inbox row (kept by TTL) and, when it asks for one, a push (FCM through SNS) in the recipient's preferred language. Rules: the party whose own action caused the change is not told; each party gets one notice per change (the strongest wins); notices never contain a phone number or a client's free text; the farmer and the trucker see their own leg, never the buyer's total.

| Order event | Buyer | Farmer | Trucker |
|---|---|---|---|
| `funded` | `payment_confirmed` | `order_request` (deadline T3) | |
| Farmer accepts a trip order (stays `funded`) | `farmer_accepted` | | `transport_request` (deadline T4) |
| `accepted` | `order_confirmed` | `order_confirmed` unless the farmer made the final accept | `order_confirmed` if accepted and not the actor |
| `rejected` | `order_rejected` (reason = decline code) | | |
| `awaiting_transport` | `transport_failed` (deadline T5, reason = failure) | `transport_failed_keep_crops` if accepted; `request_on_hold` if still pending | `request_expired` if T4 expired |
| `cancelled`, unpaid by T1 | `order_expired_unpaid` | | |
| `cancelled`, unpaid by the buyer | | | |
| `cancelled`, paid | `order_cancelled` unless the buyer cancelled | `request_expired` (T3) or `order_cancelled` unless the farmer cancelled | `order_cancelled` if asked or committed and not the canceller |
| `payment_failed` | `payment_failed` | | |
| `pickup_confirmed` | `picked_up` | `handoff_recorded` | |
| `in_transit` | `in_transit` | | |
| `delivered` | `delivered` (48 h window end; reason `auto_confirmed` after T9) | `delivered_payout_pending` | `delivered_payout_pending` if committed |
| `disputed` by T8 or T9 | `dispute_opened` (reason) | `dispute_opened` | `dispute_opened` |
| `dropoffJudgement` becomes `queued` (T8 or T9) | `dispute_opened` (reason `queued`: under review) | same | same |
| `settled` | `order_settled` | (payees hear from the escrow) | |
| `disbursing` | | | |
| Commission changed | `order_commission_changed` | | |
| Reminder markers T3 / T4 / T5 | `request_reminder` (T5) | `request_reminder` (T3) | `request_reminder` (T4) |
| `pickupOverdueNotifiedAt` (not `scanned`) | `pickup_overdue` (reason = judgement) | `pickup_missed` | `pickup_missed` |
| Pickup check-ins | | `trucker_arrived` or `buyer_arrived` | `crops_ready` (to the collector, the buyer on self-pickup) |
| `pickupReminderAt` | `pickup_reminder` if the buyer collects and has not checked in | `pickup_reminder` if no `crops_ready` | `pickup_reminder` if no arrival |
| Drop-off check-in counted | `delivery_arrived` (T9) | | |
| `dropoffReminderAt` | `delivery_confirm_reminder` | | |
| `ratingReminderAt` | `rating_reminder` | | |
| Delivery created | `delivery_scheduled` (trucker delivery) | `delivery_scheduled`, or `buyer_collecting` (self-pickup) | |
| Truck within 5 km of the drop-off | `truck_nearby` | | |

Refunds, payouts, disputes from the escrow (`refund_sent`, `payout_sent`, `dispute_opened`, `dispute_resolved`, and others) are in chapters 06 and 07.

Sources: server/src/Functions/OrderNotifyStreamFunction.cs, server/src/Services/NotificationRules.cs (DeriveOrder, OrderStatusChanged, FarmerAccepted, OrderCancelled, CommissionChanged, OrderMarkers, PickupCheckIns, DropoffCheckIn, DropoffQueued, DeriveDelivery), server/src/Services/NotificationEvent.cs (NotificationTypes)

---

## 17. Error codes on orders

`ORDER_*` refusals are permanent: the app stops retrying, puts the order back to the server's view and tells the user. Exceptions the app retries: `ORDER_KYC_REQUIRED` flows, `ORDER_PROFILE_UNAVAILABLE`, `ORDER_PROFILE_INCOMPLETE`, and any unprefixed "... Please try again later."

| Code | Meaning |
|---|---|
| `ORDER_VALIDATION` | A field, a transition or a gate refused (the text says which). |
| `ORDER_UNAUTHORIZED` | Wrong role or not a party; or a system-managed status. |
| `ORDER_TRIP_NOT_ELIGIBLE` | The trip has already left. |
| `TRIP_CAPACITY_EXCEEDED` | Not enough free room on the trip at create. |
| `ORDER_PROFILE_UNAVAILABLE`, `ORDER_PROFILE_INCOMPLETE` | Buyer profile unreadable or without a name. |
| `ORDER_RESPONSE_NOT_PENDING` | The farmer or trucker request is not open (not asked yet or already answered). |
| `ORDER_DEADLINE_PASSED` | The answer window closed; also a pickup scan on a judged order. |
| `ORDER_CANCEL_NOT_ALLOWED` | A cancel not allowed now (parties deciding, before the pickup deadline, already picked up, money busy, pickup judged). A cancel with a fee (section 10.1) names `cancel_fee_changed`, `trip_leaves_soon` or `pickup_started` after the code. Money busy names its reason after the code: `payment_disputed`, `payment_settling` or `payment_held`. |
| `AUTH_040` | A fresh sign-in is needed (drop-out, farmer's committed cancel, payment step-up). |
| `APP_UPDATE_REQUIRED` | App build below `MIN_ORDER_APP_BUILD`. |
| `FRAUD_ACCOUNT_HELD` | Buyer risk tier CRITICAL: no new order or payment. |
| `REPUTATION_RESTRICTED` | Restricted farmer or trucker (penalties on). |
| `ORDER_KYC_REQUIRED`, `ORDER_PAYMENT_TOTAL_OUT_OF_RANGE`, `ORDER_PAYMENT_METHOD_UNAVAILABLE` | Payment gates (chapter 06). |
| `CHECKIN_VALIDATION`, `CHECKIN_NOT_PARTY`, `CHECKIN_NOT_OPEN`, `CHECKIN_TOO_EARLY`, `CHECKIN_TOO_FAR`, `CHECKIN_TOO_LATE`, `CHECKIN_PHOTO_REQUIRED` | Check-in refusals (sections 8, 9). |
| `TRIP_HAS_BOOKINGS`, `TRIP_VALIDATION` | Trip edits or cancels refused because of bookings. |
| `PICKUP_REOPEN_INVALID`, `PICKUP_REOPEN_NOT_ALLOWED`, `PICKUP_REOPEN_CHANGED`, `PICKUP_REOPEN_MONEY_NOT_HELD`, `PICKUP_REOPEN_TRIP_UNAVAILABLE` | Admin re-open answers. |

Log tokens an admin may meet in CloudWatch: `ORDER_TIMINGS_DEFAULTED`, `ORDER_TIMINGS_CLAMPED`, `ORDER_DEADLINE_STUCK`, `ORDER_DEADLINE_ROW_FAILED`, `ORDER_DEADLINE_REFUND_WAITING`, `ORDER_DEADLINE_REPAIR_FAILED`, `ORDER_ESCROW_REFUND_SCHEDULE_FAILED`, `ORDER_CRON_COMMITMENTS_UNCONFIGURED`, `ORDER_PAYMENT_QUERY_OVERDUE`, `ORDER_STOCK_DECREMENT_FAILED`, `ORDER_DELIVERY_OVERDUE`, `DROPOFF_QUEUE_NOT_WRITTEN`, `TRIP_CANCEL_CASCADE_FAILED`, `TRIP_RELEASE_FAILED`, `ORDER_TRANSPORT_CANCEL_LATE_DELIVERY`, `ORDER_TRANSPORT_CANCEL_PICKUP_REFUSED`, `PICKUP_JUDGED`, `DROPOFF_JUDGED`, `PICKUP_REOPENED`, `PICKUP_NO_SHOW_REOPENED`.

Sources: server/src/Services/OrderCommitment.cs, server/src/Functions/SyncFunction.cs, server/src/Functions/SyncFunction.Commitments.cs, server/src/Helpers/PickupJudgement.cs, server/src/Helpers/DropoffJudgement.cs, server/src/Helpers/PickupReopen.cs, server/src/Helpers/NoShowReopen.cs, server/src/Functions/OrderCronFunction*.cs

---

## 18. Admin FAQ and troubleshooting

**Why was this order cancelled?** Read `cancelReason`, `cancelledBy` and `faultParty` on the order, then the transaction timeline. `farmer_response_expired`: the farmer did not answer by T3. `transport_not_arranged`: the buyer did not decide within 48 h after the transport failed. `transport_failed_buyer_cancelled`: the buyer cancelled after the transport failed or after the pickup deadline. `farmer_cancelled`: the farmer backed out. `farmer_no_show` or `buyer_no_show`: the pickup judgement. `listing_out_of_stock`: another order took the last stock first. `escrow_refunded`: an admin refund or the 7 day escrow sweep. A sentence starting "Auto-cancelled": unpaid for 24 h. Free text: the buyer's own cancel.

**The buyer says they cannot cancel a paid order.** With commitments on, a `funded` order cannot be cancelled while the farmer and trucker decide; the deadlines end the wait. An `accepted` order can be cancelled by the buyer only at or after `pickupDeadlineAt` and only if nothing was picked up. With the pickup judgement on, the buyer never cancels an `accepted` order: the judgement decides.

**Why does a trip order stay `funded` after the farmer accepted?** With commitments on, the trucker must also accept. Look at `truckerResponse` (`pending`) and `truckerDeadlineAt`.

**Why did the trucker get "The farmer has not accepted this order yet"?** The trucker is asked only after the farmer accepts.

**Why is the order in `awaiting_transport`?** Read `transportFailure`: `trucker_declined`, `trucker_expired`, `trucker_cancelled` (drop-out), `trip_cancelled`, `trip_full`, or `trucker_no_show`. The buyer has until `buyerChoiceDeadlineAt`.

**A trucker says they did come but was judged a no-show.** Open the pickup evidence card. If a real scan reached the server late and the buyer has not chosen yet, use "Re-open the no-show" (15.4). It also excuses the trucker's `NO_SHOW`. If the buyer already cancelled, the order cannot be re-opened; handle the reputation event in chapter 08.

**A farmer was judged a no-show by mistake.** The order is cancelled and the refund is armed; it cannot be re-opened. Excuse the `NO_SHOW` on the farmer's reputation (chapter 08).

**The order is `accepted` and in the admin queue as `both_present_no_scan`.** Both parties checked in but no QR scan reached the server. Call the parties. If the crops changed hands, re-open with `handoff_confirmed`; if not, re-open with `pending` and a new deadline (1 to 168 hours).

**Why is a staging or prod order shown under Missed deadlines as `pickup_overdue`?** The overdue notice is stamped by `commitment_deadlines`, which does nothing while `COMMITMENTS_ENABLED` is off. The deadline itself is still written on the order, so an accepted order past its pickup deadline by more than 30 minutes shows up there with "the notice was not sent". The buyer can still cancel it.

**Why was a payment marked failed even though the buyer says they paid?** T2 fails a `payment_submitted` order 24 h after submission when no payment was confirmed, unless a verified payment is pending in the webhook inbox or the order has a payment hold. A payment that arrives later for a failed order goes to the unapplied payments queue (chapter 07).

**The deadline sweep did not act on an order.** Check the order-cron logs for `ORDER_DEADLINE_STUCK` (rule mismatch), `ORDER_DEADLINE_REFUND_WAITING` (money frozen or settling), `ORDER_DEADLINE_ROW_FAILED`, `ORDER_CRON_COMMITMENTS_UNCONFIGURED`, or a summary with `stopReason`. The daily `deadline_repair` restamps rows with a missing or wrong deadline; it can also be invoked by hand.

**I changed an SSM order timing and nothing happened.** Each Lambda reads the timings once per container. The change takes effect as containers recycle. To force the order cron to pick it up at once, update its Lambda configuration (any change forces a cold start). After lowering `silent-buyer-hours` or raising `reminder-lead-hours`, follow "Changing a timing" in section 12.1.

**Why was the buyer refused when ordering?** Common causes: the trip leaves within 24 h (commitments on), the trip has already left, the quantity exceeds the listing stock or the trip's free room, the buyer is the listing's farmer, the buyer's profile has no name, the app is older than build 3, or the buyer's account is under fraud review.

Sources: as cited in the sections above.
