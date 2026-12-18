---
id: ZZ-LIVETEST-1
title: Live test of the spec approval check (do not merge)
status: approved
risk_tier: T1
roles:
  farmer: unaffected
  trucker: unaffected
  buyer: unaffected
platforms: [mobile, web]
web_na_reason: ""
languages: []
scope:
  paths:
    - docs/*.md
non_goals:
  - Any change to the app, the server or the infrastructure
source: "WC-274 live test"
approved_by: mitikutesh
approved_at: "2026-12-19"
---

# ZZ-LIVETEST-1: Live test of the spec approval check (do not merge)

## Problem

The factory/risk-tier check reads the repository activity API to tell when
the PR head was pushed, and compares that time with the owner's
spec-approved label. Whether the workflow's GITHUB_TOKEN may read that API
can only be seen on a real PR. This spec exists only for that test, and its
PR is closed unmerged.

## Scope

None. The spec is a fixture for the check. This line was added after the
owner's label, so the check must ask for the label again.

## Non-goals

Any change to the app, the server or the infrastructure.

## Offline behavior

No runtime behavior change.

## Localization

No strings.

## Acceptance scenarios

### AC-1: The check waits for the owner's label

- **Given** this PR without the spec-approved label
- **When** the factory/risk-tier check runs
- **Then** it fails and asks for the label from the owner

### AC-2: The owner's label approves the head commit

- **Given** this PR
- **When** the owner adds spec-approved after the latest commit was pushed
- **Then** the factory/risk-tier check passes
