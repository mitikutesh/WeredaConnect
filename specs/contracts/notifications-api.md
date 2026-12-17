# Notifications API Contract

## Version
1.14.0

## Parties
- **Mobile** (client): pulls the inbox, renders the entries and the Action-needed cards, receives the Android push, opens the order on tap
- **Web** (client): pulls and renders the inbox; no push
- **Backend** (server): derives one event per party from an order, delivery or escrow change (`NotificationRules`), writes the inbox row, renders and sends the push, serves `GET /notifications`
- **Infrastructure**: the four table streams (orders, deliveries, escrows and, since 1.5.0, reputation-events), the `{prefix}-notifications` table, `OrderNotifyStreamFunction` (since 1.6.0 it also reads the order timing parameters, `ORDER_TIMINGS_PARAM_PATH`, for T9), its dead-letter queue and alarms

## Overview

Every party to an order is told about every state and money change of it: the buyer, the
farmer and, on a trip order, the trucker. The server derives the events from the DynamoDB
streams of the orders, deliveries and escrows tables, writes one inbox row per recipient and
sends one Android push per recipient who has a device token.

The inbox is the source of truth. Push is additive: Android only, FCM through SNS, the same
device tokens and platform application as `push-alerts-api.md`. Web has no push and reads the
inbox alone. A party without a registered token, or offline when the push went out, sees the
same entry on the next pull. Design: `specs/architecture/push-notifications-architecture.md`.
Setup: `.ai/push-notifications-setup.md`. Ticket: ESC-21.

---

## 1. Read the inbox

**Method**: GET /notifications
**Authentication**: Required (Bearer, Cognito ID token). Any role. The query is scoped to the
caller; there is no way to read another user's inbox.

**Query parameters**:

