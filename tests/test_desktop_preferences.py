"""Exercise CLI settings without touching the running Omarchy session."""
import json
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, call, patch

ROOT = Path(__file__).resolve().parents[1]
with patch.object(sys, "path", [str(ROOT), *sys.path]):
    cli = runpy.run_path(str(ROOT / "orla"))
STATUS = cli["STATUS_ENABLED"]
REPLACE = cli["REPLACE_BAR"]
main = cli["main"]


class DesktopPreferences(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.marker = Path(directory.name) / "restore-top-bar"
        self.config = Path(directory.name) / "settings.json"
        self.config.write_text(json.dumps({"pins": ["demo"], STATUS: True}))
        self.run = Mock()
        self.rules = Mock()
        self.enterContext(patch.dict(main.__globals__, CONFIG=self.config,
                                     BAR_RESTORE=self.marker, run=self.run,
                                     register_layer_rules=self.rules))
        self.hidden = self.enterContext(patch("subprocess.call", return_value=1))

    def test_start_and_widget_activation_leave_desktop_alone(self):
        main("plugin-start")
        self.rules.assert_called_once_with()
        main("set", STATUS, "true")
        main("set", "recentApps", "false")
        self.hidden.assert_not_called()
        self.run.assert_not_called()

    def test_previously_hidden_bar_stays_hidden(self):
        self.hidden.return_value = 0
        main("set", REPLACE, "true")
        main("set", REPLACE, "false")
        self.run.assert_not_called()
        self.assertFalse(self.marker.exists())

    def test_restore_only_our_change(self):
        for key in (REPLACE, STATUS):
            with self.subTest(key=key):
                self.run.reset_mock()
                main("set", REPLACE, "true")
                self.assertTrue(self.marker.exists())
                main("set", key, "false")
                self.assertEqual(self.run.call_args_list, [
                    call("omarchy", "toggle", "bar", "on"),
                    call("omarchy", "toggle", "bar", "off")])
                self.assertFalse(self.marker.exists())
                cfg = json.loads(self.config.read_text())
                self.assertFalse(cfg[REPLACE])
                self.assertEqual(cfg["pins"], ["demo"])

    def test_toggle_targets_only_orla(self):
        for enabled in (True, False):
            self.run.return_value = json.dumps([{"id": "marcelomaia.orla", "enabled": enabled}])
            main("toggle")
            self.run.assert_called_with("omarchy", "plugin", "disable" if enabled else "enable",
                                        "marcelomaia.orla")
