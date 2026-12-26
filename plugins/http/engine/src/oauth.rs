//! OAuth 2.0 tokens: client credentials, password, authorization code with PKCE, and refresh.
use crate::resolve::{Body, Context, Prepared, basic};
use crate::transfer::{self, Emit};
use crate::util::*;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::io::{Read, Write};
use std::net::TcpListener;
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

const WAIT: Duration = Duration::from_secs(180);

pub fn held(context: &Context, auth: &Value) -> Value {
    secret_id(auth.str("tokenRef")).and_then(|id| context.vault.get(id)).and_then(|text| serde_json::from_str(&text).ok()).unwrap_or_default()
}

fn web(url: &str) -> bool {
    url.starts_with("https://") || url.starts_with("http://")
}

fn request_token(context: &Context, auth: &Value, grant: &str, more: &[(&str, String)], run: &str) -> Result<String> {
    let value = |key: &str| -> Result<String> { Ok(context.field(auth, key)?.trim().to_string()) };
    let (url, client, secret) = (value("tokenUrl")?, value("clientId")?, value("clientSecret")?);
    if !web(&url) {
        return refuse("Enter the OAuth token URL.");
    }
    context.hide(&secret);
    let mut headers = vec![("Accept".to_string(), "application/json".to_string()), ("Content-Type".into(), "application/x-www-form-urlencoded".into())];
    let mut fields = vec![("grant_type".to_string(), grant.to_string())];
    fields.extend(more.iter().map(|(name, value)| (name.to_string(), value.clone())));
    if auth.str("clientAuth") == "body" || secret.is_empty() {
        fields.push(("client_id".into(), client));
        if !secret.is_empty() {
            fields.push(("client_secret".into(), secret));
        }
    } else {
        headers.push(("Authorization".into(), format!("Basic {}", basic(&client, &secret))));
    }
    if grant != "authorization_code" {
        for key in ["scope", "audience"] {
            let text = value(key)?;
            if !text.is_empty() {
                fields.push((key.into(), text));
            }
        }
    }
    let settings = merge(context.settings()?, json!({"followRedirects": false, "maxResponseMb": 1}));
    let prepared = Prepared { kind: "http".into(), method: "POST".into(), url, headers, settings, body: Body::Data(form(&fields).into_bytes()), digest: None, warnings: vec![] };
    let answer = transfer::send(&prepared, &format!("{}-oauth", clip(run, 58)), None, None)?;
    let text = transfer::text_of(&answer, transfer::TEXT_LIMIT)?.0.unwrap_or_default();
    let _ = std::fs::remove_file(answer.str("file"));
    if answer.on("error") {
        return refuse(format!("The token request failed. {}", answer.str("error")));
    }
    let data: Value = serde_json::from_str(&text).unwrap_or_else(|_| Value::Object(parse_query(&text).into_iter().rev().map(|(name, value)| (name, value.into())).collect()));
    if !data.on("access_token") {
        let detail = if data.on("error_description") { data.text("error_description") } else { data.text("error") };
        return refuse(format!("The token server answered {}. {}", answer["status"], clip(&detail, 300)).trim().to_string());
    }
    let lifetime = data.number("expires_in", 0);
    let refresh = more.iter().find(|(name, _)| *name == "refresh_token").map(|(_, value)| value.clone()).unwrap_or_default();
    let access = data.text("access_token");
    let token = json!({"access": access, "refresh": if data.on("refresh_token") { data.text("refresh_token") } else { refresh }, "expires": if lifetime > 0 { now() + lifetime as f64 } else { 0.0 }});
    // Stored under the reference the document already holds, so several requests share one token.
    if let Some(id) = secret_id(auth.str("tokenRef")) {
        context.vault.put(id, &token.to_string())?;
    }
    Ok(access)
}

