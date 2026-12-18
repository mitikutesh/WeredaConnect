#!/usr/bin/env bash
# scripts/factory/classify-tier.sh
#
# Computes the risk tier (T0 to T3) of a change from its paths, and optionally
# from its patch. Tier definitions and rules: .ai/risk-tiers.md.
#
# WHY:
#   The AI factory decides autonomy by risk tier, and an agent must never be
#   able to lower a tier. The tier is computed here from the changed paths,
#   with the rules in .ai/factory/risk-tiers.conf. In CI the rules come from the
#   base branch (.github/workflows/factory-tier.yml), so a PR cannot edit the
#   rules that judge it.
#
# Rules (from the rules file, one per line: <tier> <pattern>):
#   - patterns are bash [[ == ]] patterns, case-sensitive; `*` crosses `/`
#   - the highest matching tier wins; a path no rule matches is T2
#   - no rules file: every path is T3 (fail closed)
#
# Input (stdin): one changed path per line. A renamed file is
#   "<new path><TAB><old path>"; both paths are classified. Deleted files are
#   listed like any other path.
#
# Content rule (--content <patch>, raise only):
#   The patch is unified diff text with "--- a/<path>" / "+++ b/<path>" headers
#   and @@ hunk headers (git diff output, or the per-file patches the CI job
#   writes with those headers). An added or removed line in a .cs/.dart/.ts/.tsx
#   file that matches ROLE_IAM_RE (role, IAM, secret or money terms) raises that
#   file to T3: removed lines count for the old path, added lines for the new
#   one. Tests, e2e and the generated l10n files (app_localizations*.dart) are
#   not scanned: they name roles without holding role logic. Hand-written code
#   in the l10n folder is scanned. A scanned file type listed on stdin with no
#   section in the patch counts as T3 (the patch was too large for the API, so
#   it fails closed).
#
# Dependabot (--actor 'dependabot[bot]'):
#   T0 when every path is a dependency manifest or lockfile, or a workflow file
#   whose changed lines are all `uses:` lines (that needs --content). Anything
#   else from Dependabot is classified by the rules like any other change.
#
# Output: the tier on stdout. --explain also prints one line per path to stderr.
#
# Exit codes:
#   0  tier printed (or --check-rules / --self-test passed)
#   1  --check-rules found a pattern that matches no file, or self-test failure
#   2  usage error, unreadable input, or a malformed rules line
#
# Usage:
#   git diff --name-only origin/main...HEAD | bash scripts/factory/classify-tier.sh --explain
#   bash scripts/factory/classify-tier.sh [--rules <file>] [--content <patch>] [--actor <login>] [--explain] < paths
#   bash scripts/factory/classify-tier.sh --check-rules [--rules <file>] [--files-from <file>]
#   bash scripts/factory/classify-tier.sh --self-test
#
# Portable to bash 3.2 (macOS): no associative arrays, no mapfile.

set -euo pipefail
set -f   # paths and patterns are data: never expand them against the disk

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RULES="$REPO_ROOT/.ai/factory/risk-tiers.conf"
CONTENT=""
ACTOR=""
EXPLAIN=0
MODE="classify"
FILES_FROM=""

# Added/removed code lines that touch role logic, IAM, secrets or money. Raise only.
ROLE_IAM_RE='UserRole|RoleTab|ForRole|[Rr]ole[[:space:]]*[!=]=|custom:role|is(Farmer|Trucker|Buyer|Admin)([^A-Za-z0-9_]|$)|"(farmer|trucker|buyer|admin)"|'"'"'(farmer|trucker|buyer|admin)'"'"'|PolicyStatement|addToPolicy|addToRolePolicy|[.]grant[A-Z(]|Secret|[Pp]rincipal|[Ee]scrow|Telebirr|[Pp]ayout|[Rr]efund'
USES_LINE_RE='^[+-][[:space:]]*(-[[:space:]]+)?uses:[[:space:]]'

usage() { sed -n '2,52p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --rules)       RULES="${2:?--rules needs a file}"; shift 2 ;;
    --content)     CONTENT="${2:?--content needs a file}"; shift 2 ;;
    --actor)       ACTOR="${2:-}"; shift 2 ;;
    --explain)     EXPLAIN=1; shift ;;
    --check-rules) MODE="check-rules"; shift ;;
    --files-from)  FILES_FROM="${2:?--files-from needs a file}"; shift 2 ;;
    --self-test)   MODE="self-test"; shift ;;
    -h|--help)     usage; exit 0 ;;
    *) echo "classify-tier: unknown argument: $1" >&2; exit 2 ;;
  esac
