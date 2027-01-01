"""Read the desktop Trash without following links or parsing filenames as lines."""
import json
import sys
from gi.repository import Gio

root = Gio.File.new_for_uri("trash:///")
flags = Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS
if "list" not in sys.argv:
    info = root.query_info("trash::item-count", flags, None)
    print(json.dumps({"count": info.get_attribute_uint32("trash::item-count")}))
else:
    rows = []
    entries = root.enumerate_children(
        "standard::name,standard::display-name,standard::type,trash::orig-path,trash::deletion-date", flags, None)
    for item in entries:
        rows.append(dict(uri=entries.get_child(item).get_uri(), name=item.get_display_name(),
                         path=item.get_attribute_byte_string("trash::orig-path") or "",
                         folder=item.get_file_type() == Gio.FileType.DIRECTORY,
                         date=item.get_attribute_string("trash::deletion-date") or ""))
    rows.sort(key=lambda row: row["date"], reverse=True)
    print(json.dumps({"count": len(rows), "rows": rows}))
