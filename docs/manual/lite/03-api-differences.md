# Lite API differences

What this chapter covers: how the API of a Lite deployment differs from the [API reference](../api/index.md), which describes the full app. The OpenAPI file and the endpoint tables are not changed for Lite, with one exception: the admin routes the 2027-01-01 audit changed (listing takedown, the users list, the money routes' `404`, `verify`) carry a Lite note there. The contract `specs/contracts/lite-mode.md` holds the full rules; this page is the short list.

A deployment is Lite when the server runs with `PAYMENTS_ENABLED=false` and `FAYDA_REQUIRED=false`. The client is built with `--dart-define=LITE=true` and the admin console with `VITE_LITE=true`.

## Routes that do not exist in Lite

These answer `404` on a Lite deployment. The [endpoint reference](../api/endpoints.md) still lists them.

| Routes | Why |
|---|---|
| `/auth/fayda-*`, `/user/fayda-*` | No Fayda. The `auth-fayda-verify` Lambda is not deployed. |
| `/escrow/*` | No escrow. The `escrow` and `escrow-cron` Lambdas are not deployed. |
| `/webhooks/telebirr` | No payments. The `telebirr-webhook` Lambda is not deployed. |
| The admin money routes the stack leaves out: `/admin/escrows*`, `/admin/disputes*`, `/admin/payouts*`, `/admin/payments*`, `/admin/analytics/revenue` | Nothing to show and nothing to move. These are not deployed, so API Gateway answers its own `404` with the body `{"message":"Not Found"}` and no error code. The admin console hides their pages. |
| The admin actions on an order or a delivery: `POST /admin/orders/{orderId}/{action}`, `POST /admin/deliveries/{id}/{action}` | No order or delivery of the full app is moved and no commission is set. The stack still routes them, and the admin Lambda answers an admin `404 ADMIN_002` while `PAYMENTS_ENABLED=false`. The read-only monitors stay (`/admin/transactions`, `/admin/orders/queue`, the delivery trail, the audit log). |

## The new route: `POST /contact/reveal`

A buyer asks for the phone number behind one listing. Listing responses never carry a phone number.

Request, signed in as a buyer:

```json
{ "listingType": "crop", "listingId": "..." }
```

`listingType` is `crop` or `trip`. Answer `200`:

```json
{ "listingType": "crop", "listingId": "...", "ownerId": "...", "displayName": "...", "phone": "+2519..." }
```

| Status | Code | When |
|---|---|---|
| 401 | `UNAUTHORIZED` | No signed-in caller |
| 400 | `CONTACT_VALIDATION` | The body names no `crop` or `trip`, or no listing id. Permanent. |
| 429 | `SYNC_RATE_LIMITED` | Over the per-user, per-minute limiter shared with `POST /sync`. Retry after a minute. |
| 410 | `ACCOUNT_004` | The caller's account is being deleted or is deleted |
| 403 | `AUTH_025` | The caller's account is suspended |
| 403 | `CONTACT_FORBIDDEN` | The caller is not a buyer, or owns the listing |
| 403 | `FRAUD_ACCOUNT_HELD` | The caller's risk tier is CRITICAL |
| 404 | `CONTACT_NOT_FOUND` | The listing is missing, deleted or not active, or its owner is suspended or restricted |
| 403 | `CONTACT_BLOCKED` | The owner has blocked the caller |
| 429 | `CONTACT_RATE_LIMITED` | More than 30 different listings today (UTC). Asking again for a listing already revealed today costs nothing. |
| 503 | `CONTACT_UNAVAILABLE` | A table could not be read or the audit row could not be written. No number is returned. Retry later. |
| 404 | none | The deployment is not Lite. The route is not in the API gateway there, so the answer is the gateway's plain `{"message":"Not Found"}` with no error code |

Every reveal that returns a number first writes a transaction-audit row `contact_revealed` with the buyer, the listing type and id and the owner. The row never holds the phone number.

## Changes inside `POST /sync`

The envelope is unchanged. See [Sync operations](../api/sync-operations.md) for the full app's operations.

| Entity | What changes in Lite |
|---|---|
| `order` | An order is a request with no money. Statuses: `created`, then `accepted`, `rejected` or `cancelled`; `accepted`, then `settled` or `cancelled`. A create with a `tripId` is refused with `ORDER_TRIP_NOT_ALLOWED`. Any money or delivery status is refused with `ORDER_STATUS_NOT_AVAILABLE`. A buyer blocked by the farmer gets `ORDER_BLOCKED`. More than 20 requests per buyer per UTC day gets `ORDER_RATE_LIMITED`. |
| `delivery` | Every create and update is refused with `DELIVERY_NOT_AVAILABLE`. |
| `message` | Crop and trip threads are open: the buyer writes first, the owner replies. More than 200 messages per sender per UTC day, or more than 20 new crop or trip conversations per buyer per UTC day, gets `MESSAGE_RATE_LIMITED`. A message to a user who blocked the sender gets `MESSAGE_BLOCKED`. A CRITICAL buyer opening a new conversation gets `FRAUD_ACCOUNT_HELD`. |
| `user_block` (new) | `entityId` is the blocked user's id. Actions `create` and `delete`. At most 200 blocked users per account. |
| `listing_report` | Also takes `listingType: "user"` with `listingId` set to the reported user's id, about a user who has sent the reporter a message or a request. The daily limit of 10 reports is shared with listing reports. |
| `rating` | Allowed on a `settled` request only. The buyer rates the farmer and the farmer rates the buyer (`rateeRole` is `farmer` or `buyer`). An account gives at most 10 ratings per UTC day; the next create answers `error` with `RATING_RATE_LIMITED: ...`, permanent for that operation, nothing written (the full app applies the same cap). |

## Admin routes

- `POST /admin/listing-reports/{listingId}/review` also takes `"takeDown": true`, only with `"decision": "actioned"` and only for a reported crop or trip. The crop is soft-deleted or the open trip is cancelled (`cancelReason: admin_takedown`), then the open reports are decided. The answer gains `takenDown`: `true` when this call took the listing down, `false` when it was already off the market. `409 ADMIN_023`, nothing written: a crop an order of the full app still depends on, or a trip that is `matched` or `in_transit`. `400 ADMIN_005`: `takeDown` with `dismissed`, for a user report, for a listing nobody reported, or outside Lite.
- `POST /admin/users/{id}/action` with `suspend` also hides the user's active crops and trips from browse and match; `unsuspend` shows them again. The answer carries `listingsLeft: true` when the listings could not be updated (the suspension itself is stored); the same action again writes it. A Fraud Review reject answers the same flag.
- `POST /admin/users/{id}/action` with `verify` is refused with `400 ADMIN_009` while `FAYDA_REQUIRED=false`.
- `GET /admin/users` fills its page, answers `nextToken` while users remain, and its `search` ignores case and matches the name, the phone (with or without the leading 0) or a whole user id. This route behaves the same in the full app.

## Other differences

- `POST /auth/register` needs no `faydaVerificationToken`. One that is sent is ignored. The answer is always `202` with `otpRequired`, followed by `POST /auth/verify-otp`. The per-IP cap is 30 registrations an hour, where the full app allows 10.
- On the dev environment no SMS is sent and the code `123456` is accepted (`DEV_OTP_BYPASS=true`, `SMS_ENABLED=false`).
- The server sends at most 500 SMS per UTC day in total (`SMS_DAILY_CAP`; the registration code, `resend-otp`, `forgot-password` for a registered phone and the new-device notice share it; Cognito's own MFA codes are not counted). At the ceiling no SMS leaves and no answer changes: register still answers with the account pending verification, and `resend-otp` and `forgot-password` still answer their uniform `200`. There is no error code for it. The full app applies the same ceiling.
- `GET /user/profile` also returns the caller's own `blockedUserIds`.
- `GET /orders` and `GET /orders/{id}` carry the other party's phone number to the buyer and the farmer only while the request is `accepted` or `settled`, and never when either has blocked the other.
- New `cancelReason` values written by the hourly order job: `request_expired` (a `created` request not answered for 7 days) and `request_closed_unconfirmed` (an `accepted` request not completed or cancelled for 14 days).

Sources: specs/contracts/lite-mode.md, server/src/Functions/SyncFunction.Lite.cs (HandleContactRevealAsync, LiteDailyRevealLimit, LiteDailyMessageLimit, LiteDailyNewConversationLimit, LiteMaxBlockedUsers), server/src/Functions/RegisterFunction.cs (LiteIpMaxPerHour), server/src/Services/OtpService.cs (DevBypassCode), server/src/Helpers/ListingReportRules.cs (DailyLimit), server/src/Functions/AdminFunction.cs (IsMoneyRoute), server/src/Functions/AdminFunction.ListingReports.cs, infra/lib/stacks/api-stack.ts
