# Sync operations reference

What this chapter covers: every operation the server accepts inside `POST /sync`, the write path the mobile and web apps use for almost every change. For each entity type and action it lists who may send it, the payload fields, the refusals with their codes, and what else the server changes when the operation succeeds.
The HTTP envelope itself (batch limits, status codes, result shape) is in the OpenAPI fragment `docs/manual/api/parts/escrow-sync.yaml`.

## How a batch is processed

`POST /sync` carries a batch of up to 50 operations. The server answers each operation on its own, in the order sent. One refused operation does not stop the others.

1. The body is read. A body that is not JSON answers `400 SYNC_VALIDATION` "Invalid JSON in request body.". A missing or blank `syncBatchId` or `clientId`, or an empty `operations` list, answers `400 SYNC_VALIDATION` with the member in `field`. More than 50 operations answers `400 SYNC_VALIDATION` "Maximum 50 operations per batch.". A `null` entry in `operations` answers "Operations must not contain null.". Nothing in the batch is applied.
2. The caller must have a user id in the token (`401 UNAUTHORIZED` otherwise). The role comes from the `custom:role` claim of the ID token.
3. Rate limit: 60 sync requests per user per 60-second window. Over the limit the whole batch answers `429 SYNC_RATE_LIMITED` with `Retry-After: 60`.
4. The caller's profile is read (strongly consistent). If it cannot be read the batch answers `503 SYNC_SERVER_ERROR`. A deleted or deleting account answers `410 ACCOUNT_004` (with `deletionState`). A suspended account answers `403 AUTH_025` "Account suspended.".
5. For each operation, in order:
   1. The five identifying members (`operationId`, `idempotencyKey`, `entityType`, `entityId`, `action`) must be present. The first missing one gives `error` `SYNC_VALIDATION: {member} is required.` (`operationId` reads `unknown` in the result when it is the one missing).
   2. `action` must be `create`, `update` or `delete`, else `error` "Invalid action: '...'. Must be create, update, or delete." (no code prefix).
   3. Order operations only: the app build gate (see Order).
   4. The idempotency key is scoped to the caller: if it does not already start with `{callerId}:` the server prefixes it. A caller id that contains `:` gives `error` `SYNC_VALIDATION: caller identity cannot scope the idempotency key.`.
   5. Server-only fields are removed from `data` without a refusal: `isFlagged`, `flagReason`, `gpsAnomalyFlag`, `ownerTier`, `ownerEffectiveRating`, `ownerRatingCount`, `ownerReliabilityPct`, `ownerReputationAt`, `farmerReliability`.
   6. Idempotency: if the scoped key was stored before, and the stored payload fingerprint differs from this one, the answer is `error` `SYNC_VALIDATION: idempotency key already used for a different operation payload; send this change with a new idempotency key.`. If it matches (or no fingerprint was stored) the answer is `duplicate` "Operation already processed." and nothing runs again.
   7. The operation goes to its entity handler (tables below). An unknown entity type gives `error` `SYNC_VALIDATION: Unsupported entity type: '...'.`.
   8. The key is stored with the payload fingerprint for 7 days, but only when the result is `success`, `conflict` or `duplicate`. An `error` or `deferred` result stores nothing, so the same key can be sent again.
   9. An unexpected exception gives `error` "Internal server error." (no code prefix).
6. The response is `200` with `syncBatchId` and one result per operation.

### Result statuses

| Status | Meaning | `serverVersion` / `serverData` |
|---|---|---|
| `success` | Applied (or already in the asked state, where noted). | New version; the stored row where the handler returns one. |
| `conflict` | The client is behind, or the entity is in a state the change cannot reach. | Stored version and, for the owner or a party, the stored row. |
| `duplicate` | Already applied under this key, or the same message, report or row exists. | None. |
| `deferred` | Cannot be decided yet (a dependency has not synced, or storage could not be read). The client re-queues without using a retry. | None. |
| `error` | Refused. `message` starts with a code and a colon (`CROP_VALIDATION: ...`) for permanent refusals. A message with no code prefix is treated as retryable by the clients. | None. |

`serverData` is the stored row with numbers as JSON numbers (`version`, quantities, prices, money fields, coordinates, `stars`) and a trip's `matchedListings` as an array of ids. The owner reputation fields (`ownerTier`, `ownerEffectiveRating`, `ownerRatingCount`, `ownerReliabilityPct`, `ownerReputationAt`) appear only when `REPUTATION_PUBLIC_TAGS_ENABLED` is on.

### Versions

The client version is read from the operation's `clientVersion`, else from `data.version`. When both are present `clientVersion` wins. Where a handler needs a version and none was sent it uses 0, which conflicts with any stored row. Updates and deletes are written with the condition "stored version equals the client version" and set version to client version plus 1.

A batch with 10 or more update or delete `conflict` results records one `STALE_VERSION_BURST` fraud signal on the caller.

### Fraud signals from refusals

Several refusals also write a fraud signal on the caller (at most one per user and signal type per batch). The main ones:

| Signal | Written when |
|---|---|
| `ROLE_FORBIDDEN` | A role gate refused (only when the token has a role claim), or an id field named another user, or the caller is not the owner or a party. |
| `IMMUTABLE_FIELD_CHANGE` | An update tried to change an identity field (owner id, name, phone), or a booked trip's frozen field. |
| `IDOR_CREATE_CONFLICT` | A create named an id that belongs to another user. |
| `CONTACT_IN_TEXT_REFUSED` | Any `CROP_CONTACT_IN_TEXT`, `TRIP_CONTACT_IN_TEXT`, drop-off note contact or `AUTH_027` refusal. |
| `STALE_VERSION_BURST` | 10 update or delete conflicts in one batch. |

### Feature flags that change sync behaviour

| Flag (env var on the sync Lambda) | dev | staging | prod | Effect here |
|---|---|---|---|---|
| `COMMITMENTS_ENABLED` | true | false | false | Farmer then trucker commitments, `awaiting_transport`, trip bookings, trip cancel cascade, trip auto-complete. |
| `MIN_ORDER_APP_BUILD` | 3 | 3 | 3 | Order operations from an older app are refused. |
| `PICKUP_CLASSIFICATION_ENABLED` | false | false | false | With commitments on: accepts `handoff_check_in` (pickup). |
| `DROPOFF_CLASSIFICATION_ENABLED` | false | false | false | With commitments on: drop-off check-in, arrival photo. |
| `REPUTATION_PENALTIES_ENABLED` | false | false | false | Reputation restriction gate on new listings, trips and accepts; owner reputation stamped on new rows. |
| `REPUTATION_PUBLIC_TAGS_ENABLED` | false | false | false | Owner reputation fields returned in `serverData`. |
| `TELEBIRR_MOCK` | set | set | not set | Mock payments: a submitted payment is funded by the sync handler itself. Not set in prod or when live Telebirr is enabled. |
| `FRAUD_HOLD_ENABLED` | true | false | false | The farmer's accept checks the order's escrow is not on hold. |

Optional tables also switch whole entity types off when their env var is absent (`INTENTS_TABLE`, `MATCH_EVENTS_TABLE`, `RATINGS_TABLE`, `MESSAGES_TABLE`, `TRIP_LOCATIONS_TABLE`, `LISTING_REPORTS_TABLE`, `UPLOADS_BUCKET`). All are set on the sync Lambda in every environment.

Sources: server/src/Functions/SyncFunction.cs (FunctionHandler, ProcessOperationAsync, MissingOperationMember, ServerOnlyFields, TryGetClientVersion, StaleVersionBurstThreshold), server/src/Helpers/SyncIdempotencyKey.cs, server/src/Helpers/SyncServerData.cs, server/src/Helpers/AccountDeletionGuard.cs (RefusalFor), server/src/Data/SyncMetadataRepository.cs (KeyTtl), server/src/RateLimiting/RateLimitService.cs (CheckSyncAllowedAsync, MaxSyncPerMinute), server/src/Models/SyncDtos.cs, infra/lib/config/environments.ts, infra/lib/stacks/api-stack.ts (sync Lambda environment, syncTelebirrMock)

## All operations

13 entity types, 22 accepted entity type and action pairs. A pair not listed here is answered with an `error` result. "Party" means the user whose id is in that field of the stored row; the token role is only checked where the Roles column names a role.

