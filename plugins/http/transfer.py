"""One HTTP exchange or one WebSocket session through libcurl."""
import json
import os
import re
import select
import signal
import sys
import time
from http import HTTPStatus
from urllib.parse import urljoin, urlsplit

import curl
import storage

HINTS = {5: "The proxy address could not be resolved.", 6: "The host name could not be resolved.",
         7: "Connection refused. Check that the server is running and the port is right.",
         28: "The request timed out.", 35: "The TLS handshake failed.", 47: "Too many redirects.", 52: "The server closed the connection without a reply.",
         56: "The connection was interrupted.", 58: "The client certificate could not be used.",
         60: "The server certificate is not trusted. Add its CA in the request settings, or turn off verification for this environment.",
         77: "The CA certificate file could not be read."}
TEXT_LIMIT = 1024 * 1024
cancelled = False


def on_cancel(*_):
    global cancelled
    cancelled = True


def watch_for_cancel():
    signal.signal(signal.SIGTERM, on_cancel)
    signal.signal(signal.SIGINT, on_cancel)


class Heads:
    """Collects the header blocks of every hop: redirects, digest challenges and the final answer."""

    def __init__(self):
        self.blocks = []

    def feed(self, line):
        text = line.decode("utf-8", "replace").rstrip("\r\n")
        if text.startswith("HTTP/"):
            parts = text.split(" ", 2)
            self.blocks.append(dict(version=parts[0], status=int(parts[1]) if len(parts) > 1 and parts[1].isdigit() else 0,
                                    reason=parts[2] if len(parts) > 2 else "", headers=[]))
        elif ":" in text and self.blocks:
            name, _, value = text.partition(":")
            self.blocks[-1]["headers"].append([name, value.strip()])

    @property
    def last(self):
        return self.blocks[-1] if self.blocks else dict(version="", status=0, reason="", headers=[])


def header(headers, name):
    return next((value for key, value in headers if key.lower() == name.lower()), "")


def parse_cookies(blocks):
    cookies = []
    for block in blocks:
        for name, value in block["headers"]:
            if name.lower() == "set-cookie":
                pair, *attributes = value.split(";")
                key, _, content = pair.partition("=")
                cookies.append(dict(name=key.strip(), value=content.strip(), attributes="; ".join(item.strip() for item in attributes)))
    return cookies


class EventStream:
    """Incremental parser for text/event-stream."""

    def __init__(self, emit):
        self.emit, self.buffer = emit, b""
        self.reset()

    def reset(self):
        self.data, self.event, self.id = [], "", ""

    def feed(self, chunk):
        self.buffer += chunk
        *lines, self.buffer = re.split(rb"\r\n|\n|\r(?!$)", self.buffer)
        self.buffer = self.buffer[:TEXT_LIMIT]
        for line in lines:
            line = line.decode("utf-8", "replace")
            if not line:
                if self.data:
                    self.emit(dict(type="message", way="in", event=self.event or "message", id=self.id, text="\n".join(self.data)[:65536], time=time.time() * 1000))
                self.reset()
                continue
            field, _, value = line.partition(":")
            value = value.removeprefix(" ")
            if field == "data":
                self.data.append(value)
            elif field == "event":
                self.event = value
            elif field == "id":
                self.id = value


