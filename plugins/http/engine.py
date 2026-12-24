#!/usr/bin/env python3
"""The HTTP client's engine. One job per process: a JSON line on stdin, JSON events on stdout, nothing left running."""
import difflib
import json
import sys
import time
import uuid

sys.dont_write_bytecode = True

import checks
import curl
import exchange
import oauth
import scripts
import storage
import transfer
from resolve import SENSITIVE, WRITES, Context, RequestError, prepare, rows

SNAPSHOT = 256 * 1024
COMPARE_LINES = 20000


def emit(event):
    sys.stdout.write(json.dumps(event, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def failed(message, **more):
    return dict(type="response", status=0, reason="", error=message, headers=[], cookies=[], redirects=[], time=0, size=0, text="", tests=[], logs=[], saved=[], warnings=[], sent=None) | more


def is_write(request):
    if request.get("kind") == "graphql":
        text = (request.get("body") or {}).get("text") or ""
        return "mutation" in text
    return request.get("kind") not in ("ws", "sse") and str(request.get("method") or "GET").upper() in WRITES


def guarded(job):
    return bool((job.get("environment") or {}).get("guard")) and not job.get("confirmed")


def apply_sets(context, sets):
    """Values a script or an extraction produced, seen by the rest of this run at once."""
    saved = []
    for item in sets:
        if item.get("scope") == "local":
            context.local[item["name"]] = item["value"]
        elif item.get("scope"):
            level = dict(workspace=context.job.get("workspace"), environment=context.job.get("environment"),
                         collection=(context.job.get("chain") or [None])[0]).get(item["scope"])
            scope = item["scope"] if level else "workspace"
            level = level or context.job["workspace"]
            held = next((row for row in rows(level.get("variables")) if row["name"].strip() == item["name"]), None)
            value = item["value"]
            secret = item.get("secret", bool(held and held.get("secret")) or bool(SENSITIVE.search(item["name"])))
            if value is None:
                level["variables"] = [row for row in level.get("variables") or [] if row is not held]
                saved.append(dict(scope=scope, name=item["name"], value=None))
                continue
            if secret:
                context.hide(value)
                if held and context.literal(held.get("value", "")) == value:
                    continue
                value = context.vault.put(value)[0]
            if held:
                held.update(value=value, secret=secret)
            else:
                level.setdefault("variables", []).append(dict(name=item["name"], value=value, secret=secret, enabled=True))
            saved.append(dict(scope=scope, name=item["name"], value=value, secret=secret))
    context.reload()
    return saved


def run_script(context, phase, report, response=None):
    code = context.request.get(phase) or ""
    if not code.strip() or not context.request.get("scripts"):
        return True
    result = scripts.run(code, phase, context, response)
    report["logs"] += [dict(log, text=context.mask(log["text"])) for log in result["logs"]]
    report["tests"] += [dict(test, detail=context.mask(test["detail"])) for test in result["tests"]]
    request = context.request
    if phase == "pre":
        for item in result["sets"]:
            if "header" in item:
                name = item["header"]
                request["headers"] = [row for row in request.get("headers") or [] if str(row.get("name", "")).lower() != name.lower()]
                if item["value"] is not None:
                    request["headers"].append(dict(name=name, value=item["value"], enabled=True))
        changed = result["request"]
        request["method"], request["url"] = changed["method"], changed["url"]
        if changed["body"] is not None and (request.get("body") or {}).get("text") != changed["body"]:
            request["body"] = {"type": "json"} | (request.get("body") or {}) | {"text": changed["body"]}
    report["saved"] += apply_sets(context, [item for item in result["sets"] if "scope" in item])
    if result["error"]:
        report["logs"].append(dict(level="error", text=("Pre-request" if phase == "pre" else "Post-response") + " script: " + context.mask(result["error"])))
        return False
    return True


def snapshot(request):
    copy = json.loads(json.dumps(request))
    body = copy.get("body") or {}
    if len(body.get("text") or "") > SNAPSHOT:
        body["text"], copy["bodyOmitted"] = "", True
    return copy


def execute(job, vault, stream=None):
    """Run one request from script to assertions and return the response event."""
    stream = stream or emit
    run = storage.safe(job.get("run") or uuid.uuid4().hex)
    original = snapshot(job["request"])
    context = Context(job, vault)
    report = dict(tests=[], logs=[], saved=[], warnings=[])
    workspace = storage.safe(job["workspace"]["id"])
    started = time.time()
    sent, response = None, None
    try:
        if not run_script(context, "pre", report):
            raise RequestError("The pre-request script failed, so nothing was sent.")
        auth = context.auth()
        token = oauth.token(context, auth, run, stream) if auth.get("type") == "oauth2" else None
        prepared = prepare(context, token)
        report["warnings"] += prepared["warnings"]
        shown = [[name, context.mask_header(name, value)] for name, value in prepared["headers"] if value]
        body = prepared["payload"].decode("utf-8", "replace")[:65536] if prepared["body"] == "data" else ""
        sent = dict(method=prepared["method"], url=context.mask_url(prepared["url"]), headers=shown, body=context.mask(body))
        stream(dict(type="sent", **sent))
        if prepared["kind"] == "ws":
            response = failed("", sent=sent) | transfer.websocket(prepared, workspace, stream)
        else:
            response = transfer.send(prepared, run, workspace, stream)
            text, more = transfer.text_of(response)
            response |= dict(type="response", text=text or "", binary=text is None, more=more, sent=sent)
            response["error"] = context.mask(response["error"])
            response["url"] = context.mask_url(response["url"] or "")
            for hop in response["redirects"]:
                hop["url"] = context.mask_url(hop["url"])
            if not response["error"]:
                whole = text
                if more and text is not None and (context.request.get("assertions") or context.request.get("extract")):
                    whole, _ = transfer.text_of(response, 16 * 1024 * 1024)
                answer = checks.Answer(response, whole)
                values, problems = checks.extract(context, answer)
                report["saved"] += apply_sets(context, values)
                report["warnings"] += problems
                report["tests"] += checks.assertions(context, answer)
                run_script(context, "post", report, dict(status=response["status"], reason=response["reason"], time=response["time"],
                                                         size=response["size"], headers=response["headers"], text=text))
    except RequestError as error:
        response = failed(context.mask(str(error)), sent=sent)
    except curl.CurlError as error:
        response = failed(context.mask(str(error)), sent=sent, errorCode=error.code)
    response |= report | dict(run=run, at=int(started * 1000))
    limit = int(job.get("historyLimit", 200))
    if sent and job.get("record", True):
        passed = sum(test["ok"] for test in report["tests"])
        storage.history_add(workspace, dict(
            id=run, at=response["at"], method=sent["method"], kind=job["request"].get("kind") or "http", url=sent["url"], name=original.get("name", ""), requestId=original.get("id", ""),
            environment=(job.get("environment") or {}).get("name", ""), environmentId=(job.get("environment") or {}).get("id", ""),
            status=response["status"], ms=round(response["time"]), size=response["size"], error=response["error"].split("\n")[0], mime=response.get("mime", ""),
            passed=passed, failed=len(report["tests"]) - passed, request=original), limit, int(job.get("historyMb", 20)) * 1024 * 1024)
        storage.prune_bodies()
    return response


def run_one(job, vault):
    if guarded(job) and is_write(job["request"]):
        return dict(type="confirm", method=job["request"].get("method", "GET"), environment=job["environment"].get("name", ""), count=1)
    return execute(job, vault)


def run_many(job, vault):
    """Run requests in order in one process, carrying variables and cookies from one to the next."""
    steps = job["steps"]
    writes = sum(is_write(step["request"]) for step in steps)
    if guarded(job) and writes:
        return dict(type="confirm", method="", environment=job["environment"].get("name", ""), count=writes)
    done, good = 0, 0
    shared = {}
    for index, step in enumerate(steps):
        if transfer.cancelled:
            break
        # Folders appear in several chains: use one copy, so a saved variable reaches every later step.
        chain = [shared.setdefault(level.get("id", ""), level) for level in step.get("chain", [])]
        emit(dict(type="step", index=index, state="running"))
        quiet = lambda event: None
        result = execute(job | dict(request=step["request"], chain=chain, run=uuid.uuid4().hex), vault, quiet)
        failures = [test for test in result["tests"] if not test["ok"]]
        ok = not result["error"] and not failures and (bool(result["tests"]) or 200 <= result["status"] < 400)
        done, good = done + 1, good + ok
        emit(dict(type="step", index=index, state="passed" if ok else "failed", status=result["status"], ms=round(result["time"]), size=result["size"], run=result["run"],
                  error=result["error"].split("\n")[0], tests=result["tests"], saved=result["saved"], warnings=result["warnings"], collection=chain[0].get("id") if chain else ""))
        if not ok and job.get("stopOnFailure"):
            break
        if job.get("delay") and index < len(steps) - 1:
            time.sleep(min(60, job["delay"] / 1000))
    return dict(type="finished", done=done, passed=good, total=len(steps))


def lines_for_diff(run):
    path = storage.body_path(run)
    if not path.exists():
        raise ValueError("That response is no longer stored. Send the request again.")
    if path.stat().st_size > 5 * 1024 * 1024:
        raise ValueError("Responses over 5 MB cannot be compared here.")
    text = path.read_bytes().decode("utf-8", "replace")
    try:
        text = json.dumps(json.loads(text), indent=2, ensure_ascii=False, sort_keys=True)
    except ValueError:
        pass
    return text.splitlines()


def compare(job):
    left, right = lines_for_diff(job["left"]), lines_for_diff(job["right"])
    if max(len(left), len(right)) > COMPARE_LINES:
        raise ValueError(f"Responses over {COMPARE_LINES} lines cannot be compared here.")
    lines = [dict(kind=line[0] if line[0] in "+-@" else " ", text=line[1:] if line[0] != "@" else line)
             for line in list(difflib.unified_diff(left, right, lineterm="", n=3))[2:]]
    return dict(lines=lines[:5000], added=sum(line["kind"] == "+" for line in lines), removed=sum(line["kind"] == "-" for line in lines))


def get_token(job, vault):
    context = Context(job, vault)
    try:
        auth = context.auth()
        oauth.token(context, auth, uuid.uuid4().hex, emit, fresh=True)
        expires = oauth.held(context, auth).get("expires", 0)
        return dict(message="Token saved." + (" Valid until " + time.strftime("%H:%M", time.localtime(expires)) + "." if expires else ""))
    except RequestError as error:
        raise ValueError(context.mask(str(error))) from None


def history(job):
    workspace, op = storage.safe(job["workspaceId"]), job.get("op", "list")
    if op == "get":
        row = next((row for row in storage.history_rows(workspace) if row["id"] == job["id"]), None)
        if not row:
            raise ValueError("This entry is no longer in the history.")
        return dict(entry=row)
    if op in ("delete", "clear"):
        storage.Vault().collect(storage.history_delete(workspace, None if op == "clear" else set(job["ids"])))
    return dict(rows=storage.history_list(workspace, int(job.get("limit", 200))))


def cookies(job):
    workspace, op = storage.safe(job["workspaceId"]), job.get("op", "list")
    if op == "clear":
        storage.write(storage.cookie_path(workspace), "")
    elif op in ("set", "remove"):
        storage.cookie_change(workspace, job["cookie"], op == "remove")
    return dict(rows=storage.cookies_list(workspace))


def save_body(job):
    source = storage.body_path(job["run"])
    if not source.exists():
        raise ValueError("This response is no longer stored. Send the request again.")
    target = exchange.choose_save(job.get("name") or "response")
    if not target:
        return dict(message="")
    with source.open("rb") as left, open(target, "wb") as right:
        while chunk := left.read(1 << 20):
            right.write(chunk)
    return dict(message="Saved to " + target.name)


def main():
    transfer.die_with_parent()
    job = json.loads(sys.stdin.buffer.readline())
    vault = storage.Vault(job.pop("pendingSecrets", None))
    action = job["action"]
    if action in ("run", "runner", "token"):
        transfer.watch_for_cancel()
    actions = dict(
        run=lambda: run_one(job, vault), runner=lambda: run_many(job, vault), token=lambda: get_token(job, vault),
        history=lambda: history(job), cookies=lambda: cookies(job), compare=lambda: compare(job), save=lambda: save_body(job),
        secret=lambda: dict(keyring=vault.put(job["value"], job["id"])[1]), reveal=lambda: dict(value=vault.get(job["id"]) or ""),
        collect=lambda: dict(gone=len(vault.collect(job["ids"]))),
        forget=lambda: dict(gone=len(vault.collect(storage.forget_workspace(job["workspaceId"])))),
        pick=lambda: dict(path=exchange.choose_open(job.get("title") or "Choose a file") or ""),
        curl=lambda: dict(text=exchange.to_curl(Context(job, vault), bool(job.get("credentials")))),
        **{"import": lambda: exchange.load(job, vault), "export": lambda: exchange.save(job, vault)},
        tools=lambda: dict(scripts=scripts.available(), websocket=curl.version() >= (8, 11, 0)))
    try:
        result = actions[action]()
    except (ValueError, curl.CurlError) as error:
        result = dict(error=str(error))
    except OSError as error:
        result = dict(error=error.strerror or "A file could not be read or written.")
    emit(result if "type" in result else dict(type="result") | result)


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        pass
    except Exception as error:
        # Name the kind of failure only: a traceback could carry a credential into the shell's log.
        emit(dict(type="failed", error=f"The HTTP engine failed ({type(error).__name__})."))
        sys.exit(1)