| Entity type | Action | Roles allowed | Required payload | Main refusals (codes) | Side effects |
|---|---|---|---|---|---|
| `crop_listing` | create | farmer (role) | `farmerId` (= caller), `cropType`, `quantity`, `pricePerKg`, `woreda`, `photoIds` | `CROP_UNAUTHORIZED`, `REPUTATION_RESTRICTED`, `CROP_PROFILE_UNAVAILABLE`, `CROP_PROFILE_INCOMPLETE`, `CROP_VALIDATION`, `CROP_CONTACT_IN_TEXT`, `FRAUD_ACCOUNT_HELD`, `FRAUD_VELOCITY_EXCEEDED`, `FRAUD_DUPLICATE_LISTING`; `conflict` if the id exists | Name and phone stamped from profile; hourly listing counter; `PRICE_ANOMALY` flag on the row; fraud signals |
| `crop_listing` | update | owning farmer | changed fields, `version` | `CROP_UNAUTHORIZED`, `CROP_ALREADY_DELETED` and `CROP_SOLD` (`conflict`), `CROP_VALIDATION`, `CROP_CONTACT_IN_TEXT`, `CROP_INVALID_TRANSITION`, `CROP_HAS_ACTIVE_ORDERS` | None beyond the row |
| `crop_listing` | delete | owning farmer | `version` | `CROP_UNAUTHORIZED`, `CROP_HAS_ACTIVE_ORDERS` | Soft delete (`deletedAt`, `status: deleted`) |
| `trip` | create | trucker (role) | `truckerId` (= caller), `fromWoreda`, `toWoreda`, `departureDate`, `capacity`, `pricePerQuintal` | `TRIP_UNAUTHORIZED`, `REPUTATION_RESTRICTED`, `TRIP_PROFILE_UNAVAILABLE`, `TRIP_PROFILE_INCOMPLETE`, `TRIP_VALIDATION`, `TRIP_CONTACT_IN_TEXT`, `FRAUD_ACCOUNT_HELD`, `FRAUD_DUPLICATE_LISTING` | Name and phone stamped; `TRIP_SAME_DAY` signal |
| `trip` | update | owning trucker | changed fields, `version` | `TRIP_UNAUTHORIZED`, `TRIP_ALREADY_CANCELLED`, `TRIP_ALREADY_DELIVERED` (`conflict`), `TRIP_TERMINAL_STATE`, `TRIP_VALIDATION`, `TRIP_CONTACT_IN_TEXT`, `TRIP_HAS_BOOKINGS`, `TRIP_INVALID_TRANSITION` | A cancel cascades to the trip's orders (commitments on) |
| `trip` | delete | owning trucker | `version` | as update | Soft delete, cancel cascade |
| `order` | create | buyer (role) | `listingId`, `buyerId` (= caller), `farmerId`, `buyerName`, `farmerName`, `cropType`, `quantity` (kg), `pricePerUnit`; `tripId` with `truckerId` for transport | `ORDER_VALIDATION`, `APP_UPDATE_REQUIRED`, `ORDER_UNAUTHORIZED`, `ORDER_CONTACT_IN_TEXT`, `FRAUD_ACCOUNT_HELD`, `ORDER_PROFILE_UNAVAILABLE`, `ORDER_PROFILE_INCOMPLETE`, `ORDER_TRIP_NOT_ELIGIBLE`, `TRIP_CAPACITY_EXCEEDED`, `REPUTATION_RESTRICTED` | Money computed by the server; audit `order_created`; `ORDER_ROUTE_MISMATCH` signal |
| `order` | update | buyer, farmer or trucker, by status edge (see Order) | `version` plus `status`, a command, `dropoffNote`, or the drop-off point | `ORDER_UNAUTHORIZED`, `ORDER_VALIDATION`, `ORDER_KYC_REQUIRED`, `AUTH_040`, `AUTH_041`, `ORDER_PAYMENT_TOTAL_OUT_OF_RANGE`, `ORDER_PAYMENT_METHOD_UNAVAILABLE`, `ORDER_CANCEL_NOT_ALLOWED`, `ORDER_RESPONSE_NOT_PENDING`, `ORDER_DEADLINE_PASSED`, `ORDER_DROPOFF_NOTE_LOCKED`, `ORDER_DELIVERY_LOCATION_LOCKED`, `ORDER_CONTACT_IN_TEXT`, `FRAUD_ACCOUNT_HELD` | Mock funding (stock, escrow, trip booking), refunds, stock restore, trip booking release, delivery cancels, audit rows, notifications from the orders stream |
| `delivery` | create | trucker of the order (trucker delivery) or buyer (`deliveryType: self_pickup`) | `orderId`, `listingId`, `farmerId`, `buyerId`; trucker delivery also `tripId`, `truckerId` (= caller), `qrToken` | `DELIVERY_UNAUTHORIZED`, `DELIVERY_VALIDATION`, `DELIVERY_PARTICIPANT_MISMATCH`, `DELIVERY_ORDER_REQUIRED`, `DELIVERY_PROFILE_UNAVAILABLE`, `DELIVERY_PROFILE_INCOMPLETE`, `DELIVERY_INVALID_FIELD` | Order's active delivery slot; escrow linked; audit `delivery_created`; `delivery_scheduled` or `buyer_collecting` notification |
| `delivery` | update | trucker (`pickedUp`, `inTransit`, drop-off code), buyer (`delivered`), farmer (`qrNonce`), any party (`disputed`, `cancelled`) | `status` and `version`, plus QR proof for `pickedUp` and `delivered` | `DELIVERY_UNAUTHORIZED`, `DELIVERY_INVALID_TRANSITION`, `DELIVERY_NONCE_MISSING`, `DELIVERY_NONCE_MISMATCH`, `DELIVERY_NONCE_EXPIRED`, `DELIVERY_NONCE_REPLAY`, `DELIVERY_NONCE_PENDING` (`deferred`), `DELIVERY_CODE_*`, `DELIVERY_GPS_PROXIMITY`, `DELIVERY_DISPUTE_EXPIRED`, `DELIVERY_DISPUTE_REFUSED`, `DELIVERY_DISPUTE_RETRY`, `AUTH_040`, `DELIVERY_CANCEL_NOT_ALLOWED`, `DELIVERY_ALREADY_CANCELLED` | Order follows the delivery; escrow stamped on confirm or frozen on dispute; trip auto-complete; audit rows; fraud signals |
| `delivery` | delete | any party | `version` | `DELIVERY_UNAUTHORIZED`, `DELIVERY_CANCEL_NOT_ALLOWED`, `DELIVERY_ALREADY_CANCELLED` | Same as a cancel: slot released, audit `delivery_cancelled` |
| `handoff_check_in` | create | trucker or collecting buyer (`arrived_pickup`), farmer (`crops_ready`), trucker (`arrived_dropoff`) | `orderId`, `kind`; `latitude`, `longitude` for arrivals | `CHECKIN_VALIDATION`, `CHECKIN_NOT_PARTY`, `CHECKIN_NOT_OPEN`, `CHECKIN_TOO_EARLY`, `CHECKIN_TOO_FAR`, `CHECKIN_TOO_LATE`, `CHECKIN_PHOTO_REQUIRED`. Off in every environment today (`SYNC_VALIDATION: Unsupported entity type`) | Check-in stored on the order; audit `handoff_check_in`; notifications |
| `delivery_photo` | create | trucker (`pickup`, `arrival`), buyer (`dropoff`) | `photoRef` | `DELIVERY_PHOTO_INVALID`, `DELIVERY_PHOTO_FORBIDDEN`, `DELIVERY_PHOTO_REFUSED`, `DELIVERY_PHOTO_EXISTS`, `DELIVERY_PHOTO_MISSING`, `DELIVERY_PHOTO_TOO_LARGE`, `DELIVERY_PHOTO_PENDING` (`deferred`) | Photo copied to evidence storage; ref on the delivery; conduct re-evaluated |
| `buyer_intent` | create, update, delete | buyer (role) | `buyerId`, `cropType` (create) | `INTENT_UNAVAILABLE`, `INTENT_UNAUTHORIZED`, `INTENT_VALIDATION` | None |
| `match_event` | create | buyer (role) | `buyerId`, `eventType`, `intentId` | `MATCH_EVENT_UNAVAILABLE`, `MATCH_EVENT_UNAUTHORIZED`, `MATCH_EVENT_VALIDATION` | None (telemetry row) |
| `rating` | create | buyer (role), the order's buyer | `raterId`, `orderId`, `rateeId`, `rateeRole`, `stars` | `RATING_UNAVAILABLE`, `RATING_UNAUTHORIZED`, `RATING_VALIDATION`, `RATING_FORBIDDEN`, `SYNC_VALIDATION`; `conflict` for a second rating | Ratee aggregate, reputation refresh, conduct re-evaluation |
| `message` | create | any role; both users must be parties of the order or delivery | `messageId`, `conversationId`, `contextType`, `contextId`, `senderId`, `recipientId`, `body` | `MESSAGE_UNAVAILABLE`, `MESSAGE_VALIDATION`, `MESSAGE_UNAUTHORIZED`, `MESSAGE_FORBIDDEN`, contact locked, `SYNC_VALIDATION` | Names stamped; `CHAT_CONTACT_BEFORE_DELIVERY` signal |
| `user` | update | the user themself | one of `preferredLanguage`, `displayName`, `woreda`, `companyName` | `USER_PROFILE_*`, `AUTH_027` | Profile-edit audit entry |
| `location_ping` | create | the trip's trucker | `tripId`, `kind`, `capturedAt`; fix also `source`, `latitude`, `longitude`, `accuracyM` | `LOCATION_VALIDATION`, `LOCATION_STALE`, `LOCATION_NOT_TRUCKER`, `LOCATION_NOT_ACTIVE` (`deferred`), `LOCATION_SHARING_ENDED`, `LOCATION_RATE_LIMITED` | Check-in effects: delivery to `inTransit`, `truck_nearby` stamp, GPS fraud signals |
| `listing_report` | create | buyer (role) | `listingType`, `listingId`, `reason` | `SYNC_VALIDATION`; `duplicate` when already reported | Report row in the admin queue |

Sources: server/src/Functions/SyncFunction.cs (ProcessOperationAsync dispatch), the partial files named in each section below

## crop_listing

A farmer's crop listing. Quantity is in quintals, price in ETB per kg.

### Payload fields

| Field | Type | Create | Update | Rule |
|---|---|---|---|---|
| `farmerId` | string | required | optional, must equal stored | Must equal the caller. Immutable. |
| `farmerName`, `farmerPhone` | string | ignored | optional, must equal stored | Overwritten on create from the caller's profile (display name, else full name; phone). Immutable on update. |
| `cropType` | string | required | optional | One of `teff`, `wheat`, `barley`, `maize`, `chickpea`, `lentils`, `sorghum`, `coffee`, `sesame` (case-insensitive). |
| `quantity` | number | required | optional | 0.01 to 10000 (quintals). |
| `pricePerKg` | number | required | optional | 0.01 to 1000 (ETB). |
| `woreda` | string | required | optional | 1 to 100 characters. Screened for phone numbers, unless it equals the profile woreda. |
| `latitude`, `longitude` | number | optional | optional | Latitude 3 to 15, longitude 33 to 48 (Ethiopia). |
| `locationName` | string | optional | optional | Screened for phone numbers. |
| `description` | string | optional | optional | At most 500 characters. Screened for phone numbers. |
| `photoIds` | array of string | required | optional | 2 to 4 distinct UUIDs (stored lowercased). |
| `status` | string | ignored | optional | Set to `available` on create. Update: see transitions. |
| `createdAt` | string | optional | optional | ISO 8601, not more than 24 hours in the future. |
| `listingId`, `audioNoteRef` | string | optional | optional | Stored as sent. |
| `version` | integer | optional | used | Client version. |

Any other field gives `CROP_VALIDATION: Unknown fields: ...`.

### Status transitions

| From | To | Who |
|---|---|---|
| `available` | `reserved`, `sold`, `deleted` | Owning farmer (update) |
| `reserved` | `available`, `sold`, `deleted` | Owning farmer (update) |
| any | `deleted` | Owning farmer (`delete` action, soft delete: `deletedAt` and `status: deleted`) |

### Create

Checks, in order:

1. No `data`: `error` "Create operation requires data payload.".
2. Role must be farmer: `CROP_UNAUTHORIZED: Only farmers can create crop listings.`.
3. `farmerId` must equal the caller: `CROP_UNAUTHORIZED: farmerId must match authenticated user.`.
4. Reputation restriction (only with `REPUTATION_PENALTIES_ENABLED`): `REPUTATION_RESTRICTED: until=...: Your account can't take new orders until ...` or `REPUTATION_RESTRICTED: until=review: ...`. An app that sends no `X-App-Build` gets the same sentence under `SYNC_VALIDATION:`.
5. Profile stamp: `CROP_PROFILE_UNAVAILABLE: Your profile could not be read. Please try again later.` or `CROP_PROFILE_INCOMPLETE: Add your name to your profile before creating a listing.`.
6. Unknown fields, then field rules: `CROP_VALIDATION: ...` (all failing rules joined).
7. Phone number in `description`, `locationName` or `woreda`: `CROP_CONTACT_IN_TEXT: Remove the phone number from {fields}. Contact opens after payment is held in escrow.`.
8. Risk tier CRITICAL: `FRAUD_ACCOUNT_HELD: Your account is under review. Some actions are paused. Contact support.`.
9. Fraud checks (only when the id is new):
   - the farmer already created 5 listings in the current UTC clock hour: `FRAUD_VELOCITY_EXCEEDED: Maximum 5 listings per hour exceeded.`;
   - a listing of the same crop type in the last hour within plus or minus 5% of the price, or an active listing of the same lot (same crop, quantity, woreda, and within 1 km when both have coordinates): `FRAUD_DUPLICATE_LISTING: A similar listing already exists. Please update your existing listing instead.`;
   - an unusual price (at least 5 recent prices, outside a median and MAD band) does not refuse: the row is stored with `isFlagged: true` and `flagReason: PRICE_ANOMALY`.
10. Write with `status: available`. If the id already exists: `conflict` "Crop listing already exists on server.", with the stored row only when the caller owns it (otherwise an `IDOR_CREATE_CONFLICT` signal).

Success: `serverVersion` 1 and the stored row. Side effects: the hourly listing counter goes up; a refused fraud check or a price flag writes a fraud signal (`FRAUD_VELOCITY_EXCEEDED`, `FRAUD_DUPLICATE_LISTING`, `DUPLICATE_LOT` or `PRICE_ANOMALY`); with reputation penalties on, the owner reputation fields are stamped on the row.

### Update

