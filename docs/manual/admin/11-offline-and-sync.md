# Offline use and sync

What this chapter covers: how the Android app keeps working without a network, how its changes wait in a queue and reach the server through `POST /sync`, how the server checks, applies, refuses or answers a conflict for each change, and how the app brings other people's changes down.
It also covers local data protection on the phone, data usage, and how to explain to a user why a change "did not save".

## 1. What offline-first means here

The Android app writes every change to its own database (Isar) first and shows it at once. The change is then put in a sync queue and sent to the server when a connection is available. Reading uses what is already on the phone.

The web app is different: it has no local database and no queue. Every web change goes straight to the server, and a failure is shown at once. Web needs a connection for everything.

Sources: mobile/lib/core/sync/sync_queue.dart (class doc), mobile/lib/core/sync/sync_queue_web.dart, mobile/lib/core/sync/marketplace_sync.dart (class doc)

### 1.1 What works offline, by role (Android)

| Role | Works offline (queued, sent later) | Needs a connection |
|---|---|---|
| Farmer | Create, edit and delete crop listings (the listing is held until its photos upload); accept or decline orders; pickup check-ins such as "Crops are ready"; chat messages; profile and language changes | Sign-up, verification codes, Fayda verification, password reset, a step-up re-login, appeals to reputation decisions |
| Trucker | Create, edit and cancel trips; answer transport requests; pickup and drop-off status changes with the QR handoff; check-ins and live location points; handoff photos (sent when online); chat; profile changes | Same as the farmer |
| Buyer | Purchase intents; creating and cancelling orders; confirming or disputing delivery; ratings; listing reports; chat; profile changes | Same, plus the live Telebirr checkout (`/escrow/order-checkout`) and any payment that needs a step-up |
| All | Reading listings, trips, orders, deliveries, messages and the notification bell already on the phone | Seeing anything new from others (the pulls in section 7) |

A buyer who never had a connection sees no listings: the phone only shows what an earlier pull stored.

Sign-in without a network works for a user who signed in online on that phone before, within 48 hours of that session (section 9.2).

Sources: mobile/lib/core/sync/sync_executor.dart, mobile/lib/core/sync/isar_marketplace_sync.dart, mobile/lib/core/auth/offline_auth_cache.dart (_offlineSessionTtl), mobile/lib/core/network/api_config.dart (endpoint list)

## 2. The sync queue on the phone

### 2.1 How a change is queued

1. The user saves something. The app writes it locally and calls the queue with the entity type, entity id, action (`create`, `update`, `delete`) and the data.
2. The queue builds an idempotency key `{userId}:{entityType}:{entityId}:{action}:{epochMilliseconds}` from the moment of the action (a check-in uses its capture time). The same key is used for every retry of that change.
3. The operation is stored with status `pending` and retry count 0. It survives app restarts and phone reboots.
4. If 1000 operations are already waiting, the new one is refused and the app says the queue is full until it can sync.

Sources: mobile/lib/core/sync/sync_queue.dart (enqueue, maxQueueSize), mobile/lib/core/sync/idempotency_key_generator.dart (generate)

### 2.2 Operation states

| State | Meaning | How it gets there |
|---|---|---|
| `pending` | Waiting to be sent | New; or put back after a network, login, rate-limit or "not yet" answer (no retry used) |
| `syncing` | In a request now | Picked for a batch. If the app is killed mid-sync, it goes back to `pending` at the next sync with retry count 0 |
| `synced` | The server applied it (`success`, `duplicate`) or answered a conflict that the phone resolved | Kept 30 days, then deleted by the daily clean-up |
| `failed` (out of retries) | The server failed 3 times | Retry count reached 3. Put back to `pending` with count 0 each time the phone reconnects |
| `failed` (rejected) | The server refused it for good | Retry count set above 3, so a reconnect never resends it. If the local change was undone, the operation is also flagged `reverted` and leaves the "could not be sent" count |

Sources: mobile/lib/core/database/schemas/sync_operation.dart (SyncStatus, reverted), mobile/lib/core/sync/sync_queue.dart (maxRetries, purgeThreshold, markAsFailed, markAsRejected, retryFailed, recoverStaleSyncing, markRevertedFor)

### 2.3 When the phone syncs

| Trigger | Detail |
|---|---|
| A change is queued | After 3 seconds of quiet, so several quick saves go together |
| The network comes back | After a 2 second settle; failed-but-retryable operations are reset first |
| Every 15 minutes | While the app runs |
| App returns to the foreground | Immediately |
| A step-up re-login finished | Sends the operations that waited for it |
| A sync could not reach the server although the phone has a network | Tried again after 10 s, 30 s, 1 min, 2 min, 5 min (5 tries, about 9 minutes), then waits for the next normal trigger |

