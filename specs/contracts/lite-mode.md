# Lite Mode Contract (no Fayda, no escrow, meet-and-talk marketplace)

## Version
1.1.7

## Parties
- **Mobile / Web** (client): built with the compile-time define `LITE=true`. Mobile and web are a platform pair and ship together.
- **Backend** (server): the flags below, read from Lambda environment variables.
- **Infrastructure**: sets the flags on the dev environment on the `release/lite` branch, leaves the money and Fayda Lambdas, routes, schedules and alarms out.
- **Admin**: hides the money pages.

## Why

Lite is a reduced release, built on the long-lived `release/lite` branch (owner decision 2026-12-25). Farmers list crops, truckers list trips, buyers see all of both and keep intent matching. A buyer sends a request, then calls or chats. The deal and the money happen off the platform, which holds nothing and verifies no identity.

This file is the single place that says how Lite differs. It overrides the contracts listed under "Overrides" only where it says so, and only when the flags are set. With the flags at their defaults every other contract holds unchanged, so `main` behaves as before. The other contract files are deliberately left untouched on `release/lite` to keep merges from `main` clean.

## Flags

| Flag (server env var) | Default | Lite value | Effect |
|---|---|---|---|
| `PAYMENTS_ENABLED` | `true` | `false` | Everything under "Requests", "Contact", "Chat" and "Abuse controls" below. "Lite mode" on the server means this flag is `false`. |
| `FAYDA_REQUIRED` | `true` | `false` | Registration without a Fayda token. |
| `COMMITMENTS_ENABLED` | existing | `false` | Off in Lite. The server does not rely on the variable: while `PAYMENTS_ENABLED=false` it treats commitments as off whatever `COMMITMENTS_ENABLED` says (1.1.2), in `/sync` and in the order cron. So a trucker's trip cancel or delete never moves an order of the full app to `awaiting_transport`, no `handoff_check_in` is taken, and the commitment walk and deadline repair do nothing. |

Client: one compile-time define, `--dart-define=LITE=true`, read in `mobile/lib/core/config/environment.dart`. It is independent of `ENVIRONMENT`, and it forces the Telebirr UI off whatever `ENVIRONMENT` and `TELEBIRR_LIVE` say.

Not deployed in Lite: `FaydaVerifyFunction`, `EscrowFunction`, `TelebirrWebhookFunction`, `EscrowCronFunction`, their routes and schedules. The escrow tables stay (account deletion reads them at startup); they stay empty.

## Role visibility (unchanged, CRITICAL)

- A farmer sees only their own crops. A trucker sees only their own trips. A buyer sees all crops and all trips.
- Only a buyer starts contact. Farmers and truckers never reach each other, and a farmer still cannot see trips.

## Overrides

`auth-api.md`, `order-lifecycle.md`, `sync-protocol.md`, `messaging.md`, `crop-listing-api.md`, `trip-listing-api.md`, `notifications-api.md`, `account-deletion.md`, `delivery-verification-api.md`, `rating-api.md`, `listing-report-api.md`, `admin-manual-api.md`.

