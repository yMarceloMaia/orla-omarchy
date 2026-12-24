"""Files the HTTP client keeps: history, cookies, response bodies, and secrets in the system keyring."""
import fcntl
import json
import os
import re
import shutil
import subprocess
import time
import uuid
from contextlib import contextmanager
from pathlib import Path

STATE = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "orla/http"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "orla/http"
REF = re.compile(r"@secret:([0-9a-f]{32})")
SENSITIVE = re.compile(r"authorization|cookie|token|secret|passw|api[-_]?key|credential|session|signature|private[-_]?key", re.I)
KEEP_BODIES, KEEP_BYTES = 40, 200 * 1024 * 1024
SAFE_ID = re.compile(r"[A-Za-z0-9_-]{1,64}")


def folder(path):
    path.mkdir(parents=True, exist_ok=True)
    for root in (STATE, CACHE):
        if path.is_relative_to(root) and root.stat().st_mode & 0o077:
            root.chmod(0o700)
    return path


def safe(value):
    if not isinstance(value, str) or not SAFE_ID.fullmatch(value):
        raise ValueError("Invalid identifier")
    return value


def write(path, text):
    folder(path.parent)
    temporary = path.with_name(f".{path.name}.{uuid.uuid4().hex}")
    with open(temporary, "w", opener=lambda name, flags: os.open(name, flags | os.O_EXCL, 0o600)) as file:
        file.write(text)
    os.replace(temporary, path)


@contextmanager
def locked(path):
    folder(path.parent)
    with open(path.with_name(path.name + ".lock"), "a", opener=lambda name, flags: os.open(name, flags, 0o600)) as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


# Secrets. Documents only hold "@secret:<id>"; the value lives in the keyring, or in a private file without one.

class Vault:
    def __init__(self, pending=None):
        # Values typed a moment ago, which may not have reached the keyring yet.
        self.cache = dict(pending or {})
        self.file = STATE / "secrets.json"

    @staticmethod
    def tool(action, key, value=None):
        program = shutil.which("secret-tool")
        if not program:
            return None
        label = ["--label=Orla HTTP Client"] if action == "store" else []
        try:
            return subprocess.run([program, action, *label, "application", "orla-http", "secret", key],
                                  input=value, stdin=subprocess.DEVNULL if value is None else None,
                                  capture_output=True, text=True, timeout=60)
        except (OSError, subprocess.SubprocessError):
            return None

    def fallback(self):
        try:
            return json.loads(self.file.read_text())
        except (OSError, ValueError):
            return {}

    def get(self, key):
        if key not in self.cache:
            result = self.tool("lookup", key)
            self.cache[key] = result.stdout if result and result.returncode == 0 else self.fallback().get(key)
        return self.cache[key]

    def put(self, value, key=None):
        """Store a value and return (reference, True when the keyring holds it)."""
        key = key or uuid.uuid4().hex
        self.cache[key] = value
        result = self.tool("store", key, value)
        if result and result.returncode == 0:
            return "@secret:" + key, True
        with locked(self.file):
            write(self.file, json.dumps(self.fallback() | {key: value}))
        return "@secret:" + key, False

    def collect(self, keys):
        """Remove secrets that no saved document mentions any more."""
        text = "".join(path.read_text(errors="replace") for path in [*STATE.glob("workspaces/*.json"), *STATE.glob("history/*.jsonl")])
        gone = [key for key in keys if re.fullmatch("[0-9a-f]{32}", key) and key not in text]
        for key in gone:
            self.tool("clear", key)
        with locked(self.file):
            held = self.fallback()
            if any(key in held for key in gone):
                write(self.file, json.dumps({key: value for key, value in held.items() if key not in gone}))
        return gone


# History: one JSON line per request, oldest first.

def history_path(workspace):
    return STATE / "history" / (safe(workspace) + ".jsonl")


def history_rows(workspace):
    rows = []
    try:
        for line in history_path(workspace).read_text().splitlines():
            try:
                rows.append(json.loads(line))
            except ValueError:
                continue
    except OSError:
        pass
    return rows


