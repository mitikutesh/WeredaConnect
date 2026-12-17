# Data Models Contract

**Version**: 1.33.0
**Last Updated**: 2026-12-17
**Status**: IMPLEMENTED
**Owner**: @Mobile

## Purpose

This document defines the core domain models for WeredaConnect, including their schema definitions, indexes, relationships, and design decisions. These models form the foundation of the offline-first architecture.

---

## Overview

WeredaConnect uses **Isar** (NoSQL embedded database) for mobile offline storage and **DynamoDB** for server-side persistence. All models are designed to:

1. Support offline-first workflows (create/update/query without connectivity)
2. Enable efficient sync with optimistic concurrency control (version fields)
3. Minimize data storage for low-end devices (<50MB total app size)
4. Support Ethiopian context (phone formats, woreda districts, local crop types)

---

## Core Entities

### 1. User

See `specs/contracts/user-entity.md` for the full User entity specification, including fields, DynamoDB schema, Isar schema, sync behavior, and invariants.

---

### 2. CropListing

**Mobile Schema**: `/mobile/lib/core/database/schemas/crop_listing.dart`

**Purpose**: Represents a crop listing posted by a farmer for sale.

**Fields**:

| Field | Type | Required | Description | Ethiopian Context |
|-------|------|----------|-------------|-------------------|
| `id` | Id | Yes | Isar auto-increment ID | N/A |
| `listingId` | String | Yes | Server-assigned UUID | Unique listing identifier |
| `farmerId` | String | Yes | User ID of farmer | Links to User.userId |
| `cropType` | String | Yes | Crop type (English name) | teff, wheat, barley, maize, chickpea, etc. |
| `quantity` | double | Yes | Quantity in quintals | Ethiopian standard unit (1 quintal = 100kg) |
| `pricePerKg` | double | Yes | Price per kilogram (ETB) | Ethiopian Birr currency |
| `location` | LatLng | Yes | Farm GPS coordinates | Latitude/longitude for truckers |
| `description` | String | Yes | Crop condition/quality | Supports Amharic/Oromo/English |
| `audioNoteRef` | String? | No | Voice note file reference | Format: `audio/{userId}/{listingId}.m4a` |
| `photos` | List<CropPhoto> | Yes on new listings | 2 to 4 photos, the first the cover (`crop-listing-api.md` 1.6.0) | Embedded `CropPhoto`: `photoId` (UUID), `thumbUrl` / `fullUrl` (presigned, short-lived; cache by `photoId`), and on the farmer's own device `localPath`, `contentType`, `sizeBytes`, `uploaded`. On the wire: `photoIds` in the sync create, `photos` on reads |
| `ownerReliabilityPct` | int? | No | The farmer's reliability in whole percent, the server's copy on the row (`reputation-api.md` section 7) | Server-written; null when the server sends none (flag off, under 3 orders, no copy); the matcher's reliability input (`match-api.md` 1.4.0) |
| `ownerTier` | String? | No | The farmer's public tier, `good` or `low` (`reputation-api.md` section 7) | Server-written, only with the public reputation flag on; `low` shows the Low reputation label to buyers (1.12.0) |
| `ownerEffectiveRating` | double? | No | The buyers' star average minus the penalty deduction, one decimal | Server-written; null with no ratings (1.12.0) |
| `ownerRatingCount` | int? | No | Ratings behind `ownerEffectiveRating` | Server-written (1.12.0) |
| `ownerReputationAt` | DateTime? | No | When the server wrote the copy | "As of {date}" on the crop detail (1.12.0) |
| `status` | ListingStatus | Yes | Enum: draft/active/sold/expired | Lifecycle state |
| `createdAt` | DateTime | Yes | UTC timestamp | Listing creation time |
| `updatedAt` | DateTime | Yes | UTC timestamp | Last edit time |
| `version` | int | Yes | Optimistic concurrency control | Incremented on each update |

**Embedded Objects**:
- `LatLng` - `{latitude: double, longitude: double}` (Ethiopian range: 3-15°N, 33-48°E)

**Indexes**:
- `listingId` (unique) - Fast lookup
- `farmerId` - Query all listings by a farmer
- `status` - Filter active/sold/expired listings
- `cropType` - Search by crop type
- `createdAt` - Sort by recency

**Design Decisions**:

1. **Quintals instead of kg**: Ethiopian farmers universally use quintals (100kg) for bulk crop measurement. Mobile UI will display in quintals but store precise values.

2. **audioNoteRef for low-literacy users**: Many rural farmers have low literacy. Voice notes in Amharic/Oromo allow richer descriptions without typing.

3. **Draft status**: Farmers can create listings offline and finalize later. Draft listings are not visible to truckers until status=active.

4. **Embedded LatLng**: GPS coordinates are stored directly (not a separate collection) for simplicity. Reduces query complexity.

5. **No buyer ID in listing**: Crop listings are visible to buyers (and admins); farmers see only their own. Truckers do not browse crops (F-36). Buyer is assigned during delivery/payment phase.

---

### 3. Trip

**Mobile Schema**: `/mobile/lib/core/database/schemas/trip.dart`

**Purpose**: Represents a transport trip posted by a trucker offering cargo capacity.

**Fields**:

| Field | Type | Required | Description | Ethiopian Context |
|-------|------|----------|-------------|-------------------|
| `id` | Id | Yes | Isar auto-increment ID | N/A |
| `tripId` | String | Yes | Server-assigned UUID | Unique trip identifier |
| `truckerId` | String | Yes | User ID of trucker | Links to User.userId |
| `fromWoreda` | String | Yes | Origin district | Ethiopian woreda name |
| `toWoreda` | String | Yes | Destination district | Typically rural → urban route |
| `destinationLatitude`, `destinationLongitude` | Double? | No | The picked destination's point (trip-listing-api 2.1.0) | The live track's drop-off point |
| `departureDate` | DateTime | Yes | Scheduled departure (UTC) | Truckers plan 1-3 days ahead |
| `capacity` | double | Yes | Available capacity (quintals) | Typical truck: 100-200 quintals |
| `pricePerQuintal` | double | Yes | Transport price (ETB/quintal) | Market rate varies by distance |
| `status` | TripStatus | Yes | Wire values: `open`, `matched`, `inTransit`, `delivered`, `cancelled` (camelCase on the wire, unlike order statuses) | Lifecycle state; `matched` means fully booked since trip-listing-api 2.0.0 |
| `matchedListings` | List<String> | Yes | Crop listing IDs | Empty when open, populated when matched |
| `bookedQuintals` | double? | No | Quintals held by funded and accepted orders (trip-listing-api 2.0.0) | Server-written; null on older rows |
| `remainingQuintals` | double? | No | `capacity - bookedQuintals`; null on older rows, read as `capacity` | The free room buyers can order |
| `ownerReliabilityPct` | int? | No | The trucker's reliability in whole percent, the server's copy on the row (`reputation-api.md` section 7) | Server-written; null when the server sends none; orders equally priced trip suggestions (`match-api.md` 1.4.0) |
| `ownerTier` | String? | No | The trucker's public tier, `good` or `low` (`reputation-api.md` section 7) | Server-written, only with the public reputation flag on (1.12.0) |
| `ownerEffectiveRating` | double? | No | The buyers' star average minus the penalty deduction, one decimal | Server-written; null with no ratings (1.12.0) |
| `ownerRatingCount` | int? | No | Ratings behind `ownerEffectiveRating` | Server-written (1.12.0) |
| `ownerReputationAt` | DateTime? | No | When the server wrote the copy | Server-written (1.12.0) |
| `bookedOrderIds` | List<String> | No | Orders holding capacity (server row only, not in `TripDto`) | Released when the order leaves the trip |
| `acceptedOrderIds` | List<String> | No | Orders the trucker accepted (server row only) | Confirmed at the trucker's accept |
| `createdAt` | DateTime | Yes | UTC timestamp | Trip posted time |
| `updatedAt` | DateTime | Yes | UTC timestamp | Last update time |
| `version` | int | Yes | Optimistic concurrency control | Incremented on each update |

