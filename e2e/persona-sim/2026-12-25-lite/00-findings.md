# Lite app simulation 2026-12-25: findings (WC-281)

The Lite web app used as a farmer, a trucker and a buyer with Playwright. Branch `lite/e2e-app-sim`, cut from `lite/mobile-lite-mode`. Nothing under `mobile/`, `server/`, `infra/`, `admin/` or `website/` was changed: bugs are recorded here, not fixed.

## How it was run

- Two local web builds of the same code: Lite (`--dart-define=LITE=true`, served on localhost:8080) and full (no define, localhost:8081, journey 14 only).
- The Lite server is not deployed, so every API call was answered by one in-memory fake, `e2e/helpers/lite-fake-api.ts`, written from `specs/contracts/lite-mode.md` 1.1.0 and the server's Lite code. One fake per test, shared by all the users' browser windows in that test.
- No request left localhost. Each test fails if one tries (none did).
- Users: Abebe (farmer, +251900100001), Tadesse (trucker, +251900100002), Meron (buyer, +251900100003), plus Chaltu (a second farmer) and Girma (a second trucker) as outsiders.
- Phone-sized window (390 wide, 1400 tall so the bottom bar covers nothing). Text was read through the Flutter semantics tree.
- Web only. The Android app was not run.
- Rerun: see `e2e/lite/README.md`. Short form: `cd e2e && npm ci && npm run build:lite && npm run test:lite`.

## Summary

- 20 tests. 15 pass, 5 fail. Each failure is an app bug below, not a broken test.
- Critical: none. Role visibility held everywhere it was tried: the farmer saw only own crops and never a trip, the trucker saw only own trips and never a crop, the buyer saw all crops and all trips. Checked on screen and on every API call the app made.
- No phone number reached a screen or a list response before the reveal or the accept.
- Medium: 2 (BUG-L03, BUG-L02).
- Low: 4 (BUG-L01, BUG-L04, BUG-L05 wording in three languages, BUG-L06).
- The full build still has its Fayda registration step and its payments entry.

## Result per journey

- Journey 1, registration without Fayda (farmer, trucker, buyer as a company): PASS. No Fayda step, no licence scan, no Fayda note on the SMS code screen. The register call carries no Fayda or licence field. Typing the 6 digit code needed a second click on the field (BUG-L01).
- Journey 2, farmer: PASS. Home has no money, wallet, escrow, delivery or QR tile. Listing created with 2 photos. My Crops shows only own crops. `/trips`, `/find-crops`, `/payments`, `/deliveries` all lead back home. Every crop read carried the farmer's own id, no trip read at all.
- Journey 3, trucker: PASS. Trip created, My Trips shows only own trips, no crop read at all, no bookings section. Wording problems on these screens are counted under journey 12.
- Journey 4, buyer contact: PASS. All crops and all trips shown. Call: disclaimer once, number shown, `tel:+251900100001` offered. Second Call used the saved number (one reveal request in total). Trucker number revealed from a trip. Rate limit, blocked and not found each showed their own clear text.
- Journey 5, buyer sends a request: PASS. No commission row, no escrow note, no trip picker, disclaimer shown. Lands on the request, status waiting, Message there, Call goes through the reveal, no Pay button, no money card.
- Journey 6, farmer answers: PASS. Request shown on home, in the inbox and in the Requests tab. Accept, Reject and Message offered, no Call before the accept. After the accept Call shows the buyer's number, and the buyer sees the farmer's number from the request with no reveal request.
- Journey 7, chat: PASS. Request thread and trip thread work both ways. Messages with phone numbers arrive as typed. An open thread did not show the other side's reply within 20 s (it polls every 60 s), so the test reopened the thread.
- Journey 8, completion and rating: PASS. Farmer marks completed, both see Completed, each rates the other.
- Journey 9, other endings: FAIL (BUG-L03). Decline, cancel while waiting and cancel after the accept all work, and closed requests offer no Call and no number. The failing step: a message sent from a thread that was still open when the request closed.
- Journey 10, block and report: FAIL (BUG-L03, second half). Block with confirm, blocked message text, blocked Call text, ORDER_BLOCKED text, unblock and report all work. The failing check: after the refused message the earlier messages vanish from the thread.
- Journey 11, intent matching: PASS. One match, estimate without commission, request sent from the match with no trip.
- Journey 12, wording sweep in English, Amharic and Afan Oromo: FAIL (BUG-L05). 52 screens read per language. Delivery wording on 4 screens in English and Amharic, 2 caught in Afan Oromo. No escrow, Telebirr, Fayda, wallet, payout, refund, commission, "verified" or QR wording anywhere.
- Journey 13, offline: PASS. The reveal says a connection is needed the first time. Send request shows a "No internet connection" bar and keeps the form. No crash, and the request goes through once back online. The bar cannot be read through the semantics tree (BUG-L04), so that one check is on the pixels and the screenshot.
- Journey 14, full build sanity: PASS. Registration shows "Step 2 of 4, Fayda Identity Verification" with no way past it. Buyer has My Payments, Wallet, Escrow History and Deliveries.

