# Fraud Detection and Review

What this chapter covers: every fraud signal the server can raise and exactly what triggers it, how signals are stored and expire, how they add up to a user's risk score and tier, and what that tier blocks or holds.
It then walks through the Fraud Review screens of the admin console (the signal queue, the approve, reject and whitelist actions, the held escrow queue), the AI advisory reviewer, the related rate limits, what the affected farmer, trucker or buyer sees, the flags per environment, and a review procedure with an FAQ.

---

## 1. How the pieces fit together

1. A user does something: creates a listing or a trip, places or pays for an order, scans a QR code, sends a GPS check-in, cancels, disputes, or reads data over the REST API.
2. The server runs its normal rules. Some fraud rules refuse the action outright (a duplicate listing, too many listings in one hour, a forbidden role). Most only observe an action that already succeeded.
3. In both cases the server may write one **signal row** for one user into the fraud-signals table. Writing a signal never changes the answer the user gets. A failed signal write is logged and ignored.
4. Two scheduled jobs also write signals: the hourly relationship scan (order-cron) and, where it is switched on, the hourly AI advisory run.
5. Whenever the server needs it, it reads the user's signal rows of the last 30 days and computes a **risk score** and a **risk tier** (LOW, MEDIUM, HIGH, CRITICAL). The score is never stored and never sent to the user's app.
6. The tier is enforced in four places: payment step-up (MEDIUM, HIGH), refusal of new listings, trips, orders and payments (CRITICAL), the hourly settlement sweeps that hold an escrow for review (CRITICAL or a suspended party), and the payout gate that stops an automatic payout to a CRITICAL or suspended payee.
7. An admin reviews signals in **Fraud Review**. Approve clears a signal, whitelist clears it and mutes the user's soft signals for 30 days, reject confirms fraud and suspends the user. Held escrows are released or refunded by an admin with a written reason.

The risk tier in this chapter has nothing to do with the reputation tiers (good, warning, low, restricted) described in [chapter 08 Ratings and reputation](./08-ratings-and-reputation.md).

Sources: server/src/Services/FraudDetectionService.cs, server/src/Services/IFraudDetectionService.cs, server/src/Helpers/RiskGatePolicy.cs, server/src/Services/SettlementRiskGate.cs, server/src/Services/EscrowService.PayoutRiskGate.cs, server/src/Functions/AdminFunction.cs

---

## 2. Signal catalogue

### 2.1 The full table

Column meanings:

- **Weight**: points the signal adds to the risk score (section 5). Taken from `FraudDetectionService.SignalWeight`.
- **Severity**: the label Fraud Review shows. It is derived from the weight only: 20 or more is `high`, 10 to 19 is `medium`, below 10 is `low`. A weight 0 signal therefore shows as `low`.
- **Class**: `soft` signals are muted while the user has an active whitelist; `hard` signals always count (section 5.4). The admin console offers the Whitelist button on soft signals only.
- **On**: the user the row is written on.
- **Effect**: `refuses` means the action was refused and the row records the refusal. `records` means the action went ahead and the row is for review only.
- **Counted**: how repeats are counted in the score. `per hour` is one per signal type per UTC hour. `per entity` is once per order, delivery, trip, listing or escrow over the whole 30 day window. Caps are explained in section 5.3.

| Signal | Weight | Severity | Class | On | Effect | Counted | Live? |
|--------|--------|----------|-------|----|--------|---------|-------|
| `FRAUD_VELOCITY_EXCEEDED` | 15 | medium | hard | farmer (listings), buyer (escrow initiate) | refuses | per hour | live |
| `FRAUD_DUPLICATE_LISTING` | 20 | high | hard | farmer | refuses | per hour | live |
| `DUPLICATE_LOT` | 0 | low | soft | farmer | refuses | per hour | live |
| `PRICE_ANOMALY` | 10 | medium | soft | farmer | records (listing flagged) | per hour | live |
| `DUPLICATE_TRIP` | 0 | low | soft | trucker | refuses | per hour | live |
| `TRIP_SAME_DAY` | 0 | low | soft | trucker | records | per hour | live |
| `IDOR_CREATE_CONFLICT` | 40 | high | hard | any caller | refuses | per hour, uncapped | live |
| `ROLE_FORBIDDEN` | 25 | high | hard | any caller | refuses | per entity, cap 50 | live |
| `IMMUTABLE_FIELD_CHANGE` | 25 | high | hard | any caller | refuses | per entity, cap 50 | live |
| `QR_HANDOFF_FAILURE` | 5 | low | soft | trucker or buyer scanning | refuses | per entity | live |
| `TELEBIRR_PAYER_MISMATCH` | 0 | low | soft | buyer | records (payment applied) | per entity | live |
| `TELEBIRR_PAYER_REFUSED` | 5 | low | soft | buyer | refuses the payment | per entity | flag off everywhere |
| `STALE_VERSION_BURST` | 0 | low | soft | any caller | records | per entity | live |
| `SUSPENDED_TOKEN_USE` | 0 | low | soft | suspended user | refuses (AUTH_025) | per entity | live |
| `HANDOFF_FIELD_DROPPED` | 5 | low | soft | sender of a delivery update | records (field dropped) | per entity, cap 50 | live |
| `CONTACT_IN_TEXT_REFUSED` | 5 | low | soft | sender | refuses | per entity, cap 50 | live |
| `GPS_ANOMALY` (buyer row) | 25 | high | soft | buyer who confirms | records | per hour | live |
| `GPS_ANOMALY` (trucker row) | 25 | high | soft | trucker | records | per hour, attribution guard | behind `reputationPenalties` (off) |
| `PICKUP_NO_FIX` | 0 | low | soft | trucker | records | per hour | live |
| `GPS_JUMP` | 10 | medium | soft | trucker | records | per entity (trip) | live |
| `GPS_MOCKED` | 25 | high | soft | trucker, or sender of a handoff check-in | records | per entity | live |
| `IMPOSSIBLE_DELIVERY_TIME` | 15 | medium | soft | trucker | records | per entity, cap 50 | live |
| `AMOUNT_ANOMALY` | 10 | medium | soft | buyer | records | per entity, cap 50 | live |
| `NEW_ACCOUNT_LARGE_AMOUNT` | 10 | medium | soft | buyer | records | per entity, cap 50 | live |
| `KYC_THRESHOLD_STRUCTURING` | 20 | high | hard | buyer | records | per entity, cap 50 | live |
| `CANCEL_AFTER_FUND_RATE` | 15 | medium | soft | farmer or trucker | records | per entity, cap 50 | live |
| `DISPUTE_RATE` | 10 | medium | soft | buyer | records | per entity, cap 50 | live |
| `SELF_TRADE` | 40 | high | hard | buyer and farmer | records | per entity, uncapped | live |
| `SHARED_DEVICE_TRADE` | 25 | high | soft | buyer and farmer | records | per entity, group cap 50 | live |
| `REPEATED_PAIR` | 5 | low | soft | buyer and farmer | records | per entity, group cap 50 | live |
| `CONTACT_THEN_TRANSPORT_CANCEL` | 10 (default) | medium | hard | buyer | records | per hour | live |
| `TRANSPORT_CANCEL_REPEAT` | 0 | low | hard | buyer, farmer | records | per hour | live |
| `ORDER_ROUTE_MISMATCH` | 0 | low | soft | buyer | records | per hour | live |
| `CHAT_CONTACT_BEFORE_DELIVERY` | 0 | low | soft | message sender | records | per hour | live |
| `NO_SHOW` | 15 | medium | hard | farmer or trucker | records | per entity, group cap 50 | behind `reputationPenalties` (off) |
| `DELIVERY_OVERDUE` | 25 | high | hard | trucker | records | per entity, group cap 50 | behind `reputationPenalties` (off) |
| `BUYER_DECLINE_PATTERN` | 10 | medium | soft | buyer | records | per entity, cap 50 | behind `reputationPenalties` (off) |
| `REPUTATION_REPEAT_RESTRICTION` | 0 | low | hard | penalised party | records | per hour | behind `reputationPenalties` (off) |
| `AI_ADVISORY` | 0, 3, 6 or 10 | low or medium | advisory | reviewed user | records | per hour, capped at 10 total | on in dev only |
| any other type (`FRAUD_REJECTED`, `UNKNOWN`, future types) | 10 (default) | medium | hard | caller | depends | per hour | fallback |

"Live" means the code path runs in every environment today. Where a flag is named, the row is only written when that flag is on (section 11).

Sources: server/src/Services/FraudDetectionService.cs (SignalWeight, IsSoftSignal, CountsOncePerEntity, IsCappedRejectType, IsPatternSignal, IsReliabilitySignal, IsCappedRelationshipType, SignalSeverity), server/src/Services/RiskScoreCalculator.cs (CapOf, CapKeyOf), admin/src/pages/FraudReviewPage.tsx (SOFT_SIGNAL_TYPES)

### 2.2 Listing and trip creation (farmer, trucker)

These run inside `/sync` when a farmer creates a crop listing or a trucker creates a trip. On a crop create the order is: phone number in text check, then the CRITICAL risk check (section 6.1), then the checks below. A create whose id already exists (an honest re-sent create) skips the fraud checks and is answered as a conflict instead.

**`FRAUD_VELOCITY_EXCEEDED` (listings).** The server keeps a counter per farmer per UTC clock hour (key `FRAUD_LISTING#{farmerId}#{yyyy-MM-ddTHH}`) in the rate-limits table. The counter goes up by 1 after each listing that was actually saved, and expires after 3,600 seconds. Before a create, if the counter is already 5 or more, the create is refused with `FRAUD_VELOCITY_EXCEEDED: Maximum 5 listings per hour exceeded.` The window is the calendar hour in UTC, not a rolling 60 minutes: a farmer who lists 5 times at 10:55 UTC can list again at 11:00 UTC.

