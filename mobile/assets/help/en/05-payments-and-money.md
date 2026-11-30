# Payments and money

This chapter is for everyone: buyers who pay, and farmers and truckers who are paid. It explains how the money moves, how much each person gets, and how long each step takes.

## How the money moves, in short

1. The buyer places an order and pays the whole amount once, with Telebirr.
2. WeredaConnect holds the money safely. Nobody can take it out: not the buyer, not the farmer, not the trucker.
3. The farmer accepts, the crops are picked up and delivered.
4. The buyer confirms the delivery by scanning a QR code.
5. The buyer has 48 hours to report a problem.
6. If no problem is reported, the money is released: the farmer gets the price of the crops and the trucker gets the transport fee.

On some screens you see the word "escrow". It means exactly this: money that is held safely by WeredaConnect until the delivery is confirmed.

Why the money is held: the farmer can hand over the crops knowing the buyer has really paid, and the buyer knows the money does not leave until the crops have arrived. Neither side has to trust a stranger with cash.

## Who gets what

Every order has three parts. The buyer sees all three before ordering, under **Price Breakdown**.

| Part | How it is worked out | Who gets it |
|---|---|---|
| **Crop Cost** | Quantity in kg times the farmer's price per kg | The farmer, in full |
| **Transport Cost** | Quantity in quintals (100 kg) times the trucker's price per quintal. Zero when the buyer collects the crops. | The trucker, in full |
| **Platform Commission** | 5% of the crop cost | WeredaConnect |

The **Total** is the three parts added together. This is what the buyer pays.

### The commission

- The commission is 5% of the crop cost.
- The buyer pays it, on top of the crops and the transport.
- Nothing is taken out of the farmer's money or the trucker's money. The farmer receives the full crop cost. The trucker receives the full transport cost.
- There is no commission on transport.
- There is no smallest or largest commission amount. It is always the rate times the crop cost.
- Every amount is rounded to two decimals of a birr (the santim).

Where you see it:

- The buyer sees **Platform Commission · 5%** in the price box on the crop listing, on the **Place Order** screen and on the order page.
- The farmer's order page shows **You receive** with the crop cost. The trucker's order page shows **Your transport pay** with the transport cost. These pages do not show the commission.
- The **Payment Status** page of a payment shows the full split to everyone on the order: **Platform Commission**, **Farmer Receives** and **Trucker Receives**.

For one order, the WeredaConnect team can agree a different commission with the buyer, between 0% and 20%, but only before the order is paid. The buyer then gets the notification **Order total changed** with the new rate and the new total. Nothing has been paid at that point. Check the new total on the order before you pay.

### A worked example

A buyer orders 200 kg of wheat at 40 ETB per kg. A trucker carries it for 150 ETB per quintal.

| Step | Calculation | Amount |
|---|---|---|
| Crop cost | 200 kg x 40 ETB | 8,000.00 ETB |
| Transport cost | 2 quintals x 150 ETB | 300.00 ETB |
| Platform commission | 5% of 8,000.00 ETB | 400.00 ETB |
| Total the buyer pays | 8,000.00 + 300.00 + 400.00 | 8,700.00 ETB |

After the delivery is confirmed and the check window has passed:

- The farmer receives 8,000.00 ETB.
- The trucker receives 300.00 ETB.
- WeredaConnect keeps 400.00 ETB.

If the buyer collects the same crops at the farm, there is no transport cost. The buyer pays 8,000.00 + 400.00 = 8,400.00 ETB and the farmer still receives 8,000.00 ETB.

## How to pay with Telebirr

Only the buyer pays. Paying needs a network.

1. Place the order. The app opens the payment screen. To pay an order later, open it under **Orders** and tap **Pay Now**.
2. Check the amount. Under it the app says the money is held until you confirm delivery.
3. Tap **Pay with Telebirr**.
4. If the app asks **Confirm it's you**, type your password or confirm with Fayda (see "The identity check before paying" below). The app then sends the payment again by itself.
5. The Telebirr payment opens in the Telebirr app or in your browser. The app shows **Opening Telebirr…** and then **Waiting for your Telebirr payment to be confirmed…**
6. Approve the payment in Telebirr.
7. Come back to WeredaConnect. When Telebirr confirms, the app says **Payment confirmed. Funds are held safely.** You also get the notification **Payment received**.

If the Telebirr page did not open or you closed it, tap **Open Telebirr payment**. This opens the same payment again. It never creates a second one.

If you paid but the app still waits, tap **Check payment status**. Do not pay a second time. A payment that Telebirr confirms late is still applied to your order when it arrives.

Tap **Pay Later** to leave without paying. The order is saved.

Pay from the Telebirr account of the phone number you registered with. A payment from another account is noted for review by the team.

### Limits on a payment

