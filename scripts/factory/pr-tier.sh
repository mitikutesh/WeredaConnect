#!/usr/bin/env bash
# scripts/factory/pr-tier.sh
#
# The body of the factory-tier check (.github/workflows/factory-tier.yml):
# computes a PR's risk tier, compares it with the declared tier, lints the
# factory specs the PR changes, guards spec approvals, then labels the PR
# tier:T0..T3 and posts the commit status factory/risk-tier on its head.
#
# WHY:
#   An agent must never lower a tier, and only the owner approves a spec. The
#   workflow runs this script from main (pull_request_target), so the PR cannot
#   change the rules, the classifier or this script. The PR's files, patches
#   and specs are read from the GitHub API as data. NEVER check out or run the
#   PR head here.
#
# Verdict (the factory/risk-tier status fails when any of these fails; a dry
# run exits 1 then; in CI the job exits 0 and fails only when it cannot post
# the status, see job_rc; Dependabot-only PRs always get success):
#   - declared tier >= computed tier. Declared: a factory/<spec-id> branch
#     takes risk_tier from that spec on main; other PRs a "Declared-Tier: Tn"
#     body line; no declaration means label only
#   - a factory/<spec-id> branch touches only paths in its spec's scope.paths
#     and none of the factory's guardrails (scripts/factory/check-paths.sh,
#     .ai/factory/guardrails.conf, both from main)
#   - a factory/<spec-id> branch names a spec on main that the owner approved,
#     and changes no file under specs/features/ (no edit, delete or rename)
#   - no changed path holds a control character (newline, tab): such a name
#     cannot be classified, so the PR fails closed at T3
#   - every changed factory spec passes scripts/factory/check-spec.sh
#   - a PR that approves or edits an approved spec changes only specs/features/
#     files, comes from a branch of this repository, and carries the
#     spec-approved label, last added by the owner after the push that made
#     the current head commit
#   - a PR that changes the rules file keeps every rule matching a file
#   - a Dependabot PR that also has commits by others fails (see Dependabot)
#
# Approval: the owner's last "labeled spec-approved" event (issue events API)
#   must be later than the newest push of the head commit to the PR's branch
#   (repository activity API). The same second, a missing push record or a
#   fork fail closed. After a new push the owner removes and re-adds the label.
#   The label approves the head as it is when the owner adds it: check the
#   head commit first.
#
# Dependabot: a PR opened by Dependabot whose commits are all authored by
#   dependabot[bot] and verified (signed by GitHub) is reported only, never
#   failed: merge-green (dependabot-auto-merge.yml) is its gate. A Dependabot
#   PR with any other commit is classified like a human PR and fails, so
#   merge-green, which counts any status that is not success as a failure,
#   never merges it. The owner reviews and merges it by hand.
#
# Inputs (env): GH_REPO PR OWNER, optional RUN_URL and GITHUB_STEP_SUMMARY. The
#   PR itself (head, branch, author, body) is read from the API. Self-tests set
#   HEAD_SHA HEAD_REF HEAD_REPO AUTHOR PR_BODY directly.
#
# Usage:
#   GH_REPO=mitikutesh/WeredaConnect bash scripts/factory/pr-tier.sh --pr 547 --dry-run
#   bash scripts/factory/pr-tier.sh --self-test
#   (the workflow runs it with no flags)
#
#   --dry-run          compute and print, but write no label and no status
#   --fixtures <dir>   read files.json, events.json, labels.json, activity.json,
#                      commits.json and blobs/<sha> from <dir> instead of the
#                      API (implies --dry-run)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
RULES_REL=".ai/factory/risk-tiers.conf"
GUARDRAILS_REL=".ai/factory/guardrails.conf"
DRY_RUN=0
FIXTURES=""
SELF_TEST=0
PR="${PR:-}"

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --pr)        PR="${2:?--pr needs a number}"; shift 2 ;;
    --dry-run)   DRY_RUN=1; shift ;;
    --fixtures)  FIXTURES="${2:?--fixtures needs a dir}"; DRY_RUN=1; shift 2 ;;
    --self-test) SELF_TEST=1; shift ;;
    -h|--help)   usage; exit 0 ;;
    *) echo "pr-tier: unknown argument: $1" >&2; exit 2 ;;
  esac
done

tier_num() { case "$1" in T0) echo 0 ;; T1) echo 1 ;; T2) echo 2 ;; T3) echo 3 ;; *) echo -1 ;; esac; }

