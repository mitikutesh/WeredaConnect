# Administrator manual

This manual is for the people who run WeredaConnect. It explains how the platform behaves: the rules the server applies, the numbers behind them, what each user sees, and what an administrator can do about it. Every rule was taken from the code, and each section ends with the source files it came from.

This manual describes fraud rules, risk thresholds and security limits. Keep it inside the admin console and the repository. Do not publish it on a public site.

## Chapters

| Chapter | What it covers |
|---|---|
| [01 System overview](./01-system-overview.md) | Roles, who sees what, the marketplace flow end to end, the parts of the system, environments, glossary. |
| [02 Accounts and sign-in](./02-accounts-and-sign-in.md) | Registration, SMS codes, Fayda, login, lockout, tokens, password reset, offline sign-in, step-up before payment, account deletion, admin sign-in. |
| [03 Listings and matching](./03-listings-and-matching.md) | Crop listings, photos, trips, buyer intents, matching, listing guards, listing reports. |
| [04 Orders](./04-orders.md) | Order creation checks, statuses, commitments, transport, deadlines T1 to T9, cancellations, scheduled jobs, stuck orders. |
| [05 Delivery and live trip](./05-delivery-and-live-trip.md) | Deliveries, QR and typed handoff codes, check-ins, photos, location, live tracking, admin delivery tools. |
| [06 Payments, escrow and commission](./06-payments-escrow-and-commission.md) | What the buyer pays, how commission works, checkout, Telebirr, escrow statuses, payout timing and holds. |
| [07 Disputes, refunds and manual payouts](./07-disputes-refunds-and-manual-payouts.md) | Disputes and verdicts, refunds, manual payouts, unapplied payments, the ledger, audit. |
| [08 Ratings and reputation](./08-ratings-and-reputation.md) | Rating rules and the average, reputation points, tiers, restrictions, the repeat restriction signal, appeals, conduct rewards. |
| [09 Fraud detection and review](./09-fraud-detection-and-review.md) | Every fraud signal, the risk score, payout holds, Fraud Review actions, the AI advisory. |
| [10 Messaging and notifications](./10-messaging-and-notifications.md) | Chat rules, every notification event, device notifications, SMS. |
| [11 Offline and sync](./11-offline-and-sync.md) | What works offline, the sync queue, conflicts, local data security. |
| [12 Admin console guide](./12-admin-console-guide.md) | Every console page and action, common tasks step by step, what the console cannot do. |
| [13 Operations and configuration](./13-operations-and-configuration.md) | Feature flags per environment, parameters, scheduled jobs, tables, alarms, deployment. |

The endpoint details are in the [API reference](../api/).

## Feature flags

Many behaviours depend on a feature flag that is on in one environment and off in another. Each chapter says which flag applies and its value in dev, staging and prod. The complete table is in [chapter 13](./13-operations-and-configuration.md).

## When the manual and the code disagree

The code wins. If you find a difference, the manual needs fixing: open an issue or tell the developer.
