# Lite app simulation (WC-281)

Playwright journeys that use the Lite web app as a farmer, a trucker and a
buyer, the way `e2e/persona-sim/2026-11-19/` did for the full app. Every API
call is answered by one in-memory fake that follows
`specs/contracts/lite-mode.md` as it was at 1.1.1. No request leaves
localhost: a test fails if one tries.

The journeys were written before the Lite server was deployed. It has been live
on dev since 2026-12-27, but nothing here talks to it: there is no Lite journey
against the real server yet (`TASK.md`, LITE-09). The fake does not model the
rules added in contract 1.1.2: the `FRAUD_ACCOUNT_HELD` refusals, the
restricted owner's `CONTACT_NOT_FOUND`, and the buyer's cancel of an unpaid
full-app order. No journey drives the 7 and 14 day expiry of requests or the
daily caps on requests and messages (the fake holds the caps; it has no expiry
run). These journeys run in no CI workflow, only by hand.

## Run

```bash
cd e2e
npm ci
FLUTTER=/path/to/flutter-3.47.9/bin/flutter npm run build:lite   # two web builds, about 5 minutes
npm run test:lite                                                 # all journeys
LITE_E2E=1 npx playwright test --project=lite lite/04-buyer-contact.spec.ts   # one journey
```

`build:lite` runs `flutter pub get`, which may touch `mobile/pubspec.lock`.
Put it back with `git checkout mobile/pubspec.lock`.

The `lite` project only exists when `LITE_E2E` is set, so `npx playwright test`
and the `webapp` and `admin` projects are unchanged. The config starts two
static servers (`helpers/spa-server.cjs`): the Lite build on 8080 and the full
build on 8081.

## Pieces

- `helpers/lite-fake-api.ts`: the fake. One instance per test, shared by every
  browser context in it, so what the buyer sends the farmer sees. Rules are
  written to be read next to the contract. Lines marked `ASSUMPTION` are
  guesses about the server, not contract text.
- `helpers/flutter-semantics.ts`: reads and drives the Flutter semantics tree.
- `helpers/lite-harness.ts`: the `fake` and `openAs` fixtures, sign-in, screenshots.
- `helpers/lite-wording.ts`: the forbidden words per language and the app's own strings.
- `lite/NN-*.spec.ts`: one file per journey (5 and 6 share a file; 15 is the older-orders check of contract 1.1.1).

## Output

- `persona-sim/2026-12-25-lite/00-findings.md`: results and bugs of the run of 2026-12-25.
- `persona-sim/2026-12-25-lite/screenshots/`: one PNG per key step (`jNN-...`). Local run
  artifacts, ignored by git (`e2e/.gitignore`): `npm run test:lite` writes them again.
- `persona-sim/2026-12-25-lite/wording/`: what each screen said in each language,
  and the forbidden words found (written by journey 12).
- `test-results/<test>/api-log.json`: every call the app made in a test and the fake's answer.

All journeys passed in the run of 2026-12-27. A spec that fails names what
broke in its failing assertion.
