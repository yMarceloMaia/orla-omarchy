"""Bring requests in from cURL, Postman, Insomnia and OpenAPI, and take them out again."""
import json
import re
import shlex
import shutil
import subprocess
import uuid
from pathlib import Path
from urllib.parse import parse_qsl, urlsplit

import storage
import transfer
from resolve import DEFAULTS, REF, SCHEME, SENSITIVE, TEMPLATE, prepare, seal, split_query, strip_refs

LIMIT = 30 * 1024 * 1024
SECRET_KEYS = ("token", "password", "value", "clientSecret")


def new(node, name, parent="", /, **more):
    return dict(id=uuid.uuid4().hex[:16], type=node, name=str(name or "Untitled")[:200], parent=parent) | more


def request(name, parent="", **more):
    return new("request", name, parent, kind="http", method="GET", url="", params=[], pathParams=[], headers=[], auth={"type": "inherit"},
               body={"type": "none"}, settings={}, assertions=[], extract=[], pre="", post="", scripts=False) | more


def pair(name, value="", enabled=True, **more):
    return dict(name=str(name or ""), value=value if isinstance(value, str) else "" if value is None else json.dumps(value, ensure_ascii=False), enabled=bool(enabled)) | more


# Files

def dialog(*args):
    if not shutil.which("zenity"):
        raise ValueError("Choosing files needs Zenity. Paste the content instead.")
    result = subprocess.run(["zenity", "--file-selection", *args], capture_output=True, text=True)
    return Path(result.stdout.rstrip("\n")) if result.returncode == 0 and result.stdout.strip() else None


def choose_open(title):
    path = dialog("--title=" + title)
    return str(path) if path else None


def choose_save(name):
    name = re.sub(r"[^\w. -]+", "-", name).strip(" .-") or "export"
    return dialog("--save", "--confirm-overwrite", "--title=Save", "--filename=" + str(Path.home() / name))


# cURL. The command is only ever parsed, never run.

WITH_VALUE = {"-X": "method", "--request": "method", "-H": "header", "--header": "header", "-d": "data", "--data": "data", "--data-ascii": "data", "--data-raw": "raw",
              "--data-binary": "binary", "--data-urlencode": "urlencode", "--json": "json", "-F": "form", "--form": "form", "--form-string": "formstring",
              "-u": "user", "--user": "user", "-b": "cookie", "--cookie": "cookie", "-A": "agent", "--user-agent": "agent", "-e": "referer", "--referer": "referer",
              "-x": "proxy", "--proxy": "proxy", "--noproxy": "noproxy", "-m": "maxtime", "--max-time": "maxtime", "--connect-timeout": "connect", "-E": "cert", "--cert": "cert",
              "--key": "key", "--pass": "pass", "--cacert": "cacert", "--url": "url", "-T": "upload", "--upload-file": "upload", "--oauth2-bearer": "bearer", "--max-redirs": "redirs"}
FLAGS = {"-k": "insecure", "--insecure": "insecure", "-L": "location", "--location": "location", "-I": "head", "--head": "head", "-G": "get", "--get": "get", "--digest": "digest"}
IGNORED_VALUE = {"-o", "--output", "-w", "--write-out", "-c", "--cookie-jar", "--retry", "--retry-delay", "--retry-max-time", "--resolve", "--ciphers", "--limit-rate", "-D", "--dump-header",
                 "--stderr", "-K", "--config", "--interface", "--cert-type", "--key-type", "--tls-max", "--trace", "--trace-ascii", "-r", "--range", "-y", "-Y", "-z", "--max-filesize", "-U", "--proxy-user"}


def shell_words(text):
    """Split like a POSIX shell, including the $'…' strings browsers produce. Nothing is expanded."""
    # A single-line field turns the breaks of a pasted command into spaces or line separators.
    text = re.sub(r"\\(\r?\n|\u2028|\u2029| +(?=-))", " ", text.strip())
    escapes = {"n": "\n", "t": "\t", "r": "\r", "\\": "\\", "'": "'", '"': '"', "a": "\a", "b": "\b", "0": "\0"}

    def ansi(match):
        body = re.sub(r"\\(?:u([0-9a-fA-F]{4})|x([0-9a-fA-F]{1,2})|(.))", lambda m: chr(int(m[1] or m[2], 16)) if m[1] or m[2] else escapes.get(m[3], "\\" + m[3]), match[1], flags=re.S)
        return shlex.quote(body)
    text = re.sub(r"(?<![\w'\"])\$'((?:[^'\\]|\\.)*)'", ansi, text, flags=re.S)
    try:
        return shlex.split(text)
    except ValueError:
        raise ValueError("This cURL command has an unclosed quote.") from None


