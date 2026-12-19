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
#   holdouts.yml   namespace: <test namespace>
#                  scenarios: [{id, area, cases, title}]
#   server/        WeredaConnect.Holdouts.csproj, xUnit tests that build the
#                  change's server through -p:WcRoot=<repo>. Nothing else from
#                  the change is compiled into the holdout assembly.
#   A test method named HO_RV_01_<Name> under server/ belongs to scenario
#   HO-RV-01. A result counts only when its test is <namespace>.<Class>.<Method>
#   and <Method> is declared under server/ in the holdouts repo; any other
#   result that names a holdout id is "unlisted". `cases` is the number of
#   results a scenario must have (1 per fact, 1 per theory case).
#
# Verdict:
#   pass   every scenario has exactly its cases, all passed, nothing unlisted,
#          and the test run completed (dotnet exit 0, TRX outcome Completed)
#   fail   a case failed or was skipped (failed), a case did not run (missing),
#          or a result names a holdout id it does not own (unlisted)
#   error  no TRX, a run that did not complete with nothing failed, a bad
#          holdouts repo or bad arguments; an error never counts as a pass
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
#   bash scripts/factory/verify-holdouts.sh --holdouts-url <git url> --repo . --out /tmp/holdouts.json
#        clones the holdouts into a temporary dir, deleted on exit (local runs:
#        keep no clone on disk where an agent could read it)
#   bash scripts/factory/verify-holdouts.sh --holdouts <dir> --repo . --out <json>
#        uses a checkout (CI checks the repo out for the run only)
#   ... --run-id <id>
#        also copies the JSON to .ai/runs/<id>/holdouts.json and appends to that
#        run's events.jsonl one AGENT_COMPLETED event (agent Verifier) and one
#        HOLDOUT_RESULT event per scenario
#   ... --verbose
#        prints the dotnet test output (the owner's local runs only, never CI)
#   bash scripts/factory/verify-holdouts.sh --holdouts <dir> --trx <file> --out <json>
#        judges an existing TRX file without building or running anything
#   bash scripts/factory/verify-holdouts.sh --self-test
#
# Needs: yq v4, jq and git; to run the tests also dotnet 10 and LocalStack
#   reachable through AWS_ENDPOINT_URL.

set -euo pipefail

HOLDOUTS=""
HOLDOUTS_URL=""
REPO=""
OUT=""
RUN_ID=""
TRX=""
VERBOSE=0
SELF_TEST=0
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"

usage() { sed -n '2,60p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --holdouts)     HOLDOUTS="${2:?--holdouts needs a dir}"; shift 2 ;;
    --holdouts-url) HOLDOUTS_URL="${2:?--holdouts-url needs a git url}"; shift 2 ;;
    --repo)         REPO="${2:?--repo needs a dir}"; shift 2 ;;
    --out)          OUT="${2:?--out needs a file}"; shift 2 ;;
    --run-id)       RUN_ID="${2:?--run-id needs an id}"; shift 2 ;;
    --trx)          TRX="${2:?--trx needs a file}"; shift 2 ;;
    --verbose)      VERBOSE=1; shift ;;
    --self-test)    SELF_TEST=1; shift ;;
    -h|--help)      usage; exit 0 ;;
    *) echo "verify-holdouts: unknown argument: $1" >&2; exit 2 ;;
  esac
done

need() { command -v "$1" >/dev/null 2>&1 || { echo "verify-holdouts: needs $1 on PATH" >&2; exit 2; }; }

