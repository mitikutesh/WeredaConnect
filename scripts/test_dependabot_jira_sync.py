#!/usr/bin/env python3
"""Tests for dependabot_jira_sync.py: the title and body parsing, the ticket it builds, the create and
close passes, idempotency, and the Jira and gh clients. No network: Jira, gh and HTTP are fakes.

Run from the repo root: python3 -I scripts/test_dependabot_jira_sync.py
"""
import datetime
import io
import json
import os
import re
import sys
import unittest
import urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import dependabot_jira_sync as djs  # noqa: E402

SITE = "https://example.atlassian.net"


def pr(number, title, state="OPEN", labels=(), body="", head=None, **extra):
    out = {
        "number": number,
        "title": title,
        "url": f"https://github.com/o/r/pull/{number}",
        "headRefName": head or f"dependabot/nuget/server/pkg-{number}",
        "labels": [{"name": name} for name in labels],
        "body": body,
        "createdAt": "2026-12-14T06:00:00Z",
        "state": state,
        "mergedAt": None,
        "closedAt": None,
        "mergeCommit": None,
    }
    out.update(extra)
    return out


class FakeJira:
    def __init__(self, lagging=False):
        # key -> {"labels": [...], "status": "new" | "indeterminate" | "done", "comments": [...], "fields": {...}}
        self.issues = {}
        self.links = []
        self.lagging = lagging  # the search index lags: every ticket still shows its To Do status
        self.fail_create_for = set()
        self.fail_start = False
        self.unreadable = set()  # keys whose live status read comes back without a status
        self.next = 1

    def add(self, labels, status="new"):
        key = f"SEC-{self.next}"
        self.next += 1
        self.issues[key] = {"labels": list(labels), "status": status, "comments": [], "fields": {}}
        return key

    def search(self, jql, fields):
        label = re.search(r'labels = "([^"]+)"', jql).group(1)
        hits = []
        for k, v in self.issues.items():
            status = "new" if self.lagging else v["status"]
            if label not in v["labels"] or ("statusCategory != Done" in jql and status == "done"):
                continue
            hits.append({"key": k, "fields": {"labels": v["labels"], "status": {"statusCategory": {"key": status}}}})
        return hits

    def create(self, fields):
        if any(lab in self.fail_create_for for lab in fields["labels"]):
            raise RuntimeError("Jira POST /rest/api/3/issue: HTTP 500 boom")
        key = self.add(fields["labels"])
        self.issues[key]["fields"] = fields
        return key

    def remote_link(self, key, url, title):
        self.links.append((key, url, title))

    def comment(self, key, doc):
        self.issues[key]["comments"].append(doc["content"][0]["content"][0]["text"])

    def add_label(self, key, label):
        self.issues[key]["labels"].append(label)

    def start(self, key):
        if self.fail_start:
            raise RuntimeError(f"{key}: no transition to an In Progress status")
        self.issues[key]["status"] = "indeterminate"

    def done(self, key):
        self.issues[key]["status"] = "done"

    def status(self, key):
        if key in self.unreadable:
            return None
        return self.issues[key]["status"]  # the live read, never lagging


class FakeGh:
    def __init__(self, prs=(), states=None):
        self.prs_list = list(prs)
        self.states = states or {}
        self.comments = []
        self.since = None

    def prs(self, closed_since):
        self.since = closed_since
        return self.prs_list

    def pr_state(self, number):
        return self.states[number]

    def comment(self, number, body):
        self.comments.append((number, body))


def run(gh, jira, **kw):
    return djs.sync(gh, jira, "SEC", SITE, "2026-12-11", log=lambda *_: None, **kw)


GROUP_BODY_UPDATED = """Updated [AWSSDK.S3](https://github.com/aws/aws-sdk-net/) from 4.1.4 to 4.1.4.3.

<details>
<summary>Release notes</summary>
</details>

Updated [AWSSDK.SQS](https://github.com/aws/aws-sdk-net/) from 4.1.0.3 to 4.1.0.6.
"""

