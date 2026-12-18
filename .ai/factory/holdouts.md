# Holdout Scenarios

The implementer sees the visible tests and can make them pass without making
the change right. Holdout scenarios are tests it never sees. A separate
verifier runs them against the change, and the result decides how far the
change can go without the owner. They always cover the CLAUDE.md role
visibility rules and the core marketplace flow.

## Where they live

In the private repo `mitikutesh/WeredaConnect-holdouts`, never in this repo.

```
holdouts.yml                            the scenario list: id, area, title
server/WeredaConnect.Holdouts.csproj    xUnit tests against LocalStack DynamoDB
server/*.cs
```

- A scenario id looks like `HO-RV-01` (area code `RV` role visibility, `CF`
  core flow). A test belongs to it through its method name: `HO_RV_01_<Name>`.
  One scenario may have several tests.
- The tests call the Lambda handlers, the same surface the apps use, with
  external services (Telebirr, push, Fayda, S3) stubbed. They test the change's
  own code: the project references `$(WcRoot)/server/WeredaConnect.Server.csproj`
  and links `$(WcRoot)/server/tests/Integration/LocalDynamoDb.cs`, so the tables
  follow the change's schema.
- Scenario titles stay in that repo. This repo only ever sees ids and results.

The owner owns the scenarios, like the specs. Changes go through PRs in the
holdouts repo, and the owner merges them. No agent writes them as part of a
factory run.

## What they cover

| Ids | Area | Guards |
|-----|------|--------|
| HO-RV-01 to HO-RV-07 | role visibility | the CLAUDE.md role table, checked as invariants on what comes back (no foreign row under any filter, by id or in a list), plus who may create which listing |
| HO-CF-01 to HO-CF-07 | core flow | listing, trip, order, payment into escrow, accept, QR pickup, buyer confirmation, payout, and no payout before confirmation; each runs with order commitments off (staging, prod) and on (dev) |

Proof that they bite: a one-line change that routes a farmer's
`status=available` crop browse through the status index (every farmer's
listings) passes all 10,922 visible server tests, LocalStack integration
included, and fails HO-RV-01.

Server only for now. Mobile and web holdouts (Playwright on the web build,
Maestro, `e2e/persona-sim`) need a served app and an API or an emulator in CI,
and are WC-278.

## How they run

`scripts/factory/verify-holdouts.sh` is the verifier station. It builds the
holdout project against a change, runs it, reads the TRX and prints one line
per scenario: `HO-RV-01 passed|failed|missing|unlisted`.

| Verdict | When |
|---------|------|
| pass | every id in `holdouts.yml` ran and all of its tests passed |
| fail | a test failed or was skipped, an id did not run, or a test names an id that `holdouts.yml` does not list |
| error | the build or the test host failed, or `holdouts.yml` is bad. Never a pass. |

In CI, `.github/workflows/factory-holdouts.yml` runs it and posts the commit
status `factory/holdouts`:

- automatically on `factory/*` PRs (the factory's own);
- on any PR by hand: Actions > Factory Holdouts > Run workflow, with the PR
  number.

It costs about 6 to 10 Actions minutes a run (server build plus LocalStack).
The workflow runs from main (`pull_request_target`), checks out the PR head
without credentials, never prints test output, and posts the status from a
separate job that validates the results first. Fork PRs are skipped.

With `--run-id <id>` the verifier also writes `.ai/runs/<id>/holdouts.json` and
a `holdouts_verified` event to that run's `events.jsonl`, for the orchestrator.

## Hidden from the implementer

| Where | How |
|-------|-----|
| CI | The implementer's `GITHUB_TOKEN` cannot read another private repo and cannot change workflow files, so it cannot reach the deploy key either. Only `factory-holdouts.yml` checks the holdouts out. |
| Local agents | The canonical clone is `~/.wc-holdouts`. `.claude/settings.json` denies Read and Edit there for every session in this repo. Under `AI_ORCH_GUARD` the PreToolUse hook refuses any Bash command that mentions "holdout" (the repo, the clone, the secret, the verifier). |
| Logs | The verifier prints ids and results only. The `--verbose` test output is for the owner's local runs. |

Limits:

- Agents that run with the owner's GitHub login can still read the repo
  through means the hook does not catch. This closes when agents get their own
  GitHub identity (WC-276).
- The PR's code runs in the same job as the holdouts. A PR written to read or
  fake them on purpose is out of scope; the owner's review is the gate for
  that. The verifier strips CI tokens and file command paths from the tests'
  environment, and the status job validates the results strictly.

## One-time setup (owner)

1. The private repo `mitikutesh/WeredaConnect-holdouts` with a read-only
   deploy key.
2. The private half of that key in this repo's Actions secret
   `HOLDOUTS_DEPLOY_KEY`. Without it every run posts `error`.
3. For local runs, a clone at `~/.wc-holdouts`.

## Running them locally (owner)

```bash
docker compose -f server/docker-compose.localstack.yml up -d
AWS_ENDPOINT_URL=http://localhost:4566 AWS_ACCESS_KEY_ID=test \
AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1 \
  bash scripts/factory/verify-holdouts.sh --holdouts ~/.wc-holdouts \
    --repo . --out /tmp/holdouts.json --verbose
```

`--verbose` prints the test output: use it to see why a scenario failed. Run it
in a terminal of your own, not through an agent.

## Adding a scenario

1. In the holdouts repo, add the id to `holdouts.yml` and a test named
   `HO_<AREA>_<n>_<Name>`.
2. Run it locally against main: it must pass. Then break the behavior it
   guards on purpose and check that it fails.
3. Open a PR there and merge it.

A test whose id is not in `holdouts.yml` fails the verdict as `unlisted`, and a
listed id with no test fails it as `missing`.
