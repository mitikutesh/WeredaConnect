# Lite admin guide

What this chapter covers: the admin console as a Lite build shows it. Which pages exist, what you can do on each, how reports and fraud holds work when there is no money, and what is hidden.

The [administrator manual](../admin/index.md) describes the full app. The pages that stay in Lite work as chapter [12 Admin console guide](../admin/12-admin-console-guide.md) says, with the differences listed here. Signing in is unchanged: see section 1 of that chapter.

---

## 1. What Lite changes for an administrator

Lite has no Fayda check, no escrow, no payments, no deliveries and no disputes. Farmers list crops, truckers list trips, buyers see all of both, then call, chat or send a request. A request is an order row with no money.

For you this means:

- **No money work.** There is no escrow to release or refund, no payout to record, no dispute to judge and no payment to match. Those pages are not in the console.
- **Moderation is the job.** You review reports about listings and about people, review fraud signals, and suspend accounts that break the rules.
- **Nobody's identity is checked.** An account proves only that someone received an SMS code on a phone number. On the dev environment not even that: no SMS is sent and the code `123456` is accepted.
- **You cannot settle a deal.** The platform held no money and saw no handover. If two users disagree about a deal, the console has no tool for it. You can act on the accounts (suspend) and on the reports.

A console is a Lite console when it was built with `VITE_LITE=true`. The deploy workflow sets it for the dev environment on the `release/lite` branch.

Sources: admin/src/lib/lite.ts (isLite), .github/workflows/deploy-admin.yml, specs/contracts/lite-mode.md

---

## 2. The pages of a Lite console

| Page | In Lite | Notes |
|---|---|---|
| Dashboard | Yes | Counts of people, listings, requests and fraud signals. No money tiles. Section 3. |
| Fraud Review | Yes | Two tabs, "To review" and "Reviewed". No "Held escrows" tab. Section 6. |
| Listing Reports | Yes | Also holds reports about users. Section 5. |
| Users, User Detail | Yes | No "Verify" button, no transaction history card. Section 4. |
| Audit Log | Yes | The transaction-audit feed only. Section 8. |
| System Health | Yes | Unchanged. |
| Escrows, Disputes, Manual Payouts, Stuck Orders, Unapplied Payments | Hidden | No money, no disputes, no deliveries. |
| Reputation Appeals | Hidden | Lite writes no reputation events, so there is nothing to appeal. Section 7. |
| Transactions, Revenue, Analytics, Compliance | Hidden | They report on payments and escrows. |
| Manual | Hidden | It would show the full-app manual. Read this guide in the repository instead. |

A hidden page is not in the side menu and has no route. If you type its address, for example `/escrows`, the console opens the Dashboard, as it does for any unknown address.

Hiding is done in the console only. The server does not serve the money routes in Lite (they answer `404`), and it still serves some others, such as the manual and the reputation routes, with nothing new behind them.

Sources: admin/src/lib/lite.ts (LITE_HIDDEN_PATHS), admin/src/App.tsx (AppRoutes), admin/src/components/layout/Sidebar.tsx

---

## 3. Dashboard

Seven tiles, from the same statistics call as the full Dashboard:

| Tile | Meaning |
|---|---|
| Users | All user accounts |
| Farmers, Truckers, Buyers | Accounts per role |
| Active Listings | Crop listings buyers can act on |
| Requests | All order rows. In Lite an order is a request. Orders made earlier in the full app are counted too. |
| Fraud Signals to Review | Signals waiting in Fraud Review |

There are no escrow, revenue or dispute tiles and no "Escrows Under Review" tile.

Sources: admin/src/pages/DashboardPage.tsx

---

## 4. Users

The Users list and the User Detail page work as in chapter 12, sections 12.1 to 12.4, with these differences:

- **No "Verify" button.** In the full app it sets the Fayda flag by hand. Lite has no Fayda.
- **No "Transaction History" card.**
- The reputation panel is still shown. Lite writes no reputation events, so it shows only what the full app stored before.
- The search box on the Users list ignores case and matches the name, the phone (with or without the leading 0, so `0900100003` finds `+251900100003`) or a whole user id. The list has a "Load more" button while users remain. A search can show "No match among the users read so far. Load more to keep searching.": press "Load more" until the button is gone before you conclude the user does not exist.