def from_curl(text):
    words = shell_words(re.sub(r"^\s*\$\s+", "", text))
    if not words or Path(words[0]).name != "curl":
        raise ValueError("This is not a cURL command.")
    got, flags, urls, ignored = {}, set(), [], []
    queue = words[1:]
    while queue:
        word = queue.pop(0)
        if word in (";", "|", "||", "&&", "&", ">", ">>", "2>", "2>&1"):
            break
        name, value = word, None
        if word.startswith("--") and "=" in word and word.split("=")[0] in WITH_VALUE:
            name, _, value = word.partition("=")
        elif re.match(r"-[A-Za-z].", word) and not word.startswith("--"):
            # Short options may be glued together or to their value: -sSL, -XPOST.
            name, rest = word[:2], word[2:]
            if name in WITH_VALUE or name in IGNORED_VALUE:
                value = rest
            else:
                queue.insert(0, "-" + rest)
        if name in WITH_VALUE or name in IGNORED_VALUE:
            if value is None:
                if not queue:
                    raise ValueError(f"The option {name} has no value.")
                value = queue.pop(0)
            if name in WITH_VALUE:
                got.setdefault(WITH_VALUE[name], []).append((WITH_VALUE[name], value))
                if WITH_VALUE[name] in ("data", "raw", "binary", "urlencode", "json"):
                    got.setdefault("payload", []).append((WITH_VALUE[name], value))
            else:
                ignored.append(name)
        elif name in FLAGS:
            flags.add(FLAGS[name])
        elif not word.startswith("-"):
            urls.append(word)
    last = lambda key: got[key][-1][1] if key in got else None
    url = last("url") or (urls[0] if urls else "")
    if not url:
        raise ValueError("This cURL command has no URL.")
    if not SCHEME.match(url) and not url.startswith("{{"):
        url = "http://" + url
    url, params = split_query(url)
    headers = []
    for _, line in got.get("header", []):
        name, colon, value = line.partition(":")
        if colon and name.strip():
            headers.append(pair(name.strip(), value.strip()))
    for key, name in (("agent", "User-Agent"), ("referer", "Referer")):
        if last(key):
            headers.append(pair(name, last(key)))
    find = lambda name: next((row for row in headers if row["name"].lower() == name), None)
    if last("cookie"):
        if "=" in last("cookie"):
            headers.append(pair("Cookie", last("cookie")))
        else:
            ignored.append("--cookie FILE")
    auth, body, method = {"type": "inherit"}, {"type": "none"}, None
    bearer, authorization = last("bearer"), find("authorization")
    if last("user") is not None:
        user, _, password = last("user").partition(":")
        auth = dict(type="digest" if "digest" in flags else "basic", username=user, password=password)
    elif bearer:
        auth = dict(type="bearer", token=bearer)
    elif authorization and authorization["value"].lower().startswith("bearer "):
        auth = dict(type="bearer", token=authorization["value"][7:].strip())
        headers.remove(authorization)
    if "payload" in got:
        method = "POST"
        payload = got["payload"]
        content = (find("content-type") or {}).get("value", "").lower()
        kinds = {kind for kind, _ in payload}
        files = [value[1:] for kind, value in payload if kind in ("data", "binary", "json") and value.startswith("@")]
        if "get" in flags:
            method = "GET"
            params += [pair(name, value) for _, text in payload for name, value in parse_qsl(text, keep_blank_values=True)]
        elif files:
            body = dict(type="binary", file=files[0])
        elif "json" in kinds or "json" in content:
            body = dict(type="json", text="".join(value for _, value in payload))
            if "json" in kinds and not find("accept"):
                headers.append(pair("Accept", "application/json"))
        elif "xml" in content or "html" in content or content.startswith("text/"):
            body = dict(type="xml" if "xml" in content else "html" if "html" in content else "text", text="&".join(value for _, value in payload))
        else:
            fields = []
            for kind, text in payload:
                if kind == "urlencode":
                    name, equals, value = text.partition("=")
                    fields.append(pair(name, value) if equals else pair(text))
                else:
                    fields += [pair(name, value) for name, value in parse_qsl(text, keep_blank_values=True)]
            joined = "&".join(value for _, value in payload)
            if content and "urlencoded" not in content or not fields or joined.lstrip()[:1] in ("{", "["):
                try:
                    json.loads(joined)
                    body = dict(type="json", text=joined)
                except ValueError:
                    body = dict(type="text", text=joined)
            else:
                body = dict(type="form", fields=fields)
    elif "form" in got or "formstring" in got:
        method, fields = "POST", []
        for kind, text in got.get("form", []) + got.get("formstring", []):
            name, _, value = text.partition("=")
            if kind == "form" and value[:1] in "@<" and value:
                path, *options = value[1:].split(";")
                mime = next((option[5:] for option in options if option.startswith("type=")), "")
                fields.append(pair(name, path.strip('"'), file=True, contentType=mime))
            else:
                fields.append(pair(name, value))
        body = dict(type="multipart", fields=fields)
        headers[:] = [row for row in headers if not (row["name"].lower() == "content-type" and "multipart" in row["value"].lower())]
    elif "upload" in got:
        method, body = "PUT", dict(type="binary", file=last("upload"))
    if "head" in flags:
        method = "HEAD"
    settings = {}
    if "insecure" in flags:
        settings["verifyTls"] = False
    settings["followRedirects"] = "location" in flags
    for key, name in (("proxy", "proxy"), ("noproxy", "noProxy"), ("cert", "certFile"), ("key", "keyFile"), ("cacert", "caFile"), ("pass", "keyPassword")):
        if last(key):
            settings[name] = last(key)
    for key, name in (("maxtime", "timeout"), ("connect", "connectTimeout")):
        try:
            if last(key):
                settings[name] = int(float(last(key)) * 1000)
        except ValueError:
            pass
    if (last("redirs") or "").isdigit():
        settings["maxRedirects"] = int(last("redirs"))
    parts = urlsplit(url)
    result = request((parts.path.rstrip("/") or parts.netloc or url)[-80:], method=(last("method") or method or "GET").upper(), url=url, params=params, headers=headers, auth=auth, body=body, settings=settings)
    if scheme_kind := {"ws": "ws", "wss": "ws"}.get(parts.scheme):
        result["kind"] = scheme_kind
    return result, ignored