| Limit | Value |
|---|---|
| Smallest payment | 100 ETB |
| Largest payment | 500,000 ETB |
| New Telebirr payments you can start | 5 in one clock hour |

If the order total is outside 100 to 500,000 ETB, the **Pay with Telebirr** button is off and the app explains why. Place a smaller or larger order instead.

Bank transfer is not available. Telebirr is the only way to pay.

## Time limits for paying

| Situation | Time limit | What happens after |
|---|---|---|
| Order placed, payment not started | 24 hours | The order is cancelled. You get **Order closed**. Nothing was paid. |
| One Telebirr payment page | Open for 2 hours | The page closes. Tap **Start a new Telebirr payment**. |
| Starting new payment pages for the same order | Up to 20 hours after you first tapped pay | The app says the time to pay has run out. |
| Payment sent, not confirmed by Telebirr | 24 hours | The order becomes **Payment Failed**. You can pay again or cancel. |

The time is counted by WeredaConnect, not by the clock on your phone.

## If a payment fails

The app shows **Payment did not go through** and **No money was taken from your Telebirr account, and your order is still saved.**

1. Tap **Try payment again**, or open the order and tap **Pay again**.
2. If the Telebirr page had closed, tap **Start a new Telebirr payment**.

Other messages you may see:

- **No internet connection** and **Payment needs a connection. Your order is saved on this phone.** Connect and tap **Retry**.
- Telebirr could not start the payment: try again. If you already paid, the payment will be confirmed by itself.
- A Telebirr payment for this order is already being set up: wait and try again later. It can take up to 2 hours.
- **Verification needed**: an identity check is missing. The message says whose. If it is yours, verify with Fayda and the payment is sent right after. If it is the farmer's, you can pay once the farmer has verified.

### If you paid twice, or paid an order that was cancelled

This can happen when Telebirr confirms very late. The money is not lost. The WeredaConnect team sees every payment that could not be applied to an order and refunds it by hand through Telebirr. Contact WeredaConnect support if you are waiting for such a refund.

## The identity check before paying

To protect your money, the app sometimes asks you to prove it is you before a payment is sent. You see **Confirm it's you**.

| Order total | What the app asks |
|---|---|
| Up to 10,000 ETB | Your password, if you last typed it more than 5 minutes ago |
| Above 10,000 ETB | A Fayda login, made in the last 5 minutes |

For an order above 10,000 ETB two more things must be true:

- The buyer's Fayda ID is verified.
- The farmer's Fayda ID is verified.

For every order, the buyer's phone number and the farmer's phone number must be verified.

If the farmer is not verified, the buyer cannot fix it. The app says the buyer can pay once the farmer verifies.

After you confirm, the app says **Confirmed. Retrying your payment.** and sends the payment. You need a network to confirm.

The app can ask for the stronger check on smaller payments too, when an account is being looked at more closely. How to verify with Fayda is in [Getting started and your account](./01-getting-started.md).

## When the farmer and the trucker are paid

The buyer's scan of the QR code at delivery starts the clock. Nothing is paid at that moment.

1. The buyer confirms the delivery.
2. The farmer and the trucker get the notification **Delivered, payment coming**: the payment is sent after the buyer's 48 hour check.
3. For 48 hours the buyer can report a problem.
4. If no problem is reported, the payment is released. The app checks once every hour for payments that are ready.

### The waiting time

| Your account | Wait after the delivery is confirmed |
|---|---|
| At least 30 days old, with at least 3 completed payments, and no open question about the account | 48 hours |
| Newer than 30 days, or fewer than 3 completed payments, or being looked at by the team | 72 hours |

When an order has a farmer and a trucker, the order waits for the longer of the two times.

The farmer and the trucker see **Payout expected on** with the date on their order page and in **My Payments**. The buyer does not see this date.

### How the money reaches you

Today the WeredaConnect team sends each payout by hand through Telebirr, to the phone number of your account. This is slower than an automatic transfer. After the waiting time above, you get the notification **Payment being processed**: the team is sending your payment by hand, and it can take a few days. When it is sent you get **Payment sent**.

While the team is paying, the order status is **Disbursing**. When the farmer and the trucker are both paid, it becomes **Settled**.

### What you need to be paid

- Your phone number is verified.
- Your profile is complete.
- For a single payout above 10,000 ETB, your Fayda ID is verified.

If one of these is missing, you get the notification **Payment on hold**. It says what to do: verify your Fayda ID, verify your phone number, or complete your profile. Your money keeps waiting for you. Once you have fixed it, the payment is tried again within the hour.

If the trucker's payment is on hold, the farmer is still paid.

## Refunds

A refund always goes to the buyer, and it is always the full amount: the crops, the transport and the platform commission.

### When the buyer is refunded

