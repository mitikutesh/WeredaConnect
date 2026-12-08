# Endpoint reference

Every HTTP route of the WeredaConnect API, grouped by area. This page is generated from
`openapi.yaml` by `build-openapi.mjs`; do not edit it by hand. The OpenAPI file carries the
request and response shapes, the examples and the error codes of each route, and opens in
Swagger UI, Redoc or Postman.

Most changes to data (creating a listing, placing an order, a check-in, a rating) do not have a
route of their own. They travel as operations inside `POST /sync`, so the app can queue them
offline. See [Sync operations reference](./sync-operations.md).

Routes: 86.

## Health

Liveness check.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/health` | None (public) | public | Health check | `server/src/Functions/HealthCheckFunction.cs` |

## Auth

Registration, one-time codes, sign-in, tokens, password reset. Public routes.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| POST | `/auth/register` | None (public) | public | Register a new account (Fayda verified) | `server/src/Functions/RegisterFunction.cs` |
| POST | `/auth/fayda-start` | None (public) | public | Start a Fayda login before registration | `server/src/Functions/FaydaVerifyFunction.cs` |
| POST | `/auth/fayda-verify` | None (public) | public | Exchange a Fayda code for a registration verification token | `server/src/Functions/FaydaVerifyFunction.cs` |
| POST | `/auth/verify-otp` | None (public) | public | Confirm the phone with the SMS code and sign in | `server/src/Functions/VerifyOtpFunction.cs` |
| POST | `/auth/resend-otp` | None (public) | public | Send a new SMS code for a pending registration | `server/src/Functions/VerifyOtpFunction.cs` |
| POST | `/auth/login` | None (public) | public | Sign in with phone and password | `server/src/Functions/LoginFunction.cs` |
| POST | `/auth/refresh` | None (public) | public | Get new access and ID tokens from a refresh token | `server/src/Functions/RefreshFunction.cs` |
| POST | `/auth/logout` | User token | farmer, trucker, buyer | Revoke the caller's refresh token | `server/src/Functions/LogoutFunction.cs` |
| POST | `/auth/forgot-password` | None (public) | public | Request a password reset code | `server/src/Functions/PasswordResetFunction.cs` |
| POST | `/auth/reset-password` | None (public) | public | Set a new password with the reset code | `server/src/Functions/PasswordResetFunction.cs` |

## User

The signed-in user's profile, Fayda identity link, device tokens, account deletion.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| POST | `/user/fayda-start` | User token | farmer, trucker, buyer | Start a Fayda login for the signed-in user | `server/src/Functions/FaydaVerifyFunction.cs` |
| POST | `/user/fayda-link` | User token | farmer, trucker, buyer | Link or re-confirm Fayda on the signed-in account | `server/src/Functions/FaydaVerifyFunction.cs` |
| GET | `/user/profile` | User token | farmer, trucker, buyer | Read the caller's own profile | `server/src/Functions/SyncFunction.UserProfile.cs` |
| DELETE | `/user/account` | User token | farmer, trucker, buyer | Delete the caller's own account | `server/src/Functions/AccountDeletionFunction.cs` |
| POST | `/device-tokens` | User token | farmer, trucker, buyer | Register this device for notifications | `server/src/Functions/DeviceTokenFunction.cs` |
| DELETE | `/device-tokens` | User token | farmer, trucker, buyer | Remove this device's notification registration | `server/src/Functions/DeviceTokenFunction.cs` |

## Sync

The offline-first write path. Almost every create, update and state change goes through POST /sync.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| POST | `/sync` | User token | farmer, trucker, buyer | Apply a batch of offline operations | `server/src/Functions/SyncFunction.cs` |

## Crops

Crop listings (read) and crop photos.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/crops` | User token | farmer, buyer | List crop listings (farmer own, buyer all) | `server/src/Functions/CropFunction.cs` |
| GET | `/crops/{id}` | User token | farmer, buyer | Get one crop listing | `server/src/Functions/CropFunction.cs` |
| POST | `/crops/{id}/photos` | User token | farmer | Get presigned PUT URLs for listing photos (farmer only) | `server/src/Functions/CropFunction.cs` |

## Trips

Trip listings (read).

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/trips` | User token | trucker, buyer | List trip listings (trucker own, buyer all) | `server/src/Functions/TripFunction.cs` |
| GET | `/trips/{id}` | User token | trucker, buyer | Get one trip listing | `server/src/Functions/TripFunction.cs` |

## Matching

Matches and buyer purchase intents.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/match` | User token | buyer | Rank crop listings against a buyer's criteria (buyer only) | `server/src/Functions/MatchFunction.cs` |
| GET | `/intents` | User token | buyer | List the buyer's own active buying requests | `server/src/Functions/MatchFunction.Intents.cs` |

## Orders

