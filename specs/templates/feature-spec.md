---
# Feature spec: the only input the AI factory accepts. The owner writes and
# approves it. Lint: bash scripts/factory/check-spec.sh <file>
# Copy to specs/features/<id>-<slug>.md, or run /spec <#issue | TASK id | BACKLOG id>.
id: FUP-000                 # the source id: TASK.md id (FUP-131), BACKLOG id (F-04) or GH-<issue>
title: Short imperative title
status: draft               # draft | approved. Only the owner sets approved.
risk_tier: T1               # T0..T3, never below the tier computed from scope.paths (.ai/risk-tiers.md)
roles:                      # all three, each affected or unaffected
  farmer: unaffected
  trucker: unaffected
  buyer: unaffected
platforms: [mobile, web]    # any of mobile, web, admin. mobile needs web too, or web_na_reason
web_na_reason: ""           # why web is not affected, when platforms has mobile without web
languages: []               # [] when no UI string changes, else [en, am, om] (all three)
scope:
  paths:                    # globs the change may touch; `*` crosses `/`
    - mobile/test/features/help/*
non_goals:
  - Anything outside scope.paths
source: "TASK.md FUP-000"   # "#<issue>", "TASK.md <id>" or "BACKLOG <id>"
approved_by: ""             # the owner's GitHub login, set by the owner only
approved_at: ""             # YYYY-MM-DD, set by the owner only
---

# FUP-000: Short imperative title

## Problem

What is wrong or missing, for whom, and how we know (issue, TASK.md row,
CloudWatch alarm, persona-sim finding). One short paragraph.

## Scope

What changes, in plain words. Every file the change touches must match a glob in
`scope.paths`; the factory refuses to touch anything else.

## Non-goals

What this spec deliberately does not change.

## Offline behavior

How the change behaves with no connectivity (Isar first, sync queue later), or
"No runtime behavior change" for tests and docs.

## Localization

New or changed strings and their keys in `app_en.arb`, `app_am.arb` and
`app_om.arb`, or "No UI strings". Amharic and Oromo text needs a native review.

## Acceptance scenarios

Visible scenarios: the implementer reads them and turns them into tests.
Hidden holdout scenarios never go in this file.

### AC-1: One behavior, named in plain words

- **Given** the starting state, with the role (Farmer, Trucker or Buyer)
- **When** the action happens
- **Then** the observable result

### AC-2: Role visibility still holds

- **Given** a Farmer, a Trucker and a Buyer, each with their own listings
- **When** each of them opens the screens this change touches
- **Then** the Farmer sees only own crops, the Trucker only own trips, and the
  Buyer all crops and all trips
