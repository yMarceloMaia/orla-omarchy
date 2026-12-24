"""Turn a saved request into what goes on the wire: inheritance, variables, authentication and body."""
import base64
import json
import mimetypes
import os
import random
import re
import time
import uuid
from datetime import datetime, timezone
from urllib.parse import parse_qsl, quote, quote_plus, urlencode, urlsplit, urlunsplit

from storage import REF, SENSITIVE

TEMPLATE = re.compile(r"\{\{\s*([$\w.-]+)\s*\}\}")
HEADER_NAME = re.compile(r"[!#$%&'*+.^_`|~0-9A-Za-z-]+")
SCHEME = re.compile(r"[a-z][a-z0-9+.-]*://", re.I)
HOSTLIKE = re.compile(r"(localhost|\d+(\.\d+){3}|\[[0-9a-f:]+\]|[\w-]+(\.[\w-]+)*)(:\d+)(/|\?|$)", re.I)
DOMAIN = re.compile(r"(localhost|\d+(\.\d+){3}|[\w-]+(\.[\w-]+)+)(/|\?|$)", re.I)
METHOD = re.compile(r"[A-Za-z][A-Za-z0-9_-]{0,31}")
WRITES = {"POST", "PUT", "PATCH", "DELETE", "CONNECT"}
MASK = "••••••"
DEFAULTS = dict(timeout=30000, connectTimeout=10000, followRedirects=True, maxRedirects=10, verifyTls=True, proxy="", noProxy="",
                caFile="", certFile="", keyFile="", keyPassword="", cookies=True, maxResponseMb=50)
CONTENT_TYPES = dict(json="application/json", graphql="application/json", xml="application/xml", html="text/html; charset=utf-8",
                     text="text/plain; charset=utf-8", form="application/x-www-form-urlencoded")


class RequestError(ValueError):
    """A problem to show the user before anything is sent."""


def rows(value):
    return [row for row in value or [] if isinstance(row, dict) and row.get("enabled", True) is not False and str(row.get("name") or "").strip()]


def dynamic(name):
    now = datetime.now(timezone.utc)
    return {"$guid": lambda: str(uuid.uuid4()), "$uuid": lambda: str(uuid.uuid4()), "$randomUUID": lambda: str(uuid.uuid4()),
            "$timestamp": lambda: str(int(time.time())), "$isoTimestamp": lambda: now.isoformat(timespec="milliseconds").replace("+00:00", "Z"),
            "$randomInt": lambda: str(random.randint(0, 1000))}.get(name, lambda: None)()