1. No `data`: "Update operation requires data payload.".
2. Not found: `error` "Crop listing not found." (no prefix).
3. Not the owner: `CROP_UNAUTHORIZED: You can only update your own crop listings.`.
4. Already deleted: `conflict` `CROP_ALREADY_DELETED: The listing is already deleted.` with the row. Sold: `conflict` `CROP_SOLD: The listing is sold.` with the row.
5. Unknown fields; identity change: `CROP_VALIDATION: {field} is immutable and cannot be changed on update.`; field rules: `CROP_VALIDATION: ...`.
6. Phone number in a changed screened field: `CROP_CONTACT_IN_TEXT: ...`.
7. A `status` outside the transition table: `conflict` (stale version) when the client version is below the stored one, else `CROP_INVALID_TRANSITION: Cannot transition from '...' to '...'.`.
8. `status: deleted`: refused while the listing has orders in `payment_submitted`, `funded`, `awaiting_transport` or `accepted`: `CROP_HAS_ACTIVE_ORDERS: This listing has N order(s) in progress. It cannot be deleted until they are completed or cancelled.` (old apps get `SYNC_VALIDATION:`). If the orders cannot be read: `error` "The listing's orders could not be checked. Please try again later." (retryable).
9. Versioned write. Mismatch: `conflict` with the stored row. A delete or sale that lands between read and write gives the `CROP_ALREADY_DELETED` or `CROP_SOLD` conflict.

### Delete

Not found, not the owner (`CROP_UNAUTHORIZED: You can only delete your own crop listings.`), already deleted (answered `success` with the stored version), active orders (`CROP_HAS_ACTIVE_ORDERS`), then a versioned soft delete. Version mismatch: `conflict` "Version conflict on delete." with the row.

Sources: server/src/Functions/SyncFunction.cs (ProcessCropListingAsync, ValidateCropFields, AllowedCropFields, AllowedCropTypes, CropTransitions, ImmutableCropIdentityFields, StampOwnerContactAsync, CropContactScreenedFields), server/src/Functions/SyncFunction.ListingGuards.cs (CheckListingRemovalAllowedAsync, ListingHoldingOrderStatuses), server/src/Functions/SyncFunction.Reputation.cs (RefuseIfRestricted, StampOwnerReputation), server/src/Helpers/ReputationGate.cs, server/src/Helpers/CropPhotoKeys.cs (TryNormalizePhotoIds), server/src/Services/FraudDetectionService.cs (CheckListingCreationAsync, MaxListingsPerHour, PriceTolerancePercent, DuplicateLotRadiusKm), server/src/Data/CropRepository.cs (UpdateAsync, DeleteAsync), server/src/Helpers/RiskGatePolicy.cs

## trip

A trucker's trip listing. Capacity is in quintals, price in ETB per quintal.

### Payload fields

| Field | Type | Create | Update | Rule |
|---|---|---|---|---|
| `truckerId` | string | required | must equal stored | Must equal the caller. Immutable. |
| `truckerName`, `truckerPhone` | string | overwritten | must equal stored | Stamped on create from the caller's profile. Phone must be Ethiopian format and is stored as `+251XXXXXXXXX`. Name 1 to 100 characters. Immutable. |
| `fromWoreda`, `toWoreda` | string | required | optional | 1 to 100 characters each, must differ. Screened for phone numbers. Frozen while the trip has bookings. |
| `departureDate` | string | required | optional | ISO 8601 date and time (`YYYY-MM-DDTHH:MM` with optional seconds, fraction and zone). Must be in the future and within 30 days (on update only when changed). Stored as UTC `yyyy-MM-ddTHH:mm:ss.fffZ`. Frozen while booked. |
| `capacity` | number | required | optional | 0.1 to 1000 quintals. With bookings: not below the booked quintals. |
| `pricePerQuintal` | number | required | optional | 0.01 to 10000 ETB. Frozen while booked (0.01 tolerance). |
| `destinationLatitude`, `destinationLongitude` | number | optional | optional | Sent together. Latitude 3 to 15, longitude 32.5 to 48.5. Frozen once set while booked. |
| `vehiclePlate`, `vehicleDescription` | string | optional | optional | Screened for phone numbers. |
| `status` | string | must be `open` if sent | optional | See transitions. |
| `matchedListings` | string | optional | optional | Stored as a JSON text; `[]` when absent. Returned as an array. |
| `version` | integer | optional | used | Client version. |

Any other field: `TRIP_VALIDATION: Unknown fields: ...`.

### Status transitions

| From | To | Who |
|---|---|---|
| `open` | `matched`, `cancelled` | Owning trucker. With commitments on, the client may not set `matched` (the server sets it when the trip is fully booked). |
| `open` | `inTransit` | Owning trucker, only with commitments on and booked quintals above 0. |
| `matched` | `inTransit`, `cancelled` | Owning trucker |
| `inTransit` | `delivered` | Owning trucker; with commitments on also the server, once every delivery of the trip is delivered, disputed or cancelled and no order waits for the truck. |
| any non-terminal | `cancelled` | Owning trucker (`delete` action: soft delete with `deletedAt`) |

`cancelled` and `delivered` are terminal.

### Create

1. No `data`; role must be trucker (`TRIP_UNAUTHORIZED: Only truckers can create trip listings.`); `truckerId` must equal the caller (`TRIP_UNAUTHORIZED: truckerId must match authenticated user.`).
2. Reputation restriction (`REPUTATION_RESTRICTED`, as for crops).
3. Profile stamp: `TRIP_PROFILE_UNAVAILABLE` or `TRIP_PROFILE_INCOMPLETE`.
4. Unknown fields and field rules: `TRIP_VALIDATION: ...`.
5. Phone number in `vehicleDescription`, `vehiclePlate`, `fromWoreda` or `toWoreda`: `TRIP_CONTACT_IN_TEXT: Remove the phone number from ...`.
6. Risk tier CRITICAL: `FRAUD_ACCOUNT_HELD: ...`.
7. Duplicate trip (an open trip of this trucker on the same route the same day): `FRAUD_DUPLICATE_LISTING: You already have a trip on this route on that day. Please update your existing trip instead.` (signal `DUPLICATE_TRIP`). Another open trip the same day on another route does not refuse; it writes a `TRIP_SAME_DAY` signal after the write.
8. Write with `status: open`, version 1. Existing id: `conflict` "Trip already exists on server." (row only for the owner).

### Update

1. No `data`; not found (`error` "Trip not found."); not the owner (`TRIP_UNAUTHORIZED: You can only update your own trips.`).
2. A deleted trip: `conflict` `TRIP_ALREADY_CANCELLED: The trip is already cancelled.` when the update asks for `cancelled`, `conflict` (stale version) when the client is behind, else `TRIP_ALREADY_CANCELLED: Cannot update a deleted trip.`. A `cancelled` or `delivered` trip: the same pattern with `TRIP_ALREADY_CANCELLED` / `TRIP_ALREADY_DELIVERED` conflicts, else `TRIP_TERMINAL_STATE: Cannot update a terminal-state trip.`.
3. Unknown fields; identity change (`TRIP_VALIDATION: {field} is immutable ...`); field rules; contact in text.
4. Commitments on: client `matched` refused (`TRIP_VALIDATION: 'matched' is set by the server when the trip is fully booked.`); with bookings, a changed frozen field or a capacity below the booked quintals: `TRIP_HAS_BOOKINGS: ...` (old apps get `SYNC_VALIDATION:`).
5. Invalid transition: stale-version `conflict` or `TRIP_INVALID_TRANSITION: Cannot transition from '...' to '...'.`.
6. Cancel with commitments on: refused while any order of the trip is `pickup_confirmed` or `in_transit`: `TRIP_HAS_BOOKINGS: Crops from this trip are already on the way; it can no longer be cancelled.`. Orders unreadable: `error` "The trip's orders could not be checked. Please try again later.".
7. Versioned write. A new `capacity` also sets `remainingQuintals` to capacity minus booked quintals. Mismatch: `conflict` "Version conflict: server has version X, client expected Y." with the row.

### Delete

Same owner and terminal checks (`TRIP_ALREADY_CANCELLED: Trip is already deleted.`, `TRIP_TERMINAL_STATE: Cannot delete a terminal-state trip.`), the same cancel guard, then sets `deletedAt`, `status: cancelled`. Mismatch: `conflict` "Version conflict on delete.".

### Trip cancel cascade (commitments on)

After a successful cancel or delete, for each order on the trip whose trucker said yes:

| Order state | What the server does |
|---|---|
| `funded`, farmer has not accepted | Stamps the trucker response `cancelled`. |
| `funded` or `accepted` | Cancels the order's pending delivery (audit `delivery_cancelled`), frees the order's delivery slot, moves the order to `awaiting_transport` with transport failure `trip_cancelled` (audit `order_updated`). A delivery already picked up is left for the parties. |
| other | Nothing. |

When at least one order lost its transport, the `cancel_after_fund` pattern rule runs on the trucker (signal `CANCEL_AFTER_FUND_RATE` when it hits).

Sources: server/src/Functions/SyncFunction.cs (ProcessTripAsync, ValidateTripFields, AllowedTripFields, ValidTransitions, ImmutableTripIdentityFields, TripContactScreenedFields, NormalizeDepartureDate), server/src/Functions/SyncFunction.TripLifecycle.cs (TerminalTripConflict, TryCompleteTripAsync), server/src/Functions/SyncFunction.Commitments.cs (CheckBookedTripUpdate, FrozenBookedTripFields, CheckTripCancelAllowedAsync, CascadeTripCancelAsync), server/src/Functions/SyncFunction.ListingGuards.cs (CheckTripCreationFraudAsync), server/src/Services/FraudDetectionService.cs (CheckTripCreationAsync), server/src/Services/OrderCommitment.cs

## order

A buyer's order for part of a listing, with or without a trip. Actions `create` and `update` only: `delete` is answered `ORDER_VALIDATION: Invalid action 'delete' for orders. Allowed: create, update.`.

Every order operation first passes the app build gate (`MIN_ORDER_APP_BUILD`, 3 in every environment): no readable `X-App-Build` header gives `ORDER_VALIDATION: This version of the app is too old for orders. Update WeredaConnect to continue.`, a lower build gives `APP_UPDATE_REQUIRED:` with the same sentence. The gate runs before the idempotency check.

### Wire casing

Property names are camelCase in `data` and in `serverData`, like every other entity. The status and other enum VALUES are snake_case: `pending_payment`, `payment_submitted`, `awaiting_transport`, `pickup_confirmed`, `in_transit`, `self_pickup`, `not_asked`, `trip_cancelled` and so on. Delivery statuses quoted inside order messages stay camelCase (`pickedUp`, `inTransit`). In `serverData` only `version`, `quantity`, `pricePerUnit`, `cropCost`, `transportCost`, `commissionRate`, `commissionAmount`, `orderTotal`, `deliveryLatitude` and `deliveryLongitude` are JSON numbers; other stored numbers come back as strings.

### Payload fields

