# Disputes, refunds and manual payouts

What this chapter covers: how a buyer, farmer or trucker opens a dispute and what it freezes, how an admin decides it, how refunds reach the buyer, how the Manual Payouts and Unapplied Payments queues work, and how to read the escrow ledger, the audit trails and the money alarms.
The normal payment path (checkout, commission, Telebirr webhook, auto-release after delivery) is in chapter 06. This chapter starts where that path stops: a problem was reported, money must go back, or the gateway could not pay.

## 1. Before you start: which environment pays automatically

Every release and refund ends in a call to the Telebirr gateway. Whether that call can really move money depends on the environment.

| Environment | Gateway the escrow Lambdas use | What happens to a release or refund |
|---|---|---|
| dev | Mock gateway (`TELEBIRR_MOCK=true`) | The mock answers success, so payouts and refunds complete on their own. A reference containing `FAIL` or `TIMEOUT` is answered as a failure or a timeout (test hooks only). |
| staging | Mock gateway (`TELEBIRR_MOCK=true`) | Same as dev. |
| prod (as checked in, `enableTelebirrLive` off) | None: no `TELEBIRR_MOCK` and no Telebirr secret | The escrow and escrow-cron Lambdas cannot build a gateway and fail at start, so nothing is released or refunded until live Telebirr is deployed. |
| any environment deployed with `enableTelebirrLive` | Real Telebirr gateway (`TelebirrSandboxGateway`) | Telebirr payouts (B2B) are not integrated. Every release and every refund answers `PAYOUT_NOT_SUPPORTED`, makes no HTTP call, and waits in **Manual Payouts** for an admin to pay it in the Telebirr merchant portal. |

`TELEBIRR_MOCK` is set on the escrow and escrow-cron Lambdas unless the environment is prod or `enableTelebirrLive` is on. No environment sets `enableTelebirrLive` in `infra/lib/config/environments.ts`; it can be turned on per deploy with `-c enableTelebirrLive=true`.

Other flags that change this chapter:

| Flag (env var) | dev | staging | prod | Effect here |
|---|---|---|---|---|
| `escrowLedgerEnabled` (`ESCROW_LEDGER_ENABLED`) | true | false | false | New order escrows settle through the escrow ledger (one row per money movement). Enables the per-leg split verdict and the automatic refund of a duplicate payment. Escrows already on the ledger keep settling there when the flag goes off. |
| `fraudHoldEnabled` (`FRAUD_HOLD_ENABLED`) | true | false | false | A settlement sweep that finds a suspended party or a party at risk tier CRITICAL writes the escrow to `held` instead of paying. Off, the sweep only skips the escrow for that run. |
| `commitmentsEnabled` (`COMMITMENTS_ENABLED`) | true | false | false | Order deadlines own the order escrow. A cancel or verdict that cancels an order also gives back its trip booking. |
| `monitoringEnabled` | false | default (on) | default (on) | Dev has no CloudWatch alarms. Staging and prod have every alarm in section 10. |

Sources: `server/src/Functions/EscrowFunction.cs` (CreateTelebirrGateway), `server/src/Services/TelebirrSandboxGateway.cs` (ReleaseFundsAsync, RefundFundsAsync), `server/src/Services/MockTelebirrGateway.cs`, `infra/lib/stacks/api-stack.ts` (enableTelebirrLive, TELEBIRR_MOCK, escrowLedgerEnabled, fraudHoldEnabled, commitmentsEnabled), `infra/lib/config/environments.ts`, `infra/bin/wereda-connect.ts` (monitoringEnabled).

## 2. Disputes: opening one

### 2.1 Three ways a dispute starts

| Path | Who | Endpoint | Free text | Reason code stored on the escrow |
|---|---|---|---|---|
| Payment dispute | Buyer or farmer of the escrow | `POST /escrow/dispute` | `description`, optional, up to 1000 characters | One of the six reason codes below |
| Delivery dispute | Buyer, farmer or trucker of the delivery | `POST /sync`, delivery update to status `disputed` | `disputeReason`, required, 1 to 500 characters | Always `other`; the free text is kept as the description (cut to 1000 characters) |
| System dispute | The order cron (actor `system`) | none, scheduled | Fixed text starting with the reason code | `other`, description starts with `delivery_overdue:`, `silent_buyer:` or `dropoff_out_of_range:` |