/// Signs in through the browser. The answer comes back to a one-request listener on this computer.
fn authorize(context: &Context, auth: &Value, run: &str, emit: Emit) -> Result<String> {
    let value = |key: &str| -> Result<String> { Ok(context.field(auth, key)?.trim().to_string()) };
    let page = value("authUrl")?;
    if !web(&page) {
        return refuse("Enter the OAuth authorization URL.");
    }
    let port = value("redirectPort")?;
    let Ok(port) = (if port.is_empty() { Ok(0) } else { port.parse::<u16>() }) else {
        return refuse("The redirect port must be a number.");
    };
    let (verifier, state) = (base64(&random::<48>(), true), base64(&random::<24>(), true));
    let challenge = base64(&Sha256::digest(verifier.as_bytes()), true);
    let server = TcpListener::bind(("127.0.0.1", port))?;
    server.set_nonblocking(true)?;
    let redirect = format!("http://127.0.0.1:{}/callback", server.local_addr()?.port());
    let mut query: Vec<(String, String)> = [("response_type", "code".to_string()), ("client_id", value("clientId")?), ("redirect_uri", redirect.clone()), ("state", state.clone()),
        ("code_challenge", challenge), ("code_challenge_method", "S256".into())].map(|(name, value)| (name.to_string(), value)).into();
    for key in ["scope", "audience"] {
        let text = value(key)?;
        if !text.is_empty() {
            query.push((key.into(), text));
        }
    }
    emit(json!({"type": "progress", "text": "Waiting for you to sign in through the browser…"}));
    let address = format!("{page}{}{}", if page.contains('?') { '&' } else { '?' }, form(&query));
    let mut opener = Command::new("xdg-open");
    std::os::unix::process::CommandExt::process_group(opener.arg(address).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()), 0).spawn()?;
    let started = Instant::now();
    while started.elapsed() < WAIT && !transfer::cancelled() {
        let Ok((mut peer, _)) = server.accept() else {
            std::thread::sleep(Duration::from_millis(100));
            continue;
        };
        let _ = peer.set_nonblocking(false);
        let _ = peer.set_read_timeout(Some(Duration::from_secs(3)));
        let mut buffer = [0; 8192];
        let Ok(count) = peer.read(&mut buffer) else { continue };
        let text = String::from_utf8_lossy(&buffer[..count]);
        let target = Url::parse(text.lines().next().unwrap_or("").split(' ').nth(1).unwrap_or(""));
        let answer = parse_query(&target.query);
        let field = |name: &str| answer.iter().find(|(key, _)| key == name).map(|(_, value)| value.clone());
        let mine = target.path == "/callback" && field("state").as_deref() == Some(&state);
        let code = field("code").filter(|_| mine);
        let words = if code.is_some() { "You can close this tab and return to Orla." } else { "This sign-in was not completed." };
        let _ = peer.write_all(format!("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n<p>{words}").as_bytes());
        drop(peer);
        if !mine {
            continue;
        }
        let Some(code) = code else {
            let reason = field("error_description").or(field("error")).unwrap_or("unknown reason".into());
            return refuse(format!("Sign-in was refused: {}", clip(&reason, 300)));
        };
        return request_token(context, auth, "authorization_code", &[("code", code), ("redirect_uri", redirect), ("code_verifier", verifier)], run);
    }
    refuse(if transfer::cancelled() { "Cancelled." } else { "Sign-in timed out." })
}

pub fn token(context: &Context, auth: &Value, run: &str, emit: Emit, fresh: bool) -> Result<String> {
    if !fresh {
        let current = held(context, auth);
        let expires = current.get("expires").and_then(number).unwrap_or(0.0);
        if current.on("access") && (expires == 0.0 || expires > now() + 20.0) {
            return Ok(current.text("access"));
        }
        if current.on("refresh")
            && let Ok(access) = request_token(context, auth, "refresh_token", &[("refresh_token", current.text("refresh"))], run) {
            return Ok(access);
        }
    }
    match auth.str("grant") {
        "authorization_code" => authorize(context, auth, run, emit),
        "password" => request_token(context, auth, "password", &[("username", context.field(auth, "username")?), ("password", context.field(auth, "password")?)], run),
        "" => request_token(context, auth, "client_credentials", &[], run),
        grant => request_token(context, auth, grant, &[], run),
    }
}
