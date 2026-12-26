from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

helper = runpy.run_path(str(Path(__file__).resolve().parents[1] / "plugins/github/pushes.py"))
suggestions = helper["suggestions"]


class PushTests(unittest.TestCase):
    def test_reflog(self):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / "feature"
            log.write_text(f"{'a'*40} {'b'*40} Dev <dev@example.com> 100 -0300\tupdate by push\n")
            self.assertEqual(helper["latest_push"](log, 90), (100, "b"*40))
            self.assertIsNone(helper["latest_push"](log, 101))

    def suggest(self, pulls, ahead=1):
        candidate = dict(repo="dev/app", branch="feature", time=100, sha="new")
        calls = []

        def api(endpoint, *fields):
            calls.append(endpoint)
            if endpoint.endswith("/pulls"):
                self.assertIn("state=all", fields)
                self.assertIn("head=dev:feature", fields)
                return pulls
            if "/compare/" in endpoint:
                return dict(ahead_by=ahead)
            return dict(parent=dict(full_name="org/app", default_branch="main"))

        with patch.dict(suggestions.__globals__, api=api):
            result = suggestions([candidate], "")
        self.assertEqual(calls[1], "repos/org/app/pulls")
        return result

    def test_existing_pr(self):
        old = dict(state="closed", head=dict(sha="old"), closed_at="1970-01-01T00:01:00Z")
        for pr in [dict(state="open"), dict(old, closed_at="1970-01-01T00:02:00Z"),
                   dict(old, head=dict(sha="new")), dict(old, head=dict(sha="new"), merged_at=old["closed_at"])]:
            with self.subTest(pr=pr):
                self.assertEqual(self.suggest([old, pr]), [])

    def test_reused_branch(self):
        old = dict(state="closed", head=dict(sha="old"), closed_at="1970-01-01T00:01:00Z")
        self.assertEqual(len(self.suggest([old])), 1)
        self.assertEqual(self.suggest([old], ahead=0), [])
        self.assertEqual(len(self.suggest([])), 1)