GROUP_BODY_TABLE = """Bumps the flutter-minor-patch group in /mobile with 2 updates:

| Package | From | To |
| --- | --- | --- |
| [flutter_bloc](https://github.com/felangel/bloc) | `9.1.2` | `9.1.3` |
| [go_router](https://github.com/flutter/packages) | `18.1.5` | `18.2.0` |

Updates `flutter_bloc` from 9.1.2 to 9.1.3
"""


class ParsingTest(unittest.TestCase):
    def test_single_title(self):
        title = "chore(mobile)(deps): Bump shimmer from 3.0.0 to 4.0.0 in /mobile"
        self.assertEqual(djs.dependencies(title, ""), [("shimmer", "3.0.0", "4.0.0")])
        self.assertEqual(djs.directory(title), "/mobile")

    def test_nuget_title_has_no_directory(self):
        title = "chore(server): Bump Dapper from 2.1.89 to 2.1.100"
        self.assertEqual(djs.dependencies(title, ""), [("Dapper", "2.1.89", "2.1.100")])
        self.assertIsNone(djs.directory(title))

    def test_group_body_updated_links(self):
        deps = djs.dependencies("chore(server): Bump the aws-sdk group with 2 updates", GROUP_BODY_UPDATED)
        self.assertEqual(deps, [("AWSSDK.S3", "4.1.4", "4.1.4.3"), ("AWSSDK.SQS", "4.1.0.3", "4.1.0.6")])

    def test_group_body_table_and_updates_lines_without_duplicates(self):
        title = "chore(mobile)(deps): Bump the flutter-minor-patch group in /mobile with 2 updates"
        deps = djs.dependencies(title, GROUP_BODY_TABLE)
        self.assertEqual(deps, [("flutter_bloc", "9.1.2", "9.1.3"), ("go_router", "18.1.5", "18.2.0")])
        self.assertEqual(djs.directory(title), "/mobile")

    def test_tables_in_release_notes_are_not_bumps(self):
        notes_table = "| Option | Before | After |\n| --- | --- | --- |\n| timeout | 1 | 2 |\n"
        bodies = {
            "closed block": GROUP_BODY_TABLE + "<details>\n<summary>Release notes</summary>\n" + notes_table
            + "</details>\n",
            "nested block": GROUP_BODY_TABLE + "<details><summary>Changelog</summary>\n<DETAILS>inner</DETAILS>\n"
            + notes_table + "</details>\n",
            "block cut off, never closed": GROUP_BODY_TABLE + "<details open>\n" + notes_table,
        }
        title = "chore(mobile)(deps): Bump the flutter-minor-patch group in /mobile with 2 updates"
        for case, body in bodies.items():
            deps = djs.dependencies(title, body)
            self.assertEqual(deps, [("flutter_bloc", "9.1.2", "9.1.3"), ("go_router", "18.1.5", "18.2.0")], case)
            # The fake 1 -> 2 row would have made this unlabelled PR a major update.
            self.assertEqual(djs.update_class(pr(1, title), deps), "unknown", case)

    def test_ecosystem(self):
        self.assertEqual(djs.ecosystem("dependabot/npm_and_yarn/infra/aws-cdk-1"), "npm_and_yarn")
        self.assertEqual(djs.ecosystem("feature/x"), "unknown")
        self.assertEqual(djs.ecosystem(None), "unknown")

    def test_is_major(self):
        self.assertTrue(djs.is_major("3.7.511.8", "4.1.0"))
        self.assertTrue(djs.is_major("v1.2", "v2.0"))
        self.assertFalse(djs.is_major("9.1.2", "9.1.3"))
        self.assertFalse(djs.is_major("", "1.0"))

    def test_update_class(self):
        deps = [("shimmer", "3.0.0", "4.0.0")]
        self.assertEqual(djs.update_class(pr(1, "t", labels=["automerge"]), deps), "auto")
        self.assertEqual(djs.update_class(pr(1, "t"), deps), "major")
        self.assertEqual(djs.update_class(pr(1, "t"), [("a", "1.0", "1.1")]), "unknown")

    def test_pr_number_from_labels(self):
        self.assertEqual(djs.pr_number_from_labels(["dependabot", "dependabot-pr-541"]), 541)
        self.assertIsNone(djs.pr_number_from_labels(["dependabot"]))
        self.assertIsNone(djs.pr_number_from_labels(None))


