#!/usr/bin/env bash
# commit-msg hook (run by pre-commit, see .pre-commit-config.yaml).
#
# If the current branch name carries a Jira key of the WC project, for
# example `server/WC-12-cancel-fee`, append " (WC-12)" to the commit
# subject so GitHub for Atlassian links the commit to the issue.
#
# Leaves the message alone when:
# - the branch has no WC key (detached HEAD, rebase, plain branches)
# - the message already names that key anywhere
# - the commit is a merge, revert, fixup!, squash! or amend! commit
# - the message is empty
set -euo pipefail

msg_file="${1:?commit message file expected}"

branch="$(git symbolic-ref --short -q HEAD 2>/dev/null || true)"
[ -n "$branch" ] || exit 0

key="$(printf '%s' "$branch" | grep -oiE '(^|[^A-Za-z])WC-[0-9]+' | head -n1 | grep -oiE 'WC-[0-9]+' || true)"
[ -n "$key" ] || exit 0
key="$(printf '%s' "$key" | tr '[:lower:]' '[:upper:]')"

# Already mentioned, in any case (wc-12 counts), and as a whole key, so WC-1 does not match WC-12.
if grep -v '^#' "$msg_file" | grep -qiE "(^|[^A-Za-z0-9-])${key}([^0-9]|$)"; then
  exit 0
fi

subject="$(grep -v '^#' "$msg_file" | grep -m1 -v '^[[:space:]]*$' || true)"
[ -n "$subject" ] || exit 0
case "$subject" in
  "Merge "* | "Revert "* | "fixup! "* | "squash! "* | "amend! "*) exit 0 ;;
esac

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
awk -v key="$key" '
  !done && $0 !~ /^#/ && $0 !~ /^[[:space:]]*$/ {
    sub(/[[:space:]]+$/, "")
    print $0 " (" key ")"
    done = 1
    next
  }
  { print }
' "$msg_file" >"$tmp"
cat "$tmp" >"$msg_file"
