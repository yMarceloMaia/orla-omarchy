"""OAuth 2.0 tokens: client credentials, password, authorization code with PKCE, and refresh."""
import base64
import hashlib
import html
import json
import secrets
import socket
import subprocess
import time
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlsplit

import transfer
from resolve import REF, RequestError, basic

WAIT = 180


def held(context, auth):
    found = REF.fullmatch(auth.get("tokenRef") or "")
    try:
        return json.loads(context.vault.get(found[1]) or "{}") if found else {}
    except ValueError:
        return {}


def keep(context, auth, token):
    """Store under the reference the document already holds, so several requests share one token."""
    found = REF.fullmatch(auth.get("tokenRef") or "")
    if found:
        context.vault.put(json.dumps(token), found[1])


def request_token(context, auth, fields, run):
    value = lambda key: context.text(auth.get(key, "")).strip()
    url, client, secret = value("tokenUrl"), value("clientId"), value("clientSecret")
    if not url.startswith(("https://", "http://")):
        raise RequestError("Enter the OAuth token URL.")
    context.hide(secret)
    headers = [("Accept", "application/json"), ("Content-Type", "application/x-www-form-urlencoded")]
    if auth.get("clientAuth") == "body" or not secret:
        fields = fields | {"client_id": client} | ({"client_secret": secret} if secret else {})
    else:
        headers.append(("Authorization", "Basic " + basic(client, secret)))
    fields |= {key: value(key) for key in ("scope", "audience") if value(key) and fields["grant_type"] != "authorization_code"}
    settings = context.settings() | dict(followRedirects=False, maxResponseMb=1)
    answer = transfer.send(dict(method="POST", url=url, headers=headers, settings=settings, body="data", payload=urlencode(fields).encode()), run + "-oauth")
    text, _ = transfer.text_of(answer)
    if answer["file"]:
        Path(answer["file"]).unlink(missing_ok=True)
    if answer["error"]:
        raise RequestError("The token request failed. " + answer["error"])
    try:
        data = json.loads(text or "")
    except ValueError:
        data = {key: values[0] for key, values in parse_qs(text or "").items()}
    if not isinstance(data, dict) or not data.get("access_token"):
        detail = (data.get("error_description") or data.get("error")) if isinstance(data, dict) else ""
        raise RequestError(f"The token server answered {answer['status']}. {str(detail or '')[:300]}".strip())
    lifetime = str(data.get("expires_in") or "")
    token = dict(access=str(data["access_token"]), refresh=str(data.get("refresh_token") or fields.get("refresh_token") or ""),
                 expires=time.time() + int(lifetime) if lifetime.isdigit() else 0)
    keep(context, auth, token)
    return token


def authorize(context, auth, run, emit):
    """Sign in through the browser. The answer comes back to a one-request listener on this computer."""
    value = lambda key: context.text(auth.get(key, "")).strip()
    page = value("authUrl")
    if not page.startswith(("https://", "http://")):
        raise RequestError("Enter the OAuth authorization URL.")
    port = value("redirectPort")
    if port and not port.isdigit():
        raise RequestError("The redirect port must be a number.")
    verifier, state = secrets.token_urlsafe(48), secrets.token_urlsafe(24)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    with socket.create_server(("127.0.0.1", int(port or 0))) as server:
        redirect = f"http://127.0.0.1:{server.getsockname()[1]}/callback"
        query = dict(response_type="code", client_id=value("clientId"), redirect_uri=redirect, state=state, code_challenge=challenge, code_challenge_method="S256")
        query |= {key: value(key) for key in ("scope", "audience") if value(key)}
        emit(dict(type="progress", text="Waiting for you to sign in through the browser…"))
        subprocess.Popen(["xdg-open", page + ("&" if "?" in page else "?") + urlencode(query)], start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        deadline = time.monotonic() + WAIT
        server.settimeout(1)
        while time.monotonic() < deadline and not transfer.cancelled:
            try:
                peer, _ = server.accept()
            except TimeoutError:
                continue
            with peer:
                peer.settimeout(3)
                try:
                    line = peer.recv(8192).split(b"\r\n")[0].decode("ascii", "replace").split(" ")
                    parts = urlsplit(line[1]) if len(line) > 1 else urlsplit("")
                    answer = {key: values[0] for key, values in parse_qs(parts.query).items()}
                    mine = parts.path == "/callback" and secrets.compare_digest(answer.get("state", "").encode(), state.encode())
                    text = "You can close this tab and return to Orla." if mine and "code" in answer else "This sign-in was not completed."
                    peer.sendall(("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n<p>" + html.escape(text)).encode())
                except OSError:
                    continue
            if not mine:
                continue
            if "code" not in answer:
                raise RequestError("Sign-in was refused: " + (answer.get("error_description") or answer.get("error") or "unknown reason")[:300])
            return request_token(context, auth, dict(grant_type="authorization_code", code=answer["code"], redirect_uri=redirect, code_verifier=verifier), run)
    raise RequestError("Cancelled." if transfer.cancelled else "Sign-in timed out.")


def token(context, auth, run, emit, fresh=False):
    current = held(context, auth)
    if not fresh and current.get("access") and (not current.get("expires") or current["expires"] > time.time() + 20):
        return current["access"]
    if not fresh and current.get("refresh"):
        try:
            return request_token(context, auth, dict(grant_type="refresh_token", refresh_token=current["refresh"]), run)["access"]
        except RequestError:
            pass
    grant = auth.get("grant") or "client_credentials"
    if grant == "authorization_code":
        return authorize(context, auth, run, emit)["access"]
    fields = dict(grant_type=grant)
    if grant == "password":
        fields |= dict(username=context.text(auth.get("username", "")), password=context.text(auth.get("password", "")))
    return request_token(context, auth, fields, run)["access"]
