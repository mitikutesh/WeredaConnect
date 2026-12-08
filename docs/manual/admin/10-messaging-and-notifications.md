# Messaging and notifications

What this chapter covers: the in-app chat between the parties of an order, the notification inbox, device notifications (Android, through Firebase Cloud Messaging and Amazon SNS), the text messages (SMS) the platform sends, and the background functions that produce all of them.
It explains who can reach whom and when, what each party is told at each step of an order, in which language, and what you can see or do as an administrator.

## 1. The three channels at a glance

| Channel | What it carries | Where it lives | Works offline | Languages |
|---|---|---|---|---|
| In-app chat | Messages between the buyer, farmer and trucker of one order | `{prefix}-messages` table, plus a copy on the phone (mobile) | Writing yes (queued); reading what is already on the phone yes | Whatever the user types |
| Notification inbox (the bell) | One entry per order, delivery, money or reputation event | `{prefix}-notifications` table, plus a copy on the phone (mobile) | Reading what is on the phone yes | Rendered on the phone in the app language (am, om, en) |
| Device notification | A tray notification on Android for new chat messages, order events and buyer match alerts | Not stored; sent through SNS to FCM | No (FCM holds it until the phone is back, up to its time to live) | Order events: the recipient's preferred language. Chat and match alerts: see section 6 |
| SMS | Sign-up codes, a resend of a code, an optional new-device warning | Not stored | No | am, om, en |

Web users (the browser app) get the chat and the inbox but never a device notification: the web build does not include the notification client.

Sources: mobile/lib/core/notifications/push_notification_service.dart (class doc), server/src/Functions/OrderNotifyStreamFunction.cs, server/src/Functions/MessageStreamFunction.cs, server/src/Functions/CropMatchStreamFunction.cs, server/src/Services/SnsSmsSender.cs

## 2. In-app messaging

### 2.1 Who can message whom

Chat is always tied to one order or to that order's delivery. There is no free chat between users, and no chat before an order exists.

Every message names a context:

| Context type | Can take new messages | Notes |
|---|---|---|
| `order` | Yes, while the order's contact is open for both sender and recipient | The main thread |
| `delivery` | Yes, under the same rule, judged on the delivery's order | A delivery with no order is always closed |
| `crop` | No, never (refused with `MESSAGE_CONTACT_LOCKED`) | Kept only so old threads from before the rule still display |
| `trip` | No, never (refused with `MESSAGE_CONTACT_LOCKED`) | Same as `crop` |

The sender and recipient must be two different people, both listed on the order (or delivery) as its buyer, farmer or trucker. A role the client claims is never trusted: the server reads the order row.

Role rules, in plain words:

- Buyer and farmer of an order may write to each other once the money is held and the farmer has accepted.
- The trucker joins only after committing to the transport (their answer is `accepted`). A trucker who declined, let the request expire, dropped out, or was never asked cannot write or be written to.
- On a self-pickup order there is no trucker, so only buyer and farmer talk.
- A farmer never reaches another farmer, and a trucker never reaches another trucker, because only the parties of one order are allowed.

Sources: server/src/Functions/SyncFunction.cs (ProcessMessageAsync, VerifyMessageContextAsync, AllowedMessageContextTypes), server/src/Helpers/ContactReveal.cs

### 2.2 When contact is open (the contact rule)

The same rule decides whether the parties can see each other's phone number on the order and whether they can send new chat messages. It exists so a buyer and a farmer or trucker cannot agree to trade off the platform and skip the commission.

| Order status | Buyer and farmer | Trucker |
|---|---|---|
| `created`, `pending_payment`, `payment_submitted`, `payment_failed` | Closed | Closed |
| `funded` or `awaiting_transport` | Open only if the farmer's response is `accepted` | Open only if the trucker's response is `accepted` and buyer-farmer contact is open |
| `accepted`, `pickup_confirmed`, `in_transit`, `delivered`, `disbursing`, `settled`, `disputed` | Open | Open if the trucker's response is `accepted` |
| `cancelled`, `rejected`, `dispute_resolved` | Closed | Closed |

An admin refund or dispute override that leaves the order in its status also closes contact (the order carries a refund override or dispute override stamp).

Reading is looser than writing. Buyer and farmer can always read the threads of their own orders, even after contact closed. The order's trucker can read the order and delivery threads only while committed (trucker response `accepted`); a trucker who dropped out sees nothing of that order's threads, on every read path.

Sources: server/src/Helpers/ContactReveal.cs (OpenOrderStatuses, ClosedOrderStatuses, IsOpen, IsTruckerOpen, IsOpenFor, MayReadThreads), server/src/Functions/MessageFunction.cs (FilterReadableAsync)

### 2.3 Conversation ids

A conversation is not a stored object. It is a grouping key computed the same way on the phone and on the server:

`{contextType}:{contextId}:{lowerUserId}:{higherUserId}`

The two user ids are sorted, so both people get the same key. The server refuses a message whose conversation id does not match this formula for its context and its two parties. One order can therefore have up to three threads (buyer-farmer, buyer-trucker, farmer-trucker), and its delivery up to three more.

Sources: server/src/Functions/SyncFunction.cs (ProcessMessageAsync, expectedConversationId), mobile/lib/features/messaging/domain/repositories/base_message_repository.dart (conversationIdFor)

### 2.4 Sending a message, step by step