class Context:
    """The levels a request inherits from, broadest first: workspace, environment, collection, folders, request."""

    def __init__(self, job, vault):
        self.vault = vault
        self.job = job
        self.request = job["request"]
        self.levels = [level for level in [job.get("workspace"), job.get("environment"), *job.get("chain", []), self.request] if level]
        self.local = {}
        self.secrets, self.missing = set(), set()
        self.reload()

    def reload(self):
        self.variables = {}
        for level in self.levels:
            if level.get("baseUrl"):
                self.variables["baseUrl"] = level["baseUrl"]
            for row in rows(level.get("variables")):
                self.variables[row["name"].strip()] = row.get("value", "")
        self.variables |= self.local

    def literal(self, value):
        value = "" if value is None else str(value)
        found = REF.fullmatch(value)
        if not found:
            return value
        secret = self.vault.get(found[1])
        if secret is None:
            raise RequestError("A saved credential is missing from the keyring. Enter it again.")
        self.hide(secret)
        return secret

    def hide(self, secret):
        if len(secret) >= 4:
            self.secrets |= {secret, quote(secret, safe=""), quote_plus(secret), json.dumps(secret)[1:-1]}

    def lookup(self, name, seen):
        if name.startswith("$"):
            return dynamic(name)
        if name in seen:
            raise RequestError(f"The variable {name} refers to itself.")
        if name not in self.variables:
            return None
        raw = self.variables[name]
        value = self.text(self.literal(raw), (*seen, name))
        if SENSITIVE.search(name):
            self.hide(value)
        return value

    def text(self, value, seen=()):
        value = self.literal(value)

        def swap(match):
            found = self.lookup(match[1], seen)
            if found is None:
                self.missing.add(match[1])
                return match[0]
            return found
        return TEMPLATE.sub(swap, value)

    def settings(self):
        merged = dict(DEFAULTS)
        for level in self.levels:
            merged |= {key: value for key, value in (level.get("settings") or {}).items() if key in DEFAULTS and value not in (None, "")}
        return {key: self.text(value) if isinstance(value, str) else value for key, value in merged.items()}

    def auth(self):
        for level in reversed(self.levels):
            auth = level.get("auth") or {}
            if auth.get("type") not in (None, "", "inherit"):
                return auth
        return {"type": "none"}

    def mask(self, text):
        for secret in sorted(self.secrets, key=len, reverse=True):
            text = text.replace(secret, MASK)
        return text

    def mask_url(self, url):
        parts = urlsplit(self.mask(url))
        netloc = parts.netloc
        if "@" in netloc:
            netloc = MASK + "@" + netloc.rpartition("@")[2]
        query = "&".join(name + "=" + MASK if equals and SENSITIVE.search(name) else name + equals + value
                         for name, equals, value in (pair.partition("=") for pair in parts.query.split("&")))
        return urlunsplit(parts._replace(netloc=netloc, query=query))

    def mask_header(self, name, value):
        return MASK if SENSITIVE.search(name) else self.mask(value)


def url_for(context):
    request = context.request
    template = str(request.get("url") or "").strip()
    url = context.text(template).strip()
    base = context.text(context.variables.get("baseUrl", "")).strip()
    if not SCHEME.match(url):
        if HOSTLIKE.match(url) or (not base and DOMAIN.match(url)):
            url = "http://" + url
        elif base:
            base = base if SCHEME.match(base) else "http://" + base
            joint = "" if not url or url[0] in "?/#" or base.endswith("/") else "/"
            url = (base.rstrip("/") if url.startswith("/") else base) + joint + url
        else:
            raise RequestError("Enter a URL." if not url else "This path needs a base URL. Set one on the workspace or environment.")
    socket = request.get("kind") == "ws"
    parts = urlsplit(url)
    scheme = parts.scheme.lower()
    if socket:
        scheme = {"http": "ws", "https": "wss"}.get(scheme, scheme)
    if scheme not in (("ws", "wss") if socket else ("http", "https")):
        raise RequestError(f"Unsupported URL scheme: {parts.scheme}://")
    if not parts.hostname:
        raise RequestError("The URL has no host.")
    values = {row["name"].strip(): quote(context.text(row.get("value", "")), safe="") for row in rows(request.get("pathParams"))}

    def fill(match):
        name = match[1] or match[2]
        if name in values:
            if not values[name]:
                raise RequestError(f"The path parameter {name} is empty.")
            return "/" + values[name]
        return match[0]
    path = re.sub(r"/(?::([A-Za-z_][\w-]*)|\{([\w-]+)\})(?=/|$|\.)", fill, parts.path)
    query = [parts.query] if parts.query else []
    query += [quote(context.text(row["name"]), safe="[]") + "=" + quote(context.text(row.get("value", "")), safe="") for row in rows(request.get("params"))]
    try:
        host = parts.netloc.encode("ascii").decode()
    except UnicodeEncodeError:
        host = parts.netloc.encode("idna").decode()
    keep = "/:@!$&'()*+,;=~%-._[]"
    return urlunsplit((scheme, host, quote(path, safe=keep) or "/", quote("&".join(query), safe=keep + "?"), ""))


