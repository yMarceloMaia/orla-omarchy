"""Read the current user's open ClickUp tasks for the Orla dock."""
import getpass
import json
import os
import re
import signal
import sys
import tempfile
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

TOKEN_FILE = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "orla/clickup-token"
WORKSPACE_FILE = TOKEN_FILE.with_name("clickup-workspace")
WORKSPACE_PATTERN = re.compile(r"[0-9]{1,20}")
TOKEN_PATTERN = re.compile(r"pk_[A-Za-z0-9_-]{1,250}")
PAGE_LIMIT = 50
RESPONSE_LIMIT = 8 * 1024 * 1024


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def setup():
    if not sys.stdin.isatty():
        raise SystemExit("Abra um terminal para configurar o ClickUp.")
    current = WORKSPACE_FILE.read_text().strip() if WORKSPACE_FILE.exists() else ""
    workspace = input(f"ID do workspace do ClickUp [{current}]: ").strip() or current
    if not WORKSPACE_PATTERN.fullmatch(workspace):
        raise SystemExit("Informe o ID numérico do workspace.")
    token = getpass.getpass("Token pessoal do ClickUp: ").strip()
    if not TOKEN_PATTERN.fullmatch(token):
        raise SystemExit("Use um token pessoal que começa com pk_.")
    TOKEN_FILE.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=TOKEN_FILE.parent, delete=False, mode="w") as file:
        temporary = Path(file.name)
        try:
            file.write(token + "\n")
            file.close()
            temporary.replace(TOKEN_FILE)
        finally:
            temporary.unlink(missing_ok=True)
    WORKSPACE_FILE.write_text(workspace + "\n")
    print("Token salvo. Abra o widget ClickUp no Orla para carregar os cards.")


def fetch(token, path, params=()):
    url = "https://api.clickup.com/api/v2/" + path
    if params:
        url += "?" + urlencode(params)
    request = Request(url, headers={"Authorization": token, "Accept": "application/json"})
    with build_opener(NoRedirect()).open(request, timeout=8) as response:
        raw = response.read(RESPONSE_LIMIT + 1)
    if len(raw) > RESPONSE_LIMIT:
        raise ValueError("ClickUp response too large")
    return json.loads(raw)


def preview(value, limit):
    if not isinstance(value, str):
        return ""
    value = " ".join(value[:limit + 1].split())
    return value[:limit].rstrip() + "…" if len(value) > limit else value


def task_row(task):
    task_id = task["id"]
    if not isinstance(task_id, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", task_id):
        raise ValueError("Invalid task ID")
    due = task.get("due_date")
    task_list = task.get("list")
    list_name = preview(task_list.get("name"), 80) if isinstance(task_list, dict) else ""
    description = preview(task.get("text_content"), 300) or preview(task.get("description"), 300)
    return {
        "id": task_id,
        "name": task["name"][:240],
        "status": task["status"]["status"][:64],
        "list": list_name,
        "description": description,
        "reference": preview(task.get("custom_id"), 32) or task_id,
        "due": int(due) if re.fullmatch(r"[0-9]{1,13}", str(due)) else None,
    }


def read_tasks(token, workspace):
    user_id = fetch(token, "user")["user"]["id"]
    if type(user_id) is not int or user_id <= 0:
        raise ValueError("Invalid user ID")
    rows = {}
    for page in range(PAGE_LIMIT):
        result = fetch(token, f"team/{workspace}/task", {
            "assignees[]": user_id,
            "include_closed": "false",
            "subtasks": "true",
            "order_by": "due_date",
            "page": page,
        })
        tasks = result["tasks"]
        if not isinstance(tasks, list) or len(tasks) > 100:
            raise ValueError("Invalid task page")
        for task in tasks:
            row = task_row(task)
            rows[row["id"]] = row
        if result.get("last_page") is True or len(tasks) < 100:
            return {"tasks": list(rows.values())}
    return {"tasks": list(rows.values()), "limited": True}


def query():
    try:
        with TOKEN_FILE.open() as file:
            token = file.read(256).strip()
        if not TOKEN_PATTERN.fullmatch(token):
            return {"error": "token"}
        workspace = WORKSPACE_FILE.read_text().strip()
        if not WORKSPACE_PATTERN.fullmatch(workspace):
            return {"error": "setup"}
        return {"workspace": workspace, **read_tasks(token, workspace)}
    except FileNotFoundError:
        return {"error": "setup"}
    except HTTPError as error:
        return {"error": {401: "token", 403: "access", 404: "access", 429: "limit"}.get(error.code, "network")}
    except (OSError, ValueError, KeyError, TypeError):
        return {"error": "network"}


def timeout(*_):
    raise TimeoutError()


if __name__ == "__main__":
    if sys.argv[1:] == ["setup"]:
        setup()
    elif not sys.argv[1:]:
        signal.signal(signal.SIGALRM, timeout)
        signal.alarm(30)
        print(json.dumps(query()))
    else:
        raise SystemExit("Usage: clickup.py [setup]")
