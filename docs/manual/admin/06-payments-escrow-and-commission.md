# Payments, escrow and commission

What this chapter covers: the normal money path of an order. What the buyer pays, how the platform commission is worked out, how the buyer pays through Telebirr (or the mock gateway), how the money is held in escrow, and how and when the farmer and the trucker are paid.
Disputes, refunds, manual payouts, unapplied payments and the ledger sweep's repair work are covered in chapter 07 (Disputes, refunds and manual payouts). Fraud holds are covered in chapter 09 (Fraud).

## 1. The money model in one page

Every order has three money parts. They are fixed by the server when the order is created and stored on the order row.

| Part | Order field | Who it is for | How it is computed |
|---|---|---|---|
| Crop cost | `cropCost` | Farmer | quantity (kg) x price per kg, rounded to the santim |
| Transport cost | `transportCost` | Trucker | the trip's price for the order (0 for a self-pickup order with no trip), rounded to the santim |
| Platform commission | `commissionAmount` (rate in `commissionRate`) | Platform | crop cost x commission rate, rounded to the santim |
| Order total | `orderTotal` | Paid by the buyer | crop cost + transport cost + commission |

Key rules:

- The buyer pays the whole `orderTotal` in one payment. The commission is added on top of the goods and the transport. It is not taken out of the farmer's or the trucker's money.
- The commission is charged on the crop cost only. The transport cost carries no commission.
- The farmer receives exactly `cropCost`. The trucker receives exactly `transportCost`. The platform keeps `commissionAmount`.
- The money sits in escrow from the moment the payment is confirmed until the delivery is confirmed and the 48 hour dispute window (plus any payout delay) has passed. Then it is released.
- All amounts are Ethiopian birr (ETB). Every amount is rounded to 2 decimals (santim), with halves rounded away from zero.

Timeline of one order's money:

1. Buyer places the order. The server computes the three parts and the total (order status `created`).
2. Buyer submits the payment (order status `payment_submitted`). Payment gates run (identity, step-up, limits).
3. The payment is confirmed. With the mock gateway this happens at once; with live Telebirr it happens when Telebirr's signed notification arrives. The order becomes `funded` and an escrow record is created in status `escrowed`.
4. The farmer, then the trucker, accept; the goods are picked up and delivered (other chapters).
5. The delivery is confirmed. The escrow is stamped with `deliveryConfirmedAt`, a dispute window end 48 hours later, and a `releaseNotBefore` time from the payout delay policy.
6. The hourly escrow cron releases the money: the farmer leg, then the trucker leg. The order moves to `disbursing`, then `settled` when every leg is paid.

Sources: server/src/Functions/SyncFunction.cs (order create money block, RoundEtb, GetCommissionRate), server/src/Services/EscrowService.cs (CreateFromFundedOrderAsync), server/src/Services/OrderMoneyMirror.cs.

## 2. Commission

### 2.1 The standard rate and where it is set

| Item | Value | Where |
|---|---|---|
| SSM parameter | `/{prefix}/escrow/commission-rate` | infra/lib/stacks/api-stack.ts (`CommissionRate` StringParameter) |
| Value deployed by CDK | `0.05` (5 %) in every environment | same; the stack does not vary it per environment |
| Code default if the parameter is missing, unreadable or invalid | `0.05` | SyncFunction `DefaultCommissionRate` |
| Valid range accepted from SSM | greater than 0 and less than 1 | SyncFunction `GetCommissionRate` |
| Cache | 15 minutes per Lambda container | SyncFunction `CommissionRateCacheTtl` |