def to_curl(context, credentials=False):
    """A command for a terminal. Without credentials, every secret becomes a placeholder."""
    for level in context.levels:
        auth = level.get("auth") or {}
        if auth.get("type") == "oauth2":
            level["auth"] = dict(type="bearer", token="<access-token>")
    prepared = prepare(context)
    hide = (lambda text: text) if credentials else lambda text: context.mask(text).replace("••••••", "<secret>")
    url = prepared["url"] if credentials else context.mask_url(prepared["url"]).replace("••••••", "<secret>")
    words = [["curl"]]
    if prepared["method"] == "HEAD":
        words.append(["--head"])
    elif prepared["method"] != ("GET" if prepared["body"] == "none" else "POST"):
        words.append(["--request", prepared["method"]])
    words.append(["--url", url])
    for name, value in prepared["headers"]:
        if (name, value) != ("User-Agent", "orla-http/1"):
            shown = value if credentials else context.mask_header(name, value).replace("••••••", "<secret>")
            words.append(["--header", f"{name}: {shown}" if shown else name + ";"])
    if prepared.get("digest"):
        words += [["--digest"], ["--user", hide(prepared["digest"])]]
    if prepared["body"] == "data":
        words.append(["--data-raw", hide(prepared["payload"].decode("utf-8", "replace"))])
    elif prepared["body"] == "file":
        words.append(["--data-binary", "@" + prepared["payload"]])
    elif prepared["body"] == "multipart":
        for part in prepared["payload"]:
            if part.get("file"):
                words.append(["--form", f"{part['name']}=@{part['file']}" + (f";type={part['type']}" if part["type"] else "")])
            else:
                words.append(["--form-string", hide(f"{part['name']}={part['value']}")])
    settings = prepared["settings"]
    if settings["followRedirects"]:
        words.append(["--location"])
    if not settings["verifyTls"]:
        words.append(["--insecure"])
    if settings["timeout"] != DEFAULTS["timeout"]:
        words.append(["--max-time", f"{settings['timeout'] / 1000:g}"])
    for key, option in (("proxy", "--proxy"), ("caFile", "--cacert"), ("certFile", "--cert"), ("keyFile", "--key")):
        if settings[key]:
            words.append([option, re.sub(r"//[^/@]*@", "//<secret>@", settings[key]) if key == "proxy" and not credentials else settings[key]])
    return " \\\n  ".join(" ".join(shlex.quote(word) for word in group) for group in words)


# Postman

def postman_auth(auth):
    if not isinstance(auth, dict):
        return {"type": "inherit"}
    kind = auth.get("type")
    values = auth.get(kind) or {}
    if isinstance(values, list):
        values = {row.get("key"): row.get("value") for row in values if isinstance(row, dict)}
    get = lambda key: "" if values.get(key) is None else str(values[key])
    if kind == "noauth":
        return {"type": "none"}
    if kind == "bearer":
        return dict(type="bearer", token=get("token"))
    if kind in ("basic", "digest"):
        return dict(type=kind, username=get("username"), password=get("password"))
    if kind == "apikey":
        return {"type": "apikey", "name": get("key"), "value": get("value"), "in": get("in") or "header"}
    if kind == "oauth2":
        grant = get("grant_type")
        return dict(type="oauth2", grant={"password_credentials": "password", "client_credentials": "client_credentials"}.get(grant, "authorization_code"),
                    authUrl=get("authUrl"), tokenUrl=get("accessTokenUrl"), clientId=get("clientId"), clientSecret=get("clientSecret"), scope=get("scope"),
                    username=get("username"), password=get("password"), clientAuth="body" if get("client_authentication") == "body" else "header")
    return {"type": "inherit"}


def postman_variables(values):
    return [pair(row.get("key") or row.get("id"), row.get("value"), row.get("enabled", True) and not row.get("disabled"), secret=row.get("type") == "secret")
            for row in values or [] if isinstance(row, dict) and (row.get("key") or row.get("id"))]