| Field | Type | Create | Update | Rule |
|---|---|---|---|---|
| `listingId` | string | required | immutable | Listing must exist and be `available`. |
| `buyerId` | string | required | immutable | Must equal the caller. |
| `farmerId` | string | required | immutable | Must be the listing's farmer, and not the buyer. |
| `buyerName` | string | required (value replaced) | immutable | At most 100 characters. Replaced by the caller's display name, else full name. |
| `farmerName` | string | required (value replaced) | immutable | At most 100 characters. Replaced by the listing's farmer name. |
| `cropType` | string | required | immutable | Crop list as for listings, and equal to the listing's crop. |
| `quantity` | number | required | immutable | KILOGRAMS, 0.01 to 1,000,000, and not more than the listing stock (quintals x 100). |
| `pricePerUnit` | number | required | immutable | ETB per kg, above 0 and at most 10000, within 0.01 of the listing's `pricePerKg`. |
| `tripId`, `truckerId` | string | optional, together | immutable | Trip must exist, be `open` or `matched`, belong to that trucker, not have left, and have room. |
| `truckerName` | string | optional (value replaced) | immutable | Replaced by the trip's trucker name, or removed. |
| `transportCost` | number | optional | immutable | With a trip: within 0.01 of kg / 100 x trip `pricePerQuintal`. Without a trip: absent or 0. Always replaced by the server value. |
| `paymentMethod` | string or null | optional | optional | `telebirr` or `cbe_transfer`; anything else is `ORDER_VALIDATION: paymentMethod must be telebirr or cbe_transfer.` A null or empty value names no method: not stored on create, dropped on update (the stored one stays). In live mode an update that moves to `payment_submitted` must also name `telebirr` if it names one. |
| `cbeTransactionId` | string | optional | optional | At most 100 characters. |
| `status` | string | ignored (forced `created`) | see transitions | |
| `rejectionReason`, `cancelReason` | string | optional | optional | At most 500 characters. A reserved server cancel code is moved to `cancelNote`. |
| `dropoffNote` | string or null | optional | buyer only | Trimmed, one line, at most 80 characters (grapheme clusters), no phone number. |
| `deliveryLatitude`, `deliveryLongitude` | number or null | optional | buyer only | Together, JSON numbers. Latitude 3 to 15, longitude 32.5 to 48.5. Dropped without refusal on an order without a trip. |
| `farmerResponse`, `truckerResponse`, `declineReason` | string | refused | commands | See Commitments. |
| `orderId` | string | refused (unknown field) | echo | Must equal `entityId`, then dropped. |
| `version` | integer | ignored | required | Missing on update: `ORDER_VALIDATION: version is required for order updates (send clientVersion or data.version).`. |

Server-only fields are dropped silently from create and update payloads, among them `cropCost`, `commissionRate`, `commissionAmount`, `orderTotal`, `paymentVerifiedAt`, `respondedAt`, `cancelledAt`, `fulfillment`, `pickupDate`, the commitment timestamps and deadlines, `transportFailure`, `cancelledBy`, `faultParty`, the Telebirr ids, `paymentSubmittedAt`, `pickupDeadlineAt`, `cancelNote`, the admin queue fields, `paymentHoldUntil`, `pendingPaymentAt`, `pickupPlace`, `dropoffPlace`, the pickup and drop-off judgement fields and `nextDeadlineAt`. Anything else not listed above gives `ORDER_VALIDATION: Unknown fields: ...`.

### Money (computed on create)

| Amount | Formula |
|---|---|
| `cropCost` | kg x `pricePerUnit`, rounded to 2 decimals |
| `transportCost` | kg / 100 x trip `pricePerQuintal`, rounded (0 without a trip) |
| `commissionRate` | SSM parameter `COMMISSION_RATE_PARAM` (deployed value 0.05), cached 15 minutes; 0.05 if unreadable or not between 0 and 1 |
| `commissionAmount` | `cropCost` x `commissionRate`, rounded (commission is on the crop only) |
| `orderTotal` | `cropCost` + `transportCost` + `commissionAmount` |

Rounding is away from zero. Example: 250 kg of teff at 85 ETB/kg on a trip at 120 ETB per quintal: crop 21,250.00, transport 300.00, commission 1,062.50, total 22,612.50.

### Status transitions

| From | To | Who | Notes |
|---|---|---|---|
| `created` | `pending_payment`, `payment_submitted`, `cancelled` | buyer | |
| `pending_payment` | `payment_submitted`, `cancelled` | buyer | |
| `payment_submitted` | `funded`, `payment_failed` | server only | Mock: the sync handler funds at once. Live: the Telebirr webhook. |
| `payment_failed` | `pending_payment`, `payment_submitted`, `cancelled` | buyer | |
| `funded` | `accepted`, `rejected` | farmer | Commitments on: rewritten to the farmer's accept or decline command. |
| `funded` | `cancelled` | buyer | Commitments off, or an order with `cancelFeeRate` (see Cancel with a fee); otherwise both buyer and farmer get `ORDER_CANCEL_NOT_ALLOWED`. |
| `funded`, `accepted` | `awaiting_transport` | server only | Trip full or cancelled, trucker declined or dropped out, or an expiry. |
| `accepted` | `pickup_confirmed` | any party | The active delivery must be `pickedUp`, `inTransit` or `delivered`. |
| `accepted` | `cancelled` | buyer (after the pickup deadline, or an order with `cancelFeeRate`: see Cancel with a fee); farmer (commitments on, recent sign-in) | Transport-failure cancel. |
| `awaiting_transport` | `cancelled` | buyer or farmer | Transport-failure cancel. |
| `pickup_confirmed` | `in_transit` | any party | Active delivery `inTransit` or `delivered`. |
| `in_transit` | `delivered` | any party | When there is an active delivery it must be `delivered`. |
| `delivered` | `disbursing`, `disputed` | server only | |
| `disbursing` | `settled` | server only | |
| `disputed` | `dispute_resolved` | server only | |

Terminal: `rejected`, `cancelled`, `settled`, `dispute_resolved`. A request for a system-managed status gives `ORDER_UNAUTHORIZED: '{status}' is a system-managed transition.`; a buyer-only or farmer-only edge from the wrong party gives `ORDER_UNAUTHORIZED: Only the buyer can transition to '...'.` or `Only the farmer ...`. An edge not in the table gives `ORDER_VALIDATION: Invalid status transition from '...' to '...'.`, or a `conflict` when the client version is behind. A trucker who is not also buyer or farmer may only send `pickup_confirmed`, `in_transit`, `delivered` or a `truckerResponse` (`ORDER_UNAUTHORIZED: The trucker may only set pickup_confirmed, in_transit or delivered.`). Delivery updates also move the order forward along `accepted`, `pickup_confirmed`, `in_transit`, `delivered`.

### Create

Checks, in order:

1. No `data`: "Create operation requires data payload.".
2. Role buyer (`ORDER_UNAUTHORIZED: Only buyers can create orders.`); `buyerId` equals the caller (`ORDER_UNAUTHORIZED: buyerId must match authenticated user.`).
3. A command field sent: `ORDER_VALIDATION: farmerResponse cannot be set when creating an order.` (signal `IMMUTABLE_FIELD_CHANGE`). Unknown fields. Field rules (`ORDER_VALIDATION: ...`).
4. Phone number in `dropoffNote`: `ORDER_CONTACT_IN_TEXT: Remove the phone number from dropoffNote. Contact opens after payment is held in escrow.`.
5. Risk tier CRITICAL: `FRAUD_ACCOUNT_HELD: ...`.
6. Profile: `ORDER_PROFILE_UNAVAILABLE: Your profile could not be read. Please try again later.` or `ORDER_PROFILE_INCOMPLETE: Add your name to your profile before placing an order.`. The buyer's woreda is stamped as `dropoffPlace`.
7. Listing: `ORDER_VALIDATION: Listing not found.`, `Listing is not available for orders (status: ...).`, `farmerId must be the farmer on the listing.`, `Self-trading not allowed. Buyer and farmer must be different users.`, `cropType must match the listing.`, `pricePerUnit must equal the listing price (X ETB/kg).`, `quantity (X kg) exceeds the listing stock (Y kg).`. The listing's `locationName` is stamped as `pickupPlace`.
8. Trip: `tripId and truckerId must be provided together.`, `Trip not found.`, `Trip is not open for orders (status: ...).`, `truckerId must be the trucker on the trip.`; a trip that left before the start of today (Ethiopian day, UTC+3): `ORDER_TRIP_NOT_ELIGIBLE: This trip has already left; choose another trip.`; commitments on and departure within the response window (24 hours): `ORDER_VALIDATION: This trip leaves within 24 hours; choose a later trip.`; not enough room: `TRIP_CAPACITY_EXCEEDED: The trip has only X quintals free.`; no valid price; wrong `transportCost`; `transportCost requires a tripId.`.
9. Money computed, status forced `created`.
10. Reputation penalties on: the farmer or trucker is suspended or restricted: `REPUTATION_RESTRICTED: counterparty: This farmer or trucker can't take new orders right now.` (or "The seller's account could not be checked. Please try again later.").
11. Write. Existing id: `conflict` "Order already exists on server." (row only for a party; otherwise `IDOR_CREATE_CONFLICT`).

Success: `serverVersion` 1 and the row. Side effects: audit `order_created`; `ORDER_ROUTE_MISMATCH` signal (weight 0) when the trip's start woreda matches neither the listing's woreda nor its place. No stock, escrow or booking is touched, and no notification is sent (the orders stream reacts to changes only).

### Update

Prelude, in order: data present; the order exists (strong read, else `error` "Order not found."); the caller is the buyer, farmer or trucker (`ORDER_UNAUTHORIZED: You can only update orders you are a participant in.`); drop-off note and drop-off point rules; command routing; server-only fields dropped; `orderId` echo; unknown fields; immutable fields (`ORDER_VALIDATION: {field} is immutable and cannot be changed on update.`); field rules; status gates; version required. An update with nothing left to write answers `success` at the stored version, or `conflict` when the version differs.

Drop-off note and drop-off point (`dropoffNote`, `deliveryLatitude`, `deliveryLongitude`):

| Rule | Refusal |
|---|---|
| Only the buyer may change them | `ORDER_UNAUTHORIZED: Only the buyer can change the drop-off note.` / `... the drop-off place.` |
| Order status must be `created`, `pending_payment`, `payment_submitted`, `payment_failed`, `funded`, `awaiting_transport` or `accepted`, and the active delivery not picked up | `ORDER_DROPOFF_NOTE_LOCKED: The drop-off note can only be changed before pickup.` / `ORDER_DELIVERY_LOCATION_LOCKED: The drop-off place can only be changed before pickup.` |
| No phone number in the note | `ORDER_CONTACT_IN_TEXT: ...` |
| An unchanged value | Dropped, no refusal |

Payment (`status: payment_submitted`, buyer), checks in order:

1. Commitments on with a trip: the trip must still be open or matched, have room, and leave more than 12 hours from now (`ORDER_VALIDATION: This trip is no longer available; place a new order.`).
2. Listing stock (`ORDER_VALIDATION: quantity (X kg) exceeds the listing stock (Y kg). Place a new order.`).
3. Risk tier CRITICAL (`FRAUD_ACCOUNT_HELD`).
4. No party deleted (`ORDER_VALIDATION: A party to this order has deleted their account.`).
5. KYC on the order total: `ORDER_KYC_REQUIRED: buyer_phone: ...`, `farmer_phone: ...`; above 10,000 ETB `buyer_fayda: Verify your Fayda ID to pay more than 10,000 ETB.` and `farmer_fayda: ...`; `unavailable: ...` when the users table is missing.
6. Step-up (300-second window): above 10,000 ETB, or HIGH risk, a recent Fayda sign-in (`AUTH_041: Confirm it's you with Fayda to continue with this payment.`); a recent password sign-in (`AUTH_040: Please sign in again to confirm this action.`) except for LOW risk above 10,000 ETB.
7. Live mode only: total 100 to 500,000 ETB (`ORDER_PAYMENT_TOTAL_OUT_OF_RANGE: ...`) and `paymentMethod` `telebirr` if sent (`ORDER_PAYMENT_METHOD_UNAVAILABLE: Bank transfer (cbe_transfer) is not available yet. Pay with Telebirr.`).