Before sending, the phone checks that the system reports a network and then calls `GET /health` (deadline 10 seconds for the whole check). If either fails, nothing is sent and no retry is used.

Sources: mobile/lib/core/sync/sync_executor.dart (start, syncNow, enqueueDebounceDuration), mobile/lib/core/sync/sync_worker.dart (syncInterval, purgeInterval, retryDelays), mobile/lib/core/sync/connectivity_monitor.dart (debounceDuration, healthCheckDeadline, healthCheckPath)

### 2.4 One sync run, step by step

1. Recover any operations stuck in `syncing`.
2. Check the network and `/health`.
3. Take up to 50 pending operations of the signed-in user, oldest first. Operations queued by another account on the same phone are never sent with this user's login. Location check-ins go after every other kind.
4. Run the "ready" checks: a new crop listing first uploads its photos; a listing whose photos cannot upload waits for the next run, with every later change to the same listing. No retry is used.
5. Send the batch as one `POST /sync`.
6. Settle each answer (section 2.5).
7. If there is more, wait 1 second and send the next batch.
8. If a batch had errors other than login, rate limit or network, wait 5 s, then 15 s, then 45 s between attempts, and stop after three such failures in a row.
9. Stop at once on a login error, a rate limit, a network error, a deleted account, or when only "not yet" answers remain.

Sources: mobile/lib/core/sync/sync_executor.dart (syncNow, executeBatch, _holdNotReady, batchSize, batchDelay, retryDelays), mobile/lib/features/crop_listing/data/services/crop_photo_sync_preflight.dart

### 2.5 How each answer is handled on the phone

| Server answer | Phone does | Retry used |
|---|---|---|
| `success` | Marks `synced` | No |
| `duplicate` | Marks `synced` (the server already had it) | No |
| `conflict` | Replaces the local copy with the server's (server wins), marks `synced`, shows the "Data Updated" banner (section 5.3) | No |
| `deferred` | Back to `pending`, tried again later | No |
| `error` with a step-up code (`AUTH_040` password, `AUTH_041` Fayda) | Back to `pending`, asks the user to sign in again, resends after | No |
| `error` `APP_UPDATE_REQUIRED` on a non-order operation | Held on this build without loss | No |
| `error` `ORDER_KYC_REQUIRED` | Rejected; the order goes back to its earlier state and the user is asked to verify | n/a |
| `error` that can never pass (section 6.2) | Rejected; for many types the local change is undone and the user is told why | n/a |
| any other `error` | Back to `pending` with retry count plus one; `failed` at 3 | Yes |
| No answer for an operation in the batch | Back to `pending` | No |
| Whole request: network failure or timeout | All back to `pending` | No |
| Whole request: HTTP 401 or 403 | All back to `pending` (the login is refreshed); `403 AUTH_025` ends the session (suspended account) | No |
| Whole request: HTTP 410 `ACCOUNT_004` | All kept; the app stops syncing for this account and may wipe and return to login | No |
| Whole request: HTTP 429 | All back to `pending` | No |
| Whole request: HTTP 400 or 422 | All rejected | n/a |
| Whole request: other HTTP errors (5xx) | All get retry count plus one | Yes |

Sources: mobile/lib/core/sync/sync_executor.dart (result switch, _handleDioError block, _isPermanentRejection, _revertsLocalChange, _leavesFailedCount)

### 2.6 What the user sees

| Screen text (English) | Meaning |
|---|---|
| "Waiting to be sent" / "{count} waiting to be sent" | Operations `pending` or `syncing` |
| "Sending..." | A sync is running |
| "Everything is sent" / "All sent" | Queue empty |
| "Not sent" / "{count} could not be sent" | Operations `failed` and not reverted |
| "No network. Your work is saved on your phone." | Offline banner |
| "{count} changes are still waiting. They will be sent again by themselves." | After a run that left retryable operations |
| "Send now" | Starts a sync by hand |
| On logout: "{count} changes on this phone are not sent yet. Logging out deletes them." | Unsent operations of this user are deleted by a logout |

All these strings exist in English, Amharic and Afaan Oromoo.

Sources: mobile/lib/shared/l10n/app_en.arb (syncPending, syncInProgress, syncComplete, syncFailed, syncFailureCount, syncPendingCount, offlineModeIndicator, syncStillWaiting, syncNow, logoutUnsentChanges), mobile/lib/core/sync/sync_queue.dart (getUnsentCountForUser)

### 2.7 Web differences

| Topic | Android | Web |
|---|---|---|
| Queue | Isar, persistent | None. Each screen posts its own `/sync` request |
| Offline writes | Yes | No. The user sees the error and tries again |
| Idempotency keys | Documented format | Other strings such as `web_create_{id}`; the server prefixes them with the user id |
| Logout | Can delete unsent changes (with a warning) | Nothing is ever unsent |
| Conflict | Resolved server-wins with a banner | Treated as a failed save |
| Local database, encryption | Yes (section 9) | None; stubs only |
| `platform` stamp on operations | `android` | `web` |