Orders (read).

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/orders` | User token | farmer, trucker, buyer | List the caller's own orders | `server/src/Functions/OrderFunction.cs` |
| GET | `/orders/{id}` | User token | farmer, trucker, buyer | Get one order (parties only) | `server/src/Functions/OrderFunction.cs` |

## Deliveries

Deliveries, tracking, handoff photos.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/deliveries` | User token | farmer, trucker, buyer | List the caller's own deliveries | `server/src/Functions/DeliveryFunction.cs` |
| GET | `/deliveries/{id}` | User token | farmer, trucker, buyer | Get one delivery (parties only) | `server/src/Functions/DeliveryFunction.cs` |
| GET | `/deliveries/{id}/track` | User token | farmer, trucker, buyer | Where the truck is, for the delivery's three parties | `server/src/Functions/DeliveryFunction.cs` |
| POST | `/deliveries/{id}/photos` | User token | trucker, buyer | Presigned PUT for one handoff photo (its taker only) | `server/src/Functions/DeliveryFunction.cs` |

## Escrow

Checkout, escrow state, release, dispute, refund.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| POST | `/escrow/initiate` | User token | buyer | Hold a buyer's payment for a delivery (legacy, mock gateway only) | `server/src/Functions/EscrowFunction.cs` |
| POST | `/escrow/order-checkout` | User token | buyer | Open or resume the Telebirr checkout for an order | `server/src/Functions/EscrowFunction.cs` |
| POST | `/escrow/release` | Admin token | admin | Pay out a held escrow to the farmer and trucker (admin) | `server/src/Functions/EscrowFunction.cs` |
| POST | `/escrow/dispute` | User token | buyer, farmer | Open a dispute on a held escrow | `server/src/Functions/EscrowFunction.cs` |
| POST | `/escrow/refund` | Admin token | admin | Refund a held escrow to the buyer (admin) | `server/src/Functions/EscrowFunction.cs` |
| GET | `/escrow/history` | User token | buyer, farmer, trucker | List the caller's escrows | `server/src/Functions/EscrowFunction.cs` |
| GET | `/escrow/{id}` | User token | buyer, farmer, trucker | Read one escrow | `server/src/Functions/EscrowFunction.cs` |
| GET | `/escrow/by-delivery/{deliveryId}` | User token | buyer, farmer, trucker | Read the newest escrow of a delivery | `server/src/Functions/EscrowFunction.cs` |

## Ratings

Ratings (read).

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/ratings` | User token | buyer, farmer, trucker | List ratings received by a farmer or trucker | `server/src/Functions/RatingFunction.cs` |
| GET | `/ratings/{id}` | User token | buyer, farmer, trucker | Get one rating | `server/src/Functions/RatingFunction.cs` |

## Reputation

Reputation score, events and appeals.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/reputation/me` | User token | farmer, trucker | The caller's own reputation (farmer, trucker) | `server/src/Functions/ReputationFunction.cs` |
| GET | `/reputation/me/events` | User token | farmer, trucker | The caller's penalty history (farmer, trucker) | `server/src/Functions/ReputationFunction.cs` |
| GET | `/reputation/{userId}` | User token | buyer, farmer, trucker | Public reputation summary of a farmer or trucker | `server/src/Functions/ReputationFunction.cs` |
| POST | `/reputation/appeals/photo-url` | User token | farmer, trucker | Presigned PUT for an optional appeal photo | `server/src/Functions/ReputationFunction.cs` |
| POST | `/reputation/events/{eventId}/appeal` | User token | farmer, trucker | Ask an admin to excuse one penalty | `server/src/Functions/ReputationFunction.cs` |

## Messages

In-app messages (read).

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/messages` | User token | farmer, trucker, buyer | A conversation thread, or a pull of the caller's messages | `server/src/Functions/MessageFunction.cs` |
| GET | `/messages/{id}` | User token | farmer, trucker, buyer | Get one message (sender or recipient only) | `server/src/Functions/MessageFunction.cs` |

## Notifications

The in-app notification list.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/notifications` | User token | farmer, trucker, buyer | The caller's notification inbox | `server/src/Functions/NotificationFunction.cs` |

## Webhooks

Calls made to the platform by payment providers.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| POST | `/webhooks/telebirr` | None (public) | public | Telebirr payment notification (live Telebirr only) | `server/src/Functions/TelebirrWebhookFunction.cs` |

## Admin Dashboard

Admin console: dashboard numbers.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/dashboard/stats` | Admin token | admin | KPI counts and money totals for the admin dashboard | `server/src/Functions/AdminFunction.cs` |

## Admin Users

Admin console: users and account actions.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/users` | Admin token | admin | One Scan page of users, optionally filtered | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/users/{id}` | Admin token | admin | One user, the suspend reason and the profile edit history | `server/src/Functions/AdminFunction.cs` |
| POST | `/admin/users/{id}/action` | Admin token | admin | Suspend, unsuspend, verify or change the role of a user | `server/src/Functions/AdminFunction.cs` |

## Admin Orders

Admin console: stuck orders and order actions.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/orders/queue` | Admin token | admin | Stuck orders, from the admin queue or from passed deadlines | `server/src/Functions/AdminFunction.Legs.cs` |
| POST | `/admin/orders/{orderId}/{action}` | Admin token | admin | Re-open a judged pickup or no-show, change an unpaid order's commission, or extend the drop-off deadline once | `server/src/Functions/AdminFunction.PickupReopen.cs` |

