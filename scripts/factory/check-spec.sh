#!/usr/bin/env bash
# scripts/factory/check-spec.sh
#
# Lints factory feature specs (specs/features/*.md built from
# specs/templates/feature-spec.md) and reports approval flips.
#
# WHY:
#   An approved spec is the only input the AI factory accepts, and the owner
#   owns it. The lint keeps every spec complete (all 3 roles, mobile with web,
#   the 3 languages, Given/When/Then scenarios) and makes sure the declared
#   risk_tier is never below the tier computed from scope.paths, so a spec
#   cannot smuggle T3 work in as T1.
#
# What counts as a factory spec: a Markdown file whose YAML front matter has a
#   risk_tier key. Anything else (older specs, BACKLOG.md, ROADMAP.md) is
#   skipped.
#
# Checks:
#   - id, title, source present; id unique among specs/features/*.md
#   - status is draft or approved; risk_tier is T0..T3
#   - roles: farmer, trucker and buyer, each affected or unaffected
#   - platforms within mobile/web/admin; mobile needs web or web_na_reason
#   - languages is [] or exactly en, am and om; any .arb in scope needs all 3
#     .arb files in scope and all 3 languages (and the other way round)
#   - scope.paths is a non-empty list; risk_tier >= the tier of its paths
#     (each glob is expanded against the tracked files; a glob that matches
#     none gets a literal stand-in; see scripts/factory/classify-tier.sh)
#   - non_goals is a list
#   - approved needs approved_by (the owner, with --owner) and approved_at
#     (YYYY-MM-DD); draft needs both empty
#   - body has the template sections and at least one "### AC-n" scenario,
#     each with Given, When and Then lines
#   - --branch factory/*: any changed file fails, factory spec or not (agents
#     never edit specs; pr-tier.sh also fails deletes and renames)
#
# Owner approval: a spec that is approved here and differs from its
#   --base-dir copy (a new approval, or any edit to an approved spec, such as a
#   wider scope) is printed on stdout as "owner-approval-needed: <path>". The CI
#   job then requires the PR to change spec files only and to carry
#   `spec-approved`, added by the owner after the push of its current head
#   commit (scripts/factory/pr-tier.sh).
#
# Exit codes:
#   0  all given specs pass (or were skipped)
#   1  at least one spec failed, or self-test failure
#   2  usage error or missing tool (needs yq v4)
#
# Usage:
#   bash scripts/factory/check-spec.sh specs/features/FUP-131-x.md
#   bash scripts/factory/check-spec.sh [--rules <file>] [--owner <login>] [--branch <name>]
#        [--head-root <dir>] [--base-dir <dir>] [--files-from <file>]
#        [--gone-from <file>] <spec.md>...
#   bash scripts/factory/check-spec.sh --self-test
#
#   --head-root: the given files live under this dir (CI writes the PR's
#                version there); paths are reported and compared relative to it
#   --base-dir:  repo root holding the base version (default: this repo)
#   --files-from: tracked file list for scope expansion (default: git ls-files)
#   --gone-from: base paths the change deletes or renames away, one per line;
#                the unique-id check ignores them (renaming a spec keeps its id)