Manuals and API reference (1.1.4). The chapters under `docs/manual/user` and `docs/manual/admin`, and the OpenAPI file and endpoint tables under `docs/manual/api`, describe the full app and are left as they are on `release/lite`, like the contract files. One exception: the admin routes and pages the 2027-01-01 audit changed (listing takedown, the users list, the money routes' `404`, `verify`) carry a Lite note in the admin manual and the OpenAPI file, and the users list row of the endpoint table is updated. Lite is described in `docs/manual/lite/` (a user guide, an admin guide and the API differences). The server still answers `GET /admin/manual/{slug}` with the full-app manual; the Lite admin build leaves the Manual page out (`admin-manual-api.md` "Client rules" does not hold there), and the Lite app hides Profile > Help, because neither shows the Lite guides yet.

---

## 1. Registration (`FAYDA_REQUIRED=false`)

- `POST /auth/register` no longer needs `faydaVerificationToken`. A token that is sent is ignored: it is not validated, not burned, and no Fayda field is written.
- The phone is always proven by the SMS code: the answer is `202` with `otpRequired`, then `POST /auth/verify-otp` (and `/auth/resend-otp`), as today for a Fayda phone that does not match.
- On the dev environment no SMS is sent and the code is fixed (1.1.4, text only): the Infrastructure sets `DEV_OTP_BYPASS=true` and `SMS_ENABLED=false` on dev, in Lite as in the full app, so the code `123456` is accepted there. The production bypass guard refuses `DEV_OTP_BYPASS` in prod. Whether dev stays a tester trial or opens to real users is an owner decision (`TASK.md`, LITE-01).
- The per-IP registration cap is 30 an hour, where `auth-api.md` says 10 (1.1.4, text only; the code has used 30 since 1.0.0): mobile carriers put many phones behind one address and there is no Fayda check to slow a sign-up. The other registration limits of `auth-api.md` are unchanged.
- A non-empty name is required (`AUTH_021` is not returned; a missing name is a validation error on the name field). Crop, trip and request creation still refuse a profile without a name.
- The trucker's driving licence is not asked for by the client. The server never received it.
- The `/auth/fayda-*` and `/user/fayda-*` routes do not exist. No response tells the client to verify with Fayda: no `ORDER_KYC_REQUIRED`, no Fayda step-up (`AUTH_041`). The password step-up (`AUTH_040`) is unchanged.
- User rows keep their Fayda attributes, always empty, so a later move to the full app needs no reshaping.

## 2. Requests (orders without money)

A request is an `order` row, written through `/sync` as today. Statuses used in Lite:

```
created → accepted | rejected | cancelled
accepted → settled | cancelled
```

| Transition | Who | Notes |
|---|---|---|
| create (`created`) | Buyer | No `tripId`: refused with `ORDER_TRIP_NOT_ALLOWED`. Commission is 0, `orderTotal` = quantity x price. Other create rules unchanged (buyer role, named profile, listing exists and is active, risk tier not CRITICAL, counterparty not restricted). A request to a suspended farmer is refused whatever `reputationPenalties` says (1.1.3, section 7). Refused with `ORDER_BLOCKED` when the farmer has blocked the buyer, and with `ORDER_RATE_LIMITED` past 20 requests per buyer per UTC day (1.1.0). |
| `created → accepted` | Farmer | Reserves no stock. The farmer edits the listing quantity or closes the listing. |
| `created → rejected` | Farmer | `rejectionReason` as today. |
| `created → cancelled` | Buyer | `cancelReason: buyer_withdrew` when none is sent, `cancelledBy: buyer`. |
| `accepted → settled` | Buyer or farmer | Means "we completed the deal". Sets `settledAt`. No money moves. |
| `accepted → cancelled` | Buyer or farmer | `cancelledBy` says who, `faultParty: none`. No pickup-deadline check, no transport-failure path, no reputation penalty. |

- Any other status sent by a client (`pending_payment`, `payment_submitted`, `pickup_confirmed`, `in_transit`, `delivered`, and the system-only ones) is refused with `ORDER_STATUS_NOT_AVAILABLE`.
- `farmerResponse` commands from the client are translated to the plain status write, as with commitments off today.
- Expiry (hourly order cron):
  - a `created` request the farmer has not answered for 7 days moves to `cancelled`, `cancelReason: request_expired`, `cancelledBy: system`;
  - an `accepted` request nobody completed or cancelled for 14 days moves to `cancelled`, `cancelReason: request_closed_unconfirmed`, `cancelledBy: system`.
  - The 24 hour unpaid auto-cancel does not run. Both codes join the reserved `cancelReason` list.
  - A request whose cancel fails is logged (`LITE_REQUEST_EXPIRY_FAILED`, the order id only), counted in the run's `failed` field, and taken again by the next run; the rest of the run goes on (1.1.2).
- Nothing blocks deletion: no request status blocks deleting a listing or an account. Account deletion cancels the user's `created` and `accepted` requests (`cancelReason: account_deleted`, `cancelledBy: system`).
- Deliveries: a `delivery` create or update through `/sync` is refused with `DELIVERY_NOT_AVAILABLE`. No QR, no live trip, no dispute.
- Ratings: allowed on a `settled` request, buyer and farmer rate each other. Truckers are not part of a request and cannot be rated in Lite. An account gives at most 10 ratings per UTC day (`RATING_RATE_LIMITED`, section 9, 1.1.6).
  - Reading a rating (audit 2027-01-01, overrides the "Read rules" of `rating-api.md`): `GET /ratings/{id}` answers the rating's two sides, the rater and the ratee, whatever their role. So the farmer reads the rating they gave a buyer (the app's "already rated" check) and the buyer reads the one they received. A buyer still reads any rating of a farmer or trucker; everyone else gets `403 RATING_FORBIDDEN`.
  - Listing the ratings a buyer received (`GET /ratings?rateeId=<buyer>`): only that buyer, who may also pass `rateeRole=buyer` for their own id. The rule is held on the ratings themselves too: a list of someone else's id never returns, or counts in the summary, a rating whose `rateeRole` is `buyer`, even when the server finds no users row for that id. Another buyer gets an empty list and `{ "average": 0, "count": 0 }` with no read of the ratings (the answer `rating-api.md` already documents for a buyer ratee). A farmer or trucker is refused with `403 RATING_FORBIDDEN`, as for any other user's ratings (`rating-api.md` invariant 8). Showing a buyer's stars to the farmer who received their request is not built: it needs an owner decision and a client screen.