Sources: mobile/lib/core/sync/sync_queue_web.dart, mobile/lib/core/sync/sync_executor_web.dart, server/src/Helpers/SyncIdempotencyKey.cs

## 3. POST /sync: the request

```json
{
  "syncBatchId": "uuid",
  "clientId": "mobile-<ms> or web",
  "operations": [
    {
      "operationId": "uuid",
      "idempotencyKey": "userId:entityType:entityId:action:epochMs",
      "entityType": "crop_listing",
      "entityId": "uuid",
      "action": "create | update | delete",
      "clientVersion": 3,
      "data": { },
      "timestamp": "2026-02-09T12:00:00Z",
      "platform": "android | web"
    }
  ]
}
```

Checks on the whole request, in order (any failure refuses the whole batch and applies nothing):

| Check | Answer |
|---|---|
| Body is JSON | `400 SYNC_VALIDATION` "Invalid JSON in request body." |
| `syncBatchId` present | `400 SYNC_VALIDATION` with `field: syncBatchId` |
| `clientId` present | `400 SYNC_VALIDATION` with `field: clientId` |
| At least one operation | `400 SYNC_VALIDATION` with `field: operations` |
| At most 50 operations | `400 SYNC_VALIDATION` "Maximum 50 operations per batch." |
| No `null` in the list | `400 SYNC_VALIDATION` |
| Signed in | `401 UNAUTHORIZED` |
| Under the rate limit | `429 SYNC_RATE_LIMITED`, retry after 60 seconds |
| Caller's account readable | `503 SYNC_SERVER_ERROR` |
| Account not deleting or deleted | `410 ACCOUNT_004` |
| Account not suspended | `403 AUTH_025` |

Then each operation is handled on its own; one refused operation never stops the others. Per operation:

1. The first missing of `operationId`, `idempotencyKey`, `entityType`, `entityId`, `action` gives `SYNC_VALIDATION: <name> is required.`
2. `action` must be `create`, `update` or `delete`.
3. An `order` operation from an app build below the minimum is refused (section 6.3).
4. The idempotency key is scoped to the caller (section 4).
5. Fields the server owns are removed from `data` (for orders, for example, totals, commission, deadlines, payment ids).
6. Duplicate check, then the entity handler.
7. The key is stored when the answer is `success`, `conflict` or `duplicate`.

The response has the same `syncBatchId` and one result per operation: `operationId`, `status` (`success`, `conflict`, `duplicate`, `deferred`, `error`), and on `success` and `conflict` the `serverVersion` and `serverData` (the row as `GET` would return it, numbers as numbers), plus `message` on refusals.

`POST /sync` takes no body size limit of its own in code beyond the 50 operations.

Sources: server/src/Functions/SyncFunction.cs (FunctionHandler, ProcessOperationAsync, MissingOperationMember, OrderServerOnlyFields), server/src/RateLimiting/RateLimitService.cs (CheckSyncAllowedAsync), specs/contracts/sync-protocol.md (Request Format, Response Format)

### 3.1 Operation types and who may send them

| `entityType` | Actions | Who | Main rules |
|---|---|---|---|
| `crop_listing` | create, update, delete | Farmer, own listings only | Only farmers create (`CROP_UNAUTHORIZED`); `farmerId` must be the caller; photos must be uploaded first; no phone number in `description`, `locationName`, `woreda` (`CROP_CONTACT_IN_TEXT`); owner identity fields can never change |
| `trip` | create, update, delete | Trucker, own trips only | Only truckers create (`TRIP_UNAUTHORIZED`); no phone number in `vehicleDescription`, `vehiclePlate`, `fromWoreda`, `toWoreda` (`TRIP_CONTACT_IN_TEXT`); delete is soft (marks `deletedAt` and `cancelled`) |
| `buyer_intent` | create, update, delete | Buyer, own intents | Only buyers (`INTENT_UNAUTHORIZED`); status `active`, `fulfilled` or `expired` |
| `match_event` | create | Buyer | Append-only matching statistics |
| `order` | create, update | Buyer creates; each party may only make the status moves that belong to them (farmer accepts or declines, trucker answers the transport, buyer pays or cancels); the drop-off note and place are buyer only | Version required on every update; app build gate; see the order chapter for statuses |
| `delivery` | create, update, delete | Trucker creates; the buyer creates a self-pickup. Trucker marks `pickedUp` and `inTransit`; buyer marks `delivered`; any party may dispute; any party may cancel before pickup | Identity fields fixed at create |
| `rating` | create | Buyer, for the farmer or trucker of their own order once delivered (`delivered`, `disbursing`, `settled`) and not in dispute | Id must be `{orderId}:{rateeId}`; ratings cannot change |
| `message` | create | Parties of the order | See chapter 10 |
| `user` | update | Self only | Only `preferredLanguage`, `displayName`, `woreda`, `companyName`; phone screen applies (`AUTH_027`) |
| `location_ping` | create | The trip's trucker | At most 20 location fixes per trip per UTC hour; `LOCATION_*` codes |
| `delivery_photo` | create | Trucker for the pickup and arrival photos; buyer for the drop-off photo | `DELIVERY_PHOTO_*` codes |
| `listing_report` | create | Buyer | Refusals use `SYNC_VALIDATION` |
| `handoff_check_in` | create | Parties of the pickup or drop-off | Exists only when `PICKUP_CLASSIFICATION_ENABLED` or `DROPOFF_CLASSIFICATION_ENABLED` is on together with `COMMITMENTS_ENABLED`; otherwise refused as an unsupported type. Both are off in every environment today |

