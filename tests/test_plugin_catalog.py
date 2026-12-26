import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from urllib.parse import urlsplit

import plugin_catalog
from plugin_catalog import entry


class PluginCatalog(unittest.TestCase):
    def test_description_is_optional_text(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            for name, extra in (("plain", {}), ("wrong", {"description": 3}), ("told", {"description": "What it does."})):
                folder = root / ".config/orla/plugins" / name
                folder.mkdir(parents=True)
                (folder / "Widget.qml").write_text("import QtQuick; Item {}")
                (folder / "manifest.json").write_text(json.dumps(
                    {"apiVersion": 1, "id": name, "name": name, "widget": "Widget.qml", **extra}))
            with patch.object(plugin_catalog, "_next_scan", 0.0), patch.object(plugin_catalog, "ROOT", root), \
                    patch.object(Path, "home", return_value=root):
                found = {plugin["name"]: plugin["description"] for plugin in plugin_catalog.discover()}
            self.assertEqual(found, {"plain": "", "wrong": "", "told": "What it does."})

    def test_components_are_shared_with_local_widgets(self):
        with TemporaryDirectory() as directory:
            home = Path(directory)
            link = home / ".config/orla/components"
            link.parent.mkdir(parents=True)
            with patch.object(Path, "home", return_value=home):
                plugin_catalog.share_components()
                self.assertEqual(link.readlink(), plugin_catalog.ROOT / "components")
                link.unlink()
                link.symlink_to("/an/older/orla")
                plugin_catalog.share_components()
                self.assertEqual(link.readlink(), plugin_catalog.ROOT / "components")
                link.unlink()
                link.mkdir()
                plugin_catalog.share_components()
                self.assertFalse(link.is_symlink())

    def test_official_widgets_are_described(self):
        for manifest in (plugin_catalog.ROOT / "plugins").glob("*/manifest.json"):
            with self.subTest(manifest=manifest.parent.name):
                self.assertTrue(json.loads(manifest.read_text())["description"])

    def test_changed_entry_gets_a_new_qml_url(self):
        with TemporaryDirectory() as directory:
            folder = Path(directory)
            for name in ("Widget.qml", "Service.qml"):
                path = folder / name
                path.write_text("import QtQuick; Item {}")
                original = entry(folder, name)
                self.assertEqual(original, entry(folder, name))
                timestamp = path.stat().st_mtime_ns + 2_000_000_000
                os.utime(path, ns=(timestamp, timestamp))
                updated = entry(folder, name)
                self.assertNotEqual(original, updated)
                self.assertEqual(urlsplit(updated).path, str(path))
