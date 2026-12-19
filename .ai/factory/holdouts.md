# Holdout Scenarios

The implementer sees the visible tests and can make them pass without making
the change right. Holdout scenarios are tests it never sees. A separate
verifier runs them against the change, and the result decides how far the
change can go without the owner. They always cover the CLAUDE.md role
visibility rules and the core marketplace flow.

## Where they live

In the private repo `mitikutesh/WeredaConnect-holdouts`, never in this repo.

```
holdouts.yml                            namespace, and the scenarios: id, area, cases, title
server/WeredaConnect.Holdouts.csproj    xUnit tests against LocalStack DynamoDB
server/*.cs                             the tests, their fixture and their test attributes
```

- A scenario id looks like `HO-RV-01` (area code `RV` role visibility, `CF`
  core flow). A test method belongs to it through its name: `HO_RV_01_<Name>`.
  `cases` is how many results the scenario must have (one per fact, one per
  theory case).
- The tests call the Lambda handlers, the same surface the apps use, with
  external services (Telebirr, push, Fayda, S3) stubbed. They test the change's
  own server: the project references `$(WcRoot)/server/WeredaConnect.Server.csproj`.
  Nothing else from the change is compiled into the holdout assembly: the
  LocalStack fixture and the test attributes are the holdouts repo's own.
- What each scenario checks stays in that repo. This repo only ever sees ids,
  areas and results.

The owner owns the scenarios, like the specs. Changes go through PRs in the
holdouts repo, and the owner merges them. No agent writes them as part of a
factory run.

## What they cover

| Area | Guards |
|------|--------|
| role visibility (`HO-RV-*`) | the CLAUDE.md role table, as invariants on what each role gets back and may create |
| core flow (`HO-CF-*`) | the CLAUDE.md core marketplace flow, from listing to payout, with order commitments off (staging, prod) and on (dev) |

Each scenario was checked against a deliberate break of the behavior it guards
that the visible tests miss. The details are in the holdouts repo's README.

Server only for now. Mobile and web holdouts (Playwright on the web build,
Maestro, `e2e/persona-sim`) need a served app and an API or an emulator in CI,
and are WC-278.

## How they run

`scripts/factory/verify-holdouts.sh` is the verifier station. It builds the
holdout project against a change, runs it, reads the TRX and prints one line
per scenario: `HO-RV-01 passed|failed|missing|unlisted`.

| Verdict | When |
|---------|------|
| pass | every scenario has exactly its `cases`, all passed, nothing is unlisted, and the run completed (dotnet exit 0, TRX outcome Completed) |
| fail | a case failed or was skipped (`failed`), a case did not run (`missing`), or a result names a holdout id it does not own (`unlisted`) |
| error | the build or the test host failed, the run did not complete with nothing failed, or the holdouts repo is bad. Never a pass. |

A result counts for a scenario only when its test is
`<namespace>.<Class>.<Method>` and the method is declared in the holdouts repo.
A test the change ships under a holdout id never counts.

In CI, `.github/workflows/factory-holdouts.yml` runs it and posts the commit
status `factory/holdouts`:

- automatically on `factory/*` PRs into main (the factory's own);
- on any PR into main by hand: Actions > Factory Holdouts > Run workflow, with
  the PR number. The factory's gate counts a status only from a run whose
  head is the commit it judges, so for a factory PR run it on the PR's branch
  (or run Factory Stations, which runs the holdouts itself).

It costs about 6 to 10 Actions minutes a run (server build plus LocalStack).
The workflow runs from main (`pull_request_target`, PRs into main only). One
job fetches the holdouts with the deploy key, another runs them against the PR
head checked out without credentials and never prints test output, and a third
validates the results, posts the status and deletes the fetched copy. The
results pass from the run job to the status job (and to the factory gate) as a
job output, not an artifact, so no other job can swap them. Fork PRs are
skipped.

With `--run-id <id>` the verifier also writes `.ai/runs/<id>/holdouts.json` and
appends to that run's `events.jsonl` one `AGENT_COMPLETED` event (agent
`Verifier`) and one `HOLDOUT_RESULT` event per scenario (event types:
`.ai/protocol.md`).