Any other type gets `SYNC_VALIDATION: Unsupported entity type: '<type>'.`

These rules enforce the visibility rule: a farmer can only write their own listings and a trucker only their own trips, and a buyer cannot create listings or trips.

Sources: server/src/Functions/SyncFunction.cs (ProcessOperationAsync routing, ProcessCropListingAsync, ProcessTripAsync, ProcessBuyerIntentAsync, ProcessMatchEventAsync, ProcessOrderAsync, ProcessDeliveryAsync, ProcessRatingAsync, ProcessMessageAsync, ProcessUserAsync, CropContactScreenedFields, TripContactScreenedFields, DeliveryTransitions), server/src/Helpers/LocationPingRules.cs (MaxFixesPerHour), server/src/Functions/SyncFunction.DeliveryPhoto.cs, server/src/Functions/SyncFunction.ListingReport.cs, server/src/Functions/SyncFunction.HandoffCheckIn.cs (PickupJudgementOn), server/src/Functions/SyncFunction.DropoffCheckIn.cs (DropoffJudgementOn), infra/lib/config/environments.ts

## 4. Idempotency keys

| Rule | Detail |
|---|---|
| Format sent by Android | `{userId}:{entityType}:{entityId}:{action}:{epochMilliseconds}` |
| Scoping | The server stores a key unchanged when it starts with the caller's own id and `:`, otherwise as `{callerId}:{key}`. Another user can never make your change look "already done" |
| Same key, same content | Answered `duplicate`, nothing applied again |
| Same key, different content | Refused: `SYNC_VALIDATION: idempotency key already used for a different operation payload; send this change with a new idempotency key.` The content is compared by a SHA-256 fingerprint of type, id, action, version and data (not the operation id or time) |
| Kept for | 7 days (`expiresAt` time-to-live in the sync metadata table) |
| Stored when | The answer is `success`, `conflict` or `duplicate`. Refusals are not stored, so a fixed change can be sent again |

Sources: server/src/Helpers/SyncIdempotencyKey.cs (ForCaller), server/src/Functions/SyncFunction.cs (ProcessOperationAsync, IdempotencyKeyReusedMessage), server/src/Helpers/SyncPayloadFingerprint.cs, server/src/Data/SyncMetadataRepository.cs (KeyTtl)

## 5. Versions and conflicts

### 5.1 Version check

Every listing, trip, order and delivery row has a `version` that goes up by one on each write. The client sends the version it had, as `clientVersion` or `data.version` (the operation-level one wins).

- For a crop listing update, the write happens only if the sent version equals the stored version; any other value, including a missing one (read as 0), gets `conflict` with the stored row.
- An `order` update without a version is refused: `ORDER_VALIDATION: version is required for order updates (send clientVersion or data.version).`
- A status change that is not allowed from the stored status, sent with an older version (someone else moved it first), is answered `conflict` with the row instead of an "invalid transition" error.
- A change to a deleted crop listing is answered `conflict` (`CROP_ALREADY_DELETED`); to a sold listing, `conflict` (`CROP_SOLD`). A second delete of a deleted listing is `success`.
- 10 or more update or delete conflicts in one batch write one `STALE_VERSION_BURST` fraud signal (weight 0, review only).

Sources: server/src/Functions/SyncFunction.cs (TryGetClientVersion, StaleClientVersion, StaleVersionBurstThreshold), server/src/Data/CropRepository.cs (UpdateAsync condition), specs/contracts/sync-protocol.md (Conflict Resolution Rules 6 to 9)

### 5.2 Resolution rules per entity

The strategy is server wins for every entity. There is no client-wins and no manual merge.