def history_save(workspace, rows):
    write(history_path(workspace), "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows))


def history_add(workspace, entry, limit, max_bytes):
    path = history_path(workspace)
    if limit <= 0:
        return
    with locked(path):
        with open(path, "a", opener=lambda name, flags: os.open(name, flags, 0o600)) as file:
            file.write(json.dumps(entry, ensure_ascii=False) + "\n")
        size = path.stat().st_size
        with path.open("rb") as file:
            count = sum(1 for _ in file)
        # Trim with some slack, so a full history is not rewritten on every request.
        if count > limit + max(5, limit // 10) or size > max_bytes:
            rows, kept, total = history_rows(workspace), [], 0
            for row in reversed(rows[-limit:]):
                total += len(json.dumps(row, ensure_ascii=False).encode()) + 1
                if total > max_bytes * 0.8 and kept:
                    break
                kept.append(row)
            history_save(workspace, kept[::-1])


def history_list(workspace, limit):
    rows = history_rows(workspace)[-limit:] if limit > 0 else []
    return [{key: value for key, value in row.items() if key != "request"} | {"body": body_path(row["id"]).exists()}
            for row in reversed(rows)]


def history_delete(workspace, ids=None):
    with locked(history_path(workspace)):
        rows = history_rows(workspace)
        gone = [row for row in rows if ids is None or row["id"] in ids]
        history_save(workspace, [row for row in rows if row not in gone])
    for row in gone:
        body_path(row["id"]).unlink(missing_ok=True)
    return REF.findall(json.dumps(gone))


# Response bodies: a bounded cache that backs saving, previews and comparisons.

def body_path(run):
    return CACHE / (safe(run) + ".body")


def prune_bodies():
    total = 0
    files = sorted(((path.stat().st_mtime, path) for path in CACHE.glob("*.body")), reverse=True)
    for index, (_, path) in enumerate(files):
        total += path.stat().st_size
        if index >= KEEP_BODIES or (index and total > KEEP_BYTES):
            path.unlink(missing_ok=True)


# Cookies: libcurl's own tab-separated format, one jar per workspace.

def cookie_path(workspace):
    return STATE / "cookies" / (safe(workspace) + ".txt")


def cookie_lines(workspace):
    try:
        return [line for line in cookie_path(workspace).read_text().splitlines() if len(line.split("\t")) == 7]
    except OSError:
        return []


def cookie_key(line):
    domain, _, path, _, _, name, _ = line.split("\t")
    return domain.removeprefix("#HttpOnly_"), path, name


def cookies_merge(workspace, before, after):
    """Apply what one transfer changed, keeping what others wrote meanwhile."""
    old, new = ({cookie_key(line): line for line in lines} for lines in (before, after))
    if old == new:
        return
    with locked(cookie_path(workspace)):
        current = {cookie_key(line): line for line in cookie_lines(workspace)}
        for key in old.keys() - new.keys():
            current.pop(key, None)
        current |= {key: line for key, line in new.items() if old.get(key) != line}
        write(cookie_path(workspace), "\n".join(current.values()) + "\n")


def cookies_list(workspace):
    rows, now = [], time.time()
    for line in cookie_lines(workspace):
        domain, _, path, secure, expires, name, value = line.split("\t")
        if int(expires or 0) and int(expires) < now:
            continue
        rows.append(dict(domain=domain.removeprefix("#HttpOnly_"), path=path, name=name, value=value, secure=secure == "TRUE",
                         httpOnly=domain.startswith("#HttpOnly_"), expires=int(expires or 0)))
    return sorted(rows, key=lambda row: (row["domain"], row["name"]))


def cookie_change(workspace, row, remove=False):
    fields = [str(row.get(key, "")) for key in ("domain", "path", "name", "value")]
    if any(re.search(r"[\t\r\n]", field) for field in fields) or not fields[0] or not fields[2]:
        raise ValueError("A cookie needs a domain and a name, without tabs or line breaks.")
    domain, path, name, value = fields
    path = path or "/"
    with locked(cookie_path(workspace)):
        current = {cookie_key(line): line for line in cookie_lines(workspace)}
        current.pop((domain, path, name), None)
        if not remove:
            current[domain, path, name] = "\t".join([
                ("#HttpOnly_" if row.get("httpOnly") else "") + domain, "TRUE" if domain.startswith(".") else "FALSE", path,
                "TRUE" if row.get("secure") else "FALSE", str(int(row.get("expires") or 0)), name, value])
        write(cookie_path(workspace), "".join(line + "\n" for line in current.values()))


def forget_workspace(workspace):
    refs = history_delete(workspace)
    path = STATE / "workspaces" / (safe(workspace) + ".json")
    if path.exists():
        refs += REF.findall(path.read_text())
    for each in (path, history_path(workspace), cookie_path(workspace)):
        each.unlink(missing_ok=True)
        each.with_name(each.name + ".lock").unlink(missing_ok=True)
    return refs