## Admin Deliveries

Admin console: delivery trail and delivery actions.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/deliveries/{id}/trail` | Admin token | admin | The trip trail of one delivery (dispute evidence) | `server/src/Functions/AdminFunction.Trail.cs` |
| POST | `/admin/deliveries/{id}/{action}` | Admin token | admin | Cancel a delivery after pickup, once its money is decided | `server/src/Functions/AdminFunction.DeliveryCancel.cs` |

## Admin Escrows

Admin console: escrows, audit trail, ledger.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/escrows` | Admin token | admin | One page of escrows, all or one status | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/escrows/held` | Admin token | admin | The held queue (escrows frozen for fraud review) | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/escrows/{id}` | Admin token | admin | One escrow with its admin-only fields | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/escrows/{id}/audit` | Admin token | admin | The escrow-audit trail of one escrow, or the global feed | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/escrows/{id}/ledger` | Admin token | admin | The ledger rows of one escrow (read only) | `server/src/Functions/AdminFunction.Legs.cs` |

## Admin Disputes

Admin console: disputes and verdicts.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/disputes` | Admin token | admin | One page of disputed escrows | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/disputes/{id}/evidence` | Admin token | admin | The evidence package of one dispute | `server/src/Functions/AdminFunction.DisputeEvidence.cs` |
| POST | `/admin/disputes/{id}/resolve` | Admin token | admin | Record a dispute verdict (the settlement sweep pays it out) | `server/src/Functions/AdminFunction.cs` |

## Admin Payouts

Admin console: manual payouts.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/payouts/manual` | Admin token | admin | The manual payout queue | `server/src/Functions/AdminFunction.cs` |
| POST | `/admin/payouts/{escrowId}/{ref}/{action}` | Admin token | admin | Claim, release, record or correct one manual payout leg | `server/src/Functions/AdminFunction.cs` |

## Admin Payments

Admin console: unapplied payments and manual refunds.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/payments/unapplied` | Admin token | admin | Captured Telebirr payments the webhook did not apply | `server/src/Functions/AdminFunction.cs` |
| POST | `/admin/payments/{orderId}/refund-manual` | Admin token | admin | Record the manual refund of an unapplied payment | `server/src/Functions/AdminFunction.cs` |

## Admin Fraud

Admin console: fraud signals and review actions.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/fraud-signals` | Admin token | admin | One page of fraud signals by review status, with each user's risk score | `server/src/Functions/AdminFunction.cs` |
| POST | `/admin/fraud-signals/{id}/action` | Admin token | admin | Approve, reject or whitelist one fraud signal | `server/src/Functions/AdminFunction.cs` |

## Admin Listings

Admin console: listing reports.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/listing-reports` | Admin token | admin | Buyers' reports of listings, one status at a time | `server/src/Functions/AdminFunction.ListingReports.cs` |
| POST | `/admin/listing-reports/{listingId}/review` | Admin token | admin | Decide every open report of one listing | `server/src/Functions/AdminFunction.ListingReports.cs` |

## Admin Reputation

Admin console: reputation, appeals, tags and restrictions.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/users/{id}/reputation` | Admin token | admin | A user's full reputation, restrictions and events | `server/src/Functions/AdminFunction.Reputation.cs` |
| POST | `/admin/users/{id}/reputation` | Admin token | admin | Tag, untag, restrict or lift a farmer's or trucker's reputation | `server/src/Functions/AdminFunction.Reputation.cs` |
| POST | `/admin/users/{id}/reputation/events/{eventId}/decision` | Admin token | admin | Excuse or uphold one reputation event | `server/src/Functions/AdminFunction.Reputation.cs` |
| GET | `/admin/reputation/appeals` | Admin token | admin | The reputation appeals queue | `server/src/Functions/AdminFunction.Reputation.cs` |

## Admin Analytics

Admin console: revenue and transaction analytics.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/analytics/revenue` | Admin token | admin | Commission and volume totals | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/analytics/transactions` | Admin token | admin | Escrow counts by status and total volume | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/transactions` | Admin token | admin | The transaction monitor list (order-anchored) | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/transactions/{orderId}` | Admin token | admin | One stitched transaction (order, escrow, delivery, timeline, evidence) | `server/src/Functions/AdminFunction.cs` |

## Admin Audit

Admin console: audit log and transaction monitor.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/audit` | Admin token | admin | The recent cross-entity audit feed | `server/src/Functions/AdminFunction.cs` |

## Admin System

Admin console: system health, compliance and the administrator manual.

| Method | Path | Sign-in | Who may call | What it does | Handler |
|---|---|---|---|---|---|
| GET | `/admin/health/overview` | Admin token | admin | Table status check | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/compliance/summary` | Admin token | admin | Compliance counts (escrows, Fayda verification, disputes, volume) | `server/src/Functions/AdminFunction.cs` |
| GET | `/admin/manual/{slug}` | Admin token | admin | The administrator manual (chapter list or one chapter) | `server/src/Functions/AdminFunction.Manual.cs` |