| Entity | On conflict the phone |
|---|---|
| Crop listing | Replaces the local listing with the server's; removes it if the server's row is deleted |
| Trip, delivery, order, payment, user | Replaces the local row with the server's |
| Rating | Keeps the server copy (ratings never change) |
| Other types | Cannot be resolved; the operation counts as a failed try |

Sources: mobile/lib/core/sync/conflict_resolver.dart (resolve, _resolveCropListing), mobile/lib/core/sync/sync_executor.dart (conflict case)

### 5.3 What the user sees on a conflict

The conflict is already resolved when the user is told. The main screen shows a banner "Your {item} was updated on another device" (or "{count} items were updated on another device") with "View Changes". That opens a sheet titled "Data Updated": "Another device or the server updated this record. Your local copy has been updated to match." It lists the server's values (for a listing: crop type, quantity, price per kg, status; for a trip: route, status, capacity). The buttons "OK, Got It" and "Dismiss" only close it; neither changes data. Texts exist in all three languages.

Sources: mobile/lib/features/conflict_resolution/presentation/screens/conflict_resolution_screen.dart, mobile/lib/screens/main_navigation.dart (BlocListener on ConflictBloc), mobile/lib/features/conflict_resolution/data/services/conflict_notification_service.dart, mobile/lib/shared/l10n/app_en.arb (conflictTitle, conflictExplanation, conflictBannerSingle, conflictBannerMultiple)

## 6. Refusals and error codes

### 6.1 Result statuses

| Status | Meaning |
|---|---|
| `success` | Applied; `serverVersion` is the new version |
| `duplicate` | Already applied earlier with this key |
| `conflict` | The phone was behind; `serverData` is the current row |
| `deferred` | The server cannot check it yet (for example a pickup whose QR secret from the farmer has not arrived, or a location point before any delivery is on the road: `LOCATION_NOT_ACTIVE`). The phone tries again later |
| `error` | Refused or failed; `message` starts with a code |

### 6.2 Common codes

| Code (message prefix) | Typical cause | Phone treats it as |
|---|---|---|
| `SYNC_VALIDATION` | Missing member, unknown type, reused key, deleted recipient or rated user, listing report refusal | Permanent |
| `Internal server error.` | Unexpected server failure | Retried |
| `CROP_UNAUTHORIZED`, `TRIP_UNAUTHORIZED`, `INTENT_UNAUTHORIZED`, `RATING_UNAUTHORIZED`, `MATCH_EVENT_UNAUTHORIZED`, `ORDER_UNAUTHORIZED`, `DELIVERY_UNAUTHORIZED` | Wrong role, or not the owner or party | Permanent, except the plain role gates ("Only farmers can ...") which are retried |
| `CROP_VALIDATION`, `TRIP_VALIDATION`, `DELIVERY_VALIDATION` | Bad field values | Permanent |
| `CROP_PROFILE_*`, `TRIP_PROFILE_*`, `ORDER_PROFILE_*`, `DELIVERY_PROFILE_*` (`UNAVAILABLE`, `INCOMPLETE`) | The user's profile could not be read or is missing data | Retried. An `*_INCOMPLETE` is shown once, when the retries run out ("Not sent yet: your profile has no name"; a delivery's text names no one), once per entity while the app runs, and the operation stays queued; a profile edit that saves a name sends it again, otherwise Retry in the sync sheet |
| `CROP_CONTACT_IN_TEXT`, `TRIP_CONTACT_IN_TEXT`, `AUTH_027`, the drop-off note's code | A phone number in text buyers read | Permanent, local change undone; writes a `CONTACT_IN_TEXT_REFUSED` fraud signal (weight 5) |
| `ORDER_*` (all but `ORDER_KYC_REQUIRED` and `ORDER_PROFILE_*`) | Order refused | Permanent, local order put back |
| `ORDER_KYC_REQUIRED` | Buyer must verify identity | Rejected, order put back, user asked to verify |
| `AUTH_040`, `AUTH_041` | Payment needs a recent password or Fayda login | Held until re-login |
| `APP_UPDATE_REQUIRED` | App build below the minimum | Order operation: permanent; other operations: held |
| `FRAUD_DUPLICATE_LISTING`, `FRAUD_VELOCITY_EXCEEDED`, `FRAUD_*` | Fraud checks | Permanent; the first one is shown to the user |
| `DELIVERY_CANCEL_NOT_ALLOWED`, `DELIVERY_DISPUTE_REFUSED`, `DELIVERY_DISPUTE_EXPIRED`, `DELIVERY_CODE_*`, `DELIVERY_NONCE_MISSING`, `DELIVERY_GPS_PROXIMITY`, `DELIVERY_ALREADY_CANCELLED` | Delivery step refused | Permanent, local delivery put back |
| `DELIVERY_DISPUTE_RETRY` | Dispute could not be recorded now | Retried |
| `TRIP_TERMINAL_STATE`, `TRIP_ALREADY_CANCELLED` | Trip already finished | Permanent, local trip put back |
| `MESSAGE_CONTACT_LOCKED` | Chat not open | Permanent, local message removed |
| `LOCATION_VALIDATION`, `LOCATION_NOT_TRUCKER`, `LOCATION_SHARING_ENDED`, `LOCATION_RATE_LIMITED`, `LOCATION_STALE` | Location point refused | Permanent, not announced |
| `DELIVERY_PHOTO_*` | Handoff photo refused | Permanent, not announced. `DELIVERY_PHOTO_MISSING` while the phone still keeps the file: uploaded once more under a new key first |
| `RATING_FORBIDDEN` | Not the buyer's order, not delivered yet, or in dispute | Permanent, the local rating removed; the in-dispute and not-delivered refusals have their own text. The not-delivered refusal is retried and the rating kept instead while the phone holds that the order is or is about to be delivered (its confirm saved there or still on its way, or the order reading delivered) |
| `CHECKIN_VALIDATION`, `CHECKIN_NOT_PARTY`, `CHECKIN_TOO_EARLY`, `CHECKIN_TOO_FAR`, `CHECKIN_NOT_OPEN`, `CHECKIN_TOO_LATE` | Check-in refused | Permanent |
| `USER_PROFILE_VALIDATION` | Bad profile edit | Permanent; the phone reloads the profile from the server |
| `*_UNAVAILABLE` (`MESSAGE_`, `RATING_`, `INTENT_`, `USER_PROFILE_`, `MATCH_EVENT_`) | Feature not configured on this environment | Retried |