def configure(easy, prepared, jar):
    settings = prepared["settings"]
    easy.set("URL", prepared["url"])
    easy.set("PROTOCOLS_STR", "http,https,ws,wss" if prepared.get("kind") == "ws" else "http,https")
    easy.set("REDIR_PROTOCOLS_STR", "http,https")
    easy.set("PATH_AS_IS", 1)
    easy.set("CONNECTTIMEOUT_MS", int(settings["connectTimeout"]))
    easy.set("TIMEOUT_MS", 0 if prepared.get("kind") in ("ws", "sse") else int(settings["timeout"]))
    easy.set("SSL_VERIFYPEER", int(bool(settings["verifyTls"])))
    easy.set("SSL_VERIFYHOST", 2 if settings["verifyTls"] else 0)
    for option, key in (("CAINFO", "caFile"), ("SSLCERT", "certFile"), ("SSLKEY", "keyFile")):
        if settings[key]:
            path = os.path.expanduser(settings[key])
            if not os.path.isfile(path):
                raise curl.CurlError(58, f"Certificate file not found: {path}")
            easy.set(option, path)
    if settings["keyPassword"]:
        easy.set("KEYPASSWD", settings["keyPassword"])
    if settings["proxy"]:
        easy.set("PROXY", settings["proxy"])
        easy.set("SUPPRESS_CONNECT_HEADERS", 1)
    if settings["noProxy"]:
        easy.set("NOPROXY", settings["noProxy"])
    if settings["followRedirects"] and prepared.get("kind") != "ws":
        easy.set("FOLLOWLOCATION", 2 if curl.version() >= (8, 16, 0) else 1)
        easy.set("MAXREDIRS", int(settings["maxRedirects"]))
    if prepared.get("digest"):
        easy.set("HTTPAUTH", curl.DIGEST)
        easy.set("USERPWD", prepared["digest"])
    names = {name.lower() for name, _ in prepared["headers"]}
    lines = [f"{name}: {value}" if value else name + ":" for name, value in prepared["headers"]]
    if prepared.get("kind") != "ws":
        # Compressed answers are decoded on arrival; asking for "Expect" only adds a round trip to local APIs.
        if "accept-encoding" not in names:
            easy.set("ACCEPT_ENCODING", "")
        if "expect" not in names:
            lines.append("Expect:")
        if prepared.get("body") == "data" and "content-type" not in names:
            lines.append("Content-Type:")
    easy.headers(lines)
    if jar is not None:
        easy.set("COOKIEFILE", "")
        for line in jar:
            easy.set("COOKIELIST", line)
    easy.on_tick(lambda: cancelled)


def set_body(easy, prepared):
    method, kind, payload = prepared["method"], prepared.get("body", "none"), prepared.get("payload")
    stream = None
    if method in ("HEAD", "CONNECT"):
        easy.set("NOBODY", 1)
    if method == "CONNECT":
        parts = urlsplit(prepared["url"])
        easy.set("REQUEST_TARGET", f"{parts.hostname}:{parts.port or (443 if parts.scheme == 'https' else 80)}")
    if kind == "data" or (method == "POST" and kind == "none"):
        payload = payload or b""
        easy.set("POST", 1)
        easy.set("POSTFIELDSIZE_LARGE", len(payload))
        easy.set("POSTFIELDS", payload)
    elif kind == "multipart":
        easy.multipart(payload)
    elif kind == "file":
        stream = open(payload, "rb")
        easy.upload(stream, os.fstat(stream.fileno()).st_size)
    # libcurl's own GET, HEAD and POST follow the redirect rules of the protocol; anything else is named explicitly.
    native = "HEAD" if method == "HEAD" else "POST" if kind in ("data", "multipart") or method == "POST" and kind == "none" else "PUT" if kind == "file" else "GET"
    if method != native:
        easy.set("CUSTOMREQUEST", method)
    return stream


