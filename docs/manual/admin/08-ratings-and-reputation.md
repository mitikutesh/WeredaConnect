# Ratings and reputation

What this chapter covers: how buyers rate farmers and truckers, how the rating average is stored and shown, and how the reputation system turns broken commitments into penalty points, tiers and restrictions.
It also covers appeals, the admin tools (excuse, uphold, tag, untag, restrict, lift), the repeat restriction that reaches Fraud Review, the good conduct rewards, the scheduled jobs and the feature flags that keep most of this switched off today.
Money effects (payout delays by tier) are in chapter 06, disputes in chapter 07 and Fraud Review in chapter 09.

## 1. What is live today: the flags

Most of the reputation system is built but switched off. Read this table first: it decides whether anything else in this chapter happens in a given environment.

| Flag (config key) | Environment variable | dev | staging | prod | What it switches |
|---|---|---|---|---|---|
| `reputationPenalties` | `REPUTATION_PENALTIES_ENABLED` | off | off | off | Recording of reputation events from orders, the daily job, restrictions and their gates, hiding restricted owners from buyers, owner fields stamped on new listings and trips, the appeal endpoints, the admin write actions, all fraud hooks of section 4.6, tier-based payout delay |
| `timeoutPenalties` | `REPUTATION_TIMEOUT_PENALTIES_ENABLED` | off | off | off | Whether `RESPONSE_EXPIRED` (a request left unanswered) carries points. Off: recorded with 0 points |
| `reputationPublicTags` | `REPUTATION_PUBLIC_TAGS_ENABLED` | off | off | off | Whether buyers see the public tier, the effective rating and the reliability (on listings, trips, match results, `GET /ratings` and `GET /reputation/{userId}`) |
| `conductRewards` | `CONDUCT_REWARDS_ENABLED` | off | off | off | The "verified handoffs" figure on the reputation reads, and banked credits (section 3.7) |
| `pickupClassification` | (see chapter on deliveries) | off | off | off | Produces `NO_SHOW` events (pickup judgement). Without it no `NO_SHOW` event can happen |
| `dropoffClassification` | (see chapter on deliveries) | off | off | off | Produces `DELIVERY_OVERDUE` events. Without it no `DELIVERY_OVERDUE` event can happen |
| `commitmentsEnabled` | (see chapter on orders) | on | off | off | The farmer and trucker accept or decline paid orders. Events about answers (declines, expiries, cancels after accept) only exist on orders made under this flow |

What runs today in every environment, with no flag:

- Buyers rate farmers and truckers, and each rating is added to the ratee's stored sum and count (section 2).
- The hourly rating reminder (section 2.10).
- The reputation reads `GET /reputation/me`, `GET /reputation/me/events` and `GET /reputation/{userId}`. They show the stored state under the default policy. With penalties off nothing is recorded, so every farmer and trucker reads as `good` with 0 points.
- The admin reads of a user's reputation and of the appeals queue.
- The conduct stamp of a settled order is not flagged, but on deployed stacks it does not run yet: the reputation-stream Lambda has no `DELIVERIES_TABLE` variable, so the stamp service is not built (task FUP-550).

Sources: infra/lib/config/environments.ts (reputationPenalties, timeoutPenalties, reputationPublicTags, conductRewards, pickupClassification, dropoffClassification, commitmentsEnabled), infra/lib/stacks/api-stack.ts (ReputationStreamFunction environment), server/src/Helpers/ReputationPolicySettings.cs (ReputationFlags), server/src/Services/ConductStampService.cs (FromEnvironment)

## 2. Ratings

### 2.1 Who can rate whom

Only buyers rate. A buyer rates the farmer of their order, and the trucker when the order was carried by a trucker. Nobody rates a buyer, and farmers and truckers never rate each other.

| Rater | Can rate | Cannot rate |
|---|---|---|
| Buyer | The order's farmer (always). The order's trucker, only when the order has a `truckerId` | Anyone on an order that is not their own |
| Farmer | Nobody (refused with `RATING_UNAUTHORIZED`) | |
| Trucker | Nobody (refused with `RATING_UNAUTHORIZED`) | |

### 2.2 When a rating is accepted

A rating is a `create` operation of entity type `rating` sent through `/sync`. The server checks, in this order:

1. The ratings table is configured. Otherwise `RATING_UNAVAILABLE: Rating sync is not enabled on this environment.`
2. The caller's role is `buyer`. Otherwise `RATING_UNAUTHORIZED: Only buyers can rate counterparties.` and a role-gate fraud signal.
3. The action is `create`. Ratings are immutable: `update` and `delete` get `RATING_VALIDATION: Unsupported action '...'. Ratings are immutable.`
4. A data payload is present.
5. `raterId` equals the signed-in user. Otherwise `RATING_UNAUTHORIZED: raterId must match authenticated user.` and a `ROLE_FORBIDDEN` fraud signal.
6. No field outside `ratingId`, `orderId`, `raterId`, `rateeId`, `rateeRole`, `stars`, `comment`, `createdAt`, `version`. Otherwise `RATING_VALIDATION: Unknown fields: ...`.
7. Field rules: `orderId` and `rateeId` present, `rateeRole` is `farmer` or `trucker`, `stars` is a whole number from 1 to 5, `comment` at most 500 characters.
8. The order exists (`RATING_VALIDATION: Order not found.`) and its buyer is the caller (`RATING_FORBIDDEN: You can only rate your own orders.` plus a `ROLE_FORBIDDEN` signal).
9. The order status is `delivered`, `disbursing` or `settled`. Otherwise `RATING_FORBIDDEN: You can only rate a delivered order (delivered, disbursing or settled).`
10. For a `delivered` order only: the escrow must not be `disputed` or `dispute_resolved` (an escrow on fraud hold counts by the status it was held from). Otherwise `RATING_FORBIDDEN: This order is in dispute and cannot be rated.` If the escrow cannot be read the answer is `The order's payment could not be read. Please try again later.` (retryable).
11. The ratee is the order's farmer (with `rateeRole: farmer`) or its trucker (with `rateeRole: trucker`). Otherwise `RATING_VALIDATION: ratee must be the order's farmer or trucker.`
12. The rating id is exactly `{orderId}:{rateeId}`. Otherwise `RATING_VALIDATION: ratingId must equal '{orderId}:{rateeId}'.`
13. The ratee's account is not being deleted. Otherwise `SYNC_VALIDATION: The rated user has deleted their account.`

There is no time limit in the code: a `settled` order can be rated at any later time.

### 2.3 One rating per order and ratee, no edits

The rating id `{orderId}:{rateeId}` is the table key and the create is conditional on the id not existing. A second rating for the same order and ratee gets the sync status `conflict` with `Rating already exists.` A rating can never be changed or deleted by the buyer. There are no tags: the only content is the star count and the optional comment.

### 2.4 How the rating enters the average

When the users table is configured (it is on deployed stacks), one transaction does three things:

1. Stores the rating with the server-only flag `inAggregate: true`.
2. Adds the stars to the ratee's `ratingSum` and 1 to `ratingCount` on the users row, on condition that the ratee's current role equals `rateeRole` and the account is not being deleted.
3. Upserts the ratee's `HEAL#` marker in the reputation-events table, so the daily job refreshes the copies on their listings (section 8.3).

Branches:

| Case | What is stored | Counts in the stored average |
|---|---|---|
| Normal | Rating with `inAggregate: true`, sum and count increased | Yes |
| The ratee's role changed since the order (condition 2 fails) | Rating alone, `inAggregate: false` | No |
| Rater and ratee are linked accounts: one identity (self-trade rules) or a shared device | Rating with `inAggregate: false` and `aggregateExclusion: linked_accounts`; log line `RATING_OUTSIDE_AGGREGATE` | No. The buyer gets the same success answer either way |
| Another transaction on the ratee's row at the same moment | The same transaction is retried once after 40 ms | Yes, after the retry |

After a successful create the server also, best effort:

- heals the ratee's aggregate if their row has no `ratingsAggregatedAt` yet (section 2.8);
- recomputes the ratee's reputation map with the new rating (only while `reputationPenalties` is on; a failure logs `REPUTATION_COPY_FAILED step=rating_refresh` and the heal marker covers it);
- re-evaluates the order's conduct stamp once, if this rating completes the set the buyer was asked for (section 7).

### 2.5 How the average is calculated

There is no weighting, no recency factor and no minimum count. Every rating in the aggregate counts the same.

| Figure | Formula | Rounding | Absent when |
|---|---|---|---|
| Raw average on `GET /ratings` (`summary.average`) | `ratingSum / ratingCount` | Not rounded (a decimal number) | 0 when there are no ratings |
| `ratingAverage` on the reputation reads | `ratingSum / ratingCount` | One decimal, half up | No ratings |
| `effectiveRating` | `max(1.0, average - min(ratingDeductionMax, ratingDeductionPerPoint x activePoints))` | One decimal, half up, computed from the unrounded average | No ratings |
| `ratingDeduction` (own view only) | rounded `ratingAverage` minus `effectiveRating`, never below 0 | | No ratings |