def text_nodes(node):
    if isinstance(node, dict):
        if node.get("type") == "text":
            yield node
        for child in node.get("content", []):
            yield from text_nodes(child)


class IssueFieldsTest(unittest.TestCase):
    def test_major_ticket(self):
        p = pr(506, "chore(mobile)(deps): Bump shimmer from 3.0.0 to 4.0.0 in /mobile",
               head="dependabot/pub/mobile/shimmer-4.0.0")
        f = djs.issue_fields(p, "SEC")
        self.assertEqual(f["project"], {"key": "SEC"})
        self.assertEqual(f["issuetype"], {"name": "Task"})
        self.assertTrue(f["summary"].startswith("[PR #506] chore(mobile)"))
        self.assertEqual(f["labels"], ["dependabot", "dependabot-pr-506", "dep-pub", "manual-review"])
        self.assertEqual(f["priority"], {"name": "Medium"})
        texts = [n["text"] for n in text_nodes(f["description"])]
        self.assertIn("/mobile", texts)
        self.assertIn("shimmer", texts)
        self.assertIn(djs.UPDATE_TEXT["major"], texts)

    def test_auto_ticket_without_directory(self):
        p = pr(530, "chore(server): Bump xunit.runner.visualstudio from 4.0.1 to 4.0.2", labels=["automerge"])
        f = djs.issue_fields(p, "SEC")
        self.assertEqual(f["labels"][-1], "auto-merge")
        self.assertEqual(f["priority"], {"name": "Low"})
        texts = [n["text"] for n in text_nodes(f["description"])]
        self.assertNotIn("Directory: ", texts)

    def test_adf_text_nodes_are_never_empty(self):
        # Jira rejects an empty text node; a PR with no createdAt or body must still build.
        p = pr(1, "Bump a from 1.0 to 1.1", createdAt=None, body=None)
        for node in text_nodes(djs.issue_fields(p, "SEC")["description"]):
            self.assertTrue(node["text"])

    def test_summary_is_capped(self):
        self.assertLessEqual(len(djs.issue_fields(pr(1, "x" * 400), "SEC")["summary"]), 250)