def postman_scripts(events):
    out = dict(pre="", post="")
    for event in events or []:
        lines = (event.get("script") or {}).get("exec") or ""
        out["pre" if event.get("listen") == "prerequest" else "post"] = "\n".join(lines) if isinstance(lines, list) else str(lines)
    return out


def from_postman(data):
    info = data["info"]
    root = new("folder", info.get("name") or "Postman", auth=postman_auth(data.get("auth")), variables=postman_variables(data.get("variable")))
    items = [root]

    def visit(children, parent):
        for child in children or []:
            if "item" in child:
                node = new("folder", child.get("name"), parent, auth=postman_auth(child.get("auth")), variables=postman_variables(child.get("variable")))
                items.append(node)
                visit(child["item"], node["id"])
                continue
            source = child.get("request")
            source = {"url": source} if isinstance(source, str) else source or {}
            url = source.get("url") or ""
            url = {"raw": url} if isinstance(url, str) else url
            head, params = split_query(url.get("raw") or "")
            if url.get("query"):
                params = [pair(row.get("key"), row.get("value"), not row.get("disabled")) for row in url["query"]]
            body, mode = source.get("body") or {}, (source.get("body") or {}).get("mode")
            language = ((body.get("options") or {}).get("raw") or {}).get("language", "text")
            headers = [pair(row.get("key"), row.get("value"), not row.get("disabled")) for row in source.get("header") or [] if isinstance(row, dict)]
            made = {"type": "none"}
            if mode == "raw":
                text = body.get("raw") or ""
                declared = next((row["value"] for row in headers if row["name"].lower() == "content-type"), "")
                made = dict(type=language if language in ("json", "xml", "html") else "json" if "json" in declared or text.lstrip()[:1] in ("{", "[") else "text", text=text)
            elif mode == "urlencoded":
                made = dict(type="form", fields=[pair(row.get("key"), row.get("value"), not row.get("disabled")) for row in body.get(mode) or []])
            elif mode == "formdata":
                made = dict(type="multipart", fields=[pair(row.get("key"), (row["src"][0] if isinstance(row.get("src"), list) and row["src"] else row.get("src") or "") if row.get("type") == "file" else row.get("value"),
                                                           not row.get("disabled"), file=row.get("type") == "file") for row in body.get(mode) or []])
            elif mode == "file":
                made = dict(type="binary", file=(body.get("file") or {}).get("src") or "")
            elif mode == "graphql":
                graph = body.get("graphql") or {}
                made = dict(type="graphql", text=graph.get("query") or "", variables=graph.get("variables") or "")
            items.append(request(child.get("name"), parent, kind="graphql" if mode == "graphql" else "http", method=(source.get("method") or "GET").upper(), url=head, params=params, headers=headers, body=made,
                                 pathParams=[pair(row.get("key"), row.get("value")) for row in url.get("variable") or []], auth=postman_auth(source.get("auth")), **postman_scripts(child.get("event"))))
    visit(data.get("item"), root["id"])
    return dict(kind="Postman collection", items=items)


# Insomnia

def insomnia_text(value):
    """Insomnia writes {{ _.name }}; its template tags have no equivalent and stay as they are."""
    if isinstance(value, str):
        return re.sub(r"\{\{\s*(?:_\.)?([\w.-]+)\s*\}\}", r"{{\1}}", value)
    if isinstance(value, dict):
        return {key: insomnia_text(item) for key, item in value.items()}
    return [insomnia_text(item) for item in value] if isinstance(value, list) else value


def flatten(data, prefix=""):
    for key, value in (data or {}).items():
        if isinstance(value, dict):
            yield from flatten(value, prefix + key + ".")
        else:
            yield pair(prefix + key, value)


def insomnia_auth(auth):
    if not auth:
        return {"type": "inherit"}
    kind = auth.get("type")
    if auth.get("disabled") or kind == "none":
        return {"type": "none"}
    get = lambda key: str(auth.get(key) or "")
    if kind == "bearer":
        return dict(type="bearer", token=get("token"), prefix=get("prefix"))
    if kind in ("basic", "digest"):
        return dict(type=kind, username=get("username"), password=get("password"))
    if kind == "apikey":
        return {"type": "apikey", "name": get("key"), "value": get("value"), "in": {"queryParams": "query", "cookie": "cookie"}.get(get("addTo"), "header")}
    if kind == "oauth2":
        grant = get("grantType")
        return dict(type="oauth2", grant=grant if grant in ("client_credentials", "password") else "authorization_code", authUrl=get("authorizationUrl"), tokenUrl=get("accessTokenUrl"), clientId=get("clientId"),
                    clientSecret=get("clientSecret"), scope=get("scope"), audience=get("audience"), username=get("username"), password=get("password"), clientAuth="body" if auth.get("credentialsInBody") else "header")
    return {"type": "inherit"}


