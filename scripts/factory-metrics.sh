#!/usr/bin/env bash
# scripts/factory-metrics.sh
#
# How the AI factory's whole flow performs, from its run records.
#
# WHY:
#   Optimize the whole flow, not code volume, and measure it. Every factory run
#   leaves .ai/runs/<run id>/events.jsonl (.ai/factory.md, "The run record");
#   this adds them up. No second log: it reads only those events, plus the PR's
#   outcome that --fetch stores next to them.
#
# Metrics (factory runs only: a run with SPEC_APPROVED or a gate DECISION):
#   lead time     the spec reaching main (SPEC_APPROVED landed_at) to the first
#                 READY_FOR_APPROVAL; build time: the build start to that point
#   first pass    the first gate decision is READY_FOR_APPROVAL; and, with PR
#                 outcomes, the owner merged the PR with only the factory's commit
#   rework loops  CHANGES_REQUESTED decisions before the first READY_FOR_APPROVAL
#   findings      the reviewer's findings by severity (REVIEW_FINDINGS)
#   holdouts      HOLDOUT_RESULT results that were not passed, by scenario
#   cost          AGENT_USAGE: USD, turns and tokens, per run and in total
#   failures      BUILD_FAILED events
#
# Usage:
#   bash scripts/factory-metrics.sh [--runs <dir>] [--since YYYY-MM-DD] [--json]
#   GH_REPO=o/r bash scripts/factory-metrics.sh --fetch [--runs <dir>]
#       Downloads the newest factory-run-<id> artifact of each run from GitHub
#       Actions into <dir>/<id>/events.jsonl, and the PR's outcome into
#       <dir>/<id>/pr.json. Needs gh signed in to the repo. Then report.
#   bash scripts/factory-metrics.sh --self-test
#
#   --runs  default: .ai/runs in this checkout
# Exit: 0 ok, 1 self-test failure, 2 bad usage or a fetch error.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"
RUNS="$REPO_ROOT/.ai/runs"
SINCE=""
JSON=0
FETCH=0
ID_RE='^factory-[A-Za-z0-9][A-Za-z0-9._-]{0,63}-[0-9]{1,15}$'

die() { echo "factory-metrics: $*" >&2; exit 2; }

