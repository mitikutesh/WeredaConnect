# Coming later

Features that are built but not switched on in production yet. This file is not shown in the app.

## COMMITMENTS_ENABLED (chapters 01, 02, 03, 07)

Written for the farmer guide, the trucker guide, the account chapter and the notifications chapter. Not on in production.

Farmer:

- A paid order shows an answer deadline: **It is your turn: accept or reject by** a time. The farmer has up to 24 hours from the payment, and never later than 12 hours before the truck leaves. A reminder (**Your answer is needed**) comes 6 hours before the deadline.
- A farmer who does not answer in time loses the order. It is cancelled, the buyer is refunded, and the farmer gets **Request closed**.
- For an order with a truck, the farmer's accept does not finish the order. The trucker is asked next (**When you accept, the trucker is asked next and the buyer's payment stays in escrow.**). The order page shows **Who has agreed**.
- While the farmer and the trucker decide, the buyer cannot cancel a paid order.
- If the transport falls through (the trucker declines, does not answer, drops out, or the trip is full or cancelled), the order shows **Transport fell through**. The farmer is told **Keep the crops: the buyer is deciding**. The buyer has 48 hours to cancel for a full refund. The farmer may also cancel then with **Cancel without penalty**.
- A farmer can cancel an order they already accepted, before pickup, with **Cancel Order**. The app warns **Cancelling after you accepted counts against you, and the buyer gets a full refund. You will be asked to sign in again.** and asks for the password.
- Contact with the trucker opens only when the trucker has accepted.

Trucker:

- The trucker answers each transport request: **Accept transport** or **Decline** (with a reason: the date, not enough room, the price, the route, the crops are not ready, another reason), on the order or directly on the card under **Booked orders**. The trucker has up to 24 hours after the farmer's accept, and never later than 12 hours before departure. The notification is **Transport request**, with a reminder 6 hours before the deadline.
- A committed trucker can drop out before pickup with **I can't make this delivery**. The app warns that it counts against the trucker and asks for the password.
- Paid orders reserve room on the trip. The trip page shows booked and free kilograms, and the trip becomes **Matched** by itself when it is full.
- Once a trip has booked orders, its date, price and route are locked (**Booked trips keep their date, price and route.**), and its capacity cannot go below what is booked.
- Buyers can order with a trip only until 24 hours before it leaves (the create page already shows **Buyers can book until 24 h before you leave.**), and cannot pay within 12 hours of departure.
- **Start Trip** and **Mark Delivered** on the trip page. A trip can be started when it is full, or open with booked orders. The trip is also marked delivered by itself when all its deliveries are done.
- Cancelling a trip hands its paid orders back to their buyers (**Cancelling hands booked orders back to their buyers, who can cancel for a full refund.**). A trip cannot be cancelled once crops from it are on the road.
- A trip that left with no bookings is closed by itself after its departure day. In the Android app **My Trips** then shows it as **Cancelled**. In a browser it leaves the list.

Account:

- The **Confirm it's you** password check also applies to a farmer cancelling an accepted order and a trucker dropping out.

Notifications that only exist with this switch: **Farmer accepted**, **Transport request**, **Transport fell through**, **Request on hold**, **Request closed**, **Your answer is needed**.

## PICKUP_CLASSIFICATION_ENABLED (chapters 02, 03, 07)

- **Arrival check-ins** on the order: the farmer taps **Crops are ready**, the trucker (or a buyer who collects) taps **I have arrived** at the farm. Check-ins open 24 hours before the pickup day and must be within 5 km of the farm.
- If the QR code is not scanned by the pickup deadline, the check-ins decide what happens: a trucker who did not come sends the order back to the buyer to decide, a farmer whose crops were not ready or a buyer who did not come to collect has the order cancelled with a full refund, and when both were there without a scan the team looks into it.
- Notifications: **Check in for the pickup**, **The trucker has arrived**, **The buyer has arrived**, **The crops are ready**, **Pickup is late**, **Pickup missed**, **Pickup under review**, **Pickup check-in missed**, and **Pickup open again** when the team opens a judged pickup again with a new deadline (the trucker or the buyer who collects and the farmer get it with the new deadline, and their check-in buttons show again until then; the buyer of a truck order gets it too, with nothing to do).
- Home shows **Check in when you reach the farm** and **Check in when the crops are ready** under **Action needed**.

## DROPOFF_CLASSIFICATION_ENABLED (chapters 03, 07)

- **Drop-off check-in** for the trucker: take an **Arrival Photo** of the goods at the drop-off, then tap **Arrived at drop-off**. It must be sent within 72 hours of the pickup, or the delivery goes to the team as overdue.
- After the trucker's check-in the buyer has 48 hours to confirm or report a problem. After that the delivery may be confirmed for the buyer, or goes to the team.
- Notifications: **The truck has arrived**, **Confirm your delivery**, **Delivery confirmed for you**, **Delivery under review**.