def insomnia_request(source, parent):
    body, mime = source.get("body") or {}, (source.get("body") or {}).get("mimeType") or ""
    fields = lambda: [pair(row.get("name"), row.get("fileName") if row.get("type") == "file" else row.get("value"), not row.get("disabled"), file=row.get("type") == "file") for row in body.get("params") or []]
    made, kind = {"type": "none"}, "http"
    if mime == "application/graphql":
        kind = "graphql"
        try:
            graph = json.loads(body.get("text") or "{}")
        except ValueError:
            graph = {"query": body.get("text")}
        variables = graph.get("variables") or ""
        made = dict(type="graphql", text=graph.get("query") or "", variables=variables if isinstance(variables, str) else json.dumps(variables, indent=2))
    elif "urlencoded" in mime:
        made = dict(type="form", fields=fields())
    elif "multipart" in mime:
        made = dict(type="multipart", fields=fields())
    elif body.get("fileName"):
        made = dict(type="binary", file=body["fileName"])
    elif body.get("text"):
        made = dict(type=next((name for name in ("json", "xml", "html") if name in mime), "text"), text=body["text"])
    head, params = split_query(source.get("url") or "")
    listed = lambda key: [pair(row.get("name"), row.get("value"), not row.get("disabled")) for row in source.get(key) or [] if isinstance(row, dict)]
    hooks = source.get("scripts") or {}
    if str(source.get("_id") or (source.get("meta") or {}).get("id") or "").startswith("ws-req") or head.startswith(("ws://", "wss://")):
        kind = "ws"
    return request(source.get("name"), parent, kind=kind, method=(source.get("method") or "GET").upper(), url=head, params=params + listed("parameters"), headers=listed("headers"),
                   pathParams=listed("pathParameters"), body=made, auth=insomnia_auth(source.get("authentication")),
                   pre=source.get("preRequestScript") or hooks.get("preRequest") or "", post=source.get("afterResponseScript") or hooks.get("afterResponse") or "")


def from_insomnia(data):
    data = insomnia_text(data)
    environments = []
    if "resources" in data:
        resources = data["resources"]
        spaces = {row["_id"]: row for row in resources if row.get("_type") == "workspace"}
        items, known = [], {}
        for row in spaces.values():
            node = new("folder", row.get("name") or "Insomnia")
            known[row["_id"]] = node["id"]
            items.append(node)
        groups = {row["_id"]: row for row in resources if row.get("_type") == "request_group"}

        def place(key):
            if key in groups and key not in known:
                row = groups[key]
                known[key] = ""
                parent = place(row.get("parentId"))
                node = new("folder", row.get("name"), parent, variables=list(flatten(row.get("environment"))), auth=insomnia_auth(row.get("authentication")))
                known[key] = node["id"]
                items.append(node)
            return known.get(key, items[0]["id"] if items else "")
        ordered = sorted(resources, key=lambda row: row.get("metaSortKey") or 0)
        for row in ordered:
            if row.get("_type") == "request_group":
                place(row["_id"])
        for row in ordered:
            if row.get("_type") in ("request", "websocket_request"):
                items.append(insomnia_request(row, place(row.get("parentId"))))
        bases = {row["_id"] for row in resources if row.get("_type") == "environment" and row.get("parentId") in spaces}
        for row in ordered:
            if row.get("_type") != "environment" or not row.get("data"):
                continue
            if row["_id"] in bases:
                next(node for node in items if node["id"] == known[row["parentId"]])["variables"] = list(flatten(row["data"]))
            else:
                environments.append(dict(name=row.get("name") or "Environment", variables=list(flatten(row["data"]))))
    else:
        root = new("folder", data.get("name") or "Insomnia")
        items = [root]

        def visit(children, parent):
            for child in children or []:
                if "children" in child:
                    node = new("folder", child.get("name"), parent, variables=list(flatten(child.get("environment"))), auth=insomnia_auth(child.get("authentication")))
                    items.append(node)
                    visit(child["children"], node["id"])
                else:
                    items.append(insomnia_request(child, parent))
        visit(data.get("collection"), root["id"])
        base = data.get("environments") or {}
        root["variables"] = list(flatten(base.get("data")))
        environments = [dict(name=row.get("name") or "Environment", variables=list(flatten(row.get("data")))) for row in base.get("subEnvironments") or []]
    return dict(kind="Insomnia export", items=items, environments=environments)


# OpenAPI

