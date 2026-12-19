#!/usr/bin/env bash
# scripts/factory/gate.sh
#
# The factory's gate: the required-checks aggregator for a factory PR. It
# never merges and never approves.
#
# WHY:
#   This is a private repo on the free plan: no branch protection, no required
#   checks. So one place decides whether a factory PR is READY_FOR_APPROVAL,
#   from every station's result, the way merge-green decides for Dependabot
#   (.github/workflows/dependabot-auto-merge.yml). Ready means the owner may
#   review and merge it; the owner always merges.
#
# Ready when all of these hold, else changes are requested:
#   - validation (PR Validation) succeeded
#   - the commit statuses factory/risk-tier, factory/holdouts and
#     factory/review on the head are success (missing or pending is not), and
#     each was posted by the factory's own workflow: its target_url is a run of
#     this repo from factory-stations.yml, or from factory-tier.yml (tier) or
#     factory-holdouts.yml (holdouts), started by pull_request_target or
#     workflow_dispatch. Any workflow with statuses: write could post the same
#     context, so a status from anywhere else counts as untrusted.
#   - the PR is not tier:T3 (T3 is always human-led)
#
# With --post-review it first turns the reviewer's structured verdict into the
# status factory/review: success when the verdict is approve and no finding is
# a blocker or major, failure otherwise, error when there is no valid verdict.
#
# It then sets one of the labels READY_FOR_APPROVAL or factory:changes-requested,
# posts the status factory/gate, keeps one summary comment up to date, and
# with --run appends to .ai/runs/<id>/events.jsonl: STATION_RESULT per station,
# HOLDOUT_RESULT per scenario, REVIEW_FINDINGS, AGENT_USAGE (reviewer) and the
# DECISION (READY_FOR_APPROVAL or CHANGES_REQUESTED). Event schema: .ai/factory.md.
#
# Usage:
#   GH_REPO=o/r RUN_URL=<this run> bash scripts/factory/gate.sh --pr <n> --validation <result>
#        [--review <review.json> [--post-review] [--review-job <result>]]
#        [--holdouts <results.json>] [--usage <file>] [--run <id>]
#        [--links <markdown>] [--dry-run]
#   bash scripts/factory/gate.sh --self-test
#
#   --validation  the PR Validation job result: success, failure, cancelled, skipped
#   --usage       the reviewer's usage line (scripts/factory/station.sh usage)
#   --fixtures <dir>  read pr.json, statuses.json, labels.json and runs.json
#                     ({"<run id>": {path, event}}) from <dir> (implies --dry-run)
# Exit: 0 decided (ready or not), 2 bad usage or API error.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"
MARKER="<!-- factory-gate -->"
PR=""; VALIDATION=""; REVIEW=""; POST_REVIEW=0; REVIEW_JOB=""; HOLDOUTS=""; USAGE=""
RUN=""; LINKS=""; DRY_RUN=0; FIXTURES=""
SERVER_URL="${GITHUB_SERVER_URL:-https://github.com}"
CONTEXTS="factory/risk-tier factory/holdouts factory/review"

die() { echo "gate: $*" >&2; exit 2; }

api() { # api <fixture name> <gh api args...>: a fixture file or the API
  local name="$1"; shift
  if [ -n "$FIXTURES" ]; then cat "$FIXTURES/$name.json" 2>/dev/null || echo '[]'
  else gh api "$@"; fi
}

# The newest status of each context on the head (the API lists newest first).
latest_status() { # latest_status <statuses.json> <context>  ->  "state<TAB>description<TAB>target_url"
  jq -r --arg c "$2" '[.[] | select(.context == $c)] | first // {state:"missing", description:"not reported"}
    | "\(.state)\t\(.description // "" | gsub("[\r\n\t|]"; " "))\t\(.target_url // "" | gsub("[\r\n\t ]"; ""))"' "$1"
}

# Text from a station into Markdown: no table pipes, backticks, HTML or mentions.
clean() { tr -cd '[:alnum:][:space:].,:;()_/#*+=!?-' | tr '\n\r\t' '   ' | cut -c1-"${1:-200}"; }
JQ_CLEAN='def c(n): tostring | gsub("[^A-Za-z0-9 .,:;()_/#*+=!?-]"; " ") | .[:n];'

