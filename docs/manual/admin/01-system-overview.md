# System overview

What this chapter covers: what WeredaConnect is, who uses it and what each role may create and see, the marketplace flow from a crop listing to the farmer's payout, the parts of the system, the three environments, the supported languages, and a glossary of the terms used in the rest of this manual.

## What WeredaConnect is

WeredaConnect is an agricultural marketplace for rural Ethiopia. Farmers list crops, truckers list trips, and buyers buy crops and book transport. The buyer's money is held by the platform (escrow) until the goods are delivered, then paid out to the farmer and the trucker, less the platform commission. Payments go through Telebirr.

The mobile app works offline. Most writes (listings, trips, orders, check-ins, ratings, messages) are queued on the phone and sent to the server in batches through one endpoint, `POST /sync`, when the phone has a connection. Chapter 11 explains this.

Sources: `server/src/Functions/SyncFunction.cs`, `infra/lib/stacks/api-stack.ts` (SyncFunction, "only /sync takes order commands"), `CLAUDE.md`

## Roles and what each role can see

There are three user roles in the app and one administrator role. The role is stored in the user's Cognito account as `custom:role` and cannot be changed by the app (the attribute is not client-writable).

| Role | Creates | Sees | Cannot see |
|------|---------|------|-----------|
| Farmer | Crop listings | Own crop listings only | Other farmers' crops. Trip browsing is refused (`403 TRIP_FORBIDDEN`). |
| Trucker | Trip listings | Own trips only | Other truckers' trips. Crop browsing is refused (`403 CROP_FORBIDDEN`). |
| Buyer | Orders and purchase intents (requests). Not crops, not trips. | All crop listings and all trips from everyone, plus own orders and intents | Other buyers' orders |
| Admin | Decisions in the admin console (verdicts, payouts, reviews) | Everything, through the admin console | Not applicable |

How the server enforces it:

- `GET /crops`: a farmer gets only their own listings, whatever filter the app sends. A farmer who names another farmer's id gets `403 CROP_FORBIDDEN` and a `ROLE_FORBIDDEN` fraud signal is written. Buyers and admins see all listings. Any other role gets `403 CROP_FORBIDDEN`.
- `GET /trips`: the same rule for truckers (own trips only, `403 TRIP_FORBIDDEN` otherwise). Buyers and admins see all trips. Farmers are refused.
- `GET /match` (ranked listings for a buyer's intent) is for buyers. Another role's call is a `ROLE_FORBIDDEN` signal.
- A buyer's browse leaves out listings and trips of a farmer or trucker under a reputation restriction, but only while `REPUTATION_PENALTIES_ENABLED` is on (chapter 8).
- Admins sign in through a separate Cognito user pool (`wereda-connect-{env}-admins`) with no self sign-up, and must be in its `admin` group to call the `/admin/*` routes.

Sources: `server/src/Functions/CropFunction.cs` (role gate), `server/src/Functions/TripFunction.cs` (role gate), `infra/lib/stacks/api-stack.ts` (UserPool writeAttributes, AdminUserPool, AdminGroup, MatchFunction env)

## Accounts at a glance

| | Farmers, truckers, buyers | Administrators |
|---|---------------------------|----------------|
| Cognito user pool | `wereda-connect-{env}-users` | `wereda-connect-{env}-admins` |
| Sign in with | Phone number and password | Phone number and password |
| Self sign-up | Yes | No; admins are created by an operator |
| Access token life | 15 minutes | 15 minutes |
| Refresh token life | 7 days | 7 days |
| Password check | Always through the server (`POST /auth/login`), which applies lockout, suspension and audit rules. The app cannot check a password with Cognito directly. | Through Cognito from the admin console |
| Lockout | 3 failed logins lock the phone number for 15 minutes (`AUTH_015`) | Not covered by the server rate limiter |

Chapter 2 has the full sign-in rules, and chapter 13 lists every rate limit.

Sources: `infra/lib/stacks/api-stack.ts` (UserPool, MobileClient, AdminUserPool, AdminClient), `server/src/RateLimiting/RateLimitService.cs` (MaxLoginFailures, LoginLockoutSeconds)

## The core marketplace flow

Each step names the chapter that explains it in full.

1. **Sign up.** A user registers with a phone number and password and picks a role. Identity is checked with Fayda (the national ID) or, where Fayda did not bind the phone, an SMS code. See chapter 2.
2. **Farmer lists a crop.** The farmer creates a crop listing in the app, offline if needed, with up to 4 photos. It reaches the server through `/sync`. See chapter 3.
3. **Trucker lists a trip.** The trucker creates a trip with a route, departure date and capacity. See chapter 3.
4. **Buyer browses.** The buyer sees every listing (`GET /crops`), ranked matches for their requests (`GET /match`), and every trip (`GET /trips`). New listings that match a buyer's active request can trigger a phone alert. See chapters 3 and 10.
5. **Buyer creates an order.** The buyer orders from a listing, either with a trip (the trucker carries it) or as self-pickup. Orders are created only through `/sync`. See chapter 4.
6. **Buyer pays.** With the live gateway the buyer pays a Telebirr checkout (`POST /escrow/order-checkout`) and Telebirr's notification funds the order. In dev and staging, which run a mock gateway, a submitted payment is verified automatically. The money is now held in escrow and the order is `funded`. See chapter 6.
7. **Farmer, then trucker, accept.** Where `COMMITMENTS_ENABLED` is on (dev today), the farmer must accept a paid order within the response window, then the trucker. If transport fails the order waits in `awaiting_transport` and the buyer chooses what to do. Where the flag is off, the farmer's accept lands the order as before. See chapter 4.
8. **A delivery is created.** For a trip order the trucker creates the delivery. For a self-pickup order the buyer creates it. See chapter 5.
9. **Pickup.** At the farm the goods are handed over with a QR handoff check, and photos can be attached as evidence. The order moves to `pickup_confirmed` and then `in_transit`. See chapter 5.
10. **On the road and drop-off.** The trucker's phone sends location check-ins, which the buyer can follow as a live trip. At the destination the trucker records a drop-off check-in. The buyer confirms the delivery (only the buyer can). See chapter 5.
11. **Payment release.** Confirming the delivery marks the escrow. The hourly escrow job then pays the farmer's leg and the trucker's leg, keeping the platform commission (default 5%). A buyer can dispute within 48 hours of delivery confirmation. See chapters 6 and 7.
12. **Ratings.** The parties rate each other. A buyer who has not rated gets one reminder about 48 hours after delivery. See chapter 8.

Order statuses the server uses (wire form): `created`, `pending_payment`, `payment_submitted`, `payment_failed`, `funded`, `awaiting_transport`, `accepted`, `pickup_confirmed`, `in_transit`, `delivered`, `disbursing`, `settled`, `disputed`, `dispute_resolved`, `cancelled`, `rejected`. Chapter 4 gives the transitions.

Sources: `server/src/Helpers/ContactReveal.cs` (OpenOrderStatuses, ClosedOrderStatuses), `server/src/Functions/SyncFunction.cs` (delivery create: trucker or self-pickup buyer; "Only the buyer can confirm delivery"), `server/src/Helpers/CropPhotoKeys.cs` (MaxPerListing), `server/src/Services/EscrowService.cs` (DisputeWindowHours, ESCROW_018), `server/src/Functions/SyncFunction.cs` (DefaultCommissionRate), `infra/lib/stacks/api-stack.ts` (syncTelebirrMock, OrderCronRatingReminders)

## Parts of the system

| Part | What it is | Who uses it |
|------|-----------|-------------|
| Mobile app | Flutter app for Android. Offline first: it stores data on the phone and syncs when online. | Farmers, truckers, buyers |
| Web app | The same Flutter app built for the browser, served at the `app` subdomain. It does not keep the offline database the phone app has. | Farmers, truckers, buyers |
| Admin console | A React web app at the `admin` subdomain. Pages: escrows, disputes, manual payouts, stuck orders, unapplied payments, fraud review, listing reports, reputation appeals, users, revenue, transactions, analytics, audit log, system health, compliance. See chapter 12. | Administrators |
| Website | The public marketing site (Astro) at `www` (prod), with about, how it works, contact, privacy and account deletion pages, in English, Amharic and Afan Oromo. | Public |
| API | One HTTP API on AWS API Gateway. Each group of routes runs as its own small server program (an AWS Lambda function). Login uses Amazon Cognito. | Apps and admin console |
| Database | Amazon DynamoDB tables: users, crops, trips, orders, deliveries, escrows and their audit and ledger, fraud signals, reputation events, ratings, messages, notifications and others. Chapter 13 lists all of them. | Server only |
| File storage | Amazon S3 buckets for crop photos, delivery and handoff photos, appeal photos, and the three web sites. | Server, apps through signed links |
| Scheduled jobs | Timed runs (Amazon EventBridge rules) that expire unpaid orders, settle deadlines, release and refund escrows, replay failed work, run the daily reputation job and send rating reminders. Chapter 13 lists all of them. | Server only |
| Notifications | Phone alerts through Firebase Cloud Messaging (via Amazon SNS), an in-app inbox, and SMS for sign-up codes. See chapter 10. | All users |
| Monitoring | CloudWatch dashboard and alarms that email operators. On in staging and prod, off in dev. See chapter 13. | Operators |

Sources: `admin/src/App.tsx` (routes), `website/src/pages`, `infra/bin/wereda-connect.ts`, `infra/lib/stacks/*.ts`

## Environments

| | dev | staging | prod |
|---|-----|---------|------|
| AWS region | `eu-north-1` (Stockholm) | `me-south-1` (Bahrain) | `me-south-1` (Bahrain) |
| Web app | `dev-app.weredaconnect.com` | `staging-app.weredaconnect.com` | `app.weredaconnect.com` |
| Admin console | `dev-admin.weredaconnect.com` | `staging-admin.weredaconnect.com` | `admin.weredaconnect.com` |
| Website | `dev.weredaconnect.com` | `staging.weredaconnect.com` | `www.weredaconnect.com` |
| API | `https://vhhm8gh9c1.execute-api.eu-north-1.amazonaws.com` | Not recorded in the repo (CDK output `ApiUrl`) | Not recorded in the repo (CDK output `ApiUrl`) |
| Telebirr | Mock gateway | Mock gateway | Real gateway only, never the mock. It is provisioned only when `enableTelebirrLive` is set, which prod does not set today (chapter 13). |
| Fayda | Mock provider (`faydaMode: 'mock'`) | Not set: the live issuer, with client id `PLACEHOLDER` until one is configured | Not set: the live issuer, with client id `PLACEHOLDER` until one is configured |
| SMS codes | Not sent (`SMS_ENABLED=false`); the dev code `123456` is accepted | Sent through Amazon SNS, but the infra notes say staging has no deliverable SMS (SNS sandbox) | Sent through Amazon SNS |
| Monitoring and alarms | Off | On | On |
| How it is deployed | Automatically on every merge to `main` | By hand (workflow dispatch) | By hand (workflow dispatch) |

Other differences that matter to an administrator:

- **Feature flags.** Several behaviours are switched per environment: the farmer and trucker commitments, the escrow ledger, fraud holds and the AI fraud reviewer are on in dev only; the reputation penalties and the pickup and drop-off judgements are off everywhere. Chapter 13 has the full table.
- **Passwords.** Prod requires at least 12 characters with lower case, upper case, a digit and a symbol. Dev and staging require 8 characters with lower case and a digit. This applies to both user pools.
- **Two-step login.** In prod the admin pool requires a second factor (authenticator app or SMS) and the user pool offers it as optional. In dev and staging the admin pool's second factor is optional and the user pool has none.
- **Secrets.** Prod keeps secrets in AWS Secrets Manager. Dev and staging keep them in SSM Parameter Store, seeded by a script before each deploy.
- **Data retention on teardown.** Prod tables, user pools and buckets are kept if a stack is deleted. Dev and staging resources are destroyed with the stack.
- **Dev-only shortcuts.** The OTP bypass, the Fayda bypass, the mock Fayda provider and the mock Telebirr gateway are refused in prod by a check that fails the deploy.

Sources: `infra/lib/config/environments.ts`, `infra/lib/stacks/api-stack.ts` (UserPool, AdminUserPool, devAuthEnv, envScopedSecret, ProductionBypassGuard, syncTelebirrMock), `.github/workflows/deploy-server.yml`, `CLAUDE.md` (dev API URL)

## Languages

The mobile and web app, the admin console and the website each ship in three languages: English (`en`), Amharic (`am`) and Afan Oromo (`om`). Each user picks a preferred language, stored on their account (`custom:preferredLanguage`); phone notifications are sent in the recipient's preferred language.

Sources: `mobile/lib/shared/l10n/app_en.arb`, `app_am.arb`, `app_om.arb`; `admin/src/i18n/{en,am,om}.json`; `website/src/i18n/{en,am,om}.json`; `infra/lib/stacks/api-stack.ts` (UserPool customAttributes, OrderNotifyStreamFunction comment)

## Glossary

| Term | Meaning in WeredaConnect |
|------|-------------------------|
| Woreda | An Ethiopian district. Each user has one on their profile; listings and matching use it. |
| Fayda | Ethiopia's national digital ID. Used to verify identity at sign-up, and again before a large payment (step-up). |
| Step-up | A fresh identity check the server asks for before a payment: a fresh password (error `AUTH_040`) up to 10,000 ETB, a fresh Fayda login (error `AUTH_041`) above 10,000 ETB. |
| Listing | A farmer's crop offer (crop type, quantity, price per kg, photos). |
| Trip | A trucker's offer of transport on a route and date, with capacity. |
| Intent (request) | A buyer's saved description of what they want to buy. New listings are matched against active intents. |
| Match | A listing ranked for a buyer's intent (`GET /match`). |
| Order | A buyer's purchase of quantity from a listing, with a trip or as self-pickup. |
| Self-pickup | An order the buyer collects at the farm, with no trucker. |
| Commitments | The rule (behind `COMMITMENTS_ENABLED`) that a paid order needs the farmer's accept, then the trucker's, each within a deadline. |
| `awaiting_transport` | The order status after transport failed (trucker declined, did not answer or did not come); the buyer decides next. |
| Deadline (T1 to T9) | The order timers, such as the unpaid expiry (T1) or the silent-buyer window (T9). Values are in SSM; see chapters 4 and 13. |
| Delivery | The record of moving one order's goods from farm to buyer. |
| Handoff | The hand-over of goods at pickup or drop-off, proved by a QR scan, photos and check-ins. |
| QR handoff | The farmer's app shows a one-time code; the trucker or self-pickup buyer scans it to confirm pickup. |
| Check-in | A tap in the app that records a moment with location: "I have arrived", "Crops are ready", the drop-off check-in, and the trucker's location pings on the road. |
| Live trip | The buyer's view of the truck's position from the trucker's location check-ins. |
| Escrow | The record of the buyer's money held by the platform until delivery. Statuses include `initiated`, `escrowed`, `held`, `disputed`, `dispute_resolved`, `released`, `refunded`. |
| Leg | One payment out of an escrow: the farmer leg, the trucker (transport) leg, or a refund to the buyer. |
| Escrow ledger | Where `ESCROW_LEDGER_ENABLED` is on (dev), each leg is written as its own ledger row before the payment is sent, so every money movement is tracked separately. |
| Release | Paying the escrow out to the farmer and trucker. |
| Refund | Paying the escrow back to the buyer. |
| Manual payout | A leg the gateway could not pay; an admin pays it in the Telebirr merchant portal and records the reference (chapter 7). |
| Commission | The platform's share of an order, 5% by default. An admin can set another rate on one unpaid order. |
| Dispute | A buyer's or farmer's claim that the delivery went wrong. It freezes the escrow until an admin verdict. |
| Dispute window | 48 hours after delivery confirmation, during which the buyer may still dispute. |
| Held | An escrow status: settlement is paused because a party is suspended, confirmed as fraud, or at risk tier CRITICAL (behind `FRAUD_HOLD_ENABLED`). |
| Signal | A fraud signal row: one user, one signal type, one hour, with a weight. Signals add up to a risk score. |
| Risk tier | LOW, MEDIUM, HIGH or CRITICAL, from the risk score (MEDIUM from 30 points, HIGH from 60, CRITICAL from 100, over 30 days by default). |
| Fraud Review | The admin queue where signals and flagged users are reviewed (chapter 9). |
| Reputation points | Penalty points for unreliable behaviour (declines, no-shows, late cancels). They expire after 90 days. |
| Reputation tier | Warning from 3 points, low from 6, restricted from 10 (default policy). |
| Restriction | A reputation tier that hides a farmer's or trucker's listings from buyers, by default for 14 days. |
| Appeal | A user's request to an admin to excuse a reputation penalty, open for 7 days after the penalty. |
| Earn-back | Points removed for good completed orders (default 2 per 30 days, on orders of 500 ETB or more). |
| Sync | The batch upload of a phone's queued changes through `POST /sync`, and the download of changes made elsewhere. |
| App build gate | The server refuses order commands from an app older than `MIN_ORDER_APP_BUILD` (currently 3) and asks the user to update. |

Sources: `infra/lib/stacks/api-stack.ts` (REPUTATION_POLICY_JSON, order timing parameters, environment flags), `server/src/Helpers/StepUpPolicy.cs` (DefaultThresholdEtb, AUTH_041), `server/src/Services/FraudDetectionService.cs` (DefaultRiskTier*, DefaultRiskWindowDays), `server/src/Helpers/EscrowStatusCompat.cs`, `server/src/Functions/AdminFunction.CommissionChange.cs`, `infra/lib/config/environments.ts`