def from_openapi(data):
    version = str(data.get("openapi") or "")
    if not version.startswith(("3.0", "3.1")):
        raise ValueError("Only OpenAPI 3.0 and 3.1 documents are supported." + (" Convert this Swagger 2.0 file first." if data.get("swagger") else ""))

    def follow(value, seen=()):
        while isinstance(value, dict) and "$ref" in value:
            ref = value["$ref"]
            if not isinstance(ref, str) or not ref.startswith("#/") or ref in seen:
                return {}
            seen = (*seen, ref)
            node = data
            for part in ref[2:].split("/"):
                node = node.get(part.replace("~1", "/").replace("~0", "~"), {}) if isinstance(node, dict) else {}
            value = node
        return value if isinstance(value, dict) else {}

    def sample(schema, depth=0):
        schema = follow(schema)
        for key in ("example", "default", "const"):
            if key in schema:
                return schema[key]
        if schema.get("examples") and isinstance(schema["examples"], list):
            return schema["examples"][0]
        if schema.get("enum"):
            return schema["enum"][0]
        if depth > 6:
            return None
        if schema.get("allOf"):
            parts = [sample(part, depth + 1) for part in schema["allOf"]] + [sample({"type": "object", "properties": schema.get("properties", {})}, depth + 1)]
            merged = {}
            for part in parts:
                merged |= part if isinstance(part, dict) else {}
            return merged
        for key in ("oneOf", "anyOf"):
            if schema.get(key):
                return sample(schema[key][0], depth + 1)
        kind = schema.get("type")
        kind = next((name for name in kind if name != "null"), None) if isinstance(kind, list) else kind
        if kind == "object" or "properties" in schema:
            return {name: sample(value, depth + 1) for name, value in (schema.get("properties") or {}).items() if not follow(value).get("readOnly")}
        if kind == "array":
            item = sample(schema.get("items") or {}, depth + 1)
            return [] if item is None else [item]
        formats = {"date": "2026-01-01", "date-time": "2026-01-01T00:00:00Z", "uuid": "00000000-0000-4000-8000-000000000000", "email": "user@example.com", "uri": "https://example.com"}
        return {"integer": 0, "number": 0, "boolean": True, "string": formats.get(schema.get("format"), "string")}.get(kind)

    schemes = {name: follow(value) for name, value in ((data.get("components") or {}).get("securitySchemes") or {}).items()}

    def security(rules):
        if rules is None:
            return {"type": "inherit"}
        name = next((name for rule in rules for name in rule), None)
        scheme = schemes.get(name)
        if not scheme:
            return {"type": "none"}
        kind = scheme.get("type")
        if kind == "http":
            return dict(type="basic", username="{{username}}", password="{{password}}") if scheme.get("scheme", "").lower() == "basic" else dict(type="bearer", token="{{accessToken}}")
        if kind == "apiKey":
            return {"type": "apikey", "name": scheme.get("name", ""), "value": "{{apiKey}}", "in": scheme.get("in", "header")}
        if kind == "oauth2":
            flows = scheme.get("flows") or {}
            flow, grant = next(((flows[key], grant) for key, grant in (("clientCredentials", "client_credentials"), ("authorizationCode", "authorization_code"), ("password", "password")) if key in flows), ({}, "client_credentials"))
            return dict(type="oauth2", grant=grant, authUrl=flow.get("authorizationUrl", ""), tokenUrl=flow.get("tokenUrl", ""), clientId="{{clientId}}", clientSecret="{{clientSecret}}", scope=" ".join(flow.get("scopes") or {}))
        return dict(type="bearer", token="{{accessToken}}")

    servers = data.get("servers") or [{}]
    base = str(servers[0].get("url") or "")
    for name, value in (servers[0].get("variables") or {}).items():
        base = base.replace("{" + name + "}", str(value.get("default", "")))
    root = new("folder", (data.get("info") or {}).get("title") or "OpenAPI", auth=security(data.get("security")), baseUrl=base.rstrip("/") if SCHEME.match(base) else "", variables=[])
    items, folders = [root], {}
    prefix = "" if SCHEME.match(base) else base.rstrip("/")
    for path, entry in (data.get("paths") or {}).items():
        entry = follow(entry)
        for method in ("get", "post", "put", "patch", "delete", "head", "options", "trace"):
            operation = entry.get(method)
            if not isinstance(operation, dict):
                continue
            tag = str((operation.get("tags") or [""])[0])
            if tag and tag not in folders:
                folder = new("folder", tag, root["id"])
                folders[tag] = folder["id"]
                items.append(folder)
            merged = {}
            for parameter in [*(entry.get("parameters") or []), *(operation.get("parameters") or [])]:
                parameter = follow(parameter)
                merged[parameter.get("name"), parameter.get("in")] = parameter
            lists = dict(query=[], path=[], header=[], cookie=[])
            for (name, where), parameter in merged.items():
                value = parameter.get("example", sample(parameter.get("schema") or {}))
                if where in lists:
                    lists[where].append(pair(name, "" if value is None or value == "string" else value, where == "path" or parameter.get("required", False)))
            headers = lists["header"]
            if lists["cookie"]:
                headers.append(pair("Cookie", "; ".join(f"{row['name']}={row['value']}" for row in lists["cookie"])))
            content = follow(operation.get("requestBody") or {}).get("content") or {}
            body = {"type": "none"}
            if content:
                mime = next((name for name in content if "json" in name), next(iter(content)))
                media = content[mime] or {}
                example = media.get("example")
                if example is None and media.get("examples"):
                    example = follow(next(iter(media["examples"].values()))).get("value")
                example = sample(media.get("schema") or {}) if example is None else example
                if "json" in mime:
                    body = dict(type="json", text=json.dumps(example, indent=2, ensure_ascii=False))
                elif "form" in mime:
                    schema = follow(follow(media.get("schema") or {}).get("properties") or {})
                    body = dict(type="multipart" if "multipart" in mime else "form",
                                fields=[pair(name, "" if follow(schema.get(name)).get("format") == "binary" else value, file=follow(schema.get(name)).get("format") == "binary") for name, value in (example if isinstance(example, dict) else {}).items()])
                elif "xml" in mime or mime.startswith("text/"):
                    body = dict(type="xml" if "xml" in mime else "text", text=example if isinstance(example, str) else "")
                else:
                    body = dict(type="binary", file="")
            items.append(request(operation.get("summary") or operation.get("operationId") or f"{method.upper()} {path}", folders.get(tag, root["id"]), method=method.upper(), url=prefix + path, params=lists["query"],
                                 pathParams=lists["path"], headers=headers, body=body, auth=security(operation.get("security"))))
    return dict(kind="OpenAPI document", items=items)