After the write: pattern signals on the buyer (`AMOUNT_ANOMALY`, `NEW_ACCOUNT_LARGE_AMOUNT`, `KYC_THRESHOLD_STRUCTURING`). Mock mode (`TELEBIRR_MOCK=true`): a second write moves the order to `funded` (with commitments on also `fulfillment`, `farmerResponse: pending`, `farmerDeadlineAt`, `truckerResponse`, `pickupDate`), audit `payment_verified`, then the funded side effects: listing stock reduced (the listing becomes `reserved` at 0), escrow `escrow-order-{orderId}` created as `escrowed`, trip quintals reserved (commitments on; a full or cancelled trip moves the order to `awaiting_transport`). If the stock is gone the order is cancelled with `listing_out_of_stock` and the refund armed. Live mode: the order stays `payment_submitted` until the Telebirr webhook funds it.

Farmer accept with commitments off (`status: accepted` from `funded`): the order's escrow must not be `held` (`ORDER_VALIDATION: This order is under review and cannot be accepted. Contact support.`; with `FRAUD_HOLD_ENABLED` the write itself checks it). `pickupDeadlineAt` is stamped: the later of trip departure and accept time plus 48 hours, or accept time plus 7 days without a trip.

Farmer reject or buyer cancel of a `funded` order (commitments off): the order is closed and the escrow refund armed in one transaction (refund reasons `order_rejected`, `order_cancelled`), then the listing stock is restored. Busy escrow (disputed or settling): `ORDER_CANCEL_NOT_ALLOWED: payment_disputed: The payment is being settled or reviewed.` or the same with `payment_settling`.

`pickup_confirmed` and `in_transit` need the active delivery to be there (`ORDER_VALIDATION: The order has no active delivery; ...`, `The delivery is not picked up yet ...`). `delivered` with an active delivery that is not `delivered`: `ORDER_VALIDATION: The delivery has not been confirmed yet ...`.

Success: `serverVersion` is the client version plus 1 (in mock funding, the funded row's version), with the written row. Version mismatch: `conflict` "Version conflict: server has version X, client expected Y." with the stored row.

### Commitments (commitments on: dev only)

The farmer answers with `farmerResponse`, the trucker with `truckerResponse`: `accept` (or `accepted`) or `decline` (also `declined`, `reject`, `rejected`), with optional `declineReason` (`date`, `capacity`, `price`, `route`, `crop_not_ready`, `other`). Only the command field, `version` and echo fields are allowed in that payload.

| Who | Row state | Command | Result |
|---|---|---|---|
| farmer | `funded`, farmer pending, before `farmerDeadlineAt` | accept, order without trip | `accepted` |
| farmer | same, trip order | accept | Stays `funded`; trucker asked (`truckerResponse: pending`, `truckerDeadlineAt` = the earlier of now plus 24 hours and departure minus 12 hours, at least 1 hour away) |
| farmer | same, trip already full or cancelled | accept | `awaiting_transport` (`trip_full` or `trip_cancelled`), buyer choice deadline now plus 48 hours |
| farmer | `funded`, pending | decline | `rejected`, refund armed, stock restored, booking released |
| farmer | past the deadline | accept | `ORDER_DEADLINE_PASSED: The time to answer this order has passed; the buyer is being refunded.` |
| farmer | already answered | any | `ORDER_RESPONSE_NOT_PENDING: ...` (repeat accept is a no-op `success`) |
| trucker | `funded`, farmer accepted, trucker pending | accept | `accepted`, booking confirmed on the trip |
| trucker | same | decline | `awaiting_transport` (`trucker_declined`), booking released |
| trucker | `accepted` | decline (drop-out) | Needs a recent sign-in (`AUTH_040: Please sign in again to cancel a delivery you accepted.`). Refused once picked up. `awaiting_transport` (`trucker_cancelled`), pending delivery cancelled, booking released, `CANCEL_AFTER_FUND_RATE` check |
| trucker | farmer not yet accepted | any | `ORDER_RESPONSE_NOT_PENDING: The farmer has not accepted this order yet. You will be asked once they do.` |
| trucker | past the trucker deadline | accept | `ORDER_DEADLINE_PASSED: The time to accept this transport request has passed.` |

With reputation penalties on, an accept from a restricted user gives `REPUTATION_RESTRICTED: ...`. Audit actions `farmer_responded` and `trucker_responded`. With commitments off, a farmer's `farmerResponse` is turned into `status: accepted` for accept and `rejected` for any other value, even an empty one.

### Cancel

| Stored status | Buyer | Farmer |
|---|---|---|
| `created`, `pending_payment`, `payment_failed` | Cancel, no money moves | `ORDER_UNAUTHORIZED` |
| `funded` | Commitments off: cancel with refund. On: `ORDER_CANCEL_NOT_ALLOWED: The farmer and the trucker are deciding; you will be told as soon as they answer.` | `ORDER_UNAUTHORIZED` (off) / `ORDER_CANCEL_NOT_ALLOWED` (on) |
| `accepted` | Transport-failure cancel after the pickup deadline | Commitments on: needs a sign-in within 300 seconds (`AUTH_040: Please sign in again to cancel an order you accepted.`), then cancel with fault on the farmer |
| `awaiting_transport` | Transport-failure cancel | Transport-failure cancel |
| `pickup_confirmed` or later | Not an edge | Not an edge |

**Cancel with a fee.** An order created while `BUYER_CANCEL_FEE_RATE` is set (dev only) carries `cancelFeeRate`. Its buyer may cancel on `funded` (free until the farmer accepted) and on `accepted` before pickup, and sends `cancelFeeAccepted`: the total fee in ETB, left out when it is free. Refusals: `ORDER_CANCEL_NOT_ALLOWED: cancel_fee_changed: The cancel fee is X ETB.` (missing or another amount), `...: trip_leaves_soon: ...` (a trip order from `buyerCancelUntil`, 24 hours before the trip, until the pickup deadline; after it the transport-failure cancel below applies) and `...: pickup_started: ...` (a self-pickup order with a delivery). Written: `cancelReason: buyer_cancelled`, `cancelledBy` and `faultParty` `buyer`, `cancelFeeTotal`, `cancelFeeFarmer`, `cancelFeeTrucker`, `cancelFeePlatform`. Then the same path as below, with the refund less the fee.

Transport-failure cancel, in order: version must match exactly (else `conflict`); before the pickup deadline `ORDER_CANCEL_NOT_ALLOWED: The crops can still be collected until {time}.`; a pickup already judged from check-ins `ORDER_CANCEL_NOT_ALLOWED: The pickup is judged from the arrival check-ins; you will be told the outcome.`; picked-up crops `ORDER_CANCEL_NOT_ALLOWED: The crops were already picked up.`; busy escrow `ORDER_CANCEL_NOT_ALLOWED: <reason>: The payment is being settled or reviewed.` (`payment_disputed`, `payment_settling` or `payment_held`; no reason when an escrow that changed after the check cannot be read again). Then pending deliveries are cancelled and the order is cancelled with the refund armed in one transaction. Written fields: `cancelReason` (`transport_failed_buyer_cancelled` or `farmer_cancelled`), `cancelledBy`, `faultParty`, and the client's text as `cancelNote`. Side effects: audit `order_cancelled`, slot released, stock restored, booking released; a buyer cancel while contact was open writes `CONTACT_THEN_TRANSPORT_CANCEL`, and from the 3rd such cancel in 30 days `TRANSPORT_CANCEL_REPEAT`.

Reserved cancel codes a client cannot write as `cancelReason` (moved to `cancelNote`): `transport_failed_buyer_cancelled`, `escrow_refunded`, `buyer_withdrew`, `unpaid_expired`, `farmer_response_expired`, `farmer_cancelled`, `farmer_no_show`, `transport_not_arranged`, `listing_out_of_stock`, `buyer_no_show`, `account_deleted`, and any text starting with `Auto-cancelled`.

Notifications are sent by the orders table stream, not by `/sync`: for example `payment_confirmed` to the buyer and `order_request` to the farmer on `funded`, `transport_request` to the trucker, `order_confirmed` on `accepted`, `order_rejected`, `transport_failed`, `order_cancelled`, `picked_up`, `in_transit`, `delivered`.

Sources: server/src/Functions/SyncFunction.cs (ProcessOrderAsync, ProcessOrderCreateAsync, ProcessOrderUpdateAsync, ValidateOrderFields, ValidateOrderTransitionAuth, OrderTransitions, AllowedOrderFields, OrderServerOnlyFields, BindOrderToListing, BindOrderToTrip, TryAutoFundMockOrderAsync, TryCloseOrderWithRefundAsync, ProcessTransportFailureCancelAsync, KeepServerCancelCodesReserved, GetCommissionRate), server/src/Functions/SyncFunction.Commitments.cs, server/src/Functions/SyncFunction.DropoffNote.cs, server/src/Functions/SyncFunction.DeliveryLocation.cs, server/src/Functions/SyncFunction.Reputation.cs (RefuseRestrictedCounterpartyAsync), server/src/Helpers/OrderAppBuildGate.cs, server/src/Helpers/KycPolicy.cs, server/src/Helpers/StepUpPolicy.cs, server/src/Helpers/PickupDeadline.cs, server/src/Services/OrderCommitment.cs, server/src/Services/OrderFundingService.cs, server/src/Services/NotificationRules.cs

## delivery

The movement of an order's crops: a trucker delivery (created by the order's trucker) or a self-pickup (created by the buyer, `deliveryType: self_pickup`). The token role is never checked here; authority comes from the `buyerId`, `farmerId` and `truckerId` on the row or payload. An order has at most one active delivery at a time.

### Payload fields

| Field | Type | Create | Update | Rule |
|---|---|---|---|---|
| `deliveryId` | string | optional echo | optional echo | Must equal `entityId` (`DELIVERY_VALIDATION: deliveryId does not match the operation entityId.`), then dropped. |
| `orderId` | string | required | immutable | `DELIVERY_ORDER_REQUIRED: A delivery must reference its orderId.` |
| `tripId` | UUID | required (trucker delivery), must equal the order's | immutable | Self-pickup: replaced by `entityId`, so a self-pickup `entityId` must be a UUID. |
| `listingId` | UUID | required, must exist, not deleted, equal the order's | immutable | |
| `farmerId` | UUID | required, the listing owner and the order's farmer | immutable | |
| `buyerId` | UUID | required, a user with role buyer, the order's buyer | immutable | Self-pickup: must equal the caller. |
| `truckerId` | string | trucker delivery: required and equal to the caller; self-pickup: must be empty | immutable | |
| `farmerName`, `buyerName`, `truckerName` | string | stamped by the server | immutable | 1 to 200 characters. |
| `farmerPhone`, `buyerPhone`, `truckerPhone` | string | stamped by the server | immutable | Never returned in `serverData`. |
| `deliveryType` | string | optional | immutable | `self_pickup` selects self-pickup; anything else is a trucker delivery. |
| `qrToken` | string | required for trucker delivery, 1 to 500 characters | ignored | |
| `status` | string | ignored (forced `pending`) | see transitions | camelCase values. |
| `gpsPickup` | object | dropped | only with `pickedUp` | `latitude`, `longitude` numbers (optional `capturedAt`, `accuracyM` kept as evidence). |
| `gpsDropoff` | object | dropped | only with `delivered` | Same shape. |
| `disputeReason` | string | dropped | only with `disputed` | 1 to 500 characters. |
| `scannedQrNonce` | string | refused | `pickedUp`, `delivered` | The scanned QR value. Never stored. |
| `scannedQrCode` | string | refused | `pickedUp`, `delivered` | Typed fallback: 9 digits with a Damm check digit. Never stored. |
| `gpsStatus` | string | refused | optional | `fix`, `approximate`, `services_off`, `denied`, `denied_forever`, `timeout`. Stored as evidence, never returned. |
| `qrNonce` | string | ignored | farmer only, no status | The farmer's pickup code, stored in the separate QR secrets table. |
| `dropoffQrNonce` | string | refused | trucker only, no status | Starts with `d.`, 3 to 100 characters. |
| `dropoffQrRenew` | boolean | refused | with `dropoffQrNonce` | `true` replaces a different stored drop-off code. |
| `pickupPhotoRef`, `dropoffPhotoRef` | string | checked then dropped | checked then dropped | Photos attach only through `delivery_photo`. A malformed ref gives `DELIVERY_INVALID_FIELD`. |
| `version` | integer | ignored | required | Missing reads as 0 and conflicts. |