To run CI again, use **Re-run all jobs**: each run deletes its fetched copy of
the scenarios, so re-running only the failed jobs has nothing to run.

## Hidden from the implementer

| Where | How |
|-------|-----|
| CI | The implementer's `GITHUB_TOKEN` cannot read another private repo, cannot read Actions artifacts and cannot change workflow files. Only `factory-holdouts.yml` fetches the holdouts, in a job that runs no PR code, and the copy it hands to the run job is deleted when the run ends. |
| Local agents | No clone is kept on disk: local runs clone into a temporary dir that the verifier deletes on exit (`--holdouts-url`). `.claude/settings.json` denies Read and Edit of `~/.wc-holdouts` in case a clone is made there. Under `AI_ORCH_GUARD` the PreToolUse hook refuses any Bash command that mentions "holdout" (the repo, the secret, the verifier). |
| Logs | The verifier prints ids and results only. The `--verbose` test output is for the owner's local runs. |

Limits:

- The local guards are tripwires, not a boundary. An agent that runs as the
  owner's OS user with the owner's GitHub login can still reach the repo by
  means the hook does not catch (a split word, a wildcard, the API). This
  closes when agents get their own GitHub identity and OS user.
- The PR's code runs in the same job as the holdouts it is judged by. A PR
  written to read or fake them on purpose is out of scope; the owner's review
  is the gate for that. The verifier strips CI tokens and the runner's file,
  workspace and temp paths from the tests' environment, and the status job
  validates the results strictly, but that is a speed bump: code that sets out
  to forge a result can still find the runner's files. MSBuild files in the
  change (`Directory.Build.*`, the server csproj) are also part of the build.
- A status is only as trustworthy as the workflow that posted it: any workflow
  with `statuses: write` can post `factory/holdouts`. Whatever reads the
  status must check that the run behind it (its `target_url`) is this
  workflow's; the factory's gate (`scripts/factory/gate.sh`) does.
- The scenarios call the server's handlers and repositories and know some of
  its table indexes and status names. A refactor of those can turn a scenario
  into an `error` or a `fail` that only the owner can diagnose; the owner then
  updates the holdouts. The fixture copies the deployed table schema, so a
  change to a table's keys or indexes needs the same update. Until then the
  server's query fails, and the scenarios count a 5xx as a failure, never as
  "nothing leaked": a stale copy fails closed.

## One-time setup (owner)

1. The private repo `mitikutesh/WeredaConnect-holdouts` with a read-only
   deploy key.
2. The private half of that key in this repo's Actions secret
   `HOLDOUTS_DEPLOY_KEY`. Without it every run posts `error`.

## Running them locally (owner)

```bash
docker compose -f server/docker-compose.localstack.yml up -d
AWS_ENDPOINT_URL=http://localhost:4566 AWS_ACCESS_KEY_ID=test \
AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1 \
  bash scripts/factory/verify-holdouts.sh \
    --holdouts-url git@github.com:mitikutesh/WeredaConnect-holdouts.git \
    --repo . --out /tmp/holdouts.json --verbose
```

The verifier clones the holdouts into a temporary dir and deletes it when it
exits. `--verbose` prints the test output: use it to see why a scenario failed.
Run it in a terminal of your own, not through an agent. To edit the scenarios,
clone the repo somewhere outside this one, and delete the clone when done.

## Adding a scenario

1. In the holdouts repo, add the id and its `cases` to `holdouts.yml` and a
   test method named `HO_<AREA>_<n>_<Name>` with `[HoldoutFact]` or
   `[HoldoutTheory]`.
2. Run it locally against main: it must pass. Then break the behavior it
   guards on purpose and check that it fails.
3. Open a PR there and merge it.

The verifier refuses a holdouts repo where a listed id has no test method or a
test method's id is not listed (`error`).