def headers_for(context):
    """A later level replaces an inherited header with the same name; an empty value removes it."""
    merged = {}
    for level in context.levels:
        fresh = {}
        for row in rows(level.get("headers")):
            name = context.text(row["name"]).strip()
            fresh.setdefault(name.lower(), []).append((name, context.text(row.get("value", ""))))
        merged |= fresh
    return [pair for group in merged.values() for pair in group]


def file_for(context, value):
    path = os.path.expanduser(context.text(value or "").strip())
    if not path:
        raise RequestError("Choose a file for the request body.")
    if not os.path.isfile(path):
        raise RequestError(f"File not found: {path}")
    return path


def body_for(context):
    """Returns (kind, payload, content type). Kinds: none, data, file, multipart."""
    body = context.request.get("body") or {}
    kind = body.get("type", "none")
    if context.request.get("kind") == "graphql":
        kind = "graphql"
    if kind == "none" or context.request.get("kind") in ("ws",):
        return "none", None, None
    if kind == "graphql":
        variables = context.text(body.get("variables") or "").strip()
        try:
            payload = {"query": context.text(body.get("text") or ""), "variables": json.loads(variables) if variables else {}}
        except ValueError as error:
            raise RequestError(f"The GraphQL variables are not valid JSON: {error}") from None
        if body.get("operation"):
            payload["operationName"] = context.text(body["operation"])
        return "data", json.dumps(payload, ensure_ascii=False).encode(), CONTENT_TYPES[kind]
    if kind == "form":
        return "data", urlencode([(context.text(row["name"]), context.text(row.get("value", ""))) for row in rows(body.get("fields"))]).encode(), CONTENT_TYPES[kind]
    if kind == "multipart":
        return "multipart", [dict(name=context.text(row["name"]), type=row.get("contentType") or "",
                                  **({"file": file_for(context, row.get("value"))} if row.get("file") else {"value": context.text(row.get("value", ""))}))
                             for row in rows(body.get("fields"))], None
    if kind == "binary":
        path = file_for(context, body.get("file"))
        return "file", path, mimetypes.guess_type(path)[0] or "application/octet-stream"
    return "data", context.text(body.get("text") or "").encode(), CONTENT_TYPES.get(kind, "text/plain; charset=utf-8")


def basic(user, password):
    return base64.b64encode(f"{user}:{password}".encode()).decode()


def set_header(headers, name, value):
    headers[:] = [pair for pair in headers if pair[0].lower() != name.lower()] + [(name, value)]


def apply_auth(context, auth, prepared, token=None):
    kind = auth.get("type", "none")
    headers = prepared["headers"]
    value = lambda key: context.text(auth.get(key, ""))
    if kind == "bearer" or kind == "oauth2":
        secret = token if kind == "oauth2" else value("token")
        if not secret:
            raise RequestError("The bearer token is empty.")
        context.hide(secret)
        set_header(headers, "Authorization", (value("prefix") or "Bearer") + " " + secret)
    elif kind in ("basic", "digest"):
        user, password = value("username"), value("password")
        context.hide(password)
        if kind == "basic":
            encoded = basic(user, password)
            context.hide(encoded)
            set_header(headers, "Authorization", "Basic " + encoded)
        else:
            prepared["digest"] = f"{user}:{password}"
    elif kind == "apikey":
        name, secret = value("name").strip(), value("value")
        if not name:
            raise RequestError("Name the API key.")
        context.hide(secret)
        if auth.get("in") == "query":
            prepared["url"] += ("&" if "?" in prepared["url"] else "?") + quote(name, safe="") + "=" + quote(secret, safe="")
        elif auth.get("in") == "cookie":
            add_cookie(headers, f"{name}={secret}")
        else:
            set_header(headers, name, secret)
    elif kind == "cookie":
        context.hide(value("value"))
        add_cookie(headers, value("value"))
    elif kind == "headers":
        for row in rows(auth.get("rows")):
            secret = context.text(row.get("value", ""))
            context.hide(secret)
            set_header(headers, context.text(row["name"]).strip(), secret)


