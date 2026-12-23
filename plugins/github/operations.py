"""One on-demand GitHub panel request per process. Read requests from stdin."""
from functools import partial
import json
import os
import re
import sqlite3
import subprocess
import sys
from datetime import datetime
from urllib.parse import quote

from pushes import REPO, git, projects, repository


class RequestError(Exception):
    pass


def authenticated_api():
    # Pin the account for this request even if gh auth switch runs mid-operation.
    env = os.environ.copy()
    env.pop("GH_DEBUG", None)
    token = env.get("GH_TOKEN") or env.pop("GITHUB_TOKEN", None)
    if not token:
        result = subprocess.run(["gh", "auth", "token", "--hostname", "github.com"],
                                env=env.copy(), capture_output=True, text=True, timeout=18)
        token = result.stdout.strip() if result.returncode == 0 else ""
    if not token.strip():
        raise RequestError("GitHub credential unavailable. Check gh login.")
    env["GH_TOKEN"] = token
    return partial(call_api, env)


def call_api(env, path, method="GET", payload=None):
    command = ["gh", "api", "--hostname", "github.com", "--method", method, path]
    if payload is not None:
        command.extend(["--input", "-"])
    result = subprocess.run(command, env=env, input=json.dumps(payload) if payload is not None else "",
                            capture_output=True, text=True, timeout=18)
    if result.returncode:
        error = result.stderr.lower()
        if "rate limit" in error:
            raise RequestError("GitHub rate limit reached. Try again later.")
        if "403" in error or "404" in error:
            raise RequestError("Resource unavailable. Check the repository and your GitHub permissions.")
        if "422" in error or "409" in error:
            raise RequestError("GitHub rejected the request. Check the fields and refresh the item.")
        raise RequestError("GitHub request failed. Check your connection and gh login.")
    return json.loads(result.stdout) if result.stdout.strip() else {}


def allowed(repo, excluded):
    return (REPO.fullmatch(repo) and repo.split("/")[1] not in (".", "..")
            and repo.split("/")[0].lower() != excluded.lower())


def local_projects(excluded):
    rows = []
    for root in projects():
        if not (root / ".git").exists():
            continue
        try:
            remotes = git(root, "remote").splitlines()
            for remote in sorted(remotes, key=lambda name: name != "origin"):
                repo = repository(git(root, "remote", "get-url", "--", remote))
                if repo:
                    break
            else:
                continue
            if not allowed(repo, excluded):
                continue
            status = git(root, "--no-optional-locks", "-c", "core.fsmonitor=false", "status",
                         "--porcelain=v2", "--branch", "--untracked-files=normal").splitlines()
            info = {line.split(" ")[1]: line.split(" ", 2)[2] for line in status if line.startswith("# branch.")}
            if "branch.head" not in info:
                continue
            branch = info["branch.head"]
            ab = info.get("branch.ab")
            rows.append(dict(repo=repo, title=root.name, branch=branch, tracking=ab,
                             changed=sum(not line.startswith("# ") for line in status),
                             url=f"https://github.com/{repo}"))
        except (OSError, subprocess.SubprocessError, UnicodeError):
            continue
    return rows


def workflows(api, path, branch):
    query = "?per_page=20" + ("&branch=" + quote(branch, safe="") if branch else "")
    rows = []
    for run in api(path + "/actions/runs" + query)["workflow_runs"]:
        duration = ""
        if run["status"] == "completed" and run.get("run_started_at"):
            seconds = int((datetime.fromisoformat(run["updated_at"]) -
                           datetime.fromisoformat(run["run_started_at"])).total_seconds())
            duration = "%dm %02ds" % divmod(max(seconds, 0), 60)
        rows.append(dict(id=str(run["id"]), title=run["name"] or run["display_title"],
                         branch=run["head_branch"], url=run["html_url"], duration=duration,
                         status=run["conclusion"] or run["status"], updated=run["updated_at"]))
    return rows


def overview(api, path):
    repo = api(path)
    releases = api(path + "/releases?per_page=5")
    release = next((r for r in releases if not r["draft"] and not r["prerelease"]), None)
    return dict(stars=repo["stargazers_count"], forks=repo["forks_count"], open=repo["open_issues_count"],
                pushed=repo["pushed_at"], url=repo["html_url"], branch=repo["default_branch"],
                release=release["tag_name"] if release else "", releaseUrl=release["html_url"] if release else "")


def request(data):
    op = data["op"]
    excluded = data.get("excluded", "")
    if op == "local":
        return dict(rows=local_projects(excluded))
    repo = data["repo"]
    if not allowed(repo, excluded):
        raise RequestError("Use owner/repository and check your organization filter.")
    path = "repos/" + repo
    api = authenticated_api()
    if api("user")["login"] != data["login"]:
        raise RequestError("GitHub account changed. Refresh before continuing.")
    if op == "repo":
        return overview(api, path)
    if op == "traffic":
        return {metric: api(path + "/traffic/" + metric)["count"] for metric in ("views", "clones")}
    if op == "actions":
        return dict(rows=workflows(api, path, data.get("branch", "")))
    if op == "create":
        title = data["title"].strip()
        if not title:
            raise RequestError("Enter an issue title.")
        result = api(path + "/issues", "POST", dict(title=title, body=data.get("body", "")))
        return dict(message="Issue created", url=result["html_url"])

    number = str(data["id"])
    if not re.fullmatch("[1-9][0-9]*", number):
        raise RequestError("Select a valid item.")
    run = path + "/actions/runs/" + number
    issue = path + "/issues/" + number
    if op == "jobs":
        return dict(rows=[dict(title=j["name"], url=j["html_url"], status=j["conclusion"] or j["status"])
                          for j in api(run + "/jobs?per_page=100")["jobs"]])
    if op in ("read", "done"):
        thread = "notifications/threads/" + number
        if api(thread)["repository"]["full_name"].lower() != repo.lower():
            raise RequestError("This notification changed. Refresh the inbox.")
        api(thread, "PATCH" if op == "read" else "DELETE")
    elif op == "comment":
        if not data["body"].strip():
            raise RequestError("Write a comment first.")
        result = api(issue + "/comments", "POST", dict(body=data["body"]))
        return dict(message="Comment posted", url=result["html_url"])
    elif op == "close":
        api(issue, "PATCH", dict(state="closed"))
    elif op in ("rerun", "cancel"):
        api(run + ("/rerun-failed-jobs" if op == "rerun" else "/cancel"), "POST")
    else:
        raise RequestError("Unknown GitHub action.")
    return dict(message={"read": "Marked as read", "done": "Marked as done", "close": "Issue closed",
                         "rerun": "Rerun requested", "cancel": "Cancellation requested"}[op])


if __name__ == "__main__":
    try:
        response = request(json.loads(sys.stdin.readline()))
    except RequestError as error:
        response = dict(error=str(error))
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError, sqlite3.Error):
        response = dict(error="Request incomplete. Check GitHub before retrying.")
    print(json.dumps(response))