# Loading and saving

def parse(text):
    try:
        return json.loads(text)
    except ValueError:
        pass
    try:
        import yaml
    except ImportError:
        raise ValueError("This is not valid JSON. Reading YAML needs the python-yaml package.") from None
    try:
        return yaml.safe_load(text)
    except (yaml.YAMLError, RecursionError):
        raise ValueError("This is not valid JSON or YAML.") from None


def fetch(url, job):
    settings = DEFAULTS | {key: value for key, value in ((job.get("workspace") or {}).get("settings") or {}).items() if key in ("verifyTls",) and value is not None}
    answer = transfer.send(dict(method="GET", url=url, headers=[("Accept", "application/json, */*")], settings=settings | dict(maxResponseMb=LIMIT >> 20)), uuid.uuid4().hex)
    text, _ = transfer.text_of(answer, LIMIT)
    if answer["file"]:
        Path(answer["file"]).unlink(missing_ok=True)
    if answer["error"] or answer["status"] >= 400:
        raise ValueError("Could not download that document. " + (answer["error"] or f"The server answered {answer['status']}."))
    return text or ""


def detect(data):
    if not isinstance(data, dict):
        raise ValueError("Unrecognized format. Use cURL, Postman, Insomnia, OpenAPI 3 or an Orla export.")
    if data.get("orla") == "http-client":
        items = [item for item in data.get("items") or [] if isinstance(item, dict) and item.get("type") in ("folder", "request") and item.get("id")]
        for item in items:
            item["scripts"] = False
        environments = [row for row in data.get("environments") or [] if isinstance(row, dict)]
        return dict(kind="Orla export", items=items, environments=environments, workspace=data["workspace"] if isinstance(data.get("workspace"), dict) else None)
    if "openapi" in data or "swagger" in data:
        return from_openapi(data)
    if "resources" in data or str(data.get("type", "")).startswith("collection.insomnia"):
        return from_insomnia(data)
    if isinstance(data.get("info"), dict) and "item" in data:
        return from_postman(data)
    if isinstance(data.get("collection"), dict) and "item" in data["collection"]:
        return from_postman(data["collection"])
    if isinstance(data.get("values"), list) and "name" in data:
        return dict(kind="Postman environment", items=[], environments=[dict(name=str(data["name"]), variables=postman_variables(data["values"]))])
    raise ValueError("Unrecognized format. Use cURL, Postman, Insomnia, OpenAPI 3 or an Orla export.")


def fresh_ids(result):
    """New identifiers, so an import never collides with what is already here."""
    names = {item["id"]: uuid.uuid4().hex[:16] for item in result["items"]}
    for item in result["items"]:
        item["id"], item["parent"] = names[item["id"]], names.get(item.get("parent"), "")
    for environment in result.setdefault("environments", []):
        environment["id"] = uuid.uuid4().hex[:16]
    return result


def load(job, vault):
    text = job.get("text") or ""
    if job.get("pick"):
        path = dialog("--title=Import a collection, environment or cURL command")
        if not path:
            return dict(kind="", items=[], environments=[])
        if path.stat().st_size > LIMIT:
            raise ValueError("Files over 30 MB cannot be imported.")
        text = path.read_text("utf-8-sig", "replace")
    text = text.strip()
    if not text:
        raise ValueError("There is nothing to import.")
    if re.fullmatch(r"https?://\S+", text):
        text = fetch(text, job)
    ignored = []
    if re.match(r"(\$\s+)?\S*curl\s", text):
        made, ignored = from_curl(text)
        result = dict(kind="cURL command", items=[made], single=True)
    else:
        try:
            result = detect(parse(text))
        except (KeyError, TypeError, AttributeError, IndexError, StopIteration, RecursionError):
            raise ValueError("This document is damaged or uses an unsupported layout.") from None
    result = fresh_ids(strip_refs(result))
    for node in [*result["items"], *result["environments"], *([result["workspace"]] if result.get("workspace") else [])]:
        seal(node, vault)
    return result | dict(ignored=ignored)


