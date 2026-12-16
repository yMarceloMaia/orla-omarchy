"""Read the current user's open ClickUp tasks for the Orla dock."""
import getpass
import json
import os
import re
import signal
import sys
import tempfile
import time
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

TOKEN_FILE = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "orla/clickup-token"
WORKSPACE_FILE = TOKEN_FILE.with_name("clickup-workspace")
WORKSPACE_PATTERN = re.compile(r"[0-9]{1,20}")
TOKEN_PATTERN = re.compile(r"pk_[A-Za-z0-9_-]{1,250}")
TASK_PATTERN = re.compile(r"[A-Za-z0-9_-]{1,64}")
COLOR_PATTERN = re.compile(r"#[0-9A-Fa-f]{3,8}")
PAGE_LIMIT = 50
FOLLOW_PAGE_LIMIT = 8
FOLLOW_WINDOW = 14 * 24 * 3600 * 1000
COMMENT_LIMIT = 5
RESPONSE_LIMIT = 8 * 1024 * 1024
PRIORITIES = {"urgent": (1, "Urgente"), "high": (2, "Alta"), "normal": (3, "Normal"), "low": (4, "Baixa")}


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


def millis(value):
    return int(value) if re.fullmatch(r"[0-9]{1,13}", str(value)) else None


def color(value):
    return value if isinstance(value, str) and COLOR_PATTERN.fullmatch(value) else ""


def named(value, limit=80):
    return preview(value.get("name"), limit) if isinstance(value, dict) else ""


def priority(value):
    if not isinstance(value, dict) or value.get("priority") not in PRIORITIES:
        return None
    level, label = PRIORITIES[value["priority"]]
    return {"level": level, "label": label, "color": color(value.get("color"))}


def checklist(value):
    items = [item for group in value if isinstance(group, dict)
             for item in group.get("items") or [] if isinstance(item, dict)] if isinstance(value, list) else []
    return {"done": sum(item.get("resolved") is True for item in items), "total": len(items)} if items else None


def task_row(task, spaces=None):
    task_id = task["id"]
    if not isinstance(task_id, str) or not TASK_PATTERN.fullmatch(task_id):
        raise ValueError("Invalid task ID")
    status = task["status"]
    folder = task.get("folder")
    space = task.get("space")
    parent = task.get("parent")
    description = preview(task.get("text_content"), 300) or preview(task.get("description"), 300)
    return {
        "id": task_id,
        "name": task["name"][:240],
        "status": status["status"][:64],
        "statusColor": color(status.get("color")),
        "statusType": status.get("type") if status.get("type") in ("open", "custom", "done", "closed") else "custom",
        "priority": priority(task.get("priority")),
        "tags": [{"name": preview(tag["name"], 40), "color": color(tag.get("tag_bg"))}
                 for tag in (task.get("tags") or [])[:8] if isinstance(tag, dict) and isinstance(tag.get("name"), str)],
        "space": (spaces or {}).get(space.get("id"), "") if isinstance(space, dict) else "",
        "folder": "" if not isinstance(folder, dict) or folder.get("hidden") else named(folder),
        "list": named(task.get("list")),
        "description": description,
        "reference": preview(task.get("custom_id"), 32) or task_id,
        "parent": parent if isinstance(parent, str) and TASK_PATTERN.fullmatch(parent) else "",
        "parentName": "",
        "checklist": checklist(task.get("checklists")),
        "due": millis(task.get("due_date")),
        "start": millis(task.get("start_date")),
        "estimate": millis(task.get("time_estimate")),
        "spent": millis(task.get("time_spent")),
        "updated": millis(task.get("date_updated")),
    }


def people(value):
    return {person.get("id") for person in value if isinstance(person, dict)} if isinstance(value, list) else set()


def read_spaces(token, workspace):
    try:
        spaces = fetch(token, f"team/{workspace}/space", {"archived": "false"})["spaces"]
        return {space["id"]: preview(space["name"], 80) for space in spaces
                if isinstance(space, dict) and isinstance(space.get("id"), str)}
    except (HTTPError, OSError, ValueError, KeyError, TypeError):
        return {}


def read_pages(token, workspace, params, limit):
    for page in range(limit):
        result = fetch(token, f"team/{workspace}/task", {**params, "page": page})
        tasks = result["tasks"]
        if not isinstance(tasks, list) or len(tasks) > 100:
            raise ValueError("Invalid task page")
        yield from tasks
        if result.get("last_page") is True or len(tasks) < 100:
            return
    yield None


def name_parents(rows):
    names = {row["id"]: row["name"] for row in rows}
    for row in rows:
        row["parentName"] = names.get(row["parent"], "")
    return rows