# --- data access (API or fixtures) --------------------------------------------
api_files() {
  if [ -n "$FIXTURES" ]; then cat "$FIXTURES/files.json"
  else gh api --paginate "repos/$GH_REPO/pulls/$PR/files?per_page=100" | jq -s 'add // []'; fi
}
api_events() {
  if [ -n "$FIXTURES" ]; then cat "$FIXTURES/events.json" 2>/dev/null || echo '[]'
  else gh api --paginate "repos/$GH_REPO/issues/$PR/events?per_page=100" | jq -s 'add // []'; fi
}
api_labels() {
  if [ -n "$FIXTURES" ]; then cat "$FIXTURES/labels.json" 2>/dev/null || echo '[]'
  else gh api "repos/$GH_REPO/issues/$PR/labels?per_page=100" --jq '[.[].name]'; fi
}
# Pushes to the PR's branch, newest first: activity_type, ref, after, timestamp.
api_activity() {
  local ref
  if [ -n "$FIXTURES" ]; then cat "$FIXTURES/activity.json" 2>/dev/null || echo '[]'
  else
    ref="$(jq -rn --arg r "refs/heads/$HEAD_REF" '$r | @uri')"
    gh api --paginate "repos/$GH_REPO/activity?ref=$ref&per_page=100" | jq -s 'add // []'
  fi
}
api_commits() {
  if [ -n "$FIXTURES" ]; then cat "$FIXTURES/commits.json" 2>/dev/null || echo '[]'
  else gh api --paginate "repos/$GH_REPO/pulls/$PR/commits?per_page=100" | jq -s 'add // []'; fi
}
# api_blob <blob sha> <dest>: a head file by its blob sha (from the files list),
# never by a path in a URL, so a crafted file name cannot point elsewhere.
api_blob() {
  [[ "$1" =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ ]] || { echo "pr-tier: bad blob sha '$1'" >&2; return 1; }
  if [ -n "$FIXTURES" ]; then cp "$FIXTURES/blobs/$1" "$2"
  else gh api -H 'Accept: application/vnd.github.raw' "repos/$GH_REPO/git/blobs/$1" > "$2"; fi
}

