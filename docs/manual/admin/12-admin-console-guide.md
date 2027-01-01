# 12. Admin console guide

What this chapter covers: the React admin console page by page. How you sign in, what each page shows and where its numbers come from, what every button does on the server, the errors you can hit, and step-by-step procedures for the common jobs.
The rules behind each action (money, disputes, fraud, reputation) live in their own chapters. Here you get the short version and a pointer to the chapter that explains it in depth.

---

## 1. Signing in and staying signed in

### 1.1 Who can sign in

Admins have their own Cognito user pool, separate from the farmers, truckers and buyers. Nobody can sign themselves up: self sign-up is off, and admin accounts are created by an operator (the code comments say with `admin-create-user`). The pool has one group, `admin`. Only members of that group get into the console.

| Setting | dev | staging | prod |
|---|---|---|---|
| Sign-in name | phone number | phone number | phone number |
| Second factor (MFA) | optional | optional | required |
| Allowed second factors | authenticator app (TOTP) or SMS | same | same |
| Password minimum length | 8 | 8 | 12 |
| Password must contain | lower case, digit | lower case, digit | lower case, upper case, digit, symbol |
| Temporary password lifetime | 7 days | 7 days | 7 days |
| Forgot-password in the console | none | none | none |
| Account recovery | none (an operator resets the password) | same | same |

Sources: infra/lib/stacks/api-stack.ts (AdminUserPool, AdminClient, AdminGroup), infra/lib/config/environments.ts (isProd)

### 1.2 The sign-in steps

1. Open the console. Any page you open while signed out sends you to the Login page.
2. Type your phone number and password, then press "Login". The phone number can be written as `+251XXXXXXXXX`, `00251XXXXXXXXX` or `0XXXXXXXXX` (spaces and hyphens are ignored). The console turns it into `+251XXXXXXXXX` before sending it. Anything else shows "Invalid phone number. Use +251XXXXXXXXX, 00251XXXXXXXXX, or 0XXXXXXXXX".
3. Depending on your account, Cognito asks for one or more extra steps. The console handles each one and can chain them (a new password can be followed by MFA setup):

| Step the console shows | When | What you do |
|---|---|---|
| "Set a new password" | Your account was created with a temporary password | Type the new password twice. It must meet the policy in 1.1. |
| "Set up two-step verification" | MFA is required and you have no authenticator yet | Add the account to an authenticator app by opening the link or typing the "Setup key". The issuer name is "WeredaConnect Admin". Optionally name the device, then type the 6-digit code. |
| "Two-step verification" | You have an authenticator, or Cognito sends an SMS code | Type the 6-digit code from the app (or from the SMS). |

4. When every step succeeds, the console checks that your token says you are in the `admin` group. If not, it signs you out at once and shows "Access denied. Admin privileges required."
5. If your account has both TOTP and SMS turned on, the console always picks the authenticator app.

Sign-in errors and what they mean:

| Message | Cause |
|---|---|
| Invalid phone number or password | Wrong password, or no such admin (the console does not say which) |
| Please verify your phone number first. | Cognito says the account is not confirmed |
| Password reset required. Please contact support. | An operator flagged the account for a password reset |
| Too many attempts. Please try again later. | Cognito rate limit |
| Incorrect code. Check your authenticator app and try again. | Wrong 6-digit code, or not 6 digits |
| That code has expired. Enter the newest code from your app. | Old code |
| Your sign-in session expired. Please sign in again. | The half-finished sign-in timed out; start again from the password |
| The new password does not meet the security requirements. | Password policy in 1.1 |
| Service temporarily unavailable. Please try again later. | Console built without the admin pool settings, or any other Cognito error |
| Unable to reach the server. Please check your connection. | No network |

Sources: admin/src/lib/auth.ts (login, submitTotp, completeMfaSetup, completeNewPassword, finishSignIn, mapCognitoError, mapChallengeError, buildOtpauthUrl), admin/src/pages/LoginPage.tsx, admin/src/lib/phone.ts (normalizeEthiopianPhone), admin/src/i18n/en.json (auth.*)

### 1.3 Session length and sign-out

| Token | Lifetime |
|---|---|
| ID token (sent with every console request) | 15 minutes |
| Access token | 15 minutes |
| Refresh token | 7 days |

How the console uses them, as the code is written today:

- On page load the console asks Cognito for the saved session. Cognito renews an expired ID token from the refresh token, so a reload within 7 days normally keeps you signed in.
- While a page stays open, the console keeps sending the ID token it got at sign-in or at the last page load. It does not renew it on its own.
- When the server answers 401 (expired or bad token), or 403 with no error code, the console signs you out and returns to the start page. A 403 that carries a code (for example `ADMIN_001` or `ESCROW_015`) is shown as an error and does not sign you out.
- "Logout" in the header signs you out of Cognito on this browser.

In practice: if you leave a page open for more than 15 minutes and then press a button, expect to be sent back to the Login page. Reload the page before a long task to start a fresh 15 minutes.

Sources: infra/lib/stacks/api-stack.ts (AdminClient token validity), admin/src/lib/auth.ts (restoreSession, getIdToken, logout), admin/src/lib/api.ts (request), admin/src/components/layout/Header.tsx

### 1.4 What each admin is allowed to do

The server checks every `/admin/*` request at two levels.

| Level | Who passes | Answer when refused |
|---|---|---|
| "Admin" | A signed-in token in the `admin` group, or a token whose `role` or `custom:role` claim is `admin` | 403 `ADMIN_001` "Admin access required." |
| "Admin group" | Only a token in the admin pool's `admin` group (a role claim is not enough) | 403 `ADMIN_001`, `ESCROW_015` or `ESCROW_021` depending on the route |

The console itself only lets `admin` group members sign in, so anyone using the console passes both levels. The split matters only for a token obtained some other way.

| Action | Level |
|---|---|
| Every read page (Dashboard, Escrows, Disputes list, Fraud Review lists, Listing Reports, Users, Transactions, Revenue, Analytics, Audit Log, System Health, Compliance, Manual Payouts list, Unapplied Payments list, Stuck Orders, escrow ledger) | Admin |
| Fraud signal approve, reject, whitelist | Admin |
| User suspend, unsuspend, verify, change role | Admin |
| Listing report dismiss or mark actioned | Admin |
| Record a dispute verdict | Admin group (`ESCROW_015`) |
| Dispute evidence (timeline, photos, messages) and trip trail | Admin group (`ADMIN_001`) |
| The Manual page (this manual) | Admin group (`ADMIN_001`) |
| Claim, release, record or correct a manual payout leg | Admin group (`ESCROW_015`) |
| Record the manual refund of an unapplied payment | Admin group (`ESCROW_015`) |
| Release or refund a held escrow | Admin group (`ESCROW_015` release, `ESCROW_021` refund) |
| Refund a second payment (double escrow) | Admin group (`ESCROW_021`) |
| Cancel a delivery after pickup | Admin group (`ADMIN_001`) |
| Re-open a pickup or a trucker no-show | Admin group (`ADMIN_001`) |
| Change an order's commission | Admin group |
| Reputation reads, tag, untag, restrict, lift, excuse, uphold | Admin group (`ADMIN_001`) |

There are no finer roles (no read-only admin, no finance-only admin). Every admin in the group can do everything above.

Sources: server/src/Helpers/AdminAuthHelper.cs (IsAdmin, IsInAdminGroup), server/src/Functions/AdminFunction.cs (FunctionHandler, HandleResolveDisputeAsync, HandleCompleteManualPayoutAsync, HandleRecordManualRefundAsync), server/src/Functions/AdminFunction.PickupReopen.cs, AdminFunction.NoShowReopen.cs, AdminFunction.CommissionChange.cs, AdminFunction.DeliveryCancel.cs, AdminFunction.Trail.cs, AdminFunction.DisputeEvidence.cs, AdminFunction.Reputation.cs (RefuseReputationRoute), server/src/Services/EscrowService.cs (HeldExitRefusal, CompleteManualPayoutAsync), EscrowService.DoubleEscrow.cs, EscrowService.ManualPayoutClaims.cs, EscrowService.PayoutReferenceCorrection.cs

### 1.5 Languages and display

- The header has a language switch: "EN" (English), "አማ" (Amharic) and "OM" (Afan Oromo). Your choice is saved in this browser only (`wc-admin-locale`). The default is English.
- Dates always show in the day-month-year form (for example `06 Nov 2026, 14:05`) and amounts as `1,234.50 Birr`, with the word "Birr" translated. Times are your computer's clock.
- A label the language file does not know usually falls back to the raw server value, so a newer server never shows a blank. A few places (the Escrows list status, the Users role badge) show the raw key instead, for example `escrows.completed`. That is a missing label, not a data problem.
- Data is reused for 30 seconds and reloaded when you come back to the browser tab. A failed read is retried once.
- On a narrow screen the menu is hidden behind the menu button at the top left.

Sources: admin/src/components/layout/LanguageSwitcher.tsx, admin/src/hooks/LocaleProvider.tsx, admin/src/lib/i18n.ts (formatETB, formatDate, formatDateTime), admin/src/App.tsx (QueryClient defaults), admin/src/i18n/en.json, am.json, om.json

---

## 2. Navigation

The left menu, top to bottom:

| Menu item | Address | Section |
|---|---|---|
| Dashboard | `/` | 3 |
| Escrows | `/escrows` and `/escrows/{escrowId}` | 4 |
| Disputes | `/disputes` and `/disputes/{escrowId}` | 5 |
| Manual Payouts | `/payouts` | 6 |
| Stuck Orders | `/stuck-orders` | 7 |
| Unapplied Payments | `/unapplied-payments` | 8 |
| Fraud Review | `/fraud-review` | 9 |
| Listing Reports | `/listing-reports` | 10 |
| Reputation Appeals | `/reputation-appeals` | 11 |
| Users | `/users` and `/users/{userId}` | 12 |
| Transactions | `/transactions` and `/transactions/{orderId}` | 13 |
| Revenue | `/revenue` | 14 |
| Analytics | `/analytics` | 15 |
| Audit Log | `/audit-log` | 16 |
| System Health | `/system-health` | 17 |
| Compliance | `/compliance` | 18 |
| Manual | `/manual` and `/manual/{page}` | 22 |

