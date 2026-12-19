---
# Feature spec: the only input the AI factory accepts. The owner writes and
# approves it. Lint: bash scripts/factory/check-spec.sh <file>
id: WC-279
title: Add unit tests for OnboardingBloc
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
    - mobile/test/features/onboarding/*
non_goals:
  - Any change under mobile/lib (OnboardingBloc, its events, its states, auth_gate.dart)
  - New packages or pubspec changes (no bloc_test)
  - Widget or golden tests of the splash, welcome or login screens
source: "Jira WC-279"
approved_by: "mitikutesh"
approved_at: "2026-12-19"
---

# WC-279: Add unit tests for OnboardingBloc

## Problem

`OnboardingBloc` (`mobile/lib/features/onboarding/bloc/onboarding_bloc.dart`)
has no tests. It decides whether a user sees the splash and welcome screen or
goes straight to login (`auth_gate.dart`), and both the mobile app
(`main.dart`, `run_mobile.dart`) and the web app (`main_web.dart`) create it. A
regression would send returning users back through the welcome flow, or skip
it for new users, with nothing in CI to catch it. Jira WC-279.

## Scope

One new test file, `mobile/test/features/onboarding/bloc/onboarding_bloc_test.dart`,
covering every event of the bloc and the `has_seen_welcome` flag it stores in
shared preferences.

Write it like the other bloc tests in `mobile/test/` (for example
`mobile/test/features/account/presentation/account_deletion_bloc_test.dart`):
`flutter_test`, `SharedPreferences.setMockInitialValues` for the stored flag,
a listener on `bloc.stream` and `waitForStates` from
`mobile/test/helpers/wait_for.dart` instead of fixed sleeps. Close every bloc
in `tearDown`. `flutter analyze` and `flutter test` must pass.

## Non-goals

- No production code change: if a test shows a bug, stop and report it
  instead of changing `mobile/lib`.
- No new dependencies.
- No widget tests of the onboarding or login screens.

## Offline behavior

No runtime behavior change: tests only. The bloc reads and writes shared
preferences, which are local, so it works the same with no connectivity.

## Localization

No UI strings.

## Acceptance scenarios

### AC-1: A new bloc starts in OnboardingInitial

- **Given** a newly created `OnboardingBloc`
- **When** no event has been added yet
- **Then** its state is `OnboardingInitial`

### AC-2: First launch shows the splash

- **Given** shared preferences hold no `has_seen_welcome` flag
- **When** `CheckFirstLaunch` is added
- **Then** the bloc emits `FirstLaunch` with `splashDismissed` false

### AC-3: A returning user skips the welcome flow

- **Given** shared preferences hold `has_seen_welcome` set to true
- **When** `CheckFirstLaunch` is added
- **Then** the bloc emits `ReturningUser`

### AC-4: Marking the welcome as seen is stored

- **Given** shared preferences hold no `has_seen_welcome` flag
- **When** `MarkWelcomeSeen` is added
- **Then** the bloc emits `ReturningUser` and shared preferences hold
  `has_seen_welcome` set to true

### AC-5: Dismissing the splash shows the welcome screen

- **Given** a first launch
- **When** `DismissSplash` is added
- **Then** the bloc emits `FirstLaunch` with `splashDismissed` true

### AC-6: Going back to the welcome screen keeps the stored flag

- **Given** shared preferences hold `has_seen_welcome` set to true
- **When** `ShowWelcomeScreen` is added
- **Then** the bloc emits `FirstLaunch` with `splashDismissed` true, and
  shared preferences still hold `has_seen_welcome` set to true