done

# --- rules ---------------------------------------------------------------------
RULE_NUMS=(); RULE_PATTERNS=(); RULE_COUNT=0; RULES_OK=0

load_rules() {
  local file="$1" line t p n=0 num
  RULE_NUMS=(); RULE_PATTERNS=(); RULE_COUNT=0; RULES_OK=0
  [ -f "$file" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line="${line%$'\r'}"
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in ''|'#'*) continue ;; esac
    t="${line%%[[:space:]]*}"
    p="${line#"$t"}"
    p="${p#"${p%%[![:space:]]*}"}"
    p="${p%"${p##*[![:space:]]}"}"
    case "$t" in T0) num=0 ;; T1) num=1 ;; T2) num=2 ;; T3) num=3 ;;
      *) echo "classify-tier: $file:$n: bad tier '$t'" >&2; exit 2 ;;
    esac
    if [ -z "$p" ] || [[ "$p" == *[[:space:]]* ]]; then
      echo "classify-tier: $file:$n: expected '<tier> <pattern>' with one pattern" >&2; exit 2
    fi
    RULE_NUMS[RULE_COUNT]="$num"
    RULE_PATTERNS[RULE_COUNT]="$p"
    RULE_COUNT=$((RULE_COUNT + 1))
  done < "$file"
  RULES_OK=1
}

# path_tier <path>  -> sets PT_NUM and PT_WHY
path_tier() {
  local path="$1" i best=-1 why=""
  if [ "$RULES_OK" != "1" ]; then PT_NUM=3; PT_WHY="no rules file"; return; fi
  i=0
  while [ "$i" -lt "$RULE_COUNT" ]; do
    # shellcheck disable=SC2053  # the right side is a pattern on purpose
    if [[ "$path" == ${RULE_PATTERNS[$i]} ]] && [ "${RULE_NUMS[$i]}" -gt "$best" ]; then
      best="${RULE_NUMS[$i]}"; why="rule: ${RULE_PATTERNS[$i]}"
    fi
    i=$((i + 1))
  done
  if [ "$best" -lt 0 ]; then PT_NUM=2; PT_WHY="no rule (default T2)"; else PT_NUM="$best"; PT_WHY="$why"; fi
}

is_scanned_code() {
  case "$1" in
    mobile/test/*|server/tests/*|e2e/*|*.test.ts|*.test.tsx) return 1 ;;
    mobile/lib/shared/l10n/app_localizations*.dart) return 1 ;;
    *.cs|*.dart|*.ts|*.tsx) return 0 ;;
  esac
  return 1
}

is_manifest() {
  case "$1" in
    pubspec.yaml|*/pubspec.yaml|pubspec.lock|*/pubspec.lock) return 0 ;;
    package.json|*/package.json|package-lock.json|*/package-lock.json) return 0 ;;
    *.csproj|Directory.Packages.props|*/Directory.Packages.props) return 0 ;;
    packages.lock.json|*/packages.lock.json|*/dotnet-tools.json) return 0 ;;
  esac
  return 1
}

is_workflow_file() {
  case "$1" in .github/workflows/*.yml|.github/workflows/*.yaml|*/action.yml|*/action.yaml) return 0 ;; esac
  return 1
}

# Newline-delimited sets built from the patch.
SEEN_FILES=$'\n'; RISKY_FILES=$'\n'; NONUSES_FILES=$'\n'

in_set() { case "$2" in *$'\n'"$1"$'\n'*) return 0 ;; esac; return 1; }

# mark <path> <changed line>: records what one added or removed line says
# about the file it belongs to.
mark() {
  [ -n "$1" ] || return 0
  if is_scanned_code "$1" && [[ "$2" =~ $ROLE_IAM_RE ]] && ! in_set "$1" "$RISKY_FILES"; then
    RISKY_FILES="$RISKY_FILES$1"$'\n'
  fi
  if is_workflow_file "$1" && ! [[ "$2" =~ $USES_LINE_RE ]] && ! in_set "$1" "$NONUSES_FILES"; then
    NONUSES_FILES="$NONUSES_FILES$1"$'\n'
  fi
  return 0
}