run() {
  local work files_json n paths patch computed explain declared="" declared_from=""
  local spec_id spec_file f status sha lint_out lint_rc flips labels last errors=()
  local spec_status spec_by last_event last_by label_at pushed_at
  local dependabot_only=0 actor ctrl=0 paths_rc line
  work="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$work'" EXIT

  if [ -n "$PR" ] && [ -z "$FIXTURES" ] && [ -z "${HEAD_SHA:-}" ]; then
    : "${GH_REPO:?set GH_REPO, e.g. mitikutesh/WeredaConnect}"
    gh api "repos/$GH_REPO/pulls/$PR" > "$work/pr.json"
    HEAD_SHA="$(jq -r '.head.sha' "$work/pr.json")"
    HEAD_REF="$(jq -r '.head.ref' "$work/pr.json")"
    HEAD_REPO="$(jq -r '.head.repo.full_name // ""' "$work/pr.json")"
    AUTHOR="$(jq -r '.user.login' "$work/pr.json")"
    PR_BODY="$(jq -r '.body // ""' "$work/pr.json")"
    OWNER="${OWNER:-${GH_REPO%%/*}}"
  fi
  : "${GH_REPO:?}" "${PR:?}" "${HEAD_SHA:?}" "${HEAD_REF:?}" "${AUTHOR:?}" "${OWNER:?}"
  HEAD_REPO="${HEAD_REPO:-$GH_REPO}"
  PR_BODY="${PR_BODY:-}"
  # Specs on main: this checkout (fixtures may bring their own for self-tests)
  local base="$REPO_ROOT"
  if [ -n "$FIXTURES" ] && [ -d "$FIXTURES/base" ]; then base="$FIXTURES/base"; fi

  # 0. Dependabot-only: opened by Dependabot and every commit authored by
  # dependabot[bot] and verified. A commit by anyone else makes it a human PR.
  actor="$AUTHOR"
  if [ "$AUTHOR" = "dependabot[bot]" ]; then
    if api_commits | jq -e 'length > 0 and all(.[]; .author.login == "dependabot[bot]" and .commit.verification.verified == true)' >/dev/null; then
      dependabot_only=1
    else
      actor="dependabot[bot]+others"
      errors+=("this Dependabot PR also has commits by others, so merge-green must not merge it: it fails here, and the owner reviews and merges it by hand")
    fi
  fi

  # 1. Files and patches, as data
  files_json="$work/files.json"
  api_files > "$files_json"
  n="$(jq 'length' "$files_json")"
  # A newline or tab in a path would split it in the path list and the patch
  # headers below, so such a PR is not classified by path: it fails closed.
  if jq -e '[.[] | .filename, (.previous_filename // empty) | explode | any(. < 32 or . == 127)] | any' "$files_json" >/dev/null; then
    ctrl=1
    errors+=("a changed path holds a control character (newline, tab), so it cannot be classified: the PR fails closed at T3")
  fi
  paths="$work/paths"; patch="$work/patch"
  jq -r '.[] | if .previous_filename then "\(.filename)\t\(.previous_filename)" else .filename end' "$files_json" > "$paths"
  jq -r '.[] | select(.patch != null) | "--- a/\(.previous_filename // .filename)\n+++ b/\(.filename)\n\(.patch)"' "$files_json" > "$patch"

  # 2. Computed tier (rules and classifier from main)
  computed="$(bash "$SCRIPT_DIR/classify-tier.sh" --rules "$REPO_ROOT/$RULES_REL" \
                --content "$patch" --actor "$actor" --explain < "$paths" 2> "$work/explain")"
  explain="$(cat "$work/explain")"
  if [ "$n" -ge 3000 ]; then
    computed="T3"; explain="$explain"$'\n'"T3  (PR has 3000+ files: the API list is truncated, fails closed)"
  fi
  if [ "$ctrl" = "1" ]; then
    computed="T3"; explain="$explain"$'\n'"T3  (a path holds a control character: fails closed)"
  fi

  # 3. Declared tier
  case "$HEAD_REF" in
    factory/*)
      # Agents never change specs: not an edit, a delete or a rename, and not
      # a file the lint would skip (no front matter, no risk_tier).
      if jq -e '[.[] | .filename, (.previous_filename // empty) | select(startswith("specs/features/"))] | length > 0' "$files_json" >/dev/null; then
        errors+=("factory branches may not change files under specs/features/ (edit, delete or rename): only the owner changes specs")
      fi
      spec_id="${HEAD_REF#factory/}"
      spec_file=""
      # Regular files only: a symlinked spec is not reviewed as what it points to.
      for f in "$base"/specs/features/*.md; do
        [ -f "$f" ] && [ ! -L "$f" ] || continue
        [ "$(head -n1 "$f" | tr -d '\r')" = "---" ] || continue
        if [ "$(yq --front-matter=extract '.id // ""' "$f" 2>/dev/null)" = "$spec_id" ]; then spec_file="$f"; break; fi
      done
      if [ -z "$spec_file" ]; then
        errors+=("branch $HEAD_REF names spec id $spec_id, but no spec on main has that id")
      else
        declared="$(yq --front-matter=extract '.risk_tier // ""' "$spec_file")"
        declared_from="${spec_file#"$base"/} on main"
        spec_status="$(yq --front-matter=extract '.status // ""' "$spec_file")"
        spec_by="$(yq --front-matter=extract '.approved_by // ""' "$spec_file")"
        case "$declared" in
          T0|T1|T2|T3) ;;
          *) errors+=("$declared_from has no valid risk_tier, so a factory branch for it fails closed")
             declared="T0" ;;
        esac
        if [ "$spec_status" != "approved" ] || [ "$spec_by" != "$OWNER" ]; then
          errors+=("$declared_from is not approved by $OWNER (status '$spec_status', approved_by '$spec_by')")
        fi
      fi
      # The factory changes only what its spec's scope.paths allows, and never
      # its own guardrails (.ai/factory/guardrails.conf, from main), renamed-away
      # paths included. Without a spec, the guardrails are still checked.
      jq -r '.[] | .filename, (.previous_filename // empty)' "$files_json" > "$work/factory-paths"
      if [ -n "$spec_file" ]; then
        bash "$SCRIPT_DIR/check-paths.sh" --spec "$spec_file" --guardrails "$REPO_ROOT/$GUARDRAILS_REL" \
          < "$work/factory-paths" > "$work/paths-out" 2>&1 && paths_rc=0 || paths_rc=$?
      else
        bash "$SCRIPT_DIR/check-paths.sh" --guardrails "$REPO_ROOT/$GUARDRAILS_REL" \
          < "$work/factory-paths" > "$work/paths-out" 2>&1 && paths_rc=0 || paths_rc=$?
      fi
      if [ "$paths_rc" != 0 ]; then
        while IFS= read -r line; do
          [ -n "$line" ] && errors+=("factory branch: $line")
        done < "$work/paths-out"
        [ "$paths_rc" = 1 ] || errors+=("factory branch: the scope and guardrail check could not run (exit $paths_rc), so it fails closed")
      fi
      ;;
    *)
      declared="$(printf '%s\n' "$PR_BODY" | tr -d '\r' \
        | sed -nE 's/^[[:space:]]*Declared-Tier:[[:space:]]*(T[0-3])([^0-9].*)?$/\1/p' | tail -n1)"
      [ -n "$declared" ] && declared_from="PR body"
      ;;
  esac
  if [ -n "$declared" ] && [ "$(tier_num "$declared")" -lt "$(tier_num "$computed")" ]; then
    errors+=("declared tier $declared ($declared_from) is below the computed tier $computed")
  fi

  # 4. Changed factory specs: lint the PR's version, find approvals. Specs the
  # PR deletes or renames away are gone, so their ids are free again.
  mkdir -p "$work/head"
  jq -r '.[] | ((select(.status == "removed") | .filename), (.previous_filename // empty)) | select(startswith("specs/features/"))' \
    "$files_json" > "$work/gone"
  local spec_paths=()
  while IFS=$'\t' read -r f status sha; do
    case "$f" in specs/features/*.md) ;; *) continue ;; esac
    [ "$status" = "removed" ] && continue
    if ! [[ "$f" =~ ^specs/features/([A-Za-z0-9_-][A-Za-z0-9._-]*/)*[A-Za-z0-9_-][A-Za-z0-9._-]*\.md$ ]]; then
      errors+=("unexpected spec file name: use letters, digits, '.', '_' and '-' only")
      continue
    fi
    mkdir -p "$work/head/$(dirname "$f")"
    api_blob "$sha" "$work/head/$f" || { errors+=("could not read $f from the PR"); continue; }
    spec_paths+=("$work/head/$f")
  done < <(jq -r '.[] | "\(.filename)\t\(.status)\t\(.sha // "")"' "$files_json")
  lint_out=""; flips=""
  if [ "${#spec_paths[@]}" -gt 0 ]; then
    lint_rc=0
    lint_out="$(bash "$SCRIPT_DIR/check-spec.sh" --owner "$OWNER" --branch "$HEAD_REF" \
                 --head-root "$work/head" --base-dir "$base" --gone-from "$work/gone" \
                 "${spec_paths[@]}" 2>&1)" || lint_rc=$?
    [ "$lint_rc" = "0" ] || errors+=("spec lint failed (see below)")
    flips="$(printf '%s\n' "$lint_out" | sed -n 's/^owner-approval-needed: //p')"
  fi

  # 5. Approval PRs: the owner's last spec-approved label must postdate the
  # push that made the current head. Both times come from GitHub, not from a
  # record a workflow could write.
  if [ -n "$flips" ]; then
    if jq -e '[.[] | select((.filename | startswith("specs/features/")) | not)] | length > 0' "$files_json" >/dev/null; then
      errors+=("this PR approves or edits an approved spec, so it may change only specs/features/ files")
    fi
    labels="$(api_labels)"
    last="$(api_events | jq -r '[.[] | select((.event == "labeled" or .event == "unlabeled") and .label.name == "spec-approved")] | last // {} | "\(.event // "")\t\(.actor.login // "")\t\(.created_at // "")"')"
    last_event="${last%%	*}"; last="${last#*	}"
    last_by="${last%%	*}"; label_at="${last#*	}"
    if ! jq -e 'index("spec-approved")' <<< "$labels" >/dev/null; then
      errors+=("this PR approves or edits an approved spec, so it needs the spec-approved label, added by $OWNER")
    elif [ "$last_event" != "labeled" ] || [ "$last_by" != "$OWNER" ]; then
      errors+=("the spec-approved label was last added by '$last_by', not by the owner $OWNER")
    elif [ "$HEAD_REPO" != "$GH_REPO" ]; then
      errors+=("an approval PR must come from a branch of $GH_REPO, not from a fork")
    elif ! api_activity > "$work/activity.json"; then
      errors+=("could not read the repository activity API (see the log above), so the approval fails closed")
    else
      pushed_at="$(jq -r --arg sha "$HEAD_SHA" --arg ref "refs/heads/$HEAD_REF" \
        '[.[] | select(.after == $sha and .ref == $ref) | .timestamp | sub("\\.[0-9]+"; "") | fromdateiso8601 | floor] | max // empty' \
        "$work/activity.json" 2>/dev/null)" || pushed_at=""
      label_at="$(jq -rn --arg t "$label_at" '$t | sub("\\.[0-9]+"; "") | fromdateiso8601 | floor' 2>/dev/null)" || label_at=""
      if ! [[ "$pushed_at" =~ ^[0-9]+$ && "$label_at" =~ ^[0-9]+$ ]]; then
        errors+=("cannot tell when the head commit was pushed to $HEAD_REF (repository activity), so the approval fails closed: $OWNER removes and re-adds spec-approved")
      elif ! [ "$label_at" -gt "$pushed_at" ]; then
        # Written as "not later" so an unreadable comparison fails closed too.
        errors+=("spec-approved was added before the latest push: $OWNER removes and re-adds it to approve this commit")
      fi
    fi
  fi

  # 6. Rules file changes keep every rule matching a file
  if jq -e --arg r "$RULES_REL" '[.[] | select(.filename == $r and .status != "removed")] | length > 0' "$files_json" >/dev/null; then
    api_blob "$(jq -r --arg r "$RULES_REL" '.[] | select(.filename == $r) | .sha' "$files_json")" "$work/head-rules.conf"
    { git -C "$REPO_ROOT" ls-files; jq -r '.[] | select(.status != "removed") | .filename' "$files_json"; } > "$work/all-files"
    if ! bash "$SCRIPT_DIR/classify-tier.sh" --check-rules --rules "$work/head-rules.conf" \
           --files-from "$work/all-files" > "$work/check-rules" 2>&1; then
      errors+=("the changed rules file has a rule that matches no file, or a bad line: $(tr '\n' ' ' < "$work/check-rules")")
    fi
  elif [ -z "$FIXTURES" ] && ! bash "$SCRIPT_DIR/classify-tier.sh" --check-rules --rules "$REPO_ROOT/$RULES_REL" > "$work/check-rules" 2>&1; then
    echo "::warning::rules on main have unmatched patterns: $(tr '\n' ' ' < "$work/check-rules")"
  fi

  # 7. Report
  local verdict="success" desc
  [ "${#errors[@]}" -eq 0 ] || verdict="failure"
  desc="Computed $computed"
  [ -n "$declared" ] && desc="$desc, declared $declared"
  [ "$verdict" = "failure" ] && desc="$desc: ${errors[0]}"
  desc="${desc:0:139}"
  {
    echo "## Risk tier: $computed"
    echo
    echo "- Declared: ${declared:-none}${declared_from:+ ($declared_from)}"
    echo "- Files: $n"
    echo "- Verdict: $verdict"
    if [ "${#errors[@]}" -gt 0 ]; then
      echo; echo "### Problems"; printf -- '- %s\n' "${errors[@]}"
    fi
    echo; echo "### Paths"; echo; echo '```'; printf '%s\n' "$explain" | head -n 200; echo '```'
    if [ -n "$lint_out" ]; then echo; echo "### Spec lint"; echo; echo '```'; printf '%s\n' "$lint_out"; echo '```'; fi
    echo; echo "Rules: \`$RULES_REL\` on main. Tiers: \`.ai/risk-tiers.md\`."
  } > "$work/summary.md"
  # The summary quotes PR data (paths, spec text): pause workflow commands so
  # a line starting with "::" cannot act as one.
  local stop=""
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    stop="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"
    echo "::stop-commands::$stop"
  fi
  cat "$work/summary.md"
  if [ -n "$stop" ]; then echo "::$stop::"; fi
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$work/summary.md" >> "$GITHUB_STEP_SUMMARY"; fi

  # 8. Writes: labels and the commit status. merge-green counts any status
  # that is not success as a failure, so a Dependabot-only PR always gets
  # success: its gate is merge-green, and this check only reports on it.
  local state="$verdict" posted=1
  if [ "$dependabot_only" = "1" ]; then state="success"; fi
  if [ "$DRY_RUN" = "0" ]; then
    write_label "$computed" || echo "::warning::could not set the tier label"
    if ! gh api "repos/$GH_REPO/statuses/$HEAD_SHA" -f state="$state" -f context="factory/risk-tier" \
           -f description="$desc" ${RUN_URL:+-f target_url="$RUN_URL"} >/dev/null; then
      posted=0
      echo "::error::could not post the factory/risk-tier status"
    fi
  fi

  if [ "$verdict" = "failure" ]; then
    local e
    for e in "${errors[@]}"; do printf '::error::%s\n' "$(printf '%s' "$e" | tr '\r\n' '  ')"; done
    if [ "$dependabot_only" = "1" ]; then
      echo "Dependabot PR: reported only, never failed here (the Dependabot gate merges it)."
    elif [ "$DRY_RUN" = "0" ] && [ "$posted" = "1" ]; then
      echo "The verdict is the factory/risk-tier status; this job does not fail on it."
    fi
  fi
  return "$(job_rc "$verdict" "$dependabot_only" "$DRY_RUN" "$posted")"
}

