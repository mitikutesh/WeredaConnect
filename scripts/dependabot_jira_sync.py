#!/usr/bin/env python3
"""
Dependabot PR to Jira sync
==========================
Keeps one ticket in the Jira security space (`SEC`, "WeredaConnect Security")
per Dependabot pull request, so every dependency update that reaches main has a
record: what it bumps, from which version to which, and whether it merged by
itself (minor or patch with green CI) or needed a person (major).

Run by `.github/workflows/dependabot-auto-merge.yml`, job `merge-green`, before
its merges (full sync) and after them (`--close-only`). Every run is idempotent:

1. Each Dependabot PR without a ticket gets one, labelled `dependabot` and
   `dependabot-pr-<n>`, with a link to the PR. That covers the open PRs, and
   also the PRs closed in the last --closed-days days (default 7), so a major
   update someone merged by hand between two runs still gets its ticket. An
   open PR's ticket moves to In Progress and the PR gets a comment with the
   ticket link; a closed PR's ticket is closed at once, as in step 2.
2. Each ticket that is not Done follows its PR. Open PR: a ticket still in To
   Do moves to In Progress (a reopened PR, or a move that failed in step 1).
   Merged PR: the ticket moves to Done with a "merged" comment. PR closed
   without a merge (Dependabot does this when a newer version supersedes it):
   the ticket gets the label `not-merged`, a comment, and moves to Done.

`--close-only` skips step 1, so it creates nothing. The workflow uses it right
after the merges, because Jira's search can lag a few seconds behind a create
and a second create pass a minute later could then open a duplicate.

Environment:
  JIRA_EMAIL, JIRA_API_TOKEN  Atlassian account email and API token (a scoped
                              token needs read:jira-work and write:jira-work).
                              If either is missing the run warns and does nothing.
  JIRA_BASE_URL               REST base. A scoped token needs
                              https://api.atlassian.com/ex/jira/<cloudId>.
  JIRA_SITE_URL               For browse links, e.g. https://mitikutesh.atlassian.net
  JIRA_PROJECT                Project key, default SEC.
  GH_TOKEN, GH_REPO           For the gh CLI.

Usage:
  python3 -I scripts/dependabot_jira_sync.py              # full sync
  python3 -I scripts/dependabot_jira_sync.py --close-only # step 2 only
  python3 -I scripts/dependabot_jira_sync.py --dry-run    # read only, print what it would do

Tests: python3 -I scripts/test_dependabot_jira_sync.py
"""
import argparse
import base64
import datetime
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request

LABEL = "dependabot"
AUTOMERGE_LABEL = "automerge"
NOT_MERGED_LABEL = "not-merged"
PR_COMMENT_MARKER = "<!-- dependabot-jira-sync -->"

TITLE_SINGLE = re.compile(
    r"\b[Bb]ump (?P<dep>\S+) from (?P<old>\S+) to (?P<new>\S+?)(?: in (?P<dir>\S+))?\s*$"
)
TITLE_DIR = re.compile(r" in (?P<dir>/\S*)")
BODY_UPDATES = re.compile(r"^Updates `(?P<dep>[^`]+)` from (?P<old>\S+) to (?P<new>\S+?)\.?\s*$", re.M)
BODY_UPDATED = re.compile(r"^Updated \[(?P<dep>[^\]]+)\]\([^)]*\) from (?P<old>\S+) to (?P<new>\S+?)\.?\s*$", re.M)
BODY_TABLE_ROW = re.compile(
    r"^\|\s*\[?(?P<dep>[^\]|]+?)\]?(?:\([^)|]*\))?\s*\|\s*`?(?P<old>[^`|]+?)`?\s*\|\s*`?(?P<new>[^`|]+?)`?\s*\|\s*$",
    re.M,
)
MAJOR = re.compile(r"v?(\d+)")


def pr_label(number):
    return f"dependabot-pr-{number}"


def pr_number_from_labels(labels):
    for label in labels or []:
        m = re.fullmatch(r"dependabot-pr-(\d+)", label)
        if m:
            return int(m.group(1))
    return None


def ecosystem(head_ref):
    """`dependabot/nuget/server/AWSSDK.Core-4.0.1` -> `nuget`."""
    parts = (head_ref or "").split("/")
    return parts[1] if len(parts) >= 2 and parts[0] == "dependabot" else "unknown"


def directory(title):
    """The `in /dir` of the title, or None when the title does not name one (most NuGet PRs)."""
    m = TITLE_DIR.search(title or "")
    return m.group("dir") if m else None