# Hunk-aware: inside a hunk every line is content, counted down from the @@
# header, so a changed line that looks like a "--- a/" or "+++ b/" header
# cannot switch files. Removed lines belong to the old path, added lines to
# the new path, so a rename cannot hide a removed role check.
parse_content() {
  local file="$1" line pend="" old_p="" new_p="" o=0 n=0
  local hunk_re='^@@ -[0-9]+(,([0-9]+))? \+[0-9]+(,([0-9]+))? @@'
  [ -r "$file" ] || { echo "classify-tier: cannot read patch: $file" >&2; exit 2; }
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    if [ "$o" -gt 0 ] || [ "$n" -gt 0 ]; then
      case "$line" in
        "+"*)  n=$((n - 1)); mark "$new_p" "$line" ;;
        "-"*)  o=$((o - 1)); mark "$old_p" "$line" ;;
        "\\"*) ;;                                  # "\ No newline at end of file"
        *)     o=$((o - 1)); n=$((n - 1)) ;;        # context line
      esac
      continue
    fi
    case "$line" in
      "--- a/"*)      pend="${line#--- a/}" ;;
      "--- /dev/null") pend="/dev/null" ;;
      "+++ b/"*|"+++ /dev/null")
        if [ -n "$pend" ]; then
          if [ "$line" = "+++ /dev/null" ]; then new_p="$pend"; else new_p="${line#+++ b/}"; fi
          if [ "$pend" = "/dev/null" ]; then old_p="$new_p"; else old_p="$pend"; fi
          SEEN_FILES="$SEEN_FILES$old_p"$'\n'"$new_p"$'\n'
          pend=""
        fi ;;
      "@@ "*)
        if [[ "$line" =~ $hunk_re ]]; then
          o="${BASH_REMATCH[2]:-1}"; n="${BASH_REMATCH[4]:-1}"
        elif [ -n "$new_p" ]; then
          # An unreadable hunk header: fail closed for this file.
          RISKY_FILES="$RISKY_FILES$new_p"$'\n'
          NONUSES_FILES="$NONUSES_FILES$new_p"$'\n'
        fi ;;
      *) pend="" ;;
    esac
  done < "$file"
}

explain() { [ "$EXPLAIN" = "1" ] && printf 'T%s  %s  (%s)\n' "$1" "$2" "$3" >&2; return 0; }