def current_user(token):
    user_id = fetch(token, "user")["user"]["id"]
    if type(user_id) is not int or user_id <= 0:
        raise ValueError("Invalid user ID")
    return user_id


def read_tasks(token, workspace):
    user_id = current_user(token)
    spaces = read_spaces(token, workspace)
    rows, limited = {}, False
    params = {"include_closed": "false", "subtasks": "true", "assignees[]": user_id, "order_by": "due_date"}
    for task in read_pages(token, workspace, params, PAGE_LIMIT):
        if task is None:
            limited = True
            break
        row = task_row(task, spaces)
        rows[row["id"]] = row
    result = {"tasks": name_parents(list(rows.values()))}
    if limited:
        result["limited"] = True
    return result


def read_following(token, workspace, now=None):
    """Open tasks the user created or watches, not assigned to them, updated recently."""
    user_id = current_user(token)
    spaces = read_spaces(token, workspace)
    since = (now if now is not None else int(time.time() * 1000)) - FOLLOW_WINDOW
    params = {"include_closed": "false", "subtasks": "true", "order_by": "updated", "date_updated_gt": since}
    rows, limited = {}, False
    for task in read_pages(token, workspace, params, FOLLOW_PAGE_LIMIT):
        if task is None:
            limited = True
            break
        if user_id in people(task.get("assignees")):
            continue
        created = isinstance(task.get("creator"), dict) and task["creator"].get("id") == user_id
        if created or user_id in people(task.get("watchers")):
            row = task_row(task, spaces)
            row["reason"] = "Criada por você" if created else "Observando"
            rows[row["id"]] = row
    result = {"following": name_parents(list(rows.values()))}
    if limited:
        result["followingLimited"] = True
    return result


def comment_row(comment):
    user = comment.get("user") if isinstance(comment.get("user"), dict) else {}
    return {
        "author": preview(user.get("username"), 60) or "Alguém",
        "text": preview(comment.get("comment_text"), 400),
        "date": millis(comment.get("date")),
        "replies": comment.get("reply_count") if type(comment.get("reply_count")) is int else 0,
    }


def read_details(token, task_id):
    comments = fetch(token, f"task/{task_id}/comment")["comments"]
    if not isinstance(comments, list):
        raise ValueError("Invalid comments")
    rows = sorted((comment_row(c) for c in comments if isinstance(c, dict)),
                  key=lambda row: row["date"] or 0, reverse=True)
    details = {"id": task_id, "comments": rows[:COMMENT_LIMIT], "commentCount": len(rows),
               "moreComments": len(rows) >= 25}
    try:
        current = fetch(token, f"task/{task_id}/time_in_status")["current_status"]["total_time"]
        details["statusSince"] = millis(current.get("since"))
        details["statusMinutes"] = current["by_minute"] if type(current.get("by_minute")) is int else None
    except (HTTPError, ValueError, KeyError, TypeError):
        pass
    return details


def credentials():
    with TOKEN_FILE.open() as file:
        token = file.read(256).strip()
    if not TOKEN_PATTERN.fullmatch(token):
        return None, None
    workspace = WORKSPACE_FILE.read_text().strip()
    return token, workspace


def guarded(read):
    try:
        token, workspace = credentials()
        if token is None:
            return {"error": "token"}
        if not WORKSPACE_PATTERN.fullmatch(workspace):
            return {"error": "setup"}
        return read(token, workspace)
    except FileNotFoundError:
        return {"error": "setup"}
    except HTTPError as error:
        return {"error": {401: "token", 403: "access", 404: "access", 429: "limit"}.get(error.code, "network")}
    except (OSError, ValueError, KeyError, TypeError):
        return {"error": "network"}


def query():
    return guarded(lambda token, workspace: {"workspace": workspace, **read_tasks(token, workspace)})


def following():
    return guarded(read_following)


def details(task_id):
    if not TASK_PATTERN.fullmatch(task_id):
        return {"id": "", "error": "network"}
    return {"id": task_id, **guarded(lambda token, _: read_details(token, task_id))}


def timeout(*_):
    raise TimeoutError()


if __name__ == "__main__":
    if sys.argv[1:] == ["setup"]:
        setup()
    elif not sys.argv[1:] or sys.argv[1:] == ["following"] or (len(sys.argv) == 3 and sys.argv[1] == "details"):
        signal.signal(signal.SIGALRM, timeout)
        signal.alarm(30)
        print(json.dumps(query() if not sys.argv[1:] else following() if sys.argv[1] == "following"
                         else details(sys.argv[2])))
    else:
        raise SystemExit("Usage: clickup.py [setup | following | details TASK_ID]")