def dependencies(title, body):
    """(name, from, to) for each bumped package, from the title or, for a group PR, the body."""
    found = []
    m = TITLE_SINGLE.search(title or "")
    if m:
        found.append((m.group("dep"), m.group("old"), m.group("new")))
    for pattern in (BODY_UPDATES, BODY_UPDATED):
        for m in pattern.finditer(body or ""):
            found.append((m.group("dep"), m.group("old"), m.group("new")))
    # Dependabot writes its version table before the first <details> block. What follows is upstream
    # release notes, changelogs and commits (sometimes cut off with the block left open), and a table
    # in there is not a bump. Only the table parse needs this: the "Updates `x`" lines sit between blocks.
    head = re.split(r"<details\b", body or "", maxsplit=1, flags=re.I)[0]
    for m in BODY_TABLE_ROW.finditer(head):
        dep = m.group("dep").strip()
        if dep.lower() in ("package", "dependency name") or set(dep) <= set("-: "):
            continue
        found.append((dep, m.group("old").strip(), m.group("new").strip()))
    seen, out = set(), []
    for dep in found:
        if dep[0] not in seen:
            seen.add(dep[0])
            out.append(dep)
    return out


def is_major(old, new):
    a, b = MAJOR.match(old or ""), MAJOR.match(new or "")
    return bool(a and b and a.group(1) != b.group(1))


def update_class(pr, deps):
    """auto: labelled for auto-merge (minor or patch). major: a major bump. unknown: neither yet."""
    labels = {lab["name"] for lab in pr.get("labels") or []}
    if AUTOMERGE_LABEL in labels:
        return "auto"
    if any(is_major(old, new) for _, old, new in deps):
        return "major"
    return "unknown"


UPDATE_TEXT = {
    "auto": "minor or patch: merges by itself once CI is green",
    "major": "major: needs a person to review and merge",
    "unknown": "not classified yet: check the PR labels",
}


# Atlassian Document Format (ADF): the v3 REST API takes rich text only in this shape.
def adf_text(value, link=None, code=False, strong=False):
    node = {"type": "text", "text": value or " "}
    marks = []
    if link:
        marks.append({"type": "link", "attrs": {"href": link}})
    if code:
        marks.append({"type": "code"})
    if strong:
        marks.append({"type": "strong"})
    if marks:
        node["marks"] = marks
    return node


def adf_para(*nodes):
    return {"type": "paragraph", "content": list(nodes)}


def adf_bullets(items):
    return {"type": "bulletList", "content": [{"type": "listItem", "content": [adf_para(*i)]} for i in items]}


def adf_doc(*blocks):
    return {"type": "doc", "version": 1, "content": list(blocks)}


def issue_fields(pr, project):
    number, title, url = pr["number"], pr["title"], pr["url"]
    deps = dependencies(title, pr.get("body"))
    klass = update_class(pr, deps)
    eco = ecosystem(pr.get("headRefName"))
    facts = [[adf_text("Ecosystem: ", strong=True), adf_text(eco, code=True)]]
    folder = directory(title)
    if folder:
        facts.append([adf_text("Directory: ", strong=True), adf_text(folder, code=True)])
    facts.append([adf_text("Update: ", strong=True), adf_text(UPDATE_TEXT[klass])])
    facts.append([adf_text("Opened: ", strong=True), adf_text((pr.get("createdAt") or "")[:10] or "unknown")])
    blocks = [
        adf_para(adf_text("Dependabot pull request "), adf_text(f"#{number}: {title}", link=url)),
        adf_bullets(facts),
    ]
    if deps:
        blocks.append(adf_para(adf_text("Dependencies", strong=True)))
        blocks.append(
            adf_bullets([[adf_text(dep, code=True), adf_text(f" from {old} to {new}")] for dep, old, new in deps])
        )
    blocks.append(
        adf_para(
            adf_text(
                "This ticket moves to Done when the PR is merged or closed. "
                "Kept in step by scripts/dependabot_jira_sync.py."
            )
        )
    )
    labels = [LABEL, pr_label(number), f"dep-{eco}", "auto-merge" if klass == "auto" else "manual-review"]
    return {
        "project": {"key": project},
        "issuetype": {"name": "Task"},
        "summary": f"[PR #{number}] {title}"[:250],
        "description": adf_doc(*blocks),
        "labels": labels,
        "priority": {"name": "Medium" if klass == "major" else "Low"},
    }