With the defaults the deduction is 0.1 per active penalty point, at most 1.0, and the result never goes below 1.0. While penalties are off every user has 0 active points, so the effective rating equals the average.

The stored sum and count are used only once the users row carries `ratingsAggregatedAt`. A row without it holds only ratings created since the stored aggregate was deployed, which would understate the history, so it is treated as "no stored ratings". For `GET /ratings` the server then walks the ratings table instead (up to 50 pages, skipping rows with `aggregateExclusion`). The reputation reads (section 8) take the rating average and count from the same walk for such a row, but leave out the effective rating and the deduction until the row is stamped. If that walk fails the read answers without a rating and logs `REPUTATION_RATING_WALK_FAILED`.

### 2.6 Who can read ratings

| Endpoint | Buyer | Farmer or trucker | Errors |
|---|---|---|---|
| `GET /ratings?rateeId=...` | Any farmer's or trucker's ratings | Only their own (`rateeId` must be their id) | 400 `RATING_VALIDATION` (no `rateeId`, bad `rateeRole`, `limit` outside 1 to 50, bad `nextToken`), 403 `RATING_FORBIDDEN`, 500 `RATING_SERVER_ERROR` |
| `GET /ratings/{id}` | A rating whose ratee is a farmer or trucker | Only a rating they received (someone else's and a missing one both answer 403) | 403 `RATING_FORBIDDEN`, 404 `RATING_NOT_FOUND`, 500 |

`limit` defaults to 20. Results are newest first. The refusal is decided from the role before any read, so it never reveals whether an id exists. `summary.effectiveRating` and the `reputation` block are added only with `reputationPublicTags` on and only for the ratee's current role.

### 2.7 Where ratings are shown

- `GET /ratings` summary: on profile and listing screens of the apps.
- The reputation reads (section 8): raw average, count, effective rating.
- The owner fields copied onto listings and trips (`ownerEffectiveRating`, `ownerRatingCount`, section 8.3): only while `reputationPenalties` stamps them and `reputationPublicTags` lets buyers see them. The app shows the effective rating only when the count is above 0.

### 2.8 The rating heal jobs and why they exist

The stored aggregate needs every old rating counted exactly once. Two mechanisms do that:

| Mechanism | When | What it does | Limits |
|---|---|---|---|
| `reputation_backfill_ratings` (order-cron action, by hand, once per environment) | Invoked manually | Walks farmers and truckers on `RoleWaredaIndex`, then scans the users table for farmers and truckers the index does not list (no woreda) and that have no `ratingsAggregatedAt`. For each, adds every rating not yet flagged `inAggregate` and stamps `ratingsAggregatedAt` | 99 ratings per transaction; a run stops at its 4 minute share and reports `scanCursor`, which the next run takes as `scanFrom` |
| Rating heal (`SyncFunction.RatingHeal`, `RatingAggregateHeal`) | Right after a rating create, when the ratee row read before the create has no `ratingsAggregatedAt` and is still in the rated role | The same add-and-stamp for that one user, before the reputation refresh reads the row | At most 99 ratings (one transaction, up to 5 pages read). More than that: logs `RATING_AGGREGATE_HEAL_SKIPPED` and leaves the user to the backfill |

Both count each rating once even against a concurrent create: each added rating is flagged `inAggregate` in the same transaction on condition the flag is absent, and the stamp is conditional on `ratingsAggregatedAt` being absent. A lost race cancels the whole transaction and writes nothing. Log lines: `RATING_AGGREGATE_HEALED`, `RATING_AGGREGATE_HEAL_FAILED`, `REPUTATION_BACKFILL`. Ratings stored outside the aggregate on purpose (`aggregateExclusion`) are never added. The backfill is not flagged.

### 2.9 Offline rating submission

- Phone app: the rating is written to the local database first, then queued as a `rating` `create` operation for the next sync. A failed enqueue does not show as a save failure. The rate dialog starts at 5 stars and allows a comment of up to 500 characters. Before showing the "Rate" button the app asks the server `GET /ratings/{orderId}:{rateeId}`; offline it falls back to the local copy. The rating section appears on orders that are `delivered`, `disbursing` or `settled`, for the farmer and, when present, the trucker.
- Web app: no offline queue. The rating is sent to `/sync` at once.
- Offline, the app does not compute a public average from local data (the device only holds ratings it wrote); it shows no rating instead.

### 2.10 The rating reminder

Not behind a flag. Every hour the order-cron action `rating_reminders` reads the deliveries confirmed between 51 and 48 hours ago (so each delivery gets three hourly tries; nothing older is backfilled). For each delivery it stamps `ratingReminderAt` on the order once, and the order notifier sends the buyer `rating_reminder` ("Rate your order"). Nothing is written when:

- the delivery names no order or is no longer the order's active delivery;
- the order is not `delivered`, `disbursing` or `settled`, or was reminded already;
- there is any sign of a dispute: `disputeOverride*` on the order, `disputedAt`, `disputedBy` or `disputeResolution` on the delivery, or an escrow `disputed` or `dispute_resolved` (an unreadable escrow skips the order this run);
- the buyer's account is being deleted or is no longer a buyer;
- every ratee is already rated (the farmer, and the trucker of a trucked order; a ratee being deleted does not count).

Limits per run: 50 deliveries per page, at most 20 pages, 4 minutes. The marker never says which ratee is missing, because the farmer and the trucker also read the order.

### 2.11 An admin role change

`change_role` (chapter "02 Accounts and sign-in", section 12) writes the new role together with the stored rating of that role, so the user's average shows only the ratings received in the new role:

1. Reads the users row (role and `ratingCount`) and every rating the user received.
2. Counts the stars of the ratings whose `rateeRole` is the new role. Ratings between linked accounts never count. A change to `buyer` leaves 0 ratings, because buyers are never rated.
3. Writes the role, `ratingSum`, `ratingCount` and `ratingsAggregatedAt` on the users row, and flips `inAggregate` on each rating whose flag must change (up to 99 of them), in one transaction. The users row is written only if its role and count are still the ones read.
4. If a rating, a heal or the backfill got there first, the transaction is cancelled and, after a short wait (a quarter to three quarters of a second, longer each time), the change starts again from step 1, up to three times. After that the admin gets `500 ADMIN_500` and nothing of the last try is written.
5. More than 99 flags to change: the rest are written after step 3, in their own transactions. The row then already holds the new role's exact rating and its stamp, so nothing can count those ratings twice. A flag that keeps losing its race (three tries, reading the flags again each time) is left as it was: the role change still stands, the server logs `RATING_ROLE_FLAGS_LEFT`, and the next role change of that user sets it. No flag is ever written before the users row, so a change that gives up leaves an unstamped row exactly as it was for the backfill.

Changing the role back later recounts the ratings of that role, old ones included. A user who was never stamped (no `ratingsAggregatedAt`) is stamped by the change. Points, tier and restriction follow the person, not the role. Listings and trips created before the change keep the owner fields they had (section 8.3).

A rating created in the second before the change can be left out of the count (the ratings index lags by about a second); the next role change of that user recounts every rating.

Sources: server/src/Functions/SyncFunction.cs (ProcessRatingAsync, ValidateRatingFields, RefuseRatingOfDisputedEscrowAsync, AllowedRatingFields), server/src/Functions/SyncFunction.AbuseFlags.cs (RatingLinkedAccountsReasonAsync), server/src/Data/RatingRepository.cs (CreateWithAggregateAsync, CreateOutsideAggregateAsync, GetSummaryAsync), server/src/Helpers/RatingRules.cs, server/src/Functions/RatingFunction.cs, server/src/Helpers/ReputationPolicy.cs (EffectiveRating), server/src/Helpers/ReputationReadModels.cs (Average), server/src/Helpers/ReputationGate.cs (StoredRatings), server/src/Functions/SyncFunction.RatingHeal.cs, server/src/Services/RatingAggregateHeal.cs, server/src/Services/ReputationJobs.cs (RatingAggregateBackfill), server/src/Functions/OrderCronFunction.RatingReminders.cs, mobile/lib/features/rating/data/repositories/rating_repository.dart, mobile/lib/features/rating/data/repositories/web_rating_repository.dart, mobile/lib/features/rating/presentation/widgets/rate_counterparty_dialog.dart, mobile/lib/features/rating/presentation/widgets/rate_counterparties_section.dart, server/src/Services/RatingRoleRebuild.cs, server/src/Functions/AdminFunction.cs (ApplyUserActionAsync)

## 3. Reputation points

### 3.1 Who has a reputation

Only farmers and truckers. Buyers have no reputation, no points and no tier. A buyer whose paid orders are declined again and again gets a fraud signal instead (section 4.6).

Points come only from changes the server itself made to orders. No user can file a penalty against another, and no app sends points or tiers.

### 3.2 How an event is produced

1. An order row changes. The orders table stream delivers the change to the `reputation-stream` Lambda. A filter lets through only changes where `farmerResponse` became `declined` or `expired`, `truckerResponse` became `declined`, `expired` or `cancelled`, `transportFailure` is set, `cancelReason` is `farmer_cancelled` or `farmer_no_show`, or `status` is `settled` or `disputed`.
2. With `reputationPenalties` off, every record is acknowledged without a write (log `REPUTATION_STREAM_DISABLED`, once per container). Nothing is recorded retroactively when the flag later goes on.
3. `ReputationRecordProcessor` compares the old and new order images and derives candidates (rules R1 to R13 below). For an expiry with `timeoutPenalties` on, it checks whether the party has a registered device.
4. `ReputationService.RecordAsync` reads the party's users row and all their event rows (strongly consistent), scores the candidate, and commits the event, the recomputed aggregate, any restriction, earn-back, tier row and heal marker in one transaction, conditioned on the version of the stored map. On a version conflict it re-reads and tries again, up to 5 times.
5. Each event has a fixed slot id (for example `REQUEST#{orderId}`). A slot that already exists is a replay and writes nothing, so a record can be processed twice safely.
6. A user with no users row, or whose account is being deleted, is skipped (`REPUTATION_SKIPPED`).
7. If handling throws, the record is parked in the SQS queue `{prefix}-reputation-parked` (only the order attributes the derivation needs) and the stream moves on. The hourly `reputation_unpark` replays it. Only if parking also fails is the record reported as a failure (the stream retries it 10 times within 24 hours, then sends it to `{prefix}-reputation-dlq`). A parked message that fails 5 times goes to `{prefix}-reputation-parked-dlq`.

### 3.3 Event types and their points

Default values come from the policy parameter (section 3.10). "Base" is before the caps.

| Code | Party | Trigger (as the server sees the order) | Slot | Default points | Policy key |
|---|---|---|---|---|---|
| `DECLINED_REQUEST` | farmer | `farmerResponse` changed to `declined` (R1) | `REQUEST#{orderId}` | 1, with caps | `declinePoints` |
| `RESPONSE_EXPIRED` | farmer | `farmerResponse` changed to `expired` (R2) | `REQUEST#{orderId}` | 1, only with `timeoutPenalties` on and a registered device; with caps | `expiryPoints` |
| `DECLINED_REQUEST` | trucker | `truckerResponse` went from `pending` to `declined`, or from `pending` to `cancelled` because the trip was cancelled (R3, R5) | `REQUEST#{orderId}` | 1, with caps | `declinePoints` |
| `RESPONSE_EXPIRED` | trucker | `truckerResponse` went from `pending` to `expired` (R4) | `REQUEST#{orderId}` | as for the farmer | `expiryPoints` |
| `CANCELLED_AFTER_ACCEPT` | trucker | `truckerResponse` went from `accepted` to `cancelled` with `transportFailure: trucker_cancelled` (R6) | `CANCEL#{orderId}` | 3 | `cancelPoints` |
| `CANCELLED_AFTER_ACCEPT` | farmer | Order cancelled with `cancelReason: farmer_cancelled` from status `accepted` (R8) | `CANCEL#{orderId}` | 3 | `cancelPoints` |
| `LATE_CANCEL` | farmer, trucker | A `CANCELLED_AFTER_ACCEPT` that happened 24 hours or less before the order's `pickupDate` | as above | 4 | `lateCancelPoints`, `lateCancelHours` |
| `TRIP_CANCELLED_WITH_BOOKINGS` | trucker | `truckerResponse` went from `accepted` to `cancelled` with `transportFailure: trip_cancelled` (R7). One event per trip: the other orders of the same trip hit the same slot | `TRIP_CANCEL#{tripId}` | 3, or 4 when late | `tripCancelPoints`, `tripLateCancelPoints` |
| `NO_SHOW` | trucker | `transportFailure` became `trucker_no_show` (R10, needs `pickupClassification`) | `NOSHOW#{orderId}` | 5 | `noShowPoints` |
| `NO_SHOW` | farmer | `cancelReason` became `farmer_no_show` (R11, needs `pickupClassification`). The trucker, or the buyer on a self-pickup, is recorded as the reporter | `NOSHOW#{orderId}` | 5 | `noShowPoints` |
| `DELIVERY_OVERDUE` | trucker | Order moved to `disputed` with `disputeReason: delivery_overdue` (R12, needs `dropoffClassification`) | `OVERDUE#{orderId}` | 5, plus a restriction with no end (section 4) | `overduePoints` |
| `CANCELLED_TRANSPORT_FAILED` | farmer | Order cancelled with `farmer_cancelled` from status `awaiting_transport` (R9) | `CANCEL#{orderId}` | 0 (`no_fault`), never penalised | |
| `ORDER_COMPLETED` | farmer, and the trucker when `fulfillment` is trucker and `truckerResponse` is `accepted` | Order reached `settled` (R13) | `COMPLETED#{orderId}` | 0. Counts for reliability, earn-back and credits | |

Rules that hold for every record:

- A response field missing from the old order image (an order made before the commitments flow) never yields a penalty.
- The farmer's two cancels are told apart by the old status, never by `faultParty`.
- Not events: `trip_full` and `failed_capacity` (a race the system caused), buyer and system cancels, a trucker who was never asked, and a farmer's `rejected` through a dispute verdict.
- A record with no server time (`updatedAt` missing and no stream time) records nothing.
- A cancel is "late" when it happened at or after `pickupDate` minus `lateCancelHours` (24). An order with no readable `pickupDate` is never late.

### 3.4 Caps and zero points

The caps apply only to `DECLINED_REQUEST` and `RESPONSE_EXPIRED` with base points above 0. The first rule that fires gives the event 0 points. The event is still recorded with 0 points and a reason, so the party sees it and why. A partial point is never given.

| Order | Zero reason | Rule |
|---|---|---|
| 1 | `suspended` | The account is suspended |
| 2 | `restricted` | A restriction (any cause) covered the moment of the event, because the restriction blocked the accept anyway |
| 3 | `short_window` | Expiries only: the request gave less than `expiryMinWindowHours` (12) to answer, or a timestamp is missing. Farmer window: payment verified to farmer deadline. Trucker window: asked to trucker deadline. 0 turns the rule off |
| 4 | `pair_cap` | A counted decline or expiry for the same buyer lies within `pairCapDays` (30) before or after |
| 5 | `daily_cap` | Some 24 hour window containing the event would pass `dailyCapPoints` (6) |
| 6 | `request_cap` | Active points from declines and expiries would pass `requestPointsMax` (9) at some moment of this event's life. So declines and expiries alone can reach "Low reputation" but never a restriction |

Other zero reasons, set before the caps:

| Zero reason | When |
|---|---|
| `timeout_penalties_off` | `RESPONSE_EXPIRED` while `timeoutPenalties` is off |
| `not_reachable` | `RESPONSE_EXPIRED` and the party had no registered device |
| `no_fault` | `CANCELLED_TRANSPORT_FAILED`, or any event whose policy value is set to 0 |

"Counted" means a decline or expiry with points above 0 that was not excused. Expired rows still count for the windows. All window rules look both ways in time from the event, so the result does not depend on the order in which the stream delivers events.

### 3.5 Active points and expiry

- `activePoints` is the sum of `points - earnedBack` over penalty rows that are `active` and whose `pointsExpireAt` has not passed.
- Every penalty and completion row gets `pointsExpireAt = occurredAt + pointsLifeDays` (90 days). The daily job then marks it `expired`. Reads never show an expired point even before the job runs.
- An excused event stops counting at once.
- Row retention (database TTL): penalty, restriction, override and tier rows 400 days after recording; completion rows 100 days after the order; heal markers 7 days.

### 3.6 Earn-back

A completed order can take 1 point back from the oldest active penalty that still has points left. All five rules must hold:

1. The order total is at least `earnBackMinOrderEtb` (500 ETB), and `earnBackPer30Days` is above 0.
2. Fewer than `earnBackPer30Days` (2) earners in every 30 day window containing this completion, looking both ways.
3. No earner from the same buyer within `earnBackBuyerRepeatDays` (90) before or after.
4. A clean order: no `SELF_TRADE` or `SHARED_DEVICE_TRADE` fraud signal on the order for the party or the buyer. When the fraud service is not configured there is no earn-back.
5. There is an active penalty with points left. The target is the one with the oldest `occurredAt`.

An "earner" is a completion that earned a point back or banked a credit. The target row gets `earnedBack + 1`; the completion row records `earnBackEventId`. Earn-back never lifts a restriction. An order that went through a dispute ends at `dispute_resolved`, not `settled`, so it never completes.

### 3.7 Banked credit (behind `conductRewards`)

Server only, nothing shows in the apps. Acts only while `reputationPenalties` records events.

- Bank: a completion with nothing to earn back banks one credit when the party has no active points, rules 1 to 4 above hold (a bank counts as an earner), the party holds fewer than 2 credits, and the party's own conduct stamp of the order is counted and fully earned (every offered step taken). Only farmers and truckers bank. The completion row gets `creditBanked: true`.
- Hold: a credit lasts `pointsLifeDays` (90) from its order. At most 2 are held.
- Spend: a penalty worth exactly 1 point after the caps spends the oldest held credit. It keeps its 1 point (the caps still count it and it can be appealed) but is recorded with `earnedBack: 1`, so active points do not move, no restriction starts and no `penalty_recorded` notice is sent. `NO_SHOW` and `DELIVERY_OVERDUE` never spend a credit.
- An admin excuse of a penalty that spent a credit gives the credit back while it is within its 90 days (only the newest 2 count). The expiry of the penalty does not.
- Today no credit can be banked on deployed stacks, because the conduct stamp is not written there yet (section 1).

### 3.8 Tiers

| Tier | Condition (checked top to bottom) | Effect |
|---|---|---|
| `restricted` | A restriction is in force, or the account is suspended | See section 4.3. Buyers see it as `low` |
| `low` | An admin "Low reputation" tag is in force, or active points are `lowAt` (6) or more | Buyers see the "Low reputation" label, the lowered rating, and must confirm before ordering. Payee waits like a new payee (chapter 06) |
| `warning` | Active points are `lowAt` or more but an admin "untag" is in force, or active points are `warningAt` (3) or more | Private. Buyers see the same as `good` |
| `good` | Otherwise (0 to 2 points with defaults) | Nothing |

Public tier (what a buyer gets): `good` for `good` and `warning`, `low` for `low` and `restricted`. The restriction dates are never shown to buyers. When the stored tier changes, a `TIER#` row is written; it triggers the `tier_changed` notification to the party.

### 3.9 Reliability

`reliabilityPct = round(100 x completed / (completed + faultCancels + noShows))`, a whole percent rounded half up, over events of the last 90 days that are not excused. It is absent while the denominator is below `reliabilityMinOrders` (3).

- completed: `ORDER_COMPLETED`
- faultCancels: `CANCELLED_AFTER_ACCEPT`, `LATE_CANCEL`, `TRIP_CANCELLED_WITH_BOOKINGS`
- noShows: `NO_SHOW`, `DELIVERY_OVERDUE`
- Declines and expiries do not count.

The buyer's match ranking uses the owner's reliability (weight 0.10, a missing value counts as 70 percent). The tier itself is not a ranking term in the code.

### 3.10 The policy parameter

All numbers live in one SSM String parameter, `/{prefix}/reputation/policy`, holding JSON. The CDK writes the defaults below. Every Lambda that recomputes a reputation gets its name in `REPUTATION_POLICY_PARAM`. It is read once per Lambda container and kept for the container's life. It is read only while `reputationPenalties` is on; otherwise the code defaults are used.

A key that is missing, not a number, not a whole number where one is required, or out of range keeps its default and logs `REPUTATION_POLICY_INVALID key=...` (alarmed). An unreadable parameter or bad JSON gives all defaults. If the thresholds break their order (`warningAt < lowAt < restrictAt` and `requestPointsMax < restrictAt`), all four fall back to their defaults.

| Key | Default | Allowed range | Meaning |
|---|---|---|---|
| `declinePoints` | 1 | 0 to 10 | Points for a decline |
| `expiryPoints` | 1 | 0 to 10 | Points for an expiry |
| `cancelPoints` | 3 | 0 to 10 | Cancel after accept |
| `lateCancelPoints` | 4 | 0 to 10 | Late cancel |
| `tripCancelPoints` | 3 | 0 to 10 | Trip cancelled with bookings |
| `tripLateCancelPoints` | 4 | 0 to 10 | Same, late |
| `noShowPoints` | 5 | 0 to 20 | No-show |
| `overduePoints` | 5 | 0 to 20 | Delivery overdue |
| `lateCancelHours` | 24 | 1 to 168 | How close to pickup a cancel is late |
| `pointsLifeDays` | 90 | 7 to 365 | Life of a point and of a credit |
| `pairCapDays` | 30 | 1 to 365 | Pair cap window |
| `dailyCapPoints` | 6 | 1 to 50 | Daily cap |
| `expiryMinWindowHours` | 12 | 0 to 24 | Shortest request window that can be penalised (0: off) |
| `requestPointsMax` | 9 | 1 to 100 | Most active points from declines and expiries |
| `warningAt` | 3 | 1 to 50 | `warning` tier |
| `lowAt` | 6 | 2 to 50 | `low` tier |
| `restrictAt` | 10 | 3 to 100 | Points restriction |
| `restrictionDays` | 14 | 1 to 90 | Length of a points restriction; default end of an upheld overdue review |
| `repeatWindowDays` | 365 | 30 to 730 | Repeat restriction window |
| `ratingDeductionPerPoint` | 0.1 | 0 to 1 | Rating deduction per active point |
| `ratingDeductionMax` | 1.0 | 0 to 4 | Largest rating deduction |
| `reliabilityMinOrders` | 3 | 1 to 50 | Orders before reliability shows |
| `earnBackMinOrderEtb` | 500 | 0 to 100000 | Smallest order that earns back |
| `earnBackPer30Days` | 2 | 0 to 30 | Earners per 30 days |
| `earnBackBuyerRepeatDays` | 90 | 0 to 365 | One earner per buyer in this window |
| `appealWindowDays` | 7 | 1 to 30 | Days after recording to appeal |
| `tagMaxDays` | 90 | 1 to 365 | Longest admin tag or untag |
| `adminRestrictMaxDays` | 365 | 1 to 730 | Longest admin restriction or overdue review end |
| `buyerDeclineSignalCount` | 3 | 2 to 50 | Buyer decline pattern count |
| `buyerDeclineSignalDays` | 30 | 1 to 365 | Buyer decline pattern window |
| `eventsReadCap` | 2000 | 100 to 10000 | Most event rows read per user (`REPUTATION_EVENTS_TRUNCATED` past it) |

After changing the parameter, run `reputation_recompute_all` (section 9) so stored aggregates follow the new policy. Lambda containers already running keep the old values until they are replaced.

### 3.11 Where the score is stored

The users row holds a `reputation` map: version, tier, active points, the three 90 day counts, reliability, effective rating, the restriction (cause, since, until), the override (tag, reason, until), `nextChangeAt` and the last event written. Separately it holds `ratingSum`, `ratingCount` and `ratingsAggregatedAt`.

`nextChangeAt` is the earliest moment a value would change with no new event (a point expiry, a row leaving the 90 day window, a restriction or override end). A read after that moment recomputes from the event rows instead of trusting the map, so no screen ever shows an expired point or an ended restriction.

Components:

| Component | Job |
|---|---|
| `ReputationStreamFunction` | Stream consumer; parks failures; writes the conduct stamp of a settled order before the penalty logic |
| `ReputationRecordProcessor` | Derives candidates from one record and records them; also used by `reputation_unpark` |
| `ReputationService` | Records events, refreshes after a rating, settles due rows daily, admin actions, reads |
| `ReputationPolicy` | The pure rules: points, caps, tiers, effective rating, reliability, restriction start, earn-back, credits |
| `ReputationJobs` | The daily job, recompute, unpark, rating backfill, owner copy stamp |
| `ReputationFraudHooks` | Fraud signals after a recorded event (section 4.6) |

### 3.12 Notifications to the party

| Notification | Sent when | Content |
|---|---|---|
| `penalty_recorded` | A penalty row is inserted with `points - earnedBack` above 0 | The event, the points, the active points after it. Tap opens My reputation |
| `tier_changed` | A `TIER#` row is inserted | From and to tier; the restriction end when the new tier is `restricted` |
| `appeal_decided` | An admin excused or upheld an event | The decision and the admin's note |

Sources: server/src/Functions/ReputationStreamFunction.cs, server/src/Services/ReputationRecordProcessor.cs, server/src/Helpers/ReputationDerivation.cs (Derive), server/src/Helpers/ReputationPolicy.cs (BasePoints, Score, CapReason, Tier, ActivePoints, ReliabilityPct, EarnBackAllowed, EarnBackTarget, HeldCredits), server/src/Services/ReputationService.cs (RecordAsync, PlanAsync, BanksCreditAsync, SpendsCredit), server/src/Models/ReputationDtos.cs (ReputationCodes, ReputationZeroReasons, ReputationTiers), server/src/Helpers/ReputationPolicySettings.cs (Parse, LoadForContainer), infra/lib/stacks/api-stack.ts (REPUTATION_POLICY_JSON, ReputationPolicy parameter, reputation stream filters and queues), server/src/Helpers/MatchScoring.cs (WReliability, ReliabilityNeutral), server/src/Services/NotificationRules.cs (DeriveReputation, DeriveAppealDecided)

## 4. Restrictions

### 4.1 Causes

| Cause | Started by | Length | Ended by |
|---|---|---|---|
| `points` | A newly recorded penalty with net points above 0 that brings active points to `restrictAt` (10) or more while no restriction of any cause is in force | `restrictionDays` (14) from the moment it starts | Its end date; admin lift; an excuse that takes active points below `restrictAt` |
| `delivery_overdue` | Every `DELIVERY_OVERDUE` event (whatever its points) | No end until an admin decides the review | Admin uphold (sets an end, default now + 14 days, at most 365); admin excuse of that event (lifts it); admin lift |
| `admin` | An admin `restrict` action | The date the admin sets, at most `adminRestrictMaxDays` (365) ahead | Its end date; admin lift |

Points added while a restriction is in force do not extend it. A read or the daily job never starts a restriction: only recording a penalty does. If a points restriction ends while active points are still 10 or more, the tier becomes `low` and the next penalty with points restricts again. A penalty that a banked credit earned back has 0 net points and starts nothing.

When a `DELIVERY_OVERDUE` is recorded, the event row is put into admin review (`appealStatus: review`), so it appears in the "Overdue delivery reviews" tab.

### 4.2 Statuses of a restriction row

| From | To | Trigger |
|---|---|---|
| (none) | `active` | Event recording, or admin restrict |
| `active` | `ended` | Its `until` passed. Reads treat it as ended at once; the daily job writes the status |
| `active` | `lifted` | Admin lift, or an excuse (records `liftedAt`, `liftedBy`; an admin lift also `liftReason`) |
| `active` (no end) | `active` (with end) | Admin uphold of the overdue review |

### 4.3 What a restricted farmer or trucker cannot do

All checks need `reputationPenalties` on.

| Action | Result |
|---|---|
| Create a crop listing (farmer) | Refused with `REPUTATION_RESTRICTED` |
| Create a trip (trucker) | Refused with `REPUTATION_RESTRICTED` |
| Accept a paid order (farmer or trucker commitment) | Refused with `REPUTATION_RESTRICTED`. A replayed accept from before the restriction still succeeds. Declining stays allowed (0 points, reason `restricted`) |
| A buyer creates an order on their listing or with their trip | Refused: `REPUTATION_RESTRICTED: counterparty: This farmer or trucker can't take new orders right now.` (the same applies to a suspended owner). The owner's row is read strongly consistent; if it cannot be read: `The seller's account could not be checked. Please try again later.` An order that already exists is not refused |
| Appear in a buyer's browse | Crops, trips and match candidates whose stored `ownerTier` is `restricted` are left out of buyer browse. Never hidden from the owner's own list or a read by id |
| Existing orders | Continue normally |
| Payouts | Paid like a flagged payee (chapter 06) |

The message the restricted user gets: `Your account can't take new orders until {date}. Your current orders continue.`, or, during an overdue review, `Your account can't take new orders while it is under review. Your current orders continue.` An app that sends no readable `X-App-Build` (build 1 or older) gets the same sentence under `ORDER_VALIDATION` (orders) or `SYNC_VALIDATION` (other entities), codes every client treats as permanent.

### 4.4 Repeat restrictions and Fraud Review (FUP-200)

Behind `reputationPenalties`, so not live anywhere today.

What counts as a repeat:

1. A recorded event starts a new restriction of cause `points` (section 4.1).
2. Among the event rows the record already read, there is an earlier restriction of cause `points` whose start lies before the new one and no more than `repeatWindowDays` (365) days before it.
3. Whatever became of the earlier one counts: ended or lifted.
4. Restrictions of cause `delivery_overdue` or `admin` never start a repeat and never count as the earlier one.
5. Restriction rows are kept 400 days, so an earlier restriction older than that is no longer seen.
6. The check runs after the credit spend is decided: a penalty a credit earned back starts no restriction and so writes no signal.

What happens:

1. After the event's transaction commits, the fraud hook checks whether a `REPUTATION_REPEAT_RESTRICTION` row already exists for the party with the new restriction as its entity. If so, it writes nothing (a rerun never writes a second row).
2. Otherwise it writes the fraud signal `REPUTATION_REPEAT_RESTRICTION` on the farmer or trucker:
   - entity type `reputation_restriction`, entity id the new `RESTRICTION#{time}` row;
   - weight 0, so the risk score does not move; severity `low`;
   - a hard signal, so Fraud Review offers no whitelist;
   - description: `The {farmer|trucker} was restricted for reputation points again on {new day}. An earlier points restriction began on {earlier day} ({ended|lifted}), within the 365 day repeat window.` No name or phone number.
3. A failure logs `REPUTATION_FRAUD_HOOK_FAILED hook=repeat_restriction code=...` and never fails the event. The existing reputation fraud hook alarm counts it.

What the admin sees in Fraud Review (chapter 09): a pending row under the user with the raw type `REPUTATION_REPEAT_RESTRICTION`, the entity column `reputation_restriction RESTRICTION#...`, no "Transaction timeline" link (the row names no order), and the user's score unchanged. The actions are Approve (closes the row; it never counted toward the score) and Reject, which suspends the account and signs the user out. Fraud signal rows expire 30 days after they are written.

### 4.5 Fraud hooks of a recorded event

All run right after the event commits, only while `reputationPenalties` is on, once per event, and best effort.

| Event | Fraud effect |
|---|---|
| `NO_SHOW` or `DELIVERY_OVERDUE` with points above 0 | The same-named signal on the penalised party, the order as entity. A farmer no-show decided by the trucker's or self-pickup buyer's check-in goes through the attribution guard (one per order, one per reporter and party, two per party in 30 days) |
| `DECLINED_REQUEST` or `RESPONSE_EXPIRED` (with or without points) | Checks the order's buyer for the buyer decline pattern (`buyerDeclineSignalCount` 3 within `buyerDeclineSignalDays` 30, by at least two different farmers or truckers) and writes `BUYER_DECLINE_PATTERN` on the buyer |
| A new points restriction that is a repeat | `REPUTATION_REPEAT_RESTRICTION` (section 4.4) |

Failures log `REPUTATION_FRAUD_HOOK_FAILED hook=reliability`, `hook=buyer_decline` or `hook=repeat_restriction`.

Sources: server/src/Services/ReputationService.cs (PlanAsync, RestrictionRow), server/src/Helpers/ReputationPolicy.cs (StartsPointsRestriction, EarlierPointsRestriction, RestrictionCovering, ActiveRestriction), server/src/Helpers/ReputationGate.cs (CheckOwn, CheckCounterparty, ForClient), server/src/Functions/SyncFunction.Reputation.cs (RefuseIfRestricted, RefuseRestrictedCounterpartyAsync), server/src/Functions/SyncFunction.cs (crop and trip create, order create), server/src/Functions/SyncFunction.Commitments.cs, server/src/Helpers/OwnerReputationView.cs (IsRestrictedOwner), server/src/Functions/CropFunction.cs, server/src/Functions/TripFunction.cs, server/src/Functions/MatchFunction.cs, server/src/Services/ReputationFraudHooks.cs, server/src/Services/FraudDetectionService.cs (ReputationRepeatRestrictionSignal, SignalWeight, SignalSeverity, IsSoftSignal, SignalTtlDays), admin/src/pages/FraudReviewPage.tsx, infra/lib/stacks/monitoring-stack.ts

## 5. Restricted, tagged, suspended, disabled

| State | Set by | Effect | Ends |
|---|---|---|---|
| Restricted | Points, overdue delivery, or admin `restrict` | No new listings, trips or accepts; buyers cannot order from them; hidden from buyer browse; existing orders continue | End date, lift, or excuse (section 4) |
| Tagged "Low reputation" (override `low`) | Admin `tag` | Tier `low` whatever the points (unless restricted). Buyers see the label | The admin's end date (at most 90 days), or a later tag or untag replaces it |
| Untagged (override `clear`) | Admin `untag` | Hides the label: with 6 or more points the tier is `warning` instead of `low`. Never lifts a restriction | The admin's end date (at most 90 days), or a later tag or untag replaces it |
| Suspended | Admin suspend, or a Fraud Review reject | Users row `suspended: true`. The reputation tier is stored as `restricted`, the copies on listings are refreshed in the same request (and a heal marker covers a failure), buyers cannot order from them, declines and expiries get 0 points (`suspended`), appeals are refused (`AUTH_025 Account suspended.`) | Admin unsuspend |
| Disabled | Part of a suspend | The Cognito sign-in account is disabled and every refresh token revoked, so the user cannot sign in | Unsuspend re-enables it |

Only one tag or untag is in force at a time: the newest replaces every earlier one (status `replaced`).

Sources: server/src/Services/ReputationService.Admin.cs (ApplyAdminActionAsync, RefreshAfterSuspensionAsync), server/src/Helpers/ReputationPolicy.cs (Tier, ActiveOverride, CapReason), server/src/Functions/AdminFunction.cs (suspend, unsuspend, Cognito actions), server/src/Functions/AdminFunction.Reputation.cs (MarkReputationCopyDueAsync, RefreshReputationAfterSuspensionAsync), server/src/Helpers/AccountDeletionGuard.cs

## 6. Appeals and admin decisions

### 6.1 How a farmer or trucker appeals

Both appeal endpoints need `reputationPenalties` on. Off, they answer `503 REPUTATION_UNAVAILABLE` ("Appeals are not available yet.").

Optional photo first:

1. `POST /reputation/appeals/photo-url` with `sizeBytes` (1 to 204,800 bytes) and `contentType` (`image/webp` or `image/jpeg`, default `image/webp`).
2. The server returns a pre-signed upload URL valid 900 seconds and a `photoRef` of the form `uploads/appeals/{userId}/{random id}.{ext}`. The URL only accepts a file of exactly that size and type.

Then the appeal:

1. `POST /reputation/events/{eventId}/appeal` with `text` (1 to 500 characters after trimming) and optional `photoRef`.
2. Refusals checked in this order: buyer (403 `REPUTATION_FORBIDDEN`), flag off (503), no users row (404), account being deleted (410 `ACCOUNT_004`), suspended (403 `AUTH_025`), bad text (400 `REPUTATION_VALIDATION`), a `photoRef` not under the caller's own prefix (400).
3. The event is looked up under the caller's own id, so nobody can appeal another user's event (404 `REPUTATION_EVENT_NOT_FOUND`; also for system rows).
4. If the event already has appeal text: the same text and photo again answers 200 with `alreadyAppealed: true` and writes nothing; anything different is 409 `REPUTATION_APPEAL_EXISTS`.
5. The event must be appealable: a penalty code, points above 0, still active and not expired, recorded no more than `appealWindowDays` (7) days ago, and no appeal text yet. Otherwise 409 `REPUTATION_APPEAL_CLOSED`.
6. If a photo is named, it must exist in the bucket (400 otherwise).
7. The row gets the text, photo and `appealTextAt`. A normal event becomes `appealStatus: pending` and joins the queue. An event already in admin review (an overdue delivery) keeps `review`; the text is added to it.
8. A transaction audit row `reputation_appealed` is written with the event id. The appeal text is never logged or audited.

One appeal per event. An event an admin upheld without any party text (an overdue review decided before the trucker wrote) can still be appealed once by the party within the window; an event that has the party's text never reopens.

The app: sending an appeal needs a connection; the text is kept on the device as a draft until it is sent. The photo must be a JPEG or WebP of at most 200 KB.

### 6.2 The Reputation Appeals queue (admin)

Admin console page "Reputation Appeals" (`/reputation-appeals`), backed by `GET /admin/reputation/appeals?status=pending|review`.

| Tab | Status | What is in it |
|---|---|---|
| Appeals | `pending` | Penalties a farmer or trucker asked to excuse |
| Overdue delivery reviews | `review` | `DELIVERY_OVERDUE` events; the trucker is restricted until you decide |

Oldest first (by the time the appeal or review opened). Each item shows the user, role, display name, event code, points, when it happened, the order (or trip for a trip cancel), the appeal text and when it was written, and a photo link valid 10 minutes. Page size 1 to 100, default 50.

The daily job logs `REPUTATION_APPEAL_OVERDUE count=n` and `REPUTATION_REVIEW_OVERDUE count=n` when items have waited more than 7 days.

### 6.3 Excuse or uphold

`POST /admin/users/{userId}/reputation/events/{eventId}/decision` with `decision` (`excuse` or `uphold`), `note` (3 to 500 characters, shown to the account holder), optional `until` (uphold only) and `seenAppealTextAt` (the appeal time the admin's page showed).

| Decision | Allowed on | Effect |
|---|---|---|
| Excuse | Any penalty whose points still count (active, not expired), appealed or not. Refused on an event already upheld with no open appeal | Event becomes `excused`; its appeal closes as `excused`; a `points` restriction is lifted if active points fall below `restrictAt`; the `delivery_overdue` restriction tied to that event is lifted; a credit it spent comes back; the event leaves the reliability counts |
| Uphold | Only an event with an open appeal or review | The appeal closes as `upheld`; the points stay. For an overdue review: its restriction gets an end, `until` or now + `restrictionDays` (14), which must be in the future and at most `adminRestrictMaxDays` (365) ahead |

Guards:

- The same decision again answers 200 with `alreadyDecided: true` and writes nothing. The opposite decision on a decided event is 409 `REPUTATION_EVENT_DECIDED`.
- An uphold spends the party's one appeal, so it must be made on the text the admin read. If the stored `appealTextAt` differs from `seenAppealTextAt` (the user wrote while the page was open), the answer is 409 `REPUTATION_APPEAL_CHANGED` and nothing is written. An excuse is not guarded (it only helps the party).
- An excuse never lifts an `admin` restriction.

Each applied decision writes one transaction audit row (`reputation_excused` or `reputation_upheld`) with the tier and points before and after, the note and what was lifted or given an end. The party gets `appeal_decided`, and `tier_changed` if the tier moved.

### 6.4 The reputation panel on a user (admin)

On the user detail page. Backed by `GET /admin/users/{userId}/reputation` (reads work whatever the flags say). It shows tier, active points and thresholds, the rating shown to buyers with the raw average and deduction, reliability, verified handoffs (always for admins), the next point expiry, any tag, the restriction history, and every event including the buyer id, base points, zero reason, appeal text and photo, and decisions. Heal markers are hidden. A buyer shows "Buyers have no reputation."

Actions, `POST /admin/users/{userId}/reputation` with `action`, `reason` (3 to 500 characters) and `until` (required except for `lift`):

| Action | Rule | Result |
|---|---|---|
| `tag` | `until` in the future, at most `tagMaxDays` (90) ahead | Override `low` until then; replaces any earlier tag or untag |
| `untag` | Same limits | Override `clear` until then; replaces any earlier tag or untag |
| `restrict` | `until` in the future, at most 365 days ahead. Refused while any restriction is in force (409 `REPUTATION_ALREADY_RESTRICTED`: lift it first) | Restriction of cause `admin`. Does not count toward the repeat rule |
| `lift` | At least one restriction in force (else 409 `REPUTATION_NOT_RESTRICTED`) | Lifts every restriction in force, whatever the cause. Points stay, so the tier follows the points |

The same tag, untag or restrict with the same end and reason answers `alreadyApplied: true` and writes nothing. Only farmers and truckers can be acted on (400 otherwise). Audit actions: `reputation_tagged`, `reputation_untagged`, `reputation_restricted`, `reputation_lifted`. Each change has exactly one audit row, at the change's own time: if its write failed, sending the same tag, untag or restrict again writes it, and so does a second lift (still 409 `REPUTATION_NOT_RESTRICTED`) for the last lift. A lift keeps its reason on the rows it lifted (`liftReason`), so that row carries it.

While `reputationPenalties` is off, every write answers `503 REPUTATION_UNAVAILABLE` ("Reputation penalties are switched off in this environment, so reputation cannot be changed.") and the panel shows the buttons disabled with that notice.

Two admins acting on one user at once are serialized by the map version: the second re-reads and answers from the new state.

### 6.5 Error codes

| Code | HTTP | Meaning |
|---|---|---|
| `REPUTATION_VALIDATION` | 400 | Bad body, text length, limit, token, `until`, or target not a farmer or trucker |
| `REPUTATION_FORBIDDEN` | 403 | Role not allowed (a buyer on own-reputation routes, a farmer reading another id) |
| `ADMIN_001` | 403 | Caller not in the admin group |
| `REPUTATION_NOT_FOUND` | 404 | No such farmer or trucker (also a buyer target or a deleting account) |
| `REPUTATION_EVENT_NOT_FOUND` | 404 | No such event under this user |
| `REPUTATION_APPEAL_CLOSED` | 409 | Not appealable any more, or nothing to decide |
| `REPUTATION_APPEAL_EXISTS` | 409 | The event already has a different appeal |
| `REPUTATION_EVENT_DECIDED` | 409 | Already decided the other way |
| `REPUTATION_APPEAL_CHANGED` | 409 | The appeal changed since the page loaded: reload and decide again |
| `REPUTATION_ALREADY_RESTRICTED` | 409 | A restriction is already in force |
| `REPUTATION_NOT_RESTRICTED` | 409 | Nothing to lift |
| `ACCOUNT_004` | 410 | Account being deleted |
| `AUTH_025` | 403 | Account suspended |
| `REPUTATION_UNAVAILABLE` | 503 | Flag off, or the reputation table not configured |
| `REPUTATION_SERVER_ERROR` | 500 | Unexpected failure; try again |
| `REPUTATION_RESTRICTED` | sync error | Restricted caller, or restricted counterparty on an order |

Sources: server/src/Functions/ReputationFunction.cs (PostPhotoUrlAsync, PostAppealAsync, RefuseWriteAsync, IsOwnAppealPhoto), server/src/Helpers/ReputationReadModels.cs (CanAppeal, AppealStatus), server/src/Data/ReputationEventRepository.cs (TryAppealAsync, QueryAppealsAsync), server/src/Services/ReputationService.Admin.cs (DecideAsync, ApplyAdminActionAsync), server/src/Functions/AdminFunction.Reputation.cs, server/src/Services/ReputationJobs.cs (LogQueueAgeAsync), server/src/Helpers/DeliveryPhotoKeys.cs (MaxBytes), admin/src/pages/ReputationAppealsPage.tsx, admin/src/components/reputation/ReputationPanel.tsx, admin/src/i18n/en.json (reputation), mobile/lib/features/reputation/presentation/widgets/appeal_dialog.dart, mobile/lib/shared/l10n/app_en.arb

## 7. Good conduct rewards

Reward only: nothing here costs points, restricts or hides anyone. The design document is still marked draft with open owner decisions; this section describes only what the code does.

### 7.1 The conduct stamp

When an order reaches `settled`, the reputation-stream Lambda writes one `HANDOFF_QUALITY` row per party (farmer, trucker if any, buyer) with `offered` (steps that applied) and `earned` (steps taken). Not flagged, best effort (3 attempts, then `CONDUCT_STAMP_FAILED gaveUp=true`), never blocks a settlement. Not running on deployed stacks yet (section 1).

| Role | Steps |
|---|---|
| Farmer | Goods as described (no dispute won by the buyer for wrong quantity or quality); stock current (not declined as `crop_not_ready`) |
| Trucker | Pickup scanned (QR, not typed); fix at pickup; pickup photo (within 30 minutes of the pickup); picked up on or before the trip's departure day (Ethiopia day); trip shared (phone pings cover the trip with no mocked fix) |
| Buyer | Confirmed in person (not auto-confirmed); drop-off scanned; fix at drop-off; drop-off photo; drop-off place set (left out on self-pickup); rated the parties; fair disputes (no dispute resolved `farmer_wins`) |

A step is left out (not counted against the party) when the party could not take it: no GPS signal (`timeout`), a fix coarser than the allowed accuracy, the web app (trip sharing, photos), an old app, no server record, or self-pickup.

An order counts for a party only when: not disputed against that party, total at least 500 ETB, no `SELF_TRADE` or `SHARED_DEVICE_TRADE` signal on the order (an unreadable check does not count), and the party has fewer than 2 counted orders with the same counterparty within 30 days either way.

A late rating that completes the buyer's set, or a late pickup or drop-off photo, re-evaluates the stamp once within 14 days.

### 7.2 Verified handoffs figure

`verifiedPct = round(100 x sum(earned) / sum(offered))` over counted stamps of orders settled in the last 90 days, half up. Absent below 3 counted orders. Shown on `GET /reputation/me` and `GET /reputation/{userId}` only with `conductRewards` on; admins always see it on the reputation panel and each party's stamp on the transaction view.

### 7.3 Other rewards in the code

- Banked credit against a future 1 point penalty: section 3.7.
- The rating reminder: section 2.10.
- `CLEAN_DELIVERY` risk credit: when the auto-release pays an escrow whose trade was clean (no dispute, no hold, no fraud signal on the order, delivery or escrow), each party (buyer, farmer, trucker) gets one fraud-score credit of weight minus 5. It lowers the fraud risk score, not reputation points. See chapters 06 and 09.

Sources: server/src/Helpers/ConductScoring.cs (Evaluate, NotCountedReason, Verified, CanReevaluate, constants), server/src/Services/ConductStampService.cs, server/src/Functions/SyncFunction.Conduct.cs, server/src/Functions/ReputationFunction.cs (VerifiedAsync), server/src/Services/CleanDeliveryCreditService.cs, server/src/Services/CleanDeliveryCreditJournal.cs, specs/features/good-conduct-rewards.md

## 8. What users see

### 8.1 Farmer or trucker: My reputation

`GET /reputation/me` (farmers and truckers only; buyers get 403). It returns tier, active points, the three thresholds, rating average and count, the deduction, effective rating, reliability and the 90 day counts, any restriction (since, until, cause), any admin tag with its reason and end, the next point expiry, whether penalties are on, verified handoffs (with `conductRewards`), and `asOf`.

`GET /reputation/me/events` lists the history newest first (page 1 to 100, default 50): penalties, the no-fault cancel, and a completion only when it earned a point back. System rows never appear. Each event shows points, zero reason, earned back, remaining points, status (`active`, `expired`, `excused`), expiry, order or trip, and the appeal state with its deadline. The buyer id and base points are never shown to the party.

The app keeps the last answer, the first page of events and unsent appeal drafts on the device per user, and shows "You're offline. Showing what was saved on {date}." without a connection.

### 8.2 What others see

`GET /reputation/{userId}`: buyers may read any farmer or trucker; a farmer or trucker only their own id. A buyer target, a missing user and a deleting account all answer 404. The answer holds the raw rating average and count; with `reputationPublicTags` on also the public tier, effective rating, reliability, completed and total orders in 90 days; with `conductRewards` on the verified figure. Never points, events, reasons, appeals or restriction dates.

### 8.3 Owner fields on listings and trips

Five fields are copied onto the owner's crop and trip rows: `ownerTier` (the internal tier is stored; readers get the public one), `ownerEffectiveRating`, `ownerRatingCount`, `ownerReliabilityPct`, `ownerReputationAt`.

- Stamped on a new listing or trip at creation, only while `reputationPenalties` is on.
- Refreshed on the owner's active rows (crops `available` or `reserved`, trips `open` or `matched`) after any write that changes the tier, effective rating or reliability, after every rating, after admin actions, and after a suspend or unsuspend.
- A failed refresh logs `REPUTATION_COPY_FAILED` and leaves a `HEAL#` marker; the daily job refreshes the copies and then deletes the marker.
- `reputation_stamp_owner_copies` (by hand, once per environment before `reputationPublicTags` goes on) stamps rows created before penalties were on.
- Readers get the fields only with `reputationPublicTags` on; `/sync` drops all five otherwise.
- The buyer app shows the "Low reputation" label when the public tier is `low`, and asks the buyer to confirm (go back or order anyway) before ordering from a low-reputation farmer or trucker.

Sources: server/src/Functions/ReputationFunction.cs (GetOwnAsync, GetOwnEventsAsync, GetPublicAsync, WithWalkedRatingsAsync), server/src/Helpers/ReputationReadModels.cs (Own, Public, IsListed, Event), server/src/Helpers/OwnerReputationView.cs, server/src/Models/ReputationDtos.cs (OwnerReputationFields), server/src/Data/ReputationCopyRepository.cs (ActiveCropStatuses, ActiveTripStatuses), server/src/Functions/SyncFunction.Reputation.cs (StampOwnerReputation), mobile/lib/features/reputation/data/reputation_cache.dart, mobile/lib/features/reputation/domain/owner_reputation.dart, mobile/lib/features/reputation/presentation/widgets/low_reputation_order_dialog.dart

## 9. Scheduled and manual jobs

All are actions of the order-cron Lambda. Each reputation action gets 4 minutes of the 5 minute run.

| Action | Schedule | Flag | What it does |
|---|---|---|---|
| `reputation_daily` | Daily 00:00 UTC (03:00 Ethiopia), rule `{prefix}-order-cron-reputation-daily` | Needs `reputationPenalties` (otherwise logs and returns) | Reads users with rows due in the last 7 days (optional `catchUpDays` 1 to 100 by hand); marks expired points `expired`, ended restrictions and overrides `ended`, refreshes listing copies and deletes heal markers, writes `TIER#` rows when the tier changed; logs overdue appeals and reviews. Summary `REPUTATION_DAILY`. A failed user stays due for the next run |
| `reputation_unpark` | Hourly, rule `{prefix}-order-cron-reputation-unpark` | Needs `reputationPenalties` | Replays up to 100 parked stream records; a failed one returns to the queue. Summary `REPUTATION_UNPARK` |
| `rating_reminders` | Hourly, rule `{prefix}-order-cron-rating-reminders` | None | Section 2.10 |
| `reputation_recompute_all` | By hand | Needs `reputationPenalties` | After a policy change: rewrites the aggregate of every user with a row due in the next 100 days. Summary `REPUTATION_RECOMPUTE` |
| `reputation_backfill_ratings` | By hand, once per environment | None | Section 2.8; resume with `scanFrom` |
| `reputation_stamp_owner_copies` | By hand, once per environment | Needs `reputationPenalties` | Section 8.3; resume with `startAt` (the `next` of the previous run) |

A manual run is an invocation of the order-cron Lambda with a payload whose `body` is the JSON string `{"action": "..."}` plus any parameter, the same shape the schedules send.

Sources: infra/lib/stacks/api-stack.ts (OrderCronReputationDaily, OrderCronReputationUnpark, OrderCronRatingReminders), server/src/Functions/OrderCronFunction.cs (reputation actions, catchUpDays, scanFrom, startAt), server/src/Services/ReputationJobs.cs (ReputationDailyJob, ReputationUnparkJob, RatingAggregateBackfill, OwnerCopyStampJob), server/src/Services/ReputationService.cs (SettleDueAsync, DueChanges)

## 10. Worked examples

### 10.1 A rating average

A farmer has five ratings in the aggregate: 5, 4, 5, 3, 4.

1. `ratingSum` = 21, `ratingCount` = 5.
2. Raw average = 21 / 5 = 4.2. `GET /ratings` returns 4.2; the reputation read returns `ratingAverage` 4.2.
3. Penalties off: active points 0, deduction 0, `effectiveRating` 4.2.
4. Penalties on, with 4 active points: deduction = min(1.0, 0.1 x 4) = 0.4. `effectiveRating` = max(1.0, 4.2 - 0.4) = 3.8. Own view: "4.2 from buyers, 0.4 deducted".
5. With 12 active points: deduction = min(1.0, 1.2) = 1.0, effective 3.2.

Rounding: ratings 5, 5, 4 give 14 / 3 = 4.666... The read shows 4.7. With 2 active points the effective rating is 4.666... - 0.2 = 4.466..., shown as 4.5 (rounded from the unrounded value). The own view shows the deduction as 4.7 - 4.5 = 0.2.

Floor: an average of 1.5 with 10 active points gives max(1.0, 1.5 - 1.0) = 1.0.

### 10.2 A trucker's points over time

Default policy, `reputationPenalties` on, `conductRewards` off. Days count from day 1.

| Day | What happened | Points | Active after | Tier | Notes |
|---|---|---|---|---|---|
| 1 | Declines a paid order from buyer A | 1 | 1 | good | |
| 3 | Declines another order from buyer A | 0 | 1 | good | `pair_cap`: same buyer within 30 days |
| 10 | Cancels an accepted order 3 days before pickup | 3 | 4 | warning | `tier_changed` sent (good to warning) |
| 20 | Cancels an accepted order 10 hours before pickup | 4 (`LATE_CANCEL`) | 8 | low | Buyers now see "Low reputation" |
| 25 | Completes an 800 ETB order for buyer B, clean | 0 | 7 | low | Earn-back: 1 point taken from the day 1 decline (oldest) |
| 30 | Cancels a trip with booked orders, 6 hours before departure | 4 (late) | 11 | restricted | 11 is at least 10 and no restriction is in force: points restriction from day 30 to day 44. No earlier restriction, so no repeat signal |
| 33 | Declines a paid order from buyer C | 0 | 11 | restricted | `restricted`: the restriction covered the decline |
| 44 | Restriction ends | | 11 | low | Reads show it ended at once; the next daily run marks it `ended` and writes the tier row (restricted to low) |
| 91 | Day 1 decline expires | | 11 | low | It had 0 points left after the earn-back |
| 100 | Day 10 cancel expires | | 8 | low | |
| 110 | Day 20 late cancel expires | | 4 | warning | |
| 120 | Day 30 trip cancel expires | | 0 | good | |

Six months later the trucker gets restricted again:

| Day | What happened | Points | Active after | Tier | Notes |
|---|---|---|---|---|---|
| 200 | Late cancel | 4 | 4 | warning | |
| 203 | Late trip cancel with bookings | 4 | 8 | low | |
| 206 | Cancel after accept, 2 days before pickup | 3 | 11 | restricted | New points restriction day 206 to day 220. The earlier points restriction began on day 30, 176 days before, inside 365 days: `REPUTATION_REPEAT_RESTRICTION` is written on the trucker, entity `RESTRICTION#{day 206 time}`, and the account appears in Fraud Review |

If an admin had lifted the first restriction on day 35 instead of letting it end, the day 206 restriction would still be a repeat (lifted counts). If the first restriction had been an admin restriction, it would not.

## 11. Admin FAQ and troubleshooting

**Why can't this farmer create a listing (or trucker a trip, or either accept an order)?**
They are restricted. Open the reputation panel on the user: the restriction shows its cause and end. Points: wait for the end, excuse events if the appeal is justified, or lift. Overdue delivery: decide the review in "Overdue delivery reviews". Admin: lift it if it was a mistake.

**Why can't a buyer order from this farmer or trucker?**
The owner is restricted or suspended (`REPUTATION_RESTRICTED: counterparty`). If the message is "The seller's account could not be checked", the owner's row could not be read; the buyer can retry.

**Why does the buyer see "Low reputation" on this listing?**
The owner has 6 or more active points, an admin tag, or is restricted (shown to buyers as low). It shows only with `reputationPublicTags` on.

**Why did this event get 0 points?**
Read the zero reason in the panel: suspended, restricted, short window, same buyer within 30 days, daily cap, request points cap, no device to notify, timeout penalties off, or no fault.

**The trucker is restricted with no end date. Why?**
A `DELIVERY_OVERDUE` event opened a review. Decide it: uphold sets an end (default 14 days), excuse lifts it.

**I lifted the restriction but the user is still "Low reputation".**
Lift ends the restriction only. The points stay, so with 6 or more points the tier is `low`. Excuse events or use `untag` if the label is wrong.

**I excused an event but the user is still restricted.**
An excuse lifts a points restriction only when active points fall below 10, and never lifts an admin restriction. Check the remaining points and the restriction cause, then lift if needed.

**My uphold was refused with `REPUTATION_APPEAL_CHANGED`.**
The user sent or changed their appeal text while your page was open. Reload, read it, decide again.

**Every write answers 503 and the buttons are greyed out.**
`reputationPenalties` is off in this environment. Reads still work.

**The user says they appealed, but nothing is in the queue.**
The app keeps the text as a draft until it reaches the server; they may have been offline. Or the 7 day window passed, the event had 0 points, it already expired, or appeals are off (503).

**What do I do with a `REPUTATION_REPEAT_RESTRICTION` row in Fraud Review?**
It means a second points restriction within a year. It does not change the risk score. Look at the user's reputation history. Approve closes the row with no other effect. Reject suspends the account and signs the user out.

**A rating does not seem to count in the average.**
It may be stored outside the aggregate: rater and ratee are linked accounts, or the ratee's role changed since the order (after a role change only the ratings received in the new role count, section 2.11). Or the ratee's row has no `ratingsAggregatedAt` yet (run `reputation_backfill_ratings`); `GET /ratings` and the reputation reads then show the walked average.

**Can a buyer change or delete a rating? Can I?**
No. Ratings are immutable and there is no admin endpoint to change one.

**A listing shows an old owner tier or rating.**
A copy refresh failed (`REPUTATION_COPY_FAILED`). The daily job retries through the heal marker. Listings created before penalties went on need `reputation_stamp_owner_copies`.

**I changed the policy parameter and nothing changed.**
Each Lambda container reads it once. Containers started before the change keep the old values. Run `reputation_recompute_all` once new containers are in use. A bad value logs `REPUTATION_POLICY_INVALID` and falls back to the default.

**When do points disappear?**
90 days after the event happened, or earlier through earn-back or an excuse.

**Log tokens worth knowing**

| Token | Meaning |
|---|---|
| `REPUTATION_POLICY_INVALID` | A policy key fell back to its default (alarmed) |
| `REPUTATION_COPY_FAILED` | A listing copy refresh failed; the daily job retries |
| `REPUTATION_FRAUD_HOOK_FAILED` | A fraud signal from an event was lost; the event stands (alarmed) |
| `REPUTATION_PARKED`, `REPUTATION_PARK_FAILED` | A stream record was parked, or could not be |
| `REPUTATION_EVENTS_TRUNCATED` | A user has more rows than `eventsReadCap` |
| `REPUTATION_APPEAL_OVERDUE`, `REPUTATION_REVIEW_OVERDUE` | Queue items older than 7 days |
| `RATING_OUTSIDE_AGGREGATE` | A rating between linked accounts was kept out of the average |

Sources: as cited in sections 2 to 9.