def without_secrets(node):
    """Drop credentials: every keyring reference, and literals in fields that look like one."""
    if isinstance(node, list):
        return [without_secrets(item) for item in node]
    if not isinstance(node, dict):
        return "" if isinstance(node, str) and REF.search(node) else node
    out = {key: without_secrets(value) for key, value in node.items() if key != "tokenRef"}
    literal = lambda value: isinstance(value, str) and value and not TEMPLATE.search(value)
    if "name" in out and literal(out.get("value")) and (out.get("secret") or SENSITIVE.search(str(out["name"]))):
        out["value"] = ""
    if out.get("type") in ("bearer", "basic", "digest", "apikey", "oauth2", "cookie"):
        out |= {key: "" for key in SECRET_KEYS if literal(out.get(key))}
    if literal(out.get("proxy")):
        out["proxy"] = re.sub(r"//[^/@]*@", "//", out["proxy"])
    return out


def with_secrets(node, vault):
    if isinstance(node, list):
        return [with_secrets(item, vault) for item in node]
    if isinstance(node, dict):
        return {key: with_secrets(value, vault) for key, value in node.items() if key != "tokenRef"}
    found = REF.fullmatch(node) if isinstance(node, str) else None
    return (vault.get(found[1]) or "") if found else node


def to_postman(document):
    def rows(values):
        return [dict(key=row["name"], value=row.get("value", "")) | ({} if row.get("enabled", True) else {"disabled": True}) for row in values or []]

    def auth(value):
        kind = (value or {}).get("type", "inherit")
        if kind == "none":
            return {"auth": {"type": "noauth"}}
        keys = dict(bearer=dict(token="token"), basic=dict(username="username", password="password"), digest=dict(username="username", password="password"), apikey={"name": "key", "value": "value", "in": "in"},
                    oauth2=dict(authUrl="authUrl", tokenUrl="accessTokenUrl", clientId="clientId", clientSecret="clientSecret", scope="scope", username="username", password="password")).get(kind)
        if not keys:
            return {}
        fields = [dict(key=there, value=value.get(here) or "", type="string") for here, there in keys.items()]
        if kind == "oauth2":
            grant = value.get("grant") or "client_credentials"
            fields.append(dict(key="grant_type", value={"password": "password_credentials", "authorization_code": "authorization_code_with_pkce"}.get(grant, grant), type="string"))
        return {"auth": {"type": kind, kind: fields}}

    def body(node):
        value = node.get("body") or {}
        kind = "graphql" if node.get("kind") == "graphql" else value.get("type", "none")
        if kind == "none":
            return {}
        if kind == "form":
            made = dict(mode="urlencoded", urlencoded=rows(value.get("fields")))
        elif kind == "multipart":
            made = dict(mode="formdata", formdata=[dict(key=row["name"], type="file", src=row.get("value", "")) if row.get("file") else dict(key=row["name"], type="text", value=row.get("value", "")) for row in value.get("fields") or []])
        elif kind == "binary":
            made = dict(mode="file", file=dict(src=value.get("file", "")))
        elif kind == "graphql":
            made = dict(mode="graphql", graphql=dict(query=value.get("text", ""), variables=value.get("variables", "")))
        else:
            made = dict(mode="raw", raw=value.get("text", ""), options=dict(raw=dict(language=kind)))
        return dict(body=made)

    def children(parent):
        out = []
        for node in document["items"]:
            if node.get("parent", "") != parent:
                continue
            if node["type"] == "folder":
                out.append(dict(name=node["name"], item=children(node["id"]), **auth(node.get("auth"))))
                continue
            query = "&".join(f"{row['name']}={row.get('value', '')}" for row in node.get("params") or [] if row.get("enabled", True))
            events = [dict(listen=listen, script=dict(type="text/javascript", exec=node[key].split("\n"))) for key, listen in (("pre", "prerequest"), ("post", "test")) if node.get(key)]
            out.append(dict(name=node["name"], event=events, response=[], request=dict(
                method="POST" if node.get("kind") == "graphql" else node.get("method", "GET"), header=rows(node.get("headers")),
                url=dict(raw=node.get("url", "") + ("?" + query if query else ""), query=rows(node.get("params")), variable=rows(node.get("pathParams"))), **auth(node.get("auth")), **body(node))))
        return out
    variables = [row for node in document["items"] if node["type"] == "folder" and not node.get("parent") for row in node.get("variables") or []]
    return dict(info=dict(name=document["name"], schema="https://schema.getpostman.com/json/collection/v2.1.0/collection.json"), item=children(""),
                variable=[dict(key=row["name"], value=row.get("value", "")) for row in variables])


def save(job, vault):
    document = json.loads(json.dumps(job["document"]))
    document = with_secrets(document, vault) if job.get("credentials") else without_secrets(document)
    name = str(document.get("name") or "requests")
    if job.get("format") == "postman":
        text, suffix = json.dumps(to_postman(document), indent=2, ensure_ascii=False), ".postman_collection.json"
    else:
        text, suffix = json.dumps(dict(orla="http-client", version=1) | document, indent=2, ensure_ascii=False), ".orla-http.json"
    target = choose_save(name + suffix)
    if not target:
        return dict(message="")
    storage.write(target, text + "\n")
    return dict(message="Saved to " + target.name)