The per-entity codes are documented in the chapters for listings, trips, orders, deliveries and escrow.

Sources: server/src/Functions/SyncFunction.cs (refusal messages), server/src/Helpers/LocationPingRules.cs, server/src/Helpers/PickupJudgement.cs (refusal codes), server/src/Helpers/OrderAppBuildGate.cs, server/src/Helpers/StepUpPolicy.cs, server/src/Services/FraudDetectionService.cs (signal weights), mobile/lib/core/sync/sync_executor.dart (_isPermanentRejection, _revertsLocalChange, _unannouncedEntityTypes), specs/contracts/sync-protocol.md (Retry Logic)

### 6.3 Minimum app build for orders

Every request from the app carries an `X-App-Build` header (the current app sends build 3). With `MIN_ORDER_APP_BUILD` above 0, an `order` operation from a lower or unreadable build is refused before anything is read: `APP_UPDATE_REQUIRED: This version of the app is too old for orders. Update WeredaConnect to continue.` (or `ORDER_VALIDATION:` with the same text when no build is readable). No key is stored and no fraud signal written. Other entity types are never gated.

| Setting | dev | staging | prod |
|---|---|---|---|
| `MIN_ORDER_APP_BUILD` | 3 | 3 | 3 |
| `COMMITMENTS_ENABLED` | on | off | off |
| `PICKUP_CLASSIFICATION_ENABLED` | off | off | off |
| `DROPOFF_CLASSIFICATION_ENABLED` | off | off | off |

Sources: server/src/Helpers/OrderAppBuildGate.cs, mobile/lib/core/network/api_config.dart (appBuild), infra/lib/config/environments.ts, infra/lib/stacks/api-stack.ts (SyncFunction environment)

## 7. Bringing other people's changes down (pull)

The queue only uploads. Each kind of data is brought down by its own read. Mobile stores the results on the phone; web reads the server every time.

| Data | Request | Paging | How often |
|---|---|---|---|
| Market listings (for buyers) | `GET /crops?status=available` | 50 per page, follows `nextToken` to the end | At most once per 30 seconds |
| Open trips (for buyers) | `GET /trips?status=open` | Same | Same |
| A farmer's own listings | `GET /crops?farmerId=` (every status but deleted) | Same | Same; also removes listings deleted on another device |
| A trucker's own trips | `GET /trips?truckerId=` | Same | Same |
| Deliveries | `GET /deliveries` with `farmerId`, `mine=true` and `truckerId`, merged | Same | Same |
| Orders | `GET /orders` by the user's role field | Same | Same |
| One order | `GET /orders/{id}` | n/a | On demand; skipped while a local change of that order waits |
| Messages | `GET /messages?since=` | Cursor is the last message time | Every 60 seconds while the app is open (chapter 10) |
| Notifications | `GET /notifications?since=` | Cursor from the server; up to 5 pages of 50 | At most every 30 seconds (chapter 10) |

Listings, trips, orders and deliveries are full re-reads (no change cursor). When a server row is stored, the phone never replaces a newer local version with an older server one, and never overwrites a row that still has a change waiting in the queue (server wins once the queue is clear).