# trusted <context> <target_url>: prints "yes" or why not.
trusted() {
  local ctx="$1" url="$2" id info path event allowed
  if [[ ! "$url" =~ ^${SERVER_URL}/${GH_REPO}/actions/runs/([0-9]{1,15})(/|$) ]]; then
    echo "not posted by a run of this repo"; return
  fi
  id="${BASH_REMATCH[1]}"
  if [ -n "$FIXTURES" ]; then info="$(jq -c --arg id "$id" '.[$id] // {}' "$FIXTURES/runs.json" 2>/dev/null || echo '{}')"
  else info="$(gh api "repos/$GH_REPO/actions/runs/$id" --jq '{path, event}' 2>/dev/null || echo '{}')"; fi
  path="$(jq -r '.path // "" | sub("@.*$"; "")' <<< "$info")"
  event="$(jq -r '.event // ""' <<< "$info")"
  case "$ctx" in
    factory/risk-tier) allowed=".github/workflows/factory-stations.yml .github/workflows/factory-tier.yml" ;;
    factory/holdouts)  allowed=".github/workflows/factory-stations.yml .github/workflows/factory-holdouts.yml" ;;
    *)                 allowed=".github/workflows/factory-stations.yml" ;;
  esac
  case " $allowed " in *" $path "*) ;; *) echo "posted by ${path:-an unknown workflow}"; return ;; esac
  case "$event" in pull_request_target|workflow_dispatch) echo "yes" ;; *) echo "posted by a ${event:-unknown} run" ;; esac
}

# review_status: "state<TAB>description" for factory/review from the reviewer's verdict.
review_status() {
  if [ -z "$REVIEW" ] || [ ! -s "$REVIEW" ]; then
    printf 'error\tThe reviewer gave no verdict (job %s)\n' "${REVIEW_JOB:-unknown}"; return
  fi
  if ! jq -e '(.verdict | IN("approve", "request_changes"))
             and (.findings | type == "array")
             and all(.findings[]; (.severity | IN("blocker", "major", "minor")))' "$REVIEW" >/dev/null 2>&1; then
    printf 'error\tThe reviewer verdict failed validation\n'; return
  fi
  jq -r '[.findings[] | .severity] as $s
    | ($s | map(select(. == "blocker")) | length) as $b
    | ($s | map(select(. == "major")) | length) as $M
    | ($s | map(select(. == "minor")) | length) as $m
    | if .verdict == "approve" and $b == 0 and $M == 0
      then "success\tApproved, \($m) minor findings"
      else "failure\tChanges requested: \($b) blocker, \($M) major, \($m) minor" end' "$REVIEW"
}