"Disputes" shows a count of open disputes, for example "Disputes · 3". The console counts them by reading up to 10 pages of the disputes list. No count appears while it loads, when the read fails, when there are none, or when there are more than 10 pages. The count is read when the console opens and again each time you enter or leave a dispute page. A verdict refreshes it too.

The header shows your own phone number and the "Logout" button. Any unknown address goes back to the Dashboard.

Sources: admin/src/components/layout/Sidebar.tsx, admin/src/hooks/useQuery.ts (useOpenDisputeCount, OPEN_DISPUTE_COUNT_MAX_PAGES), admin/src/App.tsx

---

## 3. Dashboard

Purpose: five headline numbers. Endpoint: `GET /admin/dashboard/stats`. Every number is all-time (there is no date range) and is counted fresh on each request.

| Tile | Exactly what the server counts |
|---|---|
| Active Escrows | Escrows whose status is `escrowed` (funded and not released). Read from the escrows status index. |
| Total Revenue | The sum of the `commission` field over every escrow row, whatever its status. Refunded, cancelled and disputed escrows are included. |
| Open Disputes | Escrows whose status is `disputed`. |
| Fraud Signals to Review | Fraud signal rows with status `pending` (credit and whitelist rows are excluded). |
| Escrows Under Review | Escrows whose status is `held` (frozen for fraud review). |

The server also returns total users, farmers, truckers, buyers, escrows, orders, available crop listings (status `available`) and total escrow volume. The Dashboard does not show them.

Worked example. Three escrows exist: A is `completed` with commission 300 Birr, B is `refunded` with commission 150 Birr, C is `escrowed` with commission 90 Birr. The Dashboard shows Active Escrows 1 and Total Revenue 540.00 Birr, although only A's 300 Birr was actually earned. Read "Total Revenue" as "commission on all escrows ever created". Chapter 06 (Payments and commission) explains when commission is really kept.

Sources: server/src/Functions/AdminFunction.cs (HandleDashboardStatsAsync, EscrowStatusCountAsync, QueryCountAsync, ScanEscrowTotalsAsync), admin/src/pages/DashboardPage.tsx

---

## 4. Escrows

### 4.1 Escrows list

Purpose: browse escrows. Endpoint: `GET /admin/escrows`.

| Column | Meaning |
|---|---|
| Escrow ID | The escrow's id. An order's own escrow is `escrow-order-{orderId}`. |
| Buyer, Seller | Names copied onto the escrow; the id when there is no name; "Deleted user" for an erased account |
| Amount | The escrow amount in Birr |
| Status | The escrow status (table below) |
| Created | Creation date |

Click a row to open the escrow.

Limits you need to know:

- The list shows one page of 20 escrows from an unordered table scan. There is no "Load more" button, so you see 20 escrows, not the newest 20.
- The search box sends a `search` value that the server ignores. Typing in it does not filter anything.
- To reach a given escrow, open its order from Transactions (section 13), use the escrow links on Manual Payouts and Fraud Review, or type `/escrows/escrow-order-{orderId}` in the address bar.

| Status | Shown as | Meaning |
|---|---|---|
| `initiated` | Initiated | Created, payment not confirmed |
| `funded` | Funded | Older status name for a paid escrow |
| `escrowed` | Escrowed / Held in escrow | Paid and held |
| `held` | Under review | Frozen by a settlement sweep for fraud review (chapter 09) |
| `released` | Released | Farmer paid; a trucker leg may still be owed |
| `completed` | Completed | Every leg paid |
| `disputed` | Disputed | A dispute is open |
| `dispute_resolved` | Resolved / Dispute resolved | Verdict recorded, not yet settled |
| `refunded` | Refunded | Money returned to the buyer |
| `cancelled` | Cancelled | Closed without money moving |
| `expired` | Expired | Expired before payment |

Sources: server/src/Functions/AdminFunction.cs (HandleListEscrowsAsync, ParseLimit), admin/src/pages/EscrowsPage.tsx, admin/src/lib/transaction.ts (escrowStatusVariant)

### 4.2 Escrow detail

Purpose: one escrow, its money legs and its history. Endpoints: `GET /admin/escrows/{id}`, `GET /admin/escrows/{id}/audit`, and for an escrow on the ledger `GET /admin/escrows/{id}/ledger`.

Fields:

| Field | Meaning |
|---|---|
| Escrow ID, Buyer, Seller, Amount | As in the list |
| Farmer payout | The crop leg (shown once the escrow carries it) |
| Commission | The platform's leg |
| Trucker, Transport leg, Trucker payout | Where the transport leg stands: Held; Paid; Owed, retried every hour; Owed, trucker cannot be paid yet (with the block reason); Waiting in Manual Payouts; Refunded to the buyer |
| Recorded split | The amounts of a per-leg verdict, if one was recorded |
| Status, Created | Escrow status and creation time |
| Sweep block | Why the hourly settlement sweeps leave this escrow alone, as a code, with "since" a time. Chapter 13 (Operations) lists the codes the alarm runbooks use. |

Cards below the fields:

- "Second payment for this order". Shown when the escrow is not the order's own escrow and the order's own escrow already holds or paid the money. The hourly sweep never settles such a second payment. See 4.3.
- "Audit Trail". Every escrow-audit row of this escrow, in the order the server returns them: the action in words, its time, the from and to status, and any details.
- "Ledger". For an escrow that settles through the ledger: one row per money movement, 50 a page. Columns: Leg (crop, transport, commission), Kind (release, refund, verdict, shift between legs, top-up), Payee, Amount, Status (Pending, Sent to gateway, Done, Failed and will retry, In Manual Payouts), Reference, and the Created, Sent and Done times. Read only.
- "Manual payouts". The legs of this escrow's manual payout, with "Correct reference" on a leg recorded with the wrong Telebirr transaction ID. See 4.4.

Errors: `ADMIN_003` Escrow not found. `ADMIN_004` a table is not configured on the server.

Sources: server/src/Functions/AdminFunction.cs (HandleGetEscrowAsync, WithOrderEscrowAsync, HandleEscrowAuditAsync), server/src/Functions/AdminFunction.Legs.cs (HandleEscrowLedgerAsync), admin/src/pages/EscrowDetailPage.tsx, admin/src/components/escrows/MoneyLegs.tsx, admin/src/lib/legs.ts

### 4.3 Refund a second payment (double escrow)

1. Press "Refund this payment to the buyer".
2. Type why this is a second payment (10 to 500 characters), press "Review".
3. The console asks "Refund {amount} to the buyer?". Press "Yes, refund it".

The console calls `POST /escrow/refund` with `trigger: admin_override` and `doubleEscrow: true`. The buyer gets this escrow's amount back through Telebirr. The order, its delivery and the order's own escrow do not change. If the gateway cannot pay, the refund waits in Manual Payouts ("The refund waits in Manual Payouts. Pay it there and record the Telebirr transaction ID."). One idempotency key is used per opened form, so a double click does not refund twice.

| Error | Meaning |
|---|---|
| `ESCROW_021` | Not in the admin group |
| `ESCROW_049` | This escrow is not a second payment, or it changed since the page loaded |

Chapter 07 (Disputes, refunds and manual payouts) has the full rule.

Sources: admin/src/components/escrows/DoubleEscrowRefund.tsx, admin/src/hooks/useQuery.ts (useRefundDoubleEscrow), server/src/Services/EscrowService.DoubleEscrow.cs

### 4.4 Correct a recorded payout reference

Use this only when a manual payout leg was recorded with the wrong Telebirr transaction ID.

1. On the leg, press "Correct reference".
2. Type the correct ID (4 to 64 characters, a letter or digit first, then letters, digits or `. _ : / -`) and why the recorded ID is wrong (10 to 500 characters). Press "Review".
3. Confirm "Replace {old} with {new} on this leg?".

Nothing is paid or refunded. Only the recorded ID changes; the audit trail keeps both. Endpoint: `POST /admin/payouts/{escrowId}/{ref}/correct`.

| Message | Meaning |
|---|---|
| This leg already carries that ID. | Already corrected (a replay) |
| Enter an ID that differs from the recorded one. | Same ID typed |
| `ESCROW_048` | Reason missing or not 10 to 500 characters |
| `ESCROW_037` | ID format wrong |
| `ESCROW_047` | The ID is recorded on another payout, or on the manual refund of an unapplied payment (the console names the payment and order) |
| `ESCROW_035` | The leg is not recorded yet, or the gateway paid it (cannot be corrected here) |
| `ESCROW_036` | The leg changed since the page loaded |

Sources: admin/src/components/escrows/CorrectReference.tsx, admin/src/lib/payoutRef.ts, server/src/Functions/AdminFunction.PayoutReferenceCorrection.cs, server/src/Services/EscrowService.PayoutReferenceCorrection.cs

---

## 5. Disputes

The rules for verdicts, dispositions and splits are in chapter 07 (Disputes, refunds and manual payouts). This section covers the screens.

### 5.1 Disputes list

Endpoints: `GET /admin/disputes` (Open disputes tab, escrows with status `disputed`, oldest expiry first, 20 a page) and `GET /admin/escrows?status=dispute_resolved` (Awaiting settlement tab). Both tabs page with "Load more".

Open disputes columns: Escrow ID (opens the dispute page), Buyer, Seller, Amount, Reason (with a "Disputer confirmed receipt" badge when the person who opened the dispute had confirmed receipt), Date, Status, Actions.

Actions on an open dispute:

| Button | Effect |
|---|---|
| Farmer Wins | Sends the verdict `farmer_wins` at once. There is no confirmation step. |
| Buyer Wins | Sends `buyer_wins` at once. No confirmation step. |
| Decide per leg | Opens the dispute page with the per-leg form. Shown only for an escrow on the ledger whose crop leg is still held. |

