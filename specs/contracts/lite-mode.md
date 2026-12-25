# Lite Mode Contract (no Fayda, no escrow, meet-and-talk marketplace)

## Version
1.1.1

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
| `COMMITMENTS_ENABLED` | existing | `false` | Must be off in Lite: with it on, a farmer's answer on anything but `funded` is refused. |

Client: one compile-time define, `--dart-define=LITE=true`, read in `mobile/lib/core/config/environment.dart`. It is independent of `ENVIRONMENT`, and it forces the Telebirr UI off whatever `ENVIRONMENT` and `TELEBIRR_LIVE` say.

Not deployed in Lite: `FaydaVerifyFunction`, `EscrowFunction`, `TelebirrWebhookFunction`, `EscrowCronFunction`, their routes and schedules. The escrow tables stay (account deletion reads them at startup); they stay empty.

## Role visibility (unchanged, CRITICAL)

- A farmer sees only their own crops. A trucker sees only their own trips. A buyer sees all crops and all trips.
- Only a buyer starts contact. Farmers and truckers never reach each other, and a farmer still cannot see trips.

## Overrides

`auth-api.md`, `order-lifecycle.md`, `sync-protocol.md`, `messaging.md`, `crop-listing-api.md`, `trip-listing-api.md`, `notifications-api.md`, `account-deletion.md`, `delivery-verification-api.md`, `rating-api.md`, `listing-report-api.md`.

---

## 1. Registration (`FAYDA_REQUIRED=false`)

- `POST /auth/register` no longer needs `faydaToken`. A token that is sent is ignored: it is not validated, not burned, and no Fayda field is written.
- The phone is always proven by the SMS code: the answer is `202` with `otpRequired`, then `POST /auth/verify-otp` (and `/auth/resend-otp`), as today for a Fayda phone that does not match.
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
| create (`created`) | Buyer | No `tripId`: refused with `ORDER_TRIP_NOT_ALLOWED`. Commission is 0, `orderTotal` = quantity x price. Other create rules unchanged (buyer role, named profile, listing exists and is active, risk tier not CRITICAL, counterparty not restricted). Refused with `ORDER_BLOCKED` when the farmer has blocked the buyer, and with `ORDER_RATE_LIMITED` past 20 requests per buyer per UTC day (1.1.0). |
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
- Nothing blocks deletion: no request status blocks deleting a listing or an account. Account deletion cancels the user's `created` and `accepted` requests (`cancelReason: account_deleted`, `cancelledBy: system`).
- Deliveries: a `delivery` create or update through `/sync` is refused with `DELIVERY_NOT_AVAILABLE`. No QR, no live trip, no dispute.
- Ratings: allowed on a `settled` request, buyer and farmer rate each other. Truckers are not part of a request and cannot be rated in Lite.
- Money fields on the order row (`commission`, payment and escrow fields) stay in the shape of the full app, empty or 0.
- Orders of the full app (1.1.1): Lite runs on tables that may hold orders the full app took money for (a money status, `paymentVerifiedAt`, `paymentSubmittedAt`, `cbeTransactionId`, or any Telebirr or escrow field). Lite never moves such a row: a status write on it is refused with `ORDER_STATUS_NOT_AVAILABLE`, the expiry cron skips it, and it still blocks listing and account deletion as in the full app. A `settled` one can still be rated. Clients show it read-only with a neutral note.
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
| Caller is not a buyer, or owns the listing | 403 | `CONTACT_FORBIDDEN` |
| Listing missing, deleted or not active | 404 | `CONTACT_NOT_FOUND` |
| Owner has blocked the caller | 403 | `CONTACT_BLOCKED` |
| More than 30 different listings today (UTC) | 429 | `CONTACT_RATE_LIMITED` |
| `PAYMENTS_ENABLED=true` | 404 | route answers as not found |

