# Lite app simulation 2026-12-25: findings (WC-281)

The Lite web app used as a farmer, a trucker and a buyer with Playwright. Branch `lite/e2e-app-sim`, cut from `lite/mobile-lite-mode`. Nothing under `mobile/`, `server/`, `infra/`, `admin/` or `website/` was changed: bugs are recorded here, not fixed.

Screenshots: the PNG files named in this report (`jNN-*.png`) are local run artifacts and are not committed (`e2e/.gitignore`). `cd e2e && npm run build:lite && npm run test:lite` writes them again to `e2e/persona-sim/2026-12-25-lite/screenshots/`.

## Rerun 2026-12-26 (after the fixes)

Same journeys on `release/lite` merged into this branch (contract 1.1.1), both web builds rebuilt, the fake and the specs updated for the new behaviour. Everything below this section is the first run, kept as it was.

- 22 tests. 19 pass, 3 fail. The 3 are the wording sweep, on one string (see BUG-L05).
- Critical: none. Role visibility held again on every screen and every API call. No request left localhost.

Result per journey now:

- Journey 1, registration without Fayda: PASS (BUG-L01 still worked around).
- Journey 2, farmer: PASS.
- Journey 3, trucker: PASS. My Trips tabs are All, Open, Closed.
- Journey 4, buyer contact: PASS. New check passes: after sign out and sign in, Call asks the server for the number again (the saved number was wiped).
- Journeys 5 and 6, request and accept: PASS. The farmer's button now says Decline.
- Journey 7, chat: PASS. The other side's reply now appears on the open thread without leaving the screen (asserted within 30 s, no tap).
- Journey 8, completion and rating: PASS.
- Journey 9, other endings: PASS. A refused message shows "closed" in plain words and the earlier messages stay.
- Journey 10, block and report: PASS. Same for the blocked message.
- Journey 11, intent matching: PASS. New check passes: sending a request writes nothing to the wanted crop, it stays active.
- Journey 12, wording sweep, 52 screens per language, stricter list (deliver, book, order as a noun, find truckers added): FAIL on one string in all three languages, the farmer's login tagline.
- Journey 13, offline: PASS. Send request now shows an inline error above the button, readable through the semantics tree. The pixel check is gone.
- Journey 14, full build sanity: PASS.
- Journey 15 (new), older orders, contract 1.1.1: PASS for the buyer and the farmer. A `funded` and a `delivered` order show as "Older order" on the card and "This is an older order. It is not available in this version of the app." on the page. No action button, no Message or Call, no phone, no money wording, no write sent.

Earlier bugs:

- BUG-L03 (refused message shows a raw exception and wipes the thread): fixed. Screenshots `j09-3-message-refused-by-server.png`, `j10-4-buyer-message-blocked.png`.
- BUG-L04 (offline bar unreadable and covering the button): fixed. Screenshot `j13-2-request-offline.png`.
- BUG-L05 (wording): fixed except two lines.
  - Still open, fails journey 12: the farmer's login tagline "Sell your harvest and follow every order" (key `loginTaglineFarmer`; am "ምርትዎን ይሽጡ፣ እያንዳንዱን ትዕዛዝ ይከታተሉ", om "Oomisha kee gurguri, ajaja hunda hordofi"). Screenshots `j12-am-login.png`, `j12-om-login.png`.
  - Still open, not failed by the sweep (a verb, not the noun): farmer My Crops card "500 of 2,500 kg ordered (5 of 25 quintals)", shown once a request exists on the listing. `mobile/lib/features/crop_listing/presentation/widgets/own_listing_card.dart`.
  - Fixed: My Trips tabs, "Your area", the intent date hint, the role cards, the booking line on Create Trip, "Request" in the chat tag, the Requests empty state, Decline, the phone number reason in the report sheet.
  - Small leftovers, not on the forbidden list: "Rate buyer" next to "Rate Farmer"; the Report user sheet still says "The owner will not see who reported it"; the buyer's role card says "Browse and purchase crops from farmers".
- BUG-L02 (wereda suggestion list does not open with semantics on): still open. Same workarounds in the specs, same things not automated.
- BUG-L01 (SMS code field loses focus after the 4th digit with semantics on): still open, seen again for all three roles.
- BUG-L06 (Flutter's own labels in English in Afan Oromo): still open.

New bugs: none.

Fake, changed for 1.1.1:

- A status write on an order with a status outside the five Lite ones is refused with `ORDER_STATUS_NOT_AVAILABLE`. Such an order's response carries `paymentVerifiedAt` and a payment method, as a full app order would.
- A request for more than the listing holds is refused with `ORDER_VALIDATION`. Assumption: the request's quantity is kg and the listing's is quintals, as the app sends them.
- Not modelled: the server's refusal of a user report when the two never had contact (the app has a text for it, no journey reaches it).

### Final rerun 2026-12-27

After the last wording fixes, `release/lite` merged again and both web builds rebuilt.

- 22 tests, 22 pass. Journeys 1 to 15 all PASS.
- Journey 12: 52 screens read in each of English, Amharic and Afan Oromo, every screen reached, no forbidden word in any of them (the stricter list). Journeys 1 to 15 also recorded no forbidden word on the screens they visit.
- BUG-L05: fixed. The login tagline, the My Crops line, the buyer role card, the rating labels and the user report note no longer use the old wording.
- BUG-L03, BUG-L04: fixed (as in the rerun above).
- Still open, all three accessibility or framework items, none fails a journey: BUG-L02 (wereda suggestion list with semantics on), BUG-L01 (SMS code field loses focus after the 4th digit with semantics on), BUG-L06 (Flutter's own labels in English in Afan Oromo).
- New bugs: none. No request left localhost.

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

- `screenshots/jNN-*.png`: one per key step. Local run artifacts, not committed: `npm run test:lite` (in `e2e/`) regenerates them.
- `wording/wording-en.json`, `-am.json`, `-om.json`: screens read, forbidden words found, per language. `wording/screens-*.txt`: every screen's words.
- `e2e/test-results/<test>/api-log.json` after a run: every call and the fake's answer (not committed).