# job_rc <verdict> <dependabot_only> <dry_run> <status_posted>: the exit code.
# In CI the verdict is the factory/risk-tier commit status, never the job. A
# job that failed on a verdict would leave its failed check run on the head
# commit after the author fixes the PR body: each event starts a new workflow
# run (a new check suite), and the old failed run stays in the PR's check
# rollup until someone re-runs it or the head moves. A newer status with the
# same context replaces the old one. So the job fails only when the status
# could not be posted (a failed post must not leave an older success status
# standing behind a green job), and dry runs (local, self-tests) still fail on
# a failed verdict. Errors elsewhere still fail the job through set -e.
job_rc() {
  local verdict="$1" dependabot_only="$2" dry_run="$3" posted="$4"
  if [ "$dry_run" = "0" ] && [ "$posted" != "1" ]; then echo 1; return; fi
  if [ "$verdict" != "failure" ] || [ "$dependabot_only" = "1" ] || [ "$dry_run" = "0" ]; then echo 0; return; fi
  echo 1
}

write_label() {
  local want="tier:$1" t color current
  if [ "$HEAD_REPO" != "$GH_REPO" ]; then echo "Fork PR: no labels."; return 0; fi
  for t in T0:c2e0c6 T1:bfd4f2 T2:fbca04 T3:b60205; do
    color="${t#*:}"; t="tier:${t%%:*}"
    gh label create "$t" --color "$color" --description "Risk tier, set by factory-tier (.ai/risk-tiers.md)" \
      --repo "$GH_REPO" >/dev/null 2>&1 || true
  done
  current="$(gh api "repos/$GH_REPO/issues/$PR/labels" --jq '.[].name')"
  while IFS= read -r t; do
    case "$t" in tier:T[0-3]) [ "$t" = "$want" ] || gh api -X DELETE "repos/$GH_REPO/issues/$PR/labels/${t/:/%3A}" >/dev/null ;; esac
  done <<< "$current"
  grep -qxF "$want" <<< "$current" || gh api "repos/$GH_REPO/issues/$PR/labels" -f "labels[]=$want" >/dev/null
}