run() {
  local work pr sha labels statuses tier_label ready=1 rows="" ctx st desc url why n state reason
  : "${GH_REPO:?set GH_REPO}"
  [[ "$PR" =~ ^[1-9][0-9]{0,6}$ ]] || die "--pr needs a PR number"
  case "$VALIDATION" in success|failure|cancelled|skipped) ;; *) die "--validation must be success, failure, cancelled or skipped" ;; esac
  work="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$work'" EXIT

  api pr "repos/$GH_REPO/pulls/$PR" > "$work/pr.json"
  pr="$work/pr.json"
  sha="$(jq -r '.head.sha' "$pr")"
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "could not read the head of PR #$PR"
  api statuses "repos/$GH_REPO/commits/$sha/statuses?per_page=100" > "$work/statuses.json"
  statuses="$work/statuses.json"

  # The review status first, so the decision below reads it like any other.
  if [ "$POST_REVIEW" = 1 ]; then
    IFS=$'\t' read -r st desc < <(review_status)
    desc="$(printf '%s' "$desc" | clean 139)"
    echo "factory/review: $st: $desc"
    if [ "$DRY_RUN" = 1 ]; then echo "would post factory/review $st"
    else
      gh api "repos/$GH_REPO/statuses/$sha" -f state="$st" -f context=factory/review \
        -f description="$desc" ${RUN_URL:+-f target_url="$RUN_URL"} > /dev/null
    fi
    jq --arg st "$st" --arg d "$desc" --arg u "${RUN_URL:-}" \
      '[{context: "factory/review", state: $st, description: $d, target_url: $u}] + .' "$statuses" > "$work/s2.json"
    mv "$work/s2.json" "$statuses"
  fi

  labels="$(api labels "repos/$GH_REPO/issues/$PR/labels" --jq '[.[].name]' | jq -r '.[]')"
  tier_label="$(grep -E '^tier:T[0-3]$' <<< "$labels" | head -n1 || true)"

  # Validation
  if [ "$VALIDATION" = "success" ]; then st="success"; else st="failure"; ready=0; fi
  rows+="| Validation (PR Validation) | $st | job $VALIDATION |"$'\n'

  # Stations that post a status, from the factory's own workflows only
  : > "$work/station-results.tsv"
  for ctx in $CONTEXTS; do
    IFS=$'\t' read -r st desc url < <(latest_status "$statuses" "$ctx")
    if [ "$st" != "missing" ]; then
      why="$(trusted "$ctx" "$url")"
      if [ "$why" != "yes" ]; then desc="untrusted: $why"; st="untrusted"; fi
    fi
    [ "$st" = "success" ] || ready=0
    printf '%s\t%s\t%s\n' "$ctx" "$st" "$desc" >> "$work/station-results.tsv"
    rows+="| \`$ctx\` | $st | $(printf '%s' "$desc" | clean 140) |"$'\n'
  done

  if [ "$tier_label" = "tier:T3" ]; then
    ready=0
    rows+="| Tier | T3 | T3 work is always human-led: the factory never readies it |"$'\n'
  elif [ -z "$tier_label" ]; then
    ready=0
    rows+="| Tier | missing | no tier label: factory/risk-tier did not run |"$'\n'
  fi

  if [ "$ready" = 1 ]; then
    state="success"; reason="Ready for the owner's review"
  else
    state="failure"; reason="Changes requested: see the summary comment"
  fi

  # The summary comment
  {
    echo "$MARKER"
    if [ "$ready" = 1 ]; then echo "## Factory: READY_FOR_APPROVAL"; else echo "## Factory: changes requested"; fi
    echo
    echo "Head \`${sha:0:12}\`, ${tier_label:-no tier label}. The owner reviews and merges; the factory never merges."
    echo
    echo "| Station | Result | Detail |"
    echo "|---|---|---|"
    printf '%s' "$rows"
    if [ -n "$REVIEW" ] && [ -f "$REVIEW" ] && jq -e '.findings | type == "array"' "$REVIEW" >/dev/null 2>&1; then
      echo
      echo "### Review"
      jq -r "$JQ_CLEAN"'.summary // "" | c(600)' "$REVIEW"
      echo
      n="$(jq '.findings | length' "$REVIEW")"
      if [ "$n" = 0 ]; then echo "No findings."
      else
        jq -r "$JQ_CLEAN"'[.findings[] | .severity // "minor" | c(10) | ascii_downcase] | group_by(.) | map("\(length) \(.[0])") | join(", ")' "$REVIEW"
        echo
        jq -r "$JQ_CLEAN"'.findings[:10][] | "- **\(.severity // "minor" | c(10) | ascii_upcase)** `\(.file // "?" | c(120)):\(.line // "" | c(8))` \(.summary // "" | c(300))"' "$REVIEW"
      fi
    fi
    if [ -n "$HOLDOUTS" ] && [ -f "$HOLDOUTS" ] && jq -e '.scenarios | type == "array"' "$HOLDOUTS" >/dev/null 2>&1; then
      echo
      echo "### Holdouts"
      jq -r "$JQ_CLEAN"'"\(.counts.passed // 0 | c(4))/\(.counts.total // 0 | c(4)) passed" + (
        [.scenarios[] | select(.result != "passed") | "\(.id | c(16)) \(.result | c(10))"] | if length > 0 then "; not passed: " + join(", ") else "" end)' "$HOLDOUTS"
    fi
    if [ -n "$LINKS" ]; then echo; printf '%s\n' "$LINKS"; fi
  } > "$work/comment.md"

  echo "gate: PR #$PR $state: $reason"
  if [ "$DRY_RUN" = 1 ]; then
    if [ "$ready" = 1 ]; then echo "would label: +READY_FOR_APPROVAL -factory:changes-requested"
    else echo "would label: +factory:changes-requested -READY_FOR_APPROVAL"; fi
    cat "$work/comment.md"
  else
    write_labels "$ready" "$labels"
    write_comment "$work/comment.md"
    gh api "repos/$GH_REPO/statuses/$sha" -f state="$state" -f context=factory/gate \
      -f description="$reason" ${RUN_URL:+-f target_url="$RUN_URL"} > /dev/null
  fi
  if [ -n "$RUN" ]; then record "$ready" "$work/station-results.tsv"; fi
}

