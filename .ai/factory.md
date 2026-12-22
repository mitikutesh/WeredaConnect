# The AI factory

An approved spec goes in. Agents implement it, test it and review it, an
independent verifier runs hidden holdout scenarios against it, and the output
is a pull request labeled `READY_FOR_APPROVAL`. The owner reviews and merges.
The factory never merges, approves or deploys.

It extends the interactive SDLC (`.ai/sdlc.md`) and the Claude + Codex
orchestrator (`.ai/protocol.md`); it does not replace them. Every rule in
CLAUDE.md applies to what it builds.

| Piece | Where |
|---|---|
| Risk tiers and the classifier | `.ai/risk-tiers.md`, `scripts/factory/classify-tier.sh` |
| Specs and the owner's approval | `specs/README.md`, `specs/templates/feature-spec.md`, `/spec` |
| Holdout scenarios and the verifier | `.ai/factory/holdouts.md`, `scripts/factory/verify-holdouts.sh` |
| Build: intake, implement, open the PR | `.github/workflows/factory-build.yml` |
| Stations: validation, tier, holdouts, review, gate | `.github/workflows/factory-stations.yml` |
| Models, caps and the autonomy level | `.ai/factory/stations.conf` |
| Station instructions | `.ai/factory/prompts/implement.md`, `.ai/factory/prompts/review.md` |
| What the factory may never change | `.ai/factory/guardrails.conf`, `scripts/factory/check-paths.sh` |
| The decision | `scripts/factory/gate.sh` |
| Metrics | `scripts/factory-metrics.sh` |
| Monitoring findings to draft specs | `scripts/factory/finding-to-issue.sh`, `/monitor`, `/spec` |

## The flow

```
owner: approved spec on main, issue with "Spec: <id>", label factory:build
  |
  v
Factory Build (factory-build.yml)
  intake     intake.sh: owner's label, spec approved by the owner, spec lint,
             tier <= intake.max_tier, no factory/<id> branch yet
  implement  Claude (claude-code-action) on a checkout of main, read-only token;
             its output is a patch, never a push
  open-pr    no AI: applies the patch to main, refuses symlinks, submodules,
             anything outside scope.paths and any guardrail; commits to
             factory/<id>, opens the PR, starts the stations
  |
  v
Factory Stations (factory-stations.yml, on factory/<id>)
  validation  PR Validation: tests, gitleaks, security lints
  tier        Factory Risk Tier: tier label, factory/risk-tier
  holdouts    Factory Holdouts: hidden scenarios, factory/holdouts
  review      Claude with a fresh context and read-only tools: spec + diff
  gate        gate.sh, pinned to the judged commit: factory/review,
              factory/gate, one summary comment, READY_FOR_APPROVAL or
              factory:changes-requested
  |
  v
owner reviews and merges (or closes)
```

A PR opened with the workflow token starts no `pull_request` workflows, so the
build starts the stations itself (`workflow_dispatch` on the PR's branch), and
the stations call PR Validation, Factory Risk Tier and Factory Holdouts as
reusable workflows.

## Stations

| Station | Runs | Token | Caps |
|---|---|---|---|
| intake | `intake.sh` from main | contents read, issues write | 5 min |
| implement | claude-code-action, `--permission-mode acceptEdits`: edits, builds, tests and formatters only; no git commit or push, no `gh`, no network tools | contents read | 60 min, `max_turns` and `max_budget_usd` from `stations.conf` |
| open-pr | bash only, no AI and no code from the change; the checkout keeps no credentials and the run record lives outside it | contents write, pull requests write, issues write, actions write | 10 min |
| validation | `pr-validation.yml` | contents read, pull requests read | its own jobs |
| tier | `factory-tier.yml`, `pr-tier.sh` from main | statuses, labels | 5 min |
| holdouts | `factory-holdouts.yml`, `verify-holdouts.sh` from main | see `.ai/factory/holdouts.md` | 25 min |
| review | claude-code-action, `--permission-mode default` with Read, Glob and Grep only, a JSON verdict (`--json-schema`) | contents read, pull requests read | 20 min, caps from `stations.conf` |
| gate | `gate.sh` from main; takes the verdict and the holdout results as job outputs, never as artifacts | statuses write, pull requests write, issues write, actions read | 5 min |

Concurrency: one build per issue (`factory-build-<issue>`), one stations run
per PR (`factory-stations-<pr>`), and the holdouts and tier keep their own
per-PR groups. None cancels a run in progress.

The reviewer passes (`factory/review` success) only when its job succeeded,
the verdict is `approve` and no finding is a blocker or major. The gate judges
the commit the stations ran on. It is ready only when:

- PR Validation succeeded on that commit;
- `factory/risk-tier`, `factory/holdouts` and `factory/review` are success on
  it, each from a run of the factory's own workflows for that commit (the gate
  checks the run behind each status: workflow file, event and head commit);
