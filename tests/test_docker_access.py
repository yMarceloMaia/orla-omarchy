"""Verify Docker access stays within the desktop session."""
from pathlib import Path
import runpy
import subprocess
import unittest
from unittest.mock import patch

MANAGER = Path(__file__).resolve().parents[1] / "plugins/docker/manager.py"
reply = runpy.run_path(str(MANAGER))["reply"]


class DockerAccess(unittest.TestCase):
    @patch("subprocess.run")
    def test_denied_scan_does_not_retry_with_elevation(self, run):
        run.return_value = subprocess.CompletedProcess([], 1, "", "permission denied on socket")
        result = reply(["detail"])
        self.assertTrue(result["locked"])
        run.assert_called_once()
        self.assertEqual(run.call_args.args[0], ["docker", "ps", "-aq", "--no-trunc"])

    @patch("subprocess.run")
    def test_user_context(self, run):
        run.return_value = subprocess.CompletedProcess([], 0, "", "")
        self.assertEqual(reply(["summary"])["rows"], [])
        cid = "a" * 64
        self.assertIn("message", reply(["restart", cid]))
        self.assertEqual(run.call_args.args[0], ["docker", "restart", cid])
        self.assertNotIn("env", run.call_args.kwargs)

    @patch("subprocess.run")
    def test_refuse_root(self, run):
        with patch("os.geteuid", return_value=0), self.assertRaisesRegex(SystemExit, "desktop user"):
            runpy.run_path(str(MANAGER), run_name="__main__")
        run.assert_not_called()