| What happened | Refund |
|---|---|
| The buyer cancels a paid order before the farmer accepts | Full |
| The farmer rejects the order | Full |
| The crops were not collected by the **Collect by** time and the buyer cancels | Full |
| Nobody acted on a paid order for 7 days and the farmer never accepted | Full, automatic |
| Another buyer took the last of the listing just before your payment was confirmed | Full, automatic |
| The team decides a reported problem for the buyer | Full |

An order that was cancelled before it was paid has nothing to refund.

Once the crops are picked up, an order cannot be cancelled. The only way to get money back after that is to report a problem within 48 hours of the delivery. See [Trust, ratings and safety](./06-trust-and-safety.md).

### How long a refund takes

Today the WeredaConnect team sends each refund by hand through Telebirr, to the phone number of the buyer's account. It can take a few days.

- While you wait, the payment shows **Refund Pending**: "Order cancelled. Funds are being returned to the buyer".
- When the team has sent it, the payment shows **Refunded** and you get the notification **Refund sent**.

If a refund is **Refund Pending** for many days, contact WeredaConnect support.

## How long money can be held

- A paid order that the farmer never accepts is cancelled and refunded after 7 days.
- An accepted order keeps its money held while the crops are prepared, picked up and delivered. If an order is still not finished 21 days after the payment, the WeredaConnect team looks at it.

## The Payments screen

1. Tap the round account button at the top right, then **Payments**. You can also open it from **Profile**, under **Money**, **Escrow History**.
2. The screen is called **My Payments**. A card at the top adds up your money that is **Held in escrow** and your **Funds Released**.
3. Each row is one payment. A buyer sees the full amount paid. A farmer sees their own crop money. A trucker sees their own transport money.
4. Use the filters **All**, **Funds Held Safely**, **Funds Released**, **Payment Complete**, **Under Dispute** and **Refunded**.
5. Tap a row to open **Payment Status**.

The list shows your 20 latest payments. You only ever see payments of your own orders.

**Payment Status** shows:

- The **Total Amount** and the status.
- The **Price Breakdown**: **Platform Commission**, **Farmer Receives**, **Trucker Receives**.
- The delivery, the date the payment was created, and the **Telebirr Ref** (the Telebirr reference number).
- A **Timeline** of what happened to the money.
- **Raise Dispute**, while the 48 hour check window is open.

Pull the page down to refresh it. If the app says **Status may be outdated. Pull to refresh.**, the page was last updated more than an hour ago.

There is no receipt to print or share. If you need proof of a payment, write down the **Telebirr Ref** and the order number.

### What each payment status means

| Words in the app | Meaning |
|---|---|
| **Payment Pending** | Waiting for Telebirr to confirm the payment. |
| **Funds Held Safely** | The money is held until delivery. |
| **Refund Pending** | The order was cancelled. The money is being returned to the buyer. |
| **Funds Released** | The money was released to the farmer. A trucker's part may still be on its way. |
| **Payment Complete** | Everyone was paid. Nothing more will happen. |
| **Under Dispute** | A problem was reported. The team is reviewing it and nobody is paid until it decides. |
| **Refunded** | The money was returned to the buyer. |
| **Cancelled** | The payment was cancelled. |
| **Status Unknown** | Your app is too old to show this status. Update the app. |

### Money words on the order page

| Words in the app | Meaning |
|---|---|
| **Not paid** | The buyer has not paid yet. |
| **Payment Submitted** | The buyer sent the payment. It is not confirmed yet. |
| **Funded** | The payment is confirmed and held safely. |
| **Disbursing** | The farmer, and the trucker if there is one, are being paid. |
| **Settled** | Everyone has been paid. |
| **Payment Failed** | The payment could not be confirmed. The buyer can pay again. |

## Notifications about money

| Notification | Who gets it | Meaning |
|---|---|---|
| **Payment received** | Buyer | Your payment is held safely. |
| **Payment failed** | Buyer | The payment did not go through. Try again. |
| **Order total changed** | Buyer | The commission on an unpaid order was changed. |
| **Delivered, payment coming** | Farmer, trucker | The 48 hour check has started. |
| **Payment being processed** | Farmer, trucker | The team is sending your payment by hand. |
| **Payment sent** | Farmer, trucker | Your payment was sent. |
| **Payment on hold** | Farmer, trucker | Something is missing on your account. The message says what. |
| **Refund sent** | Buyer | Your refund was sent. |
| **Order complete** | Buyer | Everyone is paid. |

## Keeping your money safe

- Pay only inside the app, with **Pay with Telebirr**. Do not send money to a farmer or trucker directly. Money sent outside the app is not held and cannot be refunded by WeredaConnect.
- Do not scan the QR code at delivery before you have checked the crops. Your scan is what releases the money.
- Never share your password, your SMS codes or your Telebirr PIN. The WeredaConnect team never asks for them.
- If someone asks you to cancel an order and pay them outside the app, refuse and report it.

Short answers about money are in [Questions and answers](./08-faq.md).