The system disputes come from the delivery deadline rules (T8: no drop-off check-in by the deadline; T9: the buyer neither confirmed nor disputed after the trucker's drop-off check-in). They are described in the delivery chapter. An admin decides them exactly like any other dispute.

The trucker cannot use `POST /escrow/dispute`: the service accepts only the escrow's buyer or farmer (`403 ESCROW_019`). The trucker can dispute only through the delivery path.

Payment dispute reason codes (`ValidDisputeReasons`):

| Code | App label (English) |
|---|---|
| `damaged_goods` | Damaged goods |
| `wrong_quantity` | Wrong quantity |
| `wrong_crop` | Wrong crop type |
| `not_delivered` | Not delivered |
| `quality_mismatch` | Quality mismatch |
| `other` | Other |

Evidence on a payment dispute: up to 5 `evidenceRefs`, each 1 to 200 characters. The current app screen does not send any; it sends a reason and an optional description. When a dispute is recorded the server also stamps the handoff evidence it holds (who confirmed pickup and drop-off and how, from the delivery's audit rows) onto the escrow. That stamp is best effort and never blocks the dispute.

Sources: `server/src/Services/EscrowService.cs` (DisputeAsync, ValidDisputeReasons, MaxDisputeDescriptionLength, MaxEvidenceRefs, MaxEvidenceRefLength, TryBuildHandoffEvidenceAsync, FreezeForDeliveryDisputeAsync), `server/src/Functions/SyncFunction.cs` (delivery `disputed` case, FreezeBeforeDeliveryDisputeAsync, disputeReason 1-500 check), `server/src/Functions/OrderCronFunction.DropoffJudgement.cs` (OpenDropoffDisputeAsync, DisputeDescription).

### 2.2 When a dispute is accepted

`POST /escrow/dispute` runs these checks in order. The first one that fails is the answer.

| Step | Rule | Refusal |
|---|---|---|
| 0 | Account being deleted or suspended | refused (suspended: `403 AUTH_025`) |
| 1 | Body has `escrowId`, `disputedBy`, `reason`, `idempotencyKey` | `400 ESCROW_VALIDATION` (escrowId, disputedBy), `400 ESCROW_017` (reason), `400 ESCROW_003` (key) |
| 2 | Escrow amount at or above the step-up threshold needs a fresh sign-in | `403 AUTH_040` "Please sign in again to confirm this action." |
| 3 | Idempotency key has 4 parts separated by `:` and the last is a number | `400 ESCROW_003` |
| 4 | Escrow exists | `404 ESCROW_016` |
| 5 | `disputedBy` is the signed-in user and is the escrow's buyer or farmer | `403 ESCROW_019` |
| 6 | Escrow is not already `disputed` | `409 ESCROW_020` "A dispute already exists for this escrow." |
| 7 | Escrow status is `escrowed` | `422 ESCROW_INVALID_TRANSITION` (held: "This payment is under review, so it cannot be disputed now."; dispute_resolved: "The dispute on this payment is already decided, so it cannot be disputed again.") |
| 8 | No settlement waits in Manual Payouts | `409 ESCROW_038` "This payment is already being paid out by an admin, so it can no longer be disputed. Contact support." |
| 9 | No refund is scheduled (order cancelled or rejected, or admin refunding) | `409 ESCROW_INVALID_TRANSITION` "A refund to the buyer is scheduled for this escrow; it can no longer be disputed.", with `error.reason: refund_scheduled` |
| 10 | If the delivery is confirmed: within 48 hours of `deliveryConfirmedAt` | `400 ESCROW_018` "Dispute window has expired. Must be within 48 hours of delivery confirmation." |
| 11 | Reason is one of the six codes; description at most 1000; evidence refs at most 5 of at most 200 | `400 ESCROW_017` |
| 12 | If the delivery is not confirmed: the goods were picked up | `422 ESCROW_041` "A dispute can be opened only after the goods are picked up. Before pickup, cancel or reject the order instead." |
| 13 | Buyer reporting `not_delivered` while the goods are on the road (delivery `pickedUp` or `inTransit`) before the drop-off deadline (an admin's extension of the deadline moves this time too, chapter 04, section 15.6) | `422 ESCROW_INVALID_TRANSITION` "The goods are still on the way. You can report them as not delivered after `yyyy-MM-dd HH:mm` UTC. For any other problem, choose another reason.", with `error.reason: goods_on_the_way` |
| 14 | Write race lost (a settlement took the lock, the order was closed, the payout was queued) | `409 ESCROW_INVALID_TRANSITION` or the matching refusal above; never a 500 |

Steps 9 and 13 share their code with other refusals, so the error carries `reason`. The app keys its text on it; an app older than this field still finds these two by their wording, which therefore stays as it is.

"Picked up" in step 12 means the order is at `pickup_confirmed`, `in_transit`, `delivered`, `disputed`, `dispute_resolved`, `disbursing` or `settled`, or its active delivery is `pickedUp`, `inTransit`, `delivered` or `disputed`. An escrow with no order and no delivery that can be read is allowed. If the order or delivery cannot be read, the answer is `503 ESCROW_012` and nothing is written.

The drop-off deadline in step 13 is the order's stamped `dropoffDeadlineAt`, or else the delivery's `pickedUpAt` plus the `delivery-overdue-hours` timing (default 72 hours). The farmer and every other reason are not held back by step 13.

The delivery path (`POST /sync`) has its own rules: the delivery must be `delivered`, the caller must be its buyer, farmer or trucker (`DELIVERY_UNAUTHORIZED`), and it must be within 48 hours of the delivery's `confirmedAt` (`DELIVERY_DISPUTE_EXPIRED: Dispute window (48 hours) has expired.`). The same step-up applies. The escrow is frozen first; if the escrow cannot be frozen the delivery is not written and the answer is `DELIVERY_DISPUTE_REFUSED: ... Contact support.` (manual payout open, settlement in flight, refund scheduled, escrow of another delivery, no escrow for the order, escrow not `escrowed`). A transient failure answers `DELIVERY_DISPUTE_RETRY` and the phone sends it again.

Timers and limits:

| Item | Value | Where |
|---|---|---|
| Dispute window | 48 hours after delivery confirmation | `EscrowService.DisputeWindowHours` (constant), `SyncFunction` delivery case |
| Step-up threshold | 10,000 ETB (escrow amount at or above) | `StepUpPolicy.DefaultThresholdEtb`, env `STEP_UP_THRESHOLD_ETB` (not set in infra) |
| Fresh sign-in age | 300 seconds | `StepUpPolicy.DefaultMaxAgeSeconds`, env `STEP_UP_MAX_AGE_SECONDS` (not set in infra) |
| Description (payment path) | 1000 characters | `MaxDisputeDescriptionLength` |
| Reason text (delivery path) | 1 to 500 characters | `SyncFunction` disputeReason check |
| Evidence refs | 5, each up to 200 characters | `MaxEvidenceRefs`, `MaxEvidenceRefLength` |

The infra stack also creates the SSM parameter `/{prefix}/escrow/dispute-window-hours` (value `48`) and passes it as `DISPUTE_WINDOW_PARAM`, but no server code reads it. Changing the parameter changes nothing.

Sources: `server/src/Functions/EscrowFunction.cs` (FunctionHandler, HandleDisputeAsync, MissingDisputeField), `server/src/Services/EscrowService.cs` (DisputeAsync, DisputeRaceRefusal, RefuseDisputeBeforePickupAsync, PickedUpOrderStatuses, PickedUpDeliveryStatuses, NotDeliveredOpensAt, DisputeRefusedGoodsOnTheWay, DisputeRefusedStatus, DisputeRefusedManualPayout, DisputeRefusedRefundScheduled, IsValidIdempotencyKey), `server/src/Helpers/StepUpPolicy.cs`, `server/src/Functions/SyncFunction.cs` (FreezeBeforeDeliveryDisputeAsync, RepeatDeliveryDisputeAsync), `server/src/Helpers/OrderTimings.cs` (DeliveryOverdue), `infra/lib/stacks/api-stack.ts` (disputeWindowParam), `specs/decisions/dispute-before-pickup.md`.

### 2.3 Where the apps offer a dispute

The server accepts a payment dispute from pickup onward. The apps offer it only after the delivery is confirmed:

| Screen | Who sees the button | Condition |
|---|---|---|
| Payment status screen, "Raise Dispute" | Whoever opens the payment (buyer or farmer) | Escrow `escrowed` and `disputeWindowEndsAt` in the future. That field is stamped when the delivery is confirmed. |
| Delivery detail, "Raise Dispute" | Farmer or buyer only (not the trucker) | Delivery `delivered`, less than 48 hours after `confirmedAt` |
| Live trip, delivered summary, "Report a problem" | Whoever views the delivered summary (the widget has no role check) | Delivery `delivered`, less than 48 hours after `confirmedAt` |

So a dispute while the goods are on the road, which the server accepts, has no button in the current apps. See the open questions in the report.

The payment dispute screen shows a countdown ("Time remaining: {hours}h {minutes}m"), the six reasons, an optional description (max 1000), a confirm dialog ("This will freeze funds pending review. Continue?") and on success "Dispute registered. Platform will review within 48 hours." It needs a connection: the repository refuses offline with `ESCROW_OFFLINE`. The delivery dispute screen takes a free-text reason (max 500) and asks "Are you sure you want to raise a dispute?". On mobile it is queued through the sync queue; on web an `AUTH_040` opens the password prompt and the same dispute is sent again.

Sources: `mobile/lib/features/escrow_payment/presentation/screens/escrow_status_screen.dart` (_canDispute), `mobile/lib/features/escrow_payment/presentation/screens/raise_dispute_screen.dart`, `mobile/lib/features/escrow_payment/data/repositories/escrow_repository.dart` (ESCROW_OFFLINE), `mobile/lib/features/delivery_verification/presentation/screens/delivery_detail_screen.dart` (_addDisputeButton), `mobile/lib/features/delivery_verification/presentation/screens/dispute_screen.dart`, `mobile/lib/features/live_trip/presentation/screens/live_trip_screen.dart` (_DeliveredSummary), `mobile/lib/shared/l10n/app_en.arb`.

### 2.4 What a dispute freezes

1. The escrow moves `escrowed` to `disputed` in one conditional write, with `disputeId`, `disputedBy`, `disputeReason`, `disputeCreatedAt`, `disputeWindowEndsAt`, the description, evidence refs and handoff evidence. If the escrow belongs to an order, the write also checks in the same transaction that the order is not cancelled or rejected.
2. An escrow-audit row `dispute` (from `escrowed` to `disputed`) is written at a fixed key, so a retry never writes a second one.
3. The delivery moves `delivered` to `disputed` (only from `delivered`), with one transaction-audit row `dispute`.
4. The order moves `delivered` to `disputed`. An order left at `accepted`, `pickup_confirmed` or `in_transit` behind a delivery that is already `delivered` or `disputed` is first moved to `delivered`. Any other order status is left alone. So a dispute opened while the goods are still on the road freezes only the money: the delivery and order keep moving.
5. If step 3 or 4 fails, the money stays frozen. The failure is logged as `DISPUTE_PROPAGATION_FAILED` (alarm `dispute-propagation-failed`) and audited as `dispute_propagation_failed`. A repeated dispute by a party re-runs the mirror; the admin verdict also moves the order and delivery.

While the escrow is `disputed`:

- The hourly auto-release never pays it.
- An admin release or refund is refused: "Cannot refund a disputed escrow. Record the verdict first (POST /admin/disputes/{id}/resolve)."
- Ratings of the order are refused (`RATING_FORBIDDEN: This order is in dispute and cannot be rated.`) while the escrow is `disputed` or `dispute_resolved`.
- No second dispute can be opened (`ESCROW_020`).

Escrow status flow for disputes:

| From | To | Triggered by |
|---|---|---|
| `escrowed` | `disputed` | A party (`POST /escrow/dispute` or `/sync`) or the order cron (system dispute) |
| `disputed` | `dispute_resolved` | Admin verdict (`POST /admin/disputes/{id}/resolve`) |
| `dispute_resolved` | `released` then `completed` | Hourly settlement sweep, `farmer_wins` (or the admin records the manual payout) |
| `dispute_resolved` | `refunded` | Hourly settlement sweep, `buyer_wins` (or the admin records the manual refund) |
| `dispute_resolved` | `held` | Settlement sweep's risk gate, when `FRAUD_HOLD_ENABLED` is on |

Apps before build 2 cannot read `held` or `dispute_resolved`; the server shows them `held` as `escrowed` and `dispute_resolved` as `disputed`.

Sources: `server/src/Services/EscrowService.cs` (DisputeAsync, MirrorDisputeAsync, MoveOrderToDisputedAsync, SettlementRefusal), `server/src/Functions/SyncFunction.cs` (RefuseRatingOfDisputedEscrowAsync), `server/src/Helpers/RatingRules.cs` (IsDisputed), `server/src/Helpers/EscrowStatusCompat.cs`, `server/src/Functions/EscrowCronFunction.cs` (SettleResolvedDisputesAsync).

### 2.5 What each party is told

Notifications are derived from the escrow row's status change (in-app inbox, plus a push unless noted).

| Event | Recipient | Type | English text |
|---|---|---|---|
| Escrow becomes `disputed` | The party who opened it | `dispute_received` (inbox only, no push) | "Report received. We received your report. The money stays held until our team decides." |
| Escrow becomes `disputed` | The other parties (buyer, farmer, and the trucker once a delivery is linked) | `dispute_opened` | "Problem reported. A problem was reported on your order[ of {qty} {crop}]. The money stays held until our team decides." |
| System dispute (T8 or T9) | Buyer, farmer, trucker | `dispute_opened` with the reason | "Delivery under review", one text per reason (not recorded by its deadline; not confirmed after the truck arrived; arrival could not be matched to the drop-off place) |
| Drop-off judgement `queued` (T8 or T9, the money could be neither frozen nor confirmed; from the order row, no escrow change) | Buyer, farmer, trucker, once | `dispute_opened` with reason `queued` | "Delivery under review. Our team is checking the delivery[ of {qty} {crop}] and will decide what happens next." (nothing of the money) |
| Escrow becomes `dispute_resolved` | Buyer, farmer, trucker | `dispute_resolved` | "Decision made. Our team has decided on the reported problem. {decision}" where decision is "The money goes to the farmer." (farmer_wins), "The money goes back to the buyer." (buyer_wins), else "Open the app for the details." |
| Escrow becomes `refunded` | Buyer | `refund_sent` | "Refund sent. Your refund[ of {amount}] has been sent to you." |
| Escrow becomes `released` | Farmer | `payout_sent` | "Payment sent. Your payment[ of {amount}] has been sent to you. Thank you." |
| Escrow becomes `held` | Buyer, farmer, trucker | `under_review` (inbox only) | "Payment under review. Our team is checking the payment for your order. We will tell you when it is done." |

Texts exist in English, Amharic and Afan Oromo. A split verdict (`partial_refund`) has no own decision sentence, so it uses "Open the app for the details."

The app's payment badges: `disputed` reads "Under Dispute", `refunded` reads "Refunded", `held` reads "Under Review".

Sources: `server/src/Services/NotificationRules.cs` (DeriveEscrow, EscrowStatusChanged), `server/src/Helpers/PushText.cs` (Decisions, DisputeOpened, DisputeReceived, DisputeResolved, RefundSent, UnderReview), `server/src/Services/NotificationEvent.cs`, `mobile/lib/shared/l10n/app_en.arb`.

### 2.6 Fraud signal on a buyer's disputes

When a buyer's dispute freezes money, the server checks the buyer's dispute rate. Of the buyer's escrows that held money in the last 90 days (this one included), if the buyer disputed 30% or more over at least 5 escrows, a `DISPUTE_RATE` fraud signal (weight 10) is written. A farmer's dispute does not count. The values come from `FRAUD_PATTERN_WINDOW_DAYS` (default 90), `FRAUD_DISPUTE_RATE_PERCENT` (default 30) and `FRAUD_DISPUTE_RATE_MIN_ORDERS` (default 5); infra sets none of them.

Sources: `server/src/Functions/EscrowFunction.cs` (TryRecordDisputeRateAsync), `server/src/Functions/SyncFunction.cs` (pattern signals after a freeze), `server/src/Services/TransactionPatternRules.cs` (DisputeRate, Default), `server/src/Services/FraudDetectionService.cs` (DisputeRateSignal).

## 3. Resolving a dispute (admin)

Only an admin in the admin pool's `admin` group can record a verdict or read the evidence. The admin console itself only lets admin-group users sign in. A request without the group gets `403 ESCROW_015` (verdict) or `403 ADMIN_001` (evidence).

### 3.1 The Disputes page

Two tabs:

- **Open disputes**: escrows in `disputed` (`GET /admin/disputes`, oldest first, 20 per page, "Load more"). Columns: escrow id, buyer, seller, amount, reason (with "Disputer confirmed receipt" when the person who disputed is also the one who confirmed receipt), date, status, actions.
- **Awaiting settlement**: escrows in `dispute_resolved` (`GET /admin/escrows?status=dispute_resolved`). Hint on the page: "Verdicts not settled yet. The hourly sweep settles most of them; a verdict whose order cannot follow it waits here until you choose what happens." Columns add resolution (with a recorded split's amounts), recorded choice, resolved at, and the button "Choose what happens".

Actions on an open dispute: **Farmer Wins**, **Buyer Wins**, and **Decide per leg** (only when the escrow is a ledger escrow with its crop leg still held). Farmer Wins and Buyer Wins send the verdict at once, with no confirm step. A verdict cannot be changed afterwards (section 3.7). Open the dispute first if you are not sure.

### 3.2 The Dispute page and the evidence package

The Dispute page shows the parties (buyer, farmer, trucker by name), the amount frozen and its split (crop, trucker, commission), the reason, when it was raised, the delivery, the Decide card (Farmer Wins, Buyer Wins, Decide per leg) with the note "Every verdict is written to the audit log under your admin account.", and the evidence tabs: Timeline, Photos, Messages.

The evidence comes from `GET /admin/disputes/{escrowId}/evidence`:

| Part | Content |
|---|---|
| `escrow` | The escrow with party names |
| `order`, `delivery` | The order and delivery. No phone number and no QR token are shown. Handoff photo links expire after 15 minutes; reload for new ones. |
| `timeline` | The stitched timeline of the order, the delivery and the escrow audit trail |
| `handoffs` | Pickup and drop-off (or self-pickup): QR scanned or code typed, by whom, when it was done on the phone, GPS fix status, accuracy, and the distance to the listing or the trip's destination |
| `dropoffEvidence` | The trucker's stored drop-off check-in and out-of-range attempt: the fix, the sender, the distance to the nearest drop-off point, and whether it was measured, late, out of range, flagged as a mock location or coarser than 1,000 m. `{}` for an order the drop-off judgement covers with neither stored (a `delivery_overdue` dispute), shown as "No check-in"; absent for an order it never covered. Shown on the Timeline tab as "Drop-off check-in" |
| `messages` | Only with `?include=messages`: the message threads of the order and the delivery, between every pair of parties, at most 100 newest messages per thread (`messagesTruncated` says when a thread has more) |

Rules of the messages read:

1. The page shows "The parties' messages are private. Open them only to decide this dispute: every read is written to the audit log under your admin account." and a button "Show the messages".
2. The read is written to the transaction audit (action `admin_dispute_messages_read`, metadata `messages=N;threads=N`) **before** any message is returned. If that write fails, no message is shown: `503 ADMIN_020` "The read could not be audited, so no message is shown."
3. If `MESSAGES_TABLE` or `TRANSACTION_AUDIT_TABLE` is not configured, the read is never made: `503 ADMIN_004`.
4. An escrow that never had a dispute answers `404 ADMIN_019`, so messages of an undisputed order are never read here.

Sources: `server/src/Functions/AdminFunction.DisputeEvidence.cs` (HandleDisputeEvidenceAsync, WantsMessages, ReadDisputeMessagesAsync, MaxMessagesPerThread, MessagesReadAction), `server/src/Functions/AdminFunction.cs` (HandleListDisputesAsync), `server/src/Helpers/AdminAuthHelper.cs`, `admin/src/pages/DisputesPage.tsx`, `admin/src/pages/DisputeDetailPage.tsx`, `admin/src/components/disputes/EvidenceTabs.tsx`, `admin/src/lib/auth.ts`, `admin/src/i18n/en.json`.

### 3.3 Verdicts

`POST /admin/disputes/{escrowId}/resolve`

| Field | Required | Rule |
|---|---|---|
| `resolution` | yes | `farmer_wins`, `buyer_wins` or `partial_refund` |
| `action` | yes | Must match: `release` for farmer_wins, `refund` for buyer_wins, `split` for partial_refund |
| `disposition` | only when the order cannot follow the verdict | See section 3.4 |
| `reason` | with a disposition | 10 to 500 characters after trimming |
| `farmerAmount`, `truckerAmount`, `buyerRefund` | with partial_refund | See section 3.5 |
| `notes` | with partial_refund | 10 to 500 characters: the reason for the split |

What happens when the verdict is accepted (immediately, in the admin request):

1. If the escrow is `disputed`, the server first plans the order and the delivery (strongly consistent reads). If they cannot be read: `503 ESCROW_012`, nothing recorded. If they cannot follow the verdict as they are, the verdict is recorded only together with a disposition that fits; without one the answer is `422 ADMIN_015` and the console opens the "Choose what happens" card.
2. One conditional write: status `dispute_resolved`, `disputeResolution`, `disputeResolvedBy`, `disputeResolvedAt`, the disposition (if any), the split amounts and the split's reason (`verdictReason`, if a split), version plus one. The condition: status is `disputed`, no Manual Payouts entry, no settlement lock (and for a split, the crop leg still held).
3. Audit: escrow-audit `admin_dispute_resolved` (metadata: the resolution, or the split amounts and reason), transaction-audit `admin_dispute_resolved`, the log line `ADMIN RESOLVE_DISPUTE`, and an outcome label for the fraud model. The escrow-audit row is written once, at the verdict's time. If that write fails, the verdict stands (the admin log shows `Escrow audit write failed for dispute resolution`) and the same verdict sent again writes the row. For a split this works only while it is not settled yet: once the sweep has paid it, the same split again is `400 ADMIN_021` and the lost row stays lost. A split recorded before escrow-protocol 2.36.0 gets its row back without the reason.
4. The order and delivery follow the verdict now (section 3.6). A leg that fails is repaired again before settlement.
5. The answer says the hourly sweep settles it: "Verdict recorded. The settlement sweep releases the funds to the farmer within the hour." / "...refunds the buyer within the hour." / "...pays the split to each party within the hour."

**No money moves in the admin request.** Money moves only in the hourly escrow-cron run (`auto_release_and_refund`, settlement step) or when an admin records a manual payout.

Sources: `server/src/Functions/AdminFunction.cs` (HandleResolveDisputeAsync, ReplayVerdictAsync, DispositionRefusal, ApplyDispositionAsync, MirrorVerdictAsync), `admin/src/components/disputes/verdictFlow.ts`.

### 3.4 Dispositions: when the order cannot follow the verdict

| Case | Verdict | Choices | Delivery | Order | Money |
|---|---|---|---|---|---|
| Goods moving (picked up, not delivered) | buyer_wins | `return_to_farmer` | cancelled, `cancelReason: dispute_buyer_wins` | `dispute_resolved` | Buyer refunded in full |
| Goods moving | buyer_wins | `delivered_anyway` | stays `disputed`, verdict stamped | `dispute_resolved` | Buyer refunded in full, keeps the goods |
| Before delivery | farmer_wins | `wait_for_delivery` | unchanged | unchanged | Nothing moves; the farmer is paid once the order is delivered |
| Before delivery, goods picked up | farmer_wins | `settle_now` | cancelled, `cancelReason: dispute_farmer_wins` | `dispute_resolved` | Farmer (and trucker leg if any) paid now |
| No other choice fits (missing row, another verdict, order closed meanwhile) | farmer_wins or buyer_wins | `settle_as_is` | left as it is | A live order is closed at `dispute_resolved`; a paid-out order on buyer_wins is flagged (`disputeOverrideAt`) | Money moves as the verdict says |

Rules:

- `settle_now` needs the goods picked up: "settle_now needs the goods picked up; before pickup choose wait_for_delivery."
- `settle_as_is` is refused (`422 ADMIN_016`) when another choice fits, when the verdict is a split, and for a farmer_wins whose goods never left the farm, came back to the farmer, or whose order already shows a payout, and for a double escrow. If even `settle_as_is` is refused on a recorded verdict, the order must be repaired by hand: escalate.
- `settle_as_is` leaves a delivery whose order row is missing as it was (`pending`, `pickedUp` or `inTransit`). Once the escrow is `completed`, `cancelled` or `refunded`, the dispute page offers "Cancel delivery" for it under the dispute's details, with a reason (chapter 05, section 8.3). A `pending` one is cancelled without telling anyone.
- Listing stock is never restored by a disposition. The console says the farmer relists what is still sellable.
- A disposition is audited first (escrow-audit `dispute_resolved_goods_returned`, `dispute_resolved_delivered_anyway`, `dispute_resolved_settled_early`, `dispute_resolved_waiting_for_delivery` or `dispute_resolved_settled_as_is`, with metadata `disposition=..;reason=..;legs=..`, plus a transaction-audit row). If the audit write fails nothing moves: `503 ESCROW_012`, send the same verdict again.
- If the order or delivery did not move: `503 ESCROW_012` "The verdict and its disposition are recorded, but the order or delivery did not move (...). Nothing was settled: send the same verdict again to finish."
- If the legs moved in the meantime and now follow the verdict, the disposition is kept but not used: "the disposition was not needed".
- A `wait_for_delivery` older than 7 days alarms every hourly sweep (`dispute-verdict-wait-overdue`). The first sweep that reports it also logs `DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE` once (`dispute-verdict-wait-newly-overdue`), so a second wait notifies even while the first alarm is in ALARM. Sending the same wait again changes nothing (the choice and its time stay); only a wait recorded after a different choice gets a new time and is announced again after its own 7 days. Your own release or refund of the escrow never counts as that report.

Sources: `server/src/Services/DisputeVerdictMirror.cs` (DisputeDisposition, DispositionPlan.Fits, DispositionCase, ApplyDispositionAsync, SettleAsIsAsync, CloseDeliveryAsync), `server/src/Functions/AdminFunction.cs` (DispositionRefusal, RecordDispositionAsync), `server/src/Services/EscrowService.cs` (WaitForDeliveryAlarmAfter), `admin/src/components/disputes/DisputeVerdict.tsx`.

### 3.5 Split verdict (`partial_refund`)

Available only on a ledger escrow (`ESCROW_LEDGER_ENABLED`, so dev only today) whose crop leg is still held. On a 1.x escrow: `400 ADMIN_014` "partial_refund needs an escrow that settles through the ledger...".

Rules (`EscrowLedgerBook.PlanSplit`), each refusal `400 ADMIN_021`:

1. Each amount is 0 or more with at most 2 decimals.
2. `farmerAmount` is at most the crop leg held.
3. `truckerAmount` is at most the transport leg held (0 when no transport leg is held), and is 0 when the escrow has no trucker.
4. The commission is kept by the platform when the farmer gets anything, and goes back to the buyer when the farmer gets 0.
5. `farmerAmount + truckerAmount + buyerRefund` equals crop held plus transport held, plus the commission held when the farmer gets 0.

The settlement writes ledger rows `verdict#farmer`, `verdict#trucker` and `verdict#buyer` for each amount above 0. A payee who fails the identity gate blocks the whole split until the next run, so a split is never applied in part. The order and delivery follow a split as they follow farmer_wins (the goods count as delivered).

Worked example. A ledger escrow holds 10,000 ETB: crop leg 9,000, transport leg 750, commission 250. The admin decides the farmer gets 6,000 and the trucker the full 750.

- Farmer gets something, so the commission (250) is kept.
- Expected total: 9,000 + 750 = 9,750. So `buyerRefund` must be 9,750 minus 6,000 minus 750 = 3,000.
- Rows: `verdict#farmer` 6,000, `verdict#trucker` 750, `verdict#buyer` 3,000. Check: 6,000 + 750 + 3,000 + 250 kept = 10,000.

If the admin instead gives the farmer 0 and the trucker 750, the commission goes back too: `buyerRefund` = 9,000 + 750 + 250 minus 750 = 9,250.

The console's split form shows the amounts held, the resulting amounts, whether the commission is kept or returned, and asks "Record this verdict? It cannot be changed afterwards."

Sources: `server/src/Services/EscrowLedgerBook.cs` (PlanSplit), `server/src/Functions/AdminFunction.cs` (HandleResolveDisputeAsync split branch), `server/src/Services/EscrowService.LedgerSettle.cs` (SettleSplitVerdictAsync), `admin/src/components/disputes/SplitVerdict.tsx`.

### 3.6 What each verdict does, step by step

The hourly escrow-cron run (`auto_release_and_refund`) settles every `dispute_resolved` escrow without a settlement lock, page by page, oldest first.

| | farmer_wins | buyer_wins | partial_refund |
|---|---|---|---|
| Order at verdict time | `delivered` or `disputed` moves to `dispute_resolved` (advanced to `delivered` first if its delivery is delivered) | After delivery: `dispute_resolved`. Already `cancelled` or `rejected`: left alone. Before pickup: left for the refund settlement | as farmer_wins |
| Delivery at verdict time | stays `disputed`, verdict stamped (`disputeResolution`, `disputeResolvedAt`) | as farmer_wins | as farmer_wins |
| Risk gate | Checked before money moves (may hold or skip, see chapter on fraud review) | same | same |
| Settlement | `ReleaseAsync`, trigger `dispute_resolved`: farmer leg, and trucker leg when the escrow carries one (commission rules in chapter 06) | `RefundAsync`, trigger `dispute_resolved`: the full amount to the buyer (1.x), or every held leg in one `refund#all` row (ledger) | `SettleSplitVerdictAsync`: the three verdict rows |
| Before-pickup order on buyer_wins | n/a | The refund first cancels the pending delivery, then the order (`cancelReason: escrow_refunded`), frees its trip booking (with commitments on) and restores listing stock | n/a |
| Final escrow status | `released` then `completed` | `refunded` | per ledger rows |
| Live gateway (live Telebirr) | Queued in Manual Payouts (`202 ESCROW_034`) | Queued in Manual Payouts | Each row to Manual Payouts |

When the settlement cannot go ahead:

| Situation | What the server does | Admin sees |
|---|---|---|
| Order or delivery cannot be read, or the before-pickup cancel or restock fails | Fails closed (`503 ESCROW_012`), logs `DISPUTE_VERDICT_SETTLEMENT_BLOCKED`, audits `dispute_settlement_blocked` once; the next hourly run retries | Alarm `dispute-verdict-settlement-blocked` after 3 of 4 hourly periods |
| Order or delivery cannot follow the verdict | Refused (`422 ESCROW_INVALID_TRANSITION`), logs `DISPUTE_VERDICT_ORDER_MISMATCH`, audits `dispute_verdict_mismatch` once | Alarm `dispute-verdict-order-mismatch`; the escrow waits in Awaiting settlement until you record a disposition |
| Recorded `wait_for_delivery` and the order is still not delivered | Refused quietly; after 7 days logs `DISPUTE_VERDICT_WAIT_OVERDUE` every hour, and `DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE` once | Alarms `dispute-verdict-wait-overdue` and `dispute-verdict-wait-newly-overdue` |
| A leg write failed but could follow | Settlement goes on; audited `dispute_verdict_propagation_failed` | Audit trail row |
| Legacy verdict with another value (`partial_refund` on a 1.x escrow) | No automatic settlement; logged as a warning | The admin must release or refund by hand |

Sources: `server/src/Functions/EscrowCronFunction.cs` (HandleAutoReleaseAndRefundAsync, SettleResolvedDisputesAsync, DisputeSweepUntil), `server/src/Services/EscrowService.cs` (MirrorVerdictAsync, SettlementBlockedAsync, SettleAsIsPlanAsync, IsRecordedWaitAsync), `server/src/Services/DisputeVerdictMirror.cs` (ApplyAsync, CancelBeforePickupAsync, VerdictAuditTimestamp).

### 3.7 Can a verdict be changed?

No. The verdict write is conditional on the escrow being `disputed`. After that:

| You send | Answer |
|---|---|
| The same verdict again | A replay: nothing new is recorded, the order and delivery are mirrored again (repairs a failed leg), the verdict's audit row and outcome label are written if the first request lost them, "Verdict already recorded." |
| The same split with the same amounts | A replay |
| A split with other amounts | `409 ADMIN_010` "A different split is already recorded for this escrow." |
| Another verdict | `409 ADMIN_010` "A different verdict is already recorded for this escrow." |
| A verdict while a payout waits in Manual Payouts | `409 ADMIN_013` "A payout for this escrow is waiting in the manual payout queue. Settle it there first." |
| A verdict while a settlement holds the lock | `409 ADMIN_010` "A settlement is in progress for this escrow." |

What can still change before the settlement: the disposition. Sending the same verdict with a new disposition records it if the escrow is still `dispute_resolved` with that verdict, has no Manual Payouts entry and no lock, and still carries the disposition the request read. Otherwise `409 ADMIN_010` "...another admin recorded a choice meanwhile. Reload the page."

Sources: `server/src/Functions/AdminFunction.cs` (HandleResolveDisputeAsync catch block, ReplayVerdictAsync, RecordDispositionAsync).

### 3.8 Effects on reputation and good conduct

The verdict mirror writes no reputation event. Other rules read the verdict stamped on the delivery (`disputeResolution`):

- Good-conduct scoring: an order with an open dispute counts for nobody; `farmer_wins` does not count for the buyer; `buyer_wins` (or a `settle_as_is` flag on a paid-out order) does not count for the farmer and trucker. The farmer's step "goods as described" fails on a `buyer_wins` whose reason is `wrong_quantity` or `quality_mismatch`. The buyer's step "fair disputes" fails on a `farmer_wins`. The good-conduct figure is behind `conductRewards`, which is false in dev, staging and prod.
- Reputation rule R12 (`DELIVERY_OVERDUE`) reads the system dispute reason `delivery_overdue` on the order, not the verdict. See [chapter 08 Ratings and reputation](./08-ratings-and-reputation.md).
- A clean-delivery credit is never given for an escrow that carries `disputedBy` or `disputeResolution`.

Sources: `server/src/Helpers/ConductScoring.cs` (DisputedAgainst, FarmerSteps, FairDisputes), `server/src/Helpers/ReputationDerivation.cs` (DisputeReasonField), `server/src/Services/CleanDeliveryCreditService.cs` (NotCleanDispute), `infra/lib/config/environments.ts` (conductRewards).

## 4. Refunds

### 4.1 `POST /escrow/refund`

Only the system (cron, actor `system`) or an admin can refund. An admin is either in the admin pool's `admin` group, or a marketplace user with the `admin` role claim whose profile row also says `admin`. Anyone else gets `403 ESCROW_021` "Only system or admin can refund escrow funds." No farmer, trucker or buyer can call it, and no app has a refund button.

| Field | Rule |
|---|---|
| `escrowId` | required (`400 ESCROW_VALIDATION`) |
| `trigger` | required; `dispute_resolved`, `delivery_timeout` or `admin_override` |
| `idempotencyKey` | required; 4 parts separated by `:`, the last a number (the console sends `admin:{escrowId}:refund:{epochMs}`) |
| `reason` | 10 to 500 characters for a held escrow, an order mismatch override, or a double escrow |
| `overrideOrderMismatch` | admin group only, with a reason; no longer settles a dispute verdict |
| `doubleEscrow` | admin group only, trigger `admin_override`, with a reason; cannot be combined with the override |

The escrow must be `escrowed`, or `dispute_resolved` with a verdict that does not contradict a refund (`farmer_wins` can only be released), or `held` (admin group plus reason, from `escrowed` or `dispute_resolved`). A `disputed` escrow is refused until the verdict is recorded. A split verdict is paid by the sweep and cannot be refunded whole.

An admin refund of a plain `escrowed` order escrow first ends an order that never got going (funded, awaiting transport, or accepted with no delivery or a pending one): pending delivery cancelled, order cancelled with `cancelReason: escrow_refunded`, stock restored. Goods on the move are refused unless the override is used.

In the admin console, `POST /escrow/refund` is used from two places only: the held queue on the Fraud Review page (release or refund a held escrow with a reason) and the "Second payment for this order" card on an escrow page (double escrow, section 7.5).

Sources: `server/src/Functions/EscrowFunction.cs` (HandleRefundAsync, MissingSettlementField), `server/src/Services/EscrowService.cs` (RefundAsync, RefundCoreAsync, IsSystemOrAdminAsync, ValidRefundTriggers, SettlementRefusal, HeldExitRefusal, PrepareAdminRefundOrderAsync), `admin/src/hooks/useQuery.ts` (useSettleHeldEscrow, useRefundDoubleEscrow).

### 4.2 Automatic refunds

Nobody calls the refund endpoint for the common cases. The refund is scheduled on the escrow and the hourly escrow-cron run makes it.

| Cause | How it is scheduled | Trigger used |
|---|---|---|
| Order cancelled or rejected while the money is held | The cancel stamps `refundReason` and sets `expiresAt` to now, in the same transaction as the order cancel | the refund reason |
| Escrow expired: `escrowed`, delivery not confirmed, `expiresAt` passed (7 days after funding by default) | The auto-refund sweep picks it up. An order escrow whose order is still progressing gets its expiry pushed instead (48 hours at a time, never past the 21 day hold cap; with commitments on, set once to the cap) | `delivery_timeout` |
| Stale funded order (farmer never answered) or order parked in `awaiting_transport` | The sweep cancels the order first (`cancelReason: escrow_refunded`, stock restored), then refunds | `delivery_timeout` |
| `buyer_wins` verdict | Settlement step of the same run | `dispute_resolved` |
| Duplicate payment on a ledger order | The webhook writes a `refund#duplicate#{paymentOrderId}` ledger row; the ledger sweep calls it | ledger |

A scheduled refund blocks a dispute (`ESCROW_INVALID_TRANSITION` "A refund to the buyer is scheduled..."). An escrow with a confirmed delivery is never refunded by the sweep; it is released after the dispute window instead.

Sources: `server/src/Services/EscrowService.cs` (ScheduleRefundForOrderAsync, CancelOrderWithRefundAsync, IsRefundScheduled, IsRefundPending, EscrowExpiryDays), `server/src/Functions/EscrowCronFunction.cs` (AutoRefundAsync, RefundableOrderStatuses, ProgressingOrderStatuses, OrderEscrowExpiryExtensionHours, HoldCap, ExpiredOrderRefundReason, EscrowRefundedCancelReason), `server/src/Functions/TelebirrWebhookFunction.cs` (RecordUnappliedAsync duplicate branch).

### 4.3 How the refund reaches the buyer

1. The buyer's phone is read from the profile first (so nothing can fail between the lock and the gateway).
2. The settlement lock is taken on the escrow. Only one release or refund can hold it; a loser never calls Telebirr.
3. The gateway is called once with the stable reference `refund:{escrowId}` and the full held amount (no commission is kept on a 1.x refund).
4. The answer decides:

| Gateway answer | Escrow | Caller gets |
|---|---|---|
| Success with a reference | `refunded`, `telebirrRefundRef`, `refundedAt`; audit `refund` | `200`, "Funds refunded to buyer's Telebirr account." |
| `PAYOUT_NOT_SUPPORTED` (live Telebirr) | Lock kept, buyer leg queued in Manual Payouts; audit `manual_payout_queued` | `202 ESCROW_034` "This payout is waiting in the manual payout queue..." |
| Success without a reference | Queued as `GATEWAY_REF_MISSING` | `202 ESCROW_034` |
| Timeout, lost answer, call threw | Queued as `GATEWAY_OUTCOME_UNKNOWN`; audit `refund_failed` | `202 ESCROW_034` "The gateway did not confirm this payout, so it may already have been made..." |
| Definite refusal | Lock and idempotency key released; audit `refund_failed`; the next hourly sweep retries | `502 ESCROW_013` |
| Queue write failed for `PAYOUT_NOT_SUPPORTED` | Lock released; audit `refund_failed`; retried next sweep | `502 ESCROW_013` "The refund could not be queued for manual settlement. It is retried by the next sweep." |

A ledger escrow refunds every held leg in one `refund#all` row, called at once; the ledger sweep handles its retries (section 7.2).

A lock older than 15 minutes has no living owner. The hourly recovery step parks such an escrow in Manual Payouts as `GATEWAY_OUTCOME_UNKNOWN` (logged `stale_lock_parked`).

Refund statuses as the app shows them: "Refund Pending" ("Order cancelled. Funds are being returned to the buyer") while an `escrowed` payment has a refund scheduled or its expiry passed without a confirmed delivery, "Refunded" once recorded, and the push "Refund sent". With live Telebirr the buyer stays at "Refund Pending" until an admin records the portal refund in Manual Payouts.

Sources: `server/src/Services/EscrowService.cs` (RefundCoreAsync, RefundTransactionRef, ManualPayoutReason, QueueManualPayoutAsync, ManualPayoutWaiting, OutcomeUnknownWaiting, ParkStaleSettlementAsync, IsRefundPending), `server/src/Data/ManualPayoutFields.cs` (SettlementLockFields.StaleAfter), `server/src/Services/EscrowService.LedgerSettle.cs` (RefundLedgerAsync), `mobile/lib/features/escrow_payment/presentation/widgets/escrow_status_badge.dart`, `mobile/lib/shared/l10n/app_en.arb` (escrowStatusRefundPending, escrowDescRefundPending).

## 5. Manual payouts

### 5.1 Why a leg becomes manual

| Reason | Meaning | What the admin does |
|---|---|---|
| `PAYOUT_NOT_SUPPORTED` | The gateway has no payout API (every payout on live Telebirr today). Nothing was sent. | Pay in the merchant portal, then record the portal transaction ID |
| `GATEWAY_REF_MISSING` | The gateway said paid but gave no reference | Find the payment in the portal and record its ID; pay only if it is missing |
| `GATEWAY_OUTCOME_UNKNOWN` | Timeout, lost answer, call threw, or a lock older than 15 minutes. Money may have moved. | Search the portal for the gateway reference shown (`release:{escrowId}`, `release:{escrowId}:trucker`, `refund:{escrowId}`, or the ledger row's `WCL...` reference). Search again later before paying: a payment can show up late |
| `GATEWAY_REFUSED_3` (ledger) | The gateway refused the row 3 times | Pay in the portal and record |
| `PAYEE_NOT_VERIFIED` (ledger) | The payee fails the identity gate | Ask the payee to verify; it cannot be recorded until then |

A queue entry holds one leg per payee: a release has a farmer leg (and a trucker leg when the escrow carries one); a refund has a buyer leg. The queue lives on the escrow row (`manualPayout = open`), and ledger rows in status `manual` are listed too.

Sources: `server/src/Data/ManualPayoutFields.cs`, `server/src/Data/EscrowLedgerFields.cs` (Manual* reasons, MaxAttempts), `server/src/Services/EscrowService.cs` (ManualPayoutReason).

### 5.2 The Manual Payouts page

`GET /admin/payouts/manual` lists the queue oldest first (20 per page, at most 50). The first page starts with the ledger's manual rows. The page refreshes every 30 seconds.

Per leg: escrow, order, operation (Release or Refund), reason, payee and role, amount to pay, phone to pay to, queued time and hours waiting, a red "Over 24 h" badge after 24 hours, escrow status, claim state, and the action.

Warnings shown:

| Warning | When |
|---|---|
| "Status changed since queueing" | The escrow status differs from the status it was queued from |
| "Delivery was confirmed after this refund was queued. Check with the buyer and the farmer before refunding." | A refund leg whose delivery was confirmed after it was queued |
| "The dispute verdict is {verdict}, but this payout goes the other way (its lock was taken before the verdict). Do not pay it: check the escrow history first." | A release with a buyer_wins verdict, or a refund with a farmer_wins verdict |
| "Payee cannot be paid yet" | The payee fails the identity gate |
| Portal-first hint | Reason `GATEWAY_REF_MISSING` or `GATEWAY_OUTCOME_UNKNOWN`; the button reads "Record reference" instead of "Mark as paid" |

Sources: `server/src/Functions/AdminFunction.cs` (HandleListManualPayoutsAsync), `server/src/Services/EscrowService.cs` (ListManualPayoutsAsync, MapManualPayoutAsync), `admin/src/pages/ManualPayoutsPage.tsx` (OVERDUE_HOURS, contradictsVerdict, CHECK_PORTAL_FIRST), `admin/src/hooks/useQuery.ts` (MANUAL_PAYOUTS_REFRESH_MS).

### 5.3 Actions on `/admin/payouts/{escrowId}/{ref}/{action}`

`{ref}` is a 1.x leg name (`farmer`, `trucker`, `buyer`) or a ledger ref URL-encoded (`release%23farmer`, `verdict%23buyer`, ...). All four actions need the admin group (`403 ESCROW_015`) and the escrow-idempotency table (`503 ADMIN_004`). None of them calls the gateway.

**claim** (no body). Claims a pending leg, or renews your own claim, for 30 minutes. Another admin's live claim is refused (`409 ESCROW_046`) and never taken over. A recorded leg: `409 ESCROW_035` "This leg is already recorded." The transaction ID field appears only once you hold the claim.

**unclaim** (no body). Removes your own claim, live or lapsed. No claim of yours: `200` with `released: false`. Another admin's live claim: `409 ESCROW_046`.

**complete**, body `{ "externalRef": "..." }`. Records that you paid the leg in the portal.

1. `externalRef` trimmed: 4 to 64 characters, first a letter or digit, then letters, digits, `.`, `_`, `:`, `/` or `-` (`400 ESCROW_037`).
2. Already recorded with the same reference: replay, nothing new ("Already recorded."). With another reference: `409 ESCROW_036`.
3. The leg must be open and belong to the operation (`404 ESCROW_035`), and no other leg of this escrow may carry the same reference (`409 ESCROW_036`).
4. Another admin's live claim: `409 ESCROW_046` "...Do not pay it again: if you already paid it in the portal, contact that admin so it is recorded once." An unclaimed leg is claimed in the same write.
5. The escrow must be `escrowed`, `disputed`, `dispute_resolved` or `held` (or `released` with only a trucker leg queued): else `409 ESCROW_INVALID_TRANSITION`.
6. The payee must pass the identity gate: farmer and trucker through the payout identity rules (chapter 06; the farmer's Fayda tier is judged on the whole held amount), the buyer only needs a profile with a phone. Else `409 ESCROW_029`.
7. The reference must not be recorded on any other leg, or on the manual refund of an unapplied payment, anywhere (section 5.4): `409 ESCROW_047`.
8. The write. Other legs still pending: "Leg recorded. N leg(s) still waiting." Last leg of a release: escrow `released` then `completed`, `telebirrReleaseRef` (and `truckerTelebirrRef`) set to the admin-entered references, "Payout recorded. The escrow is completed." Last leg of a refund: `refunded`, `telebirrRefundRef`, "Refund recorded. The escrow is refunded." A trucker leg on an already released escrow closes straight to `completed`.
9. The order follows the money (disbursing while a leg waits, settled once completed).

The console asks before recording: "You paid {amount} to {phone}?" (or "The portal shows {amount} paid to {phone} under this ID?" for portal-first reasons).

**correct**, body `{ "oldExternalRef", "externalRef", "reason" }`. Replaces a reference recorded by mistake. Nothing about money changes: no amount, status, paid time, recorder or ledger decision.

| Rule | Refusal |
|---|---|
| Both references valid as above | `400 ESCROW_037` |
| New differs from old (case does not matter) | `400 ESCROW_037` "The new reference is the recorded one (references compare without case)." |
| Reason 10 to 500 characters | `400 ESCROW_048` |
| The leg is recorded by an admin (not by the gateway) and still carries `oldExternalRef` | `409 ESCROW_035` or `409 ESCROW_036` |
| The new reference is not recorded on another leg or on an unapplied payment's refund | `409 ESCROW_047` |
| The leg already carries the new reference | `200`, `alreadyCorrected`, nothing written |

The correction writes the leg, the settlement reference field on the escrow when it held the old reference, moves the reference item, and writes the escrow-audit row `manual_payout_ref_corrected`, all in one transaction.

Sources: `server/src/Functions/AdminFunction.cs` (HandleCompleteManualPayoutAsync, IsSafeEscrowId), `server/src/Functions/AdminFunction.PayoutClaims.cs` (HandleClaimManualPayoutAsync, IsPayoutLegRef), `server/src/Functions/AdminFunction.PayoutReferenceCorrection.cs`, `server/src/Services/EscrowService.cs` (CompleteManualPayoutAsync, IsValidExternalRef, EvaluateManualPayee, ManualPayoutSettleableStatuses), `server/src/Services/EscrowService.ManualPayoutClaims.cs`, `server/src/Services/EscrowService.PayoutReferenceCorrection.cs`, `server/src/Data/ManualPayoutClaimFields.cs` (Ttl).

### 5.4 The payout reference uniqueness rule

One Telebirr portal transaction records one payment or one leg, across all escrows and orders: a payout leg, or the manual refund of an unapplied payment (section 6.3). Each record writes an item `payout-ref#{REFERENCE}` in the escrow-idempotency table, in the same transaction as the leg or the refund, only if the key does not exist. The key is the reference trimmed and in upper case, so the same ID typed in another case is the same reference. The item names where the reference is recorded (the escrow and leg, or for a refund the order's `escrow-order-{orderId}` and `unapplied-refund#{paymentOrderId}`) and expires after 400 days.

A refused record says where the reference is used, in one of two forms:

| Held by | Server message | Console |
|---|---|---|
| a payout leg | "This reference is already recorded on escrow {escrowId}, leg {ref}." | the same in your language, plus "Open escrow {escrowId} to correct the ID recorded there." |
| an unapplied payment's refund | "This reference is already recorded on the manual refund of payment {paymentOrderId} of order {orderId}." | "...already recorded on the manual refund of unapplied payment {payment} of order {orderId}...", with no link: a refund's ID cannot be corrected in the console |

When the place cannot be read the message is "This reference is already recorded on another payout leg." Gateway references (a leg paid by the gateway) write no item: the ID is Telebirr's own and never typed by an admin.

References recorded before this rule existed have no item. The one-off escrow-cron action `backfill_payout_references` (run by hand, never scheduled) writes the missing items: admin-recorded legs and ledger rows first, then the refunds of unapplied payments. Each leg's item is written only if the leg still carries the reference the run read, so a leg corrected after the run read it gets no stale item (`PAYOUT_REF_BACKFILL_CHANGED`, nothing to do). Still correct legs after the run, not during it: a correction that starts just before the run writes the same leg can leave a stale item. A reference found on two places is never overwritten; it is logged `PAYOUT_REF_BACKFILL_CONFLICT` for a person to decide. Engineers run it (`.ai/deployment.md` 3d).

Sources: `server/src/Data/ManualPayoutClaimFields.cs` (PayoutReferenceFields, TakenMessage), `server/src/Services/EscrowService.ManualPayoutClaims.cs` (ReferenceTakenMessage), `server/src/Services/UnappliedPaymentService.cs` (AppendRefundRowAsync), `server/src/Services/PayoutReferenceBackfill.cs`, `server/src/Functions/EscrowCronFunction.cs` (HandleBackfillPayoutReferencesAsync), `admin/src/lib/payoutRef.ts`.

## 6. Unapplied payments

### 6.1 What they are

A payment Telebirr captured that never reached its order. The webhook records it on the order's escrow audit trail (`escrow-order-{orderId}`) and logs an alarm token. The money sits in the merchant account; nothing in the marketplace holds it.

| Audit action | Why (`reason` metadata) | Console text |
|---|---|---|
| `order_payment_unmatched` | `no_payment_order_id` | Telebirr sent no payment order ID |
| | `order_missing` | The order does not exist |
| | `status_{status}` | The order was {status} (for example cancelled) |
| | `currency` | Paid in another currency |
| | `amount` | Paid a different amount |
| | `payer` | Paid from another phone |
| | `order_changed` | The order changed after checkout |
| | `stale_checkout` | Paid on an earlier checkout |
| `order_payment_duplicate` | `already_paid` | The order was already paid |
| `order_payment_unprocessed` | `stale_notify_time`, an exception name, or `replay_exhausted:{cause}` | The notice arrived too late / Processing failed / Processing gave up after repeated tries |

A payment that funded the order is never a refund case. A payment with only `unprocessed` rows, on an order still at `payment_submitted`, may still be applied by Telebirr's retry or the inbox replay. On a ledger order, a named duplicate is refunded through the ledger automatically and shows up in Manual Payouts if the gateway cannot pay.

Sources: `server/src/Services/UnappliedPayments.cs` (Unmatched, Duplicate, Unprocessed, Evaluate, IsOpen, HasFinalVerdict, FundedOrder), `server/src/Functions/TelebirrWebhookFunction.cs` (RecordUnappliedAsync, TryRecordUnprocessedAsync, GiveUpAsync), `admin/src/i18n/en.json` (unapplied.*).

### 6.2 The queue: `GET /admin/payments/unapplied`

The escrow-audit table has no index on the action, so the list pages through a filtered Scan. One call reads at most 4 Scan pages of 500 rows (2,000 rows) and the trails of at most 50 orders, and stops once it has `limit` payments (default 20, at most 50). Pages can be empty while `nextToken` is set: the console shows "None found in this part of the history. Load more to keep searching."

Each payment shows the order, the payment order ID (or the checkout `merchOrderId` to search the portal with), why it was not applied, the captured amount when the rows tell it ("Not on record. Read the amount in the portal." otherwise), first seen, and "Telebirr may still deliver this payment to its order. Do not refund it yet." when that applies.

Sources: `server/src/Services/UnappliedPaymentService.cs` (ListAsync, ScanPageSize, MaxScanPagesPerCall, MaxTrailQueriesPerCall), `server/src/Functions/AdminFunction.cs` (HandleListUnappliedPaymentsAsync), `admin/src/pages/UnappliedPaymentsPage.tsx`.

### 6.3 Recording the manual refund: `POST /admin/payments/{orderId}/refund-manual`

You refund the payment in the merchant portal first. This call only records it. It moves no order and no escrow.

| Field | Rule (refusal `400 ESCROW_040` unless noted) |
|---|---|
| `paymentOrderId` | Telebirr payment order ID, same format as a payout reference (4 to 64, letters, digits, `. _ : / -`) |
| `telebirrRef` | The refund's portal transaction ID, same format |
| `merchOrderId` | optional, same format; identifies a payment the webhook could not name |
| `amount` | more than 0, at most 100,000,000, at most two decimals (ETB) |
| `reason` | 10 to 500 characters |

Checks after the fields, in order:

| Check | Refusal |
|---|---|
| Admin group | `403 ESCROW_015` |
| A captured, unapplied payment with this ID exists on this order | `404 ESCROW_042` |
| Already refunded with the same `telebirrRef` | `200`, `alreadyRecorded` (replay) |
| The `telebirrRef` is already used for another payment of this order | `409 ESCROW_036` |
| The payment funded the order | `409 ESCROW_044` "This payment funded the order: its money is held in the order's escrow and settles there. Do not refund it here." |
| Not decided for good and the order is still `payment_submitted` | `409 ESCROW_044` "The order still waits for this payment and Telebirr may still deliver it..." |
| Amount differs from the captured amount (when known) | `409 ESCROW_043` |
| The payment is refunded through the escrow ledger | `409 ESCROW_045` (status `manual`: record it in Manual Payouts instead) |
| The `telebirrRef` is recorded on a payout leg or on another order's refund (section 5.4) | `409 ESCROW_047`, naming where |
| Another admin is recording it right now | `409 ESCROW_036` "Another admin is recording the refund of this payment right now..." |

The exclusivity rule: one payment is refunded once, and one portal transaction records one payment or one leg. The refund row `order_payment_refunded_manual`, a claim row `refund-claim#{orderId}#{paymentOrderId}` (400 day expiry) and the reference item of section 5.4 are written in one transaction, so of two admins recording at once exactly one writes, and a refund ID already recorded elsewhere writes nothing. When another admin recorded this payment first, you get their answer (the replay) rather than `ESCROW_047`. A payment the ledger refunds can never be recorded here as well. A refund recorded with the wrong transaction ID cannot be corrected in the console: escalate to engineering. When the captured amount was not on record the answer says so: "Refund recorded. The captured amount was not on record, so the amount was not checked."

Audit: escrow-audit `order_payment_refunded_manual` (metadata `paymentOrderId=..;amount=..;merchOrderId=..`), transaction-audit `admin_payment_refunded_manual` (with `amountChecked` and the reason), log line `ORDER_PAYMENT_REFUNDED_MANUAL`, and `ADMIN PAYMENT_REFUND_MANUAL`.

Sources: `server/src/Services/UnappliedPaymentService.cs` (RecordRefundAsync, AppendRefundRowAsync, ClaimPrefix, ClaimTtlDays, MaxAmount), `server/src/Data/EscrowAuditRepository.cs` (AppendWithClaimAsync), `server/src/Functions/AdminFunction.cs` (HandleRecordManualRefundAsync, UnappliedPaymentQueue).

## 7. Escrow ledger, held escrows and audit trails

### 7.1 The escrow ledger

A ledger escrow (`settlementModel: ledger`, created while `ESCROW_LEDGER_ENABLED` is on) records each money movement as its own row in `{prefix}-escrow-ledger`, written before the gateway call. A 1.x escrow keeps its money on the escrow row and the audit trail.

`GET /admin/escrows/{id}/ledger` returns one page (50 by default, at most 100) of rows in ref order. A 1.x escrow answers `settlementModel: legacy` with no rows. Read only.

Row fields shown: ref, kind, legs, payee role and name, amount, status, gateway reference, Telebirr reference, attempts, last code, manual reason, reason, actor, paid by, created, updated, sent, done.

| Ref | Kind | Meaning |
|---|---|---|
| `release#farmer` | release | Farmer payout; when done the escrow becomes `released` |
| `release#trucker#{truckerId}` | release | Trucker payout |
| `refund#all` | refund | Every held leg back to the buyer, less the cancel fee when the escrow carries one |
| `cancelfee#farmer`, `cancelfee#trucker` | cancelfee | The farmer's and the trucker's part of the buyer's cancel fee (chapter 04, section 10.1). Very small amounts are normal. The buyer's refund does not wait for them |
| `refund#duplicate#{paymentOrderId}` | refund | A second payment for the order back to the buyer (outside the escrow amount) |
| `verdict#farmer`, `verdict#trucker`, `verdict#buyer` | verdict | A split verdict's three parts |
| `shift#...` | shift | Money moved between two legs inside the amount |
| | topup | Top-up |

Row statuses: `pending`, `sent` (may have reached the gateway), `done`, `failed` (will retry), `manual` (in Manual Payouts). Leg states on the escrow: crop, transport, commission each `held`, `released`, `refunded` or `kept`.

Invariants checked on every decision:

| Check | Meaning |
|---|---|
| I1 | Legs still carried plus the refunded total equal the amount the buyer paid; nothing negative |
| I2 | The released total equals the sum of released legs plus the cancel fee parts paid to the farmer and the trucker |
| I3 | The rows of the amount add up to everything decided so far |
| I4 | A leg never leaves `held` twice |

A decision that fails a check is not written and no money moves (`503 ESCROW_012`). A check that fails after money moved is recorded anyway and alarmed (`ESCROW_LEDGER_INVARIANT`).

Sources: `server/src/Data/EscrowLedgerFields.cs`, `server/src/Services/EscrowLedgerBook.cs` (CheckInvariants), `server/src/Functions/AdminFunction.Legs.cs` (HandleEscrowLedgerAsync), `server/src/Services/EscrowService.Ledger.cs`.

### 7.2 The ledger sweep

escrow-cron action `ledger_sweep`, every 15 minutes, up to 4 minutes per run. It takes `pending`, `sent` and `failed` rows that are due, oldest first:

- `pending`: calls the gateway (or waits while the payee fails the identity gate, `lastCode PAYEE_BLOCKED`).
- `sent`, or a row with a call stamp older than 15 minutes: asks the gateway for the status before anything else. Telebirr has no status API yet, so the answer is always unknown.
- `failed`: retried 15 minutes after the refusal; after 3 refusals the row moves to `manual` (`GATEWAY_REFUSED_3`).
- Every open row older than 24 hours logs `LEDGER_ROW_OVERDUE` each run (and once `LEDGER_ROW_NEWLY_OVERDUE`); manual rows older than 24 hours log the manual overdue lines.

A run that stops early on time logs a settlement-failure line `sweep_truncated`.

Sources: `server/src/Functions/EscrowCronFunction.cs` (HandleLedgerSweepAsync, LedgerSweepSlice), `server/src/Services/EscrowService.Ledger.cs` (SweepLedgerAsync), `server/src/Data/EscrowLedgerFields.cs` (RecheckAfter, OverdueAfter, MaxAttempts), `infra/lib/stacks/api-stack.ts` (EscrowCronLedger).

### 7.3 Held escrows

A settlement sweep (auto-release, auto-refund, or dispute settlement) writes an escrow to `held` when a party is suspended or at risk tier CRITICAL, and `FRAUD_HOLD_ENABLED` is on (dev only). Hold reasons: `account_suspended`, `fraud_confirmed`, `risk_critical`. The escrow keeps what it was held from (`heldFromStatus`) and what the sweep was about to do (`heldFor`: release or refund). Audit: escrow-audit and transaction-audit `fraud_hold`.

`GET /admin/escrows/held` lists them, oldest `expiresAt` first (20 per page, at most 50). The admin console shows the queue on the Fraud Review page. An admin in the admin group releases or refunds one with a reason of 10 to 500 characters through `POST /escrow/release` or `POST /escrow/refund`; the decision is audited first (`fraud_hold_release` or `fraud_hold_refund`; if that write fails: `503 ESCROW_012`, nothing moved). A held escrow cannot be disputed. See the fraud review chapter for the gate itself.

Sources: `server/src/Functions/AdminFunction.cs` (HandleListHeldEscrowsAsync), `server/src/Services/EscrowService.cs` (HoldForReviewAsync, HeldExitRefusal, RecordHeldExitAsync), `server/src/Data/ManualPayoutFields.cs` (EscrowHoldFields), `server/src/Functions/EscrowCronFunction.cs` (FraudHoldEnabled, HoldsSettlementAsync), `admin/src/pages/FraudReviewPage.tsx`.

### 7.4 Escrow audit trail

`GET /admin/escrows/{id}/audit` returns every escrow-audit row of one escrow. The special id `all` returns the 100 most recent rows across all escrows (the Audit Log page uses it). Rows carry action, from state, to state, actor, timestamp, Telebirr reference and metadata. The trail is append-only; several writers use fixed keys so a retry never adds a second row.

### 7.5 Double escrow refund

A legacy escrow paid through `POST /escrow/initiate` that names an order whose own escrow (`escrow-order-{orderId}`) is `escrowed`, `released`, `completed`, `disputed`, `dispute_resolved` or `held` is a second payment for one trade. The hourly sweeps never settle it. The escrow page shows "Second payment for this order" with "Refund this payment to the buyer" (reason 10 to 500 characters, confirm "Refund {amount} to the buyer?").

The call is `POST /escrow/refund` with `doubleEscrow: true` and trigger `admin_override`. The escrow must still be `escrowed`, not the order's own escrow, not a ledger escrow, and its order's own escrow must be in one of the statuses above: otherwise `409 ESCROW_049`. The decision is recorded on the escrow and audited (`double_escrow_refund`) before money moves. The order, its delivery and the order's own escrow are not touched. With live Telebirr the refund waits in Manual Payouts like any other.

Sources: `server/src/Functions/AdminFunction.cs` (HandleEscrowAuditAsync, WithOrderEscrowAsync), `server/src/Services/EscrowService.DoubleEscrow.cs` (OrderEscrowPaidStatuses, DoubleEscrowRefusalCode), `admin/src/components/escrows/DoubleEscrowRefund.tsx`.

## 8. Audit log: what each admin action leaves behind

The **Audit Log** page merges two feeds and filters them by a search box in the browser: `GET /admin/audit` (the 100 newest transaction-audit rows, newest first; `limit` up to 100) and `GET /admin/escrows/all/audit` (the 100 newest escrow-audit rows). Columns: type, action, actor, target, IP, details, timestamp. Every admin write also prints a structured log line (`ADMIN ...`) in the admin Lambda log group.

| Admin action | Escrow-audit row | Transaction-audit row (Audit Log) | Log line |
|---|---|---|---|
| Record a verdict | `admin_dispute_resolved` (resolution, or split amounts and reason) | `admin_dispute_resolved` | `ADMIN RESOLVE_DISPUTE` |
| Record a disposition | `dispute_resolved_goods_returned` / `_delivered_anyway` / `_settled_early` / `_waiting_for_delivery` / `_settled_as_is` | same action | `DISPUTE_DISPOSITION_RECORDED` |
| Read dispute messages | none | `admin_dispute_messages_read` (written before the read) | `ADMIN READ_DISPUTE_MESSAGES` |
| Claim a payout leg | `manual_payout_claimed` (expiry, renewed) | `admin_manual_payout_claimed` | `ADMIN MANUAL_PAYOUT_CLAIM` |
| Release a claim | `manual_payout_claim_released` | `admin_manual_payout_claim_released` | `ADMIN MANUAL_PAYOUT_UNCLAIM` |
| Record a payout leg | `manual_payout_paid`, then `release` or `refund` (metadata `manual`) on the last leg | `admin_manual_payout` (leg, ref) | `ADMIN MANUAL_PAYOUT` |
| Refused payout record | `manual_payout_refused` (code, attempted ref, where a taken ref is used) | `admin_manual_payout_refused` (only for a taken reference) | `ADMIN MANUAL_PAYOUT` failure |
| Correct a reference | `manual_payout_ref_corrected` (old, new, reason) | `admin_manual_payout_ref_corrected` | `ADMIN MANUAL_PAYOUT_REF_CORRECT` |
| Record an unapplied refund | `order_payment_refunded_manual` | `admin_payment_refunded_manual` | `ADMIN PAYMENT_REFUND_MANUAL` |
| Refund a double escrow | `double_escrow_refund`, then `refund` | on the order's trail | `ESCROW REFUND` |
| Release or refund a held escrow | `fraud_hold_release` / `fraud_hold_refund`, then the settlement rows | same action | `ESCROW RELEASE` / `ESCROW REFUND` |

System rows you will also see on an escrow's trail: `dispute`, `dispute_propagation_failed`, `dispute_refused_*` (a delivery dispute that could not freeze, at most once per escrow, delivery and reason per UTC day), `dispute_verdict_mismatch`, `dispute_verdict_propagation_failed`, `dispute_settlement_blocked`, `manual_payout_queued`, `refund`, `refund_failed`, `release`, `fraud_hold`.

Sources: `server/src/Functions/AdminFunction.cs` (HandleAuditLogAsync, MapToTransactionAuditEntry), `server/src/Functions/AdminFunction.PayoutClaims.cs`, `server/src/Functions/AdminFunction.PayoutReferenceCorrection.cs`, `server/src/Functions/AdminFunction.DisputeEvidence.cs`, `server/src/Services/EscrowService.cs` (AppendDisputeRefusalAuditAsync), `admin/src/pages/AuditLogPage.tsx`.

## 9. Scheduled jobs

All run on the escrow-cron Lambda (5 minute run budget; Telebirr calls stop 30 seconds before the end).

| Rule | Schedule | Action | What it does here |
|---|---|---|---|
| `{prefix}-escrow-cron-hourly` | every 1 hour | `auto_release_and_refund` | In order: overdue Manual Payouts report, admin queue report, park stale locks (older than 15 minutes), auto-release, auto-refund, settle dispute verdicts, crash recovery to `completed`, trucker leg retry, ledger transport leg retry, order-follows-money sweep |
| `{prefix}-escrow-cron-ledger` | every 15 minutes | `ledger_sweep` | Section 7.2 |
| `{prefix}-escrow-cron-reconciliation` | every 6 hours | `reconciliation` | Stale `initiated` escrows (chapter 06) |
| `{prefix}-escrow-cron-payment-reconcile` | every 15 minutes, only with `enableTelebirrLive` | `order_payment_reconcile` | Asks Telebirr about stuck order checkouts (chapter 06) |
| none (manual) | by hand | `backfill_payout_references` | Section 5.4 |

Sweep limits per run: 100 rows per page, 50 pages, 1,000 rows handled. Each sweep may start a row only until a fixed time into the run: release 90 s, refund 135 s, dispute settlement 165 s.

Sources: `infra/lib/stacks/api-stack.ts` (EscrowCronHourly, EscrowCronLedger, EscrowCronReconciliation, EscrowCronPaymentReconcile), `server/src/Functions/EscrowCronFunction.cs` (FunctionHandler, HandleAutoReleaseAndRefundAsync, SweepPageSize, SweepMaxPages, SweepMaxRows, ReleaseSweepUntil, RefundSweepUntil, DisputeSweepUntil).

## 10. Money alarms for these flows

All alarms notify the SNS topic `{prefix}-alarms`. They exist in staging and prod, not in dev. "Money shape" means: metric from a log token, 15 minute periods, 5 evaluation periods, 1 datapoint, alarm when the sum is above 0, missing data not breaching, with an OK notification. It clears by itself 75 to 90 minutes after the last line.

| Alarm | Shape | Fires when | First thing to do |
|---|---|---|---|
| `escrow-dispute-rate` | 1 hour, above 5 | More than 5 disputes froze an escrow in one hour (escrow endpoint and sync delivery disputes) | Look for a pattern: one buyer, one trucker, one route |
| `dispute-propagation-failed` | money | The order or delivery behind a frozen dispute did not follow it | Fix the cause; the verdict moves the order and delivery again |
| `dispute-verdict-order-mismatch` | money | A verdict could not settle because its order or delivery cannot follow it | Disputes, Awaiting settlement, record a disposition |
| `dispute-verdict-wait-overdue` | money | A `wait_for_delivery` is 7 days or older and the order is still not delivered | Check the order; choose `settle_now` if the goods were picked up and the trucker stopped |
| `dispute-verdict-wait-newly-overdue` | 5 minute periods, 2 evaluation, 1 datapoint | A wait just passed 7 days (once per wait) | Same |
| `dispute-verdict-settlement-blocked` | 1 hour periods, 3 of 4 above 0 | A verdict's settlement failed closed (read, cancel or restock) | Fix IAM or the order or listing row; the next sweep settles |
| `escrow-settlement-failures` | money | A release, refund or trucker leg did not complete, or a sweep threw | `outcome=failed`: retried. `outcome=unknown`: check the portal first |
| `escrow-settlement-unknown-outcomes` | money | Money may have moved without the escrow recording it | Do not release or refund by hand; find it in Manual Payouts as `GATEWAY_OUTCOME_UNKNOWN` |
| `manual-payouts-overdue` | money | A Manual Payouts leg has waited more than 24 hours (one line per leg every hour) | Pay and record it |
| `manual-payouts-newly-overdue` | 5 minute periods, 2 evaluation, 1 datapoint | A leg just passed 24 hours (once per leg) | Same |
| `ledger-rows-overdue`, `ledger-rows-newly-overdue` | money / edge | A ledger row open more than 24 hours | `sent`: do not pay by hand, search the portal for the gatewayRef first |
| `escrow-ledger-invariant` | money | A ledger check I1 to I4, `AMOUNTS` or `SPLIT` failed | Stop; compare the escrow row and its ledger rows; escalate |
| `order-payment-problems` | 15 minutes, above 0 | The webhook logged `ORDER_PAYMENT_UNMATCHED`, `_DUPLICATE` or `_UNPROCESSED` (and funding problems) | Open Unapplied Payments; never refund a payment that funded the order |
| `escrow-cron-errors` | 5 minutes, 4 evaluation, 1 datapoint, at or above 1 | escrow-cron crashed, timed out or ran out of memory | Find the last escrowId logged and any escrow still holding its lock |

Trucker leg and blocked-release alarms (`trucker-payouts-overdue`, `releases-blocked-overdue` and their newly-overdue twins) are in chapter 06.

Sources: `infra/lib/stacks/monitoring-stack.ts` (moneyLogAlarm, EscrowSettlementFailures, EscrowSettlementUnknownOutcomes, ManualPayoutsOverdue, ManualPayoutsNewlyOverdue, LedgerRowsOverdue, LedgerRowsNewlyOverdue, EscrowLedgerInvariant, DisputeVerdictOrderMismatch, DisputeVerdictWaitOverdue, DisputeVerdictWaitNewlyOverdue, DisputePropagationFailed, DisputeVerdictSettlementBlocked, escrow-dispute-rate, order-payment-problems, escrow-cron-errors, AlarmTopic), `server/src/Helpers/MoneyAlarmLog.cs`.

## 11. Error codes

### 11.1 Admin codes (`/admin/*`)

| Code | HTTP | Meaning |
|---|---|---|
| `ADMIN_001` | 403 | Admin access required (not an admin; evidence needs the admin group) |
| `ADMIN_002` | 404 | Admin endpoint not found |
| `ADMIN_003` | 404 | Escrow not found |
| `ADMIN_004` | 503 | A table this action needs is not configured (escrows, audit, ledger, idempotency, messages) |
| `ADMIN_005` | 400 | Invalid JSON, missing body, or invalid `nextToken` |
| `ADMIN_010` | 409 | Verdict cannot be recorded: another verdict or split is recorded, the escrow is not disputed, a settlement is in progress, or the disposition can no longer change |
| `ADMIN_013` | 409 | A payout for this escrow waits in Manual Payouts; settle it there first |
| `ADMIN_014` | 400 | Bad verdict request: unknown resolution, action does not match, disposition does not belong to the verdict, reason or notes not 10 to 500 characters, split on a 1.x escrow |
| `ADMIN_015` | 422 | The order cannot follow this verdict as it is; choose a disposition |
| `ADMIN_016` | 422 | That disposition does not fit; or no disposition fits and `settle_as_is` is unsafe (escalate) |
| `ADMIN_019` | 404 | This escrow has no dispute (no evidence) |
| `ADMIN_020` | 503 | The messages read could not be audited, so no message is shown |
| `ADMIN_021` | 400 | The split does not fit what the escrow holds |
| `ADMIN_500` | 500 | Internal server error |

### 11.2 Escrow codes used in these flows

| Code | HTTP | Meaning |
|---|---|---|
| `ESCROW_001` | 400 | Invalid JSON or missing body |
| `ESCROW_003` | 400 / 409 | Idempotency key missing or malformed (400); duplicate request in progress (409) |
| `ESCROW_005` | 401 | Authentication required |
| `ESCROW_012` | 503 / 500 | Temporarily unavailable or internal error; nothing changed, try again |
| `ESCROW_013` | 502 | Telebirr refused, or a refund could not be queued; retried by the next sweep |
| `ESCROW_015` | 403 | Only an admin in the admin group can do this (verdict, manual payout actions, manual refund) |
| `ESCROW_016` | 404 | Escrow not found |
| `ESCROW_017` | 400 | Dispute reason missing or invalid, description or evidence refs too long |
| `ESCROW_018` | 400 | Dispute window (48 hours after delivery confirmation) expired |
| `ESCROW_019` | 403 | The disputer is not the signed-in user, or not the escrow's buyer or farmer |
| `ESCROW_020` | 409 | A dispute already exists for this escrow |
| `ESCROW_021` | 403 | Only system or admin can refund (admin group for held, override, double escrow) |
| `ESCROW_023` | 400 | Invalid pagination token (Manual Payouts list) |
| `ESCROW_029` | 409 | Payout blocked: the payee fails the identity gate (or is under review) |
| `ESCROW_034` | 202 | The settlement waits in Manual Payouts (not a failure) |
| `ESCROW_035` | 404 / 409 | No open manual payout for that leg; leg already recorded; claim changed |
| `ESCROW_036` | 409 | Reference conflicts with one recorded on this escrow or order; leg changed meanwhile |
| `ESCROW_037` | 400 | Telebirr transaction ID malformed (4 to 64 letters, digits or `. _ : / -`) |
| `ESCROW_038` | 409 | No dispute: the payment is already in Manual Payouts |
| `ESCROW_040` | 400 | Manual refund details malformed |
| `ESCROW_041` | 422 | No dispute before the goods are picked up |
| `ESCROW_042` | 404 | No captured payment with this ID waits for a refund on this order |
| `ESCROW_043` | 409 | Refund amount differs from the captured amount |
| `ESCROW_044` | 409 | The payment funded its order, or may still fund it |
| `ESCROW_045` | 409 | The payment is refunded through the escrow ledger |
| `ESCROW_046` | 409 | Another admin has claimed this leg |
| `ESCROW_047` | 409 | This Telebirr transaction ID is already recorded on another payout leg or on an unapplied payment's refund |
| `ESCROW_048` | 400 | Correction reason not 10 to 500 characters |
| `ESCROW_049` | 409 | Not a double escrow, or it changed since the page loaded |
| `ESCROW_INVALID_TRANSITION` | 409 / 422 | The escrow is not in a status that allows this (also the refund-scheduled and goods-on-the-way dispute refusals, told apart by `error.reason`: `refund_scheduled`, `goods_on_the_way`) |
| `ESCROW_VALIDATION` | 400 | A required field is missing or invalid (escrowId, trigger, disputedBy, reason length) |
| `AUTH_040` | 403 | Fresh sign-in needed for an amount at or above the step-up threshold |

The `EscrowFunction` header comment still says "ESCROW_001 through ESCROW_044"; codes up to `ESCROW_049` are in use.

Sources: `server/src/Functions/AdminFunction.cs`, `server/src/Functions/AdminFunction.DisputeEvidence.cs`, `server/src/Functions/EscrowFunction.cs`, `server/src/Services/EscrowService.cs`, `server/src/Services/EscrowService.ManualPayoutClaims.cs`, `server/src/Services/EscrowService.PayoutReferenceCorrection.cs`, `server/src/Services/EscrowService.DoubleEscrow.cs`, `server/src/Services/UnappliedPaymentService.cs`, `server/src/Helpers/AdminAuthHelper.cs`, `admin/src/i18n/en.json` (errors.*).

## 12. Admin FAQ

**Resolve a dispute in favour of the buyer**

1. Disputes, Open disputes. Open the dispute (do not use the quick button unless you are sure: it sends at once and cannot be undone).
2. Read the Timeline, Photos and Handoffs. Open the messages only if you need them; the read is logged.
3. Click **Buyer Wins**.
4. If the console asks "The order cannot follow this verdict as it is": the goods are on the way. Choose **Return the goods to the farmer** or **The buyer keeps the goods**, give a reason of 10 to 500 characters, and click **Record the verdict**. If neither fits, choose **Settle as it is**.
5. The verdict shows under Awaiting settlement until the next hourly run refunds the buyer. With live Telebirr the refund then appears in Manual Payouts: pay it in the portal and record it (next answer).

**Pay a farmer manually and record it**

1. Manual Payouts. Find the escrow (oldest first). Read the reason and any red warning.
2. Click **Claim**. You have 30 minutes; renew if you need more.
3. For `PAYOUT_NOT_SUPPORTED`: pay the amount shown to the phone shown in the Telebirr merchant portal. For `GATEWAY_REF_MISSING` or `GATEWAY_OUTCOME_UNKNOWN`: search the portal first for the gateway reference shown; pay only if it is not there.
4. Type the portal transaction ID and click **Mark as paid** (or **Record reference**), then confirm.
5. The last leg moves the escrow to completed (release) or refunded (refund) and the payee gets the "Payment sent" or "Refund sent" notification.

**A payment arrived for a cancelled order**

1. Unapplied Payments. The row reads "The order was cancelled" (`status_cancelled`).
2. Check that the payment did not fund the order (the server refuses with `ESCROW_044` if it did).
3. Refund it in the merchant portal. Then record it: payment order ID, refund transaction ID, the amount refunded, a reason. The amount must equal the captured amount when that is known.
4. If the refund transaction ID is refused as already recorded on a payout leg or on another order's refund, you copied the wrong ID from the portal: find the refund's own transaction there. If the leg named is the mistake, open its escrow and correct it there first.

**I recorded the wrong transaction ID on a leg**

Open the escrow page, Manual payouts card, **Correct reference**. Enter the right ID and why the old one is wrong. Nothing is paid or refunded; both IDs stay in the audit trail. If the right ID is refused with `ESCROW_047`, it is recorded on another leg: open that escrow and correct it there first. If it is recorded on the manual refund of an unapplied payment, that refund holds it and the console cannot correct a refund: escalate to engineering.

**Another admin claimed a leg I already paid**

Do not pay again. Contact the admin named in the message so the payment is recorded once, by whoever holds the claim, with your portal ID.

**Why can't the buyer open a dispute?**

Check in this order: the escrow is not `escrowed` (already disputed, decided, refunded, released, or held); the payment is in Manual Payouts (`ESCROW_038`); a refund is scheduled because the order was cancelled or rejected; more than 48 hours passed since the delivery was confirmed (`ESCROW_018`); the goods were never picked up (`ESCROW_041`, cancel instead); the buyer chose "Not delivered" while the goods are still on the road before the deadline. In the app the button also needs the delivery to be confirmed.

**Why is the verdict still not settled after an hour?**

Look at the escrow's audit trail. `dispute_verdict_mismatch`: the order cannot follow the verdict; record a disposition in Awaiting settlement. `dispute_settlement_blocked`: a read, cancel or restock failed; the alarm tells you the leg. A recorded `wait_for_delivery`: it waits for the delivery by design. With live Telebirr, a settled verdict waits in Manual Payouts. With fraud holds on, it may be `held`.

**Can I change a verdict I recorded by mistake?**

No. A recorded verdict cannot change (`ADMIN_010`). Until the money moves you can only change the disposition. If money must go the other way, escalate: there is no admin route that reverses a settled payout.

**A refund shows "Status changed since queueing" or a verdict conflict warning**

Do not pay. The escrow moved after the payout was queued (for example a delivery was confirmed, or a verdict was recorded the other way). Read the escrow history and talk to the parties first.

Sources: `admin/src/pages/DisputesPage.tsx`, `admin/src/pages/DisputeDetailPage.tsx`, `admin/src/pages/ManualPayoutsPage.tsx`, `admin/src/pages/UnappliedPaymentsPage.tsx`, `admin/src/components/escrows/CorrectReference.tsx`, and the server sources cited in sections 2 to 7.