def send(prepared, run, workspace=None, emit=None):
    """Perform the exchange. The body goes to a private file; only a bounded part of it is returned as text."""
    settings = prepared["settings"]
    limit = max(1, int(settings["maxResponseMb"])) * 1024 * 1024
    heads, state = Heads(), dict(size=0, capped=False, events=None, block=0)
    jar = storage.cookie_lines(workspace) if workspace and settings["cookies"] else None
    path = storage.body_path(run)
    storage.folder(path.parent)
    stream = None
    with curl.Easy() as easy, open(path, "wb", opener=lambda name, flags: os.open(name, flags, 0o600)) as file:
        def body(data):
            if state["block"] != len(heads.blocks):
                # Another hop answered: the bytes so far belong to the redirect or the auth challenge.
                state.update(block=len(heads.blocks), size=0, events=None)
                file.seek(0)
                file.truncate()
                if emit and header(heads.last["headers"], "content-type").lower().startswith("text/event-stream"):
                    state["events"] = EventStream(emit)
                    emit(dict(type="open", status=heads.last["status"], reason=heads.last["reason"]))
            if state["events"]:
                state["events"].feed(data)
            room = limit - state["size"]
            if room < len(data):
                state["capped"] = True
                data = data[:room]
            file.write(data)
            state["size"] += len(data)
            return not state["capped"] or state["events"] is not None

        configure(easy, prepared, jar)
        easy.on_data("WRITEFUNCTION", body)
        easy.on_data("HEADERFUNCTION", heads.feed)
        try:
            stream = set_body(easy, prepared)
            code = easy.perform()
        finally:
            if stream:
                stream.close()
        file.flush()
        error = ""
        if code == curl.WRITE_ERROR and state["capped"]:
            code = curl.OK
        if code == curl.ABORTED and cancelled:
            error = "" if state["events"] else "Cancelled."
        elif code:
            detail = easy.message(code)
            error = HINTS.get(code, detail)
            if error != detail:
                error += "\n" + detail
        if jar is not None:
            storage.cookies_merge(workspace, jar, easy.info("COOKIELIST"))
        micro = {key: (easy.info(name) or 0) / 1000 for key, name in dict(
            dns="NAMELOOKUP_TIME_T", connect="CONNECT_TIME_T", tls="APPCONNECT_TIME_T", firstByte="STARTTRANSFER_TIME_T",
            redirect="REDIRECT_TIME_T", total="TOTAL_TIME_T").items()}
        final = heads.last
        redirects, here = [], prepared["url"]
        for block in heads.blocks[:-1]:
            location = header(block["headers"], "location")
            if 300 <= block["status"] < 400 and location:
                here = urljoin(here, location)
                redirects.append(dict(status=block["status"], reason=block["reason"], url=here))
        mime = header(final["headers"], "content-type").split(";")[0].strip().lower()
        reason = final["reason"]
        if not reason and final["status"] in HTTPStatus._value2member_map_:
            reason = HTTPStatus(final["status"]).phrase
        response = dict(status=final["status"], reason=reason, version=curl.HTTP_VERSIONS.get(easy.info("HTTP_VERSION"), final["version"]),
                        headers=final["headers"], cookies=parse_cookies(heads.blocks), redirects=redirects, url=easy.info("EFFECTIVE_URL"),
                        time=micro["total"], timings=micro, size=state["size"], wireSize=easy.info("SIZE_DOWNLOAD_T") or 0, capped=state["capped"],
                        remote=f"{easy.info('PRIMARY_IP')}:{easy.info('PRIMARY_PORT')}" if easy.info("PRIMARY_IP") else "",
                        mime=mime, file=str(path) if state["size"] else "", error=error, errorCode=code, cancelled=cancelled)
    if not state["size"]:
        path.unlink(missing_ok=True)
    return response


BINARY = re.compile(r"^(image/(?!svg)|audio/|video/|font/|application/(pdf|zip|gzip|octet-stream|x-tar|vnd\.|msword|wasm))")


def text_of(response, limit=TEXT_LIMIT):
    """The decoded start of the body and whether more is on disk; None for binary content."""
    if not response["file"]:
        return "", False
    with open(response["file"], "rb") as file:
        data = file.read(limit + 1)
    more = len(data) > limit
    data = data[:limit]
    if BINARY.match(response["mime"]) or b"\0" in data[:4096] and "utf-16" not in header(response["headers"], "content-type").lower():
        return None, more
    charset = re.search(r"charset=\"?([\w.:-]+)", header(response["headers"], "content-type"), re.I)
    try:
        return data.decode(charset[1] if charset else "utf-8-sig", "replace"), more
    except LookupError:
        return data.decode("utf-8", "replace"), more


