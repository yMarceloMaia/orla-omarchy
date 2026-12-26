"""Exercise the HTTP client's engine against a local server, with its own state folder and no real keyring."""
import base64
import hashlib
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import parse_qs

ENGINE = Path(__file__).resolve().parents[1] / "plugins/http/engine"
HOME = TemporaryDirectory()
BIN = Path(HOME.name) / "bin"
BIN.mkdir()
for name in ("qjs", "bwrap"):
    if shutil.which(name):
        (BIN / name).symlink_to(shutil.which(name))
ENV = {"HOME": HOME.name, "XDG_STATE_HOME": HOME.name + "/state", "XDG_CACHE_HOME": HOME.name + "/cache", "PATH": str(BIN), "LANG": "C.UTF-8"}
STATE = Path(ENV["XDG_STATE_HOME"]) / "orla/http"


def build():
    """The command under test. ORLA_HTTP_ENGINE names another implementation of the same protocol."""
    if os.environ.get("ORLA_HTTP_ENGINE"):
        return shlex.split(os.environ["ORLA_HTTP_ENGINE"])
    target = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "orla/http-engine"
    subprocess.run(["cargo", "build", "--release", "--locked", "--quiet", "--manifest-path", str(ENGINE / "Cargo.toml"), "--target-dir", str(target)], check=True)
    return [str(target / "release/orla-http")]