- Asking again for a listing already revealed the same day costs no quota.
- Every reveal that returns a number writes a transaction-audit row `contact_revealed` (buyer id, listing type and id, owner id, no phone). A reveal that cannot be audited returns no number.
- Needs a connection. The client keeps the revealed number on the device for that listing only, so the Call button works offline afterwards. The startup purge of other users' listing phones does not run in Lite.
- On a request, the buyer and the farmer each get the other's phone on the order response only while it is `accepted` or `settled` (1.1.0): the farmer's accept is the consent. Before that the buyer uses the reveal call on the listing, which is counted and audited, so a request is never a way around the reveal quota. No phone is returned when either party has blocked the other.
- The reveal route sits behind the same per-user, per-minute limiter as `/sync`.
- A reveal needs the listing to be active. So does the first message a buyer sends on a crop or trip thread; the owner's replies and later messages on an existing thread are not affected.

## 4. Chat

`messaging.md` holds, with these changes when `PAYMENTS_ENABLED=false`:

- **crop** and **trip** threads are open. A message is accepted when:
  - the sender is a buyer, the recipient is the listing's owner, and the sender does not own the listing (the buyer starts); or
  - the sender is the listing's owner and the recipient has already sent a message in this same conversation (the owner replies).
  - Anything else is `MESSAGE_FORBIDDEN`. So a farmer cannot write on another farmer's listing, nor a trucker on another trucker's, and farmers and truckers cannot write to each other.
- **order** threads are open from `created` between the buyer and the farmer, and stay open until the request is `rejected` or `cancelled`. A `settled` request keeps its thread open.
- **delivery** threads take no new message.
- A message that holds a phone number is stored as sent. No `CHAT_CONTACT_BEFORE_DELIVERY` flag is written.
- Listing, trip, profile and note text may hold a phone number: the `*_CONTACT_IN_TEXT` refusals and the `CONTACT_IN_TEXT_REFUSED` signal are off.

## 5. Abuse controls (new)

- **Message cap**: at most 200 messages per sender per UTC day, and a buyer may open at most 20 new crop or trip conversations per UTC day. More are refused with `MESSAGE_RATE_LIMITED` (permanent for that operation; the client removes its local copy and says why, as for `MESSAGE_CONTACT_LOCKED`).
- **Block user**: sync entity `user_block`, `entityId` = the blocked user's id, actions `create` and `delete`. Stored on the blocker's user row (`blockedUserIds`, at most 200). `GET /user/profile` returns the caller's own list. A message to a user who blocked the sender is refused with `MESSAGE_BLOCKED` (same client handling); a reveal on their listing answers `CONTACT_BLOCKED`. The blocked user is not told who blocked them beyond that refusal.
- **Report user**: the `listing_report` entity (`listing-report-api.md`) also takes `listingType: "user"`, `listingId` = the reported user's id, same reason codes, same daily limit, same admin queue. Any role may send it, but only about a user who has sent them a message or a request. Buyers keep reporting listings as today.

## 6. Notifications

- The farmer is told when a request arrives (the order row's INSERT; the orders stream delivers INSERT as well as MODIFY in Lite) and when a pending request is cancelled or expires.
- The buyer is told when the farmer accepts or rejects, and when the request is completed, cancelled or expires.
- Texts speak of a request, never of payment, payout, refund, escrow or a dispute window. Payment, payout, refund and dispute notification types are never written.

## 7. What goes quiet

KYC and Fayda step-up checks, payer and payment fraud rules, clean-delivery credits, conduct stamps, and every reputation event: the reputation stream writes nothing in Lite (1.1.0), because a `settled` request moves no money and two accounts could trade completions for credit. Listing, velocity, price, role probing and listing-report rules still run. A CRITICAL risk tier still blocks new listings, trips and requests.

## Invariants

1. With all flags at their defaults nothing in this file applies.
2. No Lite response carries a Fayda or payment instruction, and no Lite route starts a payment.
3. No list response carries another user's phone number.
4. Only a buyer starts contact; role visibility is as in the full app.
5. User, crop and trip rows keep the full app's shape.

## Changelog

- 1.1.1 (2026-12-25): after the journey simulation. Orders of the full app are never moved by Lite.
- 1.1.0 (2026-12-25): after the server review. Request phones only at `accepted` and `settled`, none when blocked; a blocked buyer cannot send a request; 20 requests per buyer per day; the reveal route is rate limited per minute; a buyer's first listing message needs an active listing; the reputation stream is silent; the message caps fail closed.
- 1.0.0 (2026-12-25): first version.