What you can do to an account:

| Action | Button | What happens |
|---|---|---|
| Suspend | "Suspend" (red) | The account is disabled and signed out everywhere. Tokens already issued stop working within 15 minutes. |
| Activate | "Activate" (green, shown while suspended) | The account can sign in again, and the listings hidden by the suspension come back. |

What a suspension does in Lite:

- The user cannot sign in, so they cannot list, message or send requests.
- The user's active crops and trips leave the buyers' browse and the matches in the same request. They come back when you press "Activate". Nothing is deleted. A buyer who already holds the link to one of them can still open its page.
- Buyers can no longer get the user's phone number: a reveal on a suspended owner's listing answers as if the listing did not exist.
- A new request to a suspended farmer is refused, and so is a buyer's first message on one of the user's crops or trips ("This listing is no longer available.").
- Chats that already exist and requests already sent go on. The suspension does not remove the user's requests or messages. Open requests stay open until someone cancels them or they expire (7 days unanswered, 14 days accepted and not completed).
- If the answer says the listings could not be hidden ("The account was updated, but this user's listings could not be hidden or shown. Try again."), the account is suspended but the listings are still up. Press "Try again" in that warning, or "Hide listings again" on the page of the suspended user. Both send the suspension once more without ending it. Nothing retries on its own. The same warning after "Activate" means the listings are still hidden: press "Try again".

Accounts registered in Lite have empty Fayda fields. That is expected.

A user can delete their own account in the app. In Lite no request blocks the deletion: open requests are cancelled with the reason `account_deleted`. An older order of the full app on which money was taken still blocks it. The console has no button to delete an account.

Sources: admin/src/pages/UserDetailPage.tsx, admin/src/pages/UsersPage.tsx, admin/src/i18n/en.json (users.*), specs/contracts/lite-mode.md (sections 1, 2, 7 and 8)

---

## 5. Listing Reports (listings and users)

The page and its three tabs (Open, Dismissed, Actioned) work as in chapter 12, section 10. Lite adds a second kind of report to the same queue.

### 5.1 The two kinds of report

| Kind | Who sends it | Where in the app | What the group shows |
|---|---|---|---|
| Crop listing or Trip | A buyer | "Report this listing" on the listing or trip page | The listing as it is now, its owner, each report |
| User report | Any role | "Report user" in the menu of a chat | "User report", the reported user with a link to their page, each report |

A user report is accepted only about someone who has sent the reporter a message or a request. So every user report comes from a person the reported user chose to contact, or who contacted them through a listing.

The reasons are the same for both kinds: Wrong or misleading, Looks like a scam, Offensive, Other. The reason "Phone number or contact" is not offered in the Lite app, because phone numbers are allowed in Lite. You may still see it on reports made before Lite.

A reporter can send at most 10 reports a day, listings and users together. The reported person never sees who reported them.

### 5.2 Deciding a report

On the Open tab you may write a note for the audit log, then press "Dismiss" or "Mark actioned". As in the full app:

- Every open report of that listing, or about that user, gets the decision together.
- "Dismiss" and "Mark actioned" change the reports only. They do not hide a listing and do not touch the user.
- To act on a person, open their user page first and suspend them, then mark the reports actioned.

Lite adds a third button, "Take listing down". It is shown on an open group about a crop that is not deleted or a trip that is still open, never on a user report.

- It asks first: "Take this listing down? Buyers will no longer see it, and its reports will be marked actioned. The owner cannot put it back; they can post a new listing."
- After you confirm, the crop is deleted or the trip is cancelled, so it leaves browse, detail, match and reveal, and the open reports of that listing are marked actioned in the same step. Your note goes to the audit log (`listing_taken_down`).
- The owner is not told and their account is not touched. Suspending stays on the user page.
- `409 ADMIN_023`, nothing changed and no report decided: the crop is held by an order of the full app, or the trip is booked or on the road.
- If the listing was already off the market, the reports are still marked actioned and the console says so.
- You cannot undo a takedown, and neither can the owner.