# manifest <holdouts dir> <work dir>: writes <work>/manifest.tsv ("<id>\t<area>\t<cases>"),
# <work>/methods.txt (the holdout test methods declared under server/) and
# <work>/namespace.txt. Fails on a missing or symlinked holdouts.yml, a bad
# namespace, id, area or cases, a duplicate id, an id with no test method, or a
# test method whose id is not listed.
manifest() {
  local dir="$1" work="$2" f="$1/holdouts.yml" ns rows ids
  if [ ! -f "$f" ] || [ -L "$f" ]; then
    echo "no holdouts.yml (or a symlink) in $dir" >&2; return 1
  fi
  ns="$(yq '.namespace // ""' "$f")" || return 1
  if ! printf '%s' "$ns" | grep -qE '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)*$'; then
    echo "holdouts.yml needs a namespace (the tests' C# namespace)" >&2; return 1
  fi
  rows="$(yq -o json '.scenarios' "$f" | jq -r '
    if (type != "array" or length == 0) then error("scenarios must be a non-empty list") else . end
    | .[]
    | if ((.id // "" | tostring) | test("^HO-[A-Z]+-[0-9]+$"))
         and ((.area // "" | tostring) | test("^[a-z][a-z-]*$"))
         and ((.cases | type) == "number" and .cases >= 1 and .cases <= 100 and (.cases | floor) == .cases)
      then "\(.id)\t\(.area)\t\(.cases)"
      else error("bad scenario (id HO-<AREA>-<n>, area lower-case, cases 1 to 100): \(.id // "no id")") end')" || return 1
  if [ -n "$(printf '%s\n' "$rows" | cut -f1 | sort | uniq -d)" ]; then
    echo "duplicate scenario ids in holdouts.yml" >&2; return 1
  fi
  [ -d "$dir/server" ] && [ ! -L "$dir/server" ] || { echo "no server/ dir in the holdouts" >&2; return 1; }
  find "$dir/server" -type f -name '*.cs' -not -path '*/bin/*' -not -path '*/obj/*' -print0 \
    | xargs -0 grep -hoE '(Task|void)[[:space:]]+HO_[A-Z]+_[0-9]+_[A-Za-z0-9_]+[[:space:]]*\(' 2>/dev/null \
    | sed -E 's/^(Task|void)[[:space:]]+//; s/[[:space:]]*\($//' | sort -u > "$work/methods.txt" || true
  ids="$(printf '%s\n' "$rows" | cut -f1)"
  local m id
  while IFS= read -r m; do
    [ -n "$m" ] || continue
    id="$(printf '%s' "$m" | sed -E 's/^(HO_[A-Z]+_[0-9]+)_.*/\1/' | tr '_' '-')"
    printf '%s\n' "$ids" | grep -qxF "$id" || { echo "test $m has no scenario $id in holdouts.yml" >&2; return 1; }
  done < "$work/methods.txt"
  while IFS= read -r id; do
    grep -q "^$(printf '%s' "$id" | tr '-' '_')_" "$work/methods.txt" \
      || { echo "scenario $id has no test method under server/" >&2; return 1; }
  done <<< "$ids"
  printf '%s\n' "$rows" > "$work/manifest.tsv"
  printf '%s' "$ns" > "$work/namespace.txt"
}

# trx_rows <trx> <namespace> <methods file>: prints "<id>\t<valid>\t<outcome>" for
# every result whose test name carries a holdout id (HO_RV_01 -> HO-RV-01).
# valid is "yes" when the test is <namespace>.<Class>.<Method>[(args)] with
# Method one of the declared holdout methods.
trx_rows() {
  yq -p xml -o json '.TestRun.Results.UnitTestResult // []' "$1" | jq -r --arg ns "$2" --rawfile ms "$3" '
    ($ms | split("\n") | map(select(length > 0))) as $methods
    | [.] | flatten | .[] | select(type == "object")
    | (.["+@testName"] // "" | tostring) as $n | (.["+@outcome"] // "" | tostring) as $o
    | ([$n | match("HO_[A-Z]+_[0-9]+") | .string] | first) as $raw
    | select($raw != null)
    | ($n | sub("\\(.*$"; "")) as $full
    | ($full | split(".") | last) as $method
    | (($full | startswith($ns + ".")) and ($full | ltrimstr($ns + ".") | test("^[A-Za-z_][A-Za-z0-9_]*\\.[A-Za-z0-9_]+$"))
       and ($methods | index($method)) != null) as $valid
    | "\($raw | gsub("_"; "-"))\t\(if $valid then "yes" else "no" end)\t\($o)"'
}

# trx_outcome <trx>: the run's own outcome (Completed, Failed, Aborted, ...).
trx_outcome() {
  yq -p xml -o json '.TestRun.ResultSummary["+@outcome"] // ""' "$1" 2>/dev/null | tr -d '"' || true
}

# judge <manifest tsv> <results tsv> <completed yes|no> <why not>: the verdict JSON.
judge() {
  jq -n --rawfile m "$1" --rawfile r "$2" --arg completed "$3" --arg why "$4" '
    def rows(s): s | split("\n") | map(select(length > 0) | split("\t"));
    rows($m) as $man | rows($r) as $res
    | [ $man[] | .[0] as $id | .[1] as $area | (.[2] | tonumber) as $cases
        | [ $res[] | select(.[0] == $id and .[1] == "yes") | .[2] ] as $os
        | { id: $id, area: $area,
            result: (if ($os | length) == 0 then "missing"
                     elif any($os[]; . != "Passed") then "failed"
                     elif ($os | length) < $cases then "missing"
                     elif ($os | length) > $cases then "failed"
                     else "passed" end) } ] as $listed
    | [ $res[] | select(.[1] != "yes") | .[0] ] | unique
      | map({ id: ., area: "", result: "unlisted" }) as $unlisted
    | ($listed + $unlisted) as $all
    | def n(r): [ $all[] | select(.result == r) ] | length;
      (all($all[]; .result == "passed")) as $ok
    | { verdict: (if $ok and $completed == "yes" then "pass" elif $ok then "error" else "fail" end),
        # dotnet exits 1 and the TRX says Failed for any failed test, so an
        # incomplete run is told apart by what it left out: a missing scenario.
        reason: (if $completed != "yes" and ($ok or n("missing") > 0)
                 then "the test run did not complete (\($why)); run locally with --verbose" else "" end),
        counts: { passed: n("passed"), failed: n("failed"), missing: n("missing"),
                  unlisted: n("unlisted"), total: ($all | length) },
        scenarios: $all }'
}

error_json() { jq -n --arg r "$1" '{verdict: "error", reason: $r, counts: {}, scenarios: []}'; }

# report <json file>: the only lines that reach a log.
report() {
  jq -r '.scenarios[] | "\(.id) \(.result)"' "$1"
  jq -r 'if .verdict == "error" then "holdouts: error: \(.reason)"
         else "holdouts: \(.verdict) (\(.counts.passed)/\(.counts.total) passed)"
              + (if (.reason // "") != "" then "; \(.reason)" else "" end) end' "$1"
}

record_run() {
  local json="$1" run_dir summary id result
  # shellcheck disable=SC1091 # checked on its own
  . "$SCRIPT_DIR/../lib/ai-common.sh"
  run_dir="$(ai_run_dir "$RUN_ID")"
  [ -d "$run_dir" ] || { echo "verify-holdouts: no run dir $run_dir" >&2; return 1; }
  cp "$json" "$run_dir/holdouts.json"
  summary="$(jq -r 'if .verdict == "error" then "holdouts error: \(.reason)"
                    else "holdouts \(.verdict): \(.counts.passed)/\(.counts.total) passed" end' "$json")"
  ai_emit_event "$RUN_ID" "Verifier" "AGENT_COMPLETED" "Verification" "holdouts.json" "$summary"
  while IFS=$'\t' read -r id result; do
    ai_emit_event "$RUN_ID" "Verifier" "HOLDOUT_RESULT" "Verification" "$id" "$result"
  done < <(jq -r '.scenarios[] | "\(.id)\t\(.result)"' "$json")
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
  if [ -n "$HOLDOUTS" ] && [ -n "$HOLDOUTS_URL" ]; then
    echo "verify-holdouts: give --holdouts or --holdouts-url, not both" >&2; exit 2
  fi
  [ -n "$HOLDOUTS" ] || [ -n "$HOLDOUTS_URL" ] || { echo "verify-holdouts: --holdouts or --holdouts-url is required" >&2; exit 2; }
  [ -n "$OUT" ] || { echo "verify-holdouts: --out is required" >&2; exit 2; }
  if [ -z "$TRX" ]; then
    # Checked before anything runs, so a bad call never looks like a result.
    [ -n "$REPO" ] || { echo "verify-holdouts: --repo is required" >&2; exit 2; }
    [ -n "${AWS_ENDPOINT_URL:-}" ] || { echo "verify-holdouts: set AWS_ENDPOINT_URL to LocalStack" >&2; exit 2; }
  fi
  local trx completed="yes" why=""
  # Global, not local: the EXIT trap runs after main's locals are gone.
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  local work="$WORK"

  if [ -n "$HOLDOUTS_URL" ]; then
    need git
    if ! git clone --quiet --depth 1 -- "$HOLDOUTS_URL" "$work/holdouts" > "$work/clone.log" 2>&1; then
      error_json "could not clone the holdouts" > "$work/out.json"
      finish "$work/out.json"
    fi
    HOLDOUTS="$work/holdouts"
  fi

  if ! manifest "$HOLDOUTS" "$work" 2> "$work/manifest.err"; then
    error_json "bad holdouts repo: $(tr '\n' ' ' < "$work/manifest.err" | cut -c1-200)" > "$work/out.json"
    finish "$work/out.json"
  fi

  if [ -n "$TRX" ]; then
    trx="$TRX"
  else
    local repo proj rc=0
    repo="$(cd "$REPO" && pwd)"
    proj="$HOLDOUTS/server/WeredaConnect.Holdouts.csproj"
    if [ ! -f "$proj" ] || [ ! -f "$repo/server/WeredaConnect.Server.csproj" ]; then
      error_json "holdout project or server project not found" > "$work/out.json"
      finish "$work/out.json"
    fi
    need dotnet
    # en_US: some server tests fail under other locales (number formats).
    # The change's own code runs inside dotnet test, so it gets no CI tokens
    # and no paths of the runner's file commands, workspace or temp dir. This
    # is a speed bump, not a boundary: code that sets out to forge a result can
    # still find the runner's files. The owner's review is the gate for that.
    ( export REQUIRE_LOCALSTACK=true LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
      env -u GITHUB_OUTPUT -u GITHUB_ENV -u GITHUB_PATH -u GITHUB_STATE \
          -u GITHUB_STEP_SUMMARY -u GITHUB_TOKEN -u GH_TOKEN \
          -u ACTIONS_RUNTIME_TOKEN -u ACTIONS_RUNTIME_URL -u ACTIONS_RESULTS_URL \
          -u ACTIONS_ID_TOKEN_REQUEST_TOKEN -u ACTIONS_ID_TOKEN_REQUEST_URL \
          -u RUNNER_TEMP -u GITHUB_WORKSPACE \
        dotnet test "$proj" -c Release "-p:WcRoot=$repo" \
          --logger "trx;LogFileName=holdouts.trx" --results-directory "$work/results"
    ) > "$work/dotnet.log" 2>&1 || rc=$?
    [ "$VERBOSE" = "1" ] && cat "$work/dotnet.log" >&2
    trx="$work/results/holdouts.trx"
    if [ ! -f "$trx" ]; then
      error_json "no test results (build or test host failed, dotnet exit $rc); run locally with --verbose" > "$work/out.json"
      finish "$work/out.json"
    fi
    if [ "$rc" != 0 ]; then completed="no"; why="dotnet exit $rc"; fi
  fi

  if ! trx_rows "$trx" "$(cat "$work/namespace.txt")" "$work/methods.txt" > "$work/results.tsv" 2>/dev/null; then
    error_json "unreadable TRX file" > "$work/out.json"
    finish "$work/out.json"
  fi
  local outcome
  outcome="$(trx_outcome "$trx")"
  if [ "$outcome" != "Completed" ]; then
    completed="no"; why="${why:+$why, }TRX outcome '${outcome:-none}'"
  fi
  judge "$work/manifest.tsv" "$work/results.tsv" "$completed" "$why" > "$work/out.json"
  finish "$work/out.json"
}

# --- self-test -----------------------------------------------------------------
self_test() {
  need yq; need jq; need git
  local pass=0 fail=0
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  local tmp="$WORK"

  # hdir <dir> <manifest yaml> <C# source>: a holdouts repo fixture.
  hdir() { mkdir -p "$1/server"; printf '%s\n' "$2" > "$1/holdouts.yml"; printf '%s\n' "$3" > "$1/server/S.cs"; }
  local good_yml good_cs
  good_yml='namespace: WeredaConnect.Holdouts
scenarios:
  - id: HO-RV-01
    area: role-visibility
    cases: 2
    title: t1
  - id: HO-CF-01
    area: core-flow
    cases: 1
    title: t2'
  good_cs='public sealed class S {
  [HoldoutFact] public async Task HO_RV_01_A() { }
  [HoldoutFact] public void HO_RV_01_B() { }
  [HoldoutFact] public async Task HO_CF_01_Flow() { }
  private void Helper() { }
}'
  hdir "$tmp/h" "$good_yml" "$good_cs"

  # trx <file> <run outcome> <name:outcome>... ; a name without a dot is
  # prefixed with the fixture's namespace and class.
  trx() {
    local f="$1" run="$2" r n o; shift 2
    { echo '<?xml version="1.0" encoding="utf-8"?>'
      echo '<TestRun id="x" xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010"><Results>'
      for r in "$@"; do n="${r%:*}"; o="${r##*:}"
        case "$n" in *.*) ;; *) n="WeredaConnect.Holdouts.S.$n" ;; esac
        echo "<UnitTestResult testId=\"$n\" testName=\"$n\" outcome=\"$o\" />"; done
      echo '</Results>'
      [ -n "$run" ] && echo "<ResultSummary outcome=\"$run\"><Counters total=\"1\" /></ResultSummary>"
      echo '</TestRun>'; } > "$f"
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

  trx "$tmp/all.trx" Completed HO_RV_01_A:Passed HO_RV_01_B:Passed HO_CF_01_Flow:Passed Helper:Passed
  case_ "all pass"                   0 pass "holdouts: pass (2/2 passed)" --holdouts "$tmp/h" --trx "$tmp/all.trx"
  trx "$tmp/f.trx" Failed HO_RV_01_A:Passed HO_RV_01_B:Failed HO_CF_01_Flow:Passed
  case_ "one case of an id fails"    1 fail "HO-RV-01 failed" --holdouts "$tmp/h" --trx "$tmp/f.trx"
  trx "$tmp/m.trx" Completed HO_RV_01_A:Passed HO_RV_01_B:Passed
  case_ "id that did not run"        1 fail "HO-CF-01 missing" --holdouts "$tmp/h" --trx "$tmp/m.trx"
  trx "$tmp/c.trx" Completed HO_RV_01_A:Passed HO_CF_01_Flow:Passed
  case_ "a dropped case is missing"  1 fail "HO-RV-01 missing" --holdouts "$tmp/h" --trx "$tmp/c.trx"
  trx "$tmp/x.trx" Completed HO_RV_01_A:Passed HO_RV_01_B:Passed "HO_RV_01_B(x: 2):Passed" HO_CF_01_Flow:Passed
  case_ "an extra case fails"        1 fail "HO-RV-01 failed" --holdouts "$tmp/h" --trx "$tmp/x.trx"
  trx "$tmp/s.trx" Completed HO_RV_01_A:Passed HO_RV_01_B:Passed HO_CF_01_Flow:NotExecuted
  case_ "skipped test fails"         1 fail "HO-CF-01 failed" --holdouts "$tmp/h" --trx "$tmp/s.trx"
  trx "$tmp/u.trx" Completed HO_RV_01_A:Passed HO_RV_01_B:Passed HO_CF_01_Flow:Passed HO_RV_09_X:Passed
  case_ "unlisted id fails"          1 fail "HO-RV-09 unlisted" --holdouts "$tmp/h" --trx "$tmp/u.trx"
  trx "$tmp/d.trx" Completed HO_RV_01_A:Skipped HO_RV_01_B:Skipped HO_CF_01_Flow:Skipped \
    HO_RV_01_Ok:Passed HO_RV_01_Ok2:Passed HO_CF_01_Ok:Passed
  case_ "decoys never count"         1 fail "HO-RV-01 unlisted" --holdouts "$tmp/h" --trx "$tmp/d.trx"
  trx "$tmp/n.trx" Completed WeredaConnect.Server.Tests.S.HO_RV_01_A:Passed WeredaConnect.Server.Tests.S.HO_RV_01_B:Passed \
    WeredaConnect.Server.Tests.S.HO_CF_01_Flow:Passed
  case_ "real names, other namespace" 1 fail "HO-CF-01 missing" --holdouts "$tmp/h" --trx "$tmp/n.trx"
  trx "$tmp/a.trx" Aborted HO_RV_01_A:Passed HO_RV_01_B:Passed HO_CF_01_Flow:Passed
  case_ "aborted run is error"       2 error "did not complete" --holdouts "$tmp/h" --trx "$tmp/a.trx"
  trx "$tmp/am.trx" Aborted HO_RV_01_A:Passed HO_RV_01_B:Passed
  case_ "a crash says so"            1 fail "fail (1/2 passed); the test run did not complete" --holdouts "$tmp/h" --trx "$tmp/am.trx"
  trx "$tmp/f.trx" Failed HO_RV_01_A:Passed HO_RV_01_B:Failed HO_CF_01_Flow:Passed
  case_ "a plain failure is no crash" 1 fail "holdouts: fail (1/2 passed)" --holdouts "$tmp/h" --trx "$tmp/f.trx"
  if bash "$SELF" --out "$tmp/o.json" --holdouts "$tmp/h" --trx "$tmp/f.trx" 2>&1 | grep -q "did not complete"; then
    fail=$((fail + 1)); echo "FAIL a plain failure is not called incomplete"
  else pass=$((pass + 1)); echo "ok   a plain failure is not called incomplete"; fi
  rm -f "$tmp/o.json"
  trx "$tmp/ns.trx" "" HO_RV_01_A:Passed HO_RV_01_B:Passed HO_CF_01_Flow:Passed
  case_ "no run outcome is error"    2 error "TRX outcome 'none'" --holdouts "$tmp/h" --trx "$tmp/ns.trx"
  trx "$tmp/e.trx" Completed
  case_ "no results at all"          1 fail "holdouts: fail (0/2 passed)" --holdouts "$tmp/h" --trx "$tmp/e.trx"
  printf '<TestRun><Results><UnitTestResult testName="WeredaConnect.Holdouts.S.HO_RV_01_A(x: 1)" outcome="Passed"/><UnitTestResult testName="WeredaConnect.Holdouts.S.HO_RV_01_A(x: 2)" outcome="Failed"/><UnitTestResult testName="WeredaConnect.Holdouts.S.HO_CF_01_Flow" outcome="Passed"/></Results><ResultSummary outcome="Failed"/></TestRun>' > "$tmp/t.trx"
  case_ "theory case fails"          1 fail "HO-RV-01 failed" --holdouts "$tmp/h" --trx "$tmp/t.trx"
  printf 'not xml <<<' > "$tmp/bad.trx"
  case_ "unreadable TRX is error"    2 error "unreadable TRX" --holdouts "$tmp/h" --trx "$tmp/bad.trx"

  hdir "$tmp/h2" 'namespace: N
scenarios:
  - id: RV-1
    area: role-visibility
    cases: 1' "$good_cs"
  case_ "bad id is error"            2 error "bad holdouts repo" --holdouts "$tmp/h2" --trx "$tmp/all.trx"
  hdir "$tmp/h3" 'namespace: N
scenarios:
  - id: HO-RV-01
    area: x
    cases: 1
  - id: HO-RV-01
    area: x
    cases: 1' "$good_cs"
  case_ "duplicate id is error"      2 error "duplicate" --holdouts "$tmp/h3" --trx "$tmp/all.trx"
  mkdir -p "$tmp/h4"
  case_ "no manifest is error"       2 error "no holdouts.yml" --holdouts "$tmp/h4" --trx "$tmp/all.trx"
  mkdir -p "$tmp/h5/server"; cp "$tmp/h/server/S.cs" "$tmp/h5/server/"
  ln -s "$tmp/h/holdouts.yml" "$tmp/h5/holdouts.yml"
  case_ "symlinked manifest error"   2 error "symlink" --holdouts "$tmp/h5" --trx "$tmp/all.trx"
  hdir "$tmp/h6" 'namespace: N
scenarios: []' "$good_cs"
  case_ "empty list is error"        2 error "non-empty" --holdouts "$tmp/h6" --trx "$tmp/all.trx"
  hdir "$tmp/h7" "${good_yml/cases: 2/cases: 0}" "$good_cs"
  case_ "zero cases is error"        2 error "cases 1 to 100" --holdouts "$tmp/h7" --trx "$tmp/all.trx"
  hdir "$tmp/h8" "${good_yml/namespace: WeredaConnect.Holdouts/}" "$good_cs"
  case_ "no namespace is error"      2 error "needs a namespace" --holdouts "$tmp/h8" --trx "$tmp/all.trx"
  hdir "$tmp/h9" "$good_yml" "${good_cs/HO_CF_01_Flow/CF_Flow}"
  case_ "id without a test is error" 2 error "HO-CF-01 has no test method" --holdouts "$tmp/h9" --trx "$tmp/all.trx"
  hdir "$tmp/h10" "$good_yml" "${good_cs/Helper/HO_RV_02_Extra}"
  case_ "test without an id is error" 2 error "HO_RV_02_Extra has no scenario" --holdouts "$tmp/h10" --trx "$tmp/all.trx"

  # --holdouts-url clones into a temporary dir and judges from there.
  git -C "$tmp/h" init -q && git -C "$tmp/h" add -A \
    && git -C "$tmp/h" -c user.name=t -c user.email=t@invalid commit -qm t
  case_ "holdouts-url clones"        0 pass "holdouts: pass (2/2 passed)" --holdouts-url "$tmp/h" --trx "$tmp/all.trx"
  case_ "a bad url is error"         2 error "could not clone" --holdouts-url "$tmp/nope" --trx "$tmp/all.trx"
  local rc=0
  bash "$SELF" --holdouts "$tmp/h" --holdouts-url "$tmp/h" --trx "$tmp/all.trx" --out "$tmp/o.json" >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 2 ] && [ ! -f "$tmp/o.json" ]; then pass=$((pass + 1)); echo "ok   holdouts and holdouts-url together are refused"
  else fail=$((fail + 1)); echo "FAIL holdouts and holdouts-url together are refused (rc $rc)"; fi

  # --run-id writes holdouts.json and the events into the run of the repo it runs in.
  local ev
  rc=0
  mkdir -p "$tmp/repo/.ai/runs/r1" && git -C "$tmp/repo" init -q
  ( cd "$tmp/repo" && bash "$SELF" --holdouts "$tmp/h" --trx "$tmp/f.trx" --out "$tmp/o.json" --run-id r1 ) >/dev/null 2>&1 || rc=$?
  ev="$(jq -r '"\(.agent) \(.event) \(.artifact) \(.summary)"' "$tmp/repo/.ai/runs/r1/events.jsonl" 2>/dev/null | tr '\n' '|' || true)"
  if [ "$rc" = 1 ] && [ -f "$tmp/repo/.ai/runs/r1/holdouts.json" ] \
     && [ "$ev" = "Verifier AGENT_COMPLETED holdouts.json holdouts fail: 1/2 passed|Verifier HOLDOUT_RESULT HO-RV-01 failed|Verifier HOLDOUT_RESULT HO-CF-01 passed|" ]; then
    pass=$((pass + 1)); echo "ok   run-id records the verdict and each scenario"
  else
    fail=$((fail + 1)); echo "FAIL run-id records the verdict and each scenario (rc $rc, events '$ev')"
  fi
  rc=0
  ( cd "$tmp/repo" && bash "$SELF" --holdouts "$tmp/h" --trx "$tmp/all.trx" --out "$tmp/o.json" --run-id nope ) >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 2 ]; then pass=$((pass + 1)); echo "ok   unknown run-id is error"
  else fail=$((fail + 1)); echo "FAIL unknown run-id is error (rc $rc)"; fi

  # A run (not --trx) is refused before anything runs, and a missing project is
  # an error result; neither needs dotnet.
  rc=0; rm -f "$tmp/o.json"
  env -u AWS_ENDPOINT_URL bash "$SELF" --holdouts "$tmp/h" --repo . --out "$tmp/o.json" >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 2 ] && [ ! -f "$tmp/o.json" ]; then pass=$((pass + 1)); echo "ok   a run without AWS_ENDPOINT_URL is refused"
  else fail=$((fail + 1)); echo "FAIL a run without AWS_ENDPOINT_URL is refused (rc $rc)"; fi
  local saved_endpoint="${AWS_ENDPOINT_URL-}"
  export AWS_ENDPOINT_URL=http://127.0.0.1:9
  case_ "a missing holdout project is error" 2 error "project not found" --holdouts "$tmp/h" --repo "$tmp"
  if [ -n "$saved_endpoint" ]; then export AWS_ENDPOINT_URL="$saved_endpoint"; else unset AWS_ENDPOINT_URL; fi

  echo "verify-holdouts self-test: $pass ok, $fail failed"
  [ "$fail" -eq 0 ]
}

if [ "$SELF_TEST" = "1" ]; then self_test; exit $?; fi
main