**Indexes**:
- `tripId` (unique) - Fast lookup
- `truckerId` - Query all trips by a trucker
- `status` - Filter open/matched trips
- `departureDate` - Sort by upcoming trips

**Design Decisions**:

1. **Woreda-to-woreda routing**: Ethiopian users navigate by districts, not GPS routes. Simplifies UX and matches mental model.

2. **departureDate planning**: Truckers typically plan trips in advance to maximize load. Farmers can match to upcoming trips.

3. **matchedListings array**: Stores IDs of matched crop listings. Allows one trip to carry multiple farmers' crops (common scenario).

4. **Capacity in quintals**: Aligns with crop quantity units. Easy for truckers to calculate: "I have 150 quintal capacity, can take 3 farmers with 50 quintals each."

5. **No GPS tracking during transit**: MVP focuses on pickup/delivery proof (in Delivery entity). Real-time GPS tracking is a future feature (Phase R6).

---

### 4. Delivery

**Mobile Schema**: `/mobile/lib/core/database/schemas/delivery.dart`

**Purpose**: Tracks the physical handoff of crops from farmer → trucker → buyer.

**Fields**:

| Field | Type | Required | Description | Ethiopian Context |
|-------|------|----------|-------------|-------------------|
| `id` | Id | Yes | Isar auto-increment ID | N/A |
| `deliveryId` | String | Yes | Server-assigned UUID | Unique delivery identifier |
| `tripId` | String | Yes | Associated trip ID | Links to Trip.tripId |
| `orderId` | String? | No | The order this delivery fulfils | Links to Order.orderId; required on create since delivery-verification-api 1.2.0, exposed on list/detail and stored locally since 1.4.2 (SIM-14); null only for pre-1.2.0 deliveries |
| `listingId` | String | Yes | Associated crop listing ID | Links to CropListing.listingId |
| `cropType` | String? | No | The order's crop key, server-stamped on create | Titles the deliveries list card ("Teff · 1,500 kg") without an order read; null on deliveries created before delivery-verification-api 1.21.0 |
| `quantity` | double? | No | The order's quantity in kg, server-stamped with `cropType` | Same fallback as `cropType` |
| `pickupPlace` | String? | No | The listing's place name at create time | "Kebede Alemu, Bichena" on the waiting card; null when the listing has none |
| `pickupPlannedAt` | DateTime? | No | The trip's departure date at create time (UTC) | "pickup Thu 30 Oct" on the waiting card; null on a self-pickup |
| `qrToken` | String | Yes | QR code verification token | Scanned at pickup/dropoff |
| `gpsPickup` | LatLng? | No | GPS at pickup location | Null until trucker confirms pickup |
| `gpsDropoff` | LatLng? | No | GPS at dropoff location | Null until trucker confirms delivery |
| `photoEvidenceRef` | String? | No | Photo proof file reference | Format: `photos/{deliveryId}/{timestamp}.jpg` |
| `status` | DeliveryStatus | Yes | Enum: pending/pickedUp/inTransit/delivered/disputed | Lifecycle state |
| `confirmedAt` | DateTime? | No | Delivery confirmation time (UTC) | Null until buyer confirms receipt |
| `arrivalPhotoRef` | String? | No | The trucker's arrival photo at the drop-off, `uploads/photos/{deliveryId}/arrival-{ms}.{webp\|jpg}` (1.17.0, ESC-36, behind `dropoffClassification`; `arrivalPhotoUrl` on the detail read) | The evidence of the trucker's drop-off check-in |
| `autoConfirmedAt` | DateTime? | No | When the order cron confirmed the delivery for a silent buyer (1.17.0, ESC-36 T9) | Absent when the buyer confirmed |
| `arrivalPhotoLateAt` | DateTime? | No | Server-only: when the arrival photo was attached as late evidence on the order cron's T8 dispute (1.19.0, FUP-373, behind `dropoffClassification`) | Absent on one taken on the road; read by the admin evidence, not stored by the apps |
| `dropoffPhotoLateAt` | DateTime? | No | Server-only: when the buyer's drop-off photo was attached as late evidence on a dispute the order cron opened, without the buyer's confirm (1.21.0, FUP-140) | Absent on the photo of a confirmed delivery; read by the admin evidence, not stored by the apps |
| `pickupGpsStatus`, `pickupGpsCapturedAt`, `pickupGpsAccuracyM`, `pickupMethod`, `pickupPlatform`; the same with `dropoff`; `dropoffCapturedAt` | server row only | No | Server-only handoff evidence (1.24.0, FUP-440, GCR-01, GCR-02; `delivery-verification-api.md` 2.19.0): why a leg had no GPS fix or what kind, the fix's own time and accuracy, `qr` or `code`, `android` or `web`, and the drop-off's phone time. Stamped in the transition's write; the self-pickup confirm is the `dropoff` leg | Never returned to the apps, so no Isar or web model field; read by the admin dispute evidence |
| `version` | int | Yes | Optimistic concurrency control | Incremented on each update |

**Indexes**:
- `deliveryId` (unique) - Fast lookup
- `tripId` - Query all deliveries for a trip
- `listingId` - Query delivery for a listing
- `status` - Filter pending/disputed deliveries

**Design Decisions**:

1. **QR token for low-literacy verification**: Farmers/buyers scan QR codes instead of typing IDs. Reduces human error.

2. **GPS proof for trust**: Ethiopian rural markets have low trust. GPS timestamps prove physical location at pickup/delivery. Helps resolve disputes.

3. **Photo evidence optional but recommended**: Captures crop condition. Important for quality disputes but not mandatory (slow 3G upload).

4. **Nullable GPS fields**: GPS may not be available at time of pickup (indoor location, poor signal). System degrades gracefully.

5. **Separate from Trip**: One trip can have multiple deliveries (one per farmer). Each delivery tracks independently for fine-grained status.

---

### 5. Payment

**Mobile Schema**: `/mobile/lib/core/database/schemas/payment.dart`