Awaiting settlement columns: Escrow ID, parties, Amount, Resolution (with the split amounts if any), Recorded choice (the disposition and its reason, or "None yet"), Resolved At, and "Choose what happens". The tab explains: "Verdicts not settled yet. The hourly sweep settles most of them; a verdict whose order cannot follow it waits here until you choose what happens."

Sources: admin/src/pages/DisputesPage.tsx, admin/src/lib/disputes.ts, admin/src/hooks/useQuery.ts (useDisputes, useEscrowPages), server/src/Functions/AdminFunction.cs (HandleListDisputesAsync)

### 5.2 Dispute page

Endpoints: `GET /admin/escrows/{id}`, `GET /admin/disputes/{id}/evidence`, `GET /admin/deliveries/{deliveryId}/trail`, and on request `GET /admin/disputes/{id}/evidence?include=messages`.

What you see:

- The reason as the heading (for example "Damaged goods", "Not delivered", "The trucker checked in more than 5 km from the drop-off"), the escrow id and status, and the parties as chips.
- For an open dispute, the frozen amount and its split (crop, trucker, commission).
- Reason, Raised, Buyer, Seller, Amount, Delivery id, Recorded split.
- "Handoffs when the dispute was opened": what the server stamped about the pickup and drop-off at that moment.
- Four evidence tabs. The page opens on "Trip trail".

| Tab | Contents |
|---|---|
| Timeline | The order, delivery and escrow events, and the handoffs: who scanned or typed the code, the GPS fix and its accuracy, distance from the listing or trip destination, whether it was made offline and sent later, the app platform. When the order has one, the "Drop-off check-in" card (section 13.4) between the handoffs and the events |
| Trip trail | The truck's check-ins between pickup and drop-off on a map and in a table, pauses, gaps, impossible jumps, mock locations, and a "What the trail says" summary. The console states its own thresholds: a jump over 130 km/h is impossible, a gap is more than 90 minutes without a check-in, a coarse fix is worse than 1,000 m, a late check-in arrived more than 15 minutes after it was taken, a stop off the stop list is more than 5 km from every planned stop and QR scan. |
| Photos | The pickup, drop-off and arrival photos. Links expire after 15 minutes; reload for new ones. |
| Messages | Hidden until you press "Show the messages". Every read is written to the audit log under your account (`admin_dispute_messages_read`). Only the newest 100 messages of each thread are shown. |

Errors on this page: `ADMIN_019` this escrow has no dispute. `ADMIN_020` the messages read could not be audited, so no message is shown. `ADMIN_018` delivery not found. `ADMIN_004` not configured.

Sources: admin/src/pages/DisputeDetailPage.tsx, admin/src/components/disputes/EvidenceTabs.tsx, admin/src/components/trail/TripTrailTab.tsx, admin/src/i18n/en.json (trail.*, evidence.*), server/src/Functions/AdminFunction.DisputeEvidence.cs (MaxMessagesPerThread, MessagesReadAction), server/src/Functions/AdminFunction.Trail.cs

### 5.3 Recording a verdict

The "Decide" card appears only while the escrow is `disputed`. It offers "Farmer Wins", "Buyer Wins" and, for a ledger escrow with the crop leg held, "Decide per leg". Endpoint: `POST /admin/disputes/{escrowId}/resolve`.

| Verdict | Action sent | What the settlement sweep does |
|---|---|---|
| Farmer Wins (`farmer_wins`) | `release` | Releases the funds to the farmer within the hour |
| Buyer Wins (`buyer_wins`) | `refund` | Refunds the buyer within the hour |
| Split per leg (`partial_refund`) | `split` | Pays each party its part within the hour |

The verdict is written at once (escrow status becomes `dispute_resolved`). The money moves later, when the hourly settlement sweep runs. A plain Farmer Wins or Buyer Wins needs no reason.

Per-leg form: type what the farmer gets of the crop leg and what the trucker gets of the transport leg (in Birr, at most 2 decimals). The buyer gets the rest. When the farmer gets anything, the commission stays with the platform; when the farmer gets 0, the commission goes back to the buyer. A reason of 10 to 500 characters is required. Press "Review split", then "Confirm split verdict". A split cannot be changed afterwards.

When the order cannot follow the verdict as it is, the server answers `ADMIN_015` and the console opens "The order cannot follow this verdict as it is". Choose one disposition and type a reason of 10 to 500 characters, then press "Record the verdict".

| Verdict | Dispositions offered | Effect |
|---|---|---|
| Buyer Wins | Return the goods to the farmer | Delivery cancelled, order closed, buyer refunded. Stock is not restored; the trucker is not paid for the trip. |
| Buyer Wins | The buyer keeps the goods | Delivery counts as delivered, order closed, buyer refunded |
| Farmer Wins or split | Pay the farmer now | Delivery cancelled, order closed, farmer (and any trucker leg) paid. Only after pickup. |
| Farmer Wins or split | Wait for the delivery | Nothing changes now; the farmer is paid once the order is delivered. After seven days of waiting an alarm fires again. |
| Farmer Wins or Buyer Wins | Settle as it is | Only when no other choice fits. Money moves as the verdict says, a live order is closed, the delivery is left as it is. A farmer is paid only for goods that left the farm. |

Verdict errors:

| Code | Meaning | What to do |
|---|---|---|
| `ESCROW_015` | Not in the admin group | Ask an operator to add you to the group |
| `ADMIN_014` | Wrong verdict, action or disposition pairing, or reason not 10 to 500 characters | Fix the form |
| `ADMIN_021` | The split does not fit what is still held | Farmer at most the crop held, trucker at most the transport held |
| `ADMIN_015` | The order cannot follow the verdict | Choose a disposition |
| `ADMIN_016` | That disposition does not fit the order now, or no disposition fits and the verdict is not safe to settle as it is | Reload. If even "Settle as it is" is refused, escalate to the developer. |
| `ADMIN_013` | A payout for this escrow waits in Manual Payouts | Settle it there first |
| `ADMIN_010` | Not open any more, a settlement is in progress, or a different verdict (or split) is already recorded | Reload |
| `ESCROW_012` (503) | The order or delivery could not be read, or the disposition could not be audited or applied | Send the same verdict again |
| `ADMIN_003` | Escrow not found | Reload |

Sending the same verdict again is safe: the server treats it as a replay, records nothing new, and repairs the order and delivery if an earlier attempt left them behind. A recorded verdict cannot be changed from the console.

Sources: server/src/Functions/AdminFunction.cs (HandleResolveDisputeAsync, ReplayVerdictAsync, DispositionRefusal, ApplyDispositionAsync), admin/src/components/disputes/verdictFlow.ts (dispositionsFor), DisputeVerdict.tsx, SplitVerdict.tsx, admin/src/lib/legs.ts (previewSplit), admin/src/i18n/en.json (disputes.*, legs.*)

---

## 6. Manual Payouts

Purpose: settlements the Telebirr gateway could not make. You pay each leg yourself in the Telebirr merchant portal, then record the portal transaction ID here. The rules are in chapter 07.

Endpoint: `GET /admin/payouts/manual`, oldest first, 50 a page, "Load more". The page reloads every 30 seconds and when the browser tab gets focus, so other admins' claims show up. "Waiting" at the top is the sum of the pending amounts of the payouts loaded so far.

One row per payee leg:

| Column | Meaning |
|---|---|
| Escrow | Escrow link, Release or Refund, and why it is here (table below) |
| Order | Link to the transaction |
| Payee | Farmer, Trucker or Buyer, and the name |
| Pay to | The payee's phone number |
| Amount to pay | The amount, with portal hints for the two "check the portal first" reasons |
| Queued | When it was queued and how many hours it has waited; "Over 24 h" in red after 24 hours |
| Escrow status | Current escrow status; "Status changed since queueing" when it moved; a warning when delivery was confirmed after a refund was queued; an alert when the payout goes against the dispute verdict ("Do not pay it") |
| Actions | Claim, record, or the leg's state |

| Reason | Meaning |
|---|---|
| Gateway has no payout API (`PAYOUT_NOT_SUPPORTED`) | Pay it in the portal |
| Gateway returned no reference (`GATEWAY_REF_MISSING`) | Telebirr said paid but gave no reference. Find it in the portal and record its ID; pay only if it is missing. |
| Gateway outcome unknown (`GATEWAY_OUTCOME_UNKNOWN`) | Telebirr may already have paid. Search the portal for the gateway reference; wait and search again before paying. |

Leg states in the Actions column:

| State | What you can do |
|---|---|
| Paid | Nothing. Shows the reference and "Recorded by". |
| Payee cannot be paid yet | Nothing. Shows why (for example the payee is not verified). |
| Another admin is paying this | Nothing until their claim ends or they release it. Do not pay it. |
| No claim, or a lapsed claim | "Claim". A lapsed claim warns that the payment may already have been made. |
| Claimed by you | Telebirr transaction ID field, "Mark as paid" (or "Record reference"), "Renew claim", "Release claim" |

A claim lasts 30 minutes from when it was taken or renewed. A lapsed claim stays visible for 24 hours. Another admin's live claim is never taken over.

Recording: after paying in the portal, type the Telebirr transaction ID, press "Mark as paid", then confirm "You paid {amount} to {phone}?" with "Yes, recorded". The last leg of an escrow settles it. Endpoint: `POST /admin/payouts/{escrowId}/{ref}/complete`.

| Code | Meaning |
|---|---|
| `ESCROW_015` | Not in the admin group |
| `ESCROW_037` | ID format: 4 to 64 letters, digits or `. _ : / -` |
| `ESCROW_046` | Another admin holds the claim. If you already paid, contact them so the leg is recorded once. |
| `ESCROW_047` | The ID is already recorded on another leg (the console names it and links to that escrow) or on the manual refund of an unapplied payment (the console names the payment and order) |
| `ESCROW_035` | No open leg any more (recorded, released or busy); the list reloads |
| `ESCROW_036` | The reference conflicts with one already recorded for this escrow |

