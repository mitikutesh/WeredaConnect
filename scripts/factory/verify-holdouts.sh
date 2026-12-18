#!/usr/bin/env bash
# scripts/factory/verify-holdouts.sh
#
# The verifier station of the AI factory: runs the holdout scenarios against a
# change and reports passed or failed per scenario id.
#
# WHY:
#   An implementer that sees every test can make the tests pass without making
#   the change right. The holdouts live in a private repo
#   (mitikutesh/WeredaConnect-holdouts) that the implementer never reads, and
#   only this verifier runs them. They always cover the CLAUDE.md role
#   visibility rules and the core marketplace flow. Details: .ai/factory/holdouts.md.
#
# Holdouts layout:
#   holdouts.yml                           scenarios: [{id, area, title}]
#   server/WeredaConnect.Holdouts.csproj   xUnit tests that build the change's
#                                          server through -p:WcRoot=<repo>
#   A test belongs to a scenario through its method name: HO_RV_01_<Name> is
#   scenario HO-RV-01. One scenario may have several tests or theory cases.
#
# Verdict:
#   pass   every id in holdouts.yml ran and every one of its tests passed
#   fail   a test failed or was skipped, an id did not run (missing), or a test
#          names an id that holdouts.yml does not list (unlisted)
#   error  no TRX (build or test host failure), a bad holdouts.yml or bad
#          arguments; an error never counts as a pass
#
# Output: one line per scenario, "<id> passed|failed|missing|unlisted", then a
#   summary line. Nothing from the tests themselves is printed, because test
#   names and assertion messages in CI logs would give the scenarios away. The
#   owner debugs locally with --verbose. JSON goes to --out:
#   {verdict, reason, counts: {passed, failed, missing, unlisted, total}, scenarios: [{id, area, result}]}
#
# Exit codes: 0 pass, 1 fail, 2 error or usage.
#
# Usage:
#   bash scripts/factory/verify-holdouts.sh --holdouts ~/.wc-holdouts --repo . --out /tmp/holdouts.json
#   bash scripts/factory/verify-holdouts.sh ... --run-id <id>
#        also copies the JSON to .ai/runs/<id>/holdouts.json and appends a
#        holdouts_verified event to that run's events.jsonl
#   bash scripts/factory/verify-holdouts.sh ... --verbose
#        prints the dotnet test output (the owner's local runs only, never CI)
#   bash scripts/factory/verify-holdouts.sh --holdouts <dir> --trx <file> --out <json>
#        judges an existing TRX file without building or running anything
#   bash scripts/factory/verify-holdouts.sh --self-test
#
# Needs: yq v4 and jq; to run the tests also dotnet 10 and LocalStack reachable
#   through AWS_ENDPOINT_URL (this script sets REQUIRE_LOCALSTACK=true so the
#   fixture fails instead of skipping when LocalStack is missing).

set -euo pipefail

HOLDOUTS=""
REPO=""
OUT=""
RUN_ID=""
TRX=""
VERBOSE=0
SELF_TEST=0
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"

usage() { sed -n '2,49p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --holdouts)  HOLDOUTS="${2:?--holdouts needs a dir}"; shift 2 ;;
    --repo)      REPO="${2:?--repo needs a dir}"; shift 2 ;;
    --out)       OUT="${2:?--out needs a file}"; shift 2 ;;
    --run-id)    RUN_ID="${2:?--run-id needs an id}"; shift 2 ;;
    --trx)       TRX="${2:?--trx needs a file}"; shift 2 ;;
    --verbose)   VERBOSE=1; shift ;;
    --self-test) SELF_TEST=1; shift ;;
    -h|--help)   usage; exit 0 ;;
    *) echo "verify-holdouts: unknown argument: $1" >&2; exit 2 ;;
  esac
done

need() { command -v "$1" >/dev/null 2>&1 || { echo "verify-holdouts: needs $1 on PATH" >&2; exit 2; }; }

