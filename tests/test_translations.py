"""Every text the code hands to the translator has its Portuguese, and the catalog holds nothing else."""
import json
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
CATALOG = (ROOT / "components/Portuguese.js").read_text()
TEXT = r'"((?:[^"\\]|\\.)*)"'


def translated_elsewhere():
    """Texts that reach the translator as data: widget names and descriptions, and groups named by plain JavaScript."""
    found = {"Pinned", "Today", "Yesterday", "Previous 7 days", "Previous 30 days", "On", "Off", "None set",
             "More", "Quick toggles", "Connections", "Sound and media", "System"}
    for path in ROOT.glob("plugins/*/manifest.json"):
        data = json.loads(path.read_text())
        found |= {data["name"], data.get("description", ""), *(option["label"] for option in data.get("options", []))}
    return found


class Translations(unittest.TestCase):
    def test_catalog_matches_the_code(self):
        strings = json.loads(CATALOG[CATALOG.index("{"):CATALOG.rindex("}") + 1])
        used = set()
        for path in [*ROOT.glob("*.qml"), *ROOT.glob("components/*.qml"), *ROOT.glob("plugins/*/*.qml")]:
            source = path.read_text()
            if "Tr." in source and path.parent.name != "components":
                self.assertTrue(re.search(r'^import "(\.\./\.\./)?components"', source, re.M), path)
            used |= {json.loads(f'"{m}"') for m in re.findall(r"\bTr\.t\(" + TEXT, source)}
            for pair in re.findall(r"\bTr\.n\([^\"\n]*, " + TEXT + ", " + TEXT, source):
                used |= {json.loads(f'"{m}"') for m in pair}
        used |= {json.loads(f'"{m}"') for m in re.findall(r"\btr\(" + TEXT, (ROOT / "orla").read_text())}
        self.assertEqual(sorted(used - strings.keys()), [])
        self.assertEqual(sorted(strings.keys() - used - translated_elsewhere()), [])
        for text, portuguese in strings.items():
            self.assertEqual(sorted(re.findall(r"%\d", text)), sorted(re.findall(r"%\d", portuguese)), text)

    def test_every_component_is_listed(self):
        # With a qmldir there, only what it names can be used.
        listed = {line.split()[-1] for line in (ROOT / "components/qmldir").read_text().splitlines()}
        self.assertEqual(listed, {path.name for path in ROOT.glob("components/*.qml")})


if __name__ == "__main__":
    unittest.main()