set -euo pipefail
set -f

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
RULES="$REPO_ROOT/.ai/factory/risk-tiers.conf"
OWNER=""
BRANCH=""
HEAD_ROOT=""
BASE_DIR="$REPO_ROOT"
FILES_FROM=""
GONE_FROM=""
SELF_TEST=0
SPECS=()

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --rules)      RULES="${2:?--rules needs a file}"; shift 2 ;;
    --owner)      OWNER="${2:-}"; shift 2 ;;
    --branch)     BRANCH="${2:-}"; shift 2 ;;
    --head-root)  HEAD_ROOT="${2:?--head-root needs a dir}"; shift 2 ;;
    --base-dir)   BASE_DIR="${2:?--base-dir needs a dir}"; shift 2 ;;
    --files-from) FILES_FROM="${2:?--files-from needs a file}"; shift 2 ;;
    --gone-from)  GONE_FROM="${2:?--gone-from needs a file}"; shift 2 ;;
    --self-test)  SELF_TEST=1; shift ;;
    -h|--help)    usage; exit 0 ;;
    --) shift; while [ $# -gt 0 ]; do SPECS[${#SPECS[@]}]="$1"; shift; done ;;
    -*) echo "check-spec: unknown argument: $1" >&2; exit 2 ;;
    *)  SPECS[${#SPECS[@]}]="$1"; shift ;;
  esac
done

command -v yq >/dev/null 2>&1 || { echo "check-spec: needs yq v4 (mikefarah)" >&2; exit 2; }

ARBS="mobile/lib/shared/l10n/app_en.arb mobile/lib/shared/l10n/app_am.arb mobile/lib/shared/l10n/app_om.arb"

ERRORS=0
err() { echo "check-spec: $REL: $*" >&2; ERRORS=$((ERRORS + 1)); FILE_OK=0; }

fm() { yq -r "$1" <<< "$FM" 2>/dev/null || echo "__yq_error__"; }

tracked_files() {
  if [ -n "$FILES_FROM" ]; then cat "$FILES_FROM"
  else git -C "$BASE_DIR" ls-files 2>/dev/null || true; fi
}

# expand_scope: prints the tracked files each scope glob matches. A glob that
# matches no tracked file (files not made yet) gets a literal stand-in instead,
# its wildcards replaced by "x". The PR's own tier check (factory-tier.yml)
# judges the real paths later, so this is the early check, not the gate.
expand_scope() {
  local files="$1" pat f hit
  while IFS= read -r pat; do
    [ -n "$pat" ] || continue
    hit=0
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      # shellcheck disable=SC2053  # the right side is a pattern on purpose
      if [[ "$f" == $pat ]]; then printf '%s\n' "$f"; hit=1; fi
    done <<< "$files"
    if [ "$hit" = "0" ]; then
      f="${pat//\*/x}"; f="${f//\?/x}"
      printf '%s\n' "$f"
    fi
  done <<< "$SCOPE"
}

tier_num() { case "$1" in T0) echo 0 ;; T1) echo 1 ;; T2) echo 2 ;; T3) echo 3 ;; *) echo -1 ;; esac; }

check_body() {
  local body="$1" h missing
  for h in "## Problem" "## Scope" "## Non-goals" "## Offline behavior" "## Localization" "## Acceptance scenarios"; do
    grep -qxF "$h" <<< "$body" || err "missing section '$h'"
  done
  missing="$(awk '
    function flush() {
      if (name != "" && !(g && w && t)) print name
    }
    /^### AC-[0-9]+/ { flush(); name=$0; g=w=t=0; n++; next }
    /^##/ { flush(); name=""; next }
    name != "" {
      line=$0; gsub(/\*/, "", line); sub(/^[-[:space:]]+/, "", line)
      if (line ~ /^Given[[:space:]]/) g=1
      if (line ~ /^When[[:space:]]/)  w=1
      if (line ~ /^Then[[:space:]]/)  t=1
    }
    END { flush(); if (n == 0) print "NO_SCENARIOS" }' <<< "$body")"
  if [ "$missing" = "NO_SCENARIOS" ]; then
    err "no acceptance scenario: add '### AC-1: ...' with Given, When and Then lines"
  elif [ -n "$missing" ]; then
    while IFS= read -r h; do err "scenario lacks a Given, When or Then line: $h"; done <<< "$missing"
  fi
}