**Purpose**: Represents a payment transaction in the Telebirr escrow system.

**Fields**:

| Field | Type | Required | Description | Ethiopian Context |
|-------|------|----------|-------------|-------------------|
| `id` | Id | Yes | Isar auto-increment ID | N/A |
| `paymentId` | String | Yes | Server-assigned UUID | Unique payment identifier |
| `deliveryId` | String | Yes | Associated delivery ID | Links to Delivery.deliveryId |
| `farmerId` | String | Yes | User ID receiving payment | Links to User.userId |
| `buyerId` | String | Yes | User ID making payment | Links to User.userId |
| `amount` | double | Yes | Payment amount (ETB) | Crop cost + transport cost |
| `telebirrRef` | String? | No | Telebirr transaction reference | Null until Telebirr API call succeeds |
| `status` | PaymentStatus | Yes | Enum: escrowed/released/disputed/refunded | Lifecycle state |
| `createdAt` | DateTime | Yes | UTC timestamp | Escrow created time |
| `version` | int | Yes | Optimistic concurrency control | Incremented on each update |

**Indexes**:
- `paymentId` (unique) - Fast lookup
- `deliveryId` (unique, effectively) - One payment per delivery
- `status` - Filter escrowed/disputed payments

**Design Decisions**:

1. **Telebirr integration**: Telebirr is the dominant mobile money platform in Ethiopia (government-backed). Higher trust than private payment systems.

2. **Escrow for farmer protection**: Farmers often face non-payment issues. Escrow holds buyer's money until delivery is confirmed.

3. **Amount calculation**: `amount = (quantity * pricePerKg) + (quantity * pricePerQuintal / 100)`. Mobile app calculates automatically to prevent disputes.

4. **Nullable telebirrRef**: Payment object is created when delivery is matched (status=escrowed), but Telebirr API is called asynchronously. Reference is populated after API success.

5. **No trucker payment in MVP**: Trucker payment is handled separately (future feature). This payment focuses on farmer ↔ buyer transaction.

**Server escrow fields (1.8.0, ESC-20, `escrow-protocol.md` 2.2.0).** The server's escrow row (not this
Isar schema) gains, on an order escrow born on the escrow ledger: `settlementModel` (`ledger`),
`legStatus` (a map of `crop`, `transport`, `commission`, each `held`, `released`, `refunded` or `kept`),
`refundedTotal` and `releasedTotal` (ETB, 2 decimals), `verdictAmounts` (a split verdict's `farmerAmount`,
`truckerAmount`, `buyerRefund`), and `releaseTrigger`/`refundTrigger`. `EscrowDto` returns `legStatus`,
`refundedTotal` and `releasedTotal` (null on a 1.x escrow); apps ignore them until ESC-23 shows a partial
refund.

**Server escrow field `releaseOrigin` (1.9.0, FUP-137).** Server-only, never in `EscrowDto` or any client
payload. `auto_release` when the hourly auto-release started the release the row records or waits for (system
actor, trigger `delivery_confirmed`, from `escrowed`), written with the `released` write or the manual payout
queue write; absent on any other 1.x release and on refunds; `other` on a ledger release decision that is not
the auto-release. Read only by the clean-delivery credit (`fraud-detection-architecture.md` section 20).

**Server escrow fields of a manual payout claim (1.13.0, FUP-05, `escrow-protocol.md` 2.12.0).** Server-only,
never in `EscrowDto`. Per 1.x manual payout leg: `manual{Leg}ClaimedBy` (the admin id), `manual{Leg}ClaimedAt`
and `manual{Leg}ClaimExpiresAt` (ISO 8601 UTC, 30 minutes after the claim), with `{Leg}` = `Farmer`,
`Trucker` or `Buyer`; removed by the holder or by the record of the leg. Bookkeeping: no `version` change.

### 5a. EscrowLedger (server only, 1.8.0, ESC-20)

One row per money movement of an order escrow, in `{prefix}-escrow-ledger`. Never synced and never on a
device; the admin reads the rows in the manual payout queue.

| Field | Type | Description |
|-------|------|-------------|
| `escrowId` | String (PK) | The order escrow, `escrow-order-{orderId}` |
| `ref` | String (SK) | The movement: `release#farmer`, `release#trucker#{truckerId}`, `refund#all`, `verdict#farmer`, `verdict#trucker`, `verdict#buyer`, `refund#duplicate#{paymentOrderId}`; ESC-19 adds the transport rebind refs |
| `kind` | String | `release`, `refund`, `verdict` (`shift`, `topup` reserved) |
| `legs` | String set | The legs it moves |
| `payeeRole`, `payeeId` | String | `farmer`, `trucker` or `buyer` and the user id |
| `amount` | Number | ETB, 2 decimals, above 0 |
| `status` | String | `pending`, `sent`, `done`, `failed`, `manual` (forward only) |
| `gatewayRef` | String | The 30-character reference sent to the gateway, fixed at write |
| `holdRef` | String | The payment the call refers to |
| `telebirrRef`, `paidBy` | String | The gateway's or the admin's reference, and `gateway` or the admin id |
| `attempts`, `lastCode`, `callingSince`, `manualReason` | Number, String | Calls made, the last error, the in-flight stamp, why it is in the manual queue |
| `reason`, `actor`, `orderId` | String | Why the money moves, who decided, the order |
| `createdAt`, `updatedAt`, `sentAt`, `doneAt` | String (ISO 8601) | Times |
| `openStatus`, `dueAt` | String | `LedgerOpenIndex` keys while the row is not `done` |
| `version` | Number | Compare-and-set counter of the row |
| `claimedBy`, `claimedAt`, `claimExpiresAt` | String | 1.13.0 (FUP-05): the admin who claimed a `manual` row, when, and until when (30 minutes); removed by the holder or by the record. Bookkeeping: `version` does not move |

**Manual payout reference item (1.13.0, FUP-05).** In `{prefix}-escrow-idempotency`, server only: key
`payout-ref#{REFERENCE}` (the admin-entered portal reference, trimmed, upper case), `kind` (`payout_ref`),
`escrowId`, `ref` (the 1.x leg or ledger ref it records), `externalRef`, `recordedBy`, `recordedAt`, and
`expiresAt` (400 days). Written with the leg's record in one transaction; one reference records one leg.
Since 1.27.0 (escrow-protocol 2.34.0, FUP-216) the FUP-02 manual refund of an unapplied payment writes it too,
with `escrowId` the order's `escrow-order-{orderId}` and `ref` `unapplied-refund#{paymentOrderId}`: one portal
reference records one payment or one leg.

---

### 6. SyncOperation

**Mobile Schema**: `/mobile/lib/core/database/schemas/sync_operation.dart`

**Purpose**: Queues local changes for syncing to server when connectivity is available.

**Fields**:

| Field | Type | Required | Description | Offline-First Pattern |
|-------|------|----------|-------------|-----------------------|
| `id` | Id | Yes | Isar auto-increment ID | N/A |
| `operationId` | String | Yes | Server-assigned UUID | Unique operation identifier |
| `idempotencyKey` | String | Yes | Idempotency key | Format: `{userId}:{entityType}:{entityId}:{action}:{timestamp}` |
| `entityType` | String | Yes | Entity type | Values: user, crop_listing, trip, delivery, payment |
| `entityId` | String | Yes | ID of entity being synced | References primary entity ID |
| `action` | String | Yes | CRUD action | Values: create, update, delete |
| `data` | String | Yes | Serialized JSON payload | Full entity data as JSON string |
| `status` | SyncStatus | Yes | Enum: pending/syncing/synced/failed | Sync lifecycle state |
| `retryCount` | int | Yes | Number of retry attempts | Max 3 retries before marking as failed |
| `createdAt` | DateTime | Yes | UTC timestamp | When operation was queued |

Not stored: the operation's wire `platform` (1.24.0, GCR-02, `sync-protocol.md` 1.71.0), `android` from
the mobile queue and `web` from the web queue, is named by the queue when it sends the operation.

**Indexes**:
- `operationId` (unique) - Fast lookup
- `idempotencyKey` (unique) - Prevent duplicate operations on retry
- `status` - Query pending/failed operations
- `entityType` - Filter operations by entity type

**Design Decisions**:

1. **Idempotency key prevents duplicates**: If sync fails midway and retries, server uses idempotency key to detect duplicate operations. Format: `usr123:crop_listing:123:update:1234567890`.

2. **JSON string storage**: Isar doesn't support complex nested objects efficiently. Storing JSON as string is simpler and allows flexible schema evolution.

3. **Retry with exponential backoff**: Delay formula: `2^retryCount` seconds. Prevents hammering server during outages. After 3 failures, requires manual intervention.

4. **status=synced operations are purged after 30 days**: Synced operations are retained (not deleted immediately) and purged in bulk once older than the 30-day threshold (`SyncQueue.purgeSyncedOperations`) to prevent database bloat while keeping a recent audit trail.

5. **No TTL on failed operations**: Failed operations stay in queue indefinitely until user manually resolves (e.g., conflict resolution UI). Prevents silent data loss.

---

### 7. Order

**Server DTO**: `/server/src/Models/OrderDtos.cs` (`OrderDto`)
**Mobile Schema**: `/mobile/lib/core/database/schemas/order.dart` (web mirror in `core/models/web/`)
**Contract**: `specs/contracts/order-lifecycle.md` (statuses, transitions, who sets what)

**Purpose**: A buyer's purchase of a crop listing, optionally carried by a trip. Owns the escrow leg (`escrow-order-{orderId}`) and the commitments of the farmer and the trucker.

**Fields** (wire names; every timestamp is ISO 8601 UTC; `quantity` is kilograms, unlike listing stock and trip capacity):