- the PR has a tier label (a T3 PR gets a warning row in the summary: read
  every line before merging);
- the PR head is still that commit. If someone pushed while the stations ran,
  the gate decides nothing: it drops `READY_FOR_APPROVAL`, fails `factory/gate`
  on the judged commit and asks for a new stations run.

A status names its own run, so that check is about provenance, not a
signature. It holds because only the factory's own jobs get `statuses: write`;
the repo's default workflow token is read-only. Inside a stations run, the
review verdict and the holdout results travel as job outputs: other jobs there
run the PR's code and could upload an artifact of any name, but only a job
sets its own outputs.

## Autonomy and tiers

`intake.max_tier` in `.ai/factory/stations.conf` is the highest tier the
factory builds. It is T1 when unset, and only the owner changes it. The owner
set it to **T3** on 2026-12-22, so the factory builds every tier from an
approved spec, including money, auth, role visibility, sync, IAM and CI work.
What still holds for T3: the owner approves the spec and its `scope.paths`,
the guardrails below, the holdouts, the independent review, and the owner's
own review and merge. The factory never merges or deploys. To go back, set
`intake.max_tier=T2` or `T1`.

The spec declares its tier; the classifier computes one from the changed
paths and the patch, and fails the PR when the declared tier is lower
(`.ai/risk-tiers.md`). An agent cannot lower a tier: the rules and the
classifier always run from main.

## Guardrails

The factory may never change what checks it. `.ai/factory/guardrails.conf`
lists those paths, matched in any letter case:

- workflows;
- everything a later agent session would load: `.claude/`, `.mcp.json`, and
  `CLAUDE.md`, `CLAUDE.local.md` and `AGENTS.md` at any depth;
- the factory's docs, rules and scripts, and the specs;
- the gitleaks and pre-commit config, the security lints and the AOT rules;
- anything named like a holdout;
- `admin/` and `website/`, until PR Validation tests them (intake also refuses
  specs for the admin platform).

**Exceptions.** A line `!<pattern>` in `guardrails.conf` takes a path out of
the guardrails. It is matched in exactly that letter case, and the path must
still be in the spec's `scope.paths`. Only the owner adds one, for single
files, naming the spec that needs it, and removes it when that spec is merged.
Today (WC-280): `website/src/components/DownloadCTA.astro` and the three
`website/src/i18n/*.json` files. No CI job builds the website, so the owner
checks those files by hand.

Never add an exception under `.github/`. A workflow file on a factory branch
can run with the repo's secrets (the Claude token, the holdouts key, the
deploy role) before the owner has read it, and the workflow token cannot push
such a file anyway. A spec that needs a workflow change is split: the owner
makes the workflow change in an ordinary PR, the factory builds the rest.

It is enforced twice, both from main's copy:

1. `open-pr` refuses the change before a PR exists.
2. `pr-tier.sh` fails `factory/risk-tier` for any `factory/*` PR that touches a
   guardrail or a path outside its spec's `scope.paths`.

## Separation of duties

- The implementer never sees the holdouts (they live in a private repo that
  only the holdouts workflow fetches), never holds a write token, and never
  reviews its own work.
- The reviewer starts with a fresh context and sees only the spec, the diff
  and the code. It cannot edit or run anything.
- The verifier and the gate run no AI.
- Only the owner merges.

## The run record

A build's run id is `factory-<spec id>-<build run id>`. Its record is
`.ai/runs/<run id>/events.jsonl` (the same format as the orchestrator's,
`scripts/lib/ai-common.sh`), kept as the artifact `factory-run-<run id>`. The
build run starts it. Each stations run takes the newest artifact of that name
from a Factory Build or Factory Stations run (`gate.sh --fetch-record`),
appends to it and uploads it again, so the newest artifact is normally the
whole record. When none is left (artifacts expire after 90 days) or none can
be read, the record starts again and says so; `factory-metrics.sh --fetch`
merges all of a run's artifacts, so nothing before a restart is lost. Start a new stations run (Run workflow) rather than
re-running jobs of an old one: a re-run attempt starts from the record before
that run and replaces what its first attempt recorded.

The record is for audit; no decision reads it. Inside a stations run the PR's
code runs in other jobs, so code written to forge it could upload a record of
its own; the gate's upload replaces it, unless the gate never gets that far.