Server-stamped on create: `cropType`, `quantity` (kg, from the order), `pickupPlace`, `pickupPlannedAt` (trip departure), `participantId`. On update: `pickedUpAt`, `pickupCapturedAt`, `confirmedAt`, handoff evidence, and `gpsAnomalyFlag` on a flagged confirm. `serverData` never contains the three phones, `qrNonce`, the kept photo copies or the handoff evidence fields.

### Status transitions

| From | To | Who | Conditions |
|---|---|---|---|
| `pending` | `pickedUp` | trucker | QR proof of the farmer's code; `gpsPickup`, when sent, within 5 km of the listing point. |
| `pending` | `delivered` | buyer, self-pickup only | Farmer's QR proof; `gpsDropoff` required, within 5 km of the listing point. |
| `pending` | `cancelled` | any party | Update `status: cancelled` or `delete`. |
| `pickedUp` | `inTransit` | trucker | Also set by the server from a location check-in 2 km or more from the pickup point. |
| `pickedUp`, `inTransit` | `delivered` | buyer | QR proof (the trucker's drop-off code, else the farmer's code); `gpsDropoff`, when sent, within 5 km of the trip destination or the order's drop-off point. |
| `delivered` | `disputed` | any party | Within 48 hours of `confirmedAt`. |

There is no `confirmed` status: the buyer confirms by sending `delivered`, which stamps `confirmedAt`. `disputed` and `cancelled` are terminal. A repeat `inTransit` from the trucker or a repeat `disputed` answers `conflict` ("The delivery is already in transit." / "The delivery is already disputed."). An edge outside the table gives `DELIVERY_INVALID_TRANSITION: Cannot transition from '...' to '...'.`, or a `conflict` when the client version is behind.

The order follows its delivery: `pickedUp` moves the order to `pickup_confirmed`, `inTransit` to `in_transit`, `delivered` to `delivered` (forward only; a self-pickup confirm jumps from `accepted` to `delivered`).

### Create

Checks, in order:

1. No `data`; `deliveryId` echo.
2. Self-pickup: `buyerId` must be the caller (`DELIVERY_UNAUTHORIZED: buyerId must match authenticated user for self-pickup.`) and no trucker (`DELIVERY_VALIDATION: A self-pickup delivery must not have a trucker.`). Trucker delivery: `truckerId` must be the caller (`DELIVERY_UNAUTHORIZED: truckerId must match authenticated user.`).
3. Listing: `DELIVERY_VALIDATION: Referenced listing not found.` / `... has been deleted.`; `DELIVERY_PARTICIPANT_MISMATCH: farmerId does not match listing owner.`.
4. Buyer user: `DELIVERY_VALIDATION: buyerId does not reference a valid user.`; `DELIVERY_PARTICIPANT_MISMATCH: buyerId must reference a buyer.`.
5. Self-pickup order checks: buyer and farmer differ; `orderId` present; order found (read strongly consistent), same buyer, listing and farmer; the order has no transport (`DELIVERY_VALIDATION: Self-pickup is not allowed for an order that already has transport or a trucker.`).
6. Order (read strongly consistent, like the self-pickup order of step 5): present (`DELIVERY_ORDER_REQUIRED`), found, and `accepted`, `pickup_confirmed` or `in_transit` (`DELIVERY_VALIDATION: Order is {status}; no delivery can be created until the farmer has accepted it ...`).
7. Trucker delivery: order's buyer, farmer, trucker, trip and listing must match (`DELIVERY_PARTICIPANT_MISMATCH: ...`); the trip must exist and belong to the caller.
8. Party names and phones stamped from profiles: `DELIVERY_PROFILE_UNAVAILABLE: The {party} profile could not be read. Please try again later.` or `DELIVERY_PROFILE_INCOMPLETE: The {party} has no name on their profile. ...`.
9. Unknown fields; field rules (`DELIVERY_VALIDATION: ...`); photo refs (`DELIVERY_INVALID_FIELD: ...`). `gpsPickup`, `gpsDropoff` and `disputeReason` are dropped (signal `HANDOFF_FIELD_DROPPED`).
10. Write the delivery and claim the order's delivery slot in one transaction: `DELIVERY_VALIDATION: The order already has an active delivery.`, `Referenced order not found.`, `The order no longer takes a delivery (it must be accepted, pickup_confirmed or in_transit).`. A slot held by a missing or cancelled delivery (not cancelled by an admin) is reclaimed. An existing delivery id: `conflict` "Delivery already exists on server." (row only for a party; otherwise `IDOR_CREATE_CONFLICT`).

Success: `serverVersion` 1 and the row. Side effects: audit `delivery_created`; the order's escrow `escrow-order-{orderId}` is linked to the delivery; the deliveries stream sends `delivery_scheduled` to buyer and farmer (trucker delivery) or `buyer_collecting` to the farmer (self-pickup).

### Update

Prelude, in order: data present; `deliveryId` echo; delivery found (`error` "Delivery not found."); `status: cancelled` goes to the cancel path; the caller must be a party (`DELIVERY_UNAUTHORIZED: Only the trucker can mark as {status}.`, `Only the buyer can confirm delivery.`, `Only participants can dispute a delivery.`, or `You can only update your own deliveries.`); with pickup judgement on, a late pickup scan on a judged order gives `ORDER_DEADLINE_PASSED: The pickup of this order was already judged, so the scan was not applied. ...`; a deleted or cancelled delivery gives `conflict` `DELIVERY_ALREADY_CANCELLED: The delivery is already cancelled.` when the client is behind, else `DELIVERY_ALREADY_CANCELLED: Cannot update a cancelled delivery.`.

QR gate for `pickedUp` and `delivered`:

| Situation | Answer |
|---|---|
| A code is on the server and the op carries neither `scannedQrNonce` nor `scannedQrCode` | `DELIVERY_NONCE_MISSING: QR nonce verification required for this transition.` |
| Scanned value differs | `DELIVERY_NONCE_MISMATCH: Scanned QR nonce does not match generator's nonce.` |
| Code issued more than 14 days ago | `DELIVERY_NONCE_EXPIRED: QR code has expired. ...` |
| This step already used the code in another operation | `DELIVERY_NONCE_REPLAY: This QR code was already used for this step.` |
| The farmer's (or trucker's drop-off) code has not reached the server yet | `deferred` `DELIVERY_NONCE_PENDING: Waiting for the ... QR code to sync. Will retry automatically.` For 14 days, then `DELIVERY_NONCE_MISSING: ...` |
| Trucker drop-off with no code at all and no money behind the delivery | Passes without QR |
| Trucker drop-off, no code, paid order | Waits as above, then `DELIVERY_NONCE_MISSING: QR verification could not be completed for this payment. Contact support.` |
| A newer drop-off code scanned within 6 hours of the stored one | `deferred` (waits for the renewed code) |

Typed code (`scannedQrCode`): wrong shape `DELIVERY_VALIDATION: scannedQrCode must be 9 digits with a valid check digit.`; no secret on the server `DELIVERY_CODE_LOCKED: Typed codes cannot be checked for this delivery. Scan the QR code.`; wrong code `DELIVERY_CODE_MISMATCH: The typed code does not match this delivery.`; 5 wrong codes per step lock it (`DELIVERY_CODE_LOCKED: Too many wrong codes ...` or `DELIVERY_CODE_LOCKED_DROPOFF: ...`); a paid delivery confirmed by typed code needs GPS (`DELIVERY_CODE_GPS_REQUIRED: Location is required to confirm a paid delivery with a typed code.`). QR failures write `QR_HANDOFF_FAILURE`.

After the gate, in order: unknown fields; immutable fields (`DELIVERY_VALIDATION: {field} is immutable and cannot be changed on update.`, signal `IMMUTABLE_FIELD_CHANGE`); `disputeReason` length (`DELIVERY_INVALID_FIELD`); handoff fields sent with the wrong status are dropped (`HANDOFF_FIELD_DROPPED`); GPS distance:

| Code | Meaning |
|---|---|
| `DELIVERY_GPS_PROXIMITY: pickup_far: ...` | Pickup point more than 5 km from the listing. |
| `DELIVERY_GPS_PROXIMITY: self_pickup_no_fix: ...` | Self-pickup confirm without `gpsDropoff`. |
| `DELIVERY_GPS_PROXIMITY: self_pickup_no_farm_point: ...` | The listing has no point, so self-pickup cannot be checked. |
| `DELIVERY_GPS_PROXIMITY: self_pickup_far: ...` | More than 5 km from the farm. |
| `DELIVERY_GPS_PROXIMITY: dropoff_far: ...` | More than 5 km from the nearest of the trip destination and the order's drop-off point. |
| `DELIVERY_VALIDATION: ... must be inside Ethiopia (latitude 3 to 15, longitude 33 to 48).` | Handoff point outside Ethiopia. |

On `delivered`, a pickup and drop-off point less than 1 km apart on a route between different woredas (or identical coordinates) sets `gpsAnomalyFlag` and writes `GPS_ANOMALY` on the buyer.

Dispute (`disputed`): `DELIVERY_DISPUTE_EXPIRED: Dispute window (48 hours) has expired.`; `DELIVERY_VALIDATION: confirmedAt is missing for delivered delivery.`; step-up on the order total, 10,000 ETB or more needs a sign-in within 300 seconds (`AUTH_040`). Before the write the order's escrow is frozen (`escrowed` to `disputed`). Refusals: `DELIVERY_DISPUTE_REFUSED: {reason} Contact support.` (no payment on record, admin payout in progress, settlement in progress, payment of another delivery, refund scheduled, under review, already decided, not held) or the retryable `DELIVERY_DISPUTE_RETRY: The dispute could not be recorded right now. It will be sent again.`.

A trucker or farmer update without a status: the farmer's `qrNonce` goes to the QR secrets table (only while `pending`); the trucker's `dropoffQrNonce` is stored after pickup (`deferred` `DELIVERY_NONCE_PENDING: Waiting for the pickup to sync. ...` while `pending`; message `DROPOFF_CODE_SUPERSEDED: ...` or `DROPOFF_CODE_NOT_STORED: ...` when not kept). Anything else writes nothing and answers `success` at the stored version (or `conflict`).

Write: conditional on the client version, version plus 1. Mismatch: `conflict` "Version conflict: server has version X, client expected Y." with the row.

After a successful write:

| Status | Side effects |
|---|---|
| `pickedUp` | Order to `pickup_confirmed`; audit `picked_up` (metadata `handoff=qr` or `code`); `PICKUP_NO_FIX` when the trucker sent no GPS; with drop-off judgement on, the order gets its drop-off deadline. |
| `inTransit` | Order to `in_transit`; audit `delivery_updated`. |
| `delivered` | Order to `delivered`; audit `delivered`; the escrow gets `deliveryConfirmedAt`, `disputeWindowEndsAt` (plus 48 hours) and `releaseNotBefore`; `IMPOSSIBLE_DELIVERY_TIME` check on the trucker (5 km or more covered faster than 120 km/h); trip auto-complete (commitments on). |
| `disputed` | Order and delivery mirrored to `disputed`; audit `dispute`; `DISPUTE_RATE` check on the buyer (30% of at least 5 held escrows in 90 days); the escrow stream notifies the parties. |