**`FRAUD_DUPLICATE_LISTING` (price band).** The server reads the farmer's own listings created in the last 1 hour that are not deleted. If one has the same crop type and a price within 5% of the new price (difference divided by the old price, at most 0.05), the create is refused with `FRAUD_DUPLICATE_LISTING: A similar listing already exists. Please update your existing listing instead.` An old listing with price 0 is skipped. Example: old listing 40 ETB/kg, new listing 41.50 ETB/kg: difference 1.50 / 40 = 3.75%, refused. New listing 43 ETB/kg: 7.5%, allowed by this check.

**`DUPLICATE_LOT` (weight 0).** If the price band passed, the server checks whether the farmer already has an active listing of the same lot, at any price and any age. Same lot means all of: the same crop type, a status of `available` or `reserved` (or no status, which old rows have), not deleted, exactly the same quantity, the same woreda (ignoring case and outer spaces), and, when both listings carry a map point, points at most 1.0 km apart. It looks at the newest 100 listings of that crop type (up to 3 pages of the farmer index). The refusal uses the same wire code and message as above (`FRAUD_DUPLICATE_LISTING`), but the signal written is `DUPLICATE_LOT` with weight 0, because honest farmers list the same harvest size again while an old listing is still open. If quantity or woreda cannot be read, this check is skipped.

**`PRICE_ANOMALY` (flag only).** The server reads up to the newest 50 listings of the same crop type from all farmers (not deleted). With fewer than 5 prices it does nothing. Otherwise:

| Step | Value |
|------|-------|
| Centre | median of the prices |
| MAD | median of the absolute differences from that median |
| Spread | the larger of 1.4826 times MAD and 10% of the median |
| Unusual | the new price is more than 3 spreads away from the median |

The listing is still created, but stored with `isFlagged: true` and `flagReason: PRICE_ANOMALY`, and the signal is written. Worked example: median 50 ETB/kg, MAD 2. 1.4826 x 2 = 2.97; 10% of 50 = 5; spread = 5. The band is 50 plus or minus 15, so 35 to 65 ETB/kg. A listing at 70 ETB/kg is flagged; one at 64 is not.

**`DUPLICATE_TRIP` (weight 0, refuses).** On a trip create the server reads the trucker's trips that are `open` or `matched` and not deleted (up to 3 pages). A trip on the same Ethiopia calendar day of departure, with the same from and to woreda (ignoring case and outer spaces) and the same vehicle, is a duplicate. Same vehicle means the plates are equal after removing everything but letters and digits and upper-casing, or either plate is missing. Before refusing, the server re-reads that trip from the table with a strongly consistent read, so a trip cancelled earlier in the same sync batch does not block. The refusal is `FRAUD_DUPLICATE_LISTING: You already have a trip on this route on that day. Please update your existing trip instead.` If the check cannot run (unreadable departure date, failed read), the trip is created anyway.

**`TRIP_SAME_DAY` (weight 0, flag only).** If no duplicate was found but another open or matched trip of the same trucker departs the same Ethiopia day (another route or another plate), the trip is created and this signal is written after the write. Truckers who chain legs or own two trucks do this honestly.

Sources: server/src/Services/FraudDetectionService.cs (CheckListingCreationAsync, PriceBand, IsSameLot, CheckTripCreationAsync, TripOverlapOf, SameVehicle, RecordListingCreatedAsync), server/src/Functions/SyncFunction.cs (crop create path), server/src/Functions/SyncFunction.ListingGuards.cs (ListingLotOf, CheckTripCreationFraudAsync)

### 2.3 Payment velocity (buyer)

**`FRAUD_VELOCITY_EXCEEDED` on `POST /escrow/initiate`.** A counter per buyer per UTC clock hour (key `FRAUD_PAYMENT#{userId}#{yyyy-MM-ddTHH}`, 3,600 second life). If it is already 5 or more, the request is refused `429 ESCROW_011` ("Maximum 5 payment initiations per hour exceeded.") and the signal is written on the buyer with the request's delivery id as the entity (entity type `escrow`).

`POST /escrow/order-checkout` applies the same limit with the same counter and the same `429 ESCROW_011`, but writes **no** signal. On that route every checkout attempt that reached Telebirr counts toward the limit (a refused one with `ESCROW_013` included); returning an already open checkout does not.

Sources: server/src/Services/FraudDetectionService.cs (CheckPaymentVelocityAsync, RecordPaymentInitiatedAsync), server/src/Functions/EscrowFunction.cs (HandleInitiateAsync, HandleOrderCheckoutAsync)

### 2.4 Refusal signals (any role)

These record requests that a normal, current app never sends. Each is written on the authenticated caller. Inside one `/sync` batch, the server attempts at most one row per user and signal type.

**`IDOR_CREATE_CONFLICT` (40).** A crop, trip, order or delivery create whose id already belongs to a row the caller does not own and is not a party to. Create ids are generated on the device, so naming someone else's id is a probe. The answer is a conflict that echoes nothing. The owner's own retry is not a source. Counted every hour, never capped: probes in three different hours reach 120, CRITICAL.

**`ROLE_FORBIDDEN` (25).** Written when a role gate, an id binding or a party check refuses the request. Sources in `/sync`: the role gates on crops, trips, orders, buyer intents, ratings and listing reports (only when the token carries a role claim; a token without it writes nothing); a create whose `farmerId`, `truckerId`, `buyerId`, `raterId` or `senderId` is not the caller; an update, delete, cancel or dispute of a row the caller is not a party to; delivery and order transitions by the wrong role; drop-off notes, delivery locations, handoff check-ins, drop-off check-ins, delivery photos and commitment answers by a non-party. On REST: `ESCROW_025` on `/escrow/initiate` and `/escrow/order-checkout` (a non-buyer role asked to pay); a farmer's `GET /crops?farmerId=` naming another farmer; a trucker's `GET /trips?truckerId=` naming another trucker; `GET /orders` and `GET /deliveries` with a party filter naming another user; `GET /deliveries/{id}` and `GET /messages/{id}` by a non-party; `GET /match` by a role other than buyer; `POST /crops/{id}/photos` by a farmer for another farmer's listing (the listing as the entity); `POST /deliveries/{id}/photos` by a non-party (the delivery as the entity). Not sources, because the apps send them for honest users after an admin role change: the crop photo upload by a role other than farmer, and `GET /intents` by a role other than buyer. A party of a delivery asking for another party's photo writes nothing either, as at the photo attach. An admin caller never writes this signal. On the REST reads, an id longer than 64 characters or containing anything other than letters, digits, `-`, `_`, `:` and `.` is stored as `unreadable-id`.

**`IMMUTABLE_FIELD_CHANGE` (25).** An update that tries to change an identity or money field of a crop, trip, delivery or order (for example the owner id or a price on a funded order), or an order update whose echoed `orderId` names a different order. Re-sending an unchanged value is not a source.

**`QR_HANDOFF_FAILURE` (5).** A pickup or delivery scan refused with `DELIVERY_NONCE_MISMATCH`, `DELIVERY_NONCE_REPLAY`, or `DELIVERY_NONCE_MISSING` while a code is on record; also a typed handoff code refused with `DELIVERY_CODE_MISMATCH` or `DELIVERY_CODE_LOCKED`. Written on the person who scanned or typed.

**`TELEBIRR_PAYER_MISMATCH` (0) and `TELEBIRR_PAYER_REFUSED` (5).** In the Telebirr webhook, after the signature is verified: the paying wallet differs from the buyer's registered phone. The buyer id comes from the server's own escrow or checkout row. If `TELEBIRR_REQUIRE_PAYER_MATCH` is off (the default everywhere), the payment is applied and the weight 0 row is written. If it is on, the payment is refused and the weight 5 row is written. A buyer whose row or phone cannot be read gets no row.

**`STALE_VERSION_BURST` (0).** The 10th update or delete version conflict inside one `/sync` batch. Fewer conflicts write nothing. Offline phones conflict honestly.

**`SUSPENDED_TOKEN_USE` (0).** The refresh endpoint refused a suspended user's refresh token with `AUTH_025`. The app does this on its own after a suspension.

**`HANDOFF_FIELD_DROPPED` (5).** A delivery create or update carried a handoff field its status does not write: `gpsPickup` without status `pickedUp`, `gpsDropoff` without `delivered`, or `disputeReason` without `disputed`. The field is silently dropped (not refused) and the rest of the operation proceeds.

**`CONTACT_IN_TEXT_REFUSED` (5).** A `/sync` operation refused because a phone number was typed into text other users read before contact opens: `CROP_CONTACT_IN_TEXT`, `TRIP_CONTACT_IN_TEXT`, `ORDER_CONTACT_IN_TEXT` (drop-off note) or `AUTH_027` (profile edit). The app checks the same rule in its forms, so this usually means an old app build or a change queued before the rule. The description names the fields, never the number.

Sources: server/src/Functions/SyncFunction.cs (RefuseWithSignalAsync, RoleGateSignal, TryRecordFraudSignalAsync, StaleVersionBurstThreshold, DropOtherHandoffFieldsAsync, RecordContactInTextRefusalAsync), server/src/Helpers/ReadRefusalSignal.cs, server/src/Functions/{CropFunction,TripFunction,OrderFunction,DeliveryFunction,MessageFunction,MatchFunction,EscrowFunction,RefreshFunction,TelebirrWebhookFunction}.cs

### 2.5 Delivery handoff and GPS (trucker, buyer)

