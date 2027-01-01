# Listings and Matching

What this chapter covers: crop listings (farmers), trip listings (truckers) and purchase intents (buyers). It explains who can see what, every rule that refuses a listing, how listing photos are handled, how buyers get matched to crops and trips, how buyers report a listing, and how browsing and offline use work on the phone and the web.
Read it when a farmer, trucker or buyer asks why a listing was refused, why they cannot see something, or why a listing disappeared.

---

## 1. Who can see what (role visibility)

The server applies one hard rule on every read:

| Role | Can create | Sees |
|------|-----------|------|
| Farmer | Crop listings | Own crop listings only. Never other farmers' crops. Never trips. |
| Trucker | Trip listings | Own trips only. Never other truckers' trips. Never crops. |
| Buyer | Purchase intents (buying requests) and listing reports. Not crops, not trips. | All crop listings and all trips from everyone. Own intents only. |
| Admin | Nothing through these endpoints | All crops and all trips (same reads as a buyer, without the reputation filter). |

The rule is enforced in the server, not only in the app. A farmer or trucker who edits the app's request still gets only their own rows.

### Enforcement per endpoint

| Endpoint | Farmer | Trucker | Buyer | Admin | Wrong role gets |
|----------|--------|---------|-------|-------|-----------------|
| `GET /crops` | Forced to own listings (`farmerId` replaced by the caller's id) | 403 `CROP_FORBIDDEN` | All listings | All listings | `CROP_FORBIDDEN` "Only buyers and administrators can browse crop listings." |
| `GET /crops?farmerId=` another farmer | 403 `CROP_FORBIDDEN` plus a `ROLE_FORBIDDEN` fraud signal | 403 | Allowed (that farmer's listings) | Allowed | "Farmers can only view their own crop listings." |
| `GET /crops/{id}` | Own listing only, else 403 `CROP_FORBIDDEN` | 403 `CROP_FORBIDDEN` | Any | Any | |
| `POST /crops/{id}/photos` | Own listing (or a listing not created yet); another farmer's listing is 403 `CROP_FORBIDDEN` plus a `ROLE_FORBIDDEN` fraud signal | 403 | 403 | 403 | `CROP_FORBIDDEN` "Only farmers can upload crop photos." (no signal) |
| `GET /trips` | 403 `TRIP_FORBIDDEN` | Forced to own trips (`truckerId` replaced) | All trips | All trips | `TRIP_FORBIDDEN` "Only buyers and administrators can browse trip listings." |
| `GET /trips?truckerId=` another trucker | 403 | 403 `TRIP_FORBIDDEN` plus a `ROLE_FORBIDDEN` fraud signal | Allowed | Allowed | "Truckers can only view their own trip listings." |
| `GET /trips/{id}` | 403 `TRIP_FORBIDDEN` | Own trip only, else 403 | Any | Any | |
| `GET /match` | 403 `MATCH_FORBIDDEN` plus a `ROLE_FORBIDDEN` signal | 403 plus signal | Allowed | Allowed | "Only buyers and administrators can match crop listings." |
| `GET /intents` | 403 `INTENT_FORBIDDEN` | 403 `INTENT_FORBIDDEN` | Own intents only (keyed by the caller's id) | 403 (role is not buyer) | "Only buyers have buying requests." (no signal) |
| `/sync` `crop_listing` create | Allowed | `CROP_UNAUTHORIZED` | `CROP_UNAUTHORIZED` | | "Only farmers can create crop listings." |
| `/sync` `trip` create | `TRIP_UNAUTHORIZED` | Allowed | `TRIP_UNAUTHORIZED` | | "Only truckers can create trip listings." |
| `/sync` `buyer_intent` | `INTENT_UNAUTHORIZED` | `INTENT_UNAUTHORIZED` | Allowed | | "Only buyers can create purchase intents." |
| `/sync` `listing_report` | `SYNC_VALIDATION` | `SYNC_VALIDATION` | Allowed | | "Only buyers can report a listing." |

Notes:

- A caller with no role claim (for example an app that sent the access token instead of the ID token) is refused the same way but no fraud signal is written. That is treated as a set-up problem, not a probe.
- Admin reads never write a fraud signal.
- A trucker calling `GET /crops` or a farmer calling `GET /trips` is refused but writes no signal. Only the reads listed above with a signal write one (the apps never send them for honest users).
- The listing owner's phone number (`farmerPhone`, `truckerPhone`) is returned only to the owner and to admins. Buyers browsing never get it. Contact opens only after the buyer's money is held in escrow.
- The `/sync` role refusals also write a `ROLE_FORBIDDEN` signal on the caller (when a role claim is present). A create naming another user's id in `farmerId` or `truckerId`, or an update or delete of another user's listing, always writes `ROLE_FORBIDDEN`.

Sources: server/src/Functions/CropFunction.cs (HandleGetCropsAsync, HandleGetCropByIdAsync, MapToCropDto), server/src/Functions/TripFunction.cs (HandleGetTripsAsync, HandleGetTripByIdAsync), server/src/Functions/MatchFunction.cs (HandleGetMatchesAsync), server/src/Functions/MatchFunction.Intents.cs (HandleListIntentsAsync), server/src/Helpers/ReadRefusalSignal.cs, server/src/Functions/SyncFunction.cs (ProcessCropListingAsync, ProcessTripAsync, ProcessBuyerIntentAsync, RoleGateSignal, RefuseWithSignalAsync), server/src/Functions/SyncFunction.ListingReport.cs

---

## 2. Before any listing change: the sync batch checks

Every create, update and delete of a listing, trip, intent or report goes through `POST /sync`. Before any single operation runs, the whole batch is checked:

| Check | Result when it fails |
|-------|---------------------|
| No authenticated user | 401 `UNAUTHORIZED`, nothing applied |
| More than 60 sync requests by this user in 60 seconds | 429 rate limited, retry after 60 seconds |
| Account being deleted or deleted | 410 `ACCOUNT_004`, nothing applied |
| Account suspended | 403 `AUTH_025` "Account suspended.", nothing applied, no idempotency key stored |
| More than 50 operations in one batch | 400 `SYNC_VALIDATION` "Maximum 50 operations per batch." |
| Same idempotency key already used with the same payload | Operation answered `duplicate`, nothing changes |
| Same idempotency key used with a different payload | `SYNC_VALIDATION`: send the change with a new key |

Each operation in the batch then gets its own answer: `success`, `conflict` (the server's copy is returned and the app takes it), `duplicate`, or `error` with a message that starts with a code such as `CROP_VALIDATION:`.

A suspended user therefore cannot create, edit or delete any listing. Their existing listings stay where they are (see section 4.8).

Sources: server/src/Functions/SyncFunction.cs (FunctionHandler, ProcessOperationAsync), server/src/RateLimiting/RateLimitService.cs (MaxSyncPerMinute = 60, SyncWindowSeconds = 60), server/src/Helpers/AccountDeletionGuard.cs (SuspendedCode)

---

## 3. Crop listings

### 3.1 What a crop listing holds

A farmer creates a crop listing to sell a lot of grain. Buyers see it and order from it.

| Field | Who sets it | Rule |
|-------|------------|------|
| `cropId` | App (a UUID made on the device) | The listing id |
| `farmerId` | App | Must equal the signed-in farmer. Immutable. |
| `farmerName` | Server, from the farmer's profile | Display name, else the legal name from Fayda. The app's value is never kept. Immutable. |
| `farmerPhone` | Server, from the farmer's profile | Shown only to the owner and admins. Immutable. |
| `cropType` | Farmer | One of: teff, wheat, barley, maize, chickpea, lentils, sorghum, coffee, sesame (case-insensitive) |
| `quantity` | Farmer, then the order flow | Free stock in quintals (1 quintal = 100 kg). 0.01 to 10000. Note: read endpoints return it under the name `quantityKg`, but the value is quintals. |
| `pricePerKg` | Farmer | ETB per kg, 0.01 to 1000 |
| `woreda` | Farmer | Required, 1 to 100 characters |
| `latitude`, `longitude` | App (GPS) | Optional. When present must be inside Ethiopia: latitude 3 to 15, longitude 33 to 48 |
| `locationName` | Farmer | Free text place name. No length rule on the server. |
| `description` | Farmer | At most 500 characters |
| `audioNoteRef` | App | Voice note reference. Not checked by the server. |
| `photoIds` | App | Required on create: 2 to 4 distinct photo UUIDs (section 4) |
| `status` | Server on create, then transitions | Always `available` on create, whatever the app sends |
| `createdAt`, `updatedAt` | Server | A client `createdAt` is ignored, but refused if it is not a date or more than 24 hours in the future |
| `version` | Server | Starts at 1, goes up by 1 on every change |
| `isFlagged`, `flagReason` | Server only | Set when the price anomaly check flags the listing |
| Owner reputation fields | Server only | `ownerTier`, `ownerEffectiveRating`, `ownerRatingCount`, `ownerReliabilityPct`, `ownerReputationAt` (section 3.8) |
| `deletedAt` | Server | Soft-delete stamp |
| `stockDecrementedFor`, `stockRefusedFor`, `stockRestoredFor` | Server only | Which orders took, were refused, or gave back stock |

Any other field in a create or update is refused: `CROP_VALIDATION: Unknown fields: ...`.

### 3.2 Statuses and transitions

Server statuses: `available`, `reserved`, `sold`, `deleted`.

| From | To | Who or what triggers it |
|------|----|-------------------------|
| (new) | `available` | Farmer's create (forced) |
| `available` | `reserved` | System, when funded orders take the last stock (quantity reaches 0). A farmer's update may also send it. |
| `reserved` | `available` | System, when a cancelled, rejected or refunded order gives stock back. A farmer's update may also send it. |
| `available` or `reserved` | `sold` | Only a farmer's `/sync` update with `status: sold`. No current app sends this. |
| `available` or `reserved` | `deleted` | Farmer's delete (or an update to `status: deleted`), only when no order depends on the listing (section 3.5) |
| `sold` | anything | Never. Sold is terminal. |
| `deleted` | anything | Never. Deleted is terminal. |

Any other move is refused: `CROP_INVALID_TRANSITION: Cannot transition from 'X' to 'Y'.` If the app was simply behind (its version is older than the stored one) it gets a `conflict` with the server's copy instead.

On the phone the same states have other names: `active` means server `available`, and `expired` is what the app shows after the farmer deleted the listing. The app also has a local `draft` state that the server never sees.

There is no automatic expiry of crop listings in the server code. A listing stays `available` until its stock runs out, the farmer deletes it, or the farmer changes its status. (Some specs and comments say listings expire after 30 days. No code does that.)

### 3.3 Creating a listing, step by step

The full list of refusals is in section 7 (listing guards). In short:

1. The farmer fills the form on the phone or the web and adds 2 to 4 photos.
2. Phone: the listing is saved on the device and queued. Just before the create is sent, the photos are uploaded (section 4). Web: photos upload first; if any upload fails, the save fails.
3. The server checks the batch (section 2), then the role, the owner id, the reputation restriction, the profile name, the fields, phone numbers in text, the account risk hold, and the fraud rules (velocity, duplicate, price anomaly).
4. The server forces `status: available`, stamps the farmer's name and phone from the profile and (when the reputation flag is on) the owner reputation fields, and writes the row with version 1.
5. If a listing with the same id already exists, the answer is `conflict`. The server's copy is returned only to its owner. A create that names another farmer's listing id writes an `IDOR_CREATE_CONFLICT` fraud signal.
6. A new `available` listing triggers the match alert stream (section 9.4).

### 3.4 Editing a listing

The farmer may update their own listing. The server rules:

| Situation | Answer |
|-----------|--------|
| Listing does not exist | `error` "Crop listing not found." |
| Not the owner | `CROP_UNAUTHORIZED: You can only update your own crop listings.` plus `ROLE_FORBIDDEN` signal |
| Listing is deleted | `conflict` with the stored row, message `CROP_ALREADY_DELETED: The listing is already deleted.` Nothing written. |
| Listing is sold | `conflict` with the stored row, message `CROP_SOLD: The listing is sold.` Nothing written. |
| Unknown field | `CROP_VALIDATION: Unknown fields: ...` |
| Changes `farmerId`, `farmerName` or `farmerPhone` | `CROP_VALIDATION: <field> is immutable and cannot be changed on update.` plus an `IMMUTABLE_FIELD_CHANGE` signal. Sending the same value back is allowed. |
| A field breaks the limits in 3.1 | `CROP_VALIDATION: ...` |
| Changed text contains a phone number | `CROP_CONTACT_IN_TEXT` (section 7.3). Unchanged text is not re-checked. |
| Status move not allowed | `CROP_INVALID_TRANSITION` |
| Update to `deleted` while orders depend on it | `CROP_HAS_ACTIVE_ORDERS` (section 3.5) |
| App's version is not the stored version | `conflict` with the server's copy |

The apps only offer editing of an `active` listing, and only the quantity, the price and the description. The server itself would accept other allowed fields (for example a new crop type or woreda). The update path does not run the fraud listing checks, the reputation restriction or the risk hold; those apply to creates only.

On the phone an edit is refused locally while an earlier change of the same listing is still waiting in the sync queue, or when the phone's copy changed since the form was opened (for example an order took stock meanwhile). The farmer is asked to try again after the queue has synced.

### 3.5 Deleting a listing, and what happens when orders exist

A delete is a soft delete: the row stays, with `status: deleted` and a `deletedAt` stamp. A deleted listing is never listed for anyone, and `GET /crops/{id}` answers 404 `CROP_NOT_FOUND` for it, the owner and admins included.

A delete (or an update to `status: deleted`) is refused while any order on the listing is in one of these statuses:

| Order status | Why it blocks |
|--------------|---------------|
| `payment_submitted` | The buyer's money is on its way |
| `funded` | The money is held |
| `awaiting_transport` | Paid, waiting for the buyer's transport choice |
| `accepted` | The farmer agreed, goods have not left the farm |

Refusal: `CROP_HAS_ACTIVE_ORDERS: This listing has N order(s) in progress. It cannot be deleted until they are completed or cancelled.` Nothing is written. Orders in any other status (unpaid, failed, cancelled, rejected, or past pickup) do not block. This guard runs whether or not `COMMITMENTS_ENABLED` is on.

If the orders cannot be read, the answer is "The listing's orders could not be checked. Please try again later." (no code, so the app retries).

A delete of a listing that is already deleted answers `success` and writes nothing.

An old app that does not send the `X-App-Build` header gets the same sentence under `SYNC_VALIDATION` instead of `CROP_HAS_ACTIVE_ORDERS`.

### 3.6 Stock: how quantity goes down and back up

The listing's `quantity` is the free stock in quintals. Orders are placed in kilograms (100 kg = 1 quintal).

1. Placing an order does not take stock. The order create and the payment step only check that the listing still holds enough.
2. When the order is funded (the buyer's payment is confirmed), the server takes the order's quintals off the listing in one conditional write: it only succeeds if `quantity` is at least the amount needed. Exact decimals are used, never rounded to whole kilograms.
3. If two orders race for the last stock, the loser takes nothing, is recorded in `stockRefusedFor`, and the order is ended with a full refund (see [chapter 04 Orders](./04-orders.md)).
4. When stock reaches 0 the listing moves to `reserved` and leaves the buyer browse.
5. When a funded order is rejected, cancelled or refunded, its quintals are given back once (tracked per order in `stockRestoredFor`). A `reserved` listing comes back as `available`. A `sold` or `deleted` listing keeps its status. An order whose funding was refused gives nothing back.

Worked example:

| Step | Listing quantity (quintals) | Status |
|------|-----------------------------|--------|
| Farmer lists 10 quintals of teff | 10 | available |
| Order A, 350 kg, funded | 6.5 | available |
| Order B, 650 kg, funded | 0 | reserved (gone from browse) |
| Order C, 100 kg, funded just after B | 0, C takes nothing | reserved; C refunded in full |
| Order A rejected by the farmer | 3.5 | available again |

Sources: server/src/Data/CropRepository.cs (TryDecrementStockAsync, RestoreStockAsync, TryRestoreStockAsync, StockDecrementedForAttribute, StockRefusedForAttribute), server/src/Services/OrderFundingService.cs

### 3.7 Who sees which listings in the browse

| Reader | Statuses returned by default | Notes |
|--------|------------------------------|-------|
| Farmer (own list) | Every status except deleted, unless `status` is given | The home screen counts reserved listings |
| Buyer | `available` only, unless `status` is given | Listings of restricted farmers are hidden when `reputationPenalties` is on |
| Admin | `available` only, unless `status` is given | Nothing hidden by reputation |

### 3.8 Owner fields copied onto listings (reputation)

When a listing or trip is created and the `reputationPenalties` flag is on, the server copies the owner's reputation at that moment onto the row: `ownerTier`, `ownerRatingCount`, `ownerReputationAt`, and when known `ownerEffectiveRating` and `ownerReliabilityPct`. Apps can never set these fields; they are stripped from every request.

How they reach readers:

| Flag | Effect |
|------|--------|
| `reputationPublicTags` off | The owner fields are never returned to anyone. Matching uses a neutral reliability of 0.7. |
| `reputationPublicTags` on | The fields are returned. The stored tier is shown as `good`, or `low` for an owner whose stored tier is `low` or `restricted`. |
| `reputationPenalties` on | A buyer's browse (`GET /crops`, `GET /trips`) and the `GET /match` candidates leave out rows whose stored tier is `restricted`. Never applied to the owner's own list, to a read by id, or to admins. |
| `reputationPenalties` on | A restricted farmer or trucker cannot create a new listing or trip: `REPUTATION_RESTRICTED: until=...: Your account can't take new orders until <date>. Your current orders continue.` (or `until=review` while under review). |

Both flags are off in dev, staging and prod today, so none of this is active: no owner fields are stamped or shown, nothing is hidden, and no restriction gate runs.

Only a restricted tier hides a listing. A suspended owner's listings are not filtered out by the browse; a suspended user simply cannot sync any change (section 2).

Sources: server/src/Helpers/OwnerReputationView.cs, server/src/Functions/SyncFunction.Reputation.cs (RefuseIfRestricted, StampOwnerReputation), server/src/Helpers/ReputationGate.cs (CheckOwn), server/src/Models/ReputationDtos.cs (Public), infra/lib/config/environments.ts

### 3.9 Crop listing error codes

| Code | Where | Meaning |
|------|-------|---------|
| `CROP_FORBIDDEN` (403) | REST | Wrong role, or another farmer's listing |
| `CROP_NOT_FOUND` (404) | REST | No such listing, or it is deleted |
| `CROP_VALIDATION` (400) | REST | Bad query parameter, bad token, bad photo request |
| `CROP_SERVER_ERROR` (500) | REST | Server failure, or photo storage not configured |
| `CROP_UNAUTHORIZED` | /sync | Not a farmer, not the owner, or `farmerId` is not the caller |
| `CROP_VALIDATION` | /sync | Unknown field, a field out of range, immutable field changed, bad `photoIds` |
| `CROP_PROFILE_UNAVAILABLE` | /sync create | The farmer's profile could not be read. Retryable. |
| `CROP_PROFILE_INCOMPLETE` | /sync create | The profile has no name: "Add your name to your profile before creating a listing." |
| `CROP_CONTACT_IN_TEXT` | /sync | A phone number in the description, place name or woreda |
| `CROP_INVALID_TRANSITION` | /sync update | Status move not allowed |
| `CROP_HAS_ACTIVE_ORDERS` | /sync delete | Orders depend on the listing |
| `CROP_ALREADY_DELETED` | /sync update (conflict) | Listing already deleted |
| `CROP_SOLD` | /sync update (conflict) | Listing is sold |
| `REPUTATION_RESTRICTED` | /sync create | Farmer is restricted (flag off everywhere today) |
| `FRAUD_ACCOUNT_HELD` | /sync create | Account under review (risk tier CRITICAL) |
| `FRAUD_VELOCITY_EXCEEDED` | /sync create | More than 5 listings in one clock hour |
| `FRAUD_DUPLICATE_LISTING` | /sync create | Duplicate listing or duplicate lot |

Sources: server/src/Functions/SyncFunction.cs (AllowedCropFields, ValidateCropFields, CropTransitions, AllowedCropTypes, ImmutableCropIdentityFields, ServerOnlyFields, ProcessCropListingAsync, StampOwnerContactAsync, MaxListingQuintals, CreatedAtFutureSkew), server/src/Functions/SyncFunction.ListingGuards.cs (CheckListingRemovalAllowedAsync, ListingHoldingOrderStatuses, DeletedListingConflict, SoldListingConflict, AlreadyDeletedSuccess), server/src/Data/CropRepository.cs (CreateAsync, UpdateAsync, DeleteAsync, IsDeleted, IsSold), server/src/Helpers/OldClientRefusal.cs, mobile/lib/features/crop_listing/data/repositories/crop_listing_repository.dart, mobile/lib/core/database/schemas/crop_listing.dart (ListingStatus)

---

## 4. Crop photos

Every new crop listing must carry 2 to 4 photos. Photos are uploaded straight to storage, then processed into small images the apps show.

### 4.1 Upload flow

1. The app makes a UUID for each photo and asks `POST /crops/{id}/photos` for upload URLs, listing each photo's id, content type and size.
2. The server checks: caller is a farmer; listing id is a UUID; 1 to 4 photos in the request; each `photoId` a distinct UUID; content type `image/jpeg`, `image/png` or `image/webp`; size between 1 byte and 10 MiB. If the listing already exists, it must be the caller's.
3. The server returns one presigned upload URL per photo, valid for 900 seconds (15 minutes). The content type and the exact size are part of the signature, so storage refuses an upload of another type or length.
4. The app uploads each original to the incoming bucket under `{farmerId}/{cropId}/{photoId}`. The farmer segment is always the caller's own id, so a farmer can never write into another farmer's photos.
5. The listing create (or an update) carries `photoIds`. The server checks only the shape (2 to 4 distinct UUIDs). It does not check that the files actually arrived.

The listing may not exist yet when photos are uploaded: photos go up before the create.

On the phone, the create waits in the queue until every photo still on the device is uploaded. If the phone is offline or an upload fails, the create stays queued for the next sync without using up a retry. If the photo files are gone, or the server refuses for good, the create is sent anyway and gets the server's own answer. On the web there is no queue: a failed photo upload fails the save.

The picker on the device shrinks each photo to at most 1600 px on the long edge at JPEG quality 85 before upload, and drops files that are not JPEG, PNG or WebP or are still over 10 MiB.

### 4.2 Processing (renditions)

An upload triggers the photo processor (S3 ObjectCreated event):

1. The key must be three UUID segments; anything else is deleted unread.
2. Objects over 10 MiB are deleted.
3. Only JPEG, PNG and WebP are decoded. Images over 40 megapixels are refused. Animated images keep their first frame.
4. The image is rotated per its EXIF orientation, then every metadata block (EXIF including GPS, ICC, XMP, IPTC) is removed, so the farm's GPS position in the photo never reaches a buyer.
5. Two WebP files are written to the photos bucket: `thumb.webp` (320 px box, quality 60) and `full.webp` (1024 px box, quality 75, re-encoded at quality 60 if over 150 KB). Images are never enlarged.
6. The original is deleted.

A refused or undecodable image is deleted and nothing is written; it is not retried, and the listing then shows a placeholder for that photo. A storage read or write failure is retried by the platform.

| Limit | Value | Where |
|-------|-------|-------|
| Photos per listing | 2 to 4 | `CropPhotoKeys.MinPerListing`, `MaxPerListing` |
| Upload URLs per request | 1 to 4 | `CropPhotoKeys.MaxPerListing` |
| Original size | 10 MiB | `CropPhotoKeys.MaxOriginalBytes` |
| Upload URL lifetime | 900 s | `CropFunction.UploadUrlExpirySeconds` |
| Largest decoded image | 40 megapixels | `CropPhotoRenditions.MaxPixels` |
| Thumb | 320 px, WebP q60 | `CropPhotoRenditions` |
| Full | 1024 px, WebP q75 (q60 if over 150 KB) | `CropPhotoRenditions` |
| Incoming originals kept | 1 day at most (bucket expiry) | infra api-stack.ts |
| Renditions kept | 365 days (bucket expiry) | infra api-stack.ts |
| Processor | 1024 MB, 30 s timeout, at most 5 running at once | infra api-stack.ts |

### 4.3 Reading photos

- `GET /crops` (lists) returns only thumb URLs, valid 6 hours.
- `GET /crops/{id}` (detail) returns thumb and full URLs; the full URL is valid 1 hour.
- URLs are signed only after the role check passes. If photo storage is not configured or signing fails, the `photos` field is simply left out; a read never fails because of photos.
- The apps cache each image by photo id, so an expired URL still shows what was downloaded. A listing from before photos existed, a photo still processing, or one never downloaded while offline shows the crop's placeholder tile.

### 4.4 Moderation and data saver

- There is no automatic photo moderation beyond stripping metadata. A phone number written in a photo or spoken in a voice note cannot be screened by the server. Buyers can report such a listing with the reason `contact_info` (section 10).
- The app has a "Data Saver Mode" switch in Settings. In the current code the setting is stored but nothing reads it: it does not change how listing photos load.

Sources: server/src/Functions/CropFunction.cs (HandleRequestPhotoUploadsAsync, SignPhotos, ThumbUrlLifetime, FullUrlLifetime), server/src/Helpers/CropPhotoKeys.cs, server/src/Functions/CropPhotoProcessorFunction.cs, server/src/Services/CropPhotoRenditions.cs, infra/lib/stacks/api-stack.ts (CropPhotoIncomingBucket, CropPhotosBucket, CropPhotoProcessorFunction), mobile/lib/features/crop_listing/data/services/crop_photo_sync_preflight.dart, mobile/lib/features/crop_listing/data/services/crop_photo_picker.dart, mobile/lib/features/crop_listing/domain/crop_photos.dart (CropPhotoRules), mobile/lib/features/crop_listing/presentation/widgets/crop_photo_views.dart, mobile/lib/shared/providers/settings_provider.dart

---

## 5. Trip listings

### 5.1 What a trip holds

A trucker posts a trip to carry buyers' crops on a route on a given day.

| Field | Who sets it | Rule |
|-------|------------|------|
| `tripId` | App (UUID) | |
| `truckerId` | App | Must equal the signed-in trucker. Immutable. |
| `truckerName`, `truckerPhone` | Server, from the trucker's profile | Immutable. Phone shown only to the owner and admins. |
| `vehiclePlate`, `vehicleDescription` | Trucker | Optional. No length rule. Screened for phone numbers. |
| `fromWoreda`, `toWoreda` | Trucker | Required on create, 1 to 100 characters each, must be different |
| `departureDate` | Trucker | ISO 8601 date and time (see 5.2). Stored as UTC with milliseconds. |
| `capacity` | Trucker | Quintals, 0.1 to 1000 |
| `pricePerQuintal` | Trucker | ETB per quintal, 0.01 to 10000 |
| `destinationLatitude`, `destinationLongitude` | App | Optional, both or neither. Latitude 3 to 15, longitude 32.5 to 48.5 |
| `status` | Server on create | Always `open` on create. A create that sends another status is refused. |
| `matchedListings` | App | Legacy list, stored as text, `[]` by default |
| `bookedQuintals`, `remainingQuintals`, `bookedOrderIds`, `acceptedOrderIds` | Server only | Bookings (section 5.4) |
| `cancelReason`, `cancelledAt` | Server only | Set when the order cron closes a trip that left unbooked |
| `deletedAt` | Server | Set by a trip delete (a cancel) |
| Owner reputation fields | Server only | As for crops (section 3.8) |
| `createdAt`, `updatedAt`, `version` | Server | Version starts at 1 |

### 5.2 Departure date rules

| Rule | Value |
|------|-------|
| Shape | `YYYY-MM-DDTHH:MM`, optional seconds and fraction, optional `Z` or `+HH:MM` offset. No zone means UTC. A bare date or `10/15/2026` is refused. |
| On create | Must be in the future and at most 30 days ahead |
| On update | A changed date must again be in the future and within 30 days. Sending the stored date back unchanged is accepted even after departure, so a trip that already left can still be started and delivered. |
| A trip "has left" | When its Ethiopia calendar day is over (Ethiopia midnight is 21:00 UTC). Trucks run late, so a trip stays listed all of its departure day. |

### 5.3 Statuses and transitions

Trip statuses: `open`, `matched`, `inTransit`, `delivered`, `cancelled`.

| From | To | Who or what triggers it |
|------|----|-------------------------|
| (new) | `open` | Trucker's create (forced) |
| `open` | `matched` | System, when a funded order books the last room. With `COMMITMENTS_ENABLED` on, a trucker sending `matched` is refused ("'matched' is set by the server when the trip is fully booked."). With the flag off, the trucker may send it. |
| `matched` | `open` | System, when a booking is released and room comes back |
| `open` | `inTransit` | Trucker starts the trip. Only allowed from `open` when the trip has bookings and `COMMITMENTS_ENABLED` is on. |
| `matched` | `inTransit` | Trucker starts the trip |
| `inTransit` | `delivered` | Trucker marks it delivered, or the system once every delivery on it is done or cancelled and at least one is done, and no order on it still waits for the truck (only with `COMMITMENTS_ENABLED`) |
| `open` or `matched` | `cancelled` | Trucker's update to `cancelled` |
| `open`, `matched` or `inTransit` | `cancelled` | Trucker's delete action (soft delete with `deletedAt`) |
| `open` | `cancelled` (`cancelReason: expired`) | Order cron, for a trip whose day is over, with no booking and no live order (section 5.6) |
| `cancelled` (`expired`) | `open` or `matched` | System, when an admin re-opens a trucker no-show (see the disputes and reputation chapters) |
| `delivered` or `cancelled` | anything | Never by the trucker |

Refusals for status moves: `TRIP_INVALID_TRANSITION: Cannot transition from 'X' to 'Y'.`, or a `conflict` with the stored trip when the app was behind. A change to a finished trip:

| Situation | Answer |
|-----------|--------|
| Trip deleted, app asks for anything else | `TRIP_ALREADY_CANCELLED: Cannot update a deleted trip.` |
| Trip `cancelled` or `delivered`, app asks for anything else | `TRIP_TERMINAL_STATE: Cannot update a terminal-state trip.` (or "Cannot delete a terminal-state trip.") |
| App asks for the status the trip already has (for example cancel of a cancelled trip) | `conflict` with the stored trip, message `TRIP_ALREADY_CANCELLED` or `TRIP_ALREADY_DELIVERED` |
| App is behind the stored version (the server closed or completed the trip while the phone was offline) | `conflict` with the stored trip |

### 5.4 Capacity and bookings

Bookings exist only while `COMMITMENTS_ENABLED` is on.

1. When an order on a trip is funded, the server holds the order's quintals on the trip in one conditional write: room must be left, the trip must be `open` or `matched` and not deleted, and the order must not already be booked.
2. `remainingQuintals = capacity - bookedQuintals`. A trip without bookings has neither field; its whole capacity is free.
3. When remaining room reaches 0, the trip moves `open` to `matched` and leaves the buyer browse of open trips.
4. If the trip is full, cancelled or gone at funding, the order goes straight to `awaiting_transport` and the buyer chooses what to do (orders chapter).
5. When a booking is released (order cancelled before pickup, trucker declined, no-show), the quintals come back and a `matched` trip with room again returns to `open`.

What a trucker may change on a trip that has bookings (`bookedQuintals` above 0, flag on):

| Field | Rule |
|-------|------|
| `departureDate`, `pricePerQuintal`, `fromWoreda`, `toWoreda` | Frozen. Refused: `TRIP_HAS_BOOKINGS: <field> cannot change while orders are booked on this trip (N quintals).` |
| Destination point | May be added if the trip had none, never changed |
| `capacity` | May go up, never below the booked quintals: `TRIP_HAS_BOOKINGS: capacity cannot drop below the N quintals already booked.` |

A `TRIP_HAS_BOOKINGS` refusal of a frozen field also writes an `IMMUTABLE_FIELD_CHANGE` fraud signal. When capacity changes, `remainingQuintals` is recomputed by the database so a booking that lands at the same moment is still counted.

### 5.5 Cancelling a trip

- With `COMMITMENTS_ENABLED` on, a cancel (update to `cancelled` or the delete action) is refused while any order on the trip is `pickup_confirmed` or `in_transit`: `TRIP_HAS_BOOKINGS: Crops from this trip are already on the way; it can no longer be cancelled.` An admin settles those through a dispute.
- If the trip's orders cannot be read, the answer is "The trip's orders could not be checked. Please try again later." (retryable).
- After a successful cancel, every paid order on the trip loses its transport: a funded order whose farmer has not answered keeps waiting for the farmer, while an accepted order before pickup moves to `awaiting_transport` and its pending delivery is cancelled. Failures are logged with `TRIP_CANCEL_CASCADE_FAILED`; the commitment cron and the accept paths re-check later. Details are in [chapter 04 Orders](./04-orders.md).
- A cancelled or deleted trip disappears from every read: list and detail answer as if it did not exist (detail gives 404 `TRIP_NOT_FOUND` "Trip listing has been cancelled."), for every role, the owner included. The trucker's phone keeps its own copy.

### 5.6 Trips that left: browse cutoff and automatic close

- Browse cutoff (always on): the buyer browse of `open` trips leaves out trips whose Ethiopia day is over. The trucker's own list and `GET /trips/{id}` still return them.
- Automatic close (only with `COMMITMENTS_ENABLED`): the order cron, every 15 minutes, closes `open` trips whose Ethiopia day is over, that hold no booking and that no live order still names. They become `cancelled` with `cancelReason: expired`. A trip that left with bookings stays for its trucker to start or cancel. Each run reads at most 10 pages of 100 departed trips and closes at most 200.
- An order "still names" the trip unless it is `cancelled`, `rejected`, `payment_failed` or `awaiting_transport`.

With the flag off (staging and prod today), departed trips are never closed; they stay `open` but are hidden from the buyer browse by the cutoff.

### 5.7 Order lead time (`orderLeadHours`)

Every `GET /trips` page carries `orderLeadHours`: how many hours ahead a trip must depart for a new order to take it. With `COMMITMENTS_ENABLED` on it is the SSM parameter `response-window-hours` (default 24, under `/{prefix}/orders/`). With the flag off it is 0. The apps use it to leave trips that depart too soon out of the match suggestions. The order create itself enforces the lead (orders chapter).

### 5.8 Trip error codes

| Code | Where | Meaning |
|------|-------|---------|
| `TRIP_FORBIDDEN` (403) | REST | Wrong role, or another trucker's trip |
| `TRIP_NOT_FOUND` (404) | REST | No such trip, or it is cancelled or deleted |
| `TRIP_VALIDATION` (400) | REST | Bad query parameter or token, `limit` outside 1 to 50 |
| `TRIP_SERVER_ERROR` (500) | REST | Server failure |
| `TRIP_UNAUTHORIZED` | /sync | Not a trucker, not the owner, or `truckerId` is not the caller |
| `TRIP_VALIDATION` | /sync | Unknown field, field out of range, immutable field changed, client `matched` |
| `TRIP_PROFILE_UNAVAILABLE`, `TRIP_PROFILE_INCOMPLETE` | /sync create | Profile unreadable, or has no name |
| `TRIP_CONTACT_IN_TEXT` | /sync | Phone number in vehicle or route text |
| `TRIP_INVALID_TRANSITION` | /sync update | Status move not allowed |
| `TRIP_HAS_BOOKINGS` | /sync update or delete | Frozen field changed, capacity below bookings, or crops already on the road |
| `TRIP_TERMINAL_STATE`, `TRIP_ALREADY_CANCELLED`, `TRIP_ALREADY_DELIVERED` | /sync | Trip already finished |
| `FRAUD_DUPLICATE_LISTING` | /sync create | Duplicate trip (section 7.4) |
| `FRAUD_ACCOUNT_HELD` | /sync create | Account under review |
| `REPUTATION_RESTRICTED` | /sync create | Trucker restricted (flag off everywhere today) |

Sources: server/src/Functions/SyncFunction.cs (AllowedTripFields, ImmutableTripIdentityFields, ValidTransitions, ValidateTripFields, IsoDepartureDateRegex, NormalizeDepartureDate, ProcessTripAsync), server/src/Functions/SyncFunction.Commitments.cs (CheckBookedTripUpdate, FrozenBookedTripFields, CheckTripCancelAllowedAsync, CascadeTripCancelAsync), server/src/Functions/SyncFunction.TripLifecycle.cs (TryCompleteTripAsync, TerminalTripConflict), server/src/Helpers/TripLifecycle.cs, server/src/Helpers/TripDeparture.cs, server/src/Data/TripRepository.cs (QueryTripsAsync, TryReserveCapacityAsync, TryReleaseCapacityAsync, TryExpireUnbookedAsync), server/src/Functions/OrderCronFunction.cs (CloseDepartedTripsAsync, MaxDepartedTripPages, MaxDepartedTripCloses, DepartedTripPageSize), server/src/Functions/TripFunction.cs (IsCancelledOrDeleted, OrderLeadHours), server/src/Services/OrderCommitment.cs (OrderLeadHours, IsEnabled), server/src/Helpers/OrderTimings.cs, infra/lib/stacks/api-stack.ts (OrderCronCommitments, orderTimings)

---

## 6. Feature flags and settings that change listings

| Flag or setting | dev | staging | prod | What it changes here |
|-----------------|-----|---------|------|----------------------|
| `COMMITMENTS_ENABLED` (`commitmentsEnabled`) | on | off (not set) | off (not set) | Trip bookings and `remainingQuintals`; server-only `matched`; `open` to `inTransit` with bookings; frozen fields on booked trips; cancel refused when crops are on the road and the cancel cascade; automatic trip completion; automatic close of departed trips; `orderLeadHours` (24 vs 0) |
| `REPUTATION_PENALTIES_ENABLED` (`reputationPenalties`) | off | off | off | Restriction gate on new listings and trips; owner reputation stamps; hiding restricted owners from buyer browse and matching |
| `REPUTATION_PUBLIC_TAGS_ENABLED` (`reputationPublicTags`) | off | off | off | Owner reputation fields returned to readers; real reliability used in match scoring |
| SSM `/{prefix}/orders/response-window-hours` | 24 | 24 | 24 | `orderLeadHours` when commitments are on |
| `INTENTS_TABLE` | set | set | set | Without it, intent sync answers `INTENT_UNAVAILABLE` and `GET /intents` answers 503 |
| `MATCH_EVENTS_TABLE` | set | set | set | Without it, `match_event` sync answers `MATCH_EVENT_UNAVAILABLE` |
| `LISTING_REPORTS_TABLE` | set | set | set | Without it, reports answer an unprefixed retryable error and the admin queue answers 503 `ADMIN_004` |
| `CROP_PHOTO_INCOMING_BUCKET`, `CROP_PHOTOS_BUCKET` | set | set | set | Without them, photo uploads answer `CROP_SERVER_ERROR` and reads leave `photos` out |

The CROP_HAS_ACTIVE_ORDERS delete guard and the browse cutoff for departed trips do not depend on any flag.

Sources: infra/lib/config/environments.ts, infra/lib/stacks/api-stack.ts (environment blocks, orderTimings), server/src/Services/OrderCommitment.cs, server/src/Helpers/ReputationPolicySettings.cs (ReputationFlags)

---

## 7. Listing guards: everything that refuses a new listing or trip

### 7.1 Crop listing create, in the order the server checks

| # | Check | Refusal | Signal written |
|---|-------|---------|----------------|
| 1 | Batch checks (section 2) | 401, 429, 410, 403 `AUTH_025` | |
| 2 | Caller is a farmer | `CROP_UNAUTHORIZED: Only farmers can create crop listings.` | `ROLE_FORBIDDEN` (when the token has a role) |
| 3 | `farmerId` equals the caller | `CROP_UNAUTHORIZED: farmerId must match authenticated user.` | `ROLE_FORBIDDEN` |
| 4 | Farmer not restricted (`reputationPenalties` only) | `REPUTATION_RESTRICTED: ...` | |
| 5 | Profile readable and has a name | `CROP_PROFILE_UNAVAILABLE` / `CROP_PROFILE_INCOMPLETE` | |
| 6 | No unknown fields | `CROP_VALIDATION: Unknown fields: ...` | |
| 7 | Field rules (3.1) and photo ids | `CROP_VALIDATION: ...` | |
| 8 | No phone number in `description`, `locationName` or `woreda` | `CROP_CONTACT_IN_TEXT: Remove the phone number from <fields>. Contact opens after payment is held in escrow.` | `CONTACT_IN_TEXT_REFUSED` |
| 9 | Account risk tier is not CRITICAL | `FRAUD_ACCOUNT_HELD: Your account is under review. Some actions are paused. Contact support.` | |
| 10 | Velocity: fewer than 5 listings already created in this UTC clock hour | `FRAUD_VELOCITY_EXCEEDED: Maximum 5 listings per hour exceeded.` | `FRAUD_VELOCITY_EXCEEDED` |
| 11 | Duplicate (price band): no listing of the same crop type by this farmer in the last hour with a price within 5% | `FRAUD_DUPLICATE_LISTING: A similar listing already exists. Please update your existing listing instead.` | `FRAUD_DUPLICATE_LISTING` |
| 12 | Duplicate lot: no active listing (`available` or `reserved`) of the same farmer, crop type and exact quantity in the same woreda (and, when both have GPS points, within 1 km) | Same `FRAUD_DUPLICATE_LISTING` message | `DUPLICATE_LOT` (weight 0, does not raise the risk score) |
| 13 | Price anomaly | Not refused. The listing is created with `isFlagged: true`, `flagReason: PRICE_ANOMALY` | `PRICE_ANOMALY` |

Checks 10 to 13 are skipped when the listing id already exists (an honest re-sent create), which is answered with a `conflict` instead.

Price anomaly rule: the server takes the last 50 prices of the same crop type. With at least 5 prices, it computes the median and a spread of 1.4826 times the median absolute deviation (at least 10% of the median). A price more than 3 spreads away from the median is flagged. Example: median 80 ETB/kg, spread 8; a price below 56 or above 104 is flagged.

The velocity counter is a per clock hour bucket (for example 09:00 to 09:59 UTC), counted after each successful create. Five listings at 09:50 and a sixth at 10:01 are all accepted.

### 7.2 Trip create, in order

| # | Check | Refusal | Signal |
|---|-------|---------|--------|
| 1 | Batch checks | as above | |
| 2 | Caller is a trucker | `TRIP_UNAUTHORIZED: Only truckers can create trip listings.` | `ROLE_FORBIDDEN` |
| 3 | `truckerId` equals the caller | `TRIP_UNAUTHORIZED: truckerId must match authenticated user.` | `ROLE_FORBIDDEN` |
| 4 | Not restricted (`reputationPenalties` only) | `REPUTATION_RESTRICTED` | |
| 5 | Profile readable with a name | `TRIP_PROFILE_UNAVAILABLE` / `TRIP_PROFILE_INCOMPLETE` | |
| 6 | No unknown fields | `TRIP_VALIDATION: Unknown fields: ...` | |
| 7 | Field rules (5.1, 5.2) | `TRIP_VALIDATION: ...` | |
| 8 | No phone number in `vehicleDescription`, `vehiclePlate`, `fromWoreda`, `toWoreda` | `TRIP_CONTACT_IN_TEXT: ...` | `CONTACT_IN_TEXT_REFUSED` |
| 9 | Risk tier not CRITICAL | `FRAUD_ACCOUNT_HELD` | |
| 10 | Not a duplicate trip (7.4) | `FRAUD_DUPLICATE_LISTING: You already have a trip on this route on that day. Please update your existing trip instead.` | `DUPLICATE_TRIP` (weight 0) |
| 11 | Same-day trip | Not refused | `TRIP_SAME_DAY` written after the trip is saved |

### 7.3 Phone numbers in listing text

Listing text that buyers read before paying must not contain a phone number, because contact opens only after escrow. The scanner finds an Ethiopian mobile number (a 9 or 7 followed by 8 digits, after a trunk 0, after 251 or 00251, or bare) even when written with spaces, dots, dashes, brackets or a plus between digit groups, and ignores invisible characters. Dates (for example `09-10-2018`) and price ranges are not read as numbers. The app runs the same rule in the form, so the farmer sees the problem before saving.

- Crop fields screened: `description`, `locationName`, `woreda`. A `woreda` equal to the farmer's profile woreda is exempt (accounts registered before the profile screen existed would otherwise be stuck).
- Trip fields screened: `vehicleDescription`, `vehiclePlate`, `fromWoreda`, `toWoreda`.
- On update, only changed text is checked.
- Each refusal writes a soft `CONTACT_IN_TEXT_REFUSED` signal naming the fields, never the number.

### 7.4 Duplicate trip rule

Against the trucker's own `open` and `matched` trips (not deleted):

| Same Ethiopia day | Same route (from and to, ignoring case and outer spaces) | Same vehicle | Result |
|-------------------|------------------------------------------------------------|-------------|--------|
| Yes | Yes | Yes | Refused as duplicate |
| Yes | No, or another vehicle | | Allowed, `TRIP_SAME_DAY` signal |
| No | | | Allowed |

"Same vehicle" compares plates by letters and digits only, upper case. A blank plate on either trip counts as the same vehicle. If the check cannot run (a read fails, a bad date), the trip is allowed: a failed read never blocks a trucker.

### 7.5 What does not block a listing

- Listing updates and deletes do not run the velocity, duplicate, price anomaly, restriction or risk-hold checks.
- A suspended user is blocked by the batch check, not by these guards.

Sources: server/src/Functions/SyncFunction.cs (ProcessCropListingAsync, ProcessTripAsync, CropContactScreenedFields, TripContactScreenedFields, ContactInTextRefusal, IsProfileWoreda, RecordContactInTextRefusalAsync, CallerRiskTierAsync, AccountHeldResult), server/src/Functions/SyncFunction.ListingGuards.cs (ListingLotOf, CheckTripCreationFraudAsync), server/src/Services/FraudDetectionService.cs (CheckListingCreationAsync, CheckTripCreationAsync, MaxListingsPerHour, PriceTolerancePercent, DuplicateLotRadiusKm, PriceBand, TripOverlapOf, SameVehicle, RecordListingCreatedAsync), server/src/Helpers/RiskGatePolicy.cs, server/src/Validation/ContactInText.cs

---

## 8. Buyer purchase intents (buying requests)

A buyer saves a buying request ("I want 20 quintals of wheat, up to 30 ETB/kg, delivered to Adama"). The app matches it against listings, and the server sends an alert when a new listing fits.

### 8.1 Fields and rules

| Field | Rule |
|-------|------|
| `intentId` | App UUID |
| `buyerId` | Required on create and must equal the caller. An update may leave it out but may not name anyone else. |
| `cropType` | Required on create, one of the 9 crop types |
| `quantityNeeded` | Optional, must be above 0 (quintals) |
| `maxPricePerKg` | Optional, 0 or more. 0 means no budget. |
| `deliveryWoreda` | Optional text |
| `deliveryLatitude`, `deliveryLongitude` | Optional, no range check |
| `neededByDate` | Optional ISO 8601 date |
| `status` | `active`, `fulfilled` or `expired`. A create is forced to `active`. |
| `createdAt` | Allowed, server stamps its own |

Unknown fields are refused with `INTENT_VALIDATION: Unknown fields: ...`; bad values with `INTENT_VALIDATION: ...`.

### 8.2 Create, update, delete, list

| Action | Behaviour |
|--------|-----------|
| Create | Written with status `active` and version 1. An existing id answers `conflict`. |
| Update | Version-checked; a stale version answers `conflict`. Rows are keyed by the caller, so a buyer can only touch their own. |
| Delete | Removes the buyer's row. Always answers `success`. |
| `GET /intents` | The caller's own `active` requests, newest first. Rows missing an id or crop type are left out. `complete` is true when the list is all of them: false when the read stopped at its 50 page cap or an active row was left out. |

Errors: `INTENT_UNAUTHORIZED` (not a buyer, or `buyerId` not the caller, which also writes a `ROLE_FORBIDDEN` signal), `INTENT_VALIDATION`, `INTENT_UNAVAILABLE` (table not configured), and on `GET /intents`: 401 `INTENT_UNAUTHORIZED`, 403 `INTENT_FORBIDDEN`, 503 `INTENT_UNAVAILABLE`, 500 `INTENT_SERVER_ERROR`.

### 8.3 Lifetime

- The server never expires an intent. It stays `active` until the buyer deletes it or marks it fulfilled.
- When the buyer marks a request fulfilled in the app ("my need is met"), the phone keeps it locally as fulfilled and sends a `delete` to the server, so it stops triggering alerts.
- A request deleted or fulfilled on one of the buyer's devices leaves My Requests on their other phones and web sessions at the next read of `GET /intents` there (when My Requests first opens, and on its pull to refresh), but only when that answer says `complete: true`. A request the server never stored (its create still waiting to be sent, or refused) stays on the phone.
- `neededByDate` is stored and returned but the new-listing alert does not look at it. The app uses it when suggesting trips (a trip departing after the deadline is not suggested).

Sources: server/src/Functions/SyncFunction.cs (AllowedIntentFields, AllowedIntentStatuses, ValidateIntentFields, ProcessBuyerIntentAsync), server/src/Functions/MatchFunction.Intents.cs, server/src/Data/IntentRepository.cs, infra/lib/stacks/database-stack.ts (IntentsTable, CropTypeStatusIndex), mobile/lib/features/buyer/data/repositories/buyer_intent_repository.dart

---

## 9. Matching

Matching is a transparent weighted score, not a learned model. The same formula runs in three places that must agree: the app on the phone and web (`match_scorer.dart`), `GET /match` on the server, and the new-listing alert stream.

### 9.1 Which listings are candidates

A listing is considered only if all of these hold:

1. Status `available` (deleted listings are always dropped).
2. Its crop type is the wanted type or an accepted substitute:

| Wanted | Accepted substitute |
|--------|---------------------|
| wheat | barley |
| barley | wheat |
| maize | sorghum |
| sorghum | maize |
| chickpea | lentils |
| lentils | chickpea |

Teff, coffee and sesame have no substitute.

3. Price at most the budget plus 15% (when a budget above 0 is set).
4. Quantity at least half of the quantity needed (when one is set).
5. For a buyer, when `reputationPenalties` is on, the owner is not restricted.

### 9.2 The score

| Signal | Weight | How it is computed |
|--------|--------|--------------------|
| Crop type | 0.30 | 1.0 exact type, 0.6 substitute |
| Price | 0.20 | 1.0 at or under budget (or no budget). Over budget it falls linearly to 0 at budget + 15%. |
| Distance | 0.18 | With the buyer's delivery point and a real GPS fix on the listing: 1 / (1 + km / 50). Without: 1.0 same woreda name, 0.6 partial name match, 0.3 otherwise. |
| Quantity | 0.12 | Listing quantity / quantity needed, at most 1.0 (1.0 when none needed) |
| Freshness | 0.10 | 1.0 up to 7 days old, falling to 0.3 at 30 days and older |
| Owner reliability | 0.10 | Owner's reliability percent / 100 when shown (only with `reputationPublicTags`), else 0.7 |

A GPS point of exactly (0, 0) counts as "no GPS". Woreda names are compared after normalising (case, accents, text after a comma), so "Adama, Oromia" and "adama" are the same place.

Worked example. A buyer wants wheat, budget 100 ETB/kg, 10 quintals, with a delivery point. A barley listing at 110 ETB/kg, 8 quintals, 25 km away, 10 days old:

| Signal | Value | Weighted |
|--------|-------|----------|
| Type (substitute) | 0.6 | 0.180 |
| Price (10% over budget) | 1 - 0.10/0.15 = 0.333 | 0.067 |
| Distance | 1 / (1 + 25/50) = 0.667 | 0.120 |
| Quantity | 8/10 = 0.8 | 0.096 |
| Freshness (10 days) | 1 - (3/23) x 0.7 = 0.909 | 0.091 |
| Reliability (neutral) | 0.7 | 0.070 |
| Total | | 0.624 |

### 9.3 `GET /match` (server ranking)

| Parameter | Rule |
|-----------|------|
| `cropType` | Required |
| `maxPricePerKg`, `quantityNeeded`, `latitude`, `longitude` | Optional numbers |
| `deliveryWoreda` | Optional, for the name-based distance |
| `limit` | 1 to 100, default 20. Outside: 400 `MATCH_VALIDATION`. |

The server reads up to 20 pages of 100 candidates per crop type (wanted type and substitute), with the price ceiling pushed into the query. More than that is logged as a truncation. Results are sorted by score, highest first, with the cheaper price first on a tie. The answer carries `count` (returned) and `totalMatches` (all eligible before the limit). There is no paging.

No current app calls `GET /match`: the phone and web score on the device from the listings they downloaded. The endpoint stays available to buyers and admins, and a farmer or trucker who calls it writes a `ROLE_FORBIDDEN` signal.

### 9.4 New-listing alerts (match stream)

When a new crop listing is inserted:

1. Only inserts with status `available` are processed (updates never alert).
2. The server reads every `active` intent whose crop type is the listing's type or a substitute (up to 50 pages per type).
3. Each intent is scored as in 9.2, except freshness counts as 1.0 (a new listing).
4. An intent that is a candidate and scores 0.5 or more alerts its buyer.
5. Each buyer gets at most one alert per new listing, even with several matching intents.
6. The alert goes to every device the buyer registered: title "New {crop} listing", text "A new {crop} listing in {woreda} matches your request." (or without "in {woreda}"). The alert carries the intent id and listing id. The text is in English only.
7. A buyer with no registered device gets nothing from this path. Dead device registrations are removed automatically.
8. A failed record is retried from that point (up to 3 retries), so a buyer can occasionally get a duplicate alert.

Who is notified: only buyers with a matching active intent. Farmers and truckers are never notified by matching.

Example below the threshold: the same buyer as in 9.2, and a new barley listing at 114 ETB/kg, 5 quintals, 200 km away: 0.18 + 0.013 + 0.036 + 0.06 + 0.10 + 0.07 = 0.459. No alert.

### 9.5 Trip suggestions in the app

When a buyer picks a crop, the app suggests trips. The rule (mirrored on the server for tests):

1. Trip is `open`, its departure day is not over, it does not depart within `orderLeadHours`, it departs on or before the buyer's needed-by date (if any), and it has room for the needed quantity (remaining, else capacity; 1 quintal when no quantity is given; 0.01 quintal slack).
2. Its start serves the crop's woreda and its end serves the delivery woreda: same name scores 1.0; both woreda centres known and at most 40 km apart scores 1 / (1 + km / 50); a partial name match scores 0.6. A trip running the other way (fits better reversed) is not suggested.
3. Order: cheapest price per quintal, then the better route score, then the more reliable trucker, then the earlier departure.

### 9.6 Match events (analytics)

The app logs what buyers saw and did as `match_event` (create only, buyers only, `buyerId` must be the caller): `eventType` is `shown`, `opened` or `order_created`; `intentId` required; `listingId` required for `opened` and `order_created`; `score` 0 to 1; `rank` and `matchCount` 0 or more; `impressions` valid JSON up to 8192 characters; `occurredAt` ISO date. Refusals use `MATCH_EVENT_UNAUTHORIZED` and `MATCH_EVENT_VALIDATION`. These rows only feed analysis; they change nothing for users.

Sources: server/src/Helpers/MatchScoring.cs (weights, PriceTolerance, MinQuantityFraction, Substitutes, IsCandidate, ScoreListing, SuggestTrips, IsTripEligible, TripRouteScore, TripNearRadiusKm), server/src/Functions/MatchFunction.cs (CandidateLimitPerType, MaxCandidatePages), server/src/Functions/CropMatchStreamFunction.cs (AlertThreshold, ProcessNewCropAsync, NotifyBuyerAsync), server/src/Data/IntentRepository.cs (QueryActiveByCropTypeAsync, MaxQueryPages), infra/lib/stacks/api-stack.ts (crop match stream event source), server/src/Functions/SyncFunction.cs (ProcessMatchEventAsync, ValidateMatchEventFields), mobile/lib/features/buyer/domain/services/match_scorer.dart

---

## 10. Listing reports

Buyers see every listing, so they are the ones who can report one that breaks the rules (a phone number in a photo or voice note, a scam).

### 10.1 How a buyer reports

1. On a crop or trip detail screen, the buyer taps "Report this listing". Only buyers see the button.
2. The sheet asks "What is wrong with this listing?" and notes: "The owner will not see who reported it. Our team reviews every report."
3. The buyer picks one reason and taps "Send report". There is no free text.

| Reason code | Text the buyer sees |
|-------------|--------------------|
| `contact_info` | Shares a phone number or other contact |
| `misleading` | Wrong or misleading details |
| `scam` | Looks like a scam |
| `offensive` | Offensive or inappropriate |
| `other` | Something else |

On the phone the report is queued and sent when online. On the web it is sent at once.

### 10.2 Server rules

| Rule | Value or behaviour |
|------|-------------------|
| Who | Buyers only (`SYNC_VALIDATION: Only buyers can report a listing.`) |
| Action | Create only |
| Fields | `listingType` (`crop` or `trip`), `listingId` (at most 128 characters, no `#`), `reason`. The operation id must be `{listingType}#{listingId}`. |
| Listing must exist | Else `SYNC_VALIDATION: The reported listing does not exist.` A deleted listing or cancelled trip still exists and can be reported. |
| Not your own | `SYNC_VALIDATION: You cannot report your own listing.` |
| One per buyer and listing | A repeat answers `duplicate` "This listing is already reported." and does not count against the limit |
| Daily limit | 10 reports per buyer per UTC day: `SYNC_VALIDATION: report limit reached. A buyer can send at most 10 reports a day.` |
| Kept | 180 days after creation, reviewed or not (automatic expiry) |
| Effect on the listing | None. Nothing is written to the listing, and the owner is never told. |

Every refusal is `SYNC_VALIDATION`, which apps treat as final. The buyer sees "Thank you. Our team will review this listing." or "You already reported this listing."

### 10.3 The admin queue (Listing Reports page)

The page has three tabs: Open, Dismissed, Actioned. Open shows the oldest reports first; the decided tabs show the newest first. Pages hold 50 reports by default (at most 100), with "load more".

Reports are grouped by listing. Each group shows:

- The type badge (crop or trip) and the number of reports (red when more than one).
- The owner (links to the user page).
- What the listing holds now: for a crop its status, owner name, crop type, description and whether it has a voice note; for a trip its route, departure date and status. "Not found" when the row is gone or could not be read.
- Each report's reason and reporter id (links to the user page), and for decided reports the decision, date and note.

On the Open tab the admin can add a note (at most 500 characters) and choose:

| Decision | What it does |
|----------|-------------|
| Dismiss | Marks every open report of that listing `dismissed` (nothing wrong) |
| Mark actioned | Marks every open report of that listing `actioned` (the admin acted) |

Both decisions only record the decision, the admin's id, the time and the note, and write an audit row (`listing_report_dismissed` or `listing_report_actioned`) plus an admin audit log entry. Neither decision changes the listing, hides it, or touches the owner's account. To act on the owner, the admin goes to the user page (for example to suspend). The full app has no admin tool to take down a single listing; in Lite the page also has "Take listing down", which soft-deletes the crop or cancels the open trip and marks the reports actioned (`lite-mode.md` section 5). Reports already decided by another admin are left as they are; if none were open, the page says so.

Admin API errors: 503 `ADMIN_004` (reports table not configured), 400 `ADMIN_005` (bad status, token, listing id, body or note length), 400 `ADMIN_009` (unknown decision), 409 `ADMIN_023` (Lite takedown of a listing that an order of the full app or a booked trip still holds).

Sources: server/src/Functions/SyncFunction.ListingReport.cs, server/src/Helpers/ListingReportRules.cs (DailyLimit, TtlDays, Reasons, MaxReviewNoteLength, MaxListingIdLength), server/src/Functions/AdminFunction.ListingReports.cs, server/src/Data/ListingReportRepository.cs (ListByStatusAsync), admin/src/pages/ListingReportsPage.tsx, mobile/lib/features/listing_report/presentation/report_listing_sheet.dart, mobile/lib/features/listing_report/data/listing_report_repository.dart, mobile/lib/features/listing_report/data/web_listing_report_repository.dart, mobile/lib/shared/l10n/app_en.arb

---

## 11. Browsing, paging, caching and offline use

### 11.1 Server browse

| | `GET /crops` | `GET /trips` |
|-|-------------|-------------|
| Default page size | 20 | 20 |
| Largest page | 50 (a larger `limit` is served as 50) | 50 (a larger `limit` is a 400 error) |
| Filters | `farmerId`, `woreda`, `cropType`, `status` | `truckerId`, `fromWoreda`, `toWoreda`, `status`, `minCapacity`, `maxPrice` (per quintal), `departureDateFrom`, `departureDateTo` |
| Default status | `available` for buyers and admins; all statuses for a farmer's own list | `open` for the browse; all statuses (except cancelled) for a trucker's own list |
| Sort order | Newest created first | Browse: soonest departure first. Trucker's own list: newest created first. |
| Always left out | Deleted listings | Cancelled and deleted trips; departed `open` trips in the browse |

Notes:

- `minCapacity` compares against the trip's total `capacity`, not the room left.
- `status=cancelled` on trips always returns an empty page.
- `total` on a trips page is the number of trips on that page, not all matches.
- Pages are filled through all filters with up to 5 reads, then one more read checks whether anything follows. A page can still be short while `hasMore` is true; apps keep following `nextToken` while it is present.
- The page token is signed. A changed or broken token is a 400 (`CROP_VALIDATION` or `TRIP_VALIDATION`). Tokens do not expire.
- The server does not cache browse results.

### 11.2 Phone (offline-first)

- All listing data the app shows comes from the local database on the phone, so browsing works offline with the last downloaded data.
- A buyer's phone downloads every page of `available` crops and `open` trips (50 per page) and stores them. A pull is skipped if the same list was refreshed in the last 30 seconds. Listings no longer on the server are removed (the user's own listings are kept).
- A farmer's phone downloads its own listings (all statuses except deleted); a trucker's phone its own trips. They never download other users' listings.
- Buyer browse filters on the phone: crop type, search words (crop, farmer, place, crop names in all three languages), price range. Newest first.
- Creates, edits and deletes are saved on the phone first and queued for sync. When the server answers `conflict`, the server's copy replaces the phone's. When it refuses, the listing is put back from the server.
- A farmer's delete shows the listing as "expired" on the phone right away.

### 11.3 Web

- No local database. Every screen reads the server directly, following `nextToken` with 50 per page, up to 50 pages.
- Writes go straight to `/sync`; if offline or refused, the save fails on screen instead of being queued.
- Photos must upload before the save; a failed upload fails the save.

Sources: server/src/Functions/CropFunction.cs (DefaultPageSize, MaxPageSize), server/src/Functions/TripFunction.cs (HandleGetTripsAsync), server/src/Helpers/PageFill.cs (MaxReads), server/src/Data/CropRepository.cs (QueryCropsAsync), server/src/Data/TripRepository.cs (QueryTripsAsync, QueryTripsByTruckerAsync), mobile/lib/core/sync/isar_marketplace_sync.dart (_minRefreshInterval, _fetchCrops, _fetchTrips, _fetchOwnCrops, _fetchOwnTrips), mobile/lib/features/crop_listing/data/repositories/crop_listing_repository.dart, mobile/lib/features/crop_listing/data/repositories/web_crop_listing_repository.dart (maxPages), mobile/lib/features/trip_listing/data/repositories/trip_listing_repository.dart

---

## 12. Scheduled jobs and background processes

| Job | Schedule | What it does to listings |
|-----|----------|--------------------------|
| Order cron, commitment deadlines | Every 15 minutes | Closes departed `open` trips with no booking and no live order (`cancelled`, `expired`). Only with `COMMITMENTS_ENABLED`. At most 200 per run. |
| Crop match stream | On every new crop listing | Scores active intents and alerts matching buyers (score 0.5 or more) |
| Crop photo processor | On every photo upload | Makes the thumb and full images, deletes the original |
| Incoming photo bucket expiry | Daily (storage rule) | Removes originals left over after 1 day |
| Photo renditions expiry | Storage rule | Removes renditions 365 days after upload |
| Listing report expiry | Storage rule (TTL) | Removes reports 180 days after creation |

Sources: infra/lib/stacks/api-stack.ts (OrderCronCommitments, CropPhotoIncomingBucket, CropPhotosBucket), server/src/Functions/OrderCronFunction.cs (CloseDepartedTripsAsync), server/src/Helpers/ListingReportRules.cs (TtlDays)

---

## 13. Admin FAQ and troubleshooting

**A farmer says their listing was refused as a duplicate.**
`FRAUD_DUPLICATE_LISTING` has two causes. Either they created a listing of the same crop at a price within 5% in the last hour, or they already have an `available` or `reserved` listing with the same crop type and exact same quantity in the same woreda (within 1 km when both have GPS). They should edit or delete the existing listing. Look in Fraud Review for `FRAUD_DUPLICATE_LISTING` or `DUPLICATE_LOT` on the farmer to see which.

**A farmer cannot create more listings.**
Check for `FRAUD_VELOCITY_EXCEEDED` (more than 5 in one UTC clock hour; it clears at the next hour), `FRAUD_ACCOUNT_HELD` (risk tier CRITICAL, see [chapter 09 Fraud detection and review](./09-fraud-detection-and-review.md)), a suspension (`AUTH_025` on every sync), or a profile without a name (`CROP_PROFILE_INCOMPLETE`).

**A farmer cannot delete a listing.**
An order on it is `payment_submitted`, `funded`, `awaiting_transport` or `accepted` (`CROP_HAS_ACTIVE_ORDERS`). It can be deleted once those orders are completed, picked up or cancelled.

**A listing disappeared from the buyer browse.**
Its stock reached 0 (status `reserved`), the farmer deleted it, or (only with `reputationPenalties` on, off today) the farmer is restricted. If an order is later cancelled, stock comes back and it reappears.

**A farmer says the quantity on their listing went down by itself.**
Funded orders take their quantity from the listing (section 3.6). Rejected, cancelled or refunded orders give it back.

**A listing is marked "flagged".**
The price was far from recent prices of that crop (`PRICE_ANOMALY`). The listing is still live; the flag is for review in Fraud Review.

**A farmer's description was refused for a phone number they did not type.**
The scanner also finds numbers written with spaces, dots or dashes (for example "0911 22 33 44"). A number like a 9 or 7 followed by 8 digits counts even without a leading 0. Dates and price ranges are not counted. Ask them to remove digit groups that look like a phone number.

**A trucker cannot change the date or price of a trip.**
The trip has bookings (`TRIP_HAS_BOOKINGS`). Date, price and route are frozen once an order holds space, and capacity cannot drop below the booked amount. Only with `COMMITMENTS_ENABLED`.

**A trucker cannot cancel a trip.**
Crops from the trip are already picked up or on the road (`TRIP_HAS_BOOKINGS`). Settle through a dispute. Also, a trip that is already `delivered` or `cancelled` cannot be changed.

**A trip changed to cancelled without the trucker doing anything.**
In dev (commitments on), the order cron closes `open` trips whose departure day ended with no bookings and no live orders (`cancelReason: expired`). An admin no-show re-open can open such a trip again.

**A trip shows `matched` and buyers cannot find it.**
It is fully booked; the browse lists only `open` trips. It goes back to `open` if a booking is released.

**A trucker cannot see their cancelled trip.**
Cancelled trips are hidden from every server read, the owner included. The trucker's phone keeps its local copy.

**A buyer did not get an alert for a new listing.**
Check: the buyer has an active request for that crop (or a substitute); the listing is within budget plus 15% and has at least half the needed quantity; the score reached 0.5 (a substitute crop, a price over budget, a smaller quantity and a far location all lower it; the listing's age does not, since it is new); the buyer has a registered device. Edits of an existing listing never alert, only new listings. A request marked fulfilled no longer alerts.

**A buyer reported a listing, but it is still visible.**
Reports do not hide listings. Dismissing or actioning a report also does not change the listing. If the owner broke the rules, act on the owner from the user page.

**Why does a report show "Not found" for the listing?**
The listing row could not be read or no longer exists. Deleted listings and cancelled trips are still found (their status shows).

**A buyer cannot report.**
They reached 10 reports today (resets at midnight UTC), already reported that listing, or are not a buyer.

**A farmer added photos but buyers see a placeholder.**
The photo was refused by the processor (not JPEG, PNG or WebP, over 10 MiB, over 40 megapixels, or a damaged file) or is still being processed. The server does not check at create time that the photo files arrived.

Sources: as listed in sections 1 to 12.