### Cancel and delete

Both use one path. Checks: caller is a party (`DELIVERY_UNAUTHORIZED: Only participants can cancel a delivery.`); an update cancel may send only `status` and `version` (`DELIVERY_VALIDATION: A cancel may only send status and version, not: ...`); already cancelled: `conflict` `DELIVERY_ALREADY_CANCELLED: The delivery is already cancelled.`; status not `pending`: `DELIVERY_CANCEL_NOT_ALLOWED: A delivery can be cancelled only before pickup (status: ...). After pickup, open a dispute or contact support.`. Write conditional on version and `pending`. Side effects: audit `delivery_cancelled` (`via=update` or `delete`), the order's delivery slot released, trip auto-complete check. The order, escrow and stock are not changed.

Sources: server/src/Functions/SyncFunction.cs (ProcessDeliveryAsync, ValidateDeliveryFields, AllowedDeliveryFields, DeliveryTransitions, ImmutableDeliveryIdentityFields, StampDeliveryPartyContactAsync, CreateDeliveryWithSlotAsync, FindStaleDeliverySlotAsync, CheckTypedHandoffCodeAsync, AwaitHandoffNonce, StoreDropoffNonceAsync, FreezeBeforeDeliveryDisputeAsync, CheckDeliveryDisputeStepUpAsync, StampEscrowDeliveryConfirmedAsync, TryAdvanceOrderForDeliveryAsync, CancelDeliveryAsync, ScrubDeliveryForClient), server/src/Functions/SyncFunction.TripLifecycle.cs, server/src/Functions/SyncFunction.AbuseFlags.cs (TryRecordPickupWithoutFixAsync), server/src/Functions/SyncFunction.TruckerGpsEvidence.cs, server/src/Functions/SyncFunction.DeliveryPhoto.cs (DropDeliveryOpPhotoRefs), server/src/Helpers/HandoffEvidence.cs, server/src/Services/HandoffCode.cs, server/src/Services/NotificationRules.cs

## handoff_check_in

An arrival check-in written onto the order. Routed only when `COMMITMENTS_ENABLED` is on together with `PICKUP_CLASSIFICATION_ENABLED` (kinds `arrived_pickup`, `crops_ready`) or `DROPOFF_CLASSIFICATION_ENABLED` (kind `arrived_dropoff`). Both classification flags are false in dev, staging and prod, so today every environment answers `SYNC_VALIDATION: Unsupported entity type: 'handoff_check_in'.`. Action `create` only (`CHECKIN_VALIDATION: A check-in is sent with action create.`).

| Field | Type | Rule |
|---|---|---|
| `entityId` | operation | `{orderId}#{kind}` |
| `orderId` | string | Required, at most 128 characters. |
| `kind` | string | `arrived_pickup`, `crops_ready`, `arrived_dropoff`. |
| `capturedAt` | string | Optional ISO 8601; kept only when at most 5 minutes ahead and 30 days old. |
| `latitude`, `longitude` | number | Together. Latitude 3 to 15, longitude 32.5 to 48.5. Required for the two arrival kinds. |
| `accuracyM` | number | 0 to 5000. Over 1,000 the check-in is taken but kept unmeasured (`coarse`). |
| `mocked` | boolean | |
| `version` | | Allowed, unused. |

| Kind | Who | Window | Refusals |
|---|---|---|---|
| `arrived_pickup` | the order's trucker, or the buyer of a self-pickup order | Order `accepted` with pickup judgement `pending`, from 24 hours before the pickup day until `pickupDeadlineAt` | `CHECKIN_NOT_PARTY`, `CHECKIN_NOT_OPEN`, `CHECKIN_TOO_EARLY: Check-ins open at {time}, 24 hours before the pickup day.`, `CHECKIN_TOO_FAR: You are X km from the farm (at most 5 km).` |
| `crops_ready` | the order's farmer | same | as above (a far point is kept with `outOfRange`) |
| `arrived_dropoff` | the order's trucker (not self-pickup) | Order `pickup_confirmed` or `in_transit` with drop-off judgement `pending`, until `dropoffDeadlineAt`; delivery `pickedUp` or `inTransit` | `CHECKIN_NOT_PARTY`, `CHECKIN_NOT_OPEN`, `CHECKIN_PHOTO_REQUIRED: Take the arrival photo first, then check in at the drop-off.`, `CHECKIN_TOO_FAR: You are X km from the drop-off (at most 5 km).` |

The first check-in of a kind is kept; a repeat answers like the first. A check-in that arrives after the deadline is kept for review and answered `CHECKIN_TOO_LATE: ... It was kept for review.`. Read failures give retryable messages without a code. Success: `serverVersion` is the order's version (unchanged by this write), no `serverData`. Side effects: audit `handoff_check_in` on the order; `GPS_MOCKED` when mocked; the orders stream notifies (`trucker_arrived` or `buyer_arrived` to the farmer, `crops_ready` to the collector, `delivery_arrived` to the buyer); an on-time drop-off check-in moves the order's next deadline to the silent-buyer deadline (48 hours by default).

Sources: server/src/Functions/SyncFunction.HandoffCheckIn.cs (ProcessHandoffCheckInAsync, PickupJudgementOn), server/src/Functions/SyncFunction.DropoffCheckIn.cs (DropoffJudgementOn), server/src/Helpers/PickupJudgement.cs (EntityType, Parse, AllowedFields), server/src/Helpers/DropoffJudgement.cs, infra/lib/config/environments.ts

## delivery_photo

Attaches a handoff photo the app already uploaded with `POST /deliveries/{id}/photos`. Action `create` only.

| Field | Where | Rule |
|---|---|---|
| `entityId` | operation | `{deliveryId}#pickup`, `{deliveryId}#dropoff`, or `{deliveryId}#arrival` (arrival only with drop-off judgement on). |
| `photoRef` | data | The only allowed field. Must be the upload key for this delivery and type: `uploads/photos/{deliveryId}/{type}-{epochMs}.webp` or `.jpg`. |

Who: the trucker of the delivery for `pickup` and `arrival`, the buyer for `dropoff`.

Checks, in order:

1. Action not `create`: `DELIVERY_PHOTO_INVALID: A delivery photo is attached with action create.`. Bad `entityId`: `DELIVERY_PHOTO_INVALID: entityId must be {deliveryId}#pickup or {deliveryId}#dropoff.`. Unknown field or wrong key: `DELIVERY_PHOTO_INVALID: ...`.
2. Delivery unreadable: `deferred` `DELIVERY_PHOTO_PENDING: The delivery could not be read. Will retry automatically.`. Not found: `error` "Delivery not found.".
3. Wrong author: `DELIVERY_PHOTO_FORBIDDEN: Only the trucker takes the pickup photo.` / `... the arrival photo.` / `Only the buyer takes the drop-off photo.` (a non-party also writes `ROLE_FORBIDDEN`).
4. State: cancelled or deleted delivery: `DELIVERY_PHOTO_REFUSED: The delivery was cancelled.`. Handoff not on the row yet: `deferred` `DELIVERY_PHOTO_PENDING: The handoff has not reached the server yet. Will retry automatically.` (re-checked on a consistent read), or `DELIVERY_PHOTO_REFUSED: The delivery is disputed without this handoff.` when disputed. The same photo already attached: `success`. Another photo already attached: `DELIVERY_PHOTO_EXISTS: This handoff already has its photo.`. An arrival photo outside the road statuses: `DELIVERY_PHOTO_REFUSED: The arrival photo is taken while the goods are on the road.`.
5. Storage: no bucket or S3 unreachable: `deferred` `DELIVERY_PHOTO_PENDING: Photo storage is not reachable. ...`. Object missing: `DELIVERY_PHOTO_MISSING: The photo was not uploaded.`. Size 0 or above 204800 bytes (200 KB): `DELIVERY_PHOTO_TOO_LARGE: A delivery photo is at most 204800 bytes.`. Content type not matching the extension (`image/webp` or `image/jpeg`): `DELIVERY_PHOTO_INVALID: The photo's type does not match its key.`.
6. The object is copied to the evidence prefix (`evidence/photos/...`), then the delivery row gets `pickupPhotoRef`, `dropoffPhotoRef` or `arrivalPhotoRef` plus the kept key and version ids (server-only, never returned). The write is conditional (no photo yet, not cancelled, not deleted). A failed condition is re-answered from a fresh read, else `deferred`.

A drop-off photo whose confirm is not on the row, or an arrival photo after the road statuses, is accepted only as late evidence on a delivery that is `disputed` with no resolution yet: the row gets a late timestamp and a `delivery_photo` audit row (`late=true`).

Success: `serverVersion` is the delivery's version (the photo write does not change it). Side effect: conduct is re-evaluated for the delivery.

Sources: server/src/Functions/SyncFunction.DeliveryPhoto.cs (ProcessDeliveryPhotoAsync, CheckPhotoParty, PhotoStateAnswer), server/src/Helpers/DeliveryPhotoKeys.cs (MaxBytes, KeyRegex, ServerOnlyFields), server/src/Helpers/DeliveryPhotoEvidence.cs

## buyer_intent

A buyer's purchase intent ("I want 20 quintals of teff"). Needs `INTENTS_TABLE` (else `INTENT_UNAVAILABLE: Intent sync is not enabled on this environment.`).

| Field | Type | Rule |
|---|---|---|
| `buyerId` | string | Required on create; when present must equal the caller. |
| `cropType` | string | Required on create; same crop list as listings. |
| `quantityNeeded` | number | Positive. |
| `maxPricePerKg` | number | Zero or more. |
| `deliveryWoreda` | string | Stored as sent. |
| `deliveryLatitude`, `deliveryLongitude` | number | Stored as sent (no range check). |
| `neededByDate` | string | ISO 8601 if present. |
| `status` | string | `active`, `fulfilled` or `expired` (case-insensitive). Forced to `active` on create. |
| `intentId`, `createdAt`, `version` | | Stored as sent; `version` used on update. |

Rules: role must be buyer (`INTENT_UNAUTHORIZED: Only buyers can create purchase intents.`, all actions). Create and update need `data`, a matching `buyerId` (`INTENT_UNAUTHORIZED: buyerId must match authenticated user.`), no unknown fields and valid values (`INTENT_VALIDATION: ...`). Create: `success` version 1, or `conflict` "Intent already exists." when the repository refuses. Update: versioned; `success` with version client plus 1, or `conflict`. Delete: deletes the caller's intent and answers `success` "Intent deleted." without a version check.

Sources: server/src/Functions/SyncFunction.cs (ProcessBuyerIntentAsync, ValidateIntentFields, AllowedIntentFields, AllowedIntentStatuses)

## match_event

Append-only telemetry of the buyer's match screen. Needs `MATCH_EVENTS_TABLE` (else `MATCH_EVENT_UNAVAILABLE: ...`). Action `create` only (`MATCH_EVENT_VALIDATION: Match events are append-only (create only).`).

| Field | Type | Rule |
|---|---|---|
| `buyerId` | string | Required, must equal the caller. |
| `eventType` | string | `shown`, `opened` or `order_created`. |
| `intentId` | string | Required. |
| `listingId` | string | Required for `opened` and `order_created`. |
| `score` | number | 0 to 1. |
| `rank`, `matchCount` | integer | Zero or more. |
| `impressions` | string | Valid JSON text, at most 8192 characters. |
| `occurredAt` | string | ISO 8601. |
| `eventId`, `isSubstitute`, `policyTag` | | Stored as sent. |