# All events of all runs, one JSON object per line with its run id; bad lines
# are skipped. A run's pr.json becomes one {event: "_PR"} line.
collect() {
  local d id
  for d in "$RUNS"/*/; do
    d="${d%/}"; id="$(basename "$d")"
    [ -f "$d/events.jsonl" ] && [ ! -L "$d/events.jsonl" ] || continue
    jq -c -R --arg run "$id" 'fromjson? | select(type == "object") | . + {run: $run}' "$d/events.jsonl"
    if [ -f "$d/pr.json" ] && [ ! -L "$d/pr.json" ]; then
      jq -c --arg run "$id" '{run: $run, event: "_PR", pr: .}' "$d/pr.json" 2>/dev/null || true
    fi
  done
}

# shellcheck disable=SC2016  # a jq program, not shell
METRICS='
def kv: [splits(" ") | select(test("^[a-z_]+=")) | capture("^(?<k>[a-z_]+)=(?<v>.*)$")]
        | map({(.k): .v}) | add // {};
def num: (tonumber? // 0);
def t: if type == "string" and . != "" then (try fromdateiso8601 catch null) else null end;
def median: sort | if length == 0 then null elif length % 2 == 1 then .[(length - 1) / 2]
            else (.[length / 2 - 1] + .[length / 2]) / 2 end;
def p90: sort | if length == 0 then null else .[((length * 0.9) | ceil) - 1] end;
def r(n): if . == null then null else (. * pow(10; n) | round) / pow(10; n) end;
def sum3: reduce .[] as $x ({blocker: 0, major: 0, minor: 0};
            .blocker += ($x.blocker | num) | .major += ($x.major | num) | .minor += ($x.minor | num));
def usage: reduce .[] as $u ({cost_usd: 0, turns: 0, input_tokens: 0, output_tokens: 0,
                               cache_read_tokens: 0, cache_write_tokens: 0};
            . as $acc | reduce (keys[]) as $k ($acc; .[$k] += ($u[$k] | num)));

[ group_by(.run)[]
  | . as $e
  | ($e | map(select(.event == "SPEC_APPROVED")) | first) as $sa
  | ($sa.summary // "" | kv) as $s
  | ($e | map(select(.event == "DECISION" and .agent == "Gate")) | sort_by(.timestamp)) as $dec
  | select($sa != null or ($dec | length) > 0)
  | ($dec | map(.summary) | index("READY_FOR_APPROVAL")) as $ri
  | (if $ri == null then null else $dec[$ri].timestamp end) as $ready
  | ($e | map(select(.event == "HOLDOUT_RESULT"))) as $ho
  | ($e | map(select(.event == "_PR")) | last | .pr) as $pr
  | {
      run: $e[0].run,
      spec: ($sa.artifact // null),
      tier: ($s.tier // null),
      started: ($sa.timestamp // null),
      landed_at: (if ($s.landed_at // "") == "" then null else $s.landed_at end),
      ready_at: $ready,
      lead_time_h: (if ($s.landed_at | t) != null and ($ready | t) != null
                    then ((($ready | t) - ($s.landed_at | t)) / 3600 | r(2)) else null end),
      build_time_min: (if ($sa.timestamp | t) != null and ($ready | t) != null
                       then ((($ready | t) - ($sa.timestamp | t)) / 60 | r(1)) else null end),
      decisions: ($dec | map(.summary)),
      first_pass: (if ($dec | length) == 0 then null else $dec[0].summary == "READY_FOR_APPROVAL" end),
      rework_loops: (if $ri == null then ($dec | map(select(.summary == "CHANGES_REQUESTED")) | length)
                     else ($dec[:$ri] | map(select(.summary == "CHANGES_REQUESTED")) | length) end),
      findings: ($e | map(select(.event == "REVIEW_FINDINGS") | .summary | kv) | sum3),
      holdouts_run: ($ho | length),
      holdouts_not_passed: ($ho | map(select(.summary != "passed")) | map({id: .artifact, result: .summary})),
      usage: ($e | map(select(.event == "AGENT_USAGE") | .summary | kv) | usage),
      build_failures: ($e | map(select(.event == "BUILD_FAILED")) | length),
      pr: (if $pr == null then null else {number: $pr.number, state: $pr.state, merged: ($pr.merged == true),
                                          commits: $pr.commits} end),
      owner_first_pass: (if $pr == null or $pr.state != "closed" then null
                         else ($pr.merged == true and $pr.commits == 1) end)
    }
  | select($since == "" or ((.started // .ready_at // "") >= $since))
] as $runs
| ($runs | map(.lead_time_h | select(. != null))) as $lt
| ($runs | map(.build_time_min | select(. != null))) as $bt
| ($runs | map(.first_pass | select(. != null))) as $fp
| ($runs | map(.owner_first_pass | select(. != null))) as $ofp
| {
    since: (if $since == "" then null else $since end),
    runs: ($runs | length),
    lead_time_h: {median: ($lt | median | r(2)), p90: ($lt | p90 | r(2)), n: ($lt | length)},
    build_time_min: {median: ($bt | median | r(1)), p90: ($bt | p90 | r(1)), n: ($bt | length)},
    first_pass: {ready: ($fp | map(select(.)) | length), decided: ($fp | length),
                 rate: (if ($fp | length) == 0 then null else ($fp | map(select(.)) | length) / ($fp | length) | r(3) end)},
    owner_first_pass: {merged_as_built: ($ofp | map(select(.)) | length), closed: ($ofp | length),
                       rate: (if ($ofp | length) == 0 then null else ($ofp | map(select(.)) | length) / ($ofp | length) | r(3) end)},
    rework_loops: {total: ($runs | map(.rework_loops) | add // 0),
                   per_run: (if ($runs | length) == 0 then null else ($runs | map(.rework_loops) | add) / ($runs | length) | r(2) end)},
    never_ready: ($runs | map(select(.ready_at == null)) | length),
    findings: ($runs | map(.findings) | sum3),
    holdouts: {results: ($runs | map(.holdouts_run) | add // 0),
               not_passed: ($runs | map(.holdouts_not_passed | length) | add // 0),
               by_scenario: ($runs | map(.holdouts_not_passed[]) | group_by(.id)
                             | map({id: .[0].id, count: length}) | sort_by(-.count))},
    cost: (($runs | map(.usage) | usage) as $u
           | $u + {cost_usd: ($u.cost_usd | r(2)),
                   per_run_usd: (if ($runs | length) == 0 then null else $u.cost_usd / ($runs | length) | r(2) end)}),
    build_failures: ($runs | map(.build_failures) | add // 0),
    by_run: $runs
  }
'

# shellcheck disable=SC2016  # a jq program, not shell
TEXT='
def v: if . == null then "n/a" else tostring end;
def pct: if . == null then "n/a" else "\(. * 1000 | round / 10)%" end;
"Factory metrics: \(.runs) runs\(if .since then " since \(.since)" else "" end)",
"  lead time, spec on main to READY_FOR_APPROVAL: median \(.lead_time_h.median | v) h, p90 \(.lead_time_h.p90 | v) h (n=\(.lead_time_h.n))",
"  build time, build start to READY_FOR_APPROVAL: median \(.build_time_min.median | v) min, p90 \(.build_time_min.p90 | v) min (n=\(.build_time_min.n))",
"  first pass (gate): \(.first_pass.ready)/\(.first_pass.decided) (\(.first_pass.rate | pct))",
"  first pass (owner merged as built): \(.owner_first_pass.merged_as_built)/\(.owner_first_pass.closed) (\(.owner_first_pass.rate | pct))",
"  rework loops: \(.rework_loops.total) (\(.rework_loops.per_run | v) per run); never ready: \(.never_ready); build failures: \(.build_failures)",
"  review findings: blocker \(.findings.blocker), major \(.findings.major), minor \(.findings.minor)",
"  holdouts: \(.holdouts.not_passed) of \(.holdouts.results) results not passed\(if (.holdouts.by_scenario | length) > 0 then " (" + (.holdouts.by_scenario | map("\(.id) x\(.count)") | join(", ")) + ")" else "" end)",
"  cost: $\(.cost.cost_usd) total, $\(.cost.per_run_usd | v) per run; \(.cost.turns) turns; tokens in \(.cost.input_tokens), out \(.cost.output_tokens), cache read \(.cost.cache_read_tokens), cache write \(.cost.cache_write_tokens)",
(if .runs > 0 then "", "run | tier | decisions | lead h | loops | findings b/M/m | holdouts not passed | cost $" else empty end),
(.by_run[] | "\(.run) | \(.tier | v) | \(.decisions | join(",") | if . == "" then "none" else . end) | \(.lead_time_h | v) | \(.rework_loops) | \(.findings.blocker)/\(.findings.major)/\(.findings.minor) | \(.holdouts_not_passed | length) | \(.usage.cost_usd)")
'

report() {
  [ -d "$RUNS" ] || die "no runs dir $RUNS"
  [ -z "$SINCE" ] || [[ "$SINCE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || die "--since needs YYYY-MM-DD"
  local out
  out="$(collect | jq -s --arg since "$SINCE" "$METRICS")"
  if [ "$JSON" = 1 ]; then printf '%s\n' "$out"; else jq -r "$TEXT" <<< "$out"; fi
}

# The newest factory-run-<id> artifact of each run, and its PR's outcome. Like
# the gate (gate.sh --fetch-record), only artifacts of Factory Build or Factory
# Stations runs count: any job can upload an artifact of the same name.
fetch() {
  local repo="${GH_REPO:-}" name created run_id id tmp pr path done_names=" "
  [ -n "$repo" ] || repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)" || die "set GH_REPO"
  [[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "GH_REPO must be <owner>/<repo>"
  mkdir -p "$RUNS"
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'" EXIT
  gh api --paginate "repos/$repo/actions/artifacts?per_page=100" \
    --jq '.artifacts[] | select(.expired | not) | select(.name | startswith("factory-run-"))
          | [.name, .created_at, (.workflow_run.id | tostring)] | @tsv' > "$tmp/list.tsv" \
    || die "could not list the artifacts of $repo"
  sort -t "$(printf '\t')" -k1,1 -k2,2r "$tmp/list.tsv" > "$tmp/sorted.tsv"
  while IFS=$'\t' read -r name created run_id; do
    case "$done_names" in *" $name "*) continue ;; esac
    id="${name#factory-run-}"
    [[ "$id" =~ $ID_RE ]] && [[ "$run_id" =~ ^[0-9]{1,15}$ ]] || { echo "skip $name: not a factory run id" >&2; continue; }
    path="$(gh api "repos/$repo/actions/runs/$run_id" --jq '.path' 2>/dev/null || true)"
    case "${path%%@*}" in
      .github/workflows/factory-build.yml|.github/workflows/factory-stations.yml) ;;
      *) echo "skip $name of run $run_id: not a factory run (${path:-unknown})" >&2; continue ;;
    esac
    rm -rf "${tmp:?}/x"; mkdir -p "$tmp/x"
    if ! gh run download "$run_id" -R "$repo" -n "$name" -D "$tmp/x" >/dev/null 2>&1; then
      echo "skip $name: could not download it from run $run_id" >&2; continue
    fi
    [ -f "$tmp/x/events.jsonl" ] && [ ! -L "$tmp/x/events.jsonl" ] || { echo "skip $name: no events.jsonl" >&2; continue; }
    mkdir -p "$RUNS/$id"
    cp "$tmp/x/events.jsonl" "$RUNS/$id/events.jsonl"
    pr="$(jq -r -R 'fromjson? | select(.event == "ARTIFACT_CREATED") | .artifact
                    | capture("^PR #(?<n>[0-9]{1,7})$").n' "$RUNS/$id/events.jsonl" | tail -n1)"
    if [ -n "$pr" ]; then
      gh api "repos/$repo/pulls/$pr" --jq '{number, state, merged: (.merged_at != null), commits}' \
        > "$RUNS/$id/pr.json" 2>/dev/null || rm -f "$RUNS/$id/pr.json"
    fi
    done_names="$done_names$name "
    echo "fetched $id (created $created)${pr:+, PR #$pr}" >&2
  done < "$tmp/sorted.tsv"
}

self_test() {
  local tmp fail=0 out
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  ev() { # ev <run> <time> <agent> <event> <artifact> <summary>
    mkdir -p "$tmp/runs/$1"
    jq -cn --arg ts "$2" --arg a "$3" --arg e "$4" --arg ar "$5" --arg s "$6" \
      '{timestamp: $ts, agent: $a, event: $e, phase: "x", artifact: $ar, summary: $s}' >> "$tmp/runs/$1/events.jsonl"
  }
  # A: changes requested once, then ready; merged after the owner added a commit
  local A=factory-SPEC-A-101
  ev $A 2026-12-01T10:30:00Z Orchestrator SPEC_APPROVED specs/features/a.md "landed_at=2026-12-01T10:00:00Z approved_at=2026-12-01 tier=T1 issue=5"
  ev $A 2026-12-01T11:00:00Z Implementer AGENT_USAGE implement "cost_usd=1.5 turns=40 input_tokens=1000 output_tokens=200 cache_read_tokens=50 cache_write_tokens=5"
  ev $A 2026-12-01T11:10:00Z Orchestrator ARTIFACT_CREATED "PR #77" "https://x/77"
  ev $A 2026-12-01T12:00:00Z Verifier HOLDOUT_RESULT HO-RV-01 failed
  ev $A 2026-12-01T12:00:00Z Verifier HOLDOUT_RESULT HO-CF-01 passed
  ev $A 2026-12-01T12:00:01Z Reviewer REVIEW_FINDINGS review.json "blocker=0 major=1 minor=2"
  ev $A 2026-12-01T12:00:02Z Reviewer AGENT_USAGE review "cost_usd=0.5 turns=10 input_tokens=100 output_tokens=20 cache_read_tokens=0 cache_write_tokens=0"
  ev $A 2026-12-01T12:00:03Z Gate DECISION "PR #77" CHANGES_REQUESTED
  ev $A 2026-12-01T15:00:00Z Verifier HOLDOUT_RESULT HO-RV-01 passed
  ev $A 2026-12-01T15:00:01Z Reviewer REVIEW_FINDINGS review.json "blocker=0 major=0 minor=1"
  ev $A 2026-12-01T15:00:02Z Reviewer AGENT_USAGE review "cost_usd=0.5 turns=8 input_tokens=100 output_tokens=20 cache_read_tokens=0 cache_write_tokens=0"
  ev $A 2026-12-01T15:00:00Z Gate DECISION "PR #77" READY_FOR_APPROVAL
  echo '{"number":77,"state":"closed","merged":true,"commits":2}' > "$tmp/runs/$A/pr.json"
  # B: ready on the first pass, merged as built
  local B=factory-SPEC-B-102
  ev $B 2026-12-02T09:10:00Z Orchestrator SPEC_APPROVED specs/features/b.md "landed_at=2026-12-02T09:00:00Z approved_at=2026-12-02 tier=T1 issue=6"
  ev $B 2026-12-02T10:30:00Z Gate DECISION "PR #78" READY_FOR_APPROVAL
  echo '{"number":78,"state":"closed","merged":true,"commits":1}' > "$tmp/runs/$B/pr.json"
  # C: an orchestrator run (no factory events) and a bad line
  ev 20261203-x 2026-12-03T09:00:00Z Codex DECISION plan accept
  echo 'not json' >> "$tmp/runs/20261203-x/events.jsonl"
  # D: the build failed before any decision
  local D=factory-SPEC-D-104
  ev $D 2026-12-04T09:00:00Z Orchestrator SPEC_APPROVED specs/features/d.md "landed_at= approved_at=2026-12-04 tier=T1 issue=7"
  ev $D 2026-12-04T09:20:00Z Implementer BUILD_FAILED implement "job failure"
  echo 'garbage' >> "$tmp/runs/$D/events.jsonl"

  check() { # check <name> <jq test> [args...]
    local name="$1" test="$2"; shift 2
    if out="$(bash "$SELF" --runs "$tmp/runs" --json "$@" 2>&1)" && jq -e "$test" <<< "$out" >/dev/null 2>&1; then
      echo "  ok    $name"
    else echo "  FAIL  $name"; printf '%s\n' "$out" | head -40 | sed 's/^/        /'; fail=1; fi
  }
  check "only factory runs count"            '.runs == 3'
  check "lead time from landed to ready"     '.lead_time_h.median == 3.25 and .lead_time_h.n == 2 and .lead_time_h.p90 == 5'
  check "build time from start to ready"     '.build_time_min.median == 175 and .build_time_min.n == 2'
  check "first pass is the first decision"   '.first_pass.ready == 1 and .first_pass.decided == 2 and .first_pass.rate == 0.5'
  check "owner first pass needs one commit"  '.owner_first_pass.merged_as_built == 1 and .owner_first_pass.closed == 2'
  check "rework loops before ready"          '.rework_loops.total == 1 and .never_ready == 1'
  check "findings add up by severity"        '.findings == {blocker: 0, major: 1, minor: 3}'
  check "holdout failures by scenario"       '.holdouts.results == 3 and .holdouts.not_passed == 1 and .holdouts.by_scenario == [{id: "HO-RV-01", count: 1}]'
  check "cost and tokens add up"             '.cost.cost_usd == 2.5 and .cost.turns == 58 and .cost.input_tokens == 1200 and .cost.per_run_usd == 0.83'
  check "build failures count"               '.build_failures == 1'
  check "no landed_at means no lead time"    '(.by_run[] | select(.run == "factory-SPEC-D-104") | .lead_time_h) == null'
  check "--since drops older runs"           '.runs == 1 and .by_run[0].run == "factory-SPEC-D-104"' --since 2026-12-03
  if out="$(bash "$SELF" --runs "$tmp/runs" 2>&1)" && grep -qF "first pass (gate): 1/2 (50%)" <<< "$out" \
     && grep -qF "factory-SPEC-A-101 | T1 | CHANGES_REQUESTED,READY_FOR_APPROVAL | 5 | 1 | 0/1/3 | 1 | 2.5" <<< "$out"; then
    echo "  ok    text report"
  else echo "  FAIL  text report"; printf '%s\n' "$out" | sed 's/^/        /'; fail=1; fi
  mkdir -p "$tmp/empty"
  check "no runs is not an error"            '.runs == 0 and .first_pass.rate == null' --runs "$tmp/empty"
  if bash "$SELF" --runs "$tmp/runs" --since yesterday >/dev/null 2>&1; then echo "  FAIL  bad --since is refused"; fail=1
  else echo "  ok    bad --since is refused"; fi

  # --fetch against a stand-in for gh: the newest artifact of each run wins,
  # a name that is not a run id and a failed download are skipped.
  mkdir -p "$tmp/bin" "$tmp/fake"
  cat > "$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "api --paginate") cat "$FAKE/list.tsv" ;;
  "api repos/o/r/pulls/77") echo '{"number":77,"state":"open","merged":false,"commits":1}' ;;
  "api repos/o/r/actions/runs/650") echo ".github/workflows/evil.yml" ;;
  "api repos/o/r/actions/runs/"*) echo ".github/workflows/factory-stations.yml" ;;
  "run download") [ -f "$FAKE/art-$3.jsonl" ] && cp "$FAKE/art-$3.jsonl" "$9/events.jsonl" ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$tmp/bin/gh"
  {
    printf 'factory-run-%s\t%s\t%s\n' "$A" 2026-12-01T12:00:00Z 500
    printf 'factory-run-%s\t%s\t%s\n' "$A" 2026-12-01T15:00:00Z 600
    printf 'factory-run-%s\t%s\t%s\n' "$A" 2026-12-01T16:00:00Z 650
    printf 'factory-run-%s\t%s\t%s\n' "../../etc" 2026-12-01T15:00:00Z 700
    printf 'factory-run-%s\t%s\t%s\n' factory-SPEC-E-105 2026-12-05T09:00:00Z 800
  } > "$tmp/fake/list.tsv"
  cp "$tmp/runs/$A/events.jsonl" "$tmp/fake/art-600.jsonl"
  echo '{"event":"DECISION","agent":"Gate","summary":"READY_FOR_APPROVAL","run":"forged"}' > "$tmp/fake/art-650.jsonl"
  head -n1 "$tmp/runs/$A/events.jsonl" > "$tmp/fake/art-500.jsonl"
  if out="$(PATH="$tmp/bin:$PATH" FAKE="$tmp/fake" GH_REPO=o/r bash "$SELF" --fetch --runs "$tmp/fetched" --json 2>"$tmp/fetch.err")" \
     && jq -e '.runs == 1 and .by_run[0].decisions == ["CHANGES_REQUESTED", "READY_FOR_APPROVAL"] and .by_run[0].pr.number == 77' <<< "$out" >/dev/null \
     && cmp -s "$tmp/fake/art-600.jsonl" "$tmp/fetched/$A/events.jsonl" \
     && grep -qF "skip factory-run-../../etc: not a factory run id" "$tmp/fetch.err" \
     && grep -qF "skip factory-run-factory-SPEC-E-105: could not download it" "$tmp/fetch.err" \
     && grep -qF "skip factory-run-$A of run 650: not a factory run (.github/workflows/evil.yml)" "$tmp/fetch.err" \
     && [ ! -e "$tmp/etc" ]; then
    echo "  ok    --fetch keeps the newest artifact of a factory run"
  else echo "  FAIL  --fetch keeps the newest artifact of a factory run"; printf '%s\n' "$out" | head -20 | sed 's/^/        /'; sed 's/^/        /' "$tmp/fetch.err"; fail=1; fi

  if [ "$fail" = 0 ]; then echo "factory-metrics self-test passed"; else echo "factory-metrics self-test FAILED"; return 1; fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --runs)      RUNS="${2:?--runs needs a dir}"; shift 2 ;;
    --since)     SINCE="${2:?--since needs a date}"; shift 2 ;;
    --json)      JSON=1; shift ;;
    --fetch)     FETCH=1; shift ;;
    --self-test) self_test; exit $? ;;
    -h|--help)   sed -n '2,35p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

if [ "$FETCH" = 1 ]; then fetch; fi
report