class SyncTest(unittest.TestCase):
    def test_open_pr_gets_ticket_in_progress_link_and_comment(self):
        jira, gh = FakeJira(), FakeGh([pr(541, "Bump a from 1.0 to 1.1", labels=["automerge"])])
        created, started, closed, errors = run(gh, jira)
        self.assertEqual((created, started, closed, errors), ([(541, "SEC-1")], [(541, "SEC-1")], [], []))
        self.assertEqual(gh.since, "2026-12-11")
        self.assertEqual(jira.links, [("SEC-1", "https://github.com/o/r/pull/541", "PR #541: Bump a from 1.0 to 1.1")])
        self.assertEqual(len(gh.comments), 1)
        number, body = gh.comments[0]
        self.assertEqual(number, 541)
        self.assertIn(djs.PR_COMMENT_MARKER, body)
        self.assertIn(f"[SEC-1]({SITE}/browse/SEC-1)", body)
        self.assertEqual(jira.issues["SEC-1"]["status"], "indeterminate")

    def test_major_pr_also_goes_to_in_progress(self):
        jira, gh = FakeJira(), FakeGh([pr(506, "Bump shimmer from 3.0.0 to 4.0.0 in /mobile")])
        run(gh, jira)
        self.assertEqual(jira.issues["SEC-1"]["status"], "indeterminate")
        self.assertIn("manual-review", jira.issues["SEC-1"]["labels"])

    def test_second_run_changes_nothing(self):
        jira, gh = FakeJira(), FakeGh([pr(541, "Bump a from 1.0 to 1.1")], {541: {"number": 541, "state": "OPEN"}})
        run(gh, jira)
        self.assertEqual(run(gh, jira), ([], [], [], []))
        self.assertEqual(len(jira.issues), 1)
        self.assertEqual(len(gh.comments), 1)
        self.assertEqual(jira.issues["SEC-1"]["status"], "indeterminate")

    def test_failed_start_is_retried_by_the_next_run(self):
        jira, gh = FakeJira(), FakeGh([pr(541, "Bump a from 1.0 to 1.1")])
        jira.fail_start = True
        created, started, closed, errors = run(gh, jira)
        self.assertEqual((created, started, len(errors)), ([(541, "SEC-1")], [], 1))
        self.assertEqual(jira.issues["SEC-1"]["status"], "new")
        self.assertEqual(len(gh.comments), 1)  # the PR comment went out before the failed move
        jira.fail_start = False
        created, started, closed, errors = run(gh, jira)
        self.assertEqual((created, started, closed, errors), ([], [(541, "SEC-1")], [], []))
        self.assertEqual(jira.issues["SEC-1"]["status"], "indeterminate")
        self.assertEqual(len(gh.comments), 1)

    def test_todo_ticket_of_open_pr_moves_to_in_progress(self):
        # A ticket left in To Do (made before this rule, or its PR was reopened) follows its open PR.
        jira = FakeJira()
        todo = jira.add(["dependabot", "dependabot-pr-11"])
        busy = jira.add(["dependabot", "dependabot-pr-12"], status="indeterminate")
        gh = FakeGh(states={11: {"number": 11, "state": "OPEN"}, 12: {"number": 12, "state": "OPEN"}})
        created, started, closed, errors = run(gh, jira, close_only=True)
        self.assertEqual((created, started, closed, errors), ([], [(11, todo)], [], []))
        self.assertEqual(jira.issues[todo]["status"], "indeterminate")
        self.assertEqual(jira.issues[busy]["status"], "indeterminate")

    def test_pr_merged_by_hand_before_any_run_gets_a_closed_ticket(self):
        merged = pr(507, "Bump local_auth from 2.3.0 to 3.0.2", state="MERGED",
                    mergedAt="2026-12-15T10:00:00Z", mergeCommit={"oid": "abcdef1234567890"})
        jira, gh = FakeJira(), FakeGh([merged])
        created, started, closed, errors = run(gh, jira)
        self.assertEqual(created, [(507, "SEC-1")])
        self.assertEqual(started, [])
        self.assertEqual(closed, [(507, "SEC-1", "MERGED")])
        self.assertEqual(errors, [])
        issue = jira.issues["SEC-1"]
        self.assertEqual(issue["status"], "done")
        self.assertEqual(issue["comments"], ["PR #507 was merged into main on 2026-12-15 as abcdef1234."])
        self.assertNotIn("not-merged", issue["labels"])
        self.assertEqual(gh.comments, [])

    def test_superseded_pr_gets_not_merged_label(self):
        closed_pr = pr(537, "Bump the aws-sdk group with 8 updates", state="CLOSED", closedAt="2026-12-16T06:00:00Z")
        jira, gh = FakeJira(), FakeGh([closed_pr])
        run(gh, jira)
        issue = jira.issues["SEC-1"]
        self.assertEqual(issue["status"], "done")
        self.assertIn("not-merged", issue["labels"])
        self.assertTrue(issue["comments"][0].startswith("PR #537 was closed without a merge on 2026-12-16."))

    def test_close_pass_closes_merged_and_leaves_open(self):
        jira = FakeJira()
        merged_key = jira.add(["dependabot", "dependabot-pr-10"], status="indeterminate")
        open_key = jira.add(["dependabot", "dependabot-pr-11"], status="indeterminate")
        gh = FakeGh(states={
            10: {"number": 10, "state": "MERGED", "mergedAt": "2026-12-17T07:00:00Z", "mergeCommit": None},
            11: {"number": 11, "state": "OPEN"},
        })
        created, started, closed, errors = run(gh, jira, close_only=True)
        self.assertEqual((created, started, closed, errors), ([], [], [(10, merged_key, "MERGED")], []))
        self.assertEqual(jira.issues[merged_key]["status"], "done")
        self.assertEqual(jira.issues[merged_key]["comments"], ["PR #10 was merged into main on 2026-12-17."])
        self.assertEqual(jira.issues[open_key]["status"], "indeterminate")
        self.assertIsNone(gh.since)  # close-only never lists PRs

    def test_close_pass_skips_tickets_without_a_pr_label(self):
        jira = FakeJira()
        jira.add(["dependabot"])
        self.assertEqual(run(FakeGh(), jira), ([], [], [], []))

    def test_lagging_search_does_not_move_a_ticket_twice(self):
        merged = pr(5, "Bump a from 1.0 to 2.0", state="MERGED", mergedAt="2026-12-15T10:00:00Z")
        opened = pr(6, "Bump b from 1.0 to 1.1")
        jira = FakeJira(lagging=True)
        gh = FakeGh([merged, opened], {5: merged, 6: opened})
        created, started, closed, errors = run(gh, jira)
        self.assertEqual(started, [(6, "SEC-2")])
        self.assertEqual(closed, [(5, "SEC-1", "MERGED")])
        self.assertEqual(errors, [])
        self.assertEqual(len(jira.issues["SEC-1"]["comments"]), 1)

    def test_close_only_run_right_after_a_full_run_moves_nothing_again(self):
        # Seen on the first live run (SEC-11, PR #537): the full run made and closed the ticket, then the
        # --close-only run a minute later still found it as To Do in the search and closed it again.
        closed_pr = pr(537, "Bump the aws-sdk group with 8 updates", state="CLOSED", closedAt="2026-12-16T06:00:00Z")
        opened = pr(541, "Bump a from 1.0 to 1.1")
        jira = FakeJira()
        gh = FakeGh([closed_pr, opened], {537: closed_pr, 541: opened})
        run(gh, jira)
        jira.lagging = True
        self.assertEqual(run(gh, jira, close_only=True), ([], [], [], []))
        self.assertEqual(len(jira.issues["SEC-1"]["comments"]), 1)
        self.assertEqual(jira.issues["SEC-1"]["labels"].count("not-merged"), 1)
        self.assertEqual(jira.issues["SEC-2"]["status"], "indeterminate")

    def test_unreadable_live_status_leaves_the_ticket_and_reports_it(self):
        jira = FakeJira()
        blind = jira.add(["dependabot", "dependabot-pr-10"], status="indeterminate")
        other = jira.add(["dependabot", "dependabot-pr-11"], status="indeterminate")
        jira.unreadable.add(blind)
        merged = {"state": "MERGED", "mergedAt": "2026-12-17T07:00:00Z", "mergeCommit": None}
        gh = FakeGh(states={10: {"number": 10, **merged}, 11: {"number": 11, **merged}})
        created, started, closed, errors = run(gh, jira, close_only=True)
        self.assertEqual(closed, [(11, other, "MERGED")])
        self.assertEqual(errors, [f"{blind} (PR #10): could not read the ticket's live status, so it was not closed"])
        self.assertEqual(jira.issues[blind]["status"], "indeterminate")
        self.assertEqual(jira.issues[blind]["comments"], [])

    def test_dry_run_writes_nothing(self):
        jira = FakeJira()
        key = jira.add(["dependabot", "dependabot-pr-10"])
        todo = jira.add(["dependabot", "dependabot-pr-11"])
        gh = FakeGh([pr(20, "Bump a from 1.0 to 1.1")],
                    {10: {"number": 10, "state": "MERGED"}, 11: {"number": 11, "state": "OPEN"}})
        lines = []
        result = djs.sync(gh, jira, "SEC", SITE, "2026-12-11", dry_run=True, log=lines.append)
        self.assertEqual(result, ([], [], [], []))
        self.assertEqual(list(jira.issues), [key, todo])
        self.assertEqual({v["status"] for v in jira.issues.values()}, {"new"})
        self.assertEqual(gh.comments, [])
        self.assertTrue(any(line.startswith("would create: [PR #20]") for line in lines))
        self.assertIn(f"would close {key}: PR #10 is MERGED", lines)
        self.assertIn(f"would start {todo}: PR #11 is open", lines)

    def test_one_failing_pr_does_not_stop_the_others(self):
        jira = FakeJira()
        jira.fail_create_for.add("dependabot-pr-1")
        gh = FakeGh([pr(1, "Bump a from 1.0 to 1.1"), pr(2, "Bump b from 1.0 to 1.1")])
        created, started, closed, errors = run(gh, jira)
        self.assertEqual(created, [(2, "SEC-1")])
        self.assertEqual(started, [(2, "SEC-1")])
        self.assertEqual(len(errors), 1)
        self.assertTrue(errors[0].startswith("PR #1: "))


