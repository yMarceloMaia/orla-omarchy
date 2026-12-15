"""Exercise the dock feed without requiring a running compositor."""
import json
from pathlib import Path
import runpy
import sys
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
with patch.object(sys, "path", [str(ROOT), *sys.path]):
    orla = runpy.run_path(str(ROOT / "orla"))


class Watch(unittest.TestCase):
    def test_delta_replays_every_field_and_reset(self):
        previous = None
        mirror = {}
        for active, clients in [("0x1", [{"parked": False}]), (None, [{"parked": True}]), (None, [])]:
            state = dict(active=active, clients=clients, plugins=[], cfg={"recentApps": True})
            delta = orla["changed_fields"](previous, state)
            if previous:
                self.assertNotIn("cfg", delta)
                self.assertNotIn("plugins", delta)
            mirror.update(json.loads(json.dumps(delta)))
            self.assertEqual(state, mirror)
            self.assertEqual({}, orla["changed_fields"](state, state))
            previous = state
        self.assertEqual(state, orla["changed_fields"](None, state))

    def test_fallback_preserves_workspace_normalization(self):
        query = orla["query"]
        with patch.dict(query.__globals__, run=lambda *args: '[{"workspace":{"name":"special:minimized"}}]'):
            with patch("socket.socket", side_effect=OSError):
                self.assertLess(query("clients")[0]["workspace"]["id"], 0)

    def test_fallback_getoption(self):
        query = orla["query"]
        with patch("socket.socket", side_effect=OSError), patch.dict(
            query.__globals__, run=lambda *args: json.dumps(args)
        ):
            self.assertEqual(query("getoption animations:enabled"), ["hyprctl", "-j", "getoption", "animations:enabled"])