Sources: admin/src/pages/ManualPayoutsPage.tsx, admin/src/hooks/useQuery.ts (useManualPayouts, MANUAL_PAYOUTS_REFRESH_MS, useManualPayoutClaim, useCompleteManualPayout), server/src/Data/ManualPayoutClaimFields.cs (Ttl, ShownAfterExpiry), server/src/Functions/AdminFunction.cs (HandleListManualPayoutsAsync, HandleCompleteManualPayoutAsync), server/src/Functions/AdminFunction.PayoutClaims.cs

---

## 7. Stuck Orders

Purpose: orders that stopped moving. Read only: "Nothing on this page moves money." Endpoint: `GET /admin/orders/queue?source=queue|deadline`, oldest first, up to 50 a page, "Load more".

| Tab | What it lists |
|---|---|
| Admin queue | Orders in the admin stuck-order queue, for example paid orders whose money was held 21 days and whose order is still not done |
| Missed deadlines | Orders past a deadline by more than 30 minutes that the deadline run did not act on, then accepted orders still not picked up after the overdue pickup notice went out |

Columns: Order (opens the transaction), Why it is stuck, Stuck for (hours under two days, then days, with the time), Status, Buyer, Seller, Trucker, Order total.

| Reason | Shown as |
|---|---|
| `hold_cap` | Held 21 days, an admin decides |
| `farmer_response` | Paid, the farmer did not answer in time |
| `trucker_response` | The trucker did not answer in time |
| `buyer_choice` | Awaiting transport, the buyer did not choose in time |
| `pickup_overdue` | Pickup overdue, the notice was not sent |
| `pickup_waiting` | Pickup overdue, the notice was sent, still not picked up |
| `pickup_judgement` | Pickup not judged in time |
| `both_present_no_scan` | Both checked in, nothing scanned, an admin decides |
| `unchecked_check_in` | The arrival check-in could not be measured, an admin decides |
| `late_pickup_evidence` | Pickup evidence arrived after the judgement |
| `delivery_overdue` | No drop-off check-in 72 hours after pickup |
| `silent_buyer` | No answer 48 hours after the drop-off check-in |
| `dropoff_out_of_range` | The trucker checked in more than 5 km from the drop-off, an admin decides |

The deadlines themselves and the cron that enforces them are in chapter 04 (Orders) and chapter 05 (Delivery). To act on a stuck order, open its transaction (section 13) and use the actions there.

Sources: admin/src/pages/StuckOrdersPage.tsx, admin/src/lib/legs.ts (stuckAge), admin/src/i18n/en.json (stuckOrders.*), server/src/Functions/AdminFunction.Legs.cs (HandleListStuckOrdersAsync, ListMissedDeadlinesAsync)

---

## 8. Unapplied Payments

Purpose: payments Telebirr captured that never reached their order (a cancelled or missing order, a second payment, a payment that could not be processed). You refund each one in the merchant portal, then record the refund here. Recording moves no order and no escrow. Endpoint: `GET /admin/payments/unapplied`, 50 a page. The server pages through the escrow audit, so a page can be empty while more remain ("None found in this part of the history. Load more to keep searching.").

| Column | Meaning |
|---|---|
| Order | Transaction link and the order status, or "Order not found" |
| Payment order ID | Telebirr's payment order ID, or a note to search the portal by checkout id when Telebirr sent none |
| Why it was not applied | Did not match the order, Second payment for the order, Could not be processed; plus the reasons |
| Captured | The captured amount, or "Not on record. Read the amount in the portal." |
| First seen | When the webhook first met it |
| Actions | The refund form, or a "do not refund yet" note |

Reasons: Telebirr sent no payment order ID; The order does not exist; The order was already paid; The order was `{status}`; Paid in another currency; Paid a different amount; Paid from another phone; The order changed after checkout; Paid on an earlier checkout; The notice arrived too late; Processing gave up after repeated tries; Processing failed (`{code}`).

When a row says "Telebirr may still deliver this payment to its order. Do not refund it yet.", no form is offered.

Recording a refund:

1. Refund the payment in the Telebirr merchant portal.
2. Fill in: payment order ID (only when the row has none), the refund transaction ID, the amount refunded in ETB (above 0, prefilled with the captured amount), and a reason of 10 to 500 characters.
3. Press "Record refund" and confirm "You refunded {amount} for payment {payment} in the portal, under {ref}?".

Endpoint: `POST /admin/payments/{orderId}/refund-manual`.

| Result or code | Meaning |
|---|---|
| Refund recorded. | Done |
| Refund recorded. The captured amount was not on record, so the amount was not checked. | Done, amount unchecked |
| This refund was already recorded. | Replay |
| `ESCROW_015` | Not in the admin group |
| `ESCROW_040` | Field format wrong (IDs 4 to 64 characters, amount above 0 with at most two decimals, reason 10 to 500) |
| `ESCROW_042` | This payment is not waiting for a refund on this order |
| `ESCROW_043` | Amount differs from what Telebirr captured |
| `ESCROW_044` | This payment funded its order, or may still fund it. Do not refund it. |
| `ESCROW_045` | The escrow ledger refunds this payment. Record it in Manual Payouts instead. |
| `ESCROW_036` | The reference conflicts with one already recorded for this order |
| `ESCROW_047` | The refund ID is already recorded on a payout leg (the console names it and links to that escrow to correct it) or on another order's refund (the console names the payment and order). Check the ID in the portal. |

Sources: admin/src/pages/UnappliedPaymentsPage.tsx, admin/src/hooks/useQuery.ts (useUnappliedPayments, useRecordManualRefund), server/src/Functions/AdminFunction.cs (HandleListUnappliedPaymentsAsync, HandleRecordManualRefundAsync), admin/src/i18n/en.json (unapplied.*, errors.ESCROW_04x)

---

## 9. Fraud Review

The signals, the score and the hold rules are in chapter 09 (Fraud). Three tabs.

### 9.1 To review and Reviewed

Endpoint: `GET /admin/fraud-signals?status=pending|reviewed`, newest first, 50 a page, "Load more". Signals are grouped by user. Each user heading shows the name (link to the user page), "Risk score {score} ({tier})" with tier Low, Medium, High or Critical, "Risk score unavailable" when the read failed (never shown as Low), "Too many signals to read in full, so this user counts as critical", and when AI advice adds points, "Rules {rules} + AI advice {ai}. Critical is decided by the rules alone." An AI advice box shows the model's text, its concern level and what each label stands for. It is advice only: it never makes a user critical and never holds or moves money.

One row stands for every refusal of its type in one hour; the time shown is the first one.

| Column | Meaning |
|---|---|
| Signal Type | The signal code, or "AI advice" |
| Severity | High, Medium or Low (weight 20 or more is high, 10 or more is medium) |
| First seen | First time |
| Entity | Entity type and id, a link to the transaction timeline, and "Caused by" when another user's request wrote it |
| Status | Pending, or the decision |
| Actions | Approve, Reject, Whitelist (pending rows only) |

| Action | Effect on the server |
|---|---|
| Approve | Signal marked reviewed, resolution `approve`. It no longer counts toward the user's risk score. |
| Reject | Asks "Rejecting suspends the account and signs the user out." first. The user is suspended with the reserved reason `fraud_confirmed` (same path as a user suspend: Cognito disabled and every refresh token revoked), then the signal is marked reviewed with `reject` and keeps counting. Nothing is held at that moment; the next settlement sweep that would pay or refund one of the user's escrows holds it. The answer lists up to 50 of the user's open escrows (statuses `escrowed`, `disputed`, `dispute_resolved`, `held`), read only. |
| Whitelist | Offered on soft signals only. The signal stops counting, and the user's soft signals do not count until the whitelist end. The end is 30 days from now by default (`FRAUD_WHITELIST_DAYS`, 1 to 365; the admin Lambda does not set it in any environment, so 30 days applies). A new whitelist replaces the old one. |

Every decision writes a transaction-audit row `fraud_{action}` and an outcome label. Endpoint: `POST /admin/fraud-signals/{signalId}/action`.

| Code | Meaning |
|---|---|
| `ADMIN_006` (404) | Signal not found, or not a signal. Reload. |
| `ADMIN_006` (503) | Fraud signals table not configured |
| `ADMIN_007` | The signal's user was not found, so no account was suspended; the signal stays pending |
| `ADMIN_009` | Action missing or not approve, reject or whitelist |
| `ADMIN_005` | Bad signal id or body |

If the sign-in service could not be updated after a reject, the console says "The sign-in service was not updated, so the user may stay signed in until the session expires."

### 9.2 Held escrows

Endpoint: `GET /admin/escrows/held`, oldest first, 50 a page. Columns: Escrow (link and timeline link), Parties, Amount, Why held, Was about to (Release or Refund), Held from (the status before the hold), the hold time, and the actions.

| Why held | Meaning |
|---|---|
| Fraud confirmed in review | The user was rejected in Fraud Review |
| Account suspended | A party's account is suspended |
| Critical risk score | A party's score is critical |

To decide: type a reason of 10 to 500 characters, press "Release" or "Refund", then confirm. Release pays the farmer and, when there is one, the trucker. Refund returns the money to the buyer. An escrow held from a dispute verdict allows only the verdict's direction ("The dispute verdict (farmer wins) allows a release only."). The console calls `POST /escrow/release` or `POST /escrow/refund` with `trigger: admin_override`. If the gateway cannot pay, it says the payout waits in Manual Payouts (`ESCROW_034`).

