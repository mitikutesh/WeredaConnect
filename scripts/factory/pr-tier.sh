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
# Verdict (exit 1 when any of these fails; Dependabot PRs always exit 0):
#   - declared tier >= computed tier. Declared: a factory/<spec-id> branch
#     takes risk_tier from that spec on main; other PRs a "Declared-Tier: Tn"
#     body line; no declaration means label only
#   - a factory/<spec-id> branch names a spec on main that the owner approved
#   - every changed factory spec passes scripts/factory/check-spec.sh
#   - a PR that approves or edits an approved spec changes only specs/features/
#     files, carries the spec-approved label last added by the owner, and the
#     owner added it while the PR's current head commit was its head
#   - a PR that changes the rules file keeps every rule matching a file
#
# Approval record: when the owner adds spec-approved, the run for that label
#   event posts the status factory/spec-approval on the head commit the event
#   names. A later push makes a new head without that status, so the owner
#   removes and re-adds the label to approve the new commit.
#
# Inputs (env): GH_REPO PR OWNER, optional RUN_URL, GITHUB_STEP_SUMMARY and the
#   label event (EVENT_ACTION EVENT_LABEL EVENT_SENDER EVENT_HEAD_SHA). The PR
#   itself (head, branch, author, body) is read from the API. Self-tests set
#   HEAD_SHA HEAD_REF HEAD_REPO AUTHOR PR_BODY directly.
#
# Usage:
#   GH_REPO=mitikutesh/WeredaConnect bash scripts/factory/pr-tier.sh --pr 547 --dry-run
#   bash scripts/factory/pr-tier.sh --self-test
#   (the workflow runs it with no flags)
#
#   --dry-run          compute and print, but write no label and no status
#   --fixtures <dir>   read files.json, events.json, labels.json, statuses.json
#                      and blobs/<sha> from <dir> instead of the API (implies
#                      --dry-run)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
RULES_REL=".ai/factory/risk-tiers.conf"
DRY_RUN=0
FIXTURES=""
SELF_TEST=0
PR="${PR:-}"

while [ $# -gt 0 ]; do
  case "$1" in
    --pr)        PR="${2:?--pr needs a number}"; shift 2 ;;
    --dry-run)   DRY_RUN=1; shift ;;
    --fixtures)  FIXTURES="${2:?--fixtures needs a dir}"; DRY_RUN=1; shift 2 ;;
    --self-test) SELF_TEST=1; shift ;;
    -h|--help)   sed -n '2,45p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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
