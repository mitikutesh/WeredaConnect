#!/usr/bin/env bash
# scripts/factory/station.sh
#
# Small helpers for the factory's AI stations in CI.
#
# WHY:
#   Stations are model-independent: which model runs a station, and its caps
#   (turns, budget), live in .ai/factory/stations.conf, read from main, not in
#   the workflow YAML. And every station's token use and cost go into the run's
#   events.jsonl in one format, so scripts/factory-metrics.sh can add them up.
#
# Usage:
#   bash scripts/factory/station.sh config <station> [--conf <file>]
#       Prints driver=, model=, max_turns=, max_budget_usd= and claude_args=
#       (also appended to $GITHUB_OUTPUT when set). Fails on a missing or
#       malformed value, or a driver CI does not wire.
#   bash scripts/factory/station.sh usage <execution_file>
#       Prints one line from claude-code-action's execution file:
#       "cost_usd=<n> turns=<n> input_tokens=<n> output_tokens=<n>
#        cache_read_tokens=<n> cache_write_tokens=<n>" (zeros when absent).
#   bash scripts/factory/station.sh --self-test
#
# Exit: 0 ok, 1 bad config or self-test failure, 2 bad usage.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"

die() { echo "station: $*" >&2; exit "${2:-1}"; }

config() {
  local station="$1" conf="$2" key value driver model turns budget
  [[ "$station" =~ ^[a-z][a-z0-9_-]{0,31}$ ]] || die "bad station name '$station'" 2
  [ -f "$conf" ] && [ ! -L "$conf" ] || die "no stations file at $conf"
  get() { # the last <station>.<key>= line wins
    sed -n "s/^$station\\.$1=//p" "$conf" | tr -d '\r' | tail -n1
  }
  for key in driver model max_turns max_budget_usd; do
    value="$(get "$key")"
    [[ "$value" =~ ^[A-Za-z0-9._-]{1,64}$ ]] || die "$conf: $station.$key is missing or not [A-Za-z0-9._-]: '$value'"
  done
  driver="$(get driver)"; model="$(get model)"; turns="$(get max_turns)"; budget="$(get max_budget_usd)"
  [ "$driver" = "claude-code-action" ] \
    || die "$conf: $station.driver '$driver' is not wired in CI (only claude-code-action is); see .ai/factory.md"
  [[ "$turns" =~ ^[1-9][0-9]{0,2}$ ]] || die "$conf: $station.max_turns must be 1 to 999, got '$turns'"
  [[ "$budget" =~ ^[0-9]{1,3}(\.[0-9]{1,2})?$ ]] && [ "$budget" != "0" ] \
    || die "$conf: $station.max_budget_usd must be a positive amount like 4 or 2.50, got '$budget'"
  {
    echo "driver=$driver"
    echo "model=$model"
    echo "max_turns=$turns"
    echo "max_budget_usd=$budget"
    echo "claude_args=--model $model --max-turns $turns --max-budget-usd $budget"
  } | tee -a "${GITHUB_OUTPUT:-/dev/null}"
}

usage() {
  local file="$1"
  [ -f "$file" ] || { echo "cost_usd=0 turns=0 input_tokens=0 output_tokens=0 cache_read_tokens=0 cache_write_tokens=0"; return 0; }
  jq -r '
    def n: if type == "number" then . else 0 end;
    ([if type == "array" then .[] else . end | select(type == "object" and .type == "result")] | last) // {}
    | "cost_usd=\(.total_cost_usd | n) turns=\(.num_turns | n)"
      + " input_tokens=\(.usage.input_tokens | n) output_tokens=\(.usage.output_tokens | n)"
      + " cache_read_tokens=\(.usage.cache_read_input_tokens | n) cache_write_tokens=\(.usage.cache_creation_input_tokens | n)"
  ' "$file" 2>/dev/null || echo "cost_usd=0 turns=0 input_tokens=0 output_tokens=0 cache_read_tokens=0 cache_write_tokens=0"
}

