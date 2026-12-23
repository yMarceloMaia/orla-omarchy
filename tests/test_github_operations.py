"""Mock all remote operations, especially requests that would change GitHub."""
from datetime import date
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1] / "plugins/github"
with patch.object(sys, "path", [str(ROOT), *sys.path]):
    ops = runpy.run_path(str(ROOT / "operations.py"))
request = ops["request"]
RequestError = ops["RequestError"]
stats = runpy.run_path(str(ROOT / "github.py"))["statistics"]
BASE = dict(repo="demo/app", id="53", login="demo", title="new", body="first\nsecond")


def reply(data):
    return subprocess.CompletedProcess([], 0, json.dumps(data))


@patch.dict(os.environ, {"GH_TOKEN": "", "GITHUB_TOKEN": ""})
@patch("subprocess.run")
class Credentials(unittest.TestCase):
    def test_switch_after_login_check(self, run):
        def gh(command, **kwargs):
            if command[1] == "auth":
                return subprocess.CompletedProcess(command, 0, "first-token\n")
            self.assertEqual(kwargs["env"]["GH_TOKEN"], "first-token")
            self.assertNotIn("first-token", str(command))
            if command[-1] == "user":
                os.environ["GH_TOKEN"] = "second-token"
                return reply(dict(login="demo"))
            return reply({})

        run.side_effect = gh
        request(dict(BASE, op="close"))
        self.assertEqual(run.call_count, 3)
        self.assertIn("PATCH", run.call_args.args[0])

    def test_missing_credential_stops_before_api(self, run):
        for status, output in [(0, " "), (1, "private")]:
            run.reset_mock()
            run.return_value = subprocess.CompletedProcess([], status, output, "private")
            with self.assertRaisesRegex(RequestError, "credential") as error:
                request(dict(BASE, op="close"))
            self.assertNotIn("private", str(error.exception))
            run.assert_called_once()
            self.assertEqual(run.call_args.args[0], ["gh", "auth", "token", "--hostname", "github.com"])


@patch.dict(os.environ, {"GH_TOKEN": "test-token"})
@patch("subprocess.run")
class Operations(unittest.TestCase):
    def test_account_changed(self, run):
        run.return_value = reply(dict(login="other"))
        with self.assertRaises(RequestError):
            request(dict(BASE, op="close"))
        self.assertEqual(run.call_count, 1)
        self.assertIn("GET", run.call_args.args[0])

    def test_excluded_or_invalid(self, run):
        for repo in ("demo/app", "bad/..", "foo/bar?x", "other/app/runs", "-foo/name"):
            with self.assertRaises(RequestError):
                request(dict(BASE, op="rerun", repo=repo, excluded="DEMO"))
        run.assert_not_called()

    def test_invalid_target(self, run):
        run.return_value = reply(dict(login="demo"))
        for op, target in (("close","1/../2"), ("delete","1"), ("rerun", "0")):
            with self.assertRaises(RequestError):
                request(dict(BASE, op=op, id=target))
        self.assertTrue(all("GET" in call.args[0] for call in run.call_args_list))

    def test_mutations(self, run):
        cases = [
            ("close", "PATCH", "issues/53", {"state":"closed"}),
            ("create", "POST", "issues", {"title":"new","body":BASE["body"]}),
            ("comment", "POST", "issues/53/comments", {"body":BASE["body"]}),
            ("rerun", "POST", "actions/runs/53/rerun-failed-jobs", None),
            ("cancel", "POST", "actions/runs/53/cancel", None),
        ]
        for op, method, endpoint, payload in cases:
            run.side_effect = [reply(dict(login="demo")), reply({"html_url":"https://github.com/demo/app"})]
            self.assertIn("message", request(dict(BASE, op=op)))
            command = run.call_args.args[0]
            self.assertIn("repos/demo/app/" + endpoint, command)
            self.assertIn(method, command)
            self.assertNotIn(BASE["body"], command)
            self.assertEqual(json.loads(run.call_args.kwargs["input"] or "null"), payload)

    def test_notifications(self, run):
        for op, method in (("read","PATCH"),("done","DELETE")):
            run.side_effect = [reply(dict(login="demo")), reply(dict(repository=dict(full_name="demo/app"))), reply({})]
            request(dict(BASE, op=op))
            self.assertIn(method, run.call_args.args[0])
            self.assertIn("notifications/threads/53", run.call_args.args[0])
        run.side_effect = [reply(dict(login="demo")), reply(dict(repository=dict(full_name="elsewhere/app")))]
        with self.assertRaises(RequestError):
            request(dict(BASE, op="read"))
        self.assertIn("GET", run.call_args.args[0])

    def test_branch_and_jobs(self, run):
        row = dict(id=3, name="Build", html_url="https://github.com/demo/app", status="completed",
                   conclusion="failure", head_branch="feature/a", updated_at="2026-01-01T03:01:23Z",
                   run_started_at="2026-01-01T03:00:00Z")
        run.side_effect = [reply(dict(login="demo")), reply(dict(workflow_runs=[row]))]
        result = request(dict(BASE, op="actions", branch="feature/a"))
        self.assertEqual(result["rows"][0]["duration"], "1m 23s")
        self.assertTrue(run.call_args.args[0][-1].endswith("branch=feature%2Fa"))
        run.side_effect = [reply(dict(login="demo")), reply(dict(jobs=[row]))]
        self.assertEqual(request(dict(BASE, op="jobs"))["rows"][0]["status"], "failure")

    def test_permission_error(self, run):
        run.side_effect = [reply(dict(login="demo")), subprocess.CompletedProcess([],1,"","HTTP 403 private")]
        with self.assertRaisesRegex(RequestError, "permissions"):
            request(dict(BASE, op="traffic"))

    def test_local_status(self, run):
        with TemporaryDirectory() as directory, patch.dict(request.__globals__, projects=lambda: [Path(directory)]):
            (Path(directory) / ".git").mkdir()
            run.side_effect = [
                subprocess.CompletedProcess([],0,s,"") for s in ("origin", "git@github.com:demo/app.git",
                "# branch.head feat\n# branch.ab +2 -3\n? file\n1 modified")]
            rows = request(dict(op="local"))["rows"]
            self.assertEqual(rows[0]["tracking"], "+2 -3")
            self.assertEqual(rows[0]["changed"], 2)


class Activity(unittest.TestCase):
    def test_calendar(self):
        data = {date(2026,1,31):1,date(2026,2,1):3,date(2026,2,2):0,date(2026,2,3):2}
        result = stats(data, date(2026,2,3))
        self.assertEqual(result["months"], [1,5])
        self.assertEqual(result["week"], 6)
        self.assertEqual(result["monthly"], [dict(active=1, peak=1, day=31), dict(active=2, peak=3, day=1)])
        self.assertEqual(stats({}, date(2026,1,1))["monthly"], [dict(active=0, peak=0, day=0)])
        self.assertEqual(result["streak"], 1)
        self.assertEqual(result["longest"], 2)

    def test_week_comparison(self):
        data = {date(2026,1,day):day for day in range(1,15)}
        self.assertIsNone(stats(dict(list(data.items())[:13]), date(2026,1,13))["previousWeek"])
        result = stats(data, date(2026,1,14))
        self.assertEqual(result["previousWeek"], 28)
        self.assertEqual(result["week"], 77)
        self.assertEqual(result["activeDays"], 14)
        self.assertEqual(result["bestDate"], "2026-01-14")
        self.assertEqual(stats({}, date(2026,1,1))["bestCount"], 0)