## REPUTATION_PENALTIES_ENABLED (chapters 01, 02, 03, 07)

- The Profile row **My reputation** (**Rating, penalty points and appeals**) for farmers and truckers.
- Penalty points for rejecting or not answering paid orders, cancelling after accepting, cancelling a booked trip, not coming to a pickup and late deliveries. The warnings on the farmer's cancel and the trucker's drop-out refer to these points.
- A restricted farmer or trucker cannot create new listings or trips for a time.
- Notifications: **Penalty points added**, **Your reputation changed**, **Penalty points removed**, **The penalty points stay**, **Your record was reviewed**.
- Account deletion also removes reputation appeal photos.

## FRAUD_HOLD_ENABLED (chapters 02, 07)

- A payment can show **Under Review** (**Payment paused while the platform reviews it. The money stays safe.**) with the bell entry **Payment under review**. While it shows, the farmer cannot accept that order and only **Reject** is offered. A cancel of an accepted order while the payment is under review is refused with **This order can't be cancelled now because our team is checking its payment. Wait until the check is done or contact support.** (chapter 04). In production the payment is not marked this way today. The message **Your account is under review, so this action is paused. Contact support.** does not depend on this switch and is described in the chapters.

## COMMITMENTS_ENABLED (chapters 04, 05, 06, 08: the buyer's side)

Goes into: 04 "After you pay", "Cancel an order", "How to place an order"; 08 orders section.

- After you pay, the order page shows **Who has agreed**, with **Accepted**, **Waiting for an answer** or **Asked once the farmer accepts** beside each name. The farmer is asked first. If the order has a truck, the trucker is asked after the farmer accepts.
- While they decide, the order page says **Your money is held safely. The farmer is asked first, then the trucker. A paid order can't be cancelled while they decide.** The buyer cannot cancel a paid order during this time. (Today, in production, the buyer can cancel until the farmer accepts.)
- If the farmer does not answer in time (up to 24 hours), the order is cancelled and the buyer is refunded in full, automatically. (Today this happens only after 7 days.)
- If the transport falls through, the order status becomes **Transport fell through**. The money stays held. The buyer has 48 hours to cancel for a full refund, with a reminder 6 hours before the end. Without a decision the order is cancelled and refunded automatically. The cancel dialog says **The money held for this order comes back to you in full.**
- There is no way yet to choose another truck or switch to collecting yourself after the transport fell through.
- Contact with the trucker opens only when the trucker accepts (**Contact opens when the trucker accepts**).
- A trip cannot be ordered on when it leaves within 24 hours, and an order cannot be paid when its trip leaves within 12 hours.
- A trip's room is reserved for your order when you pay. If the trip filled up before your payment was confirmed, the order goes straight to **Transport fell through**.
- When the crops are not collected by the **Collect by** time, the buyer gets the notification **Pickup is late**. (Today the buyer can already cancel after that time, but no notification is sent.)

## PICKUP_CLASSIFICATION_ENABLED (chapters 04, 06)

Goes into: 04 "Delivery by truck" and "Collect the crops yourself"; 06 "Rules that protect the handover".

- A buyer who collects at the farm taps **I have arrived** there. The check-in needs a location within 5 km of the farm.
- With this on, the buyer no longer cancels an accepted order after the **Collect by** time: the check-ins decide who did not come. A buyer who did not come to collect has the order cancelled with a full refund.

## DROPOFF_CLASSIFICATION_ENABLED (chapters 04, 05, 06)

Goes into: 04 "Confirm that you received the crops"; 05 "When the farmer and the trucker are paid"; 06 "Reporting a problem with an order".

- If the buyer neither confirms nor reports a problem within 48 hours after the trucker's check-in at the drop-off, the delivery is confirmed for the buyer and the 48 hour check window starts. A reminder comes 6 hours before.
- A delivery with no drop-off check-in 72 hours after pickup is opened as a dispute by the app itself, the money is frozen, and the team decides it like any other dispute.

## REPUTATION_PENALTIES_ENABLED, REPUTATION_TIMEOUT_PENALTIES_ENABLED (chapter 06, 08)

Goes into: 06, a new section "Penalty points and your reputation"; 08 ratings section.

