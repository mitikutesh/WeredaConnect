# Offline use, notifications and chat

This chapter is for everyone. It explains how the app works when you have no network, how it tells you about your orders, and how you talk to the other people on an order.

## Working without network

Network is weak in many places. On an Android phone, WeredaConnect saves your work on the phone first and shows it at once. Then it sends the work to WeredaConnect when the phone has network. You do not have to wait for a signal to keep working.

The app tells you this with short notes, for example **Saved on your phone first, sent when you have network.**

### What works without network

| Role | You can do this without network |
|---|---|
| Farmer | Create, edit and delete crop listings. Accept or reject orders. Show your QR code. |
| Trucker | Post and cancel trips. Create deliveries. Scan the farmer's QR code. Show your drop-off QR code. Take handover photos. Check in on the road. |
| Buyer | Save buying intents. Place and cancel orders. Scan a QR code to confirm a delivery. Report a problem on a delivery. Give ratings. Report a listing. |
| Everyone | Write messages. Edit your profile. Change the language. Read everything that is already on the phone: listings, trips, orders, deliveries, messages and notifications. |

You can also sign in without network on a phone where you signed in with internet in the last 48 hours. See [Getting started and your account](./01-getting-started.md).

### What needs internet

- Creating an account, the SMS code and Fayda verification
- Resetting a forgotten password
- The **Confirm it's you** check
- Paying with Telebirr. Your order is saved on the phone, but the payment itself needs a connection: **Payment needs a connection. Your order is saved on this phone.**
- Deleting your account
- Seeing anything new from other people: new listings, new orders, new messages, the newest place of a truck

A phone that has never been online with your account shows nothing from others. The phone can only show what it received before.

### What waits, and when it is sent

Everything you do without network waits on the phone in a line, oldest first. The app sends it by itself:

- a few seconds after you save something, if there is network
- when the network comes back
- every 15 minutes while the app is open
- when you open the app again

You do not need to do anything. Work that waits is kept when you close the app or restart the phone.

Some things wait for something else first:

- A new crop listing is sent only after its photos have uploaded. With a weak connection it stays **Not sent yet** until the photos get through. Buyers never see a listing without its photos.
- A pickup scan waits until the farmer's phone has sent its QR code. A delivery confirmation waits until the trucker's phone has sent its drop-off code. The app keeps trying by itself.
- A handover photo waits until its scan has been sent.

What you did is not final until it is sent. For example, an order you accepted without network is accepted for the buyer only when your phone has sent it. If the order changed in the meantime, see "When two changes clash" below.

### How to see what is still waiting

On Home, a small label near the top tells you the state:

| Label | Meaning |
|---|---|
| **All sent** | Nothing is waiting |
| A number and **waiting to be sent** | This many changes are saved on the phone and not sent yet |
| **Not sent** | Some changes could not be sent |
| **No network** | The phone has no connection. Your work is saved on the phone. |

To see the details:

1. Tap the label on Home, or tap the bell at the top of a tab.
2. The sheet lists what is waiting and what could not be sent.
3. Tap **Send now** to try at once. While it works you see **Sending...**.
4. When everything has gone you see **Everything is sent**.

If some changes still wait after a try, the app says so, for example **2 changes are still waiting. They will be sent again by themselves.**

Items that are saved only on your phone also carry a mark where you see them, such as **Not sent yet** on a crop listing or a trip.

### When something could not be sent

There are two different cases.

**It could not be sent yet.** The network failed or WeredaConnect was busy. The change stays on the phone and the app tries again by itself. You lose nothing.

One case needs you. A listing, trip or order is not sent while your profile has no name: **Not sent yet: your profile has no name.** Add your name in **Profile**, **Edit profile**, and the change goes by itself. A delivery also needs a name for everyone on the order. If one is missing the app says **The delivery is not created yet: someone on this order has no name on their profile.** Once the name is added, open the bell and tap **Retry**.

**It was refused.** WeredaConnect received the change and did not accept it. The app then puts the item back the way it was and tells you why. A new listing or trip whose details were refused stays on your phone marked **Not accepted**, and buyers do not see it: delete the listing or cancel the trip, which takes it off your phone at once, and post it again. Common reasons:

- A phone number in a listing, a trip, your profile or a drop-off landmark. Remove the number and save again.
- A second listing for the same crop, quantity and place, or more than 5 new listings in one hour.
- An order that is no longer open, for example the buyer already cancelled it.
- A rating of an order that is in dispute or not marked delivered. The app removes the rating.
- Your app is too old for orders: **Please update the app to continue.** Update the app.
- **Your account is under review, so this action is paused. Contact support.**

Sometimes the app needs you before it can send: it asks for your password in **Confirm it's you**. The change waits and is sent right after you confirm.

### When two changes clash

Sometimes a record changes in two places before your phone has sent its part. For example, you edit the quantity of a listing without network, and in the same hour a paid order takes some of that listing.

The rule is simple: the version that WeredaConnect already has wins. Your phone takes that version, and your own change to that record is dropped. The app never mixes the two.

This keeps everyone looking at the same order, listing and money, which matters when a payment is held.

The app tells you when this happens:

1. A banner appears: **Your Crop Listing was updated on another device** (or Trip, Order, Delivery), or a count when there are several.
2. Tap **View Changes**.
3. The sheet **Data Updated** explains: **Another device or the server updated this record. Your local copy has been updated to match.** It shows the values that now apply.
4. Tap **OK, Got It**.

Then look at the record. If your change is still needed, make it again.

### Before you sign out

Signing out deletes work that is still waiting on the phone. The app warns you and offers **Send now** first. See "Signing out" in [Getting started and your account](./01-getting-started.md).

### Using WeredaConnect in a web browser

In a web browser nothing is saved for later. Every action needs internet at that moment. If the connection fails, you see the error and try again. The browser also does not show phone notifications. The bell and the chat work.

### Mobile data

The app is built to use little data. In **Settings**, **Data Usage** shows how much data your account has used with WeredaConnect on this phone.

Photos are made smaller on the phone before they are sent. A trucker who shares the truck's location uses about 170 KB a day for it.

## Notifications

WeredaConnect tells you when something happens on your orders. There are two places:

- **The bell** inside the app. It keeps a list of what happened.
- **Phone notifications** on Android. They appear on your phone even when the app is closed.

### The bell

The bell is at the top right of the tabs. An orange dot on the bell means something is new, or something is still waiting to be sent.

1. Tap the bell. The sheet **Notifications** opens.
2. Read the list. The newest is on top, with how long ago it happened.
3. Tap an entry to open its order.

Good to know:

- Opening the bell marks the entries as seen.
- **Clear all** hides the entries from the list.
- The bell keeps the newest 200 entries on your phone, so you can read them without network.
- The entries are shown in the language of the app. If you change the language, old entries change too.
- New entries arrive when the phone has network.
- With nothing yet, it says **No notifications yet**.

### Phone notifications

To get notifications when the app is closed:

1. Use the Android app and sign in.
2. When Android asks if WeredaConnect may send notifications, tap Allow.
3. If you refused before, open your phone's Settings, find the WeredaConnect app, and allow notifications there.

Good to know:

- Phone notifications come in the language you chose in the app. They contain no phone numbers.
- Tapping one opens the order or the chat.
- A newer notification about the same order replaces the older one on your phone.
- If your phone was off or without network, a notification that asks you to act is kept until its deadline. Others are kept for up to 24 hours. Everything is still in the bell.
- When you sign out, notifications for your account stop on that phone.
- There is no switch inside the app to turn single kinds of notifications on or off.

### Which events notify whom

You are not notified about your own action. Each notification goes to the people who need to know.

Orders and payment:

| Notification | Who gets it | When |
|---|---|---|
| **Payment received** | Buyer | The payment is confirmed and held |
| **New order** | Farmer | A buyer paid for an order on your listing. Please accept or decline. |
| **Order confirmed** | Buyer, and the trucker of the order | The farmer accepted |
| **Order declined** | Buyer | The farmer rejected. The money comes back. |
| **Order cancelled** | The others on a paid order | A paid order was cancelled |
| **Order closed** | Buyer | An order was not paid within 24 hours and was cancelled |
| **Payment failed** | Buyer | The payment did not go through. Pay again. |
| **Order total changed** | Buyer | The team changed the commission of an unpaid order |

Pickup and delivery:

| Notification | Who gets it | When |
|---|---|---|
| **Transport arranged** | Buyer and farmer | The trucker set up the delivery |
| **Buyer is coming** | Farmer | The buyer will collect the crops |
| **Crops picked up** | Buyer | The pickup was scanned at the farm |
| **Handoff recorded** | Farmer | The same pickup scan |
| **On the way** | Buyer | The crops are on the road |
| **Truck nearby** | Buyer | The truck is within about 5 km. Sent once. |
| **Delivery cancelled** | Buyer, farmer and trucker | The team cancelled a delivery after pickup. Its money was already settled. |
| **Order delivered** | Buyer | Delivery confirmed. You have 48 hours to report a problem. |
| **Delivered, payment coming** | Farmer and trucker | Delivery confirmed. You are paid after the 48 hour check. |
| **Rate your order** | Buyer | About 48 hours after delivery, if you have not rated yet |

Money and problems:

| Notification | Who gets it | When |
|---|---|---|
| **Payment sent** | Farmer or trucker | Your money was sent |
| **Payment being processed** | Farmer or trucker | The team is sending your payment by hand |
| **Payment on hold** | Farmer or trucker | Something on your account must be fixed first |
| **Refund sent** | Buyer | Your money was returned |
| **Order complete** | Buyer | Everyone has been paid |
| **Problem reported** | The others on the order | Someone reported a problem. The money is frozen. |
| **Report received** | The person who reported | Shown in the bell only |
| **Decision made** | Buyer, farmer and trucker | The team decided on a reported problem |

Other alerts:

- **New message**: a chat message arrived. See the next section.
- Buyers with a saved buying intent get a phone notification when a new listing matches it. This alert is in English and does not appear in the bell.

## Chat and contact

### Who can talk to whom

Chat always belongs to one order. You can only write to the other people on that same order: its buyer, its farmer and, when a truck carries it, its trucker.

- There is no chat before an order exists.
- A farmer cannot write to another farmer. A trucker cannot write to another trucker.
- When the buyer collects the crops, only the buyer and the farmer talk.

### When contact opens and closes

Contact means two things together: the chat, and seeing each other's phone number.

| Stage of the order | Contact |
|---|---|
| Not paid yet | Closed |
| Paid, the farmer has not answered | Closed |
| The farmer accepted, and every step after that | Open |
| Cancelled or rejected | Closed |
| A reported problem was decided | Closed |

While contact is closed, the app shows a note such as **Contact opens once the farmer accepts the order.** or **Contact opens after payment is held in escrow.** A closed conversation shows **Contact is closed for this conversation.**

Why it works this way: phone numbers and chat open only when the money is safely held and the farmer has agreed. This keeps the trade inside WeredaConnect, where the buyer's payment and the farmer's and trucker's pay are protected. It is also why phone numbers are refused in listings, trips, profiles and drop-off landmarks.

After contact closes you can still read the old messages of your orders. You cannot send new ones.

### How to send a message

1. Open the order.
2. Tap **Message** beside the person you want to write to.
3. Type under **Type a message…**.
4. Tap **Send**.

You can also open the account button and tap **Messages**. This lists all your conversations, each with a label for its order or delivery. Tap one to open it. With nothing yet, it says **No messages yet**.

Rules:

- A message can have at most 1,000 characters.
- A message cannot be changed or deleted after it is sent.
- The other person cannot see if you have read a message.
- Messages are text only.
- You can write without network. The message is sent when the phone has network.

### When a message arrives

- On Android you get a phone notification with the name of the sender and the start of the message. Tap it to open the conversation.
- If the app is open, a short banner **New message** appears.
- The account button shows an orange dot while you have unread messages.
- The app also looks for new messages by itself about once a minute while it is open.

### Calling and copying a phone number

When contact is open:

1. Open the order.
2. Tap **Call** beside the person. The sheet shows the phone number.
3. Tap **Call** to phone, **Copy** to copy the number, or **Send a message** to open the chat.

After **Copy** you see **Copied to clipboard**. If the app says **Phone number not available**, contact is not open for that person, or the number has not reached your phone yet.

### Keeping your chats safe

- Talk about the order in the chat. If a problem is reported later, the WeredaConnect team may read the messages of that order to decide fairly. Each time they do, it is recorded.
- Never send a password, an SMS code, or a handover code in a message. A handover code is shown only to the person standing in front of you.
- Do not agree to pay or deliver outside the app. Money that does not go through WeredaConnect is not protected.