1. The user types and taps send. On mobile the message is saved on the phone first and a `message` operation is put in the sync queue (it goes out with the next sync; see chapter 11). On web it is sent straight away.
2. The server checks, in order:
   1. The messages table is configured, else `MESSAGE_UNAVAILABLE`.
   2. The action is `create` (messages can never be edited or deleted), else `MESSAGE_VALIDATION`.
   3. Only known fields are present: `messageId`, `conversationId`, `contextType`, `contextId`, `senderId`, `recipientId`, `body`, `createdAt`. Names and phone numbers sent by the client are dropped first.
   4. Required ids are present, `contextType` is one of the four, `body` is not blank and is 1000 characters or fewer, `createdAt` (if sent) is a valid time.
   5. `messageId` equals the operation's entity id.
   6. `senderId` is the signed-in user. If not, the message is refused with `MESSAGE_UNAUTHORIZED` and a `ROLE_FORBIDDEN` fraud signal is written on the caller.
   7. Sender and recipient differ.
   8. The conversation id matches the formula.
   9. Both are parties of the order or delivery and contact is open for both (section 2.2).
   10. Both users exist, and the recipient is not deleting or deleted their account.
3. The server writes the sender's and recipient's display names from the users table (so nobody can fake a name) and stores the message. Phone numbers are never stored on a message.
4. If the body contains a phone number, the message is still stored. See section 2.6.
5. The new row triggers the message stream function, which sends a device notification to the recipient (section 6.2).

A resend of a message the server already holds is answered `duplicate`, never stored twice. This also covers the case where contact closed between the first send and the resend.

Sources: server/src/Functions/SyncFunction.cs (ProcessMessageAsync, ValidateMessageFields, AllowedMessageFields), server/src/Data/MessageRepository.cs (CreateAsync)

### 2.5 Limits

| Limit | Value | Where set |
|---|---|---|
| Message length | 1000 characters | server/src/Functions/SyncFunction.cs (ValidateMessageFields) |
| Message rate | No limit of its own. Messages ride on `/sync`, which allows 60 requests per user per minute and 50 operations per request | server/src/RateLimiting/RateLimitService.cs (MaxSyncPerMinute), SyncFunction.cs |
| Thread page | 30 messages by default, 1 to 100 per request | server/src/Functions/MessageFunction.cs (HandleThreadAsync) |
| Preview in a device notification | First 120 characters, then an ellipsis | server/src/Functions/MessageStreamFunction.cs (PreviewLength) |
| Retention | No expiry. The messages table has no time-to-live attribute | infra/lib/stacks/database-stack.ts (MessagesTable) |
| Editing or deleting | Not possible. Messages are create-only | SyncFunction.cs, MessageRepository.cs |

The app's text box shows up to 4 lines at a time; it has no character counter of its own, so a message over 1000 characters is refused by the server.

### 2.6 Content rules: phone numbers in chat

Listing text, profile text and the drop-off note are refused if they contain a phone number (see chapters on listings and profiles). Chat is different: once contact is open the parties may see each other's number anyway, so a number in chat is stored and delivered as sent.

What happens instead is a review flag:

- If a stored message on an `order` or `delivery` thread contains a phone number, and the order is not yet `delivered`, `disputed`, `dispute_resolved`, `disbursing` or `settled`, the sender gets a `CHAT_CONTACT_BEFORE_DELIVERY` fraud signal with the order as the entity.
- Weight 0: it moves no risk score and refuses nothing. It is for your review in the fraud queue.
- At most one such signal per order and sender for the life of the signals table, and at most one per sender per UTC hour.
- The signal never contains the message text.
- "Phone number" uses the same detector as listings: an Ethiopian mobile number (9 or 7 followed by 8 digits), with or without a trunk 0, 251 or 00251, written with or without spaces, dots, dashes, brackets or a plus between digit groups.

No other content filter runs on chat (no profanity filter, no link filter).

Sources: server/src/Functions/SyncFunction.AbuseFlags.cs (TryRecordChatContactAsync, DeliveredOrLaterOrderStatuses), server/src/Validation/ContactInText.cs, server/src/Services/FraudDetectionService.cs (ChatContactBeforeDeliverySignal, weight table)

### 2.7 Reading messages