# --- self-test (offline, fixtures only) ------------------------------------------
self_test() {
  local tmp fail=0 out rc
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  local SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  local SHA2=cccccccccccccccccccccccccccccccccccccccc
  local SHA3=dddddddddddddddddddddddddddddddddddddddd
  local DEP_ONLY='[{"author":{"login":"dependabot[bot]"},"commit":{"verification":{"verified":true}}}]'
  local commits="$DEP_ONLY"

  # case_ <name> <want-rc> <needle> <files.json> <labels.json> <events.json> <activity.json> [env...]
  # commits.json is $commits (Dependabot-only unless a case sets it).
  case_() {
    local name="$1" want="$2" needle="$3" files="$4" labels="$5" events="$6" activity="$7"; shift 7
    local d="$tmp/case$RANDOM$RANDOM"
    mkdir -p "$d"
    printf '%s' "$files" > "$d/files.json"
    printf '%s' "$labels" > "$d/labels.json"
    printf '%s' "$events" > "$d/events.json"
    printf '%s' "$activity" > "$d/activity.json"
    printf '%s' "$commits" > "$d/commits.json"
    cp -R "$tmp/blobs" "$d/blobs"
    cp -R "$tmp/base" "$d/base"
    out="$(env GH_REPO=o/r PR=1 HEAD_SHA=abc HEAD_REF=feature/x HEAD_REPO=o/r AUTHOR=someone OWNER=owner PR_BODY="" "$@" \
            bash "$0" --fixtures "$d" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" = "$want" ] && grep -qF -- "$needle" <<< "$out"; then echo "  ok    $name"
    else echo "  FAIL  $name (rc=$rc want $want, looked for '$needle')"; printf '%s\n' "$out" | sed 's/^/        /' | head -30; fail=1; fi
  }

  # Head blobs and specs on main
  mkdir -p "$tmp/blobs" "$tmp/base/specs/features"
  cp "$REPO_ROOT/specs/templates/feature-spec.md" "$tmp/blobs/$SHA"
  yq --front-matter=process -i '.id = "ZZ-SELFTEST-1" | .status = "approved" | .approved_by = "owner" | .approved_at = "2026-12-18"' "$tmp/blobs/$SHA"
  cp "$REPO_ROOT/specs/templates/feature-spec.md" "$tmp/blobs/$SHA2"
  yq --front-matter=process -i '.id = "ZZ-RENAME-1" | .status = "approved" | .approved_by = "owner" | .approved_at = "2026-12-18"' "$tmp/blobs/$SHA2"
  cp "$tmp/blobs/$SHA2" "$tmp/base/specs/features/zz-rename-old.md"
  printf '# FAC-OK\n\nNo front matter any more.\n' > "$tmp/blobs/$SHA3"
  cp "$REPO_ROOT/specs/templates/feature-spec.md" "$tmp/base/specs/features/fac-ok.md"
  yq --front-matter=process -i '.id = "FAC-OK" | .status = "approved" | .approved_by = "owner" | .approved_at = "2026-12-18"' "$tmp/base/specs/features/fac-ok.md"
  cp "$REPO_ROOT/specs/templates/feature-spec.md" "$tmp/base/specs/features/fac-draft.md"
  yq --front-matter=process -i '.id = "FAC-DRAFT"' "$tmp/base/specs/features/fac-draft.md"
  printf -- '---\nid: FAC-NOTIER\nstatus: approved\napproved_by: owner\n---\n# x\n' > "$tmp/base/specs/features/fac-notier.md"
  cp "$tmp/base/specs/features/fac-ok.md" "$tmp/base/specs/features/fac-link.yaml"
  yq --front-matter=process -i '.id = "FAC-LINK"' "$tmp/base/specs/features/fac-link.yaml"
  ln -s fac-link.yaml "$tmp/base/specs/features/fac-link.md"

  local escrow='[{"filename":"server/src/Services/EscrowService.cs","status":"modified","patch":"@@ -1 +1 @@\n-a\n+b"}]'
  local help='[{"filename":"mobile/test/features/help/help_screen_test.dart","status":"modified","patch":"@@ -1 +1 @@\n-a\n+b"}]'
  local lock='[{"filename":"mobile/pubspec.lock","status":"modified","patch":"@@ -1 +1 @@\n-a\n+b"}]'
  # A role check in a file whose name holds a newline, with a decoy named like
  # the text after the newline; and the same trick with a tab.
  local nl='[{"filename":"README.md","status":"modified","patch":"@@ -1 +1 @@\n-a\n+b"},{"filename":"server/src/x\nzz/Decoy.cs","status":"added","patch":"@@ -0,0 +1 @@\n+if (user.Role != UserRole.Buyer) return;"},{"filename":"zz/Decoy.cs","status":"added","patch":"@@ -0,0 +1 @@\n+// decoy"}]'
  local tab='[{"filename":"server/src/x.cs\tzz/Role.cs","status":"added","patch":"@@ -0,0 +1 @@\n+if (user.Role != UserRole.Buyer) return;"},{"filename":"server/src/x.cs","status":"added","patch":"@@ -0,0 +1 @@\n+// decoy"}]'

  case_ "escrow change computes T3"             0 "Risk tier: T3" "$escrow" '[]' '[]' '[]'
  case_ "declared T1 on escrow fails"           1 "below the computed tier T3" "$escrow" '[]' '[]' '[]' PR_BODY=$'Fix\r\nDeclared-Tier: T1\r\n'
  case_ "declared T3 on escrow passes"          0 "Verdict: success" "$escrow" '[]' '[]' '[]' PR_BODY='Declared-Tier: T3'
  case_ "mid-line Declared-Tier is ignored"     1 "Declared: T1 (PR body)" "$escrow" '[]' '[]' '[]' PR_BODY=$'Declared-Tier: T1\nChange it to `Declared-Tier: T3` later.'
  case_ "last Declared-Tier line wins"          0 "Declared: T3 (PR body)" "$escrow" '[]' '[]' '[]' PR_BODY=$'Declared-Tier: T1\nDeclared-Tier: T3'
  case_ "test-only change is T1"                0 "Risk tier: T1" "$help" '[]' '[]' '[]'
  case_ "newline in a path fails closed at T3"  1 "Risk tier: T3" "$nl" '[]' '[]' '[]' PR_BODY='Declared-Tier: T2'
  case_ "tab in a path fails closed"            1 "control character" "$tab" '[]' '[]' '[]'
  case_ "workflow commands are paused"          0 "::stop-commands::" "$help" '[]' '[]' '[]' GITHUB_ACTIONS=true

  # Dependabot
  case_ "dependabot lockfile is T0"             0 "Risk tier: T0" "$lock" '[]' '[]' '[]' AUTHOR='dependabot[bot]'
  case_ "dependabot never fails the job"        0 "never failed here" "$escrow" '[]' '[]' '[]' AUTHOR='dependabot[bot]' PR_BODY='Declared-Tier: T0'
  commits='[{"author":{"login":"dependabot[bot]"},"commit":{"verification":{"verified":true}}},{"author":{"login":"someone"},"commit":{"verification":{"verified":false}}}]'
  case_ "dependabot PR with others' commits fails" 1 "commits by others" "$lock" '[]' '[]' '[]' AUTHOR='dependabot[bot]'
  case_ "dependabot PR with others' commits is tiered as human" 1 "Risk tier: T2" "$lock" '[]' '[]' '[]' AUTHOR='dependabot[bot]'
  commits='[{"author":{"login":"dependabot[bot]"},"commit":{"verification":{"verified":false}}}]'
  case_ "unverified dependabot commit counts as others" 1 "commits by others" "$lock" '[]' '[]' '[]' AUTHOR='dependabot[bot]'
  commits="$DEP_ONLY"

  # Factory branches
  local f_del='[{"filename":"mobile/test/features/help/help_screen_test.dart","status":"modified","patch":"@@ -1 +1 @@\n-a\n+b"},{"filename":"specs/features/fac-ok.md","status":"removed","patch":"@@ -1 +0,0 @@\n-x"}]'
  local f_strip="[{\"filename\":\"specs/features/fac-ok.md\",\"status\":\"modified\",\"sha\":\"$SHA3\",\"patch\":\"@@ -1 +1 @@\\n-x\\n+y\"}]"
  local f_move='[{"filename":"docs/old/fac-ok.md","previous_filename":"specs/features/fac-ok.md","status":"renamed","patch":"@@ -1 +1 @@\n-x\n+y"}]'
  case_ "factory branch without spec fails"     1 "no spec on main has that id" "$help" '[]' '[]' '[]' HEAD_REF=factory/NOPE-1
  case_ "factory branch, approved spec passes"  0 "Declared: T1" "$help" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK
  case_ "factory branch, approved T1 on escrow" 1 "below the computed tier T3" "$escrow" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK
  case_ "factory branch, draft spec fails"      1 "is not approved by owner" "$help" '[]' '[]' '[]' HEAD_REF=factory/FAC-DRAFT
  local f_scope='[{"filename":"mobile/test/features/help/help_screen_test.dart","status":"modified","patch":"@@ -1 +1 @@\n-a\n+b"},{"filename":"mobile/lib/main.dart","status":"modified","patch":"@@ -1 +1 @@\n-a\n+b"}]'
  local f_guard='[{"filename":"mobile/test/features/help/help_screen_test.dart","status":"modified","patch":"@@ -1 +1 @@\n-a\n+b"},{"filename":".github/workflows/pr-validation.yml","status":"modified","patch":"@@ -1 +1 @@\n-a\n+b"}]'
  local f_guard_mv='[{"filename":"mobile/test/features/help/hooks.sh","previous_filename":".claude/hooks/pre_tool_use.sh","status":"renamed","patch":"@@ -1 +1 @@\n-a\n+b"}]'
  case_ "factory branch outside scope fails"    1 "factory branch: outside scope: mobile/lib/main.dart" "$f_scope" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK
  case_ "factory branch on a guardrail fails"   1 "factory branch: guardrail: .github/workflows/pr-validation.yml" "$f_guard" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK
  case_ "factory branch renaming a guardrail"   1 "factory branch: guardrail: .claude/hooks/pre_tool_use.sh" "$f_guard_mv" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK
  case_ "guardrails checked without a spec"     1 "factory branch: guardrail: .github/workflows/pr-validation.yml" "$f_guard" '[]' '[]' '[]' HEAD_REF=factory/NOPE-1
  case_ "human branch may change workflows"     0 "Verdict: success" "$f_guard" '[]' '[]' '[]' PR_BODY='Declared-Tier: T3'
  case_ "factory branch, spec without scope"    1 "fails closed" "$help" '[]' '[]' '[]' HEAD_REF=factory/FAC-NOTIER
  case_ "factory branch, no risk_tier fails"    1 "no valid risk_tier" "$help" '[]' '[]' '[]' HEAD_REF=factory/FAC-NOTIER
  case_ "factory branch, symlinked spec fails"  1 "no spec on main has that id" "$help" '[]' '[]' '[]' HEAD_REF=factory/FAC-LINK
  case_ "factory branch deleting a spec fails"  1 "factory branches may not change" "$f_del" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK
  case_ "factory branch stripping a spec fails" 1 "factory branches may not change" "$f_strip" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK
  case_ "factory branch moving a spec out fails" 1 "factory branches may not change" "$f_move" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK

  # Approvals: the owner's label at 10:05, pushes of the head commit "abc"
  local spec="[{\"filename\":\"specs/features/zz-selftest.md\",\"status\":\"added\",\"sha\":\"$SHA\",\"patch\":\"@@ -0,0 +1 @@\\n+x\"}]"
  local mixed="[{\"filename\":\"specs/features/zz-selftest.md\",\"status\":\"added\",\"sha\":\"$SHA\",\"patch\":\"@@ -0,0 +1 @@\\n+x\"},{\"filename\":\"mobile/test/a_test.dart\",\"status\":\"added\",\"patch\":\"@@ -0,0 +1 @@\\n+x\"}]"
  local crafted="[{\"filename\":\"specs/features/BACKLOG.md?ref=main#.md\",\"status\":\"added\",\"sha\":\"$SHA\",\"patch\":\"@@ -0,0 +1 @@\\n+x\"}]"
  local renamed="[{\"filename\":\"specs/features/zz-rename-new.md\",\"previous_filename\":\"specs/features/zz-rename-old.md\",\"status\":\"renamed\",\"sha\":\"$SHA2\",\"patch\":\"@@ -1 +1 @@\\n-x\\n+y\"}]"
  local by_owner='[{"event":"labeled","label":{"name":"spec-approved"},"actor":{"login":"owner"},"created_at":"2026-12-18T10:05:00Z"}]'
  local by_other='[{"event":"labeled","label":{"name":"spec-approved"},"actor":{"login":"owner"},"created_at":"2026-12-18T10:01:00Z"},{"event":"unlabeled","label":{"name":"spec-approved"},"actor":{"login":"bot"},"created_at":"2026-12-18T10:02:00Z"},{"event":"labeled","label":{"name":"spec-approved"},"actor":{"login":"bot"},"created_at":"2026-12-18T10:05:00Z"}]'
  local P='"activity_type":"push","ref":"refs/heads/feature/x"'
  local before="[{$P,\"after\":\"abc\",\"timestamp\":\"2026-12-18T10:00:00Z\"}]"
  local after="[{$P,\"after\":\"abc\",\"timestamp\":\"2026-12-18T10:10:00Z\"},{$P,\"after\":\"old\",\"timestamp\":\"2026-12-18T09:00:00Z\"}]"
  local same="[{$P,\"after\":\"abc\",\"timestamp\":\"2026-12-18T10:05:00Z\"}]"
  local again="[{$P,\"after\":\"abc\",\"timestamp\":\"2026-12-18T10:06:00Z\"},{$P,\"after\":\"def\",\"timestamp\":\"2026-12-18T10:02:00Z\"},{$P,\"after\":\"abc\",\"timestamp\":\"2026-12-18T10:00:00Z\"}]"
  local other_ref='[{"activity_type":"push","ref":"refs/heads/other","after":"abc","timestamp":"2026-12-18T10:00:00Z"}]'
  local L='["spec-approved"]'
  case_ "approval without label fails"          1 "needs the spec-approved label" "$spec" '[]' '[]' "$before"
  case_ "owner label after the head push passes" 0 "Verdict: success" "$spec" "$L" "$by_owner" "$before"
  case_ "push after the label fails"            1 "added before the latest push" "$spec" "$L" "$by_owner" "$after"
  case_ "label in the push's second fails"      1 "added before the latest push" "$spec" "$L" "$by_owner" "$same"
  case_ "head pushed again after label fails"   1 "added before the latest push" "$spec" "$L" "$by_owner" "$again"
  case_ "no push record fails closed"           1 "cannot tell when" "$spec" "$L" "$by_owner" '[]'
  case_ "push on another branch fails closed"   1 "cannot tell when" "$spec" "$L" "$by_owner" "$other_ref"
  case_ "label added by someone else fails"     1 "not by the owner" "$spec" "$L" "$by_other" "$before"
  case_ "approval PR from a fork fails"         1 "not from a fork" "$spec" "$L" "$by_owner" "$before" HEAD_REPO=someone/r
  case_ "approval PR with code fails"           1 "may change only specs/features/" "$mixed" "$L" "$by_owner" "$before"
  case_ "crafted spec file name fails"          1 "unexpected spec file name" "$crafted" "$L" "$by_owner" "$before"
  case_ "factory branch editing a spec fails"   1 "factory branches may not change" "$spec" "$L" "$by_owner" "$before" HEAD_REF=factory/FAC-OK
  case_ "renamed approved spec keeps its id"    0 "Verdict: success" "$renamed" "$L" "$by_owner" "$before"

  # job_rc <verdict> <dependabot_only> <dry_run> <status_posted> -> exit code
  local row got
  for row in "failure 0 0 1 0 CI failure, status posted: job stays green" \
             "failure 0 0 0 1 CI failure, status not posted: job fails" \
             "success 0 0 0 1 CI success, status not posted: job fails" \
             "success 0 0 1 0 CI success" \
             "failure 1 0 1 0 CI Dependabot-only failure" \
             "failure 0 1 1 1 dry-run failure exits 1" \
             "failure 1 1 1 0 dry-run Dependabot-only failure" \
             "success 0 1 1 0 dry-run success"; do
    set -- $row
    got="$(job_rc "$1" "$2" "$3" "$4")"
    if [ "$got" = "$5" ]; then echo "  ok    job_rc: ${*:6}"
    else echo "  FAIL  job_rc: ${*:6} (got $got want $5)"; fail=1; fi
  done

  if [ "$fail" = "0" ]; then echo "self-test passed"; return 0; fi
  echo "self-test FAILED"; return 1
}

if [ "$SELF_TEST" = "1" ]; then self_test; exit $?; fi
run