class MainTest(unittest.TestCase):
    ENV = {"JIRA_EMAIL": "a@example.com", "JIRA_API_TOKEN": "t", "JIRA_BASE_URL": "https://api.example",
           "JIRA_SITE_URL": SITE}

    def test_missing_secrets_skip_with_a_warning(self):
        for missing in ("JIRA_EMAIL", "JIRA_API_TOKEN", "JIRA_BASE_URL", "JIRA_SITE_URL"):
            env = {k: v for k, v in self.ENV.items() if k != missing}
            lines = []
            self.assertEqual(djs.main([], env=env, gh=FakeGh(), log=lines.append), 0)
            self.assertTrue(lines[0].startswith("::warning::Dependabot Jira sync skipped"), missing)

    def test_closed_since_follows_closed_days(self):
        gh = FakeGh()
        rc = djs.main(["--closed-days", "3"], env=self.ENV, gh=gh, jira=FakeJira(), log=lambda *_: None,
                      today=datetime.date(2026, 12, 18))
        self.assertEqual(rc, 0)
        self.assertEqual(gh.since, "2026-12-15")

    def test_errors_give_exit_1(self):
        jira = FakeJira()
        jira.fail_create_for.add("dependabot-pr-1")
        lines = []
        rc = djs.main([], env=self.ENV, gh=FakeGh([pr(1, "Bump a from 1.0 to 1.1")]), jira=jira, log=lines.append)
        self.assertEqual(rc, 1)
        self.assertIn("Dependabot Jira sync: 0 created, 0 moved to In Progress, 0 closed, 1 failed.", lines)
        self.assertTrue(lines[-1].startswith("::warning::PR #1: "))