Sources: mobile/lib/core/sync/marketplace_sync.dart, mobile/lib/core/sync/isar_marketplace_sync.dart (_minRefreshInterval, pull methods)

### 7.1 Wire format notes for debugging data

| Item | Format |
|---|---|
| Order status on `/sync` and in the orders table | snake_case: `pending_payment`, `payment_submitted`, `pickup_confirmed`, `in_transit`, `payment_failed`, `dispute_resolved`. The app's own names are camelCase and are converted at the edge |
| Delivery status | camelCase: `pending`, `pickedUp`, `inTransit`, `delivered`, `disputed`, `cancelled` |
| Trip status | `open`, `matched`, `inTransit`, `delivered`, `cancelled` |
| A deleted crop listing | Has `deletedAt`, or status `deleted`; the app removes such a row |
| Numbers in `serverData` | JSON numbers, as `GET` returns them |
| Idempotency key in the sync metadata table | Always starts with the caller's user id |
| Message conversation id | `{contextType}:{contextId}:{lowId}:{highId}` |
| Client-only keys | Keys in the phone's stored data that start with `_` are never sent |

Sources: mobile/lib/core/models/order_status_wire.dart, server/src/Functions/SyncFunction.cs (DeliveryTransitions, ValidTransitions), mobile/lib/core/models/crop_status_wire.dart (isDeletedCropRow), mobile/lib/core/sync/sync_executor.dart (wireOperationData)

## 8. Limits, rate limits and abuse flags

| Limit | Value | Where |
|---|---|---|
| Operations per request | 50 | server/src/Functions/SyncFunction.cs |
| Requests per user | 60 per minute (fixed window from the first request); then `429 SYNC_RATE_LIMITED` for the rest of the minute | server/src/RateLimiting/RateLimitService.cs (MaxSyncPerMinute) |
| Phone queue size | 1000 operations | mobile/lib/core/sync/sync_queue.dart |
| Idempotency key life | 7 days | server/src/Data/SyncMetadataRepository.cs |
| Location fixes | 20 per trip per UTC hour | server/src/Helpers/LocationPingRules.cs |
| Sync function | 30 s timeout, at most 10 running at once | infra/lib/stacks/api-stack.ts |

Every request counts against the rate limit, even one full of invalid operations. The web application firewall construct in the code is not attached to the API.

Fraud signals written by sync itself (review flags unless noted):

| Signal | When | Weight |
|---|---|---|
| `ROLE_FORBIDDEN` | An operation for another user (for example a message with someone else as sender) | 25 |
| `CONTACT_IN_TEXT_REFUSED` | A change refused for a phone number in text | 5 |
| `STALE_VERSION_BURST` | 10 or more update or delete conflicts in one batch | 0 |
| `CHAT_CONTACT_BEFORE_DELIVERY` | Phone number in chat before delivery (chapter 10) | 0 |

Signals of the same user and type are held to one row per UTC hour.

Sources: server/src/Functions/SyncFunction.cs (RecordContactInTextRefusalAsync, StaleVersionBurstThreshold), server/src/Services/FraudDetectionService.cs (weights), infra/lib/constructs/waf-construct.ts (draft header), server/src/Functions/SyncFunction.AbuseFlags.cs

## 9. Data on the phone

### 9.1 Data usage

- Settings has a "Data Saver Mode" switch ("Reduce data usage"). It is saved on the phone, but nothing in the app reads it: today it changes no behaviour.
- Settings, Data Usage shows bytes downloaded and uploaded by this account to WeredaConnect servers from this device, since a "tracking since" date, with a Reset. Sign-in traffic is not counted. Each account on a shared phone has its own counters.
- There is no "sync on Wi-Fi only" option and no compression of sync requests in code.

Photos on a poor network:

| Photo | Prepared on the phone | Upload rule |
|---|---|---|
| Crop listing photos | Up to 4, longest edge 1600 px, JPEG quality 85 | Uploaded at sync time before the listing is sent. If an upload fails, the listing waits in the queue (no retry used) and buyers never see it without photos |
| Handoff photos | Width 800 px, WebP at quality 75, then 60, then 45 until under 200 KB | Sent as `delivery_photo` operations; a refused one is dropped without notice (the handoff did not need it) |
| Appeal photo | Up to 200 KB | Needs a connection |

Sources: mobile/lib/shared/providers/settings_provider.dart (dataSaverEnabled), mobile/lib/screens/settings_screen.dart, mobile/lib/core/network/data_usage_tracker.dart, mobile/lib/shared/l10n/app_en.arb (dataUsageScopeNote), mobile/lib/features/crop_listing/domain/crop_photos.dart, mobile/lib/features/delivery_verification/data/delivery_constants.dart, mobile/lib/features/reputation/data/reputation_repository.dart (maxPhotoBytes)

