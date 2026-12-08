# Delivery and Live Trip

What this chapter covers: how a delivery record is created and moves from pickup to drop-off, how the QR handoffs and typed codes prove each handoff, the photos and GPS evidence kept for each leg, the live trip (the trucker's check-ins and the buyer's and farmer's tracking map), and the admin tools for deliveries (the trail, the photos and the cancel after pickup).
Money is only touched where a delivery event starts it; how the money is then held, released or refunded is in chapter 06.

## 1. Words used in this chapter

| Term | Meaning |
|------|---------|
| Delivery | One record that moves the goods of one order. A trucker delivery has a farmer, a trucker and a buyer. A self-pickup delivery has no trucker: the buyer collects at the farm. |
| Leg | One handoff. The pickup leg is at the farm (farmer to trucker). The drop-off leg is at the buyer (trucker to buyer). A self-pickup has one leg only (farmer to buyer, at the farm). |
| Nonce | The secret random value inside a QR code. The server compares the nonce the scanner read with the one stored for the delivery. |
| Typed code | The nine-digit fallback for a QR code, used when the camera or the screen fails. It is derived from the same nonce. |
| Check-in (fix) | One GPS position the trucker's phone records during a trip (a `location_ping` of kind `fix`). |
| Sharing event | A `location_ping` without a position: `paused`, `resumed` or `declined`. |
| Track | What the buyer and farmer see of the truck: `GET /deliveries/{id}/track`. |
| Trail | What the admin sees of the truck: `GET /admin/deliveries/{id}/trail`. |
| T8, T9 | The drop-off deadlines of the drop-off judgement (section 5.6). Behind the flag `dropoffClassification`, off in every environment. |

Sources: server/src/Functions/DeliveryFunction.cs, server/src/Functions/SyncFunction.cs (ProcessDeliveryAsync), server/src/Helpers/LocationPingRules.cs, server/src/Helpers/DropoffJudgement.cs

## 2. Delivery records

### 2.1 Who creates a delivery, and when

A delivery is created through `/sync` (entity `delivery`, action `create`). There is no REST create endpoint. Who may create it depends on the delivery type:

| Delivery type | Created by | When it is created on the phone |
|---------------|-----------|----------------------------------|
| Trucker delivery | The order's matched trucker only | Typically when the trucker starts work on a booked order |
| Self-pickup (`deliveryType: self_pickup`) | The order's buyer only | When the buyer chooses to collect at the farm |

The server checks, in this order, and refuses with the code shown:

1. Self-pickup: `buyerId` must be the caller (`DELIVERY_UNAUTHORIZED`, and a `ROLE_FORBIDDEN` fraud signal), and no `truckerId` may be sent (`DELIVERY_VALIDATION`). Trucker delivery: `truckerId` must be the caller (`DELIVERY_UNAUTHORIZED`, with the signal).
2. The listing must exist and not be deleted (`DELIVERY_VALIDATION`), and its owner must be the `farmerId` sent (`DELIVERY_PARTICIPANT_MISMATCH`).
3. The `buyerId` must be a real user whose role is buyer (`DELIVERY_VALIDATION`, `DELIVERY_PARTICIPANT_MISMATCH`).
4. Self-pickup only: buyer and farmer must be different users; an `orderId` is required; the order must belong to this buyer, listing and farmer; and the order must have no transport cost above 0 and no trucker (`DELIVERY_VALIDATION: Self-pickup is not allowed for an order that already has transport or a trucker.`).
5. Every delivery needs an `orderId` (`DELIVERY_ORDER_REQUIRED`), and the order must exist.
6. The order must be `accepted`, `pickup_confirmed` or `in_transit` (`DELIVERY_VALIDATION: Order is ... no delivery can be created until the farmer has accepted it`).
7. Trucker delivery only: buyer and farmer must match the order; the order must have a trucker (else only the buyer can create a self-pickup); that trucker must be the caller; the trip and listing must be the order's; and the trip must belong to the caller (`DELIVERY_PARTICIPANT_MISMATCH` for each).
8. Each party's name and phone are copied from the users table, never from the phone. A profile that cannot be read gives `DELIVERY_PROFILE_UNAVAILABLE`; a party with no name gives `DELIVERY_PROFILE_INCOMPLETE`. Both are retryable on the phone.
9. Unknown fields are refused (`DELIVERY_VALIDATION: Unknown fields`). Photo references and the handoff fields (`gpsPickup`, `gpsDropoff`, `disputeReason`) are dropped from a create, never stored.

On success the server writes the delivery with status `pending`, version 1, and copies the crop type, the quantity (kg), the listing's place name and the trip's departure date onto it, so the delivery list needs no extra reads. A self-pickup stores its own delivery id as its `tripId` (there is no trip).

One active delivery per order. The delivery row and a "slot" claim on the order are written in one transaction. A second delivery for the same order is refused with `DELIVERY_VALIDATION: The order already has an active delivery.` A delivery cancelled before pickup frees the slot, so a replacement can be created. A delivery an admin cancelled after pickup keeps the slot: that order can never get a new delivery.

A create with a delivery id that already exists answers `conflict`. If the caller is not a party to that existing delivery, the row is not returned and an `IDOR_CREATE_CONFLICT` fraud signal is written.

After the write, the server links the order's escrow to the new delivery (chapter 06).

Sources: server/src/Functions/SyncFunction.cs (ProcessDeliveryAsync create branch, StampDeliveryPartyContactAsync, StampDeliveryCargo, CreateDeliveryWithSlotAsync, FindStaleDeliverySlotAsync), server/src/Helpers/AdminDeliveryCancel.cs (IsAdminCancelled)

### 2.2 Who can see a delivery

Every delivery read is limited to the delivery's own three parties. A farmer never sees another farmer's deliveries, and a trucker never sees another trucker's.

| Reader | `GET /deliveries` (list) | `GET /deliveries/{id}` | `GET /deliveries/{id}/track` |
|--------|--------------------------|------------------------|------------------------------|
| Farmer of the delivery | Own deliveries only (scoped by `farmerId`) | Yes | Yes |
| Trucker of the delivery | Own deliveries only (scoped by `truckerId`) | Yes | Yes (the app does not show it to the trucker, see 7.3) |
| Buyer of the delivery | Own deliveries only (`mine=true`) | Yes | Yes |
| Any other user | Filtered out | `403 DELIVERY_UNAUTHORIZED`, and a `ROLE_FORBIDDEN` signal | `404 DELIVERY_NOT_FOUND` (same answer as an unknown id) |
| Admin | Through the admin transaction view (section 8) | | |

Rules of the list endpoint:

- `farmerId` or `truckerId` in the query must be the caller's own id, else `403 DELIVERY_UNAUTHORIZED` and a `ROLE_FORBIDDEN` signal.
- Without a party filter or a trip or listing filter, the list is scoped by the caller's role: farmer by `farmerId`, trucker by `truckerId`, buyer by `mine=true`.
- Every result is filtered again so that only rows where the caller is a party are returned.
- `limit` defaults to 20, at most 50. Outside 1 to 50 is `400 DELIVERY_VALIDATION`.
- Lists never carry phone numbers, QR data or photo links.

The single read (`GET /deliveries/{id}`) also carries no phone numbers (the parties reach each other through the order, only while its contact is open), and it carries signed photo links (section 6). A soft-deleted delivery answers `404 DELIVERY_NOT_FOUND`.

Sources: server/src/Functions/DeliveryFunction.cs (HandleGetDeliveriesAsync, HandleGetDeliveryByIdAsync, HandleTrackAsync, IsParticipant), server/src/Functions/SyncFunction.cs (ScrubDeliveryForClient)

### 2.3 Statuses

| Status | Meaning |
|--------|---------|
| `pending` | Created, not picked up yet. |
| `pickedUp` | The trucker confirmed the pickup at the farm. Server stamps `pickedUpAt`. |
| `inTransit` | The goods are on the road. Optional step. |
| `delivered` | The buyer confirmed receipt (or, with `dropoffClassification` on, the system confirmed for a silent buyer). Server stamps `confirmedAt`. |
| `disputed` | A party disputed after delivery, an escrow dispute was mirrored onto it, or the system opened a dispute (T8, T9). Money is frozen. |
| `cancelled` | Cancelled before pickup by a party, cancelled by an admin after pickup, or cancelled by a pickup judgement or a dispute verdict. |

### 2.4 Transitions

| From | To | Who or what | Conditions |
|------|----|-------------|-----------|
| `pending` | `pickedUp` | Trucker | QR scan or typed code of the farmer's nonce (section 3). |
| `pending` | `delivered` | Buyer, self-pickup only | Farmer's QR or typed code, GPS required, within 5 km of the listing. |
| `pending` | `cancelled` | Any party (farmer, trucker, buyer) | Only while `pending`. A cancel may carry only `status` and `version`. |
| `pickedUp` | `inTransit` | Trucker ("Mark In Transit") | |
| `pickedUp` | `inTransit` | System | A trucker check-in 2 km or more from the pickup point (section 7.2). |
| `pickedUp` | `delivered` | Buyer | Marking in transit is optional, so the buyer may confirm straight after pickup. |
| `inTransit` | `delivered` | Buyer | Drop-off QR or typed code (section 5). |
| `pickedUp` or `inTransit` | `delivered` | System (order cron, T9) | Only with `dropoffClassification` on (section 5.6). |
| `pickedUp` or `inTransit` | `disputed` | System (order cron, T8 or T9) | Only with `dropoffClassification` on. |
| `pickedUp` or `inTransit` | `cancelled` | Admin | Admin cancel after pickup (section 8.3), once the money is decided. |
| `pending`, `pickedUp` or `inTransit`, order row missing | `cancelled` | Admin | Admin cancel of a delivery whose order is missing, after a `settle_as_is` verdict (section 8.3), once its money is settled. |
| `delivered` | `disputed` | Any party | Within 48 hours of `confirmedAt`. At or above the step-up threshold (default 10,000 ETB) a fresh password is needed (`AUTH_040`). The escrow is frozen first. |

No party can cancel after pickup. The refusal is `DELIVERY_CANCEL_NOT_ALLOWED: A delivery can be cancelled only before pickup (status: ...). After pickup, open a dispute or contact support.`

Any other change is `DELIVERY_INVALID_TRANSITION`. If the caller's version is behind the stored one and the caller is allowed to ask for that status, the answer is a `conflict` with the stored row instead (the phone takes the server's copy). A trucker's "Mark In Transit" that reaches the server after a check-in already moved the delivery to `inTransit` gets a `conflict` with the row, not an error.