| Event | Agent | artifact | summary |
|---|---|---|---|
| `SPEC_APPROVED` | Orchestrator | spec path | `landed_at=<time the spec reached main> approved_at=<front matter> tier=<T> issue=<n>` |
| `STATE_CHANGED` | Orchestrator | build run URL | `build started` |
| `AGENT_COMPLETED` | Implementer | `change.patch` | the station's outcome |
| `AGENT_USAGE` | Implementer, Reviewer | station | `cost_usd= turns= input_tokens= output_tokens= cache_read_tokens= cache_write_tokens=` |
| `ARTIFACT_CREATED` | Orchestrator | `PR #<n>` | PR URL |
| `TRANSFER` | Orchestrator | `PR #<n>` | `stations started` |
| `STATION_RESULT` | Gate | `pr-validation` or a status context | `<state>: <description>` |
| `HOLDOUT_RESULT` | Verifier | scenario id | `passed`, `failed`, `missing` or `unlisted` |
| `REVIEW_FINDINGS` | Reviewer | `review.json` | `blocker=<n> major=<n> minor=<n>` |
| `DECISION` | Gate | `PR #<n>` | `READY_FOR_APPROVAL` or `CHANGES_REQUESTED` |
| `STATE_CHANGED` | Gate | `PR #<n>` | `stale: ...; no decision` when the head moved during the stations run |
| `BUILD_FAILED` | Implementer, Orchestrator | station | why |

## Setup (once)

1. **Claude auth.** On your machine run `claude setup-token`, then store the
   token as the repo secret `CLAUDE_CODE_OAUTH_TOKEN`
   (`gh secret set CLAUDE_CODE_OAUTH_TOKEN`). Never put it in a file.
2. **Holdouts.** The secret `HOLDOUTS_DEPLOY_KEY` (`.ai/factory/holdouts.md`).
3. **Actions settings.** Settings > Actions > General > Workflow permissions:
   "Allow GitHub Actions to create and approve pull requests" must be on, so
   the workflow token can open the PR. (The factory never approves.)
4. **Labels.** `factory:build`, `factory`, `READY_FOR_APPROVAL` and
   `factory:changes-requested`; the workflows create them when missing.

## Running a build

1. Write a spec (`/spec`), get it approved (`specs/README.md`) and merged.
2. Open an issue with a line `Spec: <id>` and add the label `factory:build`.
   Only the owner's label starts a build.
3. The issue gets a comment with the build run, then one with the PR. Intake
   refusals and failed builds are commented there too, and the label is
   removed so it can be added again after a fix.
4. The PR's summary comment lists every station's result, the review findings
   and the holdout results, and links the runs and artifacts.

One build per spec: to build it again, close the PR and delete the branch
`factory/<id>`. After pushing to a factory PR yourself, run **Factory
Stations** by hand on its branch with its number (the run id comes from the
PR body): the push drops `READY_FOR_APPROVAL`, and tier and holdouts re-run on
their own, but the review and the gate do not.

## Switching auth

Both AI steps (`implement` in factory-build.yml, `review` in
factory-stations.yml) pass `claude_code_oauth_token`. To switch:

- **API key**: add the secret `ANTHROPIC_API_KEY` and replace that input with
  `anthropic_api_key: ${{ secrets.ANTHROPIC_API_KEY }}` in both steps.
- **OIDC (no stored key)**: set up workload identity federation in the Claude
  Console, then replace the input with `anthropic_federation_rule_id` and
  `anthropic_organization_id` (and `anthropic_workspace_id` if the rule spans
  workspaces), and add `id-token: write` to those two jobs' permissions only.

## Swapping a station's model

Stations are model-independent: the model and caps live in
`.ai/factory/stations.conf`, read from main.

- **Another Claude model**: change `<station>.model`.
- **Codex as the reviewer**: add a review step for Codex in
  factory-stations.yml that runs when `steps.cfg.outputs.driver == 'codex'` and
  writes the same `review.json` shape (verdict, summary, findings), then add
  `codex` to the drivers `scripts/factory/station.sh` accepts and set
  `review.driver=codex`. The gate reads only `review.json`, so nothing else
  changes. The implementer can move the same way.

## Metrics

`scripts/factory-metrics.sh` adds up the run records; it reads nothing else.

```bash
GH_REPO=mitikutesh/WeredaConnect GH_TOKEN=$(gh auth token --user mitikutesh) \
  bash scripts/factory-metrics.sh --fetch      # merges the factory-run-* artifacts into .ai/runs/
bash scripts/factory-metrics.sh [--since 2027-01-01] [--json]
```