def add_cookie(headers, cookie):
    held = [value for name, value in headers if name.lower() == "cookie"]
    set_header(headers, "Cookie", "; ".join([*held, cookie]))


def prepare(context, token=None):
    request = context.request
    kind = request.get("kind") or "http"
    method = "GET" if kind in ("ws", "sse") and not request.get("method") else (request.get("method") or "GET")
    method = "POST" if kind == "graphql" else "GET" if kind == "ws" else method.upper()
    if not METHOD.fullmatch(method):
        raise RequestError("Invalid HTTP method.")
    context.missing.clear()
    headers = headers_for(context)
    prepared = dict(kind=kind, method=method, url=url_for(context), headers=headers, settings=context.settings())
    # An explicit Authorization header on the request wins over inherited authentication.
    own = any(row["name"].strip().lower() == "authorization" for row in rows(request.get("headers")))
    if not (own and (request.get("auth") or {}).get("type") in (None, "", "inherit")):
        apply_auth(context, context.auth(), prepared, token)
    if context.missing:
        names = ", ".join(sorted(context.missing))
        raise RequestError(f"Undefined variable{'s' if len(context.missing) > 1 else ''}: {names}")
    prepared["body"], prepared["payload"], content_type = body_for(context)
    prepared["warnings"] = [f"{name} is not defined and was sent as written." for name in sorted(context.missing)]
    if method in ("HEAD", "TRACE", "CONNECT") and prepared["body"] != "none":
        prepared["warnings"].append(f"{method} requests have no body, so it was not sent.")
        prepared["body"], prepared["payload"], content_type = "none", None, None
    names = {name.lower() for name, _ in headers}
    if content_type and "content-type" not in names:
        headers.append(("Content-Type", content_type))
    if kind == "sse" and "accept" not in names:
        headers.append(("Accept", "text/event-stream"))
    if "user-agent" not in names:
        headers.append(("User-Agent", "orla-http/1"))
    for name, value in headers:
        if not HEADER_NAME.fullmatch(name):
            raise RequestError(f"Invalid header name: {name[:60]}")
        if re.search(r"[\r\n\0]", value):
            raise RequestError(f"The {name} header contains a line break.")
    return prepared


def seal(node, vault):
    """Move literal credentials of an imported or pasted document into the vault, in place."""
    def protect(owner, key):
        value = owner.get(key)
        if isinstance(value, str) and value and not TEMPLATE.search(value) and not REF.fullmatch(value):
            owner[key] = vault.put(value)[0]
    for each in ("variables", "headers", "params"):
        for row in node.get(each) or []:
            if row.get("secret") or SENSITIVE.search(str(row.get("name", ""))):
                if each == "variables":
                    row["secret"] = True
                protect(row, "value")
    body = node.get("body") or {}
    for row in body.get("fields") or []:
        if not row.get("file") and SENSITIVE.search(str(row.get("name", ""))):
            protect(row, "value")
    auth = node.get("auth") or {}
    for key in ("token", "password", "value", "clientSecret"):
        protect(auth, key)
    for row in auth.get("rows") or []:
        protect(row, "value")
    protect(node.get("settings") or {}, "keyPassword")
    for key in ("environments", "items"):
        for child in node.get(key) or []:
            seal(child, vault)
    return node


def strip_refs(value):
    """Secret references are private to this computer: a document from elsewhere may not name one."""
    if isinstance(value, dict):
        return {key: strip_refs(item) for key, item in value.items()}
    if isinstance(value, list):
        return [strip_refs(item) for item in value]
    return "" if isinstance(value, str) and REF.search(value) else value


def split_query(url):
    head, mark, query = url.partition("?")
    if not mark or "{{" in query and "=" not in query:
        return url, []
    query, _, _ = query.partition("#")
    return head, [dict(name=name, value=value, enabled=True) for name, value in parse_qsl(query, keep_blank_values=True)]
