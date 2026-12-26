"""Exercise the dock feed without requiring a running compositor."""
import json
import os
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory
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

    def test_workspace_name_stays_a_string(self):
        sent = []
        main = orla["main"]
        with patch.dict(main.__globals__, run=lambda *args: sent.append(args) or "ok"):
            main("workspace", 'name:a"}) os.exit() --')
        self.assertIn('hl.dsp.focus({workspace="name:a\\"}) os.exit() --"})', sent[0][2])

    def test_fallback_getoption(self):
        query = orla["query"]
        with patch("socket.socket", side_effect=OSError), patch.dict(
            query.__globals__, run=lambda *args: json.dumps(args)
        ):
            self.assertEqual(query("getoption animations:enabled"), ["hyprctl", "-j", "getoption", "animations:enabled"])


class Requests(unittest.TestCase):
    """The dock's own requests, sent to the running watcher."""

    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.folder = Path(directory.name)
        self.config = self.folder / "settings.json"
        self.config.write_text(json.dumps({"pins": [], "size": 40}))
        self.enterContext(patch.dict(orla["main"].__globals__, CONFIG=self.config))
        self.feed = []
        self.enterContext(patch("builtins.print", lambda *args, **more: self.feed.append(args[0])))
        self.requests = orla["Commands"]()

    def send(self, *chunks):
        for chunk in chunks:
            with patch("os.read", return_value=chunk):
                alive = self.requests.read()
        return alive

    def test_settings_are_saved_in_order(self):
        self.assertTrue(self.send(b'["set","size","44"]\n["set","si', b'ze","50"]\n["set","reduceMotion","true"]\n'))
        saved = json.loads(self.config.read_text())
        self.assertEqual((saved["size"], saved["reduceMotion"], self.feed), (50, True, []))

    def test_unsaved_setting_is_handed_back(self):
        self.send(b'["set","no such key","1"]\n')
        answer = json.loads(self.feed[-1])
        self.assertEqual((answer["rejected"], answer["cfg"]["size"]), ("no such key", 40))

    def test_commands_run_in_their_own_process(self):
        marker = self.folder / "ran"
        def action(*command):
            marker.write_text(f"{os.getpid()} {command}")
            raise RuntimeError("the watcher must survive this")
        with patch.dict(orla["in_background"].__globals__, main=action):
            self.send(b'["focus","0x1"]\n')
        os.waitpid(self.requests.children.pop(), 0)
        process, command = marker.read_text().split(" ", 1)
        self.assertNotEqual(int(process), os.getpid())
        self.assertEqual(command, "('focus', '0x1')")

    def test_end_of_input_stops_the_watcher(self):
        self.assertFalse(self.send(b""))
