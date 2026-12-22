# Risk Tiers

Every change to WeredaConnect has a risk tier. The tier decides which human
gates the change must pass and whether the AI factory may build it at all.
An agent can never lower a tier: the tier is computed from the changed paths by
`scripts/factory/classify-tier.sh`, using `.ai/factory/risk-tiers.conf` from the
**base** branch, so a PR cannot edit the rules that judge it.

## The tiers

| Tier | What it covers | Who gates it |
|------|----------------|--------------|
| **T0** | Dependency bumps, docs, formatting | Dependabot minor/patch bumps merge through the existing gate (`dependabot-auto-merge.yml`). Everything else: the owner merges. |
| **T1** | Tests, l10n strings, shared visual widgets that hold no role logic | The factory may build it from an approved spec. The owner merges. |
| **T2** | Features in mobile, server or admin | The factory may build it from an approved spec when `intake.max_tier` in `.ai/factory/stations.conf` is T2 or higher. The owner merges. |
| **T3** | Escrow and Telebirr payments, auth and Fayda eKYC, role-based visibility queries, sync protocol, cert pinning, infra IAM and secrets, money and fraud alarms, and the factory's own guardrails | Human-led by default. The factory builds it from an approved spec only while the owner keeps `intake.max_tier=T3` (set on 2026-12-22); the guardrails still hold (`.ai/factory.md`). The owner reads every line and merges. |

Nothing merges or deploys without the owner, except T0 Dependabot minor/patch
bumps, which only the existing Dependabot gate merges.

## How a tier is computed

1. Each changed path is matched against the rules. The **highest** matching tier
   wins. A path that no rule matches is **T2**.
2. A rename counts both its old and its new path. A deleted file counts too:
   deleting a guard is as risky as editing it.
3. **Content rule (raise only).** When the patch is available, any added or
   removed line in a `.cs`, `.dart`, `.ts` or `.tsx` file that touches role,
   IAM, secret or money terms (`UserRole`, `RoleTab`, `role ==`, `custom:role`,
   `isFarmer`, `PolicyStatement`, `grant`, `Secret`, `escrow`, `payout`,
   `refund`, `Telebirr`, and the other terms listed in the script) raises that
   file to T3. Removed lines count for a renamed file's old path, added lines
   for its new path. The patch is read hunk by hunk, so a changed line that
   looks like a diff header cannot switch files. When the patch of such a file
   is missing (very large diffs), the file counts as T3: the rule fails closed.
   Tests, e2e and the generated `app_localizations*.dart` files are not
   scanned; hand-written code in the l10n folder is.