- Points disappear after 90 days. A completed order of 500 ETB or more can remove one point (at most 2 in 30 days, and one for each buyer in 90 days). Not answering in time carries a point only with the timeout switch on. Buyers never get points.
- 3 points: a private warning (**Please take care**). 6 points: buyers see a **Low reputation** label on the farmer's listings or the trucker's trips and are asked to confirm before they order, and the rating shown to buyers is lowered by 0.1 for each point, at most 1.0, never below 1.0. 10 points: **New orders paused** for 14 days; current orders continue.
- A farmer or trucker can appeal each penalty once within 7 days, with a text of up to 500 characters and one optional photo. The decision shows in **My reputation** and as a notification.
- A buyer cannot order from a farmer or trucker whose new orders are paused, and does not see their listings.
- A farmer or trucker with a low reputation waits 72 hours for a payout.
- Buyers never see points, history, appeals or pause dates.

## REPUTATION_PUBLIC_TAGS_ENABLED (chapters 04, 06)

Goes into: 04 "Open a crop listing" and "Browse trips"; 06 "Where ratings are shown".

- On listings and trips buyers see, beside the rating: the share of orders completed in the last 90 days ("(number)% of orders completed"), the date of that information, and the **Low reputation** label with **Recently cancelled or missed several paid orders.**
- On a trip's page a buyer sees the trucker's rating with the number of ratings and, for a trucker with a low reputation, the **Low reputation** label with **Recently cancelled or missed several paid orders.**
- The rating shown to buyers is then the rating after the deduction for penalty points.

## CONDUCT_REWARDS_ENABLED (chapter 06)

- A "verified handoffs" figure on a farmer's or trucker's reputation, and saved credits: an order completed fully by the rules saves a credit that cancels a later 1 point penalty.

## ESCROW_LEDGER_ENABLED (chapters 05, 06)

Goes into: 05 "Refunds"; 06 "The possible decisions".

- A third dispute decision: the team splits the money, for example part of the crop cost to the farmer, the transport to the trucker and the rest back to the buyer. The notification then says to open the order for the details.
- In a split where the farmer is paid something, WeredaConnect keeps the commission. When the farmer gets nothing, the commission goes back to the buyer.
- A second payment for the same order is refunded automatically.
- A farmer whose identity check is missing no longer delays the trucker's payment.

## BUYER_CANCEL_FEE_RATE (chapters 02, 03, 04, 05, 08; needs COMMITMENTS_ENABLED and ESCROW_LEDGER_ENABLED)

Goes into: 02 and 03 "If an order is cancelled"; 04 "Cancel an order"; 05 "When you get a refund"; 08 orders section. Replaces, for the buyer, the COMMITMENTS_ENABLED rule that a paid order cannot be cancelled while the farmer and the trucker decide. It applies to orders placed after the switch. The terms of service must state the fee first.

Buyer:

- A buyer can cancel a paid order for free until the farmer accepts.
- After the farmer accepts, a cancel costs a part of the payment (1% today). The farmer gets 1% of the crop price, the trucker gets 1% of the transport price if the trucker accepted, and WeredaConnect gets 1% of its commission. The rest goes back to the buyer. Example: for 100 ETB (85 for the crops, 10 for the truck, 5 commission) the buyer loses 1 ETB: 0.85 to the farmer, 0.10 to the trucker and 0.05 to WeredaConnect. 99 ETB comes back.
- The app says this before the payment, and the cancel window shows the exact amounts: **If you cancel now you lose (amount). You paid (amount) and you get back (amount).** The button says **Cancel and lose (amount)**.
- If the farmer or the trucker did not do their part, the buyer should not cancel. **Contact support first.** Once the buyer has cancelled, the fee is not given back in the app.
- An order with a truck can be cancelled until 24 hours before the trip leaves. After that: **The trip leaves soon, so you can no longer cancel this order.** If the crops are not collected by the **Collect by** time, the buyer can cancel for free, because the transport failed.
- An order the buyer collects can be cancelled until the pickup is started. Not collecting in time does not make the cancel free.
- When the farmer or the trucker rejects, cancels, does not answer or does not come, the buyer gets everything back.

Farmer and trucker:

- When the buyer cancels after you accepted, you are paid your part of the fee. The order shows **You are paid (amount) from the buyer's cancel fee.** A buyer's cancel does not lower your rating.
- Before you answer, the order tells you how often this buyer cancelled: **This buyer cancelled or did not collect (number) paid orders in the last 90 days.**

## FRAUD_HOLD_ENABLED (chapters 05, 06)

Goes into: 05 "What each payment status means"; 06 "Payouts and refunds on an account under review".

- While a payment is **Under Review** it cannot be disputed and the buyer cannot cancel the order. The team releases it or refunds it.

## Automatic Telebirr payouts and refunds (chapters 05, 06; not a switch: the live Telebirr connection has no payout function yet)

Goes into: 05 "How the money reaches you" and "How long a refund takes"; 06 "The possible decisions".

- Payouts and refunds are sent automatically, usually within the hour after they are due, without waiting for a team member. **Payment being processed** is then seen only in rare cases where Telebirr did not confirm a transfer.