write_labels() {
  local ready="$1" labels="$2" add drop
  if [ "$ready" = 1 ]; then add="READY_FOR_APPROVAL"; drop="factory:changes-requested"
  else add="factory:changes-requested"; drop="READY_FOR_APPROVAL"; fi
  gh label create READY_FOR_APPROVAL --color 0e8a16 --description "Factory PR: every station passed; the owner reviews and merges" \
    --repo "$GH_REPO" >/dev/null 2>&1 || true
  gh label create factory:changes-requested --color d93f0b --description "Factory PR: a station failed (see the factory summary comment)" \
    --repo "$GH_REPO" >/dev/null 2>&1 || true
  if grep -qxF "$drop" <<< "$labels"; then
    gh api -X DELETE "repos/$GH_REPO/issues/$PR/labels/${drop/:/%3A}" >/dev/null
  fi
  grep -qxF "$add" <<< "$labels" || gh api "repos/$GH_REPO/issues/$PR/labels" -f "labels[]=$add" >/dev/null
}

# One summary comment per PR: edit the gate's own earlier comment, by marker.
write_comment() {
  local id
  id="$(gh api --paginate "repos/$GH_REPO/issues/$PR/comments?per_page=100" \
        --jq ".[] | select(.user.login == \"github-actions[bot]\" and (.body | startswith(\"$MARKER\"))) | .id" | head -n1)"
  if [ -n "$id" ]; then gh api -X PATCH "repos/$GH_REPO/issues/comments/$id" -F body=@"$1" >/dev/null
  else gh api "repos/$GH_REPO/issues/$PR/comments" -F body=@"$1" >/dev/null; fi
}

# The stations' results and the decision into the run's events.jsonl (ai-common.sh).
record() {
  local ready="$1" results="$2" ctx st desc id result
  # shellcheck disable=SC1091
  source "$SCRIPT_DIR/../lib/ai-common.sh"
  [ -d "$(ai_run_dir "$RUN")" ] || die "no run dir for $RUN"
  ai_emit_event "$RUN" "Gate" "STATION_RESULT" "Verification" "pr-validation" "$VALIDATION"
  while IFS=$'\t' read -r ctx st desc; do
    ai_emit_event "$RUN" "Gate" "STATION_RESULT" "Verification" "$ctx" "$st: $(printf '%s' "$desc" | clean 140)"
  done < "$results"
  if [ -n "$HOLDOUTS" ] && jq -e '.scenarios | type == "array"' "$HOLDOUTS" >/dev/null 2>&1; then
    while IFS=$'\t' read -r id result; do
      ai_emit_event "$RUN" "Verifier" "HOLDOUT_RESULT" "Verification" "$id" "$result"
    done < <(jq -r "$JQ_CLEAN"'.scenarios[] | "\(.id | c(16))\t\(.result | c(10))"' "$HOLDOUTS")
  fi
  if [ -n "$REVIEW" ] && jq -e '.findings | type == "array"' "$REVIEW" >/dev/null 2>&1; then
    ai_emit_event "$RUN" "Reviewer" "REVIEW_FINDINGS" "Review" "review.json" \
      "$(jq -r '[.findings[] | .severity] as $s | "blocker=\($s | map(select(. == "blocker")) | length) major=\($s | map(select(. == "major")) | length) minor=\($s | map(select(. == "minor")) | length)"' "$REVIEW")"
  fi
  if [ -n "$USAGE" ] && [ -s "$USAGE" ]; then
    ai_emit_event "$RUN" "Reviewer" "AGENT_USAGE" "Review" "review" "$(head -n1 "$USAGE" | tr -cd '[:alnum:] ._=')"
  fi
  if [ "$ready" = 1 ]; then
    ai_emit_event "$RUN" "Gate" "DECISION" "Gate" "PR #$PR" "READY_FOR_APPROVAL"
  else
    ai_emit_event "$RUN" "Gate" "DECISION" "Gate" "PR #$PR" "CHANGES_REQUESTED"
  fi
}