class FakeResponse(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class FakeOpener:
    """Answers each request with the next queued (status, body); records what was sent."""

    def __init__(self, *answers):
        self.answers = list(answers)
        self.sent = []

    def __call__(self, req, timeout):
        body = json.loads(req.data) if req.data else None
        self.sent.append((req.get_method(), req.full_url, body, dict(req.header_items())))
        status, payload = self.answers.pop(0)
        raw = json.dumps(payload).encode() if payload is not None else b""
        if status >= 400:
            raise urllib.error.HTTPError(req.full_url, status, "err", {}, io.BytesIO(raw))
        return FakeResponse(raw)


class JiraClientTest(unittest.TestCase):
    def test_search_pages_and_sends_basic_auth(self):
        opener = FakeOpener(
            (200, {"issues": [{"key": "SEC-1"}], "nextPageToken": "p2", "isLast": False}),
            (200, {"issues": [{"key": "SEC-2"}], "isLast": True}),
        )
        jira = djs.Jira("https://api.example/", "a@example.com", "tok", opener=opener)
        keys = [i["key"] for i in jira.search("project = SEC", ["labels"])]
        self.assertEqual(keys, ["SEC-1", "SEC-2"])
        method, url, body, headers = opener.sent[1]
        self.assertEqual((method, url), ("POST", "https://api.example/rest/api/3/search/jql"))
        self.assertEqual(body["nextPageToken"], "p2")
        self.assertEqual(headers["Authorization"], "Basic YUBleGFtcGxlLmNvbTp0b2s=")

    def test_search_follows_a_token_even_without_isLast(self):
        opener = FakeOpener(
            (200, {"issues": [{"key": "SEC-1"}], "nextPageToken": "p2"}),
            (200, {"issues": [{"key": "SEC-2"}]}),
        )
        jira = djs.Jira("https://api.example", "a", "b", opener=opener)
        self.assertEqual([i["key"] for i in jira.search("project = SEC", ["labels"])], ["SEC-1", "SEC-2"])
        self.assertEqual(len(opener.sent), 2)

    def test_create_retries_without_priority_when_refused(self):
        opener = FakeOpener(
            (400, {"errors": {"priority": "Field 'priority' cannot be set."}}),
            (201, {"key": "SEC-9"}),
        )
        jira = djs.Jira("https://api.example", "a", "b", opener=opener)
        self.assertEqual(jira.create({"summary": "s", "priority": {"name": "Low"}}), "SEC-9")
        self.assertIn("priority", opener.sent[0][2]["fields"])
        self.assertNotIn("priority", opener.sent[1][2]["fields"])

    def test_create_raises_other_errors(self):
        opener = FakeOpener((400, {"errors": {"summary": "required"}}))
        jira = djs.Jira("https://api.example", "a", "b", opener=opener)
        with self.assertRaisesRegex(RuntimeError, "HTTP 400"):
            jira.create({"summary": "", "priority": {"name": "Low"}})
        self.assertEqual(len(opener.sent), 1)

    # The SEC board's transitions, as Jira listed them on 2026-12-18.
    SEC_TRANSITIONS = {"transitions": [
        {"id": "11", "name": "To Do", "to": {"statusCategory": {"key": "new"}}},
        {"id": "21", "name": "In Progress", "to": {"statusCategory": {"key": "indeterminate"}}},
        {"id": "31", "name": "Done", "to": {"statusCategory": {"key": "done"}}},
    ]}

    def test_done_picks_the_done_category_transition(self):
        opener = FakeOpener((200, self.SEC_TRANSITIONS), (204, None))
        djs.Jira("https://api.example", "a", "b", opener=opener).done("SEC-1")
        self.assertEqual(opener.sent[1][:3], ("POST", "https://api.example/rest/api/3/issue/SEC-1/transitions",
                                              {"transition": {"id": "31"}}))

    def test_start_picks_the_in_progress_category_transition(self):
        opener = FakeOpener((200, self.SEC_TRANSITIONS), (204, None))
        djs.Jira("https://api.example", "a", "b", opener=opener).start("SEC-1")
        self.assertEqual(opener.sent[1][:3], ("POST", "https://api.example/rest/api/3/issue/SEC-1/transitions",
                                              {"transition": {"id": "21"}}))

    def test_status_reads_the_issue_itself(self):
        opener = FakeOpener((200, {"key": "SEC-1", "fields": {"status": {"statusCategory": {"key": "done"}}}}))
        self.assertEqual(djs.Jira("https://api.example", "a", "b", opener=opener).status("SEC-1"), "done")
        self.assertEqual(opener.sent[0][:2], ("GET", "https://api.example/rest/api/3/issue/SEC-1?fields=status"))

    def test_done_without_a_done_transition_raises(self):
        opener = FakeOpener((200, {"transitions": [{"id": "11", "to": {"statusCategory": {"key": "new"}}}]}))
        with self.assertRaisesRegex(RuntimeError, "no transition"):
            djs.Jira("https://api.example", "a", "b", opener=opener).done("SEC-1")


class GhClientTest(unittest.TestCase):
    def test_prs_lists_open_then_recently_closed(self):
        calls = []

        class Result:
            def __init__(self, stdout):
                self.stdout = stdout

        def fake_run(cmd, **kw):
            calls.append(cmd)
            self.assertTrue(kw["check"])
            return Result(json.dumps([{"number": 1}] if "open" in cmd else [{"number": 2}]))

        got = djs.Gh(run=fake_run).prs("2026-12-11")
        self.assertEqual([p["number"] for p in got], [1, 2])
        self.assertEqual(calls[0][:5], ["gh", "pr", "list", "--author", "app/dependabot"])
        self.assertEqual(calls[0][-2:], ["--state", "open"])
        self.assertEqual(calls[1][-4:], ["--state", "closed", "--search", "closed:>=2026-12-11"])


if __name__ == "__main__":
    unittest.main()