The parties, order, listing, trip and type of a delivery can never change after create; a try to change them is refused with `DELIVERY_VALIDATION` and an `IMMUTABLE_FIELD_CHANGE` signal. `pickedUpAt`, `confirmedAt` and `updatedAt` sent by a phone are ignored; the server stamps them.

Each handoff field is written only with its own status: `gpsPickup` with `pickedUp`, `gpsDropoff` with `delivered`, `disputeReason` with `disputed`. A field sent with any other status is dropped (not refused) and a soft `HANDOFF_FIELD_DROPPED` signal (weight 5) is written on the sender. `disputeReason` must be 1 to 500 characters (`DELIVERY_INVALID_FIELD`).

Sources: server/src/Functions/SyncFunction.cs (DeliveryTransitions, ProcessDeliveryAsync update branch, CancelDeliveryAsync, MayRequestDeliveryStatus, DeliveryHandoffFields, DropOtherHandoffFieldsAsync, StripDeliveryEchoFields, CheckDeliveryDisputeStepUpAsync), server/src/Helpers/StepUpPolicy.cs (DefaultThresholdEtb), server/src/Services/FraudDetectionService.cs (SignalWeight)

### 2.5 What follows a delivery change

| Delivery change | Order follows to | Trip | Money |
|-----------------|------------------|------|-------|
| `pickedUp` | `pickup_confirmed` | | |
| `inTransit` | `in_transit` | | |
| `delivered` (trucker or self-pickup) | `delivered` | The trip may become `delivered` (below) | Escrow stamped with the 48 hour dispute window (chapter 06) |
| `disputed` | Follows the escrow's dispute mirror | The trip may become `delivered` | Escrow frozen before anything is written |
| `cancelled` (party, before pickup) | No change; the order's delivery slot is freed | The trip may become `delivered` | None |

The order only moves forward, and the order follow is best effort: if it fails, the delivery write still stands. Every transition writes a transaction-audit row; a handoff's row carries `handoff=qr` or `handoff=code`.

Trip completion: with `COMMITMENTS_ENABLED` on, after a delivery reaches `delivered`, `disputed` or `cancelled`, an `inTransit` trip becomes `delivered` when every delivery on it is done or cancelled, at least one is done, and no order on the trip still waits for the truck. The same step runs after the order cron's own confirm (T9) or dispute (T8 or T9) of a delivery on the road (section 5.6). Self-pickups never touch a trip. A failure is logged as `TRIP_COMPLETE_FAILED`; the trucker can still mark the trip delivered.

Sources: server/src/Functions/SyncFunction.cs (TryAdvanceOrderForDeliveryAsync, StampEscrowDeliveryConfirmedAsync, EmitTxAuditAsync calls), server/src/Functions/SyncFunction.TripLifecycle.cs (TryCompleteTripAsync), server/src/Helpers/TripCompletion.cs (TryCompleteAsync)

## 3. Pickup handoff

### 3.1 The QR code

Who shows and who scans:

| Delivery | Leg | Shows the QR | Scans it |
|----------|-----|--------------|----------|
| Trucker delivery | Pickup | Farmer | Trucker |
| Trucker delivery | Drop-off | Trucker (their own drop-off code, section 5.1) | Buyer |
| Self-pickup | Collection at the farm | Farmer | Buyer |

How the farmer's QR is made (fully offline):

1. The farmer opens the delivery and taps Show QR Code. The phone makes a 32-byte random nonce (base64url).
2. The QR payload is a base64url JSON object with the delivery id (`did`), trip id (`tid`), listing id (`lid`), farmer id (`fid`), a timestamp (`ts`), the nonce (`n`) and an HMAC-SHA256 (`hmac`) keyed with delivery data plus a device-only key kept in secure storage.
3. The farmer's phone sends the nonce to the server in a delivery update (`qrNonce`). The server stores it in a separate secret table (`delivery-qr-secrets`), never on the delivery row, and never returns it to any client. This write does not change the delivery's version.
4. Only the farmer may store the pickup nonce. A nonce sent by anyone else is dropped; a buyer who sends one is told `DELIVERY_UNAUTHORIZED: Only the farmer sets the pickup code.`
5. Once the delivery has left `pending`, a nonce from the farmer's phone is ignored (success, nothing written), because the stored nonce is now also the drop-off's secret on older app versions.

The scanning phone only checks the QR's structure: size at most 700 characters, all fields present, each id at most 100 characters, and the delivery id must be the delivery being confirmed. It cannot check the HMAC (it does not have the farmer's device key). The real check is on the server: the scanned nonce must equal the stored nonce, compared in fixed time.

The "Regenerate" button on the farmer's screen (before pickup) makes a new nonce and replaces the stored one, and so does opening Show QR Code again. That also clears the typed-code misses (section 3.2) and starts the new code's own 14 days (section 3.3). The same nonce sent again (a retried sync) keeps its time.

Sources: mobile/lib/features/delivery_verification/data/services/qr_verification_service.dart (generateQrToken, parseQrToken), mobile/lib/features/delivery_verification/data/delivery_constants.dart, mobile/lib/features/delivery_verification/presentation/screens/qr_generate_screen.dart, server/src/Functions/SyncFunction.cs (update branch: isFarmerNoncePersist, droppedPickupNonce), server/src/Data/DeliveryQrSecretRepository.cs

### 3.2 The typed code (camera fallback)

"Camera not working?" on the QR screen reveals a nine-digit code, with a warning to show it only to the person standing there. The scanner taps "Type the code instead".

| Rule | Value | Source |
|------|-------|--------|
| Length | 9 digits | `HandoffCode.Length` |
| How it is made | HMAC-SHA256 of `wc-handoff-code:v1:{deliveryId}` keyed with the nonce; first 8 bytes modulo 10^8; plus a Damm check digit | `HandoffCode.Derive` |
| Checked on the phone | The check digit only (catches any single wrong digit and any swap of two neighbours), offline | `HandoffCode.IsWellFormed`, qr_scan_screen.dart |
| Checked on the server | Fixed-time compare with the code of the stored nonce | `HandoffCode.Matches` |
| Wrong codes before lock | 5 per leg | `HandoffCode.MaxMisses` |
| GPS | A typed code on a delivery that carries money must come with the leg's GPS fix | `CheckTypedHandoffCodeAsync` |

How attempts are counted: each attempt is recorded in the secret table before the comparison, once per operation and code, so parallel guesses cannot pass the limit and a true retry of the same operation is free. A right code gives its attempt back. A code that is not nine digits with a valid check digit is a validation error (`DELIVERY_VALIDATION`) and is never counted.

