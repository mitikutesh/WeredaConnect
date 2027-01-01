# Boundary Contracts

## Purpose
This directory contains **API contracts** between modules (mobile, server, infra). Contracts define the shared interface so each scope can develop independently without breaking the other.

---

## Why Contracts Exist

The #1 source of cross-module conflicts: one agent changes an API while another assumes the old format. Contracts make the interface explicit and version-controlled.

---

## Rules

1. **Architect scope owns all contracts.** Only the Architect modifies files in this directory.
2. **Mobile and Backend read contracts, not each other's source.** When implementing an API call, reference the contract — not the other module's code.
3. **Propose changes via TASK.md.** If a contract needs updating, create a task tagged `@Architect` with the proposed change and rationale.
4. **Version bumps require both sides.** When a contract changes, both the Mobile and Backend tasks must reference the new version before implementation begins.
5. **Breaking changes need migration notes.** If a contract change breaks existing clients, document the migration path in the contract file itself.

---

## Contract Format

Each contract file follows this structure:

```markdown
# [Contract Name]

## Version
[semver, e.g., 1.0.0]

## Parties
[Which scopes use this contract]

## Request Format
[Schema or example]

## Response Format
[Schema or example]

## Error Codes
[Enumerated error responses]

## Invariants
[Rules that must always hold]

## Changelog
[Version history with dates]
```

---

## Current Contracts

| Contract | File | Version | Parties |
|----------|------|---------|---------|
| Sync Protocol | `sync-protocol.md` | 1.85.0 | Mobile, Backend |
| Authentication API | `auth-api.md` | 2.17.1 | Mobile, Backend, Infrastructure |
| User Entity (profile read and edit: `GET /user/profile`, the `/sync` `user` entity) | `user-entity.md` | 2.5.0 | Mobile, Web, Backend, Admin, Infrastructure |
| Rating API | `rating-api.md` | 1.9.0 | Mobile, Web, Backend, Infrastructure, Admin |
| Reputation API (penalty events, tiers, appeals, gates; events, aggregate, reads, appeal, gates and admin endpoints BUILT on the server; app BUILT behind the flags, ESC-31; the GCR-03 conduct stamp BUILT on the server, 1.9.0; the GCR-04 verified handoffs figure BUILT on the server behind `conductRewards`, 1.10.0; the `appeal_decided` notice and the replay-written admin audit row, 1.11.0; the verified figure on the admin read and the conduct stamps on the admin transaction view, GCR-07, 1.12.0; banked credit BUILT on the server behind `conductRewards`, GCR-10, 1.13.0; the repeat restriction signal BUILT on the server behind `reputationPenalties`, FUP-200, 1.14.0; the walked rating for an unstamped row on the reads and the rating rebuild on an admin role change, FUP-208 and FUP-196, 1.15.0; the refused lift writes the last lift's lost audit row, FUP-591, 1.16.0; the buyer's trip detail shows the trucker's rating and label, FUP-207, 1.16.2) | `reputation-api.md` | 1.16.2 | Mobile, Web, Backend, Admin, Infrastructure |
| Order Lifecycle (status levels & escrow semantics) | `order-lifecycle.md` | 2.35.0 | Mobile, Backend, Admin |
| Escrow Protocol (Telebirr escrow, payouts, disputes, money alarms) | `escrow-protocol.md` | 2.41.0 | Mobile, Web, Backend, Admin, Infrastructure, Telebirr Gateway |
| Delivery Verification API | `delivery-verification-api.md` | 2.31.0 | Mobile, Web, Backend, Infrastructure, Admin |
| Account Deletion | `account-deletion.md` | 1.8.2 | Mobile, Backend, Infrastructure, Admin |
| Crop Listing API | `crop-listing-api.md` | 1.20.0 | Mobile, Web, Backend, Infrastructure |
| Trip Listing API | `trip-listing-api.md` | 2.13.0 | Mobile, Backend |
| Buyer Match API | `match-api.md` | 1.7.0 | Mobile, Backend |
| Match Events (`match_event` sync entity) | `match-events.md` | n/a | Mobile, Backend |
| Push Alerts API (device tokens, `buyer_intent` sync, `GET /intents`) | `push-alerts-api.md` | 1.7.0 | Mobile, Web, Backend, Infrastructure |
| Notifications API (order, delivery, money and reputation inbox + push) | `notifications-api.md` | 1.13.0 | Mobile, Web, Backend, Infrastructure |
| Live Trip (`location_ping` check-ins, track, admin trail, `truck_nearby`) | `live-trip-api.md` | 1.1.3 | Mobile, Web, Backend, Infrastructure, Admin |
| In-App Messaging (context-scoped chat) | `messaging.md` | 1.6.1 | Mobile, Backend, Admin |
| Data Models | `data-models.md` | 1.32.0 | Mobile, Backend |
| Listing Reports (`listing_report` sync entity, admin queue) | `listing-report-api.md` | 1.0.0 | Mobile, Web, Backend, Admin, Infrastructure |
| Admin Manual (`GET /admin/manual/{slug}`, the administrator manual in the admin console) | `admin-manual-api.md` | 1.0.0 | Admin, Backend, Infrastructure, Docs |
| Lite Mode (`release/lite` only: registration without Fayda, requests without money, `POST /contact/reveal`, open listing chat, block and report user; overrides the contracts above when its flags are set) | `lite-mode.md` | 1.1.1 | Mobile, Web, Backend, Infrastructure, Admin |

---

## Proposing a New Contract

1. Create a `TASK.md` entry: `@Architect` — propose contract for [feature]
2. Include: parties involved, data flowing between them, error scenarios
3. Architect drafts the contract and tags Mobile/Backend for review
4. Human developer approves the final version

---

**Last Updated**: 2026-12-08
**Version**: 1.0.0