- Money fields on the order row (`commission`, payment and escrow fields) stay in the shape of the full app, empty or 0.
- Orders of the full app (1.1.1): Lite runs on tables that may hold orders the full app took money for (a money status, `paymentVerifiedAt`, `paymentSubmittedAt`, `cbeTransactionId`, or any Telebirr or escrow field). Lite never moves such a row: a status write on it is refused with `ORDER_STATUS_NOT_AVAILABLE`, the expiry cron skips it, and it still blocks listing and account deletion as in the full app. A `settled` one can still be rated. Clients show it read-only with a neutral note.
- Unpaid orders of the full app (1.1.2): a row that stopped at `pending_payment` or `payment_failed` and carries neither `paymentVerifiedAt` nor an escrow field never took money. Its buyer may cancel it (`status: cancelled`; `cancelledBy: buyer`, `cancelReason: buyer_withdrew` when none is sent; every other field of the payload is ignored), and a Lite account deletion cancels it (`cancelReason: account_deleted`) under the full app's rule for these two statuses (a buyer's `payment_failed` order with a payment reference still blocks until the buyer cancels it). Nothing else moves it: any other status, any other writer and the expiry cron are refused or skip it as above. With `paymentVerifiedAt`, or in `payment_submitted`, `funded` or any later status, the row stays untouchable.
- A request cannot ask for more than the listing holds (`ORDER_VALIDATION`), as in the full app.

## 3. Contact reveal (new)

Listing responses never carry a phone number, in Lite as in the full app. A buyer asks for one number at a time:

```
POST /contact/reveal            (authenticated, buyer role)
{ "listingType": "crop" | "trip", "listingId": "..." }

200 { "listingType": "crop", "listingId": "...", "ownerId": "...", "displayName": "...", "phone": "+2519..." }
```

| Case | Status | Code |
|---|---|---|
| No signed-in caller | 401 | `UNAUTHORIZED` |
| The body names no `crop` or `trip`, or no listing id (permanent, do not retry) | 400 | `CONTACT_VALIDATION` |
| More calls than the per-user, per-minute limiter shared with `/sync` allows (retry after a minute) | 429 | `SYNC_RATE_LIMITED` |
| Caller's account is being deleted or is deleted | 410 | `ACCOUNT_004` |
| Caller's account is suspended | 403 | `AUTH_025` |
| Caller is not a buyer, or owns the listing | 403 | `CONTACT_FORBIDDEN` |
| Caller's risk tier is CRITICAL (1.1.2) | 403 | `FRAUD_ACCOUNT_HELD` |
| Listing missing, deleted or not active, or its owner is suspended or restricted (1.1.2) | 404 | `CONTACT_NOT_FOUND` |
| Owner has blocked the caller | 403 | `CONTACT_BLOCKED` |
| More than 30 different listings today (UTC) | 429 | `CONTACT_RATE_LIMITED` |
| A table could not be read, or the audit row could not be written (no number is returned; retry later) | 503 | `CONTACT_UNAVAILABLE` |
| `PAYMENTS_ENABLED=true` | 404 | route answers as not found |

The rows from `UNAUTHORIZED` to `AUTH_025` and the `503` were added to this table in 1.1.4 (text only; the route has answered this way since 1.1.0).

- Asking again for a listing already revealed the same day costs no quota.
- Every reveal that returns a number writes a transaction-audit row `contact_revealed` (buyer id, listing type and id, owner id, no phone). A reveal that cannot be audited returns no number.
- Needs a connection. The client keeps the revealed number on the device for that listing only, so the Call button works offline afterwards. The startup purge of other users' phones still runs in Lite: it clears numbers that older full-app versions cached in message, listing and trip rows (Lite installs over the full app) and never touches the revealed numbers.
- On a request, the buyer and the farmer each get the other's phone on the order response only while it is `accepted` or `settled` (1.1.0): the farmer's accept is the consent. Before that the buyer uses the reveal call on the listing, which is counted and audited, so a request is never a way around the reveal quota. No phone is returned when either party has blocked the other.
- The reveal route sits behind the same per-user, per-minute limiter as `/sync`.
- A reveal needs the listing to be active. So does the first message a buyer sends on a crop or trip thread; the owner's replies and later messages on an existing thread are not affected.

## 4. Chat

`messaging.md` holds, with these changes when `PAYMENTS_ENABLED=false`:

- **crop** and **trip** threads are open. A message is accepted when:
  - the sender is a buyer, the recipient is the listing's owner, and the sender does not own the listing (the buyer starts); or
  - the sender is the listing's owner and the recipient has already sent a message in this same conversation (the owner replies). The server records who opened a conversation when the buyer's first message arrives and answers from that record (1.1.2): `createdAt` is the sender's phone clock, so the rule never depends on where a message sorts in the thread.
  - Anything else is `MESSAGE_FORBIDDEN`. So a farmer cannot write on another farmer's listing, nor a trucker on another trucker's, and farmers and truckers cannot write to each other.
- **order** threads are open from `created` between the buyer and the farmer, and stay open until the request is `rejected` or `cancelled`. A `settled` request keeps its thread open.
- **delivery** threads take no new message.
- A message that holds a phone number is stored as sent. No `CHAT_CONTACT_BEFORE_DELIVERY` flag is written.
- Listing, trip, profile and note text may hold a phone number: the `*_CONTACT_IN_TEXT` refusals and the `CONTACT_IN_TEXT_REFUSED` signal are off.

## 5. Abuse controls (new)

- **Message cap**: at most 200 messages per sender per UTC day, and a buyer may open at most 20 new crop or trip conversations per UTC day. More are refused with `MESSAGE_RATE_LIMITED` (permanent for that operation; the client removes its local copy and says why, as for `MESSAGE_CONTACT_LOCKED`).
- **Block user**: sync entity `user_block`, `entityId` = the blocked user's id, actions `create` and `delete`. Stored on the blocker's user row (`blockedUserIds`, at most 200). `GET /user/profile` returns the caller's own list. A message to a user who blocked the sender is refused with `MESSAGE_BLOCKED` (same client handling); a reveal on their listing answers `CONTACT_BLOCKED`. The blocked user is not told who blocked them beyond that refusal.
- **Listing takedown** (1.1.3, admin): `POST /admin/listing-reports/{listingId}/review` also takes `"takeDown": true`, only with `"decision": "actioned"` and only for a listing that has a report (`crop` or `trip`, never `user`). The server takes the listing off the market the way its owner would, then decides the open reports as before:
  - a crop is soft-deleted (`status: deleted`, `deletedAt`); an `open` trip is cancelled (`status: cancelled`, `cancelReason: admin_takedown`). Every read that hides a deleted crop or a cancelled trip hides it: browse, detail, match, reveal, a buyer's first message, a new request. The owner cannot put it back; they can post a new listing.
  - The answer gains `takenDown`: `true` when this call took it down, `false` when the listing was already gone or no longer active (the reports are still decided).
  - One transaction-audit row per takedown, written before the listing: `transactionId = listing-report-{listingId}`, `entityType = crop | trip`, `action = listing_taken_down`, metadata `ownerId`, the status it had, and the note. Without the audit table nothing is taken down (`503 ADMIN_004`).
  - `409 ADMIN_023`, nothing written and no report decided: a crop that an order of the full app still depends on (section 2, 1.1.1), or a trip that is `matched` or `in_transit`.
  - `400 ADMIN_005`: `takeDown` with `dismissed`, for a user report, for a listing nobody reported, or with `PAYMENTS_ENABLED=true` (the full app has no takedown).
  - The owner is not notified, and their account is not touched; suspending stays on the user page.
- **Report user**: the `listing_report` entity (`listing-report-api.md`) also takes `listingType: "user"`, `listingId` = the reported user's id, same reason codes, same daily limit, same admin queue. Any role may send it, but only about a user who has sent them a message or a request. Buyers keep reporting listings as today.

## 6. Notifications