api_statuses() {
  if [ -n "$FIXTURES" ]; then cat "$FIXTURES/statuses.json" 2>/dev/null || echo '[]'
  else gh api --paginate "repos/$GH_REPO/commits/$HEAD_SHA/statuses?per_page=100" | jq -s 'add // []'; fi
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
  local spec_id spec_file f status sha lint_out lint_rc flips labels last approved_sha="" errors=()
  local spec_status spec_by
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

  # 1. Files and patches, as data
  files_json="$work/files.json"
  api_files > "$files_json"
  n="$(jq 'length' "$files_json")"
  paths="$work/paths"; patch="$work/patch"
  jq -r '.[] | if .previous_filename then "\(.filename)\t\(.previous_filename)" else .filename end' "$files_json" > "$paths"
  jq -r '.[] | select(.patch != null) | "--- a/\(.previous_filename // .filename)\n+++ b/\(.filename)\n\(.patch)"' "$files_json" > "$patch"

  # 2. Computed tier (rules and classifier from main)
  computed="$(bash "$SCRIPT_DIR/classify-tier.sh" --rules "$REPO_ROOT/$RULES_REL" \
                --content "$patch" --actor "$AUTHOR" --explain < "$paths" 2> "$work/explain")"
  explain="$(cat "$work/explain")"
  if [ "$n" -ge 3000 ]; then
    computed="T3"; explain="$explain"$'\n'"T3  (PR has 3000+ files: the API list is truncated, fails closed)"
  fi

  # 3. Declared tier
  case "$HEAD_REF" in
    factory/*)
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

  # 4. Changed factory specs: lint the PR's version, find approvals
  mkdir -p "$work/head"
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
                 --head-root "$work/head" --base-dir "$base" "${spec_paths[@]}" 2>&1)" || lint_rc=$?
    [ "$lint_rc" = "0" ] || errors+=("spec lint failed (see below)")
    flips="$(printf '%s\n' "$lint_out" | sed -n 's/^owner-approval-needed: //p')"
  fi

  # 5. Approval PRs. The owner adding spec-approved approves the head commit
  # named by that label event; the record is the status factory/spec-approval.
  if [ "${EVENT_ACTION:-}" = "labeled" ] && [ "${EVENT_LABEL:-}" = "spec-approved" ] \
     && [ "${EVENT_SENDER:-}" = "$OWNER" ] && [ -n "${EVENT_HEAD_SHA:-}" ]; then
    approved_sha="$EVENT_HEAD_SHA"
    if [ "$DRY_RUN" = "0" ]; then
      gh api "repos/$GH_REPO/statuses/$approved_sha" -f state=success -f context="factory/spec-approval" \
        -f description="spec-approved added by $OWNER for this commit" >/dev/null \
        || errors+=("could not record the approval status on $approved_sha")
    fi
  fi
  if [ -n "$flips" ]; then
    if jq -e '[.[] | select((.filename | startswith("specs/features/")) | not)] | length > 0' "$files_json" >/dev/null; then
      errors+=("this PR approves or edits an approved spec, so it may change only specs/features/ files")
    fi
    labels="$(api_labels)"
    last="$(api_events | jq -r '[.[] | select((.event == "labeled" or .event == "unlabeled") and .label.name == "spec-approved")] | last // {} | "\(.event // "")\t\(.actor.login // "")"')"
    if ! jq -e 'index("spec-approved")' <<< "$labels" >/dev/null; then
      errors+=("this PR approves or edits an approved spec, so it needs the spec-approved label, added by $OWNER")
    elif [ "$last" != "labeled	$OWNER" ]; then
      errors+=("the spec-approved label was last added by '${last#*	}', not by the owner $OWNER")
    elif [ "$approved_sha" != "$HEAD_SHA" ] && ! api_statuses | jq -e \
           '[.[] | select(.context == "factory/spec-approval")] | first // {} | .state == "success" and .creator.login == "github-actions[bot]"' >/dev/null; then
      errors+=("spec-approved was added before the latest commit: $OWNER removes and re-adds it to approve this commit")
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
  # that is not success as a failure, so a Dependabot PR always gets success:
  # its gate is merge-green, and this check only reports on it.
  local state="$verdict"
  if [ "$AUTHOR" = "dependabot[bot]" ]; then state="success"; fi
  if [ "$DRY_RUN" = "0" ]; then
    write_label "$computed" || echo "::warning::could not set the tier label"
    gh api "repos/$GH_REPO/statuses/$HEAD_SHA" -f state="$state" -f context="factory/risk-tier" \
      -f description="$desc" ${RUN_URL:+-f target_url="$RUN_URL"} >/dev/null \
      || echo "::warning::could not post the factory/risk-tier status"
  fi

  if [ "$verdict" = "failure" ]; then
    local e
    for e in "${errors[@]}"; do printf '::error::%s\n' "$(printf '%s' "$e" | tr '\r\n' '  ')"; done
    if [ "$AUTHOR" = "dependabot[bot]" ]; then
      echo "Dependabot PR: reported only, never failed here (the Dependabot gate merges it)."
      return 0
    fi
    return 1
  fi
  return 0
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

  # case_ <name> <want-rc> <needle> <files.json> <labels.json> <events.json> <statuses.json> [env...]
  case_() {
    local name="$1" want="$2" needle="$3" files="$4" labels="$5" events="$6" statuses="$7"; shift 7
    local d="$tmp/case$RANDOM$RANDOM"
    mkdir -p "$d"
    printf '%s' "$files" > "$d/files.json"
    printf '%s' "$labels" > "$d/labels.json"
    printf '%s' "$events" > "$d/events.json"
    printf '%s' "$statuses" > "$d/statuses.json"
    cp -R "$tmp/blobs" "$d/blobs"
    cp -R "$tmp/base" "$d/base"
    out="$(env GH_REPO=o/r PR=1 HEAD_SHA=abc HEAD_REF=feature/x AUTHOR=someone OWNER=owner PR_BODY="" "$@" \
            bash "$0" --fixtures "$d" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" = "$want" ] && grep -qF -- "$needle" <<< "$out"; then echo "  ok    $name"
    else echo "  FAIL  $name (rc=$rc want $want, looked for '$needle')"; printf '%s\n' "$out" | sed 's/^/        /' | head -30; fail=1; fi
  }

  # Head blobs and specs on main
  mkdir -p "$tmp/blobs" "$tmp/base/specs/features"
  cp "$REPO_ROOT/specs/templates/feature-spec.md" "$tmp/blobs/$SHA"
  yq --front-matter=process -i '.id = "ZZ-SELFTEST-1" | .status = "approved" | .approved_by = "owner" | .approved_at = "2026-12-18"' "$tmp/blobs/$SHA"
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

  case_ "escrow change computes T3"             0 "Risk tier: T3" "$escrow" '[]' '[]' '[]'
  case_ "declared T1 on escrow fails"           1 "below the computed tier T3" "$escrow" '[]' '[]' '[]' PR_BODY=$'Fix\r\nDeclared-Tier: T1\r\n'
  case_ "declared T3 on escrow passes"          0 "Verdict: success" "$escrow" '[]' '[]' '[]' PR_BODY='Declared-Tier: T3'
  case_ "test-only change is T1"                0 "Risk tier: T1" "$help" '[]' '[]' '[]'
  case_ "dependabot lockfile is T0"             0 "Risk tier: T0" "$lock" '[]' '[]' '[]' AUTHOR='dependabot[bot]'
  case_ "dependabot never fails the job"        0 "never failed here" "$escrow" '[]' '[]' '[]' AUTHOR='dependabot[bot]' PR_BODY='Declared-Tier: T0'
  case_ "factory branch without spec fails"     1 "no spec on main has that id" "$help" '[]' '[]' '[]' HEAD_REF=factory/NOPE-1
  case_ "factory branch, approved spec passes"  0 "Declared: T1" "$help" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK
  case_ "factory branch, approved T1 on escrow" 1 "below the computed tier T3" "$escrow" '[]' '[]' '[]' HEAD_REF=factory/FAC-OK
  case_ "factory branch, draft spec fails"      1 "is not approved by owner" "$help" '[]' '[]' '[]' HEAD_REF=factory/FAC-DRAFT
  case_ "factory branch, no risk_tier fails"    1 "no valid risk_tier" "$help" '[]' '[]' '[]' HEAD_REF=factory/FAC-NOTIER
  case_ "factory branch, symlinked spec fails"  1 "no spec on main has that id" "$help" '[]' '[]' '[]' HEAD_REF=factory/FAC-LINK
  case_ "workflow commands are paused"          0 "::stop-commands::" "$help" '[]' '[]' '[]' GITHUB_ACTIONS=true

  # Approvals
  local spec="[{\"filename\":\"specs/features/zz-selftest.md\",\"status\":\"added\",\"sha\":\"$SHA\",\"patch\":\"@@ -0,0 +1 @@\\n+x\"}]"
  local mixed="[{\"filename\":\"specs/features/zz-selftest.md\",\"status\":\"added\",\"sha\":\"$SHA\",\"patch\":\"@@ -0,0 +1 @@\\n+x\"},{\"filename\":\"mobile/test/a_test.dart\",\"status\":\"added\",\"patch\":\"@@ -0,0 +1 @@\\n+x\"}]"
  local crafted="[{\"filename\":\"specs/features/BACKLOG.md?ref=main#.md\",\"status\":\"added\",\"sha\":\"$SHA\",\"patch\":\"@@ -0,0 +1 @@\\n+x\"}]"
  local by_owner='[{"event":"labeled","label":{"name":"spec-approved"},"actor":{"login":"owner"}}]'
  local by_other='[{"event":"labeled","label":{"name":"spec-approved"},"actor":{"login":"owner"}},{"event":"unlabeled","label":{"name":"spec-approved"},"actor":{"login":"bot"}},{"event":"labeled","label":{"name":"spec-approved"},"actor":{"login":"bot"}}]'
  local st_ok='[{"context":"factory/spec-approval","state":"success","creator":{"login":"github-actions[bot]"}}]'
  local st_forged='[{"context":"factory/spec-approval","state":"success","creator":{"login":"someone"}}]'
  local L='["spec-approved"]'
  local NOW=(EVENT_ACTION=labeled EVENT_LABEL=spec-approved EVENT_SENDER=owner EVENT_HEAD_SHA=abc)
  case_ "approval without label fails"          1 "needs the spec-approved label" "$spec" '[]' '[]' '[]'
  case_ "owner labels the head: passes"         0 "Verdict: success" "$spec" "$L" "$by_owner" '[]' "${NOW[@]}"
  case_ "approval status on head passes"        0 "Verdict: success" "$spec" "$L" "$by_owner" "$st_ok"
  case_ "push after the label fails"            1 "added before the latest commit" "$spec" "$L" "$by_owner" '[]'
  case_ "label event for an older head fails"   1 "added before the latest commit" "$spec" "$L" "$by_owner" '[]' EVENT_ACTION=labeled EVENT_LABEL=spec-approved EVENT_SENDER=owner EVENT_HEAD_SHA=old
  case_ "approval status by others fails"       1 "added before the latest commit" "$spec" "$L" "$by_owner" "$st_forged"
  case_ "label added by someone else fails"     1 "not by the owner" "$spec" "$L" "$by_other" "$st_ok"
  case_ "label event by someone else fails"     1 "added before the latest commit" "$spec" "$L" "$by_owner" '[]' EVENT_ACTION=labeled EVENT_LABEL=spec-approved EVENT_SENDER=bot EVENT_HEAD_SHA=abc
  case_ "approval PR with code fails"           1 "may change only specs/features/" "$mixed" "$L" "$by_owner" "$st_ok"
  case_ "crafted spec file name fails"          1 "unexpected spec file name" "$crafted" "$L" "$by_owner" "$st_ok"
  case_ "factory branch editing a spec fails"   1 "factory branches may not change specs" "$spec" "$L" "$by_owner" "$st_ok" HEAD_REF=factory/FAC-OK

  if [ "$fail" = "0" ]; then echo "self-test passed"; return 0; fi
  echo "self-test FAILED"; return 1
}

if [ "$SELF_TEST" = "1" ]; then self_test; exit $?; fi
run