### 5.3 Reviewing a user report, step by step

1. Open Listing Reports, tab Open. Find the group marked "User report".
2. Read the reasons and how many different people reported this user. Open the reported user's page from the link.
3. On the user page, look at the role, the join date and the profile history. Open Fraud Review in another tab and check whether the same user has signals.
4. You cannot read the chat between two users in Lite. The console shows chat messages only inside a dispute, and Lite has no disputes. Decide from the pattern: several reporters, fraud signals, a very new account.
5. If the account should stop: press "Suspend" on the user page, then come back and press "Mark actioned" with a note.
6. If not: press "Dismiss" with a note.

A user who is bothered by someone can also block them in the app. A block is the user's own tool: it is not shown in the console and needs no decision from you.

Sources: admin/src/pages/ListingReportsPage.tsx (canTakeDown), admin/src/i18n/en.json (listingReports.takeDown*), specs/contracts/lite-mode.md (section 5), server/src/Functions/AdminFunction.ListingReports.cs, server/src/Functions/SyncFunction.Lite.cs (user reports), server/src/Helpers/ListingReportRules.cs (DailyLimit), mobile/lib/features/listing_report/presentation/report_listing_sheet.dart

---

## 6. Fraud Review and account holds

### 6.1 What still runs

The signals, the risk score and the tiers are explained in chapter [09 Fraud detection and review](../admin/09-fraud-detection-and-review.md). In Lite:

| Part | In Lite |
|---|---|
| Listing, velocity, price, role probing and listing-report rules | Still run and still write signals |
| KYC and Fayda rules, payer and payment rules | Quiet. There is no Fayda and no payment. |
| Settlement holds, the payout gate, held escrows | Do not exist. There is no escrow. |
| Risk score and tiers (Low, Medium, High, Critical) | Computed as before from the signals of the last 30 days |

### 6.2 What a Critical tier blocks in Lite

A user whose tier is Critical (a score of 100 or more from the rules) is held. Nothing is frozen, because there is no money. The hold stops new activity:

| The user tries to | Result |
|---|---|
| Create a crop listing or a trip | Refused |
| Send a request | Refused |
| Get a phone number from a listing (buyer) | Refused. No daily quota is used and no audit row is written. |
| Open a new chat about a listing (buyer) | Refused. Nothing is stored. |
| Write in a chat that already exists, or in a request's chat | Allowed |
| Sign in, read, accept or decline a request, rate, edit the profile | Allowed |

The user sees "Your account is under review, so this action is paused. Contact support." The error code is `FRAUD_ACCOUNT_HELD`.

The hold is not a switch on the account. It is the score. It ends when the score falls below 100.

### 6.3 The page

Two tabs: "To review" and "Reviewed". Signals are grouped by user with the risk score and tier, as in chapter 12, section 9.1. Differences in Lite:

- There is no "Held escrows" tab.
- A signal row has no link to a transaction timeline. Only users are linked.
- After a reject, the result names the suspended user and lists no escrows.

| Action | Effect |
|---|---|
| Approve | The signal is marked reviewed and no longer counts toward the user's score. |
| Reject | Asks first. The user is suspended with the reason "Fraud confirmed in Fraud Review" and signed out, and their listings are hidden as in section 4. The signal keeps counting. If the result says "The user's listings could not be hidden. Open the user page and choose Hide listings again.", do that. |
| Whitelist | Offered on soft signals only. The signal stops counting, and the user's soft signals do not count until the date shown (30 days by default). |

### 6.4 Clearing a hold, step by step

Use this when a user, or a shared test user, is stuck on "Your account is under review".

1. Open Fraud Review, tab "To review". Find the user. The heading shows "Risk score" and "Critical".
2. Read each signal: its type, when it was first seen, and which entity it names.
3. For each signal that is not fraud (a test, a mistake, a rule that fired on normal use), press "Approve". For a soft signal that will keep firing on honest use, "Whitelist" is the better choice.
4. Reload the page. The hold is gone once the tier shown is no longer Critical. You do not need to approve every signal, only enough to bring the score under 100.
5. If the signals are real, do not clear them. Press "Reject" on one to suspend the account.