`--fetch` merges every `factory-run-<run id>` artifact that a Factory Build or
Factory Stations run uploaded, oldest first, into the local record, and never
drops a line the local record had. Each artifact normally extends the one
before it; when the gate restarted a record (`STATE_CHANGED` "the record
starts again here"), the merge still has what came before. It also stores the
PR's outcome (`pr.json`: merged or not, its commit count, and how many of the
commits the factory made). Artifacts expire after the repo's retention period
(90 days by default), so fetch before then to keep the history. `.ai/runs/` is
not committed.

| Metric | From |
|---|---|
| Lead time | `SPEC_APPROVED` `landed_at` (the spec reaching main) to the first `DECISION` `READY_FOR_APPROVAL`; median and p90, in hours |
| Build time | the build start (`SPEC_APPROVED` time) to that decision, in minutes |
| First pass (gate) | runs whose first `DECISION` is `READY_FOR_APPROVAL`, of the runs with a decision |
| First pass (owner) | closed PRs the owner merged with only the factory's commits (committed by `github-actions[bot]`), of the closed PRs. An amend, a rebase or a merge from main by the owner counts as a change |
| Rework loops | `CHANGES_REQUESTED` decisions before the first `READY_FOR_APPROVAL`, usually a fix and a new stations run; a stations run again on the same commit counts too. Also: runs never ready |
| Review findings | `REVIEW_FINDINGS` by severity |
| Holdout failures | `HOLDOUT_RESULT` other than `passed`, by scenario; and holdouts stations that gave no scenario results (`STATION_RESULT` `factory/holdouts` error, missing or untrusted) |
| Cost | `AGENT_USAGE`: USD, turns and tokens, total and per run |
| Build failures | `BUILD_FAILED` |
| Partial records | a record the gate restarted with nothing before it (no `SPEC_APPROVED`): left out of first pass and rework loops, since its first decision may not be the first |

`--self-test` also checks that the emitters (`gate.sh`, `factory-build.yml`,
`station.sh`, `ai-common.sh`) still write the event shapes this reads.

## From monitoring to a spec

Production problems reach the factory only as specs the owner approved:

1. `/monitor` (step 9) or a person runs `scripts/factory/finding-to-issue.sh`
   on the alarms in ALARM state (`aws cloudwatch describe-alarms --alarm-types
   MetricAlarm CompositeAlarm --output json`) or on one finding (`--title`, `--evidence`). Without `--create` it only
   prints what it would do.
2. Each finding becomes one issue labeled `monitor-finding`, with a likely
   tier (money, fraud, auth, IAM, sync and role visibility words mean T3; a
   hint only raises). A finding that already has an open issue opened by the
   same gh user gets a comment instead, so a flapping alarm does not pile up
   issues. Text from CloudWatch is data: the script strips Markdown, HTML,
   mentions, issue references and links from it.
3. `/spec #<issue>` drafts the spec. The owner reviews it, approves it and
   decides whether the factory builds it (up to `intake.max_tier`).

Nothing here approves a spec or starts a build: the script never adds
`spec-approved` or `factory:build`. It runs where the AWS credentials are (the
owner's machine); a scheduled workflow would need an AWS role that can read
alarms, which is IAM work (T3) left for later.

## Limits

- `open-pr` holds a token that can write to the repo (it creates the branch
  and the PR). It runs no AI and none of the change's code, and copies its
  checks before applying the change. The AI jobs hold read-only tokens.
- The implementer runs builds and tests of code it wrote, in a job that holds
  the Claude token. The owner-approved spec is the trust root; a hostile spec
  could misuse that token, so rotate it if a spec ever looks wrong.
- The reviewer and the holdouts can miss things; the owner's review is the
  last gate.
- The guardrail and scope check covers `factory/*` branches only. PRs that an
  agent opens from an interactive session on the owner's account are the
  owner's own PRs and get the owner's review; they are not checked this way.
- The holdouts run the PR's code in the job that writes their results, so a
  deliberately malicious change could fake them there
  (`.ai/factory/holdouts.md`). Other jobs cannot.
- Admin and website changes stay out of the factory until PR Validation tests
  them, except the website files listed as guardrail exceptions.
- The factory never changes a workflow file (see Guardrails): a spec whose
  scope holds one is refused when the PR is opened, so split it first.
- The factory holds no signing keys and cannot set repository secrets, and it
  has no phone: those steps of a spec stay with the owner.
- Budgets: each build costs at most `implement.max_budget_usd` plus
  `review.max_budget_usd` in tokens, and Actions minutes for validation and
  holdouts.