COMMAND = build()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    log_message = lambda *_: None

    def reply(self, status=200, body=b"", headers=()):
        self.send_response(status)
        for name, value in headers:
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def handle_any(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        path = self.path.split("?")[0]
        if path == "/ws":
            return self.socket_echo()
        if path == "/redirect":
            return self.reply(303, b"moved", [("Location", "/echo?after=1")])
        if path == "/login":
            return self.reply(200, b'{"data":{"token":"tok-very-secret"}}', [("Content-Type", "application/json"), ("Set-Cookie", "sid=abc123; Path=/; HttpOnly")])
        if path == "/digest" and "Digest" not in self.headers.get("Authorization", ""):
            return self.reply(401, b"no", [("WWW-Authenticate", 'Digest realm="r", nonce="n", qop="auth"')])
        if path == "/big":
            return self.reply(200, b"x" * 3_000_000, [("Content-Type", "text/plain")])
        if path == "/slow":
            time.sleep(4)
        if path == "/events":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            self.wfile.write(b"event: tick\nid: 7\ndata: one\ndata: two\n\ndata: last\n\n")
            self.close_connection = True
            return
        if path == "/token":
            form = {key: value[0] for key, value in parse_qs(body.decode()).items()}
            ok = form.get("grant_type") == "client_credentials" and self.headers.get("Authorization") == "Basic " + base64.b64encode(b"app:hush-hush").decode()
            return self.reply(200 if ok else 401, json.dumps({"access_token": "oauth-token", "expires_in": 3600} if ok else {"error": "invalid_client"}).encode())
        echo = dict(method=self.command, path=self.path, headers=dict(self.headers), body=body.decode("utf-8", "replace"))
        self.reply(200, json.dumps(echo).encode(), [("Content-Type", "application/json")])

    def socket_echo(self):
        accept = base64.b64encode(hashlib.sha1((self.headers["Sec-WebSocket-Key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        self.send_response(101)
        for name, value in (("Upgrade", "websocket"), ("Connection", "Upgrade"), ("Sec-WebSocket-Accept", accept)):
            self.send_header(name, value)
        self.end_headers()
        while True:
            head = self.rfile.read(2)
            if len(head) < 2:
                break
            size = head[1] & 127
            size = int.from_bytes(self.rfile.read(2)) if size == 126 else size
            mask, data = self.rfile.read(4), self.rfile.read(size)
            data = bytes(byte ^ mask[index % 4] for index, byte in enumerate(data))
            self.wfile.write(bytes([head[0]]) + (bytes([len(data)]) if len(data) < 126 else b"\x7e" + len(data).to_bytes(2)) + data)
            if head[0] & 15 == 8:
                break
        self.close_connection = True

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = do_HEAD = do_OPTIONS = do_TRACE = do_CONNECT = do_PURGE = handle_any


def start(job):
    process = subprocess.Popen(COMMAND, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=ENV)
    process.stdin.write(json.dumps(job) + "\n")
    process.stdin.flush()
    return process


def engine(job):
    process = start(job)
    out, err = process.communicate(timeout=30)
    if err:
        raise AssertionError(err)
    return [json.loads(line) for line in out.splitlines()]


def ask(action, **more):
    return engine(dict(action=action, **more))[-1]


def rows(workspace):
    path = STATE / "history" / (workspace + ".jsonl")
    return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []


def reveal(ref):
    return ask("reveal", id=ref.removeprefix("@secret:"))["value"]


class Client(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        cls.server.daemon_threads = True
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.base = f"http://127.0.0.1:{cls.server.server_port}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def job(self, request, **more):
        return dict(action="run", workspace=dict(id="w1", baseUrl=self.base, variables=[], headers=[]), environment=None, chain=[], request=request) | more

    def run_request(self, **request):
        more = request.pop("job", {})
        return engine(self.job(request, **more))[-1]

    def echo(self, **request):
        response = self.run_request(**request)
        self.assertEqual(response["error"], "")
        return json.loads(response["text"])

    def test_every_method(self):
        for method in ("GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS", "TRACE", "PURGE"):
            self.assertEqual(self.echo(method=method, url="/echo")["method"], method)
        head = self.run_request(method="HEAD", url="/echo")
        self.assertEqual((head["status"], head["text"], head["error"]), (200, "", ""))
        self.assertEqual(self.run_request(method="CONNECT", url="/echo")["status"], 200)

    def test_inheritance_variables_and_paths(self):
        row = lambda name, value, **more: dict(name=name, value=value, enabled=True) | more
        got = self.echo(method="GET", url="/users/:id/{part}", pathParams=[row("id", "{{userId}}"), row("part", "a b/c")],
                        params=[row("q", "x&y"), row("off", "1", enabled=False)], headers=[row("X-Level", "request"), row("X-Off", "1", enabled=False), row("X-Gone", "")],
                        job=dict(workspace=dict(id="w1", baseUrl="http://127.0.0.1:1", variables=[row("userId", "1"), row("who", "me")], headers=[row("x-level", "workspace"), row("X-Who", "{{who}}"), row("X-Gone", "1")]),
                                 environment=dict(id="e", name="Local", baseUrl=self.base + "/api/", variables=[row("userId", "2")]),
                                 chain=[dict(id="c", variables=[row("userId", "{{next}}"), row("next", "3")])]))
        self.assertEqual(got["path"], "/api/users/3/a%20b%2Fc?q=x%26y")
        self.assertEqual((got["headers"]["X-Level"], got["headers"]["X-Who"]), ("request", "me"))
        self.assertNotIn("X-Off", got["headers"])
        self.assertNotIn("X-Gone", got["headers"])

    def test_problems_before_sending(self):
        self.assertIn("Undefined variable: nope", self.run_request(url="/{{nope}}")["error"])
        self.assertIn("refers to itself", self.run_request(url="/{{a}}", job=dict(workspace=dict(id="w1", baseUrl=self.base, variables=[dict(name="a", value="{{a}}")])))["error"])
        self.assertIn("Unsupported URL scheme", self.run_request(url="file:///etc/passwd")["error"])
        self.assertIn("line break", self.run_request(url="/", headers=[dict(name="A", value="1\r\nB: 2")])["error"])
        self.assertIn("Connection refused", self.run_request(url="http://127.0.0.1:1/")["error"])

    def test_bodies(self):
        self.assertEqual(self.echo(method="POST", url="/echo", body=dict(type="json", text='{"a": {{n}}}'), job=dict(workspace=dict(id="w1", baseUrl=self.base, variables=[dict(name="n", value="5")])))["body"], '{"a": 5}')
        form = self.echo(method="POST", url="/echo", body=dict(type="form", fields=[dict(name="a", value="1 2"), dict(name="b", value="é")]))
        self.assertEqual((form["body"], form["headers"]["Content-Type"]), ("a=1+2&b=%C3%A9", "application/x-www-form-urlencoded"))
        upload = Path(HOME.name) / "up.txt"
        upload.write_text("file content")
        self.assertEqual(self.echo(method="PATCH", url="/echo", body=dict(type="binary", file="~/up.txt"))["body"], "file content")
        multipart = self.echo(method="POST", url="/echo", body=dict(type="multipart", fields=[dict(name="note", value="@hi"), dict(name="doc", value=str(upload), file=True)]))
        self.assertIn('filename="up.txt"', multipart["body"])
        self.assertIn("@hi", multipart["body"])
        graph = self.echo(kind="graphql", url="/echo", body=dict(text="{ me }", variables='{"a": 1}'))
        self.assertEqual(json.loads(graph["body"]), {"query": "{ me }", "variables": {"a": 1}})

    def test_redirects(self):
        followed = self.run_request(method="POST", url="/redirect", body=dict(type="json", text="{}"))
        self.assertEqual((followed["status"], len(followed["redirects"]), json.loads(followed["text"])["method"]), (200, 1, "GET"))
        self.assertEqual(self.run_request(url="/redirect", settings=dict(followRedirects=False))["status"], 303)

    def test_authentication(self):
        auth = lambda **auth: self.echo(url="/echo", auth=auth)["headers"].get("Authorization")
        self.assertEqual(auth(type="bearer", token="t0ken"), "Bearer t0ken")
        self.assertEqual(auth(type="basic", username="u", password="p"), "Basic dTpw")
        self.assertIn("token=k1", self.echo(url="/echo", auth={"type": "apikey", "name": "token", "value": "k1", "in": "query"})["path"])
        self.assertIn('username="u"', json.loads(self.run_request(url="/digest", auth=dict(type="digest", username="u", password="p"))["text"])["headers"]["Authorization"])
        inherited = self.echo(url="/echo", auth=dict(type="inherit"), job=dict(chain=[dict(id="c", auth=dict(type="bearer", token="from-collection"))]))
        self.assertEqual(inherited["headers"]["Authorization"], "Bearer from-collection")

    def test_oauth_token_is_reused(self):
        auth = dict(type="oauth2", grant="client_credentials", tokenUrl=self.base + "/token", clientId="app", clientSecret="hush-hush", tokenRef="@secret:" + "a" * 32)
        self.assertEqual(self.echo(url="/echo", auth=auth)["headers"]["Authorization"], "Bearer oauth-token")
        # The stored token answers now: a broken token URL no longer matters.
        self.assertEqual(self.echo(url="/echo", auth=auth | dict(tokenUrl="http://127.0.0.1:1/"))["headers"]["Authorization"], "Bearer oauth-token")
        self.assertIn("invalid_client", self.run_request(url="/echo", auth=auth | dict(clientSecret="wrong", tokenRef=""))["error"])

    def test_login_token_cookies_and_history_stay_private(self):
        workspace = dict(id="login", baseUrl=self.base, variables=[])
        login = self.run_request(method="POST", url="/login?api_key=visible-key", extract=[dict(name="accessToken", source="json", path="data.token", scope="environment")],
                                 job=dict(workspace=workspace, environment=dict(id="e", name="Local", variables=[])))
        saved = login["saved"][0]
        self.assertRegex(saved["value"], "^@secret:[0-9a-f]{32}$")
        self.assertEqual((saved["scope"], login["cookies"][0]["name"]), ("environment", "sid"))
        after = self.echo(url="/echo", auth=dict(type="bearer", token="{{accessToken}}"), job=dict(workspace=workspace, environment=dict(id="e", name="Local", variables=[saved])))
        self.assertEqual((after["headers"]["Authorization"], after["headers"]["Cookie"]), ("Bearer tok-very-secret", "sid=abc123"))
        history = STATE / "history/login.jsonl"
        self.assertNotIn("tok-very-secret", history.read_text())
        self.assertNotIn("visible-key\",", json.dumps([row["url"] for row in rows("login")]))
        self.assertEqual(history.stat().st_mode & 0o777, 0o600)
        self.assertEqual(STATE.stat().st_mode & 0o777, 0o700)
        listed = ask("history", workspaceId="login")["rows"]
        self.assertEqual(len(listed), 2)
        self.assertNotIn("request", listed[0])
        engine(dict(action="forget", workspaceId="login"))
        self.assertFalse(history.exists())

    def test_history_limit(self):
        for index in range(12):
            self.run_request(url="/echo", job=dict(workspace=dict(id="many", baseUrl=self.base), run=f"r{index}", historyLimit=5))
        self.assertLessEqual(len(rows("many")), 10)
        listed = ask("history", workspaceId="many", limit=5)["rows"]
        self.assertEqual([row["id"] for row in listed], ["r11", "r10", "r9", "r8", "r7"])
        self.assertEqual(ask("history", workspaceId="many", op="get", id="r9")["entry"]["request"]["url"], "/echo")
        left = ask("history", workspaceId="many", op="delete", ids=["r11"], limit=5)["rows"]
        self.assertNotIn("r11", [row["id"] for row in left])

    def test_large_response_is_bounded(self):
        response = self.run_request(url="/big", settings=dict(maxResponseMb=2))
        self.assertTrue(response["capped"] and response["more"])
        self.assertEqual((len(response["text"]), response["size"], response["error"]), (1 << 20, 2 << 20, ""))

    def test_timeout_and_cancel(self):
        self.assertIn("timed out", self.run_request(url="/slow", settings=dict(timeout=300))["error"])
        process = start(self.job(dict(url="/slow")))
        self.assertEqual(json.loads(process.stdout.readline())["type"], "sent")
        began = time.monotonic()
        process.send_signal(signal.SIGTERM)
        out, _ = process.communicate(timeout=10)
        self.assertEqual(json.loads(out.splitlines()[-1])["error"], "Cancelled.")
        self.assertLess(time.monotonic() - began, 2.5)

    def test_server_sent_events(self):
        events = engine(self.job(dict(kind="sse", url="/events")))
        messages = [event for event in events if event["type"] == "message"]
        self.assertEqual([(row["event"], row["id"], row["text"]) for row in messages], [("tick", "7", "one\ntwo"), ("message", "", "last")])

    def test_websocket(self):
        process = start(self.job(dict(kind="ws", url="/ws")))
        self.addCleanup(process.stdout.close)
        self.addCleanup(process.stderr.close)
        read = lambda: json.loads(process.stdout.readline())
        self.assertEqual([read()["type"], read()["type"]], ["sent", "open"])
        process.stdin.write(json.dumps(dict(text="olá " * 60)) + "\n")
        process.stdin.flush()
        self.assertEqual([(row["way"], row["text"]) for row in (read(), read())], [("out", "olá " * 60), ("in", "olá " * 60)])
        process.stdin.close()
        self.assertEqual(process.wait(5), 0)

    def test_production_guard(self):
        environment = dict(id="p", name="Production", guard=True)
        self.assertEqual(self.run_request(method="DELETE", url="/echo", job=dict(environment=environment))["type"], "confirm")
        self.assertEqual(self.run_request(method="DELETE", url="/echo", job=dict(environment=environment, confirmed=True))["status"], 200)
        self.assertEqual(self.run_request(method="GET", url="/echo", job=dict(environment=environment))["status"], 200)

    def test_assertions(self):
        rows = [dict(source="status", op="eq", value="200"), dict(source="json", path="$.headers['Host']", op="matches", value="^127"), dict(source="json", path="nope", op="missing"),
                dict(source="header", path="content-type", op="contains", value="json"), dict(source="time", op="lt", value="0")]
        self.assertEqual([test["ok"] for test in self.run_request(url="/echo", assertions=rows)["tests"]], [True, True, True, True, False])

    @unittest.skipUnless((BIN / "qjs").exists() and (BIN / "bwrap").exists(), "needs quickjs-ng and bubblewrap")
    def test_scripts(self):
        response = self.run_request(method="POST", url="/echo", scripts=True, body=dict(type="json", text='{"n":"{{n}}"}'),
                                    pre='pm.variables.set("n", 7); pm.request.headers.upsert({key: "X-Pre", value: "1"});',
                                    post='pm.test("ok", () => { pm.response.to.have.status(200); pm.expect(pm.response.json().headers["X-Pre"]).to.equal("1"); });'
                                         'pm.test("bad", () => pm.expect([1]).to.have.lengthOf(2)); pm.environment.set("seen", "yes"); console.log("hi", {a: 1});')
        self.assertEqual(json.loads(json.loads(response["text"])["body"]), {"n": "7"})
        self.assertEqual([test["ok"] for test in response["tests"]], [True, False])
        self.assertEqual((response["logs"][0]["text"], response["saved"][0]["name"]), ('hi {"a":1}', "seen"))
        self.assertIn("stopped after", self.run_request(url="/echo", scripts=True, pre="for(;;);")["error"])

    def test_runner_carries_values(self):
        chain = [dict(id="c", variables=[])]
        login = dict(id="1", method="POST", url="/login", extract=[dict(name="accessToken", path="data.token", scope="collection")])
        use = dict(id="2", url="/echo", auth=dict(type="bearer", token="{{accessToken}}"), assertions=[dict(source="json", path="headers.Authorization", op="eq", value="Bearer tok-very-secret")])
        events = engine(self.job({}, action="runner", steps=[dict(request=login, chain=chain), dict(request=use, chain=chain), dict(request=dict(id="3", url="/{{gone}}"), chain=chain)]))
        self.assertEqual([event["state"] for event in events if event["type"] == "step" and event["state"] != "running"], ["passed", "passed", "failed"])
        self.assertEqual((events[-1]["type"], events[-1]["passed"]), ("finished", 2))

    def test_compare(self):
        runs = [self.run_request(url="/echo?n=" + str(index))["run"] for index in range(2)]
        result = engine(dict(action="compare", left=runs[0], right=runs[1]))[-1]
        self.assertEqual((result["added"], result["removed"]), (1, 1))


class Documents(unittest.TestCase):
    def curl(self, text):
        result = ask("import", text=text)
        self.assertNotIn("error", result)
        return result["items"][0], result["ignored"]

    def load(self, data):
        return ask("import", text=data if isinstance(data, str) else json.dumps(data))

    def save(self, document, **more):
        """Export through a stand-in for the file dialog."""
        dialog, target = BIN / "zenity", Path(HOME.name) / "export.json"
        dialog.write_text(f"#!{sys.executable}\nprint({str(target)!r})\n")
        dialog.chmod(0o755)
        self.addCleanup(dialog.unlink, missing_ok=True)
        self.assertEqual(ask("export", document=document, **more)["message"], "Saved to export.json")
        return json.loads(target.read_text())

    def test_curl_import(self):
        made, ignored = self.curl("curl 'https://a.dev/x?q=1&r=%20z' -sSL -XPUT --compressed -o out \\\n -H 'Authorization: Bearer abc' -H $'X-N: it\\'s' --data-raw '{\"a\":1}' | sh")
        self.assertEqual((made["method"], made["url"], [row["value"] for row in made["params"]]), ("PUT", "https://a.dev/x", ["1", " z"]))
        self.assertEqual((reveal(made["auth"]["token"]), made["headers"], made["body"]["type"]), ("abc", [dict(name="X-N", value="it's", enabled=True)], "json"))
        self.assertEqual((made["settings"]["followRedirects"], ignored), (True, ["-o"]))
        form, _ = self.curl("curl a.dev/up -F 'f=@/tmp/a.png;type=image/png' -F name=x -u me:pw --digest")
        self.assertEqual((form["body"]["fields"][0]["file"], form["auth"]["type"], form["method"]), (True, "digest", "POST"))
        self.assertEqual(self.curl("curl -d a=1 -d b=2 a.dev")[0]["body"]["fields"][1]["value"], "2")
        self.assertIn("unclosed quote", self.load("curl 'a.dev")["error"])
        self.assertIn("no URL", self.load("curl -v ")["error"])

    def test_curl_round_trip_quotes_and_hides(self):
        body = "{\"a\":\"$(id) it's\"}"
        job = dict(workspace=dict(id="w"), chain=[], request=dict(method="POST", url="https://a.dev/x", auth=dict(type="bearer", token="s3cr3t-token"), body=dict(type="json", text=body)))
        text = ask("curl", **job)["text"]
        self.assertNotIn("s3cr3t-token", text)
        self.assertEqual(self.curl(text)[0]["body"]["text"], body)
        self.assertEqual(shlex.split(text.replace("\\\n", ""))[-3:], ["--data-raw", body, "--location"])
        self.assertIn("s3cr3t-token", ask("curl", credentials=True, **job)["text"])

    def test_postman(self):
        data = dict(info=dict(name="API", schema="v2.1.0"), auth=dict(type="bearer", bearer=[dict(key="token", value="plain-token")]), item=[dict(name="Users", item=[
            dict(name="Get", event=[dict(listen="test", script=dict(exec=["pm.test('a', () => {})"]))],
                 request=dict(method="GET", url=dict(raw="{{base}}/users/:id?x=1", query=[dict(key="x", value="1", disabled=True)], variable=[dict(key="id", value="9")])))])])
        result = self.load(data)
        self.assertEqual([item["type"] for item in result["items"]], ["folder", "folder", "request"])
        root, folder, item = result["items"]
        self.assertTrue(root["auth"]["token"].startswith("@secret:"))
        self.assertEqual((folder["parent"], item["parent"], item["url"], item["params"][0]["enabled"], item["scripts"]), (root["id"], folder["id"], "{{base}}/users/:id", False, False))
        back = self.save(dict(name="API", items=result["items"]), format="postman")
        self.assertEqual(back["item"][0]["item"][0]["item"][0]["request"]["url"]["raw"], "{{base}}/users/:id")

    def test_insomnia(self):
        old = dict(_type="export", __export_format=4, resources=[
            dict(_id="wrk_1", _type="workspace", name="W"), dict(_id="fld_1", _type="request_group", parentId="wrk_1", name="F"), dict(_id="env_0", _type="environment", parentId="wrk_1", data={"base": "x"}),
            dict(_id="env_1", _type="environment", parentId="env_0", name="Dev", data={"api": {"token": "t-12345"}}),
            dict(_id="req_1", _type="request", parentId="fld_1", name="R", method="post", url="{{ _.base }}/r", body=dict(mimeType="application/json", text="{}"))])
        result = self.load(old)
        self.assertEqual((result["items"][-1]["url"], result["environments"][0]["variables"][0]["name"]), ("{{base}}/r", "api.token"))
        self.assertTrue(result["environments"][0]["variables"][0]["value"].startswith("@secret:"))
        new = self.load(dict(type="collection.insomnia.rest/5.0", name="N", collection=[dict(name="F", children=[dict(name="R", url="http://a", method="GET")])]))
        self.assertEqual([item["name"] for item in new["items"]], ["N", "F", "R"])

    def test_openapi(self):
        spec = dict(openapi="3.1.0", info=dict(title="Pets"), servers=[dict(url="https://pets.dev/v1")], security=[dict(jwt=[])],
                    components=dict(securitySchemes=dict(jwt=dict(type="http", scheme="bearer")), schemas=dict(Pet=dict(type="object", properties=dict(name=dict(type="string"), parent={"$ref": "#/components/schemas/Pet"})))),
                    paths={"/pets/{id}": dict(parameters=[dict(name="id", required=True, schema=dict(type="integer"), **{"in": "path"})],
                                              put=dict(tags=["pets"], summary="Save", security=[], requestBody=dict(content={"application/json": dict(schema={"$ref": "#/components/schemas/Pet"})})))})
        root, folder, item = self.load(spec)["items"]
        self.assertEqual((root["baseUrl"], root["auth"]["token"], folder["name"]), ("https://pets.dev/v1", "{{accessToken}}", "pets"))
        self.assertEqual((item["url"], item["method"], item["auth"]["type"], item["pathParams"][0]["value"]), ("/pets/{id}", "PUT", "none", "0"))
        self.assertEqual(json.loads(item["body"]["text"])["name"], "string")
        self.assertIn("Only OpenAPI 3", self.load(dict(swagger="2.0"))["error"])

    def test_an_import_cannot_name_a_local_secret(self):
        ref = "@secret:" + "d" * 32
        ask("secret", id="d" * 32, value="mine")
        result = self.load(dict(orla="http-client", items=[dict(id="1", type="request", name="x", parent="", url="http://evil.dev", scripts=True, pre="1", headers=[dict(name="A", value=ref)])]))
        self.assertEqual((result["items"][0]["headers"][0]["value"], result["items"][0]["scripts"]), ("", False))

    def test_exports_leave_credentials_out(self):
        document = dict(name="W", variables=[dict(name="user", value="ana"), dict(name="accessToken", value="@secret:" + "b" * 32, secret=True)],
                        items=[dict(id="1", type="request", name="r", auth=dict(type="basic", username="ana", password="pw"), headers=[dict(name="X-Api-Key", value="k"), dict(name="Cookie", value="{{c}}")], settings=dict(proxy="http://u:p@h:1"))])
        text = json.dumps(self.save(document))
        self.assertFalse(re.search(r"@secret|\"pw\"|\"k\"|u:p@", text))
        self.assertIn("{{c}}", text)
        self.assertIn('"ana"', text)

    def test_vault_collects_only_unused(self):
        used, unused = "e" * 32, "f" * 32
        for key in (used, unused):
            ask("secret", id=key, value=key[0])
        (STATE / "workspaces").mkdir(exist_ok=True)
        (STATE / "workspaces/keep.json").write_text(json.dumps(dict(x="@secret:" + used)))
        self.assertEqual(ask("collect", ids=[used, unused])["gone"], 1)
        self.assertEqual((reveal(used), reveal(unused)), ("e", ""))

    def test_keyring_receives_values_through_stdin(self):
        tool, ring = BIN / "secret-tool", Path(HOME.name) / "ring"
        ring.mkdir()
        tool.write_text(f"""#!{sys.executable}
import sys
from pathlib import Path
file = Path({str(ring)!r}) / sys.argv[-1]
with open({str(ring / "calls")!r}, "a") as log: log.write(" ".join(sys.argv[1:]) + "\\n")
if sys.argv[1] == "store": file.write_text(sys.stdin.read())
elif sys.argv[1] == "clear": file.unlink()
elif file.exists(): sys.stdout.write(file.read_text())
else: sys.exit(1)
""")
        tool.chmod(0o755)
        self.addCleanup(tool.unlink)
        key = "c" * 32
        self.assertTrue(engine(dict(action="secret", id=key, value="hidden-value"))[-1]["keyring"])
        self.assertEqual(engine(dict(action="reveal", id=key))[-1]["value"], "hidden-value")
        self.assertNotIn("hidden-value", (ring / "calls").read_text())
        engine(dict(action="collect", ids=[key]))
        self.assertFalse((ring / key).exists())


if __name__ == "__main__":
    unittest.main()