If the heading says "Too many signals to read in full, so this user counts as critical", the user has more signal rows in the last 30 days than the server reads at once. Approving does not help in this case, because an approved row is still a row that is read. The hold ends by itself when enough rows are older than 30 days. If it must end sooner, ask a developer.

### 6.5 The AI advice box

On dev an hourly job asks an AI model to read a redacted timeline of each user the rules put at High or Critical, and writes its advice as one signal. It is advice only and never makes a user Critical. It is explained in chapter 09, section 8. It still runs on the Lite dev environment.

Sources: admin/src/pages/FraudReviewPage.tsx, admin/src/i18n/en.json (fraud.*), specs/contracts/lite-mode.md (section 7), server/src/Functions/SyncFunction.Lite.cs (HandleContactRevealAsync), infra/lib/config/environments.ts (aiReviewEnabled)

---

## 7. Reputation and appeals

The Reputation Appeals page is hidden in Lite.

Lite writes no reputation event at all: no penalty points, no clean-delivery credit, no conduct stamp. The reason is in the contract: a completed request moves no money, so two accounts could trade completions for credit. With no events there is nothing for a user to appeal.

What is left of reputation in Lite:

- The reputation panel on the user page, showing what was stored before Lite.
- An owner who is restricted (this needs the `reputationPenalties` flag, as in the full app) cannot receive requests, and buyers cannot get their phone number.

Ratings are separate from reputation and do work in Lite: on a completed request the buyer rates the farmer and the farmer rates the buyer. Truckers are not rated. The console has no page for ratings.

Sources: admin/src/lib/lite.ts, specs/contracts/lite-mode.md (sections 2 and 7), server/src/Functions/OrderCronFunction.cs (LiteReputationQuiet)

---

## 8. Audit Log

The page works as in chapter 12, section 16, with one difference: in Lite it reads the transaction-audit feed only. The escrow-audit feed is not asked for, because the server has no escrow routes. So the page shows at most 100 rows.

What you find there in Lite:

| Rows | Written when |
|---|---|
| Request (order) events | A request is created, accepted, declined, completed, cancelled or expired |
| `contact_revealed` | A buyer was given a phone number. The row holds the buyer, the listing type and id, and the owner. It never holds the phone number. |
| Admin actions | User suspend and activate; fraud approve, reject and whitelist; listing report decisions; listing takedowns (`listing_taken_down`) |
| Account deletions and profile edits | As in the full app |

Use the search box to find one user's or one listing's rows among the loaded ones. The limits of chapter 12, section 16 apply: the feed is built from a scan of about 2,000 rows, so on a busy table a recent row can be missing, and there are no date filters.

To see who asked for a given person's number, search the loaded rows for the owner's user id and look for `contact_revealed`.

Sources: admin/src/pages/AuditLogPage.tsx, server/src/Functions/SyncFunction.Lite.cs (ContactRevealedAction)

---

## 9. The limits the server applies in Lite

You cannot change these in the console. They are here so that you can answer a user who asks why something was refused.

| Limit | Value | What the user sees |
|---|---|---|
| Phone numbers a buyer can get | 30 different listings per UTC day | "You have seen the most phone numbers allowed for today." |
| New listing chats a buyer can open | 20 per UTC day | "You have sent the most messages allowed for today." |
| Messages one user can send | 200 per UTC day | The same message |
| Requests a buyer can send | 20 per UTC day | "You have sent 20 requests today, the most allowed." |
| Reports one user can send | 10 per day | The report is refused |
| Ratings one user can give | 10 per UTC day (`RATINGS_DAILY_CAP`) | "You have reached today's limit of ratings. Your rating was not saved. Try again tomorrow." |
| SMS the server sends (codes, resets, new-device notice) | 500 per UTC day (`SMS_DAILY_CAP`; `0` sends none) | Nothing: the code does not arrive. See below |
| Users one account can block | 200 | |
| Registrations from one IP address | 30 per hour | |
| A request the farmer does not answer | Cancelled after 7 days | "This request ended because the farmer did not answer in 7 days." |
| An accepted request nobody completes or cancels | Cancelled after 14 days | "This request was closed because nobody marked it as completed in 14 days." |