self_test() {
  local tmp fail=0
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  t() { # t <name> <want rc> <needle> <args...>
    local name="$1" want="$2" needle="$3" out rc; shift 3
    out="$(GITHUB_OUTPUT='' bash "$SELF" "$@" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" = "$want" ] && grep -qF -- "$needle" <<< "$out"; then echo "  ok    $name"
    else echo "  FAIL  $name (rc=$rc want $want, looked for '$needle')"; printf '%s\n' "$out" | sed 's/^/        /'; fail=1; fi
  }
  printf 'review.driver=claude-code-action\nreview.model=m-1\nreview.max_turns=30\nreview.max_budget_usd=4\n' > "$tmp/ok.conf"
  printf 'review.driver=codex\nreview.model=m\nreview.max_turns=3\nreview.max_budget_usd=1\n' > "$tmp/codex.conf"
  printf 'review.driver=claude-code-action\nreview.model=m --dangerously-skip-permissions\nreview.max_turns=3\nreview.max_budget_usd=1\n' > "$tmp/inject.conf"
  printf 'review.driver=claude-code-action\nreview.model=m\nreview.max_turns=0\nreview.max_budget_usd=1\n' > "$tmp/turns.conf"
  printf 'review.driver=claude-code-action\nreview.model=m\nreview.max_turns=3\nreview.max_budget_usd=0\n' > "$tmp/budget.conf"
  printf 'review.driver=claude-code-action\nreview.model=old\nreview.max_turns=3\nreview.max_budget_usd=1\nreview.model=new\n' > "$tmp/last.conf"
  printf '[{"type":"system"},{"type":"result","total_cost_usd":1.25,"num_turns":7,"usage":{"input_tokens":10,"output_tokens":20,"cache_read_input_tokens":30,"cache_creation_input_tokens":40}}]' > "$tmp/exec.json"
  printf '[{"type":"result"}]' > "$tmp/bare.json"

  t "config prints claude_args"       0 "claude_args=--model m-1 --max-turns 30 --max-budget-usd 4" config review --conf "$tmp/ok.conf"
  t "the repo's stations parse (implement)" 0 "driver=claude-code-action" config implement
  t "the repo's stations parse (review)"    0 "driver=claude-code-action" config review
  t "missing station fails"           1 "review2.driver is missing"   config review2 --conf "$tmp/ok.conf"
  t "unwired driver fails"            1 "is not wired in CI"          config review --conf "$tmp/codex.conf"
  t "a flag cannot ride in a value"   1 "review.model is missing or not" config review --conf "$tmp/inject.conf"
  t "zero turns fails"                1 "max_turns must be"           config review --conf "$tmp/turns.conf"
  t "zero budget fails"               1 "max_budget_usd must be"      config review --conf "$tmp/budget.conf"
  t "last line wins"                  0 "model=new"                   config review --conf "$tmp/last.conf"
  t "bad station name"                2 "bad station name"            config 'x;y' --conf "$tmp/ok.conf"
  t "usage from an execution file"    0 "cost_usd=1.25 turns=7 input_tokens=10 output_tokens=20 cache_read_tokens=30 cache_write_tokens=40" usage "$tmp/exec.json"
  t "usage with no numbers"           0 "cost_usd=0 turns=0"          usage "$tmp/bare.json"
  t "usage with no file"              0 "cost_usd=0 turns=0"          usage "$tmp/nope.json"
  printf 'not json' > "$tmp/bad.json"
  t "usage of a broken file"          0 "cost_usd=0 turns=0"          usage "$tmp/bad.json"

  if [ "$fail" = 0 ]; then echo "station self-test passed"; else echo "station self-test FAILED"; return 1; fi
}

case "${1:-}" in
  config)
    [ $# -ge 2 ] || die "config needs a station" 2
    conf="$REPO_ROOT/.ai/factory/stations.conf"
    if [ "${3:-}" = "--conf" ]; then conf="${4:?--conf needs a file}"; fi
    config "$2" "$conf" ;;
  usage)
    [ $# -ge 2 ] || die "usage needs an execution file" 2
    usage "$2" ;;
  --self-test) self_test ;;
  -h|--help) sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) die "unknown command '${1:-}' (config, usage, --self-test)" 2 ;;
esac