**`GPS_ANOMALY` on the buyer (25, live).** When a buyer confirms a delivery (`delivered`), the server compares the pickup point and the drop-off point with the trip's from and to woreda (Rule 4). It flags when the trip crosses woredas but the two points are less than 1.0 km apart, or when the two points are identical (within 0.0001 degrees). If either point is missing the check is skipped (GPS is optional in rural areas). The delivery is still confirmed, stored with `gpsAnomalyFlag: true`, and the row goes on the confirming buyer, whose phone sent the drop-off coordinates.

**`GPS_ANOMALY` on the trucker (25, behind `reputationPenalties`).** With that flag on, the server also judges the trucker from the trucker's own check-ins between pickup and confirmation (a truck that never left the pickup, the last road check-in at most the hourly cadence plus 30 minutes old). It is written through the **attribution guard** because another user's action (the buyer's confirm) caused it: at most one row per delivery, one per buyer and trucker pair, and two per trucker from all buyers in 30 days. So buyers alone can push a trucker to 50 at most (MEDIUM). Never for a self-pickup.

**`PICKUP_NO_FIX` (0).** A trucker's `pickedUp` that carried no `gpsPickup`. The pickup is accepted. Not written for self-pickups.

**`GPS_JUMP` (10).** A live-trip check-in and the trip's check-in just before or just after it (by capture time) are more than 1.0 km apart at more than 130 km/h. Only check-ins with an accuracy of 1,000 m or better are compared. On the trucker, the trip as the entity, counted once per trip.

**`GPS_MOCKED` (25).** A live-trip check-in the phone flagged as a mock location (a location-faking app). On the trucker, the trip as the entity. Also written when a handoff check-in (arrival, crops ready, drop-off) is sent flagged as mocked: on whoever sent it (trucker, farmer or self-pickup buyer), the order as the entity. Counted once per trip or order.

**`IMPOSSIBLE_DELIVERY_TIME` (15).** After a `delivered` write that has a trucker (not a self-pickup). The pickup side (point, `pickedUpAt`, and `pickupCapturedAt`, the time the trucker's phone took the scan) comes from the row as stored before the confirm. The drop-off side is the buyer's drop-off point and the server's `confirmedAt`. Rules:

| Rule | Value | Override |
|------|-------|----------|
| Minimum distance between the two points | 5 km | `FRAUD_DELIVERY_MIN_KM` |
| Fastest believable speed | 120 km/h | `FRAUD_MAX_DELIVERY_KMH` |
| Trip time | the longer of `confirmedAt` minus `pickedUpAt` and `confirmedAt` minus `pickupCapturedAt` | none |
| A phone capture time is trusted when | at most 5 minutes after it reached the server and at most 30 days old | none |
| Points at latitude 0, longitude 0 | ignored (a phone without a fix) | none |

It fires when the trip time is shorter than distance / 120 km/h. Then, so a buyer cannot frame a trucker with a fake drop-off point, the drop-off point is replaced by a point the trucker controls whenever that point is nearer the pickup: the trucker's own drop-off check-in (only with `dropoffClassification` on, which is off everywhere, and never a check-in whose fix the phone flagged as a mock location), otherwise the trip's destination point. With neither, no row is written. Example: pickup and drop-off 60 km apart, confirmed 20 minutes after pickup. At 120 km/h, 60 km needs 30 minutes, so the row is written on the trucker with the delivery as the entity (provided the trip's destination is also at least that far).

Sources: server/src/Services/FraudDetectionService.cs (GpsConsistency, RecordAttributedSignalAsync, AttributedPerSourceCap, AttributedPerTargetCap), server/src/Functions/SyncFunction.cs (delivery update path, TryRecordGpsAnomalySignalAsync, TryRecordDeliveryPatternSignalsAsync, DeliveryTimeHitsAsync, GpsAnomalyOnTrucker), server/src/Functions/SyncFunction.TruckerGpsEvidence.cs, server/src/Helpers/TruckerGpsEvidence.cs, server/src/Functions/SyncFunction.AbuseFlags.cs (TryRecordPickupWithoutFixAsync), server/src/Functions/SyncFunction.CheckInEffects.cs (CheckInFraudSignalsAsync), server/src/Helpers/CheckInEffects.cs (JumpKmh, JumpMinKm, MaxAccuracyM), server/src/Functions/SyncFunction.HandoffCheckIn.cs (RecordMockedCheckInAsync), server/src/Services/TransactionPatternRules.cs (ImpossibleDeliveryTime, BoundedDropoff, PlausibleCaptureTime)

### 2.6 Transaction patterns (buyer, farmer, trucker)

These observe a write that already succeeded and never refuse. They read the user's own recent history on an existing index: newest first, at most 2 pages of 50 rows (`FRAUD_PATTERN_MAX_PAGES`), back to 90 days (`FRAUD_PATTERN_WINDOW_DAYS`). A failed read writes nothing.

| Signal | When it is checked | Fires when (defaults) | Overrides |
|--------|-------------------|------------------------|-----------|
| `AMOUNT_ANOMALY` | buyer's order moves to `payment_submitted` | the buyer has at least 5 earlier verified payments, and this amount is above their mean plus 3 sample standard deviations, and also at least 2 times the mean | `FRAUD_AMOUNT_SIGMA` (1 to 10), `FRAUD_AMOUNT_MIN_SAMPLES` (2 to 100), `FRAUD_AMOUNT_MIN_MULTIPLE` (1 to 100) |
| `NEW_ACCOUNT_LARGE_AMOUNT` | same payment | amount of 5,000 ETB or more from an account created less than 7 days ago; not written when the same payment is `KYC_THRESHOLD_STRUCTURING` | `FRAUD_NEW_ACCOUNT_LARGE_ETB`, `FRAUD_NEW_ACCOUNT_DAYS` (0 turns it off) |
| `KYC_THRESHOLD_STRUCTURING` | same payment | buyer is not Fayda-verified; this amount is from 9,000 to 10,000 ETB inclusive (90% of the 10,000 ETB Fayda threshold); this payment plus the buyer's verified payments in that band in the last 30 days make 3 or more | `FRAUD_KYC_BAND_PERCENT` (50 to 99), `FRAUD_KYC_BAND_REPEATS` (2 to 50), `FRAUD_KYC_BAND_WINDOW_DAYS` |
| `CANCEL_AFTER_FUND_RATE` | a farmer's at-fault cancel of an accepted funded order; a trucker's drop-out or trip cancel that takes transport from paid orders | the party's funded orders in 90 days (the ones just cancelled included) are 5 or more and the party cancelled 30% or more of them | `FRAUD_CANCEL_RATE_PERCENT`, `FRAUD_CANCEL_RATE_MIN_ORDERS` |
| `DISPUTE_RATE` | a buyer's dispute that froze the money (`/sync` delivery dispute or `POST /escrow/dispute`) | the buyer's escrows in 90 days that held money (this one included) are 5 or more and the buyer disputed 30% or more | `FRAUD_DISPUTE_RATE_PERCENT`, `FRAUD_DISPUTE_RATE_MIN_ORDERS` |

Entity: the order for the payment rules and the farmer cancel; the trip for a trip cancel; the escrow for the dispute rate. A single trip cancel that drops 5 or more paid orders can fire `CANCEL_AFTER_FUND_RATE` on its own (each of those buyers lost transport they paid for). None of these override variables is set in `infra/`, so the defaults apply in every environment.

Worked example (structuring): a buyer without Fayda paid 9,400 ETB on 3 November and 9,800 ETB on 12 November (both verified). On 20 November they submit 9,950 ETB. Count = 1 + 2 = 3, which reaches 3: `KYC_THRESHOLD_STRUCTURING` (20) is written on the buyer.

Sources: server/src/Services/TransactionPatternRules.cs (TransactionPatternSettings, AmountAnomaly, NewAccountLargeAmount, KycThresholdStructuring, CancelAfterFundRate, DisputeRate), server/src/Services/TransactionPatternService.cs, server/src/Helpers/KycPolicy.cs (FaydaThresholdEtb), server/src/Functions/SyncFunction.cs (TryRecordPatternSignalsAsync), server/src/Functions/SyncFunction.Commitments.cs, server/src/Functions/EscrowFunction.cs (TryRecordDisputeRateAsync)

### 2.7 Relationship scan (buyer and farmer)

An hourly job (order-cron, action `relationship_patterns`, EventBridge rule `{prefix}-order-cron-relationship-patterns`, every 1 hour) looks for trades between linked accounts.

1. It reads orders created in the last 48 hours (`FRAUD_RELATIONSHIP_LOOKBACK_HOURS`, 1 to 168) in every status that can hold a verified payment: `funded`, `accepted`, `pickup_confirmed`, `in_transit`, `delivered`, `disbursing`, `settled`, awaiting transport, `disputed`, `dispute_resolved`, `cancelled`, `rejected`.
2. It keeps those with `paymentVerifiedAt`, at most 1,000 (`FRAUD_RELATIONSHIP_MAX_ORDERS`). Past the cap it logs `FRAUD_RELATIONSHIP_SCAN_TRUNCATED`.
3. For each order it reads the buyer's and the farmer's user rows and the buyer's order history.

| Signal | Fires when | Written on |
|--------|-----------|------------|
| `SELF_TRADE` (40, hard) | the buyer and the farmer are the same user id, or their user rows carry the same phone number or the same Fayda ID | both parties (once if the same id) |
| `SHARED_DEVICE_TRADE` (25, soft) | not a self-trade, the farmer did not decline the order, and the two accounts have signed in on at least one common install (`knownDevices`, the `X-Device-Id` of each sign-in) | both |
| `REPEATED_PAIR` (5, soft) | the order completes 3 or more funded orders, accepted by the farmer, between this buyer and farmer, created in the 7 days ending at this order's creation (`FRAUD_PAIR_MIN_ORDERS` 2 to 100, `FRAUD_PAIR_WINDOW_DAYS` 1 to 90) | both |

The order is the entity. Because an order stays in the 48 hour lookback for many runs, the job checks first whether the user already has a row of that type on that order (any review status, an approved one included), and writes nothing in that case. If the job already wrote the same user and type in this run, the second hit waits for the next run (the hourly write limit would drop it). The descriptions name user ids and the order, never a phone number, Fayda ID or device id.

The same identity and device check is also used, with no signal, when a rating is submitted: a rating from a linked account (same phone, same Fayda ID, or a shared install) stays out of the ratee's stored rating average.

Sources: server/src/Services/RelationshipPatternRules.cs, server/src/Services/RelationshipPatternService.cs, server/src/Functions/SyncFunction.AbuseFlags.cs (RatingLinkedAccountsReasonAsync), infra/lib/stacks/api-stack.ts (order-cron relationship rule)

### 2.8 Contact, chat and transport cancels (buyer)

**`CONTACT_THEN_TRANSPORT_CANCEL` (default weight 10, hard).** A buyer cancels an order after a transport failure while contact with the farmer was open (money held, farmer accepted, no admin refund flag). The cancel refunds the buyer in full, which is also how a trade agreed off the platform would end. Only the buyer's cancel is a source. Its type has no entry in the weight table, so it takes the default weight of 10, hard, counted once per hour, not capped.

**`TRANSPORT_CANCEL_REPEAT` (0, hard).** Right after such a cancel, the server counts the buyer's orders created in the last 30 days that the buyer cancelled the same way (status `cancelled`, cancelled by the buyer, the pickup deadline cancel reason, the farmer had accepted, and no admin refund or dispute override), plus this order and any others in the same sync batch. From the 3rd such order, a row is written with the count and up to 10 order ids in the description. It is counted from the orders, not from earlier signal rows, so it still appears after an admin approved the earlier cancels. A retried cancel of the same order writes no second row. Weight 0: it never changes the score.

The same cancel also counts the farmer's side: the farmer's orders created in the last 30 days that their buyers (the same buyer or different ones) cancelled the same way, plus this order and the batch's. From the 3rd such order, a `TRANSPORT_CANCEL_REPEAT` row is written on the farmer too, the order as the entity, its description starting "Buyers cancelled N of this farmer's orders" and naming up to 10 order ids. It shows a farmer whose handoffs keep failing after contact opened (a refused handoff, or a trade moved off the platform), also when each buyer is different. A trucker who never came causes the same cancels, so open the orders before you reject: the row is review only and never changes the farmer's score.

**`ORDER_ROUTE_MISMATCH` (0).** A buyer created an order on a trip whose from-woreda matches neither the listing's woreda nor its location name (compared ignoring case and extra spaces). Nothing is refused because place names are typed freely.

**`CHAT_CONTACT_BEFORE_DELIVERY` (0).** A message on an order or delivery thread contains a phone number while the order is not yet `delivered`, `disputed`, `dispute_resolved`, `disbursing` or `settled`. The message is stored as sent (contact is open by design after the farmer accepts). At most one row per order and sender in 30 days; the row never contains the message text.

Sources: server/src/Functions/SyncFunction.cs (ProcessTransportFailureCancelAsync, RecordTransportCancelRepeatAsync, MaxListedRepeatOrders), server/src/Helpers/ContactReveal.cs (TransportCancelSignal, IsOpen), server/src/Services/TransactionPatternService.cs (BuyerTransportCancelsAfterContactAsync, FarmerTransportCancelsAfterContactAsync), server/src/Functions/SyncFunction.cs (RecordFarmerTransportCancelRepeatAsync), server/src/Functions/SyncFunction.AbuseFlags.cs

### 2.9 Reputation hooks (behind `reputationPenalties`, off everywhere)

When the reputation system records an event (only while `reputationPenalties` is on), `ReputationFraudHooks` may write these signals right after the event is saved. Each hook is best effort: a failure logs `REPUTATION_FRAUD_HOOK_FAILED hook=<reliability|buyer_decline|repeat_restriction>` and the event stands. The `reputation-fraud-hook-failed` alarm counts those lines.

**`NO_SHOW` (15) and `DELIVERY_OVERDUE` (25).** A `NO_SHOW` or `DELIVERY_OVERDUE` reputation event that cost the party points (a policy of 0 points writes nothing). On the penalised farmer or trucker, the order as the entity. A farmer no-show that rests on another party's check-in (the trucker or self-pickup buyer) goes through the attribution guard of section 2.5. The two share one cap of 50.

**`BUYER_DECLINE_PATTERN` (10).** When a decline or an expiry is recorded, the server counts the buyer's paid orders created in the last 30 days (`buyerDeclineSignalDays`) that a farmer or trucker declined or let expire. It fires when the count reaches 3 (`buyerDeclineSignalCount`) and the declines came from at least 2 different farmers or truckers. On the buyer, the order as the entity.

**`REPUTATION_REPEAT_RESTRICTION` (0, hard), FUP-200.** Added in commit d9f57e84. Exactly:

1. A reputation event with points is recorded and it starts a new `points` restriction. That happens when the penalty leaves the party's active points at `restrictAt` (default 10) or more and no restriction is active; the restriction lasts `restrictionDays` (default 14).
2. The server looks, in the reputation rows it already loaded for that record (no extra read), for an earlier restriction with cause `points` whose start lies within `repeatWindowDays` before the new start. Default 365 days, allowed range 30 to 730. It does not matter whether that earlier restriction ended or was lifted. Rows are kept about 400 days, so an older restriction is not seen.
3. Restrictions with cause `delivery_overdue` and restrictions set by an admin neither start a repeat nor count as the earlier one.
4. The check runs after any good-conduct credit has been spent: a penalty that a held credit earned back starts no restriction, so it writes no row.
5. If there is an earlier one, the hook first checks that the party has no row of this type on this restriction yet, then writes `REPUTATION_REPEAT_RESTRICTION` on the penalised party. The entity is the new restriction's event id, entity type `reputation_restriction`. The description reads: "The `{party}` was restricted for reputation points again on `{day}`. An earlier points restriction began on `{day}` (`{status}`), within the 365 day repeat window." It names the role, never the person or phone.
6. Weight 0, so the score does not move. It is hard, so Fraud Review shows no Whitelist button. Approve closes it; Reject suspends the user like any reject. There is no transaction timeline link because the entity is not an order.

Sources: server/src/Services/ReputationFraudHooks.cs, server/src/Services/ReputationService.cs (RecordPlan, repeat check), server/src/Helpers/ReputationPolicy.cs (StartsPointsRestriction, EarlierPointsRestriction), server/src/Helpers/ReputationPolicySettings.cs (RestrictAt, RestrictionDays, RepeatWindowDays, BuyerDeclineSignalCount, BuyerDeclineSignalDays), server/src/Services/TransactionPatternRules.cs (BuyerDeclinePattern, BuyerDeclineMinParties), commit d9f57e84

### 2.10 AI advisory and rows that are not signals

**`AI_ADVISORY`.** Written by the hourly AI advisory run (section 8). One row per reviewed user per UTC day, weight by the model's concern: `none` 0, `low` 3, `medium` 6, `high` 10, never above `RISK_ADVISORY_CAP` (10). It appears in the queue as a pending signal labelled "AI advice".

The fraud-signals table also holds rows that never appear in Fraud Review:

| Row | Key | What it does |
|-----|-----|--------------|
| `CLEAN_DELIVERY` credit | `recordType: credit` | minus 5 per party after an automatic release of a trade with no dispute, no hold and no signal on its order, delivery or escrow; also when an admin records the manual payout of such a release. Lowers the score by at most 30 in total (`RISK_CREDIT_CAP`) |
| Whitelist | `~whitelist`, `recordType: whitelist` | the user's one whitelist, with `whitelistUntil` |
| Attribution slot | `!attr#{type}#source#{sourceUserId}` and `!attr#{type}#slot#{n}` | enforce the attribution guard's caps for 30 days; expire a day later |

Sources: server/src/Services/FraudAdvisory.cs (WeightFor, DayKey), server/src/Services/CleanDeliveryCreditService.cs (CreditWeight), server/src/Services/FraudDetectionService.cs (RecordTypeCredit, RecordTypeWhitelist, WhitelistSignalKey, AttributionSlotPrefix, TryClaimSlotAsync)

---

## 3. How a signal row is stored

Table: `wereda-connect-{env}-fraud-signals`. Partition key `userId`, sort key `signalKey`. DynamoDB TTL on `expiresAt`. One index, `StatusCreatedAtIndex` (partition `status`, sort `createdAt`), which only signal rows enter because only they have a `status`.

| Attribute | Value |
|-----------|-------|
| `userId` | the user the signal is about |
| `signalKey` | `{start of the UTC hour, ISO 8601}#{signalType}`, for example `2026-11-30T09:00:00.0000000Z#GPS_JUMP` |
| `recordType` | `signal` (rows written before this field existed have none and still count as signals) |
| `signalId` | base64url of `{userId}|{signalKey}`: the id the admin API uses |
| `signalType`, `weight`, `severity` | from the catalogue at write time |
| `description` | server text; never a phone number or message body |
| `status` | `pending` at write |
| `entityType`, `entityId` | what the signal is about (`crop`, `trip`, `order`, `delivery`, `escrow`, `user`, `message`, `match`, `reputation_restriction`, and others) |
| `sourceUserId` | only on a row written onto another user by the attribution guard |
| `createdAt` | exact write time |
| `expiresAt` | write time plus 30 days (Unix seconds) |

Rules that keep the table small and the score fair:

1. **One row per user, type and UTC hour.** The put is conditional on the key not existing. A second signal of the same type for the same user in the same hour is silently dropped, even if it concerns a different order. Fraud Review says so: "One row stands for every refusal of its type in one hour. The time shown is the first one."
2. **One attempt per batch.** Inside one `/sync` batch, the server tries at most one write per user and type.
3. **Already-seen check.** The relationship scan, the repeat restriction hook, the transport cancel repeat and the chat contact flag first query the user's last 30 days for a row of the same type and entity, in any review status. If there is one (or the partition is too big to tell), nothing is written.
4. **Attribution guard.** A row written onto a user because of someone else's action (trucker `GPS_ANOMALY`, a farmer `NO_SHOW` resting on another party's check-in) is limited to one per entity, one per source and target, and two per target in 30 days. Skipped writes log `FRAUD_ATTRIBUTED_SIGNAL_SKIPPED signalType=... reason=...`.
5. Every row written logs `{"event":"FRAUD_SIGNAL_RECORDED","signalType":"...","entityType":"..."}` for the signal metrics.

Sources: server/src/Services/FraudDetectionService.cs (PutSignalAsync, HasSignalAsync, RecordAttributedSignalAsync, BuildSignalId, SignalRecordedLine), infra/lib/stacks/database-stack.ts (FraudSignalsTable, StatusCreatedAtIndex, TTL), server/src/Functions/SyncFunction.cs (TryRecordFraudSignalAsync)

---

## 4. Signal lifecycle

| From | To | Triggered by | Effect on score |
|------|----|--------------|-----------------|
| (nothing) | `pending` | a rule writes the row | counts (unless muted by whitelist, section 5) |
| `pending` | `reviewed`, resolution `approve` | admin Approve | stops counting; for per-entity types, every row of that entity stops counting |
| `pending` | `reviewed`, resolution `whitelist` | admin Whitelist | stops counting; the user's soft signals are muted until `whitelistUntil` |
| `pending` | `reviewed`, resolution `reject` | admin Reject | keeps counting; user suspended (`fraud_confirmed`) |
| `reviewed` | `reviewed` with another resolution | the admin action API called again on the same signal | as for the new resolution. The console hides the buttons on reviewed rows, but the API accepts a change of mind and records a new outcome label |
| any | gone | DynamoDB TTL after `expiresAt` (30 days after creation) | already outside the score window |

Retention: signal rows live 30 days. The whitelist row expires at `whitelistUntil`. The Reviewed tab therefore only shows decisions on signals of the last 30 days ("No reviewed signals in the last 30 days"). Each decision is also written permanently to the transaction audit (action `fraud_approve`, `fraud_reject` or `fraud_whitelist`) and as an outcome label for later analysis (section 8.3).

If a signal has already expired when Reject is pressed, the answer is `404 ADMIN_006` and nobody is suspended. If it expires while the request runs (after it was read, before the review is stamped), the suspension still happens; the answer adds "The signal had expired and was removed before its review could be recorded on it."

Sources: server/src/Functions/AdminFunction.cs (HandleFraudActionAsync, LabelFraudDecisionAsync, CarriesDecision), server/src/Services/RiskScoreCalculator.cs (Add)

---

## 5. Risk score

### 5.1 When the score is computed

The score is computed on demand, never stored: at the user gates in `/sync` and the escrow routes, in each hourly settlement sweep, at every system payout, on each Fraud Review page (one score per user shown), in the AI advisory run and in the payout delay at delivery confirm. A sync batch or sweep reads each user once (`RiskScoreMemo`).

### 5.2 The formula, step by step

1. Read the user's rows with `signalKey` in the last 30 days (`RISK_WINDOW_DAYS`), newest first, at most 2 DynamoDB pages (`RISK_MAX_PAGES`).
2. Skip any signal row with resolution `approve` or `whitelist`. A `reject` keeps counting.
3. If the user has an active whitelist, skip soft signals.
4. Deduplicate: per-entity types count once per (type, entity) over the window; all other types once per (type, UTC hour). The newest row wins.
5. Use the row's stored `weight` (negative values count as 0).
6. Apply caps (5.3).
7. Add `AI_ADVISORY` weights separately, capped at 10 (`RISK_ADVISORY_CAP`).
8. Add credits (negative), floored at minus 30 (`RISK_CREDIT_CAP`).
9. **Score** = the larger of 0 and (signal weights + advisory + credits).
10. **Enforcement score** = the larger of 0 and (score minus advisory). AI advice never makes a user CRITICAL.

| Tier | Rule (inclusive) |
|------|------------------|
| CRITICAL | enforcement score 100 or more (`RISK_TIER_CRITICAL`), or the read was truncated |
| HIGH | score 60 or more (`RISK_TIER_HIGH`) |
| MEDIUM | score 30 or more (`RISK_TIER_MEDIUM`) |
| LOW | below 30 |

A full score of 100 or more with an enforcement score below 100 is HIGH.

### 5.3 Caps

| Cap | Types | Default |
|-----|-------|---------|
| Reject type cap, per type | `ROLE_FORBIDDEN`, `IMMUTABLE_FIELD_CHANGE`, `HANDOFF_FIELD_DROPPED`, `CONTACT_IN_TEXT_REFUSED` | 50 each (`RISK_REJECT_TYPE_CAP`) |
| Pattern cap, per type | `AMOUNT_ANOMALY`, `NEW_ACCOUNT_LARGE_AMOUNT`, `KYC_THRESHOLD_STRUCTURING`, `CANCEL_AFTER_FUND_RATE`, `DISPUTE_RATE`, `IMPOSSIBLE_DELIVERY_TIME`, `BUYER_DECLINE_PATTERN` | 50 each (`RISK_PATTERN_TYPE_CAP`) |
| Soft relationship group | `SHARED_DEVICE_TRADE` plus `REPEATED_PAIR` together | 50 |
| Reliability group | `NO_SHOW` plus `DELIVERY_OVERDUE` together | 50 |
| Advisory | all `AI_ADVISORY` rows | 10 |
| Credits | all `CLEAN_DELIVERY` rows | minus 30 |

So any single capped type, alone, stops at MEDIUM. Uncapped: `IDOR_CREATE_CONFLICT`, `SELF_TRADE`, `GPS_ANOMALY`, `GPS_MOCKED`, `FRAUD_DUPLICATE_LISTING`, `FRAUD_VELOCITY_EXCEEDED` and the default-weight types.

### 5.4 Whitelist

A whitelist row lasts `FRAUD_WHITELIST_DAYS` days (default 30; a value that is not a whole number from 1 to 365 falls back to 30; not set in `infra/`, so 30 everywhere). While it lasts, the weight of every soft signal (section 2.1) is skipped, old and new. Hard signals, credits and AI advice are unaffected. A new whitelist replaces the old one.

### 5.5 When the score cannot be read

| Situation | Result | Logged | How gates treat it |
|-----------|--------|--------|--------------------|
| `FRAUD_SIGNALS_TABLE` not set on that Lambda | LOW, no read | escrow-cron logs `RISK_TABLE_UNCONFIGURED` once per run | LOW everywhere |
| Read failed | "unavailable" (score 0) | `RISK_SCORE_UNAVAILABLE` | LOW at user gates; settlement sweep and payout gate skip the escrow for this run; admin sees "Risk score unavailable" |
| More rows than 2 pages | CRITICAL | `RISK_SCORE_TRUNCATED` | CRITICAL everywhere; admin sees "Too many signals to read in full, so this user counts as critical." |
| A row with an unknown `recordType` | counted as a signal | `RISK_SCORE_UNKNOWN_RECORD` | normal |

Each of these log lines has an alarm (section 12).

### 5.6 Worked examples

**Trucker, mostly soft signals.** GPS_MOCKED on trip T1 in three different hours (counted once per trip): 25. GPS_JUMP on T1: 10. TRIP_SAME_DAY: 0. Two CLEAN_DELIVERY credits: minus 10. Score 25 + 10 minus 10 = 25: LOW. If an admin whitelists, the two soft GPS signals are muted: 0 minus 10, floored at 0.

**Buyer probing other users.** IDOR_CREATE_CONFLICT at 08:10 and at 11:40 UTC (different hours, uncapped): 80. ROLE_FORBIDDEN on orders O1, O2, O3: 75, capped at 50. One AI_ADVISORY `high`: 10. Score 140, enforcement 130: **CRITICAL**. If the admin approves the 11:40 IDOR row: signals 40 + 50 = 90, score 100, enforcement 90. 90 is below 100, and 100 is at least 60: **HIGH**.

**Farmer, offline burst.** Seven listings refused with FRAUD_VELOCITY_EXCEEDED in one hour produce one row (hour limit): 15. LOW.

Sources: server/src/Services/RiskScoreCalculator.cs (RiskScoreSettings.From, Add, Result, TierFor, RulesTier, CapOf, CapKeyOf), server/src/Services/FraudDetectionService.cs (GetUserRiskScoreAsync, Default* constants, WhitelistDaysFrom), server/src/Services/RiskScoreMemo.cs, server/src/Models/FraudDtos.cs (RiskScoreResult, RiskScoreSource)

---

## 6. What the risk tier and suspensions gate

### 6.1 User actions (CRITICAL refuses; MEDIUM and HIGH step up)

| Action | LOW | MEDIUM | HIGH | CRITICAL |
|--------|-----|--------|------|----------|
| Farmer creates a crop listing (`/sync`) | allowed | allowed | allowed | refused `FRAUD_ACCOUNT_HELD` |
| Trucker creates a trip (`/sync`) | allowed | allowed | allowed | refused |
| Buyer creates an order (`/sync`) | allowed | allowed | allowed | refused |
| Buyer pays up to 10,000 ETB (`payment_submitted`, `POST /escrow/initiate`) | password within 300 s (`AUTH_040`) | password | Fayda login within 300 s (`AUTH_041`), then password | refused |
| Buyer pays above 10,000 ETB | Fayda login (`AUTH_041`), no password | Fayda login, then password | Fayda login, then password | refused |
| `POST /escrow/order-checkout` | (step-up already ran) | same | same | `403 FRAUD_ACCOUNT_HELD`, no Telebirr call |

The refusal text is `Your account is under review. Some actions are paused. Contact support.` On `/sync` it is prefixed with `FRAUD_ACCOUNT_HELD: `. Disputes, delivery updates, messages, ratings, order accept and reject, and profile edits are never risk-gated. The counterparty's tier is not checked at order create. A gate never holds money.

The step-up reads the full tier (AI advice included). Everything that moves or delays money reads the rules-only tier.

Sources: server/src/Helpers/RiskGatePolicy.cs, server/src/Helpers/StepUpPolicy.cs (CheckPayment, PaymentNeedsFayda, DefaultMaxAgeSeconds), server/src/Functions/SyncFunction.cs (CallerRiskTierAsync), server/src/Functions/EscrowFunction.cs (CallerRiskTierAsync)

### 6.2 Settlement gate (hourly escrow-cron)

The hourly escrow-cron run (rule `{prefix}-escrow-cron-hourly`) asks the gate before it auto-releases, auto-refunds or settles a dispute verdict for an escrow. The gate checks every party: buyer, farmer, and the trucker when the escrow pays one.

| Order | Condition | Outcome |
|-------|-----------|---------|
| 1 | a party's user row cannot be read | skip this escrow this run (`user_read_failed`) |
| 2 | any party suspended with `suspendReason = fraud_confirmed` | hold reason `fraud_confirmed` |
| 3 | any other suspended party | hold reason `account_suspended` |
| 4 | any party at CRITICAL (truncated included) | hold reason `risk_critical` |
| 5 | a party's score could not be read (and no one is CRITICAL) | skip this run (`score_unavailable`) |
| 6 | none of the above | settle as normal (MEDIUM and HIGH included) |

With `FRAUD_HOLD_ENABLED` on, a hold reason writes the escrow status `held`. With it off, the escrow is only skipped for this run and `RISK_SETTLEMENT_SKIPPED reason=flag_off holdReason=...` is logged; nothing is paid to that party by a sweep either way. Every skip logs `RISK_SETTLEMENT_SKIPPED escrowId=... sweep=<auto-release|auto-refund|dispute> reason=...`, counted by the `risk-settlement-skipped` alarm.

Sources: server/src/Services/SettlementRiskGate.cs (PartySuspensionGate.CheckAsync), server/src/Functions/EscrowCronFunction.cs (HoldsSettlementAsync, FraudHoldEnabled, RiskSkipFlagOff), server/src/Helpers/MoneyAlarmLog.cs

### 6.3 Held escrows

| From | To | Who |
|------|----|-----|
| `escrowed` or `dispute_resolved` | `held` | settlement sweep, flag on, a hold reason |
| `held` | `released` | admin release with a reason |
| `held` | `refunded` | admin refund with a reason |

Only a sweep writes `held` (`heldBy: system`), never a user action and never an admin action directly. The write is conditional (status, no settlement lock, the order as the sweep read it); if it loses, nothing happens and the next run decides again. The escrow row gets `holdReason`, `heldAt`, `heldBy`, `heldFromStatus` and `heldFor` (`release` or `refund`, what the sweep was about to do). An escrow-audit row `fraud_hold` and a transaction-audit row are written; for `risk_critical` their metadata carries tier, score, enforcement score and truncated.

While an order's escrow is held, the farmer cannot accept the order: `ORDER_VALIDATION: This order is under review and cannot be accepted. Contact support.` Lifting the cause (unsuspend, clearing signals) does **not** un-hold an escrow; an admin must release or refund it.

Sources: server/src/Services/EscrowService.cs (HoldForReviewAsync, SettlementRefusal, HeldExitRefusal, RecordHeldExitAsync), server/src/Data/ManualPayoutFields.cs (EscrowHoldFields), server/src/Functions/SyncFunction.Commitments.cs, server/src/Functions/SyncFunction.cs (OrderUnderReviewMessage)

### 6.4 Payout gate (every automatic payout)

Before every system payout (the release, the trucker leg retry, ledger payout rows), after the identity rules pass, the server checks the payee only (farmer or trucker): suspended with `fraud_confirmed`, otherwise suspended, then the score (unconfigured table is LOW; not computed is `score_unavailable`; CRITICAL is `risk_critical`). A block moves no money and takes no lock; the leg stays owed and is asked again on the next run. It logs `RISK_SETTLEMENT_SKIPPED sweep=payout-farmer` or `payout-trucker` with `reason=payee_flagged` or `score_unavailable`. A blocked trucker does not stop the farmer's payout. The block is never stored on the escrow and never sent to the payee as a "payout blocked" notice, so the payee is not told about a fraud flag. `FRAUD_HOLD_ENABLED` is not read here. Admin releases are not gated. The refusal `403 ESCROW_029` ("Payout blocked: the ... account is under review.") exists only for the system caller.

Sources: server/src/Services/EscrowService.PayoutRiskGate.cs (PayeeRiskBlockAsync, IsPayeeRiskBlock, PayeeRiskRefusal)

### 6.5 Payout delay

At delivery confirm the server stamps `releaseNotBefore` using the payees' rules-only tier: trusted payee (computed score 0, account at least 30 days old, at least 3 completed escrows) 24 hours; other payees 72 hours; HIGH or CRITICAL 72 hours (`PAYOUT_DELAY_TRUSTED_HOURS`, `PAYOUT_DELAY_NEW_HOURS`, `PAYOUT_DELAY_FLAGGED_HOURS`, `PAYOUT_TRUSTED_MIN_ACCOUNT_DAYS`, `PAYOUT_TRUSTED_MIN_COMPLETED`). The dispute window is never shortened. Details are in the escrow chapter.

Sources: server/src/Services/PayoutDelayPolicy.cs (PayoutDelaySettings.Default)

---

## 7. Fraud Review in the admin console

### 7.1 Dashboard counts

`GET /admin/dashboard/stats` returns `fraudSignalsCount` (signal rows with status `pending`, counted on `StatusCreatedAtIndex`) and `heldEscrows` (escrows with status `held`). Both are counts, not lists.

### 7.2 The signal queue

Page: **Fraud Review**, three tabs: **To review** (`pending`), **Reviewed** (`reviewed`), **Held escrows**.

API: `GET /admin/fraud-signals?status=pending|reviewed&limit=&nextToken=`. Default status `pending`; any other value is `400 ADMIN_005`. Default limit 20, maximum 50 (the console asks for 50). Newest `createdAt` first. "Load more" fetches the next page. The response also carries, for each distinct user on the page, the display name, score, enforcement score, tier, truncated flag and whether the score could be read. With no table configured the list is empty.

The page groups signals by user (first appearance). Each group shows:

| Element | Meaning |
|---------|---------|
| User name link | opens the user's page; the user id is shown under it |
| Badge "Risk score N (tier)" | the live score and tier (section 5); "Risk score unavailable" when the read failed |
| "Too many signals to read in full..." | the read was truncated, the user counts as CRITICAL |
| "Rules X + AI advice Y" | shown when AI advice adds points; CRITICAL depends on the rules part only |
| AI advice box | the newest `AI_ADVISORY` row: concern, model, explanation, and what each label in the explanation (for example `order-1`) stands for |

Columns of the signal table:

| Column | Content |
|--------|---------|
| Signal Type | the type, or an "AI advice" badge |
| Severity | High, Medium or Low from the weight (section 2.1) |
| First seen | the row's `createdAt`: the first occurrence in that hour |
| Entity | entity type and id; "Transaction timeline" link when the row ties to an order; "Caused by" link when another user's action wrote it |
| Status | Pending, or Reviewed with the resolution (Approved (not counted), Rejected (fraud confirmed), Whitelisted) |
| Actions | Approve, Reject, and Whitelist on soft signals only; none on reviewed rows |

There are no other filters.

Sources: admin/src/pages/FraudReviewPage.tsx, admin/src/i18n/en.json (fraud.*), admin/src/hooks/useQuery.ts, server/src/Functions/AdminFunction.cs (HandleListFraudSignalsAsync, ScoreSignalUsersAsync, MapToFraudSignalDto, dashboard stats)

### 7.3 The actions

API: `POST /admin/fraud-signals/{signalId}/action` with body `{"action": "approve|reject|whitelist", "notes": "..."}`. Actions are case-sensitive.

| Action | Signal | User | Escrows | Score |
|--------|--------|------|---------|-------|
| `approve` | `status: reviewed`, `resolution: approve`, reviewer, time and notes stored | nothing | nothing | the signal stops counting; for per-entity types the whole entity is cleared |
| `whitelist` | same with `resolution: whitelist`; written together with the whitelist row in one transaction | whitelist row until now plus 30 days | nothing | this signal stops counting; all the user's soft signals muted until the end date |
| `reject` | same with `resolution: reject` | suspended with `suspendReason = fraud_confirmed` through the normal suspend path; Cognito sessions ended | nothing is held now; the response lists the user's open escrows (read only, up to 50, statuses `escrowed`, `disputed`, `dispute_resolved`, `held`, across buyer, farmer and trucker indexes). The next settlement sweep holds each one as `fraud_confirmed` when it comes due | the signal keeps counting |

Order of work on reject: the suspension is applied first, then the review stamp. If the suspension fails, the signal stays pending and the admin can try again. The console asks "Rejecting suspends the account and signs the user out." before sending. If Cognito could not be updated, the answer says the user may stay signed in until the session expires.

`fraud_confirmed` is reserved: the normal user action route refuses it as a suspend reason (`400 ADMIN_017`), a later free-text suspend keeps `fraud_confirmed`, and unsuspend removes it. Note: rejecting an `AI_ADVISORY` row suspends the user like any other reject.

Each decision writes a transaction-audit row (`fraud_approve`, `fraud_reject`, `fraud_whitelist`, with notes and the whitelist end) and an outcome label with a feature snapshot (section 8.3). Repeating the same decision writes no new label.

The server accepts `whitelist` on any signal, hard ones included; only the console limits the button to soft signals.

| Code | HTTP | When |
|------|------|------|
| `ADMIN_005` | 400 | invalid JSON, empty body, invalid signal id, invalid status filter |
| `ADMIN_009` | 400 | action missing or not one of the three |
| `ADMIN_006` | 404 | signal not found, or the row is not a signal |
| `ADMIN_006` | 503 | fraud-signals table not configured |
| `ADMIN_007` | 404 | reject: the user was not found; nothing suspended, signal still pending |
| `ADMIN_017` | 400 | `fraud_confirmed` typed as a reason on the user action route |

Sources: server/src/Functions/AdminFunction.cs (FraudActions, HandleFraudActionAsync, WhitelistRow, StampWithWhitelistAsync, ReadOpenEscrowsAsync, ApplyUserActionAsync, FraudConfirmedReason), admin/src/pages/FraudReviewPage.tsx

### 7.4 Held escrows tab

API: `GET /admin/escrows/held?limit=&nextToken=` (default 20, maximum 50), oldest `expiresAt` first. It only lists.

| Column | Content |
|--------|---------|
| Escrow | escrow id (opens the escrow page) and, when it has an order, a "Transaction timeline" link |
| Parties | buyer and farmer names |
| Amount | ETB |
| Why held | Fraud confirmed in review, Account suspended, or Critical risk score; "Was about to" release or refund; "Held from" status; held time |
| Actions | reason box (10 to 500 characters), Release and Refund buttons, each with a confirm step |

Release calls `POST /escrow/release`, refund calls `POST /escrow/refund`, each with the escrow id and the reason. Rules:

1. The caller must be in the Cognito admin group (a profile role is not enough), otherwise 403.
2. The reason must be 10 to 500 characters after trimming, otherwise `400 ESCROW_VALIDATION`.
3. The decision is audited first (`fraud_hold_release` or `fraud_hold_refund` with the reason and hold fields). If that audit fails: `503 ESCROW_012`, nothing moved.
4. An escrow held from `dispute_resolved` keeps the verdict's direction: `farmer_wins` can only be released, `buyer_wins` only refunded. A ledger split (`partial_refund`) can only be released, which pays the split.
5. If the gateway payout cannot be made directly, the answer is `202 ESCROW_034`: the settlement waits in the manual payout queue.

Release pays the farmer (and the trucker); refund returns the money to the buyer. Admin releases are not risk-gated: check the parties before releasing.

Sources: server/src/Functions/AdminFunction.cs (HandleListHeldEscrowsAsync), server/src/Services/EscrowService.cs (HeldExitRefusal, RecordHeldExitAsync, SettlementRefusal), admin/src/pages/FraudReviewPage.tsx (HeldEscrowQueue, allowedOps), admin/src/hooks/useQuery.ts (useSettleHeldEscrow)

---

## 8. AI advisory reviewer and ML scoring

### 8.1 What it is

An hourly job that asks a Claude model on the Claude API (api.anthropic.com) to read a redacted timeline of each user the rules just put at HIGH or CRITICAL and give advice. It is advice only: its single write is one `AI_ADVISORY` signal row. It cannot move, hold, release or refund money, and its weight is capped at 10 and excluded from CRITICAL. It is not machine-learned scoring.

### 8.2 How a run works

Lambda `{prefix}-fraud-advisory` (rule `{prefix}-fraud-advisory-hourly`, every hour, enabled only where `aiReviewEnabled` is true), plus a separate Node.js Lambda `{prefix}-fraud-ai-reviewer`, the only code that calls the Claude API. It reads its API key from `/{prefix}/anthropic/api-key`; until that holds a real Claude API key (it is seeded as `PLACEHOLDER`), every review fails with `api_key_unconfigured` and the `fraud-advisory-errors` alarm fires.

1. Kill switch `FRAUD_AI_REVIEW_ENABLED` off: logs `FRAUD_AI_REVIEW_OFF` and reads nothing. No reviewer function configured: `FRAUD_AI_REVIEW_UNCONFIGURED`.
2. Candidates: distinct users with a pending signal created in the last 2 hours (`FRAUD_AI_REVIEW_LOOKBACK_HOURS`, 1 to 24), at most 3 index pages of 100 and 50 users. Advisory rows do not make a user a candidate.
3. Each candidate's score is read. Only users whose rules-only score reaches HIGH (or who are CRITICAL) go on. Unreadable scores are skipped.
4. At most one review per user per UTC day (row key `{day start}#AI_ADVISORY`, conditional put).
5. Timeline sent: up to 50 signal rows (type, class, weight, review state, time), the user's role, account creation time and Fayda flag, and up to 20 audit events for each of up to 8 orders, deliveries or escrows. Every id becomes a label like `order-1`. No descriptions, amounts, names, phone numbers, IP addresses or free text.
6. The answer must be ok, with a concern of `none`, `low`, `medium` or `high` and an explanation. The explanation is cleaned (at most 600 characters, runs of 9 or more digits replaced).
7. The row is written as a pending signal with the weight, the explanation as description, `aiConcern`, `aiModel` and the label map (shown only to admins).
8. At most 5 reviews per run (`FRAUD_AI_REVIEW_MAX_PER_RUN`, 1 to 20). Reviews start only in the first 2 minutes of the 3 minute Lambda. One failing user is counted and skipped.

| Environment | Enabled | Model |
|-------------|---------|-------|
| dev | yes | `claude-haiku-5-5` |
| staging | no | `claude-opus-5-5` |
| prod | no | `claude-opus-5-5` |

The timeline is processed by Anthropic (global routing; the Claude API has no EU-only option). Turning the reviewer on in staging or prod waits on the data protection decision in `specs/decisions/frd-19-ai-advisory-reviewer.md`.

`aiReviewMaxPerRun` is not set in any environment, so the server default of 5 applies.

### 8.3 Outcome labels and ML scoring (FRD-20)

Every Fraud Review decision writes an outcome label. Before the decision's side effects, `LabelFeatureSnapshotReader` reads a snapshot of the user: counted units per signal type over the score window, credit rows and points, whether the read was truncated, the user's role and account details, and the count of completed escrows in that role. A failed read logs `LABEL_SNAPSHOT_FAILED` and the label is written without a snapshot. This is groundwork only: no learned score exists and nothing reads these labels to make a decision. The decision record marks ML scoring as deferred until enough labelled cases exist.

Sources: server/src/Functions/FraudAdvisoryCronFunction.cs, server/src/Services/FraudAdvisoryService.cs (RunAsync, ReviewUserAsync), server/src/Services/FraudAdvisory.cs (FraudAdvisorySettings, RulesPutAtHighOrAbove, WeightFor, DayKey, MaxExplanationLength), server/fraud-ai-reviewer/README.md, server/fraud-ai-reviewer/src/claude.js, infra/lib/stacks/api-stack.ts (FraudAdvisoryCronFunction, FraudAdvisoryHourly, AnthropicApiKey), infra/lib/config/environments.ts, specs/decisions/frd-19-ai-advisory-reviewer.md (Amendment 2026-12-03), server/src/Services/LabelFeatureSnapshotReader.cs, specs/decisions/frd-20-ml-risk-scoring.md

---

## 9. Rate limiting and velocity counters

The rate-limits table holds both the authentication limits and the two fraud velocity counters.

| Limit | Threshold | Code | Writes a fraud signal? |
|-------|-----------|------|------------------------|
| Failed logins | 3 failures, then locked 15 minutes | `AUTH_015` | no |
| Registrations | 5 per phone per day | `AUTH_006` | no |
| OTP attempts | 3 per code | `AUTH_012` | no |
| Listings per farmer | 5 per UTC hour | `FRAUD_VELOCITY_EXCEEDED` | yes (15) |
| Payment initiations per buyer | 5 per UTC hour | `429 ESCROW_011` | on `/escrow/initiate` only |

The authentication limits (`RateLimitService`) never write fraud signals. A suspended user's refresh attempt does (`SUSPENDED_TOKEN_USE`, section 2.4).

Sources: server/src/RateLimiting/RateLimitService.cs, server/src/Services/FraudDetectionService.cs (MaxListingsPerHour, MaxPaymentsPerHour)

---

## 10. What the affected user sees

Users never see their score, tier, signals or the word "fraud".

| Situation | Farmer | Trucker | Buyer |
|-----------|--------|---------|-------|
| A record-only signal | nothing | nothing | nothing |
| CRITICAL | new listings refused: "Your account is under review, so this action is paused. Contact support." | new trips refused, same message | new orders, payments and checkouts refused, same message |
| MEDIUM or HIGH | nothing | nothing | asked for a fresh password, or Fayda and password, before paying |
| Duplicate listing or trip | "A similar listing already exists. Please update your existing listing instead." | trip duplicate message | n/a |
| Listing velocity | "Too many listings created. You can try again in N minutes." | n/a | n/a |
| Payment velocity | n/a | n/a | refused (`ESCROW_011`) |
| Escrow held | status "Under Review" on payment and order screens (apps before build 2, or without the `X-App-Build` header, see "escrowed") | same | same; the farmer cannot accept the order |
| Payout blocked at the payout gate | payout just stays pending | same | n/a |
| Rejected in Fraud Review | suspended and signed out; refresh refused (`AUTH_025`) | same | same |

Sources: mobile/lib/shared/l10n/app_en.arb (fraudAccountHeld, fraudDuplicateListing, fraudVelocityExceeded, escrowStatusHeld), mobile/lib/core/errors/app_error.dart, server/src/Helpers/EscrowStatusCompat.cs, server/src/Helpers/RiskGatePolicy.cs

---

## 11. Flags and configuration per environment

| Setting | What it changes | dev | staging | prod | Where |
|---------|-----------------|-----|---------|------|-------|
| `FRAUD_HOLD_ENABLED` (`fraudHoldEnabled`) | sweeps write `held` instead of only skipping | on | off | off | environments.ts, api-stack.ts (sync, escrow-cron) |
| `reputationPenalties` | reputation hooks (2.9) and trucker `GPS_ANOMALY` | off | off | off | environments.ts |
| `dropoffClassification` | trucker drop-off check-in bounds `IMPOSSIBLE_DELIVERY_TIME` | off | off | off | environments.ts |
| `aiReviewEnabled` (`FRAUD_AI_REVIEW_ENABLED`, `AI_REVIEW_ENABLED`) | AI advisory run | on | off | off | environments.ts |
| `TELEBIRR_REQUIRE_PAYER_MATCH` | refuse payments from another wallet | off | off | off | CDK context `telebirrRequirePayerMatch=true` only |
| `FRAUD_SIGNALS_TABLE` | signals and scoring on that Lambda | set on every fraud Lambda | same | same | api-stack.ts |
| `FRAUD_WHITELIST_DAYS` | whitelist length | 30 (default) | 30 | 30 | not set |
| `RISK_*` (window, tiers, caps, pages) | score (5.2 to 5.3) | defaults | defaults | defaults | not set |
| `FRAUD_PATTERN_*`, `FRAUD_AMOUNT_*`, `FRAUD_NEW_ACCOUNT_*`, `FRAUD_KYC_BAND_*`, `FRAUD_CANCEL_RATE_*`, `FRAUD_DISPUTE_RATE_*`, `FRAUD_MAX_DELIVERY_KMH`, `FRAUD_DELIVERY_MIN_KM` | pattern rules (2.6) | defaults | defaults | defaults | not set |
| `FRAUD_RELATIONSHIP_*`, `FRAUD_PAIR_*` | relationship scan (2.7) | defaults | defaults | defaults | not set |
| reputation policy (`restrictAt`, `repeatWindowDays`, `buyerDeclineSignalCount`, `buyerDeclineSignalDays`) | reputation hooks | 10, 365, 3, 30 by default | same | same | reputation policy parameter |

Every numeric override falls back to its default when it is not a whole number in its allowed range.

Sources: infra/lib/config/environments.ts, infra/lib/stacks/api-stack.ts, server/src/Services/RiskScoreCalculator.cs, server/src/Services/TransactionPatternRules.cs, server/src/Services/RelationshipPatternRules.cs, server/src/Helpers/ReputationPolicySettings.cs

---

## 12. Monitoring

| Alarm or metric | Fires on |
|-----------------|----------|
| `risk-settlement-skipped` | `RISK_SETTLEMENT_SKIPPED` from a sweep or the payout gate |
| `RiskScoreUnavailable`, `RiskScoreTruncated`, `RiskScoreUnknownRecord` | the matching score log lines |
| `RiskTableUnconfigured` | escrow-cron without the signals table |
| `fraud-signal-volume-anomaly`, `fraud-signal-volume-floor` | signal rows in 15 minutes above the anomaly band and at least 10 |
| `fraud-advisory-errors` | the advisory Lambda or reviewer failed |
| `reputation-fraud-hook-failed` | `REPUTATION_FRAUD_HOOK_FAILED` |
| `FraudSignalsByType` metric | one count per signal type |

Sources: infra/lib/stacks/monitoring-stack.ts

---

## 13. Error codes in this chapter

| Code | Where | Meaning |
|------|-------|---------|
| `FRAUD_VELOCITY_EXCEEDED` | `/sync` crop create | 5 listings already this UTC hour |
| `FRAUD_DUPLICATE_LISTING` | `/sync` crop or trip create | duplicate listing, lot or trip |
| `FRAUD_ACCOUNT_HELD` | `/sync` creates and payments, `403` on escrow routes | the account is CRITICAL |
| `ESCROW_011` | `429` on `/escrow/initiate`, `/escrow/order-checkout` | 5 payment attempts already this UTC hour |
| `ESCROW_025` | escrow payment routes | the caller is not a buyer |
| `AUTH_040`, `AUTH_041` | payments | fresh password or fresh Fayda login needed |
| `AUTH_025` | refresh | the profile is suspended |
| `ESCROW_029` | system payouts only | payee suspended or CRITICAL |
| `ESCROW_VALIDATION`, `ESCROW_012`, `ESCROW_034` | held escrow release or refund | reason length, audit failed, queued for manual payout |
| `ADMIN_005`, `ADMIN_006`, `ADMIN_007`, `ADMIN_009`, `ADMIN_017` | admin fraud routes | see section 7.3 |

---

## 14. Admin FAQ and review procedure

### 14.1 Reviewing a user's signals

1. Open Fraud Review, tab **To review**. Start with users at Critical, then High.
2. Read the badge. If it says "Risk score unavailable", reload later before deciding. If it says the read was truncated, the user has more than two pages of rows in 30 days: treat it as a burst and look for the cause (often one client bug or a flood of probes).
3. For each signal, read the type, the description and the entity. Open the **Transaction timeline** link for order-related rows. Open **Caused by** for rows written by another user's action.
4. Check whether a normal app could do this. Weight 0 and soft signals usually have honest explanations: shared family phones, relatives' wallets, offline retries, rural GPS gaps, regular customers.
5. Look at the hard, high-weight signals: `IDOR_CREATE_CONFLICT`, `SELF_TRADE`, `KYC_THRESHOLD_STRUCTURING`, repeated `ROLE_FORBIDDEN` or `IMMUTABLE_FIELD_CHANGE` on different entities. These are not produced by the current apps.
6. Read the AI advice if present, as a second opinion only.
7. Decide per signal:
   - honest: **Approve**.
   - honest and the user will keep tripping soft rules (shared phone, poor GPS area): **Whitelist** (30 days).
   - confirmed fraud: **Reject** (suspends and signs out). Then go to the user's open escrows and the Held escrows tab when the next sweep has held them.
8. Write notes for every decision; they are kept in the audit and the outcome label.

### 14.2 When to suspend

Reject only when the evidence shows deliberate abuse: a probe of other users' ids, self-trading through two accounts, structuring around the Fayda threshold, a faked delivery confirmed by both parties. Do not reject for weight 0 flags, a single price anomaly, or GPS signals alone. Reject cannot be undone through Fraud Review; the account must be unsuspended from the user page, which removes `fraud_confirmed`.

### 14.3 Releasing or refunding a held escrow

1. Open **Held escrows**. Read "Why held", "Was about to" and "Held from".
2. Open the escrow and its order timeline. Confirm the delivery actually happened before releasing.
3. If the hold came from a suspension that was a mistake, unsuspend the user first so new sweeps stop holding their other escrows.
4. Type a reason of 10 to 500 characters, press Release or Refund, confirm.
5. If the answer is `ESCROW_034`, finish the payout in the manual payout queue.

### 14.4 FAQ

**Why can this farmer not create listings?** Either 5 listings already in this UTC hour (`FRAUD_VELOCITY_EXCEEDED`, wait for the next hour), a duplicate of an open listing, or the account is CRITICAL (`FRAUD_ACCOUNT_HELD`). Check the farmer's group in Fraud Review.

**Why is this escrow not paying out?** Check its status. `held`: see 14.3. Still `escrowed` after the dispute window: the payout delay (6.5), or a sweep skipped it (`RISK_SETTLEMENT_SKIPPED` in escrow-cron logs) because a party is suspended or CRITICAL while `FRAUD_HOLD_ENABLED` is off (staging, prod), or a score could not be read.

**I approved a signal but the user is still CRITICAL.** Approve clears only that signal (and its entity for per-entity types). Other signals still count. A truncated read is CRITICAL regardless; approving rows does not shrink the read. Whitelist mutes soft signals only.

**Why does a weight 0 signal sit in my queue?** Weight 0 types are review flags: they never change the score but show patterns worth a look (`TRANSPORT_CANCEL_REPEAT`, `REPUTATION_REPEAT_RESTRICTION`, `DUPLICATE_LOT`, and others). Approve them when understood.

**One row, many events?** Yes. One row per user, type and UTC hour; the first event's description and time are kept.

**A trucker got `GPS_ANOMALY` from a buyer.** Only possible with `reputationPenalties` on. "Caused by" names the buyer. At most two such rows per trucker in 30 days.

**Why was a user unsuspended but their escrow is still held?** A hold is only lifted by an admin release or refund.

**Does rejecting AI advice do anything special?** No. It is a normal reject and suspends the user. Approve it if you disagree with the advice.

Sources: server/src/Functions/AdminFunction.cs, server/src/Services/SettlementRiskGate.cs, server/src/Services/RiskScoreCalculator.cs, admin/src/pages/FraudReviewPage.tsx