classify() {
  local line cur old p max=-1 dependabot_t0=1 any=0
  local paths=()
  load_rules "$RULES"
  [ "$RULES_OK" = "1" ] || echo "classify-tier: no rules file at $RULES: every path is T3" >&2
  [ -z "$CONTENT" ] || parse_content "$CONTENT"

  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    [ -n "$line" ] || continue
    cur="${line%%$'\t'*}"
    old=""
    [[ "$line" == *$'\t'* ]] && old="${line#*$'\t'}"
    paths[${#paths[@]}]="$cur"
    any=1
    for p in "$cur" "$old"; do
      [ -n "$p" ] || continue
      path_tier "$p"
      [ "$p" = "$old" ] && PT_WHY="$PT_WHY; old path of $cur"
      if [ -n "$CONTENT" ] && is_scanned_code "$p"; then
        if [ "$p" = "$cur" ] && ! in_set "$p" "$SEEN_FILES"; then
          PT_NUM=3; PT_WHY="no patch to inspect (fails closed)"
        elif in_set "$p" "$RISKY_FILES"; then
          PT_NUM=3; PT_WHY="content touches role or IAM terms"
        fi
      fi
      # Code moved to a path the content rule does not scan (tests, e2e, l10n)
      # would carry its unchanged lines past the rule: fail closed.
      if [ "$p" = "$old" ] && is_scanned_code "$old" && ! is_scanned_code "$cur"; then
        PT_NUM=3; PT_WHY="code moved out of scanned paths to $cur (fails closed)"
      fi
      explain "$PT_NUM" "$p" "$PT_WHY"
      [ "$PT_NUM" -gt "$max" ] && max="$PT_NUM"
      # Dependabot T0 eligibility
      if is_manifest "$p"; then :
      elif is_workflow_file "$p" && [ -n "$CONTENT" ] && in_set "$p" "$SEEN_FILES" \
           && ! in_set "$p" "$NONUSES_FILES"; then :
      else dependabot_t0=0
      fi
    done
  done

  if [ "$any" = "0" ]; then echo "T0"; return 0; fi
  if [ "$ACTOR" = "dependabot[bot]" ] && [ "$dependabot_t0" = "1" ]; then
    explain 0 "(all paths)" "Dependabot dependency update only"
    echo "T0"; return 0
  fi
  echo "T$max"
}

check_rules() {
  local files i f hit bad=0
  load_rules "$RULES"
  [ "$RULES_OK" = "1" ] || { echo "classify-tier: no rules file at $RULES" >&2; exit 2; }
  if [ -n "$FILES_FROM" ]; then files="$(cat "$FILES_FROM")"
  else files="$(git -C "$REPO_ROOT" ls-files)"; fi
  i=0
  while [ "$i" -lt "$RULE_COUNT" ]; do
    hit=0
    while IFS= read -r f; do
      # shellcheck disable=SC2053
      if [[ "$f" == ${RULE_PATTERNS[$i]} ]]; then hit=1; break; fi
    done <<< "$files"
    if [ "$hit" = "0" ]; then
      echo "unmatched rule: T${RULE_NUMS[$i]} ${RULE_PATTERNS[$i]}" >&2; bad=1
    fi
    i=$((i + 1))
  done
  [ "$bad" = "0" ] && echo "All $RULE_COUNT rules match at least one file."
  return "$bad"
}

# --- self-test -----------------------------------------------------------------
self_test() {
  local tmp fail=0 got
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  printf '%s\n' \
    '# test rules' \
    'T0 docs/*' \
    'T0 *.md' \
    'T1 mobile/test/*' \
    'T1 mobile/lib/shared/widgets/*' \
    'T1 mobile/lib/shared/l10n/app_en.arb' \
    'T3 CLAUDE.md' \
    'T3 server/src/*Escrow*' \
    'T3 .github/*' \
    'T3 mobile/test/*escrow*' > "$tmp/rules"
  printf 'T1 mobile/test/*\r\nT3 server/src/*Escrow*\r\n' > "$tmp/rules-crlf"
  printf 'T5 foo/*\n' > "$tmp/rules-bad"

  # expect <name> <want> <stdin> [args...]
  expect() {
    local name="$1" want="$2" input="$3"; shift 3
    got="$(printf '%b' "$input" | bash "$0" "$@" 2>/dev/null)" || got="exit:$?"
    if [ "$got" = "$want" ]; then echo "  ok    $name"
    else echo "  FAIL  $name: want $want, got $got"; fail=1; fi
  }

  local R=(--rules "$tmp/rules")
  expect "unmatched path is T2"                 T2 'server/src/Helpers/PageFill.cs\n' "${R[@]}"
  expect "star crosses slash"                   T3 'server/src/Services/EscrowService.cs\n' "${R[@]}"
  expect "highest tier wins (T0 *.md vs T3)"    T3 'CLAUDE.md\n' "${R[@]}"
  expect "lowering rule applies alone"          T0 'docs/guide.md\n' "${R[@]}"
  expect "test path is T1"                      T1 'mobile/test/features/help/help_test.dart\n' "${R[@]}"
  expect "test of T3 code is T3"                T3 'mobile/test/features/escrow_payment/x_test.dart\n' "${R[@]}"
  expect "PR tier is the max of its paths"      T3 'docs/a.md\nserver/src/EscrowX.cs\n' "${R[@]}"
  expect "rename out of escrow path stays T3"   T3 'server/src/Helpers/Moved.cs\tserver/src/Services/EscrowService.cs\n' "${R[@]}"
  expect "deleted escrow file counts"           T3 'server/src/Services/EscrowService.cs\n' "${R[@]}"
  expect "no rules file is T3"                  T3 'docs/a.md\n' --rules "$tmp/none"
  expect "empty change is T0"                   T0 '' "${R[@]}"
  expect "CRLF rules parse"                     T1 'mobile/test/a_test.dart\n' --rules "$tmp/rules-crlf"
  expect "bad tier is a usage error"            exit:2 'a\n' --rules "$tmp/rules-bad"
  expect "path with glob chars is data"         T2 'server/src/*.cs\n' "${R[@]}"

  # content rule
  printf -- '--- a/mobile/lib/shared/widgets/card.dart\n+++ b/mobile/lib/shared/widgets/card.dart\n@@ -1 +1 @@\n-  final x = 1;\n+  if (user.role == UserRole.buyer) return;\n' > "$tmp/role.patch"
  printf -- '--- a/mobile/lib/shared/widgets/card.dart\n+++ b/mobile/lib/shared/widgets/card.dart\n@@ -1 +1 @@\n-  final x = 1;\n+  final x = 2;\n' > "$tmp/plain.patch"
  printf -- '--- a/mobile/test/a_test.dart\n+++ b/mobile/test/a_test.dart\n@@ -1 +1 @@\n+  final u = User(role: UserRole.farmer);\n' > "$tmp/test.patch"
  printf -- '--- a/mobile/lib/shared/l10n/app_en.arb\n+++ b/mobile/lib/shared/l10n/app_en.arb\n@@ -1 +1 @@\n+  "secretHint": "Secret code for the buyer"\n' > "$tmp/arb.patch"
  printf -- '--- a/server/src/A.cs\n+++ /dev/null\n@@ -1 +0,0 @@\n-if (string.Equals(role, "buyer")) {}\n' > "$tmp/del.patch"
  expect "content: role logic raises T1 to T3"  T3 'mobile/lib/shared/widgets/card.dart\n' "${R[@]}" --content "$tmp/role.patch"
  expect "content: plain change stays T1"       T1 'mobile/lib/shared/widgets/card.dart\n' "${R[@]}" --content "$tmp/plain.patch"
  expect "content: tests are not scanned"       T1 'mobile/test/a_test.dart\n' "${R[@]}" --content "$tmp/test.patch"
  expect "content: l10n is not scanned"         T1 'mobile/lib/shared/l10n/app_en.arb\n' "${R[@]}" --content "$tmp/arb.patch"
  printf -- '--- a/mobile/lib/shared/l10n/app_localizations_am.dart\n+++ b/mobile/lib/shared/l10n/app_localizations_am.dart\n@@ -1 +1 @@\n+  String get buyerRole => "buyer";\n' > "$tmp/gen.patch"
  sed 's#app_localizations_am#role_gate#g' "$tmp/gen.patch" > "$tmp/gate.patch"
  expect "content: generated l10n not scanned"  T2 'mobile/lib/shared/l10n/app_localizations_am.dart\n' "${R[@]}" --content "$tmp/gen.patch"
  expect "content: hand-written l10n scanned"   T3 'mobile/lib/shared/l10n/role_gate.dart\n' "${R[@]}" --content "$tmp/gate.patch"
  expect "content: deleted role check raises"   T3 'server/src/A.cs\n' "${R[@]}" --content "$tmp/del.patch"
  expect "content: missing patch fails closed"  T3 'mobile/lib/shared/widgets/other.dart\n' "${R[@]}" --content "$tmp/plain.patch"
  # A removed line "-- x" shows as "--- x": inside a hunk it must stay content.
  printf -- '--- a/mobile/lib/shared/widgets/card.dart\n+++ b/mobile/lib/shared/widgets/card.dart\n@@ -1,1 +1,2 @@\n--- x\n+++ b/mobile/test/x_test.dart\n+  if (user.role == UserRole.buyer) return;\n' > "$tmp/spoof.patch"
  expect "content: fake header inside a hunk"   T3 'mobile/lib/shared/widgets/card.dart\n' "${R[@]}" --content "$tmp/spoof.patch"
  printf -- '--- a/mobile/lib/shared/widgets/gate.dart\n+++ b/mobile/lib/shared/widgets/gate2.dart\n@@ -1,2 +1,1 @@\n-  if (user.role != UserRole.buyer) return;\n   final x = 1;\n' > "$tmp/rename.patch"
  expect "content: rename hides no removed check" T3 'mobile/lib/shared/widgets/gate2.dart\tmobile/lib/shared/widgets/gate.dart\n' "${R[@]}" --content "$tmp/rename.patch"
  printf -- '--- a/server/src/Helpers/PageFill.cs\n+++ b/server/tests/Fixtures/PageFill.cs\n@@ -1 +1 @@\n-  x();\n+  y();\n' > "$tmp/moveout.patch"
  expect "content: code moved into tests is T3" T3 'server/tests/Fixtures/PageFill.cs\tserver/src/Helpers/PageFill.cs\n' "${R[@]}" --content "$tmp/moveout.patch"
  cat "$tmp/plain.patch" > "$tmp/two.patch"
  printf -- '--- a/server/src/Helpers/PageFill.cs\n+++ b/server/src/Helpers/PageFill.cs\n@@ -3 +3 @@\n-  x();\n+  await escrow.FreezeAsync(id);\n' >> "$tmp/two.patch"
  expect "content: lines stay with their file"  T1 'mobile/lib/shared/widgets/card.dart\n' "${R[@]}" --content "$tmp/two.patch"
  expect "content: money term raises T2 to T3"  T3 'server/src/Helpers/PageFill.cs\n' "${R[@]}" --content "$tmp/two.patch"
  printf -- '--- a/mobile/lib/shared/widgets/card.dart\n+++ b/mobile/lib/shared/widgets/card.dart\n@@ garbage @@\n+  final x = 2;\n' > "$tmp/badhunk.patch"
  expect "content: bad hunk header fails closed" T3 'mobile/lib/shared/widgets/card.dart\n' "${R[@]}" --content "$tmp/badhunk.patch"

  # Dependabot
  printf -- '--- a/.github/workflows/x.yml\n+++ b/.github/workflows/x.yml\n@@ -1 +1 @@\n-      - uses: actions/checkout@v6\n+      - uses: actions/checkout@v7\n' > "$tmp/uses.patch"
  printf -- '--- a/.github/workflows/x.yml\n+++ b/.github/workflows/x.yml\n@@ -1 +1 @@\n-      - uses: actions/checkout@v6\n+      - run: echo hi\n' > "$tmp/run.patch"
  expect "dependabot lockfile is T0"            T0 'mobile/pubspec.lock\nmobile/pubspec.yaml\n' "${R[@]}" --actor 'dependabot[bot]'
  expect "same lockfile from a human is T2"     T2 'mobile/pubspec.lock\n' "${R[@]}" --actor someone
  expect "dependabot uses-only bump is T0"      T0 '.github/workflows/x.yml\n' "${R[@]}" --actor 'dependabot[bot]' --content "$tmp/uses.patch"
  expect "dependabot non-uses edit keeps T3"    T3 '.github/workflows/x.yml\n' "${R[@]}" --actor 'dependabot[bot]' --content "$tmp/run.patch"
  expect "dependabot workflow without patch"    T3 '.github/workflows/x.yml\n' "${R[@]}" --actor 'dependabot[bot]'
  expect "human uses-only bump stays T3"        T3 '.github/workflows/x.yml\n' "${R[@]}" --actor someone --content "$tmp/uses.patch"
  expect "dependabot source file is not T0"     T3 'server/src/EscrowX.cs\nserver/x.csproj\n' "${R[@]}" --actor 'dependabot[bot]'

  # --check-rules
  printf 'docs/a.md\nCLAUDE.md\n' > "$tmp/files"
  if bash "$0" --check-rules --rules "$tmp/rules" --files-from "$tmp/files" >/dev/null 2>&1; then
    echo "  FAIL  check-rules should flag unmatched patterns"; fail=1
  else echo "  ok    check-rules flags unmatched patterns"; fi
  printf 'T0 docs/*\nT3 CLAUDE.md\n' > "$tmp/rules-small"
  if bash "$0" --check-rules --rules "$tmp/rules-small" --files-from "$tmp/files" >/dev/null 2>&1; then
    echo "  ok    check-rules passes when every pattern matches"
  else echo "  FAIL  check-rules should pass"; fail=1; fi

  # The real rules file must parse.
  if printf 'README.md\n' | bash "$0" >/dev/null 2>&1; then echo "  ok    repo rules file parses"
  else echo "  FAIL  repo rules file does not parse"; fail=1; fi

  if [ "$fail" = "0" ]; then echo "self-test passed"; return 0; fi
  echo "self-test FAILED"; return 1
}

case "$MODE" in
  classify)    classify ;;
  check-rules) check_rules ;;
  self-test)   self_test ;;
esac