self_test() {
  local tmp fail=0
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  local SHA=0123456789abcdef0123456789abcdef01234567
  # Run 1 is the stations run, 2 the tier workflow, 3 a PR's own workflow, 4 the
  # stations file from a pull_request run.
  local runs='{"1":{"path":".github/workflows/factory-stations.yml","event":"workflow_dispatch"},
               "2":{"path":".github/workflows/factory-tier.yml@refs/heads/main","event":"pull_request_target"},
               "3":{"path":".github/workflows/evil.yml","event":"pull_request"},
               "4":{"path":".github/workflows/factory-stations.yml","event":"pull_request"}}'
  st_() { # st_ <context> <state> [run id] [description]
    printf '{"context":"%s","state":"%s","description":"%s","target_url":"https://github.com/o/r/actions/runs/%s"}' \
      "$1" "$2" "${4:-ok}" "${3:-1}"
  }

  # t <name> <want rc> <needle> <validation> <statuses.json> <labels.json> [extra args...]
  t() {
    local name="$1" want="$2" needle="$3" validation="$4" statuses="$5" labels="$6" d out rc; shift 6
    d="$tmp/case$RANDOM$RANDOM"; mkdir -p "$d"
    printf '{"head":{"sha":"%s"}}' "$SHA" > "$d/pr.json"
    printf '%s' "$statuses" > "$d/statuses.json"
    printf '%s' "$labels" > "$d/labels.json"
    printf '%s' "$runs" > "$d/runs.json"
    out="$(GH_REPO=o/r GITHUB_SERVER_URL=https://github.com RUN_URL=https://github.com/o/r/actions/runs/1 \
           bash "$SELF" --pr 9 --validation "$validation" --fixtures "$d" "$@" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" = "$want" ] && grep -qF -- "$needle" <<< "$out"; then echo "  ok    $name"
    else echo "  FAIL  $name (rc=$rc want $want, looked for '$needle')"; printf '%s\n' "$out" | sed 's/^/        /' | head -30; fail=1; fi
  }

  local items all
  items="$(st_ factory/risk-tier success 2),$(st_ factory/holdouts success 1 '16/16 holdout scenarios passed'),$(st_ factory/review success)"
  all="[$items]"
  local t1='["tier:T1","factory"]'
  printf '{"verdict":"approve","summary":"Looks right.","findings":[{"severity":"minor","file":"a.dart","line":3,"summary":"nit | pipe"}]}' > "$tmp/review.json"
  printf '{"verdict":"approve","summary":"s","findings":[{"severity":"major","file":"a.dart","line":3,"summary":"x"}]}' > "$tmp/review-major.json"
  printf '{"verdict":"request_changes","summary":"s","findings":[{"severity":"blocker","file":"a.dart","line":3,"summary":"x"}]}' > "$tmp/review-blocker.json"
  printf '{"verdict":"maybe","findings":[]}' > "$tmp/review-bad.json"
  printf '{"verdict":"approve","findings":[{"severity":"tiny","file":"a"}]}' > "$tmp/review-sev.json"
  printf '{"verdict":"pass","counts":{"passed":16,"total":16},"scenarios":[{"id":"HO-RV-01","result":"passed"}]}' > "$tmp/ho.json"
  printf '{"verdict":"fail","counts":{"passed":15,"total":16},"scenarios":[{"id":"HO-RV-01","result":"failed"}]}' > "$tmp/ho-fail.json"
  local no_review; no_review="[$(st_ factory/risk-tier success 2),$(st_ factory/holdouts success)]"

  t "all green is ready"                 0 "PR #9 success"                 success "$all" "$t1"
  t "ready labels READY_FOR_APPROVAL"    0 "+READY_FOR_APPROVAL"           success "$all" "$t1"
  t "comment carries the marker"         0 "<!-- factory-gate -->"         success "$all" "$t1"
  t "owner merges, never the factory"    0 "the factory never merges"      success "$all" "$t1"
  t "validation failure is not ready"    0 "+factory:changes-requested"    failure "$all" "$t1"
  t "cancelled validation is not ready"  0 "PR #9 failure"                 cancelled "$all" "$t1"
  t "skipped validation is not ready"    0 "PR #9 failure"                 skipped "$all" "$t1"
  t "missing holdouts is not ready"      0 "factory/holdouts\` | missing"  success "[$(st_ factory/risk-tier success 2),$(st_ factory/review success)]" "$t1"
  t "pending review is not ready"        0 "PR #9 failure"                 success "[$(st_ factory/risk-tier success 2),$(st_ factory/holdouts success),$(st_ factory/review pending)]" "$t1"
  t "newest status wins (failure first)" 0 "PR #9 failure"                 success "[$(st_ factory/review failure),$items]" "$t1"
  t "newest status wins (success first)" 0 "PR #9 success"                 success "[$(st_ factory/review success),$(st_ factory/risk-tier success 2),$(st_ factory/holdouts success),$(st_ factory/review failure)]" "$t1"
  t "T3 is never ready"                  0 "always human-led"              success "$all" '["tier:T3"]'
  t "no tier label is not ready"         0 "no tier label"                 success "$all" '[]'
  t "a PR's own workflow is untrusted"   0 "untrusted: posted by .github/workflows/evil.yml" success "[$(st_ factory/holdouts success 3),$items]" "$t1"
  t "the right file from a PR run"       0 "untrusted: posted by a pull_request run" success "[$(st_ factory/holdouts success 4),$items]" "$t1"
  t "review only from the stations"      0 "untrusted: posted by .github/workflows/factory-tier.yml" success "[$(st_ factory/review success 2),$items]" "$t1"
  t "another repo's run is untrusted"    0 "untrusted: not posted by a run of this repo" success "[{\"context\":\"factory/holdouts\",\"state\":\"success\",\"target_url\":\"https://github.com/x/r/actions/runs/1\"},$items]" "$t1"
  t "no target url is untrusted"         0 "PR #9 failure"                 success "[{\"context\":\"factory/holdouts\",\"state\":\"success\"},$items]" "$t1"
  t "an unknown run is untrusted"        0 "untrusted: posted by an unknown workflow" success "[$(st_ factory/holdouts success 99),$items]" "$t1"
  t "review findings are listed"         0 "**MINOR** \`a.dart:3\`"        success "$all" "$t1" --review "$tmp/review.json"
  t "review summary is shown"            0 "Looks right."                  success "$all" "$t1" --review "$tmp/review.json"
  t "a pipe in a finding cannot break the table" 0 "nit   pipe"            success "$all" "$t1" --review "$tmp/review.json"
  # shellcheck disable=SC2016  # literal backticks: the input under test
  printf '{"verdict":"request_changes","findings":[{"severity":"major","file":"x<img>.cs","line":1,"summary":"ping @someone `rm` <b>x</b>"}]}' > "$tmp/review-evil.json"
  t "no mention from a finding"          0 "ping  someone"                 success "$all" "$t1" --review "$tmp/review-evil.json"
  t "no HTML from a finding"             0 "\`x img .cs:1\`"              success "$all" "$t1" --review "$tmp/review-evil.json"
  t "holdout results are listed"         0 "not passed: HO-RV-01 failed"   success "$all" "$t1" --holdouts "$tmp/ho-fail.json"
  t "holdout pass summary"               0 "16/16 passed"                  success "$all" "$t1" --holdouts "$tmp/ho.json"
  t "approve posts review success"       0 "would post factory/review success" success "$no_review" "$t1" --review "$tmp/review.json" --post-review
  t "approve plus minors is ready"       0 "PR #9 success"                 success "$no_review" "$t1" --review "$tmp/review.json" --post-review
  t "approve with a major is failure"    0 "factory/review: failure: Changes requested: 0 blocker, 1 major" success "$no_review" "$t1" --review "$tmp/review-major.json" --post-review
  t "a blocker is not ready"             0 "PR #9 failure"                 success "$no_review" "$t1" --review "$tmp/review-blocker.json" --post-review
  t "a bad verdict is error"             0 "factory/review: error: The reviewer verdict failed validation" success "$no_review" "$t1" --review "$tmp/review-bad.json" --post-review
  t "an unknown severity is error"       0 "failed validation"             success "$no_review" "$t1" --review "$tmp/review-sev.json" --post-review
  t "no verdict is error"                0 "The reviewer gave no verdict (job failure)" success "$no_review" "$t1" --review "$tmp/nope.json" --post-review --review-job failure
  t "bad validation value is refused"    2 "--validation must be"          maybe "$all" "$t1"
  t "bad PR number is refused"           2 "needs a PR number"             success "$all" "$t1" --pr x

  # --run records the station results and the decision (ai-common.sh run dir)
  local repo="$tmp/repo"; mkdir -p "$repo/scripts/factory" "$repo/scripts/lib" "$repo/.ai/runs/r1"
  cp "$SELF" "$repo/scripts/factory/gate.sh"; cp "$SCRIPT_DIR/../lib/ai-common.sh" "$repo/scripts/lib/"
  git -C "$repo" init -q
  local d="$tmp/rec"; mkdir -p "$d"
  printf '{"head":{"sha":"%s"}}' "$SHA" > "$d/pr.json"; printf '%s' "$all" > "$d/statuses.json"
  printf '%s' "$t1" > "$d/labels.json"; printf '%s' "$runs" > "$d/runs.json"
  printf 'cost_usd=0.5 turns=3 input_tokens=1 output_tokens=2 cache_read_tokens=0 cache_write_tokens=0\n' > "$tmp/usage.txt"
  if (cd "$repo" && GH_REPO=o/r bash scripts/factory/gate.sh --pr 9 --validation success --fixtures "$d" \
        --review "$tmp/review.json" --holdouts "$tmp/ho-fail.json" --usage "$tmp/usage.txt" --run r1 >/dev/null 2>&1) \
     && jq -e -s '
          (map(select(.event == "DECISION")) | .[0].summary == "READY_FOR_APPROVAL")
          and (map(select(.event == "STATION_RESULT")) | length == 4)
          and (map(select(.event == "HOLDOUT_RESULT")) | .[0] | .artifact == "HO-RV-01" and .summary == "failed")
          and (map(select(.event == "REVIEW_FINDINGS")) | .[0].summary == "blocker=0 major=0 minor=1")
          and (map(select(.event == "AGENT_USAGE")) | .[0].summary | startswith("cost_usd=0.5 turns=3"))' \
          "$repo/.ai/runs/r1/events.jsonl" >/dev/null; then
    echo "  ok    --run records stations, holdouts, review, usage and the decision"
  else echo "  FAIL  --run records stations, holdouts, review, usage and the decision"; cat "$repo/.ai/runs/r1/events.jsonl" 2>/dev/null; fail=1; fi
  if (cd "$repo" && GH_REPO=o/r bash scripts/factory/gate.sh --pr 9 --validation success --fixtures "$d" --run nope >/dev/null 2>&1); then
    echo "  FAIL  unknown run id fails"; fail=1
  else echo "  ok    unknown run id fails"; fi

  # The gate never merges or approves
  if grep -nE 'pulls/[^ ]*/merge|gh pr merge|/reviews' "$SELF" | grep -v 'grep -nE' >/dev/null; then
    echo "  FAIL  the gate never merges or approves"; fail=1
  else echo "  ok    the gate never merges or approves"; fi

  if [ "$fail" = 0 ]; then echo "gate self-test passed"; else echo "gate self-test FAILED"; return 1; fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --pr)          PR="${2:?--pr needs a number}"; shift 2 ;;
    --validation)  VALIDATION="${2:?}"; shift 2 ;;
    --review)      REVIEW="${2:?}"; shift 2 ;;
    --post-review) POST_REVIEW=1; shift ;;
    --review-job)  REVIEW_JOB="${2:?}"; shift 2 ;;
    --holdouts)    HOLDOUTS="${2:?}"; shift 2 ;;
    --usage)       USAGE="${2:?}"; shift 2 ;;
    --run)         RUN="${2:?}"; shift 2 ;;
    --links)       LINKS="${2:?}"; shift 2 ;;
    --dry-run)     DRY_RUN=1; shift ;;
    --fixtures)    FIXTURES="${2:?}"; DRY_RUN=1; shift 2 ;;
    --self-test)   self_test; exit $? ;;
    -h|--help)     sed -n '2,47p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

run