Role must be buyer (`MATCH_EVENT_UNAUTHORIZED: Only buyers can log match events.`, no fraud signal). `buyerId` mismatch: `MATCH_EVENT_UNAUTHORIZED: buyerId must match authenticated user.`. Unknown fields or bad values: `MATCH_EVENT_VALIDATION: ...`. Success: `serverVersion` 1, no row returned. `version` is not an allowed field here.

Sources: server/src/Functions/SyncFunction.cs (ProcessMatchEventAsync, ValidateMatchEventFields, AllowedMatchEventFields, MaxImpressionsLength)

## rating

A buyer rates the farmer or the trucker of one of their delivered orders. Needs `RATINGS_TABLE` (else `RATING_UNAVAILABLE: ...`). Action `create` only (`RATING_VALIDATION: Unsupported action '...'. Ratings are immutable.`).

| Field | Type | Rule |
|---|---|---|
| `raterId` | string | Required, must equal the caller. |
| `orderId` | string | Required. |
| `rateeId` | string | Required. The order's farmer, or its trucker. |
| `rateeRole` | string | `farmer` or `trucker`. |
| `stars` | integer | 1 to 5. |
| `comment` | string | At most 500 characters. |
| `ratingId`, `createdAt` | | Stored as sent. |

`entityId` must be `{orderId}:{rateeId}`, so one rating per order and ratee.

Checks: role buyer (`RATING_UNAUTHORIZED: Only buyers can rate counterparties.`); `raterId` (`RATING_UNAUTHORIZED: raterId must match authenticated user.`); unknown fields and values (`RATING_VALIDATION: ...`); order exists (`RATING_VALIDATION: Order not found.`); caller is the order's buyer (`RATING_FORBIDDEN: You can only rate your own orders.`); order status `delivered`, `disbursing` or `settled` (`RATING_FORBIDDEN: You can only rate a delivered order (delivered, disbursing or settled).`); a `delivered` order whose escrow is disputed (`RATING_FORBIDDEN: This order is in dispute and cannot be rated.`, or the retryable "The order's payment could not be read. Please try again later."); ratee matches the order (`RATING_VALIDATION: ratee must be the order's farmer or trucker.`); `entityId` shape; ratee account deleted (`SYNC_VALIDATION: The rated user has deleted their account.`).

Success: `serverVersion` 1 and the row. A second rating for the same order and ratee: `conflict` "Rating already exists.". Side effects: the ratee's rating sum and count are updated in the same transaction, unless the rater and ratee look like linked accounts (self-trade identity match or a shared device), in which case the rating is stored outside the aggregate. Then the ratee's aggregate is healed, the reputation copy is refreshed (when reputation penalties are on) and conduct is re-evaluated.

Sources: server/src/Functions/SyncFunction.cs (ProcessRatingAsync, ValidateRatingFields, RefuseRatingOfDisputedEscrowAsync), server/src/Functions/SyncFunction.AbuseFlags.cs (RatingLinkedAccountsReasonAsync), server/src/Functions/SyncFunction.RatingHeal.cs, server/src/Functions/SyncFunction.Reputation.cs (RefreshRateeReputationAsync)

## message

An in-app chat message. Needs `MESSAGES_TABLE` (else `MESSAGE_UNAVAILABLE: ...`). Action `create` only (`MESSAGE_VALIDATION: Unsupported action '...'. Messages are immutable.`). Any role.

| Field | Type | Rule |
|---|---|---|
| `messageId` | string | Required, must equal `entityId`. |
| `conversationId` | string | Required, must equal `{contextType}:{contextId}:{idA}:{idB}` with the two user ids sorted (ordinal). |
| `contextType` | string | `crop`, `order`, `trip` or `delivery`. |
| `contextId` | string | Required. |
| `senderId` | string | Required, must equal the caller. |
| `recipientId` | string | Required, must differ from the sender. |
| `body` | string | Required, at most 1000 characters. |
| `createdAt` | string | ISO 8601 if present. |

`senderName`, `senderPhone`, `recipientName`, `recipientPhone` are removed if sent; the server stamps both names from the users table and never stores phones.

Checks: unknown fields and values (`MESSAGE_VALIDATION: ...`); `senderId` (`MESSAGE_UNAUTHORIZED: senderId must match authenticated user.`); context:

| Context | Rule |
|---|---|
| `crop`, `trip` | Always refused with the contact-locked message (no new messages on listing threads). |
| `order` | Order must exist (`MESSAGE_VALIDATION: Order not found.`). Sender and recipient must both be the order's buyer, farmer or trucker (`MESSAGE_FORBIDDEN: You are not a participant in this conversation.`). Contact must be open for both. |
| `delivery` | Delivery must exist; both must be its parties; contact must be open on the delivery's order. |

A refused context whose message id already exists from this sender answers `duplicate`. Sender or recipient missing: `MESSAGE_VALIDATION: sender or recipient user not found.`. Recipient deleted: `SYNC_VALIDATION: The recipient has deleted their account.`. A message id that exists already: `duplicate`.

Success: `serverVersion` 1 and the row. Side effect: a phone number in the body before the order is delivered writes one `CHAT_CONTACT_BEFORE_DELIVERY` signal per sender and order.

Sources: server/src/Functions/SyncFunction.cs (ProcessMessageAsync, VerifyMessageContextAsync, ValidateMessageFields, AllowedMessageFields), server/src/Helpers/ContactReveal.cs, server/src/Functions/SyncFunction.AbuseFlags.cs (TryRecordChatContactAsync)

## user

The caller edits their own profile. Action `update` only (`USER_PROFILE_VALIDATION: Only profile updates are supported for the user entity.`). `entityId` must be the caller's id (`USER_PROFILE_UNAUTHORIZED: A user can only update their own profile.`).

| Field | Type | Rule |
|---|---|---|
| `preferredLanguage` | string | `en`, `am` or `om`. Stored lowercase. |
| `displayName` | string | Trimmed, 1 to 100 characters, not the reserved deleted-user name. |
| `woreda` | string | Trimmed, 1 to 100 characters. |
| `companyName` | string | Only for a buyer whose buyer type is `company`. Trimmed, 1 to 100 characters. |

At least one of the four must be sent (`USER_PROFILE_VALIDATION: Send preferredLanguage, displayName, woreda or companyName.`). A non-string text value: `USER_PROFILE_VALIDATION: {field} must be a string.`. Profile missing: `USER_PROFILE_NOT_FOUND: No profile exists for the authenticated user.`. A phone number in a changed text field: `AUTH_027: Remove the phone number from {fields}. Contact opens after payment is held in escrow.`. Nothing changed: `success` with the stored version. Save refused (version moved): `USER_PROFILE_CONFLICT: ...` as an `error`.

Success: `serverVersion` is the new profile version. A text change writes a profile-edit audit entry with the old and new values in the same write.

Sources: server/src/Functions/SyncFunction.cs (ProcessUserAsync), server/src/Helpers/UserProfileEdit.cs, server/src/Helpers/ProfileEditAudit.cs, server/src/Functions/SyncFunction.UserProfile.cs

## location_ping

The trucker's live-trip check-in. Action `create` only. Needs `TRIP_LOCATIONS_TABLE` (else `error` "Location sharing is not enabled on this server yet.").

| Field | Type | Rule |
|---|---|---|
| `tripId` | string | Required, at most 128 characters. |
| `kind` | string | `fix`, `paused`, `resumed` or `declined`. |
| `capturedAt` | string | Required ISO 8601 date and time (cut to milliseconds). `entityId` must be `{tripId}#{capturedAt in epoch ms}`. |
| `source` | string | Required for `fix`: `hourly`, `scan`, `near_stop`, `manual`, `arrived` or `start`. |
| `latitude` | number | Required for `fix`, 3 to 15. Stored rounded to 4 decimals. |
| `longitude` | number | Required for `fix`, 32.5 to 48.5. Stored rounded to 4 decimals. |
| `accuracyM` | number | Required for `fix`, 0 to 5000. |
| `mocked` | boolean | Optional, `fix` only. |
| `pausedUntil` | string | Required for `paused`: after `capturedAt` and at most 18 hours later. |
| `version` | | Ignored. |

Checks: field rules (`LOCATION_VALIDATION: ...`); `capturedAt` more than 2 minutes ahead or more than 7 days old (`LOCATION_STALE: ...`); caller is the trip's trucker (`LOCATION_NOT_TRUCKER: Only the trip's trucker can share its location.`); coverage from the trip's deliveries:

| Coverage | Answer |
|---|---|
| A delivery is `pickedUp` or `inTransit`, or one ended after `capturedAt` | Stored. |
| Nothing on the road yet (or an earlier op in the batch wrote a delivery) | `deferred` `LOCATION_NOT_ACTIVE: No delivery on this trip is on the road yet.` |
| Every delivery that was picked up ended before `capturedAt`, none pending | `LOCATION_SHARING_ENDED: Every delivery on this trip ended before this check-in. Location sharing has stopped.` |

At most 20 `fix` pings per trip per clock hour (`LOCATION_RATE_LIMITED: ...`). The same ping again answers `success` "Location already stored.". Rows expire 60 days after `capturedAt`.

Success: `serverVersion` 1. Side effects, from fixes with `accuracyM` of 1000 or less captured after the delivery's pickup:

| Effect | Rule |
|---|---|
| Delivery `pickedUp` to `inTransit` | The fix is 2 km or more from `gpsPickup` (else the listing point). Audit `delivery_updated` (system, `source=check_in`), and the order moves to `in_transit`. |
| Truck nearby | Within 5 km of the planned drop-off on a `pickedUp` or `inTransit` delivery: `nearbyNotifiedAt`, `nearbyDistanceKm`, `nearbyMinutes` are stamped once and the buyer gets `truck_nearby`. |
| Fraud signals | `GPS_MOCKED` when the phone reports a mocked location; `GPS_JUMP` for more than 130 km/h and more than 1 km between neighbouring fixes. |

Sources: server/src/Functions/SyncFunction.LocationPing.cs (ProcessLocationPingAsync), server/src/Helpers/LocationPingRules.cs, server/src/Functions/SyncFunction.CheckInEffects.cs, server/src/Helpers/CheckInEffects.cs

## listing_report

A buyer reports a crop or trip listing to the admin queue. Action `create` only (`SYNC_VALIDATION: Unsupported action ... Listing reports are create only.`). Needs `LISTING_REPORTS_TABLE` (else `error` "Listing reports are not enabled on this server yet.").

| Field | Type | Rule |
|---|---|---|
| `listingType` | string | `crop` or `trip`. |
| `listingId` | string | Required, at most 128 characters, no `#`. |
| `reason` | string | `contact_info`, `misleading`, `scam`, `offensive` or `other`. |
| `version` | | Ignored. |

`entityId` must be `{listingType}#{listingId}`.

Checks: role buyer (`SYNC_VALIDATION: Only buyers can report a listing.`); field rules (`SYNC_VALIDATION: ...`); listing exists (`SYNC_VALIDATION: The reported listing does not exist.`); not the caller's own (`SYNC_VALIDATION: You cannot report your own listing.`); already reported by this buyer: `duplicate` "This listing is already reported."; more than 10 reports by this buyer in the UTC day: `SYNC_VALIDATION: report limit reached. A buyer can send at most 10 reports a day.`.

Success: `serverVersion` 1. The report is stored with status `open` and the owner's id, and expires after 180 days. Admins decide it (`dismissed` or `actioned`) in the admin console.

Sources: server/src/Functions/SyncFunction.ListingReport.cs (ProcessListingReportAsync), server/src/Helpers/ListingReportRules.cs