4. **Dependabot.** A Dependabot PR that touches only dependency manifests and
   lockfiles, or only `uses:` lines in workflow files, is T0 (`--actor`, for
   local runs; the CI check skips Dependabot's own events, see below).
5. **No rules, T3.** If the base branch has no rules file, every path is T3.
6. **Odd path names, T3.** A changed path with a control character (a newline
   or a tab) cannot be classified, so the CI check fails the PR at T3.
7. The PR's tier is the highest tier of all its paths.

Paths cannot tell a small UI fix from a big one, so only shared visual widgets
are T1 by path. Other UI work computes T2. Tests of T3 code are T3 by path,
even when they test a screen: over-tiering a test is the safe mistake.

## Rules file

`.ai/factory/risk-tiers.conf` holds one rule per line: `<tier> <pattern>`.
Patterns are bash `[[ == ]]` patterns, case-sensitive, matched against the
repo-relative path; `*` crosses `/`. There are no braces: write one line per
glob. Lowering rules (T0, T1) stay narrow and anchored, because a path that only
a lowering rule matches gets that low tier.

Run `bash scripts/factory/classify-tier.sh --check-rules` after editing the file:
it fails when a pattern matches no tracked file (a typo or a renamed folder).

## Declared tier

A PR may declare a tier:

- A factory PR (branch `factory/<spec-id>`) declares the `risk_tier` of that
  spec as it is on main. The branch name, not the editable PR body, names it.
  The check fails when that spec is missing, has no `risk_tier`, or is not
  approved by the owner, and when the branch changes any file under
  `specs/features/` (an edit, a delete or a rename). It also fails when the
  branch changes a guardrail (`.ai/factory/guardrails.conf`) or a path outside
  the spec's `scope.paths` (`scripts/factory/check-paths.sh`, `.ai/factory.md`).
- Any other PR may carry a line `Declared-Tier: Tn` in its body.

The `factory-tier` check (`.github/workflows/factory-tier.yml`, which runs
`scripts/factory/pr-tier.sh` from the default branch) labels every PR from
this repository `tier:T0` to `tier:T3` (fork PRs get no label), posts the
commit status `factory/risk-tier`, and fails when the declared tier is lower
than the computed tier. A PR with no declared tier is only labeled. The same
check lints every factory spec the PR changes and guards spec approvals (see
`specs/README.md`): the owner's last `spec-approved` label must be later than
the push of the head commit, both read from GitHub's own records.

The verdict lives in the `factory/risk-tier` commit status. The workflow job
(`compute risk tier`) stays green on a failed verdict and fails only when it
cannot post the status or the script errors: a job failed on a verdict would
keep its check run in the PR's rollup after the author fixes the PR body,
until someone re-runs that run or the head moves.

Dependabot: the check skips Dependabot's own events, because merge-green is
the gate for its PRs and counts any failed or cancelled check against them.
When anyone else pushes to or edits a Dependabot PR, the check runs. A
Dependabot PR whose commits are all Dependabot's (verified) is reported, never
failed. One with a commit by anyone else is judged like any other PR and
fails, so merge-green does not merge it: the owner reviews and merges it.

Limits:

- The repository is private on the free plan, so there is no branch
  protection: `factory/risk-tier` cannot be a required check. It is advisory
  until the owner reads it, and the owner's merge stays the final gate.
- A PR into a branch other than main runs that branch's copy of the workflow.
- The hook (`.claude/hooks/pre_tool_use.sh`, under `AI_ORCH_GUARD`) blocks
  label and commit status writes, REST writes to an issue or PR, to contents
  and to git data, and `gh pr edit --base` by pipeline agents, but a denylist
  cannot be complete. An agent that runs with the owner's own GitHub login is
  the owner as far as GitHub can tell. In CI the factory's AI stations hold a
  read-only workflow token instead (`.ai/factory.md`).
- The `spec-approved` label approves the head as it is when the owner adds it.
  A push just before the click is approved too: read the head commit first.
  (GitHub does not let the owner approve a review of their own PR, so a review
  cannot carry the approval instead.)
- An approval PR must come from a branch of this repository: the push time
  comes from the repository activity API, which does not see forks.
- Specs must be regular files: the factory never reads a symlinked spec.

A spec's `risk_tier` must also be at least the tier computed from its
`scope.paths`; `scripts/factory/check-spec.sh` enforces that.

## Running it locally

```bash
# Tier of the current branch against main (--no-renames lists both paths of a rename)
git diff --name-only --no-renames origin/main...HEAD | bash scripts/factory/classify-tier.sh --explain

# With the content rule
git diff --no-renames origin/main...HEAD > /tmp/pr.patch
git diff --name-only --no-renames origin/main...HEAD \
  | bash scripts/factory/classify-tier.sh --content /tmp/pr.patch --explain

# What the CI check would say about an open PR (writes nothing)
GH_REPO=mitikutesh/WeredaConnect bash scripts/factory/pr-tier.sh --pr <number> --dry-run

bash scripts/factory/classify-tier.sh --self-test
bash scripts/factory/check-spec.sh --self-test
bash scripts/factory/pr-tier.sh --self-test
```

CI runs the three self-tests on the PR's own copy of the scripts (job
`Factory Self-Tests` in `pr-validation.yml`) when a PR changes
`scripts/factory/`, `.ai/factory/`, `specs/templates/` or that workflow.

---

**Last Updated**: 2026-12-18