| Code | Meaning |
|---|---|
| `ESCROW_015` / `ESCROW_021` | Not in the admin group |
| `ESCROW_VALIDATION` | Reason not 10 to 500 characters (or, on release, the delivery reference does not match the escrow's delivery) |
| `ESCROW_INVALID_TRANSITION` | The order or the verdict does not allow it now. Open the timeline. |

Sources: admin/src/pages/FraudReviewPage.tsx (SOFT_SIGNAL_TYPES, allowedOps), admin/src/hooks/useQuery.ts (useFraudSignals, useFraudAction, useHeldEscrows, useSettleHeldEscrow), server/src/Functions/AdminFunction.cs (HandleListFraudSignalsAsync, ScoreSignalUsersAsync, HandleFraudActionAsync, ReadOpenEscrowsAsync, WhitelistRow, HandleListHeldEscrowsAsync), server/src/Services/FraudDetectionService.cs (DefaultWhitelistDays, WhitelistDaysCap, SignalSeverity), server/src/Services/EscrowService.cs (HeldExitRefusal), infra/lib/stacks/api-stack.ts (AdminFunction environment)

---

## 10. Listing Reports

Purpose: buyers report crop listings and trips that hide a phone number (in a voice note or a photo, which no check can read), mislead or look like a scam. The rules are in chapter 03 (Listings). Endpoint: `GET /admin/listing-reports?status=open|dismissed|actioned`, 50 a page (at most 100), "Load more".

Reports are grouped by listing. Each group shows the type (Crop listing or Trip), the listing id, the report count, the owner (link to their user page), the listing as it is now (crop type or route and departure date, status, description, voice note reference) or "This listing no longer exists, or could not be read.", and each report: reason (Phone number or contact, Wrong or misleading, Looks like a scam, Offensive, Other), the reporter (link, admin only; the owner never sees who reported), the time, and the decision for decided reports.

On the Open tab: an optional note for the audit log (at most 500 characters), "Dismiss" and "Mark actioned". Endpoint: `POST /admin/listing-reports/{listingId}/review`.

- Every open report of that listing gets the decision together. A report another admin decided meanwhile is left alone.
- The decision changes the reports only. It does not hide the listing and does not touch the owner. To act on the owner, open their user page and suspend them first, then mark the reports actioned.
- Lite build only: an open crop or trip group whose listing is still on the market also has "Take listing down". After a confirmation it takes the listing off the market and marks the reports actioned in one call (`takeDown: true`). `409 ADMIN_023` when an order of the full app still depends on the crop, or the trip is booked or on the road.
- One transaction-audit row `listing_report_dismissed` or `listing_report_actioned` is written when at least one report changed.
- "These reports were already decided. Reload the page." means nothing was left open.

Errors: `ADMIN_009` unknown decision; `ADMIN_005` invalid listing id, body, or note over 500 characters; `ADMIN_004` not configured.

Sources: admin/src/pages/ListingReportsPage.tsx, server/src/Functions/AdminFunction.ListingReports.cs (HandleListListingReportsAsync, HandleReviewListingReportsAsync)

---

## 11. Reputation Appeals

Purpose: farmers and truckers can ask an admin to excuse a penalty, once per event, with text and an optional photo. An overdue delivery restricts the trucker until an admin reviews it. Buyers have no reputation. Rules: chapter 08 (Ratings and reputation).

Feature flag: `reputationPenalties` (env var `REPUTATION_PENALTIES_ENABLED` on the admin Lambda) is `false` in dev, staging and prod. While it is off, you can read everything, but every decision and every action answers 503 `REPUTATION_UNAVAILABLE` ("Reputation penalties are switched off in this environment, so nothing can be changed.").

Endpoint: `GET /admin/reputation/appeals?status=pending|review`, oldest first, "Load more". Tabs: "Appeals" and "Overdue delivery reviews". Photo links last 10 minutes; the queue reloads when you return to the tab.

Each item shows the account (link), the event (for example "No-show at pickup", "Delivery overdue"), its points, when it happened and was appealed, the account holder's text ("The account holder has not written anything." when empty) and the photo.

| Button | Effect |
|---|---|
| Accept and excuse | Asks for a note to the account holder (3 to 500 characters). The event stops counting: its points are removed and a restriction caused by them is lifted. The account holder sees your note. |
| Uphold the penalty | Asks for a note (3 to 500 characters). The appeal is closed and the points stay. On an overdue delivery review you may also set when the restriction ends; empty means 14 days from now. |

Endpoint: `POST /admin/users/{userId}/reputation/events/{eventId}/decision`.

| Code | Meaning |
|---|---|
| `REPUTATION_APPEAL_CHANGED` | The appeal text arrived or changed after the page loaded. The page reloads; read it, then decide again. |
| `REPUTATION_APPEAL_CLOSED` | No open appeal, or the event no longer counts |
| `REPUTATION_EVENT_DECIDED` | Another admin decided it the other way |
| `REPUTATION_EVENT_NOT_FOUND` | Event not found |
| `REPUTATION_VALIDATION` | Note or date not accepted |
| `REPUTATION_UNAVAILABLE` | Penalties off, or the table not configured |

Sources: admin/src/pages/ReputationAppealsPage.tsx, admin/src/hooks/useAdminReputation.ts, admin/src/lib/reputation.ts (REASON_MIN, REASON_MAX, canExcuse, canUphold), server/src/Functions/AdminFunction.Reputation.cs (AppealPhotoUrlExpirySeconds, RefuseReputationRoute, ReputationRefusal), infra/lib/config/environments.ts (reputationPenalties), infra/lib/stacks/api-stack.ts (AdminFunction environment)

---

## 12. Users

### 12.1 Users list

Endpoint: `GET /admin/users`. Columns: Name ("Deleted user" for an erased account), Phone ("N/A" when erased), Role (Farmer, Trucker, Buyer), Woreda, Status (Active or Suspended), Joined. Click a row to open the user.

How search works:

- The page shows 20 users at a time, in no particular order, with "Load more" while users remain. The search is sent 300 ms after the last keystroke.
- The search ignores case and matches part of the name or of the phone number, or a whole user id. Phone numbers are stored as `+2519...`; a search made of digits also matches the phone by its digits without a leading 0, so `0911...` finds `+251911...`.
- For one page the server reads on until 20 users matched or the table ended, at most 10 reads of 200 rows. When those reads found no match but users remain, the page says "No match among the users read so far. Load more to keep searching."
- The server accepts a `role` filter, but the page does not offer it.

Other ways to reach a user: the owner and reporter links on Listing Reports, the user links on Fraud Review and Reputation Appeals, or typing `/users/{userId}` in the address bar.

Sources: server/src/Functions/AdminFunction.cs (HandleListUsersAsync, ParseLimit), admin/src/pages/UsersPage.tsx, admin/src/lib/user.ts (isDeletedUser, userName, userPhone)

### 12.2 User detail

Endpoint: `GET /admin/users/{id}`.

| Card | Contents |
|---|---|
| Profile | Name, Phone, Role, Woreda, Joined, and while suspended the suspend reason ("Fraud confirmed in Fraud Review" for `fraud_confirmed`) |
| Transaction History | Always shows "No data available". The page does not load the user's orders. Use Transactions search by name instead. |
| Profile history | The edits of name, woreda and company name, newest first, with old and new values, 50 at a time. "Load older edits" (shown while older ones exist) adds the next 50, back to the account's first edit; if a page cannot be loaded the card says "Older edits could not be loaded." and the button tries again. Hidden for a deleting or deleted account. |
| Reputation | Section 12.4 |

The page does not show Fayda status, the rating aggregate outside the reputation card, or the user's listings.

The button sends `GET /admin/users/{id}?profileHistoryBefore={time}` with the time of the oldest edit shown. Only that round-trip form (`2026-11-13T09:00:00.0000000Z`, or with an offset) is taken; any other value is refused `400 ADMIN_005`. If the server ignores the time (one deployed before this change answers the first page again), the console shows "Older edits could not be loaded." instead of listing the same edits twice.

Sources: admin/src/pages/UserDetailPage.tsx, admin/src/lib/profileHistory.ts, admin/src/hooks/useQuery.ts (useOlderProfileHistory), server/src/Functions/AdminFunction.cs (HandleGetUserAsync, ProfileHistoryAsync), server/src/Helpers/ProfileEditAudit.cs (HistoryPageSize, BeforeParam, TryBefore)

### 12.3 User actions

Endpoint: `POST /admin/users/{id}/action` with `{action, reason?, newRole?}`. The server knows exactly four actions. The page has buttons for three.

| Action | Button | Users row | Sign-in service (Cognito) | Audit |
|---|---|---|---|---|
| `suspend` | "Suspend" (red) | `suspended = true`; `suspendReason` set only when a reason is sent (the button sends none, so an older reason stays) | User disabled, then global sign-out: every refresh token revoked; tokens already issued stop working within 15 minutes | `user_suspend` |
| `unsuspend` | "Activate" (green, shown while suspended) | `suspended = false`; `suspendReason` removed | User enabled | `user_unsuspend` |
| `verify` | "Verify" | `faydaVerified = true` (only that field; no Fayda check is made) | None | `user_verify` |
| `change_role` | none (API only) | `role` set to `farmer`, `trucker` or `buyer` | `custom:role` rewritten, then global sign-out | `user_change_role` |

What a suspension does not do by itself: it changes no listing, order or escrow. Open orders continue and no money moves at that moment. The escrows of a suspended party are dealt with by the settlement sweep, which can hold them for review ("Account suspended" on the Held escrows tab; chapter 09). With `reputationPenalties` on, a suspend or unsuspend also refreshes the owner fields copied onto the user's listings (a suspended owner counts as restricted for buyers); the flag is off in every environment today. Chapter 02 (Accounts) covers what the user sees.

Rules the server applies:

- A free-text suspend reason never replaces `fraud_confirmed`. The suspension goes through and the reason stays `fraud_confirmed` until an unsuspend.
- The reason `fraud_confirmed` cannot be typed for a plain suspend (`ADMIN_017`). Only Fraud Review's reject writes it.
- `change_role` refuses `admin` and any value outside the three marketplace roles.
- The users row is written first. If the Cognito step fails afterwards, the action is not rolled back; the server's answer says "recorded, but the sign-in service update failed for: ...". The User detail page does not show success messages, so you will not see that note there. If a suspended user still uses the app after 15 minutes, ask the developer to check the `ADMIN_ACCOUNT_CONTROL_FAILED` log line.
- `verify` and `change_role` do not bump the row's `version`, a known gap in specs/contracts/user-entity.md.

| Code | Meaning |
|---|---|
| `ADMIN_005` | Body missing or not JSON |
| `ADMIN_009` | Action missing or unknown |
| `ADMIN_007` | User not found |
| `ADMIN_008` | `newRole` missing for `change_role` |
| `ADMIN_011` | `newRole` not farmer, trucker or buyer |
| `ADMIN_017` | Reserved suspend reason |

Sources: server/src/Functions/AdminFunction.cs (HandleUserActionAsync, ApplyUserActionAsync, UserUpdate, ApplyAccountControlAsync, AssignableRoles, FraudConfirmedReason), server/src/Functions/AdminFunction.Reputation.cs (MarkReputationCopyDueAsync, RefreshReputationAfterSuspensionAsync), admin/src/pages/UserDetailPage.tsx, specs/contracts/user-entity.md

### 12.4 Reputation panel

Endpoint: `GET /admin/users/{userId}/reputation`, 50 events a page. For a buyer it says "Buyers have no reputation. Only farmers and truckers collect penalty points."

Shown: Tier (Good, Warning, Low reputation, Restricted), Active points with the warning, low and restricted thresholds, Rating shown to buyers (average, count, deduction), Reliability (completed, cancelled after accepting, no-shows in 90 days; not shown below 3 orders), Verified handoffs (not shown below 3 counted orders), Next point expires, any admin tag, the current restriction, the restriction history, and the events table with points, status and appeal.

| Button | Effect | Required |
|---|---|---|
| Tag as Low reputation | Buyers see the Low reputation label on this account's listings whatever its points, until the date | Reason 3 to 500; end date, at most 90 days ahead |
| Hide the Low reputation tag | Buyers do not see the label until the date, even if the points would show it. A restriction stays. | Reason; end date, at most 90 days |
| Restrict account (when not restricted) | The account cannot create listings or trips or accept new orders until the date. Current orders continue. | Reason; end date, at most 365 days |
| Lift restriction (when restricted) | Ends the restriction now. Points stay; the tier follows the points. | Reason |
| Excuse / Uphold (on an event) | As in section 11 | Note 3 to 500 |

The 90 and 365 day limits are the console's defaults; the server checks its own policy limit and answers `REPUTATION_VALIDATION` past it. Other codes: `REPUTATION_NOT_RESTRICTED`, `REPUTATION_ALREADY_RESTRICTED` (lift first), `REPUTATION_NOT_FOUND`, `REPUTATION_UNAVAILABLE` (penalties off: the panel says so and still shows the stored state). Endpoint for the four actions: `POST /admin/users/{userId}/reputation`.

Sources: admin/src/components/reputation/ReputationPanel.tsx, admin/src/components/reputation/ReputationActionDialog.tsx, admin/src/lib/reputation.ts (TAG_MAX_DAYS, RESTRICT_MAX_DAYS, formProblem), server/src/Functions/AdminFunction.Reputation.cs (HandleReputationActionAsync, HandleGetReputationAsync)

---

## 13. Transactions

### 13.1 Transactions list

Purpose: every order with its stage. Endpoint: `GET /admin/transactions`.

Columns: Order ID (first 12 characters), Buyer, Seller, Trucker ("No trucker" when none), Crop, Amount (order total), Stage, Status, Started.

Search ("Search by order, buyer, or seller") keeps orders whose order id, buyer name or farmer name contains the text, case sensitive. The server reads up to 5,000 orders, sorts them newest first and returns the newest 50 matches. There is no paging; with more than 5,000 orders some older ones are not searched.

| Order status | Stage |
|---|---|
| `created`, `pending_payment` | Awaiting payment |
| `payment_submitted`, `funded`, `awaiting_transport`, `accepted`, `pickup_confirmed`, `in_transit` | In progress |
| `delivered` | Delivered |
| `disbursing` | Paying out |
| `settled` | Completed |
| `cancelled`, `rejected` | Cancelled |
| `dispute_resolved` | Dispute resolved |
| `payment_failed`, `disputed` | Needs attention |
| anything else | Unknown |

Sources: server/src/Functions/AdminFunction.cs (HandleListTransactionsAsync, MapToTransactionSummary, DeriveStage), admin/src/pages/TransactionsPage.tsx, admin/src/lib/transaction.ts (deriveStage)

### 13.2 Transaction detail

Endpoint: `GET /admin/transactions/{orderId}`. The server joins the order, its escrow (newest escrow with that order id), the delivery and both audit trails. Error `ADMIN_012` Transaction not found.

| Card | Contents |
|---|---|
| Parties | Buyer, Seller, Trucker and their phone numbers (from the delivery), Crop, Quantity in kg, Started, Pickup deadline, Admin queue (reason and time), Farmer's answer and deadline, Trucker's answer and deadline, Why the transport failed, Buyer decides by, Cancelled by |
| Payment and Escrow | Escrow status, Amount, Commission, Farmer payout, Trucker payout, transport leg, recorded split, Payment method, CBE reference, Telebirr reference, Expected payout, Escrow released, Refunded, Completed. Without an escrow: payment method, commission rate, commission, order total, "No payment or escrow yet" and "Change commission". |
| Ledger | As on the escrow page |
| Delivery | Status, pickup and drop-off GPS and times, pickup, drop-off and arrival photos (15-minute links), "Cancel delivery" |
| Pickup judgement | Section 13.4 |
| Drop-off check-in | Section 13.4. Only for an order the drop-off judgement covers (stamped at pickup with `dropoffClassification` on, off everywhere today) |
| Handoff conduct | Each party's conduct stamp: steps taken out of steps offered, whether the order counts and why not. Written when the order settles. Rules: chapter 08. |
| Timeline | Order, delivery and escrow events in time order with actor, from and to state, GPS, Telebirr reference, IP address and detail. Admin reasons appear here as the detail. |

Sources: server/src/Functions/AdminFunction.cs (HandleGetTransactionAsync, BuildTimeline, PickupEvidenceAsync), server/src/Helpers/DropoffJudgement.cs (EvidenceOf), admin/src/pages/TransactionDetailPage.tsx, admin/src/components/transactions/TransactionTimeline.tsx, ConductCard.tsx, DropoffEvidenceCard.tsx

### 13.3 Change commission

Shown only while the order has no escrow and its status is `created` or `pending_payment`.

1. Press "Change commission". The card shows the current rate, commission and total.
2. Type the new rate in percent (0 to 20, at most 2 decimals, for example 2.5) and a reason (10 to 500 characters). The console previews the new commission and total: commission = crop cost × rate, rounded to the santim; total = crop cost + transport cost + commission.
3. Press "Review", then "Yes, change it".

The buyer is told in the app inbox and by a push message, and pays the new total. Crop and transport costs do not change. Endpoint: `POST /admin/orders/{orderId}/commission` (rate sent as a fraction, 0 to 0.20, at most 4 decimals).

Worked example: crop cost 10,000 Birr, transport 1,200 Birr, rate changed from 3% to 2.5%. Commission goes from 300.00 to 250.00 Birr; the order total from 11,500.00 to 11,450.00 Birr.

| Code | Meaning |
|---|---|
| `COMMISSION_CHANGE_INVALID` | Rate or reason out of range |
| `COMMISSION_CHANGE_NOT_ALLOWED` | No longer unpaid, a payment is on its way, or the rate is already that |
| `COMMISSION_CHANGE_CHANGED` | The order changed since the page loaded |

Chapter 06 (Payments and commission) has the full rule.

Sources: admin/src/components/transactions/ChangeCommission.tsx, admin/src/lib/commission.ts (COMMISSION_EDITABLE_STATUSES, MAX_COMMISSION_PERCENT, previewCommission), server/src/Functions/AdminFunction.CommissionChange.cs

### 13.4 Cancel delivery, re-open pickup, re-open no-show

Cancel delivery (shown when the delivery is `pickedUp` or `inTransit`):

- If the escrow still holds the money (any status other than `completed`, `cancelled` or `refunded`), the console only explains: decide the money first, through a dispute verdict (which cancels the delivery itself) or the override refund, which is "API only for now".
- Otherwise type a reason (10 to 500), "Review", confirm "Cancel this delivery? This cannot be undone." Only the delivery is cancelled: no money moves, the order keeps its status, and the order cannot get a new delivery afterwards. The buyer, the farmer and the trucker get the notification "Delivery cancelled". Endpoint: `POST /admin/deliveries/{id}/cancel`.
- Codes: `DELIVERY_ADMIN_CANCEL_INVALID` (reason), `DELIVERY_ADMIN_CANCEL_NOT_ALLOWED` (not on the road, the order says the goods arrived, or, with the order missing, nothing shows the payment is settled), `DELIVERY_ADMIN_CANCEL_MONEY_HELD`, `DELIVERY_ADMIN_CANCEL_CHANGED`, `ADMIN_018` delivery not found.
- A delivery whose order is missing (left by a `settle_as_is` verdict): the dispute page shows "The order of this delivery cannot be found, so the delivery is still open" and the same "Cancel delivery" under the dispute's details, a `pending` delivery too, once the dispute's escrow is settled. Its form says "Cancel this delivery whose order is missing". A `pending` one is cancelled without a notification (chapter 05, section 8.3).

Pickup judgement card: the judgement (Waiting for the pickup deadline, Picked up, The trucker did not show up, The farmer did not show up, The buyer did not come to collect, Both checked in nothing scanned, The arrival could not be measured), judged at, deadline, farm point, and each arrival check-in with its GPS fix, distance to the farm point (measured within 5 km), lateness, and the last re-open. A check-in whose fix the phone flagged as a mock location says "The phone flagged this fix as a mock location: kept, counted as not measured", so "The arrival could not be measured" shows its reason on the card (the same flag is the sender's `GPS_MOCKED` row in Fraud Review). A check-in whose fix was coarser than 1,000 m says "The fix was coarser than 1,000 m: kept, counted as not measured" (no Fraud Review row).

Drop-off check-in card (transaction page, and the dispute's Timeline tab): the trucker's "Arrival at the drop-off" check-in ("No check-in" when there is none, as on a `delivery_overdue` dispute) and, when one was kept, the "Attempt more than 5 km from every drop-off point", each with the same lines as a pickup check-in, the distance to the nearest drop-off point, and the mock location and coarse fix lines. A mocked or coarse drop-off check-in is never counted as measured, so the system does not confirm the delivery for a silent buyer and opens a `silent_buyer` dispute instead: the card tells you why.

On the transaction page the card also shows the "Drop-off deadline" (T8 as stored) and, once made, "Deadline extended" (by how many hours, from and to, and when). While the order can still be extended, "Extend the drop-off deadline" opens a form: the hours added (12, 24 or 48), what the trucker reported (10 to 500 characters), "Review", then "Yes, extend". It can be done once per order; no money moves and nobody is notified. The buyer's "not delivered" report opens only at the drop-off deadline, so it moves with the extension: tell the buyer by phone. Codes: `DROPOFF_EXTEND_INVALID`, `DROPOFF_EXTEND_NOT_ALLOWED` (extended already, T8 passed, the trucker checked in, or the order is off the road), `DROPOFF_EXTEND_CHANGED`. Endpoint: `POST /admin/orders/{orderId}/extend-dropoff` (chapter 04, section 15.6).

Re-open (after you reconciled what happened with the parties, for example a scan that reached the server late):

1. Press "Re-open the pickup" (or "Re-open the no-show" for a judged trucker no-show).
2. Choose what happened: "Back to pending with a new deadline" (24, 48 or 72 hours from now; the server takes 1 to 168) or "Handoff confirmed".
3. Type how you reconciled it (10 to 500), "Review", confirm.

No money moves. Back to pending, the trucker (or the buyer collecting) and the farmer get the notification "Pickup open again" with the new deadline; the buyer of a trip order gets it without a deadline. A no-show re-open also takes the trip booking back and excuses the trucker's NO_SHOW reputation event; the console then says what happened to that event. Other no-show judgements (farmer or buyer no-show) cannot be re-opened here. Endpoints: `POST /admin/orders/{orderId}/reopen-pickup`, `POST /admin/orders/{orderId}/reopen-no-show`. Codes: `PICKUP_REOPEN_INVALID`, `PICKUP_REOPEN_NOT_ALLOWED`, `PICKUP_REOPEN_CHANGED`, `PICKUP_REOPEN_MONEY_NOT_HELD`, `PICKUP_REOPEN_TRIP_UNAVAILABLE`. Rules: chapter 05 (Delivery).

Sources: admin/src/components/transactions/CancelDelivery.tsx, ReopenPickup.tsx, PickupEvidenceCard.tsx, CheckInEvidence.tsx, DropoffEvidenceCard.tsx, ExtendDropoff.tsx, admin/src/pages/DisputeDetailPage.tsx, admin/src/lib/deliveryCancel.ts (orphanDeliveryOf), admin/src/lib/pickup.ts (DEADLINE_HOURS, extensionHours), server/src/Functions/AdminFunction.DeliveryCancel.cs, AdminFunction.PickupReopen.cs, AdminFunction.NoShowReopen.cs, server/src/Helpers/PickupReopen.cs (MinDeadlineHours, MaxDeadlineHours)

---

## 14. Revenue

Endpoint: `GET /admin/analytics/revenue`. All-time. The server accepts a `period` value but only echoes it back; the page never sends one.

| Tile | Exactly what is computed |
|---|---|
| Total Commission | Sum of `commission` over every escrow row, any status |
| Total Volume | Sum of `amount` over every escrow row, any status |
| Transactions | Number of escrows with status `completed` (every leg paid) |
| Avg. Commission | Total Commission ÷ Transactions (0 when there are none) |

The average divides commission from all escrows by the count of completed escrows only, so it overstates the real average whenever refunded or open escrows exist.

Worked example: escrow A `completed`, amount 10,000, commission 300; escrow B `refunded`, amount 5,000, commission 150. Total Commission 450.00 Birr, Total Volume 15,000.00 Birr, Transactions 1, Avg. Commission 450.00 Birr. The commission actually kept is 300 Birr.

Sources: server/src/Functions/AdminFunction.cs (HandleRevenueAnalyticsAsync, ScanEscrowTotalsAsync), admin/src/pages/RevenuePage.tsx

---

## 15. Analytics

Endpoint: `GET /admin/analytics/transactions`. All-time; `period` is echoed only.

| Tile or bar | Computed as |
|---|---|
| Total Transactions | Every escrow row |
| Completed | Escrows with status `completed` |
| Pending | Escrows with status `escrowed` |
| Disputed (bar) | Escrows with status `disputed` |
| Refunded (bar) | Escrows with status `refunded` |
| Total Volume | Sum of `amount` over every escrow (shown as a plain number, no currency format) |

The "Status Breakdown" chart shows only the four statuses above. Escrows that are `initiated`, `released`, `held`, `dispute_resolved` or `cancelled` are in the total but in no bar, so the bars do not add up to the total.

Sources: server/src/Functions/AdminFunction.cs (HandleTransactionAnalyticsAsync), admin/src/pages/AnalyticsPage.tsx

---

## 16. Audit Log

Endpoints: `GET /admin/audit` (the cross-entity transaction-audit feed) and `GET /admin/escrows/all/audit` (the escrow-audit feed). The page merges both and sorts newest first.

| Column | Meaning |
|---|---|
| Type | Order, Delivery, Escrow, Outcome, or the raw entity type (user, fraud, listing_report and so on) |
| Action | The action in words |
| Actor | User id, admin id or system actor |
| Target | First 16 characters of the entity id |
| IP | Caller IP when recorded |
| Details | From state and to state in words |
| Timestamp | When it happened; for an outcome label, when the admin decided |

What is logged: order and delivery lifecycle events, every escrow state change, and every admin action (user suspend, unsuspend, verify, role change; fraud approve, reject, whitelist; dispute verdicts and dispositions; manual payout record, claim, release, refused duplicate, reference correction; manual refunds; listing report decisions; reputation actions and decisions; delivery cancel; pickup re-open; commission change; each read of dispute messages; outcome labels). Profile edits appear without their old and new names; those are on the user page only.

Stored fields per row: audit id, transaction id, entity type and id, action, from and to state, actor, actor role, IP address, correlation id, timestamp, metadata. The page does not show metadata, correlation id or actor role. Reasons that admins typed are in metadata; read them in the transaction timeline (section 13.2).

Limits:

- Each feed returns at most 100 rows, so the page shows at most 200.
- Each feed is built from a scan that stops after about 2,000 rows and then sorts. Once a table holds more than that, the "newest" rows are only the newest of the rows the scan happened to read, and a recent entry can be missing. For one order, the transaction timeline is complete.
- The search box filters the loaded rows only, on every column including the labels.
- There are no date or type filters.

Retention: neither audit table has a time-to-live. The code only appends rows and never deletes them, so audit rows are kept indefinitely.

Sources: admin/src/pages/AuditLogPage.tsx, server/src/Functions/AdminFunction.cs (HandleAuditLogAsync, MapToTransactionAuditEntry, ShownTimestamp, HandleEscrowAuditAsync), server/src/Data/TransactionAuditRepository.cs (GetRecentAsync, MaxScanItems), server/src/Data/EscrowAuditRepository.cs (GetRecentAcrossEscrowsAsync, MaxScanItems), infra/lib/stacks/database-stack.ts (TransactionAuditTable, EscrowAuditTable)

---

## 17. System Health

Endpoint: `GET /admin/health/overview`.

| Tile | Source |
|---|---|
| Status | "Healthy" when every configured table among users, escrows, orders, crops and trips answers `ACTIVE`; otherwise "Degraded". The server never sends "Down". |
| Region | The AWS region the admin Lambda runs in (eu-north-1 for dev, me-south-1 for staging and prod) |
| Active Tables | How many of those five tables are `ACTIVE` (at most 5) |
| Uptime | Always "N/A" |

This page does not show Lambda errors, API latency, alarms or cron runs. Those are in CloudWatch; chapter 13 (Operations) explains where to look.

Sources: server/src/Functions/AdminFunction.cs (HandleHealthOverviewAsync), admin/src/pages/SystemHealthPage.tsx, infra/lib/config/environments.ts

---

## 18. Compliance

Endpoint: `GET /admin/compliance/summary`. All-time, ETB.

| Line | Computed as |
|---|---|
| Total Transactions | Every escrow row |
| Total Volume | Sum of `amount` over every escrow |
| Open Disputes | Escrows with status `disputed` |
| Resolved Disputes | Escrows with status `dispute_resolved` right now |
| KYC Tracker: Verified | Users whose `faydaVerified` is `true` |
| KYC Tracker: Unverified | Users whose `faydaVerified` is stored as `false` |

"Resolved Disputes" counts verdicts recorded and not yet settled. Once the sweep settles a verdict, the escrow moves to released, refunded or completed and leaves this count, so the number goes down over time. Users with no `faydaVerified` field are in neither KYC line, so Verified plus Unverified can be less than the user total. The page shows no NBE limits, although the code describes the endpoint as "NBE compliance".

Sources: server/src/Functions/AdminFunction.cs (HandleComplianceSummaryAsync, ScanCountWithBoolFilterAsync), admin/src/pages/CompliancePage.tsx

---

## 19. Common tasks

### 19.1 Suspend a user

1. Open the user's page (from a Fraud Review, Listing Reports or Reputation Appeals link, or `/users/{userId}`).
2. Check the role and any current suspend reason.
3. Press "Suspend". There is no confirmation and no reason field.
4. The status becomes Suspended. The account is disabled in Cognito and its sessions end within 15 minutes.
5. Check the Audit Log for `User suspended (admin)` with your id.
6. If the suspension is for fraud, use Fraud Review's "Reject" on a signal instead, so the reason is `fraud_confirmed` and the settlement sweep holds the user's escrows as confirmed fraud.
7. To undo, press "Activate". That also clears the suspend reason.

### 19.2 Review a fraud signal

1. Fraud Review, "To review". Find the user group.
2. Read the risk score, the AI advice (as advice only) and each signal. Use "Transaction timeline" to see the order.
3. Decide per signal: "Approve" (false alarm, stops counting), "Whitelist" (soft signal, user is trusted for 30 days), or "Reject" then "Reject and suspend" (fraud confirmed).
4. After a reject, read the open escrows list in the result. Nothing is held yet; each will be held when the sweep reaches it. Check the "Held escrows" tab later.
5. Chapter 09 (Fraud) explains the score and the tiers.

### 19.3 Resolve a dispute

1. Disputes, "Open disputes". Open the dispute by its escrow id (avoid the quick buttons in the list: they send the verdict with no confirmation).
2. Read the Timeline, Trip trail and Photos. Open Messages only if needed (each read is audited).
3. In "Decide", press "Farmer Wins", "Buyer Wins", or "Decide per leg" and fill in the split with a reason.
4. If the console asks "The order cannot follow this verdict as it is", choose a disposition and give a reason.
5. Wait for "Verdict saved." The sweep settles within the hour. Check the "Awaiting settlement" tab and then the transaction timeline.
6. If the payout ends in Manual Payouts, finish it there (19.4).

### 19.4 Record a manual payout

1. Manual Payouts. Start with rows marked "Over 24 h".
2. Read the warnings in the Escrow status column. Do not pay a row that says the payout goes against the verdict.
3. Press "Claim". You hold the leg for 30 minutes.
4. For "Gateway returned no reference" or "Gateway outcome unknown", search the Telebirr portal first and pay only if the payment is not there.
5. Pay the exact amount to the shown phone number in the portal.
6. Type the portal transaction ID, press "Mark as paid" (or "Record reference"), confirm.
7. If you cannot finish, press "Release claim" so another admin can take it.

### 19.5 Handle an unapplied payment

1. Unapplied Payments. Skip rows that say "Do not refund it yet".
2. Read why it was not applied and the captured amount.
3. Refund the payment in the Telebirr portal.
4. Fill in the refund transaction ID, amount, payment order ID if asked, and a reason. Press "Record refund", confirm.
5. On `ESCROW_045`, record the refund in Manual Payouts instead.

### 19.6 Review a listing report

1. Listing Reports, "Open".
2. Read the listing as it is now and each report.
3. If nothing is wrong, add an optional note and press "Dismiss".
4. If the owner broke the rules, open the owner's page, suspend them (19.1), then come back and press "Mark actioned" with a note. The listing itself is not hidden by either button.

### 19.7 Decide a reputation appeal

1. Reputation Appeals. "Appeals" for party appeals, "Overdue delivery reviews" for restricted truckers.
2. Read the event, the text and the photo (links last 10 minutes).
3. Press "Accept and excuse" or "Uphold the penalty" and write the note the account holder will read.
4. On an overdue delivery review, an uphold can set the restriction end; empty means 14 days.
5. While `reputationPenalties` is off (every environment today), these buttons answer "switched off".

### 19.8 Find why an order is stuck

1. Stuck Orders. Check both tabs. The reason column says which step stopped.
2. Open the order. Read the Parties card (deadlines, answers, admin queue reason, transport failure), the Payment and Escrow card, the Delivery card, the Pickup judgement and the Timeline.
3. Match the last timeline event to the reason. Chapters 04 (Orders) and 05 (Delivery) give the next step for each reason.
4. Act with the actions on that page (re-open pickup, cancel delivery) or, if the money is involved, through Disputes, Fraud Review or Manual Payouts.
5. If none fits (for example the order needs a status change no button makes), call the developer (section 20).

### 19.9 Look up a transaction end to end

1. Transactions. Search by order id, buyer name or farmer name (exact capitals).
2. Open the order. The page joins the order, the escrow, the delivery and both audit trails.
3. For the money detail, open the escrow at `/escrows/escrow-order-{orderId}` to see its ledger, audit trail and manual payout legs.
4. If a dispute exists, open it from Disputes for the evidence tabs.
5. For the parties, use their user pages (reputation, profile history).

Sources: the pages and server handlers cited in sections 3 to 18

---

## 20. What the console cannot do

Call the developer for these. Some have an API route with no button; most have no route at all.

| Need | Status |
|---|---|
| Change a user's role | API only (`change_role`); no button |
| Refund or release an escrow that is not held, disputed or a double payment ("override refund") | API only (`/escrow/refund` or `/escrow/release` with `admin_override`); no button |
| Search escrows | The search box does nothing |
| Find any user by search | Searches only 20 scanned rows |
| Force a sign-out without suspending | No route |
| Edit a user's name, phone, woreda or Fayda data; un-verify | No route |
| Create, reset or remove admin accounts; reset passwords | No route (Cognito, by an operator) |
| Delete or restore an account | No admin route |
| Hide, edit or delete a crop listing or trip | No route |
| Cancel an order, or change an order's status | No route (only commission, delivery cancel and pickup re-open) |
| Take an order out of the admin queue | Stuck Orders is read only |
| Change a recorded dispute verdict or split | Refused (`ADMIN_010`) |
| Pay through Telebirr | Payments are made in the merchant portal; the console only records them |
| Message or notify a user | No route |
| Date ranges, exports or per-period revenue | No route (`period` is ignored) |
| See Lambda errors, alarms, cron runs | Not in the console; CloudWatch (chapter 13) |
| Turn feature flags on or off (for example `reputationPenalties`) | Infrastructure config only |
| See the full audit history | The Audit Log is capped (section 16); per-order timelines are complete |

Sources: server/src/Functions/AdminFunction.cs (FunctionHandler route table), admin/src/App.tsx, admin/src/i18n/en.json (cancelDelivery.moneyFirst)

---

## 21. Admin FAQ and troubleshooting

**The console sent me back to the Login page in the middle of work.** The ID token lasts 15 minutes and the console does not renew it while a page stays open. A request with an expired token gets 401 and the console signs you out. Reload the page before long tasks.

**I typed in the Escrows search and nothing changed.** The server ignores that search. Find the escrow through Transactions or type `/escrows/escrow-order-{orderId}`.

**The Users search does not find a user I know exists.** One request searches at most 2,000 users; choose "Load more" to keep searching. Or use a link from another page or `/users/{userId}`.

**I suspended a user but they still use the app.** Tokens already issued work for up to 15 minutes. If it lasts longer, the Cognito step may have failed; the page does not show that note. Ask the developer to check `ADMIN_ACCOUNT_CONTROL_FAILED`.

**Why is the suspend reason "Fraud confirmed" when I suspended for something else?** A Fraud Review reject set it earlier, and a free-text reason never replaces it. Activate, then suspend again if needed.

**Why is Total Revenue higher than what we earned?** It sums commission over every escrow, including refunded and open ones (section 3).

**Why did Resolved Disputes on Compliance go down?** It counts verdicts not yet settled. Settled verdicts leave the count.

**I pressed Farmer Wins or Buyer Wins by mistake.** The verdict is recorded at once and cannot be changed from the console. The sweep settles within the hour. Call the developer immediately.

**There is no transaction ID field on a manual payout.** Claim the leg first. If the row says "Payee cannot be paid yet" or "Another admin is paying this", you cannot record it now.

**The Audit Log does not show something that just happened.** The feed is capped (section 16). Open the order's transaction timeline instead.

**A status reads like `escrows.completed`.** A missing label in the Escrows list. The status is `completed`.

**Every reputation button says it is switched off.** `reputationPenalties` is false in dev, staging and prod.

**The Analytics bars do not add up to Total Transactions.** Only four statuses have bars (section 15).

Sources: as cited in the sections referenced

---

## 22. Manual

The last item of the left menu. It shows this manual inside the console: the contents page, chapters 01 to 13, then the two API pages (the endpoint tables and the sync operations). `/manual` opens the contents page; `/manual/{page}` opens one page, for example `/manual/04-orders`.

Endpoint: `GET /admin/manual/{slug}`. The slug `index` answers the list of pages in reading order; any other slug answers that page as markdown.

| Part | Behaviour |
|---|---|
| Chapters list | Every page by its first heading, in reading order. The open page is marked. On a narrow screen the list is one row that scrolls sideways. |
| Page | The markdown rendered with headings, tables, lists and code. A wide table scrolls sideways inside its own box. |
| Links between chapters | Open inside the console, at the heading the link names when it has one |
| Links to the API pages | Open the endpoint tables or the sync operations page |
| Web links | Open in a new tab |
| Links to files the console does not serve (source code, the OpenAPI file) | Shown as plain text |

Things to know:

- **Who can read it.** A signed-in admin in the `admin` group. The manual describes fraud rules, thresholds and security limits, and the console is a public website, so the text is not part of the console's own files. It is read from the server after sign-in. Anyone outside the admin group gets 403 `ADMIN_001`.
- **Language.** The manual is English only. In Amharic and Afan Oromo the page labels are translated and a line under the title says the manual is in English.
- **When it changes.** The text is built into the server from `docs/manual` and changes only with a server deploy. After editing a chapter, a developer runs `npm run build:admin-manual` in `docs/manual`; a server test fails while the built copy is out of date. The console keeps a page it has read for an hour, so reload the browser tab after a deploy.
- **No record.** Reading the manual reads no table and writes no audit row.

| Error | Meaning |
|---|---|
| "There is no such chapter in the manual." (404 `ADMIN_022`) | The address names a page that does not exist. Use "Back to the contents". |
| "The manual could not be loaded. Reload the page." | The list of pages could not be read |
| "This chapter could not be loaded. Reload the page." | The page could not be read |

Sources: admin/src/pages/ManualPage.tsx, admin/src/lib/manual.ts (resolveManualLink, headingSlug, rehypeHeadingIds), admin/src/hooks/useQuery.ts (useManualChapters, useManualChapter, MANUAL_STALE_MS), admin/src/components/layout/Sidebar.tsx, admin/src/i18n/en.json (manual.*), server/src/Functions/AdminFunction.Manual.cs (HandleManualChapter), server/src/Generated/AdminManualContent.g.cs, docs/manual/scripts/gen-admin-manual.mjs, infra/lib/stacks/api-stack.ts (adminGetPaths)
