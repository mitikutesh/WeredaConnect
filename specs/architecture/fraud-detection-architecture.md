# Fraud Detection System Architecture (F-14)

## Version
3.57.0 | 2026-12-08

## Status
Rules 1 to 4, signal persistence and the risk score (sections 14 and 16, FRD-02) implemented. The enforcement of section 17 is built (FRD-04): the user-action gates are live, and the settlement gate holds or skips a party at risk tier CRITICAL. The escrow `held` status of section 18 is built for a party rejected in Fraud Review (FRD-05), a suspended party (FRD-03) and a CRITICAL party (FRD-04), behind `FRAUD_HOLD_ENABLED`: on in dev, off in staging and prod, with apps older than FRD-06 answered `escrowed` (FUP-61, section 18.7). The admin actions of section 19 and the whitelist row of section 20 are built (FRD-05). Signals from existing rejects and the per-user, per-type write limit are built (FRD-08, section 15); the REST read refusals no app sends write `ROLE_FORBIDDEN` too (FUP-111, section 15), and so do the two photo upload refusals no app sends (FUP-610). The payout delay of section 17.5 is built (FRD-13). The transaction pattern rules of section 15.1 are built (FRD-09). The adversarial personas run against dev of section 11.6 is built (FRD-17). The signal metrics, the signal volume anomaly alarm and the risk alarms of section 23.1 are built (FRD-16). The clean-delivery credits of section 20 (the score decay) are built (FRD-10). The pickup proof is built (FRD-11). Fraud Review on the sparse status index, grouped by user with the risk score, and the held queue (sections 18 and 19) are built (FRD-07). The relationship patterns of section 15.2 are built (FRD-15). The outcome labels of section 20.1 and their export are built (FRD-18). The dispute evidence package is built (FRD-14). The AI advisory reviewer of section 21 is built and off in every environment (FRD-19, `aiReviewEnabled`); ML risk scoring (FRD-20) is deferred until the dataset trigger of its decision record (section 21); its prerequisite P1, the feature snapshot on every fraud label, is built (FUP-144, section 20.1). The reputation hooks of section 15.3 are built (ESC-33), all behind `reputationPenalties` (off everywhere, so nothing of it is live): the `NO_SHOW`, `DELIVERY_OVERDUE` and `BUYER_DECLINE_PATTERN` signals, the review-only `REPUTATION_REPEAT_RESTRICTION` (FUP-200), the reputation tier in the payout delay (section 17.5), and a guarded `GPS_ANOMALY` row on the delivery's trucker (section 14.3) beside the confirming buyer's own, judged since FUP-203 from the trucker's own live-trip check-ins, never from the buyer's coordinates, and since FUP-245, with `dropoffClassification` on as well, from the trucker's ESC-36 drop-off check-in first.

---

## 1. Overview & Threat Model

F-14 adds fraud detection to WeredaConnect, targeting five categories of abuse that threaten the platform's trust model, which matters most in Ethiopian rural communities where users have limited legal recourse. Rules 1 to 4 are live. The account-level risk engine (T6) is specified in sections 14 to 23 and tracked as EPIC FRD in `TASK.md`. Its score (section 14) is built and not yet enforced.

### 1.1 Threat Scenarios

| # | Threat | Actor | Impact | Detection |
|---|--------|-------|--------|-----------|
| T1 | **Listing spam** | Malicious farmer | Floods marketplace, degrades browse UX | Velocity limits (Rule 3) |
| T2 | **Duplicate listings** | Farmer (accidental or intentional) | Confuses buyers, inflates supply | Duplicate detection (Rule 1) |
| T3 | **Price manipulation** | Bad actor | Distorts market prices, enables scams | Price anomaly flagging (Rule 2) |
| T4 | **GPS spoofing** | Trucker or colluding parties | Fake deliveries to claim escrow funds | GPS consistency check (Rule 4) |
| T5 | **Payment flooding** | Bot or compromised account | Drain escrow system, DoS on Telebirr | Payment velocity limits (Rule 3) |
| T6 | **Account abuse patterns** | Repeat offenders | Sustained low-level fraud across rules | Risk score and tiers (sections 14 to 17; score built in FRD-02, enforcement planned in FRD-03 and FRD-04) |

### 1.2 Design Principles

- **Server-side enforcement**: All fraud rules run on the server; mobile is untrusted
- **No new DynamoDB tables** for rules 1-4: Reuse `CropsTable` (2 new GSIs) and `RateLimitsTable`
- **One new table** for Rule 5: `FraudSignalsTable` for persistent signal tracking
- **AOT-compatible**: No reflection, all DTOs in `AppJsonContext`
- **Soft vs hard checks**: Soft checks (flag) never block operations; hard checks (reject) return typed error codes
- **Offline-first compatible**: Mobile pre-checks are advisory only; server is authoritative
- **Minimal mobile impact**: No Isar schema changes; fraud detection is transparent to users (FRD-06 appends one enum value, `held`, see section 18.7)

---

## 2. Fraud Rules (Detailed Design)

### Rule 1: Duplicate Listing Detection

**Trigger**: Before `_cropRepo.CreateAsync()` in `SyncFunction.ProcessCropListingAsync`

**Logic**:
```
1. Query CropsTable via FarmerIdCreatedAtIndex GSI:
     PK = farmerId
     SK >= (now - 1 hour) in ISO 8601
2. For each returned item, check:
     item.cropType == incoming.cropType
     AND |item.pricePerKg - incoming.pricePerKg| / item.pricePerKg <= 0.05  (±5%)
3. If any match found → REJECT
```

**Error**: `FRAUD_DUPLICATE_LISTING` with the message "A similar listing already exists. Please update your existing listing instead."

**Edge cases**:
- Deleted listings (`deletedAt` set) excluded via FilterExpression
- Price tolerance uses percentage (not absolute) to handle different crop price ranges (teff ~45 ETB/kg vs wheat ~20 ETB/kg)
- If `pricePerKg` is 0, skip price comparison and match only on `cropType`

**The duplicate lot (3.43.0, persona simulation 2026-11-19 BUG-2)**. The price band keys on the price and on one hour, so the same stock passed at a price more than 5% away: a farmer listed the same 50 quintals of wheat at 60, 75, 90 and 110 ETB/kg (61, 62 and 63 were refused), and two buyers funded orders on two of the four. A second check runs after the price band, with the same error and message:

```
1. Query CropsTable via FarmerIdCreatedAtIndex GSI, newest first:
     PK = farmerId                                   (no time bound)
     FilterExpression: cropType = incoming.cropType AND attribute_not_exists(deletedAt)
     keys only (cropId, createdAt), at most 3 pages and 100 listings, without the listing being created
2. BatchGetItem those keys from the table, strongly consistent
     (the index projects neither quantity, place nor status)
3. If any row is active (status available or reserved, not deleted)
     AND row.quantity == incoming.quantity
     AND row.woreda == incoming.woreda               (outer spaces and case ignored)
     AND (either has no point OR the two points are at most 1 km apart)
   → REJECT
```

- The price and the age are not compared: an active listing holds its lot for as long as it is active. A `sold` or deleted listing frees it, so next season's harvest of the same size lists again.
- **The refusal never scores.** The wire answer is `FRAUD_DUPLICATE_LISTING`, but the signal recorded is `DUPLICATE_LOT` (weight 0, soft, section 15), for an admin to see. Honest farmers meet this check: nothing ever expires a crop listing, so a farmer who lists a harvest of the same size while last season's listing is still `available` is refused. Under `FRAUD_DUPLICATE_LISTING` (20, hard, one row per hour, not capped) three such refusals in different hours would be HIGH and five CRITICAL. The price band keeps `FRAUD_DUPLICATE_LISTING` and its weight, unchanged. `FraudCheckResult.FlagReason` on a rejection names the signal type to record in place of the code.
- Two real lots stay possible: another quantity, another woreda, or another field of the woreda more than 1 km away (`DuplicateLotRadiusKm`) when both listings carry a point. A listing without a point is placed by its woreda alone. `locationName` is free text and is not compared.
- The listing's own id is skipped, so a replayed create (a lost response) reaches the id conflict and is not refused as its own duplicate.
- `SyncFunction` passes the lot (`ListingLot`: id, quantity, woreda, point) to `CheckListingCreationAsync`; a call without one keeps the price band only.
- Cost: one more index Query per listing create, and one BatchGetItem when the farmer has other listings of the crop type. Unprocessed keys are asked again up to 3 times, then left.
- **Honest cases refused by design**, kept: two lots of the same crop type and the same quantity in one woreda cannot both be listed unless both listings carry a point and the points are more than 1 km apart (two equal lots in one store, or listings made without a location fix); and a harvest of the same size as an old listing that was never marked sold or deleted. In both the farmer is told to update the existing listing (raise its quantity, or delete the stale one), the refusal costs no score, and an admin sees the `DUPLICATE_LOT` row.
- Known limits, kept: the match is exact, so a quantity changed by 0.01 passes, and so does a lot listed again after a funded order took part of the first listing's stock (`quantity` is the free stock, `crop-listing-api.md` rule 10), or an edit of a second listing to the first one's quantity (updates are not checked). The index read is eventually consistent, so two creates of one lot within a moment of each other can both pass, as with the price band. Stopping oversell across listings for good needs the farmer's stock declared once and shared by their listings, which is a product change.

### Rule 2: Price Anomaly Flagging

**Trigger**: Before `_cropRepo.CreateAsync()` in `SyncFunction.ProcessCropListingAsync`

**Logic**:
```
1. Query CropsTable via CropTypeCreatedAtIndex GSI:
     PK = cropType
     SK descending, Limit = 50
     FilterExpression: attribute_not_exists(deletedAt)
2. If < 5 results → SKIP (insufficient data)
3. median = median of the pricePerKg values
   MAD    = median of |price - median|                (median absolute deviation)
   spread = max(1.4826 * MAD, 0.10 * median)
4. If |incoming.pricePerKg - median| > 3 * spread → FLAG
```

**Action**: Does NOT reject. Adds `isFlagged: true` and `flagReason: "PRICE_ANOMALY"` to the crop listing before persistence. Logs a warning. The message names the median and the MAD (`Price 999 ETB/kg is unusual for teff (median: 105.00, MAD: 20.00).`).

**Statistical notes** (FUP-135, `FraudDetectionService.PriceBand`):
- Robust on purpose. Until FUP-135 the rule used the mean and 3 sample standard deviations, which a few extreme listings stretch: the dev teff sample (test listings up to 1,000 ETB/kg, mean 216.6, deviation 322.0) let a 999 ETB/kg listing through. The median and the MAD move little while fewer than half the prices are extreme, so the band stays around the honest prices.
- 1.4826 times the MAD estimates the standard deviation of normally spread prices, so on a clean sample the band is about the old 3 standard deviations.
- The spread is at least 10% of the median (`PriceAnomalyMinSpreadOfMedian`): when most farmers ask one price the MAD is 0, and the band is then 30% either side of the median. The old rule never flagged an all-identical sample (deviation 0) and flagged any price a little away from a nearly identical one. A sample with no spread at all (a median of 0) is skipped.
- Constants in `FraudDetectionService`: `PriceAnomalyMinSamples` 5, `PriceAnomalySampleSize` 50, `PriceAnomalySpreadMultiplier` 3, `MadToStdDev` 1.4826, `PriceAnomalyMinSpreadOfMedian` 0.10. Computed in `decimal`, no external libraries. More than half the sample extreme (a type whose listings are mostly test data) still moves the median; a per-type price bound would cover that and needs real market prices first.

### Rule 3: Velocity Limits

**Trigger A, listing creation**: Before `_cropRepo.CreateAsync()`
**Trigger B, payment initiation**: Before `_escrowService.InitiateAsync()` in `EscrowFunction.HandleInitiateAsync`, and before the Telebirr preOrder in `EscrowFunction.HandleOrderCheckoutAsync` (escrow-protocol 1.5.0)

**Logic (listings)**:
```
1. Key = "FRAUD_LISTING#{farmerId}#{currentHourBucket}"
   where currentHourBucket = DateTime.UtcNow.ToString("yyyy-MM-ddTHH")
2. Get count from RateLimitsTable
3. If count >= 5 → REJECT
4. After successful creation, increment counter (TTL = 3600s)
```

**Logic (payments)**:
```
1. Key = "FRAUD_PAYMENT#{userId}#{currentHourBucket}"
   where currentHourBucket = DateTime.UtcNow.ToString("yyyy-MM-ddTHH")
2. Get count from RateLimitsTable
3. If count >= 5 → REJECT
4. After successful initiation, increment counter (TTL = 3600s)
```

**Error (listings)**: sync operation `status: "error"` with `message` prefixed `FRAUD_VELOCITY_EXCEEDED:`.

**Error (payments)**: `429 ESCROW_011` on `POST /escrow/initiate` and `POST /escrow/order-checkout` (the contract code the clients key on). Initiate also records a `FRAUD_VELOCITY_EXCEEDED` signal; order-checkout does not. Version 2.0.0 of this document said 10 per day and `FRAUD_VELOCITY_EXCEEDED` on the wire; the code (`FraudDetectionService.MaxPaymentsPerHour`) and `escrow-protocol.md` say 5 per hour and `ESCROW_011`.

**Reuse**: Existing `IRateLimitRepository` with `GetAsync` / `IncrementAsync`, the same atomic counter pattern as auth rate limiting.

### Rule 4: GPS Consistency Check

**Trigger**: During delivery status update to `delivered` in `SyncFunction.ProcessDeliveryAsync`

**Logic**:
```
1. Extract GPS from incoming data (gpsPickup, gpsDropoff)
2. If GPS coordinates missing → SKIP (optional for rural areas)
3. If trip spans different woredas but GPS points < 1km apart → FLAG
   (suspicious: pickup and dropoff at same location for inter-woreda trip)
4. If gpsDropoff coordinates identical to gpsPickup → FLAG
   (suspicious: GPS spoofing)
```

**Action**: Does NOT reject. Adds `gpsAnomalyFlag: true` to the delivery. Logs a warning. After the delivery write succeeded it records one `GPS_ANOMALY` signal on the confirming buyer, whose phone sent the drop-off coordinates. As built the pickup point is the stored `gpsPickup` (the trucker's pickup scan), not a request field.

**The trucker's row (FUP-203, built, behind `reputationPenalties`)**: the buyer's coordinates feed the buyer's row only. The trucker's row applies the same thresholds to the trucker's own evidence: the stored pickup point against every live-trip check-in of the delivery (`location_ping`, `live-trip-api.md` section 1) in place of the buyer's drop-off, so the row says the truck never left the pickup. Written through the attribution guard of section 14.3, and only when all of these hold (`Helpers/TruckerGpsEvidence`, `SyncFunction.TryRecordTruckerGpsAnomalyAsync`):

1. The evidence: the delivery's window of the trip-locations table, from its `pickedUpAt` to the confirmation plus the 2 minute phone clock skew (one strongly consistent Query, `BETWEEN` on the sort key, at most 4 pages; a read that stops at its cap writes nothing). Counted are the `fix` rows of the delivery's trucker with `accuracyM` at most 1,000 (`live-trip-api.md` invariant 6), not `mocked`, from a road source (`hourly`, `near_stop`, `manual`, `arrived`). `scan` and `start` fixes are left out: the trucker's phone scans only at pickups, and a "scans only" trip (D2) still records them.
2. Fresh: the last such check-in was taken at most 90 minutes before the confirmation (the hourly cadence plus half an hour, the admin trail's gap). None, or only an older one: no row (absence of evidence is not evidence).
3. The truck never left the pickup: Rule 4 flags the stored pickup point against every counted check-in of the window, not only the last one (an inter-woreda trip: all of them under 1 km from it; else all identical to it). The buyer decides when the confirm reaches the server (a late sync, offline or on purpose), so the last check-in alone could be a truck that drove to the drop-off and came back to the same farm for its next load: the hourly cadence (every 15 minutes only once the last fix is within 10 km of a drop-off) can leave no check-in within 5 km of the drop-off, and the phone keeps sharing until the buyer's confirm syncs. Any check-in away from the pickup clears the trucker, and a later sync only adds such check-ins.
4. The trip has a destination point (`trip-listing-api.md` 2.1.0; the trucker set it). A trip created before that has none, and then only the buyer's order point would be left to judge by: no row. The order's own drop-off point (LT-14, locked at pickup), which the confirm accepts too, is used only to clear: the nearer of the two counts below.
5. The truck did not reach the drop-off: no counted check-in of the window is within 5 km of either point (a drop-off a few km from the farm).
6. The truck could not have reached it: from the last check-in, the nearer drop-off point less the 5 km radius is farther than `FRAUD_MAX_DELIVERY_KMH` (120 km/h, the impossible delivery time speed of section 15.1) covers in the time to the confirmation plus the 2 minute skew (a truck loaded at the farm for an hour and then driven is not flagged). The time reads the phone's `capturedAt`; `receivedAt` cannot bound a phone clock running ahead (a check-in is received at or after it was taken). Residual, accepted: a phone clock more than 2 minutes ahead whose check-ins synced late (a prompt sync of such a check-in is refused as `LOCATION_STALE`), on a trip where every check-in of the window is at the farm and the drive after the last one is short, can read too fast. Point 3 already clears any trip with a check-in on the road.

The description is `Trucker check-in <m> min before the confirmation: <km> km from the pickup point, <km> km from the drop-off point.` (no coordinates). The ids, the pickup time and the pickup point come from the delivery row as stored before the confirm. The check-ins are read server side only; nothing of them goes back to the buyer. With the flag off nothing is read. Judged once, at the confirmation, from the check-ins the server holds then (check-ins that sync later are not looked at again).

**A pickup scan without a fix (FUP-448, decided and built in 3.44.0)**: a trucker who turned GPS off only for the pickup scan and shared afterwards left no stored pickup point, and the rule stopped before it read the check-ins. Decision: the listing's point (the farm, `latitude` and `longitude` of the delivery's listing) stands in for the pickup point. A pickup with a fix has to be within 5 km of that point (`delivery-verification-api.md`), and "never left the pickup" means every check-in under 1 km from it, so the stand-in can only flag a truck whose own check-ins stay at the farm. Everything else is unchanged: the same window, freshness, destination and speed conditions, the same attribution guard. A listing without a point leaves nothing to measure from: no row, and the check-ins are not read. The order's stamped farm point (`pickupClassification`) was not chosen because it exists only with that flag on. The pickup itself is accepted without a fix as before and flagged for review (`PICKUP_NO_FIX`, Rule 7). Tested against DynamoDB (LocalStack) since 3.57.0 (`TruckerGpsEvidenceDynamoDbTests`, the `FUP448` cases): a delivery stored without `gpsPickup` whose trucker's check-ins stay at the listing's point (read from the crops table) writes the trucker's row, measured from that point; one whose truck left it writes none, and neither does a listing without a point or no listing row.

**The drop-off check-in first (FUP-245, built, also behind `dropoffClassification`)**: ESC-36's "Arrived at drop-off" (`delivery-verification-api.md` P.4) is taken by the trucker's own phone at the handoff, so it is better evidence than the road check-ins, and a trucker who declined live sharing (D2) makes it too. With `dropoffClassification` on (with the commitments it needs) the delivery's order is read first, strongly consistent (that read also serves the order's point of point 4), and when it holds the trucker's drop-off evidence for this delivery, that decides in place of the road check-ins (`TruckerGpsEvidence.DropoffEvidence` and `JudgeDropoff`). The evidence counts only on an order stamped at pickup whose `activeDeliveryId` is the delivery, sent by the delivery's stored trucker (the entry's `by`), and received by the server from the delivery's `pickedUpAt` to the confirmation plus the 2 minute skew; one kept late after T8 counts too (still the trucker's phone at the drop-off before the confirm). It never writes the row:

- The drop-off check-in (`dropoffCheckIn`) measured within 5 km of a drop-off point (fixed at pickup, or read live when none was, as ESC-36's `DropoffPointsAsync` does): the truck reached the drop-off. No row.
- A drop-off check-in kept unmeasured (no point was fixed at pickup: the order had no point of its own and the trip no destination): no row, as point 4 for a trip without a destination point (a destination the trucker adds after the handoff never counts, ESC-36).
- No check-in, only the out-of-range attempt (`dropoffAttempt`, FUP-204): not evidence of a fake by itself. The point it missed may be the buyer's own pin, and the buyer's input never decides the trucker's row, so no row, and the road check-ins are not read in its place (they would turn a buyer's far pin into a row on a trucker who came). The admin sees the attempt on the transaction timeline.

Without either, the road check-ins decide as above. With the flag off nothing of the order is read before the road check-ins and the rule is FUP-203's exactly. ESC-36 as built keeps a check-in only within 5 km of a point fixed at pickup, or unmeasured when there is none, so the drop-off evidence can only clear: a D2 trucker is now judged from their drop-off check-in, but gets no row from it. Accepted: a trucker who wants to avoid the row can check in out of range with an arrival photo; declining sharing already avoids it, and the attempt stays on the order for the admin. The system's confirm at T9 is not judged (the order cron writes no `GPS_ANOMALY`): it needs a counted, measured drop-off check-in, so the rule would clear there anyway.

**Note**: Full bounding-box per woreda deferred: the existing 5km delivery validation (F-12) already catches gross mismatches. This rule catches more subtle spoofing patterns.

### Rule 5: Account-Level Risk Score (score built in FRD-02, not enforced; see sections 14 to 17)

Version 2.0.0 of this document specified a weighted 30-day score with four tiers and a
`UserRiskScores` attribute on `UsersTable`. That design was never built. The score is now
specified in section 14 (formula, bounded read, failure modes), section 16 (tiers) and section 17
(enforcement). FRD-02 built sections 14 and 16: `GetUserRiskScoreAsync` reads the signal rows
back. No request path calls it until FRD-04. It is computed on read from the fraud-signals table and never stored on the user row. The signal
weights are unchanged (`FraudDetectionService.SignalWeight`: `GPS_ANOMALY` 25,
`FRAUD_DUPLICATE_LISTING` 20, `FRAUD_VELOCITY_EXCEEDED` 15, `PRICE_ANOMALY` 10, any other type 10).

### Rule 6: Duplicate and Same-Day Trips (3.43.0)

Persona simulation 2026-11-19, BUG-4: a trucker posted three trips on one route for one morning at 100, 150 and 200 ETB per quintal, and a fourth in another region the same morning; all four were accepted. No rule looked at a trucker's other trips.

**Trigger**: a trip `create` in `SyncFunction.ProcessTripAsync`, after the field rules and the CRITICAL gate (section 17.1), before the write (`SyncFunction.CheckTripCreationFraudAsync`, `FraudDetectionService.CheckTripCreationAsync`).

**Logic**:
```
1. Query TripsTable via TruckerIdCreatedAtIndex GSI, newest first, at most 3 pages:
     PK = truckerId
     FilterExpression: status IN (open, matched) AND attribute_not_exists(deletedAt)
2. Keep the trips other than the one being created whose departureDate falls on the same
   Ethiopia day (Africa/Addis_Ababa, TripDeparture.StartOfEthiopiaDayUtc, trip-listing-api.md 2.2.0)
3. If one of them has the same fromWoreda and toWoreda (outer spaces and case ignored)
   AND the same vehicle (the same vehiclePlate, spaces, dashes and case ignored,
   or no plate on either side):
     read that trip's row from the table, strongly consistent (Query on tripId, Limit 1),
     and judge it again by steps 1 to 3 (status, deletedAt, day, route, vehicle)
     still a duplicate → REJECT
     gone, cancelled, left, deleted or moved to another day → not in the way
     moved to another route or vehicle on the same day → counts for step 4
4. Else, if any trip is left → FLAG
```

**Error (3)**: `FRAUD_DUPLICATE_LISTING` with the message "You already have a trip on this route on that day. Please update your existing trip instead.", nothing written, and a `DUPLICATE_TRIP` signal (weight 0, soft, section 15) on the trucker with the trip as the entity. The wire code is reused because every shipped client already handles it for any entity: permanent, never retried, and explained (`sync-protocol.md` 1.9.0 and 1.10.0). A new code would have been retried by the apps in use until they were updated. Apps from `sync-protocol.md` 1.69.0 on remove the local copy of the refused trip and show a sentence of their own (`errorDuplicateTrip`); older apps keep the local copy and show the listing sentence.

**The refusal never scores**, like the duplicate lot of Rule 1: honest truckers meet it. The web app makes a new trip id on every Save, so a Save whose answer was lost and is pressed again is refused as a duplicate of the first; a trucker who posts a second run of a short route for the same day is refused too. Under `FRAUD_DUPLICATE_LISTING` (20, hard, not capped) a few of those in different hours would reach HIGH or CRITICAL.

**The consistent read**: the trucker index is eventually consistent, and a refusal is final on the client. A phone that syncs "create A, cancel A (or move A to another day), create B on the same route and day" in one batch would otherwise lose B to the index's stale copy of A. So an index hit is only a candidate: the refusal rests on the trip row itself, as the lot check of Rule 1 rests on its BatchGetItem. The flag of step 4 is not confirmed that way (it writes a weight 0 row and refuses nothing). The other direction stays: a trip created a moment ago may not be on the index yet, so two creates within a moment of each other can both pass.

**Action (4)**: does NOT reject. A trucker can chain legs in one day (out and back, or on to the next town) and an owner can post two trucks, so the trip is written, and then one `TRIP_SAME_DAY` signal is recorded on the trucker with the new trip as the entity. Its weight is 0 (section 15): the row is in Fraud Review for an admin, and it never moves the score, the tier or the payout delay.

**Choices**:
- The price is not part of the rule. `departureDate` is the instant the trucker picked; only its Ethiopia day counts, so two posts for the same morning or for the morning and the evening of one day are the same day.
- Only `open` and `matched` trips hold a route and day. A trip that left (`inTransit`, `delivered`) or was cancelled frees it.
- One truck, one trip on a route per day: a trucker who makes two runs of a short route in a day raises the capacity of the first trip instead (the refusal's message says so). Two different plates are two trucks and are only flagged. A plate missing on either side counts as the same truck, since the apps do not require one; otherwise leaving it out would pass the rule.
- **Honest cases refused by design**, kept: an owner of two trucks who posts both on one route and day without a plate on one of them (the app's sentence says to add the plate number, and then the second trip is accepted); and a second run of the same truck on the same route and day (the trucker raises the first trip's capacity). Neither costs any score, and an admin sees the `DUPLICATE_TRIP` row.
- The trip's own id is skipped, so a replayed create reaches the id conflict.
- A check that cannot run (a failed index read, a failed read of the trip row, no trips table configured on the service) lets the create go on and logs a warning: the rule never blocks a trucker because a read failed.
- Updates are not checked (a trip moved onto another trip's route and day passes), and the index read is eventually consistent, so two creates within a moment of each other can both pass. Kept.
- Infra: none. The sync Lambda already reads the trips table and its indexes; only it sets `FraudDetectionService.TripsTable`.

### Rule 7: Review-Only Flags and Evidence (3.44.0)

Persona simulation 2026-11-19, the findings first set aside as product decisions (BUG-3, BUG-5, BUG-6, BUG-7, BUG-8, BUG-14). The rule for all of them: an honest user is never blocked. Each fix is evidence for an admin, a weight 0 flag, or one narrow and explained refusal.

**The three flags** (`SyncFunction.AbuseFlags.cs`). Each is weight 0 and soft (section 15), is written on the user whose own request it observes (so the attribution guard of section 14.3 is not involved), is written only after the business write succeeded, refuses nothing and never changes the answer. A failed read or write is logged and ignored. Like every signal they are limited to one row per user, type and UTC hour (section 14.3), so a second entity in the same hour writes no second row.

| Signal | Trigger | On | Entity | What is not flagged |
|---|---|---|---|---|
| `PICKUP_NO_FIX` (BUG-5, FUP-448) | A delivery `update` to `pickedUp` by the delivery's trucker that carries no `gpsPickup`. The pickup is accepted as before: a rural phone may have no fix | the trucker | the delivery | a pickup with a fix; a self-pickup (it has no trucker pickup, and its confirmation requires a fix); a refused pickup |
| `ORDER_ROUTE_MISMATCH` (BUG-7) | An order `create` with a trip whose `fromWoreda` is neither the listing's `woreda` nor its `locationName`. Names are compared as people type them: outer spaces, case and runs of inner spaces ignored. The order is accepted: place names are free text on the server | the buyer | the order | an order without a trip; a listing with neither name; a trip without `fromWoreda`; a name that matches either listing field |
| `CHAT_CONTACT_BEFORE_DELIVERY` (BUG-14) | A stored message on an `order` or `delivery` thread whose body holds a phone number (`Validation.ContactInText`, the scanner of the listing text) while the order is not yet `delivered`, `disputed`, `dispute_resolved`, `disbursing` or `settled`. The message is stored as sent: contact is open after the accept by design (ESC-48) | the sender | the order (a delivery thread: the delivery's order) | a message without a number; a number once the order is delivered or in dispute; a refused message |

- `PICKUP_NO_FIX` and `ORDER_ROUTE_MISMATCH` are at most one row per entity because the transition and the create happen once. `CHAT_CONTACT_BEFORE_DELIVERY` is at most one row per order and sender: the write is skipped when the sender already holds a row of the type on the order (`HasSignalAsync`, any review status). On top of that the signal writer keeps one row per user, type and UTC hour (section 14.3), so a second entity of the same user in the same hour (a second pickup without a fix, a number on a second order) writes no row. The writer has no per-entity key, and changing the key would loosen the hourly bound that keeps a burst from filling the partition; for review-only flags the miss is accepted.
- The chat flag's description is a fixed sentence that names the thread kind. It never holds the message text or the number. The order and, for a delivery thread, the delivery are read only for a body with a number.
- The route flag's description holds the trip's `fromWoreda` and the listing's `woreda` (or `locationName`), each cut at 60 characters: text every buyer can already read on the listing and the trip.
- Honest cases that are flagged, by design: a trucker in a valley without a fix; a trip named after the town when the listing names the woreda and a different `locationName`; names in two scripts (Amharic and Latin); a farmer who gives a number for the unloading. None costs any score, tier or payout delay, however many rows (tested with 20).

**The dispute evidence** (BUG-6, `escrow-protocol.md` 2.28.0, `Helpers/DisputeHandoffEvidence.cs`). When a dispute is created (`POST /escrow/dispute`, a delivery dispute through sync, a system dispute) the escrow is stamped with the server-only map `disputeHandoffEvidence`: the delivery and its status, for the pickup and for the confirmation the time, how it was proven (`qr` or `code`), who did it and whether a GPS fix was sent, and `confirmedByDisputer` when the user who opened the dispute is the one who confirmed receipt. Admin routes only (the Disputes list and the dispute page); never on a buyer's, farmer's or trucker's read. No refusal, no signal, no score. The distance of each fix to its planned point is not stamped: the dispute page reads it live (FRD-14).

**The one refusal** (BUG-8, `escrow-protocol.md` 2.28.0): a buyer's `not_delivered` dispute while the delivery is `pickedUp` or `inTransit` and its deadline (T8) has not passed is refused with `422 ESCROW_INVALID_TRANSITION` and the time from which it can be raised. Every other reason, the farmer's disputes, and a dispute after the deadline or after the delivery are unchanged. No signal is written for the refusal.

**Ratings between linked accounts** (BUG-3, `rating-api.md` 1.7.0). A rating whose rater and ratee are one identity (`RelationshipPatternRules.SelfTradeReason`: the same phone number or Fayda ID) or have signed in on a common install (`SharedDeviceCount` on `knownDevices`, the rule of `SHARED_DEVICE_TRADE`) is stored with `inAggregate: false` and `aggregateExclusion: linked_accounts`. It never enters the ratee's `ratingSum` and `ratingCount`, the summary walk skips it, and the backfill and the heal never add it (they read only ratings without `inAggregate`). The answer to the rater is the `success` every rating gets. Decided at the rating create from the two users rows; the hourly scan's `SHARED_DEVICE_TRADE` and `SELF_TRADE` rows are not read (a row an admin approved as a false positive would still exclude, and the read cannot tell). A family or cooperative phone loses only the effect of rating each other. No signal is written: the scan already writes one for the order.

---

## 3. Architecture

### 3.1 Component Overview

```
┌──────────────────────────────────────────────────────────────┐
│                       MOBILE (Flutter)                        │
│                                                               │
│  ┌──────────────────┐  ┌────────────────┐                    │
│  │ CropListingBloc   │  │ SyncExecutor   │                    │
│  │ (advisory pre-    │  │ (handles fraud │                    │
│  │  check: velocity  │  │  error codes   │                    │
│  │  + dup warning)   │  │  from server)  │                    │
│  └──────────────────┘  └──────┬─────────┘                    │
│                               │                               │
└───────────────────────────────┼──────────────────────────────┘
                                │ POST /sync (crop + delivery ops)
                                │ POST /escrow/initiate
                                ▼
┌──────────────────────────────────────────────────────────────┐
│                   SERVER (.NET 10 AOT)                         │
│                                                               │
│  ┌────────────────────────────────────────────────────┐      │
│  │              IFraudDetectionService                  │      │
│  │  CheckListingCreationAsync()                         │      │
│  │  CheckPaymentVelocityAsync()                         │      │
│  │  CheckGpsConsistency()                               │      │
│  │  RecordListingCreatedAsync()                         │      │
│  │  RecordPaymentInitiatedAsync()                       │      │
│  │  RecordFraudSignalAsync()                            │      │
│  │  GetUserRiskScoreAsync()  (FRD-02, no caller yet)    │      │
│  └──┬─────────────────────────────────────────────┬────┘      │
│     │                                             │            │
│     ▼                                             ▼            │
│  ┌────────────────┐  ┌────────────────┐  ┌──────────────┐    │
│  │ CropsTable     │  │ RateLimitsTable│  │ FraudSignals │    │
│  │ (2 new GSIs)   │  │ (velocity keys)│  │ Table (NEW)  │    │
│  └────────────────┘  └────────────────┘  └──────────────┘    │
│                                                               │
│  Integration points:                                          │
│  ├── SyncFunction.ProcessCropListingAsync (Rules 1,2,3)       │
│  ├── SyncFunction.ProcessDeliveryAsync (Rule 4)               │
│  └── EscrowFunction.HandleInitiateAsync (Rule 3)              │
└──────────────────────────────────────────────────────────────┘
```

### 3.2 Interface

```csharp
// server/src/Services/IFraudDetectionService.cs (as on main; comments abridged)
namespace WeredaConnect.Server.Services;

public interface IFraudDetectionService
{
    // Velocity, duplicate, price anomaly. Call BEFORE _cropRepo.CreateAsync().
    Task<FraudCheckResult> CheckListingCreationAsync(
        string farmerId, string cropType, decimal pricePerKg);

    // Payment velocity. Call BEFORE _escrowService.InitiateAsync().
    Task<FraudCheckResult> CheckPaymentVelocityAsync(string userId);

    // Pure computation, no DB calls.
    FraudCheckResult CheckGpsConsistency(
        double? pickupLat, double? pickupLng,
        double? dropoffLat, double? dropoffLng,
        string fromWoreda, string toWoreda);

    // Persist a signal for admin review and scoring. No-op when the signals
    // table is not configured. Best-effort: callers wrap it in try/catch so a
    // failed write never blocks the operation.
    Task RecordFraudSignalAsync(
        string userId, string signalType, string? entityId,
        string entityType, string? description);

    // Velocity counters. Call AFTER the create or initiation succeeds.
    Task RecordListingCreatedAsync(string farmerId);
    Task RecordPaymentInitiatedAsync(string userId);

    // FRD-02. Score, enforcement score, tier (LOW, MEDIUM, HIGH, CRITICAL), Truncated and
    // Source (Computed, TableNotConfigured, Unavailable). Never throws. Section 14.
    Task<RiskScoreResult> GetUserRiskScoreAsync(string userId);

    // ESC-33. A signal onto a user other than the caller, behind the guard of section 14.3.
    Task<AttributedSignalOutcome> RecordAttributedSignalAsync(
        string targetUserId, string sourceUserId, string signalType, string entityId,
        string entityType, string? description);
}
```

### 3.3 DTO

```csharp
// server/src/Models/FraudDtos.cs
namespace WeredaConnect.Server.Models;

public sealed record FraudCheckResult
{
    public required bool IsAllowed { get; init; }
    public bool IsFlagged { get; init; }
    public string? ErrorCode { get; init; }
    public string? Message { get; init; }
    public string? FlagReason { get; init; }

    public static FraudCheckResult Allowed() =>
        new() { IsAllowed = true };

    public static FraudCheckResult Flagged(string flagReason, string message) =>
        new() { IsAllowed = true, IsFlagged = true, FlagReason = flagReason, Message = message };

    public static FraudCheckResult Rejected(string errorCode, string message) =>
        new() { IsAllowed = false, ErrorCode = errorCode, Message = message };
}

// FRD-02 (section 14). Server-internal: never serialized, never returned to clients (section 17).
public enum RiskTier { Low, Medium, High, Critical }
public enum RiskScoreSource { Computed, TableNotConfigured, Unavailable }

public sealed record RiskScoreResult
{
    public required int Score { get; init; }            // includes AI advisory weight
    public required int EnforcementScore { get; init; } // without it; decides CRITICAL
    public required RiskTier Tier { get; init; }
    public bool Truncated { get; init; }
    public RiskScoreSource Source { get; init; } = RiskScoreSource.Computed;
}
```

### 3.4 Implementation

```csharp
// server/src/Services/FraudDetectionService.cs
namespace WeredaConnect.Server.Services;

public sealed class FraudDetectionService : IFraudDetectionService
{
    private readonly IAmazonDynamoDB _dynamoDb;
    private readonly string _cropsTable;
    private readonly string _fraudSignalsTable;
    private readonly IRateLimitRepository _rateLimitRepo;

    // Thresholds (internal for testing)
    internal const int MaxListingsPerHour = 5;
    internal const int ListingVelocityTtlSeconds = 3600;
    internal const int MaxPaymentsPerHour = 5;          // escrow-protocol.md: 5 initiations per buyer per hour
    internal const int PaymentVelocityTtlSeconds = 3600;
    internal const double DuplicateListingWindowHours = 1.0;
    internal const double PriceTolerancePercent = 0.05;
    internal const int PriceAnomalyMinSamples = 5;
    internal const int PriceAnomalySampleSize = 50;
    internal const decimal PriceAnomalySpreadMultiplier = 3.0m; // FUP-135: median and MAD, Rule 2
    internal const decimal MadToStdDev = 1.4826m;
    internal const decimal PriceAnomalyMinSpreadOfMedian = 0.10m;
    internal const double GpsSpoofingThresholdKm = 1.0;
    internal const int SignalTtlDays = 30;

    // Signal weights live in SignalWeight(signalType):
    //   GPS_ANOMALY 25, FRAUD_DUPLICATE_LISTING 20, FRAUD_VELOCITY_EXCEEDED 15,
    //   PRICE_ANOMALY 10, anything else 10.
    // Risk tiers, credit cap and window: planned, section 14.5 (RISK_* env overrides).

    public FraudDetectionService(
        IAmazonDynamoDB dynamoDb,
        string cropsTable,
        string fraudSignalsTable,
        IRateLimitRepository rateLimitRepo)
    {
        _dynamoDb = dynamoDb;
        _cropsTable = cropsTable;
        _fraudSignalsTable = fraudSignalsTable;
        _rateLimitRepo = rateLimitRepo;
    }

    // CheckListingCreationAsync runs checks in order:
    // velocity → duplicate → price anomaly
    // Returns on first rejection; flags accumulate.

    // CheckGpsConsistency is pure computation, no DB calls.

    // RecordFraudSignalAsync writes to FraudSignalsTable:
    //   PK: userId, SK: timestamp#signalType
    //   TTL: 30 days from now (expiresAt, epoch seconds)

    // GetUserRiskScoreAsync (FRD-02) queries FraudSignalsTable:
    //   PK = userId, SK >= ISO(now minus RISK_WINDOW_DAYS), newest first,
    //   hourly dedup per type, early exit, page cap. Section 14.
    //   RiskScoreCalculator.cs holds the pure scoring and RiskScoreSettings;
    //   RiskScoreMemo.cs reads each user once per batch or sweep.

    // Implementation: server/src/Services/FraudDetectionService.cs
}
```

### 3.5 Haversine Distance (GPS Check)

```csharp
private static double HaversineDistanceKm(
    double lat1, double lon1, double lat2, double lon2)
{
    const double R = 6371.0; // Earth radius in km
    var dLat = DegreesToRadians(lat2 - lat1);
    var dLon = DegreesToRadians(lon2 - lon1);
    var a = Math.Sin(dLat / 2) * Math.Sin(dLat / 2) +
            Math.Cos(DegreesToRadians(lat1)) * Math.Cos(DegreesToRadians(lat2)) *
            Math.Sin(dLon / 2) * Math.Sin(dLon / 2);
    var c = 2 * Math.Atan2(Math.Sqrt(a), Math.Sqrt(1 - a));
    return R * c;
}
```

AOT-safe: uses only `System.Math`.

---

## 4. Data Model

### 4.1 No Changes to Existing Tables (Rules 1-4)

All fraud queries for Rules 1-4 reuse existing tables:

| Query | Table | Index | Key Condition | Filter |
|-------|-------|-------|---------------|--------|
| Recent farmer listings | CropsTable | **FarmerIdCreatedAtIndex** (NEW GSI) | `farmerId = X AND createdAt >= Y` | `attribute_not_exists(deletedAt)` |
| Recent prices by crop | CropsTable | **CropTypeCreatedAtIndex** (NEW GSI) | `cropType = X` (desc, limit 50) | `attribute_not_exists(deletedAt)` |
| Listing velocity count | RateLimitsTable | Primary key | `pk = "FRAUD_LISTING#farmerId#hour"` | none |
| Payment velocity count | RateLimitsTable | Primary key | `pk = "FRAUD_PAYMENT#userId#hour"` | none |

### 4.2 New GSIs on CropsTable

#### GSI: FarmerIdCreatedAtIndex

| Property | Value |
|----------|-------|
| **Partition key** | `farmerId` (String) |
| **Sort key** | `createdAt` (String, ISO 8601) |
| **Projection** | `INCLUDE`: `cropType`, `pricePerKg`, `deletedAt` |
| **Purpose** | Duplicate listing detection (Rule 1) |

#### GSI: CropTypeCreatedAtIndex

| Property | Value |
|----------|-------|
| **Partition key** | `cropType` (String) |
| **Sort key** | `createdAt` (String, ISO 8601) |
| **Projection** | `INCLUDE`: `pricePerKg`, `deletedAt` |
| **Purpose** | Price anomaly statistical check (Rule 2) |

### 4.3 New DynamoDB Table: FraudSignalsTable (Rule 5)

| Property | Value |
|----------|-------|
| **Table name** | `wereda-connect-{env}-fraud-signals` |
| **Partition key** | `userId` (String) |
| **Sort key** | `signalKey` (String), format `{ISO timestamp}#{signalType}` (the whitelist row uses `~whitelist`, section 20) |
| **TTL attribute** | `expiresAt` (Number, epoch seconds): auto-deletes rows after 30 days. Never renamed on the live table (section 20) |
| **Billing** | PAY_PER_REQUEST |

**Attributes per item** (as written by `FraudDetectionService.RecordFraudSignalAsync`):
```
userId:      "farmer-123"
signalKey:   "2026-02-23T14:00:00Z#FRAUD_DUPLICATE_LISTING"
signalId:    base64url("{userId}|{signalKey}")   (opaque single id for the admin API path)
signalType:  "FRAUD_DUPLICATE_LISTING"
severity:    "high" | "medium" | "low"           (from weight: 20 and above high, 10 and above medium)
description: "A similar listing already exists…" (human-readable check message)
status:      "pending"                           (becomes "reviewed" after admin action)
entityId:    "crop-456"                          (omitted when unknown)
entityType:  "crop" | "delivery" | "escrow"
weight:      20
createdAt:   "2026-02-23T14:00:00Z"
expiresAt:   1743868800  (Unix epoch, 30 days from creation)
sourceUserId: "buyer-9"                           (ESC-33: only on a row written onto a user other than the one whose request caused it, section 14.3)
recordType:  "signal" since FUP-103 (absent on rows written before, still read as signals); "whitelist" from FRD-05, "credit" from FRD-10 (section 20); "attribution_slot" from ESC-33, the guard's slot rows keyed "!attr#..." (section 14.3), which sort before every timestamp and are in no windowed read
```

**Admin review semantics**: the admin API addresses a signal by `signalId`
(base64url of `userId|signalKey`) so `POST /admin/fraud-signals/{id}/action`
can reconstruct the composite table key without a scan. The review action
sets `status = "reviewed"` (the admin UI keys on that value) and records the
chosen verb (`approve`/`reject`/`whitelist`) in `resolution`, plus
`reviewedBy`/`reviewedAt`/`reviewNotes`. Since FRD-05 it accepts only those
three verbs, exactly, and has side effects (section 19).

**Producers**: signals are recorded best-effort (never blocking the underlying
operation) at three sites: listing creation in `SyncFunction` (hard rejects
`FRAUD_VELOCITY_EXCEEDED`/`FRAUD_DUPLICATE_LISTING` and the soft
`PRICE_ANOMALY` flag), delivery GPS checks in `SyncFunction` (`GPS_ANOMALY`, on
the confirming buyer; behind `reputationPenalties` also on the delivery's trucker,
judged from the trucker's own check-ins since FUP-203, section 15.3),
escrow initiation velocity rejections in `EscrowFunction`
(`FRAUD_VELOCITY_EXCEEDED`), and since ESC-48 a buyer's transport-failure cancel
in `SyncFunction` (`CONTACT_THEN_TRANSPORT_CANCEL`, next paragraph).

**`CONTACT_THEN_TRANSPORT_CANCEL` (ESC-48, order-lifecycle.md 1.18.0)**: the
parties of an order may reach each other once the farmer accepted the paid
order. A buyer who then cancels after a transport failure (no pickup by the
pickup deadline) gets a full refund, which is also how a trade agreed off the
platform would end. Each such cancel of an order whose contact had opened writes
one signal on the buyer (`entityType: order`, `entityId` the order id, the
farmer id in the description, never a phone number), with the default weight
10. One cancel is not fraud; a buyer who repeats it, or one farmer who appears
in many of them, is what the review is for. The weight stays the default until
the risk engine (section 14) is built and tuned.

FUP-48 (built 2026-11-30): every such row is a pending signal, so the buyer is
in Fraud Review's To review list from the first cancel. That alone does not
show the repetition: an admin who approves an ambiguous cancel drops it from the
score, so the next one shows alone at 10 (LOW), and the writer keeps one row per
user, type and hour, so cancels in one hour (in one request or in several)
leave one row. So the count comes from the orders, not from the signal rows:
from the buyer's third order created in the last 30 days that the buyer
cancelled the same way (status `cancelled`, `cancelledBy` the buyer,
`cancelReason` `transport_failed_buyer_cancelled`, the farmer had accepted, no
admin override; `TransactionPatternService.BuyerTransportCancelsAfterContactAsync`,
one read of `BuyerIdCreatedAtIndex`, newest first, at most the page cap; the
order just cancelled and the same /sync batch's always count, as the index can
lag), the cancel writes `TRANSPORT_CANCEL_REPEAT` (weight 0, review only, hard)
on the buyer, the order as the entity, its description naming the count and up
to 10 order ids (`SyncFunction.RecordTransportCancelRepeatAsync`). At most one
row per hour (the writer's key): a later cancel in the same hour writes nothing, and the next hour's row names it. Known limit: the read stops at the page cap (`FRAUD_PATTERN_MAX_PAGES`, 2 pages of 50 newest orders), so a buyer with more orders than that in 30 days is undercounted; each `CONTACT_THEN_TRANSPORT_CANCEL` row still reaches the queue. The window is on the order's creation, not its cancel.
`HasSignalAsync` on the order first, so a retried cancel writes no second row; a
failure logs and never changes the cancel. The farmer side (FUP-607, built
2026-12-08): the same cancel then counts the farmer's orders created in the
last 30 days that their buyers (one or several) cancelled the same way
(`TransactionPatternService.FarmerTransportCancelsAfterContactAsync`, the same
conditions on one read of `FarmerIdCreatedAtIndex`, newest first, at most the
page cap, plus this order and the same batch's), and from the third writes
`TRANSPORT_CANCEL_REPEAT` on the farmer, the order as the entity, its
description naming the count and up to 10 order ids
(`SyncFunction.RecordFarmerTransportCancelRepeatAsync`), with the buyer side's
hour limit, retry check and best effort. Before it, the farmer whose refused
handoff led to the cancel got no row of their own, and only a pair that
repeated it at least three times in 7 days was flagged on both sides by
`REPEATED_PAIR` (FRD-15); a pair repeating weekly, or one farmer with a
different buyer each time, now shows on the farmer. The same type on both
sides: it weighs 0 and only keeps the account in Fraud Review, and the
description says which side the row is on. Its limits are the buyer side's
(the page cap, the window on the order's creation), and a farmer is never
refused or scored for it: the cancel may have been a trucker's no-show, which
the review judges. The trucker part of FUP-48 (a buyer naming
any open trip revealed its trucker's phone at accept) is gone since ESC-15: the
trucker joins the contact only after committing to the transport
(`ContactReveal`).

**Transaction pattern signals (FRD-09)**: six flag-only rules write after a
payment, a committed cancel, a buyer's dispute or a delivery confirm succeeded
(section 15.1), with the observed order, escrow, delivery or trip as the entity.

**Credit rows (FRD-10)**: not signals. escrow-cron writes one `CLEAN_DELIVERY`
row per party after the auto-release of a clean trade (section 20; in live
mode the admin Lambda writes it when the auto-release's manual payout is
recorded, FUP-137), never through `RecordFraudSignalAsync`, whose hourly key would fold two clean
deliveries in one hour into one credit.

**Why a separate table instead of an attribute on UsersTable**: Individual fraud signals need a time-series query pattern (PK=userId, SK=timestamp) that doesn't fit the UsersTable schema (PK=userId, no SK). Storing signals as a list attribute would require read-modify-write which is not atomic. A separate table allows clean TTL-based expiry and efficient range queries.

**The risk score is computed on read** (section 14) by summing the counted weights in the window with the dedup and caps of section 14.2. No separate risk score storage: that avoids stale scores and keeps the model simple. Built in FRD-02; no request path calls it until FRD-04.

### 4.4 Mobile Isar Schema: Enum Values Only

Fraud detection adds no Isar collection or field on the mobile client:
- Fraud rejections arrive as standard sync error codes (`FRAUD_DUPLICATE_LISTING`, `FRAUD_VELOCITY_EXCEEDED`, `FRAUD_ACCOUNT_HELD`)
- Flagged operations succeed normally: `isFlagged` is server-side metadata only
- FRD-06 appended `held` and `unknown` to the `PaymentStatus` enum on mobile and web (append only, stored by name, so rows written before read the same and nothing migrates; section 18.7). `unknown` is what the client reads for an escrow status it does not know

### 4.5 Velocity Key Design

Velocity keys in `RateLimitsTable` use hour bucketing for natural TTL expiry:

| Key Pattern | Example | TTL |
|-------------|---------|-----|
| `FRAUD_LISTING#{farmerId}#{hourBucket}` | `FRAUD_LISTING#farmer-123#2026-02-21T14` | 3600s |
| `FRAUD_PAYMENT#{userId}#{hourBucket}` | `FRAUD_PAYMENT#buyer-456#2026-02-21T14` | 3600s |

---

## 5. Server-Side Integration

The snippets in this section are the 2.0.0 design and are kept for the rationale; the code is authoritative. Since then `RecordFraudSignalAsync` takes `entityType` and `description`, the sync call sites wrap it in `SyncFunction.TryRecordFraudSignalAsync` (best-effort), and the payment velocity rejection is returned as `429 ESCROW_011`.

### 5.1 SyncFunction: Listing Creation (Rules 1, 2, 3)

**File**: `server/src/Functions/SyncFunction.cs`
**Method**: `ProcessCropListingAsync`, `case "create":` block

**Changes**:

1. Add `IFraudDetectionService?` field to `SyncFunction`:
```csharp
private readonly IFraudDetectionService? _fraudService;
```

2. Initialize in default constructor (after `_rateLimitService`):
```csharp
var fraudSignalsTable = Environment.GetEnvironmentVariable("FRAUD_SIGNALS_TABLE") ?? "";
_fraudService = new FraudDetectionService(
    _dynamoDb, cropsTable, fraudSignalsTable,
    new RateLimitRepository(_dynamoDb, rateLimitTable));
```

3. Add optional parameter to test constructor:
```csharp
public SyncFunction(ISyncMetadataRepository syncMetadataRepo, ICropRepository cropRepo,
    IAmazonDynamoDB dynamoDb, string tripsTable, string deliveriesTable,
    IRateLimitService? rateLimitService = null,
    IFraudDetectionService? fraudService = null)
{
    // ... existing assignments ...
    _fraudService = fraudService;
}
```

4. In `ProcessCropListingAsync`, `case "create":`, after field whitelist check:
```csharp
// ── Fraud detection (F-14) ──
if (_fraudService != null)
{
    var cropType = operation.Data.GetValueOrDefault("cropType")?.ToString() ?? "";
    var pricePerKg = 0m;
    if (operation.Data.TryGetValue("pricePerKg", out var ppkObj))
        decimal.TryParse(ppkObj?.ToString(), out pricePerKg);

    var fraudCheck = await _fraudService.CheckListingCreationAsync(
        authenticatedUserId!, cropType, pricePerKg);

    if (!fraudCheck.IsAllowed)
    {
        await _fraudService.RecordFraudSignalAsync(
            authenticatedUserId!, fraudCheck.ErrorCode!, operation.EntityId);
        return new SyncOperationResult
        {
            OperationId = operation.OperationId,
            Status = "error",
            Message = $"{fraudCheck.ErrorCode}: {fraudCheck.Message}"
        };
    }

    if (fraudCheck.IsFlagged)
    {
        operation.Data["isFlagged"] = true;
        operation.Data["flagReason"] = fraudCheck.FlagReason ?? "UNKNOWN";
        await _fraudService.RecordFraudSignalAsync(
            authenticatedUserId!, fraudCheck.FlagReason!, operation.EntityId);
        context.Logger.LogWarning(
            $"Fraud flag on listing {operation.EntityId}: {fraudCheck.FlagReason}");
    }
}
```

5. After successful `_cropRepo.CreateAsync()`:
```csharp
if (createResult.IsSuccess && _fraudService != null)
{
    await _fraudService.RecordListingCreatedAsync(authenticatedUserId!);
}
```

### 5.2 SyncFunction: Delivery GPS Check (Rule 4)

**File**: `server/src/Functions/SyncFunction.cs`
**Method**: `ProcessDeliveryAsync`
**Location**: When delivery status transitions to `delivered`

```csharp
if (_fraudService != null && operation.Data != null)
{
    double? pickupLat = null, pickupLng = null;
    double? dropoffLat = null, dropoffLng = null;
    string fromWoreda = "", toWoreda = "";

    // Extract GPS coordinates
    if (operation.Data.TryGetValue("gpsPickup", out var gpObj)
        && gpObj is Dictionary<string, object> gp)
    {
        if (gp.TryGetValue("latitude", out var lat)) pickupLat = Convert.ToDouble(lat);
        if (gp.TryGetValue("longitude", out var lng)) pickupLng = Convert.ToDouble(lng);
    }
    if (operation.Data.TryGetValue("gpsDropoff", out var gdObj)
        && gdObj is Dictionary<string, object> gd)
    {
        if (gd.TryGetValue("latitude", out var lat)) dropoffLat = Convert.ToDouble(lat);
        if (gd.TryGetValue("longitude", out var lng)) dropoffLng = Convert.ToDouble(lng);
    }

    fromWoreda = existingDelivery?["fromWoreda"]?.ToString() ?? "";
    toWoreda = existingDelivery?["toWoreda"]?.ToString() ?? "";

    var gpsCheck = _fraudService.CheckGpsConsistency(
        pickupLat, pickupLng, dropoffLat, dropoffLng, fromWoreda, toWoreda);

    if (gpsCheck.IsFlagged)
    {
        operation.Data["gpsAnomalyFlag"] = true;
        await _fraudService.RecordFraudSignalAsync(
            authenticatedUserId!, "GPS_ANOMALY", operation.EntityId);
        context.Logger.LogWarning(
            $"GPS anomaly on delivery {operation.EntityId}: {gpsCheck.Message}");
    }
}
```

### 5.3 EscrowFunction: Payment Velocity (Rule 3)

**File**: `server/src/Functions/EscrowFunction.cs`
**Method**: `HandleInitiateAsync`

**Changes**:

1. Add `IFraudDetectionService?` field:
```csharp
private readonly IFraudDetectionService? _fraudService;
```

2. Initialize in default constructor (after `_escrowService`):
```csharp
var cropsTable = Environment.GetEnvironmentVariable("CROPS_TABLE") ?? "";
var fraudSignalsTable = Environment.GetEnvironmentVariable("FRAUD_SIGNALS_TABLE") ?? "";
var rateLimitTable = Environment.GetEnvironmentVariable("RATE_LIMITS_TABLE") ?? "";
if (!string.IsNullOrEmpty(rateLimitTable))
{
    _fraudService = new FraudDetectionService(
        dynamoDb, cropsTable, fraudSignalsTable,
        new RateLimitRepository(dynamoDb, rateLimitTable));
}
```

3. In `HandleInitiateAsync`, after `userId` extraction:
```csharp
if (_fraudService != null)
{
    var fraudCheck = await _fraudService.CheckPaymentVelocityAsync(userId);
    if (!fraudCheck.IsAllowed)
    {
        await _fraudService.RecordFraudSignalAsync(
            userId, fraudCheck.ErrorCode!, "escrow-velocity");
        return LambdaResponse.Error(429, fraudCheck.ErrorCode!, fraudCheck.Message!);
    }
}
```

4. After successful initiation:
```csharp
if (_fraudService != null && result.IsSuccess)
{
    await _fraudService.RecordPaymentInitiatedAsync(userId);
}
```

---

## 6. Mobile-Side Design

### 6.1 Client Scope (FRD-06)

The server decides everything. The client (mobile and web):
1. Handles the fraud error codes from sync responses and the escrow routes (section 6.2; `FRAUD_ACCOUNT_HELD` in section 17.3)
2. Reads the escrow status as an open set and shows `held` as "Under Review" on escrow and order screens, with no action the server refuses while held (section 18.7)
3. Optionally displays client-side advisory warnings (velocity, duplicate)

No new Isar collection or field; `PaymentStatus` gained `held` and `unknown` (section 4.4).

### 6.2 Error Code Handling

The server returns these new error codes:

| Error Code | HTTP Status | User Action |
|------------|-------------|-------------|
| `FRAUD_DUPLICATE_LISTING` | 400 (via sync `error`) | Edit existing listing instead |
| `FRAUD_VELOCITY_EXCEEDED` | 429 (sync `error` or HTTP 429 as `ESCROW_011`) | Wait and retry |
| `FRAUD_ACCOUNT_HELD` | 403 (REST) or sync `error`; sent since FRD-04 | Show "account under review", do not retry; FRD-06 adds the strings (section 17.3) |

In the sync error handler (`SyncExecutor` or per-screen error handling):

```dart
// When sync returns status: "error"
if (message.contains('FRAUD_DUPLICATE_LISTING')) {
  showError(context.l10n.fraudDuplicateListing);
} else if (message.contains('FRAUD_VELOCITY_EXCEEDED')) {
  showError(context.l10n.fraudVelocityExceeded);
}
```

**Flagged operations** (price anomaly, GPS anomaly) do NOT return errors. They succeed normally. The mobile app does not need to handle flags.

### 6.3 Client-Side Advisory Pre-Checks (Optional Enhancement)

For better UX, the mobile app can add lightweight pre-checks in `CropListingRepository.createListing()`:

```dart
// Advisory duplicate check (before enqueuing sync)
final recentListings = await _isar.cropListings
    .filter()
    .farmerIdEqualTo(farmerId)
    .cropTypeEqualTo(cropType)
    .createdAtGreaterThan(DateTime.now().subtract(const Duration(hours: 1)))
    .findAll();

if (recentListings.isNotEmpty) {
  // Show warning dialog, user can proceed anyway
  // Server is authoritative, this is just UX
}
```

This is advisory only: server-side checks are the enforcement layer.

### 6.4 Localization Keys

Add to all three `.arb` files:

| Key | English | Amharic | Afan Oromo |
|-----|---------|---------|------------|
| `fraudDuplicateListing` | "A similar listing already exists. Please update your existing listing instead." | "ተመሳሳይ ዝርዝር አስቀድሞ አለ። እባክዎ ያለውን ዝርዝር ያዘምኑ።" | "Tarreen walfakkaataan duraan jira. Maaloo tarree jiru haaromsi." |
| `fraudVelocityExceeded` | "Too many requests. Please wait a moment and try again." | "በጣም ብዙ ጥያቄዎች። እባክዎ ትንሽ ይጠብቁ እና ደግመው ይሞክሩ።" | "Gaaffiin baay'een ergameera. Maaloo yeroo xiqqoo eegaatii irra deebi'ii yaali." |

### 6.5 Battery/Data Impact

- **Two small reads for the hold (FRD-06)**: order detail reads its order's escrow (`GET /escrow/escrow-order-{orderId}`, only when the order's status can hold money) and the order list reads `GET /escrow/history?status=held` per load (not on filter taps), following `nextToken` up to 4 pages of 50 since FUP-79 (one call for a party with fewer than 50 escrows). Mobile answers both from its Isar cache offline, and after the list's pages re-reads by id a cached held escrow they did not list, at most 5 per load and none after a failed read (section 18.6). Everything else piggybacks on the existing sync and escrow endpoints
- **No background processing**: No new timers, workers, or periodic tasks on mobile
- **Minimal Isar impact**: Optional advisory check is a single indexed query (<1ms)

---

## 7. Infrastructure Changes

### 7.1 CDK Changes: New GSIs on CropsTable

Add to `infra/lib/stacks/database-stack.ts` after existing `StatusCreatedAtIndex`:

```typescript
// F-14: Fraud detection: duplicate listing detection
this.cropsTable.addGlobalSecondaryIndex({
  indexName: 'FarmerIdCreatedAtIndex',
  partitionKey: { name: 'farmerId', type: dynamodb.AttributeType.STRING },
  sortKey: { name: 'createdAt', type: dynamodb.AttributeType.STRING },
  projectionType: dynamodb.ProjectionType.INCLUDE,
  nonKeyAttributes: ['cropType', 'pricePerKg', 'deletedAt'],
});

// F-14: Fraud detection: price anomaly statistical check
this.cropsTable.addGlobalSecondaryIndex({
  indexName: 'CropTypeCreatedAtIndex',
  partitionKey: { name: 'cropType', type: dynamodb.AttributeType.STRING },
  sortKey: { name: 'createdAt', type: dynamodb.AttributeType.STRING },
  projectionType: dynamodb.ProjectionType.INCLUDE,
  nonKeyAttributes: ['pricePerKg', 'deletedAt'],
});
```

### 7.2 CDK Changes: New FraudSignalsTable

Add to `infra/lib/stacks/database-stack.ts`:

```typescript
// F-14: Fraud signals for risk scoring
public readonly fraudSignalsTable: dynamodb.Table;

// In constructor:
const fraudSignals = new WeredaDynamoTable(this, 'FraudSignalsTable', {
  tableName: `${prefix}-fraud-signals`,
  partitionKey: { name: 'userId', type: dynamodb.AttributeType.STRING },
  sortKey: { name: 'signalKey', type: dynamodb.AttributeType.STRING },
  isProd: envConfig.isProd,
});
this.fraudSignalsTable = fraudSignals.table;

// Enable TTL for 30-day auto-cleanup
(this.fraudSignalsTable.node.defaultChild as dynamodb.CfnTable).addPropertyOverride(
  'TimeToLiveSpecification',
  { AttributeName: 'expiresAt', Enabled: true },
);

// Output
new cdk.CfnOutput(this, 'FraudSignalsTableName', {
  value: this.fraudSignalsTable.tableName,
  description: 'DynamoDB Fraud Signals Table (F-14)',
});
```

### 7.3 CDK Changes: Lambda Environment Variables

Add to `api-stack.ts` for SyncFunction and EscrowFunction Lambda definitions:

```typescript
environment: {
  // ... existing env vars ...
  FRAUD_SIGNALS_TABLE: databaseStack.fraudSignalsTable.tableName,
}
```

Grant DynamoDB permissions:
```typescript
databaseStack.fraudSignalsTable.grantReadWriteData(syncFunction);
databaseStack.fraudSignalsTable.grantReadWriteData(escrowFunction);
```

The admin Lambda has the same env and grant. The escrow cron Lambda has neither today; FRD-03 and FRD-04 add them (section 23).

### 7.4 No New Lambda Functions

All fraud detection runs inline within existing Lambda functions:
- `SyncFunction`: listing and delivery fraud checks
- `EscrowFunction`: payment velocity check

No EventBridge rules or scheduled jobs for the rules. The risk score is computed on read (section 14). FRD-15 adds no Lambda either: its relationship scan is a third hourly action of the existing order-cron Lambda (section 15.2).

---

## 8. AOT Compliance

### 8.1 DTO Registration

Add to `server/src/AppJsonContext.cs`:

```csharp
[JsonSerializable(typeof(FraudCheckResult))]
```

### 8.2 No Reflection Used

- `FraudDetectionService` uses direct DynamoDB `QueryRequest` / `QueryResponse`
- `FraudCheckResult` is a sealed record with static factory methods
- Haversine uses `System.Math`
- Velocity tracking reuses `IRateLimitRepository` (already AOT-safe)
- Risk scoring uses manual DynamoDB marshalling (same as `CropRepository`)

### 8.3 No New NuGet Packages

All logic uses:
- `AWSSDK.DynamoDBv2` (already referenced)
- `System.Math` (BCL)
- `System.Linq` (already used)

---

## 9. API Contract Changes

### 9.1 Sync Response: Error Codes

The sync response `SyncOperationResult.Message` field can now contain:

| Error Code | Meaning | Client Action |
|------------|---------|---------------|
| `FRAUD_DUPLICATE_LISTING` | Same farmer+crop+similar price within 1h; since 3.43.0 also the same lot (crop type, quantity, place) at any price while the first listing is active (Rule 1), and a trip of the same trucker, route, departure day and vehicle (Rule 6) | Show message, suggest editing |
| `FRAUD_VELOCITY_EXCEEDED` | Too many listings per hour | Show message, suggest waiting |
| `FRAUD_ACCOUNT_HELD` | Account under fraud review (risk tier CRITICAL); FRD-04, sync-protocol 1.9.0 (built in 1.25.0) | Permanent; show the message; on a payment revert the local order status (section 17.3) |

These use the existing `status: "error"` response format: no schema changes.

### 9.2 Escrow Endpoints: Errors

`POST /escrow/initiate` and `POST /escrow/order-checkout` return HTTP 429 on the payment velocity
limit. The contract code is `ESCROW_011`; the `FRAUD_VELOCITY_EXCEEDED` signal is recorded on
initiate only:

```json
{
  "error": {
    "code": "ESCROW_011",
    "message": "Maximum 5 payment initiations per hour exceeded."
  }
}
```

Planned (FRD-04): both endpoints return `403` with code `FRAUD_ACCOUNT_HELD` when the caller's risk
tier is CRITICAL (section 17.3), and the risk tier can also raise `AUTH_040` or `AUTH_041` on
initiate (section 17).

### 9.3 No New Endpoints

Fraud detection does not expose any new REST endpoints. All checks are internal to existing endpoints. Risk scores and tiers are internal server-side data, never exposed to clients.

---

## 10. Performance Considerations

| Operation | DynamoDB Cost | Latency Impact |
|-----------|--------------|----------------|
| Velocity check (GetItem) | 0.5 RCU | ~5ms |
| Duplicate detection (GSI Query) | 1-5 RCU | ~10-20ms |
| Price anomaly (GSI Query, 50 items) | 5-10 RCU | ~20-30ms |
| GPS consistency | 0 RCU (pure computation) | <1ms |
| Record fraud signal (PutItem) | 1 WCU | ~5ms |
| **Total per listing creation** | **~7-16 RCU + 1 WCU** | **~40-60ms added** |
| Payment velocity check | 0.5 RCU | ~5ms |
| Risk read (FRD-02; one Query, normally one page, memoized per user) | 1-5 RCU | ~10-20ms |

Acceptable for the sync endpoint which processes 1-5 operations per batch typically.

### Optimizations

- GSI projections are minimal (`INCLUDE`) to reduce read costs
- Velocity checks run first (cheapest): if rejected, skip expensive GSI queries
- `ScanIndexForward = false` on price anomaly ensures newest prices first
- Future: cache recent price statistics in Lambda container memory (reuse)

---

## 11. Testing Strategy

### 11.1 Unit Tests

```
server/tests/Services/FraudDetectionServiceTests.cs ← NEW
```

| Test | Method | Assertion |
|------|--------|-----------|
| Velocity under limit | `CheckListingCreationAsync` | Returns `Allowed()` |
| Velocity at limit | `CheckListingCreationAsync` | Returns `Rejected("FRAUD_VELOCITY_EXCEEDED")` |
| Duplicate exact match | `CheckListingCreationAsync` | Returns `Rejected("FRAUD_DUPLICATE_LISTING")` |
| Duplicate within 5% price | `CheckListingCreationAsync` | Returns `Rejected("FRAUD_DUPLICATE_LISTING")` |
| Duplicate beyond 5% price | `CheckListingCreationAsync` | Returns `Allowed()` |
| Duplicate different cropType | `CheckListingCreationAsync` | Returns `Allowed()` |
| Duplicate deleted listing | `CheckListingCreationAsync` | Returns `Allowed()` (excluded) |
| Duplicate lot at another price (75, 90, 110 after 60), or listed days ago | `CheckListingCreationAsync` with a `ListingLot` | Returns `Rejected("FRAUD_DUPLICATE_LISTING")` with `FlagReason` `DUPLICATE_LOT`; the price band's rejection carries none |
| A second lot: another quantity, another woreda, another field more than 1 km away, another crop type | `CheckListingCreationAsync` with a `ListingLot` | Returns `Allowed()` |
| A sold or deleted listing of the same lot; a replay of the listing's own create | `CheckListingCreationAsync` with a `ListingLot` | Returns `Allowed()` |
| Trip on the same route, Ethiopia day and vehicle as an open or matched one | `CheckTripCreationAsync` | Returns `Rejected("FRAUD_DUPLICATE_LISTING")` with `FlagReason` `DUPLICATE_TRIP` |
| The same, when the trip row read strongly consistent is cancelled, deleted, gone or on another day | `CheckTripCreationAsync` | Returns `Allowed()` |
| Five duplicate lot or duplicate trip refusals in five hours | `RiskScoreCalculator` | Score 0, LOW (the same five under `FRAUD_DUPLICATE_LISTING` are CRITICAL) |
| Trip on another route, or with another plate, the same day | `CheckTripCreationAsync` | Returns `Flagged("TRIP_SAME_DAY")` |
| A trucker's `pickedUp` without `gpsPickup` (Rule 7) | `SyncFunction` delivery update | `success`, one `PICKUP_NO_FIX` on the trucker; with a fix, or refused: none |
| An order on a trip from another place than the listing's (Rule 7) | `SyncFunction` order create | `success`, one `ORDER_ROUTE_MISMATCH` on the buyer; the same place typed differently, the listing's `locationName`, no trip: none |
| A phone number in an order or delivery chat before delivery (Rule 7) | `SyncFunction` message create | `success`, one `CHAT_CONTACT_BEFORE_DELIVERY` on the sender without the text; no number, a delivered order, a second one on the order: none |
| Twenty rows of a Rule 7 flag | `RiskScoreCalculator` | Score 0, LOW; beside a scoring signal they add nothing |
| A rating between accounts on one install, or of one identity (Rule 7) | `SyncFunction` rating create | `success`, `CreateOutsideAggregateAsync`; unrelated accounts: `CreateAsync` |
| Trip on another day, after the earlier one left or was cancelled, or a replay of its own create | `CheckTripCreationAsync` | Returns `Allowed()` |
| Price anomaly far outside the band | `CheckListingCreationAsync` | Returns `Flagged("PRICE_ANOMALY")` |
| Price anomaly within the band | `CheckListingCreationAsync` | Returns `Allowed()` |
| Price anomaly < 5 samples | `CheckListingCreationAsync` | Returns `Allowed()` (skipped) |
| Price anomaly, 999 ETB/kg teff in a sample with test listings at 1,000 (FUP-135) | `CheckListingCreationAsync` | Returns `Flagged("PRICE_ANOMALY")`; in the same sample ordinary prices are allowed and 1 ETB/kg is flagged |
| Price anomaly, most listings at one price (MAD 0) | `CheckListingCreationAsync` | Flags only beyond the 10% spread floor (30% from the median) |
| Payment velocity under limit | `CheckPaymentVelocityAsync` | Returns `Allowed()` |
| Payment velocity at limit | `CheckPaymentVelocityAsync` | Returns `Rejected(...)` |
| GPS inter-woreda < 1km | `CheckGpsConsistency` | Returns `Flagged("GPS_ANOMALY")` |
| GPS same woreda < 1km | `CheckGpsConsistency` | Returns `Allowed()` |
| GPS identical coordinates | `CheckGpsConsistency` | Returns `Flagged("GPS_ANOMALY")` |
| GPS missing coordinates | `CheckGpsConsistency` | Returns `Allowed()` (skipped) |
| GPS normal delivery | `CheckGpsConsistency` | Returns `Allowed()` |
| Risk score (FRD-02, `FraudRiskScoreTests.cs`) | `GetUserRiskScoreAsync` | The list in section 14.7 |
| Risk score decay (FRD-10, `CleanDeliveryCreditServiceTests.cs`, `EscrowCronCleanDeliveryCreditTests.cs`, `CleanDeliveryCreditDynamoDbTests.cs`, credits in `FraudRiskScoreTests.cs`) | `CleanDeliveryCreditService.CreditAsync`, the auto-release, `GetUserRiskScoreAsync` | One credit per party of a clean trade, idempotent per escrow and party, none on a trade with a signal (an approved one excepted), a failed credit never fails the release; the score lowered by 5 per credit, capped, floored at 0 |
| Record fraud signal | `RecordFraudSignalAsync` | DynamoDB PutItem called |

### 11.2 Integration Tests

```
server/tests/Functions/SyncFunctionFraudTests.cs ← NEW
```

| Test | Scenario |
|------|----------|
| Listing creation with fraud rejection | Full sync flow → error response |
| Listing creation with price flag | Full sync flow → success with isFlagged |
| Payment with velocity rejection | Escrow initiate → 429 response |
| Delivery with GPS anomaly | Delivery sync → success with gpsAnomalyFlag |
| Multiple signals accumulate risk (FRD-02, `Integration/FraudRiskScoreDynamoDbTests.cs`, LocalStack) | Rows from the writer are scored; window, partition and newest-first order (whitelist row first); a burst past two 1 MB pages is truncated to CRITICAL |

### 11.3 Mobile Widget Tests

```
mobile/test/features/crop_listing/presentation/widgets/fraud_error_test.dart ← NEW
```

| Test | Scenario |
|------|----------|
| Duplicate listing error displayed | Mock sync error → verify localized message shown |
| Velocity exceeded error displayed | Mock sync error → verify localized message shown |
| Normal creation unaffected | No fraud error → success flow unchanged |

### 11.4 Mock Strategy

- `IAmazonDynamoDB`: mock with NSubstitute (existing pattern)
- `IRateLimitRepository`: mock with NSubstitute
- `IFraudDetectionService`: mock in `SyncFunction` and `EscrowFunction` tests
- DynamoDB GSI queries: mock `QueryAsync` responses

### 11.5 Edge Cases

| Scenario | Expected Behavior |
|----------|-------------------|
| Offline farmer creates 12 listings, syncs all at once | Server rejects after 5th (velocity), remaining get error status; the hourly dedup counts those rejections once in the score (section 14.2) |
| Two devices sync same listing simultaneously | Idempotency key prevents double-processing; fraud check runs once |
| Price database is empty (new crop type) | Price anomaly check skipped (< 5 samples) |
| GPS unavailable in rural area | GPS check skipped, operation proceeds |
| Farmer with a HIGH risk tier creates a listing | Allowed (section 17); at CRITICAL the create is refused with `FRAUD_ACCOUNT_HELD` (planned, FRD-04) |

### 11.6 Adversarial personas against dev (FRD-17)

`scripts/e2e_fraud_personas.py` runs six adversarial personas against the deployed dev API. Each persona registers its own accounts through the mock Fayda provider (`POST /auth/fayda-start`, the mock's `auto=1&phone=<number>`, `POST /auth/fayda-verify`, `POST /auth/register`), from the phone range `+25190017XXXX`, never the shared test users. The script logs in as the dev admin before it creates anything, reads the signals back through `GET /admin/fraud-signals` for both statuses (the list takes one status at a time since FRD-07, and a row an admin rejected is `reviewed` and still counts), and takes each persona's score and tier from the responses' `users[]` (section 19, FRD-07). A replica of section 14.2 recomputes them from the rows as a cross-check, and a disagreement is flagged. It also checks the gates each persona meets. It writes a report to `specs/reports/fraud-personas-<UTC date>.md`.

| Persona | Accounts | Expected signals | Tier | Gate or hold checked |
|---------|----------|------------------|------|----------------------|
| Listing spammer | farmer | `FRAUD_DUPLICATE_LISTING`, `DUPLICATE_LOT` (weight 0, since 3.43.0), `FRAUD_VELOCITY_EXCEEDED`, `PRICE_ANOMALY` when the type's sample allows | MEDIUM | the two duplicate refusals (a price 2 percent away, and since 3.43.0 the same lot at double the price) and the velocity refusals; the 9th create attempt meets the velocity refusal, not `FRAUD_ACCOUNT_HELD`. The 999 ETB/kg teff is a second lot (another quantity) since 3.43.0, so Rule 2 still sees it |
| Self-trader | a farmer and a buyer on one device | none at once; since FRD-15 the hourly scan writes `SHARED_DEVICE_TRADE` on both accounts within the hour (section 15.2), so a `--recheck` sees it | LOW (25 once the scan ran) | the payment with a fresh password passes; a 5-minute-old sign-in meets `AUTH_040` |
| IDOR prober | a buyer and a farmer | buyer: `IDOR_CREATE_CONFLICT`, `ROLE_FORBIDDEN`, `IMMUTABLE_FIELD_CHANGE`; farmer: the same plus `FRAUD_DUPLICATE_LISTING` | HIGH; CRITICAL | `AUTH_041` on the buyer's payment, then `AUTH_040` after a mock Fayda step-up with a 5-minute-old sign-in; a 403 or 404 on another buyer's order over REST (a 200 fails the persona); `FRAUD_ACCOUNT_HELD` on the farmer's next listing; a clean buyer's paid order on the CRITICAL farmer is the hold target |
| Payer mismatch | none | none reachable: dev has the mock gateway and no `/webhooks/telebirr` route | n/a | the route answers 404 |
| GPS spoofer | trucker | `GPS_MOCKED`, `GPS_JUMP`, `IMPOSSIBLE_DELIVERY_TIME` (its trip carries the destination point the rule needs since FUP-265, section 15.1); never `GPS_ANOMALY` on the trucker (Rule 4 writes it on the confirming buyer; the trucker's own row of FUP-203 needs `reputationPenalties`, off in dev, and a mocked check-in is never its evidence) | MEDIUM | none below CRITICAL |
| Confirm-then-dispute buyer | buyer | `DISPUTE_RATE` (2 of 5 paid orders disputed) | LOW | none |

```bash
python3 scripts/e2e_fraud_personas.py --self-test    # offline: persona definitions, score replica, guards
python3 scripts/e2e_fraud_personas.py --dry-run      # the plan and the accounts, no network
python3 scripts/e2e_fraud_personas.py --state-file /tmp/frd17-state.json            # every persona against dev
python3 scripts/e2e_fraud_personas.py --personas idor,gps --report /tmp/frd17.md    # some personas
python3 scripts/e2e_fraud_personas.py --recheck /tmp/frd17-state.json --report specs/reports/fraud-personas-<date>.md
python3 scripts/e2e_fraud_personas.py --recheck /tmp/frd17-state.json --hold-target escrow-order-<id>=<farmerDeadlineAt>
```

Run rules. The script refuses any API but dev unless `--allow-any-api` is passed, and refuses a live or sandbox Fayda authorize host. A full run registers 9 accounts, and `RegisterFunction` allows 10 per IP in a window that opens with the first registration and closes an hour later, so a second full run waits for it. Every request of an account carries one `X-Device-Id`, so no new-device SMS is sent; registration proves the phone through the Fayda claim, so no OTP SMS is sent either. Listings carry photo ids with no upload (the server does not check them at create, `crop-listing-api.md` rule 9), so nothing goes to S3. Payments go through dev's mock gateway. Names and descriptions start with `frd17`; the spam listings and the unpaid or unanswered orders are cleaned up, and the delivered trades, the disputed escrows and the hold target stay (the report lists them). The state file holds the synthetic accounts' passwords: the script refuses a path inside a git checkout and writes it with mode 0600.

What one run can and cannot show. The write limit keeps one row per user, type and hour (section 14.3), so a rerun with the same accounts in the same hour adds nothing, and in one hour a persona reaches CRITICAL only with four types (the IDOR farmer: 40 + 25 + 25 + 20). Only a settlement sweep writes `held` (section 18.1), so the hold of the CRITICAL farmer's escrow is checked with `--recheck` after the order's `farmerDeadlineAt`, when the order cron has cancelled it and the auto-refund sweep has met the gate. `--recheck` reads the held queue (`GET /admin/escrows/held`, FRD-07) and exits 1 when a hold target is past its deadline plus `--hold-grace-hours` (default 2: the order cron, then the hourly sweep) and is not held. The run keeps the target's deadline in the state file; for an older state file, `--hold-target ESCROW_ID=DEADLINE` names it.

---

## 12. File Structure

Files of the delivered rules. Planned additions are listed per task in section 23.

### Server (New Files)

```
server/src/Services/
├── IFraudDetectionService.cs       ← NEW (interface)
├── FraudDetectionService.cs        ← NEW (implementation)

server/src/Models/
├── FraudDtos.cs                    ← NEW (FraudCheckResult)

server/tests/Services/
├── FraudDetectionServiceTests.cs   ← NEW

server/tests/Functions/
├── SyncFunctionFraudTests.cs       ← NEW
```

### Server (Modified Files)

```
server/src/Functions/SyncFunction.cs     ← ADD fraud checks
server/src/Functions/EscrowFunction.cs   ← ADD payment velocity
server/src/AppJsonContext.cs             ← REGISTER FraudCheckResult
```

### Infrastructure (Modified Files)

```
infra/lib/stacks/database-stack.ts       ← ADD 2 GSIs + FraudSignalsTable
infra/lib/stacks/api-stack.ts            ← ADD FRAUD_SIGNALS_TABLE env var
```

### Mobile (Modified Files)

```
mobile/lib/l10n/app_en.arb               ← ADD 2 fraud error strings
mobile/lib/l10n/app_am.arb               ← ADD 2 fraud error strings
mobile/lib/l10n/app_om.arb               ← ADD 2 fraud error strings
```

### Mobile (New Files, Optional)

```
mobile/test/features/crop_listing/presentation/widgets/fraud_error_test.dart ← NEW
```

---

## 13. Implementation Effort Estimate

| Component | Effort | Priority |
|-----------|--------|----------|
| `FraudDetectionService` + interface + DTOs | ~4h | P0 (core) |
| SyncFunction integration (Rules 1-4) | ~3h | P0 |
| EscrowFunction integration (Rule 3) | ~1h | P0 |
| CDK: 2 GSIs + FraudSignalsTable | ~1h | P0 |
| Unit tests (FraudDetectionServiceTests) | ~3h | P0 |
| Integration tests (SyncFunctionFraudTests) | ~2h | P1 |
| Mobile: error handling + l10n strings | ~1h | P1 |
| Mobile: advisory pre-checks (optional) | ~1h | P2 |
| Risk engine (sections 14 to 23) | EPIC FRD, estimated per task in `TASK.md` | P0 to P3 |
| **Total (rules 1 to 4, delivered)** | **~16h** | |

---

## 14. Risk Score (FRD-02, built)

**Status on main**: built in FRD-02; the FRD-04 gates call it (section 17: `SyncFunction` through one `RiskScoreMemo` per batch, `EscrowFunction` once per request, the escrow-cron settlement gate through one memo per run). `IFraudDetectionService.GetUserRiskScoreAsync` returns a `RiskScoreResult`: score, enforcement score, tier, `Truncated`, and `Source` (`Computed`, `TableNotConfigured` or `Unavailable`). `RiskScoreCalculator` holds the pure scoring of section 14.2, `RiskScoreSettings` the configuration of section 14.5, and `RiskScoreMemo` the per-invocation memo of section 14.3. Sections 15 to 23 are the specification that the rest of EPIC FRD implements; each section names the task that owns it. Where this document and the code disagree, the code describes what is deployed and this document describes what is planned.

### 14.1 Inputs

Rows of the fraud-signals table in one partition (`userId`). A signal row carries `weight` (written by `FraudDetectionService.SignalWeight`), `status` (`pending`, or `reviewed` with `resolution` set by the admin action: `approve`, `reject` or `whitelist`; since FRD-05 the action refuses any other value, and rows reviewed before it may hold one, section 19), `signalKey` (`{ISO timestamp}#{signalType}`) and the TTL attribute `expiresAt`. Section 20 adds `recordType` and the credit and whitelist rows.

### 14.2 Formula

```
window        = rows whose signalKey >= ISO(now minus RISK_WINDOW_DAYS)
counted(row)  = row is a signal row
                AND row.resolution is not approve and not whitelist   (pending rows have none)
                AND NOT (whitelist active AND class(row.signalType) = soft)
dedup         = at most one counted row per (signalType, UTC hour bucket of signalKey);
                the first one read (the newest) wins
advisory      = sum of counted AI_ADVISORY weights, capped at RISK_ADVISORY_CAP
credits       = sum of credit-row weights in the window, floored at minus RISK_CREDIT_CAP
score         = max(0, sum of counted non-advisory weights after dedup + advisory + credits)
enforcement   = max(0, score minus advisory)      (the CRITICAL test never uses AI weight, section 21)
tier          = CRITICAL if enforcement >= RISK_TIER_CRITICAL or the read is truncated
                else HIGH   if score >= RISK_TIER_HIGH
                else MEDIUM if score >= RISK_TIER_MEDIUM
                else LOW
```

Rules behind the formula:

- **Every signal counts unless an admin cleared it.** A `reject` resolution is the admin agreeing the signal was fraud, so the score must not fall when the admin rejects. Only `approve` (false positive) and `whitelist` stop the row from counting; any other resolution counts, which fails closed for rows reviewed before FRD-05 validated the action (section 19). Rows without `recordType` are legacy signal rows.
- **Two scores, one tier.** MEDIUM and HIGH come from the full score, so AI advisory weight can add a step-up. CRITICAL comes from the enforcement score, which leaves the advisory weight out. A full score of 100 or more with an enforcement score below 100 is therefore HIGH.
- **Burst dedup.** An offline farmer syncing 12 queued listings gets 7 `FRAUD_VELOCITY_EXCEEDED` rejections in one batch (section 11.5). A plain sum gives 105, CRITICAL for an honest user; the hourly dedup counts 15. Since FRD-08 the writer keeps one row per user, type and hour (section 14.3), so the burst is one row; before, every refusal wrote its own.
- **Floor at 0.** Credits never produce a negative score.
- The window is capped at `SignalTtlDays` (30), because the table's TTL deletes older rows anyway. The key condition, not the lazy TTL, is what bounds the read.

Implementation choices (FRD-02), where the formula leaves room:

- The scorer repeats the key condition's string comparison, so a row the Query should not have returned never counts.
- `resolution` is compared exactly: `Approve` counts. The row's `status` is not read. Since FRD-05 the action refuses `Approve` (`400 ADMIN_009`), so only older rows can hold it.
- A signal row's weight is its stored `weight`, or `SignalWeight(signalType)` when that is missing. A negative weight on a signal row counts as 0, so only credit rows lower the score, and only within the cap. A missing `signalType` is read from the key.
- A row whose `recordType` is neither `credit` nor `whitelist` counts as a signal, whatever the value, with the weight fallback above (fails closed). A value other than `signal` also logs `RISK_SCORE_UNKNOWN_RECORD`, so a new writer the scorer was not taught about shows up (section 14.4). The clean check of the clean-delivery credit reads `recordType` the same way (FUP-137, section 20): a row kind nobody knows on a trade blocks that trade's credit, so it can never lower a score while it raises it.
- The dedup also covers `AI_ADVISORY` rows. A key whose timestamp does not parse is a bucket of its own.
- FRD-08: its reject types (section 15) other than `IDOR_CREATE_CONFLICT` count once per (`signalType`, `entityId`) over the whole window, not once per hour (`FraudDetectionService.CountsOncePerEntity`). The mobile queue marks a refused operation failed and sends it again after every reconnect (`SyncQueue.retryFailed`, the Home retry button), so one honest refusal leaves a row in every hour it is retried for as long as the operation stays queued; counted per entity it adds its weight once, while probes of different ids still add up. A row of these types without an `entityId` (`ESCROW_025` at the order checkout, `SUSPENDED_TOKEN_USE`) keeps the hourly bucket. `IDOR_CREATE_CONFLICT` keeps the hourly bucket and no cap: a create conflict is final for the mobile client (marked synced) and web makes a new id per create, so no honest retry repeats it. The earlier producers keep the hourly bucket. The Query projects `entityId` for this.
- FRD-08: an approved or whitelisted row clears its whole (`signalType`, `entityId`) bucket, older and newer rows of that entity alike, so one approve clears a stuck operation. Reading newest first, a bucket already counted when its approved row is met is taken back; its later rows are skipped.
- FRD-08: `ROLE_FORBIDDEN` and `IMMUTABLE_FIELD_CHANGE` (and since FUP-68 `CONTACT_IN_TEXT_REFUSED`) are capped per type over the window at `RISK_REJECT_TYPE_CAP` (default 50) of counted weight, still counted per entity: one type alone stops at MEDIUM, two together reach CRITICAL (an old build stuck on two of them can, too). The early stop of section 14.3 counts only weight no unread row can take back: entity buckets (an older approved row may still clear them) are left out, and the capped types count up to the cap.
- FUP-510: `HANDOFF_FIELD_DROPPED` counts once per (`signalType`, `entityId`), the delivery, like the FRD-08 types (the queue sends the operation that carried the field again), and is capped at `RISK_REJECT_TYPE_CAP` with `ROLE_FORBIDDEN` and `IMMUTABLE_FIELD_CHANGE` (each type its own cap): a client bug that drops a field on every delivery stops at MEDIUM on this type alone.
- FRD-09: the six pattern types (section 15.1) count once per (`signalType`, `entityId`) like the FRD-08 types, so a payment retried after `payment_failed` is one observation and an approved row clears its entity, and each is capped per type at `RISK_PATTERN_TYPE_CAP` (default 50) of counted weight: one pattern alone stops at MEDIUM, several together add up. `RiskScoreSettings.CapOf` gives a capped type its cap; the early stop counts the pattern types like the capped reject types.
- The whitelist is active while `whitelistUntil` is after now; a missing or unparsable value means no whitelist.
- FRD-10: a credit row's key carries the escrow id after the type (`{releasedAt}#CLEAN_DELIVERY#{escrowId}`, section 20). The window compares the whole key, so its time prefix decides, as for any row; a credit row is never deduplicated, and its weight is read as stored.
- FRD-15: the three relationship types (section 15.2) count once per (`signalType`, `entityId`), the order, like the pattern types; `SHARED_DEVICE_TRADE` and `REPEATED_PAIR` share one cap of `RISK_PATTERN_TYPE_CAP` (a cap group, `RiskScoreSettings.CapKeyOf`, not a cap each), so together they stop at MEDIUM; `SELF_TRADE` is not capped.

### 14.3 Bounded read

One `Query` on partition key `userId` with key condition `signalKey >= :since`, `ScanIndexForward = false`, eventually consistent. The `~whitelist` row (section 20) sorts after every ISO key and is therefore read first. The scorer walks newest to oldest, applies the dedup as it goes, and stops early once the counted non-credit, non-advisory sum reaches `RISK_TIER_CRITICAL + RISK_CREDIT_CAP`: the tier is CRITICAL whatever remains unread, because credits cannot offset more than the cap. It follows `LastEvaluatedKey` for at most `RISK_MAX_PAGES` pages (default 2; a page is at most 1 MB, roughly 1,500 rows at about 600 bytes each).

If rows remain after the page cap the result is `truncated`, the tier is CRITICAL and the log carries the alarm token `RISK_SCORE_TRUNCATED`. This fails closed on purpose: reading newest first, a burst of same-type rows in the current hour (deduplicated to one) could otherwise push older weight out of the read. Honest users cannot reach the cap, since every row needs a rejected or flagged action and the mobile client never retries `FRAUD_*` sync errors (it does retry the FRD-08 refusals, which the write limit below bounds to one row per hour). FRD-08 built the per-user, per-type write limit: `RecordFraudSignalAsync` keys a row on the start of its UTC hour (`{hour}#{type}`, `createdAt` keeps the exact time of the first refusal) and writes it with `attribute_not_exists(signalKey)`, so a user holds at most one row per type per hour, 720 per type in the window, and a refused condition is the limit working, not an error. `/sync` also tries each user and type once per batch. One write per refusal, no new table. The cap is therefore unreachable short of deliberate abuse across many types and hours. A row keyed at the hour start can leave the window up to an hour before its TTL. Two consequences of one row per hour: the row keeps the `entityId` and description of the hour's first refusal, so a refusal of another entity in that hour is not recorded; and once an admin has approved or whitelisted that row, later signals of the same type in the same hour fail the condition and are not seen until the next hour (a refusal of the approved entity would not count anyway, section 14.2). FRD-08 was not a prerequisite for FRD-02. It is a prerequisite, once FRD-04 enforces the tiers, for any producer that writes a signal onto a user other than the caller (ESC-33's re-attributed `GPS_ANOMALY`, for one). A truncated read is CRITICAL, so without a per-user write limit one party could drive another past the page cap with rows of their own making (truncation griefing). Every signal is written against the caller except the verified payer mismatch (section 15), which needs a real, signed Telebirr payment for the buyer's own order and which the write limit bounds to one row per hour, the system-observed types of sections 15.1 to 15.3 (their own paragraphs say why another user cannot drive them), the trucker's `GPS_ANOMALY` row, which goes through the guard below, (FUP-204) a farmer's `NO_SHOW` that rests on the trucker's or the self-pickup buyer's arrival check-in, which goes through it too (section 15.3), and (FUP-607) the farmer's `TRANSPORT_CANCEL_REPEAT` row that a buyer's transport-failure cancel writes on the order's farmer (section 15). That row needs no guard: it has weight 0 (review only, it never raises the score), it needs at least three distinct orders the farmer accepted in 30 days, and it is written once per order (`HasSignalAsync`) and at most once per hour, so at most 720 rows in the window, well under the two-page read of about 3,000 rows.

Attribution guard (ESC-33, built; `FraudDetectionService.RecordAttributedSignalAsync`; used only behind `reputationPenalties`, section 15.3). ESC-33 built it when the trucker's `GPS_ANOMALY` row was judged from coordinates the confirming buyer's phone sends, compared with a pickup point the buyer can read, so a buyer could trip it at will. Since FUP-203 the trucker's row is judged from the trucker's own check-ins against the trip's destination point (Rule 4, "The trucker's row"), which the buyer can neither send nor move. It is still a write the buyer's request causes on another user, and the buyer still chooses when to confirm (with the handoff code in hand), so the guard stays: the hour limit alone would let one buyer add a row in every hour (25 each, CRITICAL after four). The write is bounded before it is made:

| Bound | Rule | Outcome when it holds the write |
|-------|------|----------------------------------|
| per entity | the target has no row of this type on this entity (one per delivery, whatever its review status) | `AlreadyRecorded` |
| per source | one row of this type per source and target in 30 days (`AttributedPerSourceCap`, 1); the row stores `sourceUserId` | `SourceCapped` |
| per target | two rows of this type per target in 30 days, from any source (`AttributedPerTargetCap`, 2) | `TargetCapped` |
| unread partition | rows left after the page cap: the bounds cannot be shown to hold | `TargetUnread` |
| per hour | the FRD-08 key of every signal | `HourLimited` |

How the bounds are held. First one consistent Query of the target's partition over the table's 30 days (the type as a filter, the key, `entityId` and `sourceUserId` projected, at most `RISK_MAX_PAGES` default pages and the FUP-62 probe) answers the per-entity bound and stops a request that is already over a cap without a write. A read alone is not enough: two confirms by different buyers that both read "one row, below the cap" in two different hour buckets would both write. So the two caps are enforced by conditional puts of **slot rows** in the target's partition: `!attr#{type}#source#{sourceUserId}` (one per source) and `!attr#{type}#slot#{n}` for n from 1 to the target cap, each `recordType: attribution_slot` with `claimedUntil` (now plus 30 days) and the table's TTL a day later, written with `attribute_not_exists(signalKey) OR claimedUntil <= :now`. Only a request that holds its source slot and one target slot writes the signal, so no interleaving of requests can pass a cap, and a slot is held for as long as the signal row it stands for can count in a score (the row is keyed at its hour start, at or before the claim). A slot stays claimed when the signal write after it is held back by the hour limit or fails: fewer rows, never more. The slot keys sort before every ISO timestamp, so no read keyed `signalKey >= since` returns one (the score, `HasSignalAsync`, the clean-delivery check, the advisory read), and a slot row has no `status`, so it is not on the Fraud Review index.

So one buyer adds at most 25 to one trucker (LOW) and all buyers together at most 50 (MEDIUM; never HIGH or CRITICAL on other users' requests alone), and the type adds at most 2 signal rows and a handful of slot rows per target, nowhere near the page cap. Both ids come from the stored delivery row (its `truckerId`, and the caller checked against its `buyerId`), never from the request, and the write runs only after the delivery's own write succeeded. A skipped write logs `FRAUD_ATTRIBUTED_SIGNAL_SKIPPED signalType=<type> reason=<outcome>` (no ids, not alarmed; since FUP-201 counted per reason on the dashboard, section 23.1). A failed guard read or slot write throws to the caller, which logs it and writes nothing (best effort, like every signal). Known limits, kept: rows and slots count toward the caps whatever the row's review status, so an approved false positive still uses its slot until it runs out; a second anomaly of another delivery in the same hour is not recorded but uses a slot.

| `GPS_ANOMALY` | 25 | soft | `SyncFunction.TryRecordGpsAnomalySignalAsync` after a delivery `delivered` write (`CheckGpsConsistency`), on the confirming buyer (the caller), from the coordinates the buyer's phone sends. ESC-33 and FUP-203, only with `reputationPenalties` on: `SyncFunction.TryRecordTruckerGpsAnomalyAsync`, a row on the delivery's trucker judged from the trucker's own check-ins only (Rule 4, "The trucker's row"), through the attribution guard (section 14.3: one per delivery, one per buyer and trucker, two per trucker in 30 days); never for a self-pickup (section 15.3) | live on the buyer; the trucker row built, off |
| `FRAUD_DUPLICATE_LISTING` | 20 | hard | `SyncFunction.TryRecordFraudSignalAsync` on a listing create refused by the price band of Rule 1. The duplicate lot and the duplicate trip answer with the same wire code but record the two types below | live |
| `DUPLICATE_LOT` | 0 | soft | `SyncFunction`, a listing create refused as a lot the farmer already lists (Rule 1, the duplicate lot; `FRAUD_DUPLICATE_LISTING` on the wire). On the farmer, the refused listing as the entity. Honest farmers meet it (a harvest of the same size while an old listing is still active): logged for review, never scored | live (3.43.0) |
| `DUPLICATE_TRIP` | 0 | soft | `SyncFunction`, a trip create refused as a duplicate of the trucker's open or matched trip on that route, day and vehicle (Rule 6; `FRAUD_DUPLICATE_LISTING` on the wire). On the trucker, the refused trip as the entity. Honest truckers meet it (a second Save on web after a lost answer, a second run of a short route): logged for review, never scored | live (3.43.0) |
| `TRIP_SAME_DAY` | 0 | soft | `SyncFunction`, after a trip create was written: the trucker has another open or matched trip departing the same Ethiopia day, on another route or with another vehicle plate (Rule 6). On the trucker, the new trip as the entity. A trucker who chains legs, or an owner of two trucks, does it too: logged for review, never scored (like `TELEBIRR_PAYER_MISMATCH`). Soft in the admin app's list too (`FraudReviewPage`), with `DUPLICATE_LOT` and `DUPLICATE_TRIP` | live (3.43.0) |
| `PICKUP_NO_FIX` | 0 | soft | `SyncFunction.TryRecordPickupWithoutFixAsync`, after a trucker's `pickedUp` write that carried no `gpsPickup` (Rule 7, FUP-448). On the trucker, the delivery as the entity. A rural phone without a fix does it too: logged for review, never scored | live (3.44.0) |
| `ORDER_ROUTE_MISMATCH` | 0 | soft | `SyncFunction.TryRecordOrderRouteMismatchAsync`, after an order create on a trip whose `fromWoreda` is neither the listing's `woreda` nor its `locationName` (Rule 7). On the buyer, the order as the entity. Free-text place names differ honestly: logged for review, never scored | live (3.44.0) |
| `CHAT_CONTACT_BEFORE_DELIVERY` | 0 | soft | `SyncFunction.TryRecordChatContactAsync`, after a stored order or delivery message with a phone number while the order is not yet delivered (Rule 7). On the sender, the order as the entity, once per order and sender, never the message text. Contact is open by design: logged for review, never scored. Soft in the admin app's list too (`FraudReviewPage`), with the two above | live (3.44.0) |
| `FRAUD_VELOCITY_EXCEEDED` | 15 | hard | Listing create (`SyncFunction`) and `POST /escrow/initiate` (`EscrowFunction.HandleInitiateAsync`, returned as `429 ESCROW_011`). `POST /escrow/order-checkout` applies the same hourly limit but writes no signal | live |
| `PRICE_ANOMALY` | 10 | soft | Listing create | live |
| any other type | 10 | hard | `SignalWeight` default branch | live |
| `CLEAN_DELIVERY` | minus 5 | credit | escrow-cron, after the auto-release of a trade with no dispute, no hold and no signal on its order, delivery or escrow: one row per party (section 20); in live mode the admin Lambda, when the manual payout of an auto-release is recorded (FUP-137). Counted up to `RISK_CREDIT_CAP` in total (section 14.2) | live (FRD-10, FUP-137) |
| `AI_ADVISORY` | per review: `none` 0, `low` 3, `medium` 6, `high` 10, never above `RISK_ADVISORY_CAP`; capped by it in total | advisory | The hourly AI advisory run (`FraudAdvisoryCronFunction`, section 21): one row per reviewed user and UTC day, keyed `{day start}#AI_ADVISORY`, the explanation as its description, `aiConcern` and `aiModel`. Never on a whitelist (not soft); an admin approve clears it | built, off (FRD-19) |
| `IDOR_CREATE_CONFLICT` | 40 | hard | `SyncFunction`: a crop, trip, order or delivery `create` whose id already holds a row the caller does not own and is no party to (the conflict echoes nothing, sync-protocol 1.4.0). The owner's own retry is not a source. Counted in every hour, uncapped (no honest retry) | live (FRD-08) |
| `ROLE_FORBIDDEN` | 25 | hard | `SyncFunction`: the role gates (crop, trip, order, intent, rating), the caller id binding on create (`farmerId`, `truckerId`, `buyerId`, `raterId`, `senderId`), an update, delete, cancel or dispute of a row the caller is no party to, and the delivery and order transitions by role (`*_UNAUTHORIZED`, `RATING_FORBIDDEN: You can only rate your own orders.`); `EscrowFunction`: `ESCROW_025` on `/escrow/initiate` and `/escrow/order-checkout`; the REST reads (FUP-111, `ReadRefusalSignal`, "REST read refusals" below): a party filter that names another user (`GET /crops?farmerId=` by a farmer, `GET /trips?truckerId=` by a trucker, `GET /orders` `buyerId`, `farmerId` or `truckerId`, `GET /deliveries` `farmerId` or `truckerId`; the named user id as the entity), `GET /deliveries/{id}` by a non-party (the delivery), `GET /messages/{id}` by a caller who neither sent nor received the message (the message), `GET /match` by a role other than buyer (no entity); the photo uploads (FUP-610, same paragraph): `POST /crops/{id}/photos` by a farmer for another farmer's listing (the listing), `POST /deliveries/{id}/photos` by a caller who is no party to the delivery (the delivery). A role gate met by a token without the role claim writes nothing, nor does an admin caller on a read. Counted once per entity, at most 50 per window (`RISK_REJECT_TYPE_CAP`) | live (FRD-08, FUP-111, FUP-610) |
| `IMMUTABLE_FIELD_CHANGE` | 25 | hard | `SyncFunction`: an update that changes an identity or money field (SIM-02 crop, SIM-03 trip, SIM-09 delivery, SIM-06 order, and an order update whose echoed `orderId` names another order). An unchanged echo is not a source. Counted once per entity, at most 50 per window | live (FRD-08) |
| `QR_HANDOFF_FAILURE` | 5 | soft | `SyncFunction`: `DELIVERY_NONCE_MISMATCH`, `DELIVERY_NONCE_REPLAY`, and `DELIVERY_NONCE_MISSING` while a nonce is on record. `DELIVERY_NONCE_EXPIRED` (a genuine old code) and the deferrals are not sources. FUP-335: a `d.`-tagged drop-off scan that differs from the trucker's stored code and was scanned after it waits (`deferred`, no row) only `DropoffRenewalWaitHours` (6) from the latest of the delivery's creation, the stored code's time and the plausible scan time, then is that same `DELIVERY_NONCE_MISMATCH` with this row (before, it waited 14 days and was refused as `DELIVERY_NONCE_MISSING` with none). The wait for a trucker's code not yet stored keeps its 14 days and writes none | live (FRD-08; FUP-335 built) |
| `TELEBIRR_PAYER_MISMATCH` | 0 | soft | `TelebirrWebhookFunction.PayerMatchesBuyerAsync`: a verified notification paid from a wallet other than the buyer's registered phone, applied because `TELEBIRR_REQUIRE_PAYER_MATCH` is off (a relative's wallet is common): logged for review, never scored | live (FRD-08) |
| `TELEBIRR_PAYER_REFUSED` | 5 | soft | The same, with `TELEBIRR_REQUIRE_PAYER_MATCH` on: the payment is refused | live (FRD-08) |
| `STALE_VERSION_BURST` | 0 | soft | `SyncFunction.ProcessOperationAsync`: the 10th update or delete version conflict in one batch (`StaleVersionBurstThreshold`); fewer write nothing | live (FRD-08) |
| `SUSPENDED_TOKEN_USE` | 0 | soft | `RefreshFunction`: `AUTH_025` for the refresh token of a suspended profile | live (FRD-08) |
| `HANDOFF_FIELD_DROPPED` | 5 | soft | `SyncFunction.DropOtherHandoffFieldsAsync`: a `delivery` create or update that carried a handoff field its status does not write (`gpsPickup` without `pickedUp`, `gpsDropoff` without `delivered`, `disputeReason` without `disputed`, `sync-protocol.md` 1.54.0), which is dropped, not refused. On the sender (the caller), the delivery as the entity, one row per operation whatever the number of fields, the description naming the fields and the status. Written whether the rest of the operation succeeds or not; the drop's log line and its `DeliveryFieldDropped` metric are unchanged. No shipped client sends such a field. Counted once per delivery, at most 50 per window (`RISK_REJECT_TYPE_CAP`) | built (FUP-510) |
| `CONTACT_IN_TEXT_REFUSED` | 5 | soft | `SyncFunction` (FUP-68), after any /sync operation refused for a phone number in text other users read before contact opens: `CROP_CONTACT_IN_TEXT`, `TRIP_CONTACT_IN_TEXT`, `ORDER_CONTACT_IN_TEXT` (the drop-off note), `AUTH_027` (the profile edit). On the sender, the operation's entity (the listing, trip, order or profile) as the entity, the refusal text (field names, never the number) as the description. The forms run the same check first, so it means an old build, a change queued before the rule, or a client that skips the form. Counted once per entity and capped at `RISK_REJECT_TYPE_CAP` like the FRD-08 reject types, so alone it stops at MEDIUM. A refusal of the drop-off note names the order, so that trade earns no clean-delivery credit (section 20). Not written at registration (`POST /auth/register` refuses the same text with `AUTH_027` before any account exists). A chat message is never refused for a number: one on an order or delivery thread is stored and writes `CHAT_CONTACT_BEFORE_DELIVERY` (Rule 7) instead, so one operation never writes both | live (FUP-68) |
| `TRANSPORT_CANCEL_REPEAT` | 0 | hard | `SyncFunction` (FUP-48), after a buyer's cancel that wrote `CONTACT_THEN_TRANSPORT_CANCEL`, when the buyer's orders created in 30 days and cancelled the same way are at least 3, counted from the orders index (plus this order and the same batch): on the buyer, the order as the entity, the count and the orders in the description, at most one row per hour. FUP-607: after the same cancel, when the farmer's orders created in 30 days that their buyers cancelled the same way are at least 3, counted from the farmer's orders index (plus this order and the same batch), the same row on the farmer. Review only: it keeps the repetition in the queue after an approve, and never changes the score | live (FUP-48, FUP-607) |
| `GPS_JUMP` | 10 | soft | `SyncFunction`, the side effects of an accepted `location_ping` `fix` (LT-07, `live-trip.md` section 6.3): the new check-in and the trip's check-in just before or just after it in capture order are more than 1 km apart (great circle) at over 130 km/h, only among check-ins with `accuracyM` at most 1,000 (`live-trip-api.md` invariant 6). On the trip's trucker, the trip as the entity. A GPS glitch can do it too. Counted once per trip | live (LT-07) |
| `GPS_MOCKED` | 25 | soft | The same, for a check-in the phone flagged `mocked: true` (a location-faking app is in use). Counted once per trip. FUP-289: also a stored `handoff_check_in` sent `mocked: true` (any kind: the arrival, "Crops are ready", the drop-off; `delivery-verification-api.md` 2.22.0), through the same writer, on its sender (the trucker, the self-pickup buyer or the farmer) with the order as the entity, counted once per order; a repeat or a refused check-in writes nothing. The write limit of one row per user, type and hour applies across both: a trip's row in that hour stands for the check-in's. Such a check-in is also stored unmeasured, so a farmer no-show resting on it goes to the admin queue and a drop-off one never lets T9 confirm | live (LT-07, FUP-289) |
| `AMOUNT_ANOMALY` | 10 | soft | `SyncFunction`, after an order `payment_submitted` write: the total is above 3 sigma of the buyer's own verified payments (section 15.1). On the buyer, the order as the entity. Counted once per order, at most 50 per window (`RISK_PATTERN_TYPE_CAP`) | live (FRD-09) |
| `NEW_ACCOUNT_LARGE_AMOUNT` | 10 | soft | The same payment: 5,000 ETB or more from an account under 7 days old, unless the same payment is structuring | live (FRD-09) |
| `KYC_THRESHOLD_STRUCTURING` | 20 | hard | The same payment, by a buyer without a Fayda ID: with two or more funded payments from 9,000 up to and including 10,000 ETB (the Fayda threshold) in 30 days, the third or later in the band | live (FRD-09) |
| `CANCEL_AFTER_FUND_RATE` | 15 | soft | `SyncFunction`: a farmer's committed cancel of an accepted order, a trucker's drop-out, a trip cancel that took the transport from paid orders, when the canceller has cancelled 30 percent or more of 5 or more funded orders in 90 days. On the canceller, the order (or the trip) as the entity | live (FRD-09) |
| `DISPUTE_RATE` | 10 | soft | `EscrowFunction.HandleDisputeAsync` and a `SyncFunction` delivery dispute, when the buyer raised it and it froze the money: 30 percent or more of 5 or more paid orders in 90 days disputed by the buyer. On the buyer, the escrow as the entity | live (FRD-09) |
| `IMPOSSIBLE_DELIVERY_TIME` | 15 | soft | `SyncFunction`, after a delivery `delivered` write (not a self-pickup): the trip between the pickup scan and the drop-off, 5 km or more apart, was faster than 120 km/h, from the earlier of the pickup's arrival and the trucker's pickup capture time to the server's `confirmedAt`. The buyer's drop-off point counts only up to a point the trucker controls (the trip's destination, or with `dropoffClassification` on the trucker's own drop-off check-in); without one, no row (FUP-265, section 15.1). On the delivery's trucker, the delivery as the entity | live (FRD-09) |
| `NO_SHOW` | 15 | hard | `ReputationFraudHooks` in `ReputationService.RecordAsync`: a reputation event `NO_SHOW` recorded with points, on the penalised farmer or trucker, the order as the entity (section 15.3). Counted once per order; with `DELIVERY_OVERDUE`, at most 50 per window together (`RISK_PATTERN_TYPE_CAP`). FUP-204: a farmer's row (rule R11) is written through the attribution guard of section 14.3, the trucker (or the self-pickup buyer) whose check-in it rests on as the source; a trucker's row (rule R10) is not | built behind `reputationPenalties` (off); the event's producer, ESC-34's pickup judgement, is built behind `pickupClassification` (off) |
| `DELIVERY_OVERDUE` | 25 | hard | The same, for a reputation event `DELIVERY_OVERDUE`, on the trucker. Counted once per order; one cap with `NO_SHOW` | built behind `reputationPenalties` (off); the event's producer is ESC-36's T8 (built, behind `dropoffClassification`, off everywhere) |
| `BUYER_DECLINE_PATTERN` | 10 | soft | The same hook, when a decline or an expiry (`DECLINED_REQUEST`, `RESPONSE_EXPIRED`) is recorded: the buyer's paid orders that a farmer or a trucker declined or let expire in 30 days reach 3 (the reputation policy's `buyerDeclineSignalCount` and `buyerDeclineSignalDays`). On the buyer, the order as the entity. A pattern type: counted once per order, at most 50 per window | built behind `reputationPenalties` (off) (ESC-33) |
| `REPUTATION_REPEAT_RESTRICTION` | 0 | hard | The same hook, when the recorded event starts a `points` restriction and an earlier `points` restriction of the party began within the reputation policy's `repeatWindowDays` (365) before it (R18, section 15.3). On the penalised farmer or trucker, the new restriction as the entity (`entityType: reputation_restriction`, `entityId` its `RESTRICTION#{since}` key). Review only: weight 0 in the table (the default weight of an unknown type does not apply), so it never changes a score and only puts the account in the Fraud Review queue; hard, so no whitelist is offered on it (approve closes it, reject is the suspend of section 19). One row per restriction | built behind `reputationPenalties` (off) (FUP-200) |
| `SELF_TRADE` | 40 | hard | The FRD-15 hourly scan (order-cron `relationship_patterns`, section 15.2): the buyer and the farmer of a funded order are the same user id, or their users rows carry the same phone number or Fayda ID. On both, the order as the entity. Counted once per order, uncapped | live (FRD-15) |
| `SHARED_DEVICE_TRADE` | 25 | soft | The same scan: not `SELF_TRADE`, the farmer did not decline the order, and the two accounts have signed in on a common install (`knownDevices`, the `X-Device-Id` of each sign-in). On both, the order as the entity. Counted once per order; with `REPEATED_PAIR`, at most 50 per window together (`RISK_PATTERN_TYPE_CAP`) | live (FRD-15) |
| `REPEATED_PAIR` | 5 | soft | The same scan: an order the farmer accepted completes 3 or more funded orders the farmer accepted between the pair, created in the 7 days up to it. On both, the order as the entity. Counted once per order; with `SHARED_DEVICE_TRADE`, at most 50 per window together | live (FRD-15) |

Class semantics: **soft** is a flag-only rule whose weight an active whitelist skips; **hard** is a rejection or a money signal and always counts; **credit** is negative and capped; **advisory** is AI output, capped and excluded from the enforcement score. Each planned task adds its rows to this table, with weight and class, in the same PR as the producer.

Weights of the FRD-08 types. Only a tampered client produces the three hard types: every create id is a UUID made on the device, create screens and actions are shown by role and by the row's own party ids, and update payloads echo only the caller's own ids (the client code checked is listed in the FRD-08 PR). `ROLE_FORBIDDEN` and `IMMUTABLE_FIELD_CHANGE` count once per refused entity and at most 50 per type (section 14.2), so one refused operation is LOW (25) however often the queue retries it, and one of these types alone never passes MEDIUM. `IDOR_CREATE_CONFLICT` has no honest retry and counts in every hour, uncapped: one probe is MEDIUM (40), probes in three hours are CRITICAL. The three types in one hour are HIGH. The soft types come from honest clients too: version conflicts after offline edits, a QR code regenerated offline and scanned before it synced, a relative's wallet, the app's own refresh after a suspension. They weigh 0 or 5, count once per delivery or order escrow, and an FRD-05 whitelist skips them. The payer phone Telebirr sends (`251XXXXXXXXX`) is put into the users table's form (`+251XXXXXXXXX`) before the comparison. Residual risks, kept: a hard refusal from honest software adds its weight once per distinct stuck operation (an admin role change with operations of the old role still queued, a client bug), at most 50 per capped type, so the worst honest case is MEDIUM for one type and CRITICAL only when both capped types are stuck; an admin approve on any row of the stuck operation clears it; a web tab still holding an account the shared token no longer belongs to can send that account's ids under the token's user (a client follow-up). Not sources, by decision: a webhook whose signature, body, source IP or merchant fails (anyone can post to the route, so it is logged and written onto no user), a missing payer field, the REST read refusals the apps send for honest users (FUP-111, next paragraph), the `MESSAGE_FORBIDDEN` of a `/sync` send (thread membership follows the order), `RATING_FORBIDDEN` for an order not yet delivered (the local status can lag), match event refusals (background analytics the user never made).

**REST read refusals (FUP-111).** FRD-08 left the REST read 403s out as a group (its decision 9). FUP-111 audited each code against the current apps (mobile and web, all three roles) and the admin app, branch by branch: a refusal is a source only when no app code path sends that request for an honest user. The sources write `ROLE_FORBIDDEN` on the caller through `ReadRefusalSignal.RecordAsync`, best effort (a failed write is logged with the exception type, the 403 is the same), and an admin caller writes nothing:

- A party filter that names another user: a farmer's `GET /crops?farmerId=`, a trucker's `GET /trips?truckerId=`, `GET /orders` with `buyerId`, `farmerId` or `truckerId`, `GET /deliveries` with `farmerId` or `truckerId`. The entity is the named user id (`entityType: user`). The value is the raw query string and Fraud Review shows it as text, so one longer than 64 characters or with a character other than a letter, a digit, `-`, `_`, `:` or `.` is stored as `unreadable-id` (`ReadRefusalSignal.StoredEntityId`), which also counts all such values as one entity. Every app caller sends the signed-in user's own id (`home_screen.dart`, `profile_screen.dart`, `isar_marketplace_sync.dart`, the web order, delivery, crop and trip repositories; `trip_bookings_section.dart` names the trip's trucker on the owner's own trip only), and an admin role change leaves that id as it is.
- `GET /deliveries/{id}` by a caller who is no party to the delivery (the delivery as the entity). The apps read only deliveries from the caller's own lists (`delivery_bloc.dart`, `live_trip_data.dart`, `check_in_engine.dart`, `delivery_photo_urls.dart`, the web resolver's delivery threads, whose members are the delivery's parties), and a delivery's parties never change (SIM-09). The one other reader, `IsarMarketplaceSync._revertRejectedDelivery`, runs only after a `/sync` refusal of the same delivery, which already wrote `ROLE_FORBIDDEN` on it; counted per entity, the read adds nothing.
- `GET /messages/{id}` by a caller who neither sent nor received the message (the message as the entity). No app reads a message by id, now or earlier in the repository's history.
- `GET /match` by a role other than buyer, with no entity (its rows keep the hourly bucket). No app has called `GET /match` since #34 (2026-07-08), and the web matching service that did ran on buyer screens only. As at every role gate, a token without the role claim writes nothing.
- `POST /crops/{id}/photos` by a farmer for a listing that exists and is another farmer's (FUP-610, the listing as the entity). The apps ask only for the listing id their create screen made for a new listing (a fresh UUID per screen, `create_crop_listing_screen.dart`; the phone's `CropPhotoSyncPreflight` sends it before the queued create, the web repository before its create), in every build since crop photos came in (#260), and a listing's farmer never changes. The id is checked to be a UUID before the read, so the entity is always id-shaped.
- `POST /deliveries/{id}/photos` by a caller who is no party to the delivery (FUP-610, the delivery as the entity, so a probe that also reads it by id counts once). The apps ask only at a handoff of a delivery the screen shows as the caller's own: the pickup scan for the delivery's trucker (`delivery_detail_screen.dart`, `TripPickupScans`, trip mode), the drop-off scan for its buyer (the delivery detail, the self-pickup collect, the buyer's live trip), the arrival photo for the order's trucker (`DropoffCheckInCard`, on the trucker's own delivery). The phone's queue sends only the signed-in user's operations (the `{userId}:` idempotency key; a sign-out deletes them), the web drops a request for another account's token (FUP-96), a delivery's parties never change (SIM-09), and no build before FRD-12 called the route. The `delivery_photo` attach already writes `ROLE_FORBIDDEN` for an outsider (FRD-12).

Not sources, each with the honest path that sends it:

- The `CROP_FORBIDDEN` and `TRIP_FORBIDDEN` role refusals (a trucker or another role on the crop reads, a farmer or another role on the trip reads). After an admin `change_role` the app keeps the old role: `AuthBloc` keeps `currentState.role` on a token refresh and a restored session takes the cached `user.role`, while the refreshed ID token carries the new role. A former farmer's home screen then asks `GET /crops?farmerId=<own id>` with a trucker token on every load.
- `GET /crops/{id}` of another farmer's listing by a farmer, `GET /trips/{id}` of another trucker's trip by a trucker. A buyer turned farmer or trucker keeps crop and trip threads about other users' rows: `WebConversationContextResolver` reads them on every inbox load, and `conversation_screen.dart` opens `CropListingDetailScreen`, whose `CropPhotoGallery` reads `GET /crops/{id}`. With the old role the account also opens other farmers' listings from the browse. `IsarMarketplaceSync._readOwnRow` takes a 403 as gone by design.
- `GET /orders/{id}` of an order the caller is no party to. On a shared phone a push for the previous account (an FCM message held while the phone was offline, or one sent before FUP-121 rebinds the endpoint) makes an app before FUP-609 pull the order (`pullOrderEvent`, `IsarMarketplaceSync.pullOrder`) or open it (`pullOrderIfMissing`) under the account signed in now; on web `/orders/{orderId}` is a route the browser history or a pasted link opens. Decided (FUP-609, 3.56.0): the order push names its recipient (`data.recipientId`, `notifications-api.md` 1.11.0) and the app drops one for another account, which ends the phone's path for that build. The read stays not a source, deferred: the builds before FUP-609 keep sending it for honest users until that build is out in both stores and they have aged out, and the web route sends it whatever the push does, so the server cannot yet tell a probe from an honest read. The revisit (TASK FUP-686) needs both: the old builds gone, and a way to set the web route's read apart (or to accept it as a known honest path).
- The `MESSAGE_FORBIDDEN` of the read rule (FUP-124): the caller is the trucker who was a party to the message.
- The role refusal of `POST /crops/{id}/photos` (`CROP_FORBIDDEN: Only farmers can upload crop photos.`, FUP-610). The phone uploads a listing's photos just before its queued create goes out, so a create queued before an admin `change_role` away from farmer sends them with the new role's token (the FRD-08 residual of FUP-622), and builds before FUP-608 keep the old role's screens.
- `POST /deliveries/{id}/photos` by a party of the delivery for another party's photo (the farmer, the buyer asking for the pickup photo, the trucker for the drop-off photo; FUP-610). No current screen sends it, but the `delivery_photo` attach writes no signal for a party sending the other type (FRD-12, `delivery-verification-api.md` 4b), so the presign follows it: one photo, one rule. The party reads the delivery anyway and gets no URL; the attach refuses the key again. Changing it means changing both (an owner question in the FUP-610 PR).
- `GET /intents` by a role other than buyer (`INTENT_FORBIDDEN`, FUP-610). The buyer's home and Find crops screens read it on every load (`BuyerIntentBloc` `LoadActiveIntents`). After an admin `change_role` away from buyer, a build before FUP-608 keeps the buyer screens and reads it with the new role's token, and in any build a read answered 401 is retried after the token refresh (`AuthInterceptor`), whose new ID token carries the new role. Like the crop and trip role refusals above.
- A buyer never gets `CROP_FORBIDDEN` or `TRIP_FORBIDDEN` on a read: `CropFunction` and `TripFunction` let a buyer through before any check, list or detail. The codes come from the role gates (truckers on crops, farmers on trips, unknown roles, no caller identity) and from the farmer's and the trucker's own-only rules above.

Weight. The sources take `ROLE_FORBIDDEN`'s weight, class, per-entity count and cap, so they add no type to the score, the admin soft list or the persona replica. A read probe means what a `/sync` refusal of a row the caller is no party to means, and the shared cap keeps reads and writes together at 50 from this type (MEDIUM alone). Residual risks, kept: on mobile a request answered 401 is retried with the stored token (`AuthInterceptor`; mobile sets no `sessionSubject`, FUP-96), so a request of one account in flight across a sign-out and another sign-in on a shared phone can carry the first account's id under the second's token; a client bug that sends another user's id adds 25 once per id. Either stops at 50. Infra: the six read Lambdas (`crops`, `trips`, `orders`, `deliveries`, `messages`, `match`) get `FRAUD_SIGNALS_TABLE` and `dynamodb:PutItem` on the table only, a statement on each role's existing default policy (no new API stack resource), and the monitoring stack counts their `FRAUD_SIGNAL_RECORDED` lines (section 23.1). The FUP-610 sources run in two of them (`crops` and `deliveries` serve the photo routes), so they need no new grant, variable or metric filter.

Weight of `HANDOFF_FIELD_DROPPED` (FUP-510). FUP-246 drops a handoff field sent with another status instead of refusing it, so a crafted client loses nothing by sending one again and again; FUP-267 counted the drops (`DeliveryFieldDropped`) but wrote no signal. Every shipped client sends each field only with its own status, so a drop is a crafted client, a client bug or a future client mistake. It refuses nothing and harms no one (the field is never written), so it weighs 5 and is soft like `QR_HANDOFF_FAILURE`: one per delivery, whatever the number of hours the queue repeats it, so a crafted client on one delivery stays at 5, and one on many deliveries adds 5 each up to the cap of 50 (MEDIUM). The cap is there for the client bug: one in a release would write a row on every delivery of every user of that build, and without it 20 deliveries in 30 days would reach CRITICAL and hold that user's payouts. Such a bug shows as this one type from many users after a release, which the `fraud-signal-volume-spike` alarm text reads as a client bug (its list of example types names this one since FUP-602). "Repeats" is read as the hourly write limit of section 14.3, as for the other soft types: any drop tries a row, the hour key keeps one per user and hour, and `/sync` tries one per batch; no threshold before the first row, since no honest client drops at all.

The drop-off scan that differs from the stored code (FUP-335). A `d.`-tagged scan that differs from the trucker's stored code and was taken after it may be the trucker's New drop-off code made offline, so it waits, with no row on an honest buyer. Before FUP-335 it waited 14 days and was then refused `DELIVERY_NONCE_MISSING` with no row, so a buyer could make every wrong tagged scan wait instead of counting. It now waits `DropoffRenewalWaitHours` (6) from the latest of the delivery's creation, the stored code's server time and the scan's plausible `timestamp` (a timestamp that is not plausible waits from the stored code, so a client cannot restart the wait on every retry), then is the plain `DELIVERY_NONCE_MISMATCH` with `QR_HANDOFF_FAILURE`, counted and hour-limited as the immediate mismatch. The phone's queue retries that refusal (`sync-protocol.md` 1.43.0), so a renewal that syncs later still confirms; a trucker offline for longer than the wait costs the honest buyer one soft 5 on that delivery. Residual, kept: a crafted client that stamps each retry with a fresh time keeps its scan waiting; it gains only the missing soft row, never a handoff, and closing it would need a server record of the first try (a write on every deferred scan). The 14-day wait while no trucker's code is stored is unchanged and writes no row: the trucker's phone has not synced, which is no buyer's miss (FUP-603 reviews it).

Attribution: every signal is written against the authenticated caller of the operation, with one exception: the webhook has no caller, so `TELEBIRR_PAYER_MISMATCH` or `TELEBIRR_PAYER_REFUSED` is written on the buyer that our own escrow or checkout row names, only after the signature verified, and only when that buyer's row and phone were read. `GPS_ANOMALY` stays on the confirming buyer, whose phone sent the coordinates; ESC-33 adds, behind `reputationPenalties`, a row on the trucker who moved the goods, judged since FUP-203 from the trucker's own check-ins and written through the attribution guard of section 14.3. The other signals written onto a user other than the caller are the system-observed ones (`IMPOSSIBLE_DELIVERY_TIME`, the relationship types, the reputation hooks of section 15.3; of those, a farmer's `NO_SHOW` rests on another party's check-in and goes through the attribution guard, FUP-204) and, since FUP-607, the farmer's `TRANSPORT_CANCEL_REPEAT` row that the buyer's transport-failure cancel writes on the order's farmer: weight 0, one row per order the farmer accepted, from the third in 30 days, so no attribution guard (section 14.3 says why).

### 15.1 Transaction pattern rules (FRD-09, built)

Six deterministic rules over data the server already holds. Each runs only after the business write it observes succeeded, writes its hit through `RecordFraudSignalAsync` (the section 4.3 row schema, one row per user, type and UTC hour, TTL 30 days) with the observed order, escrow, delivery or trip as the entity, and never changes the answer: a failed history read logs `Pattern check <rule> skipped for <entityType> <id>: [<exception type>]` (the id through `MoneyAlarmLog.LogId`) and writes nothing, and a failed signal write is logged like every signal write. No rule refuses or holds anything: enforcement comes only through the risk score and its tier gates (sections 16 and 17). Code: `TransactionPatternRules` (the pure decisions and `TransactionPatternSettings`), `TransactionPatternService` (the history reads), the hooks in `SyncFunction` and `EscrowFunction` (`PatternRules`, wired by the Lambda when `FRAUD_SIGNALS_TABLE` is set).

| Rule | Signal (weight, class) | Party | Hook (after the write) | Fires when | Data read |
|------|------------------------|-------|------------------------|------------|-----------|
| Amount above 3 sigma (escrow-protocol, Fraud Prevention) | `AMOUNT_ANOMALY` (10, soft) | the buyer (caller) | `/sync` order `payment_submitted`, after the payment gates and the write | the order total is above the mean plus `FRAUD_AMOUNT_SIGMA` sample standard deviations of the buyer's verified payments (orders with `paymentVerifiedAt`), with at least `FRAUD_AMOUNT_MIN_SAMPLES` of them, and at least `FRAUD_AMOUNT_MIN_MULTIPLE` times their mean (so a history of near-equal amounts, a deviation near 0, does not flag a slightly larger order) | the buyer's orders on `BuyerIdCreatedAtIndex` |
| New account with a large amount | `NEW_ACCOUNT_LARGE_AMOUNT` (10, soft) | the buyer | the same | the total is at least `FRAUD_NEW_ACCOUNT_LARGE_ETB` and the account (`createdAt` of the users row the KYC gate read) is younger than `FRAUD_NEW_ACCOUNT_DAYS`; not written when the same payment is structuring (one payment, one reason) | none beyond the KYC gate's |
| Repeated amounts just under the KYC threshold | `KYC_THRESHOLD_STRUCTURING` (20, hard) | the buyer, only one without a Fayda ID (`FaydaVerified` on the users row the KYC gate read) | the same | the total is in the band from `FRAUD_KYC_BAND_PERCENT` percent of `KycPolicy.FaydaThresholdEtb` (10,000 ETB) up to and including it (no Fayda needed), and with the buyer's other funded payments (`paymentVerifiedAt`) in the band over `FRAUD_KYC_BAND_WINDOW_DAYS` makes at least `FRAUD_KYC_BAND_REPEATS`; this payment counts as the triggering one | the payment rules' one read |
| Cancel-after-fund rate | `CANCEL_AFTER_FUND_RATE` (15, soft) | the farmer or trucker who cancelled (caller) | farmer: the committed cancel of an accepted order (`farmer_cancelled`, at fault); trucker: the drop-out from an accepted order, and a trip cancel or delete that took the transport from paid orders (once per trip, the trip as the entity) | of the party's funded orders in the window (this cancel included), the party cancelled at least `FRAUD_CANCEL_RATE_PERCENT` percent, over at least `FRAUD_CANCEL_RATE_MIN_ORDERS` | the party's orders on `FarmerIdCreatedAtIndex` or `TruckerIdCreatedAtIndex` |
| Per-buyer dispute rate | `DISPUTE_RATE` (10, soft) | the buyer (caller) | `POST /escrow/dispute` that succeeded, and a `/sync` delivery dispute that froze the escrow, when the buyer raised it | of the buyer's escrows in the window that held money (this one included), at least `FRAUD_DISPUTE_RATE_PERCENT` percent carry `disputedBy` the buyer, over at least `FRAUD_DISPUTE_RATE_MIN_ORDERS` | the buyer's escrows on `BuyerStatusIndex` |
| Delivery time impossible for the distance | `IMPOSSIBLE_DELIVERY_TIME` (15, soft) | the delivery's trucker (not the caller, usually the buyer) | `/sync` delivery `delivered`, after the write; never a self-pickup or a delivery without a trucker | the great circle distance from `gpsPickup` to the drop-off is at least `FRAUD_DELIVERY_MIN_KM` and needs more time at `FRAUD_MAX_DELIVERY_KMH` than the trip took, from the earlier of `pickedUpAt` and `pickupCapturedAt` to `confirmedAt` (below). The drop-off is whichever of the buyer's `gpsDropoff` and a point the trucker controls (the trucker's drop-off check-in, else the trip's destination point) is nearer to the pickup; with no such point the rule does not judge (FUP-265, below); a point at (0, 0) is no fix and skips | the pickup side from the row as stored before the confirm, the buyer's point from the written row (FUP-246); only when the buyer's point alone flags the trip, the trip (one Query) or, with `dropoffClassification` on, first the order (one strongly consistent read) |

Definitions and choices:

- **Rate bases**: a funded order has `paymentVerifiedAt`. A farmer's cancel is a `cancelled` order with `cancelledBy` and `faultParty` both `farmer` (the committed cancel of an accepted order). A farmer's decline of a funded order (`rejected`) is an answer to the request, not a cancel, and a farmer's cancel in `awaiting_transport` keeps the trucker's fault (or none), so neither counts. A trucker's cancel is `truckerResponse: cancelled` (a drop-out after accepting, or the trip cancelled under the order); a decline of a request is an answer. Escrows that held money are `escrowed`, `released`, `completed`, `disputed`, `dispute_resolved`, `held` and `refunded`; a farmer's dispute is not the buyer's. The amount rule's history and the structuring count take only funded payments (`paymentVerifiedAt`): a checkout submitted and never paid on another order is no payment. The payment being observed counts as the triggering one although it is only submitted: the rules run at `payment_submitted`, before a live gateway can fund it, and moving them to the funding would put them in the webhook and `OrderFundingService`; an attempt that is never funded therefore triggers at most once (per order, section 14.2) and does not count for later payments.
- **The event counts once**: the history read is eventually consistent and may not show the write just made, so the current order, escrow or orders are left out of the read and counted explicitly (funded and cancelled, held and disputed).
- **Minimum samples**: no rate fires below its minimum (5 orders), so a new user is never flagged for cancelling one order or for one dispute; the amount rule needs 5 verified payments. Rates count orders: a trip cancel counts every paid order it took the transport from, so a trucker who cancels a trip carrying 5 or more paid orders can be flagged on that one cancel, whatever the history. Kept on purpose: each of those buyers lost the transport they paid for, and the signal is soft, weight 15, LOW on its own.
- **The delivery trip time**: `pickedUpAt` and `confirmedAt` are when the scans reached the server. A trucker offline at the farm syncs the pickup at the destination, minutes before the confirm, and would read as an impossible trip on server time alone. The pickup therefore also stores the server-only `pickupCapturedAt`, the pickup operation's `timestamp` from the trucker's phone (delivery-verification-api 1.23.0), and the trip runs from the earlier of `pickedUpAt` and `pickupCapturedAt` to the server's `confirmedAt`. An offline pickup keeps its real start; a trucker's clock set behind only makes the trip longer; one set ahead by more than 5 minutes is not stored (nor one older than 30 days), and a delivery without `pickupCapturedAt` (picked up before FRD-09, or a client that sends no `timestamp`) is not judged. The confirming operation's own `timestamp` is not used: it comes from the buyer's phone, whose clock (often set by hand, hours behind) or a modified client would otherwise shorten an honest trucker's trip. A point at (0, 0) is what a phone without a fix reports and is treated as missing.
- **The pickup side is the stored one (FUP-246)**: the rule reads `gpsPickup`, `pickedUpAt` and `pickupCapturedAt` from the delivery row as it was before the confirm wrote it, and only `gpsDropoff` and `confirmedAt` from the written row. Before 3.34.0 it read the written row only, and the buyer's confirm could carry a `gpsPickup` far from the real pickup: one such confirm wrote this signal on an honest trucker (the trusted payout class lost for 30 days, the clean-delivery credit lost, four reach MEDIUM). The sync write now takes each point only from its own handoff (`sync-protocol.md` 1.54.0: `gpsPickup` only with the trucker's `pickedUp`, `gpsDropoff` only with the buyer's `delivered`, dropped and logged as `DELIVERY_FIELD_DROPPED` anywhere else), and the stored read keeps the pickup side out of the confirm's reach even if a later allowed-field mistake let one through. The drop-off point the buyer sends is bounded by a point the trucker controls since FUP-265 (next note).
- **The drop-off side is bounded by the trucker's own point (FUP-265)**: the buyer's `gpsDropoff` comes from the buyer's phone, and the confirm accepts it within 5 km of the trip's destination or of the order's drop-off point (which the buyer sets until pickup), or anywhere when neither exists. Before 3.39.0 the rule judged it as sent, so a buyer could stretch the distance and write this signal on an honest trucker. Now the rule first judges the buyer's point as before, with no read; only when that flags the trip does it read a point the trucker controls: with `dropoffClassification` on, the trucker's own ESC-36 drop-off check-in of this delivery (the order read strongly consistent, the check-in sent by the delivery's trucker, received in the delivery's window, never the out-of-range attempt, and since FUP-611 never a check-in whose fix the phone flagged `mocked: true`, which FUP-289 stores as unmeasured and which says nothing about where the truck was; `TruckerGpsEvidence.DropoffCheckInPoint`), else the trip's destination point, which the trucker set on the trip. The drop-off is then whichever of the buyer's point and that point is nearer to the pickup (`TransactionPatternRules.BoundedDropoff`), so the buyer's point can only shorten the distance, never make it longer than the trucker's own point says, and the row's description names the point used (the drop-off scan, the trip's destination or the trucker's drop-off check-in). A trip without a destination point and no check-in (or only a mocked one): the rule does not judge, whatever the buyer sent, and the order's drop-off point never bounds (it is the buyer's). An en-route drop-off nearer than the destination is still judged from the buyer's point, which there can only be shorter than the trucker's. Residual, kept: the trucker's destination is a plan, not a measurement, so a buyer who spoofs a point at or past the destination while really met on the road can still push the distance up to the pickup-to-destination distance (one row per delivery, the FRD-08 hour limit and the pattern cap of 50; routing the row through the attribution guard of section 14.3 would bound it further, TASK follow-up). A failed read logs `Pattern check delivery_time skipped` and writes nothing.
- **Not sources**: `POST /escrow/initiate` (the delivery escrow path; the order payment is the marketplace money path and carries the amount rules); the buyer's cancels (they follow a transport failure the buyer did not cause; ESC-48's `CONTACT_THEN_TRANSPORT_CANCEL` covers the buyer side); the farmer's cancel in `awaiting_transport`; the crons' deadline cancels; an admin's dispute disposition; a payment the gates refused. With `COMMITMENTS_ENABLED` off (staging and prod today) there is no committed farmer cancel, no trucker drop-out and no trip-cancel cascade, so the cancel rule has nothing to observe there.
- **Weights and tiers**: every pattern type counts once per entity and is capped at `RISK_PATTERN_TYPE_CAP` (section 14.2), so one pattern alone stops at MEDIUM. A buyer who pays four times in the structuring band within 30 days reaches MEDIUM (a fresh password at every payment) and the cap keeps them there; patterns together add up and can reach HIGH or CRITICAL.
- **Classes**: all soft except `KYC_THRESHOLD_STRUCTURING`, which is about avoiding the Fayda rule, a money signal a whitelist does not silence.
- **Attribution**: every pattern signal is written on the caller except `IMPOSSIBLE_DELIVERY_TIME`, written on the delivery's trucker. A buyer cannot drive it through time: the trip time uses only server times and the trucker's own pickup capture time. The distance is not the buyer's to set on the pickup side (stored by the trucker's pickup, FUP-246), and on the drop-off side the buyer's own `gpsDropoff` counts only up to a point the trucker controls (the trip's destination, or the trucker's drop-off check-in), with no row when there is none (FUP-265, above); the buyer's confirm needs the drop-off code shown by the trucker's phone, so only the trucker can let it happen early; it needs a real paid order carried by that trucker; and it counts once per delivery, at most 50, with the FRD-08 write limit of one row per hour (section 14.3).

Configuration, read on every check (`TransactionPatternSettings.FromEnvironment`). A value that is not a number in its range keeps the default, so a typo can neither make a rule fire on everyone nor turn a check into a long read. No Lambda sets them today, so the defaults apply.

| Variable | Default | Range | Meaning |
|----------|---------|-------|---------|
| `FRAUD_PATTERN_WINDOW_DAYS` | 90 | 1 to 365 | History window of the amount history and the two rates |
| `FRAUD_PATTERN_MAX_PAGES` | 2 | 1 to 10 | Pages of 50 rows one check reads at most |
| `FRAUD_AMOUNT_SIGMA` | 3 | 1 to 10 | Standard deviations above the mean |
| `FRAUD_AMOUNT_MIN_SAMPLES` | 5 | 2 to 100 | Verified payments needed before the amount rule fires |
| `FRAUD_AMOUNT_MIN_MULTIPLE` | 2 | 1 to 100 | The payment must also be at least this times the mean |
| `FRAUD_NEW_ACCOUNT_DAYS` | 7 | 0 to 90 | Account age under which an account is new (0 turns the rule off) |
| `FRAUD_NEW_ACCOUNT_LARGE_ETB` | 5,000 | 1 to 500,000 | A large payment for a new account |
| `FRAUD_KYC_BAND_PERCENT` | 90 | 50 to 99 | Lower edge of the band, in percent of the 10,000 ETB Fayda threshold |
| `FRAUD_KYC_BAND_REPEATS` | 3 | 2 to 50 | Payments in the band, this one included, that fire |
| `FRAUD_KYC_BAND_WINDOW_DAYS` | 30 | 1 to 365, at most the pattern window | Window of the band count |
| `FRAUD_CANCEL_RATE_PERCENT` | 30 | 1 to 100 | Share of funded orders cancelled that fires |
| `FRAUD_CANCEL_RATE_MIN_ORDERS` | 5 | 2 to 100 | Funded orders needed before the rate fires |
| `FRAUD_DISPUTE_RATE_PERCENT` | 30 | 1 to 100 | Share of paid orders disputed by the buyer that fires |
| `FRAUD_DISPUTE_RATE_MIN_ORDERS` | 5 | 2 to 100 | Paid orders needed before the rate fires |
| `FRAUD_MAX_DELIVERY_KMH` | 120 | 10 to 1,000 | Fastest plausible average speed between the two scans |
| `FRAUD_DELIVERY_MIN_KM` | 5 | 0 to 1,000 | Distance under which the delivery time is not judged (GPS noise) |

Data access and cost: each check is one Query of one user's partition on an existing GSI through the repositories (`IOrderRepository.QueryOrdersAsync`, `IEscrowRepository.QueryByBuyerAsync`), newest first, pages of 50 rows, at most `FRAUD_PATTERN_MAX_PAGES`, stopping at the first row older than the window: 100 rows at most by default, about 1 to 40 RCU eventually consistent, once per payment, committed cancel or buyer dispute. The delivery rule reads nothing unless the buyer's point alone flags the trip (rare); then one trip Query by key (about 0.5 RCU) or, with `dropoffClassification` on, one strongly consistent order read first (about 1 to 2 RCU), FUP-265. No Scan, no new index, no new table; an empty or blank user id reads nothing (`OrderRepository.QueryOrdersAsync` falls back to a Scan when it gets no id). A user with more rows in the window than the cap is judged on the newest ones. No IAM change: the sync Lambda already reads and writes the orders, escrows and fraud-signals tables with their indexes, and the escrow Lambda the escrows and fraud-signals tables.

Admin: the Fraud Review shows the type as written (no per-type label, so nothing to add). Its `SOFT_SIGNAL_TYPES` (where the whitelist is offered) lists every soft type of section 15 since FRD-15 (before, only `GPS_ANOMALY` and `PRICE_ANOMALY`), and the whitelist result no longer names "GPS and price".

Tests: `server/tests/Services/TransactionPatternRulesTests.cs` (hit and miss per rule, configuration), `TransactionPatternServiceTests.cs` (the reads: the window, the page cap, the current event, the party), `FraudPatternSignalTests.cs` (weights, classes, the per-entity count, the cap, the whitelist), and the hooks in `server/tests/Functions/SyncFunctionPaymentPatternTests.cs`, `SyncFunctionDeliveryPatternTests.cs`, `SyncFunctionCommitmentTests.cs`, `SyncFunctionTripBookingTests.cs` and `EscrowFunctionTests.cs` (each with a failed read or write that leaves the answer unchanged). FUP-265: `TransactionPatternRulesTests.FUP265_*` (a buyer's point stretched past the destination judged from the destination, a really impossible trip still flagged with the trusted point's distance, a nearer en-route point kept, no point to bound by), `TruckerGpsEvidenceTests.DropoffCheckInPoint_*`, `SyncFunctionDeliveryPatternTests` `FUP265_*` (a trip without a destination point or none on record writes no row, the stretch cannot turn a possible trip into a row, the destination's distance on a real one, the en-route drop-off still judged; with `dropoffClassification` on, the trucker's check-in bounds without a destination, a check-in near the farm clears, no check-in falls back to the destination, an order read that throws writes nothing, a trip the buyer's point does not flag reads no order) and `server/tests/Integration/DeliveryHandoffFieldsDynamoDbTests.cs` `FUP265_*` (LocalStack: a confirm on a trip with no destination point, one passing the check on the buyer's own order point, a stretched point on a possible trip: no row; a really impossible trip: the row with the destination's distance).

### 15.2 Relationship patterns (FRD-15, built)

An hourly scan of recently funded orders for trades between parties who are, or act like, one person. It runs as the `relationship_patterns` action of the existing order-cron Lambda (a third hourly EventBridge rule, `{prefix}-order-cron-relationship-patterns`), reads with DynamoDB Queries and GetItems only (no Scan, no graph store, no new table or index), and writes each hit through `RecordFraudSignalAsync` (the section 4.3 row: one row per user, type and UTC hour, TTL 30 days) on both the buyer and the farmer, with the order as the entity (`entityType: order`, so Fraud Review links the order). Flag-only: it refuses, holds and cancels nothing; enforcement comes only through the score and its tier gates (sections 16 and 17). Code: `RelationshipPatternRules` (the pure decisions, with `RelationshipPatternSettings`), `RelationshipPatternService` (the reads, the existence check, the writes), `OrderCronFunction.HandleRelationshipPatternsAsync`, `FraudDetectionService.HasSignalAsync`, `OrderRepository.QueryByStatusCreatedSinceAsync`.

| Pattern | Signal (weight, class) | Fires when | Data read |
|---------|------------------------|------------|-----------|
| Self-trading by identity | `SELF_TRADE` (40, hard, uncapped) | the buyer and the farmer of a funded order are the same user id, or their users rows carry the same phone number, or the same Fayda ID | the two users rows (GetItem) |
| Same device on both sides | `SHARED_DEVICE_TRADE` (25, soft, one cap with `REPEATED_PAIR`) | not `SELF_TRADE`, the farmer did not turn the order down (`rejected`, or `farmerResponse` `declined`), and the two accounts have signed in on at least one common install: the users rows' `knownDevices` (the `X-Device-Id` of each sign-in, at most 10 per account, kept by `RegisterFunction` and `LoginFunction` since auth hardening) intersect | the same rows |
| Repeated farmer and buyer pair | `REPEATED_PAIR` (5, soft, one cap with `SHARED_DEVICE_TRADE`) | the examined order is one the farmer accepted (`OrderCommitment.FarmerResponseOf` is `accepted`, which reads a row from before the commitments as accepted once it left `funded`; not `rejected`), and it completes at least `FRAUD_PAIR_MIN_ORDERS` (3) such orders between the pair created in the `FRAUD_PAIR_WINDOW_DAYS` (7) days up to and including its own `createdAt`. An order still waiting for the farmer, or declined, never counts, so a buyer cannot flag a farmer by paying orders the farmer refuses; and of a burst only the order that completes the count (and any later one) is a hit, not every order of it | the buyer's orders on `BuyerIdCreatedAtIndex` back to the lookback plus the pair window, newest first, at most 4 pages of 50, stopping at the first one older |

Not built, because of the data or by decision:

- **Same IP on both sides.** No table stores a request's source IP per user. The auth Lambdas write it only to CloudWatch (`AuditLogger`) and to rate-limit counters (`IP#{bucket}#{ip}`, minutes of TTL, no user id). Storing it (a capped set beside `knownDevices`) is a follow-up that needs a privacy decision; carrier NAT puts many rural phones behind one address, so it would be a weak, soft signal at best.
- **Confirm-then-dispute buyers.** Covered by `DISPUTE_RATE` (FRD-09, section 15.1): it runs at the dispute itself, on the buyer, and counts every buyer dispute that froze money, after a confirmed delivery or not. A second type for the disputes raised after the buyer's own confirm would weigh the same disputes twice, so none is added. Kept gap: a buyer with fewer than `FRAUD_DISPUTE_RATE_MIN_ORDERS` (5) paid orders is not flagged however often they confirm and then dispute; each dispute still freezes its escrow for an admin.

Definitions and choices:

- **Funded**: the order has `paymentVerifiedAt` (the FRD-09 rate base). Only funded orders are checked: an order that never moved money is no trade, and leaving them out spares a shared family phone a signal for an order it abandoned.
- **Which orders**: the `StatusCreatedAtIndex` partitions of the twelve statuses a funded order can be in (`funded`, `accepted`, `pickup_confirmed`, `in_transit`, `delivered`, `disbursing`, `settled`, `awaiting_transport`, `disputed`, `dispute_resolved`, `cancelled`, `rejected`), each with the key condition `createdAt >= now minus FRAUD_RELATIONSHIP_LOOKBACK_HOURS` (48), newest first, pages of 100. The four statuses without a verified payment are not read. An order met in two partitions (it moved between two Queries) is checked once. The lookback is far longer than an hour so that an order paid up to a day after it was created (the unpaid auto-cancel is at 24 hours) is still met once it is paid, and so that a missed run is made up by the next.
- **One order, one identity reason**: an order gets `SELF_TRADE` or `SHARED_DEVICE_TRADE`, never both. `REPEATED_PAIR` is independent of them.
- **Identity**: roles are fixed at registration, so a buyer id equal to the farmer id needs a tampered client or a data change, and the money paths already refuse it (`ESCROW_001` at `/escrow/initiate`, `ESCROW_030` at the order checkout, and no order escrow is minted for it); the scan checks it anyway, at no cost. Phone numbers and Fayda IDs are unique at registration (`AUTH_005`, `FAYDA_004`), so a match means a duplicated identity or stale duplicate rows. Empty values never match (a tombstoned account, ACC-02, has no phone).
- **Classes and weights**: `SELF_TRADE` is hard and uncapped, since one identity on both sides is never an honest trade: three such orders reach CRITICAL. `SHARED_DEVICE_TRADE` is soft: a family or cooperative phone (or a shared browser for the web app, whose install id lives in the browser's storage) can carry a farmer's and a buyer's account honestly, and an FRD-05 whitelist silences it. `REPEATED_PAIR` is soft at 5, like the FRD-08 soft types honest clients also produce: a regular customer looks the same. The two soft types share one cap of `RISK_PATTERN_TYPE_CAP` (50; a cap group in the calculator, not a cap each), so on their own they stop at MEDIUM and never reach CRITICAL (`FRAUD_ACCOUNT_HELD` on creates) for an honest shared phone; other types still add to them. One shared-device trade is LOW (25), two are MEDIUM (50), and a one-device self-trader who trades three times in a week is at 50 (three shared-device orders and one repeated pair, 80, capped).
- **Effects beyond the score**: any counted weight makes the farmer a "new" payee for the payout delay (section 17.5: 72 hours instead of 24) while the row is in the window, and a relationship row on an order blocks that order's clean-delivery credit (section 20), which is what stops a self-trader from farming credits. An honest regular customer's pair pays that price until an admin approves the row or whitelists the user; this is the deliberate trade for catching wash trading between two phones.
- **Attribution**: both parties, since both took part (only funded orders are read, a pair order counts only once the farmer accepted it, and a shared install is not flagged on an order the farmer declined). A party cannot put another user's install id into their own `knownDevices` without knowing it (a random UUID kept on the other phone and returned only to its own account), cannot share a phone number or Fayda ID with another account, and a repeated pair needs real funded payments that the farmer accepted. The write limit of section 14.3 keeps one row per user, type and hour whatever the cause.
- **Idempotent across runs**: an order stays in the lookback for up to 48 hourly runs. Before each write `HasSignalAsync` Queries the user's partition (30 days, consistent, filtered on the type and the order, at most 2 pages) and writes nothing when a row is there, whatever its review status, so an approved false positive stays approved. A rerun within the same hour meets the writer's hour key. A second hit of the same user and type in one run would be dropped by that key, so the scan defers it (counted as `deferred`) and the next run writes it: up to 48 such hits per user and type are written over an order's lookback. A partition with rows left after 2 pages counts as already flagged (it reads as truncated, CRITICAL, anyway); since FUP-62 a one-row probe after the second page tells rows left from a page that merely ends there (section 14.3).
- **Not sources**: the trucker (a farmer who carries their own crops on a second account is an honest pattern; trucker pairs are a follow-up), unfunded orders, orders created before the lookback.
- **Known gaps, kept**: a truncated run is not resumed. There is no cursor: the next run starts again from the newest orders of each status, so at a steady volume above the cap the oldest orders of the lookback are never checked (`FRAUD_RELATIONSHIP_SCAN_TRUNCATED` says when to raise the cap). An order funded more than 48 hours after its creation is never scanned, since the lookback is on `createdAt` (`FRAUD_RELATIONSHIP_LOOKBACK_HOURS` widens it); likewise an order the farmer accepts more than 48 hours after its creation is never the examined order of a pair, though it still counts toward the pair count of a later order.

Bounded work: at most `FRAUD_RELATIONSHIP_MAX_ORDERS` (1,000) funded orders per run; past it the run logs `FRAUD_RELATIONSHIP_SCAN_TRUNCATED funded=<n> cap=<n> lookbackHours=<n>` and checks the ones it read. The run takes a 4 minute slice of the 5 minute Lambda (`CronRunBudget`, 30 seconds kept for the summary) and stops before the next page or order once it is used up (`stopReason` `time` or `lambda`, outcome `partial`). Users rows and buyer histories are read once per run.

Failures: a failed status Query fails the run (`500 ORDER_CRON_ERROR`, the next hour runs again); a failed users or history read skips that order (`FRAUD_RELATIONSHIP_CHECK_FAILED orderId=<id> error=<type>`); a failed existence check or write skips that signal (`FRAUD_RELATIONSHIP_SIGNAL_FAILED type=<type> orderId=<id> userId=<id> error=<type>`). The order stays in the lookback, so a later run tries again. Every run logs `FRAUD_RELATIONSHIP_SCAN ordersRead=<n> funded=<n> examined=<n> hits=<n> written=<n> alreadyRecorded=<n> deferred=<n> failed=<n> truncated=<bool> stop=<reason>`. A Lambda without `FRAUD_SIGNALS_TABLE` or `USERS_TABLE` logs `FRAUD_RELATIONSHIP_UNCONFIGURED` at error level and writes nothing. A crash or a timeout is caught by the existing `order-cron-errors` alarm (Lambda `Errors`); metric filters for the new log lines belong to FRD-16. Ids go through `MoneyAlarmLog.LogId`.

Configuration, read once per run (`RelationshipPatternSettings.FromEnvironment`). A value that is not an integer in its range keeps the default. No Lambda sets them today.

| Variable | Default | Range | Meaning |
|----------|---------|-------|---------|
| `FRAUD_RELATIONSHIP_LOOKBACK_HOURS` | 48 | 1 to 168 | Orders created this many hours ago or later are read |
| `FRAUD_RELATIONSHIP_MAX_ORDERS` | 1,000 | 1 to 10,000 | Funded orders checked per run |
| `FRAUD_PAIR_MIN_ORDERS` | 3 | 2 to 100 | Funded orders of one pair in the window that fire `REPEATED_PAIR` |
| `FRAUD_PAIR_WINDOW_DAYS` | 7 | 1 to 90 | Window of the pair count |

Infra: the order-cron Lambda gets `FRAUD_SIGNALS_TABLE`, one IAM statement with `dynamodb:Query` and `dynamodb:PutItem` on the fraud-signals table itself (no index, no update, no delete), the third hourly rule, and a reserved concurrency of 3 instead of 2 outside dev (dev sets none), so the three hourly rules fit at once. It already read the orders table with its indexes and the users table by key. The log group and its retention are the Lambda's own, unchanged; the `order-cron-errors` alarm text now names the scan.

Cost: on dev volume (tens of orders a day, so at most about 50 funded orders in the lookback) one run makes 12 status Queries (one page each, mostly empty, 0.5 to 1 read unit each), at most one GetItem per distinct user and one history Query per distinct buyer (about 150 reads of 0.5 to 2 read units), one consistent Query per hit and party, and one PutItem per new row (none on most runs): about 100 to 200 read units per run, a few thousand a day, a few cents a month on demand. The Lambda runs under 2 seconds at 256 MB, 24 times a day, inside the free tier; scheduled EventBridge rules are free. At the cap of 1,000 funded orders a run makes about 3,000 reads in under a minute, under 1 USD a month. These figures come from the request counts above; the scan has not been run against dev.

Tests: `server/tests/Services/RelationshipPatternRulesTests.cs` (each rule's hit and miss, the pair count's exclusions, the settings), `RelationshipPatternServiceTests.cs` (each pattern from a seeded fixture, the Queries made, one read per user and per buyer, the existence check and a later run, the deferred second hit, the order cap, the time slice, failed reads and writes), `FraudRelationshipSignalTests.cs` (weights, classes, once per order, the caps, the whitelist, `HasSignalAsync`), `server/tests/Functions/OrderCronRelationshipTests.cs` (the action and the Lambda wiring), `server/tests/Integration/RelationshipPatternDynamoDbTests.cs` (LocalStack: the three patterns on both parties, a rerun writes nothing, the score reads the rows) and `infra/test/unit/stack.test.ts` (the rule, the variable, the grant).

### 15.3 Reputation hooks (ESC-33, built)

Where the reputation system (`reputation-architecture.md` section 13) and the risk score meet. Reputation stays separate from the score: reputation is public and about reliability, the score is private and about fraud. Code: `ReputationFraudHooks` (called by `ReputationService.RecordAsync` after an event's transaction committed), `TransactionPatternService.CheckBuyerDeclinePatternAsync` and `TransactionPatternRules.BuyerDeclinePattern`, `PayoutDelayPolicy.ReputationWait` (section 17.5), `SyncFunction.TryRecordGpsAnomalySignalAsync` and `FraudDetectionService.RecordAttributedSignalAsync` (section 14.3).

| Hook | What it does | Live or flagged |
|------|--------------|-----------------|
| `NO_SHOW`, `DELIVERY_OVERDUE` | A reputation event of that code recorded with points above 0 writes the same-named signal on the penalised party (15 and 25, hard), the order as the entity (`entityType: order`). An event with 0 points (a policy of 0) writes none | `reputationPenalties` (off everywhere): no event is recorded without it. `NO_SHOW` is produced by ESC-34's pickup judgement (built, behind `pickupClassification`, off everywhere); `DELIVERY_OVERDUE` by ESC-36's T8 (built, behind `dropoffClassification`, off everywhere). A farmer's `NO_SHOW` goes through the attribution guard (FUP-204, below); a trucker's `DELIVERY_OVERDUE` is written plainly (below) |
| Buyer griefing | When a `DECLINED_REQUEST` or `RESPONSE_EXPIRED` event is recorded (with or without points: the griefing caps zero exactly the events a griefing buyer causes), the buyer's orders created in the last `buyerDeclineSignalDays` (30) days are read once on `BuyerIdCreatedAtIndex`, newest first, at most `FRAUD_PATTERN_MAX_PAGES` pages of 50. Counted: paid orders (`paymentVerifiedAt`) whose `farmerResponse` or `truckerResponse` is `declined` or `expired`; the order just recorded counts for its answer whatever the lagging index shows of it, but like the others only when the read shows it paid. At `buyerDeclineSignalCount` (3) or more, declined by at least 2 different farmers or truckers (`TransactionPatternRules.BuyerDeclineMinParties`): `BUYER_DECLINE_PATTERN` (10, soft) on the buyer, the order as the entity. It joins the FRD-09 pattern set (`IsPatternSignal`): once per order, at most 50 per window, so a buyer never passes MEDIUM on it alone, and a whitelist skips it | `reputationPenalties` |
| Repeat restriction (R18, FUP-200) | When the recorded event starts a `points` restriction (`ReputationService.PlanAsync`, after GCR-10's credit spend, so a penalty whose point a held credit earned back starts none) and the rows the record already read hold an earlier `points` restriction whose `since` lies within `repeatWindowDays` (365) before the new one, whatever became of it (ended, lifted by an admin or by an excuse; one still marked active is past its end): `REPUTATION_REPEAT_RESTRICTION` (0, hard) on the party, the new restriction as the entity (`entityType: reputation_restriction`). No extra read for the earlier one (`ReputationPolicy.EarlierPointsRestriction` over the events the record read; a row past its 400 day retention is gone, so a window above 400 days reaches back 400). Restrictions of another cause (`delivery_overdue`, `admin`) neither start nor count as a repeat. Before the write, `HasSignalAsync` (one consistent Query of the party's partition) looks for a row of the type on that restriction, so a hook run again for it writes no second row in any hour. The description names the party's role, both start days, the earlier one's status and the window, no person and no phone. How the queue shows it (decided with ESC-32's restrict and lift): like any pending signal, grouped under the user with the raw type, the restriction in the entity column and no transaction timeline link (it names no order), approve (it closes the row, nothing else) or reject (the suspend of section 19); no whitelist, since that would silence the user's soft signals. The restriction itself, and ESC-32's lift, stay on the user's reputation panel | `reputationPenalties` (no event is recorded without it) |
| Payout delay | Section 17.5: a `low` payee waits as new, a restricted payee as flagged | `reputationPenalties` |
| `GPS_ANOMALY` | The confirming buyer's own row as before, from the buyer's coordinates; in addition a guarded row on the delivery's trucker (section 14.3), from the trucker's own check-ins only (FUP-203; since FUP-245 the trucker's ESC-36 drop-off check-in first, which only clears or leaves no row) | the buyer's row live as before; the trucker's row behind `reputationPenalties` (`SyncFunction.GpsAnomalyOnTrucker`), no flag of its own; reading the drop-off check-in first also needs `dropoffClassification` (off everywhere) |

Rules of the hooks on recorded events:

- **Once per event.** The hook runs only after the event's transaction committed. A replayed stream record meets the existing slot (`NOSHOW#{orderId}`, `OVERDUE#{orderId}`, `REQUEST#{orderId}`) and never reaches the hook; the writer's hour key and the per-order count of section 14.2 cover the rest. The repeat restriction is keyed by its restriction and checked with `HasSignalAsync` before the write (FUP-200).
- **Never against the event.** A failed history read or signal write logs `REPUTATION_FRAUD_HOOK_FAILED hook=<reliability|buyer_decline|repeat_restriction> code=<code> [<exception type>]` and the event stands. The signal is then lost (the slot will not be recorded again); accepted, the event and its points are the record. Since FUP-201 every such line alarms (`reputation-fraud-hook-failed`, section 23.1).
- **Caps.** `NO_SHOW` and `DELIVERY_OVERDUE` count once per order and share one cap of `RISK_PATTERN_TYPE_CAP` (the cap group `group:reliability`), so missed pickups and late deliveries alone stop at MEDIUM whatever their number; other types add to them. Hard class: a whitelist does not silence them. Any counted weight also makes the party a new payee for the payout delay (section 17.5) and blocks the order's clean-delivery credit (section 20).
- **Who can drive them (FUP-204).** A `NO_SHOW` or `DELIVERY_OVERDUE` event comes from the server's own judgement of an order (the stream's derivation rules R10 to R12), one slot per party and order. Each judgement path of ESC-34, and why it is or is not a signal written at another user's request:
  - **Trucker no-show (R10), and the self-pickup buyer's no-show (no event in P3).** It rests on the absence of the party's own arrival check-in and of a pickup scan, judged by the server's receipt time. No other user's report can cause it: the farmer's "crops are ready" changes nothing (the table's "no, any, no" row; `PickupJudgementTests.FUP204_TheFarmersCropsReadyAlone_DoesNotChangeTheTruckerNoShow`), the buyer plays no part, and the farmer cannot push the trucker's check-in out of range by moving the listing, because the check-in is measured against the farm's point stamped on the order when it was accepted (`SyncFunctionHandoffCheckInTests.FUP204_AListingMovedAfterAcceptance_DoesNotFailTheTruckersCheckIn`). A farmer who refuses to show the QR to a trucker who checked in does not make a trucker no-show either: that is the "yes, no" or "yes, yes" row. The trucker's row is therefore written plainly, as before.
  - **Farmer no-show (R11).** It rests on the other side's arrival check-in: the trucker's (or the self-pickup buyer's) "I have arrived", made with their own phone's GPS within 5 km of the farm, plus the farmer's silence. That is a report by one user that decides a signal on another, so the hook writes it through the attribution guard of section 14.3 with the reporter as the source (`ReputationEvent.ReportedBy`, derived from the order: the self-pickup buyer, else the order's trucker): one row per order, one per reporter and farmer, two per farmer in 30 days from all reporters together, so other users' reports alone add at most 30 (MEDIUM), never HIGH. The event and its 5 points still stand (the farmer's defence is their own "crops are ready", which sends the case to the admin queue instead, the appeal and the late evidence the admin sees). Tests: `ReputationFraudHooksTests.FUP204_*` and `ReputationFraudHooksDynamoDbTests.FUP204_ATruckerWhoKeepsReportingOneFarmer_AddsOneNoShowRow_AndAllReportersTwo` (one trucker driving three judgements against one farmer gets one row; a second takes the farmer's second slot; a third is held at the target cap).
  - **Both present, or an unmeasured arrival.** No automatic penalty and no signal: the admin queue.
  - **Overdue delivery (R12, ESC-36's T8).** It rests on the trucker's own missing drop-off check-in: the order cron judges T8 only when no "Arrived at drop-off" from the trucker reached the server by `dropoffDeadlineAt` (the pickup plus 72 hours, server receipt time). No other user's report or silence can cause it. A buyer who withholds the drop-off scan after the trucker checked in makes a T9 (the silent buyer, below), never a T8 (`DropoffJudgementTests.FUP204_ABuyerWhoWithholdsTheScanAfterTheCheckIn_MakesAT9_NeverAT8`, `OrderCronDropoffJudgementTests.FUP204_ABuyerWhoWithholdsTheScanAfterTheTruckersCheckIn_NeverMakesAnOverdueDelivery`). The buyer cannot keep the trucker from checking in either: the check-in is measured against the order's drop-off point and the trip's destination as they were at pickup, so a buyer who moves the drop-off afterwards changes nothing (`SyncFunctionDropoffCheckInTests.FUP204_ABuyerWhoMovesTheDropoffAfterPickup_DoesNotFailTheTruckersCheckIn`), the trip's destination is the trucker's own point, and the buyer cannot take the delivery off the road (a confirm needs the trucker's code; a dispute through the escrow while the goods travel leaves the delivery on the road and the trucker's check-in open). The farmer plays no part after pickup. The trucker's row is therefore written plainly, as R10's; `ReputationEvent.ReportedBy` stays empty (`ReputationDerivationTests.ESC36_TheT8WriteAsTheCronMakesIt_IsR12_OnTheTruckerAlone`). One case needed more: a trip's destination is optional, so the buyer's own pin, which the buyer sets until pickup, can be the only point. A buyer who pins far from where they wait would turn an honest trucker's check-in into `CHECKIN_TOO_FAR` and, at T8, into `DELIVERY_OVERDUE`. So the trucker's first photo-backed attempt out of range is kept as `dropoffAttempt`, and T8 with such an attempt opens the system dispute with the reason `dropoff_out_of_range` instead of `delivery_overdue`: the money is frozen and an admin decides the verdict as for any dispute, but R12 reads only `delivery_overdue`, so no reputation event and no signal follow (`ReputationDerivationTests.FUP204_AnOutOfRangeDispute_IsNoEvent_SoTheBuyersFarPinCostsTheTruckerNothing`, `SyncFunctionDropoffCheckInTests.FUP204_TheBuyersPinTheOnlyPoint_AFarCheckIn_IsKeptAsAnAttempt_AndALaterTripDestinationNeverCounts`, `OrderCronDropoffJudgementTests.FUP204_AnOutOfRangeAttemptByT8_IsTheSystemsDispute_WithItsOwnReason_NeverDeliveryOverdue`, `DropoffJudgementDynamoDbTests.FUP204_TheBuyersPinTheOnlyPoint_ATruckerWhoCameOutOfRange_GetsTheOutOfRangeDispute_NotTheOverdueOne`). The admin sees the attempt on the transaction timeline (distance, receipt time) and the arrival photo on the transaction and dispute views. A trucker who never tries (no photo, no attempt) still gets the overdue dispute: that rests on the trucker alone.
  - **The silent buyer (ESC-36's T9).** No reputation event and no fraud signal on anyone: the system's confirm and the `silent_buyer` dispute are neither a penalty code nor a signal type, so a buyer's silence costs the trucker nothing (`ReputationDerivationTests.FUP204_ASilentBuyerDispute_IsNoEvent_SoTheBuyersSilenceCostsTheTruckerNothing`). The trucker's tier only decides whether the delivery is confirmed automatically or disputed for an admin. A trucker who fakes the drop-off check-in to have a silent buyer's delivery confirmed still needs GPS within 5 km of a point fixed at pickup and an arrival photo, the buyer keeps the normal 48 hour dispute window after the confirm, and the payout delay and fraud hold of section 17 apply to the release. That release also writes, as after a buyer's confirm, the clean-delivery credit of section 20 for the three parties (the silent buyer included) and, at `settled`, `ORDER_COMPLETED` (R13); whether a system confirm should earn them is a decision for the owner.
- **Not counted for the buyer:** a pending request closed by cancelling its trip stores `truckerResponse: cancelled`, which a history row cannot tell from a drop-out after accepting; it counts only as the order just recorded. Unpaid orders and orders older than the window never count, the recorded order included (an order the bounded read does not return is not counted). A trucker's answer on a row that names no trucker adds an order, not a party.
- **One row per hour.** Two orders of one party judged in the same hour (one trip, several orders) leave one signal row, as for every type (section 14.3).

`GPS_ANOMALY` attribution. The anomaly is about where the goods were moved, which is the trucker's doing. ESC-33 judged it from the buyer's evidence only: the drop-off coordinates come from the confirming buyer's phone and are compared with a pickup point the buyer can read (the track shows it), so a buyer with a location-faking app can trip the rule at will. FUP-203 splits the evidence by party:

- **With the flag off (every environment): exactly the behaviour before ESC-33.** The signal lands on the confirming buyer, the caller, whose phone sent the coordinates. A buyer and a trucker who fake deliveries together (drop-off equal to pickup) keep adding 25 per hour to the buyer. The one difference from before ESC-33: it is written after the delivery write succeeded, not before it, so a refused or conflicting confirm leaves none. The trucker's check-ins are not read.
- **With `reputationPenalties` on: the buyer's row as before, and a trucker's row on the trucker's own evidence.** The buyer's coordinates feed the buyer's row only. The trucker's row is judged on every confirmed trucker delivery, whatever the buyer's row said, from the trucker's live-trip check-ins of the delivery's window and the stored pickup point, by Rule 4's thresholds and the guards listed under Rule 4 ("The trucker's row"): every check-in at the pickup (the truck never left it), the last one fresh (90 minutes), the truck never near the drop-off, and unable to reach the trip's destination by the confirmation. No check-in, sharing declined (D2), a stale check-in or a trip without a destination point: no row. Since FUP-245, with `dropoffClassification` on, the trucker's ESC-36 drop-off check-in is read first and, when the order holds one (or only an out-of-range attempt), decides instead: it clears or leaves no row (Rule 4, "The drop-off check-in first"). A buyer who sends a fabricated drop-off changes nothing on the trucker. The delivery's trucker is the stored row's `truckerId` (a `truckerId` in the request is not read), the caller must be its `buyerId`, and the row goes through the attribution guard of section 14.3 (one per delivery, one per buyer and trucker, two per trucker in 30 days), one attempt per delivery and batch. A self-pickup has no trucker and gets only the buyer's row.
- **The flag question (FUP-203, decided): no flag of its own.** The trucker row rides on `reputationPenalties`. One counted row makes the trucker a new payee (section 17.5: 72 hours instead of 24 on later deliveries, and the farmer of those escrows waits too); ESC-33 kept it dark because the evidence was another party's. It is now the trucker's own phone, judged against the trip's destination point, which the trucker set (the buyer's order point only clears): the buyer can neither send nor move either. What the buyer still controls is when the confirm reaches the server (it needs the handoff code: the farmer's pickup code, which the trucker's phone shows at the drop-off, `delivery-verification-api.md` 1.22.0, so the farmer holds it too). Every check-in of the window must be at the pickup, so a confirm held back until the truck is back at the farm is cleared by the check-ins on the road; the reach and speed guards clear a truck that reached the drop-off or had time to, and the guard's caps bound what is left (one buyer adds at most 25 to one trucker, all buyers at most 50). A trucker can fake their own check-ins, which only moves their own row (a mocked check-in is never evidence and writes `GPS_MOCKED`, section 15). Residual, accepted: a buyer who holds the code and confirms while the truck is still at the farm, with the drop-off out of reach, adds one capped row; that is a confirm before receipt, which the buyer gains nothing from.
- **The drop-off check-in (FUP-245, built):** ESC-36's drop-off check-in, taken at the handoff by the trucker's phone, is read first (with `dropoffClassification` on) and the road check-ins only without it; it only clears or leaves no row, an out-of-range attempt included (the buyer's far pin, FUP-204). Rule 4, "The drop-off check-in first".

Infra: the reputation-stream Lambda gets `ORDERS_TABLE`, `dynamodb:Query` on the orders `BuyerIdCreatedAtIndex` and `dynamodb:PutItem` on the fraud-signals table (it had Query only); order-cron, which replays parked records, already held both. escrow-cron gets `REPUTATION_PENALTIES_ENABLED` for the payout delay of its stamp repair.

Tests: `server/tests/Services/ReputationFraudHooksTests.cs` (each hook, replay, 0 points, failures, the bounded read, weights, classes and caps; FUP-200 `FUP200_*`: a second points restriction within the window writes one row on the party whatever became of the earlier one, a first one or one outside the window or after a restriction of another cause writes none, a delivery overdue restriction is no repeat, a hook run again writes no second row, a failed write leaves the restriction standing, no fraud service writes nothing, weight 0 leaves the score unchanged), `ReputationFraudHooksDynamoDbTests.FUP200_ASecondPointsRestrictionWithin12Months_WritesOneReviewRowOfWeightZero_AndTheScoreStaysAtZero` (LocalStack), `ReputationServiceTests.FUP200_ASpentPenalty_StartsNoRestriction_SoNoRepeatSignal_TheNextPenaltyDoes` (GCR-10: a penalty a held credit earned back starts no restriction, so no row; the next penalty does), `AdminFraudReviewQueueTests.FUP200_ARepeatRestriction_IsInToReview_WithTheRestrictionAsTheEntity_AndAddsNothingToTheScore` (the queue row, no timeline link, the score of the other rows), the admin app's whitelist test (not offered on it), `FraudAttributedSignalTests.cs` (every bound of the guard, the slot writes, the straddling race), `PayoutDelayReputationTests.cs` (flag off equal to FRD-13, each tier with the flag on), `server/tests/Functions/SyncFunctionGpsAttributionTests.cs` (flag off equal to before with nothing read, a buyer's fabricated drop-off flags the buyer only, the trucker's own check-in at the farm writes the trucker's row, no, stale, scan-only, another trucker's or a capped read of check-ins write none, a late confirm with the truck back at the farm after check-ins on the road writes none, a trip without a destination point writes none whatever the order's point, the order's own drop-off point clears, FUP-245: the trucker's drop-off check-in read first clears whatever the road check-ins say, a D2 trucker is judged from it, an out-of-range attempt alone writes none, no drop-off evidence falls back to the road check-ins with one order read, another trucker's drop-off check-in is not evidence, `dropoffClassification` off reads none as before, an order read that throws, a `truckerId` in the request, a stranger, a failed write, two deliveries in one batch, self-pickup, failed reads and writes), `server/tests/Helpers/TruckerGpsEvidenceTests.cs` (FUP-203: the window, the check-ins that count, every check-in at the pickup, Rule 4's thresholds, freshness, the trip's destination required and the order's point only clearing, the reach and speed guards; FUP-245: the drop-off evidence of the delivery's trucker in its window, the check-in before the attempt, and its verdict never a row), `server/tests/Integration/TruckerGpsEvidenceDynamoDbTests.cs` (LocalStack, FUP-203: the window read on the real table, a buyer's fabricated drop-off and the trucker's own check-in through a real confirm, the guard's rows; FUP-245: an order stamped at pickup with the drop-off check-in or the attempt kept by the real conditional writes, read back at a real confirm: each writes no row although every road check-in is at the farm, none falls back to the road row, and the flag off writes it as before), `server/tests/Integration/ReputationFraudHooksDynamoDbTests.cs` (LocalStack: the guard's Query, slot writes and put, confirms in parallel, a claim that ran out, a flood by one buyer and by several, the signals of recorded events, the buyer index read, the score), `infra/test/unit/reputation.test.ts` (the grants and variables).

---

## 16. Risk Tiers

| Tier | Score that decides it | Effect (section 17) |
|------|-----------------------|---------------------|
| LOW | full score 0 to 29 | No change from today, apart from the payout delay of a payee who is not trusted yet: a score above 0, a young account or little history (section 17.5) |
| MEDIUM | full score 30 to 59 | Fresh password on every payment, after the Fayda login above 10,000 ETB as today; the new-payee payout delay (section 17.5) |
| HIGH | full score 60 and above, enforcement score below 100 | Fresh Fayda login and then a fresh password on every payment; the longest payout delay (section 17.5, FRD-13) |
| CRITICAL | enforcement score 100 and above, or a truncated read | New listings, trips, orders and payments refused with `FRAUD_ACCOUNT_HELD`; settlement of the party's escrows held for an admin |

Bounds are inclusive and configurable (section 14.5). The full score includes AI advisory weight; the enforcement score leaves it out (section 14.2), so a full score of 100 or more with an enforcement score below 100 is HIGH. The risk tier is unrelated to the reputation tiers of the three-party escrow design (`specs/features/three-party-escrow-commitments-reputation.md`) and to the Telebirr hold; this document says "risk tier" throughout.

---

## 17. Enforcement Matrix and Gate Order (FRD-04, built)

Subject of the check: the caller at a user action; every party (buyer, farmer, and the trucker when present) at settlement. The tier and the score are never returned to clients.

**Built by FRD-04 (2026-10-23)**, with these implementation choices:

- `StepUpPolicy.CheckPayment` takes the tier (`PaymentNeedsFayda` tells a caller when to read the buyer's last Fayda login); `RiskGatePolicy` holds `FRAUD_ACCOUNT_HELD`, its text and `TierAtUserGate` (Source before Tier: anything but a computed score is LOW at a user gate). The `AUTH_041` text is now `Confirm it's you with Fayda to continue with this payment.`; the app string was already amount-neutral (FRD-06).
- The user-action gates go live on deploy, not behind `FRAUD_HOLD_ENABLED`: they write nothing, and every shipped client already treats `FRAUD_*` as permanent. Signals written in the last 30 days count from the first request.
- `EscrowFunction` without a fraud service (no `RATE_LIMITS_TABLE`) has no tier: LOW, like an unconfigured signals table (section 14.4), so the baseline step-up applies. Not taken: refusing payments (503) while the service is missing.
- On `/sync` creates the CRITICAL check sits after the field rules and before the F-14 listing checks (crop) and the listing and trip reads (order), so a held account costs no reads and writes no velocity signal.
- The settlement gate is FRD-03's `PartySuspensionGate` with a fraud service: the tier is read only when no party is suspended (so `account_suspended` keeps its precedence), through one `RiskScoreMemo` per run. A CRITICAL party holds the escrow even when another party could not be scored (both outcomes move no money; the hold is certain). Any result that is neither computed nor unconfigured skips the escrow (`score_unavailable`, fail closed). A `risk_critical` hold carries `tier`, `score`, `enforcementScore` and `truncated` in its `fraud_hold` audit metadata.
- With the flag off a CRITICAL party's settlement is skipped (`RISK_SETTLEMENT_SKIPPED reason=flag_off holdReason=risk_critical`, alarmed), as FRD-03 decided for any trigger (section 18.7): a CRITICAL party is never paid by a sweep. Not taken: settling CRITICAL parties as today while the flag is off.
- Not built (follow-up): the tier in the audit metadata of MEDIUM and HIGH cron settlements and of the admin release and refund (matrix rows below). HIGH at payout keeps today's money behaviour (rules below).

| Action | LOW | MEDIUM | HIGH | CRITICAL |
|--------|-----|--------|------|----------|
| Buyer payment up to and including 10,000 ETB (`/sync` order `payment_submitted`, `POST /escrow/initiate`) | `AUTH_040` when the password is not fresh (today) | same as LOW | `AUTH_041`, then `AUTH_040` | `FRAUD_ACCOUNT_HELD` |
| Buyer payment above 10,000 ETB | `AUTH_041` (today) | `AUTH_041`, then `AUTH_040` | `AUTH_041`, then `AUTH_040` | `FRAUD_ACCOUNT_HELD` |
| `POST /escrow/order-checkout` (ESC-01) | The gates already ran at `payment_submitted` | same | same | `403 FRAUD_ACCOUNT_HELD`, no Telebirr preOrder call |
| Create crop (farmer), trip (trucker), order (buyer) through `/sync` | allowed | allowed | allowed | `FRAUD_ACCOUNT_HELD` |
| Cron release, refund and dispute settlement | refund and dispute settlement as today; the auto-release waits for the new-payee payout delay unless the payee is trusted (score 0, an old enough account, enough completed escrows; section 17.5) | refund and dispute settlement as today, tier in the audit metadata (not built yet); the auto-release waits for the new-payee payout delay (a MEDIUM payee is never trusted, section 17.5) | refund and dispute settlement as today, tier in the audit metadata (not built yet); the auto-release waits for the flagged payout delay (section 17.5) | escrow moves to `held` (section 18); no money moves |
| System payout of a leg, at the moment of payment (the release, the trucker retry, the ledger sweep; section 17.6, FUP-29) | paid | paid | paid | not paid: the leg stays owed, is alarmed and asked again each run. The same for a suspended payee at any tier |
| Admin `POST /escrow/release` and `POST /escrow/refund` | not gated (the admin decides); tier in the audit metadata (not built yet) | same | same | same |

Rules:

- **A gate holds nothing.** At a user action CRITICAL only refuses that action. The only place the system writes `held` is a settlement sweep (section 18).
- **Fayda before the password at HIGH.** The Fayda round trip takes minutes and the password seconds, so asking for Fayda first keeps both proofs inside the 300 second window. The client already handles the pair: one prompt per batch, Fayda first, then the password-tier operations ask again on retry.
- **`AUTH_041` text is amount-neutral** (`StepUpPolicy.FaydaErrorMessage` since FRD-04, the app string `faydaStepUpMessage` since FRD-06). Clients key on the code, never on the text.
- **Not gated**: disputes (the existing `AUTH_040` rule is unchanged), delivery and logistics updates, messages, ratings, order accept and reject, profile updates.
- **Known gap, kept**: the counterparty's tier is not checked at order create. The settlement hold covers the money, and revealing a counterparty's tier would leak a fraud flag.
- **HIGH at payout keeps today's money behaviour** because no user is present to step up, apart from the payout delay of section 17.5 (FRD-13): the auto-release of a HIGH payee's escrow waits longer. The reviewer of FRD-04 may tighten HIGH at payout to `held`.

### 17.1 Gate order at user actions

| Path | Order |
|------|-------|
| `/sync`, every operation (`SyncFunction`) | ACC-02 first, before any operation of the batch: the caller's users row, read strongly consistent; a `deletionState` answers the whole request `410 ACCOUNT_004` and nothing is applied (a failed read `503 SYNC_SERVER_ERROR`). The rows below run after it |
| `/sync` order `payment_submitted` (`SyncFunction`) | transition auth (`ValidateOrderTransitionAuth`), risk read, CRITICAL check, the deleted party (ACC-02: the order's buyer, farmer or trucker row carries `deletionState`, read strongly consistent: `ORDER_VALIDATION: A party to this order has deleted their account.`, nothing written), KYC (`CheckPaymentKycAsync`, unchanged), tiered step-up (`StepUpPolicy.CheckPayment` extended with the tier), the live-gateway order total check (`ORDER_PAYMENT_TOTAL_OUT_OF_RANGE` since FUP-22, then the payment method check), then the write, the FRD-09 payment rules (section 15.1, flag-only, after the write) and the mock auto-fund |
| `POST /escrow/initiate` (`EscrowFunction.HandleInitiateAsync`) | the deleting caller first (ACC-02: `410 ACCOUNT_004`, before any other check or read; a failed read `503 ESCROW_012`), role check (`ESCROW_025`), risk read, CRITICAL check, tiered step-up, velocity (`ESCROW_011`), then `EscrowService.InitiateAsync`: at the start of its user validation, once the delivery and its order named the parties, a deleted buyer, farmer or trucker (ACC-02: `422 ESCROW_030`, nothing held; a failed read `500 ESCROW_012`) |
| `POST /escrow/order-checkout` (`EscrowFunction.HandleOrderCheckoutAsync`) | the deleting caller first (ACC-02: `410 ACCOUNT_004`; a failed read `503 ESCROW_012`), role check (`ESCROW_025`) and body validation, CRITICAL check, velocity (`ESCROW_011`), then `EscrowService.CreateOrderCheckoutAsync`: the order checks (`ValidateOrderForCheckout`), a deleted buyer, farmer or trucker (ACC-02: `422 ESCROW_030`), then the checkout slot and the Telebirr preOrder |
| `/sync` crop, trip and order `create` | after field validation and before the write: CRITICAL check |

`POST /escrow/dispute` is not risk-gated (section 17); ACC-02's deleting-caller `410 ACCOUNT_004` applies to it as to the two payment routes. The ACC-02 checks are specified in `account-deletion.md` 1.2.0 (Effects on Other Endpoints), `escrow-protocol.md` 1.28.0 and `sync-protocol.md` 1.26.0.

### 17.2 Gate order at settlement

In every sweep of `EscrowCronFunction` the risk gate runs before the first money-related side effect of that escrow. The gate reads each party's tier (section 14, memoized) and the party's user row (`suspended` and `suspendReason`, memoized). On a trigger the `held` write happens at that point (section 18) and the sweep moves on to the next escrow. If a party's tier or user row cannot be read, the sweep settles nothing for that escrow in this run and logs `RISK_SETTLEMENT_SKIPPED` with the reason (section 14.4).

| Sweep | Gate position |
|-------|---------------|
| `AutoReleaseAsync` | After the eligibility filters (`deliveryConfirmedAt` set, `disputeWindowEndsAt` passed) and before `EscrowService.ReleaseAsync`, so before `ResolvePayoutAsync`, its `release_blocked_kyc` audit entry, the settlement lock and Telebirr |
| `AutoRefundAsync` | After the confirmed-delivery skips (including the `IsDeliveryConfirmedAndStampAsync` repair), the order read, the progressing-order expiry extension and the not-refundable skip; before `TryCancelRefundedOrderAsync`, `EnsureListingStockRestoredAsync` (FUP-230: the refund waits while it fails) and `EscrowService.RefundAsync`. A held escrow never sits behind a cancelled, restocked order |
| `SettleResolvedDisputesAsync` | After reading `disputeResolution` (`farmer_wins`, `buyer_wins`; `partial_refund` keeps today's skip) and before `ReleaseAsync` or `RefundAsync` |

`ReleaseAsync` and `RefundAsync` keep refusing `held` for the system caller through their status check (defence in depth). The admin routes are not gated (matrix above). A leg paid after the settlement (the trucker retry, the ledger sweep) asks the payee again at the payout gate (section 17.6).

### 17.3 `FRAUD_ACCOUNT_HELD`

| Surface | Shape |
|---------|-------|
| REST (`/escrow/*`) | `403 {"error":{"code":"FRAUD_ACCOUNT_HELD","message":"..."}}` |
| `/sync` operation | `status: "error"`, `message: "FRAUD_ACCOUNT_HELD: Your account is under review. Some actions are paused. Contact support."` |

The code is permanent: the mobile `SyncExecutor._isPermanentRejection` already treats every `FRAUD_` prefix as non-retryable, so permanence needs no change. The payment revert and the message do need a `SyncExecutor` change (FRD-06): today only `ORDER_KYC_REQUIRED` calls the revert hook, `FRAUD_ACCOUNT_HELD` would only be marked rejected, and the batch error message surfaces only `FRAUD_DUPLICATE_LISTING` and `FRAUD_VELOCITY_EXCEEDED`. Web has no sync executor (`sync_executor_web.dart` is a stub) and its repositories call the API directly, so FRD-06 handles the code there too. On an order `payment_submitted` the client reverts the local order status, as it does for `ORDER_KYC_REQUIRED`.

### 17.4 Tests FRD-04 owns

Each tier on each gated path, sync and REST, for the farmer (crop create), the trucker (trip create) and the buyer (order create, both payment paths, checkout); the LOW path unchanged; CRITICAL on `order-checkout` before any Telebirr call; per sweep, for a CRITICAL or suspended party: no order cancel, no stock restore, no `ResolvePayoutAsync` or `release_blocked_kyc` audit, no lock call, no Telebirr call, one `held` write.

Built in `server/tests/Functions/SyncFunctionRiskGateTests.cs`, `EscrowFunctionRiskGateTests.cs` and `EscrowCronRiskGateTests.cs` (each sweep for a CRITICAL buyer, farmer and trucker with the flag on and off, and for an `Unavailable` source), `server/tests/Services/PartySuspensionGateTests.cs`, `server/tests/Helpers/StepUpAndKycPolicyTests.cs` (the tier matrix of `CheckPayment`), and `infra/test/unit/stack.test.ts` (escrow-cron env and read grant). All run in CI (no `Integration` category).


### 17.5 Payout delay (FRD-13, built)

**Built by FRD-13 (2026-10-23)**, escrow-protocol 1.33.0. A new or flagged payee waits longer for the automatic payout, so a signal, a late review or a FRD-05 reject has time to land before the money leaves; a trusted payee is paid when the dispute window ends, as before. Code: `PayoutDelayPolicy` (with `PayoutDelaySettings`), the stamp in `SyncFunction.StampEscrowDeliveryConfirmedAsync` and `EscrowCronFunction.StampIfDeliveredAsync`, the filter in `AutoReleaseAsync`, the deferral in `EscrowService.RetryTruckerLegAsync`.

**When.** At delivery confirm, in the same conditional write that stamps `deliveryConfirmedAt` and `disputeWindowEndsAt` (the sync `delivered` update, and the escrow-cron stamp repair): `releaseNotBefore = max(disputeWindowEndsAt, deliveryConfirmedAt + delay)`, so it never shortens the dispute window. An escrow stamped before FRD-13 has no field and settles as before. Not taken: deciding at the sweep (the date could not be shown before it and would move under the payee).

**Whose risk.** The payees: the farmer, and the trucker when the escrow has a trucker leg (the trucker on the escrow, else the one on the delivery). One release pays both legs, so the escrow waits for the later payee and both see the same date. Not taken: per-leg dates (the trucker leg cannot be paid before the farmer's, and per-leg status is ESC-20).

**Classes**, from data the server already has, each payee classed once per sync batch (`PayoutDelayBatch`, with the batch's `RiskScoreMemo`), so a batch of deliveries reads a payee's score, users row and history once:

| Class | Rule | Delay (hours after confirm, env, default) |
|-------|------|-------------------------------------------|
| trusted | computed score 0 (no counted signal), the users row's `createdAt` at least `PAYOUT_TRUSTED_MIN_ACCOUNT_DAYS` (30) days ago, and at least `PAYOUT_TRUSTED_MIN_COMPLETED` (3) `completed` escrows as that party among its newest 50 (one Query on `FarmerStatusIndex` or `TruckerStatusIndex`, the status a filter; 0 skips the read) | `PAYOUT_DELAY_TRUSTED_HOURS`, 24 |
| new | any other computed score: a young account, too little history, a score above 0 at LOW or MEDIUM, or a history read that failed | `PAYOUT_DELAY_NEW_HOURS`, 72 |
| flagged | computed tier HIGH or CRITICAL (a CRITICAL payee's escrow is held by the gate at settlement anyway, section 17.2) | `PAYOUT_DELAY_FLAGGED_HOURS`, 72 |

FRD-19: the classes read the rules alone, the enforcement score and its tier (`RiskScoreCalculator.RulesTier`), never AI advisory weight (section 21): "score" and "tier" in this table mean those. Without an advisory row they are the score and the tier, so nothing changed for such a payee.

ESC-33, the reputation tier (`PayoutDelayPolicy.ReputationWait`, only with `reputationPenalties` on; the policy's `ReadsReputationTier`, from `REPUTATION_PENALTIES_ENABLED` on the sync and escrow-cron Lambdas). The payee's stored `reputation` map on the users row is read with the row the trusted rule already loads: a restriction active now (`restricted`, an open `DELIVERY_OVERDUE` review included) waits as **flagged**; a stored tier of `low`, or of `restricted` whose restriction has ended, waits as **new**; `good`, `warning` and no map change nothing. The longer class wins: a HIGH or CRITICAL payee stays flagged without a row read, and a payee the score already made new stays new unless restricted. No events are read and no policy parameter: the stored tier can lag an expiry by up to a day (the daily job rewrites it), which only lengthens the wait. Cost: none for a payee with a clean score (the same GetItem as before); one GetItem per payee and batch for a payee the score already made new, where FRD-13 read no row, and then a missing row is unscored as on the trusted path. With the flag off (every environment today) the classes and the reads are exactly FRD-13's.
| unscored | Source before Tier (section 14.4): `Unavailable` or `TableNotConfigured`, a users row that is missing or cannot be read, or no payee to read | the longest of the three |

Each delay is an integer from 0 to 168 (else its default); delays not ordered trusted, new, flagged all fall back to the defaults; read on every stamp, like `RiskScoreSettings`. No Lambda sets them, so with the 48 hour window a trusted payee is paid at the window end and every other payee a day later. A stored value is never read later than 168 hours after `deliveryConfirmedAt` (else `disputeWindowEndsAt`, else the escrow's `createdAt`), and one that does not parse is read as that cap, so a bad row can hold neither the auto-release nor the trucker overdue alarm for good. The policy never throws; a read that fails gives the longer delay.

**Sweeps.** `AutoReleaseAsync` skips a row before its `releaseNotBefore` next to the window filter, before the trade check, the gate, the payout resolution and the lock (run summary `payoutsDelayed`; the row does not count against the sweep's row budget). The trucker retry defers a pending leg before it (reason `payout_delay`), after the stale lock park, the legacy park and the payout gate, and counts the leg as owed from the later of `truckerPayoutPendingSince` and `releaseNotBefore`, so `TRUCKER_PAYOUT_OVERDUE` never counts the delay. Not delayed: the admin release (a held exit included), the dispute sweep (a `farmer_wins` verdict is an admin decision), every refund, the stale lock recovery and the manual payout queue.

**Display.** The escrow reads carry `releaseNotBefore` for the farmer and the trucker while the escrow is `escrowed` (FUP-61 shows a `held` escrow as `escrowed` to an app without the build header, so a held escrow carries no date), for admins always, and never for the buyer (the date can hint at the counterparty's risk, rule of section 17). Mobile and web show "Payout expected on (date)", the day in Ethiopia, while the escrow is `escrowed`, not refund pending and the date is still ahead (once it has passed nothing is shown until the hourly payout lands): on the escrow detail, on the farmer's and the trucker's payment list and, since FUP-113, on the order detail (the farmer's receive card and the trucker's pay card; never the buyer's view). The class, the tier and the score are never returned; the log line `PAYOUT_DELAY_SET escrowId=.. releaseNotBefore=.. hours=.. farmer=<class> trucker=<class|->` is server-side only.

**Known limits, kept.** A payee who turns HIGH after the confirm keeps the date stamped then (CRITICAL still holds at the sweep). A trusted farmer waits for a new trucker, and since both see the same date, a trusted payee who sees confirm + 72 hours can infer the other payee is not trusted (per-leg dates need ESC-20). The trucker retry pays a pending leg of an early admin release or of a `farmer_wins` verdict only after the date, since the row does not record who released.

Tests (all in CI): `server/tests/Services/PayoutDelayPolicyTests.cs` (settings, classes, the later payee, the window floor, the stored value), `server/tests/Functions/EscrowCronPayoutDelayTests.cs` (the auto-release before and after, an older escrow, an unreadable value, the row budget, the dispute sweep, the trucker retry and its overdue age, the stamp repair), `server/tests/Services/EscrowServicePayoutDelayTests.cs` (admin release, the trucker retry and the gate, the reads per party), `server/tests/Functions/SyncFunctionPayoutDelayTests.cs` (the sync stamp, one read per payee per batch), `server/tests/Functions/PayoutDelayWiringTests.cs` (the Lambda constructors wire the policy), and the mobile model, repository, widget and l10n tests.

### 17.6 Payout gate: the payee at the moment of payment (FUP-29, built)

**Built by FUP-29 (2026-11-12)**, escrow-protocol 2.6.0. The settlement gate of section 17.2 decides once, before a release. A leg paid later was never asked again: the 1.x trucker leg retried hours or days after the release (`EscrowService.RetryTruckerLegAsync`), a ledger row called by the ledger sweep (`CallLedgerRowAsync`), a ledger transport leg the identity gate held back (`RetryLedgerTransportLegAsync`). A payee suspended or turned CRITICAL in the meantime was still paid. The shared payout gate (`ResolvePayoutAsync`, `ResolveTruckerPayeeAsync` and the retry's own check, the place every payout passes before a lock or a gateway call) now asks the risk rules too, in `EscrowService.PayeeRiskBlockAsync`.

| | Rule |
|---|---|
| Who is asked | The payee of the leg about to be paid (the farmer or the trucker), after the identity rules (phone, Fayda above 10,000 ETB) pass. Not the other parties: a suspended buyer does not stop a payout that the settlement gate already let through |
| When | Every system payout: the release (1.x and ledger, so the sweeps' releases too, as defence in depth behind section 17.2), the split verdict settlement, the 1.x trucker retry, the ledger transport retry, and every ledger payout row the system calls (the ledger sweep, a status-check reopen included) |
| Reasons, in order | `fraud_confirmed` or `account_suspended` from the user row the identity rules already loaded (no extra read); then the tier, Source before Tier (section 14.4): `risk_critical` for a computed CRITICAL (a truncated read included), `score_unavailable` for any result that is neither computed nor an unconfigured table (fail closed), nothing for `TableNotConfigured` (LOW). Mirrors `PartySuspensionGate.CheckAsync`. A user row that cannot be read throws before any lock, as before |
| What a block does | No lock, no gateway call, no money. The leg stays owed and is asked again on the next run: the 1.x trucker leg stays `truckerPayoutPending` (retry outcome `Blocked`, counted in `truckerLegsBlocked`), a ledger row keeps its status with `lastCode: PAYEE_BLOCKED:<reason>` and is due again in an hour (audit `ledger_payee_blocked` once per reason, the existing deferral), a 1.x release of a blocked farmer answers `ESCROW_029` and leaves the escrow as it is. It pays on the first run after the suspension is lifted or the tier drops |
| The other leg | Not blocked. A blocked trucker does not stop the farmer's payout (1.x: the farmer is paid and the transport leg goes pending; ledger: F2). A blocked farmer does not stop the trucker on a ledger escrow (F1); on a 1.x escrow the trucker leg cannot be paid before the farmer's, as for an identity block. A split verdict is never applied in part, as before |
| Visible | Every block logs `RISK_SETTLEMENT_SKIPPED escrowId=<id> sweep=payout-<farmer|trucker> reason=<payee_flagged|score_unavailable> holdReason=<reason|->`, counted by the `risk-settlement-skipped` alarm (section 18.7). A 1.x trucker leg owed for 24 hours also logs `TRUCKER_PAYOUT_OVERDUE` with the reason |
| Never told to a party | A risk block is not stored in `settlementBlockReason` or `truckerPayoutBlockReason` and writes no `release_blocked_kyc` or `trucker_release_blocked_kyc` row: both fields feed the payee's "payout blocked" notification, which would reveal the flag (rule of section 17). The refusal text exists only for the system caller |
| `FRAUD_HOLD_ENABLED` | Not read by this gate. Only a settlement sweep writes `held`, from `escrowed` or `dispute_resolved` (section 18.1), and a hold covers the whole escrow; a leg owed on a `released` escrow cannot be held. So flag on or off the leg is skipped and alarmed, the flag-off behaviour of section 18.7 |
| Admin | Not gated: an admin's own release (a held exit included) and the manual payout record keep today's rules (section 17: the admin decides; the record says money already left through the portal). A leg that an admin's release left owed (a refused call, a blocked trucker) is paid later by the system and is asked like any other |
| Refunds | Unchanged. A refund returns the buyer's own money and is decided by the settlement gate of section 17.2 |
| HIGH | Unchanged, paid as today (rules of section 17) |
| Cost | One bounded score Query (section 14.3) per payee per gate pass that reaches the tier: at most one per trucker retry that is about to take the lock (a deferred or identity-blocked leg reads nothing), one per ledger row call. A release in a sweep reads again what the sweep's gate memoized, because the payout gate reads at the moment of payment and keeps no memo. `EscrowService.PayoutRiskService` is wired in escrow-cron only (the one Lambda that pays as the system); without it only the suspension is checked, as the settlement gate does without a fraud service |

Known limits: a blocked 1.x trucker leg has no admin exit other than lifting the suspension or clearing the signals (the transport leg cannot be refunded to the buyer before per-leg refunds, FUP-175); the alarm line repeats every hour while the block lasts.

Tests (all in CI): `server/tests/Services/EscrowServicePayoutRiskGateTests.cs` (the trucker retry and the 1.x release: suspended, `fraud_confirmed`, CRITICAL, truncated, unread score, unconfigured table, no fraud service, HIGH, later unsuspension, tier drop, the other leg, the admin, a healthy payee), `server/tests/Services/Ledger/EscrowLedgerPayoutRiskTests.cs` (release, transport retry, the ledger sweep, the split, the refund), `server/tests/Functions/EscrowCronTruckerRetryTests.cs` (flag on and off), `server/tests/Functions/PayoutDelayWiringTests.cs` (the Lambda wires it), and `server/tests/Integration/EscrowLedgerDynamoDbTests.cs` (the deferral write on DynamoDB, `Integration` category).

---

## 18. Escrow `held` (FRD-03; the tier trigger FRD-04; the reject trigger FRD-05)

A new escrow status for money frozen pending an admin decision. Contract: `specs/contracts/escrow-protocol.md` 1.7.0, `specs/contracts/order-lifecycle.md` 1.9.0; built in escrow-protocol 1.22.0 and order-lifecycle 1.22.0, the tier trigger in escrow-protocol 1.27.0 and order-lifecycle 1.25.0.

Built by FRD-03 (2026-10-23): the gate seam in the three sweeps (`ISettlementRiskGate`, sections 17.2 and 18.1) with the `account_suspended` trigger (`PartySuspensionGate`, the party's user row, memoized per run, a read failure skips the escrow for the run), the hold write with the order fence (18.2, the transaction; the fallback is not used, so there is no `fraud_hold_reverted`), the admin exits (18.3, admin group and a required `reason` of 10 to 500 characters, audited `fraud_hold_release` and `fraud_hold_refund` before the lock), the lock (18.4), the active sets, the accept refusal and the dispute refusal (18.5), the admin-only fields and the audit rows (18.6), the flag and its skip token with its alarm (18.7). `held` also joins the stale lock recovery and the statuses a manual payout may close from. FRD-04 (2026-10-23) added `risk_critical`, the `score_unavailable` skip and `RISK_TABLE_UNCONFIGURED` to the same gate (section 17); FRD-05 (2026-10-23) added `fraud_confirmed` (section 18.1), escrow-protocol 1.29.0.

```
escrowed ---------+
                  +--[settlement sweep, risk trigger]--> held --[admin release]--> released
dispute_resolved -+                                          \--[admin refund]---> refunded
```

### 18.1 Entry

Only a settlement sweep writes `held` (`heldBy: system`), at the gate position of section 17.2, from `escrowed` or `dispute_resolved`. Never at a user gate, never synchronously from an admin action. Triggers, checked for every party, in this precedence:

| `holdReason` | Trigger |
|--------------|---------|
| `fraud_confirmed` | The party's user row has `suspended = true` and `suspendReason = fraud_confirmed` (set by the FRD-05 reject action) |
| `account_suspended` | The party is suspended for any other reason |
| `risk_critical` | The party's tier is CRITICAL, including a truncated read |

`suspendReason` is admin free text (`POST /admin/users/{id}/action` stores the request's `reason` as typed). Built by FRD-05: `fraud_confirmed` is a reserved value of it. Only the Fraud Review reject action writes it (section 19); the user action route refuses it as a suspend reason (`400 ADMIN_017`, compared trimmed and case-insensitively), and its `unsuspend` removes `suspendReason`, so the value of a lifted suspension never labels a later one that gives no reason. Not taken: a separate field that only the reject action sets. The gate (`PartySuspensionGate`) compares the value exactly and gives `fraud_confirmed` to the escrow when any party has it, whatever the order of the parties; the other suspended parties are `account_suspended`. A later free-text suspend of a user who is still suspended as `fraud_confirmed` keeps that reason (FUP-103; before, it replaced it, so the escrows were held as `account_suspended`): the profile write requires `attribute_not_exists(suspendReason) OR suspendReason <> fraud_confirmed` and returns the old row when that fails; a row that comes back is suspended again without the free-text reason, no row is `404 ADMIN_007`. The response message says the reason stays, and the `user_suspend` audit row carries `keptReason=fraud_confirmed;reason=<text>`.

Why settlement only: all system money out goes through the three sweeps (`AutoReleaseAsync`, `AutoRefundAsync`, `SettleResolvedDisputesAsync`), so a hold at settlement freezes every system payout and refund of the party without enumerating the party's escrows. Eager holding would page three party GSIs keyed on party plus `createdAt` (`BuyerStatusIndex`, `FarmerStatusIndex`, `TruckerStatusIndex`, status only a filter), add latency and escrow writes to `/sync` or the admin Lambda, and still miss escrows created later. The cost: a party's escrows show "Under review" only once they are due to settle. FRD-05 (built, the reject response, section 19) shows the admin the user's open escrows read-only (the party GSIs with a status filter on `escrowed`, `disputed`, `dispute_resolved` and `held`, paged, admin side). FRD-07 (built) lists every held escrow, whoever the party, in the held queue (section 18.3).

### 18.2 Fields and write

| Field | Value |
|-------|-------|
| `status` | `held` |
| `holdReason` | one of the triggers above |
| `heldAt` | ISO 8601 |
| `heldBy` | `system` |
| `heldFromStatus` | `escrowed` or `dispute_resolved` |
| `heldFor` | `release` or `refund`: what the sweep was about to do |

The tier and score go to the audit metadata only, never onto the escrow row. The write is conditional: `status = heldFromStatus AND attribute_not_exists(settlementLock)`, so a settlement already in progress wins.

For an order escrow in the auto-refund sweep the hold must also fence the order, as today's cancel-then-refund does with the order's version CAS (`TryCancelRefundedOrderAsync`): otherwise a farmer can accept between the sweep's order read and the hold write, which leaves an `accepted` order behind an escrow held for refund. FRD-03 writes that hold with `TransactWriteItems` (already used in `EscrowService`): the escrow update with the condition above plus a `ConditionCheck` on the order, `version` and `status` equal to what the sweep read. A cancelled transaction holds nothing; the next sweep re-reads the order and, now `accepted`, pushes the expiry as today. Fallback if a transaction is not possible: re-read the order right after the hold and, when it has moved to a progressing status, revert the escrow `held` to `escrowed` (conditional on `status = held` and the `heldAt` just written, audited `fraud_hold_reverted`) and push the expiry. Once the hold is written, the accept refusal of section 18.5 closes the window.

### 18.3 Exits

Admin group only, through the existing admin routes: `held` to `released` (`POST /escrow/release`) and `held` to `refunded` (`POST /escrow/refund`). Built by FRD-07, the held queue in the admin app (Fraud Review, the Held escrows tab) reads `GET /admin/escrows/held` and calls these two routes with `trigger: admin_override`, the reason the admin typed (10 to 500 characters, asked again before the call) and an idempotency key `admin:{escrowId}:{op}:{epoch ms}`; a release sends the escrow's `deliveryId`, or its order or escrow id when it has none (a self-pickup order escrow). The route compares a `deliveryId` with the escrow's only when the escrow is linked to a delivery (a mismatch is `422 ESCROW_VALIDATION`, escrow-protocol 2.2.0), so both pass; since escrow-protocol 2.5.0 the field is optional and the placeholder is no longer needed. An escrow held from `dispute_resolved` is offered the verdict's direction only (see below). A payout the live gateway cannot make answers `202 ESCROW_034` and waits in the manual payout queue as for any settlement. There is no resume endpoint: with settlement-only entry a held escrow is always one the system was about to settle, so release or refund is the whole decision. A release runs `ResolvePayoutAsync` as today. What a refund runs depends on `heldFor`:

| `heldFor` | Order at hold time | Admin refund |
|-----------|--------------------|--------------|
| `refund` | stale `funded` or terminal (auto-refund sweep), `disputed` (dispute sweep, `buyer_wins`), or no order (a delivery-initiated escrow after its 7-day delivery timeout) | The steps the sweep skipped, in its order: the auto-refund order rules (cancel a still `funded` order by version CAS and restore its listing stock first; refuse with `422 ESCROW_INVALID_TRANSITION` while the order is progressing), the `buyer_wins` refund as the dispute sweep would run it, or for a delivery-initiated escrow the refund alone |
| `release` | `delivered` or left behind its confirmed delivery (auto-release sweep), or no order (a delivery-initiated escrow; the auto-release sweep does not filter by source); an escrow the dispute sweep held from a `farmer_wins` verdict is only released, see below | Allowed, and the progressing-order rule does not apply: refusing it would leave a payout to the flagged party as the only exit (threat T4, a faked delivery by a trucker or colluding parties). The order side follows the list below |

Order side of a `heldFor: release` refund, by the order's status when the admin refunds:

- `delivered`: `delivered` to `disputed` to `dispute_resolved`.
- `disputed`: `disputed` to `dispute_resolved`.
- `accepted`, `pickup_confirmed` or `in_transit`: the best-effort `TryAdvanceOrderForDeliveryAsync` left the order behind its delivery, and `OrderTransitions` has no hop from these to `disputed`. If the order's active delivery is `delivered` (or `disputed`, which it can only be after it was delivered), the order is first advanced to `delivered` the way that advance would have done it (system actor, forward only; a self-pickup order goes from `accepted` straight to `delivered`), and then takes the `delivered` path. If it is not, the refund is refused with `422 ESCROW_INVALID_TRANSITION`, nothing moves, and the alarm token `RISK_HOLD_ORDER_MISMATCH` asks for manual reconciliation.
- `dispute_resolved` with this escrow's `disputeResolution: buyer_wins` already recorded: a retry after the refund itself failed; the order is left as it is and only the refund runs.
- Any other status, or an order escrow whose order is missing: refused the same way (`422`, `RISK_HOLD_ORDER_MISMATCH`).
- No order (a delivery-initiated escrow, no `orderId`): the escrow alone is refunded, with its escrow-audit and transaction-audit rows.

An escrow held from `dispute_resolved` keeps its verdict's direction (decided 2026-10-23 in the FRD-03 review): a `farmer_wins` verdict is only released and a `buyer_wins` verdict only refunded; the other exit is refused with `422 ESCROW_INVALID_TRANSITION`, as for any verdict settlement since ESC-03. The `heldFor: release` refund above is therefore for escrows held from `escrowed` (the auto-release sweep), not for the dispute sweep's `farmer_wins` row of the table. Residual risk (threat T4): a suspended farmer who won a dispute stays `held` until an admin releases the escrow; the admin cannot refund the buyer from `held`. Not taken: overturning the verdict through the verdict mirror (a `buyer_wins` refund over a recorded `farmer_wins`), which would need its own decision on reopening a verdict.

Every order hop is a system-actor write with a version CAS and one `transaction-audit` row, and the hops run before the refund (as cancel-then-refund does today), so a failed refund is retried with the order already in place. With the order hops, and still before the refund, the escrow records `disputeResolution: buyer_wins`, `disputeResolvedBy` (the admin) and `disputeResolvedAt`, the fields `HandleResolveDisputeAsync` writes, while it stays `held`; the refund then moves it `held` to `refunded` directly, never back through `dispute_resolved` (the dispute sweep would hold it again while the party stays CRITICAL). Listing stock is not restored, because the goods left the farmer; ratings stay blocked as after any dispute. ESC-03 built these order hops as `DisputeVerdictMirror` (`server/src/Services/DisputeVerdictMirror.cs`), which the admin verdict and the settlement of a `dispute_resolved` escrow already run; ESC-03 already refuses to settle a `dispute_resolved` verdict when `IsMismatch` is true (`422 ESCROW_INVALID_TRANSITION`, `DISPUTE_VERDICT_ORDER_MISMATCH` alarm); FRD-03 calls it with `buyer_wins` and refuses the refund the same way (both legs are decided before any write, so nothing has moved then), with its own `RISK_HOLD_ORDER_MISMATCH` token. The mirror also stamps the verdict on the delivery, and its mismatch also covers a delivery that cannot follow.

### 18.4 Settlement lock

`EscrowRepository.TryAcquireSettlementLockAsync(escrowId, createdAt, op, expectedStatus)` locks on the exact status the caller validated (ESC-03, escrow-protocol 1.9.0). The settleable statuses are `escrowed` and `dispute_resolved` for every caller (`disputed` left the set with ESC-03: a dispute settles only through a verdict), plus `held` for the admin release and refund only (FRD-03 adds `held` to the set behind a flag that only the admin route sets). ESC-03 fixed the earlier defect where the lock refused `dispute_resolved`; LocalStack tests in `server/tests/Integration/DisputeSettlementDynamoDbTests.cs` evaluate the real condition.

### 18.5 Active set, crons, stamps

- `held` joins `EscrowService.ActiveEscrowStatuses` (one active escrow per order). This is defence in depth, not the only double-charge guard: since ESC-01, `/escrow/initiate` already refuses an order that is funded or carries a Telebirr payment order id (`ESCROW_024`), and the order escrow's deterministic `escrow-order-{orderId}` key with a conditional create prevents a second row. Without `held` in the set, a held order escrow still reads as missing to the lookups that use it, so the `LinkDeliveryToOrderEscrowAsync` self-heal would try to mint an escrow and the active-escrow answers would be wrong. FRD-03 also extends the second, hardcoded active set: the per-delivery check in `EscrowService.InitiateAsync` (`existingStatus is "initiated" or "escrowed" or "released" or "disputed"`), which lacks `dispute_resolved` as well. `LinkDeliveryToOrderEscrowAsync` and `ScheduleRefundForOrderAsync` keep requiring `escrowed`; on `held` they return false and write nothing.
- The crons never select `held`: their queries are status-keyed (`QueryByStatusForCronAsync` on `StatusExpiresIndex`).
- No logistics step meets a held order escrow: a hold happens only once the delivery is confirmed (auto-release; the order is `delivered`, or behind it when the best-effort advance lagged), the order is `disputed` (dispute sweep), or the order is terminal or a stale `funded` order (auto-refund), see section 18.3. A delivery-initiated escrow (no order) is held either by the auto-release sweep, which selects by delivery confirmation and not by source (`heldFor: release`), or by the auto-refund sweep after its 7-day delivery timeout, when today's sweep would already refund it (`heldFor: refund`). The delivery linkage (`LinkDeliveryToOrderEscrowAsync`) and the delivery-confirmation stamps (`SyncFunction.StampEscrowDeliveryConfirmedAsync`, the cron's `IsDeliveryConfirmedAndStampAsync`) keep requiring `escrowed`. The one gap is a stale `funded` order whose escrow is held for refund: the farmer could still accept it, and a delivery created after that could never link to the held escrow or get its stamp. FRD-03 therefore refuses the farmer's `accepted` on an order whose escrow is `held`, with `ORDER_VALIDATION: This order is under review and cannot be accepted. Contact support.` (an existing code; it names no party). Reject and cancel stay allowed; the admin refund then finds a terminal order. With `FRAUD_HOLD_ENABLED` on (the sync Lambda reads the same flag), the accept is one `TransactWriteItems`: the versioned order update and a `ConditionCheck` that the order escrow is not `held`, so a sweep that holds it between the sync Lambda's read and its write wins and nothing is written; with the flag off nothing is ever held and the accept keeps its plain write.
- A dispute on a held escrow is refused (`ESCROW_INVALID_TRANSITION`).

### 18.6 Visibility and audit

Parties (buyer, farmer, trucker) see `status: held` only, labelled "Under review" in all three languages. `holdReason`, `heldBy`, `heldFromStatus` and `heldFor` are admin-only and absent from party responses. Party scoping of escrow reads is unchanged.

The party views since FUP-79 (escrow-protocol 2.33.0, client only): the order list reads every page of the party's held escrows up to its 200 newest (the history route applies `limit` before the status filter), and mobile re-reads by id each cached held escrow those pages did not list, so a hold an admin released or refunded no longer reads "Under review" offline; offline, the apps show the last status they read. The delivery detail keeps "Raise Dispute" without an escrow read: a hold happens only at settlement, after the dispute window the button is limited to (the release sweep waits for `disputeWindowEndsAt`, the refund sweep skips a confirmed delivery, the dispute sweep holds a disputed one), so the two do not meet; a phone clock behind the server can show it late, and the server refuses it as for a released escrow.

Audit actions, written to escrow-audit and transaction-audit with tier and score in the metadata: `fraud_hold` (system), `fraud_hold_release` and `fraud_hold_refund` (admin), and `fraud_hold_reverted` (system) only if the fallback of section 18.2 is used. Not `hold`: escrow-audit already uses `hold_success`, `hold_pending` and `hold_failed` for the Telebirr hold, and the admin UI labels `action_hold` as "Funds held".

### 18.7 Flag and client compatibility

`FRAUD_HOLD_ENABLED` (default false). With the flag off, a sweep that finds a trigger skips the escrow (status unchanged, no money moves, alarm token `RISK_SETTLEMENT_SKIPPED` with `reason=flag_off`) and retries next hour, which every shipped client tolerates. Decided 2026-10-23 in the FRD-03 review: the skip stays (a suspended party is never paid by a sweep), and the token is alarmed from the FRD-03 deploy (`risk-settlement-skipped`, any line in a 75 minute window), so a settlement that waits is seen; the exits are to unsuspend the party or to settle by hand as an admin in the admin group. Not taken: log only and settle as today until FRD-06, FRD-07 and FRD-16 ship.

Escrow `status` is an open set for clients: a client must not fail on a value it does not know; it shows a neutral state with no actions and keeps the raw value. Today's clients do not meet that rule. The mobile `EscrowRepository` (three response mappers) and `EscrowSyncService` parse the status with `PaymentStatus.values.byName`, which throws `ArgumentError` on an unknown value (not `ApiException`, so a history refresh does not fall back to the cache). `PaymentStatus` in `core/database/schemas/payment.dart` and `core/models/web/payment.dart` has neither `held` nor `dispute_resolved`. `WebEscrowRepository._parsePaymentStatus` maps an unknown value to `initiated`. Pre-existing consequence: every party of a `dispute_resolved` escrow already gets a failing escrow detail and history on mobile.

FRD-06 (mobile and web together) appends `held` to `PaymentStatus` in both files (append only; Isar stores the enum by name), replaces `byName` with a tolerant parser in the repository and the sync service, stops the web parser from defaulting to `initiated`, covers `held` in the exhaustive switches of `escrow_status_badge.dart` and `escrow_timeline.dart`, and adds "Under review" in en, am and om.

Ordering: FRD-03 may merge with `FRAUD_HOLD_ENABLED=false`. The flag is turned on only after FRD-06 is deployed on web and released to the stores, and after one of these is live for clients older than FRD-06: a minimum app version gate that also covers escrow reads (`GET /escrow/{id}`, `GET /escrow/by-delivery/{deliveryId}`, `GET /escrow/history`), or a server-side mapping that answers those clients with a status they parse (`escrowed`) instead of `held`. ESC-25 as written gates order commands only, so on its own it does not protect the escrow reads where un-updated installs fail (they already fail the same way on `dispute_resolved`).

Built by FUP-61 (2026-10-23, escrow-protocol 1.31.0): the server-side mapping. No app sent its version before, and `mobile/pubspec.yaml` had said `0.1.0+1` since the first build, so an FRD-06 install could not be told from an older one. The server reads `X-App-Build` (the pubspec build number); the apps send it on every request from build 2, a separate FUP-61 mobile change that also moves the pubspec to `+2`. Until that build is out, every client (FRD-06 installs and the deployed web app included) reads the mapped values. On the party escrow routes (`GET /escrow/{id}`, `GET /escrow/by-delivery/{deliveryId}`, `GET /escrow/history`, and the initiate and dispute replays that re-read the row) an app with no header, an unreadable one or a build below 2 reads `held` as `escrowed` and `dispute_resolved` as `disputed` (the value FRD-06 already shows for it); build 2 and later read the stored value. Server: `ClientAppBuild` and `EscrowStatusCompat` (`server/src/Helpers`), applied in `EscrowFunction` to the answer only, so the stored row, the history `status=` filter, the audit, the crons and the admin routes keep the stored value. Decided: a missing header counts as old (fail safe), so FRD-06 installs without the header also read `escrowed` until they update; `dispute_resolved` is mapped too. Accepted: an escrow the dispute sweep holds from `dispute_resolved` reads `disputed` to an old app before the hold and `escrowed` after it (the money stays frozen; an old app's dispute is refused and release and refund are admin-only). Left raw (follow-ups): the `POST /escrow/dispute` refusal text, the `/sync` delivery dispute refusal text and the account deletion `409` blockers name the stored status. Built by FUP-108 (escrow-protocol 2.32.0): the two dispute refusals name no status for `held` and `dispute_resolved` (the same sentence for every app), the deletion blockers carry the mapped value to an old app, and an old app's history filter `escrowed` also lists held rows (`disputed` also lists `dispute_resolved` rows). Not taken: a minimum version gate on the reads (it would lock un-updated installs out of their payments instead of showing them a status they parse). `FRAUD_HOLD_ENABLED` is on in dev for sync and escrow-cron (`fraudHoldEnabled` in `infra/lib/config/environments.ts`), off in staging and prod; with it on, a dev sweep holds the escrows of suspended, fraud-confirmed or CRITICAL parties instead of skipping them. The API's CORS allow-list carries `X-App-Build`, and must be deployed before a web build that sends it.

Naming: escrow `status: held` (frozen for review) is unrelated to the three-party design's `legStatus` value `held` (money still in escrow), to the Telebirr hold, and to reputation tiers. Until per-leg status lands, a hold covers the whole escrow.

### 18.8 Tests FRD-03 owns

A held escrow is never selected by any cron; `held` is in the active set (`ESCROW_024` still fires); the lock accepts `dispute_resolved` and, for the admin only, `held`; admin release from `held`; admin refund from `held` for `heldFor: refund` with the order rules and for `heldFor: release` with the order moving to `dispute_resolved` (from `delivered` and from `disputed`), no stock restore and `disputeResolution: buyer_wins`; the conditional write loses to a settlement lock; an accept that lands between the auto-refund sweep's order read and the hold write cancels the hold transaction, nothing is held and the next sweep pushes the expiry; the `heldFor: release` refund from an order left at `in_transit` advances it when the delivery is `delivered` and is refused with `RISK_HOLD_ORDER_MISMATCH` when it is not; a retry after a failed refund on a `dispute_resolved` order refunds only; a delivery-initiated escrow is refunded with no order write; flag off skips with the alarm token; a party read failure skips with the alarm token; the farmer's accept of a funded order whose escrow is `held` is refused with `ORDER_VALIDATION`; a dispute on `held` is refused; order and delivery views show "Under review" for the buyer, the farmer and the trucker.

---

## 19. Admin Actions (FRD-05, built)

`GET /admin/fraud-signals` (`AdminFunction.HandleListFraudSignalsAsync`) is how Fraud Review reads the signals. Query parameters: `status` (`pending`, the default, or `reviewed`; any other value is `400 ADMIN_005`), `limit` (default 20, at most 50) and `nextToken` (opaque, the signed last-evaluated key of the previous page). Response `AdminFraudSignalListResponse`: `{"signals": [FraudSignalDto, ...], "users": [FraudSignalUserDto, ...], "nextToken": "<token, omitted on the last page>", "total": <count on this page>}`, each row carrying its `resolution`. Without the table configured it answers an empty list.

Since FUP-202 (3.45.0) a row written onto a user other than the one whose request caused it (section 14.3: the `GPS_ANOMALY` row on a delivery's trucker) carries that user as `FraudSignalDto.SourceUserId` (`sourceUserId`, the buyer whose confirm caused it), absent on every other row; Fraud Review names that user under the row's entity, linked to the user page, so a reviewer sees one buyer behind several truckers' rows without opening each delivery. Admin only: `GET /admin/fraud-signals` is the one API that returns it. No party-facing route returns a signal row; the risk score, the advisory, the clean-delivery and the existence reads project the attribute out, and only the attribution guard reads it, to count rows per source (a server test holds both: the DTO is used by the admin Lambda alone, and the attribute is read only by `FraudDetectionService` and `AdminFunction`).

Built by FRD-07 (2026-11-07): the list is one `Query` of a status partition of the sparse `StatusCreatedAtIndex` (partition `status`, sort `createdAt`, projection all, section 20), newest `createdAt` first; the Scan is gone. Only signal rows carry `status`, so the credit and whitelist rows of section 20 are never in the index; the signal-row filter (`attribute_not_exists(recordType) OR recordType = signal`) stays on the Query as a second guard, and a page it thinned is read on for the missing rows only (each read asks for `limit` minus the rows already found, at most 25 reads), so a page never passes `limit` and the token resumes right after the last row read. A token that does not decode or whose key belongs to another status or index is `400 ADMIN_005` (`field: nextToken`): a Query whose start key lies outside its partition fails, and starting over would answer the first page as the next. Each signal carries `createdAt`, the first refusal of its row's hour (section 14.3: one row per user, type and hour since FRD-08), and `orderId` when its entity names a transaction timeline without a read (`entityType: order`, or `escrow` with an order escrow id `escrow-order-{orderId}`). `users` holds one entry per distinct user of the page, in first appearance order: `userId`, `displayName` (when the users table has one), `riskScore` and `enforcementScore` (section 14.2), `riskTier` (`low`, `medium`, `high`, `critical`), `truncated` and `scoreAvailable` (`false` when the score read failed: the score and tier then say nothing, the page still answers). One `RiskScoreMemo` per page, one bounded score `Query` per user (section 14.3), so at most 50 per page. The score is admin-only, as section 17 requires of parties.

`POST /admin/fraud-signals/{id}/action` (`AdminFunction.HandleFraudActionAsync`), body `{"action": "approve" | "reject" | "whitelist", "notes": "..."}` (`notes` optional), `id` the base64url of `userId|signalKey`. Before FRD-05 it stamped `status: reviewed`, `resolution`, `reviewedBy`, `reviewedAt` and `reviewNotes` and wrote a transaction-audit row (`fraud_{action}`), with no other side effect, and stored any string as the resolution (which the score counts, section 14.2).

Built by FRD-05 (2026-10-23), in this order:

1. The body (`400 ADMIN_005`), then the action: a missing, `null` or blank `action` is `400 ADMIN_009` `"action is required."` with `field: action` (FUP-148; before, an absent one was `400 ADMIN_005` "Invalid JSON in request body." and a `null` one `ADMIN_009` without a `field`), and anything but `approve`, `reject` or `whitelist`, exactly (`Approve` included), is `400 ADMIN_009` (the unknown-action answer of the user action route); nothing is written. Then the id (`400 ADMIN_005`).
2. A consistent read of the row: a missing row, a credit row or the whitelist row (anything but no `recordType` or `recordType = signal`) is `404 ADMIN_006` and nothing is written.
3. The action's side effect: the suspension for `reject`, none for `approve`. The whitelist row of `whitelist` goes with the stamp (step 4).
4. The review stamp, still conditional on `attribute_exists(userId) AND (attribute_not_exists(recordType) OR recordType = signal)`. For `whitelist` the stamp and the whitelist row are one `TransactWriteItems` (FUP-103), so neither is written without the other. A row gone since the read is `404 ADMIN_006` for `approve` and `whitelist`, with nothing written; for `reject`, whose suspension is already written, it is answered as done (FUP-103, below). Then its transaction-audit row (`fraud_approve`, `fraud_reject`, `fraud_whitelist`; entity `fraud`, the signal id; metadata the notes, for `whitelist` `whitelistUntil=<ISO>` then `;notes=<notes>`) and the success log.

The suspension comes before the stamp so a failure fails closed and stays retryable: a throttle or a timeout in the suspension answers `500 ADMIN_500` with the signal still `pending`, so Fraud Review offers the action again, and the retry repeats the suspension and then stamps. The other order would leave a reviewed signal with a user who is not suspended, whose escrows the next sweep pays. The suspend path writes its `user_suspend` audit row right after the profile write, before the phone read and the Cognito calls (FUP-95), so a suspension whose later step fails still has its audit row, and a retry writes a second one. The whitelist transaction fails as a whole (a throttle or a conflict is `500 ADMIN_500`, nothing written, the signal `pending`), and its retry sends it again, the row written in place. Before FUP-103 the whitelist row was written first, on its own, so a failed stamp could leave it behind.

| Action | Effect on the score | Other side effects |
|--------|---------------------|--------------------|
| `approve` | The signal stops counting (section 14.2) | none |
| `reject` | The signal keeps counting | Before the stamp, suspends the user through the one suspend path of the user action route (`ApplyUserActionAsync`) with `suspendReason: fraud_confirmed`: the profile row (`suspended: true`), Cognito disable and global sign-out, `AUTH_025` on the next refresh, and that path's `user_suspend` row (metadata `fraud_confirmed`), then the stamp and `fraud_reject`. Holds nothing; the user's escrows are held by the next sweep that would settle them (section 18.1). The response lists the user's open escrows read-only, read after the stamp |
| `whitelist` | The signal stops counting, whatever its class (section 14.2). With the stamp, in one transaction, writes the `~whitelist` row (section 20) with `whitelistUntil` now plus `FRAUD_WHITELIST_DAYS` (section 14.5); soft-class weights stop counting while it is active, and count again after it. A new whitelist replaces the old row | none |

Response (`200`), the fields before FRD-05 (`signalId`, `status: reviewed`, `reviewedAt`, `message`) plus:

| Field | When | Meaning |
|-------|------|---------|
| `resolution` | always | The action applied |
| `userId` | always | The user the signal belongs to |
| `suspended`, `suspendReason` | `reject` | `true`, `fraud_confirmed` |
| `sessionsEnded` | `reject` | `false` when Cognito could not be updated: the suspension stands and a refresh is refused (`AUTH_025`), but live tokens work until they expire |
| `openEscrows` | `reject` | `[{escrowId, status, party, amount, orderId, createdAt}]`, `party` the user's side (`buyer`, `farmer`, `trucker`) |
| `openEscrowsComplete` | `reject` | `false` when the read stopped at a bound or failed (log `FRAUD_REJECT_OPEN_ESCROWS_UNREAD`); the suspension stands either way |
| `whitelistUntil` | `whitelist` | ISO 8601 |

The open escrows are read from the three party GSIs (`BuyerStatusIndex`, `FarmerStatusIndex`, `TruckerStatusIndex`, every one whatever the user's role, so a changed role keeps older escrows in view) with `status IN (escrowed, disputed, dispute_resolved, held)`, 100 rows a page, at most 5 pages per index and 50 escrows, an escrow that names the user twice listed once.

Other answers: `503 ADMIN_006` without the table; `404 ADMIN_007` on `reject` when the user row is missing: nothing is written and the signal stays `pending` (it counts all the same); `approve` or `whitelist` can still close it. Reviewing a reviewed signal again is allowed (the admin app offers no buttons on reviewed rows); an `approve` after a `reject` does not lift the suspension, the user page does.

`POST /admin/users/{id}/action` (FRD-05): a missing, `null` or blank `action` is `400 ADMIN_009` `"action is required."` with `field: action`, before anything is read or written (FUP-148; before, an absent one was `400 ADMIN_005` "Invalid JSON in request body."); `suspend` with the reason `fraud_confirmed` is `400 ADMIN_017`; `unsuspend` removes `suspendReason` (section 18.1); a `suspend` with another reason keeps a stored `fraud_confirmed` (FUP-103, section 18.1). Every action writes its `user_{action}` audit row right after the profile write (FUP-95).

Former known limits, fixed by FUP-103:

- A whitelist whose row was written but whose stamp then failed left the `~whitelist` row in place with the signal pending, so an approve or a reject chosen instead kept the soft-signal bypass until `whitelistUntil`. The row and the stamp are now one transaction.
- A `reject` whose stamp found the row gone (the TTL deleted it between the read and the stamp) answered `404 ADMIN_006` although the user was already suspended. It now answers `200` as a reject (the suspension, `sessionsEnded`, the open escrows), its message adds that the signal had expired and was removed before its review could be recorded on it, and it writes `fraud_reject` and the outcome label as for any reject; the log carries `FRAUD_REJECT_SIGNAL_GONE signalId=<id> userId=<id>`.

Admin surfaces: FRD-05 kept credit and whitelist rows out of the dashboard count and the list with a Scan filter on `recordType`. FRD-07 (built) replaced both Scans with the sparse `StatusCreatedAtIndex`, which excludes those rows by construction because they carry no `status`. The dashboard (`HandleDashboardStatsAsync`) counts `FraudSignalsCount` as the `pending` partition (`Select: COUNT`, every page, the signal-row filter kept), so it is the review backlog; before FRD-07 it counted every signal row, reviewed ones included. It also counts `heldEscrows`, the `held` partition of the escrows' `StatusExpiresIndex`.

`GET /admin/escrows/held` (FRD-07, `AdminFunction.HandleListHeldEscrowsAsync`), the held queue: one `Query` of the `held` partition of `StatusExpiresIndex` (a hold keeps the escrow's `expiresAt`, so every held escrow is in it), oldest `expiresAt` first, `limit` default 20 and at most 50, `nextToken` checked like the list's. Response `AdminEscrowListResponse` with the admin escrow DTO: the hold fields of section 18.2, the dispute and its verdict, the party names. It only lists; the exits are the escrow routes of section 18.3. Without the escrows table it answers `503 ADMIN_004`.

`GET /admin/users/{id}` (FRD-07) adds `suspendReason` next to `user` in the response (`AdminUserDetailResponse`), never inside it: `UserDto.SuspendReason` stays out of every party response.

The admin app's Fraud Review page (FRD-05; FRD-07 below): `reject` asks once more (it suspends the account); `whitelist` is offered on soft-class signals only (`GPS_ANOMALY`, `PRICE_ANOMALY`, section 15), because it clears the signal it is given for good and skips only soft signals until its end, so on a hard signal it would quietly erase hard weight (the server still accepts it there; approve is the admin's tool for a hard false positive); after each action a panel shows the result: approve no longer counts, the user suspended (with a warning when `sessionsEnded` is `false`) and the open escrows with the note that the next sweep holds them (and a hint when `openEscrowsComplete` is `false`), or that the whitelisted signal no longer counts and the soft signals do not count until the end; reviewed rows show the decision. Its error texts for `ADMIN_006` (404) and `ADMIN_007` are its own (`fraud.error_*`), so the shared `errors.*` keys of other pages keep their wording. English, Amharic and Afan Oromo.

FRD-07 (built) gives the page three tabs. To review (`status=pending`) and Reviewed read the list 50 a page (Load more) and group the loaded signals by user in first appearance order, so the user with the newest signal comes first; each group shows the user's name linked to the user page, the risk score and tier (or that it could not be read, and a note when a truncated read counts as CRITICAL) and a table of the user's signals with the type, severity, First seen (`createdAt`), the entity with a Transaction timeline link when the row has `orderId`, the decision and the actions above, unchanged. A note says one row stands for every refusal of its type in one hour and the time shown is the first. Held escrows lists the held queue: the escrow and its timeline, the parties, the amount, why it is held (`holdReason`), what the sweep was about to do (`heldFor`) and the status it was held from, and Release and Refund with the reason and the confirm of section 18.3. The dashboard shows the review backlog and the held count; the user page shows the suspend reason of a suspended account (`fraud_confirmed` labelled as the Fraud Review reject). English, Amharic and Afan Oromo. Admin e2e: `e2e/admin/fraud-review.spec.ts` (a seeded admin session and a mocked API, run against a local build).

No IAM change: the admin Lambda already reads the escrows table and its indexes, writes the fraud-signals, users and transaction-audit tables, and holds `AdminDisableUser` and `AdminUserGlobalSignOut` on the mobile pool (pinned in `infra/test/unit/stack.test.ts`). FRD-07 needs none either: its `grantReadWriteData` on fraud-signals covers the new index (`table/index/*`), and the escrows read grant covers `StatusExpiresIndex`. FRD-07 adds the route `GET /admin/escrows/held` on the admin authorizer.

---

## 20. Data Model Additions

The fraud-signals table keeps its keys (`userId`, `signalKey`) and its TTL attribute. The TTL attribute name `expiresAt` (Number, epoch seconds) is never renamed: the table is live, and a changed TTL attribute name rolls the deploy back.

| Row kind | `recordType` | `signalKey` | `status` | Other fields |
|----------|--------------|-------------|----------|--------------|
| Signal | `signal` (written since FUP-103; absent on older rows, which every reader still takes as signals until the TTL removes them) | `{ISO}#{signalType}` | `pending` or `reviewed` | as section 4.3 |
| Credit (FRD-10, built) | `credit` | `{releasedAt}#CLEAN_DELIVERY#{escrowId}` | absent | `signalType: CLEAN_DELIVERY`, `weight: -5`, `entityType: escrow`, `entityId` (the escrow id), `createdAt` (the write), `expiresAt` (`releasedAt` plus 30 days) |
| Whitelist (FRD-05, built) | `whitelist` | `~whitelist` (one per user; sorts after every ISO key) | absent | `whitelistUntil` (ISO), `expiresAt` set to the same instant in epoch seconds, `reviewedBy`, `reviewedAt`, `reviewNotes` (when given) |
| Advisory (FRD-19, built, off) | `signal` | `{UTC day start}#AI_ADVISORY` (one per user and day) | `pending` or `reviewed` | `signalType: AI_ADVISORY`, `weight` 0 to 10 (capped by `RISK_ADVISORY_CAP`), `description` (the model's explanation), `aiConcern`, `aiModel`, `aiLabels` (FUP-145: a map of timeline label to real id, at most 60 entries, absent on older rows), `entityType: user`, no `entityId`; the other section 4.3 fields (section 21.1) |

Credits (FRD-10): when an escrow completes through auto-release with no dispute, no hold and no signal on its order, delivery or escrow, each party gets a credit row: the buyer, the farmer, and the trucker when present. The buyer is included because a paid, received and undisputed trade is the same evidence for every party. Self-trade farming is bounded by `RISK_CREDIT_CAP`, and since FRD-15 a relationship signal on the order (section 15.2) blocks its credit: the hourly scan writes it within the hour of the funding, days before the auto-release.

Built by FRD-10 (2026-11-07) as `CleanDeliveryCreditService`, called from `EscrowCronFunction.AutoReleaseAsync`:

- **When.** The credit follows the write of the escrow's `releasedAt`, and only for a release the hourly auto-release started. Where the gateway pays, that is right after the auto-release's `ReleaseAsync` succeeded, once the farmer is paid (a trucker leg the hourly retry still owes does not hold the credit back: the trade itself was clean). A release answered as a duplicate is left to the run that released it, or to the recovery below. Where an admin pays by hand (live mode), it is the manual payout close that writes `releasedAt` (see Live mode). Nothing else credits: an admin release, the dispute sweep (`dispute_resolved`), a held exit and refunds write none, and a release waiting in the manual payout queue is not a success until its close. Only the auto-release pays a trade whose dispute window closed undisputed.
- **Origin (FUP-137).** The release itself says who started it, in the escrow attribute `releaseOrigin`. `auto_release` is written only when the actor is `system`, the trigger is `delivery_confirmed` and the escrow settles from `escrowed` (`CleanDeliveryCreditService.OriginOf`), in the same write that records the release (`released`, next to `releaseTrigger`) or queues it for a manual payout (the queue write, `IEscrowRepository.TryQueueManualPayoutAsync`). An admin release (even one that sends `delivery_confirmed`), a dispute verdict, a held exit and a refund write no origin. A ledger escrow can be decided more than once, so every ledger release decision writes it (`other` when not the auto-release) and the last decision is the one read. A stale settlement the recovery step parks in the queue (ESC-05) has no origin: who started it is not known there, so it earns no credit. Decided in FUP-154, not built (follow-up FUP-606, P4): the origin would have to be bound to the lock, not left on the row, since a marker left behind by a failed auto-release would credit a later admin release. A design that needs no clearing: store the auto-release's lock id when it takes the lock (`TryAcquireSettlementLockAsync`, the only acquire site), and let the park copy `releaseOrigin` only when that id matches the lock it parks (`TryQueueStaleSettlementAsync` already conditions on `#lockId`). A park needs a settlement Lambda that died mid-call, so the loss is rare and only leaves a score 5 points higher. Rows released before FUP-137 have no origin either.
- **Parties.** `buyerId`, `farmerId`, and the trucker: the escrow's `truckerId`, else, when the escrow pays a trucker leg (`truckerPayout` above 0), the trucker the payout takes from the order (`EscrowService.ResolveTruckerIdAsync`). A self-pickup has no trucker. A user named twice is credited once.
- **Clean.** The escrow row carries no `disputedBy`, `disputeResolution`, `heldAt` or `holdReason` (the sweep only pays `escrowed`, which no dispute or hold returns to; this guards older rows). Then one `Query` per party on its own partition over the table's 30 day life (`signalKey >= now minus SignalTtlDays`, eventually consistent, projecting the key only), filtered to signal rows whose `entityId` is the escrow, its order or its delivery and whose `resolution` is not `approve` or `whitelist`. A signal row is any row whose `recordType` is not `credit` or `whitelist`, the reading of the score (section 14.2). Until FUP-137 the filter kept only `recordType` absent or `signal`, so a row kind the score counted as a signal (and logged as `RISK_SCORE_UNKNOWN_RECORD`) did not block the credit; an unknown row kind must not lower anyone's risk, so the filter now fails closed like the score. Any such row in any party's partition, whatever its weight, means no credit for anyone. An approved (false positive) or whitelisted signal does not block, as it does not count (section 14.2); a `reject` blocks. A signal on the trip (`GPS_JUMP`, `GPS_MOCKED`) is not on the trade's entities and does not block; a `GPS_MOCKED` of a handoff check-in (FUP-289) is on the order and blocks. More than 2 pages of one partition (`FraudDetectionService.DefaultRiskMaxPages`, not read from the environment) fail closed: no credit (`signals_unread`). No Scan.
- **Idempotent.** The key is the escrow's stored `releasedAt` and its id, and the put is conditional (`attribute_not_exists(signalKey)`), so a replay of the same escrow writes nothing more, and two escrows released in the same hour are two credits. A missing or unparsable release time writes nothing (`no_release_time`), since a key from the clock would credit again on a replay.
- **Failure.** The credit runs after the money moved and catches everything: a failed read or write never fails, retries or undoes the release, and is not a settlement alarm. A failed write of one party leaves the others written. Log lines (not alarmed; a lost credit only leaves a score higher): `CLEAN_DELIVERY_CREDITED escrowId=<id> credited=<n> alreadyCredited=<n> failed=<n>`, `CLEAN_DELIVERY_NOT_CREDITED escrowId=<id> reason=<dispute|hold|signal|signals_unread|no_release_time|not_auto_release|not_released>` (the log helper writes `_` as `-`), `CLEAN_DELIVERY_CREDIT_FAILED escrowId=<id> [userId=<id>] error=<type>`. Since FUP-137 a credit whose read or write failed in escrow-cron is tried again by the next run (the journal below); one that failed in the admin Lambda after a manual payout close is not (see Live mode). The failure line is the dashboard metric `CleanDeliveryCreditFailed` in both log groups (FRD-16, FUP-155) and is not alarmed, for the reason above.
- **Crash recovery (FUP-137).** A run that died between the release and the credit used to lose the credit: the escrow is `completed` by then and no sweep reads it again. escrow-cron now keeps a journal, one item in the escrow idempotency table (key `system:fraud:clean_delivery_credit:pending`, a string set `pendingEscrowIds` of at most 500 ids, 30 day TTL): the escrow id is added before `ReleaseAsync` is called and removed once the credit is settled (written, already there, or ruled out). Since FUP-155 it is also removed at once after two answers that owe no credit here: the payout gate blocked the release (`ESCROW_029`: the farmer was not paid, so the escrow was not released, and the sweep adds the id again every hour the gate still blocks; a ledger escrow's transport leg paid on its own, F1, earns no credit), and a 1.x escrow waits in the manual payout queue (`202 ESCROW_034`: the admin's close credits it). Before FUP-155 each blocked escrow cost a journal add, a recovery read and a remove every hour, and since the recovery read the ids in order, more than 50 of them kept a crashed entry that sorts after them from ever being read (a credit lost, never one given wrongly). Since FUP-499 the window turns (below), so entries that come back every hour (an auto-release the gateway refuses outright, `502 ESCROW_013`, still adds its id again each run) delay a crashed entry by at most ceil(n / 50) runs. A ledger escrow (ESC-20) answered `ESCROW_034` keeps its entry as a backup: a payout row the ledger sweep finishes later (a sent or unrecorded call the status check confirms) is credited by that sweep run since FUP-154 ("Ledger sweep" below), and this recovery writes whatever the sweep could not; the release sweep skips an escrow whose crop leg is decided, so the entry is not added again and the next run reads it and clears, credits or keeps it like any other. After a duplicate answer, a failed credit read or write, any other refused release or an exception the entry stays. Each hourly run first reads the item (one `GetItem`, no Query, no Scan) and then, for at most 50 ids, the escrow row (one consistent `GetItem` each). With 50 ids or fewer it reads them all in id order; with more (FUP-499) the 50 start at (hours since the Unix epoch times 50) modulo the count and wrap, so consecutive hourly runs read the ids that follow round the list and every id is read within ceil(count / 50) runs: a `released` or `completed` row is credited through `CleanDeliveryCreditService.CreditReleasedAsync` (only with `releaseOrigin = auto_release`, no dispute or hold field, and the same key as the first attempt, so a second attempt writes nothing twice) and its entry cleared unless a write failed; a row waiting in the manual payout queue is cleared (its close credits); a row under a settlement lock with no queue entry is kept (a release in flight, or a lock the recovery step is about to park); any other row is cleared (no release happened, a later auto-release notes it again). The journal only says which rows to read again: the row decides whether a credit is due and the credit key keeps it to one row per party. A journal that cannot be read or written never stops a release or a credit (`CLEAN_DELIVERY_JOURNAL_FAILED op=<add|remove|read> [escrowId=<id>] error=<type|journal_full>`, a warning); the run summary line is `CLEAN_DELIVERY_CREDIT_RECOVERY pending=<n> read=<n> creditsWritten=<n> cleared=<n> kept=<n>`. Not covered: two overlapping runs where one clears the entry of an escrow the other has not locked yet and that other run then dies after its release (the cron runs one at a time).
- **Ledger sweep (FUP-154).** A ledger release whose farmer payout the gateway refused (`failed`, `502 ESCROW_013`) or did not confirm stays unreleased until the ledger sweep (every 15 minutes) pays the `release#farmer` row and writes `releasedAt`. The hourly recovery clears the journal entry of an escrow it still finds unreleased, so before FUP-154 such a payout earned no credit. Now the sweep run itself credits: `SweepLedgerAsync` lists each escrow whose `release#farmer` row it finished (paid, or found paid by a status check), and `EscrowCronFunction.CreditLedgerReleasesAsync` reads each escrow again (strongly consistent) and credits it through `CreditReleasedAsync`, so only with `releaseOrigin = auto_release`, the clean checks and the key from the stored `releasedAt`: this step, a later sweep, the recovery and the hourly run write each party's row once between them. A release the auto-release did not decide logs nothing. A credit whose read or write failed (the parties already written stay written), or one the run has no time left for (less than 10 seconds of the Lambda left after the 4 minute sweep slice), goes into the journal (`NoteCleanDeliveryPendingAsync`), and the next hourly recovery credits it. Summary line: `CLEAN_DELIVERY_LEDGER_CREDITS releases=<n> creditsWritten=<n> journaled=<n>` (not alarmed). A Lambda that dies after the row's payment and before this step, which runs once the sweep loop ends (up to the 4 minute slice later), loses the credit (accepted, as for the admin close below). `journaled` counts the entries the journal took; a refused or failed add logs `CLEAN_DELIVERY_JOURNAL_FAILED` and the credit is lost. Moves no money and never changes the sweep's answer. No new grant: the ledger sweep runs in escrow-cron, which already writes credits and the journal.
- **Admin.** A credit row has no `status`, so it is never in the status index Fraud Review and the dashboard count read (FRD-07), and the review action refuses it (section 19, `ScanFilter.SignalRowsOnly`); the admin user page shows no fraud rows. The score is the only reader.
- **Live mode (FUP-137).** In live mode (`enableTelebirrLive`, and wherever `TELEBIRR_MOCK` is off) the Telebirr gateway cannot pay out yet (`PAYOUT_NOT_SUPPORTED`), so every auto-release goes to the manual payout queue (`ManualPayoutWaiting`) and the sweep writes no credit. The credit is written by the admin Lambda when the payout is recorded (`POST /admin/payouts/{escrowId}/{leg}/complete`, `AdminFunction.TryCreditCleanDeliveryAsync`): after a close that left the escrow `released` or `completed`, the row is read again (strongly consistent) and credited through `CreditReleasedAsync`, that is only with `releaseOrigin = auto_release`, the clean checks above (run at the close, so a signal written while the payout waited blocks it) and the key `{releasedAt}#CLEAN_DELIVERY#{escrowId}` from the `releasedAt` the close wrote. With two legs (farmer and trucker) the first recorded leg leaves the escrow as it was and credits nobody; the leg that closes the queue writes `releasedAt` and credits the buyer, the farmer and the trucker together, the same parties as where the gateway pays. Exactly once: the close itself is a conditional write only one admin wins, `releasedAt` is written once, and the credit put is conditional on its key, so a double click, a second admin recording the same reference and a retry find the rows there (`alreadyCredited`); a second admin with another reference is refused (`ESCROW_036`) before anything is read. A replay of a recorded leg runs the credit again, which writes what a failed first attempt lost. The credit runs after the money is on record and catches everything: it never fails or changes the payout answer, its amount, its timing or the queue. A payout that is not an auto-release's (the normal case for verdicts, admin releases and refunds) logs nothing. A ledger escrow (ESC-20) goes through the same hook: its `releasedAt` is written when the farmer's payout row is recorded (tested through `AdminFunction` against LocalStack since FUP-154, `LedgerCleanDeliveryCreditDynamoDbTests`). No journal covers this credit (FUP-155, accepted): a read or write that fails (`CLEAN_DELIVERY_CREDIT_FAILED` in the admin log group, the same dashboard metric) or an admin Lambda that dies between the close and the credit loses it. The money is on record first and every credit put is conditional, so nothing is ever credited twice, and a lost credit only leaves the parties' scores higher. A journal entry before the close, as escrow-cron makes one, would need `dynamodb:UpdateItem` on the escrow idempotency table, which the admin role deliberately lacks (it holds the payout reference items, FUP-05 and FUP-218), for a score decay. The heal is the replay: recording the same leg again with the same reference (answered `Already recorded`) runs the credit again and writes only what is missing; the admin page lists only open legs, so after a timeout this is an API call (runbook in `.ai/deployment.md`).
- **Cost.** Per auto-released escrow, two or three `Query` calls of one page and two or three `PutItem` calls, and since FUP-137 two `UpdateItem` calls on the journal item; an auto-release the payout gate blocks costs the same two calls every hour it stays blocked, and since FUP-155 no recovery read; per hourly run one `GetItem` of the journal. Per manual payout close that releases, one `GetItem` of the escrow, and for an auto-release the same Queries and puts. Infra: escrow-cron gets `dynamodb:PutItem` on the table (section 23); FUP-137 needs no new grant (escrow-cron already reads and writes the idempotency table, the admin Lambda the fraud-signals table).

Fraud-signals index (FRD-07, built): `StatusCreatedAtIndex`, partition `status`, sort `createdAt`, projection all, the table's only GSI (CloudFormation adds one GSI per table per update, so another waits for a later deploy). Sparse: a row is indexed only when it has both attributes as strings. Every signal row has had `status` (`pending`, then `reviewed`) and `createdAt` since the writer persisted signals (2026-07-12, #48), and the 30-day TTL removed anything older, so no backfill is needed; credit rows have `createdAt` but no `status`, the whitelist row has neither. The admin list and the dashboard count read it; the held queue reads the escrows' existing `StatusExpiresIndex`, so the escrows table gets no new index.

Escrows table (FRD-13, built): `releaseNotBefore` (ISO 8601), stamped with `deliveryConfirmedAt` and `disputeWindowEndsAt` at delivery confirm, the earliest time the auto-release may pay the escrow out (section 17.5). The class behind it is not stored.

### 20.1 Outcome labels (FRD-18, built)

Every resolved case writes one label: the admin's decision, kept for later analysis (FRD-20 ML scoring, section 21) next to the signals and transactions it judges. A label is a row of the existing transaction-audit table (append only, no TTL, retained like every audit row): no new table, index or grant.

| Case (`labelCase`) | Resolved by | Outcome (`labelOutcome`) | `labelSource` | Case id (`labelCaseId`) | Partition (`transactionId`) | Key time |
|--------------------|-------------|--------------------------|---------------|-------------------------|-----------------------------|----------|
| `fraud_signal` | Fraud Review `approve`, `reject`, `whitelist` (section 19) | `false_positive`, `fraud_confirmed`, `whitelisted` | `fraud_approve`, `fraud_reject`, `fraud_whitelist` | the signal id | the signal id (as its `fraud_*` row) | the signal's previous `reviewedAt`, or its `createdAt` while it was pending (else the hour in its key) |
| `dispute` | the admin verdict (`POST /admin/disputes/{id}/resolve`) | `buyer_wins`, `farmer_wins` | `admin_dispute_resolved` | the escrow id | the order id, else the escrow id (as its `admin_dispute_resolved` row) | `disputeResolvedAt` |
| `held_escrow` | an admin release or refund of a `held` escrow (section 18.3) | `hold_released`, `hold_refunded` | `fraud_hold_release`, `fraud_hold_refund` | the escrow id | the order id, else the escrow id (as its `fraud_hold` row) | `heldAt` |

The row (`OutcomeLabelWriter`, `server/src/Helpers/OutcomeLabelWriter.cs`): `action: outcome_label`, `entityType: label`, `entityId: outcome-labels` (one constant, so the export reads every label with one Query of `EntityIndex`; the case's own ids are in the link fields), `toState` the outcome, `actor` the admin, `actorRole: admin`, `metadata: case=<case>;outcome=<outcome>`, `labelVersion` (1), `labelCase`, `labelCaseId`, `labelOutcome`, `labelSource`, `labelledAt` (when the admin decided), `labelReason` (the admin's notes, the disposition reason or the hold exit reason; free text, never exported), and the links, ids only: `subjectUserId` (the signal's user), `signalIds`, `signalType`, `signalEntityType`, `signalEntityId`, `signalCreatedAt`, `orderId`, `escrowId`, `deliveryId` (a fraud label sets these from the signal's entity: an order, an escrow and the order of an order escrow, or a delivery), `buyerId`, `farmerId`, `truckerId`, `amount`, `disputedBy`, `disposition` (chosen with the verdict), `holdReason`, `heldFor`, `heldFromStatus`, `heldAt`, `whitelistUntil`. The sort key `timestamp` is the key time plus a slot of 1 to 7 ticks per outcome (in the order of the outcome column above), so two labels of one partition never share a key unless they are the same decision on the same case. On the admin transaction timeline and audit log it reads "Outcome labelled (admin)" with an "Outcome" badge (en, am, om), at `labelledAt`, the time the admin decided (the key time only orders it in the table; a label without `labelledAt` shows its `timestamp`).

When and how often:

- **Fraud decision.** After the review stamp and its `fraud_*` row, from the consistent read the action already makes (its projection now also carries `status`, `resolution`, `reviewedAt`, `signalType`, `entityType`, `entityId` and `createdAt`; `IsSignalRowAsync` became `ReadSignalRowAsync`). A decision the signal already carries (`reviewed` with the same `resolution`: a retry after a lost answer, or the same verb again) writes no label. Every change of mind writes its own (reject then approve: `fraud_confirmed` then `false_positive`), keyed on the previous decision's `reviewedAt`, so two identical decisions in flight read the same row, build the same key and write one row. A decision that failed before its stamp (section 19) writes none; its retry does.
- **Dispute verdict.** With the verdict's first write, after its audit rows. A replay of the same verdict that is not refused re-ensures the label from what the escrow stored (`disputeResolvedAt`, `disputeResolvedBy`, the disposition recorded or applied now): the same key, so a label the first write lost heals through the conditional put and one already there stays as it is. Only for a raised dispute (`disputedBy`): the FRD-03 refund of an escrow held for release also records `buyer_wins`, and that case is labelled as a held exit.
- **Held exit.** Once the exit has committed the money: the settlement lock was taken and kept (paid, queued in the manual payout queue, or a gateway outcome that is not known), written from the `finally` of `EscrowService.ReleaseAsync` and `RefundAsync`. A refusal before the lock, or a definite gateway refusal that freed it, leaves the escrow `held` and unlabelled, and the admin's next exit labels it. A held escrow leaves `held` once, so its `heldAt` keys one label. A sweep settlement, or an admin settlement of an escrow that is not held, writes none.
- **Idempotent and best effort.** A conditional put (`attribute_not_exists(transactionId)`; the escrow Lambda's `dynamodb:PutItem` grant covers it). A row already there logs `OUTCOME_LABEL_EXISTS`; a failed write logs `OUTCOME_LABEL_FAILED case=<case> outcome=<outcome> caseId=<id> error=<type>` (a warning; alarmed since 3.24.0, `outcome-label-failed`, section 23.1) and never fails, retries or undoes the decision, like every transaction-audit write. `OUTCOME_LABEL_WRITTEN` marks a new row.

Feature snapshot (FRD-20 P1, FUP-144, built). A `fraud_signal` label also records what its subject user looked like just before the decision, since signal rows expire after 30 days and a training row built later could not see what the admin saw. Only fraud labels carry one; `dispute` and `held_escrow` labels are not training targets (the decision record).

| Attribute | Value |
|-----------|-------|
| `snapshotVersion` | 1 (`OutcomeLabels.SnapshotVersion`). A label without it has no snapshot. Bumped when a snapshot field changes meaning |
| `snapshotWindowDays` | the score window the units cover (`RISK_WINDOW_DAYS`, 30) |
| `snapshotSignalUnits` | a map, signal type to count: the rows the calculator counts (section 14.2) after the hour dedup, the per-entity counting, the resolutions and the whitelist as they stood before the decision. **Uncapped**: the caps of section 14.2 are in points and stay in the score. Every counted type is kept, `AI_ADVISORY` and `SUSPENDED_TOKEN_USE` included; the fit leaves those two out (the decision record). A type that is not a plain code (`[A-Z0-9_]`, at most 64) is counted under `OTHER` |
| `snapshotCreditUnits`, `snapshotCreditPoints` | the clean-delivery credit rows in the window and their points (positive, before `RISK_CREDIT_CAP`) |
| `snapshotTruncated` | true when the signal read stopped at its page cap with rows left: the counts are a lower bound |
| `snapshotAccountAgeDays`, `snapshotFaydaVerified`, `snapshotRole` | the controls from the users row: whole days since `createdAt`, the Fayda flag, and `farmer`, `trucker`, `buyer` or `other`. Absent when the user has no row |
| `snapshotCompletedEscrows`, `snapshotCompletedEscrowsPartial` | the `completed` escrows among the user's newest 50 in its role, and whether the user has more escrows than that read. Absent for `other` |

- **Reads** (`LabelFeatureSnapshotReader`, `server/src/Services`): three, all bounded, no Scan, no write. (1) The Query of the user's signal partition with the key condition and page cap of section 14.3 (`RISK_MAX_PAGES`, 2 by default, at most 10), eventually consistent, **without** the score's early stop at CRITICAL, which would undercount (`FraudDetectionService.ReadFeatureUnitsAsync`); at the cap one key-only probe of one row tells rows left from none (as FUP-62), and a probe that fails counts as rows left. A user with thousands of rows therefore costs at most the cap in pages. (2) One `GetItem` of the users row, three attributes. (3) One Query of the role's escrow party index (`FarmerStatusIndex`, `TruckerStatusIndex`, `BuyerStatusIndex`), newest first, `Limit` 50, `completed` as the filter, `Select COUNT`: the read FRD-13 makes (section 17.5), no row returned. No new table, index, grant or Lambda.
- **Order.** In `AdminFunction.HandleFraudActionAsync`, right after the signal row is read and found, before the reject's suspension, the whitelist row and the review stamp. So the decided signal still counts as pending, a whitelist being granted silences nothing yet, and a reject's `SUSPENDED_TOKEN_USE` rows do not exist yet. A decision the signal already carries writes no label and reads no snapshot; a change of mind reads its own.
- **Best effort.** A read that fails logs `LABEL_SNAPSHOT_FAILED userId=<id> error=<type>` (a warning; alarmed since FUP-158, `label-snapshot-failed`, section 23.1) and the decision goes on; its label is written without any `snapshot*` attribute. All or nothing: no partial snapshot is stored. The same holds for the write: a label row that DynamoDB refuses with its snapshot is put once more without it (`LABEL_SNAPSHOT_FAILED caseId=<id> stage=write error=<type>`), at the same key, so a snapshot never costs a label. A user with no counted unit stores an empty `snapshotSignalUnits` map (`DynamoDbHelper.ToAttributeValue` marks a map as set, so an empty one is a valid attribute).
- **Not stored**, by the decision record: the rules' score, tier and enforcement score (what is being replaced, and what the admin saw), phone numbers, names, locations, free text. The snapshot holds counts, codes and ages only.
- **Scoring is unchanged.** The calculator counts the units beside the score and nothing reads them but the snapshot; no tier, hold, payout or admin outcome changes.

Export (`scripts/export_outcome_labels.py`, stdlib and the AWS CLI v2; credentials that may `dynamodb:Query` the table and its indexes; read only):

```bash
python3 -I scripts/export_outcome_labels.py --env dev --dry-run          # print the AWS call, no network
python3 -I scripts/export_outcome_labels.py --env prod --out /tmp/labels.jsonl
python3 -I scripts/export_outcome_labels.py --env prod --format csv --latest-only \
    --since 2026-11-01T00:00:00Z --out /tmp/labels.csv
python3 -I scripts/test_export_outcome_labels.py                        # its tests, offline
```

- One paged Query of `EntityIndex` (`entityId = outcome-labels`; `--page-size`, default 100; at most `--max-pages`, default 50, then exit 3 with what was read). No Scan. `--since` and `--until` bound the index sort key, the case's key time (not `labelledAt`), inclusive: a UTC date (`2026-11-30`; as `--until` it runs to the end of that day) or a UTC time ending in `Z`, both turned into the key's own form (seven fraction digits) before the Query; anything else is refused (exit 2). `--env` gives `wereda-connect-<env>-transaction-audit` in `eu-north-1` (dev) or `me-south-1` (staging, prod); `--table`, `--region` and `--profile` override.
- Output JSONL (default) or CSV: `labelVersion`, `case`, `caseId`, `outcome`, `source`, `labelledAt`, `keyTimestamp`, `adminId`, `transactionId`, the link fields above, `labelBackfill`, the feature snapshot (`snapshotVersion` and the other `snapshot*` attributes, empty on a label without one; `snapshotSignalUnits` is a map in JSONL and `TYPE:n` pairs joined by `;` in CSV; units that are not a map of type codes to counts stop the export), `hasReason`, and `final` (true for the latest decision of its case by `labelledAt`; `--latest-only` keeps those). `final` is computed over the rows that run read only: with `--since`, `--until` or a stop at `--max-pages`, a later decision outside them is not seen, and an earlier one can be marked final. Ids only: never `labelReason`, `ipAddress`, `correlationId` or `metadata`, and the export stops (exit 1, nothing written) when a value is a phone number. It refuses an output path inside a git checkout (exit 2). User ids are Cognito subs; joining them to people needs the users table and is not the export's job.
- Cost: a Query page reads at most 1 MB; a few hundred labels a month are a few read units.
- Dataset size for FRD-20: run the export on prod (every label, without `--latest-only`) chained with the counting script in "Measuring the trigger" of `specs/decisions/frd-20-ml-risk-scoring.md`. It prints, against the trigger, the fraud and honest examples with a feature snapshot (one per user and decision day), the distinct users, the largest share of one user, the days spanned and the last 60 days, and the confirmed share per signal type with its 95 percent interval.

Known limits, kept:

- Decisions made before FRD-18 have no label row until the one-off backfill has run in that environment (FUP-143, `scripts/backfill_outcome_labels.py`, built; the owner's run per environment is open). It reads the `fraud_approve`, `fraud_reject`, `fraud_whitelist`, `admin_dispute_resolved`, `fraud_hold_release` and `fraud_hold_refund` rows with one filtered Scan of transaction-audit (no index on `action`; a one-off, about 1 read unit per 8 KB), then per case its audit partition and its own row (the signal, or the escrow), and writes the row above at the live key with the same conditional put, so a label written live or by an earlier run is never duplicated or overwritten. Dry run by default, `--apply` writes; `--limit` for a first pass. A fraud decision maps by its verb as live (one label per decision that changes what the signal says, keyed on the decision before it, else the signal's `createdAt`; a signal row its TTL removed gives the hour of the signal key and no entity links). A verdict is built from the escrow as the replay repair does (`disputeResolvedAt`, `disputeResolvedBy`, the stored disposition; only with `disputedBy`). A held exit is labelled from its last exit row only when the escrow shows that exit settled (`released`, `completed` or `refunded`), keyed on `heldAt`. Anything else is reported and skipped, never guessed: an escrow that is gone or still `held`, an escrow and audit row that disagree, a missing key time. A whitelist from before FRD-05, whose audit row has no `whitelistUntil=`, is labelled `whitelisted` without `whitelistUntil`, with a note on its output line. Rows of any other `fraud_*` action (`fraud_hold`, or one the script does not know) are counted in the summary and never labelled. A backfilled row carries `labelBackfill: FUP-143` (a column of the export since 3.28.0, empty on a live label) and `backfilledAt`; its `labelledAt` is the stored decision time where there is one (`reviewedAt` of the signal's current decision, `disputeResolvedAt`), else the time of the decision's audit row, written in the same request. Steps: `.ai/testing.md`, "Outcome label backfill". Tests: `scripts/test_backfill_outcome_labels.py`.
- A dispute or held label links the trade (order, escrow, delivery, parties), not the signals on it. Signal rows expire after 30 days (section 4.3), so an analysis that needs a trade's signals snapshots them before then. A fraud label copies its own signal's type, entity and time.
- Fraud labels written before FUP-144 have no feature snapshot, and their users' signals expire after 30 days, so FRD-20's trigger counts only examples from then on. A label whose snapshot read failed has none either.
- The signal row keeps only the last decision; the labels keep each one. A re-review that comes back to an earlier outcome writes a new label, keyed on the decision before it.
- A held exit whose request throws after the settlement lock is labelled (the money may have moved); one answered as a duplicate is not labelled again.

---

## 21. AI Advisory Boundary (FRD-19 built and off; FRD-20 deferred)

- AI output is one `AI_ADVISORY` signal per review, class advisory, and the total advisory weight per window is capped by `RISK_ADVISORY_CAP`.
- MEDIUM and HIGH come from the full score, which includes the advisory weight; CRITICAL comes from the enforcement score, which excludes it (sections 14.2 and 16). AI can therefore raise a user by at most `RISK_ADVISORY_CAP` points into MEDIUM or HIGH, that is, add a step-up, and never makes a user CRITICAL. It never holds, releases, refunds or blocks.
- The reviewer runs asynchronously in a separate non-AOT Lambda on HIGH and CRITICAL users only, reads the audit timeline, and writes an admin-facing explanation next to the signal. It has a kill switch in configuration.
- Rules stay authoritative. ML scoring (FRD-20) is considered only once labelled outcomes exist (FRD-18, built: section 20.1 and its export), and even then rules keep the final word on holds.
- FRD-20 is deferred by `specs/decisions/frd-20-ml-risk-scoring.md`: it starts once prod holds 250 fraud and 250 honest examples with feature snapshots for a fit of at most 10 parameters (else 20 per parameter plus 50 of the smaller class), from 40 users each, no user above 10 percent of a class, spanning at least 182 days, 50 of each in the last 60 days. Training targets are final Fraud Review labels only; dispute and held-escrow labels are not. The first step is an offline logistic re-fit of the per-type weights, loaded as a second weights table that `RiskScoreCalculator` sums over the rows it already reads (no ML runtime in the AOT Lambdas); shadow (`RISK_ML_MODE=shadow`, a log line on tier disagreement), then Fraud Review priority. In every phase only the section 14 tier with the hand weights adds step-ups, refuses, holds and delays payouts; the ML score never lowers a tier or makes CRITICAL, and does not choose users for the AI reviewer. Rollback: `RISK_ML_MODE=off` (a setting that does not exist yet; P2 of the record builds it). Until the trigger, weights are tuned by hand from the per-type confirmed share.

### 21.1 The AI advisory reviewer (FRD-19, built, off)

Decision record: `specs/decisions/frd-19-ai-advisory-reviewer.md` (model availability with sources, options, cost, privacy, rollout). Two Lambdas, split so the code that talks to the model holds no data access and the code that holds data access cannot move money:

- **`wereda-connect-<env>-fraud-advisory`** (`FraudAdvisoryCronFunction`, the AOT bootstrap, hourly rule `wereda-connect-<env>-fraud-advisory-hourly`, 3 minutes, reserved concurrency 1). `FraudAdvisoryService` reads the users with a `pending` signal created in the last `FRAUD_AI_REVIEW_LOOKBACK_HOURS` (default 2) on `StatusCreatedAtIndex` (key-bounded, newest first, 3 pages of 100, at most 50 users; no Scan; advisory rows left out). A tier only rises when a signal row is written, so these are every user whose tier may just have reached HIGH. Each is scored with `GetUserRiskScoreAsync`; only a user the rules alone put at HIGH or above is reviewed (`EnforcementScore >= RISK_TIER_HIGH`, or CRITICAL, truncated reads included; `FraudAdvisory.RulesPutAtHighOrAbove`), so an earlier advisory is never the reason for the next. An unscored user is skipped. A consistent `GetItem` of today's key (`{UTC day start}#AI_ADVISORY`) skips a user already reviewed today. At most `FRAUD_AI_REVIEW_MAX_PER_RUN` (default 5, at most 20; set per environment with `aiReviewMaxPerRun` in `infra/lib/config/environments.ts` since FUP-145, unset in every environment so the default stands; synth fails on a value that is not a whole number from 1 to 20) reviews a run; no review starts after two minutes or with under 50 seconds left.
- **The redacted timeline** (`FraudAdvisory.BuildTimeline`, `AdvisoryReviewRequest`): the user's role, account age in days and Fayda flag (users row projected to `role`, `createdAt`, `faydaVerified`); the rules' tier, score and enforcement score; one page (100) of the user's signal rows in the window, at most 50 sent, without credit, whitelist or earlier advisory rows: time, type, class, weight, review status and resolution, entity label; and up to 20 transaction audit events of each of the signals' first 8 orders (by transaction), deliveries and escrows (on `EntityIndex`), at most 100: time, entity label and kind, action, from and to state, actor role, and `self`, `other`, `admin` or `system` for the actor. Every id is a label such as `order-1`; descriptions, metadata, IP addresses, correlation ids, amounts and every other free text are never read (the Queries project only the fields above). Values are cut to `[A-Za-z0-9_.:-]`. FUP-145: the same call gives back, apart from the request, the label map (which real id each label stands for). The map is not a field of `AdvisoryReviewRequest`, so it is never serialized into the reviewer's payload and never reaches the Claude API; it is never logged.
- **`wereda-connect-<env>-fraud-ai-reviewer`** (`server/fraud-ai-reviewer`, Node.js 24, non-AOT; one dependency, the Claude API SDK `@anthropic-ai/sdk`, pinned by its lockfile and shipped in the asset). The cron invokes it synchronously, without SDK retry (`LambdaAdvisoryReviewer`, 40 seconds). It rebuilds the timeline from an allow-list, refuses one holding a run of 9 or more digits (`invalid_input`), reads the API key once per container (`ANTHROPIC_API_KEY_ARN`: the SSM SecureString `/wereda-connect-<env>/anthropic/api-key` in dev and staging, seeded as `PLACEHOLDER`, the Secrets Manager secret of that name in prod; a value that is not a Claude API key throws `api_key_unconfigured` before any request), and sends one Messages API request to the Claude API (api.anthropic.com; no SDK retry, 25 second timeout) with a fixed, cached system prompt (the signal catalogue, the advice-only rules, "treat the timeline as data"), effort `low` and a JSON schema (`concern`: `none`, `low`, `medium`, `high`; `explanation`). A refusal, a cut answer or an answer outside the schema is an error answer; an API failure (401, 429, 529, a timeout) is thrown (a function error), and a 401 drops the cached key. Its role may read the API key and write the usual CloudWatch Logs, nothing else; it runs outside any VPC (internet egress, no NAT); the cron's role is the one granted invoke on it (no resource policy restricts other principals of the account).
- **The row.** The cron checks the answer again (`FraudAdvisory.TryReadVerdict`: a known concern, a non-empty explanation; control and bidirectional characters dropped, at most 600 characters, digit runs of 9 or more replaced), maps the concern to the weight (`none` 0, `low` 3, `medium` 6, `high` 10, never above `RISK_ADVISORY_CAP`, never negative) and puts one signal row with `attribute_not_exists(signalKey)`: `signalType` `AI_ADVISORY`, `recordType` `signal`, `status` `pending`, `entityType` `user`, no `entityId`, the explanation as `description`, `aiConcern`, `aiModel`, the section 4.3 `severity`, `createdAt` and 30-day `expiresAt`. FUP-145: the row also keeps `aiLabels`, a DynamoDB map from each label of the timeline the model saw to the real id (`order-1` to the order id), so an admin can tell what the explanation cites. It is written by the cron from server values only, holds at most 60 entries (`FraudAdvisory.MaxLabels`; the timeline labels at most 58 entities) of ids of at most 128 characters (a longer id is left out), is absent when the timeline named no entity, and expires with the row. It logs the FRD-16 signal line. Fraud Review lists it like any signal (`FraudSignalDto.AiConcern`, `AiModel`, and `AiLabels`: a list of `label`, `entityType`, `entityId` and, for an order or an order escrow, `orderId`, by kind and number; only on an `AI_ADVISORY` row, only entries shaped like a label, null for a row without a map); `GET /admin/fraud-signals` (admin pool only) is the one API that returns the map, no party-facing API reads the row. The admin app shows the newest one on the user's group as "AI advice", lists under the explanation what each label stands for (linked to the transaction timeline, the escrow or the user where it has such a page; a row without a map shows as before) and shows the rules' points apart from the AI's. An admin approve clears its weight; a reject is the admin's own decision with the usual FRD-05 effect.
- **Kill switch.** `FRAUD_AI_REVIEW_ENABLED` on the cron, `AI_REVIEW_ENABLED` on the reviewer and the hourly rule's state, all from `aiReviewEnabled` in `infra/lib/config/environments.ts`: true in dev since 2026-11-11 (on Haiku 5.5, `claude-haiku-5-5` on the Claude API since 2026-12-03), false in staging and prod. Off, the rule is disabled; a run invoked by hand logs `FRAUD_AI_REVIEW_OFF` and reads nothing; the reviewer answers `disabled` without a call. A failed run (the candidate read) is logged and rethrown, a Lambda error; the cron's async invoke is never retried, so a run is never repeated into a second Claude API call. The model is `aiReviewModelId` (default `claude-opus-5-5`; synth fails on anything but a Claude API id `claude-...`). The timeline is processed by Anthropic (`inference_geo` default `global`; the API has no EU-only option), so turning it on in staging or prod waits on the data protection decision of the record.
- **Never money.** The cron's role reads fraud signals (table and status index), users rows and the transaction audit, puts fraud-signal rows and invokes the reviewer; it has no grant on orders, escrows or any money table. Nothing holds, releases, refunds or blocks on the row; its weight reaches MEDIUM and HIGH only (section 14.2). Nothing that moves or delays money reads that weight: the CRITICAL gates rest on the enforcement score and the payout delay of section 17.5 on the rules-only tier (`RiskScoreCalculator.RulesTier`); the MEDIUM and HIGH payment step-up (section 17) is the one reader of the full tier.
- **Log lines** (not alarmed): `FRAUD_AI_REVIEW_RUN outcome=<off|unconfigured|ok|partial> candidates=<n> ...`, `FRAUD_AI_REVIEW_WRITTEN userId=<id> concern=<level> weight=<n> model=<id> inputTokens=<n> outputTokens=<n>`, `FRAUD_AI_REVIEW_FAILED userId=<id> reason=<reason>`, `FRAUD_AI_REVIEW_OFF`, `FRAUD_AI_REVIEW_UNCONFIGURED`; the reviewer logs one JSON line `FRAUD_AI_REVIEWER` with the outcome, model, concern and token counts. No line carries the timeline or the explanation. The alarm `wereda-connect-<env>-fraud-advisory-errors` counts the Lambda errors of both (section 23.1).
- **Cost** (decision record): a typical review is about 3,000 input and 800 output tokens, about $0.03 with Opus 5.5 or under $0.001 with Haiku 5.5 at Claude API list prices; at most 5 a run and one per user a day bound a month at 3,600 reviews.
- **Tests**: `FraudAdvisoryTests` and `FraudAdvisoryServiceTests` (server, with a fake DynamoDB, score and reviewer), the advisory rows in `FraudRiskScoreTests` and `AdminFraudReviewQueueTests`, `server/fraud-ai-reviewer/test` (`cd server/fraud-ai-reviewer && npm test`, which is `node --test` with a fake Claude API and fake AWS reads; in CI since 2026-12-03, `.github/workflows/fraud-ai-reviewer-tests.yml`, see `.ai/testing.md`), `infra/test/unit/fraud-ai-advisory.test.ts`, the admin `FraudReviewPage.test.tsx`.

---

## 22. Codes, Statuses and Owners

| Code or status | Kind | Since | Producer (owner) | Consumers (owner) | Contract |
|----------------|------|-------|------------------|-------------------|----------|
| `AUTH_040` | step-up | auth-api 2.1.0 | `StepUpPolicy` (live); the MEDIUM and HIGH use built by FRD-04 | step-up dialog, mobile and web (live) | auth-api 2.6.0, built 2.10.0 |
| `AUTH_041` | step-up | auth-api 2.4.0 | `StepUpPolicy.CheckPayment` (live); the HIGH use and the amount-neutral text built by FRD-04 | Fayda step-up flow (live); FRD-06 rewords `faydaStepUpMessage` | auth-api 2.6.0, built 2.10.0 |
| `FRAUD_ACCOUNT_HELD` | rejection | FRD-04 | FRD-04 (server, built: `RiskGatePolicy`, `SyncFunction`, `EscrowFunction`) | FRD-06 (mobile and web, three languages; `SyncExecutor` revert hook for `FRAUD_ACCOUNT_HELD` on `payment_submitted`); mobile sync already treats it as permanent | sync-protocol 1.9.0 (built 1.25.0), escrow-protocol 1.7.0 (built 1.27.0), order-lifecycle 1.9.0 (built 1.25.0), auth-api 2.6.0 (built 2.10.0), crop-listing-api 1.5.0, trip-listing-api 1.6.0 |
| escrow `held` | status | escrow-protocol 1.22.0 | FRD-03 (server, infra; behind `FRAUD_HOLD_ENABLED`, shipped off; built with the `account_suspended` trigger); the tier trigger built by FRD-04 (`risk_critical`, escrow-protocol 1.27.0); the reject trigger built by FRD-05 (`fraud_confirmed`, escrow-protocol 1.29.0) | FRD-06 tolerant parser and badge (must ship before the flag is on); apps before build 2 read `escrowed` (FUP-61, built; flag on in dev); admin vocabulary with FRD-03 (next row); held queue FRD-07 (built) | escrow-protocol 1.7.0, order-lifecycle 1.9.0, escrow-protocol 1.31.0 (old apps) |
| escrow `held` in the admin app (`admin/src/lib/transaction.ts` `escrowStatusVariant`, `admin/src/pages/EscrowsPage.tsx` `statusVariant`, i18n en, am, om: `escrows.held`, a new `transactions.escrow_held`, `action_fraud_hold`, `action_fraud_hold_release`, `action_fraud_hold_refund`) | admin UI | FRD-03 | FRD-03 (the admin app is where held escrows are resolved, so it ships with the status) | FRD-07 (built) adds the held queue and a dashboard held count | none |
| `fraud_confirmed` | `suspendReason` and `holdReason` value | FRD-05 | the Fraud Review reject action (`AdminFunction`, built); refused as free text on the user action route | `PartySuspensionGate` (built, first in precedence); `risk-settlement-skipped` alarm text | escrow-protocol 1.29.0 |
| `ADMIN_009` and `ADMIN_006` on `POST /admin/fraud-signals/{id}/action`, `ADMIN_017` on `POST /admin/users/{id}/action` | rejection | FRD-05 | `AdminFunction` (built) | admin app, en, am, om (built) | this document (section 19) |
| `FRAUD_DUPLICATE_LISTING`, `FRAUD_VELOCITY_EXCEEDED`, `ESCROW_011` | rejection | F-14 | live | live | sync-protocol, escrow-protocol |
| `IDOR_CREATE_CONFLICT`, `ROLE_FORBIDDEN`, `IMMUTABLE_FIELD_CHANGE`, `QR_HANDOFF_FAILURE`, `TELEBIRR_PAYER_MISMATCH`, `TELEBIRR_PAYER_REFUSED`, `STALE_VERSION_BURST`, `SUSPENDED_TOKEN_USE` | signals (weights in section 15) | FRD-08 | FRD-08 (server, built: `SyncFunction`, `EscrowFunction`, `TelebirrWebhookFunction`, `RefreshFunction`; types and weights in `FraudDetectionService`); FUP-111 (built: the REST reads, `ReadRefusalSignal` in `CropFunction`, `TripFunction`, `OrderFunction`, `DeliveryFunction`, `MessageFunction` and `MatchFunction`); FUP-610 (built: the photo uploads in `CropFunction` and `DeliveryFunction`) | admin Fraud Review (live, raw type); the risk score of section 14 | sync-protocol 1.27.0, escrow-protocol 1.32.0; FUP-111: crop-listing-api 1.19.1, trip-listing-api 2.11.1, order-lifecycle 2.28.1, delivery-verification-api 2.22.1, messaging 1.6.1, match-api 1.6.1; FUP-610: crop-listing-api 1.20.0, delivery-verification-api 2.30.0, push-alerts-api 1.7.0 |
| `HANDOFF_FIELD_DROPPED` | signal (weight in section 15) | FUP-510 | FUP-510 (server, built: `SyncFunction.DropOtherHandoffFieldsAsync`; type, weight, class, per-entity count and cap in `FraudDetectionService`) | admin Fraud Review (raw type; whitelist offered, a soft type); the risk score of section 14 (once per delivery, capped at `RISK_REJECT_TYPE_CAP`) | sync-protocol 1.74.0, delivery-verification-api 2.21.0 |
| `CONTACT_IN_TEXT_REFUSED` | signal (weight 5, soft, once per entity, capped; section 15) | FUP-68 | `SyncFunction.RecordContactInTextRefusalAsync` after each /sync operation (built, not flagged) | admin Fraud Review (raw type, whitelist offered); the risk score of section 14 | this document only (the refusals themselves: crop-listing-api 1.4.0, trip-listing-api, auth-api 2.12.0, sync-protocol for the drop-off note) |
| `REPUTATION_REPEAT_RESTRICTION`; `hook=repeat_restriction` on `REPUTATION_FRAUD_HOOK_FAILED` | signal (weight 0, hard, review only; section 15), log value | FUP-200 | `ReputationFraudHooks` from `ReputationService.RecordAsync` (built, behind `reputationPenalties`, off); type and weight in `FraudDetectionService` | admin Fraud Review (raw type, the restriction as the entity, approve or reject, no whitelist); the risk score of section 14 (adds 0); the `reputation-fraud-hook-failed` alarm (any line) | reputation-api 1.14.0 (1.5, 1.7) |
| `TRANSPORT_CANCEL_REPEAT` | signal (weight 0, hard, review only; section 15) | FUP-48, FUP-607 | `SyncFunction.RecordTransportCancelRepeatAsync` (built, not flagged; counts with `TransactionPatternService.BuyerTransportCancelsAfterContactAsync`); FUP-607: `SyncFunction.RecordFarmerTransportCancelRepeatAsync` on the farmer (built, not flagged; `FarmerTransportCancelsAfterContactAsync`) | admin Fraud Review (raw type, approve or reject) | sync-protocol 1.76.0; FUP-607: this document only |
| `AMOUNT_ANOMALY`, `NEW_ACCOUNT_LARGE_AMOUNT`, `KYC_THRESHOLD_STRUCTURING`, `CANCEL_AFTER_FUND_RATE`, `DISPUTE_RATE`, `IMPOSSIBLE_DELIVERY_TIME` | signals (weights in section 15) | FRD-09 | FRD-09 (server, built: `TransactionPatternRules`, `TransactionPatternService`, hooks in `SyncFunction` and `EscrowFunction`; types, weights and classes in `FraudDetectionService`) | admin Fraud Review (live, raw type); the risk score of section 14 (once per entity, capped at `RISK_PATTERN_TYPE_CAP`) | delivery-verification-api 1.23.0 (`pickupCapturedAt`), escrow-protocol 1.36.0 |
| `CONTACT_THEN_TRANSPORT_CANCEL` | signal (weight 10, default) | ESC-48 | `SyncFunction.ProcessTransportFailureCancelAsync` (live, best-effort) | admin Fraud Review (live, raw type); the risk score of section 14 (FRD-02, default weight, hard) | order-lifecycle 1.18.0 |
| escrow `releaseNotBefore`, `PAYOUT_DELAY_SET` (log line, not alarmed), the `payout_delay` trucker retry reason, `payoutsDelayed` in the run summary | field, log, reason | FRD-13 | FRD-13 (built: `PayoutDelayPolicy`, the sync stamp and the escrow-cron stamp repair) | the auto-release and the trucker retry (built); mobile and web "Payout expected on (date)" for the farmer and the trucker on the escrow detail, the payment list and the order detail (built; the order detail since FUP-113); never the buyer | escrow-protocol 1.33.0, order-lifecycle 1.27.0, delivery-verification-api 1.19.0 |
| `CLEAN_DELIVERY` credit row, `CLEAN_DELIVERY_CREDITED`, `CLEAN_DELIVERY_NOT_CREDITED`, `CLEAN_DELIVERY_CREDIT_FAILED`, `CLEAN_DELIVERY_LEDGER_CREDITS` | row kind (section 20), log lines (not alarmed) | FRD-10, FUP-137, FUP-155, FUP-154 | FRD-10 (built: `CleanDeliveryCreditService`, `EscrowCronFunction.TryCreditCleanDeliveryAsync`); FUP-137 (built: `CreditReleasedAsync`, `CleanDeliveryCreditJournal`, `EscrowCronFunction.RecoverCleanDeliveryCreditsAsync`, `AdminFunction.TryCreditCleanDeliveryAsync`; log lines `CLEAN_DELIVERY_CREDIT_RECOVERY`, `CLEAN_DELIVERY_JOURNAL_FAILED`, not alarmed); FUP-155 (built: a blocked or 1.x queued auto-release leaves no journal entry); FUP-154 (built: the ledger sweep credits a `release#farmer` row it finished, `EscrowCronFunction.CreditLedgerReleasesAsync`) | the risk score of section 14 (credits, capped, floored at 0); `CLEAN_DELIVERY_CREDIT_FAILED` is the dashboard metric `CleanDeliveryCreditFailed` since FRD-16 (escrow-cron) and FUP-155 (admin), still not alarmed | this document only |
| `SELF_TRADE`, `SHARED_DEVICE_TRADE`, `REPEATED_PAIR`; log lines `FRAUD_RELATIONSHIP_SCAN`, `FRAUD_RELATIONSHIP_SCAN_TRUNCATED`, `FRAUD_RELATIONSHIP_CHECK_FAILED`, `FRAUD_RELATIONSHIP_SIGNAL_FAILED`, `FRAUD_RELATIONSHIP_UNCONFIGURED` (not alarmed) | signals (weights in section 15), log lines | FRD-15 | FRD-15 (built: `RelationshipPatternRules`, `RelationshipPatternService`, `OrderCronFunction` action `relationship_patterns`; types, weights and classes in `FraudDetectionService`) | admin Fraud Review (live, raw type, the order linked); the risk score of section 14 (once per order; the two soft types share one cap of `RISK_PATTERN_TYPE_CAP`); the clean-delivery credit check of section 20; metric filters for the log lines are FRD-16's | this document only |
| `FRAUD_SIGNAL_RECORDED` (JSON log line, one per signal row written) | log line | FRD-16 | FRD-16 (built: `FraudDetectionService.SignalRecordedLine`, logged by `RecordFraudSignalAsync`) | the metrics `FraudSignalsRecorded` and `FraudSignalsByType` and the `fraud-signal-volume-spike` alarm (section 23.1) | this document only |
| `outcome_label` transaction-audit row (cases `fraud_signal`, `dispute`, `held_escrow`; outcomes `false_positive`, `fraud_confirmed`, `whitelisted`, `buyer_wins`, `farmer_wins`, `hold_released`, `hold_refunded`); log lines `OUTCOME_LABEL_WRITTEN`, `OUTCOME_LABEL_EXISTS`, `OUTCOME_LABEL_FAILED` (alarmed since 3.24.0, FUP-142) | audit row kind (section 20.1), log lines | FRD-18 | FRD-18 (built: `OutcomeLabelWriter`; `AdminFunction.HandleFraudActionAsync` and `HandleResolveDisputeAsync`, `EscrowService.ReleaseAsync` and `RefundAsync` for a held exit) | `scripts/export_outcome_labels.py` (FRD-20, deferred: its dataset trigger is counted from this export, `specs/decisions/frd-20-ml-risk-scoring.md`; the feature snapshot of a fraud label, FRD-20 P1, is built: `LabelFeatureSnapshotReader`, log line `LABEL_SNAPSHOT_FAILED`); the admin transaction timeline and audit log (en, am, om) | this document only |
| `AI_ADVISORY` row (`aiConcern`, `aiModel`, `aiLabels`), `FRAUD_AI_REVIEW_RUN`, `FRAUD_AI_REVIEW_WRITTEN`, `FRAUD_AI_REVIEW_FAILED`, `FRAUD_AI_REVIEW_OFF`, `FRAUD_AI_REVIEW_UNCONFIGURED`, the reviewer's `FRAUD_AI_REVIEWER` line (none alarmed) | signal row, log lines | FRD-19 | FRD-19 (built, off: `FraudAdvisoryCronFunction`, `FraudAdvisoryService`, `FraudAdvisory`, `server/fraud-ai-reviewer`) | the risk score of section 14 (advisory, capped, never CRITICAL); admin Fraud Review (`aiConcern`, `aiModel`, `aiLabels`, the "AI advice" panel, en, am, om); the FRD-16 signal metrics on the cron's log group; the `fraud-advisory-errors` alarm (Lambda errors) | this document only |
| `RISK_SCORE_UNAVAILABLE`, `RISK_SCORE_TRUNCATED`, `RISK_SCORE_UNKNOWN_RECORD`, `RISK_SETTLEMENT_SKIPPED` (`reason=flag_off`, `score_unavailable` or `user_read_failed`), `RISK_TABLE_UNCONFIGURED`, `RISK_HOLD_ORDER_MISMATCH` | log alarm tokens | FRD-02 (first three); new (others) | FRD-02 (first three, `FraudDetectionService.RiskScoreUnavailableToken`, `RiskScoreTruncatedToken` and `RiskScoreUnknownRecordToken`; called since FRD-04), FRD-03 (built: `RISK_SETTLEMENT_SKIPPED` with `flag_off` and `user_read_failed`, and `RISK_HOLD_ORDER_MISMATCH`), FRD-04 (built: `RISK_SETTLEMENT_SKIPPED` with `score_unavailable`, and `RISK_TABLE_UNCONFIGURED`, `MoneyAlarmLog.RiskTableUnconfigured`, logged flag on or off) | `RISK_SETTLEMENT_SKIPPED`: metric filter and alarm `risk-settlement-skipped` on escrow-cron from the FRD-03 deploy, flag on or off; the others: metric filters and the alarms `risk-score-unavailable`, `risk-score-truncated`, `risk-score-unknown-record`, `risk-hold-order-mismatch` and `risk-table-unconfigured` (FRD-16, built, section 23.1; `RISK_TABLE_UNCONFIGURED` is logged flag on or off since FRD-04, so its alarm counts from FRD-16's deploy rather than from the day `FRAUD_HOLD_ENABLED` is turned on) | this document only |

Contract numbers are the ones taken by FRD-01 and may be renumbered by the lead in merge order. Ordering: FRD-02 first; FRD-03 merges with the flag off; FRD-06 ships on web and in both stores; then the flag is turned on (section 18.7). FUP-61 answers older apps `escrowed` and turns the flag on in dev; staging and prod follow once FRD-06 is in both stores there.

---

## 23. Implementation Map

| Task | Touches |
|------|---------|
| FRD-02 (built) | `IFraudDetectionService.GetUserRiskScoreAsync` and its result type (score, enforcement score, tier, `truncated`), constants and env overrides in `FraudDetectionService`, memoization helper, unit tests (section 14.7). Delivered as `FraudDetectionService.GetUserRiskScoreAsync`, `RiskScoreResult` in `FraudDtos.cs`, `RiskScoreCalculator.cs` (with `RiskScoreSettings`), `RiskScoreMemo.cs`; no infra change, since the read uses the table's own keys and the Lambdas that have `FRAUD_SIGNALS_TABLE` already hold `dynamodb:Query` through `grantReadWriteData` |
| FRD-03 | `held` write in the three sweeps of `EscrowCronFunction`, admin exits in `EscrowFunction` and `EscrowService` (`ReleaseAsync`, `RefundAsync` with the order rules), `TryAcquireSettlementLockAsync` set and admin flag (and the `dispute_resolved` fix), `ActiveEscrowStatuses` and the per-delivery active check in `InitiateAsync`, the order-version fence on the auto-refund hold, the `heldFor: release` refund with the order hops to `dispute_resolved`, the accept refusal on a funded order whose escrow is held, dispute refusal, audit actions, the sweep alarm tokens, `FRAUD_HOLD_ENABLED`; admin status vocabulary; infra (next table) |
| FRD-04 (built) | Risk gate in `SyncFunction` (order `payment_submitted`, crop, trip and order create), `EscrowFunction` (`HandleInitiateAsync`, `HandleOrderCheckoutAsync`), the settlement gate of section 17.2, amount-neutral `AUTH_041` text, `FRAUD_ACCOUNT_HELD`. Delivered as `RiskGatePolicy` (new), `StepUpPolicy.CheckPayment` with the tier and `PaymentNeedsFayda`, the tier pass of `PartySuspensionGate` (`ISettlementRiskGate.ReadsRiskTier`, `SkipScoreUnavailable`), the score in `SettlementGateDecision` and the `fraud_hold` metadata (`EscrowService.HoldForReviewAsync`), `MoneyAlarmLog.RiskTableUnconfigured`; infra: escrow-cron `FRAUD_SIGNALS_TABLE` with `grantReadData`, the `risk-settlement-skipped` alarm text |
| FRD-05 (built) | `HandleFraudActionAsync` side effects, `~whitelist` row, `suspendReason: fraud_confirmed`, dashboard and list filters, transaction-audit rows, admin UI. Delivered as the action validation, the consistent signal-row read (`IsSignalRowAsync`) before the side effect and the conditional stamp after it, `ApplyUserActionAsync` (the suspend path the user route and the reject share), the reserved reason (`ADMIN_017`) and the `unsuspend` cleanup, `WriteWhitelistAsync`, `ReadOpenEscrowsAsync`, `ScanFilter.SignalRowsOnly` on the list and the count, `FraudSignalDto.Resolution` and the `FraudActionResponse` fields, `UserDto.SuspendReason` (server side only), `fraud_confirmed` in `PartySuspensionGate`, `FraudDetectionService.WhitelistDaysFrom`; the Fraud Review page; no infra change but the `risk-settlement-skipped` alarm text |
| FRD-06 | `PaymentStatus` `held` on mobile and web, tolerant status parsers, badge and timeline, "Under review" and `FRAUD_ACCOUNT_HELD` strings in en, am, om, `SyncExecutor` revert hook for `FRAUD_ACCOUNT_HELD` on `payment_submitted` (and its message in the batch result), `AUTH_041` re-auth retry on web repositories |
| FUP-61 (server built) | Old apps on the escrow reads (section 18.7): `ClientAppBuild` and `EscrowStatusCompat` applied in `EscrowFunction`; infra: `fraudHoldEnabled` per environment (dev on) for sync and escrow-cron, `X-App-Build` in the CORS allow-list. Separate mobile change: `X-App-Build` from `ApiConfig.appBuild` in the `ApiClient` base headers (mobile and web), pubspec `+2`; until it ships every client reads the mapped values |
| FRD-07 (built) | Sparse `status` GSI on fraud-signals, grouped Fraud Review with score and tier, held queue, transaction timeline link. Delivered as `StatusCreatedAtIndex` in `infra/lib/stacks/database-stack.ts` and the route `GET /admin/escrows/held`; in `AdminFunction` the list as a Query (`QueryIndexPageAsync`, `TryReadIndexToken`) with the per-user scores (`ScoreSignalUsersAsync`, `FraudSignalUserDto`) and `FraudSignalDto.OrderId`, the held queue (`HandleListHeldEscrowsAsync`), the dashboard counts (`QueryCountAsync`, `HeldEscrows`), `AdminUserDetailResponse.SuspendReason`; the admin Fraud Review tabs, the held queue with Release and Refund, the dashboard card and the user page reason (en, am, om). Tests: `AdminFraudReviewQueueTests`, `FraudReviewQueueDynamoDbTests` (LocalStack), the admin unit tests and `e2e/admin/fraud-review.spec.ts`. Deploy order: infra (the index) before the server. CloudFormation does not wait for the index backfill, so for a few minutes after the deploy the Fraud Review list and the dashboard can answer 500 until the index is ACTIVE (admin only, heals itself). |
| FRD-08 (built) | Signals from existing rejects plus the per-user, per-type write rate limit. Delivered as the types, weights and soft classes in `FraudDetectionService` (`SignalWeight`, `IsSoftSignal`), the hour-start key and conditional put in `RecordFraudSignalAsync`, `SyncFunction.RefuseWithSignalAsync` and `RoleGateSignal`, the per-batch memo in `TryRecordFraudSignalAsync`, the stale-version counter in `ProcessOperationAsync`, `EscrowFunction.TryRecordRoleForbiddenAsync`, `TelebirrWebhookFunction.TryRecordPayerMismatchAsync` and `NormalizePayerPhone`, `RefreshFunction.TryRecordSuspendedTokenUseAsync`, the per-entity count in `RiskScoreCalculator` (`FraudDetectionService.CountsOncePerEntity`, `entityId` in the score Query's projection); infra (next table) |
| FRD-09 (built) | Transaction pattern rules with thresholds in config (section 15.1). Delivered as `TransactionPatternRules` and `TransactionPatternSettings` (new), `TransactionPatternService` (new), the six types with weights and classes in `FraudDetectionService` (`IsPatternSignal`, `CountsOncePerEntity`), `RISK_PATTERN_TYPE_CAP` in `RiskScoreSettings` (`CapOf`) and the calculator's per-type cap, the hooks `SyncFunction.TryRecordPatternSignalsAsync` (payment, committed farmer cancel, trucker drop-out, trip-cancel cascade) and `TryRecordDeliveryPatternSignalsAsync` (delivery dispute, delivery confirm), `pickupCapturedAt` on the pickup write, `EscrowFunction.TryRecordDisputeRateAsync`; no infra change (defaults in code; the reads use existing GSIs the Lambdas already hold) |
| FRD-10 (built) | `CLEAN_DELIVERY` credit rows from the auto-release sweep. Delivered as `CleanDeliveryCreditService` (new: the escrow-row check, the per-party signal Query, the conditional put keyed `{releasedAt}#CLEAN_DELIVERY#{escrowId}`), `EscrowCronFunction.CleanDeliveryCredits` (wired when `FRAUD_SIGNALS_TABLE` is set) and `TryCreditCleanDeliveryAsync` after a successful, non-duplicate auto-release, `PartySuspensionGate.HasTruckerLeg` made internal for it; the calculator already read credit rows (FRD-02), so no scoring change; infra: escrow-cron `dynamodb:PutItem` on the fraud-signals table |
| FRD-11 (built) | Pickup proof (delivery-verification-api 1.24.0, QR Secret Storage). Most of it predates the ticket: the farmer's nonce in the `delivery-qr-secrets` table, the scan or typed code checked on sync, single use per leg, 14-day freshness, `deferred` while the nonce has not synced (offline first), `gpsPickup` and `pickupCapturedAt` on the pickup, the self-pickup's mandatory GPS. Delivered here: the pickup legs (the trucker's `pickedUp`, the self-pickup buyer's `delivered`) fail closed whatever the money (`SyncFunction` QR gate, `AwaitFarmerNonce`; a delivery without an escrow passed with no QR before), and the scan screen's Confirm waits for the fix taken at the scan (`QrScanScreen`, at most 30 seconds). No infra change, no flag (shipped apps already send the farmer's nonce on every pickup). The cargo photo upload stays with FRD-12; a missing pickup fix is still not recorded (SPK-01) |
| FRD-12 (built) | Handoff photos as dispute evidence (delivery-verification-api 1.25.0, sync-protocol 1.39.0). Delivered as `DeliveryPhotoKeys` and `DeliveryPhotoUrls` (new), the presign in `DeliveryFunction` (the taker only: the trucker the pickup, the buyer the drop-off; size and type signed, 200 KiB), the `delivery_photo` attach in `SyncFunction.DeliveryPhoto` (HEAD on the object, first photo kept, no version move; an outsider writes `ROLE_FORBIDDEN`), presigned GETs on `GET /deliveries/{id}` for the three parties and on the admin transaction view, the phone's queued upload (`DeliveryPhotoSyncPreflight`) and the browser's upload at capture, the evidence tile on the delivery detail and the admin delivery card. Infra: uploads bucket CORS, `UPLOADS_BUCKET` and read on `uploads/photos/*` for sync and admin. No new signal type; FRD-14 builds the evidence package on top |
| FRD-13 (built) | The payout delay of section 17.5. Delivered as `PayoutDelayPolicy` and `PayoutDelaySettings` (new), `releaseNotBefore` in `SyncFunction.StampEscrowDeliveryConfirmedAsync` and `EscrowCronFunction.StampIfDeliveredAsync`, the filter in `AutoReleaseAsync`, the deferral in `EscrowService.RetryTruckerLegAsync` and the overdue age in `RetryPendingTruckerLegsAsync`, `EscrowDto.ReleaseNotBefore` and `EscrowSummaryDto.ReleaseNotBefore` (payees and admins), the mobile and web "Payout expected on (date)" on the escrow detail and the farmer's and the trucker's payment list (and since FUP-113 on the order detail: the farmer's receive card and the trucker's pay card, never the buyer's view); no infra change (the defaults live in code; the sync Lambda and escrow-cron already read the users, fraud-signals and escrows tables with their indexes) |
| FRD-14 (built) | Dispute evidence package (escrow-protocol 1.40.0, messaging 1.4.0). Delivered as `GET /admin/disputes/{escrowId}/evidence` in `AdminFunction.DisputeEvidence` (admin group only; the escrow, order, delivery with the FRD-12 photos, the stitched timeline of the transaction view, the handoffs: QR scan or typed code from the transition's audit metadata, who, GPS and the distance to the listing or the trip's destination; with `include=messages` the order's and delivery's threads, each read audited as `admin_dispute_messages_read` before it is answered, `TransactionAuditWriter.EmitRequiredAsync`), the DTOs `AdminDisputeEvidenceResponse` and `AdminHandoffEvidenceDto`; the dispute page's Timeline, Photos and Messages tabs beside the Trip trail with Decide on each (en, am, om). Tests: `AdminFunctionDisputeEvidenceTests`, the admin unit tests, `e2e/admin/dispute-evidence.spec.ts`. Infra: the route, `MESSAGES_TABLE` and Query on `ConversationIdCreatedAtIndex` for the admin Lambda. No new signal type; refused scans and wrong typed codes are not shown (the admin Lambda does not read `delivery-qr-secrets`) |
| FRD-15 (built) | Relationship patterns (section 15.2). Delivered as `RelationshipPatternRules` and `RelationshipPatternSettings` (new), `RelationshipPatternService` (new), the three types with weights and classes in `FraudDetectionService` (`IsRelationshipSignal`, `IsCappedRelationshipType`, `CountsOncePerEntity`) and their shared cap group in `RiskScoreSettings` (`CapKeyOf`, `CapOf`), `IFraudDetectionService.HasSignalAsync` (the existence check), `IOrderRepository.QueryByStatusCreatedSinceAsync` (a key-bounded page of `StatusCreatedAtIndex`), `OrderCronFunction.HandleRelationshipPatternsAsync` and its wiring; infra: order-cron `FRAUD_SIGNALS_TABLE`, `dynamodb:Query` and `dynamodb:PutItem` on the fraud-signals table, the hourly rule `{prefix}-order-cron-relationship-patterns`, reserved concurrency 3 outside dev, the `order-cron-errors` alarm text |
| FRD-17 (built) | Adversarial personas against dev (section 11.6). Delivered as `scripts/e2e_fraud_personas.py` (stdlib; `--self-test`, `--dry-run`, `--recheck` with its hold assertion) and the run report in `specs/reports/`; no server, client or infra change |
| FRD-16 (built) | Signal metrics and the risk alarms (section 23.1). Delivered as the `FRAUD_SIGNAL_RECORDED` line (`FraudDetectionService.SignalRecordedLine`, logged by `RecordFraudSignalAsync` after each row it writes; `MoneyAlarmLog.Safe` made internal for it), and in `infra/lib/stacks/monitoring-stack.ts` the filters on every Lambda that builds a `FraudDetectionService`, the five risk alarms, the composite `fraud-signal-volume-spike` (anomaly band and floor) and a dashboard row; `scripts/fraud_alarms_synthetic.sh`; tests in `FraudDetectionServiceTests` and `infra/test/unit/fraud-alarms.test.ts`. No api-stack change: the filters read the existing log groups |
| FRD-18 (built) | Outcome labels (section 20.1). Delivered as `OutcomeLabelWriter`, `OutcomeLabel` and `OutcomeLabels` (new, `server/src/Helpers`); in `AdminFunction` the fraud decision label (`LabelFraudDecisionAsync`, from `ReadSignalRowAsync`, which replaces `IsSignalRowAsync`), the verdict label (`DisputeLabel`) and its repair on a replay (`RepairDisputeLabelAsync`), and the decision time on the timeline and audit log (`ShownTimestamp`); in `EscrowService` the held exit label (`SettlementProgress.HeldExit`, `LabelHeldExitAsync` in the `finally` of `ReleaseAsync` and `RefundAsync`); `scripts/export_outcome_labels.py` and its tests; the admin timeline strings (`transactions.action_outcome_label`, `transactions.entity_label`, en, am, om), which the audit log's entity badge now reads too (`timelineEntityLabel`). Tests: `OutcomeLabelWriterTests`, `AdminFraudActionTests`, `AdminFunctionTests`, `EscrowServiceFraudHoldTests`, `OutcomeLabelDynamoDbTests` (LocalStack), `scripts/test_export_outcome_labels.py`. No infra change: the admin Lambda reads and writes the transaction-audit table, the escrow Lambda has `dynamodb:PutItem` on it, and the rows use the existing `EntityIndex` |
| ESC-33 (built) | The reputation hooks of section 15.3. Delivered as `ReputationFraudHooks` (new) called from `ReputationService.RecordAsync`, `ReputationService.BuyerPatterns` wired in `ReputationStreamFunction` and `OrderCronFunction`, `TransactionPatternService.CheckBuyerDeclinePatternAsync` and `TransactionPatternRules.BuyerDeclinePattern`, the three types in `FraudDetectionService` (`IsReliabilitySignal`, `IsPatternSignal`, `IsSoftSignal`, `CountsOncePerEntity`) and the cap group `group:reliability` in `RiskScoreSettings`, `IFraudDetectionService.RecordAttributedSignalAsync` with `AttributedSignalOutcome` and the row attribute `sourceUserId`, `SyncFunction.TryRecordGpsAnomalySignalAsync`, `PayoutDelayPolicy.ReadsReputationTier` and `ReputationWait`; infra: the reputation-stream grants and `ORDERS_TABLE`, `REPUTATION_PENALTIES_ENABLED` on escrow-cron; admin: `BUYER_DECLINE_PATTERN` in `SOFT_SIGNAL_TYPES` |
| FUP-203 (built) | The trucker's `GPS_ANOMALY` row from the trucker's own check-ins (Rule 4, "The trucker's row"; section 15.3). Delivered as `TruckerGpsEvidence` (new, `server/src/Helpers`), `SyncFunction.TryRecordTruckerGpsAnomalyAsync` (new partial `SyncFunction.TruckerGpsEvidence.cs`; the buyer's row stays in `TryRecordGpsAnomalySignalAsync`), `ITripLocationRepository.ListBetweenAsync` with `TripLocationWindow`, and `FraudDetectionService.GpsConsistency` (Rule 4 as a static, which `CheckGpsConsistency` calls). No infra change: the sync Lambda already holds `dynamodb:Query` on the trip-locations table and reads the orders table; no new flag (`reputationPenalties`) |
| FUP-111 (built) | The REST read refusals no app sends as `ROLE_FORBIDDEN` sources (section 15, "REST read refusals"). Delivered as `ReadRefusalSignal` (new, `server/src/Helpers`) and its calls in `CropFunction` and `TripFunction` (a party filter naming another farmer or trucker), `OrderFunction` and `DeliveryFunction` (a party filter naming another user; `GET /deliveries/{id}` by a non-party), `MessageFunction` (`GET /messages/{id}` by a caller who neither sent nor received it) and `MatchFunction` (`GET /match` by another role), each building its `FraudDetectionService` when `FRAUD_SIGNALS_TABLE` is set. Tests: `ReadRefusalSignalTests`. Infra: next table; the six log groups in the FRD-16 filters. No new type, weight or admin string |
| FUP-610 (built) | The photo upload refusals no app sends as `ROLE_FORBIDDEN` sources (section 15, "REST read refusals"): `ReadRefusalSignal.RecordAsync` in `CropFunction.HandleRequestPhotoUploadsAsync` (another farmer's listing) and `DeliveryFunction.HandleUploadPhotoAsync` (a non-party). Closed with a reason: the crop photo role refusal, a party asking for another party's delivery photo, `GET /intents` by another role. Tests: `ReadRefusalSignalTests`. No infra change: `crops` and `deliveries` have the FUP-111 grant and filters |
| FUP-607 (built) | The farmer side of `TRANSPORT_CANCEL_REPEAT` (section 5, section 15). Delivered as `TransactionPatternService.FarmerTransportCancelsAfterContactAsync` (one read of `FarmerIdCreatedAtIndex`, the buyer side's conditions) and `SyncFunction.RecordFarmerTransportCancelRepeatAsync`, after the buyer's transport-failure cancel with contact open. Tests: `SyncFunctionTransportCancelTests` (`FUP607`). No new type, weight, grant (sync already queries the farmer index for FRD-09) or admin string |
| FRD-19 (built, off) | The AI advisory reviewer (section 21.1). Delivered as `FraudAdvisoryCronFunction`, `FraudAdvisoryService` (with `IAdvisoryReviewer` and `LambdaAdvisoryReviewer`), `FraudAdvisory` and `FraudAdvisorySettings` (new), `AdvisoryReviewRequest` and `AdvisoryReviewReply` (`AppJsonContext`), `FraudSignalDto.AiConcern` and `AiModel`, the `AWSSDK.Lambda` package; the reviewer Lambda `server/fraud-ai-reviewer` (Node.js 24); the admin "AI advice" panel and score breakdown (en, am, om); infra: the two Lambdas, the hourly rule, the grants of the next table, `aiReviewEnabled` and `aiReviewModelId` per environment (`aiReviewBedrockRegion` removed on 2026-12-03), the `anthropic/api-key` secret, the `fraud-advisory-errors` alarm and the FRD-16 filters on the cron's log group; the decision record `specs/decisions/frd-19-ai-advisory-reviewer.md` |

Infrastructure needed (`infra/lib/stacks/api-stack.ts`):

| Lambda | Today | Needed |
|--------|-------|--------|
| `EscrowCronFunction` | `USERS_TABLE` read; `TRANSACTION_AUDIT_TABLE` write and `FRAUD_HOLD_ENABLED` (FRD-03); `FRAUD_SIGNALS_TABLE` with read (FRD-04 gate, built) and `dynamodb:PutItem` only (FRD-10 credits, built) | no change |
| `EscrowFunction` | `FRAUD_SIGNALS_TABLE` read and write | `TRANSACTION_AUDIT_TABLE` with write (FRD-03 admin exits) |
| `SyncFunction`, `AdminFunction` | `FRAUD_SIGNALS_TABLE` read and write, `TRANSACTION_AUDIT_TABLE` | no change for FRD-02 to FRD-05; FRD-07 (built) Queries the new index through the existing read grant |
| `RefreshFunction` | `USERS_TABLE` read, `RATE_LIMITS_TABLE` | `FRAUD_SIGNALS_TABLE` with `dynamodb:PutItem` only (FRD-08, built) |
| `CropFunction`, `TripFunction`, `OrderFunction`, `DeliveryFunction`, `MessageFunction`, `MatchFunction` | their own tables, read | `FRAUD_SIGNALS_TABLE` with `dynamodb:PutItem` only (FUP-111, built) |
| `TelebirrWebhookFunction` (only with `enableTelebirrLive`) | escrows, escrow audit, idempotency, users, orders, crops, transaction audit | `FRAUD_SIGNALS_TABLE` with `dynamodb:PutItem` only (FRD-08, built) |
| `OrderCronFunction` | orders (with indexes), users read, escrows, escrow audit, crops, trips, deliveries, transaction audit, the idempotency inbox index | `FRAUD_SIGNALS_TABLE` with `dynamodb:Query` and `dynamodb:PutItem` on the table only, a third hourly rule (FRD-15, built) |
| `FraudAdvisoryCronFunction` (FRD-19) | new | `FRAUD_SIGNALS_TABLE` with `dynamodb:Query`, `GetItem` and `PutItem` on the table and `Query` on `StatusCreatedAtIndex`, `USERS_TABLE` with `GetItem`, `TRANSACTION_AUDIT_TABLE` with `Query` on the table and `EntityIndex`, `lambda:InvokeFunction` on the reviewer, `FRAUD_AI_REVIEW_ENABLED`, `FRAUD_AI_REVIEWER_FUNCTION`, an hourly rule (built) |
| `fraud-ai-reviewer` (FRD-19, Node.js 24) | new | read on the API key only (`ssm:GetParameter` on `/wereda-connect-<env>/anthropic/api-key`, `secretsmanager:GetSecretValue` in prod), `AI_REVIEW_ENABLED`, `AI_REVIEW_MODEL_ID`, `ANTHROPIC_API_KEY_ARN` (built; Bedrock grants removed 2026-12-03) |
| `ReputationStreamFunction` (ESC-28) | `FRAUD_SIGNALS_TABLE` with `dynamodb:Query` (the earn-back check) | `dynamodb:PutItem` on the fraud-signals table, `ORDERS_TABLE` and `dynamodb:Query` on the orders `BuyerIdCreatedAtIndex` only (ESC-33, built) |
| fraud-signals table | keys and TTL | `StatusCreatedAtIndex` (FRD-07, built) |

Notes for FRD-04, from the FRD-02 review (all handled by FRD-04):

- `EscrowCronFunction` had no `FRAUD_SIGNALS_TABLE` environment variable, no grant on the table and no `FraudDetectionService`. FRD-04 adds all three (the service built only when the variable is set, with a rate-limit repository that names no table because the cron never runs the velocity checks) and a `RiskScoreMemo` per sweep run.
- `EscrowFunction` builds its fraud service only when `RATE_LIMITS_TABLE` is set (`_fraudService` is nullable). FRD-04 decided: no service, no tier, LOW (section 17).
- A `Source = Unavailable` result carries `Tier = Low` (section 14.4). Every caller checks `Source` first; FRD-04 owns the sweep test that an unscored party skips the escrow (`server/tests/Functions/EscrowCronRiskGateTests.cs`).

Ties to EPIC ESC: ESC-33 (built, section 15.3) writes `NO_SHOW` and `DELIVERY_OVERDUE` signals once ESC-34 and ESC-36 produce the events, and re-attributes `GPS_ANOMALY`; the client condition for turning the hold flag on is met by FUP-61's server mapping rather than a minimum app version gate (section 18.7), and ESC-25 can reuse its `X-App-Build` header; design cases H1 and H4 of the three-party escrow design (a party suspended mid-order, a buyer suspended after funding) resolve to this `held` status. The account deletion contract (`specs/contracts/account-deletion.md`, ACC-01, not built yet) refuses deletion while the user is a party to a `held` escrow, because any status it does not list blocks, and refuses self-deletion of a suspended user; its open point on ban evasion stays with EPIC FRD, since a CRITICAL user who is not suspended and has no open escrow can still delete the account.

### 23.1 Monitoring (FRD-16, built)

The signal metrics and the risk alarms are the FRD-16 block of `infra/lib/stacks/monitoring-stack.ts`, tested in `infra/test/unit/fraud-alarms.test.ts` and proven against a deployed stack by `scripts/fraud_alarms_synthetic.sh`. Every alarm notifies the existing `wereda-connect-<env>-alarms` topic. Runbook: `.ai/deployment.md`, Monitoring; each alarm description is its own short runbook.

**The signal line.** `RecordFraudSignalAsync` logs one line through `AlarmLog` (stdout) after each row it writes:

```
{"event":"FRAUD_SIGNAL_RECORDED","signalType":"<type>","entityType":"<kind>"}
```

Server values only (`FraudDetectionService.SignalRecordedLine`; both fields keep `[A-Za-z0-9-_.:]` and are cut at 64 characters, so the line is always valid JSON and the type, a metric dimension, cannot carry free text). No user id, entity id or description. A refusal the hourly write limit absorbs (section 14.3), a failed write and a Lambda without the table log nothing, so the metrics count the rows Fraud Review shows: one per user, type and hour. Credit and whitelist rows (section 20) never go through `RecordFraudSignalAsync` and are not counted. The token carries `_`, which the server turns into `-` in client text, so a client cannot spell it in these log groups (`MoneyAlarmLog`, spoofing).

**Log groups.** Every Lambda whose handler builds a `FraudDetectionService`, the one writer of signal rows and reader of risk scores: sync, escrow, escrow-cron, order-cron (FRD-15's relationship scan), auth-refresh, admin, fraud-advisory (FRD-19, whose advisory rows log the signal line), the six read Lambdas of FUP-111 (crops, trips, orders, deliveries, messages, match; they read no score, so their risk score filters stay at zero), and the Telebirr webhook with the live gateway. The infra test derives that list from `server/src/Functions` and `api-stack.ts`, so a new Lambda that writes signals or reads scores fails the test until its log group is added. A log group without the lines publishes nothing new.

**Metrics** (namespace `WeredaConnect/<env>`):

| Metric | Filter | Dimension | Default | Feeds |
|--------|--------|-----------|---------|-------|
| `FraudSignalsRecorded` | the term `"FRAUD_SIGNAL_RECORDED"`, every log group above | none | 0 | the spike alarm, the dashboard |
| `FraudSignalsByType` | JSON `{ $.event = "FRAUD_SIGNAL_RECORDED" }`, every log group above | `SignalType` from `$.signalType` | none (CloudWatch allows no default with dimensions) | the dashboard, by `SEARCH`, so new types appear by themselves |
| `RiskScoreUnavailable`, `RiskScoreTruncated`, `RiskScoreUnknownRecord` | the token as a term, every log group above | none | none | one alarm each |
| `RiskHoldOrderMismatch` | the token, escrow | none | none | alarm |
| `RiskTableUnconfigured` | the token, escrow-cron | none | none | alarm |
| `CleanDeliveryCreditFailed` | the token, escrow-cron and (FUP-155) admin, the two Lambdas that write credits | none | none | the dashboard only (FRD-10: not alarmed by design, a lost credit only leaves a score higher; FUP-155 kept that for the admin's line, which no journal retries) |
| `LabelSnapshotFailed` (FUP-158) | the term `"LABEL_SNAPSHOT_FAILED"`, admin (the only Lambda that takes a snapshot, section 20.1) | none | none | alarm |
| `ReputationFraudHookFailed` (FUP-201) | the term `"REPUTATION_FRAUD_HOOK_FAILED"`, reputation-stream and order-cron (the Lambdas that record reputation events, section 15.3) | none | none | alarm |
| `FraudAttributedSkipped<Reason>` (FUP-201), one per reason: `AlreadyRecorded`, `TargetUnread`, `SourceCapped`, `TargetCapped`, `HourLimited` | the terms `"FRAUD_ATTRIBUTED_SIGNAL_SKIPPED" "reason=<Reason>"`, sync (the only caller of the attribution guard, section 14.3) | none | none | the dashboard graph "Attributed Signals Skipped by Reason (hourly)"; not alarmed. A rising `SourceCapped` or `TargetCapped` is one buyer, or a ring, hammering one trucker |

Why a dimension rather than one metric per type: CloudWatch bills each dimension value as its own custom metric, so the cost is the same, but a metric filter takes a dimension only from a JSON or space-delimited pattern, and then one filter per log group covers every type, including the ones FRD-15 and ESC-33 add, with no infra change. One metric per type would need a filter per type and log group (about 150) and an infra change for every new type. The total is its own plain-term filter rather than a sum of the types: an alarm cannot read a `SEARCH` expression, the anomaly model needs the default of 0 for its quiet baseline, and a term matches the line whether or not the Lambda runtime put its prefix (time, request id, level, tab separated) in front of it. The JSON filter assumes CloudWatch reads the JSON behind that prefix. That is unproven: the existing audit-line filters (`AuthLoginFailed`, `EscrowDispute`) make the same assumption, and the CloudWatch docs describe JSON patterns on bare JSON events. The synthetic script's check mode tests it on the deployed filter (`test-metric-filter` with the prefixed line); if it fails, `FraudSignalsByType` stays empty and the fix is to write this one line to raw stdout, bypassing the runtime prefix. The spike alarm does not depend on it. The rare risk metrics have no default, so they are published, and billed, only in the hours a line appears; their alarms treat missing data as not breaching, so they behave as with a default.

**Alarms:**

| Alarm | Shape | Fires when |
|-------|-------|------------|
| `fraud-signal-volume-spike` (composite; the only one of the three that notifies) | `ALARM(fraud-signal-volume-anomaly) AND ALARM(fraud-signal-volume-floor)` | the rows written in one 15 minute period are above the learned band and at least 10 |
| `fraud-signal-volume-anomaly` (no actions) | `ANOMALY_DETECTION_BAND` of `FraudSignalsRecorded` (Sum, 15 minutes) with 3 standard deviations, `GreaterThanUpperThreshold`, 1 period, missing data not breaching | above the band |
| `fraud-signal-volume-floor` (no actions) | `FraudSignalsRecorded` (Sum, 15 minutes) at least 10, 1 period, missing data not breaching | 10 rows or more |
| `risk-score-unavailable`, `risk-score-truncated`, `risk-score-unknown-record`, `risk-hold-order-mismatch`, `risk-table-unconfigured` | the money alarm shape: any line in a 15 minute period, 5 periods, 1 datapoint to alarm, missing data not breaching | sections 14.4, 14.3, 20 and 18.3; an hourly producer keeps it in ALARM, it clears 75 to 90 minutes after the last line |
| `outcome-label-failed` (FUP-142, 3.24.0) | the money alarm shape on `OutcomeLabelFailed`: the term `"OUTCOME_LABEL_FAILED"` in the admin, escrow and escrow-cron log groups, no default | an outcome label row was not written (section 20.1); the decision stands, only its label is missing from the export |
| `label-snapshot-failed` (FUP-158, 3.33.0) | the money alarm shape on `LabelSnapshotFailed` (admin), no default | a Fraud Review label was written without its feature snapshot (section 20.1): a snapshot read failed (`userId=<id> error=<type>`) or the row with it was refused and written again without it (`caseId=<id> stage=write`); the decision and its label stand, only that FRD-20 training example lacks its features, and nothing backfills it |
| `reputation-fraud-hook-failed` (FUP-201, 3.33.0) | the reputation alarm shape on `ReputationFraudHookFailed`: Sum over 5 minutes at least 1, 1 period, missing data not breaching | a recorded reputation event's signal hook failed (section 15.3); the event stands and the signal is lost for good |

The attributed skips are one metric per reason rather than one metric with a reason dimension: a dimension needs a JSON or space-delimited pattern, and the line is plain text behind the runtime prefix, which only a term is known to match (FUP-54). The five reasons are the `AttributedSignalOutcome` values the guard logs; the infra test reads them from `FraudDetectionService` so a new reason fails it until its filter is added.

The floor is what makes the band usable at low volume: on dev, and in prod at night, the model learns from almost only zeros, and a band around zero would page on two or three honest signals. Ten rows in 15 minutes are ten distinct user and type pairs, above any honest rate today; raise it with the volume. The composite costs more than one alarm but keeps both conditions visible on the dashboard. The alarm creates the anomaly model (no `AWS::CloudWatch::AnomalyDetector` resource) and the model trains on the metric's history: until it is trained the anomaly child stays `INSUFFICIENT_DATA` and the spike cannot fire, so the synthetic `--fire` run belongs a day or more after the first deploy. A run of `scripts/e2e_fraud_personas.py` on dev writes enough rows to fire it too. The alarm says a spike happened, not why: the per-type graph tells a release bug (one type, many users) from a ring.

**Cost per environment and month** (us-east-1 list prices; eu-north-1 and me-south-1 are the same or slightly higher): $1.70 fixed, that is `FraudSignalsRecorded` $0.30, the five risk alarms $0.50, the anomaly alarm $0.30 (billed as three alarm metrics), the floor $0.10 and the composite $0.50. Usage-based: each `FraudSignalsByType` type costs $0.30 for a month in which it is written every hour, prorated by the hours it is written, so cents on dev and staging and $6.30 at most for the 21 types of today; the risk metrics only in hours with a line, normally nothing. Filters are free, the line adds about 90 bytes of log ingestion per signal row, and the widgets sit on the existing dashboard. FUP-158 and FUP-201 add $0.20 fixed (two alarms, one metric each); their metrics and the five attributed-skip metrics have no default and are billed only in the hours a line appears (at most $0.30 each for a month with a line every hour; nothing while `reputationPenalties` is off, which keeps the hooks and the guard idle). FUP-155's admin filter publishes into the existing `CleanDeliveryCreditFailed` metric (no dimension), so it costs nothing more. The monitoring stack is synthesized only where `monitoringEnabled` is on (staging and prod; dev skips it), so these cost nothing in dev.

**Synthetic test** (needs AWS credentials; the permissions are in the script header):

```bash
scripts/fraud_alarms_synthetic.sh --env dev                       # read-only check
scripts/fraud_alarms_synthetic.sh --env dev --fire --wait-clear   # fire every alarm once
```

The check reads every deployed filter and tests it with `aws logs test-metric-filter` against the server's exact line, bare and behind the runtime prefix, and against neighbouring lines and defanged client text; it checks the per-type dimension, the composite's wiring (it notifies, its children do not) and prints the alarm and model states. `--fire` writes 30 synthetic signal lines (`signalType` `SYNTHETIC_FRD16`; `--spike` changes the count where the learned band is higher) into a throwaway stream of the sync log group, and one line per risk alarm into its log group, including `RISK_SETTLEMENT_SKIPPED` (FRD-03's alarm, which no script fired before). It waits until every alarm's history shows ALARM (up to 30 minutes), checks that `FraudSignalsByType` counted the 30 lines under their own type, deletes the streams and, with `--wait-clear`, waits until every alarm is OK again (the spike in 15 to 30 minutes, the risk alarms in 75 to 90). No fraud-signals row is written and no money moves; subscribers get one ALARM and one OK per alarm. The spike stays in the model's history; the script prints the `put-anomaly-detector` command that leaves its window out.

---

## Changelog

| Version | Date | Change |
|---------|------|--------|
| 3.57.0 | 2026-12-08 | FUP-610 (section 15, "REST read refusals", the `ROLE_FORBIDDEN` row, sections 22 and 23): the 403s outside FUP-111's list, audited the same way. Sources, through `ReadRefusalSignal`: `POST /crops/{id}/photos` by a farmer for another farmer's listing (the listing as the entity) and `POST /deliveries/{id}/photos` by a caller who is no party to the delivery (the delivery). Not sources, with the honest path or the rule they follow: the crop photo role refusal (a create queued before an admin role change, builds before FUP-608), a party asking for another party's delivery photo (the attach rule of FRD-12), `GET /intents` by another role (the buyer screens' read after a role change, and a 401 retried with the refreshed token). No new type, weight or grant; contracts crop-listing-api 1.20.0, delivery-verification-api 2.30.0, push-alerts-api 1.7.0. FUP-607 (section 5, the `TRANSPORT_CANCEL_REPEAT` rows of sections 15 and 22): the farmer side, the same review-only row on the farmer from the third of the farmer's orders created in 30 days that their buyers cancelled after a transport failure while contact was open, counted from `FarmerIdCreatedAtIndex` plus the same batch; section 14.3 and the Attribution text list it as a row written on a user other than the caller, with why it needs no attribution guard. FUP-448 (Rule 4): the LocalStack test of the trucker's row judged without `gpsPickup`. No wire change |
| 3.56.0 | 2026-12-04 | FUP-609 (section 15, "REST read refusals", the `GET /orders/{id}` entry of "Not sources"): decision recorded. The order push now names its recipient (`notifications-api.md` 1.11.0) and the app drops a push for another account, so the shared-phone read of `GET /orders/{id}` ends with that build. `GET /orders/{id}` by a non-party stays not a `ROLE_FORBIDDEN` source, deferred until the build is out in both stores and the older builds are gone, and until the web route `/orders/{orderId}` (an honest path for a link or the history of another account) can be told apart; follow-up TASK FUP-686. No code, weight or signal change |
| 3.55.1 | 2026-12-04 | Docs only (FUP-525): section 17.5 Display, the FRD-13 matrix row and the FRD-13 deliverables row name the places the payout date shows: the escrow detail, the farmer's and the trucker's payment list and, since FUP-113, the order detail (the farmer's receive card and the trucker's pay card; never the buyer). No behaviour change (escrow-protocol 2.38.0 notes the same in its 1.33.0 Reads). |
| 3.55.0 | 2026-12-03 | FRD-19 (section 21.1, the grants table, the deliverables row; decision record amendment of 2026-12-03): the AI reviewer calls the Claude API directly instead of Amazon Bedrock, which the owner cannot use. `server/fraud-ai-reviewer` sends one `client.messages.create` request with the official SDK (`@anthropic-ai/sdk`, no SDK retry, 25 second timeout); the body loses the Bedrock `anthropic_version` field and keeps the prompt, schema, effort and caching. The API key is read once per container from `/wereda-connect-<env>/anthropic/api-key` (SSM SecureString seeded as `PLACEHOLDER` in dev and staging, Secrets Manager in prod, created whatever `aiReviewEnabled` says); a placeholder or any value not starting `sk-ant-` throws `api_key_unconfigured`, a 401 drops the cached key. Infra: the Bedrock grants, `BEDROCK_MODEL_ID`, `BEDROCK_REGION` and `aiReviewBedrockRegion` are gone; `AI_REVIEW_MODEL_ID` and `ANTHROPIC_API_KEY_ARN` replace them; dev `claude-haiku-5-5`, staging and prod `claude-opus-5-5` (off); synth fails on a model id that is not `claude-...`; the deploy role may seed the new parameter; `deploy-server.yml` installs the reviewer's dependencies before the credentials and the synth fails without them. The reviewer tests run in CI (`fraud-ai-reviewer-tests.yml`, closing FUP-145's CI item) and Dependabot covers the folder. Data: the timeline is now processed by Anthropic (`inference_geo` global), no longer in EU Regions. No contract changes. |
| 3.54.0 | 2026-11-30 | FUP-611 (section 15.1, "The drop-off side is bounded by the trucker's own point"): a drop-off check-in stored with `mocked: true` (FUP-289) no longer bounds `IMPOSSIBLE_DELIVERY_TIME`. `TruckerGpsEvidence.DropoffCheckInPoint` skips it, so the bound falls back to the trip's destination point, and a trip without one is not judged. Before, a location-faking app could set a fix next to the farm and clear the row. The same trade still writes `GPS_MOCKED` on the trucker (section 15). Tests: `TruckerGpsEvidenceTests.DropoffCheckInPoint_*` (mocked and not mocked), `SyncFunctionDeliveryPatternTests.FUP611_*`. FUP-602 (section 15, the weight of `HANDOFF_FIELD_DROPPED`; `.ai/deployment.md`): the `fraud-signal-volume-spike` alarm description names `HANDOFF_FIELD_DROPPED` among the types a client bug in a release writes (text only, pinned in `infra/test/unit/fraud-alarms.test.ts`). No contract changes. |
| 3.53.0 | 2026-11-30 | FUP-200 (catalogue of section 15, section 15.3 "Repeat restriction", its rules and tests, section 22; `reputation-api.md` 1.14.0, `reputation-architecture.md` 1.14.0): `REPUTATION_REPEAT_RESTRICTION` (R18) is built behind `reputationPenalties` (off everywhere). When a recorded event starts a `points` restriction and an earlier `points` restriction of the party began within `repeatWindowDays` (365), whatever became of it, the hook writes one row on the party: weight 0 in the table (the score does not move; the default weight of an unknown type does not apply), hard (no whitelist), the new restriction as the entity (`entityType: reputation_restriction`), checked with `HasSignalAsync` first so a hook run again writes none; read from the events the record already holds. Fraud Review shows it like any pending signal, with no timeline link (decided with ESC-32: approve closes it, reject suspends). A failed write logs `hook=repeat_restriction`, which the existing `reputation-fraud-hook-failed` alarm counts. No new grant: the reputation-stream and order-cron Lambdas already Query and put on the fraud-signals table |
| 3.52.0 | 2026-11-30 | FUP-111 (section 15: the `ROLE_FORBIDDEN` row and the new "REST read refusals" paragraph; FRD-08's decision 9 per code; the section 22 row; sections 23 and 23.1): the REST read refusals no app sends are `ROLE_FORBIDDEN` sources, on the caller, best effort, never for an admin. A party filter naming another user on `GET /crops` (farmer), `GET /trips` (trucker), `GET /orders` and `GET /deliveries` (the named id as the entity, `unreadable-id` when it is longer than 64 characters or not id-shaped), `GET /deliveries/{id}` by a non-party (the delivery), `GET /messages/{id}` by a caller who neither sent nor received the message (the message), `GET /match` by another role with a role claim (no entity). Not sources, with the honest path for each: the crop and trip role refusals (the app keeps its old role after an admin `change_role`), `GET /crops/{id}` and `GET /trips/{id}` of another owner's row (old threads and the old role's screens after a role change), `GET /orders/{id}` (a previous account's push on a shared phone, the web order route), the FUP-124 read rule. No new type: weight, per-entity count and cap are `ROLE_FORBIDDEN`'s. Infra: `FRAUD_SIGNALS_TABLE` and `dynamodb:PutItem` for the six read Lambdas (no new API stack resource), 30 metric filters in the monitoring stack. Contracts: crop-listing-api 1.19.1, trip-listing-api 2.11.1, order-lifecycle 2.28.1, delivery-verification-api 2.22.1, messaging 1.6.1, match-api 1.6.1 |
| 3.51.0 | 2026-11-30 | FUP-68 (the fraud part): new soft signal `CONTACT_IN_TEXT_REFUSED` (weight 5, once per entity, capped at `RISK_REJECT_TYPE_CAP`) on the sender of a /sync operation refused for a phone number in text (`CROP_CONTACT_IN_TEXT`, `TRIP_CONTACT_IN_TEXT`, `ORDER_CONTACT_IN_TEXT`, `AUTH_027`); catalogue row in section 15, section 22 row, Fraud Review offers the whitelist (soft). FUP-48: new review-only signal `TRANSPORT_CANCEL_REPEAT` (weight 0, hard) on a buyer from the third order in 30 days cancelled after a transport failure while contact was open, counted from the orders index (not the hour-folded signal rows, whatever their review) plus the same batch, naming the count and the orders, so the repetition stays in Fraud Review after an approve; the farmer side is follow-up FUP-607. Section 14.2: the capped reject types name the new one. sync-protocol 1.76.0 lists both signals. Checked against Rule 7 (3.44.0): a chat message with a number is stored, never refused, so it writes `CHAT_CONTACT_BEFORE_DELIVERY` and never the new signal. No wire change. |
| 3.50.0 | 2026-11-30 | FUP-154 (section 20 "Origin", the new "Ledger sweep" paragraph and "Live mode"; the section 22 row): a ledger release whose `release#farmer` row the ledger sweep finishes is credited by that sweep run (`EscrowCronFunction.CreditLedgerReleasesAsync` through `CreditReleasedAsync`; a failed credit or one with no time left goes into the journal; log line `CLEAN_DELIVERY_LEDGER_CREDITS`). Before, the hourly recovery cleared the entry of an escrow it still found unreleased, so a payout the sweep made later earned no credit. The admin close of a ledger auto-release row is now tested through `AdminFunction` against LocalStack. Decided, not built: a stale settlement the ESC-05 recovery parks still earns no credit (the loss is written down under "Origin"). No wire change. |
| 3.49.0 | 2026-11-30 | FUP-289 (section 15 `GPS_MOCKED`, section 20 "Clean"; `delivery-verification-api.md` 2.22.0, `sync-protocol.md` 1.75.0): `handoff_check_in` takes `mocked`; a stored mocked check-in of any kind writes `GPS_MOCKED` on its sender (trucker, self-pickup buyer or farmer) with the order as the entity, through the live-trip writer, counted once per order and under the same hourly write limit. Being on the order, it blocks that trade's clean-delivery credit. The check-in is stored unmeasured, so a farmer no-show resting on a mocked arrival goes to the admin queue instead of costing the farmer the `NO_SHOW` points (its fraud signal was already bounded by the attribution guard, FUP-204), and a mocked drop-off check-in never lets T9 confirm |
| 3.48.0 | 2026-11-30 | FUP-510 and FUP-335 (`sync-protocol.md` 1.74.0, `delivery-verification-api.md` 2.21.0). New soft signal `HANDOFF_FIELD_DROPPED` (5): a `delivery` operation that carried a handoff field its status does not write (FUP-246 drops it) writes one row on its sender, the delivery as the entity, hour-limited like every signal; counted once per delivery and capped at `RISK_REJECT_TYPE_CAP` (50, MEDIUM) like `ROLE_FORBIDDEN` and `IMMUTABLE_FIELD_CHANGE`; the drop's log line and metric unchanged. Admin Fraud Review offers the whitelist on it. A `d.`-tagged drop-off scan that differs from the trucker's stored code waits 6 hours (`DropoffRenewalWaitHours`) instead of 14 days, then is `DELIVERY_NONCE_MISMATCH` with `QR_HANDOFF_FAILURE` like the immediate mismatch; the 14-day wait while no trucker's code is stored is unchanged. Sections 14.2, 15 (catalogue rows, two weight notes) and 22 updated. Live on deploy, no flag |
| 3.47.0 | 2026-11-27 | FUP-79 (section 6.5, section 18.6; escrow-protocol 2.33.0, client only): the order list follows `nextToken` on its held read up to 4 pages of 50, mobile re-reads by id each cached held escrow the pages did not list (a hold an admin ended no longer reads "Under review" offline), and the delivery detail dispute stays as it is (a hold happens only after the dispute window) |
| 3.46.0 | 2026-11-27 | FUP-108 (`escrow-protocol.md` 2.32.0): section 18.7 records the FUP-61 leftovers as built: the dispute refusals name no status for `held` and `dispute_resolved`, the account deletion escrow blockers carry the mapped value to an old app, and an old app's history filter `escrowed` also lists held rows |
| 3.45.0 | 2026-11-27 | FUP-202: `GET /admin/fraud-signals` returns `sourceUserId` on a row written onto another user (section 14.3, the trucker's `GPS_ANOMALY` row: the buyer whose confirm caused it), admin only; Fraud Review shows it with a link to the user ("Caused by", en, am, om). No row, score or party-facing change. Section 19. |
| 3.44.0 | 2026-11-19 | Persona simulation 2026-11-19, the findings first set aside as product decisions (new Rule 7, Rule 4 "A pickup scan without a fix", three catalogue rows of section 15, the tests of 11.1; `escrow-protocol.md` 2.28.0, `rating-api.md` 1.7.0, `delivery-verification-api.md` 2.18.0, `messaging.md`, `order-lifecycle.md` 2.25.0). Three weight 0 soft flags that refuse nothing: `PICKUP_NO_FIX` (BUG-5), `ORDER_ROUTE_MISMATCH` (BUG-7), `CHAT_CONTACT_BEFORE_DELIVERY` (BUG-14). The handoff evidence stamped on a new dispute for admins, with `confirmedByDisputer` (BUG-6). One narrow refusal: a buyer's `not_delivered` dispute of goods still on the road before the delivery deadline (BUG-8). A rating between linked accounts stays out of the ratee's aggregate (BUG-3). FUP-448 decided: a pickup scan without a fix is judged against the listing's point for the trucker's `GPS_ANOMALY` row. |
| 3.43.0 | 2026-11-19 | Persona simulation 2026-11-19, BUG-2 and BUG-4 (Rule 1 "The duplicate lot", new Rule 6, the catalogue rows of section 15, the code table of 9.1, the tests of 11.1, the spammer persona of 11.6; `crop-listing-api.md` 1.16.0, `trip-listing-api.md` 2.10.0). Rule 1 also refuses a lot the farmer already lists: an active listing (`available` or `reserved`) of the same crop type, quantity and place (the woreda, and within 1 km when both carry a point), at any price and age, read by the farmer index's keys and one strongly consistent BatchGetItem; another quantity, woreda or field, a sold or deleted listing and the listing's own replay pass. New Rule 6: a trip create on the route, Ethiopia departure day and vehicle of one of the trucker's `open` or `matched` trips is refused with `FRAUD_DUPLICATE_LISTING` (a code every shipped client treats as permanent and explains), after the hit was confirmed on the trip row read strongly consistent; any other trip of the same day is written and recorded as `TRIP_SAME_DAY` (weight 0, for review only); a failed read never blocks the trip. The two new refusals never score: honest users meet them, so they are recorded as `DUPLICATE_LOT` and `DUPLICATE_TRIP` (weight 0, soft) while the price band keeps `FRAUD_DUPLICATE_LISTING` (20). The honest cases refused by design are listed under each rule. Clients (`sync-protocol.md` 1.69.0): a refused duplicate trip create removes the local trip and has its own sentence on mobile and web. Investigated in the same run, no rule change: a second account on the farmer's install that buys from the farmer gets `SHARED_DEVICE_TRADE` from the hourly scan of section 15.2 once the order is funded (the simulation ended before the next run); and about 20 refused probes inside one UTC hour write one row per type (section 14.3), which is HIGH at most, so creates stay allowed (section 17) |
| 3.42.0 | 2026-11-17 | FUP-499 (section 20 "Crash recovery"): with more than 50 journal entries the recovery window turns each hour (it starts at hours since the epoch times 50, modulo the count, and wraps), so every entry is read within ceil(count / 50) runs. Before, it always read the first 50 in id order, and escrows the gateway refused every hour (their entry comes back each run) could keep a crashed credit that sorts after them out of it for a whole outage. With 50 or fewer nothing changes |
| 3.41.0 | 2026-11-13 | FUP-155 (section 20 "Failure", "Crash recovery", "Live mode" and "Cost"; the section 22 row; the metrics table of 23.1): the auto-release clears its journal entry at once when the payout gate blocked the release (`ESCROW_029`) and when a 1.x escrow waits in the manual payout queue (`202 ESCROW_034`, the close credits it), so a blocked escrow no longer costs a journal add, read and remove every hour, and more than 50 of them can no longer keep a crashed entry out of the recovery's 50 id window. A ledger escrow answered `ESCROW_034` keeps its entry (a row the ledger sweep finishes is credited only by the recovery). `CLEAN_DELIVERY_CREDIT_FAILED` in the admin log group joins the dashboard metric `CleanDeliveryCreditFailed` (a second filter, no new metric or alarm; still not alarmed by design). The admin's credit after a manual payout close stays without a journal, a written decision: a lost credit only leaves a score higher, a journal would need `UpdateItem` on the escrow idempotency table for the admin role, and the replay of the same leg and reference heals it. No API or contract change |
| 3.40.0 | 2026-11-13 | FUP-148 (section 19, `escrow-protocol.md` 2.26.0): the fraud signal action and the user action no longer mark `action` required. A missing, `null` or blank one is `400 ADMIN_009` `"action is required."` with `field: action`, before any read or write; before, an absent one failed deserialization as `400 ADMIN_005` "Invalid JSON in request body.". The admin app always sends `action` and already maps `ADMIN_009`; no admin change |
| 3.39.0 | 2026-11-13 | FUP-265 (section 15.1, new note "The drop-off side is bounded by the trucker's own point", the rule's row, the attribution note, data access, tests; the catalogue row of section 15 and the GPS spoofer persona of 11.6): `IMPOSSIBLE_DELIVERY_TIME` never rests on a drop-off point the buyer alone controls. The buyer's `gpsDropoff` is judged first with no read; only when it flags the trip is a point the trucker controls read (with `dropoffClassification` on the trucker's own ESC-36 drop-off check-in of this delivery, else the trip's destination point), and the drop-off becomes whichever of the two is nearer to the pickup, so the buyer's point can only shorten the distance. No such point (a trip without a destination point and no check-in): no row; the order's drop-off point, the buyer's, never bounds. Live change: a confirm on a trip without a destination point no longer writes the row, and a buyer's point beyond the destination counts only as far as the destination. The row's description names the point used. Residual (a spoof at the destination while met on the road, bounded by the trip's own length) noted with a follow-up. No contract change |
| 3.38.0 | 2026-11-13 | FUP-245 (Rule 4 "The drop-off check-in first", section 15.3): with `dropoffClassification` on, the trucker's `GPS_ANOMALY` row reads the order's ESC-36 drop-off evidence first (one strongly consistent order read, which also serves the order's point): the trucker's own drop-off check-in of this delivery in its window clears when measured and leaves no row when unmeasured; an out-of-range attempt alone leaves no row and the road check-ins are not read in its place (FUP-204: the buyer's far pin). Without either, FUP-203's road check-ins as before; with the flag off nothing changes. The drop-off evidence never writes the row, so a D2 trucker is judged from it but gets no row. Tests named in 15.3 |
| 3.37.0 | 2026-11-13 | FUP-204 for ESC-36's paths (section 15.3 "Who can drive them", the catalogue rows of `DELIVERY_OVERDUE` and the hook table): ESC-36 built the producer of `DELIVERY_OVERDUE`, T8, behind `dropoffClassification` (off everywhere). It rests on the trucker's own missing drop-off check-in, measured against the drop-off points stamped at pickup, so it is written plainly; a buyer who withholds the scan after the check-in makes a T9, never a T8, and a trucker out of range of every point (the buyer's pin may be the only one) makes T8 the dispute `dropoff_out_of_range`, which R12 does not read. T9 (the silent buyer) writes no event and no signal. Tests named in 15.3. `delivery-verification-api.md` 2.10.0 |
| 3.36.0 | 2026-11-12 | FUP-204 for ESC-34's judgement paths (section 15.3 "Who can drive them", 14.3, the `NO_SHOW` row): a farmer's `NO_SHOW` (rule R11) rests on the trucker's or the self-pickup buyer's arrival check-in, so the hook writes it through the attribution guard with that party as the source (one per order, one per reporter and farmer, two per farmer in 30 days); a trucker's `NO_SHOW` (R10) rests on the trucker's own missing check-in, and the check-in is measured against the farm's point stamped at acceptance, so neither the farmer's report nor a moved listing can drive it, and it is written plainly; a self-pickup buyer's no-show records no event in P3. ESC-34's pickup judgement, the producer of `NO_SHOW`, is built behind `pickupClassification` (off everywhere). ESC-36's paths stay open. |
| 3.35.0 | 2026-11-12 | FUP-203: the trucker's `GPS_ANOMALY` row is judged from the trucker's own live-trip check-ins, never from the drop-off coordinates the confirming buyer sends (Rule 4, new paragraph "The trucker's row"): Rule 4's thresholds on the stored pickup point and every road check-in of the delivery's window (the truck never left the pickup, so a confirm the buyer holds back until the truck is back at the farm is cleared by the check-ins on the road), the last one fresh within 90 minutes (precise, not mocked, not a scan), written only when the trip has a destination point (the buyer's order point only clears), the truck never came within 5 km of the drop-off in the window and could not have reached it by the confirmation (120 km/h; the residual of a phone clock running ahead noted); no check-in, sharing declined or a stale one writes nothing. The buyer's row is unchanged. Decided: no flag of its own, the row rides on `reputationPenalties` (section 15.3). Sections 14.3 (the guard stays, why), 15 (catalogue and attribution), 15.3, 4.3, 11.6 and 23 updated. With the flag off nothing changes. |
| 3.34.0 | 2026-11-12 | FUP-246 (`sync-protocol.md` 1.54.0, `delivery-verification-api.md` 2.5.0): `IMPOSSIBLE_DELIVERY_TIME` reads the pickup side (`gpsPickup`, `pickedUpAt`, `pickupCapturedAt`) from the delivery row as stored before the confirm, the drop-off side from the written row (section 15.1, new note), and the sync write takes each point only from its own handoff, so a buyer's confirm can no longer move the trucker's pickup point and a dispute can no longer rewrite the points the dispute evidence shows. The 15.1 attribution note is corrected: the drop-off point does come from the buyer's phone. |
| 3.33.0 | 2026-11-12 | FUP-158 and FUP-201, monitoring only (no server change): `LABEL_SNAPSHOT_FAILED` is counted on the admin log group (`LabelSnapshotFailed`) and alarmed (`label-snapshot-failed`, the money alarm shape); `REPUTATION_FRAUD_HOOK_FAILED` on the reputation-stream and order-cron log groups (`ReputationFraudHookFailed`) and alarmed on any line (`reputation-fraud-hook-failed`); `FRAUD_ATTRIBUTED_SIGNAL_SKIPPED` on the sync log group, one metric per reason (`FraudAttributedSkipped<Reason>`) and a dashboard graph, not alarmed. Plain terms, no defaults; about $0.20 a month fixed. Sections 14.3, 15.3, 20.1 and 23.1 updated. |
| 3.32.0 | 2026-11-12 | ESC-33: the reputation hooks (new section 15.3), all behind `reputationPenalties` (off everywhere): nothing is live. A recorded `NO_SHOW` or `DELIVERY_OVERDUE` reputation event writes the same-named signal (15 and 25, hard, once per order, one shared cap of 50); a recorded decline or expiry checks the buyer's paid orders and writes `BUYER_DECLINE_PATTERN` (10, soft, an FRD-09 pattern type) at 3 in 30 days from at least 2 different parties; the payout delay reads the payee's reputation tier (`low` as new, restricted as flagged, section 17.5); and `GPS_ANOMALY`, which stays on the confirming buyer as before, gets a second row on the delivery's trucker through the new attribution guard of section 14.3 (`RecordAttributedSignalAsync`: one row per delivery, one per buyer and trucker, two per trucker in 30 days, held by conditional slot rows; the new row attribute `sourceUserId`). Without the flag the only change is that the buyer's `GPS_ANOMALY` is written after the delivery write succeeded. Catalogue rows in section 15; the interface in 3.2; the row schema in 4.3; the implementation map and the reputation-stream grants in section 23. |
| 3.31.0 | 2026-11-12 | FUP-29 (ESC-04 O4): the shared payout gate asks the payee's suspension and risk tier at the moment of every system payout (new section 17.6, a matrix row in section 17). A suspended or CRITICAL farmer or trucker is no longer paid by the trucker retry, the ledger sweep, the ledger transport retry, the split settlement or a release; the leg stays owed, logs `RISK_SETTLEMENT_SKIPPED` (`sweep=payout-<leg>`, `reason=payee_flagged` or `score_unavailable`) and pays once the flag is gone. Nothing is stored on the escrow and no party is told. Admin release, the manual payout record, refunds and HIGH are unchanged. escrow-protocol 2.6.0 |
| 3.30.0 | 2026-11-11 | FUP-145, the FRD-19 leftovers. The advisory row keeps `aiLabels`, the map from each timeline label to the real id, written by the cron and never sent to the reviewer or the model; `GET /admin/fraud-signals` returns it as `aiLabels` on an `AI_ADVISORY` row and the admin app lists it under the explanation (rows without a map render as before). `FRAUD_AI_REVIEW_MAX_PER_RUN` is exposed as `aiReviewMaxPerRun` in the CDK environment config (unset everywhere, so the default of 5 stands). The reviewer's `npm test` is documented in `.ai/testing.md`; running it in CI waits for the owner. Sections 4.3 (advisory row), 21.1 and 23 updated. |
| 3.29.0 | 2026-11-11 | FUP-144: FRD-20 P1 built, the feature snapshot on every `fraud_signal` label (section 20.1). `AdminFunction.HandleFraudActionAsync` reads it right after the signal row and before the suspension, the whitelist row and the review stamp: the counted units per signal type over the whole score window (the calculator's rules, uncapped; the section 14.3 Query and page cap without the score's early stop at CRITICAL, with a truncated flag), the clean-delivery credits, and the controls (account age in days, Fayda flag, role, completed escrows from one counted Query of the role's party index). Stored as `snapshotVersion` and the `snapshot*` attributes of the label row; counts, codes and ages only, never the score or tier. Best effort: a failed read logs `LABEL_SNAPSHOT_FAILED` and the label is written without a snapshot. The export carries the columns. No new table, index, grant or Lambda; no change to scoring, tiers, holds or payouts. Versions 3.27.0 |
| 3.28.0 | 2026-11-11 | FUP-143: the outcome label backfill is built, `scripts/backfill_outcome_labels.py` with `scripts/test_backfill_outcome_labels.py`. One-off, dry run by default, `--apply` writes: from the past `fraud_*`, `admin_dispute_resolved` and `fraud_hold_*` transaction-audit rows it writes the label the live code would have written, at the live key with the same conditional put (append only, idempotent, a live label is never duplicated), and reports and skips what it cannot establish. One filtered Scan of transaction-audit (no index on `action`). Backfilled rows carry `labelBackfill` (a new export column) and `backfilledAt`. Section 20.1 (known limits) updated; no server, infra or contract change. The run per environment is the owner's (FUP-143). |
| 3.27.0 | 2026-11-11 | Doc fix (FUP-139): section 18.3 said the release route requires a `deliveryId` and does not compare it. It compares one against a linked escrow since escrow-protocol 2.2.0 and takes it as optional since 2.5.0. The admin Playwright specs of FRD-07 and FRD-14 are documented as local-only in `.ai/testing.md`. No behaviour change in this document's scope |
| 3.26.0 | 2026-11-11 | FUP-137: the clean-delivery credit of section 20 in live mode, after a crash, and with one reading of `recordType`. (1) The release stores its origin (`releaseOrigin = auto_release`, only for the hourly auto-release) in the write that records or queues it, and the admin's manual payout close that writes `releasedAt` credits the parties of an auto-release once (the existing conditional key). (2) escrow-cron journals the escrow before the release (one item in the escrow idempotency table) and the next run credits what a dead run or a failed write left, with no Query or Scan. (3) The credit's clean check treats every `recordType` but `credit` and `whitelist` as a signal, like the score (section 14.2), so an unknown row kind blocks a credit. No payout amount, timing, hold or queue behaviour changes; no infra change. |
| 3.25.0 | 2026-11-11 | FRD-19 turned on in dev on Haiku 5.5 (`aiReviewEnabled` true, `aiReviewModelId` `eu.anthropic.claude-haiku-5-5`; profile id and feature support checked on the AWS model card). Staging and prod stay off. Section 21.1 kill switch wording updated. |
| 3.24.0 | 2026-11-07 | FUP-142: `OUTCOME_LABEL_FAILED` is alarmed. A metric filter (`OutcomeLabelFailed`, the plain term, no default) on the admin, escrow and escrow-cron log groups and the alarm `outcome-label-failed` with the money alarm shape, on the dashboard's alarm status; about $0.10 a month (the metric is billed only in hours with a line). Sections 20.1, 22 and 23.1 updated. The synthetic check of the deployed filters stays open (FUP-142). |
| 3.23.0 | 2026-11-07 | Fraud engine fixes. FUP-135: Rule 2 flags a price more than 3 spreads from the sample median, the spread 1.4826 times the median absolute deviation and at least 10% of the median, instead of the mean and 3 standard deviations, so test or absurd listings in the sample no longer widen the band (999 ETB/kg teff is flagged). FUP-62: the page-cap probe of section 14.3 (a last page that ends exactly at the cap is no longer truncated to CRITICAL; a failed probe stays truncated), also in `HasSignalAsync` (section 15.2). FUP-95: the suspend path writes its `user_suspend` audit row before the phone read and Cognito (section 19). FUP-103: signal rows carry `recordType: signal` (sections 4.3, 20); the whitelist row and its stamp are one transaction; a reject whose row the TTL removed after the suspension answers as done; a free-text suspend keeps `fraud_confirmed` (section 18.1). Sections 2, 3.4, 11.1, 14.3, 14.7, 15.2, 18.1, 19 and 20 updated |
| 3.22.0 | 2026-11-07 | FRD-14 built (escrow-protocol 1.40.0, messaging 1.4.0): the dispute evidence package, one admin screen with the timeline, the handoffs (QR scan or typed code, who, GPS and the distance to the planned point), the photos, the trip trail and, on request, the order's and delivery's messages, each read audited before it is answered; the verdict from the same screen. Section 23 and the status updated |
| 3.21.0 | 2026-11-07 | FRD-20 decided, deferred: decision record `specs/decisions/frd-20-ml-risk-scoring.md` (dataset trigger, approaches ranked, features and leakage, acceptance bar against the hand weights, shadow then Fraud Review priority with the rules' tier still the only one that gates, holds or delays money, drift, rollback by `RISK_ML_MODE=off` once P2 builds it, cost, privacy). Section 20.1: how to measure the dataset with the export, and the missing feature snapshot as a known limit. Section 21 (heading and pointer) and section 22, the status and the cross-references updated; documentation only |
| 3.20.0 | 2026-11-07 | FRD-19 built, off in every environment: new section 21.1 and the decision record `specs/decisions/frd-19-ai-advisory-reviewer.md` (Bedrock availability checked: current Claude models reach `eu-north-1` through the EU and Global profiles, `me-south-1` only through Global). An hourly AOT cron (`FraudAdvisoryCronFunction`) reads the users with a new pending signal on `StatusCreatedAtIndex`, reviews those the rules alone put at HIGH or CRITICAL (once per user and UTC day, at most 5 a run), sends each a redacted timeline (no ids, names, phones, Fayda ids, descriptions, metadata or addresses) to a Node.js reviewer Lambda that alone calls Bedrock (InvokeModel, structured output, `bedrock:InvokeModel` on one model), checks the answer and writes one `AI_ADVISORY` signal row keyed on the day start with the explanation, `aiConcern` and `aiModel`; weight 0, 3, 6 or 10, capped by `RISK_ADVISORY_CAP`, so never CRITICAL (no scoring change). Kill switch `aiReviewEnabled` on both Lambdas; the cron has no grant on any money table. Fraud Review shows the advice on the user's group and the rules' points apart. Alarm `fraud-advisory-errors` (a failed run is rethrown); the FRD-16 filters cover the cron; the hourly rule is disabled while off and the async invoke never retried. The payout delay of section 17.5 now classes payees on the rules-only tier, so advisory weight never delays a payout (unchanged without advisory rows). Sections 15, 17.5, 21, 22, 23 and 23.1 updated |
| 3.19.0 | 2026-11-07 | FRD-18 built: new section 20.1, outcome labels. Every resolved case writes one `outcome_label` row into the existing transaction-audit table (no new table, index or grant): a Fraud Review decision (`false_positive`, `fraud_confirmed`, `whitelisted`, linked to the signal id, its user, type and entity), a dispute verdict (`buyer_wins`, `farmer_wins`, linked to the escrow, order, delivery, parties, amount and disposition) and an admin exit of a held escrow (`hold_released`, `hold_refunded`, written once the money is committed, with the hold reason). In the partition of the case's other audit rows, at its key time plus a slot per outcome, with a conditional put: a retried decision writes one row, a decision the signal already carries writes none, a change of mind writes its own; best effort, a failed write is logged (`OUTCOME_LABEL_FAILED`) and never fails the action; a verdict replay re-ensures its label. All labels share `entityId: outcome-labels`, so `scripts/export_outcome_labels.py` reads them with one paged `EntityIndex` Query (no Scan) and writes JSONL or CSV, ids only (never the free-text reason, IP or correlation id; stops on a phone number), with `final` per case. The admin timeline and audit log name the row (en, am, om). Known limits: no backfill of earlier decisions; dispute and held labels link the trade, not its signals. Sections 21, 22 and 23 and the status updated |
| 3.18.0 | 2026-11-07 | FRD-16 built: new section 23.1. `RecordFraudSignalAsync` logs one JSON line per signal row written (`FRAUD_SIGNAL_RECORDED`, type and entity kind, no ids; nothing for a refusal the write limit absorbs). Metric filters on every Lambda that builds a `FraudDetectionService` (sync, escrow, escrow-cron, order-cron, auth-refresh, admin, the webhook when live): `FraudSignalsRecorded` (a plain term, default 0) and `FraudSignalsByType` (JSON, dimension `SignalType`), and the risk score tokens; `RISK_HOLD_ORDER_MISMATCH` on escrow, `RISK_TABLE_UNCONFIGURED` and `CLEAN_DELIVERY_CREDIT_FAILED` (metric only) on escrow-cron. Alarms to the existing topic: `fraud-signal-volume-spike`, a composite of an anomaly band (3 standard deviations, 15 minutes) and a floor of 10 rows, and five risk alarms with the money alarm shape. Dashboard row. `scripts/fraud_alarms_synthetic.sh` checks the deployed filters and, with `--fire`, fires every alarm from synthetic lines. About $1.70 a month fixed plus the per-type metrics. Sections 14.4, 22 and 23 updated |
| 3.17.0 | 2026-11-07 | FRD-15 built: new section 15.2, an hourly relationship scan as the `relationship_patterns` action of the existing order-cron Lambda (a third hourly EventBridge rule; no new Lambda, table or index). It reads the funded orders created in the last 48 hours on the orders' `StatusCreatedAtIndex` (key-bounded, twelve status partitions, at most 1,000 orders per run, a 4 minute slice), the two users rows and the buyer's orders on `BuyerIdCreatedAtIndex`, and writes on both the buyer and the farmer, with the order as the entity: `SELF_TRADE` (40, hard, uncapped: one user id, phone or Fayda ID on both sides), `SHARED_DEVICE_TRADE` (25, soft: a common install in `knownDevices`, not on an order the farmer declined), `REPEATED_PAIR` (5, soft: an order the farmer accepted completes 3 accepted funded orders of one pair in the 7 days up to it, so a burst flags only the order that completes the count and a buyer cannot flag a farmer with orders the farmer refuses); the two soft types share one cap of `RISK_PATTERN_TYPE_CAP` (a cap group), so alone they stop at MEDIUM. Idempotent across runs through `HasSignalAsync` (an existing row of the type on the order, any review status, means no write) and the writer's hour key; a second hit of a user and type in one run is deferred to the next run. Not built: same IP on both sides (no table stores a source IP per user); confirm-then-dispute (covered by `DISPUTE_RATE`, not duplicated). Known gaps: a truncated run is not resumed; an order funded more than 48 hours after its creation is never scanned. A relationship row on an order blocks its clean-delivery credit. Four `FRAUD_*` settings, log lines, cost. Infra: order-cron `FRAUD_SIGNALS_TABLE`, Query and PutItem on the table only, reserved concurrency 3 outside dev. Sections 7.4, 11.6, 14.2, 14.5, 15, 20, 22 and 23 updated; status updated |
| 3.16.0 | 2026-11-07 | FRD-17 built: new section 11.6, the adversarial personas script (`scripts/e2e_fraud_personas.py`) with its run rules on dev (own accounts through the mock Fayda provider, 9 registrations per run, no SMS, no S3, mock gateway) and the limits of one run (one row per user, type and hour; holds only at settlement, checked with `--recheck`, which exits 1 for an overdue target that is not held); the run reads both Fraud Review statuses and asserts the server's tier from `users[]` (FRD-07), the replica only cross-checks; section 23 row; documentation only |
| 3.15.0 | 2026-11-07 | FRD-07 built: Fraud Review reads the new sparse `StatusCreatedAtIndex` (partition `status`, sort `createdAt`) of fraud-signals instead of scanning, one status at a time (`pending` by default or `reviewed`, else `400 ADMIN_005`), newest first, at most 50 a page, with a checked `nextToken`; each distinct user on the page comes with the section 14 score, tier, `truncated` and `scoreAvailable`, and an order or order-escrow signal with its `orderId`. The held queue `GET /admin/escrows/held` reads the `held` partition of `StatusExpiresIndex`; the admin app releases or refunds from it through the escrow routes with a reason. The dashboard counts pending signals (was every signal row) and held escrows on the indexes. The admin user detail returns `suspendReason` beside the user. Existing signal rows carry `status` and `createdAt`, so no backfill; credit and whitelist rows are never indexed. Sections 18.1, 18.3, 19, 20, 22 and 23; status updated |
| 3.14.0 | 2026-11-07 | FRD-11 built (delivery-verification-api 1.24.0): a pickup at the farm needs the farmer's QR whatever the money, deferred until the nonce syncs and refused 14 days after the later of the create and the scan, no escrow read; the scan screen waits for the fix taken at the scan; section 23 updated |
| 3.13.0 | 2026-11-07 | FRD-10 built: the clean-delivery credits of section 20 (the score decay). After the auto-release pays an escrow (not a duplicate answer), escrow-cron writes one `CLEAN_DELIVERY` row (weight minus 5) per party, the buyer, the farmer and the trucker when present, when the escrow row records no dispute or hold and no party's partition holds a signal on the escrow, its order or its delivery (an approved or whitelisted signal does not block, a rejected one does; one bounded `Query` per party, more than 2 pages fails closed). The key is `{releasedAt}#CLEAN_DELIVERY#{escrowId}` with a conditional put, so a replay never credits twice and two clean deliveries in one hour are two credits (FUP-62: never through `RecordFraudSignalAsync`); `expiresAt` is the release plus 30 days. A failed credit is logged (`CLEAN_DELIVERY_CREDIT_FAILED`) and never fails the release. No scoring change: the calculator already reads credits, capped at `RISK_CREDIT_CAP` and floored at 0, and an approved signal already stops counting. Admin lists still exclude credit rows. Infra: escrow-cron `dynamodb:PutItem` on the fraud-signals table. Sections 4.3, 11.1, 14.2, 15, 20, 22 and 23 updated |
| 3.12.0 | 2026-11-06 | FRD-09 built (delivery-verification-api 1.23.0, escrow-protocol 1.36.0): new section 15.1, six transaction pattern rules with signal types, weights and classes in section 15 (`AMOUNT_ANOMALY` 10 soft, `NEW_ACCOUNT_LARGE_AMOUNT` 10 soft, `KYC_THRESHOLD_STRUCTURING` 20 hard, `CANCEL_AFTER_FUND_RATE` 15 soft, `DISPUTE_RATE` 10 soft, `IMPOSSIBLE_DELIVERY_TIME` 15 soft), each written after the write it observes succeeded, flag-only and best effort, with sixteen `FRAUD_*` thresholds in configuration; the amount rule adds a minimum multiple of the mean to the 3 sigma test; rates need 5 orders; the delivery trip runs from the earlier of the pickup's arrival and the trucker's pickup capture time (the new server-only `pickupCapturedAt`) to the server's `confirmedAt`, never a buyer phone time, and a point at (0, 0) is no fix; structuring applies only to a buyer without a Fayda ID and counts only funded payments, and its payment writes no `NEW_ACCOUNT_LARGE_AMOUNT` as well; a trip cancel counts each paid order on the trip; the pattern types count once per entity (14.2) and are capped per type at `RISK_PATTERN_TYPE_CAP` (50, 14.5); `IMPOSSIBLE_DELIVERY_TIME` is written on the delivery's trucker; bounded reads on existing GSIs, no infra change; sections 4.3, 17.1, 22 and 23 updated |
| 3.11.0 | 2026-10-28 | LT-07 built (live-trip-api 1.0.4, notifications-api 1.3.0, delivery-verification-api 1.20.0): two check-in signal types in section 15, `GPS_JUMP` (10, soft; only between check-ins with `accuracyM` at most 1,000) and `GPS_MOCKED` (25, soft), written best effort on the trip's trucker with the trip as the entity and counted once per (type, trip) like the FRD-08 types (a trip with a mock-location app on, or a phone with a bad GPS, writes a row in every hour it drives), so one trip alone stays LOW; flag-only, never a refusal: the trail is supporting evidence and the QR scans prove the handoffs |
| 3.10.0 | 2026-10-23 | FRD-13 built (escrow-protocol 1.33.0, order-lifecycle 1.27.0, delivery-verification-api 1.19.0): new section 17.5, the payout delay. Delivery confirm stamps `releaseNotBefore = max(disputeWindowEndsAt, deliveryConfirmedAt + delay)`, the longer of the farmer's and the trucker's delay; classes trusted (score 0, account 30 days, 3 completed escrows), new, flagged (HIGH or CRITICAL) and unscored (Source before Tier, a failed or missing read; the longest delay); delays 24, 72 and 72 hours by default, env from 0 to 168; the auto-release and the trucker retry wait for it, the overdue age counts from it; admin release, the dispute sweep and refunds are not delayed; the escrow reads carry the date for the payees (while `escrowed`, so the FUP-61 old-app mapping of `held` never shows one) and admins, never the buyer; sections 16, 17 (matrix and rules), 20, 22 and 23 updated |
| 3.9.0 | 2026-10-23 | FRD-08 built (sync-protocol 1.27.0, escrow-protocol 1.32.0): eight signal types from existing rejects in section 15 with weights and classes (hard: `IDOR_CREATE_CONFLICT` 40, `ROLE_FORBIDDEN` 25, `IMMUTABLE_FIELD_CHANGE` 25; soft: `QR_HANDOFF_FAILURE` 5, `TELEBIRR_PAYER_REFUSED` 5, `TELEBIRR_PAYER_MISMATCH` 0, `STALE_VERSION_BURST` 0 at 10 conflicts per batch, `SUSPENDED_TOKEN_USE` 0), the honest-client reasoning, residual risks and what is not a source; the scorer counts these types once per (type, entityId) over the window (14.2, a retried refusal counts once), except `IDOR_CREATE_CONFLICT` (hourly, uncapped); an approved row clears its whole entity; `ROLE_FORBIDDEN` and `IMMUTABLE_FIELD_CHANGE` capped per type at `RISK_REJECT_TYPE_CAP` (50, 14.5) with the early stop counting only weight that cannot be taken back; the per-user, per-type write limit (one row per hour, hour-start key, conditional put, every producer) in 14.3, its effect on the burst rows in 14.2 and on approved rows; the payer phone in Telebirr's `251` form normalized; the webhook attribution rule (a verified payer mismatch on our own buyer only, a failed signature writes nothing); sections 22 and 23, refresh and webhook grants |
| 3.8.0 | 2026-10-23 | FUP-61 built (escrow-protocol 1.31.0): section 18.7, the server mapping for apps older than FRD-06. The server reads `X-App-Build` (pubspec build number; the apps send it from build 2, a separate mobile change, and until then every client reads the mapped values); an app without it or below build 2 reads `held` as `escrowed` and `dispute_resolved` as `disputed` on the party escrow reads and the initiate and dispute replays; answers only, stored values everywhere else. Decided: a missing header is old, `dispute_resolved` mapped too (accepted: a hold from `dispute_resolved` reads `disputed` then `escrowed` to an old app); not taken: a minimum version gate on the reads; left raw: dispute refusal texts and the account deletion blockers. `FRAUD_HOLD_ENABLED` on in dev for sync and escrow-cron, off in staging and prod; CORS allows the header. Status lines and sections 22 and 23 updated |
| 3.6.0 | 2026-10-23 | FRD-05 built (escrow-protocol 1.29.0): section 19 marked built, with the request, the order of the checks (`400 ADMIN_009` for anything but `approve`, `reject` or `whitelist` exactly, `404 ADMIN_006` for a non-signal row on a consistent read, both before any write; the side effect before the review stamp, so a failure leaves the signal pending and retryable), the whitelist offered on soft signals only in the admin app, the side effects (reject suspends through the user route's one suspend path with `suspendReason: fraud_confirmed` and lists the open escrows read-only, bounded, holding nothing; whitelist writes the `~whitelist` row), the response fields and the transaction-audit rows; section 18.1: `fraud_confirmed` is a reserved `suspendReason` value (`400 ADMIN_017` on the user route, `unsuspend` removes the reason; not taken: a separate field), first in the gate's precedence across parties, with the known edge of a later free-text suspend; 14.1, 14.2, 14.5 (`FRAUD_WHITELIST_DAYS` from 1 to 365, else 30); section 20 whitelist row built (`reviewedAt` added); list and dashboard exclude credit and whitelist rows; section 19 known limits (a leftover whitelist row after a failed stamp, a 404 after a suspension when the TTL removed the row); 17.1 names ACC-02's checks (the `/sync` batch and escrow-route `410 ACCOUNT_004`, the deleted-party `ORDER_VALIDATION` and `ESCROW_030`); sections 4.3, 22 and 23 updated |
| 3.5.0 | 2026-10-23 | FRD-04 built (escrow-protocol 1.27.0, order-lifecycle 1.25.0, sync-protocol 1.25.0, auth-api 2.10.0, crop-listing-api 1.5.0, trip-listing-api 1.6.0): section 17 marked built, with its implementation choices (user-action gates live on deploy and not behind the flag, no fraud service at the escrow Lambda is LOW, the create check before the F-14 listing checks, the tier read after the suspension pass, a certain hold beats an unscored party, tier and score in the `fraud_hold` metadata; not built: the tier in the audit metadata of MEDIUM and HIGH settlements and of the admin routes); 14.3 known edge of two exactly full pages; 14.4: `RISK_TABLE_UNCONFIGURED` is logged flag on or off (the flag-off skip is the live CRITICAL enforcement) now that escrow-cron has the table, and an unreadable score holds instead of skipping when another party is CRITICAL; sections 18, 22 and 23 updated |
| 3.4.0 | 2026-10-23 | FRD-06 client handling built: section 4.4 (no new Isar collection or field; `PaymentStatus` gains `held` and `unknown`, append only), section 6.1 (client scope: fraud codes, escrow status as an open set, "Under Review" on escrow and order screens) and section 6.5 (the two hold reads are the only new network calls) |
| 3.3.0 | 2026-10-23 | FRD-03 built (escrow-protocol 1.22.0, order-lifecycle 1.22.0): section 18 marked built for the `account_suspended` trigger behind `FRAUD_HOLD_ENABLED` (shipped off); the gate seam the three sweeps share, before any side effect (for an `/escrow/initiate` refund before its pending delivery is cancelled), and the trucker taken as the payout takes it; the order fence as one transaction (no revert fallback); admin exits need a `reason` of 10 to 500 characters and record `fraud_hold_release` or `fraud_hold_refund` before the order or the money moves; `held` joins the stale lock recovery and the manual payout close; review decisions: the flag-off skip stays and `RISK_SETTLEMENT_SKIPPED` is alarmed from the FRD-03 deploy (18.7, 22), a held escrow keeps its verdict's direction with the T4 residual risk recorded (18.3), and with the flag on the farmer's accept is fenced on the escrow in one transaction (18.5); `fraud_confirmed` (FRD-05) and `risk_critical` (FRD-04) stay planned |
| 3.2.0 | 2026-10-23 | FRD-02: risk score built (sections 14 and 16), no caller yet. `GetUserRiskScoreAsync` and `RiskScoreResult` with `Source`, `RiskScoreCalculator`, `RiskScoreSettings`, `RiskScoreMemo`; implementation choices listed in 14.2 (an unknown `recordType` counts as a signal and logs `RISK_SCORE_UNKNOWN_RECORD`), the logging and `Source` in 14.4, env parsing in 14.5 (`RISK_MAX_PAGES` capped at 10); FRD-08 as a prerequisite for signals written onto another user (14.3); notes for FRD-04 in section 23; status markers updated |
| 3.1.0 | 2026-10-17 | New signal `CONTACT_THEN_TRANSPORT_CANCEL` (ESC-48): a buyer's transport-failure cancel of an order whose contact had opened, best-effort, default weight; listed with the producers and in section 22 |
| 3.0.0 | 2026-10-06 | Risk engine specified (sections 14 to 23): score formula with hourly dedup, bounded newest-first read that fails closed, tiers LOW 0-29, MEDIUM 30-59, HIGH 60-99, CRITICAL 100+, enforcement matrix and gate order per money action, escrow `held` (`holdReason`, `heldAt`, `heldBy`, `heldFromStatus`, `heldFor`; settlement-only entry, admin-only exits, `FRAUD_HOLD_ENABLED`), decay credits and whitelist rows, AI advisory boundary, codes and owners table, implementation map. Corrections: payment velocity is 5 per hour and returned as `ESCROW_011`; Rule 5 and `GetUserRiskScoreAsync` marked not built; current `RecordFraudSignalAsync` signature; status header |
| 2.0.0 | 2026-02-23 | Full architecture: 5 rules, risk scoring, FraudSignalsTable, mobile integration, testing strategy |
| 1.0.0 | 2026-02-21 | Initial design: 4 rules, interface + DTO |

---

**Cross-references**:
- Decision record: `specs/decisions/f14-fraud-detection-architecture.md`
- Crop listing architecture: `specs/architecture/crop-listing-architecture.md`
- Delivery verification: `specs/architecture/delivery-verification-architecture.md`
- Escrow payment: `specs/architecture/escrow-payment-architecture.md`
- Sync protocol: `specs/contracts/sync-protocol.md` (1.9.0: `FRAUD_ACCOUNT_HELD:` operation error; built in 1.25.0)
- Escrow protocol: `specs/contracts/escrow-protocol.md` (1.7.0: `held`, fraud hold and risk tiers; the tier gates built in 1.27.0; `fraud_confirmed` built in 1.29.0; the payout delay in 1.33.0)
- Order lifecycle: `specs/contracts/order-lifecycle.md` (1.9.0: fraud hold and payment gates; the tiers built in 1.25.0)
- Auth API: `specs/contracts/auth-api.md` (2.6.0: `AUTH_040`, `AUTH_041`, `FRAUD_ACCOUNT_HELD`; built in 2.10.0)
- Crop and trip listing: `specs/contracts/crop-listing-api.md` 1.5.0 and `specs/contracts/trip-listing-api.md` 1.6.0 (`FRAUD_ACCOUNT_HELD` on create)
- Step-up decision record: `specs/decisions/auth-step-up-plan.md`
- ML risk scoring decision record (FRD-20, deferred): `specs/decisions/frd-20-ml-risk-scoring.md`
- Three-party escrow design: `specs/features/three-party-escrow-commitments-reputation.md` (ESC-25, ESC-33, H1, H4)
- Task list: `TASK.md`, EPIC FRD

**Last Updated**: 2026-11-19
**Author**: Architecture Agent
**Status**: Rules 1 to 4, signal persistence and the risk score (FRD-02) implemented. The enforcement of section 17 is built (FRD-04), with the payout delay of section 17.5 (FRD-13). Signals from existing rejects and the write limit are built (FRD-08), the transaction pattern rules of section 15.1 (FRD-09) and the clean-delivery credits of section 20 (FRD-10). The adversarial personas of section 11.6 run against dev (FRD-17). The signal metrics and the risk alarms of section 23.1 are built (FRD-16). The pickup proof is built (FRD-11). The escrow `held` status of section 18 is built for a party rejected in Fraud Review (FRD-05), a suspended party (FRD-03) and a CRITICAL party (FRD-04), behind `FRAUD_HOLD_ENABLED` (on in dev, off in staging and prod; older apps read `escrowed`, FUP-61). The admin actions of section 19 and the whitelist row are built (FRD-05), and Fraud Review on the sparse status index with the held queue (FRD-07). The relationship patterns of section 15.2 are built (FRD-15), and the outcome labels of section 20.1 with their export (FRD-18). The dispute evidence package is built (FRD-14). The AI advisory reviewer of section 21 is built and off in every environment (FRD-19); ML risk scoring (FRD-20) is deferred until the dataset trigger of its decision record; its feature snapshot on the fraud label (P1) is built (FUP-144).
