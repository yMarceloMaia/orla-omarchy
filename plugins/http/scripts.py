"""Run request scripts in QuickJS inside bubblewrap: no network, no home folder, bounded time and memory."""
import json
import os
import re
import shutil
import subprocess
import tempfile
import threading
import uuid
from pathlib import Path

from resolve import REF, RequestError, rows

SECONDS, MEMORY_KB, OUTPUT = 5, 64 * 1024, 4 * 1024 * 1024


def available():
    return bool(shutil.which("qjs") and shutil.which("bwrap"))


def execute(source):
    engine, jail = (os.path.realpath(shutil.which(name)) for name in ("qjs", "bwrap"))
    with tempfile.TemporaryFile() as file:
        file.write(source.encode())
        file.seek(0)
        fd = file.fileno()
        command = [jail, "--unshare-all", "--die-with-parent", "--new-session", "--clearenv", "--cap-drop", "ALL",
                   "--ro-bind", engine, "/engine/qjs", "--ro-bind", "/usr/lib", "/usr/lib",
                   "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
                   "--ro-bind-data", str(fd), "/engine/script.js", "--chdir", "/engine",
                   "/engine/qjs", "--memory-limit", str(MEMORY_KB), "/engine/script.js"]
        process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, pass_fds=[fd])
        late = threading.Event()
        timer = threading.Timer(SECONDS, lambda: (late.set(), process.kill()))
        timer.start()
        try:
            output = process.stdout.read(OUTPUT)
            process.kill()
            process.wait()
        finally:
            timer.cancel()
            process.stdout.close()
    if late.is_set():
        raise RequestError(f"The script was stopped after {SECONDS} seconds.")
    return output.decode("utf-8", "replace")


def run(code, phase, context, response=None):
    if not available():
        raise RequestError("Scripts need the quickjs-ng and bubblewrap packages. Install them, or turn scripts off for this request.")

    def values(level):
        # A credential is only handed over when the script names its variable.
        found = {}
        for row in rows((level or {}).get("variables")):
            name = row["name"].strip()
            if not REF.fullmatch(str(row.get("value", ""))):
                found[name] = str(row.get("value", ""))
            elif re.search(r"(?<![\w-])" + re.escape(name) + r"(?![\w-])", code):
                found[name] = context.literal(row["value"])
        return found
    levels = [values(level) for level in context.levels]
    merged = {}
    for level in levels:
        merged |= level
    request = context.request
    body = request.get("body") or {}
    marker = uuid.uuid4().hex
    data = dict(code=code, phase=phase, marker=marker, variables=merged | context.local,
                scopes=dict(workspace=values(context.job.get("workspace")), environment=values(context.job.get("environment")),
                            collection=values((context.job.get("chain") or [None])[0])),
                request=dict(name=request.get("name", ""), method=request.get("method", "GET"), url=request.get("url", ""), body=body.get("text"),
                             headers=[[row["name"], "" if REF.fullmatch(str(row.get("value", ""))) else str(row.get("value", ""))] for row in rows(request.get("headers"))]),
                response=response)
    prelude = (Path(__file__).parent / "sandbox.js").read_text()
    output = execute("const __in = " + json.dumps(data) + ";\n" + prelude)
    found = output.rfind(marker)
    if found < 0:
        raise RequestError("The script stopped without a result. It may have used too much memory.")
    try:
        return json.loads(output[found + len(marker):])
    except ValueError:
        raise RequestError("The script output was too large.") from None