# manifest <holdouts dir>: prints "<id>\t<area>" per scenario. Fails on a
# missing or symlinked holdouts.yml, an empty list, a bad id or area, or a
# duplicate id.
manifest() {
  local f="$1/holdouts.yml" rows
  if [ ! -f "$f" ] || [ -L "$f" ]; then
    echo "no holdouts.yml (or a symlink) in $1" >&2; return 1
  fi
  rows="$(yq -o json '.scenarios' "$f" | jq -r '
    if (type != "array" or length == 0) then error("scenarios must be a non-empty list") else . end
    | .[]
    | if ((.id // "" | tostring) | test("^HO-[A-Z]+-[0-9]+$"))
         and ((.area // "" | tostring) | test("^[a-z][a-z-]*$"))
      then "\(.id)\t\(.area)"
      else error("bad scenario (id HO-<AREA>-<n>, area lower-case): \(.id // "no id")") end')" || return 1
  if [ -n "$(printf '%s\n' "$rows" | cut -f1 | sort | uniq -d)" ]; then
    echo "duplicate scenario ids in holdouts.yml" >&2; return 1
  fi
  printf '%s\n' "$rows"
}

# trx_rows <trx>: prints "<id>\t<outcome>" for every test whose name carries
# an id (HO_RV_01_... -> HO-RV-01). Tests without an id are not scenarios.
trx_rows() {
  yq -p xml -o json '.TestRun.Results.UnitTestResult // []' "$1" | jq -r '
    [.] | flatten | .[] | select(type == "object")
    | (.["+@testName"] // "") as $n | (.["+@outcome"] // "") as $o
    | ([$n | match("HO_[A-Z]+_[0-9]+") | .string] | first) as $raw
    | select($raw != null)
    | "\($raw | gsub("_"; "-"))\t\($o)"'
}

# judge <manifest tsv> <results tsv>: the verdict JSON.
judge() {
  jq -n --rawfile m "$1" --rawfile r "$2" '
    def rows(s): s | split("\n") | map(select(length > 0) | split("\t"));
    rows($m) as $man | rows($r) as $res
    | ($man | map(.[0])) as $ids
    | [ $man[] | .[0] as $id | .[1] as $area
        | [ $res[] | select(.[0] == $id) | .[1] ] as $os
        | { id: $id, area: $area,
            result: (if ($os | length) == 0 then "missing"
                     elif all($os[]; . == "Passed") then "passed"
                     else "failed" end) } ] as $listed
    | [ $res[] | .[0] | select(. as $x | ($ids | index($x)) == null) ]
      | unique | map({ id: ., area: "", result: "unlisted" }) as $unlisted
    | ($listed + $unlisted) as $all
    | def n(r): [ $all[] | select(.result == r) ] | length;
      { verdict: (if all($all[]; .result == "passed") then "pass" else "fail" end),
        reason: "",
        counts: { passed: n("passed"), failed: n("failed"), missing: n("missing"),
                  unlisted: n("unlisted"), total: ($all | length) },
        scenarios: $all }'
}

error_json() { jq -n --arg r "$1" '{verdict: "error", reason: $r, counts: {}, scenarios: []}'; }

# report <json file>: the only lines that reach a log.
report() {
  jq -r '.scenarios[] | "\(.id) \(.result)"' "$1"
  jq -r 'if .verdict == "error" then "holdouts: error: \(.reason)"
         else "holdouts: \(.verdict) (\(.counts.passed)/\(.counts.total) passed)" end' "$1"
}

record_run() {
  local json="$1" run_dir summary
  # shellcheck disable=SC1091 # checked on its own
  . "$SCRIPT_DIR/../lib/ai-common.sh"
  run_dir="$(ai_run_dir "$RUN_ID")"
  [ -d "$run_dir" ] || { echo "verify-holdouts: no run dir $run_dir" >&2; return 1; }
  cp "$json" "$run_dir/holdouts.json"
  summary="$(jq -r 'if .verdict == "error" then "error: \(.reason)"
                    else "\(.verdict): \(.counts.passed)/\(.counts.total) passed" end' "$json")"
  ai_emit_event "$RUN_ID" "Verifier" "holdouts_verified" "Verification" "holdouts.json" "$summary"
}

finish() {
  local json="$1" verdict rc
  verdict="$(jq -r '.verdict' "$json")"
  [ -n "$OUT" ] && cp "$json" "$OUT"
  report "$json"
  if [ -n "$RUN_ID" ]; then record_run "$json" || exit 2; fi
  case "$verdict" in pass) rc=0 ;; fail) rc=1 ;; *) rc=2 ;; esac
  exit "$rc"
}

main() {
  need yq; need jq
  [ -n "$HOLDOUTS" ] || { echo "verify-holdouts: --holdouts is required" >&2; exit 2; }
  [ -n "$OUT" ] || { echo "verify-holdouts: --out is required" >&2; exit 2; }
  local trx
  # Global, not local: the EXIT trap runs after main's locals are gone.
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  local work="$WORK"

  if ! manifest "$HOLDOUTS" > "$work/manifest.tsv" 2> "$work/manifest.err"; then
    error_json "bad holdouts.yml: $(tr '\n' ' ' < "$work/manifest.err" | cut -c1-200)" > "$work/out.json"
    finish "$work/out.json"
  fi

  if [ -n "$TRX" ]; then
    trx="$TRX"
  else
    need dotnet
    [ -n "$REPO" ] || { echo "verify-holdouts: --repo is required" >&2; exit 2; }
    [ -n "${AWS_ENDPOINT_URL:-}" ] || { echo "verify-holdouts: set AWS_ENDPOINT_URL to LocalStack" >&2; exit 2; }
    local repo proj rc=0
    repo="$(cd "$REPO" && pwd)"
    proj="$HOLDOUTS/server/WeredaConnect.Holdouts.csproj"
    if [ ! -f "$proj" ] || [ ! -f "$repo/server/WeredaConnect.Server.csproj" ]; then
      error_json "holdout project or server project not found" > "$work/out.json"
      finish "$work/out.json"
    fi
    # en_US: some server tests fail under other locales (number formats).
    # The change's own code runs inside dotnet test, so it gets no CI file
    # command paths or tokens: it cannot write job outputs, artifacts or a
    # status that would stand in for the verdict.
    ( export REQUIRE_LOCALSTACK=true LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
      env -u GITHUB_OUTPUT -u GITHUB_ENV -u GITHUB_PATH -u GITHUB_STATE \
          -u GITHUB_STEP_SUMMARY -u GITHUB_TOKEN -u GH_TOKEN \
          -u ACTIONS_RUNTIME_TOKEN -u ACTIONS_RUNTIME_URL -u ACTIONS_RESULTS_URL \
          -u ACTIONS_ID_TOKEN_REQUEST_TOKEN -u ACTIONS_ID_TOKEN_REQUEST_URL \
        dotnet test "$proj" -c Release "-p:WcRoot=$repo" \
          --logger "trx;LogFileName=holdouts.trx" --results-directory "$work/results"
    ) > "$work/dotnet.log" 2>&1 || rc=$?
    [ "$VERBOSE" = "1" ] && cat "$work/dotnet.log" >&2
    trx="$work/results/holdouts.trx"
    if [ ! -f "$trx" ]; then
      error_json "no test results (build or test host failed, dotnet exit $rc); run locally with --verbose" > "$work/out.json"
      finish "$work/out.json"
    fi
  fi

  if ! trx_rows "$trx" > "$work/results.tsv" 2>/dev/null; then
    error_json "unreadable TRX file" > "$work/out.json"
    finish "$work/out.json"
  fi
  judge "$work/manifest.tsv" "$work/results.tsv" > "$work/out.json"
  finish "$work/out.json"
}

# --- self-test -----------------------------------------------------------------
self_test() {
  need yq; need jq
  local pass=0 fail=0
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  local tmp="$WORK"

  mkdir -p "$tmp/h"
  cat > "$tmp/h/holdouts.yml" <<'EOF'
scenarios:
  - id: HO-RV-01
    area: role-visibility
    title: t1
  - id: HO-CF-01
    area: core-flow
    title: t2
EOF
  trx() { # trx <file> <name:outcome>...
    local f="$1" r n o; shift
    { echo '<?xml version="1.0" encoding="utf-8"?>'
      echo '<TestRun id="x" xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010"><Results>'
      for r in "$@"; do n="${r%%:*}"; o="${r##*:}"
        echo "<UnitTestResult testId=\"$n\" testName=\"Holdouts.S.$n\" outcome=\"$o\" />"; done
      echo '</Results></TestRun>'; } > "$f"
  }
  # case_ <name> <want rc> <want verdict> <needle in output or ""> <args...>
  case_() {
    local name="$1" want="$2" verdict="$3" needle="$4" rc=0 out got; shift 4
    out="$(bash "$SELF" --out "$tmp/o.json" "$@" 2>&1)" || rc=$?
    got="$(jq -r '.verdict' "$tmp/o.json" 2>/dev/null || echo none)"
    if [ "$rc" = "$want" ] && [ "$got" = "$verdict" ] \
       && { [ -z "$needle" ] || printf '%s' "$out" | grep -qF -- "$needle"; } \
       && ! printf '%s' "$out" | grep -q 'Holdouts\.S\.'; then
      pass=$((pass + 1)); echo "ok   $name"
    else
      fail=$((fail + 1)); echo "FAIL $name (rc $rc want $want, verdict $got want $verdict)"
      printf '%s\n' "$out" | sed 's/^/     /'
    fi
    rm -f "$tmp/o.json"
  }

  trx "$tmp/all.trx" HO_RV_01_A:Passed HO_RV_01_B:Passed HO_CF_01_Flow:Passed Helper:Passed
  case_ "all pass"                 0 pass "holdouts: pass (2/2 passed)" --holdouts "$tmp/h" --trx "$tmp/all.trx"
  trx "$tmp/f.trx" HO_RV_01_A:Passed HO_RV_01_B:Failed HO_CF_01_Flow:Passed
  case_ "one test of an id fails"  1 fail "HO-RV-01 failed" --holdouts "$tmp/h" --trx "$tmp/f.trx"
  trx "$tmp/m.trx" HO_RV_01_A:Passed
  case_ "id that did not run"      1 fail "HO-CF-01 missing" --holdouts "$tmp/h" --trx "$tmp/m.trx"
  trx "$tmp/s.trx" HO_RV_01_A:Passed HO_CF_01_Flow:NotExecuted
  case_ "skipped test fails"       1 fail "HO-CF-01 failed" --holdouts "$tmp/h" --trx "$tmp/s.trx"
  trx "$tmp/u.trx" HO_RV_01_A:Passed HO_CF_01_Flow:Passed HO_RV_09_X:Passed
  case_ "unlisted id fails"        1 fail "HO-RV-09 unlisted" --holdouts "$tmp/h" --trx "$tmp/u.trx"
  trx "$tmp/e.trx"
  case_ "no results at all"        1 fail "holdouts: fail (0/2 passed)" --holdouts "$tmp/h" --trx "$tmp/e.trx"
  printf '<TestRun><Results><UnitTestResult testName="Holdouts.S.HO_RV_01_T(x: 1)" outcome="Passed"/><UnitTestResult testName="Holdouts.S.HO_RV_01_T(x: 2)" outcome="Failed"/><UnitTestResult testName="Holdouts.S.HO_CF_01_F" outcome="Passed"/></Results></TestRun>' > "$tmp/t.trx"
  case_ "theory case fails"        1 fail "HO-RV-01 failed" --holdouts "$tmp/h" --trx "$tmp/t.trx"
  printf 'not xml <<<' > "$tmp/bad.trx"
  case_ "unreadable TRX is error"  2 error "unreadable TRX" --holdouts "$tmp/h" --trx "$tmp/bad.trx"

  mkdir -p "$tmp/h2" "$tmp/h3" "$tmp/h4" "$tmp/h5"
  printf 'scenarios:\n  - id: RV-1\n    area: role-visibility\n' > "$tmp/h2/holdouts.yml"
  case_ "bad id is error"          2 error "bad holdouts.yml" --holdouts "$tmp/h2" --trx "$tmp/all.trx"
  printf 'scenarios:\n  - id: HO-RV-01\n    area: x\n  - id: HO-RV-01\n    area: x\n' > "$tmp/h3/holdouts.yml"
  case_ "duplicate id is error"    2 error "duplicate" --holdouts "$tmp/h3" --trx "$tmp/all.trx"
  case_ "no manifest is error"     2 error "no holdouts.yml" --holdouts "$tmp/h4" --trx "$tmp/all.trx"
  ln -s "$tmp/h/holdouts.yml" "$tmp/h5/holdouts.yml"
  case_ "symlinked manifest error" 2 error "symlink" --holdouts "$tmp/h5" --trx "$tmp/all.trx"
  printf 'scenarios: []\n' > "$tmp/h4/holdouts.yml"
  case_ "empty list is error"      2 error "non-empty" --holdouts "$tmp/h4" --trx "$tmp/all.trx"

  # --run-id writes holdouts.json and one event into the run of the repo it runs in.
  local rc=0 ev
  mkdir -p "$tmp/repo/.ai/runs/r1" && git -C "$tmp/repo" init -q
  ( cd "$tmp/repo" && bash "$SELF" --holdouts "$tmp/h" --trx "$tmp/f.trx" --out "$tmp/o.json" --run-id r1 ) >/dev/null 2>&1 || rc=$?
  ev="$(jq -r '"\(.agent) \(.event) \(.summary)"' "$tmp/repo/.ai/runs/r1/events.jsonl" 2>/dev/null || true)"
  if [ "$rc" = 1 ] && [ -f "$tmp/repo/.ai/runs/r1/holdouts.json" ] && [ "$ev" = "Verifier holdouts_verified fail: 1/2 passed" ]; then
    pass=$((pass + 1)); echo "ok   run-id records the verdict"
  else
    fail=$((fail + 1)); echo "FAIL run-id records the verdict (rc $rc, event '$ev')"
  fi
  rc=0
  ( cd "$tmp/repo" && bash "$SELF" --holdouts "$tmp/h" --trx "$tmp/all.trx" --out "$tmp/o.json" --run-id nope ) >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 2 ]; then pass=$((pass + 1)); echo "ok   unknown run-id is error"
  else fail=$((fail + 1)); echo "FAIL unknown run-id is error (rc $rc)"; fi

  rc=0; env -u AWS_ENDPOINT_URL bash "$SELF" --holdouts "$tmp/h" --repo . --out "$tmp/o.json" >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 2 ]; then pass=$((pass + 1)); echo "ok   a run without AWS_ENDPOINT_URL is refused"
  else fail=$((fail + 1)); echo "FAIL a run without AWS_ENDPOINT_URL is refused (rc $rc)"; fi
  rc=0; AWS_ENDPOINT_URL=http://127.0.0.1:9 bash "$SELF" --holdouts "$tmp/h" --repo "$tmp" --out "$tmp/o.json" >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 2 ] && [ "$(jq -r .verdict "$tmp/o.json" 2>/dev/null)" = error ] || ! command -v dotnet >/dev/null 2>&1; then
    pass=$((pass + 1)); echo "ok   a missing holdout project is error"
  else fail=$((fail + 1)); echo "FAIL a missing holdout project is error (rc $rc)"; fi

  echo "verify-holdouts self-test: $pass ok, $fail failed"
  [ "$fail" -eq 0 ]
}

if [ "$SELF_TEST" = "1" ]; then self_test; exit $?; fi
main