## Not automated

- Picking a wereda or town from the suggestion list: the list does not open when semantics is on (BUG-L02). Registration takes typed text. The listing form was given a browser location plus a typed wereda. The trip form used "Repeat Last Trip" for its route, so a route other than the trucker's last one was not tried.
- The phone's dialler: the test checks that the app asks the browser to open `tel:` with the right number, not that a call starts.
- "Take photo" (camera). Photos went in through "From gallery".
- A real SMS. The fake accepts the code 123456.
- Push notifications. Only the in-app inbox was read.
- The 7 day and 14 day expiry of requests, and the daily caps on requests and messages (ORDER_RATE_LIMITED, MESSAGE_RATE_LIMITED). The fake implements them, no journey drives them.
- The Android app.

## Bugs

### BUG-L03 (Medium): a refused message shows a raw exception and wipes the thread

- Role: buyer (any sender).
- Steps: buyer opens the thread of a waiting request and sends a message. Farmer declines the request. Buyer, still on the thread, sends another message.
- Expected: a plain reason such as "Contact is closed for this conversation.", with the earlier messages still on screen.
- Actual: the whole thread is replaced by the text `ApiException: MESSAGE_CONTACT_LOCKED: This request is closed.` The earlier messages are gone until the thread is reopened. The message field stays, so the buyer can try again and get the same.
- Second half, seen in journey 10: when the farmer has blocked the buyer the text is the right one ("This person is not taking messages from you. This message was not sent.") but the earlier messages vanish in the same way.
- Screenshots: `j09-3-message-refused-by-server.png`, `j10-4-buyer-message-blocked.png`.
- Request: `POST /sync`, entity `message`, action `create`, `contextType: order`.
- Response: 200, result `status: error`, `message: "MESSAGE_CONTACT_LOCKED: This request is closed."` (the text of `SyncFunction.Lite.cs`).
- Where: `mobile/lib/features/messaging/presentation/screens/conversation_screen.dart` around line 459. The `refused` set has no `AppErrorCode.contactLocked`, so `state.message` (the exception's `toString()`) is drawn. `ConversationError` replaces the message list. `conversation_bloc.dart` line 65 emits it with `e.toString()`.

### BUG-L02 (Medium, accessibility on web): the wereda suggestion list does not open with semantics on

- Role: all three (registration, Create Listing, Create Trip, buying intent).
- Steps: turn semantics on (what a screen reader does), click a wereda or town field, type "Bisho".
- Expected: the suggestion list, as in the same build with semantics off.
- Actual: the text goes in, no list opens, nothing can be picked. On Create Listing with no GPS that leaves "pick your wereda from the list" as the only way forward, and it cannot be done. Create Trip cannot get a route at all except through "Repeat Last Trip".
- Seen under Playwright with semantics enabled. Worth one check with a real screen reader before fixing.
- Screenshots: none kept (the field with typed text and no list). `j02-farmer-2-create-listing.png` shows the workaround.
- Request and response: none, the place search is local.
- Where: `mobile/lib/shared/widgets/place_selector.dart` (the overlay and its focus handling).

### BUG-L01 (Low, accessibility on web): the SMS code field loses focus after the 4th digit

- Role: all three, registration.
- Steps: semantics on, type the 6 digit code.
- Expected: 6 digits go in and the code is sent.
- Actual: after the 4th digit the page focus drops to the body, digits 5 and 6 are lost until the field is clicked again. With semantics off the same typing works.
- Screenshot: `j01-farmer-4-sms-code.png`.
- Request and response: none until the code is complete, then `POST /auth/verify-otp` 200.
- Where: `mobile/lib/features/auth/screens/otp_verification_screen.dart` (hidden text field under an `Opacity` with its own semantics, plus the per digit boxes).

### BUG-L04 (Low): the offline bar on Send request is invisible to a screen reader and covers the button

- Role: buyer.
- Steps: open a crop, Send request, lose the network, tap Send request.
- Expected: the words "No internet connection" in the semantics tree, and a button that can be tapped again.
- Actual: the dark bar is drawn but has no semantics node, so a screen reader says nothing. While it shows (about 4 s) it lies on top of the Send request button, so a tap there does nothing.
- Screenshot: `j13-2-request-offline.png`.
- Request: `POST /sync`, entity `order`, action `create`. Response: none (connection failed).
- Where: the place order screen under `mobile/lib/features/order/presentation/screens/` and the toast or bar widget it uses for `AppErrorCode.network`.

### BUG-L05 (Low): delivery, booking and order wording left in Lite

Forbidden by the release rule (journey 12 fails on these):

- Trucker, My Trips: filter tabs "In Transit · 0" and "Delivered" (am "ደርሷል", om "Ga'e"). No Lite trip can reach either state. `mobile/lib/features/trip_listing/presentation/screens/browse_trips_screen.dart` line 350. Screenshot `j03-trucker-4-my-trips.png`.
- Buyer, market header: "Deliver to Addis Ababa" (am "ማድረሻ Addis Ababa", om "Bakka geejjibaa Addis Ababa"). Key `deliverTo`. Screenshots `j04-buyer-1-market-all-crops.png`, `j12-am-buyer-market.png`, `j12-om-buyer-market.png`.
- Buyer, intent form: "Deliver to" and "We'll prefer transport that can deliver in time" (key `neededByDateHint`). Lite matches no transport. Screenshot `j11-1-intent-form.png`.
- Registration, role card: "Trucker: Offer transport and deliver goods" (key `truckerDescription`). Screenshot `j01-trucker-1-role.png`.
- The Afan Oromo "Bakka geejjibaa" lines were not caught by the automatic check (a clean key shares the same words). They are the same finding.

Not on the forbidden list, but wrong for Lite:

- Create Trip: "Buyers can book until 24 h before you leave." There is no booking in Lite. Screenshot `j03-trucker-3-create-trip.png`.
- Registration, role card: "Farmer: List crops for sale and find truckers." A farmer cannot see trips. "Buyer: Browse and purchase crops from farmers."
- Login tagline for the farmer: "Sell your harvest and follow every order."
- Conversation header: "Order • Teff • 300 kg". Everywhere else it is a request. Screenshot `j07-1-buyer-writes.png`.
- Requests tab, empty: "No orders yet. Your trades will appear here."
- The farmer's button says "Reject", the dialog and the buyer's screen say "decline". "Rate buyer" next to "Rate Farmer".
- Report user sheet: the first reason is "Shares a phone number or other contact", which Lite allows and expects. The line under the title says "The owner will not see who reported it", which is listing wording. Screenshot `j10-8-report-reasons.png`.

### BUG-L06 (Low): Flutter's own labels stay in English in Afan Oromo

- Role: all, language Afan Oromo.
- Actual: "Show menu", "Dismiss menu", "Dismiss", "Scrim" and "500 characters remaining" are read out in English. They come from Flutter's built in strings, which have no Afan Oromo set.
- Evidence: `wording/screens-om.txt`.
- Where: the app's localisation delegates in `mobile/lib/` (no Material localisation for `om`).

## Seen, not counted as bugs

- An open conversation shows the other side's new message only on the 60 s poll (`inbox_bloc.dart`, `defaultPollInterval`). Fine for data use, slow for a chat that is the whole product in Lite.
- The profile calls `GET /reputation/me` in Lite. The fake has no such route and answers 404. The profile shows "Rating -" and no error.
- The Lite profile has no Help entry (the full one has "Help: FAQ, Support").
- Times are shown in Ethiopian local time (UTC+3). Correct, noted because it looks wrong next to UTC logs.
- The buying intent's "Deliver to" field has no label for a screen reader.

## What in the fake is an assumption about the server

- It answers the per operation `/sync` errors with the code and text found in `server/src/Functions/SyncFunction.Lite.cs` and `Helpers/LiteRequests.cs`. BUG-L03 depends on that text reaching the app as `CODE: text`.
- Registration in full mode without a Fayda token is refused with `AUTH_021` (journey 14 never gets that far).
- A buyer's crop list holds available listings only.
- The farmer is told too when the buyer marks a request completed (the contract only names the buyer).
- 10 reports a day (from `listing-report-api.md`, no journey reaches it).
- `/reputation/me` is not implemented (404). The real server has the route.
- Tokens are unsigned JWTs with `sub`, `exp` and `custom:role`. Photo upload URLs point at the fake.
- The trucker is told nothing about requests, and has no part in them.

## Evidence

- `screenshots/jNN-*.png`: one per key step, 101 files.
- `wording/wording-en.json`, `-am.json`, `-om.json`: screens read, forbidden words found, per language. `wording/screens-*.txt`: every screen's words.
- `e2e/test-results/<test>/api-log.json` after a run: every call and the fake's answer (not committed).
