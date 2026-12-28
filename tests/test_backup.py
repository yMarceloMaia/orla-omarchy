"""Profiles and backups, against folders of their own."""
import json
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch
import zipfile

ROOT = Path(__file__).resolve().parents[1]
with patch.object(sys, "path", [str(ROOT), *sys.path]):
    cli = runpy.run_path(str(ROOT / "orla"))
    import backup
main = cli["main"]
REPLACE = cli["REPLACE_BAR"]


class Backup(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.base = Path(directory.name) / "orla"
        self.base.mkdir()
        self.config = self.base / "settings.json"
        self.file = Path(directory.name) / "backup.zip"
        self.setup(size=40, pins=["demo"])
        self.run, self.confirm, self.told = Mock(), Mock(return_value=True), []
        self.enterContext(patch.dict(main.__globals__, CONFIG=self.config, PROFILES=self.base / "profiles",
                                     BAR_RESTORE=self.base / "restore-top-bar", run=self.run, confirm=self.confirm,
                                     tell=lambda message, failed=False: self.told.append((message, failed))))
        self.enterContext(patch("subprocess.call", return_value=1))

    def setup(self, **values):
        self.config.write_text(json.dumps(values))

    def saved(self):
        return json.loads(self.config.read_text())

    def widget(self, text="Item {}"):
        folder = self.base / "plugins/mine"
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "Widget.qml").write_text(text)
        return folder

    def fails(self, *command):
        with self.assertRaises(SystemExit):
            main(*command)
        self.assertTrue(self.told[-1][1])

    def test_a_profile_goes_and_comes_back(self):
        main("profile", "save", " Work ")
        self.assertEqual(backup.profiles(self.base / "profiles", cli["settings"]()), [{"name": "Work", "current": True}])
        self.setup(size=60, pins=[], **{"plugin.local.notifications.config.seen": 9.5})
        self.assertFalse(backup.profiles(self.base / "profiles", cli["settings"]())[0]["current"])
        main("profile", "use", "Work")
        now = self.saved()
        self.assertEqual((now["size"], now["pins"]), (40, ["demo"]))
        self.assertEqual(now["plugin.local.notifications.config.seen"], 9.5)
        self.assertTrue(backup.profiles(self.base / "profiles", cli["settings"]())[0]["current"])
        self.assertEqual(json.loads((self.base / "settings.previous.json").read_text())["size"], 60)
        main("profile", "delete", "Work")
        self.assertEqual(backup.profiles(self.base / "profiles", {}), [])

    def test_a_profile_takes_the_top_bar_along(self):
        self.setup(size=40, **{REPLACE: True})
        main("profile", "save", "Bar")
        self.setup(size=40)
        self.run.reset_mock()
        main("profile", "use", "Bar")
        self.run.assert_called_once_with("omarchy", "toggle", "bar", "on")

    def test_names_stay_in_their_folder(self):
        for name in ("", "  ", "../x", "a/b", ".hidden", "x" * 41, "a\nb"):
            self.fails("profile", "save", name)
        self.fails("profile", "use", "Nobody")

    def test_a_backup_comes_back_whole(self):
        (self.base / "clickup-token").write_text("secret")
        (self.base / "vpn.json").write_text("{}")
        folder = self.widget()
        (folder / "outside").symlink_to(self.base / "clickup-token")
        main("profile", "save", "Work")
        main("export", str(self.file))
        with zipfile.ZipFile(self.file) as archive:
            self.assertEqual(sorted(archive.namelist()), ["orla.json", "plugins/mine/Widget.qml", "profiles/Work.json"])
        self.setup(size=60)
        self.widget("changed")
        main("import", str(self.file))
        self.assertIn("mine", self.confirm.call_args[0][0])
        self.assertEqual(self.saved()["size"], 40)
        self.assertEqual((folder / "Widget.qml").read_text(), "Item {}")
        self.assertEqual(next(self.base.glob("replaced/*/plugins/mine/Widget.qml")).read_text(), "changed")

    def test_nothing_changes_without_a_yes(self):
        self.widget()
        main("export", str(self.file))
        self.setup(size=60)
        self.confirm.return_value = False
        main("import", str(self.file))
        self.assertEqual(self.saved(), {"size": 60})

    def test_what_orla_did_not_write_is_refused(self):
        good = json.dumps({"format": 1, "settings": {"size": 50}})
        for extra in ("../evil", "/etc/evil", "plugins/../../evil", "clickup-token", "profiles/a/b.json", "plugins\\..\\evil"):
            with zipfile.ZipFile(self.file, "w") as archive:
                archive.writestr("orla.json", good)
                archive.writestr(extra, "{}")
            self.fails("import", str(self.file))
        with zipfile.ZipFile(self.file, "w") as archive:
            archive.writestr("orla.json", good)
            link = zipfile.ZipInfo("plugins/mine/link")
            link.external_attr = 0o120777 << 16
            archive.writestr(link, "/etc/passwd")
        self.fails("import", str(self.file))
        for content in ("[]", "{", '{"format": 2, "settings": {}}', '{"format": 1, "settings": []}'):
            with zipfile.ZipFile(self.file, "w") as archive:
                archive.writestr("orla.json", content)
            self.fails("import", str(self.file))
        self.file.write_text("not a zip")
        self.fails("import", str(self.file))
        with zipfile.ZipFile(self.file, "w") as archive:
            archive.writestr("profiles/Work.json", "{}")
        self.fails("import", str(self.file))
        self.confirm.assert_not_called()
        self.assertEqual(self.saved()["size"], 40)

    def test_odd_settings_are_left_out(self):
        defaults = cli["first_settings"]()
        self.assertEqual(backup.clean({"size": "big", "pins": [1], "position": "middle", "monitors": 3, "auto": "yes",
                                       "unknown": 1, "plugin.a.config.b": 2, "zoom": False}, defaults), {"plugin.a.config.b": 2, "zoom": False})


if __name__ == "__main__":
    unittest.main()