| Parameter | Type | Meaning |
|---|---|---|
| `limit` | integer, 1 to 50, default 20 | Page size |
| `nextToken` | string, opaque | Continues the previous page; taken from the previous response |
| `since` | string, the `cursor` of an earlier response (ISO 8601 UTC, at most 64 characters) | Returns only the entries written after that time less a 2 minute overlap, newest write first (the client's incremental pull; the client drops ids it already has). To page it, send the same `since` with the `nextToken` it returned |

**Response (200)**:
```json
{
  "notifications": [
    {
      "notificationId": "2026-10-26T08:15:02Z#order_request#ord-7f3a",
      "type": "order_request",
      "entity": "order",
      "entityId": "ord-7f3a",
      "orderId": "ord-7f3a",
      "params": {
        "buyerName": "Abebe T.",
        "cropType": "teff",
        "quantityKg": "500",
        "amountEtb": "40000.00",
        "deadlineAt": "2026-10-27T08:15:02Z"
      },
      "createdAt": "2026-10-26T08:15:02Z"
    }
  ],
  "nextToken": "eyJ...",
  "cursor": "2026-10-26T09:00:00.0000000Z"
}
```

- Without `since`, `notifications` is newest event first (the inbox as shown). With `since`,
  it is newest write first. `notificationId` is the row's sort key
  `{createdAt}#{type}#{entityId}`: a stable id the client dedupes on, otherwise opaque.
- `nextToken` is present only when more entries exist.
- `cursor` is always present: the server time the read started. The client sends it back as
  `since` on its next pull. Rows reach the inbox out of event order (three streams in
  parallel, retries up to a day late), so the incremental pull goes by write time, never by
  `notificationId`.
- `type` is one of the types in section 3 (`NotificationTypes.All` on the server). A client
  that meets a type it does not know renders a generic "order update" line and still opens
  the order.
- `entity` is `order`, `delivery` or `escrow`: the table the change came from. `entityId` is
  the row's id in that table.
- `orderId` is present when the event is about a known order (always for `entity: order`;
  for a delivery or escrow when its row names one). The clients open `/orders/{orderId}` from it.
- `params` is a flat string map (section 4). Plain text, never a phone number.
- `createdAt` is the UTC time of the change that produced the entry (the stream record's
  time), ISO 8601.

Entries expire 90 days after `createdAt` (DynamoDB TTL on `expiresAt`). Read state (seen,
dismissed) is kept on the device, not the server: there is no write endpoint.

**Error codes**:
- `400 NOTIFICATION_VALIDATION`: `limit` not an integer (an integer outside 1 to 50 is clamped), a `since` that is not an ISO time or is over 64 characters, or a `nextToken` the server did not issue for this caller's inbox (tampered, truncated, another endpoint's or user's, or before the `since` sent with it)
- `401 NOTIFICATION_UNAUTHORIZED`: no authenticated user
- `500 NOTIFICATION_SERVER_ERROR`: storage failure

**Table**: `{prefix}-notifications`, PK `userId`, SK `sortKey` = `{createdAt}#{type}#{entityId}`,
TTL attribute `expiresAt` (epoch seconds). No GSI: the only read is the owner's own page. Local
index `WrittenAtIndex` (PK `userId`, SK `writtenAt`, the ISO time the row was first written,
all attributes) serves `since`, read strongly consistent.

**Client pull**: mobile pulls with `since` = the `cursor` it stored from its last pull, on app
open, on resume and when a push arrives, follows `nextToken` with the same `since`, drops ids it
already has, and stores the first page's `cursor`; web does the same from a session cache. A
first pull (no `since`) reads the newest page and stores its `cursor`; older entries come with
`nextToken` as the user scrolls.

---

## 2. Push payload (FCM via SNS)

Sent to each SNS endpoint registered for the recipient (`device-tokens`, `POST /device-tokens`
in `push-alerts-api.md`). The SNS message structure is the same `{"GCM": "<fcm json>"}`
envelope as the chat and match pushes. The FCM payload:

```json
{
  "notification": {
    "title": "New order: 500 kg teff",
    "body": "Buyer Abebe T. paid 40,000 ETB for you, held safely until delivery. Please accept or decline by 27 Oct 11:15.",
    "tag": "order-ord-7f3a"
  },
  "data": {
    "type": "order",
    "event": "order_request",
    "orderId": "ord-7f3a",
    "entityId": "ord-7f3a",
    "entity": "order",
    "recipientId": "usr-5b2e",
    "notificationId": "2026-10-26T08:15:02Z#order_request#ord-7f3a"
  }
}
```

Rules:

- `title` and `body` are rendered on the server (`PushText`) in the recipient's
  `preferredLanguage`: `en`, `am` or `om`; any other or missing value renders `am`. Both exist
  for every type in `NotificationTypes.All` (parity-tested).
- A deadline in the text (`deadlineAt`, section 4) is Ethiopia time (UTC+3): the Gregorian day
  and month in the language, then the time of day (1.2.0, LT-04). `en` reads the 24-hour clock:
  `27 Oct 18:00`. `am` and `om` read the Ethiopian clock, always with the part of the day: `am`
  says it before the time (`27 ኦክቶ ከምሽቱ 12:00`), `om` after it (`27 Onk 12:00 galgala`). The
  rule is `specs/features/live-trip.md` section 9 and the expected times are
  `fixtures/ethiopian-clock-cases.json`, which the server and the app both test against. The
  server does not know the app's Clock setting, so the text follows `preferredLanguage` only.
- A judged outcome speaks in its own words (1.6.0, FUP-286 and FUP-338): when an event's `reason`
  (section 4) names a judged pickup or drop-off, `title` and `body` are that outcome's, in all three
  languages (`PushText.ReasonKeys`, parity-tested; am and om machine drafted, native review owed):
  `transport_failed`, `transport_failed_keep_crops` and `pickup_missed` with `trucker_no_show`;
  `order_cancelled` with `farmer_no_show`, `buyer_no_show` or (1.14.0) `buyer_cancelled`; `pickup_overdue` and `pickup_missed`
  with `both_present_no_scan` or `unchecked_check_in`; `delivered` and `delivered_payout_pending`
  with `auto_confirmed`; `dispute_opened` with `delivery_overdue`, `silent_buyer` or
  `dropoff_out_of_range`, and (1.12.0, FUP-400) with `queued`, whose words say nothing of the money
  (it could not be frozen). The words are plain and without blame: what the check-ins show, never who
  is at fault, and "may be confirmed for you", never a promise. Any other `reason` keeps the type's
  words.
- `tag` is `order-<orderId>`. The device collapses successive pushes about one order into the
  latest, so a party who was away sees one tray entry per order, not a stack. An event with no
  `orderId` (an escrow row from before order-funded escrows) sends no tag and no `orderId`; a
  tap on it opens the inbox.
- `data.type` is `order` for every type in this contract and `data.event` carries the type.
  Chat pushes are `data.type == "message"` (`messaging.md`); match alerts have no `type`
  (`push-alerts-api.md`). The client dispatches on `data.type`.
- Time to live: the SNS message attribute `AWS.SNS.MOBILE.FCM.TTL` is set per push. For an
  action-required type (section 3) it is the seconds left until the deadline, at least 60.
  `truck_nearby` lives one hour (3600): "the truck is 3 km away" is stale within the hour (1.3.0).
  Every other type lives 24 hours (86400). A phone that comes back online after the deadline
  never gets "accept by tonight" the next morning; the inbox entry is still there.
- A tap opens the order (`orderId`), from the background and after a cold start; the app reads an
  order the device has not pulled yet from `GET /orders/{orderId}` first. A push without `orderId`
  opens the app. The reputation types (1.5.0, and `appeal_decided` since 1.8.0) carry no `orderId`
  and `data.entity: reputation`: since ESC-31 (1.5.1) their inbox entry opens My reputation on the
  phone and the web, and since FUP-205 (1.7.1) a tapped push of any of them opens My reputation on
  the phone, from the background and after a cold start (a buyer, who never gets one, is not sent
  there). The foreground handler pulls the inbox with `since` (and the order, when there is one)
  instead of showing a tray entry, with one follow-up pull 3 seconds later.
- `recipientId` (1.11.0, FUP-609) is the `userId` of the recipient: the user the inbox row belongs
  to, on every push of this contract (reputation types included). The phone handles a push only
  for the account signed in now. One for another account on a shared phone (held by FCM while the
  phone was offline, or sent before FUP-121 rebinds the endpoint to the new account) pulls neither
  the inbox nor the order in the foreground, and a tap on it opens nothing, from the background or
  after a cold start. A push without the field (a server before 1.11.0) is handled as before. A
  user id is the Cognito `sub`, never a phone number. The chat push needs no such field: its
  thread id already names both parties (`messaging.md`, FUP-90).
- Inbox-only events send no push: `dispute_received` (the disputer's own receipt) and
  `under_review` (an escrow frozen for fraud review).
- Never a phone number in `title`, `body` or `data`. Names are the display names the order row
  already denormalizes.
- A push goes to at most 10 of the recipient's registered devices, and none once the invocation
  has under 5 seconds left (the inbox row is still written).

---

## 3. Event matrix

One row of the matrix is one stream record. `NotificationRules` reads the OLD and NEW images,
decides what changed, and emits at most one event per party. Two rules apply to every row:

1. **The actor is never told.** The party whose own action caused the change gets no entry for
   it: the farmer who accepts is not told the order was accepted, the buyer who cancels is not
   told it was cancelled. The order's `cancelledBy`, `farmerResponse` and `truckerResponse` and
   the escrow's `disputedBy` identify the actor. One deliberate exception: the buyer who
   confirmed the delivery still gets `delivered`, because that entry opens the buyer's own
   48 hour dispute window.
2. **One event per write.** A write that moves several things at once emits only the strongest
   row: a trucker accept that completes the agreement emits `order_confirmed`, not
   `farmer_accepted`; a farmer accept on a self-pickup order goes straight to `order_confirmed`.

The trucker column applies only to a trip order (`fulfillment: trucker`); a self-pickup order
has no trucker to tell. `-` means no entry. **Action required** names the party whose push gets
the deadline-bound time to live (section 2) and whose inbox entry renders as an Action-needed
card; the set is `NotificationTypes.ActionRequired`.

### Orders table (`MODIFY`: a status or marker change)

| Change | Buyer | Farmer | Trucker | Action required |
|---|---|---|---|---|
| `funded` (payment confirmed) | `payment_confirmed` | `order_request` | - | farmer, until `farmerDeadlineAt` |
| farmer accepted while `funded` (trip order; the trucker is now asked) | `farmer_accepted` | - | `transport_request` | trucker, until `truckerDeadlineAt` |
| `accepted` (every party committed) | `order_confirmed` | `order_confirmed`, unless the farmer's accept completed it (self-pickup, or the farmer-only accept with `COMMITMENTS_ENABLED` off) | `order_confirmed` (trip orders), unless the trucker's accept completed it | none; carries `pickupDate` |
| `rejected` | `order_rejected` | - | - | none |
| `awaiting_transport` | `transport_failed` (`reason` = `transportFailure`; `trucker_no_show` has its own words, 1.6.0) | `transport_failed_keep_crops` if the farmer had accepted (same `reason`); `request_on_hold` if the farmer had not answered yet (the trip was full or gone right after funding, which closes the farmer's `order_request`) | `request_expired`, only when the trucker let the request expire; `pickup_missed` (`reason: trucker_no_show`) when the pickup judgement found no arrival (the pickup judged row below) | buyer, 48h (`buyerChoiceDeadlineAt`) |
| `cancelled` | `order_expired_unpaid` for an unpaid order the cron cancelled; otherwise `order_cancelled`, unless the buyer cancelled (`reason` = a server `cancelReason`; `farmer_no_show` and `buyer_no_show` have their own words, 1.6.0, and `buyer_cancelled`, 1.14.0) | `request_expired` when the farmer let the request expire; otherwise `order_cancelled` unless the farmer cancelled; paid orders only | `order_cancelled` when the trucker had been asked or had accepted and did not cancel | none |
| `payment_failed` | `payment_failed` | - | - | buyer |
| `commissionRate` changed while the status stays `created` or `pending_payment` (an admin agreed another commission, `order-lifecycle.md` 2.26.0; 1.7.0) | `order_commission_changed` (`commissionRate`, `orderTotal`, `orderTotalBefore`) | - (the crop leg does not move) | - (the transport leg does not move) | none |
| `pickup_confirmed` | `picked_up` | `handoff_recorded` | - | none |
| `in_transit` | `in_transit` | - | - | none |
| `delivered` | `delivered` | `delivered_payout_pending` | `delivered_payout_pending` | buyer, 48h to dispute, then rate |
| `delivered` confirmed by the order cron for a silent buyer (`dropoffJudgement` becomes `auto_confirmed` in the write; 1.6.0) | `delivered` (`reason: auto_confirmed`) | `delivered_payout_pending` (`reason: auto_confirmed`) | `delivered_payout_pending` | buyer, 48h to dispute |
| `disputed` by the order cron's drop-off judgement (`dropoffJudgement` becomes `delivery_overdue`, `silent_buyer` or `dropoff_out_of_range` in the write; 1.6.0) | `dispute_opened` (`reason` = the judgement) | same | same | none |
| the drop-off judgement queued for an admin, the status unchanged (`dropoffJudgement` becomes `queued` in the write: the money could be neither frozen nor confirmed; 1.12.0) | `dispute_opened` (`reason: queued`) | same | same | none |
| `disbursing` | - | - (the escrow tells the payees) | - | none |
| `settled` | `order_settled` | - (the escrow tells the payees) | - | none |
| reminder marker stamped (`farmerReminderAt`, `truckerReminderAt`, `buyerChoiceReminderAt`; 6h before the deadline) | `request_reminder` when the buyer's choice is due | `request_reminder` when the farmer's answer is due | `request_reminder` when the trucker's answer is due | the party whose answer is due, until its deadline |
| pickup overdue marker stamped (`pickupOverdueNotifiedAt`) with no pickup judgement (P1, or the flag turned off) | `pickup_overdue` | `pickup_missed` | `pickup_missed` | buyer |
| pickup judged (`pickupJudgement` leaves `pending` in the write that stamps `pickupOverdueNotifiedAt`; 1.6.0) | `scanned`: -. A no-show: the status row above (`awaiting_transport` or `cancelled`) tells the parties it names. `both_present_no_scan`, `unchecked_check_in`: `pickup_overdue` (`reason` = the outcome) | `scanned`: -. `both_present_no_scan`, `unchecked_check_in`: `pickup_missed` (`reason` = the outcome) | `scanned`: -. `trucker_no_show`: `pickup_missed` (`reason: trucker_no_show`). `both_present_no_scan`, `unchecked_check_in`: `pickup_missed` (`reason` = the outcome) | none (no deadline is carried) |
| a pickup check-in stored before the deadline (`checkIns.arrived_pickup` or `checkIns.crops_ready` appears, not `late`; 1.6.0) | `crops_ready` on a self-pickup, when the farmer's "Crops are ready" lands | `trucker_arrived` (trip order) or `buyer_arrived` (self-pickup), when the arrival lands | `crops_ready` (trip order), when the farmer's "Crops are ready" lands | none |
| check-in reminder marker stamped (`pickupReminderAt`, before `pickupDeadlineAt`; 1.6.0) | `pickup_reminder` on a self-pickup, when the buyer's arrival is missing | `pickup_reminder` when "Crops are ready" is missing | `pickup_reminder` when the arrival is missing | each party told, until `pickupDeadlineAt` |
| an admin re-opened the judged pickup with a new window (`pickupReopen` with `exit: pending` appears, or comes with a new `at` or `fromVersion`; 1.10.0) | `pickup_reopened_info` on a trip order (no deadline); on a self-pickup `pickup_reopened` (`deadlineAt` = the new `pickupDeadlineAt`) | `pickup_reopened` (`deadlineAt` = the new `pickupDeadlineAt`) | `pickup_reopened` (trip order; same) | the trucker (or the self-pickup buyer) and the farmer, until `pickupDeadlineAt` |
| the trucker's drop-off check-in stored and counted (`dropoffCheckIn` appears, received by T8, not `late`, `dropoffJudgement: pending`; 1.6.0) | `delivery_arrived` (`deadlineAt` = T9) | - | - (the actor) | buyer, until T9 |
| silent buyer reminder marker stamped (`dropoffReminderAt`, before T9; 1.6.0) | `delivery_confirm_reminder` (`deadlineAt` = T9) | - | - | buyer, until T9 |
| rating reminder marker stamped (`ratingReminderAt`, 48 to 51 hours after the delivery's `confirmedAt`; 1.9.0) | `rating_reminder` | - | - | none |

**Check-ins and judgements (1.6.0, FUP-286 and FUP-338, spec 4.12).** They exist only behind the
flags: the check-ins, their reminders and the judgements are written only with `pickupClassification`
(ESC-34) or `dropoffClassification` (ESC-36) on, so with a flag off nothing here is ever sent. Each row
fires on the write that adds its field (an entry, a marker or the judgement), and each such write is
conditional and made once, so each party is told once (a retried record finds its inbox row, section 5).

- **Pickup.** The counterpart is told when the other side checks in: the farmer that the trucker
  (or, on a self-pickup, the buyer) has arrived, the trucker (or the buyer collecting) that the crops
  are ready. A check-in stored late (evidence only) tells nobody. The reminder marker is stamped by
  the order cron once, `reminder-lead-hours` (6) before `pickupDeadlineAt` and never before the
  window opens, while the judgement is pending and a party has not checked in; it tells each party
  whose check-in is still missing. A marker stamped only after the deadline (the cron was down)
  tells nobody. An admin's re-open of the judgement (`order-lifecycle.md`) removes the marker, so
  the new window has its own reminder.
- **Drop-off.** T9 in `delivery_arrived` and `delivery_confirm_reminder` is the drop-off check-in's
  receipt plus `silent-buyer-hours` (SSM, 48 by default): the order cron's own rule
  (`DropoffJudgement.SilentBuyerDeadline`; FUP-370 returns the same time on the order reads as
  `dropoffConfirmAt`), computed by the notifier with the same parameters, without the cron's
  one-minute settle margin.
  The buyer is told T9 is when the delivery "may be confirmed for you": the cron confirms only with
  complete evidence, and disputes otherwise. The reminder marker is stamped once,
  `reminder-lead-hours` before T9, while the order is on the road and pending; one stamped only
  after T9 tells nobody. Since 1.12.0 (FUP-400) the cron reads the order's delivery first: an order
  can lag its delivery (a buyer's confirm whose order follow was lost, an admin's cancel after
  pickup, which moves no order status), and a delivery known to have left the road gets no
  reminder; the order follows it at once, as at T9, with that move's notices
  (`order-lifecycle.md` 2.32.0). One that cannot be read is reminded of as before. An out-of-range attempt
  (`dropoffAttempt`) or a late check-in is no check-in and tells nobody.
- **Judged outcomes.** A no-show's status move tells the parties as any move of that status, with
  the outcome as `reason`, and the trucker judged absent is told `pickup_missed` with
  `trucker_no_show`. A pickup judged `scanned` tells nobody (the crops left the farm). The
  drop-off's system confirm says so to the buyer and the farmer; its system disputes tell all three
  parties with the reason, from the order row. Since 1.12.0 (FUP-400) a drop-off judgement that could
  move nothing (`queued`: no escrow, a refund armed, the manual payout queue or a settlement in
  flight; the order waits in the admin queue) tells all three parties that the delivery is under
  review, `dispute_opened` with `reason: queued`, from the write that stamps `queued` (once: the stamp
  is conditioned on `pending`). Before, the buyer told `delivery_arrived` and the reminder heard
  nothing at T9 while an admin decided. Never the GPS fix, the distance or another party's
  private data: names, crop, quantity, the party's own amount and the times only.

**Pickup re-open (1.10.0, FUP-332 and FUP-361).** Only an admin writes `pickupReopen`
(`order-lifecycle.md`, "Admin re-open"): `reopen-pickup` after a judgement sent to the admin queue
(FUP-287, check-ins kept) and `reopen-no-show` after a trucker no-show (FUP-330, `awaiting_transport
→ accepted`, check-ins cleared). Both exist only for a judged pickup, so with `pickupClassification` off
nothing here is sent. The admin is the actor, so every party of the order is told. The parties who
check in get `pickup_reopened` with the new `pickupDeadlineAt` as `deadlineAt`, so each can check in
again in the new window: the trucker (on a self-pickup the buyer collecting) and the farmer. The buyer
of a trip order has nothing to do in the new window and gets `pickup_reopened_info`, without a
deadline and not action-required (its push lives 24 hours); on a self-pickup the buyer is the
collector and gets one entry, `pickup_reopened`. Each party
is told once per re-open: the rule fires when the stamp with `exit: pending` appears or its `at` or
`fromVersion` changes (a second re-open), so a replay, a later write of the order or a check-in in the
new window tells nobody again. A later status move (judged again at the new deadline) tells the
parties as any such move does. The no-show re-open's status move emits the re-open notices instead of
the `accepted` row's `order_confirmed` (whose `pickupDate` is long past and which would leave out the
trucker, whose restored `truckerResponse` reads as the actor). A re-open with `exit: handoff_confirmed`
emits nothing of its own: its move to `pickup_confirmed` tells the buyer `picked_up` and the farmer
`handoff_recorded`, as any pickup does. The orders filter (every `MODIFY`) already passes it.

**Rating reminder (1.9.0, GCR-12).** Not behind a flag. The order cron's hourly `rating_reminders`
reads the deliveries confirmed 48 to 51 hours ago (three hourly tries each; nothing older is
backfilled) and stamps `ratingReminderAt` once on an order whose buyer has not rated the farmer or,
on a trip order, the trucker (never on a self-pickup). It stamps nothing while the order is not
`delivered`, `disbursing` or `settled`, when any dispute shows (an escrow `disputed` or
`dispute_resolved`, a held one by the status it was held from, `disputedAt`, `disputedBy` or
`disputeResolution` on the delivery, `disputeOverride*` on the order), when the buyer's account is
being deleted or the buyer is no longer a buyer, when the delivery is not the order's active one,
or when every ratee is rated; a ratee whose account is being deleted cannot be rated and does not
count (`order-lifecycle.md`). Only the buyer is told, once, when the marker appears. The text names
nobody: which ratee is unrated is not on the order row (the farmer and the trucker read it, and it
would tell them whether the buyer rated the other), so the notifier cannot know. A tap opens the
order, where the rate section is.

### Deliveries table (`INSERT`, the `MODIFY` that stamps `nearbyNotifiedAt`, and since 1.10.0 an admin's cancel)

| Change | Buyer | Farmer | Trucker | Action required |
|---|---|---|---|---|
| trucker delivery created | `delivery_scheduled` | `delivery_scheduled` | - (the creator) | none |
| self-pickup delivery created | - (the creator) | `buyer_collecting` | - | none |
| truck nearby marker stamped (`nearbyNotifiedAt`, absent before the write and present after it; 1.3.0) | `truck_nearby` (`truckerName`, `distanceKm`, `minutes`) | - | - | none |
| an admin cancelled the delivery after pickup (`status` moves to `cancelled` with `cancelReason: admin_cancelled`, from `pickedUp` or `inTransit`; 1.10.0) | `delivery_cancelled` | `delivery_cancelled` | `delivery_cancelled` (trip order) | none |

`truck_nearby` (LT-07, `live-trip-api.md` section 4): an accepted check-in put the truck within
5 km of the delivery's drop-off point while the delivery was `pickedUp` or `inTransit`. The
server stamps the delivery's server-only `nearbyNotifiedAt` (with `nearbyDistanceKm` and
`nearbyMinutes`) in a conditional write, once per delivery (`delivery-verification-api.md`
1.20.0), and this row derives the event from that stamp, so a check-in sent again, a later
check-in or a retried record never tells the buyer twice. The change is the server's, not the
buyer's, so the buyer is told. The event's `entity` is `delivery` and its `orderId` the
delivery's order, so the push carries `tag` `order-<orderId>`, `data.type` `order` and
`data.event` `truck_nearby`. Any other delivery update (a status move, a GPS write) emits
nothing here: the order's mirror tells the parties. The deliveries stream's event filter passes
`INSERT`, exactly this `MODIFY` and (1.10.0) the admin cancel below to the function.

`delivery_cancelled` (1.10.0, FUP-342): an admin's cancel of a delivery after its pickup
(`POST /admin/deliveries/{deliveryId}/cancel`, FUP-19, `delivery-verification-api.md`) settles its
money in the same request and moves no order status, so no order row tells the parties. The rule
reads the delivery's `MODIFY` whose new `status` is `cancelled` with `cancelReason: admin_cancelled`
and whose old `status` was not `cancelled`, so it fires once per delivery. The admin is the actor, so
all of the delivery's parties are told: its buyer, its farmer and, on a trip delivery, its trucker (a
self-pickup has none). Any other cancel (a party's, the judgement's, an escrow refund's) emits nothing
here, as before. The event's `entity` is `delivery` and its `orderId` the delivery's order, so a tap
opens the order. Not behind a flag (FUP-19 has none). The deliveries filter passes this `MODIFY` only
(`eventName: MODIFY`, new `status` `cancelled`, new `cancelReason` `admin_cancelled`, old `status` not
`cancelled`). Since 1.13.0 (FUP-352) an admin's cancel from `pending` (only a delivery whose order row is missing,
after a `settle_as_is` verdict, `delivery-verification-api.md` 2.31.0) tells nobody: the notice says "after pickup",
and those goods never left the farm.

### Escrows table (`MODIFY`)

| Change | Buyer | Farmer | Trucker | Action required |
|---|---|---|---|---|
| `refunded` | `refund_sent` (`amountEtb`; after a cancel fee what came back, the escrow's `refundedTotal`, 1.14.0) | - | - | none |
| `released` | - | `payout_sent` (`amountEtb`) | `payout_blocked` when the trucker leg waits on identity or phone checks (`truckerPayoutPending`; `reason`) | trucker, when blocked |
| `completed` | - | - | `payout_sent` (`amountEtb`, the transport leg) | none |
| settlement blocked by the farmer's identity check (the sweep stamps the block on the escrow row; the `release_blocked_kyc` audit row alone is not streamed) | - | `payout_blocked` (`reason`) | - | farmer |
| manual payout queue opened (`manualPayout: open`) | - | `payout_processing` | `payout_processing` (transport leg) | none |
| `disputed` | `dispute_opened`; the disputer gets `dispute_received` instead (inbox only) | same | same, once a delivery is linked (`deliveryId`) | none |
| `disputed` by the order cron's drop-off judgement (`disputedBy: system`, a `disputeDescription` starting with `delivery_overdue:`, `silent_buyer:` or `dropoff_out_of_range:`; 1.6.0) | - (the order row tells it, with the reason) | - | - | none |
| `dispute_resolved` | `dispute_resolved` (`resolution`) | `dispute_resolved` (`resolution`) | `dispute_resolved` (`resolution`), once a delivery is linked | none |
| `held` (fraud review) | `under_review` (inbox only) | `under_review` (inbox only) | `under_review` (inbox only), once a delivery is linked | none |

The escrow names the trip's trucker from funding on, before the trucker is asked; a status change
reaches the trucker only once a delivery (the trucker's own, after committing) is linked. A known
gap, failing closed (1.6.0): when a buyer's confirm lands between the drop-off judgement's freeze and
its delivery write (`delivery-verification-api.md` P.4), the escrow stays the system's dispute on a
delivered order and the order row never says it; the parties hear the verdict (`dispute_resolved`). The same holds when the buyer disputes in that window: the buyer's freeze answers `AlreadyDisputed`, no
escrow write follows, the order row stays at judgement `pending`, and the farmer and the trucker hear of the
dispute only at its verdict. Both stay open (FUP-696): telling the system's drop-off dispute from the escrow
row's freeze instead of the order row would close them, but the escrow row carries no crop or quantity and
names the trucker only once a delivery is linked, so it is not done here.

### Reputation-events table (`INSERT`, 1.5.0, ESC-28; the `MODIFY` of a decision, 1.8.0, FUP-195)

`reputation-api.md` section 10 and `reputation-architecture.md` section 9. The source filter
passes only rows whose `code` is a penalty code or `TIER_CHANGED`; the rules then skip a penalty
row with 0 points. Only the row's own party (`userId`, a farmer or a trucker) is ever told; a buyer
never is. The rows exist only while `reputationPenalties` is on.

| Row inserted | Party (`userId`) | Action required |
|---|---|---|
| a penalty (`DECLINED_REQUEST`, `RESPONSE_EXPIRED`, `CANCELLED_AFTER_ACCEPT`, `LATE_CANCEL`, `TRIP_CANCELLED_WITH_BOOKINGS`, `NO_SHOW`, `DELIVERY_OVERDUE`) with `points` above 0 and not all of them earned back at once (a penalty a banked credit took the point of is silent, `reputation-api.md` 1.13.0 section 1.6) | `penalty_recorded` (`eventId`, `code`, `points`, `activePoints`) | none |
| `TIER_CHANGED` | `tier_changed` (`fromTier`, `toTier`, `restrictedUntil` when `toTier` is `restricted` and the restriction has an end) | none |
| (1.8.0, `MODIFY`) an event row an admin excused or upheld (`reputation-api.md` 9.3): `decidedVersion` equal to `version`, no `appealStatus`, the code an order event, `party` a farmer or a trucker | `appeal_decided` (`eventId`, `code`, `decision`, `note`) | none |

`appeal_decided` (1.8.0): the stream carries the new image only, so the decision's own write is the
record whose `decidedVersion` (stamped by the decision) equals `version`. A second filter on the
source passes a `MODIFY` with `decidedVersion` and no `appealStatus`; a later write of the row (an
earn-back, the daily expiry) moves `version` on and tells nobody, and a row decided before 1.8.0
has no `decidedVersion` and never speaks. A party whose tier moved with the decision also gets
`tier_changed`, from the tier row.

Entity `reputation`, `entityId` the row's `eventId`, no `orderId`. The inbox key is
`{record time}#{type}#{eventId}` like every other row, so a retried record writes nothing twice.

The matrix is the complete list of types: every constant in `NotificationTypes.All` appears
above, and nothing else is ever written. A new type is a version bump here first.

---

## 4. Params

`params` is a flat map of plain-text strings. The keys are `NotificationParams` on the server;
a type carries only the keys its text needs, and a missing key renders as nothing.

| Key | Meaning |
|---|---|
| `buyerName` | The buyer's display name as the order row denormalizes it. All three names are scrubbed before the row is written: a name with 7 or more numerals in total loses its numerals and phone separators, and control and format characters (a right-to-left override) are removed |
| `farmerName` | The farmer's display name |
| `truckerName` | The trucker's display name (trip orders) |
| `cropType` | The order's crop type code (`teff`, `wheat`, ...); clients localize it |
| `quantityKg` | The order quantity in kilograms, digits only |
| `amountEtb` | The amount moved or held, in ETB with two decimals, digits and a point only; clients format it. It is the recipient's own money (1.4.0): the buyer reads the order total (`orderTotal`, the escrow's `amount`), the farmer the crop leg (`cropCost`, the escrow's `farmerPayout`), the trucker the transport leg (`transportCost`, the escrow's `truckerPayout`); a leg the row does not carry is no amount, never the buyer's total. On `order_cancelled` with `buyer_cancelled` or `buyer_no_show` the farmer and the trucker read their share of the buyer's cancel fee, or no amount without one (1.14.0) |
| `deadlineAt` | ISO 8601 UTC; when the request closes or the window ends; clients show it in Ethiopia time (the clock per language: section 2). On `pickup_reminder` it is `pickupDeadlineAt`; on `delivery_arrived` and `delivery_confirm_reminder` (1.6.0) T9, when the delivery may be confirmed for a silent buyer |
| `pickupDate` | ISO 8601 UTC; the agreed pickup date (the trip's departure on a trip order) |
| `reason` | A code, never free text: a `transportFailure`, `declineReason`, `cancelReason` or payout-block reason; clients localize it. Since 1.6.0 also the judgement behind a judged pickup or drop-off: `trucker_no_show` on `pickup_missed`, `both_present_no_scan` or `unchecked_check_in` on `pickup_overdue` and `pickup_missed`, `auto_confirmed` on `delivered` and `delivered_payout_pending`, `delivery_overdue`, `silent_buyer` or `dropoff_out_of_range` on `dispute_opened`, and since 1.12.0 `queued` on `dispute_opened` (the drop-off judgement waits for an admin); such a reason has its own words (section 2) |
| `cancelledBy` | `buyer`, `farmer`, `trucker` or `system` |
| `resolution` | `farmer_wins` or `buyer_wins` on `dispute_resolved` |
| `party` | `buyer`, `farmer` or `trucker`: the counterpart the text names (who disputed, who dropped out) |
| `distanceKm` | `truck_nearby` (1.3.0): the truck's great circle distance to the drop-off point at the check-in, in km with one decimal (`3.2`), digits and a point only |
| `minutes` | `truck_nearby` (1.3.0): minutes from the check-in to the start of the arrival window (the track's `eta.from`, `live-trip-api.md` section 2), a whole number rounded to 5; absent when it rounds to 0 or is unknown. Never a clock time |
| `eventId` | `penalty_recorded` (1.5.0): the reputation event's slot id (`CANCEL#ord-7f3a`) |
| `code` | `penalty_recorded` (1.5.0): the event code (`reputation-api.md` 1.1); clients localize it |
| `points` | `penalty_recorded` (1.5.0): the points the event added, a whole number above 0 |
| `activePoints` | `penalty_recorded` (1.5.0): the party's active points right after it |
| `fromTier`, `toTier` | `tier_changed` (1.5.0): `good`, `warning`, `low` or `restricted` (the party's own internal tier) |
| `restrictedUntil` | `tier_changed` to `restricted` (1.5.0): ISO 8601 UTC end of the restriction; absent while an admin review is open |
| `eventId`, `code` | also on `appeal_decided` (1.8.0): the decided event's slot id and code |
| `decision` | `appeal_decided` (1.8.0): `excused` (its points no longer count) or `upheld` (the points stay); clients localize it |
| `note` | `appeal_decided` (1.8.0): the admin's note to the party (`reputation-api.md` 9.3, 3 to 500 characters), the one free text a param carries: an admin's words to the party it is about, the text their event list shows. Stored with control, format and template characters removed and every run of 9 or more digits (single or double spaces, hyphens, dots or brackets between them allowed: a phone number) cut to an ellipsis; absent when nothing is left. Never in the push |
| `commissionRate` | `order_commission_changed` (1.7.0): the new rate as a fraction, digits and a point only (`0.025` is 2.5 %, `0` is no commission); clients show it as a percent |
| `orderTotal`, `orderTotalBefore` | `order_commission_changed` (1.7.0): the order total at the new rate and before it, in ETB with two decimals (`orderTotal` equals the buyer's `amountEtb`) |

Clients render the inbox text from `type` + `params` with their own localization (ARB keys per
type in all three languages), so a language switch re-renders the whole history. The push text
is the server's rendering of the same `type` + `params` at send time and is not stored.

---

## 5. Delivery guarantees

- **At least once.** DynamoDB Streams deliver a record at least once and the Lambda may be
  retried. The inbox put is conditional on the key `{createdAt}#{type}#{entityId}` with
  `createdAt` = the stream record's time, which is stable across retries, so one change
  produces exactly one entry per recipient however often the record is replayed.
- **Push follows the put, repeats are harmless.** The push is sent whether or not the put was
  new; the device collapses repeats by `tag`. A failed publish to a stale endpoint disables
  that endpoint and never fails the record.
- **Poison records.** A record that still fails after three retries (four attempts) goes to the
  `{prefix}-notify-dlq` SQS queue and raises an alarm. The queue holds the shard and sequence
  metadata of the record, not the images: the runbook re-derives the event from the current
  table state within the stream's 24 hour retention. The event-source mapping bisects a
  failing batch and gives up on records older than one day.
- **Alarms.** `NotifyDlqMessages` (anything in the queue), `NotifyStreamIteratorAge` (the
  function is falling behind the streams) and `NotifyStreamErrors` (Lambda errors). All three
  notify the monitoring topic.
- **Log line.** The function logs one Information line per emitted event,
  `NOTIFY_EMITTED type=<type> entity=<entity> entityId=<id> recipient=<userId> push=<true|false> new=<true|false>`
  (`new=false` is a replay that found its row). It is the line the setup runbook looks for.
- **Order of arrival.** Entries are shown by `createdAt` but reach the inbox in processing
  order, which differs (three streams in parallel, retries, bisection). The incremental pull
  therefore reads by write time with a 2 minute overlap and the client dedupes by
  `notificationId`, so an entry written late is never skipped. A push may arrive before the
  client's pull sees the row (the table write and the publish are two calls), so the client
  pulls with `since` and a 3 second follow-up on a push, as the chat inbox does.
- **Batch failures stop the batch.** A record whose rules or inbox write fail is reported and
  the records after it in the batch wait for the retry (Lambda resumes from the first failed
  record), so they are not pushed twice. A record without `ApproximateCreationDateTime` fails
  rather than get a clock-based key.

---

## 6. Client rendering (1.1.0)

- The bell lists the inbox on mobile and web (mobile also lists the sync queue's failed and
  pending changes). Opening it marks every entry seen; the dot shows while one is unseen. Tapping
  an entry with an `orderId` opens the order. Web also routes `/orders/{orderId}`.
- Each type has a title and a body in en, am and om; the body places only the names (`buyerName`,
  `farmerName`, `truckerName`; a missing name reads as the role). A detail line under it shows the
  crop and quantity, the amount (`amountEtb`, formatted, with the currency word) and, for an
  action-required type, when it is due (`deadlineAt` in Ethiopia time). `payout_blocked` names what
  is needed from `reason` (Fayda, phone or profile), `dispute_resolved` who gets the money from
  `resolution`. A type the client does not know reads "Order update". `truck_nearby` (1.3.0)
  names the trucker and says the truck is less than 5 km away; it leaves out `distanceKm` and
  `minutes`, which only the push says, because the entry stays in the history and "in 25
  minutes" goes stale.
- Since 1.6.0 (FUP-286 and FUP-338, app build after ESC-36's client) the six check-in types have
  their own title and body in en, am and om (`trucker_arrived`, `buyer_arrived` and
  `delivery_arrived` name the party who arrived, `crops_ready` the farmer), and `pickup_reminder`,
  `delivery_arrived` and `delivery_confirm_reminder` are action-required, so the detail line shows
  `deadlineAt` (T9 for the drop-off). A judged outcome's `reason` (section 4) picks that outcome's
  own title and body, as the push does; an older build reads the type's own words. am and om are
  machine drafted (native review owed).
- Since 1.8.0 (FUP-195) `appeal_decided` names the record as My reputation does and the decision
  ("Penalty points removed": "Our team removed the points."; "The penalty points stay": "Our team
  reviewed it and kept the points."), then the admin's note ("Note from our team: ..."). A decision
  the build does not know reads "Your record was reviewed". Its entry opens My reputation. The push
  says the decision without the note (a lock screen is not private). A build before it reads
  "Order update" and its tap opens nothing (no `orderId`). am and om are machine drafted (native
  review owed).
- Since 1.10.0 (FUP-332, FUP-361, FUP-342) `pickup_reopened` reads "Pickup open again": "Our team
  opened the pickup again with a new deadline, shown below. Open the order to see what to do." It is
  action-required, so the detail line shows the new `deadlineAt`, and the order detail offers the
  check-in buttons again for the new window (the phone no longer counts a check-in it sent before a
  re-open that cleared the server's check-ins: `sync-protocol.md` 1.77.0). `delivery_cancelled` reads
  "Delivery cancelled": "Our team cancelled this delivery after pickup. Its money was already
  settled. Open the order for details.", not action-required. Both open the order. A build before
  them reads "Order update" and its tap still opens the order. am and om are machine drafted (native
  review owed, FUP-631). `pickup_reopened_info` (the trip order's buyer) reads "Pickup open again":
  "Our team opened the pickup again for the trucker and the farmer. You do not need to do anything.",
  with no due time.
- Since 1.12.0 (FUP-400) `dispute_opened` with `reason: queued` reads "Delivery under review": "Our
  team is checking the delivery and will decide what happens next." (the push adds the crop and the
  quantity), the same to the buyer, the farmer and the trucker. Not action-required. It says nothing
  of the money, which could not be frozen. A build before it reads the type's own words ("Problem
  reported"). am and om are machine drafted (native review owed, FUP-698).
- Since 1.9.0 (GCR-12) `rating_reminder` reads "Rate your order": "Tell others how your order went."
  (the push says the same in en, am and om), with the order's facts on the detail line and no due
  time: it is not action-required, so its push lives 24 hours. It names nobody (section 3). The
  push may take the place of an earlier push of the same order in the tray (one `tag` per order);
  the inbox keeps both. A build before it reads "Order update" and its tap still opens the order.
  am and om are machine drafted (native review owed, GCR-14).
- Since 1.7.0 `order_commission_changed` reads "Order total changed" and names the new rate and
  total ("The platform commission on this order is now 2.5%. New total: 3,809.01 ETB. Nothing has
  been paid yet."); without a readable `commissionRate` or `orderTotal` it asks the buyer to open
  the order before paying. Not action-required: the buyer pays when they choose. A build before it
  reads "Order update". am and om are machine drafted (native review owed).
- Mobile keeps the newest 200 entries per user in Isar and the cursor in shared preferences; a pull
  with no entries on the device (first sign-in, or after a logout cleared them) ignores the stored
  cursor and reads the newest page. Web keeps the entries for the session and the read marker (the
  newest `createdAt` seen) in shared preferences; an entry an incremental pull brings after the bell
  was opened counts as unseen whatever its `createdAt` (rows arrive out of event order). Logout
  deletes the user's entries from Isar.
- One pull follows at most 5 pages and stores the first page's cursor. Entries beyond those pages
  (a phone offline for days) are left to history, as on a first pull: re-reading from the old
  cursor would fetch the same newest pages on every pull.
- A user's pulls are at least 30 seconds apart unless a push forces one (Home rebuilds the bell on
  every sync result); a failed pull does not hold the next one back. Web, which has no push, pulls
  every 2 minutes while Home is shown.

---

## Invariants

1. **Offline-first.** The inbox and the Action-needed cards work without push: a party without
   a token, without Play services or offline at send time sees the same entries on the next pull.
   Push never carries information the inbox lacks.
2. **No PII.** No phone number, email, Fayda number or address in an inbox row, a push title,
   body or data. Names are display names only. The admin's note on `appeal_decided` (1.8.0) is
   stored with digit runs of phone length cut (section 4).
3. **Role visibility unchanged.** An entry only ever describes an order the recipient is a party
   to (its buyer, farmer or trucker). A farmer never learns of another farmer's orders, a
   trucker of another trucker's trips. `GET /notifications` reads the caller's partition and
   nothing else.
4. **Language from the recipient's profile.** The push renders in the recipient's
   `preferredLanguage`, never the actor's or the device's. The inbox renders on the device.
5. **The actor is never notified** of a change their own action caused (section 3, with the
   buyer's `delivered` entry as the one exception).
6. **Exactly one entry per change and recipient**, however often the stream replays (section 5).
7. **Complete.** Every type in `NotificationTypes.All` has a row in section 3, push text in
   three languages and an inbox rendering on both clients.

---

## Changelog

| Version | Date | Change |
|---------|------|--------|
| 1.14.0 | 2026-12-17 | The buyer's cancel fee (`order-lifecycle.md` 2.36.0): `order_cancelled` with `reason: buyer_cancelled` (the farmer, and the trucker once asked) has its own push and inbox words in en, am and om; its `amountEtb`, and that of `buyer_no_show` to the farmer, is the recipient's share of the fee, absent without one (before: the whole leg, which they do not get). `refund_sent` after a fee carries the amount that came back |
| 1.13.0 | 2026-12-08 | `delivery_cancelled` is not sent for an admin's cancel from `pending` (FUP-352, `delivery-verification-api.md` 2.31.0): the admin cancel now takes a `pending` delivery whose order row is missing (left by a `settle_as_is` verdict), whose goods never left the farm, so the "after pickup" notice would be wrong; the rule reads the old `status` it already has. A cancel from `pickedUp` or `inTransit` tells the three parties as before. No new type, text or infra |
| 1.12.0 | 2026-12-04 | A queued drop-off judgement speaks (FUP-400, `order-lifecycle.md` 2.32.0): the order cron's write that stamps `dropoffJudgement: queued` (the money could be neither frozen nor confirmed: no escrow, a refund armed, the manual payout queue or a settlement in flight; the order waits in the admin queue and nothing moves) tells the buyer, the farmer and the trucker `dispute_opened` with the new `reason: queued`, once, not action-required, with its own words ("Delivery under review": our team is checking the delivery and will decide what happens next; nothing of the money). Behind `dropoffClassification` (the stamp exists only with it on); no new type, param key or infra (the orders filter passes every `MODIFY`). Push text in en, am and om, inbox text on both clients (am and om machine drafted, native review owed, FUP-698). Also the silent buyer's reminder: the cron reads the order's delivery before it stamps `dropoffReminderAt`, so a delivery known to have left the road (a lost order follow, an admin's cancel after pickup) gets no `delivery_confirm_reminder`. The freeze-window races of the system's dispute stay open (section 3, FUP-696). |
| 1.11.0 | 2026-12-04 | `data.recipientId` (FUP-609, section 2): every push names its recipient's `userId`, and the phone drops an order or reputation push for another account than the one signed in now (`PushNotificationService.isOrderPushFor`), foreground and tapped, so a shared phone no longer reads `GET /orders/{orderId}` of the previous account's order under the new one (`403 ORDER_FORBIDDEN`). A push without the field, from an older server, is handled as before, so the server and the app may ship in either order. Additive; no new type, no inbox change, web unchanged (no push). `GET /orders/{id}` by a non-party stays out of the fraud signals for now (`fraud-detection-architecture.md` 3.56.0, section 15) |
| 1.10.0 | 2026-12-03 | Three types. `pickup_reopened` (FUP-332, FUP-361): to the trucker (on a self-pickup the buyer collecting) and the farmer when an admin re-opens a judged pickup with a new window (`pickupReopen` with `exit: pending`, from `reopen-pickup` or `reopen-no-show`), once per re-open, `deadlineAt` = the new `pickupDeadlineAt`, action-required; `pickup_reopened_info` to the buyer of a trip order for the same re-open, without a deadline, not action-required; the no-show re-open's `awaiting_transport → accepted` no longer emits `order_confirmed`; a `handoff_confirmed` re-open emits nothing of its own. Behind `pickupClassification` in practice (the judgement exists only with it on). `delivery_cancelled` (FUP-342): to the delivery's buyer, farmer and trucker when an admin cancels the delivery after pickup (`cancelReason: admin_cancelled`, FUP-19), once per delivery, entity `delivery`, not action-required, no flag. Infra: a third filter on the deliveries source (that `MODIFY` only); the orders filter already passes the re-open; no new grant. Push text in en, am and om, inbox text on both clients (am and om machine drafted, native review owed, FUP-631). Client: the order detail asks for the check-ins again after a re-open (`sync-protocol.md` 1.77.0) |
| 1.9.0 | 2026-11-29 | `rating_reminder` (GCR-12, `good-conduct-rewards.md` section 6): to the buyer only, once per order, 48 hours after the delivery was confirmed while the farmer or, on a trip order, the trucker has no rating for it. Derived from the orders `MODIFY` that adds the new server-only marker `ratingReminderAt` (`order-lifecycle.md` 2.28.0), which the order cron's hourly `rating_reminders` stamps; never while the order is in or was in a dispute, for a buyer whose account is being deleted, or once every ratee that can still be rated is rated (section 3). Not behind a flag. The existing orders filter passes it; infra: one EventBridge rule, the order cron's reserved concurrency 6 to 7, no new grant (the ratings are read through the cron's Query grant on `RateeIdCreatedAtIndex`). No params beyond the usual order ones; the text names nobody. Push text in en, am and om, inbox text on both clients (am and om machine drafted, native review owed). Not action-required.. Also (GCR-10, `reputation-api.md` 1.13.0 section 1.6): no `penalty_recorded` for a penalty inserted with `earnedBack` equal to its `points` (a banked credit took its point); no wire change |
| 1.8.0 | 2026-11-27 | `appeal_decided` (FUP-195, `reputation-api.md` 1.11.0): to the party (a farmer or a trucker, never a buyer) when an admin excuses or upholds one of their events. Derived from the reputation-events `MODIFY` of the event row: the decision write stamps `decidedVersion` and the rules keep the record whose `decidedVersion` equals `version`, with no open appeal (the new image is all the stream carries). Infra: a second filter on the reputation-events source (`MODIFY`, `decidedVersion` present, `appealStatus` absent); no new grant. Params `eventId`, `code`, `decision` (`excused` or `upheld`), `note` (the admin's note, phone-length digit runs cut). Entity `reputation`, no `orderId`; the inbox entry opens My reputation. Push text in en, am and om says the decision, never the note; inbox text on both clients shows the note (am and om machine drafted, native review owed). Not action-required. |
| 1.7.1 | 2026-11-27 | Client (FUP-205): a tapped `penalty_recorded` or `tier_changed` push opens My reputation on the phone, from the background and after a cold start, for a signed-in farmer or trucker; the foreground push pulls the inbox (no order to pull). No server or wire change |
| 1.7.0 | 2026-11-26 | `order_commission_changed`: to the buyer only, when an admin agreed another commission on their unpaid order (`POST /admin/orders/{orderId}/commission`, `order-lifecycle.md` 2.26.0). Derived from the orders `MODIFY` whose `commissionRate` moved while the status stays `created` or `pending_payment` (the existing filter already passes it; no infra change). Params `commissionRate`, `orderTotal`, `orderTotalBefore` (and `amountEtb`, the new total). Push text in en, am and om, inbox text on both clients (am and om machine drafted, native review owed). Not action-required. |
| 1.6.0 | 2026-11-13 | Check-in pushes (FUP-286 and FUP-338, spec 4.12), behind `pickupClassification` and `dropoffClassification` (nothing is sent with a flag off). Six types: `pickup_reminder` (each party who has not checked in, until `pickupDeadlineAt`, from the new `pickupReminderAt` marker), `trucker_arrived` and `buyer_arrived` (the farmer, when the arrival check-in lands), `crops_ready` (the trucker or the buyer collecting), `delivery_arrived` (the buyer, when the trucker's drop-off check-in counts, `deadlineAt` = T9) and `delivery_confirm_reminder` (the buyer before T9, from the new `dropoffReminderAt` marker); the three with a deadline are action-required. T9 is the order cron's own rule with `silent-buyer-hours` (the notifier reads the order timings). The judged outcomes speak in their own words through `reason` on existing types: `trucker_no_show` (`transport_failed`, `transport_failed_keep_crops`, and `pickup_missed` to the trucker judged absent), `farmer_no_show` and `buyer_no_show` (`order_cancelled`), `both_present_no_scan` and `unchecked_check_in` (`pickup_overdue`, `pickup_missed`), `auto_confirmed` (`delivered` to the buyer, `delivered_payout_pending` to the farmer), `delivery_overdue`, `silent_buyer` and `dropoff_out_of_range` (`dispute_opened` to all three, from the order row; the escrow row's system dispute stays silent). A pickup judged `scanned` no longer tells the parties the pickup was late. Push text in en, am and om, inbox text on both clients (am and om machine drafted, native review owed). `order-lifecycle.md` 2.23.0 |
| 1.5.1 | 2026-11-12 | Clients (ESC-31, `reputation-api.md` 1.6.0): `penalty_recorded` and `tier_changed` have their own inbox title and body in en, am and om, and the inbox entry opens My reputation on the phone and the web. A tapped push still opens the app (TASK FUP-205). No server or wire change. |
| 1.5.0 | 2026-11-07 | Two reputation types (ESC-28, `reputation-api.md` section 10): `penalty_recorded` and `tier_changed`, to the party only, from a fourth source, the reputation-events table stream (`INSERT`, filtered on `code`); params `eventId`, `code`, `points`, `activePoints`, `fromTier`, `toTier`, `restrictedUntil`; entity `reputation` with no `orderId`; push text in en, am and om (am and om await native review). Behind `reputationPenalties` (no row is written while it is off). Client inbox text and the My reputation tap: ESC-31 |
| 1.4.1 | 2026-11-07 | Doc only (ESC-14 drift pass): the footer said Last Updated 2026-10-28, before 1.3.0's day and 1.4.0; it now carries the date and the version like the other contracts. No wire change |
| 1.4.0 | 2026-11-04 | `amountEtb` is the recipient's own money on every order and escrow event (F-1): the farmer reads the crop leg and the trucker the transport leg, never the buyer's total (the farmer's `order_request` said "Buyer paid" with the buyer's total). A legacy order without `cropCost` gives the farmer no amount. The `order_request` push says the amount is the farmer's ("Buyer {buyer} paid 40,000 ETB for you, held safely until delivery.", the same in am and om). No new param, type or endpoint. |
| 1.3.0 | 2026-10-28 | `truck_nearby` (LT-07, `live-trip-api.md` section 4): a new type for the buyer when a check-in puts the truck within 5 km of the drop-off, derived from the deliveries table `MODIFY` that stamps `nearbyNotifiedAt` (once per delivery, conditional write); params `truckerName`, `distanceKm` (one decimal) and `minutes` (to the start of the arrival window, rounded to 5, absent at 0); push text in en, am and om with no clock time; push time to live one hour; inbox text names the trucker without the minutes. The deliveries stream's filter also passes that `MODIFY`. |
| 1.2.0 | 2026-10-28 | Push text deadlines on the Ethiopian clock in `am` and `om` (LT-04, `live-trip.md` section 9): `27 ኦክቶ ከምሽቱ 12:00`, `27 Onk 12:00 galgala`; `en` unchanged (`27 Oct 18:00`). Section 2 states the format per language. No payload, param or endpoint change. |
| 1.1.0 | 2026-10-27 | Clients (ESC-21 PR 3, app build 3): the bell lists the inbox on mobile and web, a tap opens the order (push from the background or a cold start too), web route `/orders/{orderId}`, inbox text per type in three languages with a detail line, read state on the device, the 200-entry cap and the cursor rules (section 6). No server change. |
| 1.0.0 | 2026-10-26 | Initial: `GET /notifications` inbox, FCM push payload with `data.type: order`, the event matrix over the orders, deliveries and escrows streams, params, at-least-once delivery with the conditional inbox put, DLQ and alarms (ESC-21). |

---

**Last Updated**: 2026-12-04
**Version**: 1.12.0
**Status**: Draft