- The farmer is told when a request arrives (the order row's INSERT; the orders stream delivers INSERT as well as MODIFY in Lite) and when a pending request is cancelled or expires.
- The buyer is told when the farmer accepts or rejects, and when the request is completed, cancelled or expires.
- Texts speak of a request, never of payment, payout, refund, escrow or a dispute window. Payment, payout, refund and dispute notification types are never written.

## 7. What goes quiet

KYC and Fayda step-up checks, payer and payment fraud rules, clean-delivery credits, conduct stamps, and every reputation event: the reputation stream writes nothing in Lite (1.1.0), because a `settled` request moves no money and two accounts could trade completions for credit. Listing, velocity, price, role probing and listing-report rules still run. A CRITICAL risk tier still blocks new listings, trips and requests.

Holds that stay (1.1.2). The two holds a request respects also cover the other ways to reach an owner:

- A buyer whose risk tier is CRITICAL cannot reveal a phone (`403 FRAUD_ACCOUNT_HELD`, no quota spent, no audit row) and cannot open a new crop or trip conversation (the message is refused with `FRAUD_ACCOUNT_HELD`, nothing stored, no cap counted). Conversations that already exist and request threads go on.
- The phone of an owner who is restricted (`reputationPenalties` on, as for a request) is not revealed: the reveal answers `404 CONTACT_NOT_FOUND`, the same as for a missing listing, so the answer never says why. A suspended owner already answered this way.

A suspended owner (1.1.3). An admin suspension is the sanction Lite has, so it works whatever `reputationPenalties` says:

- The suspended user's active crops (`available`, `reserved`) and trips (`open`, `matched`) leave the buyers' browse (`GET /crops`, `GET /trips`) and the matches (`GET /match`) in the same admin request, and come back with an unsuspend. The admin Lambda stamps the stored owner tier on those rows (`ownerTier: restricted`, then `good`), at most 200 rows a role; in Lite the three reads always leave out a row stamped `restricted`. The stamp is never sent to a client. A copy that fails leaves the suspension in place, is logged (`LITE_SUSPENSION_COPY_FAILED`) and is flagged in the admin answer (`listingsLeft: true` next to the message, on `POST /admin/users/{id}/action` and on a Fraud Review reject; absent otherwise); the same action again writes it. The admin app warns on the flag and offers the action again, and the user page of a suspended user has "Hide listings again", which sends `suspend` once more without ending the suspension (the stored reason is kept). A user suspended before 1.1.3 is stamped that way. Nothing retries a failed copy on its own.
- A new request to a suspended farmer is refused with the text the full app uses for a restricted counterparty (`REPUTATION_RESTRICTED: counterparty: ...`), nothing written.
- A buyer's first message on a suspended owner's crop or trip is refused with `SYNC_VALIDATION: This listing is no longer available.` (permanent, nothing stored, no cap counted). Conversations that already exist and request threads go on, as for a CRITICAL buyer.
- The reveal already answers `404 CONTACT_NOT_FOUND`. `GET /crops/{id}` and `GET /trips/{id}` still answer for a buyer who holds the id.

## 8. Admin (1.1.3)

- The money routes do not exist while `PAYMENTS_ENABLED=false`, in one of two ways (corrected in 1.1.5). The Lite stack does not deploy `/admin/escrows*`, `/admin/disputes*`, `/admin/payouts*`, `/admin/payments*` and `/admin/analytics/revenue` (any method): API Gateway answers its own `404` with the body `{"message":"Not Found"}`, no error code, and the admin Lambda is never called. The Lambda refuses the same routes with `404 ADMIN_002` as a second guard, which a caller sees only if a stack routes them. The stack still routes every admin action on an order (`POST /admin/orders/{orderId}/{action}`: commission change, pickup re-open, no-show re-open, drop-off extension) and on a delivery (`POST /admin/deliveries/{id}/{action}`), and the Lambda answers an admin `404 ADMIN_002` for them before anything is read or written. So no commission is ever set on a request and no order or delivery of the full app is moved. The read-only monitors stay (`/admin/transactions`, `/admin/orders/queue`, the delivery trail, the audit log).
- The user action `verify` is refused (`400 ADMIN_009`) while `FAYDA_REQUIRED=false`: no Lite write sets a Fayda attribute.
- `GET /admin/users` fills its page: the server reads on until `limit` users matched or the table ended, at most 10 reads of 200 rows a request, and answers `nextToken` while users remain. A page may be short or empty with a `nextToken` (the reads ran out); the caller asks again. `search` ignores case, matches the name or the phone, matches a phone by its digits without a leading 0 (`0900100003` finds `+251900100003`), and matches a whole user id. A `nextToken` that cannot be read is `400 ADMIN_005`. The envelope (`users`, `nextToken`, `total` = users on this page) is unchanged, and this route behaves the same in the full app.

## 9. Server hardening (audit 2027-01-01)

These rules hold with or without the Lite flags. They are written here because the other contract files stay untouched on `release/lite`; they amend `auth-api.md`, `trip-listing-api.md`, `crop-listing-api.md`, `messaging.md`, `match-events.md`, `rating-api.md` and `sync-protocol.md` and move there when the branch is merged.

- **`POST /auth/verify-otp` is under the login lockout** (`auth-api.md`, Rate Limiting): it checks a password, so it uses the same counter as `/auth/login`. A locked phone answers `403 AUTH_015` with `retryAfterSeconds` before the password or the code is looked at; a wrong password counts as a failed login and the third one answers `403 AUTH_015`; a full success clears the counter. A deleted account (deletion `cognito_pending` or `completed`) answers `401 AUTH_014` and a suspended one `403 AUTH_025`, with no tokens.
- **Wrong reset codes have their own counter** (`auth-api.md`): 3 per phone per 5 minutes, apart from the `verify-otp` code attempts. Wrong `reset-password` codes refuse `forgot-password` and `reset-password` for that phone for the window and no longer refuse its `verify-otp`.
- **Trip numbers** (`trip-listing-api.md` rules 3 and 4): `capacity` and `pricePerQuintal` must be a finite number (a JSON number, or a string holding one) on create and on update. `NaN`, `Infinity` and any other text are refused with `TRIP_VALIDATION: <field> must be a number.` (`<field> is required and must be a number.` on create) and nothing is written. A row stored before this rule reads as `0` on `GET /trips` and `GET /trips/{id}` and never fails the read.
- **Listing text lengths**, on `/sync` create and update, refused with `TRIP_VALIDATION` or `CROP_VALIDATION: <field> must not exceed <n> characters.`: trip `vehiclePlate` 30, `vehicleDescription` 500, `matchedListings` 4,000 (as JSON text); crop `locationName` 100, `listingId` 100, `audioNoteRef` 500. The apps' forms do not enforce these yet.
- **Message `createdAt`** (`messaging.md`): stored as UTC round-trip text (`yyyy-MM-ddTHH:mm:ss.fffffffZ`; an offset or zone-less value is converted) and never later than the server's clock. A value ahead of the server, or absent, is stored as the server's time, with no skew allowance: `createdAt` is the `since` cursor of both apps, so any message dated ahead hides the ones that arrive before it. A value that is not a timestamp is still refused with `MESSAGE_VALIDATION`. This closes the recipient's side only. Still open, and owed as a client follow-up (or a server receive-time cursor): the sender keeps its own device-clock `createdAt` locally and sends it as `since`, so a sender whose clock is ahead still skips replies that arrive inside the skew; and a past-dated `createdAt` (composed offline, or a clock behind) is stored as sent and can land below the recipient's cursor, so that pull never returns it.
- **`GET /messages?since=` is bounded** (`messaging.md`): the server reads the newest 500 messages of each direction and returns the newest 500 of the merged set, oldest first, with no `nextToken`. Neither app pages a pull (both move `since` to the newest message they hold), so only history older than the newest 500 is left out of one pull, on a fresh install or a first web load of a very long history.
- **`match_event`** (`match-events.md` invariant 3): the `intentId` must be one of the caller's stored intents, read under the caller's id. Otherwise `MATCH_EVENT_UNAUTHORIZED: intentId must be one of your own intents.` and nothing is written; without an intents table, `MATCH_EVENT_UNAVAILABLE`. Clients never announce a refused match event.
- **Daily SMS ceiling** (1.1.6, `auth-api.md` Rate Limiting): one counter bounds the SMS the server's own flows send in a UTC day, whatever the phone, the IP or the flow. It counts four sends: the code sent at registration, `POST /auth/resend-otp`, the new-device notice of `POST /auth/login` (only with `NEW_DEVICE_SMS_ENABLED=true`) and the reset code of `POST /auth/forgot-password`, which Cognito sends itself. It does not count every SMS: see "Not counted" below.
  - Setting: `SMS_DAILY_CAP` on the four Lambdas (register, verify-otp, login, password-reset). Unset, empty, not a whole number or below zero means the default, **500**. `0` means no SMS at all. Infra sets `500` on every environment.
  - Counting: one row of the rate-limits table, `SMS_DAY#{yyyy-MM-dd}` (UTC), moved by a conditional update (`count < cap`), so Lambdas running in parallel cannot pass the ceiling together. The unit is taken before the send. A send that fails gives it back to the day it was taken from: SNS refuses or the call throws, Cognito answers an error, or the Cognito call throws. The row expires two days later (`expiresAt`).
  - `forgot-password` takes a unit only for the phone of a real user. The app client hides unknown users (`preventUserExistenceErrors`), so Cognito answers success for a phone nobody registered and sends nothing: its answer cannot say whether an SMS left. The Lambda therefore looks the phone up in the users table (`PhoneIndex`) first. A phone with no user takes no unit, and Cognito is still called for it as before the ceiling existed, so that path keeps its shape; the answer is the same uniform `200`. A made-up number costs the ceiling nothing. If the lookup fails, no unit is taken, Cognito is not called, no SMS leaves, the answer is the uniform `200`, and the server logs `SMS_DAILY_CAP_UNCHECKED`.
  - With `SMS_ENABLED=false` (dev) the three `SnsSmsSender` paths send nothing and count nothing. The reset code is the exception: Cognito sends it whatever `SMS_ENABLED` says, so it is counted on every environment.
  - At the ceiling nothing is sent and no caller sees a new answer or a new code. The three `SnsSmsSender` paths answer what a failed send always answered: registration succeeds with the account pending verification, `resend-otp` answers its uniform `200`, login succeeds without the notice. `forgot-password` does not call Cognito for a real user's phone and answers its uniform `200` ("If this number is registered, a verification code has been sent."), the same body an unknown phone gets. A user who gets no code asks again after 00:00 UTC.
  - Logs and alarm: one error line per SMS not sent, with the token `SMS_DAILY_CAP_REACHED` (`cap=`, `key=`), and `SMS_DAILY_CAP_UNCHECKED` when the counter could not be moved or the phone could not be looked up (then no SMS is sent either: the ceiling fails closed). `forgot-password` also writes a `FORGOT_PASSWORD` security log line with `outcome: not_sent`. The Monitoring stack counts `SMS_DAILY_CAP_REACHED` on the four log groups (metric `SmsDailyCapReached`) and raises the alarm `<prefix>-sms-daily-cap-reached` on the first line. That stack is not deployed on dev or on the Lite stack, so there the log token is the only signal.
  - The trade-off, stated plainly: the ceiling is global. Whoever can trigger real sends (registrations with new numbers, resends, resets for real users' numbers) can use it up, within the per-phone and per-IP limits. Once it is reached, registration codes, resent codes and reset codes silently send nothing for everybody until 00:00 UTC, and the apps show no error. The ceiling trades that outage for a bound on the SMS bill. The operator's action is to raise `SMS_DAILY_CAP` in `infra/lib/stacks/api-stack.ts` and redeploy; the log token to watch is `SMS_DAILY_CAP_REACHED`.
  - Not counted: the SMS Cognito sends for MFA at sign-in. Cognito sends it itself and the server has no step before it. The user pool has MFA off outside prod and optional in prod; the admin pool has SMS as a second factor on every environment. Also not counted: a reset code for a Cognito user that has no users row (none is known; the lookup would treat it as unknown while Cognito sends). The AWS account's own SNS monthly spend limit stays the outer bound for all of these.
- **Daily rating cap** (1.1.6, `rating-api.md`, `sync-protocol.md`): one account gives at most `RATINGS_DAILY_CAP` ratings per UTC day (default **10**; unset, empty, not a whole number or below zero means the default; `0` accepts no rating; infra sets `10` on the sync Lambda). It holds on both rating paths of `/sync`, with or without the Lite flags, under one counter per rater (`RATING_DAY#{raterId}#{yyyy-MM-dd}` on the rate-limits table, an atomic increment as for the request and message caps of sections 2 and 5). Ratings have no REST create route, so there is no `429`.
  - Over the cap the operation answers `error` with `RATING_RATE_LIMITED: You have reached today's limit of ratings. Try again tomorrow.` and nothing is written. It is permanent for that operation: both apps remove their copy of the rating and say why (`errorRatingRateLimited`, en, am, om), and the user rates again another day. No fraud signal is written, as for the other daily caps.
  - The cap is the last check before the write: a rating refused for any other reason costs no quota, and neither does a resend of a rating already stored (it answers `conflict` as before).
  - It fails closed: when the counter cannot be moved, or the rate-limits table is not configured, nothing is written and the operation answers an unprefixed, retryable `error` ("Ratings cannot be saved right now. Please try again later.").

## 10. Edition identity (1.1.7)

Lite is an edition (a product), not a version. A build is identified by three separate things: the edition, the version and the commit. No new flag: every module derives the edition from the flag it already has.

| Module | Edition comes from | Lite says |
|---|---|---|
| Server | `PAYMENTS_ENABLED=false` (`LiteFlags.EditionFor`) | `GET /health` carries `"edition": "lite"` |
| Mobile / Web | `LITE=true` (`Environment.edition`, `AppEdition`) | the name "WeredaConnect Lite" and the version label |
| Admin | `VITE_LITE=true` (`productName`, `buildLabel`) | the name "WeredaConnect Lite Admin" and the build label |

- Edition ids are `lite` and `full`, the same two words in every module. The public name of the full app is not decided yet ("WeredaConnect", later perhaps "WeredaConnect Pro"); only its display string changes then, the id `full` stays.
- `GET /health` answers `status`, `timestamp` and `edition`, in both editions (`full` with the flags at their defaults). It names no version and no commit: the route is public. A client that reads `/health` ignores the field; it is there for a person or a monitor to tell which product a stack runs.
- Name: a Lite build calls itself "WeredaConnect Lite" wherever it names itself (splash, sign-in, sidebar, Settings and About, the browser tab, the PWA manifest). The key is `appNameLite` in the three languages (Amharic "ወረዳ ኮነክት ላይት"). The full app keeps `appName`. The app id stays `et.wereda.connect` in both editions: a Lite user moves to the full app by an update (owner decision 2026-12-25), so the Android version code must keep rising across both.
- Version label (About dialog): `Lite <version> (<commit>)`, for example `Lite 0.1.0+3 (9a12635)`. `<version>` is the `version:` of `mobile/pubspec.yaml`, passed as `--dart-define=APP_VERSION`; `<commit>` is the short commit, `--dart-define=BUILD_SHA`. A part that is not passed is left out; the full app carries no edition word. The admin sidebar shows `Lite <commit>` (`VITE_BUILD_SHA`).
- Releases are git tags, one series per edition: `lite-v<version>` on `release/lite`, `v<version>` on `main`. The edition is never written into the version number (`1.0.0-lite` would read as a pre-release of 1.0.0).

## Invariants

1. With all flags at their defaults nothing in this file applies, except section 9 and the `edition` field of `GET /health` (section 10), which then says `full`.
2. No Lite response carries a Fayda or payment instruction, and no Lite route starts a payment.
3. No crop or trip listing response, list or single, carries another user's phone number. A request (order) response, list or single, carries the other party's phone only as section 3 says: to the buyer and the farmer, while the request is `accepted` or `settled`, and never when either has blocked the other (wording corrected in 1.1.4).
4. Only a buyer starts contact; role visibility is as in the full app.
5. User, crop and trip rows keep the full app's shape.

## Changelog

- 1.1.7 (2027-01-02): edition identity, new section 10. `GET /health` carries `edition` (`lite` or `full`); a Lite build names itself "WeredaConnect Lite" (`appNameLite`, the PWA manifest, the admin title) and shows `Lite <version> (<commit>)` in About; releases are tagged `lite-v<version>`. No flag added, no other behaviour changed.
- 1.1.6 (2027-01-02): two caps the owner approved after the release audit, both in section 9 and both in force with or without the Lite flags. A ceiling on the SMS the server's own flows send per UTC day (`SMS_DAILY_CAP`, default 500, `0` = none; at the ceiling nothing is sent and the answers do not change; `forgot-password` counts real users' phones only; Cognito's MFA SMS is not counted). A cap on the ratings one account gives per UTC day (`RATINGS_DAILY_CAP`, default 10; over it `RATING_RATE_LIMITED`, nothing written).
- 1.1.5 (2027-01-02): text only, after a re-check on dev. No behaviour changed. Section 8 says which admin money routes the Lite stack does not deploy (API Gateway's `404`, body `{"message":"Not Found"}`, no error code) and which still reach the Lambda (`404 ADMIN_002`: the order and delivery actions). It said every one answered `404 ADMIN_002`.
- 1.1.4 (2027-01-02): text only, after the release audit. No behaviour changed. The register field is named `faydaVerificationToken`; the Lite per-IP registration cap (30 an hour) and the fixed code on dev are stated; the reveal error table lists every code the route answers; invariant 3 says what it always meant (listings carry no phone, requests carry one only at `accepted` and `settled`); `admin-manual-api.md` joins the overrides and the manuals and OpenAPI file are declared full-app only, with Lite in `docs/manual/lite/` (the admin routes and pages changed by 1.1.3 carry a Lite note).
- 1.1.3 (2027-01-01): after the release audit. A suspension takes the user's listings out of browse and match and refuses new requests and first messages to them; an admin can take a reported listing down (`takeDown`); the admin money routes and the `verify` action are refused in Lite; the admin users list fills its page and searches without case.
- Audit 2027-01-01, server security (version not bumped here, several audit branches touch this file): rating read rules for a buyer ratee (section 2); new section 9, server hardening: `verify-otp` under the login lockout, a separate reset code counter, finite trip numbers, listing text lengths, message `createdAt` clamp, bounded `GET /messages?since=`, `match_event` intent ownership.
- 1.1.2 (2026-12-27): after the adversarial review. The owner's reply rule no longer depends on phone clocks; commitments are off in Lite whatever `COMMITMENTS_ENABLED` says; a CRITICAL buyer cannot reveal or open a new conversation and a restricted owner's phone is not revealed; unpaid orders of the full app can be cancelled by their buyer and by account deletion; the expiry cron goes on after a failed row and reports `failed`.
- 1.1.1 (2026-12-25): after the journey simulation. Orders of the full app are never moved by Lite.
- 1.1.0 (2026-12-25): after the server review. Request phones only at `accepted` and `settled`, none when blocked; a blocked buyer cannot send a request; 20 requests per buyer per day; the reveal route is rate limited per minute; a buyer's first listing message needs an active listing; the reputation stream is silent; the message caps fail closed.
- 1.0.0 (2026-12-25): first version.