| Endpoint | What it returns | Who can read |
|---|---|---|
| `GET /messages?conversationId=X` | One thread, newest first, with a `nextToken` for older pages | Only messages the caller sent or received. Guessing another pair's id returns an empty page |
| `GET /messages?since=T` | Everything to or from the caller after `T`, oldest first (the phone's pull) | Same filter |
| `GET /messages/{id}` | One message | Only its sender or recipient |

`since` must be empty (full pull), a `yyyy-MM-dd` date, or a UTC time ending in `Z`.

A `GET /messages/{id}` by someone who neither sent nor received the message is refused with `403 MESSAGE_FORBIDDEN` and writes a `ROLE_FORBIDDEN` fraud signal, because no app reads a message by id. A trucker refused only because they are no longer committed gets the same 403 but no signal.

Error codes:

| Code | HTTP | Meaning |
|---|---|---|
| `MESSAGE_VALIDATION` | 400 | Missing or bad parameter (`limit`, `since`, `nextToken`) |
| `UNAUTHORIZED` | 401 | Not signed in |
| `MESSAGE_FORBIDDEN` | 403 | Not a participant |
| `MESSAGE_NOT_FOUND` | 404 | No such message |
| `MESSAGE_SERVER_ERROR` | 500 | Server failure (also when a trucker's read needs the orders table and it cannot be read) |

Refusals of a sent message (inside a `/sync` result):

| Message prefix | Meaning | App behaviour |
|---|---|---|
| `MESSAGE_UNAVAILABLE` | Messaging not configured on this environment | Retried |
| `MESSAGE_VALIDATION` | Bad payload (length, ids, conversation id, order or delivery not found, unknown context) | Retried (3 tries, then shown as "could not be sent"; tried again each time the phone reconnects) |
| `MESSAGE_UNAUTHORIZED` | Sender is not the signed-in user | Rejected |
| `MESSAGE_FORBIDDEN` | Sender or recipient is not a party of the order | Retried (3 tries, then shown as "could not be sent"; tried again each time the phone reconnects) |
| `MESSAGE_CONTACT_LOCKED` | Contact is not open (crop or trip thread, order not yet accepted, or contact closed) | Rejected, the local message is removed |
| `SYNC_VALIDATION: The recipient has deleted their account.` | Recipient deleting or deleted | Rejected |

Sources: server/src/Functions/MessageFunction.cs (class doc, HandleThreadAsync, HandlePullAsync, HandleGetMessageByIdAsync, IsValidSinceCursor), server/src/Helpers/ContactReveal.cs (LockedMessage), mobile/lib/core/sync/sync_executor.dart (_isPermanentRejection)

### 2.8 Read state and how chat stays fresh

- There are no read receipts. The other person never learns whether a message was read.
- Unread counts are kept on the device only (a per-conversation "read up to" time). Mobile keeps it in the phone database; web keeps it in browser local storage. Changing phone resets it.
- While the app is open, the inbox pulls new messages once every 60 seconds. On return to the app it pulls again, unless the last pull was under 10 seconds ago.
- A chat notification that arrives while the app is open triggers an immediate pull and a banner that closes by itself after 6 seconds.
- The very first fill of an empty phone is not announced as new messages.

Sources: mobile/lib/core/database/schemas/conversation_read.dart, mobile/lib/features/messaging/presentation/bloc/inbox_bloc.dart (defaultPollInterval, defaultResumeThrottle), mobile/lib/features/messaging/presentation/widgets/message_arrival_listener.dart (_autoDismissAfter), mobile/lib/features/messaging/data/repositories/web_message_repository.dart, mobile/lib/features/messaging/domain/repositories/base_message_repository.dart (watchInbound)

### 2.9 What the administrator can read

Messages are private. The admin console never lists them in general. The only place you can read them is a dispute:

1. Open the dispute in the admin console (Disputes, then the dispute detail page).
2. Open the Messages tab and press "Show the messages". The console warns that every read is written to the audit log under your account.
3. The server checks you are in the admin group, the escrow exists (`404 ADMIN_003` otherwise) and it has a dispute (`404 ADMIN_019` otherwise), so the messages of an order nobody disputed can never be read.
4. Before answering, the server writes a transaction-audit row `admin_dispute_messages_read` (with the number of messages and threads) and an `ADMIN READ_DISPUTE_MESSAGES` audit log line. If the audit row cannot be written, no message is returned.
5. You get every thread of the order and of its delivery (each pair of parties), up to the newest 100 messages per thread, oldest first. If a thread has more, the console says only the newest 100 are shown.
6. The console does not cache the result; closing the tab drops it. Opening it again is a new, audited read.

If the messages table or the audit table is not configured, the request answers `503 ADMIN_004` and nothing is read.

Sources: server/src/Functions/AdminFunction.DisputeEvidence.cs (HandleDisputeEvidenceAsync, ReadDisputeMessagesAsync, MaxMessagesPerThread, MessagesReadAction), admin/src/hooks/useQuery.ts (useDisputeMessages), admin/src/i18n/en.json (evidence.messagesPrivate, evidence.messagesTruncated)

## 3. Order notifications: how they are made

Every order, delivery, escrow and reputation change is turned into notifications by one background function, `{prefix}-order-notify-stream`. It reads the change feed (DynamoDB stream) of four tables:

| Source table | Events read | Filter applied before the function runs |
|---|---|---|
| `{prefix}-orders` | Updates (`MODIFY`) | Any update |
| `{prefix}-deliveries` | New rows (`INSERT`), the one update that stamps `nearbyNotifiedAt`, and an admin's cancel after pickup (status becomes `cancelled` with `cancelReason: admin_cancelled`, from any other status) | As described |
| `{prefix}-escrows` | Updates (`MODIFY`) | Any update |
| `{prefix}-reputation-events` | New penalty rows with codes `DECLINED_REQUEST`, `RESPONSE_EXPIRED`, `CANCELLED_AFTER_ACCEPT`, `LATE_CANCEL`, `TRIP_CANCELLED_WITH_BOOKINGS`, `NO_SHOW`, `DELIVERY_OVERDUE`, and `TIER_CHANGED` rows; plus updates that carry an admin decision (`decidedVersion` set, no open appeal) | As described |

For each change it compares the row before and after and applies the rules in section 4. Rules that hold for every change:

- The person whose own action caused the change is not told. One exception: the buyer who confirms delivery is told, because that opens their 48 hour window to report a problem.
- One notification per person per change. If one write moves several things, each person gets only the first matching rule.
- Parameters are plain values: names, crop, quantity, amounts, ISO deadlines and server reason codes. Never a phone number. Names are cleaned of digit runs before they are stored. Free text typed by a user never becomes a reason. The one exception is an admin's note on an appeal decision, which is cleaned of phone-like digit runs (9 or more digits) and control characters.
- Farmers and truckers see their own amount (crop cost or transport cost), never the buyer's total. The buyer sees the order total.

Each notification becomes:

1. An inbox row, always. The write is conditional on its key `{createdAt}#{type}#{entityId}`, so a retried change never writes a second row.
2. A device notification, unless the type is inbox-only (`dispute_received`, `under_review`).

Sources: server/src/Services/NotificationRules.cs (class doc, Derive, EventSet, Names, PayeeLegs, DecisionNote), server/src/Functions/OrderNotifyStreamFunction.cs (ProcessBatchAsync, WriteInboxAsync), infra/lib/stacks/api-stack.ts (OrderNotifyStreamFunction, reputationNotified, appealDecided, nearbyStamped, adminCancelled)

## 4. The complete list of notification events

Columns:

- Trigger: the change that produces it.
- To: who receives it.
- Channel: Inbox (the bell), Device (Android tray), or Inbox only.
- Act: "Yes" means the type asks the recipient to do something; its device notification lives until the deadline (see 6.1).
- Inbox text key: the key in `mobile/lib/shared/l10n/app_*.arb` (title key shown; the body key has the same stem ending in `Body`).

All types listed have device text in English, Amharic and Afaan Oromoo (server `PushText`) and inbox text in all three languages (app ARB files). The reason-specific wordings (judged pickups and drop-offs) and the appeal decision wordings in Amharic and Afaan Oromoo are marked in code as machine drafted and awaiting native review.

### 4.1 Order commitments and payment

| Type | Trigger | To | Channel | Act | Inbox text key |
|---|---|---|---|---|---|
| `payment_confirmed` | Order becomes `funded` | Buyer | Inbox + Device | No | `notifPaymentConfirmedTitle` |
| `order_request` | Order becomes `funded` | Farmer, with the farmer's answer deadline | Inbox + Device | Yes | `notifOrderRequestTitle` |
| `farmer_accepted` | Order stays `funded` and the farmer's response becomes `accepted` (trip order) | Buyer | Inbox + Device | No | `notifFarmerAcceptedTitle` |
| `transport_request` | Same write, when the trucker's response becomes `pending` | Trucker, with the trucker's deadline | Inbox + Device | Yes | `notifTransportRequestTitle` |
| `order_confirmed` | Order becomes `accepted` | Buyer; farmer unless the farmer's accept completed it; trucker if committed and not the one whose accept completed it. Carries the pickup date | Inbox + Device | No | `notifOrderConfirmedTitle` |
| `order_rejected` | Order becomes `rejected` | Buyer (reason is the decline code when it is a known one) | Inbox + Device | No | `notifOrderRejectedTitle` |
| `transport_failed` | Order becomes `awaiting_transport` | Buyer, with the buyer's choice deadline and the failure reason | Inbox + Device | Yes | `notifTransportFailedTitle` |
| `transport_failed_keep_crops` | Order becomes `awaiting_transport` and the farmer had accepted | Farmer | Inbox + Device | No | `notifTransportFailedKeepCropsTitle` |
| `request_on_hold` | Order becomes `awaiting_transport` while the farmer had not answered | Farmer | Inbox + Device | No | `notifRequestOnHoldTitle` |
| `request_expired` | Order becomes `awaiting_transport` with the trucker's response `expired` (to the trucker); or a paid order is cancelled with reason `farmer_response_expired` (to the farmer) | Trucker or farmer | Inbox + Device | No | `notifRequestExpiredTitle` |
| `order_cancelled` | A paid order becomes `cancelled` | Every party who did not cancel it: buyer unless the buyer cancelled; farmer unless the farmer cancelled (or let it expire, see above); trucker only if asked or committed and not the canceller | Inbox + Device | No | `notifOrderCancelledTitle` |
| `order_expired_unpaid` | An unpaid order (`created` or `pending_payment`) is cancelled by the unpaid-order job (`unpaid_expired`) | Buyer | Inbox + Device | No | `notifOrderExpiredUnpaidTitle` |
| `order_commission_changed` | An admin changed the commission rate on an unpaid order | Buyer only (new rate, new and old total) | Inbox + Device | No | `notifCommissionChangedTitle` |
| `payment_failed` | Order becomes `payment_failed` | Buyer | Inbox + Device | Yes | `notifPaymentFailedTitle` |
| `request_reminder` | The order job stamps a reminder for a party whose answer is still due (`farmerReminderAt`, `truckerReminderAt`, `buyerChoiceReminderAt`) | The party the reminder is for | Inbox + Device | Yes | `notifRequestReminderTitle` |

A cancel of an unpaid order by anything other than the unpaid-order job tells nobody. A cancel of an unpaid order never tells the farmer or the trucker.

### 4.2 Pickup and check-ins

| Type | Trigger | To | Channel | Act | Inbox text key |
|---|---|---|---|---|---|
| `pickup_overdue` | The pickup judgement stamps `pickupOverdueNotifiedAt` with any outcome except "scanned" | Buyer (reason = the outcome) | Inbox + Device | Yes | `notifPickupOverdueTitle` |
| `pickup_missed` | Same stamp | Farmer and trucker | Inbox + Device | No | `notifPickupMissedTitle` |
| `pickup_reminder` | The order job stamps the pickup reminder before the pickup deadline | The collector (trucker, or buyer on self-pickup) if they have not checked in as arrived; the farmer if they have not marked the crops ready | Inbox + Device | Yes | `notifPickupReminderTitle` |
| `trucker_arrived` | The trucker's "I have arrived" check-in is stored and is not late | Farmer | Inbox + Device | No | `notifTruckerArrivedTitle` |
| `buyer_arrived` | Same, on a self-pickup order, by the buyer | Farmer | Inbox + Device | No | `notifBuyerArrivedTitle` |
| `crops_ready` | The farmer's "Crops are ready" check-in is stored and is not late | The collector | Inbox + Device | No | `notifCropsReadyTitle` |
| `picked_up` | Order becomes `pickup_confirmed` | Buyer | Inbox + Device | No | `notifPickedUpTitle` |
| `handoff_recorded` | Order becomes `pickup_confirmed` | Farmer | Inbox + Device | No | `notifHandoffRecordedTitle` |
| `pickup_reopened` | An admin re-opened a judged pickup back to pending with a new deadline (`reopen-pickup` or `reopen-no-show`, exit `pending`; the `pickupReopen` stamp) | The collector (trucker, or buyer on self-pickup) and the farmer, with the new pickup deadline. Once per re-open | Inbox + Device | Yes | `notifPickupReopenedTitle` |
| `pickup_reopened_info` | The same re-open, on a trip order | Buyer, without a deadline (nothing to do). Once per re-open | Inbox + Device | No | `notifPickupReopenedInfoTitle` |

A re-open with exit `handoff_confirmed` has no notification of its own: the move to `pickup_confirmed` tells the buyer `picked_up` and the farmer `handoff_recorded`. A no-show re-open back to pending sends `pickup_reopened` and `pickup_reopened_info`, not `order_confirmed`.

A pickup reminder stamped only after the deadline (the job was down) tells nobody. A late check-in is kept as evidence and tells nobody.

When the pickup outcome is one an admin decides (both checked in and nothing scanned, or an arrival that could not be measured), all three get the "Pickup under review" wording (`notifPickupReviewTitle`). A trucker judged absent gets "Pickup check-in missed" (`notifPickupCheckInMissedTitle`).

### 4.3 Transport and delivery

| Type | Trigger | To | Channel | Act | Inbox text key |
|---|---|---|---|---|---|
| `delivery_scheduled` | A trucker delivery row is created | Buyer and farmer (with pickup date) | Inbox + Device | No | `notifDeliveryScheduledTitle` |
| `buyer_collecting` | A self-pickup delivery row is created | Farmer | Inbox + Device | No | `notifBuyerCollectingTitle` |
| `in_transit` | Order becomes `in_transit` | Buyer | Inbox + Device | No | `notifInTransitTitle` |
| `truck_nearby` | A check-in put the truck within 5 km of the drop-off (`nearbyNotifiedAt` stamped once) | Buyer (distance in km, minutes to the arrival window when known) | Inbox + Device | No | `notifTruckNearbyTitle` |
| `delivery_arrived` | The trucker's drop-off check-in is counted | Buyer, with T9 (the time after which the delivery may be confirmed for them) | Inbox + Device | Yes | `notifDeliveryArrivedTitle` |
| `delivery_confirm_reminder` | The order job stamps the drop-off reminder before T9 | Buyer | Inbox + Device | Yes | `notifDeliveryConfirmReminderTitle` |
| `delivered` | Order becomes `delivered` | Buyer, with a deadline 48 hours after the change; reason `auto_confirmed` if the system confirmed it for a silent buyer | Inbox + Device | Yes | `notifDeliveredTitle` (or `notifAutoConfirmedTitle`) |
| `delivered_payout_pending` | Order becomes `delivered` | Farmer (crop cost); trucker (transport cost) if committed | Inbox + Device | No | `notifDeliveredPayoutPendingTitle` |
| `rating_reminder` | The order job stamps `ratingReminderAt` (48 hours after delivery confirmation, while a party is unrated and nothing is disputed) | Buyer | Inbox + Device | No | `notifRateReminderTitle` |
| `delivery_cancelled` | An admin cancelled the delivery after pickup ("Cancel delivery", `cancelReason: admin_cancelled`). Not sent when the cancelled delivery was still `pending` (a delivery whose order is missing, after `settle_as_is`) | Buyer, farmer and trucker of the delivery (no trucker on a self-pickup). Once per delivery | Inbox + Device | No | `notifDeliveryCancelledTitle` |

### 4.4 Money and disputes

| Type | Trigger | To | Channel | Act | Inbox text key |
|---|---|---|---|---|---|
| `order_settled` | Order becomes `settled` | Buyer only | Inbox + Device | No | `notifOrderSettledTitle` |
| `refund_sent` | Escrow becomes `refunded` | Buyer | Inbox + Device | No | `notifRefundSentTitle` |
| `payout_sent` | Escrow becomes `released` (not from `completed`): to the farmer. Escrow becomes `completed` with a trucker payout above 0: to the trucker | Farmer or trucker, own amount | Inbox + Device | No | `notifPayoutSentTitle` |
| `payout_blocked` | The release sweep stamps a payout block (`release:payout:` prefix) for the farmer, or the trucker's leg is held with a block reason | Farmer or trucker, with a hint (Fayda check, phone check, profile, other) | Inbox + Device | Yes | `notifPayoutBlockedTitle` |
| `payout_processing` | The manual payout queue opens on a release | Each payee whose leg is still pending | Inbox + Device | No | `notifPayoutProcessingTitle` |
| `dispute_opened` | Escrow becomes `disputed` (to the parties who did not open it, with the opener's role); or the order job's own drop-off dispute (T8 overdue, T9 silent buyer, out-of-range arrival) to all three, with that reason; or, with reason `queued`, the drop-off judgement that could neither freeze nor confirm the money (to all three: the delivery is under review) | Buyer, farmer, trucker | Inbox + Device | No | `notifDisputeOpenedTitle` (or `notifDeliveryReviewTitle`) |
| `dispute_received` | Escrow becomes `disputed` | The party who opened it | Inbox only | No | `notifDisputeReceivedTitle` |
| `dispute_resolved` | Escrow becomes `dispute_resolved` | Buyer, farmer, trucker (with the resolution) | Inbox + Device | No | `notifDisputeResolvedTitle` |
| `under_review` | Escrow becomes `held` (fraud hold) | Buyer, farmer, trucker | Inbox only | No | `notifUnderReviewTitle` |

Payees hear about money from the escrow, never from the order's `disbursing` or `settled` move, so a payout is announced once. A trade block or a payment gateway failure is not the payee's to fix and tells nobody. On escrow events the trucker is included only once the escrow carries a delivery id.

### 4.5 Reputation

| Type | Trigger | To | Channel | Act | Inbox text key |
|---|---|---|---|---|---|
| `penalty_recorded` | A penalty row with points above 0 (after any banked credit absorbed it) | The penalised farmer or trucker only | Inbox + Device | No | `notifPenaltyRecordedTitle` |
| `tier_changed` | A `TIER_CHANGED` row (to `warning` it is the private warning; to `restricted` it carries the end date) | The party only | Inbox + Device | No | `notifTierChangedTitle` |
| `appeal_decided` | An admin excused or upheld one of the party's events (the decision's own write) | The party only (decision and your note; the note is not in the device text) | Inbox + Device | No | `notifAppealExcusedTitle`, `notifAppealUpheldTitle` or `notifAppealDecidedTitle` |

A tap on a reputation notification opens My reputation, not an order. Buyers never receive reputation notifications about others.

### 4.6 Unknown types

A type the app does not know renders the generic "Order update" text (`notifGenericTitle`), in all three languages, on the device and in the inbox.

Sources: server/src/Services/NotificationEvent.cs (NotificationTypes, ActionRequired, NotificationParams), server/src/Services/NotificationRules.cs (OrderStatusChanged, FarmerAccepted, OrderCancelled, CommissionChanged, OrderMarkers, PickupCheckIns, IsPendingReopen, PickupReopened, DropoffCheckIn, DeriveDelivery, DeriveDeliveryMarkers, EscrowStatusChanged, EscrowMarkers, DeriveReputation, DeriveAppealDecided), server/src/Helpers/PushText.cs (En, EnByReason, EnByDecision, Generic, FallbackLanguage), mobile/lib/features/notifications/presentation/notification_text.dart (notificationTypes, notificationText), mobile/lib/shared/l10n/app_en.arb

## 5. The notification inbox (the bell)

### 5.1 The server side: GET /notifications

| Parameter | Rule |
|---|---|
| `limit` | 1 to 50, default 20. A number outside the range is clamped; a non-number is `400` |
| `nextToken` | Continues the previous page. Signed by the server; a token that is not for this user's inbox is `400` |
| `since` | The `cursor` of an earlier answer. Only rows written after it come back, reaching back 2 minutes before it to allow for clock differences. Up to 64 characters, must be an ISO time |

Every answer carries `cursor`, the server time the read started, for the next `since`. Rows come newest first. A user can only ever read their own inbox (the table is keyed by the signed-in user id).

| Item | Value |
|---|---|
| Retention | 90 days after the event (`expiresAt`, DynamoDB time-to-live) |
| Read state on the server | None. Nothing creates or changes a row through the API |
| Admin access | No admin endpoint reads another user's inbox |

Error codes: `400 NOTIFICATION_VALIDATION`, `401 NOTIFICATION_UNAUTHORIZED`, `500 NOTIFICATION_SERVER_ERROR`.

Sources: server/src/Functions/NotificationFunction.cs (DefaultLimit, MaxSinceLength, SinceOverlap, IsOwnPageKey), server/src/Functions/OrderNotifyStreamFunction.cs (InboxRetention), infra/lib/stacks/database-stack.ts (NotificationsTable, WrittenAtIndex)

### 5.2 The app side

| Behaviour | Mobile (Android) | Web |
|---|---|---|
| Where entries are kept | Phone database, so the bell works offline | Memory, for the browser session only |
| How many kept | The newest 200 per user; older ones are dropped after a pull | Whatever the session pulled |
| First pull (empty bell, new sign-in) | Newest page only (50) | Newest page only (50) |
| Later pulls | Everything since the stored cursor, up to 5 pages of 50 | Same |
| How often | At most once every 30 seconds, unless a device notification forces a pull | Same rule |
| Read state | Per entry on the phone; opening the bell marks all as read | A "read through" time in browser local storage |
| Language | Rendered from the type and parameters in the app's current language, so switching language re-renders old entries | Same |

A phone offline for many days fetches at most 250 new entries on its next pull (5 pages of 50); older ones are left out of the bell but remain on the server for 90 days.

Sources: mobile/lib/features/notifications/data/notification_repository.dart (maxKept, pull), mobile/lib/features/notifications/data/notification_api.dart (pageLimit, maxPages), mobile/lib/features/notifications/domain/base_notification_repository.dart (minPullInterval), mobile/lib/features/notifications/data/web_notification_repository.dart

## 6. Device notifications

### 6.1 Order event notifications

- Language: the recipient's `preferredLanguage` from the users table (en, am or om). Missing or unknown falls back to Amharic. If the language lookup fails for a batch, every notification in it goes out in Amharic; none is lost.
- Length: title up to 65 characters, body up to 139, names up to 30 (cut with an ellipsis).
- Times in the text are Ethiopia time (UTC+3); Amharic and Afaan Oromoo show the Ethiopian clock.
- Time to live (how long FCM keeps trying if the phone is off):

| Type | Time to live |
|---|---|
| Types that ask the recipient to act (`order_request`, `transport_request`, `transport_failed`, `payment_failed`, `delivered`, `pickup_overdue`, `payout_blocked`, `request_reminder`, `pickup_reminder`, `delivery_arrived`, `delivery_confirm_reminder`, `pickup_reopened`) | Until the deadline, at least 60 seconds, at most 28 days |
| `truck_nearby` | 1 hour |
| Everything else | 24 hours |

- At most 10 devices per user receive one notification.
- Notifications about one order share a tag (`order-{orderId}`), so a newer one replaces the older one in the tray.
- A tap opens the order (or My reputation for reputation types).
- Each notification names the user it was sent to. On a shared phone the app ignores one meant for the account signed in before: it fetches nothing and a tap opens nothing. A notification from a server version before this field is handled as before.
- If the function is within 5 seconds of its time limit, it stops sending device notifications for the rest of that batch. Inbox rows are still written.

Sources: server/src/Functions/OrderNotifyStreamFunction.cs (DefaultPushTtlSeconds, TruckNearbyPushTtlSeconds, MinPushTtlSeconds, MaxPushTtlSeconds, MaxEndpointsPerUser, PushTimeReserve, PushTtlSeconds, BuildFcmMessage, LookupLanguagesAsync), server/src/Helpers/PushText.cs (MaxTitleLength, MaxBodyLength, MaxNameLength, EthiopiaOffset), mobile/lib/core/notifications/push_notification_service.dart (isOrderPushFor)

### 6.2 New chat message notifications

Sent by `{prefix}-message-stream` for every new message, to every registered device of the recipient.

- Title: the sender's display name (the English words "New message" if there is none).
- Body: the message text, cut at 120 characters.
- Not translated: the text is the user's own words; the fallback title is English only.
- No time-to-live attribute is set, so FCM's default applies.
- No cap on the number of devices.
- A tap opens the conversation, after the app checks the signed-in user is a party.

Sources: server/src/Functions/MessageStreamFunction.cs (ProcessNewMessageAsync, PreviewLength, BuildFcmMessage), mobile/lib/core/notifications/push_notification_service.dart (conversationToOpen)

### 6.3 Buyer match alerts

Sent by `{prefix}-crop-match-stream` when a farmer creates a new listing with status `available`.

1. The function reads every active buyer intent for that crop type and for crops that are accepted substitutes.
2. Each intent is scored with the same scorer as `GET /match`. An intent must be a candidate and score at least 0.5.
3. A buyer is alerted once per new listing, even with several matching intents.
4. Title `New {cropType} listing`; body `A new {cropType} listing in {woreda} matches your request.` (or without the woreda). English only, with the crop code as stored.
5. With the flag `REPUTATION_PUBLIC_TAGS_ENABLED` on, the score uses the farmer's reliability copy on the listing; off (all environments today), a neutral value.

The alert carries no `type`, so a tap opens the app but no specific screen. No inbox row is written for match alerts.

Sources: server/src/Functions/CropMatchStreamFunction.cs (AlertThreshold, ProcessNewCropAsync, NotifyBuyerAsync, BuildFcmMessage), infra/lib/config/environments.ts (reputationPublicTags), mobile/lib/core/notifications/push_notification_service.dart (listenForTaps)

### 6.4 Device registration

1. After sign-in, the Android app starts Firebase, asks for the notification permission (Android 13 and later), reads its FCM token and sends `POST /device-tokens` with `{token, platform: "android"}`. It sends it again whenever FCM rotates the token.
2. The server creates (or finds) an SNS endpoint for the token under the platform application `{prefix}-fcm` and stores `userId` and endpoint ARN in `{prefix}-device-tokens`.
3. Shared phone: one phone has one token, so one endpoint. If the endpoint still belongs to another user (their logout never reached the server), the server first deletes that user's row, then rebinds the endpoint to the new user. If that delete fails, the endpoint is disabled and the call fails, so the previous user's notifications never reach the new user.
4. On logout the app sends `DELETE /device-tokens {token}`. The server removes only the caller's own row and deletes the SNS endpoint. An unknown token is answered 204 too.
5. When the account is deleted, the app drops its FCM token.

Rules and limits:

| Rule | Value |
|---|---|
| Platforms accepted | `android` only (iOS is not supported) |
| Devices per user | No cap at registration; order notifications go to at most 10 |
| Deleting or deleted account | Registration refused (`410 ACCOUNT_004`); suspended accounts are refused too |
| Invalid token | When SNS answers "endpoint disabled" or "not found" on a send, the row is deleted (self-healing). Other send errors are logged and the other devices still get theirs |
| If Firebase is not configured on the build | The app silently skips device notifications; the bell and chat polling still work |

Error codes: `400 DEVICE_TOKEN_VALIDATION` (missing token, bad body, platform not `android`), `401 DEVICE_TOKEN_UNAUTHORIZED`, `410 ACCOUNT_004`, `500 DEVICE_TOKEN_SERVER_ERROR`.

Sources: server/src/Functions/DeviceTokenFunction.cs (AllowedPlatforms, HandleRegisterAsync, HandleUnregisterAsync, BindEndpointAsync, ClaimEndpointAsync), mobile/lib/core/notifications/push_notification_service.dart (init, _register, deleteToken), server/src/Functions/OrderNotifyStreamFunction.cs (PruneEndpointAsync)

### 6.5 Platform setup and per-environment state

- The SNS platform application cannot be created by the infrastructure code. It is created by hand per environment with the FCM v1 service-account credential and must be named exactly `{prefix}-fcm` (for dev, `wereda-connect-dev-fcm`). The code builds its ARN from that name. The runbook is `.ai/push-notifications-setup.md`.
- The Android build needs `mobile/android/app/google-services.json` (present in the repository).
- The runbook describes dev as wired for match, chat and order notifications. Whether the platform application exists in staging and prod cannot be read from the code.
- There is no quiet-hours setting and no per-user cap on how many notifications one user receives, beyond the one-per-party-per-change rule.

Sources: infra/lib/stacks/api-stack.ts (fcmPlatformAppArn, fcmEndpointArnPattern), .ai/push-notifications-setup.md

## 7. Settings a user can change

| Setting | Effect on notifications |
|---|---|
| App language (Settings, Language) | Changes the inbox text at once. Synced to the server as `preferredLanguage` (a `user` sync operation), which sets the language of future order device notifications |
| Android notification permission | If denied, no tray notifications; the bell still fills |
| Log out | Unregisters the device |

There is no in-app switch to turn individual notification types on or off, and no way to opt out of SMS codes.

Sources: mobile/lib/screens/settings_screen.dart, server/src/Functions/SyncFunction.cs (ProcessUserAsync), mobile/lib/core/notifications/push_notification_service.dart

## 8. SMS

All SMS go through Amazon SNS as "Transactional" messages. No sender ID is set in code. A failed send returns "not sent", is logged, and never fails the request.

| Flow | When | Text (English version) | Languages |
|---|---|---|---|
| Sign-up code | Registration | `WeredaConnect code: {code}. Valid for 5 minutes. Do not share it.` | am, om, en by the user's preferred language |
| Resend code | `POST /auth/resend-otp`, for a phone still awaiting verification | Same | Same |
| New-device warning | Login from a device not seen before, only when `NEW_DEVICE_SMS_ENABLED=true` | `WeredaConnect: new sign-in on {device}. If this was not you, change your password.` | am, om, en |
| Password reset code | `POST /auth/forgot-password` | Sent by Cognito's own SMS, not by this code | Cognito's text |

Limits on codes:

| Limit | Value |
|---|---|
| Code length and life | 6 digits, 5 minutes |
| Resend cooldown | 60 seconds |
| Wrong attempts per code | 3 (`AUTH_012`) |
| Codes sent per phone per day | 10 (`429 AUTH_006`) |

Per environment:

| Setting | dev | staging | prod |
|---|---|---|---|
| `SMS_ENABLED` | `false` (no SMS sent; SNS account sandboxed) | not set, so SMS is on | not set, so SMS is on |
| `DEV_OTP_BYPASS` | `true`: code `123456` is accepted | not set | not set (the production guard forbids it) |
| `NEW_DEVICE_SMS_ENABLED` | not set anywhere in infra, so off | off | off |
| User pool MFA | Off | Off | Optional (SMS or authenticator app) |
| Admin pool MFA | Optional | Optional | Required |

SMS cost and a monthly spend limit are not set in code.

Sources: server/src/Services/SnsSmsSender.cs, server/src/Services/ISmsSender.cs, server/src/Functions/VerifyOtpFunction.cs (OtpSms), server/src/Functions/RegisterFunction.cs, server/src/Functions/LoginFunction.cs, server/src/Helpers/DeviceIdentity.cs (NewDeviceSms), server/src/Services/OtpService.cs, server/src/RateLimiting/RateLimitService.cs, infra/lib/stacks/api-stack.ts (devAuthEnv, UserPool, AdminUserPool)

## 9. Background functions and monitoring

| Function | Reads | Batch and retries | Concurrency | Failure handling |
|---|---|---|---|---|
| `{prefix}-order-notify-stream` | Orders, deliveries, escrows, reputation-events streams | 10 records, 3 retries, batch split on error, records older than 1 day dropped | 5 | A record whose rules or inbox write fail is retried; after retries its location (not the data) goes to `{prefix}-notify-dlq` (kept 14 days). A failed device send never fails a record |
| `{prefix}-message-stream` | Messages stream, new rows only | 10, 3 retries, partial batch | 5 | Failed records retried; no dead-letter queue |
| `{prefix}-crop-match-stream` | Crops stream, new rows only | 10, 3 retries, partial batch | 5 | Failed records retried (a duplicate alert is possible); no dead-letter queue |

Every inbox write logs a line `NOTIFY_EMITTED type=... entity=... entityId=... recipient=... push=... new=...` in the order-notify-stream log group. `new=false` means a retry found the row already written.

Alarms (only where monitoring is enabled; dev has no alarms by default):

| Alarm | Fires when |
|---|---|
| `{prefix}-notify-dlq-messages` | 1 or more messages in the notify dead-letter queue. Stays on until the queue is purged |
| `{prefix}-notify-stream-iterator-age` | The function is more than 15 minutes behind its streams |
| `{prefix}-notify-stream-errors` | Any invocation error (timeout, crash, missing setting) |

Sources: infra/lib/stacks/api-stack.ts (notifyDlq, notifySourceProps, matchStreamFn, messageStreamFn), infra/lib/stacks/monitoring-stack.ts (NotifyDlqMessages, NotifyStreamIteratorAge, NotifyStreamErrors), infra/lib/config/environments.ts (monitoringEnabled), server/src/Functions/OrderNotifyStreamFunction.cs (WriteInboxAsync)

## 10. Admin FAQ and troubleshooting

**A user says they cannot send a message to the farmer.**
Check the order status and the farmer's response. Chat opens only once the money is held and the farmer accepted (section 2.2). Before that the app shows a note that contact opens after payment and acceptance, and any queued message is refused with `MESSAGE_CONTACT_LOCKED`. After a cancel, reject or decided dispute contact closes again.

**A trucker says the chat disappeared.**
The trucker can only read an order's threads while committed to the transport. After declining, an expired request, or dropping out (order in `awaiting_transport`), the threads vanish from their view by design.

**A user never gets device notifications.**
Check, in order: the user is on Android (web never gets them); they allowed notifications; they are signed in on that phone (logout unregisters); their device token row exists in `{prefix}-device-tokens`; the order-notify-stream log shows `NOTIFY_EMITTED ... push=true` for them. If the row is missing after a send, SNS reported the endpoint dead and it was pruned; the next app start registers again. The bell (inbox) should still show the events.

**A user got a notification in the wrong language.**
Order notifications use the server copy of `preferredLanguage`. If the user changed language while offline, the change reaches the server with their next sync. Missing language defaults to Amharic. Chat and match alerts are not translated.

**A user says the bell is missing old events.**
The phone keeps the newest 200 and fetches at most 250 new ones after a long time offline. The server keeps 90 days. Older events are gone.

**Notifications stopped for everyone.**
Look at the `notify-stream-iterator-age` and `notify-dlq-messages` alarms and the order-notify-stream log group. Records stuck more than a day are dropped to the dead-letter queue; the inbox rows for them were never written. Fix the cause, then purge the queue to clear the alarm.

**Can I read a user's messages to check a complaint?**
Only inside a dispute on that order, and every read is audited under your account (section 2.9). There is no other way in the console.

**A user typed their phone number in the chat. Is that blocked?**
No. It is delivered. If the order is not yet delivered, a weight 0 `CHAT_CONTACT_BEFORE_DELIVERY` signal appears for review.

**A buyer did not get a match alert for a new listing.**
Alerts go only to buyers with an active intent for that crop (or a substitute) whose score reaches 0.5, only for new listings created as `available`, and only to Android phones with a registered device. Edits to an existing listing never alert.

**No SMS code arrives on dev.**
Expected: dev sends no SMS. Use the code `123456`.