class Jira:
    def __init__(self, base_url, email, token, opener=urllib.request.urlopen):
        self.base = base_url.rstrip("/")
        self.auth = "Basic " + base64.b64encode(f"{email}:{token}".encode()).decode()
        self.opener = opener

    def _request(self, method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(
            self.base + path,
            data=data,
            method=method,
            headers={"Authorization": self.auth, "Accept": "application/json", "Content-Type": "application/json"},
        )
        try:
            with self.opener(req, timeout=30) as resp:
                raw = resp.read()
        except urllib.error.HTTPError as err:
            detail = err.read().decode("utf-8", "replace")[:300]
            raise RuntimeError(f"Jira {method} {path}: HTTP {err.code} {detail}") from None
        return json.loads(raw) if raw else {}

    def search(self, jql, fields):
        issues, token = [], None
        while True:
            body = {"jql": jql, "fields": fields, "maxResults": 100}
            if token:
                body["nextPageToken"] = token
            page = self._request("POST", "/rest/api/3/search/jql", body)
            issues.extend(page.get("issues") or [])
            token = page.get("nextPageToken")
            # A page that gives a token but leaves out isLast has more after it.
            if not token or page.get("isLast") is True:
                return issues

    def create(self, fields):
        try:
            return self._request("POST", "/rest/api/3/issue", {"fields": fields})["key"]
        except RuntimeError as err:
            # A project whose screen has no Priority field refuses it; the ticket matters more.
            if "priority" not in fields or "HTTP 400" not in str(err) or "priority" not in str(err).lower():
                raise
            rest = {k: v for k, v in fields.items() if k != "priority"}
            return self._request("POST", "/rest/api/3/issue", {"fields": rest})["key"]

    def remote_link(self, key, url, title):
        self._request("POST", f"/rest/api/3/issue/{key}/remotelink", {"object": {"url": url, "title": title[:250]}})

    def comment(self, key, doc):
        self._request("POST", f"/rest/api/3/issue/{key}/comment", {"body": doc})

    def add_label(self, key, label):
        self._request("PUT", f"/rest/api/3/issue/{key}", {"update": {"labels": [{"add": label}]}})

    def status(self, key):
        """The ticket's status category read from the issue itself: unlike search, never behind."""
        return status_category(self._request("GET", f"/rest/api/3/issue/{key}?fields=status"))

    def _move(self, key, category, name):
        """Run the first transition whose target status is in `category` (Jira's new, indeterminate or done)."""
        transitions = self._request("GET", f"/rest/api/3/issue/{key}/transitions").get("transitions") or []
        for t in transitions:
            if ((t.get("to") or {}).get("statusCategory") or {}).get("key") == category:
                self._request("POST", f"/rest/api/3/issue/{key}/transitions", {"transition": {"id": t["id"]}})
                return
        raise RuntimeError(f"{key}: no transition to an {name} status")

    def start(self, key):
        self._move(key, "indeterminate", "In Progress")

    def done(self, key):
        self._move(key, "done", "Done")


class Gh:
    def __init__(self, run=subprocess.run):
        self.run = run

    def _gh(self, *args):
        return self.run(["gh", *args], capture_output=True, text=True, check=True).stdout

    PR_FIELDS = "number,title,url,headRefName,labels,body,createdAt,state,mergedAt,closedAt,mergeCommit"

    def prs(self, closed_since):
        """Open Dependabot PRs, then those closed (merged or not) on or after `closed_since` (YYYY-MM-DD)."""
        common = ["pr", "list", "--author", "app/dependabot", "--limit", "100", "--json", self.PR_FIELDS]
        opened = json.loads(self._gh(*common, "--state", "open"))
        closed = json.loads(self._gh(*common, "--state", "closed", "--search", f"closed:>={closed_since}"))
        return opened + closed

    def pr_state(self, number):
        return json.loads(self._gh("pr", "view", str(number), "--json", "number,state,mergedAt,closedAt,mergeCommit"))

    def comment(self, number, body):
        self._gh("pr", "comment", str(number), "--body", body)


def closing_text(pr):
    number = pr["number"]
    if pr["state"] == "MERGED":
        sha = ((pr.get("mergeCommit") or {}).get("oid") or "")[:10]
        when = (pr.get("mergedAt") or "")[:10]
        return f"PR #{number} was merged into main on {when}" + (f" as {sha}." if sha else ".")
    when = (pr.get("closedAt") or "")[:10]
    return f"PR #{number} was closed without a merge on {when}. Dependabot does this when a newer version supersedes it."


def close_ticket(jira, key, pr):
    if pr["state"] != "MERGED":
        jira.add_label(key, NOT_MERGED_LABEL)
    jira.comment(key, adf_doc(adf_para(adf_text(closing_text(pr)))))
    jira.done(key)


def status_category(issue):
    """`new` (To Do), `indeterminate` (In Progress) or `done`, from a search hit that asked for `status`."""
    return ((((issue.get("fields") or {}).get("status") or {}).get("statusCategory")) or {}).get("key")


def sync(gh, jira, project, site_url, closed_since, dry_run=False, close_only=False, log=print):
    """Returns (created, started, closed, errors). `closed_since` bounds which closed PRs still get a ticket."""
    created, started, closed, errors = [], [], [], []
    # Tickets created this run: the second pass leaves them alone, because the search can lag behind
    # and list them in their old status, and a move that failed here is better retried by the next run.
    handled = set()
    listed = {}  # PR number -> the PR as listed above, so the second pass asks gh only about older PRs

    if not close_only:
        for pr in gh.prs(closed_since):
            number = pr["number"]
            listed[number] = pr
            try:
                if jira.search(f'project = {project} AND labels = "{pr_label(number)}"', ["status"]):
                    continue
                fields = issue_fields(pr, project)
                if dry_run:
                    log(f"would create: {fields['summary']} {fields['labels']}")
                    continue
                key = jira.create(fields)
                created.append((number, key))
                handled.add(key)
                log(f"created {key} for PR #{number}")
                if pr["state"] == "OPEN":
                    gh.comment(
                        number,
                        f"{PR_COMMENT_MARKER}\nJira: [{key}]({site_url.rstrip('/')}/browse/{key}) tracks this "
                        "update. It stays In Progress while this PR is open and moves to Done when it is merged "
                        "or closed.",
                    )
                # If a step below fails, the next run's second pass still moves the ticket.
                jira.remote_link(key, pr["url"], f"PR #{number}: {pr['title']}")
                if pr["state"] == "OPEN":
                    jira.start(key)
                    started.append((number, key))
                else:  # merged or closed by hand since the last run
                    close_ticket(jira, key, pr)
                    closed.append((number, key, pr["state"]))
            except Exception as err:  # one PR must not stop the others
                errors.append(f"PR #{number}: {err}")

    # Second pass: every ticket not Done follows its PR. Open PR: In Progress. Merged or closed: Done.
    # The search can lag a minute behind a move (the --close-only run right after a full run sees the
    # old status), so before moving a ticket read its live status and skip it if it already moved.
    query = f'project = {project} AND labels = "{LABEL}" AND statusCategory != Done'
    for issue in jira.search(query, ["labels", "status"]):
        key = issue["key"]
        number = pr_number_from_labels((issue.get("fields") or {}).get("labels"))
        if number is None or key in handled:
            continue
        try:
            pr = listed.get(number) or gh.pr_state(number)
            if pr["state"] == "OPEN":
                if status_category(issue) != "new" or jira.status(key) != "new":
                    continue
                if dry_run:
                    log(f"would start {key}: PR #{number} is open")
                    continue
                jira.start(key)
                started.append((number, key))
                log(f"started {key}: PR #{number} is open")
                continue
            live = jira.status(key)
            if live is None:  # unknown: closing could repeat the comment and label, so report and leave it
                raise RuntimeError("could not read the ticket's live status, so it was not closed")
            if live == "done":
                continue
            if dry_run:
                log(f"would close {key}: PR #{number} is {pr['state']}")
                continue
            close_ticket(jira, key, pr)
            closed.append((number, key, pr["state"]))
            log(f"closed {key}: PR #{number} {pr['state'].lower()}")
        except Exception as err:
            errors.append(f"{key} (PR #{number}): {err}")

    return created, started, closed, errors


def main(argv=None, env=None, gh=None, jira=None, log=print, today=None):
    env = os.environ if env is None else env
    parser = argparse.ArgumentParser(description="Sync Dependabot PRs to Jira tickets.")
    parser.add_argument("--dry-run", action="store_true", help="read only: print what would change")
    parser.add_argument("--close-only", action="store_true", help="create nothing: only move existing tickets")
    parser.add_argument("--closed-days", type=int, default=7, help="also ticket PRs closed this many days back")
    args = parser.parse_args(argv)
    if args.closed_days < 0:
        parser.error("--closed-days must be 0 or more")
    today = today or datetime.datetime.now(datetime.timezone.utc).date()
    closed_since = (today - datetime.timedelta(days=args.closed_days)).isoformat()

    email, token = env.get("JIRA_EMAIL", ""), env.get("JIRA_API_TOKEN", "")
    if jira is None and (not email or not token):
        log("::warning::Dependabot Jira sync skipped: JIRA_EMAIL or JIRA_API_TOKEN is not set.")
        return 0
    base, site = env.get("JIRA_BASE_URL", ""), env.get("JIRA_SITE_URL", "")
    if jira is None and (not base or not site):
        log("::warning::Dependabot Jira sync skipped: JIRA_BASE_URL or JIRA_SITE_URL is not set.")
        return 0
    project = env.get("JIRA_PROJECT", "SEC")

    created, started, closed, errors = sync(
        gh or Gh(),
        jira or Jira(base, email, token),
        project,
        site,
        closed_since,
        dry_run=args.dry_run,
        close_only=args.close_only,
        log=log,
    )
    log(
        f"Dependabot Jira sync: {len(created)} created, {len(started)} moved to In Progress, "
        f"{len(closed)} closed, {len(errors)} failed."
    )
    for err in errors:
        log(f"::warning::{err}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