| Field | Type | Required | Description | Set by |
|-------|------|----------|-------------|--------|
| `orderId` | String | Yes | UUID v4 | client at create |
| `listingId` | String | Yes | The crop listing | client; immutable |
| `buyerId`, `buyerName` | String | Yes | The buyer | client; immutable |
| `farmerId`, `farmerName` | String | Yes | The listing's farmer | client; `farmerName` always overwritten from the listing, empty when the listing has no real name, never an id (1.9.0); immutable |
| `cropType` | String | Yes | Must match the listing | client; immutable |
| `quantity` | double | Yes | Kilograms, 0.01 to 1,000,000 | client; immutable |
| `pricePerUnit` | double | Yes | ETB per kg, equal to the listing's `pricePerKg` | client; immutable |
| `cropCost` | double | Yes | `quantity × pricePerUnit`, to the santim (2 decimals, SIM-30) | server |
| `tripId`, `truckerId`, `truckerName` | String? | No | The trip and its trucker; all present or all absent | client; `truckerName` from the trip; immutable |
| `transportCost` | double? | No | `quantity / 100 × pricePerQuintal`, to the santim; 0 without a trip | server |
| `commissionRate`, `commissionAmount` | double | Yes | Rate from SSM (default 0.05) at create; since 1.23.0 an admin may set another rate (0 to 0.20) on an unpaid order (order-lifecycle 2.26.0); `cropCost × rate` to the santim, never on transport | server |
| `orderTotal` | double | Yes | `cropCost + transportCost + commissionAmount`, an exact 2 decimal sum; what the buyer pays | server |
| `paymentMethod` | String? | No | `telebirr` or `cbe_transfer`; absent when none was named. Since 1.31.0 any other value is refused (`ORDER_VALIDATION`) and the create writes no default (apps released before it send `cbe_transfer` at create) | buyer on `payment_submitted` |
| `cbeTransactionId` | String? | No | Bank reference (demo builds) | buyer |
| `paymentVerifiedAt` | String? | No | When the money was confirmed held (`→ funded`) | server |
| `status` | String | Yes | snake_case wire status (`order-lifecycle.md`) | per the actor rules |
| `createdAt`, `updatedAt` | String | Yes | | server |
| `version` | int | Yes | Optimistic concurrency; clients send the pre-increment value | server |
| `cancelFeeRate` | double? | No | The buyer's cancel fee the order was created under, a fraction (0.01 is 1 %); absent on an order without it (order-lifecycle 2.36.0) | server, at create |
| `buyerCancelUntil` | String? | No | Until when the buyer may cancel an accepted trip order (2.36.0) | server, at funding |
| `buyerCancels90d` | int? | No | Paid orders the buyer cancelled or did not collect in the 90 days before (2.36.0) | server, at funding |
| `cancelFeeTotal`, `cancelFeeFarmer`, `cancelFeeTrucker`, `cancelFeePlatform` | double? | No | What the cancel cost the buyer and who gets which part, ETB (2.36.0) | server |
| `respondedAt` | String? | No | The farmer's answer | server |
| `rejectionReason` | String? | No | The farmer's text on a reject | farmer |
| `cancelledAt` | String? | No | | server |
| `cancelReason` | String? | No | The buyer's text, or a server code (`buyer_withdrew`, since 1.33.0 `buyer_cancelled`, `transport_failed_buyer_cancelled`, `farmer_cancelled`, `farmer_response_expired`, `transport_not_arranged`, `escrow_refunded`, `account_deleted`, `listing_out_of_stock`, and since 1.14.0 `farmer_no_show`, `buyer_no_show`) | buyer or server |
| `pickupDeadlineAt` | String? | No | When an accepted order nobody picked up counts as a transport failure (order-lifecycle 1.15.0; on a trip order stamped at the trucker's accept since 2.0.0) | server |
| `adminQueueReason`, `adminQueuedAt` | String? | No | The admin stuck-order queue (`hold_cap`) | server |
| `contactOpen` | bool | Yes | Whether the parties may reach each other on this order (computed on every read) | server |
| `buyerPhone`, `farmerPhone`, `truckerPhone` | String? | No | E.164, only to a party of an order whose contact is open (the trucker's only once the trucker accepted, order-lifecycle 2.0.0) | server, at read time |
| `fulfillment` | String? | No | `trucker` or `self_pickup` (order-lifecycle 2.0.0) | server, at funding |
| `pickupDate` | String? | No | The trip's departure (trip orders, 2.0.0) | server, at funding |
| `pickupPlace` | String? | No | The listing's place name (order-lifecycle 2.2.0) | server, at create |
| `dropoffPlace` | String? | No | The buyer's registered woreda (order-lifecycle 2.2.0) | server, at create |
| `dropoffNote` | String? | No | The buyer's drop-off landmark ("Merkato, near Anwar Mosque"): one line of at most 80 user-visible characters (extended grapheme clusters), no phone number; returned to the buyer, the farmer and the committed trucker of a held order only (order-lifecycle 2.5.0, LT-12) | buyer, at create and until pickup |
| `deliveryLatitude`, `deliveryLongitude` | Double? | No | The order's own drop-off point, the centroid of the place the buyer picked: both or neither, latitude 3 to 15, longitude 32.5 to 48.5, trucked orders only (ignored on a self-pickup order); returned to the buyer, the farmer and the order's trucker while the money is held and the trucker is still on the order (not asked yet, asked or committed). Without it the trip's destination point is the drop-off (order-lifecycle 2.9.0, LT-14) | buyer, at create and until pickup |
| `farmerResponse` | String? | No | `pending`, `accepted`, `declined`, `expired` (2.0.0); `no_show` (2.15.0) | server |
| `farmerRespondedAt`, `farmerDeadlineAt` | String? | No | The farmer's answer and its deadline (2.0.0) | server |
| `truckerResponse` | String? | No | `none`, `not_asked`, `pending`, `accepted`, `declined`, `expired`, `cancelled`, `failed_capacity` (2.0.0); `no_show` (2.15.0) | server |
| `truckerAskedAt`, `truckerRespondedAt`, `truckerDeadlineAt` | String? | No | When the trucker was asked, answered, and had to answer by (2.0.0) | server |
| `buyerChoiceDeadlineAt` | String? | No | The buyer's 48 hour window in `awaiting_transport` (2.0.0) | server |
| `transportFailure` | String? | No | `trucker_declined`, `trucker_expired`, `trucker_cancelled`, `trip_cancelled`, `trip_full` (2.0.0); `trucker_no_show` (2.15.0) | server |
| `declineReason` | String? | No | `date`, `capacity`, `price`, `route`, `crop_not_ready`, `other` (2.0.0) | farmer or trucker, with a `decline` command |
| `cancelledBy` | String? | No | `buyer`, `farmer`, `trucker`, `system` (2.0.0) | server |
| `faultParty` | String? | No | `farmer`, `trucker`, `buyer`, `none` (2.0.0) | server |
| `farmerReminderAt`, `truckerReminderAt`, `buyerChoiceReminderAt` | String? | No | Reminder markers 6 hours before a deadline (2.0.0) | order cron |
| `pickupOverdueNotifiedAt` | String? | No | Stamped when `pickupDeadlineAt` passed on an accepted order (2.0.0) | order cron |
| `pickupJudgement` | String? | No | ESC-34 (order-lifecycle 2.15.0, behind `pickupClassification`): `pending` from the accept until the pickup is judged, then `scanned`, `trucker_no_show`, `farmer_no_show`, `buyer_no_show`, `both_present_no_scan` or `unchecked_check_in`; absent on orders accepted without the flag | server at the accept, then the order cron |
| `pickupJudgedAt` | String? | No | When the order cron judged the pickup (2.15.0) | order cron |
| `checkIns` | Map? | No | The arrival check-ins per kind (`arrived_pickup`, `crops_ready`; since 1.17.0 `arrived_dropoff`, read from the stored `dropoffCheckIn`), each `{receivedAt, capturedAt?, distanceChecked, late}` as returned; stored with the fix, the sender, (FUP-289) `mocked` and (FUP-445, 1.29.0) `coarse`, which no party read returns: only the admin's transaction and dispute views (`pickupEvidence`, and since 1.28.0 `dropoffEvidence`, `delivery-verification-api.md` 2.27.0) (2.15.0, `delivery-verification-api.md` 2.6.0) | `handoff_check_in` |
| `dropoffJudgement` | String? | No | ESC-36 (order-lifecycle 2.18.0, behind `dropoffClassification`): `pending` from the order's first move out of `accepted` after a trucker's pickup until T8 or T9 judges it, then `closed`, `auto_confirmed`, `silent_buyer`, `delivery_overdue`, `dropoff_out_of_range` or `queued`; absent on orders picked up without the flag and on self-pickups | server at the pickup, then the order cron |
| `dropoffJudgedAt` | String? | No | When the order cron judged the drop-off (2.18.0) | order cron |
| `dropoffDeadlineAt` | String? | No | T8: the delivery's `pickedUpAt` plus 72 hours (2.18.0) | server at the pickup |
| `dropoffConfirmAt` | String? | No | T9 (order-lifecycle 2.22.0, FUP-370): the counted drop-off check-in's `receivedAt` plus SSM `silent-buyer-hours`; only to the order's parties while it is on the road with `dropoffJudgement: pending`, with the judgement on. Computed on every read, never stored | server (read only) |
| `disputeReason` | String? | No | Why the system disputed the order: `delivery_overdue` (T8, reputation rule R12), `dropoff_out_of_range` (T8 with the trucker's out-of-range attempt, no R12) or `silent_buyer` (T9) (2.18.0) | order cron |

Stored on the row but never returned: `paymentSubmittedAt`, `pendingPaymentAt`, `paymentHoldUntil`, the Telebirr references (`telebirrMerchOrderId`, `telebirrPaymentOrderId`, `telebirrTransId`), `cancelNote`, `adminQueue`, `adminQueueEscrowId`, `moneySweepSkip`, `moneySweepSkipAt`, the farm's point stamped for the check-ins (`pickupLatitude`, `pickupLongitude`, 1.14.0), an admin's re-open stamp of the pickup judgement (`pickupReopen`: `at`, `exit`, `fromJudgement`, `fromVersion`, `deadlineAt`; 1.16.0, order-lifecycle 2.16.0, never echoed in a sync result either), the drop-off check-in as stored (`dropoffCheckIn`), the trucker's out-of-range attempt (`dropoffAttempt`; both read by the admin's transaction and dispute views only, as `dropoffEvidence`, 1.28.0, `delivery-verification-api.md` 2.27.0) and the drop-off points stamped at pickup (`dropoffOrderLatitude`, `dropoffOrderLongitude`, `dropoffTripLatitude`, `dropoffTripLongitude`, `dropoffTripRead`, 1.17.0), the order cron's check-in reminder markers (`pickupReminderAt`, `dropoffReminderAt`; 1.21.0, order-lifecycle 2.23.0), its rating reminder marker (`ratingReminderAt`; 1.26.0, order-lifecycle 2.28.0), an admin's commission change stamp (`commissionChange`: `at`, `fromRate`, `toRate`, `fromTotal`, `fromVersion`; 1.23.0, order-lifecycle 2.26.0, never echoed in a sync result either), an admin's one extension of the drop-off deadline T8 (`dropoffExtension`: `at`, `hours`, `fromDeadlineAt`, `toDeadlineAt`, `fromVersion`; 1.32.0, order-lifecycle 2.35.0; read by the admin's transaction and dispute views only, as `dropoffEvidence.extension`), the admin override flags (`refundOverride*`, `disputeOverride*`). Since 1.6.0 the order's next deadline (`nextDeadlineAt`, `nextDeadlineKind`, `deadlineShard`: the sparse `DeadlineIndex` the order cron reads; order-lifecycle 2.8.0) is server-only too: not in the `OrderDto` answers, but the `serverData` of a sync create or update result echoes the stored row and may carry it; clients ignore it. Clients may send only `status` and its companions (`rejectionReason`, `cancelReason`, `paymentMethod`, `cbeTransactionId`) and, since order-lifecycle 2.0.0, the commands `farmerResponse` / `truckerResponse` (`accept` or `decline`) with `declineReason`, and since 2.5.0 the buyer's `dropoffNote` and since 2.9.0 `deliveryLatitude` with `deliveryLongitude` (on create, and on update until pickup); everything else above is dropped or refused (`order-lifecycle.md`, Order Update Rules).

**Indexes (DynamoDB)**: `orderId` (PK); `StatusCreatedAtIndex` (the crons page it by status); the party indexes behind `GET /orders` (`buyerId`, `farmerId`, `truckerId`); the sparse `AdminQueueIndex`.

**Design Decisions**:

1. **Money is computed by the server** from the listing and the trip at create; client previews use the same formula (`order_pricing.dart`).

2. **Kilograms on the wire**: `quantity` is kg while stock and capacity are quintals; every conversion divides or multiplies by 100.

3. **Sequential commitments** (order-lifecycle 2.0.0): the farmer is asked first and the trucker only after the farmer accepts, so a trucker never commits to an order the farmer may still decline. The responses, deadlines and failure codes live on the order; the status alone no longer says who committed.

4. **Server-only fields**: everything a client could use to skip a step (deadlines, responses, money, Telebirr references) is dropped from payloads and stamped by the server.

---

## Relationships

```
User (farmer) ──1:N── CropListing
User (trucker) ──1:N── Trip
Trip ──1:N── Delivery
User (buyer) ──1:N── Order
CropListing ──1:N── Order
Trip ──1:N── Order
Order ──1:1── Delivery
CropListing ──1:1── Delivery
Delivery ──1:1── Payment
User (farmer) ──1:N── Payment (as recipient)
User (buyer) ──1:N── Payment (as payer)

SyncOperation ──references── All entities (via entityType + entityId)
```

**Notes**:
- No foreign key constraints in Isar (NoSQL). Relationships are enforced at application layer.
- Server-side DynamoDB uses composite keys (PK + SK) for relationships.

---

## Sync Protocol

All entities except `SyncOperation` follow the same sync pattern:

1. **Client creates/updates entity offline**:
   - Save to local Isar database
   - Enqueue `SyncOperation` with entity data and idempotency key

2. **Connectivity detected**:
   - Sync engine processes queue (oldest first)
   - POST to `/api/sync` with batch of operations
   - Server checks idempotency keys to prevent duplicates

3. **Conflict resolution** (if client version < server version):
   - Server returns conflict with server version
   - Client presents conflict resolution UI (future feature)
   - User chooses: keep local, keep server, or merge

4. **Success**:
   - Delete `SyncOperation` from queue
   - Update local entity with server version

See `specs/contracts/sync-protocol.md` for detailed API specification.

---

## Storage Constraints

**Target devices**: 2GB RAM, 16GB storage Android phones

**Max database size**: 50MB (includes all entities + photos/audio)

**Per-entity estimates**:
- User: ~500 bytes
- CropListing: ~1 KB (with description)
- Trip: ~800 bytes
- Delivery: ~600 bytes
- Payment: ~400 bytes
- SyncOperation: ~2 KB (includes JSON data)

**Capacity planning**:
- 10,000 users: ~5 MB
- 50,000 crop listings: ~50 MB (LIMIT REACHED)
- Strategy: Expire old listings after 30 days, clear synced operations immediately

---

## Ethiopian Context Summary

| Feature | Ethiopian Adaptation |
|---------|---------------------|
| **Phone format** | +251 country code, E.164 format |
| **Location** | Woreda (district) names instead of GPS for UX |
| **Measurement** | Quintals (100kg) for listing stock and trip capacity; `order.quantity` travels in kilograms and `pricePerUnit` is ETB/kg (see `order-lifecycle.md`, Units) |
| **Currency** | Ethiopian Birr (ETB) |
| **Languages** | Amharic, Afan Oromo, English (Unicode support) |
| **Payment** | Telebirr (dominant mobile money platform) |
| **Crops** | Teff, wheat, barley, maize, chickpea, lentils |
| **Routes** | Rural woreda → urban markets (Addis Ababa, Adama, etc.) |
| **Trust** | Low trust environment → GPS proof, QR codes, escrow |
| **Literacy** | Voice notes for low-literacy farmers |

---

## Version History

| Version | Date | Changes | Author |
|---------|------|---------|--------|
| 1.0.0 | 2026-02-14 | Initial schema definitions for all 6 core entities | @Mobile |
| 1.0.1 | 2026-09-25 | Documented the order quantity unit: kilograms on the wire vs quintal stock and capacity (SIM-07) | @Server |
| 1.0.2 | 2026-09-25 | Delivery gains `orderId` (server DTO, Isar schema, web mirror) so clients can tie a delivery to its order (SIM-14) | @Server |
| 1.1.0 | 2026-10-26 | Order entity table added (every `OrderDto` field plus the ESC-15 commitment fields: `fulfillment`, `pickupDate`, `farmerResponse`, `truckerResponse`, their deadlines and reminders, `transportFailure`, `declineReason`, `cancelledBy`, `faultParty`); Trip status casing fixed to the wire values (`open`, `matched`, `inTransit`, `delivered`, `cancelled`) and the booking fields `bookedQuintals`, `remainingQuintals`, `bookedOrderIds`, `acceptedOrderIds` added; relationships gain Order (`order-lifecycle.md` 2.0.0, `trip-listing-api.md` 2.0.0) | @Server |
| 1.2.0 | 2026-10-31 | Order gains the server-only `pickupPlace` and `dropoffPlace`, stamped at create (order-lifecycle 2.2.0); Isar schema and web mirror | @Server |
| 1.3.0 | 2026-10-31 | Trip gains `destinationLatitude` and `destinationLongitude` (trip-listing-api 2.1.0), sent on create from the picked place | @Server |
| 1.4.0 | 2026-10-31 | CropListing gains `photos` (embedded `CropPhoto`, crop-listing-api 1.6.0); Isar schema and web mirror | @Mobile |
| 1.4.1 | 2026-11-06 | Order `cancelReason` lists the server code `listing_out_of_stock` (a funding that lost the listing's stock, order-lifecycle 2.4.0, ESC-18). No schema change | @Server |
| 1.5.0 | 2026-11-06 | Order gains `dropoffNote`, the buyer's drop-off landmark (order-lifecycle 2.5.0, LT-12): server DTO, Isar schema and web mirror; returned per caller | @Server @Mobile |
| 1.5.1 | 2026-11-06 | Order money fields are stored to the santim, `orderTotal` their exact sum (order-lifecycle 2.7.0, SIM-30); no field change | @Server |
| 1.6.0 | 2026-11-07 | Order gains the server-only `nextDeadlineAt`, `nextDeadlineKind` and `deadlineShard` (dropped from client payloads, not in the `OrderDto` answers, echoed only in a sync result's raw `serverData`), kept by every order write and read by the order cron through the sparse `DeadlineIndex` (order-lifecycle 2.8.0, ESC-16); no client change | @Server |
| 1.7.0 | 2026-11-07 | Order gains `deliveryLatitude` and `deliveryLongitude`, the order's own drop-off point (order-lifecycle 2.9.0, LT-14): server DTO, Isar schema and web mirror; returned per caller | @Server @Mobile |
| 1.8.0 | 2026-11-07 | Server escrow ledger (escrow-protocol 2.2.0, ESC-20): the escrow row's ledger fields (`settlementModel`, `legStatus`, `refundedTotal`, `releasedTotal`, `verdictAmounts`, `releaseTrigger`, `refundTrigger`) and the new server-only EscrowLedger row (5a). No Isar or web model change | @Server |
| 1.9.0 | 2026-11-11 | Server escrow row gains the server-only `releaseOrigin` (FUP-137: `auto_release` for a release the hourly auto-release started, written with the release or its manual payout queue entry; read by the clean-delivery credit). No client field changes | @Server |
| 1.10.0 | 2026-11-11 | Order `farmerName` is never an id (order-lifecycle 2.11.0, FUP-130): the server writes the listing's name or the empty string, whatever the client sent; `truckerName` is the trip's name or absent. No schema change. |
| 1.11.0 | 2026-11-12 | CropListing and Trip gain `ownerReliabilityPct` on the client (Isar schema and web mirror), parsed from `GET /crops` and `GET /trips` for the offline matcher (ESC-30, `match-api.md` 1.4.0); CropListing `farmerReliability` is deprecated. The other owner fields come with ESC-31 | @Mobile |
| 1.12.0 | 2026-11-12 | CropListing and Trip gain the rest of the owner's public reputation copy on the client (Isar schema and web mirror): `ownerTier`, `ownerEffectiveRating`, `ownerRatingCount`, `ownerReputationAt` (ESC-31, `reputation-api.md` 1.6.0 section 7). All nullable, server-written, never sent back; one parser reads them in the marketplace pull, the web repositories, the web matcher and the conflict echo, and a row without them clears the stored copy. The user's own reputation is not an Isar entity: it is kept in the key-value store (`reputation-api.md` section 13) | @Mobile |
| 1.13.0 | 2026-11-12 | Server-only manual payout claim fields on the escrow row (`manual{Leg}ClaimedBy`, `ClaimedAt`, `ClaimExpiresAt`) and the ledger row (`claimedBy`, `claimedAt`, `claimExpiresAt`), and the `payout-ref#` reference item in escrow-idempotency (escrow-protocol 2.12.0, FUP-05). No client field changes. 1.12.0 is another branch's number | @Server |
| 1.14.0 | 2026-11-12 | Order gains `pickupJudgement`, `pickupJudgedAt` and `checkIns` (ESC-34, order-lifecycle 2.15.0, behind `pickupClassification`), the stored-only `pickupLatitude` and `pickupLongitude`, the values `no_show` (`farmerResponse`, `truckerResponse`), `trucker_no_show` (`transportFailure`) and the server codes `farmer_no_show` and `buyer_no_show` (`cancelReason`). Server DTO only: the Isar schema and the web mirror get them with the client follow-up (FUP-285) | @Server |
| 1.15.0 | 2026-11-13 | Order on the client (FUP-285): the Isar schema and the web mirror gain `pickupJudgement`, `pickupJudgedAt` and `checkIns` (a list of the embedded `OrderCheckIn`: `kind`, `receivedAt`, `capturedAt`, `distanceChecked`, `isLate` for the wire's `late`), read by the order pulls, the web repository and the conflict echo; and the not stored `queuedCheckIns` (the check-ins waiting in the phone's sync queue, read with the order). Isar builds the new fields on the next open | @Mobile |
| 1.16.0 | 2026-11-13 | Order gains the stored-only `pickupReopen` map (FUP-287, order-lifecycle 2.16.0): an admin's re-open of a judged pickup (`at`, `exit`, `fromJudgement`, `fromVersion`, `deadlineAt`), never returned to a client (the sync result's `serverData` leaves it out). No client change. 1.15.0 is another change's number | @Server |
| 1.17.0 | 2026-11-13 | ESC-36 (order-lifecycle 2.18.0, behind `dropoffClassification`): Order gains `dropoffJudgement`, `dropoffJudgedAt`, `dropoffDeadlineAt`, `disputeReason` and the `checkIns` kind `arrived_dropoff`, and the stored-only `dropoffCheckIn`, `dropoffAttempt`, drop-off points and `dropoffTripRead`; Delivery gains `arrivalPhotoRef` (`arrivalPhotoUrl` on the detail) and `autoConfirmedAt`. Server DTO only: the Isar schemas and the web mirrors get them with the client follow-up (FUP-336). 1.15.0 and 1.16.0 are FUP-285 and FUP-287 | @Server |
| 1.18.0 | 2026-11-13 | ESC-36 on the client (FUP-336): the Order Isar schema and web mirror gain `dropoffJudgement`, `dropoffJudgedAt`, `dropoffDeadlineAt` and `disputeReason` (read by the shared order parse, so the pulls, the web repository and the conflict echo fill them; a row without them clears the copy), and `checkIns` keeps the `arrived_dropoff` kind; `queuedCheckIns` holds the trucker's drop-off check-in waiting on the phone. The Delivery Isar schema and web mirror gain `arrivalPhotoRef` (the server's key, or this phone's file while its upload waits, kept by the pulls and the conflict echo like the handoff photos) and `autoConfirmedAt`. `arrivalPhotoUrl` is not stored: like the other photo URLs it is read from `GET /deliveries/{id}` when the tile shows (15 minute URL). Isar builds the new fields on the next open | @Mobile |
| 1.19.0 | 2026-11-13 | Delivery gains the server-only `arrivalPhotoLateAt` (FUP-373, `delivery-verification-api.md` 2.13.0): written with an arrival photo attached as late evidence on the order cron's T8 dispute, returned on the delivery reads for the admin's evidence. The apps neither store nor send it (the sync field whitelist keeps it out). |
| 1.20.0 | 2026-11-13 | Order gains `dropoffConfirmAt` (FUP-370, order-lifecycle 2.22.0): T9 as the server computes it with SSM `silent-buyer-hours`, in `GET /orders`, `GET /orders/{id}` and the `/sync` order rows for the order's parties while the drop-off waits for T9; computed on every read, never stored on the server. The Order Isar schema and web mirror store it (read by the shared order parse, so the pulls, the web repository and the conflict echo fill it; a row without it clears the copy), and the drop-off card's T9 prefers it over the receipt plus 48 hours estimate. Isar builds the new field on the next open | @Server @Mobile |
| 1.21.0 | 2026-11-13 | The order row gains the server-only reminder markers `pickupReminderAt` and `dropoffReminderAt` (order-lifecycle 2.23.0, notifications-api 1.6.0; FUP-286 and FUP-338): written once by the order cron before a pending pickup judgement and before T9, dropped from client payloads, never returned in the `OrderDto`; no client schema change. 1.19.0 is FUP-373 and 1.20.0 FUP-370 | @Server |
| 1.22.0 | 2026-11-13 | Delivery gains the server-only `dropoffPhotoLateAt` (FUP-140, `delivery-verification-api.md` 2.14.0): written with the buyer's drop-off photo attached as late evidence on a dispute the order cron opened (T8 or T9) that no admin decided, returned on the delivery reads for the admin's evidence. The apps neither store nor send it. The server-only kept-copy fields of 2.14.0 (`{type}PhotoKeptRef`, `{type}PhotoKeptVersionId`) never leave the server. |
| 1.23.0 | 2026-11-26 | Order: `commissionRate` can be set per order by an admin before payment, and the row gains the server-only `commissionChange` stamp, never returned (order-lifecycle 2.26.0) | @Server |
| 1.24.0 | 2026-11-26 | Delivery gains the server-only handoff evidence (FUP-440, GCR-01, GCR-02; `delivery-verification-api.md` 2.19.0, `sync-protocol.md` 1.71.0): per leg `{leg}GpsStatus`, `{leg}GpsCapturedAt`, `{leg}GpsAccuracyM`, `{leg}Method` and `{leg}Platform`, and `dropoffCapturedAt`, stamped in the transition's write and never returned to the apps (no Isar or web model change). The sync operation's wire `platform` is named by the queue at send time, not stored. 1.23.0 belongs to a change in flight | @Server @Admin |
| 1.25.0 | 2026-11-27 | CropListing loses `farmerReliability` (FUP-186, `crop-listing-api.md` 1.19.0, `match-api.md` 1.6.0): deprecated since 1.11.0, it leaves the Isar schema, the web mirror and both crop parsers, and `CropDto` and `MatchDto` no longer return it. Isar drops a removed property without a migration; old crop rows keep the stored attribute | @Server @Mobile |
| 1.26.0 | 2026-11-29 | The order row gains the server-only rating reminder marker `ratingReminderAt` (order-lifecycle 2.28.0, notifications-api 1.9.0; GCR-12): written once by the order cron 48 to 51 hours after the delivery was confirmed while the buyer has not rated every ratee, dropped from client payloads, never returned in the `OrderDto`; it names no ratee. No client schema change | @Server |
| 1.27.0 | 2026-12-03 | The `payout-ref#` reference item in escrow-idempotency is also written by the FUP-02 manual refund of an unapplied payment (escrow-protocol 2.34.0, FUP-216): `escrowId` `escrow-order-{orderId}`, `ref` `unapplied-refund#{paymentOrderId}`; the payout reference backfill writes it for the refunds recorded before. No client field changes | @Server |
| 1.28.0 | 2026-12-03 | The admin reads a check-in's stored `mocked` flag and the stored `dropoffCheckIn` and `dropoffAttempt` (FUP-604, `delivery-verification-api.md` 2.27.0, `escrow-protocol.md` 2.37.0): `pickupEvidence` check-ins add `mocked`, and the admin transaction and dispute reads add `dropoffEvidence`. Admin routes only; no party read, sync result or client schema changes. 1.27.0 is FUP-216's | @Server @Admin |
| 1.29.0 | 2026-12-04 | A stored check-in entry (`checkIns.{kind}`, `dropoffCheckIn`, `dropoffAttempt`) may carry `coarse: true` (FUP-445, `delivery-verification-api.md` 2.29.0, `escrow-protocol.md` 2.40.0): its fix was coarser than 1,000 m, so it is stored with `distanceChecked: false`; written only when true, read by the admin's transaction and dispute views only. No party read, sync result or client schema changes | @Server @Admin |
| 1.31.0 | 2026-12-08 | Order `paymentMethod` is `telebirr`, `cbe_transfer` or absent (FUP-71, `order-lifecycle.md` 2.34.0, `sync-protocol.md` 1.85.0): any other value is refused on create and update with `ORDER_VALIDATION`; a null or empty value is never stored; the mobile create no longer writes the `cbe_transfer` default (the Isar schema and the web model keep the nullable field, no shape change). Rows written before keep their value | @Server @Mobile |
| 1.32.0 | 2026-12-08 | Order gains the stored-only `dropoffExtension` map (FUP-339, order-lifecycle 2.35.0, `delivery-verification-api.md` 2.31.0): an admin's one extension of the drop-off deadline T8 (`at`, `hours`, `fromDeadlineAt`, `toDeadlineAt`, `fromVersion`), dropped from client payloads and never returned to a party; the admin views read it as `dropoffEvidence.extension`. `dropoffDeadlineAt` keeps its meaning (T8 as stored, the extended one once moved). No client schema change | @Server @Admin |
| 1.33.0 | 2026-12-17 | Order gains the server-only `cancelFeeRate`, `buyerCancelUntil`, `buyerCancels90d`, `cancelFeeTotal`, `cancelFeeFarmer`, `cancelFeeTrucker` and `cancelFeePlatform` (the buyer's cancel fee, order-lifecycle 2.36.0, behind `BUYER_CANCEL_FEE_RATE`); Isar schema and web mirror (all but the platform's part). `cancelReason` lists `buyer_cancelled` | @Server @Mobile |

---

## Next Steps

1. **Server-side DynamoDB schemas**: Create matching entity definitions in `server/src/Models/` with DynamoDB annotations.

2. **Add missing DynamoDB tables** (Task B4):
   - Deliveries table (PK: deliveryId, SK: tripId)
   - Payments table (PK: paymentId, SK: deliveryId)
   - SyncMetadata table (PK: idempotencyKey, SK: timestamp)

3. **Add Global Secondary Indexes**:
   - CropsTable: `StatusCreatedAtIndex` (query active listings sorted by recency)
   - TripsTable: `StatusDepartureDateIndex` (query upcoming trips)

4. **Implement sync engine** (F-08):
   - SyncQueue class (enqueue operations)
   - ConnectivityMonitor (detect online/offline)
   - SyncExecutor (process queue with retry logic)

---

**Document Status**: ✅ COMPLETE
**Implementation Status**: ✅ Mobile schemas implemented and tested
**Blocked By**: None
**Blocks**: F-08 (Sync Engine), F-10 (Crop Listing UI)