| Answer | Meaning |
|--------|---------|
| `DELIVERY_CODE_MISMATCH` | Wrong code. Counted. Also when the nonce changed (Regenerate) after the code was read. Writes a soft `QR_HANDOFF_FAILURE` signal (weight 5). |
| `DELIVERY_CODE_LOCKED` (pickup) | 5 wrong codes. "Scan the QR code, or ask the farmer for a new code." The farmer's Regenerate clears it. A scanned QR still works. |
| `DELIVERY_CODE_LOCKED` (trucker's drop-off code) | 5 wrong codes on the trucker's drop-off code. The trucker's New drop-off code clears it. |
| `DELIVERY_CODE_LOCKED_DROPOFF` | 5 wrong codes on a drop-off checked against the farmer's nonce (older apps). The farmer cannot regenerate after pickup: scan the QR or contact support. |
| `DELIVERY_CODE_LOCKED: Typed codes cannot be checked for this delivery.` | No secret row (very old delivery). Typed codes are not taken; scan the QR. |
| `DELIVERY_CODE_GPS_REQUIRED` | A typed code on a paid delivery came without a GPS fix. |

Sources: server/src/Services/HandoffCode.cs, server/src/Functions/SyncFunction.cs (CheckTypedHandoffCodeAsync), mobile/lib/features/delivery_verification/presentation/screens/qr_scan_screen.dart

### 3.3 Server checks on a pickup scan (and a self-pickup confirm)

When a `pickedUp` (or a self-pickup `delivered`) reaches the server:

1. Party check first: a non-party gets `DELIVERY_UNAUTHORIZED` with a `ROLE_FORBIDDEN` signal, and learns nothing about the delivery.
2. With `pickupClassification` on, a scan of an order whose pickup was already judged is refused (section 3.6).
3. A cancelled or deleted delivery is refused (`DELIVERY_ALREADY_CANCELLED`, or a `conflict` with the row for a phone that is behind).
4. Nonce check:
   - No scanned nonce and no typed code: `DELIVERY_NONCE_MISSING`, soft `QR_HANDOFF_FAILURE` signal.
   - Scanned nonce differs: `DELIVERY_NONCE_MISMATCH`, soft signal.
   - The stored nonce was stored more than 14 days ago: `DELIVERY_NONCE_EXPIRED: QR code has expired. Ask the farmer to show a fresh code.` The 14 days count from the farmer's current code: Regenerate stores a new one with its own 14 days. A scan queued on the trucker's phone against the old code then gets `DELIVERY_NONCE_MISMATCH`; the trucker scans the new code.
   - The nonce was already used for this leg by another operation: `DELIVERY_NONCE_REPLAY`, soft signal.
   - The farmer's nonce has not reached the server yet: `deferred` with `DELIVERY_NONCE_PENDING: Waiting for the farmer's QR code to sync. Will retry automatically.` The phone keeps the operation without using a retry. After 14 days from the later of the delivery's creation and the scan time, it becomes `DELIVERY_NONCE_MISSING: The farmer's QR code never reached the server for this pickup. Contact support.`
5. GPS: if `gpsPickup` is sent, it must be within 5 km of the listing's location (`DELIVERY_GPS_PROXIMITY: pickup_far`) and inside Ethiopia (latitude 3 to 15, longitude 33 to 48, else `DELIVERY_VALIDATION`). A trucker's pickup without a fix is accepted and writes `PICKUP_NO_FIX` on the trucker (weight 0, review only).
6. The write is conditioned on the version the phone sent. The nonce is marked used for this leg only after that write succeeds, so a refused transition never burns it.

Every pickup since FRD-11 needs the farmer's QR (or its code), whatever the money. Self-pickup confirm additionally always needs GPS (section 3.5).

Sources: server/src/Functions/SyncFunction.cs (update branch nonce section, AwaitHandoffNonce, QrNonceFreshnessDays, QrNonceMaxDeferDays, HandoffPointOutsideEthiopia), server/src/Helpers/GpsProximityRefusal.cs, server/src/Functions/SyncFunction.AbuseFlags.cs (TryRecordPickupWithoutFixAsync)

### 3.4 Evidence stamped with each handoff

With each `pickedUp` and each `delivered`, the server keeps server-only evidence on the delivery (never sent to a party, shown to the admin in dispute evidence):

| Field (pickup / drop-off) | Content |
|---------------------------|---------|
| `pickupGpsStatus` / `dropoffGpsStatus` | Why there is no fix, or what kind: `fix`, `approximate` (Android coarse location), `services_off`, `denied`, `denied_forever`, `timeout` |
| `pickupGpsCapturedAt` / `dropoffGpsCapturedAt` | The fix's own time, if plausible |
| `pickupGpsAccuracyM` / `dropoffGpsAccuracyM` | The fix's accuracy, 0 to 100,000 m |
| `pickupMethod` / `dropoffMethod` | `qr` or `code` |
| `pickupPlatform` / `dropoffPlatform` | `android` or `web` |
| `pickupCapturedAt` | The phone's time of the pickup scan (used by the impossible delivery time rule) |
| `dropoffCapturedAt` | The phone's time of the drop-off operation |

A value that does not pass its check is left out, never refused. "Plausible" means not more than 5 minutes ahead of the server and not older than 30 days.

Sources: server/src/Helpers/HandoffEvidence.cs (Stamps), server/src/Services/TransactionPatternRules.cs (PlausibleCaptureTime, CaptureMaxAhead, CaptureMaxAge)

### 3.5 Self-pickup flow

1. The buyer creates a self-pickup delivery for an order without transport (section 2.1). The farmer gets the `buyer_collecting` notification.
2. On the buyer's phone, the Scan button is held back until the order's money is in escrow.
3. At the farm the farmer shows the QR (or code). The buyer scans it.
4. Before confirming, the buyer's phone asks for the device lock (fingerprint or phone PIN). A phone without a lock screen goes on with a logged warning.
5. GPS is mandatory: no fix gives `DELIVERY_GPS_PROXIMITY: self_pickup_no_fix`; a listing without a registered location gives `self_pickup_no_farm_point`; more than 5 km from the listing gives `self_pickup_far`. On the phone, Confirm stays off without a fix and offers "Try location again".
6. One scan takes the delivery from `pending` straight to `delivered`, and the order to `delivered`. A self-pickup has no pickup photo, no trucker, no trip and no live trip.

Sources: server/src/Functions/SyncFunction.cs (selfPickupDirectDeliver, self-pickup GPS checks), mobile/lib/features/delivery_verification/presentation/screens/delivery_detail_screen.dart (self-pickup scan gate), mobile/lib/features/delivery_verification/presentation/screens/qr_scan_screen.dart, server/src/Services/NotificationRules.cs (DeriveDelivery)

### 3.6 Arrival check-ins and the pickup judgement (flag `pickupClassification`)

Behind `pickupClassification` (env `PICKUP_CLASSIFICATION_ENABLED`, off in dev, staging and prod) and only with `COMMITMENTS_ENABLED`. With it off, the `handoff_check_in` entity is unsupported for the pickup kinds.

When on, an order that becomes `accepted` is stamped for judgement, with the listing's point as it was then. Two check-ins (sync entity `handoff_check_in`, id `{orderId}#{kind}`) are taken:

| Kind | Sent by | Opens | GPS |
|------|---------|-------|-----|
| `arrived_pickup` ("I have arrived") | Order's trucker; on self-pickup the buyer | 24 hours before the pickup day | Required, within 5 km of the farm (`CHECKIN_TOO_FAR` otherwise) |
| `crops_ready` ("Crops are ready") | Order's farmer | 24 hours before the pickup day | Optional; a far fix is kept unmeasured |

The first check-in of each kind is kept with the server's receipt time; a repeat gets the first one's answer. A check-in that arrives after the deadline is kept as late evidence and never counted; if it contradicts the judgement, the order enters the admin queue (`late_pickup_evidence`). A fix the phone flagged as a mock location is kept unmeasured and writes `GPS_MOCKED` (weight 25) on the sender. A fix with accuracy coarser than 1,000 m is kept unmeasured too, with no signal: a farmer no-show resting on such an arrival goes to the admin queue (`unchecked_check_in`). A check-in without an accuracy (older apps) is measured by its distance alone. Error codes: `CHECKIN_VALIDATION`, `CHECKIN_NOT_PARTY`, `CHECKIN_TOO_EARLY`, `CHECKIN_TOO_FAR`, `CHECKIN_NOT_OPEN`, `CHECKIN_TOO_LATE`.

A pickup scan of an order already judged a no-show is refused with `ORDER_DEADLINE_PASSED` and nothing is written. If the scan carries the farmer's real nonce, the order enters the admin queue (`late_pickup_evidence`) and the alarmed log line `ORDER_TRANSPORT_CANCEL_PICKUP_REFUSED` is written, because the goods may have left the farm. The judgement itself runs in the order cron and is described with the order lifecycle.

Sources: server/src/Functions/SyncFunction.HandoffCheckIn.cs, server/src/Helpers/PickupJudgement.cs (constants), infra/lib/config/environments.ts (pickupClassification)

## 4. On the road

After pickup the trucker may tap "Mark In Transit"; it is optional. A check-in 2 km or more from the pickup moves the delivery to `inTransit` automatically (section 7.2). The buyer may confirm straight from `pickedUp`.

The drop-off note and the drop-off point (both on the order) are locked from pickup on:

| Field | Written by | Limit | Read by | Change window |
|-------|-----------|-------|---------|---------------|
| `dropoffNote` (landmark, for example "Merkato, near Anwar Mosque") | Buyer only | 80 user-visible characters, one line, no phone number (`ORDER_CONTACT_IN_TEXT`) | Buyer, farmer, and the trucker once committed on an order whose money is held | Until the delivery is picked up (`ORDER_DROPOFF_NOTE_LOCKED` after) |
| `deliveryLatitude`, `deliveryLongitude` (the order's own drop-off point) | Buyer only | A pair of numbers; nulls clear it | Buyer, farmer, and the trucker while still on the order (asked or committed) and the money is held | Until the delivery is picked up (`ORDER_DELIVERY_LOCATION_LOCKED` after) |

A change from anyone but the buyer is `ORDER_UNAUTHORIZED` with a `ROLE_FORBIDDEN` signal. On a self-pickup order the drop-off point is ignored. The "planned drop-off point" used everywhere in this chapter is the order's own point when it has one, else the trip's destination point.

Sources: server/src/Functions/SyncFunction.DropoffNote.cs, server/src/Helpers/OrderDropoffNote.cs, server/src/Functions/SyncFunction.DeliveryLocation.cs, server/src/Helpers/OrderDeliveryLocation.cs, server/src/Helpers/TripTrack.cs (PlannedDropoff)

## 5. Drop-off

### 5.1 The trucker's drop-off code

1. Right after the trucker's pickup is confirmed, the trucker's phone makes its own drop-off nonce, starting with `d.` (at most 100 characters), with its QR and its nine-digit code.
2. The phone keeps it in encrypted secure storage per trucker and delivery (at most 20 deliveries, entries older than 14 days dropped), because the drop-off may be days later and the app may restart.
3. It registers the nonce with the server (`dropoffQrNonce` update, trucker only, no status in the same update). The server keeps it in the secret table and does not change the delivery version.
4. A registration never replaces a code already stored (another phone's code, or a later one). Only "New drop-off code" (`dropoffQrRenew: true`), after the trucker confirms that any earlier code stops working, replaces it.
5. Registration is taken only while the delivery is `pickedUp` or `inTransit`. While the server still sees `pending` it is `deferred`; after 14 days it is refused. If no farmer's nonce is on record, the answer says `DROPOFF_CODE_NOT_STORED` and the drop-off keeps the old rule (farmer's nonce). If another code stands: `DROPOFF_CODE_SUPERSEDED`.

At the drop-off the trucker taps "Show drop-off QR". The buyer scans it or types its code.

Sources: mobile/lib/features/delivery_verification/data/services/dropoff_qr_issuer.dart, mobile/lib/features/delivery_verification/data/services/dropoff_handoff_store.dart (maxDeliveries, maxAge), server/src/Functions/SyncFunction.cs (StoreDropoffNonceAsync, DropoffNoncePrefix, DropoffNonceMaxLength)

### 5.2 The buyer's confirm of receipt

1. The buyer opens the delivery (status `pickedUp` or `inTransit`) and taps Scan QR (Delivery).
2. The phone reads the QR or checks the typed code's check digit, captures GPS (the Confirm button waits at most 30 seconds; the capture itself stops after 15 seconds), and offers the optional drop-off photo.
3. The phone asks for the device lock (fingerprint or PIN) because this confirm releases money.
4. On the server, only the buyer may set `delivered` (`DELIVERY_UNAUTHORIZED: Only the buyer can confirm delivery.`).
5. The nonce check is as for the pickup, against the trucker's drop-off nonce when one is stored, else against the farmer's nonce. Extra drop-off cases:
   - A `d.` drop-off QR whose nonce has not reached the server yet: `deferred` (`Waiting for the trucker's drop-off QR code to sync`), refused after 14 days.
   - A `d.` QR that differs from the stored code and was scanned after that code was stored waits up to 6 hours for a renewal made offline, then counts as a mismatch. The phone keeps retrying a mismatch, so a renewal that syncs later still confirms.
   - Expired: `DELIVERY_NONCE_EXPIRED: QR code has expired. Ask the trucker for a new drop-off code.`
   - No nonce on record at all: a delivery that carries money is deferred and then refused (`DELIVERY_NONCE_MISSING: QR verification could not be completed for this payment.`); an unpaid (cash) delivery is let through. If the money check itself fails, the operation is deferred (`DELIVERY_NONCE_PENDING: The payment check could not be completed.`) and the alarmed line `QR_GATE_UNDECIDED` is logged.
6. GPS: if `gpsDropoff` is sent it must be within 5 km of the nearer of the trip's destination point and the order's own drop-off point (`DELIVERY_GPS_PROXIMITY: dropoff_far`). With neither point, it is not checked. For a trucker delivery the drop-off GPS is otherwise optional.
7. On success: `confirmedAt` is stamped, the order follows to `delivered`, the escrow gets `deliveryConfirmedAt` and a dispute window ending 48 hours later (plus any payout delay), and the trip may complete. If the escrow was already disputed, the delivery and order follow to `disputed` instead. If the escrow stamp fails, the delivery stays confirmed, the alarmed token for escrow stamp failures is logged, and the hourly order-money sweep retries (chapter 06).
8. After a successful confirm, the fraud checks of section 7.5 run.

Sources: server/src/Functions/SyncFunction.cs (update branch nonce and GPS sections, DropoffRenewalWaitHours, DropoffDistanceForConfirmAsync, HasDeliveryEscrowAsync, StampEscrowDeliveryConfirmedAsync), mobile/lib/features/delivery_verification/presentation/screens/qr_scan_screen.dart (gpsWaitCap), mobile/lib/features/delivery_verification/data/delivery_constants.dart (gpsCaptureTimeout)

### 5.3 What releases money

The buyer's confirm (or the system's T9 confirm) only stamps the escrow. Nothing is paid at that moment. The farmer, and the trucker's transport leg, are paid by the escrow cron after the 48 hour dispute window and any payout delay, if no dispute was raised. See chapter 06 for the release, the payout delay, holds and refunds.

Sources: server/src/Functions/SyncFunction.cs (StampEscrowDeliveryConfirmedAsync)

### 5.4 Disputes after delivery

Any party may dispute a `delivered` delivery within 48 hours of `confirmedAt` (`DELIVERY_DISPUTE_EXPIRED` after). The app offers the Raise Dispute button to the farmer and the buyer only, though the server also accepts it from the trucker. The reason is 1 to 500 characters. The escrow is frozen before anything is written; a freeze that is refused writes nothing and the phone is told why. A dispute at or above the step-up threshold needs the password again (`AUTH_040`). A second dispute on an already disputed delivery finishes the freeze and order mirror without writing the delivery again. Admin decisions on disputes are in chapter 06.

Sources: server/src/Functions/SyncFunction.cs (disputed case, FreezeBeforeDeliveryDisputeAsync, RepeatDeliveryDisputeAsync), mobile/lib/features/delivery_verification/presentation/screens/delivery_detail_screen.dart

### 5.5 The trucker's drop-off check-in and arrival photo (flag `dropoffClassification`)

Behind `dropoffClassification` (env `DROPOFF_CLASSIFICATION_ENABLED`, off in dev, staging and prod) and only with `COMMITMENTS_ENABLED`. With it off, the `arrived_dropoff` kind and the `arrival` photo type do not exist.

When on, the order's first move out of `accepted` after a trucker's pickup stamps it: `dropoffJudgement: pending`, the deadline T8 (pickup time plus `delivery-overdue-hours`, default 72 hours, never earlier than now plus 24 hours), and the order's own drop-off point and the trip's destination point as they were at pickup.

The trucker's drop-off check-in (sync `handoff_check_in`, id `{orderId}#arrived_dropoff`, the "Arrived at drop-off" action):

1. Only the order's trucker, and not on a self-pickup (`CHECKIN_NOT_PARTY`).
2. Only on a stamped order (`CHECKIN_NOT_OPEN`), while the delivery is `pickedUp` or `inTransit`.
3. The arrival photo must already be attached (`CHECKIN_PHOTO_REQUIRED: Take the arrival photo first, then check in at the drop-off.`).
4. GPS within 5 km of the nearest stamped drop-off point. Farther: `CHECKIN_TOO_FAR`, and the first such attempt is kept as server-only evidence (`dropoffAttempt`). With no point to measure against, the check-in is kept unmeasured.
5. The first check-in is kept with the server's receipt time. It moves the next deadline from T8 to T9 (receipt plus `silent-buyer-hours`, default 48 hours).
6. A check-in received after T8 is kept as late evidence and never counted, until an admin decides the dispute (`CHECKIN_TOO_LATE`).
7. A mocked fix is kept unmeasured, so T9 never auto-confirms on it, and writes `GPS_MOCKED` on the trucker.
8. A fix with accuracy coarser than 1,000 m is kept unmeasured too (no signal), so T9 opens a `silent_buyer` dispute instead of confirming.

Sources: server/src/Functions/SyncFunction.DropoffCheckIn.cs, server/src/Helpers/DropoffJudgement.cs (PickupStamp, LateStampGrace, PhotoRequiredCode), server/src/Helpers/OrderTimings.cs

### 5.6 Auto-confirm and system disputes (T8 and T9)

Run by the order cron's `commitment_deadlines` action, every 15 minutes, only with `dropoffClassification` and `COMMITMENTS_ENABLED` on. Each due time has a settle margin of 1 minute.

| Case | Outcome |
|------|---------|
| T8 passed, no counted drop-off check-in, no out-of-range attempt | Escrow frozen; order and delivery `disputed` with reason `delivery_overdue`; alarmed log line; with `reputationPenalties` on, `DELIVERY_OVERDUE` on the trucker |
| T8 passed, no check-in, but an out-of-range attempt by T8 | Frozen and `disputed` with reason `dropoff_out_of_range`; no reputation event; an admin decides |
| T9 passed, check-in measured within 5 km, arrival photo attached, trucker neither `low` nor `restricted`, escrow plainly held | Delivery confirmed by the system (`autoConfirmedAt`), order `delivered`, escrow stamped as for a buyer's confirm |
| T9 passed, anything above missing | Frozen and `disputed` with reason `silent_buyer`; no reputation event |
| Money can be neither frozen nor confirmed | Nothing moves; the order enters the admin queue and is stamped `queued`; the buyer, farmer and trucker are told once that the delivery is under review |
| A party confirmed or disputed first | The judgement is closed (`closed`) |

An admin may move T8 once, 1 to 48 hours later, when the trucker reported a breakdown (chapter 04, section 15.6). The order is then judged at the new T8 as any other, and the buyer can report the goods as not delivered only from the new T8.

After the system's confirm or dispute of the trip's last delivery on the road, the trip becomes `delivered` as after a party's (section 2, trip completion). It runs right after the delivery write, so a lost order write does not keep the trip `inTransit`, and again on the next run that finishes such a lost order write.

The buyer is told when the trucker checks in (`delivery_arrived`) and again 6 hours (`reminder-lead-hours`) before T9 (`delivery_confirm_reminder`). The reminder is skipped when the delivery has already left `pickedUp` or `inTransit` and the order has not followed yet; the order then follows it (chapter 04, section 9.2). The hours are read from the order timings parameter (`ORDER_TIMINGS_PARAM_PATH`); `delivery-overdue-hours` and `silent-buyer-hours` are never below 24 hours. After lowering `silent-buyer-hours` or raising `reminder-lead-hours`, follow "Changing a timing" in chapter 04, section 12.1.

Sources: server/src/Functions/OrderCronFunction.DropoffJudgement.cs (CompleteTripAsync, RemindSilentBuyerAsync, DeliveryOffTheRoadAsync), server/src/Helpers/DropoffJudgement.cs (Decide, Due, ReminderDueAt), server/src/Helpers/OrderTimings.cs (defaults, DropoffFloor), server/src/Helpers/PickupJudgement.cs (SettleMargin), infra/lib/stacks/api-stack.ts (OrderCronCommitments rule)

## 6. Delivery photos

### 6.1 Who takes which photo

| Photo type | Taken by | When | Required? |
|------------|----------|------|-----------|
| `pickup` | Trucker | At the pickup scan | No. The handoff can be confirmed without it. A self-pickup has none. |
| `dropoff` | Buyer | At the drop-off confirm, or the self-pickup confirm | No |
| `arrival` | Trucker | At the drop-off, before the drop-off check-in | Required for the drop-off check-in. Exists only with `dropoffClassification` on. |

The farmer takes no photo. Every party of the delivery, and the admin, can see all of them.

### 6.2 Limits

| Rule | Value | Source |
|------|-------|--------|
| Largest file | 200 KiB (204,800 bytes), signed into the upload and checked again at attach | `DeliveryPhotoKeys.MaxBytes` |
| Types | `image/webp` (the phone) or `image/jpeg` (the browser) | `ExtensionByContentType` |
| Phone compression | WebP, at most 800 px wide, quality 75; then quality 60; last try 640 x 480 at quality 45; still too big: the photo is dropped | delivery_constants.dart |
| Upload link lifetime | 15 minutes (900 seconds) | `DeliveryFunction.PresignedUrlExpirySeconds` |
| View link lifetime | 15 minutes | `DeliveryPhotoKeys.ViewUrlLifetime` |
| Photos per handoff | One. The first photo is kept; evidence is never replaced (`DELIVERY_PHOTO_EXISTS`) | |

### 6.3 Upload and attach

1. The phone asks `POST /deliveries/{id}/photos` with the type, the size and the content type. Only the photo's taker may ask (`403 DELIVERY_UNAUTHORIZED`). Someone who is no party to the delivery also writes a `ROLE_FORBIDDEN` fraud signal; a party asking for another party's photo does not. A cancelled delivery answers `409 DELIVERY_PHOTO_REFUSED`. An arrival photo outside `pickedUp`/`inTransit` (and not late evidence) answers `409 DELIVERY_PHOTO_REFUSED`. A size out of range is `400 DELIVERY_PHOTO_TOO_LARGE`.
2. The server answers a signed upload link to the key `uploads/photos/{deliveryId}/{type}-{ms}.{webp|jpg}`. The phone uploads straight to storage.
3. The phone then sends the sync operation `delivery_photo` (id `{deliveryId}#{type}`, data `{"photoRef": key}`).
4. The server checks the taker, that the object exists (`DELIVERY_PHOTO_MISSING`), its size and type, and that the handoff it belongs to is on the row. If the handoff has not reached the server yet, the photo waits (`deferred`).
5. Before writing, the server copies the photo at the exact version it saw to a kept key under `evidence/photos/`, which no expiry rule touches. The delivery records the photo, its storage version, and the kept copy. The delivery version does not move, so this never conflicts with other phones.

Every refusal starts with `DELIVERY_PHOTO_` and is final, with one exception: on `DELIVERY_PHOTO_MISSING` (the upload expired before the attach) a phone that still keeps the file uploads it once more under a new key. A storage or table failure is `deferred` (`DELIVERY_PHOTO_PENDING`) and retried without using a retry.

Late evidence: on a system dispute (T8 or T9) that no admin has decided yet, the trucker's arrival photo and the buyer's drop-off photo are still accepted and marked late (`arrivalPhotoLateAt`, `dropoffPhotoLateAt`). The admin sees them marked "attached late". On any other disputed delivery without the handoff, the photo is refused.

### 6.4 Storage and retention

Photos live in the uploads bucket (S3-managed encryption, public access blocked, versioned). Under `uploads/photos/` an expiry rule (current versions 30 days, older versions 1 day) exists but is disabled in every environment (`deliveryPhotoUploadExpiry: false`). It must only be turned on after the one-off order-cron action `backfill_delivery_photo_copies` has copied older photos to `evidence/photos/` in that environment. There is no archive tier for photos. Photo reads sign the kept copy when the row records one, else the upload key.

Sources: server/src/Functions/DeliveryFunction.cs (HandleUploadPhotoAsync), server/src/Functions/SyncFunction.DeliveryPhoto.cs, server/src/Helpers/DeliveryPhotoKeys.cs, server/src/Helpers/DeliveryPhotoUrls.cs, server/src/Helpers/DropoffJudgement.cs (TakesArrivalPhoto, TakesLateDropoffPhoto), server/src/Services/DeliveryPhotoCopyBackfill.cs, infra/lib/stacks/database-stack.ts (UploadsBucket), infra/lib/config/environments.ts (deliveryPhotoUploadExpiry), mobile/lib/features/delivery_verification/data/delivery_constants.dart, mobile/lib/features/delivery_verification/data/services/delivery_photo_sync_preflight.dart

## 7. Location, GPS evidence and the live trip

### 7.1 The trucker's check-ins (sending side)

Consent. At a trip's first pickup scan the trucker's phone asks "Share where the truck is?". The sheet says who sees it (the buyer and farmer of each order on this trip, each only for their own order; other truckers and buyers browsing trips never see it), how often, when it stops, and the data use (about 170 KB a day). A Settings default decides what happens without asking: ask (default), share without asking, or scans only (records `declined`). The answer is per trip; the phone remembers at most 20 trips.

| Event | Rule (phone) |
|-------|-------------|
| First check-in | At once after the trucker agrees (`source: start`) |
| Regular | 60 minutes after the last check-in of any source (`hourly`) |
| Near a stop | Every 15 minutes while the last check-in is within 10 km of an undelivered drop-off (`near_stop`) |
| QR scan | Each scan records one (`scan`), also in "scans only" mode |
| Manual | "Check in now" (`manual`), "I've arrived" (`arrived`) |
| Fix timeout | 60 seconds; a missed slot is skipped, never retried in a loop |
| Pause | 15 minutes, 30 minutes, 1 hour, or overnight until 06:00 Ethiopia time (offered only while it fits in 18 hours) |
| Stop | When every delivery of the trip is delivered, cancelled or disputed, the trip is delivered or cancelled, the server answers `LOCATION_SHARING_ENDED`, or the trucker taps Stop sharing |

On Android the check-ins run in a foreground service with a visible notification ("Sharing trip location"). The phone sends coordinates at 5 decimals, accuracy in whole metres, and `mocked: true` when the platform flagged the fix as a mock location. If more than 24 check-ins wait unsent, the queue keeps at most one fix per trip and clock hour (the first after consent, then a QR scan, then I've arrived, Check in now, near a stop, hourly) and keeps every sharing event.

Sources: mobile/lib/features/live_trip/domain/check_in_engine.dart, mobile/lib/features/live_trip/domain/check_in_rules.dart (CheckInCadence), mobile/lib/features/live_trip/domain/sharing_state.dart, mobile/lib/features/live_trip/presentation/widgets/pause_sheet.dart, mobile/lib/shared/l10n/app_en.arb (liveTripConsent*), mobile/lib/core/sync/location_ping_rules.dart

### 7.2 Check-in ingest (server)

Sync entity `location_ping`, create only, id `{tripId}#{capturedAt in epoch ms}`. Rules:

| Rule | Value | Answer when broken |
|------|-------|--------------------|
| Who | Only the trip's trucker (a missing trip gets the same answer) | `LOCATION_NOT_TRUCKER` |
| Kinds | `fix`, `paused`, `resumed`, `declined` | `LOCATION_VALIDATION` |
| Sources (fix) | `hourly`, `scan`, `near_stop`, `manual`, `arrived`, `start` | `LOCATION_VALIDATION` |
| Latitude, longitude (fix) | 3 to 15, 32.5 to 48.5 | `LOCATION_VALIDATION` |
| Accuracy (fix) | 0 to 5,000 m | `LOCATION_VALIDATION` |
| Pause length | After `capturedAt`, at most 18 hours | `LOCATION_VALIDATION` |
| Capture time | At most 2 minutes in the future, at most 7 days old | `LOCATION_STALE` |
| Rate | At most 20 fixes per trip per clock hour (UTC) | `LOCATION_RATE_LIMITED` |
| Active trip | A delivery on the trip is `pickedUp`/`inTransit`, or left the road after the capture time | Not yet picked up: `deferred` (`LOCATION_NOT_ACTIVE`); all ended before capture: `LOCATION_SHARING_ENDED` |

A repeat of the same capture time and kind is an idempotent success. Coordinates are stored at 4 decimals (about 11 m). Rows go to the `trip-locations` table only, never onto the trip row (which every buyer can browse). Each row expires 60 days after its capture time (TTL attribute `expiresAt`). If the table is not configured, the answer is an unprefixed error the phone retries.

Effects of a new fix (never of a repeat or a sharing event). They never move money and never fail the ingest:

| Effect | Rule | Accuracy needed |
|--------|------|-----------------|
| Auto in transit | A `pickedUp` delivery of this trucker moves to `inTransit` at a check-in 2 km or more from its pickup point (its `gpsPickup`, else the listing's point), captured at or after `pickedUpAt`. Audited as the system, `source=check_in`. The order follows to `in_transit`. | 1,000 m or better |
| Truck nearby | A delivery on the road with no `nearbyNotifiedAt`, at a check-in within 5 km of its planned drop-off point: stamped once with the distance (1 decimal) and the minutes to the start of the arrival window (multiple of 5). The stamp sends the buyer `truck_nearby`. | 1,000 m or better |
| `GPS_JUMP` (weight 10) | This fix and the trip's precise fix just before or after it are more than 1 km apart at over 130 km/h | 1,000 m or better, both fixes |
| `GPS_MOCKED` (weight 25) | The phone flagged the fix as a mock location | Any |

Fraud signals from check-ins are written on the trucker with the trip as entity, at most one row per user, type and hour.

Sources: server/src/Functions/SyncFunction.LocationPing.cs, server/src/Helpers/LocationPingRules.cs, server/src/Functions/SyncFunction.CheckInEffects.cs, server/src/Helpers/CheckInEffects.cs, infra/lib/stacks/database-stack.ts (TripLocationsTable)

### 7.3 Mocked locations and coarse fixes

A "mocked" fix is one the phone's platform flagged (`Position.isMocked`; always false on web). Everywhere the platform treats it as unmeasured evidence:

| Where | Effect of `mocked: true` |
|-------|--------------------------|
| Road check-in | Stored and drawn, `GPS_MOCKED` on the trucker, but never counted as evidence for the trucker GPS anomaly rule (7.5) |
| Arrival check-in at pickup | Kept unmeasured; a farmer no-show resting on it goes to the admin queue; `GPS_MOCKED` on the sender |
| Drop-off check-in | Kept unmeasured, so T9 never auto-confirms on it (a `silent_buyer` dispute instead); `GPS_MOCKED` on the trucker |
| Admin trail | Shown with the "Mock location" flag and counted in the summary |
| Admin pickup and drop-off check-in cards | The check-in says "The phone flagged this fix as a mock location: kept, counted as not measured" (chapter 12, section 13.4) |

A "coarse" fix has accuracy worse than 1,000 m (a cell tower guess). It is stored and drawn on the track, but it never moves a delivery, never stamps truck nearby, is skipped for jump checks and for leg speeds, and does not count as GPS evidence. An arrival, crops ready or drop-off check-in with a coarse fix is taken (the 5 km rule is unchanged) but kept unmeasured, like a mocked one, with no fraud signal; the admin pickup and drop-off check-in cards say "The fix was coarser than 1,000 m: kept, counted as not measured".

Sources: server/src/Functions/SyncFunction.HandoffCheckIn.cs (RecordMockedCheckInAsync), server/src/Functions/SyncFunction.DropoffCheckIn.cs, server/src/Helpers/PickupJudgement.cs (Measured, IsCoarse, MeasuredAccuracyM), server/src/Helpers/CheckInEffects.cs (MaxAccuracyM, PreciseEnough), server/src/Helpers/TruckerGpsEvidence.cs (RoadCheckIns), mobile/lib/features/delivery_verification/data/services/gps_capture_service.dart

### 7.4 GPS at the handoffs

| Leg | GPS on the phone | Server rule |
|-----|-----------------|-------------|
| Trucker pickup | Captured at the scan, 15 second timeout, high accuracy | Optional; within 5 km of the listing when sent; inside Ethiopia; none writes `PICKUP_NO_FIX` (weight 0) |
| Buyer drop-off | As above | Optional; within 5 km of the nearer drop-off point when sent |
| Self-pickup | As above; Confirm stays off without a fix | Mandatory, within 5 km of the listing |
| Any typed code on a paid delivery | | Mandatory (`DELIVERY_CODE_GPS_REQUIRED`) |

Sources: server/src/Functions/SyncFunction.cs (GPS proximity validation), mobile/lib/features/delivery_verification/data/services/gps_capture_service.dart, mobile/lib/features/delivery_verification/presentation/screens/qr_scan_screen.dart

### 7.5 GPS fraud checks at delivery

Three checks run after a buyer's `delivered` write. Each is best effort and never fails the confirm.

1. Buyer's `GPS_ANOMALY` (weight 25): the stored pickup point against the buyer's drop-off point, with the trip's woredas. When flagged, `gpsAnomalyFlag` is set on the delivery and the signal is written on the confirming buyer.
2. Trucker's `GPS_ANOMALY`: judged only from the trucker's own phone, never from the buyer's coordinates. Behind `GpsAnomalyOnTrucker`, which follows `reputationPenalties` (env `REPUTATION_PENALTIES_ENABLED`, off in every environment). Self-pickups are skipped.
   - With `dropoffClassification` on and a drop-off check-in for this delivery, that check-in decides: measured within 5 km clears; out of range or unmeasured writes nothing.
   - Otherwise the trucker's road check-ins of the window (pickup to confirm plus 2 minutes) decide. Counted: fixes from `hourly`, `near_stop`, `manual`, `arrived`, accuracy 1,000 m or better, not mocked. The last one must be at most 90 minutes before the confirm, else no evidence and no row.
   - A row is written only when every counted check-in is still at the pickup by the pickup rule, none was within 5 km of the trip's destination or the order's point, and from the last check-in the truck could not have reached the drop-off by the confirm at `FRAUD_MAX_DELIVERY_KMH` (default 120 km/h). A trip without a destination point writes nothing.
   - The window read stops after 4 pages; an incomplete read writes nothing.
3. `IMPOSSIBLE_DELIVERY_TIME` (weight 15), on the trucker:
   - Distance: great circle from the stored pickup scan point to the buyer's drop-off point, at least `FRAUD_DELIVERY_MIN_KM` (default 5 km). A point at (0, 0) skips.
   - Trip time: from the earlier of `pickedUpAt` and the phone's pickup capture time, to the server's `confirmedAt`. No time from the buyer's phone is used.
   - Flagged when the trip time is shorter than distance divided by `FRAUD_MAX_DELIVERY_KMH`.
   - A row is written only if the check still flags after the buyer's point is replaced by the trucker's own point when that is nearer to the pickup: the trucker's drop-off check-in (with `dropoffClassification` on, and not a check-in stored with `mocked: true`), else the trip's destination point. With neither, no row.

Worked example (impossible delivery time). Pickup scan point and drop-off scan 100 km apart. The fastest possible trip at 120 km/h is 100 / 120 hours = 50 minutes. The pickup synced at 09:00 (`pickedUpAt`), but the phone captured the scan at 08:50 (`pickupCapturedAt`).
- Buyer confirms at 09:40: trip time is the larger of 40 and 50 minutes, so 50 minutes. Not shorter than 50: no signal.
- Buyer confirms at 09:35: trip time is the larger of 35 and 45, so 45 minutes. Shorter than 50: flagged. The row is written only if the trip's destination (or the trucker's drop-off check-in) is not much nearer to the pickup than the buyer's point. If the trip destination is 60 km from the pickup, the distance becomes 60 km, the fastest trip 30 minutes, and 45 minutes is plausible: no row.

Sources: server/src/Functions/SyncFunction.cs (GPS fraud detection block, TryRecordDeliveryPatternSignalsAsync, DeliveryTimeHitsAsync, GpsAnomalyOnTrucker), server/src/Functions/SyncFunction.TruckerGpsEvidence.cs, server/src/Helpers/TruckerGpsEvidence.cs (Freshness, MaxWindowPages, RoadSources, Judge), server/src/Services/TransactionPatternRules.cs (ImpossibleDeliveryTime, BoundedDropoff, TransactionPatternSettings.Default), server/src/Services/FraudDetectionService.cs (SignalWeight)

### 7.6 The buyer's and farmer's tracking view

Endpoint `GET /deliveries/{id}/track`, for the delivery's three parties only. Anyone else, and an unknown or deleted delivery, gets `404 DELIVERY_NOT_FOUND`. A read failure gives `500 TRACK_UNAVAILABLE` ("The live trip is unavailable right now. Try again later.").

The app shows the live trip only to the buyer and the farmer of a trucker delivery. The trucker uses their own trip mode screens instead. Self-pickups have no live trip.

| Phase | Delivery status | `sharing` | What is returned |
|-------|-----------------|-----------|------------------|
| Not started | `pending` (or picked up without a readable `pickedUpAt`) | `not_started` | Planned pickup point and drop-off point, the drop-off note. Nothing of the truck, no other stops. |
| On the road | `pickedUp`, `inTransit` | `live`, `paused` (with `pausedUntil`), or `declined` | Every fix from pickup to now (plus 2 minutes of clock skew), the last fix with its accuracy, pauses, pickup and drop-off points, other orders' stops, the arrival window and the distance left |
| Ended | `delivered`, `cancelled`, `disputed` | `ended` | A summary only: distance driven, duration in minutes, number of fixes, the pickup time and the note. No coordinates at all. |

Privacy limits:

| Data | Precision or limit |
|------|-------------------|
| Truck positions, pickup and drop-off points (parties) | 3 decimals (about 110 m) |
| Other orders' stops on the same truck | 2 decimals (about 1 km), planned points only (never where the truck really stopped), unnamed, only stops not yet done or done after this delivery's pickup, never cancelled ones |
| Fixes before this delivery's pickup | Never returned |
| Sharing events | Whole trip (a decline is given once per trip) |
| Drop-off note | Only to the buyer, the farmer and a committed trucker |
| Order's drop-off point | Only to callers allowed to read it (section 4), else the trip's destination |
| Admin trail | 4 decimals (as stored) |

The arrival window (server):

1. Distance left = great circle from the last fix to the drop-off point, times 1.3.
2. Speed = median of the last up to 3 legs, clamped to 20 to 60 km/h; 40 km/h with a single fix.
3. Travel = distance left / speed, plus 20 minutes for each other undelivered stop nearer to the truck than this drop-off.
4. Centre = last fix time (or the end of a running pause, if later) plus travel.
5. Half-width = 10 minutes plus a quarter of the last fix's age, at most 90 minutes.
6. Both ends rounded to 5 minute marks; the start never before now (rounded up); the window at least 10 minutes wide.
7. No window without a fix or without a drop-off point.

Worked example. Last fix at 10:00, 30 km from the drop-off in a straight line, so 39 km by road. The last three legs ran at 36, 48 and 42 km/h, so the speed is 42 km/h. Travel is 39 / 42 x 60 = about 56 minutes, plus 20 minutes for one other stop nearer to the truck: about 76 minutes. Centre about 11:16. It is now 10:20, so the fix is 20 minutes old: half-width 10 + 5 = 15 minutes. The buyer sees "11:00 to 11:30" and 39.0 km left.

What the app does with it:

| Rule | Value | Source |
|------|-------|--------|
| Automatic refresh | At most every 5 minutes while the screen is visible; stops after an `ended` answer or a 404 | track_poller.dart (trackPollInterval) |
| Freshness chip | Fresh under 20 minutes, normal 20 to 75, late over 75, plus paused, scans only, ended (counted on the phone's clock) | track_freshness.dart |
| Halo around the truck | 2 km plus 40 km per hour of age, at most 60 km; none when paused or ended | track_freshness.dart |
| "Arriving" | Within 5 km of the drop-off, or the buyer got `truck_nearby` | live_trip_rules.dart (arrivingWithinKm) |
| Offline | The last good answer per user and delivery is kept on the phone and shown offline | track_snapshot_store.dart |

Sources: server/src/Functions/DeliveryFunction.cs (HandleTrackAsync), server/src/Helpers/TripTrack.cs (PhaseOf, Build, ArrivalWindow, SpeedKmh, StopsOf, PartyDecimals, OtherStopDecimals), mobile/lib/features/live_trip/domain/live_trip_rules.dart, mobile/lib/features/live_trip/domain/track_poller.dart, mobile/lib/features/live_trip/domain/track_freshness.dart, mobile/lib/features/live_trip/data/track_snapshot_store.dart

### 7.7 Retention of location data

| Data | Kept | Configured in |
|------|------|---------------|
| Trip check-ins and sharing events (`trip-locations` table) | 60 days after capture (DynamoDB TTL on `expiresAt`) | `LocationPingRules.Retention`, database-stack.ts |
| Check-ins on the trucker's phone | Pruned at sign-in after 60 days | `CheckInEngine.retention` |
| Delivery handoff points (`gpsPickup`, `gpsDropoff`) | On the delivery row, no expiry | |
| QR secrets (`delivery-qr-secrets` table) | Valid 14 days; row removed by TTL 30 days after the last write | `QrNonceFreshnessDays`, `DeliveryQrSecretRepository.TtlDays` |
| Track snapshots and kept drop-off codes on the phone | Deleted on explicit sign-out or account deletion, never on a lapsed session | sign_out_forgetter.dart |

Sources: server/src/Helpers/LocationPingRules.cs (Retention, ExpiresAt), infra/lib/stacks/database-stack.ts (TripLocationsTable, DeliveryQrSecretsTable), server/src/Data/DeliveryQrSecretRepository.cs (TtlDays), mobile/lib/features/live_trip/domain/check_in_engine.dart (retention), mobile/lib/features/live_trip/sign_out_forgetter.dart

## 8. Admin tools

All three tools require the admin group (Cognito group claim). Anyone else gets `403 ADMIN_001`.

### 8.1 Delivery and photos in the transaction view

Page: Transactions, then a transaction (`GET /admin/transactions/{orderId}`). The delivery card shows the delivery status, the pickup location and time, the drop-off location and time, and the Pickup photo, Drop-off photo and (when present) Arrival photo, each openable full size. The admin sees phone numbers here, unlike the parties. Photo links are signed for 15 minutes; a signing failure leaves them off without failing the page. A late-attached arrival photo appears in the timeline as "Arrival photo attached late (evidence)".

The dispute page has a Photos tab and a Timeline tab with the handoffs (QR scan or typed code, who, when) and, for an order the drop-off judgement covers, the "Drop-off check-in" card ("No check-in" when the trucker never checked in), also on the transaction page (the fix, the distance to the nearest drop-off point, the sender, and whether it was late, out of range, mocked or coarser than 1,000 m).

Sources: server/src/Functions/AdminFunction.DeliveryPhotos.cs, admin/src/pages/TransactionDetailPage.tsx, admin/src/components/disputes/EvidenceTabs.tsx, admin/src/i18n/en.json (transactions.*)

### 8.2 Trip trail (dispute evidence)

Page: Disputes, then a dispute, then the "Trip trail" tab. Endpoint `GET /admin/deliveries/{id}/trail` (read only). Unknown or deleted delivery: `404 ADMIN_018`. Tables not configured: `503 ADMIN_004`.

The window runs from the delivery's pickup to its delivery (or cancel), or to now while it is on the road. Before pickup, and for a self-pickup, the lists are empty.

| Part | What it shows |
|------|---------------|
| Map | Pickup and drop-off QR scan points, check-ins, coarse check-ins, impossible jumps, mock locations |
| Check-ins table | Time, place (4 decimals), the leg since the last check-in (km, minutes, km/h), notes: impossible jump, coarse (about N m), mock location, sent late (received more than 15 minutes after capture), the source |
| Pauses | Each pause by the driver |
| Gaps | Stretches of more than 90 minutes without a check-in, paused time left out |
| Stops off the stop list | Pauses more than 5 km from every planned stop of the trip and every QR scan |
| Summary ("What the trail says") | Shared the whole way, or with gaps, or declined; jumps (over 130 km/h); fastest leg; mocked, coarse and late counts; pauses; distance and duration |

The page reminds the admin: "The trail shows where the truck was, not what it carried. Weigh it with the photos, weights and messages."

Sources: server/src/Functions/AdminFunction.Trail.cs, server/src/Helpers/AdminTrail.cs (GapMinutes, LateMinutes, AwayFromScansKm, AdminDecimals), admin/src/components/trail/TripTrailTab.tsx, admin/src/components/trail/TrailMap.tsx, admin/src/i18n/en.json (trail.*)

### 8.3 Cancel a delivery after pickup

Use it when the goods were picked up and will not reach the buyer, after the money behind the delivery has been decided. Endpoint `POST /admin/deliveries/{id}/cancel` with `{reason, expectedVersion}`.

In the console (Transactions, a transaction, the delivery card):

1. The "Cancel delivery" button shows only for a delivery that is `pickedUp` or `inTransit`.
2. While the order's escrow is not `completed`, `cancelled` or `refunded`, the page says to decide the money first (a dispute verdict, which cancels the delivery itself, or the override refund) and offers no button.
3. The admin writes the reason (10 to 500 characters, kept in the audit trail), taps Review, then "Yes, cancel the delivery". It cannot be undone.

Server preconditions, in order:

| Check | Refusal |
|-------|---------|
| Reason 10 to 500 characters after trimming | `400 DELIVERY_ADMIN_CANCEL_INVALID` (field `reason`) |
| `expectedVersion` given and above 0 | `400 DELIVERY_ADMIN_CANCEL_INVALID` (field `expectedVersion`) |
| Delivery exists, not deleted | `404 ADMIN_018` |
| Same request again (already admin-cancelled from this version) | `200` with `alreadyCancelled: true`, nothing written |
| Version equals the page's version | `409 DELIVERY_ADMIN_CANCEL_CHANGED` |
| Delivery is `pickedUp` or `inTransit`, or `pending` when its order row is missing | `409 DELIVERY_ADMIN_CANCEL_NOT_ALLOWED` (pending: any party can cancel; delivered or disputed: use the dispute verdict) |
| Order is `pickup_confirmed`, `in_transit`, `dispute_resolved`, `cancelled` or `rejected`, or its row is missing | `409 DELIVERY_ADMIN_CANCEL_NOT_ALLOWED` (an order still `accepted` must catch up with its delivery first) |
| Order row missing: at least one escrow behind the delivery is found | `409 DELIVERY_ADMIN_CANCEL_NOT_ALLOWED` (nothing shows its money is settled) |
| Every escrow of the order and of the delivery is `completed`, `cancelled` or `refunded` | `409 DELIVERY_ADMIN_CANCEL_MONEY_HELD` |
| Nothing changed between the reads and the write | `409 DELIVERY_ADMIN_CANCEL_CHANGED` |

Effects, in one transaction: the delivery becomes `cancelled` with `cancelReason: admin_cancelled`, `cancelledAt` and version plus one, and a transaction-audit row `admin_delivery_cancelled` with the admin, the order status, every escrow checked and the reason. Nothing else moves: no money, no order status, no trip booking, no listing stock. The order keeps the cancelled delivery in its slot, so it can never get a new delivery. After the cancel no handoff, check-in or drop-off code can act on the delivery. The buyer, the farmer and the trucker (no trucker on a self-pickup) are told `delivery_cancelled`, once (chapter 10).

A delivery whose order is missing: a `settle_as_is` verdict (chapter 07, section 3.4) settles the money and leaves the delivery as it was, `pending` (a `buyer_wins` refunded with the goods still at the farm), `pickedUp` or `inTransit`. The dispute page shows "The order of this delivery cannot be found, so the delivery is still open" and a "Cancel delivery" button under the dispute's details, once the dispute's escrow is `completed`, `cancelled` or `refunded`. The same endpoint cancels it; there is no order to check, the audit row says `orderStatus=missing`, and the answer says "The delivery is cancelled. Its order is missing and its money was already settled." A `pending` one tells nobody (its goods never left the farm); a `pickedUp` or `inTransit` one tells its parties `delivery_cancelled` as above.

Sources: server/src/Functions/AdminFunction.DeliveryCancel.cs, server/src/Helpers/AdminDeliveryCancel.cs, admin/src/components/transactions/CancelDelivery.tsx, admin/src/lib/deliveryCancel.ts, admin/src/i18n/en.json (cancelDelivery.*, errors.DELIVERY_ADMIN_CANCEL_*)

## 9. Offline behaviour

### 9.1 Mobile (Android)

| Action | Offline? | How it syncs |
|--------|----------|--------------|
| Show the farmer's QR and its typed code | Yes, fully | The nonce is queued and sent when online |
| Scan a QR or type a code | Yes (the phone checks structure and the check digit only) | The confirm is written locally and queued; the server decides later |
| Capture GPS | Yes (GPS needs no network) | Sent with the confirm |
| Take a photo | Yes | Kept as a file; uploaded by the queue before its attach operation, once |
| Show the trucker's drop-off QR | Yes, kept in secure storage | Registration queued behind the pickup |
| Check-ins | Yes | Queued with their real capture time; accepted up to 7 days old |
| Track view (buyer, farmer) | Last good answer shown | Refreshed when online |

All delivery writes go to the phone's local database first, then to the sync queue. Conflict and wait cases:

- A pickup scanned before the farmer's nonce synced waits (`deferred`) up to 14 days, without using retries.
- A photo waits until its handoff is on the server. If the server never knew the delivery and none of its operations still waits on the phone, the photo is given up after a grace period; after repeated refused uploads it is given up too.
- A version conflict answers with the server's row, and the phone takes it (server wins). A phone whose queued pickup lost a race is told the stored state.
- A check-in sent before the pickup reached the server is `deferred` (`LOCATION_NOT_ACTIVE`) and re-queued. When a pickup is refused for good, the phone is told, so its trip's check-ins do not keep waiting as `deferred` for 7 days.
- A `LOCATION_*` refusal is final and silent; `LOCATION_SHARING_ENDED` also stops sharing for that trip.
- If more than 24 check-ins wait, they are thinned to one fix per trip and hour (section 7.1).

### 9.2 Web app differences

| Area | Web behaviour |
|------|---------------|
| Delivery writes | Sent straight to the server; no local database, no queue |
| Photos | Uploaded at once as JPEG; the browser shows the preview from memory |
| GPS | Browser location; never flagged as mocked; no approximate-location check |
| Check-ins | Only while the page is visible, plus the manual actions; no background. Waiting pings are kept in memory and lost on reload |
| Track view | Every read tries the network; a network error shows the snapshot kept in the browser's storage |
| Drop-off code | Kept in the browser's storage; registration result known at once |

Sources: mobile/lib/features/delivery_verification/data/repositories/delivery_repository.dart, mobile/lib/features/delivery_verification/data/repositories/web_delivery_repository.dart, mobile/lib/features/delivery_verification/data/services/delivery_photo_sync_preflight.dart, mobile/lib/core/sync/sync_executor.dart, mobile/lib/features/live_trip/web_check_in_engine.dart, mobile/lib/features/live_trip/data/web_location_ping_repository.dart, mobile/lib/features/live_trip/data/repositories/web_track_repository.dart, mobile/lib/features/delivery_verification/data/delivery_constants.dart

## 10. Notifications for delivery events

Sent from the database streams in the recipient's language (English, Amharic, Afaan Oromoo; Amharic when unknown). The actor is never told of their own action, except the buyer's `delivered`, which opens their 48 hour window.

| Type | Trigger | Recipient | English title / body |
|------|---------|-----------|----------------------|
| `delivery_scheduled` | Trucker delivery created | Buyer, farmer | "Transport arranged" / "Trucker {trucker} will carry the order of {qty} {crop}. Pickup: {pickup}." |
| `buyer_collecting` | Self-pickup delivery created | Farmer | "Buyer is coming" / "Buyer {buyer} will collect the order ... Please have the crops ready." |
| `picked_up` | Order to `pickup_confirmed` | Buyer | "Crops picked up" / "Your order ... was picked up from the farmer." |
| `handoff_recorded` | Order to `pickup_confirmed` | Farmer | "Handoff recorded" / "... You are paid after the buyer receives the crops." |
| `in_transit` | Order to `in_transit` | Buyer | "On the way" / "Your order ... is on the way to you." |
| `truck_nearby` | `nearbyNotifiedAt` stamped (once per delivery) | Buyer | "Truck nearby" / "Trucker {trucker} is near you, {km} away, arriving in about {minutes} minutes. Please be ready to receive the crops." |
| `delivered` | Order to `delivered` | Buyer | "Order delivered" / "... If something is wrong, report it by {deadline}. If not, the farmer is paid." (auto-confirmed: "Delivery confirmed for you") |
| `delivered_payout_pending` | Order to `delivered` | Farmer; trucker if accepted | "Delivered, payment coming" / "... Your payment is sent after the buyer's 48 hour check." |
| `delivery_arrived` | Counted drop-off check-in (flag) | Buyer | "The truck has arrived" / "... Please confirm or report a problem by {deadline}; after that it may be confirmed for you." |
| `delivery_confirm_reminder` | Reminder stamp before T9 (flag) | Buyer | "Reminder: confirm your delivery" |
| `dispute_opened` (reasons `delivery_overdue`, `silent_buyer`, `dropoff_out_of_range`) | System dispute at T8 or T9 (flag) | Buyer, farmer, trucker | "Delivery under review" with the reason's text |
| `dispute_opened` (reason `queued`) | Judgement stamped `queued` at T8 or T9 (flag) | Buyer, farmer, trucker | "Delivery under review" / "Our team is checking the delivery of {qty} {crop} and will decide what happens next." |
| `trucker_arrived`, `buyer_arrived`, `crops_ready`, `pickup_reminder` | Pickup check-ins (flag `pickupClassification`) | Counterpart | |

Delivery status changes themselves are announced from the order's mirror, not from the delivery row. A reminder stamped after its deadline tells nobody. Bodies are cut below 140 characters and names are scrubbed of digit runs of 7 or more.

Sources: server/src/Services/NotificationRules.cs (DeriveDelivery, DeriveDeliveryMarkers, OrderStatusChanged, DropoffCheckIn, DropoffQueued, PickupCheckIns), server/src/Services/NotificationEvent.cs (NotificationTypes), server/src/Helpers/PushText.cs (En, EnByReason, MaxBodyLength, FallbackLanguage)

## 11. Feature flags and configuration

| Flag or parameter | Env var | Lambdas | dev | staging | prod | Effect here |
|-------------------|---------|---------|-----|---------|------|-------------|
| `commitmentsEnabled` | `COMMITMENTS_ENABLED` | sync, delivery, order-cron, admin, others | true | off (not set) | off (not set) | Needed by both classification flags; trip completion after the last delivery |
| `pickupClassification` | `PICKUP_CLASSIFICATION_ENABLED` | sync, order-cron | false | false | false | Arrival check-ins and the pickup judgement (3.6) |
| `dropoffClassification` | `DROPOFF_CLASSIFICATION_ENABLED` | sync, delivery, order-cron, admin, orders | false | false | false | Arrival photo, drop-off check-in, T8 and T9 (5.5, 5.6) |
| `reputationPenalties` | `REPUTATION_PENALTIES_ENABLED` | sync and others | false | false | false | Also gates the trucker's `GPS_ANOMALY` (`GpsAnomalyOnTrucker`) |
| `deliveryPhotoUploadExpiry` | (bucket lifecycle rule) | | false | false | false | 30 day expiry under `uploads/photos/` |
| Order timings | `ORDER_TIMINGS_PARAM_PATH` | order-cron and others | | | | `delivery-overdue-hours` (72), `silent-buyer-hours` (48), `reminder-lead-hours` (6); defaults in code |
| `FRAUD_MAX_DELIVERY_KMH` | same | sync | default 120 | default 120 | default 120 | Impossible delivery time and trucker anomaly speed (10 to 1,000) |
| `FRAUD_DELIVERY_MIN_KM` | same | sync | default 5 | default 5 | default 5 | Shortest distance the impossible delivery time judges (0 to 1,000) |
| `TRIP_LOCATIONS_TABLE` | same | sync, delivery, admin | set | set | set | Without it: pings answer a retryable error, the track `TRACK_UNAVAILABLE`, the trail `503 ADMIN_004` |
| `DELIVERY_QR_SECRETS_TABLE` | same | sync | set | set | set | Without it: legacy on-record nonce, no typed codes, no expiry or replay checks |
| `UPLOADS_BUCKET` | same | delivery, sync, admin, order-cron | set | set | set | Without it: photo upload `500`, attach `deferred`, no photo links |

The `FRAUD_*` values above are the code defaults; no override was found in `infra/lib`.

Sources: infra/lib/config/environments.ts, infra/lib/stacks/api-stack.ts (Lambda environments), infra/lib/stacks/database-stack.ts, server/src/Helpers/OrderTimings.cs, server/src/Services/TransactionPatternRules.cs (TransactionPatternSettings.From), server/src/Functions/SyncFunction.cs (GpsAnomalyOnTrucker)

## 12. Error code reference

| Code | Where | Meaning |
|------|-------|---------|
| `DELIVERY_VALIDATION` | REST, sync | Invalid input (fields, limit, nextToken, order state, slot taken, point outside Ethiopia, malformed typed code) |
| `DELIVERY_UNAUTHORIZED` | REST, sync | Not authenticated, not a party, or wrong role for the step |
| `DELIVERY_NOT_FOUND` | REST | Unknown or deleted delivery (the track also answers it to non-parties) |
| `DELIVERY_SERVER_ERROR` | REST | Unexpected failure |
| `TRACK_UNAVAILABLE` | Track | The track read failed or is not configured |
| `DELIVERY_ORDER_REQUIRED` | Create | No `orderId` |
| `DELIVERY_PARTICIPANT_MISMATCH` | Create | A party, trip or listing does not match the order |
| `DELIVERY_PROFILE_UNAVAILABLE`, `DELIVERY_PROFILE_INCOMPLETE` | Create | A party's profile cannot be read, or has no name (retryable) |
| `DELIVERY_INVALID_TRANSITION` | Update | Status change not allowed |
| `DELIVERY_ALREADY_CANCELLED` | Update, cancel | The delivery is cancelled |
| `DELIVERY_CANCEL_NOT_ALLOWED` | Cancel | Not `pending` |
| `DELIVERY_DISPUTE_EXPIRED` | Dispute | More than 48 hours after `confirmedAt` |
| `DELIVERY_INVALID_FIELD` | Update | Bad `disputeReason` or photo ref |
| `DELIVERY_NONCE_MISSING`, `DELIVERY_NONCE_MISMATCH`, `DELIVERY_NONCE_EXPIRED`, `DELIVERY_NONCE_REPLAY`, `DELIVERY_NONCE_PENDING` | Handoff | QR nonce problems (3.3, 5.2) |
| `DELIVERY_CODE_MISMATCH`, `DELIVERY_CODE_LOCKED`, `DELIVERY_CODE_LOCKED_DROPOFF`, `DELIVERY_CODE_GPS_REQUIRED` | Handoff | Typed code problems (3.2) |
| `DELIVERY_GPS_PROXIMITY` with `pickup_far`, `dropoff_far`, `self_pickup_no_fix`, `self_pickup_no_farm_point`, `self_pickup_far` | Handoff | GPS too far or missing |
| `DROPOFF_CODE_SUPERSEDED`, `DROPOFF_CODE_NOT_STORED` | Drop-off code registration | Message on a success answer |
| `DELIVERY_PHOTO_TOO_LARGE`, `DELIVERY_PHOTO_REFUSED`, `DELIVERY_PHOTO_EXISTS`, `DELIVERY_PHOTO_INVALID`, `DELIVERY_PHOTO_FORBIDDEN`, `DELIVERY_PHOTO_MISSING`, `DELIVERY_PHOTO_PENDING` | Photos | Section 6 |
| `LOCATION_VALIDATION`, `LOCATION_NOT_TRUCKER`, `LOCATION_NOT_ACTIVE`, `LOCATION_SHARING_ENDED`, `LOCATION_RATE_LIMITED`, `LOCATION_STALE` | Check-ins | Section 7.2 |
| `CHECKIN_VALIDATION`, `CHECKIN_NOT_PARTY`, `CHECKIN_TOO_EARLY`, `CHECKIN_TOO_FAR`, `CHECKIN_NOT_OPEN`, `CHECKIN_TOO_LATE`, `CHECKIN_PHOTO_REQUIRED` | Arrival and drop-off check-ins | Sections 3.6, 5.5 |
| `ORDER_DROPOFF_NOTE_LOCKED`, `ORDER_DELIVERY_LOCATION_LOCKED`, `ORDER_CONTACT_IN_TEXT`, `ORDER_UNAUTHORIZED` | Order update | Section 4 |
| `ORDER_DEADLINE_PASSED` | Pickup scan | The order's pickup was already judged (3.6) |
| `DELIVERY_ADMIN_CANCEL_INVALID`, `DELIVERY_ADMIN_CANCEL_NOT_ALLOWED`, `DELIVERY_ADMIN_CANCEL_MONEY_HELD`, `DELIVERY_ADMIN_CANCEL_CHANGED`, `ADMIN_018`, `ADMIN_004`, `ADMIN_001` | Admin | Section 8 |

## 13. Admin FAQ and troubleshooting

**The trucker scanned the QR at the farm but the delivery still says pending.**
The pickup is probably waiting for the farmer's QR nonce. If the farmer's phone was offline when the QR was shown, the server cannot check the scan and answers `deferred` until the nonce arrives (up to 14 days). Ask the farmer to open the app with network. If 14 days pass, the scan is refused with `DELIVERY_NONCE_MISSING`. Also check the pickup GPS: more than 5 km from the listing is refused (`pickup_far`).

**The buyer typed the code and is now locked.**
Five wrong codes lock typed codes for that leg. At pickup, the farmer's Regenerate makes a new code and clears the lock. At the drop-off, the trucker's "New drop-off code" clears it. Scanning the QR always still works. If the drop-off was checked against the farmer's code (older app, `DELIVERY_CODE_LOCKED_DROPOFF`), only a scan or support can help.

**The buyer says "QR code expired".**
The stored code was stored more than 14 days ago. At pickup the farmer shows a fresh code (Regenerate), which starts its own 14 days, and the trucker scans that one. At the drop-off the trucker makes a new drop-off code.

**Why did a delivery move to "in transit" without the trucker tapping anything?**
A trucker check-in at least 2 km from the pickup point, with accuracy of 1,000 m or better, moves a picked-up delivery to `inTransit`. The audit row shows the system as actor with `source=check_in` and the distance.

**The buyer never got "Truck nearby".**
It is sent once per delivery, only at a check-in within 5 km of the planned drop-off point, with accuracy of 1,000 m or better, and only while the trucker shares location. A trucker who chose "scans only", paused, or had no network near the drop-off produces no such check-in. A delivery without any drop-off point (no order point, trip without destination) never gets it.

**Can a farmer or buyer cancel after pickup?**
No. Only before pickup. After pickup the way out is a dispute (after delivery) or the admin cancel (section 8.3), once the money is decided.

**The admin "Cancel delivery" button is missing.**
It shows only for `pickedUp` or `inTransit` deliveries, and only when the order's escrow is settled (`completed`, `cancelled` or `refunded`). Decide the money first through the dispute verdict or the refund. An order still `accepted` while its delivery is picked up is also refused: the order must catch up first. For a delivery whose order row is missing (after `settle_as_is`), look on the dispute page, not the transaction page: it offers the cancel there, a `pending` delivery too.

**After an admin cancel, the order cannot get a new delivery.**
By design. The goods left the farm under the cancelled delivery, so its order keeps the slot.

**Why is there no photo on a delivery?**
Photos are optional for the pickup and drop-off. A photo too large after the last compression try is dropped on the phone. A photo whose handoff never reached the server is never attached. Check the delivery's status and the Timeline tab.

**Why is a check-in shown as "mock location"?**
The trucker's phone reported the position as coming from a mock location app. It is kept as a record but counts as unmeasured evidence, and writes `GPS_MOCKED` (weight 25) on the trucker.

**The trail shows gaps.**
A gap is more than 90 minutes without a check-in (paused time excluded). Common causes: no network (check-ins wait and arrive "sent late"), the phone was off, or the driver declined sharing. On web, check-ins only run while the page is open.

**A trucker got an "impossible delivery time" signal.**
The pickup scan and the drop-off were too far apart for the time between pickup and confirm at 120 km/h. The rule only writes a row when the trucker's own point (drop-off check-in or trip destination) still shows the trip too short, so the buyer's coordinates alone never cause it. Compare `pickedUpAt`, `pickupCapturedAt` and `confirmedAt` in the evidence.

**A delivery was disputed with reason `delivery_overdue` or `silent_buyer`.**
Only possible with `dropoffClassification` on (off everywhere today). `delivery_overdue`: no drop-off check-in by T8. `silent_buyer`: the trucker checked in but the buyer neither confirmed nor disputed within 48 hours, and something needed for an automatic confirm was missing.

**Where does the live location go after the trip?**
Parties see no coordinates once the delivery ends, only a summary. Raw check-ins stay in the trip-locations table for 60 days after capture, then expire.