check_one() {
  local file="$1" first status tier role v plats langs list files scope_files computed
  local base_file id other arb_hits a
  REL="$file"
  if [ -n "$HEAD_ROOT" ]; then REL="${file#"$HEAD_ROOT"/}"; fi
  FILE_OK=1
  # Before any skip: a factory branch may not touch a spec file at all, even
  # one with no front matter or no risk_tier.
  case "$BRANCH" in factory/*) err "factory branches may not change specs (branch $BRANCH)"; return ;; esac
  [ -r "$file" ] || { err "cannot read file"; return; }
  # A symlink would make the linted text differ from what readers follow.
  [ ! -L "$file" ] || { err "is a symlink: specs must be regular files"; return; }
  first="$(head -n1 "$file" | tr -d '\r')"
  if [ "$first" != "---" ]; then echo "skip: $REL (no front matter)"; return; fi
  FM="$(yq --front-matter=extract '.' "$file" 2>/dev/null)" || { err "front matter is not valid YAML"; return; }
  if [ "$(fm 'has("risk_tier")')" != "true" ]; then echo "skip: $REL (not a factory spec: no risk_tier)"; return; fi

  id="$(fm '.id // ""')"
  [[ "$id" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || err "id must be set (letters, digits, . _ -), got '$id'"
  [ -n "$(fm '.title // ""')" ] || err "title is empty"
  [ -n "$(fm '.source // ""')" ] || err "source is empty (issue, TASK.md id or BACKLOG id)"

  status="$(fm '.status // ""')"
  case "$status" in draft|approved) ;; *) err "status must be draft or approved, got '$status'" ;; esac
  tier="$(fm '.risk_tier // ""')"
  case "$tier" in T0|T1|T2|T3) ;; *) err "risk_tier must be T0..T3, got '$tier'" ;; esac

  [ "$(fm '.roles | tag')" = "!!map" ] || err "roles must map farmer, trucker and buyer to affected or unaffected"
  for role in farmer trucker buyer; do
    v="$(fm ".roles.$role // \"\"")"
    case "$v" in affected|unaffected) ;; *) err "roles.$role must be affected or unaffected, got '$v'" ;; esac
  done
  list="$(fm '.roles | keys | .[]')"
  while IFS= read -r v; do
    case "$v" in farmer|trucker|buyer|"") ;; *) err "unknown role '$v' (Farmer, Trucker, Buyer only)" ;; esac
  done <<< "$list"

  if [ "$(fm '.platforms | tag')" != "!!seq" ]; then err "platforms must be a list of mobile, web, admin"; plats=""
  else plats="$(fm '.platforms[]')"; fi
  while IFS= read -r v; do
    case "$v" in mobile|web|admin|"") ;; *) err "unknown platform '$v' (mobile, web, admin)" ;; esac
  done <<< "$plats"
  if grep -qx mobile <<< "$plats" && ! grep -qx web <<< "$plats" && [ -z "$(fm '.web_na_reason // ""')" ]; then
    err "platforms has mobile without web: add web, or say why in web_na_reason (CLAUDE.md platform pairs)"
  fi

  if [ "$(fm '.languages | tag')" != "!!seq" ]; then err "languages must be [] or [en, am, om]"; langs=""
  else langs="$(fm '.languages[]' | sort | tr '\n' ' ')"; fi
  case "$langs" in ""|"am en om ") ;; *) err "languages must be [] or all three [en, am, om], got '$langs'" ;; esac

  [ "$(fm '.non_goals | tag')" = "!!seq" ] || err "non_goals must be a list"

  if [ "$(fm '.scope.paths | tag')" != "!!seq" ] || [ "$(fm '.scope.paths | length')" = "0" ]; then
    err "scope.paths must be a non-empty list of globs"; SCOPE=""
  else
    SCOPE="$(fm '.scope.paths[]')"
    while IFS= read -r v; do
      [[ "$v" == *[[:space:]]* ]] && err "scope path has whitespace: '$v'"
    done <<< "$SCOPE"
  fi

  # Approval fields
  if [ "$status" = "approved" ]; then
    v="$(fm '.approved_by // ""')"
    [ -n "$v" ] || err "approved needs approved_by (the owner's GitHub login)"
    if [ -n "$OWNER" ] && [ -n "$v" ] && [ "$v" != "$OWNER" ]; then
      err "approved_by is '$v', but only the owner ($OWNER) approves specs"
    fi
    [[ "$(fm '.approved_at // ""')" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || err "approved needs approved_at as YYYY-MM-DD"
  elif [ "$status" = "draft" ]; then
    [ -z "$(fm '.approved_by // ""')$(fm '.approved_at // ""')" ] || err "a draft must leave approved_by and approved_at empty"
  fi

  # Scope: tier and l10n trio
  if [ -n "$SCOPE" ]; then
    files="$(tracked_files)"
    scope_files="$(expand_scope "$files")"
    computed="$(printf '%s\n' "$scope_files" | bash "$SCRIPT_DIR/classify-tier.sh" --rules "$RULES" 2>/dev/null)" || computed="T3"
    if [ "$(tier_num "$tier")" -ge 0 ] && [ "$(tier_num "$tier")" -lt "$(tier_num "$computed")" ]; then
      err "risk_tier $tier is below $computed, the tier of scope.paths (.ai/risk-tiers.md). Raise risk_tier or narrow the scope."
    fi
    arb_hits=0
    for a in $ARBS; do grep -qxF "$a" <<< "$scope_files" && arb_hits=$((arb_hits + 1)); done
    if [ "$arb_hits" -gt 0 ] && [ "$arb_hits" -lt 3 ]; then
      err "scope has some .arb files but not all three (app_en, app_am, app_om)"
    fi
    if [ "$arb_hits" -gt 0 ] && [ "$langs" != "am en om " ]; then
      err "scope changes .arb files, so languages must be [en, am, om]"
    fi
    if [ "$arb_hits" = "0" ] && [ -n "$langs" ]; then
      err "languages lists UI languages but scope.paths has no .arb files"
    fi
  fi

  # Unique id among the base specs the change keeps (a renamed or deleted
  # spec frees its id)
  if [ -n "$id" ] && [ -d "$BASE_DIR/specs/features" ]; then
    set +f
    local others=("$BASE_DIR"/specs/features/*.md)
    set -f
    for other in "${others[@]}"; do
      [ -f "$other" ] && [ ! -L "$other" ] || continue
      [ "${other#"$BASE_DIR"/}" = "$REL" ] && continue
      if [ -n "$GONE_FROM" ] && grep -qxF -- "${other#"$BASE_DIR"/}" "$GONE_FROM" 2>/dev/null; then continue; fi
      if [ "$(head -n1 "$other" | tr -d '\r')" = "---" ] \
         && [ "$(yq --front-matter=extract '.id // ""' "$other" 2>/dev/null)" = "$id" ]; then
        err "id $id is already used by ${other#"$BASE_DIR"/}"
      fi
    done
  fi

  check_body "$(awk 'n >= 2 { print } /^---[[:space:]]*$/ { n++ }' "$file")"

  # An approved spec that is new or changed needs the owner's approval
  if [ "$status" = "approved" ]; then
    base_file="$BASE_DIR/$REL"
    cmp -s "$file" "$base_file" 2>/dev/null || echo "owner-approval-needed: $REL"
  fi

  [ "$FILE_OK" = "1" ] && echo "ok: $REL"
  return 0
}

# --- self-test -----------------------------------------------------------------
self_test() {
  local tmp fail=0 out rc
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  mkdir -p "$tmp/base/specs/features" "$tmp/head/specs/features"
  printf '%s\n' 'T1 mobile/test/*' 'T1 mobile/lib/shared/l10n/app_en.arb' \
    'T1 mobile/lib/shared/l10n/app_am.arb' 'T1 mobile/lib/shared/l10n/app_om.arb' \
    'T3 mobile/lib/features/escrow_payment/*' 'T3 mobile/test/*escrow*' > "$tmp/rules"
  printf '%s\n' mobile/test/features/help/help_test.dart \
    mobile/lib/features/escrow_payment/pay.dart mobile/lib/shared/l10n/app_en.arb \
    mobile/lib/shared/l10n/app_am.arb mobile/lib/shared/l10n/app_om.arb > "$tmp/files"

  # spec <file> <yq edits...>: template copy with front matter edits
  spec() {
    local f="$1"; shift
    cp "$REPO_ROOT/specs/templates/feature-spec.md" "$f"
    local e
    for e in "$@"; do yq --front-matter=process -i "$e" "$f"; done
  }
  run() {
    out="$(bash "$0" --rules "$tmp/rules" --files-from "$tmp/files" --base-dir "$tmp/base" \
            --head-root "$tmp/head" "$@" 2>&1)" && rc=0 || rc=$?
  }
  # expect_rc <name> <want-rc> <grep-for-or-empty> <args...>
  expect() {
    local name="$1" want="$2" needle="$3"; shift 3
    run "$@"
    if [ "$rc" = "$want" ] && { [ -z "$needle" ] || grep -qF -- "$needle" <<< "$out"; }; then
      echo "  ok    $name"
    else
      echo "  FAIL  $name (rc=$rc, want $want, looked for '$needle')"; printf '%s\n' "$out" | sed 's/^/        /'; fail=1
    fi
  }
  H="$tmp/head/specs/features"

  spec "$H/ok.md"
  expect "template is a valid draft"            0 "ok: specs/features/ok.md" "$H/ok.md"
  printf '# Old spec\n\nNo front matter.\n' > "$H/old.md"
  expect "file without front matter is skipped" 0 "skip: specs/features/old.md" "$H/old.md"
  printf -- '---\ntitle: old\n---\n# Old\n' > "$H/old2.md"
  expect "front matter without risk_tier skips" 0 "not a factory spec" "$H/old2.md"
  spec "$H/t1-escrow.md" '.scope.paths = ["mobile/lib/features/escrow_payment/*"]'
  expect "T1 spec with T3 scope fails"          1 "below T3" "$H/t1-escrow.md"
  spec "$H/glob.md" '.scope.paths = ["mobile/lib/features/escrow_payment/**"]'
  expect "glob against glob still computes T3"  1 "below T3" "$H/glob.md"
  spec "$H/new.md" '.scope.paths = ["mobile/lib/features/escrow_payment/new_dir/*"]'
  expect "scope of not-yet-made files computes" 1 "below T3" "$H/new.md"
  spec "$H/t3.md" '.risk_tier = "T3"' '.scope.paths = ["mobile/lib/features/escrow_payment/*"]'
  expect "T3 spec with T3 scope passes"         0 "ok:" "$H/t3.md"
  spec "$H/roles.md" 'del(.roles.buyer)'
  expect "missing role fails"                   1 "roles.buyer" "$H/roles.md"
  spec "$H/mob.md" '.platforms = ["mobile"]'
  expect "mobile without web fails"             1 "mobile without web" "$H/mob.md"
  spec "$H/mob2.md" '.platforms = ["mobile"]' '.web_na_reason = "Android-only notification channel"'
  expect "mobile with web_na_reason passes"     0 "ok:" "$H/mob2.md"
  spec "$H/arb1.md" '.scope.paths = ["mobile/lib/shared/l10n/app_en.arb"]' '.languages = ["en","am","om"]'
  expect "one .arb without the other two fails" 1 "not all three" "$H/arb1.md"
  spec "$H/arb3.md" '.scope.paths = ["mobile/lib/shared/l10n/app_*.arb"]'
  expect ".arb scope needs all 3 languages"     1 "languages must be [en, am, om]" "$H/arb3.md"
  spec "$H/arb-ok.md" '.scope.paths = ["mobile/lib/shared/l10n/app_*.arb"]' '.languages = ["en","am","om"]'
  expect "all 3 .arb and languages pass"        0 "ok:" "$H/arb-ok.md"
  spec "$H/lang.md" '.languages = ["en"]'
  expect "partial languages fail"               1 "all three" "$H/lang.md"
  spec "$H/appr.md" '.status = "approved"'
  expect "approved without approved_by fails"   1 "approved needs approved_by" "$H/appr.md"
  spec "$H/appr2.md" '.status = "approved"' '.approved_by = "someone"' '.approved_at = "2026-12-18"'
  expect "approved by a non-owner fails"        1 "only the owner" --owner mitikutesh "$H/appr2.md"
  spec "$H/appr3.md" '.id = "FUP-001"' '.status = "approved"' '.approved_by = "mitikutesh"' '.approved_at = "2026-12-18"'
  expect "new approval needs the owner"         0 "owner-approval-needed: specs/features/appr3.md" --owner mitikutesh "$H/appr3.md"
  cp "$H/appr3.md" "$tmp/base/specs/features/appr3.md"
  run --owner mitikutesh "$H/appr3.md"
  if [ "$rc" = 0 ] && ! grep -q "owner-approval-needed" <<< "$out"; then echo "  ok    unchanged approved spec needs nothing"
  else echo "  FAIL  unchanged approved spec needs nothing"; printf '%s\n' "$out" | sed 's/^/        /'; fail=1; fi
  yq --front-matter=process -i '.scope.paths = ["mobile/test/*"]' "$H/appr3.md"
  expect "edit to an approved spec needs owner" 0 "owner-approval-needed: specs/features/appr3.md" --owner mitikutesh "$H/appr3.md"
  spec "$H/dup.md" '.id = "FUP-001"'
  expect "duplicate id fails"                   1 "already used" "$H/dup.md"
  spec "$H/draft.md" '.approved_by = "mitikutesh"'
  expect "draft with approved_by fails"         1 "draft must leave" "$H/draft.md"
  spec "$H/fac.md"
  expect "factory branch may not change specs"  1 "factory branches" --branch factory/FUP-000 "$H/fac.md"
  printf '# Plain doc\n\nNo front matter.\n' > "$H/plain.md"
  expect "factory branch, no front matter fails" 1 "factory branches" --branch factory/FUP-000 "$H/plain.md"
  cp "$tmp/base/specs/features/appr3.md" "$H/appr3-moved.md"
  expect "renamed spec without --gone-from"     1 "already used by specs/features/appr3.md" --owner mitikutesh "$H/appr3-moved.md"
  printf 'specs/features/appr3.md\n' > "$tmp/gone"
  expect "renamed spec keeps its id"            0 "owner-approval-needed: specs/features/appr3-moved.md" --owner mitikutesh --gone-from "$tmp/gone" "$H/appr3-moved.md"
  spec "$H/noac.md"
  awk '/^## Acceptance scenarios/ { print; exit } { print }' "$H/noac.md" > "$H/noac.tmp" && mv "$H/noac.tmp" "$H/noac.md"
  expect "no scenario fails"                    1 "no acceptance scenario" "$H/noac.md"
  spec "$H/nothen.md"
  grep -v 'Then\*\* the observable' "$H/nothen.md" > "$H/nothen.tmp" && mv "$H/nothen.tmp" "$H/nothen.md"
  expect "scenario without Then fails"          1 "AC-1" "$H/nothen.md"
  spec "$H/badtier.md" '.risk_tier = "T9"'
  expect "bad tier fails"                       1 "risk_tier must be" "$H/badtier.md"
  ln -s ok.md "$H/link.md"
  expect "symlinked spec fails"                 1 "is a symlink" "$H/link.md"

  if [ "$fail" = "0" ]; then echo "self-test passed"; return 0; fi
  echo "self-test FAILED"; return 1
}

if [ "$SELF_TEST" = "1" ]; then self_test; exit $?; fi
[ "${#SPECS[@]}" -gt 0 ] || { usage >&2; exit 2; }
for s in "${SPECS[@]}"; do check_one "$s"; done
if [ "$ERRORS" -gt 0 ]; then echo "check-spec: $ERRORS problem(s)" >&2; exit 1; fi
exit 0
