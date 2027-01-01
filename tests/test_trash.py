import io
import json
from pathlib import Path
import runpy
import sys
import unittest
from unittest.mock import MagicMock, patch

from gi.repository import Gio


class Trash(unittest.TestCase):
    def read(self, root, mode):
        helper = Path(__file__).resolve().parents[1] / "plugins/trash/read.py"
        with patch.object(Gio.File, "new_for_uri", return_value=root), \
                patch.object(sys, "argv", [str(helper), mode]), patch("sys.stdout", new_callable=io.StringIO) as output:
            runpy.run_path(str(helper))
            return json.loads(output.getvalue())

    def test_closed_panel_only_reads_count(self):
        root = MagicMock()
        root.query_info.return_value.get_attribute_uint32.return_value = 3
        self.assertEqual(self.read(root, "count"), {"count": 3})
        root.enumerate_children.assert_not_called()

    def test_newest_first_and_restore_by_uri(self):
        root = MagicMock()
        entries = root.enumerate_children.return_value
        items = []
        for day, name in enumerate(["old", "<b>file</b>\nname"], 1):
            item = MagicMock()
            item.get_display_name.return_value = name
            item.get_attribute_string.return_value = f"2027-01-0{day}"
            item.get_attribute_byte_string.return_value = "/home/example/" + name
            items.append(item)
        entries.__iter__.return_value = items
        entries.get_child.return_value.get_uri.side_effect = ["trash:///a", "trash:///b"]
        result = self.read(root, "list")
        self.assertEqual(result["count"], 2)
        self.assertEqual(result["rows"][0]["uri"], "trash:///b")
        self.assertEqual(result["rows"][0]["name"], "<b>file</b>\nname")
