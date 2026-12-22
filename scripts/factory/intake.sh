#!/usr/bin/env bash
# scripts/factory/intake.sh
#
# The factory's intake station: decides whether an issue labeled factory:build
# may start a build, and of which spec.
#
# WHY:
#   An approved spec is the factory's only input, and risk tiers decide the
#   human gates. Intake takes the spec id from the issue ("Spec: <id>" on a
#   line of its own), reads that spec from main and refuses unless the owner
#   approved it, it passes the spec lint, its tier is at most the factory's
#   autonomy level (intake.max_tier in .ai/factory/stations.conf: T1 when
#   unset; the owner may raise it as far as T3) and no factory branch for it
#   exists yet. Run from main by .github/workflows/factory-build.yml; the issue
#   is data.
#
# Usage:
#   GH_REPO=o/r OWNER=o bash scripts/factory/intake.sh --issue <n> [--run <id>]
#   bash scripts/factory/intake.sh --spec-path <id>   (prints the spec's path on main)
#   bash scripts/factory/intake.sh --self-test
#
#   --fixtures <dir>   read issue.json and refs.json from <dir>, and specs and
#                      .ai/factory/stations.conf from <dir>/base, instead of the
#                      API and this checkout
#
# Output: key=value lines (spec_id, spec_path, tier, platforms, title,
# approved_at, run_id), also appended to $GITHUB_OUTPUT when set; or
# "refused: <reason>" lines.
# Exit: 0 accepted, 1 refused, 2 bad usage or API error.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"
ISSUE=""
RUN=""
FIXTURES=""
SPEC_ID=""
ID_RE='^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$'

die() { echo "intake: $*" >&2; exit 2; }

api_issue() {
  if [ -n "$FIXTURES" ]; then cat "$FIXTURES/issue.json"
  else gh api "repos/$GH_REPO/issues/$ISSUE"; fi
}
# Branches named factory/<id> (a build ran or runs), as a JSON array of refs.
# The API matches by prefix, so only the exact name counts.
api_refs() {
  local id="$1"
  { if [ -n "$FIXTURES" ]; then cat "$FIXTURES/refs.json" 2>/dev/null || echo '[]'
    else gh api "repos/$GH_REPO/git/matching-refs/heads/factory/$id" --jq '[.[].ref]'; fi
  } | jq -c --arg r "refs/heads/factory/$id" '[.[] | select(. == $r)]'
}

# max_tier <base>: the highest tier the factory builds (intake.max_tier in
# stations.conf; T1 when unset). T3 only when the owner wrote it there.
max_tier() {
  local v
  v="$(sed -n 's/^intake\.max_tier=//p' "$1/.ai/factory/stations.conf" 2>/dev/null | tr -d '\r' | tail -n1)"
  case "$v" in T0|T1|T2|T3) echo "$v" ;; "") echo T1 ;; *) die "intake.max_tier must be T0, T1, T2 or T3, not '$v'" ;; esac
}