- Only the sync Lambda (order create through `/sync`) reads this parameter. The escrow and escrow cron Lambdas receive the parameter name in `COMMISSION_RATE_PARAM` and read access, but no code there reads it.
- A change to the parameter takes effect for new orders within 15 minutes (as each sync container's cache expires). Existing orders keep the rate stored on them.
- A value outside the valid range (for example `5` instead of `0.05`) is ignored with a warning in the sync log ("Invalid commission rate from SSM"), and 5 % is used.

### 2.2 How the commission is computed (order path)

At order create the server ignores any money fields the app sends and computes:

1. `cropCost = round2(quantityKg x pricePerUnit)`
2. `transportCost = round2(trip price)` (0 without a trip; a transport cost without a trip is refused)
3. `commissionAmount = round2(cropCost x rate)`
4. `orderTotal = cropCost + transportCost + commissionAmount`

`round2` is 2 decimals, halves away from zero, computed in decimal arithmetic so floating point noise never moves a santim. The server stores `cropCost`, `transportCost`, `commissionRate`, `commissionAmount`, `orderTotal` on the order and forces status `created`.

There is no minimum and no maximum commission on this path. A rate of 0 is possible only through an admin commission change (section 2.4).

Sources: server/src/Functions/SyncFunction.cs (order create, lines with `commissionAmount = RoundEtb(cropCost * rate)`).

### 2.3 How the commission is stored on the escrow

When the order is funded, the escrow record copies the split from the order:

| Escrow field | Value |
|---|---|
| `amount` | the order's `orderTotal` |
| `farmerPayout` | the order's `cropCost` |
| `truckerPayout` | the order's `transportCost` (only written when above 0) |
| `commission` | `amount - farmerPayout - truckerPayout` (the exact remainder) |
| `commissionRate` | the order's `commissionRate` (display only; no money is computed from it) |

The commission on the escrow is the exact remainder, so `farmerPayout + truckerPayout + commission` always equals the held amount.

Fallback for a legacy or inconsistent order (no crop cost, or crop plus transport larger than the total): the escrow uses the legacy rule below, the farmer takes the rest, and `commissionRate` is stored as `0.025`.

Legacy rule (only for `POST /escrow/initiate` without a linked order, and for the fallback above): `commission = round2(max(amount x 0.025, 5.00 ETB))`, deducted from the amount; `farmerPayout = amount - commission`. This is the only place a minimum commission (5 ETB) or a deduction from the farmer exists. Normal orders never use it.

Sources: server/src/Services/EscrowService.cs (`DefaultCommissionRate = 0.025`, `MinCommission = 5.0`, CreateFromFundedOrderAsync, InitiateAsync step 8, StoredCommissionRate).

### 2.4 Admin commission change for one order

The commission is negotiable per order. Before the buyer pays, an admin can set another rate on one order.

- Route: `POST /admin/orders/{orderId}/commission` with `{commissionRate, reason, expectedVersion}`. Admin group only (403 otherwise).
- Rate: a fraction from 0 to 0.20 (0 % to 20 %), at most 4 decimals on the server. The admin console form takes a percent with at most 2 decimals.
- Reason: 10 to 500 characters after trimming. It goes only to the transaction audit trail.
- Allowed only while the order is `created` or `pending_payment`, has no `paymentVerifiedAt`, and no live payment hold (`paymentHoldUntil` in the future). An order with no crop cost cannot take a commission change. The same rate as now is refused.
- The crop cost and transport cost never change. The server recomputes `commissionAmount = round2(round2(cropCost) x rate)` and `orderTotal = cropCost + transportCost + commission`, writes them with a `commissionChange` stamp (`at`, `fromRate`, `toRate`, `fromTotal`, `fromVersion`), and records the audit action `admin_commission_changed`.
- Sending the same change again (same rate, same expected version) answers `alreadyApplied: true` and writes nothing.
- The buyer gets the notification `order_commission_changed`: "Order total changed. The platform commission on your order of {qty} {crop} changed. It is now {rate}. New total: {amount}. Nothing has been paid yet."
- A checkout reads the total when it is opened. If a buyer pays a checkout opened for the old total, the webhook refuses the payment with reason `order_changed` and it lands in the unapplied payments queue (chapter 07).

| Error code | HTTP | Meaning |
|---|---|---|
| `COMMISSION_CHANGE_INVALID` | 400 | A field is missing or out of range (`field` names it) |
| `COMMISSION_CHANGE_NOT_ALLOWED` | 409 | The order cannot take another commission now (the message says why) |
| `COMMISSION_CHANGE_CHANGED` | 409 | The order changed since the page read it; nothing was written |
| `ADMIN_012` | 404 | Order not found |

Sources: server/src/Helpers/OrderCommissionChange.cs, server/src/Functions/AdminFunction.CommissionChange.cs, server/src/Models/AdminCommissionDtos.cs, admin/src/lib/commission.ts, server/src/Helpers/PushText.cs (OrderCommissionChanged).

### 2.5 Worked examples

Example A: an order with transport, standard rate 5 %.

| Step | Amount (ETB) |
|---|---|
| 500 kg x 18.00 ETB/kg = crop cost | 9,000.00 |
| Transport cost (trip price) | 1,200.00 |
| Commission 5 % of 9,000.00 | 450.00 |
| Order total the buyer pays | 10,650.00 |
| Farmer receives at release | 9,000.00 |
| Trucker receives at release | 1,200.00 |
| Platform keeps | 450.00 |

Because the total is above 10,000 ETB, the buyer and the farmer must both be Fayda-verified before the buyer can pay, and the buyer must have logged in with Fayda within the last 5 minutes (section 3.2). At payout, the farmer is checked on the whole escrow amount (10,650.00, above 10,000), so the farmer must still be Fayda-verified when the release runs. The trucker is checked on the transport leg alone (1,200.00), so no Fayda check applies to the trucker.

Example B: rounding, self-pickup order (no trip).

| Step | Amount (ETB) |
|---|---|
| 170 kg x 18.99 ETB/kg = crop cost | 3,228.30 |
| Commission 5 % of 3,228.30 = 161.415, rounded half away from zero | 161.42 |
| Transport cost | 0.00 |
| Order total | 3,389.72 |
| Farmer receives | 3,228.30 |
| Platform keeps | 161.42 |

Example C: admin agrees 2.5 % on Example A before payment.

| Step | Amount (ETB) |
|---|---|
| Commission 2.5 % of 9,000.00 | 225.00 |
| New order total | 10,425.00 |
| Farmer and trucker amounts | unchanged (9,000.00 and 1,200.00) |

Example D: legacy delivery escrow without an order (mock or local simulator only).

| Amount | Commission | Farmer payout |
|---|---|---|
| 1,000.00 | max(25.00, 5.00) = 25.00 | 975.00 |
| 150.00 | max(3.75, 5.00) = 5.00 | 145.00 |

### 2.6 What happens to the commission when money goes back

Refunds are covered in chapter 07. The commission rules there:

- A full refund to the buyer returns the whole amount, commission included.
- On a ledger escrow (section 7), the commission leg is `kept` by the platform when the farmer is paid (including a split verdict where the farmer gets something), and refunded to the buyer when the farmer gets nothing. A refunded commission leg sets the escrow's `commission` field to 0.
- On a 1.x escrow (not on the ledger), the `commission` field stays on the row after a refund.

Sources: server/src/Services/EscrowLedgerBook.cs (BirthLegs, refund and verdict plans), server/src/Services/OrderFundingService.cs (EndOutOfStockAsync comment).

### 2.7 Good conduct credits do not change the commission

Searched in code: no good conduct feature changes the commission rate or amount.

- The `CLEAN_DELIVERY` credit (FRD-10) is a fraud-score credit. After the auto-release pays an escrow whose trade was clean (no dispute, no hold, no signal on its order, delivery or escrow), each party (buyer, farmer, trucker when present) gets one credit row of weight minus 5 in the fraud signals table. It lowers the party's risk score, which can shorten later payout delays (section 6.3). It is not flagged; it runs wherever the escrow cron runs with the signals table.
- Conduct stamps (`ConductStampService`, GCR-03) record one `HANDOFF_QUALITY` row per party when an order settles. Not flagged.
- The banked credit (GCR-10, the "earned back" spend) is a reputation penalty-point credit, behind the `conductRewards` flag (`CONDUCT_REWARDS_ENABLED`), which is `false` in dev, staging and prod. It never touches money.

Sources: server/src/Services/CleanDeliveryCreditService.cs (`CreditWeight = -5`), server/src/Services/ConductStampService.cs, specs/features/good-conduct-rewards.md section 6, infra/lib/config/environments.ts (`conductRewards`).

## 3. Paying for an order

### 3.1 Order statuses on the payment path

| From | To | Trigger |
|---|---|---|
| (new) | `created` | Buyer places the order (sync) |
| `created` | `pending_payment`, `payment_submitted` or `cancelled` | Buyer (sync) |
| `pending_payment` | `payment_submitted` or `cancelled` | Buyer (sync); `pendingPaymentAt` is stamped |
| `payment_submitted` | `funded` | Server only: mock auto-fund, or a verified Telebirr payment |
| `payment_submitted` | `payment_failed` | Order cron, when the payment is not verified in time (T2) |
| `payment_failed` | `pending_payment`, `payment_submitted` or `cancelled` | Buyer retries (a new payment attempt; `paymentSubmittedAt` is stamped again) |
| `created` or `pending_payment` | `cancelled` | Order cron, unpaid for 24 hours (T1) |

Clients can never set `funded` themselves.

Sources: server/src/Functions/SyncFunction.cs (order transition table near line 524, payment_submitted stamp), server/src/Functions/OrderCronFunction.cs (HandleAutoCancelExpiredAsync, FailStalePaymentsAsync).

### 3.2 Gates when the buyer submits the payment

When the buyer moves an order to `payment_submitted`, the sync Lambda runs these checks in this order. The first one that fails refuses the payment and nothing moves.

1. Trip still bookable (ESC-15, only with `commitmentsEnabled`, so dev only today): the trip is not cancelled, not full, and not leaving within 12 hours. Otherwise the buyer must place a new order.
2. Listing still has the ordered stock.
3. Buyer risk tier: CRITICAL is refused with `FRAUD_ACCOUNT_HELD` (chapter 09).
4. No party (buyer, farmer, trucker) is being or has been deleted.
5. KYC (`ORDER_KYC_REQUIRED`):
   - buyer phone verified, else reason `buyer_phone`: "Verify your phone number before paying."
   - farmer phone verified, else `farmer_phone`: "The farmer's phone number is not verified yet."
   - total above 10,000 ETB: buyer Fayda-verified, else `buyer_fayda`: "Verify your Fayda ID to pay more than 10,000 ETB."
   - total above 10,000 ETB: farmer Fayda-verified, else `farmer_fayda`: "The farmer must verify their Fayda ID for orders above 10,000 ETB."
6. Step-up (fresh proof of identity, window `STEP_UP_MAX_AGE_SECONDS`, default 300 seconds):

   | Total and buyer risk tier | Needed |
   |---|---|
   | up to 10,000 ETB, tier LOW | a password login within 5 minutes (`AUTH_040`) |
   | above 10,000 ETB, tier LOW | a Fayda login within 5 minutes (`AUTH_041`), no password |
   | up to 10,000 ETB, tier MEDIUM | a password login within 5 minutes |
   | above 10,000 ETB, tier MEDIUM | a Fayda login and a password login, both within 5 minutes |
   | any amount, tier HIGH | a Fayda login and a password login, both within 5 minutes |

   `AUTH_040` text: "Please sign in again to confirm this action." `AUTH_041` text: "Confirm it's you with Fayda to continue with this payment."
7. Live gateway only: the total must be 100 to 500,000 ETB (`ORDER_PAYMENT_TOTAL_OUT_OF_RANGE`), because one Telebirr payment takes only that range.
8. Live gateway only: only `paymentMethod` `telebirr` is accepted. A bank transfer (`cbe_transfer`) is refused with `ORDER_PAYMENT_METHOD_UNAVAILABLE`: "Bank transfer (cbe_transfer) is not available yet. Pay with Telebirr." A method other than `telebirr` and `cbe_transfer` never gets this far: the field rules refuse it in every environment with `ORDER_VALIDATION: paymentMethod must be telebirr or cbe_transfer.` A payment that names no method is left to the Telebirr checkout.

If all pass, the server stamps `paymentSubmittedAt` (the payment clock). Buyer payment pattern rules (fraud flags only) run after the write and never change the answer.

Sources: server/src/Functions/SyncFunction.cs (payment_submitted block, `LiveMinPaymentEtb`, `LiveMaxPaymentEtb`, `LivePaymentMethod`), server/src/Helpers/KycPolicy.cs, server/src/Helpers/StepUpPolicy.cs.

### 3.3 Mock payments (dev and staging today)

When `TELEBIRR_MOCK=true` is set on the sync Lambda, a successful `payment_submitted` is funded immediately by the server in the same request:

1. The order is written `funded` with `paymentVerifiedAt` (and the farmer request stamps when commitments are on).
2. A transaction audit row `payment_verified` (`payment_submitted` to `funded`, actor system) is written.
3. The funding side effects run (section 3.6).

The app gets the funded order back in the sync answer. If the auto-fund fails, the order stays `payment_submitted` and the failure is only logged ("Mock auto-fund failed"). The live amount range and payment method checks do not apply with mock payments.

Sources: server/src/Functions/SyncFunction.cs (IsMockPaymentsEnabled, TryAutoFundMockOrderAsync).

### 3.4 Live checkout: `POST /escrow/order-checkout`

With the live gateway, the buyer pays a `payment_submitted` order through a Telebirr hosted checkout. The body carries only `{orderId}`. The amount and the Telebirr order reference come from the server.

Checks, in order:

| Check | Refusal |
|---|---|
| Authenticated | 401 `ESCROW_005` |
| Account not being deleted and not suspended | 403 `AUTH_025` (suspended), deletion answer, or 503 `ESCROW_012` if the profile cannot be read |
| Role claim is `buyer` | 403 `ESCROW_025` "Only buyers can pay for orders." (also records a `ROLE_FORBIDDEN` fraud signal) |
| Body has `orderId` | 400 `ESCROW_033` |
| Buyer risk tier is not CRITICAL | 403 `FRAUD_ACCOUNT_HELD` |
| Payment velocity: at most 5 new Telebirr payment starts per buyer per clock hour | 429 `ESCROW_011` |
| Gateway has a hosted checkout (mock has none) | 409 `ESCROW_031` "Payments are confirmed automatically in this environment; there is no Telebirr checkout to open." |
| Order exists | 404 `ESCROW_033` |
| Caller is the order's buyer | 403 `ESCROW_026` |
| Order not already funded | 409 `ESCROW_024` "Funds for this order are already held in escrow." |
| Order status is `payment_submitted` | 409 `ESCROW_030` |
| Order has a farmer who is not the buyer | 422 `ESCROW_030` "This order cannot be paid online." |
| Total is 100 to 500,000 ETB | 400 `ESCROW_001` |
| No party being or deleted | 422 `ESCROW_030` |
| Payment attempt not too old (20 hours after `paymentSubmittedAt`) | 409 `ESCROW_030` "The payment time for this order has run out. It will be marked as failed; then submit the payment again." |

The step-up does not run again here: it ran at `payment_submitted`.

How a checkout is opened:

1. The server keeps one checkout slot per order. If a checkout is still open, the buyer gets the same payment back (a freshly signed URL for the same Telebirr `prepay_id`, `isExisting: true`), never a second payable one.
2. Otherwise it opens attempt N+1. The Telebirr order reference (`merch_order_id`) is `WCO` + 24 hex characters of SHA-256 of the order id + the attempt number in 3 digits (30 characters, letters and digits only).
3. The reference mapping is written before Telebirr is called and is never deleted, so a late payment still finds its order. It records the order, the buyer, the amount and the payment attempt (`paymentSubmittedAt`).
4. The server calls Telebirr preOrder (section 4.2) for the order total and the buyer's registered phone.
5. Success: the answer carries `toPayUrl` (the Telebirr checkout page), `amount`, `currency` `ETB`, `openUntil` and `isExisting: false`. Audit row `order_checkout_opened`.
6. Telebirr refused clearly: 502 `ESCROW_013` "Telebirr could not start the payment. Please try again." The buyer can retry at once.
7. Telebirr did not answer or the answer was unreadable: 502 `ESCROW_013` "Telebirr did not answer. If you already paid, the payment will be applied; otherwise try again after {time}." The slot stays blocked until its window ends (or until the reconciliation frees it, section 4.5).
8. A second request while one is being opened: 409 `ESCROW_032` "A Telebirr payment for this order is being opened. Try again in a moment." While an earlier one is still open and its outcome is unknown: 409 `ESCROW_032` "A Telebirr payment for this order is already open until {time}...".

| Timer | Value | Where |
|---|---|---|
| Checkout payable window | 120 minutes (`timeout_express` `120m` sent to Telebirr) | EscrowService `OrderCheckoutWindow`, TelebirrSandboxGateway |
| Safety margin after the window | 10 minutes | `OrderCheckoutSafetyMargin` |
| No new checkout after | 20 hours from `paymentSubmittedAt` | `OrderPaymentAcceptWindow` |
| Last checkout can close at | 22 h 10 min after `paymentSubmittedAt` | `LastCheckoutClosesAfter` |
| Order cron fails the payment (T2) | 24 hours after `paymentSubmittedAt` (SSM `/{prefix}/orders/payment-verification-hours`, never below 22 h 10 min) | OrderTimings, api-stack.ts |
| Unpaid order cancelled (T1) | 24 hours after create or after entering `pending_payment` (SSM `unpaid-expiry-hours`) | OrderTimings, OrderCronFunction |

Sources: server/src/Functions/EscrowFunction.cs (HandleOrderCheckoutAsync), server/src/Services/EscrowService.cs (CreateOrderCheckoutAsync, ValidateOrderForCheckout, ResumeOpenCheckoutAsync, StartCheckoutAttemptAsync, BuildOrderMerchOrderId), server/src/Services/FraudDetectionService.cs (`MaxPaymentsPerHour = 5`), server/src/Helpers/OrderTimings.cs, infra/lib/stacks/api-stack.ts (orderTimings).

### 3.5 Legacy delivery payment: `POST /escrow/initiate`

This older path holds money for a delivery instead of an order. It still exists for the mock gateway and the local Telebirr simulator. With live Telebirr it is refused before anything is read or written: 422 `ESCROW_039` "Online escrow payment for a delivery is not available here. Pay this order from its order page instead."

Body: `deliveryId`, `buyerId`, `farmerId`, `amount`, `currency`, `idempotencyKey`, optional `orderId`.

Rules, in order:

1. Authenticated, role `buyer` (403 `ESCROW_025`), risk tier not CRITICAL, step-up exactly as in section 3.2 (403 `AUTH_040` or `AUTH_041`), velocity limit (429 `ESCROW_011`).
2. `buyerId` equals the caller (403 `ESCROW_006`).
3. Idempotency: a key already used returns the existing escrow (200, only to its own buyer). Format `{actor}:{entityId}:{action}:{timestamp}`, four parts separated by colons, the last a number (400 `ESCROW_003`).
4. Amount 100 to 500,000 ETB with at most 2 decimals (400 `ESCROW_001`); currency `ETB` (400 `ESCROW_004`); buyer is not the farmer (400 `ESCROW_001`).
5. No active escrow on the delivery (409 `ESCROW_009`; 409 `ESCROW_024` when the order's own escrow already holds the money).
6. Delivery exists (404 `ESCROW_008`), the caller is its buyer (403 `ESCROW_026`), `farmerId` matches (400 `ESCROW_027`), delivery status `pending` or `pickedUp` (422 `ESCROW_010`).
7. Linked order: belongs to this buyer and delivery, not already funded (409 `ESCROW_024`), and `amount` equals the order total (400 `ESCROW_028`).
8. Farmer exists with the farmer role; both phones verified; above 10,000 ETB both Fayda-verified (403 `ESCROW_007`).
9. Split: from the linked order when present (must add up, else 400 `ESCROW_001`), else the legacy 2.5 % rule.
10. Escrow written `initiated` with `expiresAt` 7 days later; Telebirr hold called with the idempotency key as reference.
11. Mock: the hold succeeds at once and the escrow becomes `escrowed` (201). Simulator: the answer carries `toPayUrl` and the escrow stays `initiated` until the webhook. Failure: the escrow becomes `cancelled`, the idempotency key is deleted so the same key can be retried, 502 `ESCROW_013`.

Sources: server/src/Functions/EscrowFunction.cs (HandleInitiateAsync, MissingInitiateField), server/src/Services/EscrowService.cs (InitiateAsync, IsValidIdempotencyKey).

### 3.6 What funding does

Every funding (mock or live) runs the same side effects, each safe to repeat:

1. The ordered quantity (kg / 100 = quintals) is taken off the listing, once per order.
2. The order escrow is created: id `escrow-order-{orderId}`, status `escrowed`, `source: order`, `createdAt` = the order's `paymentVerifiedAt`, `expiresAt` 7 days later, the split from section 2.3, the Telebirr payment reference as `telebirrRef`. Behind `ESCROW_LEDGER_ENABLED` it is born on the escrow ledger (section 7).
3. With commitments on, the trip capacity is reserved. A trip that is full or cancelled moves the order to `awaiting_transport` at once.
4. If the listing no longer has the stock (the funding lost a race), the order is cancelled with `cancelReason: listing_out_of_stock`, nobody's fault, and a full refund is scheduled (chapter 07).

Sources: server/src/Services/OrderFundingService.cs (EnsureFundedSideEffectsAsync, EndOutOfStockAsync), server/src/Services/EscrowService.cs (CreateFromFundedOrderAsync).

## 4. Telebirr

### 4.1 Which gateway runs where

| Setting | Effect |
|---|---|
| `TELEBIRR_MOCK=true` on a Lambda | `MockTelebirrGateway`: holds and payouts succeed after a 500 ms delay with `MOCK-...` references; no checkout page; sync auto-funds orders |
| `TELEBIRR_MOCK` unset, `TELEBIRR_LOCAL_CREDENTIALS_FILE` set | Real gateway code against the local simulator (loopback or `host.docker.internal` base URL) |
| `TELEBIRR_MOCK` unset, `TELEBIRR_SECRET_ARN` set | Real gateway against Ethio Telecom Telebirr (sandbox or production, by the `baseUrl` in the secret) |

How infra sets it:

| Environment | `enableTelebirrLive` in environments.ts | Result |
|---|---|---|
| dev | not set (false) | `TELEBIRR_MOCK=true` on sync, escrow and escrow cron; no webhook Lambda |
| staging | not set (false) | same as dev |
| prod | not set (false) | `TELEBIRR_MOCK` is never set in prod, but no Telebirr secret, webhook or route is created either (see Open questions in the report) |

`enableTelebirrLive` can also be turned on for one deploy with `-c enableTelebirrLive=true`. When on, the stack:

- creates the credentials secret `/{prefix}/telebirr/credentials` (Secrets Manager in prod, SSM parameter in dev and staging) seeded with placeholders to be filled by hand,
- puts the escrow and escrow cron Lambdas in a VPC with one NAT instance and a fixed Elastic IP (output `TelebirrNatEipOut`) to register with Telebirr's allow list (`telebirrNatEipAllocationId` reuses an existing one),
- creates the public webhook Lambda and route `POST /webhooks/telebirr` (no JWT) and its 5 minute inbox replay schedule,
- sets `TELEBIRR_SECRET_ARN`, `TELEBIRR_NOTIFY_URL` and, when `telebirrAllowedIps` is set, `TELEBIRR_ALLOWED_IPS` on the escrow, escrow cron and webhook Lambdas,
- adds the 15 minute `order_payment_reconcile` schedule and `TELEBIRR_QUERY_ORDER_ENABLED=true` on the order cron.

Optional: `TELEBIRR_HTTP_PROXY` (or `httpProxy` in the secret) routes outbound calls through an Ethiopian proxy. `-c telebirrRequirePayerMatch=true` sets `TELEBIRR_REQUIRE_PAYER_MATCH=true` on the webhook (section 4.3).

Live Telebirr has no payout API in this code. `TelebirrSandboxGateway` answers every release and refund with `PAYOUT_NOT_SUPPORTED`, so with the live gateway every payout and refund goes to the manual payout queue and an admin pays it in the Telebirr merchant portal (chapter 07).

Sources: server/src/Functions/EscrowFunction.cs (CreateTelebirrGateway), server/src/Services/TelebirrGatewayFactory.cs, server/src/Services/TelebirrConfig.cs, server/src/Services/MockTelebirrGateway.cs, server/src/Services/TelebirrSandboxGateway.cs, infra/lib/stacks/api-stack.ts (syncTelebirrMock, enableTelebirrLive block, live env wiring), infra/lib/config/environments.ts.

### 4.2 The payment request

1. Get a fabric token. If that fails, nothing was created at Telebirr (`TELEBIRR_TOKEN`, a definite failure).
2. Send a signed preOrder (`payment.preorder`, SHA256WithRSA) with `merch_order_id`, `total_amount` (2 decimals), `trans_currency` `ETB`, `trade_type` `Checkout`, `business_type` `BuyGoods`, `timeout_express` `120m`, the notify URL and the return URL (default `weredaconnect://payment/complete`).
3. Telebirr answers a `prepay_id`. The server builds the hosted checkout URL from it.
4. Outcomes: HTTP error = uncertain; unreadable answer or no `prepay_id` = uncertain (`TELEBIRR_NETWORK`); explicit non-success = definite refusal; timeout = uncertain (`TELEBIRR_TIMEOUT`). HTTP timeout 30 seconds, and each call stops 5 seconds before the Lambda's own end (`TELEBIRR_NO_TIME`, nothing sent).

Sources: server/src/Services/TelebirrSandboxGateway.cs (HoldFundsAsync), server/src/Services/ITelebirrGateway.cs (TelebirrGatewayErrors), server/src/Functions/EscrowFunction.cs (`GatewayCallReserve`).

### 4.3 The webhook `POST /webhooks/telebirr`

Telebirr calls this when a payment changes. Checks in order. Every refusal before the signature is verified answers 200 with no detail and changes nothing.

1. Source IP must be in `TELEBIRR_ALLOWED_IPS` (skipped when the list is empty).
2. The body must parse and carry `merch_order_id` and `sign`.
3. The RSA signature must verify with Telebirr's public key (PSS or PKCS#1 accepted; a `transId` spelling of `trans_id` is tried once). Unverified bodies are only logged, never stored as fraud evidence.
4. `notify_time` must parse. Fresh = within 300 seconds. Late = older but within 48 hours (still processed for order payments). Older or in the future = out of window.
5. `merch_code` must equal our merchant code.

After verification:

- Order checkout payments (the reference matches a checkout mapping):
  1. If the inbox already has a final verdict for this notification, nothing changes (a refusal keeps its verdict; a late redelivery of a handled payment does nothing).
  2. A verified `Completed` first writes a payment hold on the order (`paymentHoldUntil`, about 4 h 47 min ahead) so the order cron does not fail it meanwhile.
  3. The notification is recorded in the webhook inbox (pending).
  4. It is applied: currency must be ETB, amount within 0.01 ETB of the checkout amount, payer phone check (below), the order's buyer and total unchanged since the checkout, and the same payment attempt (`paymentSubmittedAt`). Then the order is funded with a write that only succeeds while it is still `payment_submitted`, recording `telebirrMerchOrderId`, `telebirrPaymentOrderId`, `telebirrTransId` and `paymentVerifiedAt`. Funding side effects run, the audit row `payment_verified` is written once, and the checkout slot is closed as paid.
  5. A payment that cannot be applied (order missing, already paid by another payment, not `payment_submitted`, amount, currency, payer, order changed, stale checkout) is recorded as unapplied with an escrow audit row (`order_payment_unmatched` or `order_payment_duplicate`) and an alarm token. Handling it is chapter 07.
  6. A redelivery of the payment that already funded the order repairs any missing side effect while the order is still live.
  7. `Failed`/`Failure` is recorded (`order_payment_failed`); the checkout stays open until its window ends because the buyer can retry in Telebirr. Other statuses are recorded as ignored.
- Legacy `/escrow/initiate` payments: only fresh notifications; `Completed` moves `initiated` to `escrowed` (amount must match within 0.01 ETB); `Failed`, `Failure` or `Expired` moves it to `cancelled`. A replay key is stored after the change commits.

Payer check: when Telebirr sends the payer's phone and it differs from the buyer's registered phone, an audit row `webhook_payer_mismatch` and a fraud signal are written. Without `TELEBIRR_REQUIRE_PAYER_MATCH` the payment is still applied; with it the payment is refused (and a missing payer phone is refused too).

Deliberate 500 answers: once a notification is verified, the webhook answers 500 (no detail) whenever it could not durably record or apply it for a reason a retry can fix (database errors, too little run time left, a race). Telebirr then sends it again. Everything else answers 200 `{"code":"0","msg":"success"}`.

Inbox replay: an EventBridge rule invokes the webhook Lambda every 5 minutes (action `webhook_inbox_replay`). It replays pending inbox rows, oldest first, at most 100 per run. Attempts: up to 8 per row; first replay 2 minutes after receipt; then waits of 5, 10, 20, 40, then 60 minutes. A row that uses all attempts is marked exhausted and alarmed.

Sources: server/src/Functions/TelebirrWebhookFunction.cs, server/src/Data/IWebhookInboxRepository.cs (WebhookInbox constants), infra/lib/stacks/api-stack.ts (TelebirrInboxReplay rule).

### 4.4 When the notification never arrives

| Job | Schedule | What it does |
|---|---|---|
| `order_payment_reconcile` (escrow cron) | every 15 minutes, live only | Asks Telebirr queryOrder about (a) `payment_submitted` orders from 1 hour before their payment deadline whose checkouts are closed, and (b) stuck checkouts (outcome unknown, older than 3 minutes, asked at most every 30 minutes). A paid checkout is put into the webhook inbox as if the notification had come, so the inbox replay funds the order. Closed or failed frees the buyer to open a new checkout. At most 40 queries per run and 10 checkouts per order. Unresolved answers log `ORDER_PAYMENT_QUERY_UNRESOLVED` (paged); it gives up 24 hours past the deadline. |
| Order cron payment failure (T2) | hourly (`auto_cancel_expired`) | Moves `payment_submitted` orders to `payment_failed` 24 hours after `paymentSubmittedAt`, but never while a verified payment waits in the inbox or a payment hold is set, and, on a live deployment, only after the queryOrder reconciliation has settled the attempt. Logs an overdue line if it waits more than 2 hours past the deadline. |
| `reconciliation` (escrow cron) | every 6 hours | Legacy `initiated` escrows older than 30 minutes: with no Telebirr reference and older than 150 minutes they are cancelled (`reconcile_cancel`); with a reference the gateway status is checked. |

Sources: server/src/Services/OrderPaymentReconciler.cs, server/src/Functions/OrderCronFunction.cs (FailStalePaymentsAsync, PaymentQuerySettledAsync), server/src/Functions/EscrowCronFunction.cs (HandleReconciliationAsync, `ReconciliationStaleMinutes`, `NoRefCancelGraceMinutes`), infra/lib/stacks/api-stack.ts.

## 5. Escrow statuses

### 5.1 Status list

| Status | Meaning |
|---|---|
| `initiated` | Legacy delivery escrow waiting for the buyer's Telebirr payment |
| `escrowed` | Money held. Every normal order escrow starts here |
| `held` | Held for fraud review (chapter 09). Only an admin can release or refund it |
| `disputed` | Frozen by a dispute (chapter 07) |
| `dispute_resolved` | A verdict is recorded and waits for the hourly sweep to settle it (chapter 07) |
| `released` | The farmer leg is paid or queued; a trucker leg may still be owed |
| `completed` | Every leg paid; terminal |
| `refunded` | The buyer got the money back (chapter 07); terminal |
| `cancelled` | A legacy hold that failed or was never paid; terminal |

There is no stored `expired` status. An escrow "expires" when its `expiresAt` passes; a refund is scheduled by setting `expiresAt` to now with a `refundReason`, and the hourly sweep refunds it (chapter 07).

Older apps (before app build 2, or without the build header) are shown `held` as `escrowed` and `dispute_resolved` as `disputed` on the escrow routes.

### 5.2 Transitions on the normal path

| From | To | Trigger |
|---|---|---|
| (new) | `escrowed` | Order funded (mock auto-fund or verified Telebirr payment) |
| (new) | `initiated` | `POST /escrow/initiate` (legacy) |
| `initiated` | `escrowed` | Mock hold success, or verified webhook `Completed` |
| `initiated` | `cancelled` | Hold failed, webhook `Failed`/`Failure`/`Expired`, or 6 hourly reconciliation (no reference after 150 minutes) |
| `escrowed` | `escrowed` (stamped) | Delivery confirmed: `deliveryConfirmedAt`, `disputeWindowEndsAt`, `releaseNotBefore` |
| `escrowed` | `released` | Release (hourly auto-release or admin release) |
| `released` | `completed` | Every leg paid (same release, the hourly trucker retry, or the crash recovery) |
| `escrowed` | `held` | Settlement risk gate with `FRAUD_HOLD_ENABLED` on (chapter 09) |
| `escrowed` | `disputed`, `refunded` | Chapter 07 |

Sources: server/src/Services/EscrowService.cs (ActiveEscrowStatuses, InitiateAsync, ReleaseCoreAsync, SettlementRefusal), server/src/Helpers/EscrowStatusCompat.cs, server/src/Functions/TelebirrWebhookFunction.cs, server/src/Functions/EscrowCronFunction.cs.

## 6. Release: how the farmer and the trucker get paid

### 6.1 Delivery confirmation starts the clock

When the delivery is confirmed (the buyer confirms, or the system confirms in cases described in the delivery chapter), the server stamps the escrow:

- `deliveryConfirmedAt` = the confirmation time
- `disputeWindowEndsAt` = confirmation + 48 hours (hard-coded)
- `releaseNotBefore` = the later of `disputeWindowEndsAt` and confirmation + payout delay (section 6.3)

Only an `escrowed` escrow is stamped. If the stamp fails, the delivery stays confirmed, the alarm token for a missing stamp is logged, and the hourly order-money sweep stamps it later. The farmer and trucker get the notification `delivered_payout_pending`: "Delivered, payment coming. The order of {qty} {crop} was delivered. Your payment is sent after the buyer's 48 hour check."

The order escrow is linked to its delivery when the delivery is created. If that link write failed (`ORDER_ESCROW_LINK_FAILED`), the escrow names no delivery, or still names an earlier delivery of the order that was cancelled. Such an escrow is checked through the order's active delivery (read strongly consistent, it must name the same order): when that delivery is confirmed, the escrow is stamped as above and is never refunded. The same check runs in the refund sweep, the stuck-order queue review and the order-money sweep. The stamp does not fix the link, so the hourly auto-release then blocks the escrow (trade block `no_delivery`, or `delivery_cancelled` for the earlier delivery) with an `ESCROW_SETTLEMENT_BLOCKED` alarm. Check that the active delivery is `delivered`, then release the escrow with an admin release (`POST /escrow/release`, admin group; the console has no button for it, section 11.7).

Sources: server/src/Functions/SyncFunction.cs (StampEscrowDeliveryConfirmedAsync, FindUnlinkedOrderEscrowAsync), server/src/Functions/EscrowCronFunction.cs (StampThroughActiveDeliveryAsync), server/src/Helpers/PushText.cs.

### 6.2 The hourly auto-release

Every hour the escrow cron releases each `escrowed` escrow that is not under a settlement lock and has:

1. a delivery confirmation and a dispute window end that has passed,
2. a `releaseNotBefore` that has passed (escrows without one release after the window),
3. a delivery that is really delivered and an order that agrees (`accepted`, `pickup_confirmed`, `in_transit`, `delivered` or `disbursing`); an idle, disputed or unknown order status blocks it,
4. a pass from the settlement risk gate (section 6.4).

Then it calls the release with trigger `delivery_confirmed` and idempotency key `system:{escrowId}:auto_release:{yyyyMMddHH}`. The Telebirr reference for the farmer is always `release:{escrowId}` and for the trucker `release:{escrowId}:trucker`, so a re-run never pays twice.

What the release does:

1. Checks the farmer payout identity: profile exists, phone verified, and Fayda-verified when the whole escrow amount is above 10,000 ETB (`ESCROW_029` otherwise). Then the payee risk check (suspended or CRITICAL blocks it quietly).
2. Checks the trucker the same way, but on the trucker leg amount alone. A blocked trucker does not stop the farmer's payment: the trucker leg stays pending and is retried every hour.
3. Takes the settlement lock (one settlement per escrow at a time).
4. Pays the farmer (`farmerPayout`), then the trucker (`truckerPayout`).
5. Moves the escrow to `released`, then `completed` when the trucker leg is paid or there is none. The order follows: `delivered` to `disbursing` when the release is committed, `disbursing` to `settled` when the escrow is `completed` with nothing owed.

Gateway outcomes:

| Gateway answer | Result |
|---|---|
| Mock success | Paid at once, `completed` |
| `PAYOUT_NOT_SUPPORTED` (every live Telebirr payout) | The settlement goes to the manual payout queue, 202 `ESCROW_034`; the order is `disbursing` (chapter 07) |
| Unknown outcome (timeout, network) | Manual payout queue with reason `GATEWAY_OUTCOME_UNKNOWN`; never retried blind |
| Definite refusal | Lock released, 502 `ESCROW_013`, retried next hour |

Payees get `payout_sent` ("Payment sent. Your payment of {amount} has been sent to you. Thank you."), `payout_processing` when an admin pays by hand ("Our team is sending your payment of {amount} by hand. It can take a few days."), or `payout_blocked` ("Payment on hold. Your payment of {amount} is waiting." plus a hint: verify your Fayda ID, verify your phone number, or complete your profile). A risk block never sends `payout_blocked`, so a party is never told about a fraud flag.

After a successful auto-release of a clean trade, each party gets the `CLEAN_DELIVERY` credit (section 2.7).

Sources: server/src/Functions/EscrowCronFunction.cs (AutoReleaseAsync, ProgressingOrderStatuses, IdleOrderStatuses), server/src/Services/EscrowService.cs (ReleaseCoreAsync, ResolvePayoutAsync, CheckPayoutEligibility, PayoutBlockReason, ReleaseTransactionRef), server/src/Services/OrderMoneyMirror.cs, server/src/Helpers/PushText.cs.

### 6.3 Payout delay policy

At delivery confirmation each payee (the farmer, and the trucker when the escrow has a trucker leg) is classed. The escrow waits for the slower payee.

| Class | Rule | Delay after confirmation (default) | Env variable |
|---|---|---|---|
| Trusted | risk score 0, account at least 30 days old, at least 3 completed escrows | 24 hours | `PAYOUT_DELAY_TRUSTED_HOURS` |
| New | young account, short history, or a risk score above 0 but below HIGH | 72 hours | `PAYOUT_DELAY_NEW_HOURS` |
| Flagged | risk tier HIGH or CRITICAL | 72 hours | `PAYOUT_DELAY_FLAGGED_HOURS` |
| Unscored | no computed score, or the payee's row could not be read | the longest of the three | |

- `releaseNotBefore = max(disputeWindowEndsAt, deliveryConfirmedAt + delay)`. The delay never shortens the 48 hour window, so a trusted payee is paid after 48 hours and a new or flagged payee after 72 hours.
- Account age threshold: `PAYOUT_TRUSTED_MIN_ACCOUNT_DAYS` (default 30, range 0 to 365). Completed escrows threshold: `PAYOUT_TRUSTED_MIN_COMPLETED` (default 3, range 0 to 50; at most 50 completed escrows are read).
- Each delay must be 0 to 168 hours; a value outside that range keeps its own default. Trusted, new and flagged must not decrease in that order (equal values are allowed); if they do, all three fall back to the defaults.
- None of these variables is set in infra, so the defaults apply in every environment.
- With `reputationPenalties` on (off everywhere), a restricted payee waits as Flagged and a `low` reputation tier waits as New.
- The farmer and the trucker can see their own `releaseNotBefore` on their escrow and history rows. The buyer never sees it (it would hint at the other party's risk).

Sources: server/src/Services/PayoutDelayPolicy.cs (PayoutDelaySettings, DecideAsync, ClassifyAsync), server/src/Services/EscrowService.cs (ForReader, MapToEscrowSummaryDto).

### 6.4 Risk gates before money moves

- Settlement risk gate (every escrow cron settlement sweep): looks at the buyer, the farmer and the trucker. Hold reasons in order: `fraud_confirmed`, `account_suspended`, `risk_critical`. With `FRAUD_HOLD_ENABLED` on (dev only) the escrow moves to `held`; off (staging, prod) the sweep skips it and logs `RISK_SETTLEMENT_SKIPPED`. If a user row or score cannot be read, the escrow is skipped for that run.
- Payout risk gate: every automatic payout (trucker retry, ledger sweep, held-back transport leg) asks again just before paying. A suspended or CRITICAL payee is not paid; nothing is stored or audited; the next run asks again. An admin's own settlement is not asked.

Details and admin actions: chapter 09.

Sources: server/src/Services/SettlementRiskGate.cs, server/src/Services/EscrowService.PayoutRiskGate.cs, infra/lib/config/environments.ts (`fraudHoldEnabled`).

### 6.5 Hold cap and expiry while the trade is moving

An order escrow's `expiresAt` is 7 days after funding. When it passes:

- If the order is still progressing (`accepted`, `pickup_confirmed`, `in_transit`, `delivered`, `disbursing`), the expiry is pushed (48 hours at a time, or straight to the cap) but never beyond 21 days after funding. At 21 days the escrow enters the admin stuck-order queue.
- If the order is `funded`, `awaiting_transport`, `rejected` or `cancelled`, the escrow is refunded (chapter 07).

Sources: server/src/Functions/EscrowCronFunction.cs (AutoRefundAsync, `OrderEscrowExpiryExtensionHours = 48`, `HoldCap = 21 days`, RefundableOrderStatuses).

## 7. The escrow ledger

Behind `ESCROW_LEDGER_ENABLED` (on in dev, off in staging and prod), a new order escrow is born on the ledger (`settlementModel: ledger`). Instead of one lock for the whole escrow, each money movement is a row in the `{prefix}-escrow-ledger` table, written before the gateway is called.

Legs on the escrow (`legStatus`): `crop`, `transport`, `commission`. Each starts `held` when it has money and becomes `released`, `refunded` or (commission only) `kept`.

| Row ref | Kind | Pays |
|---|---|---|
| `release#farmer` | release | farmer, crop leg; its completion moves the escrow to `released` |
| `release#trucker#{truckerId}` | release | trucker, transport leg |
| `refund#all` | refund | buyer, all held legs (chapter 07), less the cancel fee when the buyer cancelled with one |
| `cancelfee#farmer`, `cancelfee#trucker` | cancelfee | farmer, trucker: their part of the buyer's cancel fee (chapter 04, section 10.1) |
| `verdict#farmer`, `verdict#trucker`, `verdict#buyer` | verdict | split verdict (chapter 07) |
| `refund#duplicate#...` | refund | buyer, a duplicate payment (chapter 07) |

Row statuses: `pending`, `sent`, `done`, `failed`, `manual`. A row may call the gateway at most 3 times before going to `manual`. A row that may have reached the gateway waits 15 minutes before it is checked. A row open longer than 24 hours logs `LEDGER_ROW_OVERDUE`. The gateway reference of a row is `WCL` + 27 hex characters of a SHA-256, fixed when the row is written.

Release on the ledger: the farmer and the trucker are each checked. A blocked farmer keeps the crop leg held while a verified trucker is paid; a blocked trucker keeps the transport leg held while the farmer is paid. When the farmer is paid the commission leg becomes `kept`.

Invariant checked on every write: `farmerPayout + truckerPayout + commission + refundedTotal = amount`.

The ledger sweep runs every 15 minutes. Its repair work is described in chapter 07.

Sources: server/src/Data/EscrowLedgerFields.cs, server/src/Services/EscrowLedgerBook.cs, server/src/Services/EscrowService.LedgerSettle.cs, infra/lib/config/environments.ts (`escrowLedgerEnabled`).

## 8. Scheduled jobs

| Job (action) | Lambda | Schedule | What it does |
|---|---|---|---|
| `auto_release_and_refund` | escrow cron | every 1 hour | In this order: report overdue manual payouts; report the admin stuck-order queue; park stale settlement locks; recover pending clean-delivery credits; auto-release (section 6.2); auto-refund expired escrows (chapter 07); settle resolved disputes (chapter 07); complete released escrows whose final write was lost; retry pending trucker legs; retry ledger transport legs held back by the identity gate; move orders to follow their money (`disbursing`, `settled`) and repair missing delivery stamps |
| `ledger_sweep` | escrow cron | every 15 minutes | Calls, checks or retries open ledger rows (chapter 07) |
| `reconciliation` | escrow cron | every 6 hours | Legacy `initiated` escrows (section 4.4) |
| `order_payment_reconcile` | escrow cron | every 15 minutes, live only | Telebirr queryOrder reconciliation (section 4.4) |
| `park_legacy_trucker_legs` | escrow cron | no schedule (run at server deploy) | Queues trucker legs of escrows completed before ESC-04 |
| `backfill_payout_references` | escrow cron | no schedule (run by hand once) | Writes reference items for old manual payouts and old refunds of unapplied payments |
| `webhook_inbox_replay` | Telebirr webhook | every 5 minutes, live only | Replays pending inbox rows (section 4.3) |
| `auto_cancel_expired` | order cron | every 1 hour | Cancels unpaid orders (T1) and fails stale payments (T2) |

The escrow cron Lambda has a 5 minute timeout and a reserved concurrency of 2. The escrow Lambda has a 30 second timeout and reserved concurrency 15.

Sources: server/src/Functions/EscrowCronFunction.cs (class summary, HandleAutoReleaseAndRefundAsync), infra/lib/stacks/api-stack.ts (EscrowCronHourly, EscrowCronLedger, EscrowCronReconciliation, EscrowCronPaymentReconcile, TelebirrInboxReplay, OrderCronHourly).

## 9. Limits

| Limit | Value | Applies to | Where |
|---|---|---|---|
| Minimum payment | 100 ETB | live checkout, legacy initiate | EscrowService `MinAmount`, SyncFunction `LiveMinPaymentEtb` |
| Maximum payment | 500,000 ETB | live checkout, legacy initiate | `MaxAmount`, `LiveMaxPaymentEtb` |
| Amount precision | 2 decimals | all | RoundEtb, RoundMoney |
| Payment starts per buyer | 5 per clock hour | order checkout (only starts that reach Telebirr count), legacy initiate | FraudDetectionService `MaxPaymentsPerHour` |
| Fayda verification of buyer and farmer | above 10,000 ETB order total | payment | KycPolicy `FaydaThresholdEtb` |
| Fayda verification of a payee | farmer: escrow amount above 10,000 ETB; trucker: transport leg above 10,000 ETB | payout | EscrowService `FaydaThreshold` |
| Step-up window | 300 seconds (`STEP_UP_MAX_AGE_SECONDS`) | payment | StepUpPolicy |
| Admin commission range | 0 % to 20 % | commission change | OrderCommissionChange `MaxRate` |
| History page size | 1 to 50, default 20 | `GET /escrow/history` | EscrowFunction |

There is no daily payment limit in the code. With mock payments the 100 and 500,000 ETB limits are not checked for order funding.

## 10. What each role sees

### 10.1 Role differences at a glance

| | Buyer | Farmer | Trucker |
|---|---|---|---|
| Pays | Yes, the whole order total | No | No |
| Payment buttons ("Pay Now", "Pay again", "Continue payment") | Yes | Never | Never |
| Sees the commission on order screens | Yes ("Platform Commission · 5%") | No | No |
| Amount shown on order screens | Crop cost, transport cost, commission, total | "You receive": the crop cost | "Your transport pay": the transport cost |
| Sees the expected payout date | No | Yes ("Payout expected on {date}") | Yes |
| Payment history rows show | the full amount paid | own farmer payout | own trucker payout |
| Escrow detail ("Payment Status") screen | full split | full split (see note) | full split (see note) |

Note: the order screens hide the commission and the other party's amount from the farmer and the trucker, but the escrow "Payment Status" screen (opened from a payment history row) shows "Platform Commission", "Farmer Receives" and "Trucker Receives" to every party of the escrow.

The farmer never sees a gross and net amount: the commission is added on top for the buyer, so the farmer's amount is simply the crop cost.

### 10.2 Before and while the buyer pays

- Place order and listing detail show "Price Breakdown": "Crop Cost", "Transport Cost" (only with a trip), "Platform Commission · 5%" (the order's rate), "Total". The app computes the preview with a default rate of 0.05 on the crop cost only; the server's numbers are what count. The place order page also says "Your money is held safely. The farmer is asked first, then the trucker."
- After placing the order the buyer lands on the payment page. The amount card says "{amount} ETB" and "held in escrow until you confirm delivery".
- A card "Confirm it's you" says "Payments over 10,000 ETB need Fayda. Smaller ones ask for your password." The app asks for nothing up front: it prompts only when the server answers `AUTH_040` (password dialog, "For your safety, confirm it's you before this payment."), `AUTH_041` (Fayda dialog, "Confirm it's you with Fayda to continue with this payment. You may also be asked for your password.") or `ORDER_KYC_REQUIRED` ("Verification needed"), then sends the same payment again.
- Live builds (`TELEBIRR_LIVE` dart-define, forced on for prod builds): title "Telebirr payment", button "Pay with Telebirr" (disabled with an explanation when the total is outside 100 to 500,000 ETB) and "Pay Later". After the payment is submitted, the checkout screen opens Telebirr's page in the Telebirr app or the browser (not inside the app; no USSD). Android opens it automatically once.
- Demo builds: title "Payment Instructions", the notice "Demo mode: payments are simulated. No real transfer is made.", method "Telebirr" (CBE is hidden as shipped), button "Submit Payment", then "Payment submitted successfully!".
- While waiting on a live payment the app shows "Waiting for your Telebirr payment to be confirmed…", "You need to approve the payment in Telebirr. Then the money is held in escrow until you confirm delivery.", "You can finish this payment in Telebirr until {time}." and a button "Open Telebirr payment". It re-reads the order after 5, 5, 10, 10, 15 and 20 seconds, then every 30 seconds, for up to 10 minutes after the last trigger (opening the app again, returning from Telebirr, network back, or a tap). After that: "We have not received the payment yet. If you paid, tap Check payment status."
- Paid: "Payment confirmed. Funds are held safely." Payment page closed: "This Telebirr payment page has closed. Start a new one to pay." Order failed: "Payment did not go through. No money was taken from your Telebirr account, and your order is still saved." with "Try payment again". Out of time (`ESCROW_030`): "The time to pay for this order has run out. The order will be marked as failed, then you can pay again."
- Offline: "No internet connection. Payment needs a connection. Your order is saved on this phone." Paying always needs a connection.

### 10.3 Status wording in the app

Escrow statuses (same words for all roles):

| Status | Label | Description |
|---|---|---|
| `initiated` | "Payment Pending" | "Waiting for Telebirr confirmation" |
| `escrowed` | "Funds Held Safely" | "Funds held safely until delivery" |
| `escrowed` with a refund scheduled | "Refund Pending" | "Order cancelled. Funds are being returned to the buyer" |
| `held` | "Under Review" | "Payment paused while the platform reviews it. The money stays safe." |
| `released` | "Funds Released" | "Funds sent to farmer" |
| `completed` | "Payment Complete" | "Transaction settled" |
| `disputed` (and `dispute_resolved`) | "Under Dispute" | "Under review by platform" |
| `refunded` | "Refunded" | "Funds returned to buyer" |
| `cancelled` | "Cancelled" | "Payment was cancelled" |
| anything else | "Status Unknown" | "Update the app to see the latest status of this payment." |

Order money statuses: "Created", "Pending Payment" ("Orders left unpaid are cancelled automatically after 24 hours."), "Payment Submitted" ("The money is not yet confirmed in escrow."), "Funded" ("The payment is confirmed and held safely in escrow."), "Delivered", "Disbursing" ("The money is leaving escrow: the farmer, and the trucker if there is one, are being paid."), "Settled" ("Everyone has been paid"), "Payment Failed" ("The buyer can try paying again.").

### 10.4 Payment history ("My Payments")

- All three roles. Opened from the account sheet, Home, or Profile, "Money", "Escrow History". It calls `GET /escrow/history` with the user's role.
- Server side: the list holds only escrows where the caller is that party (buyer, farmer, or trucker), 20 per page by default (1 to 50), optional `status`, `fromDate`, `toDate`, `nextToken`. The counterparty name is the farmer for a buyer and the buyer for a farmer or trucker.
- The app reads one page of 20 and has no "load more". Filters: All, Funds Held Safely, Funds Released, Payment Complete, Under Dispute, Refunded. A summary card adds "Held in escrow" and "Funds Released" from the user's own amounts.
- Tapping a row opens the "Payment Status" screen (amount, split, dates, Telebirr reference shortened to 20 characters, timeline).
- There is no receipt, PDF or share function.

### 10.5 Notifications about money

| Event | To | Text |
|---|---|---|
| `payment_confirmed` | buyer | "Payment received. Your payment of {amount} for {qty} {crop} is held safely. We will tell you when the farmer answers." |
| `payment_failed` | buyer | "Payment failed. Your payment of {amount} did not go through. Please try again in the app." |
| `order_commission_changed` | buyer | "Order total changed" (section 2.4) |
| `delivered_payout_pending` | farmer, trucker | "Delivered, payment coming" (section 6.1) |
| `payout_sent` | payee | "Payment sent" |
| `payout_blocked` | payee | "Payment on hold" with what to fix |
| `payout_processing` | payee | "Payment being processed" (paid by hand) |

Sources: mobile/lib/features/escrow_payment/presentation/screens/escrow_status_screen.dart, payment_history_screen.dart, mobile/lib/features/order/presentation/screens/payment_instructions_screen.dart, order_checkout_screen.dart, order_detail_screen.dart, mobile/lib/features/order/presentation/bloc/order_checkout_bloc.dart, mobile/lib/features/escrow_payment/presentation/widgets/escrow_status_badge.dart, mobile/lib/core/models/order_pricing.dart, mobile/lib/shared/l10n/app_en.arb, server/src/Services/EscrowService.cs (GetHistoryAsync, MapToEscrowSummaryDto), server/src/Helpers/PushText.cs.

## 11. What the admin sees

Every signed-in admin (Cognito group `admin`) sees every page; there is no per-page permission. Money actions are checked again on the server. Pages do not refresh on a timer, except Manual Payouts (every 30 seconds); data stays fresh for 30 seconds. A page that fails to load shows "No data available", not an error.

### 11.1 Escrows (sidebar "Escrows", route `/escrows`)

- Columns: "Escrow ID", "Buyer", "Seller" (the farmer), "Amount", "Status", "Created".
- Shows at most 20 escrows from an unordered scan. There is no paging, sort or status filter. The "Search" box sends `search` to `GET /admin/escrows`, but the server ignores it, so searching changes nothing. To find a specific escrow, open its order from Transactions instead.
- Status chips: "Initiated", "Escrowed", "Under review" (`held`, orange), "Released" (green), "Disputed" (red), "Resolved" (`dispute_resolved`, green), "Refunded" (orange). Known display fault: `completed` and `cancelled` escrows show the raw text `escrows.completed` or `escrows.cancelled`.

### 11.2 Escrow Detail (`/escrows/{id}`)

Card fields: "Escrow ID", "Buyer", "Seller", "Amount", "Farmer payout", "Commission", the transport leg rows (below), "Recorded split" (verdicts only), "Status", "Created", and, when the sweep could not settle it, "Sweep block" with a code such as `release:payout:phone_unverified` and "since {time}".

The status chip here uses other words than the list: "Initiated", "Held in escrow" (`escrowed`), "Released", "Completed", "Disputed", "Dispute resolved", "Refunded", "Cancelled", "Under review" (`held`).

Not shown on this page: the commission rate, the Telebirr references, the expected payout time and the hold reason. Use Transaction Detail for the first three and Fraud Review (chapter 09) for the hold reason.

Transport leg rows: "Trucker", "Trucker payout", and a "Transport leg" chip:

| Chip | Meaning |
|---|---|
| "Held" | Money still in escrow |
| "Paid" | Trucker paid |
| "Owed, retried every hour" | The trucker leg is pending; the hourly run retries it |
| "Owed, trucker cannot be paid yet" | Blocked: "The order names no trucker", "The trucker's profile is missing", "The trucker's phone is not verified", "The trucker must verify with Fayda", or "The delivery names another trucker" |
| "Waiting in Manual Payouts" | The gateway could not pay; an admin pays it (chapter 07) |
| "Decided for the trucker (see the ledger)" | Ledger escrow, see the Ledger card |
| "Refunded to the buyer" | Refunded (chapter 07) |

Ledger card (ledger escrows only, read only): leg tiles "Crop", "Transport", "Commission" with "Held", "Released", "Refunded" or "Kept"; totals "Decided for farmer and trucker" and "Decided for the buyer"; one table row per money movement with "Leg", "Kind", "Payee", "Amount", "Status" ("Pending", "Sent to gateway", "Done", "Failed, will retry", "In Manual Payouts"), "Reference", "Times". Manual reasons: "Gateway has no payout API", "Gateway returned no reference", "Gateway outcome unknown", "Gateway refused 3 times", "Payee is not verified".

Audit Trail card: one entry per escrow audit row (action, time, from and to status).

### 11.3 Transactions (sidebar "Transactions", route `/transactions`)

- One row per order: "Order ID", "Buyer", "Seller", "Trucker", "Crop", "Amount" (the order total), "Stage", "Status", "Started".
- Search "Search by order, buyer, or seller" matches order id, buyer name or farmer name (exact case). Newest first, first 50 results, no paging.
- Stages: "Awaiting payment" (`created`, `pending_payment`), "In progress" (`payment_submitted` to `in_transit`), "Delivered", "Paying out" (`disbursing`), "Completed" (`settled`), "Cancelled", "Dispute resolved", "Needs attention" (`payment_failed`, `disputed`).
- Order status labels on the money path: "Created", "Pending payment", "Payment submitted", "Payment failed", "Paid" (`funded`), "Disbursing", "Settled".

### 11.4 Transaction Detail (`/transactions/{orderId}`)

The best page for money questions about one order.

"Payment & Escrow" card when an escrow exists: "Escrow status", "Amount", "Commission", "Farmer payout", "Trucker payout", transport leg rows, "Payment method", "CBE reference", "Telebirr reference", "Expected payout" (the escrow's `releaseNotBefore`, or the dispute window end once the delivery is confirmed), "Escrow released", "Refunded", "Completed". Then the Ledger card.

When there is no escrow yet: "Payment method", "CBE reference", "Commission rate" (for example "5%"), "Commission", "Order total", "No payment or escrow yet", and the "Change commission" button while the order is `created` or `pending_payment` (section 2.4). The form asks for "New commission rate (percent)" (0 to 20, at most 2 decimals), shows a preview "New commission {amount}, new order total {total}", asks "Why the commission changes" (10 to 500 characters), and confirms "Change the commission from {fromRate} to {toRate}? The order total goes from {fromTotal} to {toTotal}." Success: "The commission is now {rate} and the order total {total}. The buyer is told."

"Parties" card: names and phones, pickup deadline, the admin queue chip (for example "Held 21 days, an admin decides"), the farmer's and trucker's answers.

"Timeline" card: the order, delivery and escrow audit events merged in time order, with the Telebirr reference where there is one. Look here for `payment_verified`, `order_checkout_opened`, `order_payment_unmatched`, `release`, `complete`.

### 11.5 Revenue (sidebar "Revenue", route `/revenue`)

Title "Revenue Analytics". Four numbers from `GET /admin/analytics/revenue`, with no time range and no chart:

| Label | How the server computes it |
|---|---|
| "Total Commission" | Sum of the `commission` field of every escrow row, whatever its status |
| "Total Volume" | Sum of the `amount` field of every escrow row, whatever its status |
| "Transactions" | Number of escrows in status `completed` |
| "Avg. Commission" | Total Commission divided by the number of `completed` escrows |

Read these numbers with care. The totals include escrows that were never paid out: `initiated`, `cancelled`, `refunded`, `disputed`, `held` and duplicate payments. A 1.x refunded escrow keeps its commission in the sum; a ledger escrow whose commission went back to the buyer adds 0. The average mixes all escrows (top) with completed ones (bottom). The `period` parameter is accepted but filters nothing. The Dashboard "Total Revenue" card shows the same sum.

To get the commission actually earned, add up the `commission` of `completed` escrows (and of ledger escrows whose commission leg is `kept`).

### 11.6 Analytics (sidebar "Analytics", route `/analytics`)

Title "Transaction Volume". "Total Transactions" (all escrow rows), "Completed" (`completed`), "Pending" (`escrowed`), "Total Volume" (sum of all escrow amounts, shown as a plain number without "Birr"), and a "Status Breakdown" bar chart with "Completed", "Pending", "Disputed", "Refunded". Escrows that are `initiated`, `released`, `dispute_resolved`, `held` or `cancelled` count in the total but have no bar.

### 11.7 What the admin console cannot do on the normal path

No button releases or pays a normal escrow: the hourly sweep does. An admin release or refund (`POST /escrow/release`, `POST /escrow/refund`, admin pool only) and manual payouts are covered in chapter 07.

Sources: admin/src/pages/EscrowsPage.tsx, admin/src/pages/EscrowDetailPage.tsx, admin/src/pages/TransactionsPage.tsx, admin/src/pages/TransactionDetailPage.tsx, admin/src/pages/RevenuePage.tsx, admin/src/pages/AnalyticsPage.tsx, admin/src/components/escrows/MoneyLegs.tsx, admin/src/components/transactions/ChangeCommission.tsx, admin/src/lib/transaction.ts, admin/src/lib/legs.ts, admin/src/i18n/en.json, server/src/Functions/AdminFunction.cs (HandleListEscrowsAsync, HandleRevenueAnalyticsAsync, ScanEscrowTotalsAsync, HandleTransactionAnalyticsAsync).

## 12. Error codes

Escrow route codes on the normal path. Dispute, refund and manual payout codes (`ESCROW_017` to `ESCROW_021`, `ESCROW_035` to `ESCROW_038`, `ESCROW_040`, `ESCROW_041`, `ESCROW_042`) are in chapter 07.

| Code | HTTP | Meaning | App message (English) |
|---|---|---|---|
| `ESCROW_001` | 400 | Invalid amount (outside 100 to 500,000 ETB, more than 2 decimals, missing), self-trade, split does not add up, or the body is not JSON | "Amount must be between ETB 100 and ETB 500,000." |
| `ESCROW_002` | 400 | `deliveryId` missing (initiate) | "Invalid delivery reference." |
| `ESCROW_003` | 400 / 409 | Idempotency key missing or wrong format; 409 when the same key is being processed | "Something went wrong. Please try again." |
| `ESCROW_004` | 400 | Currency is not ETB | generic |
| `ESCROW_005` | 401 | Not signed in | "Please log in to continue." |
| `ESCROW_006` | 403 | `buyerId` is not the caller | "You are not authorized for this action." |
| `ESCROW_007` | 403 | Fayda verification needed above 10,000 ETB (initiate) | "Fayda ID verification required for amounts above ETB 10,000." |
| `ESCROW_008` | 404 | Delivery not found | "Delivery not found." |
| `ESCROW_009` | 409 | An active escrow already exists for the delivery | "Payment already exists for this delivery." |
| `ESCROW_010` | 422 | Delivery not `pending` or `pickedUp` | "Delivery is not in a valid state for payment." |
| `ESCROW_011` | 429 | More than 5 payment starts this hour | "Too many requests. Please wait and try again." |
| `ESCROW_012` | 500 / 503 | Internal error, or a read needed for a check failed; nothing was held | generic |
| `ESCROW_013` | 502 | Telebirr error (a definite refusal, or no answer on checkout) | "Telebirr service error. Please try again." (checkout: "Telebirr could not start the payment. If you already paid, it will be confirmed here. Otherwise try again.") |
| `ESCROW_014` | 503 | Listed in the contract as "Telebirr unavailable"; no server code returns it today. The app shows it for any 503 on an escrow read | "Telebirr is currently unavailable. Please try later." |
| `ESCROW_015` | 403 | Release by someone who is not system or admin, or a `held` escrow from outside the admin group | |
| `ESCROW_016` | 404 | Escrow not found | "Payment not found" |
| `ESCROW_022` | 403 | Caller is not a party to the escrow (buyer, farmer, trucker) or an admin | "You are not authorized for this action." |
| `ESCROW_023` | 400 | Invalid history `limit` or page token | |
| `ESCROW_024` | 409 | The order's money is already held (no second payment) | "Payment for this order is already held in escrow." |
| `ESCROW_025` | 403 | Caller is not a buyer | "You are not authorized for this action." |
| `ESCROW_026` | 403 | Caller is not the buyer of this delivery or order | "You are not authorized for this action." |
| `ESCROW_027` | 400 | `farmerId` does not match the delivery | |
| `ESCROW_028` | 400 | `amount` is not the order total | "Amount must be between ETB 100 and ETB 500,000." (the app reuses the amount message) |
| `ESCROW_029` | 403 / 422 | Payout blocked: payee profile missing, phone not verified, or Fayda needed (farmer: escrow amount above 10,000 ETB; trucker: transport leg above 10,000 ETB) | admin: "The payee is not verified. The payout stays blocked until they verify." |
| `ESCROW_030` | 409 / 422 | Order not waiting for payment, payment time run out, or cannot be paid online (no farmer, self-trade, a deleted party) | "This order is no longer waiting for payment." / "The time to pay for this order has run out..." / "This order can't be paid online. Contact support." |
| `ESCROW_031` | 409 | Mock payments: there is no Telebirr checkout | "Payments are confirmed automatically here. Checking your order..." |
| `ESCROW_032` | 409 | A checkout is being opened, or one is still open with an unknown outcome | "A Telebirr payment for this order is being set up or was interrupted. If you already paid, it will be confirmed here. Otherwise try again later (it can take up to 2 hours)." |
| `ESCROW_033` | 400 / 404 | `orderId` missing, body not JSON, or order not found | "This order is not on the server yet. Try again once it has synced." |
| `ESCROW_034` | 202 | The settlement waits in the manual payout queue (not a failure) | admin: "This payout is waiting in the manual payout queue." |
| `ESCROW_039` | 422 | Live Telebirr: delivery escrow (`/escrow/initiate`) refused | "Online payment for a delivery is not available here. Pay this order from its order page instead." |
| `ESCROW_INVALID_TRANSITION` | 409 / 422 | The escrow is not in a state that allows this settlement | "This action is not allowed in the current payment state." |
| `ESCROW_VALIDATION` | 400 / 403 / 404 / 422 | A field is missing or does not match (buyer, farmer, order, delivery) | |

Codes from other places that block a payment:

| Code | Where | Meaning |
|---|---|---|
| `ORDER_KYC_REQUIRED` | sync, `payment_submitted` | Phone or Fayda verification missing; reason `buyer_phone`, `farmer_phone`, `buyer_fayda`, `farmer_fayda`, `unavailable` |
| `ORDER_PAYMENT_TOTAL_OUT_OF_RANGE` | sync, live only | Total outside 100 to 500,000 ETB |
| `ORDER_PAYMENT_METHOD_UNAVAILABLE` | sync, live only | Method other than `telebirr` |
| `AUTH_040` | sync and escrow | A fresh password login is needed |
| `AUTH_041` | sync and escrow | A fresh Fayda login is needed |
| `AUTH_025` | escrow | The account is suspended |
| `FRAUD_ACCOUNT_HELD` | sync and escrow | The buyer is at risk tier CRITICAL (chapter 09); app: "Your account is under review, so this action is paused. Contact support." |

Gateway error names you may see in audit metadata: `PAYOUT_NOT_SUPPORTED` (live Telebirr has no payout API), `TELEBIRR_TIMEOUT` and `TELEBIRR_NETWORK` (outcome unknown), `TELEBIRR_TOKEN` and `TELEBIRR_NO_TIME` (nothing sent), `TELEBIRR_PREORDER` (HTTP error on preOrder), `TELEBIRR_{code}` (Telebirr refused).

Sources: server/src/Functions/EscrowFunction.cs, server/src/Services/EscrowService.cs, server/src/Services/ITelebirrGateway.cs, server/src/Helpers/KycPolicy.cs, server/src/Helpers/StepUpPolicy.cs, mobile/lib/features/escrow_payment/presentation/escrow_error_l10n.dart, mobile/lib/features/order/presentation/order_checkout_l10n.dart, admin/src/i18n/en.json.

## 13. Flags and configuration per environment

### 13.1 Environment config (infra/lib/config/environments.ts)

| Flag | Env variable it sets | dev | staging | prod | Effect on money |
|---|---|---|---|---|---|
| `enableTelebirrLive` | turns off `TELEBIRR_MOCK`, adds secret, VPC, webhook | false (not set) | false | false | Live Telebirr vs mock (section 4.1) |
| `telebirrAllowedIps` | `TELEBIRR_ALLOWED_IPS` | not set | not set | not set | Webhook IP allow list (live only) |
| `telebirrNatEipAllocationId` | (NAT Elastic IP) | not set | not set | not set | Fixed outbound IP for Telebirr (live only) |
| `escrowLedgerEnabled` | `ESCROW_LEDGER_ENABLED` | true | false | false | New order escrows born on the ledger (section 7) |
| `fraudHoldEnabled` | `FRAUD_HOLD_ENABLED` | true | false | false | Risk gate holds (`held`) instead of skipping (chapter 09) |
| `buyerCancelFeeRate` | `BUYER_CANCEL_FEE_RATE` | 0.01 | not set | not set | The buyer's cancel fee on new orders (chapter 04, section 10.1) |
| `commitmentsEnabled` | `COMMITMENTS_ENABLED` | true | false | false | Farmer then trucker must accept a paid order; trip capacity reserved at funding |
| `reputationPenalties` | `REPUTATION_PENALTIES_ENABLED` | false | false | false | Reputation tier lengthens payout delays |
| `conductRewards` | `CONDUCT_REWARDS_ENABLED` | false | false | false | Banked conduct credit (no money effect) |

Deploy-time context switches: `-c enableTelebirrLive=true`, `-c telebirrNatEipAllocationId=...`, `-c telebirrRequirePayerMatch=true` (sets `TELEBIRR_REQUIRE_PAYER_MATCH=true` on the webhook).

`TELEBIRR_MOCK=true` is set on the sync Lambda when the environment is not prod and live is off, and on the escrow and escrow cron Lambdas when the environment is not prod and live is off. So today: dev and staging run mock payments; prod runs neither the mock nor a live gateway configuration.

### 13.2 SSM parameters and secrets

| Name | Default | Read by code | Notes |
|---|---|---|---|
| `/{prefix}/escrow/commission-rate` | `0.05` | yes, sync (15 minute cache) | The standard commission rate |
| `/{prefix}/escrow/dispute-window-hours` | `48` | no | The 48 hour window is hard-coded |
| `/{prefix}/escrow/timeout-days` | `7` | no | The 7 day escrow expiry is hard-coded |
| `/{prefix}/orders/unpaid-expiry-hours` | `24` | yes (T1) | 1 to 720 accepted |
| `/{prefix}/orders/payment-verification-hours` | `24` | yes (T2) | never below 22 h 10 min |
| `/{prefix}/telebirr/credentials` | placeholders | yes (live only) | JSON: `fabricAppId`, `appSecret`, `merchantAppId`, `merchantCode`, `shortCode`, `baseUrl`, `webUrl`, `merchantPrivateKeyPem`, `telebirrPublicKeyPem`, `returnUrl`, `signPadding`, `httpProxy`. Secrets Manager in prod, SSM in dev and staging. Filled by hand (`.ai/telebirr-testing.md`) |

### 13.3 Server environment variables with code defaults (not set by infra)

| Variable | Default | Effect |
|---|---|---|
| `STEP_UP_THRESHOLD_ETB` | 10000 | Step-up threshold for non-payment money actions (payments use the fixed 10,000 ETB Fayda split) |
| `STEP_UP_MAX_AGE_SECONDS` | 300 | How fresh a password or Fayda login must be |
| `PAYOUT_DELAY_TRUSTED_HOURS` | 24 | Trusted payee delay |
| `PAYOUT_DELAY_NEW_HOURS` | 72 | New payee delay |
| `PAYOUT_DELAY_FLAGGED_HOURS` | 72 | Flagged payee delay |
| `PAYOUT_TRUSTED_MIN_ACCOUNT_DAYS` | 30 | Account age for trusted |
| `PAYOUT_TRUSTED_MIN_COMPLETED` | 3 | Completed escrows for trusted |
| `TELEBIRR_HTTP_PROXY` | none | Outbound proxy for Telebirr calls |
| `TELEBIRR_LOCAL_CREDENTIALS_FILE` | none | Local simulator credentials (developer machines) |

### 13.4 App build switches (mobile)

| Switch | Effect |
|---|---|
| `TELEBIRR_LIVE` dart-define (forced on when `ENVIRONMENT` is prod or production) | Live payment screens and checkout; hides the demo "Pay for Delivery" button |
| CBE account string in the l10n files | CBE transfer is offered only when it holds 6 or more digits; as shipped it is a placeholder, so CBE is hidden |

Sources: infra/lib/config/environments.ts, infra/lib/stacks/api-stack.ts (syncTelebirrMock, CommissionRate, DisputeWindow, EscrowTimeout, orderTimings, enableTelebirrLive block), server/src/Helpers/StepUpPolicy.cs, server/src/Services/PayoutDelayPolicy.cs, server/src/Services/TelebirrGatewayFactory.cs, server/src/Services/TelebirrConfig.cs, mobile/lib/core/config/environment.dart, mobile/lib/features/order/presentation/screens/payment_instructions_screen.dart.

## 14. Admin FAQ and troubleshooting

**The buyer says they paid, but the order is not funded.**

1. Open Transactions, search the order, open Transaction Detail. Check the order status and the Timeline.
2. Status `payment_submitted` with no `payment_verified` in the Timeline: the payment has not been applied yet.
   - Mock environments (dev, staging): funding happens in the same request. If it failed, the order stays `payment_submitted` and the sync log has "Mock auto-fund failed" or "Mock auto-fund not applied". No money moved. The order cron fails it after 24 hours and the buyer can then pay again.
   - Live: Telebirr's notification may be late. The webhook inbox replays every 5 minutes for about 4 h 47 min, and the 15 minute queryOrder reconciliation asks Telebirr directly from 1 hour before the 24 hour deadline. The order is not failed while a verified payment waits.
3. Timeline shows `order_payment_unmatched` or `order_payment_duplicate`: Telebirr took the money but it could not be applied (the order changed, the amount differed, a second payment, the order was cancelled, and so on). This is an unapplied payment: chapter 07.
4. Status `payment_failed`: the payment was not verified within 24 hours (and, on live, queryOrder settled it as not paid). No money was taken according to Telebirr. The buyer can pay again ("Pay again").
5. The buyer sees "A Telebirr payment for this order is being set up or was interrupted" (`ESCROW_032`): an earlier checkout's outcome is unknown. It stays blocked until its window ends (up to 2 hours 10 minutes) unless the reconciliation frees it sooner.

**The buyer cannot pay.**

- "Verification needed" (`ORDER_KYC_REQUIRED`): check the buyer's and the farmer's phone verification and, for totals above 10,000 ETB, both Fayda verifications. A farmer-side reason can only be fixed by the farmer.
- Repeated "confirm it's you" prompts: the password or Fayda login must be within 5 minutes of the payment.
- "Too many requests" (`ESCROW_011`): more than 5 payment starts this hour.
- "Your account is under review" (`FRAUD_ACCOUNT_HELD`): chapter 09.
- Total outside 100 to 500,000 ETB on live: Telebirr cannot take it in one payment.

**The farmer says they were not paid.**

1. Open the order's Transaction Detail. Check "Escrow status" and "Expected payout".
2. `escrowed` and no delivery confirmation: the money waits for the buyer to confirm delivery.
3. `escrowed`, delivery confirmed, "Expected payout" in the future: the 48 hour dispute window or the payout delay is still running (section 6.3). The farmer's app shows the same date.
4. `escrowed`, expected payout passed: open Escrow Detail and look for "Sweep block". `release:payout:phone_unverified`, `release:payout:fayda_required` or `release:payout:profile_missing` mean the farmer must fix their profile (they got "Payment on hold" with the hint). A trade block means the order or delivery does not agree with a release. No block shown and nothing happening: the settlement risk gate may be skipping it (chapter 09).
5. `released` or `completed` with stage "Paying out": on live Telebirr every payout waits in Manual Payouts for an admin to pay it in the merchant portal (chapter 07). With the mock gateway "completed" means paid.
6. `held`: under fraud review (chapter 09). `disputed` or `dispute_resolved`: chapter 07.

**Why is the payout delayed?**

The earliest payout is 48 hours after delivery confirmation. A payee who is not trusted (account younger than 30 days, fewer than 3 completed escrows, any risk score above 0, or no readable score) waits 72 hours. The escrow waits for the slower of the farmer and the trucker. After that, the hourly run pays it on its next pass, so add up to 1 hour. On live Telebirr add the manual payout time.

**The farmer was paid but the trucker was not.**

The trucker leg is checked on its own. Escrow Detail shows the transport leg chip. "Owed, trucker cannot be paid yet" with a reason means the trucker must fix their profile, phone or Fayda (Fayda only for a transport leg above 10,000 ETB); the hourly retry then pays it. "Waiting in Manual Payouts" means an admin must pay it (chapter 07). The escrow stays `released` and the order `disbursing` until it is paid.

**Why did the buyer pay more than the crop price plus transport?**

The platform commission (5 % of the crop cost by default) is added on top. It is shown to the buyer as "Platform Commission · 5%" before ordering.

**Can I change the commission of an order?**

Yes, only before the buyer pays (`created` or `pending_payment`): Transaction Detail, "Change commission" (section 2.4). After payment the commission is fixed on the escrow.

**The commission rate change in SSM did not affect an order.**

The rate is copied onto the order at create. Existing orders keep their rate. New orders pick up a changed SSM value within 15 minutes.

**The Revenue page total looks too high.**

It sums the commission of every escrow ever created, including refunded, cancelled and unpaid ones (section 11.5). It is not a period figure.

**The order is `disbursing` for days.**

The release is committed but a leg is still owed or queued. Check the transport leg chip and Manual Payouts. The order becomes `settled` only when the escrow is `completed` with nothing owed.

**An escrow has been held for 21 days.**

The trade is still moving after 21 days, so it entered the admin stuck-order queue ("Held 21 days, an admin decides" in Transaction Detail). An admin decides to release or refund (chapter 07).

Sources: as cited in the sections above.