### 9.2 Local data security

| Item | State in code |
|---|---|
| Login tokens | Android secure storage (Keystore backed) |
| Offline sign-in | The password is kept only as a PBKDF2 hash (100,000 iterations, 32-byte salt) in secure storage. An offline session older than 48 hours needs an online sign-in. After a wrong password: lockout of 1 min, then 5 min, 15 min, 1 hour; at 5 failures the cached credentials are erased and the user must sign in online |
| Phone database (Isar) | Isar 3.1 has no built-in encryption. A 256-bit key is created and kept in secure storage with an integrity tag, and a field encryptor (AES-256-GCM) is set up with it, but no repository calls it today, so the records in the phone database are stored without encryption |
| Key integrity | If the stored key fails its check, the database key is wiped and the user goes through sign-in again |
| Counterpart phone numbers | Numbers cached by older app versions on listings, trips and messages are removed at start |
| App lock | Device unlock (fingerprint or PIN) on cold start after auto-login and after more than 5 minutes in the background; on by default where the device supports it |
| Certificate pinning | Android: always on in every environment. The app trusts only the Amazon Trust Services root certificates, so a proxy or other certificate authority is refused. A refused connection is reported as a secure connection failure, not as "no internet". Web: the browser handles certificates |
| Web | No local database. The browser keeps the login tokens and the signed-in user's own profile (id, phone number, name, role, woreda, company name, Fayda status) in browser storage, so a reload stays signed in. A session older than 48 hours needs a new online sign-in. No other user's data is stored |

Sources: mobile/lib/core/auth/offline_auth_cache.dart (_pbkdf2Iterations, _lockoutTiers, _permanentLockoutThreshold, _offlineSessionTtl), mobile/lib/core/auth/offline_auth_cache_web.dart, mobile/lib/core/database/isar_service.dart (initialize, KeyIntegrityFailure), mobile/lib/core/database/field_encryptor.dart, mobile/lib/core/database/contact_phone_purge.dart, mobile/lib/core/security/app_lock_service.dart (backgroundTimeout), mobile/lib/core/network/cert_pinning_io.dart, mobile/lib/core/network/api_client.dart (enableCertPinning, _handleError)

## 10. Admin FAQ and troubleshooting

**"My listing did not save."**
Ask whether it shows as waiting. If the phone says "waiting to be sent", it has not reached the server yet: the phone was offline, or the photos have not uploaded (a listing waits for its photos). It goes by itself on the next connection, or the user can tap "Send now". If it says "could not be sent", the server refused it. The most common causes are a phone number in the description, place or woreda (`CROP_CONTACT_IN_TEXT`), a reputation restriction, or a fraud check (`FRAUD_DUPLICATE_LISTING`, `FRAUD_VELOCITY_EXCEEDED`). In these cases the app undoes the change and tells the user why. If you see no listing on the server and nothing waiting on the phone, ask whether they logged out: logging out deletes unsent changes after a warning.

**"The app shows a 'Data Updated' message."**
That is a conflict: the same record was changed elsewhere first (another phone, the web app, another party, or the system). The server's version was kept and the phone now shows it. Nothing needs fixing. If the user's change still matters, they make it again on the updated record.

**"My change keeps coming back to the old value."**
The server refused it for good and the phone put the record back. Ask what message they saw; the code in section 6.2 tells you why.

**"The farmer accepted the order but the buyer does not see it."**
The farmer's accept travels in the farmer's queue. Until the farmer's phone syncs, the server does not know. Once it does, the buyer gets a notification and their next order pull shows it (at most every 30 seconds while they look).

**"A user on an old app cannot do anything with orders."**
Order operations from builds below `MIN_ORDER_APP_BUILD` (3 everywhere) are refused with `APP_UPDATE_REQUIRED`. The user must update the app. Other changes are kept on the phone until they update.

**"A user gets 'Too many sync requests'."**
More than 60 sync requests in one minute. It clears after the minute; the app waits and tries again on its own.

**"A user can no longer sync at all."**
Check the account: a suspended account gets `403 AUTH_025` and is signed out; a deleting or deleted account gets `410 ACCOUNT_004`. Their changes stay on the phone and are not applied.

**"The same order was charged or changed twice?"**
Retries cannot apply a change twice: each change has one idempotency key, kept for 7 days. A second send with the same key is answered `duplicate`.

**"Does the Data Saver switch help my user?"**
Not today. It is stored but changes nothing. To reduce data, the app already re-reads lists at most every 30 seconds and polls chat once a minute only while open.

**"Is the user's data encrypted on the phone?"**
Login tokens and the offline password hash are in Android secure storage. The rest of the phone database is not encrypted in the current code (section 9.2).
