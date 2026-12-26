import json
from pathlib import Path
import runpy
import subprocess
import unittest
from unittest.mock import patch

github = runpy.run_path(str(Path(__file__).resolve().parents[1] / "plugins/github/github.py"))


def response(data):
    return subprocess.CompletedProcess([], 0, json.dumps(data))


def overview():
    pr = dict(id="PR", title="Fix", url="https://github.com/demo/app/pull/1", number=1,
              headRefName="feature", baseRefName="main", repository=dict(nameWithOwner="demo/app"),
              totalCommentsCount=3, mergeable="CONFLICTING", createdAt="2026-01-01", updatedAt="2026-01-02",
              isDraft=False, reviewDecision="CHANGES_REQUESTED", changedFiles=2, additions=9, deletions=2,
              reviewThreads=dict(nodes=[dict(isResolved=True), dict(isResolved=False, path="example.qml",
                  comments=dict(totalCount=3, nodes=[dict(author=None, bodyText="A   comment", url="https://github.com/demo/app/pull/1#discussion_r12")]))]),
              commits=dict(nodes=[dict(commit=dict(statusCheckRollup=dict(state="FAILURE")))]))
    issue = dict(id="I", title="Bug", url="https://github.com/demo/app/issues/2", number=2,
                 repository=pr["repository"], updatedAt=pr["updatedAt"], labels=dict(nodes=[dict(name="bug")]))
    return response(dict(data=dict(
        viewer=dict(login="demo", contributionsCollection=dict(contributionCalendar=dict(weeks=[]))),
        authored=dict(issueCount=1, nodes=[pr], pageInfo=dict(hasNextPage=False)),
        reviews=dict(issueCount=0, nodes=[]), issues=dict(issueCount=1, nodes=[issue]))))


@patch("subprocess.run")
class GitHubActivity(unittest.TestCase):
    def test_inbox_filter_and_links(self, run):
        item = dict(id="31", unread=True, updated_at="2026-02-01", reason="review_requested",
                    repository=dict(full_name="demo/app"),
                    subject=dict(title="Review", url="https://api.github.com/repos/demo/app/pulls/2"))
        run.return_value = response([item, dict(item, unread=False),
                                     dict(item, repository=dict(full_name="Private/demo")),
                                     dict(item, subject=dict(title="Other", url="file:///tmp/invalid"))])
        result = github["inbox"]("private")
        self.assertEqual(result["count"], 2)
        self.assertEqual(result["rows"][0]["url"], "https://github.com/demo/app/pull/2")
        self.assertEqual(result["rows"][0]["reason"], "Review requested")
        self.assertTrue(result["rows"][1]["url"].startswith("https://github.com/notifications?"))

    def test_inbox_denial_preserves_other_tabs(self, run):
        run.side_effect = [overview(), subprocess.CalledProcessError(403, "gh")]
        result = github["github_activity"]("")
        self.assertIn("error", result["inbox"])
        self.assertEqual(result["issues"]["rows"][0]["labels"], ["bug"])
        pr = result["authored"]["rows"][0]
        self.assertEqual(pr["created"], "2026-01-01")
        self.assertTrue(pr["conflict"])
        self.assertEqual(pr["unresolved"], 1)
        self.assertEqual(pr["threads"][0]["path"], "example.qml")
        self.assertIsNone(pr["threads"][0]["author"])
        self.assertEqual(pr["threads"][0]["preview"], "A comment")
        self.assertEqual(pr["threads"][0]["replies"], 2)
        self.assertEqual(pr["checks"], "FAILURE")
        self.assertEqual(pr["decision"], "CHANGES_REQUESTED")
        self.assertEqual(result["alerts"][pr["url"]]["count"], 3)

    def test_retry_without_monthly_breakdown(self, run):
        for error in (subprocess.TimeoutExpired("gh", 30), subprocess.CalledProcessError(1, "gh")):
            run.side_effect = [error, overview()]
            result = github["github_activity"]("", False)
            self.assertEqual(result["authored"]["rows"][0]["number"], 1)
            self.assertNotIn("types", result["stats"]["monthly"][0])
            self.assertIn("m1: contributionsCollection", run.call_args_list[-2].args[0][-3])
            self.assertNotIn("m1: contributionsCollection", run.call_args.args[0][-3])

    def test_disabled_inbox_skips_request(self, run):
        run.return_value = overview()
        result = github["github_activity"]("", False)
        self.assertNotIn("inbox", result)
        run.assert_called_once()


class ContributionTypes(unittest.TestCase):
    def test_periods_and_exclusions(self):
        counts = github["breakdown"](
            dict(totalCommitContributions=12, totalRepositoryContributions=1,
                 totalIssueContributions=4, restrictedContributionsCount=47),
            dict(totalCommitContributions=3), 61)
        self.assertEqual(counts["Commit"], 9)
        self.assertEqual(counts["Restricted"], 47)
        self.assertEqual(counts["Repository"], 1)
        self.assertEqual(sum(counts.values()), 61)
        self.assertEqual(counts["Other"], 0)

    def test_leap_month_and_current_cutoff(self):
        from datetime import date
        query = github["activity_query"](date(2024, 3, 12), True)
        self.assertIn("2024-02-29T23:59:59Z", query)
        self.assertIn('x3: contributionsCollection(from:"2024-03-01T00:00:00Z", to:$to', query)
        self.assertNotIn("m4:", query)
