import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from urllib.parse import urlsplit

from plugin_catalog import entry


class PluginCatalog(unittest.TestCase):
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