The two expiries are done by the hourly order job.

The SMS limit is one counter for everybody: registration codes, resent codes, password reset codes and the new-device notice together. A password reset counts only when the number belongs to a registered user, so requests for made-up numbers use none of it. It does not count the sign-in codes Cognito sends for two-step sign-in (the admin console, and users who turned it on in production): Cognito sends those itself.

When the limit is reached no SMS leaves until 00:00 UTC (03:00 in Ethiopia). The app shows no error, because the answers are the same as when an SMS fails: the account is created and waits for its code, and "forgot password" says a code was sent if the number is registered. So for the rest of that day nobody can finish a registration or reset a password by SMS.

Know the trade-off. The limit is shared, so anyone who causes real SMS to be sent (many registrations with new numbers, many resets for real numbers) can use it up for everybody. It is there to bound the SMS bill, and the price is that outage. What you do:

1. Watch for the log text `SMS_DAILY_CAP_REACHED` in the logs of the register, verify-otp, login and password-reset functions. The server writes one error line per SMS it did not send. Where the Monitoring stack is deployed (staging and production of the full app) the alarm `sms-daily-cap-reached` fires on the first line. On dev and on the Lite stack that stack is not deployed, so search the logs.
2. Decide whether the sends were real sign-ups or abuse (the `OTP_RESENT` and `FORGOT_PASSWORD` security log lines carry the source IP).
3. To let SMS through again the same day, raise `SMS_DAILY_CAP` in `infra/lib/stacks/api-stack.ts` and redeploy. Otherwise tell users who report a missing code to ask for it again the next day.

`SMS_DAILY_CAP_UNCHECKED` in the same logs means the counter or the user lookup could not be read, and the SMS was not sent for that reason. On dev the registration and resend codes are never sent (`SMS_ENABLED=false`), so only password reset codes count there.

The ratings limit and the SMS limit are set per environment in the infrastructure code (`infra/lib/stacks/api-stack.ts`); changing one needs a deploy.

Sources: server/src/Functions/SyncFunction.Lite.cs (LiteDailyRevealLimit, LiteDailyNewConversationLimit, LiteDailyMessageLimit, LiteMaxBlockedUsers), server/src/Functions/RegisterFunction.cs (LiteIpMaxPerHour), server/src/Helpers/ListingReportRules.cs (DailyLimit), server/src/Helpers/RatingRules.cs (DefaultDailyCap), server/src/Functions/SyncFunction.RatingCap.cs, server/src/RateLimiting/SmsDailyCap.cs, server/src/Functions/PasswordResetFunction.cs, infra/lib/stacks/api-stack.ts (SMS_DAILY_CAP, RATINGS_DAILY_CAP), infra/lib/stacks/monitoring-stack.ts (SmsDailyCapReached), specs/contracts/lite-mode.md (sections 2 and 9)

---

## 10. What the Lite console cannot do

- Read the chat between two users.
- See or undo a user's block list.
- Cancel, complete or reopen a request.
- Take down a listing or a trip that nobody reported. Suspend the owner instead: that hides all their active listings until you activate the account.
- Restore a listing that was taken down. The owner posts a new one.
- Delete a user account.
- Give money back. The platform never held any.
- Verify a person's identity.

---

## 11. Orders of the full app

Lite on dev runs on the same tables as the full app did. Orders that the full app took money for are still there. Lite never moves such an order: users see it read-only as an "Older order", the expiry job skips it, and it still blocks deleting the listing and the account.

The Lite console has no page to look at those orders or their escrows. If one needs attention, it has to wait until dev runs the full app again (the runbook is `.ai/deployment.md`, "Going back to the full app on dev"), or a developer reads the tables.

Sources: specs/contracts/lite-mode.md (section 2, 1.1.1 and 1.1.2)
