#!/usr/bin/env bash
# scripts/factory/check-paths.sh
#
# Checks the paths a factory change touches against its spec and the
# factory's guardrails.
#
# WHY:
#   A spec's scope.paths is the whole of what the factory may change, and the
#   factory must never change its own guardrails (.ai/factory/guardrails.conf:
#   workflows, Claude Code settings and hooks, the tier rules, the holdouts,
#   the security lints), whatever a spec says. pr-tier.sh runs this from main
#   on every factory/<spec-id> PR, so the factory/risk-tier status fails on a
#   violation; factory-build.yml runs it before it opens the PR.
#
# Usage:
#   <paths> | bash scripts/factory/check-paths.sh [--spec <spec.md>] [--guardrails <conf>]
#   bash scripts/factory/check-paths.sh --self-test
#
#   --spec <file>        also require every path to match one of the spec's
#                        scope.paths globs (a spec with none fails closed)
#   --guardrails <file>  default: .ai/factory/guardrails.conf next to this script
#
# Input (stdin): one path per line. Give both paths of a rename.
# Patterns are bash [[ == ]] patterns: `*` crosses `/`, as in risk-tiers.conf.
# A guardrails line "!<pattern>" is an exception: a path it matches (exact
# letter case) is not a guardrail, and is then judged by the spec's scope only.
#
# Output: one line per violation, "guardrail: <path>" or "outside scope: <path>".
# Exit: 0 no violation, 1 violations, 2 bad usage, spec or rules (fails closed).

set -euo pipefail
set -f   # paths and patterns are data: never expand them against the disk

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"
GUARDRAILS="$REPO_ROOT/.ai/factory/guardrails.conf"
SPEC=""

die() { echo "check-paths: $*" >&2; exit 2; }

# load_guardrails: GUARD=(patterns of the guardrails file) and EXCEPT=(its
# exceptions, the lines that start with "!"), in this shell so a bad line stops
# the whole check. An exception takes a path out of the guardrails; the path
# must still match the spec's scope.paths.
GUARD=()
EXCEPT=()
load_guardrails() {
  local line
  [ -f "$GUARDRAILS" ] && [ ! -L "$GUARDRAILS" ] || die "no guardrails file at $GUARDRAILS (fails closed)"
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in ''|'#'*) continue ;; esac
    [[ "$line" == *[[:space:]]* ]] && die "$GUARDRAILS: one pattern per line, no spaces: '$line'"
    if [[ "$line" == '!'* ]]; then
      [ -n "${line#!}" ] || die "$GUARDRAILS: an exception needs a pattern after '!'"
      EXCEPT+=("${line#!}")
    else
      GUARD+=("$line")
    fi
  done < "$GUARDRAILS"
  [ "${#GUARD[@]}" -gt 0 ] || die "$GUARDRAILS lists no pattern (fails closed)"
}

# matches_any <path> <patterns...>: 0 when a pattern matches.
matches_any() {
  local path="$1" p; shift
  for p in "$@"; do
    # shellcheck disable=SC2053  # the right side is a pattern on purpose
    [[ "$path" == $p ]] && return 0
  done
  return 1
}

# guarded <path>: 0 when a guardrail matches, in any letter case: the owner's
# macOS checkout does not tell CLAUDE.md from claude.md. An exception is
# matched case-sensitively, so only the exact path the owner wrote is let out.
guarded() {
  local rc=1
  shopt -s nocasematch
  matches_any "$1" "${GUARD[@]}" && rc=0
  shopt -u nocasematch
  if [ "$rc" = 0 ] && [ "${#EXCEPT[@]}" -gt 0 ] && matches_any "$1" "${EXCEPT[@]}"; then rc=1; fi
  return "$rc"
}