def websocket(prepared, workspace, emit):
    """Relay a WebSocket: frames to stdout, and one JSON command per line from stdin."""
    if not hasattr(curl.lib(), "curl_ws_recv") or curl.version() < (8, 11, 0):
        raise curl.CurlError(-1, "WebSocket needs libcurl 8.11 or newer.")
    heads = Heads()
    jar = storage.cookie_lines(workspace) if prepared["settings"]["cookies"] else None
    started, sent, received = time.monotonic(), 0, 0
    with curl.Easy() as easy:
        configure(easy, prepared, jar)
        easy.set("CONNECT_ONLY", 2)
        easy.on_data("HEADERFUNCTION", heads.feed)
        code = easy.perform()
        opened = time.monotonic()
        result = dict(status=heads.last["status"], reason=heads.last["reason"], headers=heads.last["headers"], time=(opened - started) * 1000, error="", errorCode=code)
        if code:
            detail = easy.message(code)
            return result | dict(error="Cancelled." if cancelled else HINTS.get(code, detail) + ("\n" + detail if code in HINTS else ""))
        emit(dict(type="open", **result))
        socket, parts, kind = easy.info("ACTIVESOCKET"), [], curl.WS_TEXT
        pending, reading, size = b"", True, 0
        while not cancelled:
            # TLS may hold decoded frames already, so always drain before waiting on the socket.
            try:
                chunk = easy.ws_receive()
            except curl.CurlError as error:
                if error.code != 52:
                    result["error"] = str(error)
                break
            if chunk:
                flags, data, last = chunk
                if flags & curl.WS_CLOSE:
                    emit(dict(type="message", way="system", text="Closed by the server" + (f" ({int.from_bytes(data[:2])})" if len(data) >= 2 else ""), time=time.time() * 1000))
                    break
                if flags & (curl.WS_PING | curl.WS_PONG):
                    continue
                kind = curl.WS_BINARY if flags & curl.WS_BINARY else curl.WS_TEXT
                size += len(data)
                if size <= 65536 + len(data):
                    parts.append(data)
                if last and not flags & curl.WS_CONT:
                    whole = b"".join(parts)
                    received += 1
                    emit(dict(type="message", way="in", event="binary" if kind == curl.WS_BINARY else "", size=size, time=time.time() * 1000,
                              text=whole[:4096].hex(" ") if kind == curl.WS_BINARY else whole[:65536].decode("utf-8", "replace")))
                    parts, size = [], 0
                continue
            try:
                ready = select.select([socket, *([0] if reading else [])], [], [], 1)[0]
            except InterruptedError:
                continue
            if 0 in ready:
                data = os.read(0, 65536)
                if not data:
                    break
                pending += data
                *lines, pending = pending.split(b"\n")
                for line in lines:
                    command = json.loads(line)
                    if command.get("op") == "close":
                        easy.ws_send(b"\x03\xe8", curl.WS_CLOSE)
                        reading = False
                        cancelled_soon(3)
                    elif isinstance(command.get("text"), str):
                        easy.ws_send(command["text"].encode())
                        sent += 1
                        emit(dict(type="message", way="out", text=command["text"][:65536], size=len(command["text"].encode()), time=time.time() * 1000))
        return result | dict(duration=(time.monotonic() - opened) * 1000, sent=sent, received=received)


def cancelled_soon(seconds):
    """Give the server a moment to answer a close frame, then stop waiting."""
    signal.signal(signal.SIGALRM, on_cancel)
    signal.alarm(seconds)


def die_with_parent():
    """Never outlive the shell: the kernel ends this process when its parent goes."""
    import ctypes
    ctypes.CDLL(None).prctl(1, signal.SIGKILL)
    if os.getppid() == 1:
        sys.exit(1)
