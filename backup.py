"""Named profiles and backups of how the dock is set up. Notes, tokens and VPN addresses are never part of them."""
import json
import re
import shutil
import stat
import time
import zipfile
from pathlib import Path, PurePosixPath

PLUGIN_SETTING = re.compile(r"plugin\.[a-z0-9.-]+\.(?:enabled|config\.[a-zA-Z0-9_-]+)")
# What a widget keeps about the moment, which going back to a profile must not turn back.
MOMENTARY = re.compile(r"plugin\..+\.config\.(?:seen|cleared)")
NAME = re.compile(r"[^\x00-\x1f/\\.][^\x00-\x1f/\\]{0,39}")
FORMAT = 1
MAX_FILES, MAX_BYTES = 2000, 50_000_000
SKIPPED = {"__pycache__", ".git", "node_modules", "target"}


def clean(data, defaults):
    """The settings of a file someone may have edited: known ones only, and of the shape the dock expects."""
    if not isinstance(data, dict):
        raise ValueError("These are not Orla settings")
    known = {k: v for k, v in data.items()
             if (k in defaults or k in ("order", "widgetOrder") or PLUGIN_SETTING.fullmatch(k)) and not MOMENTARY.fullmatch(k)}
    for key in ("pins", "folders", "order", "widgetOrder"):
        if key in known and not (isinstance(known[key], list) and all(isinstance(item, str) for item in known[key])):
            del known[key]
    for key, value in list(known.items()):
        default = defaults.get(key)
        if isinstance(default, bool) != isinstance(value, bool) and key in ("auto", "zoom", "stacks", "recentApps", "separateMinimized", "glass") \
                or key == "size" and not (type(value) in (int, float) and 30 <= value <= 68) \
                or key == "monitors" and not isinstance(value, dict) \
                or key == "position" and value not in ("left", "top", "bottom", "right"):
            del known[key]
    return known


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=1))
    tmp.replace(path)


def profile_path(folder, name):
    name = name.strip()
    if not NAME.fullmatch(name):
        raise ValueError("Use a name of up to 40 characters, without slashes or a dot at the start")
    return folder / (name + ".json")


def profiles(folder, current):
    """The saved profiles by name, and whether each is how the dock is set up now."""
    now = {k: v for k, v in current.items() if not MOMENTARY.fullmatch(k)}
    found = []
    for path in sorted(folder.glob("*.json"), key=lambda p: p.name.casefold()):
        try:
            saved = json.loads(path.read_text())
        except (OSError, ValueError):
            continue
        found.append({"name": path.stem, "current": isinstance(saved, dict) and all(now.get(k) == v for k, v in saved.items())})
    return found


def local_files(folder):
    for path in sorted(folder.rglob("*")):
        relative = path.relative_to(folder)
        if not SKIPPED.intersection(relative.parts) and not any((folder / p).is_symlink() for p in [relative, *relative.parents[:-1]]) and path.is_file():
            yield path, relative


def export(target, settings, base):
    """Write a backup: the settings, the profiles and the local widgets."""
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_name(target.name + ".tmp")
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("orla.json", json.dumps({"format": FORMAT, "settings": settings}, ensure_ascii=False, indent=1))
        for path in sorted((base / "profiles").glob("*.json")):
            archive.write(path, "profiles/" + path.name)
        for path, relative in local_files(base / "plugins"):
            archive.write(path, "plugins/" + relative.as_posix())
    tmp.replace(target)


def read(source, defaults):
    """Everything in a backup, checked before any of it is used: settings, profiles by name, and local widgets' files."""
    saved, plugins, total = {}, {}, 0
    with zipfile.ZipFile(source) as archive:
        entries = [e for e in archive.infolist() if not e.is_dir()]
        if len(entries) > MAX_FILES:
            raise ValueError("The backup has too many files")
        for entry in entries:
            path = PurePosixPath(entry.filename)
            kind = stat.S_IFMT(entry.external_attr >> 16)
            total += entry.file_size
            if (path.is_absolute() or ".." in path.parts or "\\" in entry.filename or "\0" in entry.filename
                    or kind not in (0, stat.S_IFREG) or total > MAX_BYTES):
                raise ValueError("The backup holds something Orla does not put in one: " + entry.filename)
            if entry.filename != "orla.json" and not (len(path.parts) > 1 and path.parts[0] in ("profiles", "plugins")):
                raise ValueError("The backup holds something Orla does not put in one: " + entry.filename)
            with archive.open(entry) as stream:
                content = stream.read(entry.file_size + 1)
            if entry.filename == "orla.json":
                main = json.loads(content)
                if not isinstance(main, dict) or main.get("format") != FORMAT:
                    raise ValueError("This backup is from a newer Orla")
                settings = clean(main.get("settings"), defaults)
            elif path.parts[0] == "profiles":
                if len(path.parts) != 2 or path.suffix != ".json":
                    raise ValueError("The backup holds something Orla does not put in one: " + entry.filename)
                profile_path(Path(), path.stem)
                saved[path.stem] = clean(json.loads(content), defaults)
            elif len(path.parts) > 2:
                plugins[PurePosixPath(*path.parts[1:])] = (content, bool(entry.external_attr >> 16 & 0o100))
    if "settings" not in locals():
        raise ValueError("This is not an Orla backup")
    return settings, saved, plugins


def restore(base, saved, plugins):
    """Put profiles and local widgets back. What they replace is kept in the folder this returns."""
    kept = base / "replaced" / time.strftime("%Y%m%d-%H%M%S")
    for name, data in saved.items():
        path = profile_path(base / "profiles", name)
        if path.exists():
            (kept / "profiles").mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, kept / "profiles")
        write(path, data)
    for folder in {path.parts[0] for path in plugins}:
        if (base / "plugins" / folder).exists(follow_symlinks=False):
            (kept / "plugins").mkdir(parents=True, exist_ok=True)
            (base / "plugins" / folder).rename(kept / "plugins" / folder)
    for path, (content, executable) in plugins.items():
        target = base / "plugins" / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)
        target.chmod(0o755 if executable else 0o644)
    return kept