check() {
  local scope=() p path bad=0 globs
  load_guardrails
  if [ -n "$SPEC" ]; then
    [ -f "$SPEC" ] && [ ! -L "$SPEC" ] || die "no spec at $SPEC"
    globs="$(yq --front-matter=extract '.scope.paths // [] | .[] | select(tag == "!!str")' "$SPEC" 2>/dev/null)" \
      || die "$SPEC: front matter does not parse (fails closed)"
    while IFS= read -r p; do
      [ -n "$p" ] && scope+=("$p")
    done <<< "$globs"
    [ "${#scope[@]}" -gt 0 ] || die "$SPEC has no scope.paths, so nothing is in scope (fails closed)"
  fi

  while IFS= read -r path || [ -n "$path" ]; do
    path="${path%$'\r'}"
    [ -n "$path" ] || continue
    if guarded "$path"; then
      echo "guardrail: $path"; bad=1
    elif [ -n "$SPEC" ] && ! matches_any "$path" "${scope[@]}"; then
      echo "outside scope: $path"; bad=1
    fi
  done
  return "$bad"
}

self_test() {
  local tmp fail=0
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  cat > "$tmp/spec.md" <<'EOF'
---
id: ZZ-PATHS-1
scope:
  paths:
    - mobile/test/features/help/*
    - mobile/lib/shared/l10n/app_*.arb
---
# x
EOF
  printf -- '---\nid: ZZ-NOSCOPE\n---\n# x\n' > "$tmp/noscope.md"
  printf -- '---\nid: ZZ-EMPTY\nscope:\n  paths: []\n---\n# x\n' > "$tmp/empty.md"
  printf '# no patterns\n\n' > "$tmp/empty.conf"
  printf '.github/*\ntwo words\n' > "$tmp/bad.conf"
  printf '.github/*\n!.github/workflows/ok.yml\n' > "$tmp/except.conf"
  printf '.github/*\n!\n' > "$tmp/bang.conf"
  printf -- '---\nid: ZZ-WF\nscope:\n  paths:\n    - .github/workflows/ok.yml\n---\n# x\n' > "$tmp/wf.md"

  # t <name> <want rc> <needle> <stdin> [args...]
  t() {
    local name="$1" want="$2" needle="$3" input="$4" out rc; shift 4
    out="$(printf '%s' "$input" | bash "$SELF" "$@" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" = "$want" ] && { [ -z "$needle" ] || grep -qF -- "$needle" <<< "$out"; }; then echo "  ok    $name"
    else echo "  FAIL  $name (rc=$rc want $want, looked for '$needle')"; printf '%s\n' "$out" | sed 's/^/        /'; fail=1; fi
  }

  t "in scope passes"                 0 ""                                  $'mobile/test/features/help/a_test.dart\n' --spec "$tmp/spec.md"
  t "deep path in scope (* crosses /)" 0 ""                                 $'mobile/test/features/help/x/y_test.dart\n' --spec "$tmp/spec.md"
  t "second glob in scope"            0 ""                                  $'mobile/lib/shared/l10n/app_am.arb\n' --spec "$tmp/spec.md"
  t "outside scope fails"             1 "outside scope: mobile/lib/main.dart" $'mobile/test/features/help/a.dart\nmobile/lib/main.dart\n' --spec "$tmp/spec.md"
  t "no spec: scope not checked"      0 ""                                  $'mobile/lib/main.dart\n'
  t "workflow is a guardrail"         1 "guardrail: .github/workflows/x.yml" $'.github/workflows/x.yml\n'
  t "guardrail beats scope"           1 "guardrail: .claude/hooks/pre_tool_use.sh" $'.claude/hooks/pre_tool_use.sh\n' --spec "$tmp/spec.md"
  t "settings is a guardrail"         1 "guardrail: .claude/settings.json" $'.claude/settings.json\n'
  t "tier rules are guardrails"       1 "guardrail: .ai/factory/risk-tiers.conf" $'.ai/factory/risk-tiers.conf\n'
  t "classifier is a guardrail"       1 "guardrail: scripts/factory/classify-tier.sh" $'scripts/factory/classify-tier.sh\n'
  t "holdouts in any case"            1 "guardrail: server/tests/HoldOuts/X.cs" $'server/tests/HoldOuts/X.cs\n'
  t "security lint is a guardrail"    1 "guardrail: scripts/check_no_pipe_to_shell.sh" $'scripts/check_no_pipe_to_shell.sh\n'
  t "gitleaks config is a guardrail"  1 "guardrail: .gitleaks.toml" $'.gitleaks.toml\n'
  t "specs are guardrails"            1 "guardrail: specs/features/x.md" $'specs/features/x.md\n'
  t "a guardrail in another case"     1 "guardrail: .GITHUB/workflows/x.yml" $'.GITHUB/workflows/x.yml\n'
  t "claude.md in lower case"         1 "guardrail: claude.md"              $'claude.md\n'
  t "a nested CLAUDE.md"              1 "guardrail: server/CLAUDE.md"       $'server/CLAUDE.md\n'
  t "CLAUDE.local.md"                 1 "guardrail: CLAUDE.local.md"        $'CLAUDE.local.md\n'
  t "AGENTS.md"                       1 "guardrail: mobile/AGENTS.md"       $'mobile/AGENTS.md\n'
  t "an MCP config"                   1 "guardrail: .mcp.json"              $'.mcp.json\n'
  t "Claude skills"                   1 "guardrail: .claude/skills/x/SKILL.md" $'.claude/skills/x/SKILL.md\n'
  t "admin until CI tests it"         1 "guardrail: admin/src/App.tsx"      $'admin/src/App.tsx\n'
  t "scope stays case-sensitive"      1 "outside scope: Mobile/test/features/help/a.dart" $'Mobile/test/features/help/a.dart\n' --spec "$tmp/spec.md"
  t "every violation is listed"       1 "outside scope: server/src/A.cs" $'.github/x\nserver/src/A.cs\n' --spec "$tmp/spec.md"
  t "pattern-like path is data"       1 "outside scope: mobile/test/features/*" $'mobile/test/features/*\n' --spec "$tmp/spec.md"
  t "CRLF input is trimmed"           0 ""                                  $'mobile/test/features/help/a.dart\r\n' --spec "$tmp/spec.md"
  t "spec without scope fails closed" 2 "has no scope.paths"                $'mobile/test/features/help/a.dart\n' --spec "$tmp/noscope.md"
  t "empty scope fails closed"        2 "has no scope.paths"                $'mobile/test/features/help/a.dart\n' --spec "$tmp/empty.md"
  t "missing spec fails closed"       2 "no spec at"                        $'x\n' --spec "$tmp/nope.md"
  t "missing guardrails fails closed" 2 "no guardrails file"                $'x\n' --guardrails "$tmp/nope.conf"
  t "empty guardrails fails closed"   2 "lists no pattern"                  $'x\n' --guardrails "$tmp/empty.conf"
  t "bad guardrails line fails"       2 "one pattern per line"              $'x\n' --guardrails "$tmp/bad.conf"
  t "bad line after a good one fails" 2 "one pattern per line"              $'.github/x\n' --guardrails "$tmp/bad.conf"
  t "empty input passes"              0 ""                                  ''
  t "an exception leaves the guardrails" 0 ""                               $'.github/workflows/ok.yml\n' --guardrails "$tmp/except.conf"
  t "its neighbour stays guarded"     1 "guardrail: .github/workflows/other.yml" $'.github/workflows/other.yml\n' --guardrails "$tmp/except.conf"
  t "an exception is case-sensitive"  1 "guardrail: .github/workflows/OK.yml" $'.github/workflows/OK.yml\n' --guardrails "$tmp/except.conf"
  t "an exception still needs scope"  1 "outside scope: .github/workflows/ok.yml" $'.github/workflows/ok.yml\n' --guardrails "$tmp/except.conf" --spec "$tmp/spec.md"
  t "an exception in scope passes"    0 ""                                  $'.github/workflows/ok.yml\n' --guardrails "$tmp/except.conf" --spec "$tmp/wf.md"
  t "a bare ! fails"                  2 "needs a pattern after"             $'x\n' --guardrails "$tmp/bang.conf"
  t "factory workflows stay guarded"  1 "guardrail: .github/workflows/factory-build.yml" $'.github/workflows/factory-build.yml\n'
  t "website stays guarded"           1 "guardrail: website/astro.config.mjs" $'website/astro.config.mjs\n'

  if [ "$fail" = 0 ]; then echo "check-paths self-test passed"; else echo "check-paths self-test FAILED"; return 1; fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --spec)       SPEC="${2:?--spec needs a file}"; shift 2 ;;
    --guardrails) GUARDRAILS="${2:?--guardrails needs a file}"; shift 2 ;;
    --self-test)  self_test; exit $? ;;
    -h|--help)    sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

check