# find_spec <base> <id>: the spec on main with that id, a regular file whose
# front matter has it. Prints its path, or nothing.
find_spec() {
  local base="$1" id="$2" f
  for f in "$base"/specs/features/*.md; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    [ "$(head -n1 "$f" | tr -d '\r')" = "---" ] || continue
    if [ "$(yq --front-matter=extract '.id // ""' "$f" 2>/dev/null)" = "$id" ]; then printf '%s\n' "$f"; return; fi
  done
}

run() {
  local base="$REPO_ROOT" issue id spec="" tier status by refusals=() lint platforms title approved_at max
  : "${GH_REPO:?set GH_REPO}" "${OWNER:?set OWNER}"
  [ -n "$FIXTURES" ] && [ -d "$FIXTURES/base" ] && base="$FIXTURES/base"
  [[ "$ISSUE" =~ ^[0-9]{1,7}$ ]] || die "--issue needs an issue number"
  max="$(max_tier "$base")"
  [ -z "$RUN" ] || [[ "$RUN" =~ ^[A-Za-z0-9-]{1,40}$ ]] || die "--run must be letters, digits and dashes"

  issue="$(api_issue)" || die "could not read issue #$ISSUE"
  if [ "$(jq -r '.pull_request != null' <<< "$issue")" = "true" ]; then
    echo "refused: #$ISSUE is a pull request; label an issue"; return 1
  fi
  if [ "$(jq -r '.state' <<< "$issue")" != "open" ]; then
    echo "refused: issue #$ISSUE is not open"; return 1
  fi

  # "Spec: <id>" on a line of its own; the last one wins.
  id="$(jq -r '.body // ""' <<< "$issue" | tr -d '\r' \
    | sed -nE 's/^[[:space:]]*Spec:[[:space:]]*([A-Za-z0-9][A-Za-z0-9._-]{0,63})[[:space:]]*$/\1/p' | tail -n1)"
  if [ -z "$id" ]; then
    echo "refused: the issue needs a line 'Spec: <id>' naming an approved spec in specs/features/"; return 1
  fi

  spec="$(find_spec "$base" "$id")"
  if [ -z "$spec" ]; then
    echo "refused: no spec on main has id $id"; return 1
  fi

  status="$(yq --front-matter=extract '.status // ""' "$spec")"
  by="$(yq --front-matter=extract '.approved_by // ""' "$spec")"
  tier="$(yq --front-matter=extract '.risk_tier // ""' "$spec")"
  [ "$status" = "approved" ] && [ "$by" = "$OWNER" ] \
    || refusals+=("${spec#"$base"/} is not approved by $OWNER (status '$status', approved_by '$by')")
  case "$tier" in
    T0|T1|T2|T3)
      if [[ "${tier#T}" -gt "${max#T}" ]]; then
        refusals+=("${spec#"$base"/} is $tier, above the factory's autonomy level $max (intake.max_tier in .ai/factory/stations.conf)")
      fi ;;
    *)  refusals+=("${spec#"$base"/} has no valid risk_tier") ;;
  esac
  if ! lint="$(cd "$base" && bash "$SCRIPT_DIR/check-spec.sh" --owner "$OWNER" --base-dir "$base" \
      --head-root "$base" "${spec#"$base"/}" 2>&1)"; then
    refusals+=("${spec#"$base"/} fails the spec lint: $(printf '%s' "$lint" | grep -v '^ok' | head -n3 | tr '\n' ' ')")
  fi
  # PR Validation runs no admin tests yet (guardrails.conf keeps admin/ out).
  if [ "$(yq --front-matter=extract '(.platforms // []) | map(select(. == "admin")) | length' "$spec" 2>/dev/null)" != "0" ]; then
    refusals+=("${spec#"$base"/} lists the admin platform: PR Validation runs no admin tests yet, so the factory does not build admin changes")
  fi
  if [ "$(api_refs "$id" | jq 'length')" != "0" ]; then
    refusals+=("a branch factory/$id already exists: one build per spec; delete the branch (and close its PR) to build again")
  fi

  if [ "${#refusals[@]}" -gt 0 ]; then
    printf 'refused: %s\n' "${refusals[@]}"; return 1
  fi

  platforms="$(yq --front-matter=extract -o json -I0 '.platforms // []' "$spec")"
  title="$(yq --front-matter=extract '.title // ""' "$spec" | tr -cd '[:alnum:][:space:].,:()_/-' | cut -c1-120)"
  approved_at="$(yq --front-matter=extract '.approved_at // ""' "$spec")"
  {
    echo "spec_id=$id"
    echo "spec_path=${spec#"$base"/}"
    echo "tier=$tier"
    echo "platforms=$platforms"
    echo "title=$title"
    echo "approved_at=$approved_at"
    echo "run_id=factory-$id-${RUN:-local}"
  } | tee -a "${GITHUB_OUTPUT:-/dev/null}"
}

self_test() {
  local tmp fail=0
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  mkdir -p "$tmp/base/specs/features"
  local tpl="$REPO_ROOT/specs/templates/feature-spec.md"
  mk() { # mk <file> <yq expression>
    cp "$tpl" "$tmp/base/specs/features/$1"
    yq --front-matter=process -i "$2" "$tmp/base/specs/features/$1"
  }
  mk ok.md      '.id = "FAC-OK" | .status = "approved" | .approved_by = "owner" | .approved_at = "2026-12-19"'
  mk draft.md   '.id = "FAC-DRAFT"'
  mk other.md   '.id = "FAC-OTHER" | .status = "approved" | .approved_by = "someone" | .approved_at = "2026-12-19"'
  mk t3.md      '.id = "FAC-T3" | .risk_tier = "T3" | .scope.paths = ["server/src/Services/EscrowService.cs"] | .status = "approved" | .approved_by = "owner" | .approved_at = "2026-12-19"'
  mk t2.md      '.id = "FAC-T2" | .risk_tier = "T2" | .status = "approved" | .approved_by = "owner" | .approved_at = "2026-12-19"'
  mk admin.md   '.id = "FAC-ADMIN" | .platforms = ["admin"] | .status = "approved" | .approved_by = "owner" | .approved_at = "2026-12-19"'
  mk low.md     '.id = "FAC-LOW" | .risk_tier = "T1" | .scope.paths = ["server/src/Services/EscrowService.cs"] | .status = "approved" | .approved_by = "owner" | .approved_at = "2026-12-19"'
  cp "$tmp/base/specs/features/ok.md" "$tmp/link-target.yaml"
  yq --front-matter=process -i '.id = "FAC-LINK"' "$tmp/link-target.yaml"
  ln -s "$tmp/link-target.yaml" "$tmp/base/specs/features/link.md"
  # check-spec expands scope globs against the tracked file list of --base-dir
  git -C "$tmp/base" init -q && git -C "$tmp/base" add -A >/dev/null 2>&1 || true

  # t <name> <want rc> <needle> <issue body> [state] [refs.json] [is_pr]
  t() {
    local name="$1" want="$2" needle="$3" body="$4" state="${5:-open}" refs="${6:-[]}" is_pr="${7:-}" d out rc
    d="$tmp/case$RANDOM$RANDOM"; mkdir -p "$d"; ln -s "$tmp/base" "$d/base"
    jq -n --arg b "$body" --arg s "$state" --arg pr "$is_pr" \
      '{body:$b, state:$s} + (if $pr == "" then {} else {pull_request:{}} end)' > "$d/issue.json"
    printf '%s' "$refs" > "$d/refs.json"
    out="$(GH_REPO=o/r OWNER=owner GITHUB_OUTPUT='' bash "$SELF" --issue 7 --run run-1 --fixtures "$d" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" = "$want" ] && grep -qF -- "$needle" <<< "$out"; then echo "  ok    $name"
    else echo "  FAIL  $name (rc=$rc want $want, looked for '$needle')"; printf '%s\n' "$out" | sed 's/^/        /' | head -20; fail=1; fi
  }

  t "approved T1 spec is accepted"     0 "spec_id=FAC-OK"            $'Please build.\r\nSpec: FAC-OK\r\n'
  t "outputs tier and run id"          0 "run_id=factory-FAC-OK-run-1"              $'Spec: FAC-OK'
  t "outputs the spec path"            0 "spec_path=specs/features/ok.md" $'Spec: FAC-OK'
  t "no Spec line is refused"          1 "needs a line 'Spec: <id>'" 'build FAC-OK please'
  t "mid-line Spec is ignored"         1 "needs a line"              'see Spec: FAC-OK here'
  t "last Spec line wins"              1 "no spec on main has id FAC-NOPE" $'Spec: FAC-OK\nSpec: FAC-NOPE'
  t "unknown id is refused"            1 "no spec on main has id"   'Spec: FAC-NOPE'
  t "draft spec is refused"            1 "is not approved by owner" 'Spec: FAC-DRAFT'
  t "approval by another is refused"   1 "approved_by 'someone'"    'Spec: FAC-OTHER'
  t "T3 is above the default T1"       1 "is T3, above the factory's autonomy level T1" 'Spec: FAC-T3'
  t "tier below its scope is refused"  1 "fails the spec lint"      'Spec: FAC-LOW'
  t "symlinked spec is not read"       1 "no spec on main has id FAC-LINK" 'Spec: FAC-LINK'
  t "existing factory branch refused"  1 "already exists"           'Spec: FAC-OK' open '["refs/heads/factory/FAC-OK"]'
  t "closed issue is refused"          1 "is not open"              'Spec: FAC-OK' closed
  t "pull request is refused"          1 "is a pull request"        'Spec: FAC-OK' open '[]' yes
  t "id with a slash is not an id"     1 "needs a line"             'Spec: ../x'
  t "a longer branch name is not this spec's" 0 "spec_id=FAC-OK"   'Spec: FAC-OK' open '["refs/heads/factory/FAC-OK-2"]'
  t "admin is refused (no CI tests)"   1 "lists the admin platform"  'Spec: FAC-ADMIN'
  t "T2 is above the default T1"       1 "above the factory's autonomy level T1" 'Spec: FAC-T2'
  mkdir -p "$tmp/base/.ai/factory"
  echo 'intake.max_tier=T2' > "$tmp/base/.ai/factory/stations.conf"
  t "T2 builds when switched on"       0 "tier=T2"                  'Spec: FAC-T2'
  t "T3 is above T2"                   1 "is T3, above the factory's autonomy level T2" 'Spec: FAC-T3'
  echo 'intake.max_tier=T3' > "$tmp/base/.ai/factory/stations.conf"
  t "T3 builds when switched on"       0 "tier=T3"                  'Spec: FAC-T3'
  echo 'intake.max_tier=T4' > "$tmp/base/.ai/factory/stations.conf"
  t "an unknown max_tier is an error"  2 "must be T0, T1, T2 or T3" 'Spec: FAC-OK'
  rm -f "$tmp/base/.ai/factory/stations.conf"

  # --spec-path finds a spec on main by id (the stations use it)
  local sp
  sp="$(bash "$SELF" --spec-path FAC-OK --fixtures "$tmp" 2>&1)" || true
  if [ "$sp" = "specs/features/ok.md" ]; then echo "  ok    --spec-path finds the spec"
  else echo "  FAIL  --spec-path finds the spec: $sp"; fail=1; fi
  if bash "$SELF" --spec-path FAC-NOPE --fixtures "$tmp" >/dev/null 2>&1; then echo "  FAIL  --spec-path unknown id fails"; fail=1
  else echo "  ok    --spec-path unknown id fails"; fi
  if bash "$SELF" --spec-path ../x --fixtures "$tmp" >/dev/null 2>&1; then echo "  FAIL  --spec-path refuses a bad id"; fail=1
  else echo "  ok    --spec-path refuses a bad id"; fi

  if [ "$fail" = 0 ]; then echo "intake self-test passed"; else echo "intake self-test FAILED"; return 1; fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --issue)     ISSUE="${2:?--issue needs a number}"; shift 2 ;;
    --run)       RUN="${2:?--run needs an id}"; shift 2 ;;
    --fixtures)  FIXTURES="${2:?--fixtures needs a dir}"; shift 2 ;;
    --spec-path) SPEC_ID="${2:?--spec-path needs an id}"; shift 2 ;;
    --self-test) self_test; exit $? ;;
    -h|--help)   sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

if [ -n "$SPEC_ID" ]; then
  [[ "$SPEC_ID" =~ $ID_RE ]] || die "--spec-path needs a spec id"
  base="$REPO_ROOT"; [ -n "$FIXTURES" ] && [ -d "$FIXTURES/base" ] && base="$FIXTURES/base"
  found="$(find_spec "$base" "$SPEC_ID")"
  [ -n "$found" ] || { echo "intake: no spec on main has id $SPEC_ID" >&2; exit 1; }
  printf '%s\n' "${found#"$base"/}"
  exit 0
fi

run
