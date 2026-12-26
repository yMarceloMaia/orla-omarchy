//! One HTTP exchange or one WebSocket session through libcurl.
use crate::curl::{self, Content, Easy, Handler, Part};
use crate::regex;
use crate::resolve::{Body, Headers, Prepared, expand_home, header};
use crate::storage;
use crate::util::*;
use serde_json::{Value, json};
use std::fs::File;
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Instant;

pub const TEXT_LIMIT: usize = 1024 * 1024;
static CANCELLED: AtomicBool = AtomicBool::new(false);

pub fn cancelled() -> bool {
    CANCELLED.load(Ordering::Relaxed)
}

extern "C" fn on_signal(_: libc::c_int) {
    CANCELLED.store(true, Ordering::Relaxed);
}

fn on(signal: libc::c_int) {
    // Without SA_RESTART, so a blocked wait returns and notices.
    unsafe {
        let mut action: libc::sigaction = std::mem::zeroed();
        action.sa_sigaction = on_signal as *const () as usize;
        libc::sigaction(signal, &action, std::ptr::null_mut());
    }
}

pub fn watch_for_cancel() {
    on(libc::SIGTERM);
    on(libc::SIGINT);
}

pub type Emit<'a> = &'a dyn Fn(Value);

fn hint(code: curl::Code) -> Option<&'static str> {
    Some(match code {
        5 => "The proxy address could not be resolved.",
        6 => "The host name could not be resolved.",
        7 => "Connection refused. Check that the server is running and the port is right.",
        28 => "The request timed out.",
        35 => "The TLS handshake failed.",
        47 => "Too many redirects.",
        52 => "The server closed the connection without a reply.",
        56 => "The connection was interrupted.",
        58 => "The client certificate could not be used.",
        60 => "The server certificate is not trusted. Add its CA in the request settings, or turn off verification for this environment.",
        77 => "The CA certificate file could not be read.",
        _ => return None,
    })
}

fn explain(easy: &Easy, code: curl::Code) -> String {
    let detail = easy.message(code);
    match hint(code) {
        Some(hint) if hint != detail => format!("{hint}\n{detail}"),
        _ => detail,
    }
}

fn phrase(status: i64) -> &'static str {
    match status {
        100 => "Continue", 101 => "Switching Protocols", 102 => "Processing", 103 => "Early Hints",
        200 => "OK", 201 => "Created", 202 => "Accepted", 203 => "Non-Authoritative Information", 204 => "No Content", 205 => "Reset Content", 206 => "Partial Content",
        207 => "Multi-Status", 208 => "Already Reported", 226 => "IM Used",
        300 => "Multiple Choices", 301 => "Moved Permanently", 302 => "Found", 303 => "See Other", 304 => "Not Modified", 305 => "Use Proxy", 307 => "Temporary Redirect", 308 => "Permanent Redirect",
        400 => "Bad Request", 401 => "Unauthorized", 402 => "Payment Required", 403 => "Forbidden", 404 => "Not Found", 405 => "Method Not Allowed", 406 => "Not Acceptable",
        407 => "Proxy Authentication Required", 408 => "Request Timeout", 409 => "Conflict", 410 => "Gone", 411 => "Length Required", 412 => "Precondition Failed", 413 => "Content Too Large",
        414 => "URI Too Long", 415 => "Unsupported Media Type", 416 => "Range Not Satisfiable", 417 => "Expectation Failed", 418 => "I'm a Teapot", 421 => "Misdirected Request",
        422 => "Unprocessable Content", 423 => "Locked", 424 => "Failed Dependency", 425 => "Too Early", 426 => "Upgrade Required", 428 => "Precondition Required", 429 => "Too Many Requests",
        431 => "Request Header Fields Too Large", 451 => "Unavailable For Legal Reasons",
        500 => "Internal Server Error", 501 => "Not Implemented", 502 => "Bad Gateway", 503 => "Service Unavailable", 504 => "Gateway Timeout", 505 => "HTTP Version Not Supported",
        506 => "Variant Also Negotiates", 507 => "Insufficient Storage", 508 => "Loop Detected", 510 => "Not Extended", 511 => "Network Authentication Required",
        _ => "",
    }
}

#[derive(Default, Clone)]
struct Head {
    version: String,
    status: i64,
    reason: String,
    headers: Headers,
}

/// The header blocks of every hop: redirects, digest challenges and the final answer.
#[derive(Default)]
struct Heads(Vec<Head>);

impl Heads {
    fn feed(&mut self, line: &[u8]) {
        let text = String::from_utf8_lossy(line);
        let text = text.trim_end_matches(['\r', '\n']);
        if text.starts_with("HTTP/") {
            let mut parts = text.splitn(3, ' ');
            let version = parts.next().unwrap_or("").to_string();
            self.0.push(Head { version, status: parts.next().and_then(|code| code.parse().ok()).unwrap_or(0), reason: parts.next().unwrap_or("").into(), headers: vec![] });
        } else if let (Some((name, value)), Some(last)) = (text.split_once(':'), self.0.last_mut()) {
            last.headers.push((name.into(), value.trim().into()));
        }
    }

    fn last(&self) -> Head {
        self.0.last().cloned().unwrap_or_default()
    }

    fn cookies(&self) -> Vec<Value> {
        self.0.iter().flat_map(|head| &head.headers).filter(|(name, _)| name.eq_ignore_ascii_case("set-cookie")).map(|(_, value)| {
            let mut parts = value.split(';');
            let (name, content) = parts.next().unwrap_or("").split_once('=').unwrap_or((value.split(';').next().unwrap_or(""), ""));
            json!({"name": name.trim(), "value": content.trim(), "attributes": parts.map(str::trim).collect::<Vec<_>>().join("; ")})
        }).collect()
    }
}

/// Incremental parser for text/event-stream.
#[derive(Default)]
struct EventStream {
    buffer: Vec<u8>,
    data: Vec<String>,
    event: String,
    id: String,
}

impl EventStream {
    fn feed(&mut self, chunk: &[u8], emit: Emit) {
        self.buffer.extend_from_slice(chunk);
        let mut from = 0;
        while let Some(length) = self.buffer[from..].iter().position(|byte| matches!(byte, b'\n' | b'\r')) {
            let end = from + length;
            // A carriage return at the very end may be half of a line break.
            if self.buffer[end] == b'\r' && end + 1 == self.buffer.len() {
                break;
            }
            let line = String::from_utf8_lossy(&self.buffer[from..end]).into_owned();
            from = end + if self.buffer[end..].starts_with(b"\r\n") { 2 } else { 1 };
            self.line(&line, emit);
        }
        self.buffer.drain(..from);
        self.buffer.truncate(TEXT_LIMIT);
    }

    fn line(&mut self, line: &str, emit: Emit) {
        if line.is_empty() {
            let (data, event, id) = (std::mem::take(&mut self.data), std::mem::take(&mut self.event), std::mem::take(&mut self.id));
            if !data.is_empty() {
                emit(json!({"type": "message", "way": "in", "event": if event.is_empty() { "message" } else { &event }, "id": id, "text": clip(&data.join("\n"), 65536), "time": now_ms()}));
            }
            return;
        }
        let (field, value) = line.split_once(':').unwrap_or((line, ""));
        let value = value.strip_prefix(' ').unwrap_or(value);
        match field {
            "data" => self.data.push(value.into()),
            "event" => self.event = value.into(),
            "id" => self.id = value.into(),
            _ => {}
        }
    }
}

fn configure(easy: &mut Easy, prepared: &Prepared, jar: Option<&Vec<String>>) -> Result<()> {
    let settings = &prepared.settings;
    let socket = prepared.kind == "ws";
    easy.text(curl::URL, &prepared.url)?;
    easy.text(curl::PROTOCOLS_STR, if socket { "http,https,ws,wss" } else { "http,https" })?;
    easy.text(curl::REDIR_PROTOCOLS_STR, "http,https")?;
    easy.long(curl::PATH_AS_IS, 1)?;
    easy.long(curl::CONNECTTIMEOUT_MS, settings.number("connectTimeout", 10000))?;
    easy.long(curl::TIMEOUT_MS, if socket || prepared.kind == "sse" { 0 } else { settings.number("timeout", 30000) })?;
    let verify = settings.on("verifyTls");
    easy.long(curl::SSL_VERIFYPEER, i64::from(verify))?;
    easy.long(curl::SSL_VERIFYHOST, if verify { 2 } else { 0 })?;
    for (option, key) in [(curl::CAINFO, "caFile"), (curl::SSLCERT, "certFile"), (curl::SSLKEY, "keyFile")] {
        if settings.on(key) {
            let path = expand_home(settings.str(key));
            if !Path::new(&path).is_file() {
                return Err(Fail::Curl(58, format!("Certificate file not found: {path}")));
            }
            easy.text(option, &path)?;
        }
    }
    if settings.on("keyPassword") {
        easy.text(curl::KEYPASSWD, settings.str("keyPassword"))?;
    }
    if settings.on("proxy") {
        easy.text(curl::PROXY, settings.str("proxy"))?;
        easy.long(curl::SUPPRESS_CONNECT_HEADERS, 1)?;
    }
    if settings.on("noProxy") {
        easy.text(curl::NOPROXY, settings.str("noProxy"))?;
    }
    if settings.on("followRedirects") && !socket {
        easy.long(curl::FOLLOWLOCATION, if curl::version() >= (8, 16, 0) { 2 } else { 1 })?;
        easy.long(curl::MAXREDIRS, settings.number("maxRedirects", 10))?;
    }
    if let Some(login) = &prepared.digest {
        easy.long(curl::HTTPAUTH, curl::DIGEST)?;
        easy.text(curl::USERPWD, login)?;
    }
    let has = |name: &str| prepared.headers.iter().any(|(key, _)| key.eq_ignore_ascii_case(name));
    let mut lines: Vec<String> = prepared.headers.iter().map(|(name, value)| if value.is_empty() { format!("{name}:") } else { format!("{name}: {value}") }).collect();
    if !socket {
        // Compressed answers are decoded on arrival; asking for "Expect" only adds a round trip to local APIs.
        if !has("accept-encoding") {
            easy.text(curl::ACCEPT_ENCODING, "")?;
        }
        if !has("expect") {
            lines.push("Expect:".into());
        }
        if matches!(prepared.body, Body::Data(_)) && !has("content-type") {
            lines.push("Content-Type:".into());
        }
    }
    easy.headers(&lines)?;
    if let Some(jar) = jar {
        easy.text(curl::COOKIEFILE, "")?;
        for line in jar {
            easy.text(curl::COOKIELIST, line)?;
        }
    }
    Ok(())
}

/// Sets the method and body, and returns the file to stream, if any.
fn set_body(easy: &mut Easy, prepared: &Prepared) -> Result<Option<File>> {
    let method = prepared.method.as_str();
    let mut stream = None;
    if matches!(method, "HEAD" | "CONNECT") {
        easy.long(curl::NOBODY, 1)?;
    }
    if method == "CONNECT" {
        let url = Url::parse(&prepared.url);
        let host = url.host();
        let host = if host.contains(':') { format!("[{host}]") } else { host };
        easy.text(curl::REQUEST_TARGET, &format!("{host}:{}", url.port().unwrap_or(if url.scheme == "https" { 443 } else { 80 })))?;
    }
    // libcurl's own GET, HEAD and POST follow the redirect rules of the protocol; anything else is named explicitly.
    let native = match &prepared.body {
        Body::Data(data) => {
            easy.post(data)?;
            "POST"
        }
        Body::Multipart(fields) => {
            let parts: Vec<Part> = fields.iter().map(|field| Part { name: field.name.clone(), mime: field.mime.clone(),
                content: if field.file { Content::File(field.value.clone()) } else { Content::Text(field.value.clone()) } }).collect();
            easy.multipart(&parts)?;
            "POST"
        }
        Body::File(path) => {
            let file = File::open(path)?;
            easy.upload(file.metadata()?.len())?;
            stream = Some(file);
            "PUT"
        }
        Body::None if method == "POST" => {
            easy.post(b"")?;
            "POST"
        }
        Body::None if method == "HEAD" => "HEAD",
        Body::None => "GET",
    };
    if method != native {
        easy.text(curl::CUSTOMREQUEST, method)?;
    }
    Ok(stream)
}

struct Receiver<'a> {
    heads: Heads,
    file: File,
    source: Option<File>,
    limit: u64,
    size: u64,
    capped: bool,
    events: Option<EventStream>,
    streamed: bool,
    block: usize,
    emit: Option<Emit<'a>>,
}

impl Handler for Receiver<'_> {
    fn header(&mut self, line: &[u8]) {
        self.heads.feed(line);
    }

    fn body(&mut self, data: &[u8]) -> bool {
        if self.block != self.heads.0.len() {
            // Another hop answered: the bytes so far belong to the redirect or the auth challenge.
            (self.block, self.size, self.events) = (self.heads.0.len(), 0, None);
            let _ = self.file.rewind();
            let _ = self.file.set_len(0);
            let last = self.heads.last();
            if let Some(emit) = self.emit
                && header(&last.headers, "content-type").to_lowercase().starts_with("text/event-stream") {
                (self.events, self.streamed) = (Some(EventStream::default()), true);
                emit(json!({"type": "open", "status": last.status, "reason": last.reason}));
            }
        }
        if let (Some(events), Some(emit)) = (&mut self.events, self.emit) {
            events.feed(data, emit);
        }
        let room = usize::try_from(self.limit - self.size).unwrap_or(usize::MAX);
        let kept = &data[..data.len().min(room)];
        self.capped |= room < data.len();
        if self.file.write_all(kept).is_err() {
            return false;
        }
        self.size += kept.len() as u64;
        !self.capped || self.events.is_some()
    }

    fn read(&mut self, buffer: &mut [u8]) -> usize {
        self.source.as_mut().and_then(|file| file.read(buffer).ok()).unwrap_or(0)
    }

    fn rewind(&mut self, offset: i64) -> bool {
        self.source.as_mut().is_some_and(|file| file.seek(SeekFrom::Start(offset.max(0) as u64)).is_ok())
    }

    fn cancelled(&self) -> bool {
        cancelled()
    }
}

/// Performs the exchange. The body goes to a private file; only a bounded part of it is later read as text.
pub fn send(prepared: &Prepared, run: &str, workspace: Option<&str>, emit: Option<Emit>) -> Result<Value> {
    let settings = &prepared.settings;
    let workspace = workspace.filter(|_| settings.on("cookies"));
    let jar = workspace.map(storage::cookie_lines).transpose()?;
    let path = storage::body_path(run)?;
    storage::folder(path.parent().unwrap_or(Path::new("/")))?;
    let file = storage::private().truncate(true).open(&path)?;
    let mut receiver = Receiver { heads: Heads::default(), file, source: None, limit: settings.number("maxResponseMb", 50).max(1) as u64 * 1024 * 1024,
        size: 0, capped: false, events: None, streamed: false, block: 0, emit };
    let outcome = (|| {
        let mut easy = Easy::new()?;
        configure(&mut easy, prepared, jar.as_ref())?;
        receiver.source = set_body(&mut easy, prepared)?;
        let mut code = easy.perform(&mut receiver);
        let mut error = String::new();
        if code == curl::WRITE_ERROR && receiver.capped {
            code = curl::OK;
        }
        if code == curl::ABORTED && cancelled() {
            if !receiver.streamed {
                error = "Cancelled.".into();
            }
        } else if code != curl::OK {
            error = explain(&easy, code);
        }
        if let (Some(workspace), Some(jar)) = (workspace, &jar) {
            storage::cookies_merge(workspace, jar, &easy.cookies())?;
        }
        let time = |info| easy.info(info) as f64 / 1000.0;
        let last = receiver.heads.last();
        let (mut here, mut redirects) = (Url::parse(&prepared.url), vec![]);
        for head in receiver.heads.0.iter().rev().skip(1).rev() {
            let location = header(&head.headers, "location");
            if (300..400).contains(&head.status) && !location.is_empty() {
                let next = here.join(location);
                here = Url::parse(&next);
                redirects.push(json!({"status": head.status, "reason": head.reason, "url": next}));
            }
        }
        let version = match easy.info(curl::HTTP_VERSION) {
            1 => "HTTP/1.0",
            2 => "HTTP/1.1",
            3 => "HTTP/2",
            30 => "HTTP/3",
            _ => &last.version,
        };
        let address = easy.info_text(curl::PRIMARY_IP);
        Ok(json!({
            "status": last.status, "reason": if last.reason.is_empty() { phrase(last.status) } else { &last.reason }, "version": version,
            "headers": last.headers, "cookies": receiver.heads.cookies(), "redirects": redirects, "url": easy.info_text(curl::EFFECTIVE_URL),
            "time": time(curl::TOTAL_TIME), "timings": {"dns": time(curl::NAMELOOKUP_TIME), "connect": time(curl::CONNECT_TIME), "tls": time(curl::APPCONNECT_TIME),
                "firstByte": time(curl::STARTTRANSFER_TIME), "redirect": time(curl::REDIRECT_TIME), "total": time(curl::TOTAL_TIME)},
            "size": receiver.size, "wireSize": easy.info(curl::SIZE_DOWNLOAD), "capped": receiver.capped,
            "remote": if address.is_empty() { String::new() } else { format!("{address}:{}", easy.info(curl::RESPONSE_PORT)) },
            "mime": header(&last.headers, "content-type").split(';').next().unwrap_or("").trim().to_lowercase(),
            "file": if receiver.size > 0 { path.to_string_lossy() } else { "".into() }, "error": error, "errorCode": code, "cancelled": cancelled(),
        }))
    })();
    if receiver.size == 0 {
        let _ = std::fs::remove_file(&path);
    }
    outcome
}

/// The value of a header in a response event.
pub fn header_of<'a>(response: &'a Value, name: &str) -> Option<&'a str> {
    response.list("headers").iter().find(|pair| pair[0].as_str().is_some_and(|key| key.eq_ignore_ascii_case(name))).and_then(|pair| pair[1].as_str())
}

/// The decoded start of the body and whether more is on disk; None for binary content.
pub fn text_of(response: &Value, limit: usize) -> Result<(Option<String>, bool)> {
    if !response.on("file") {
        return Ok((Some(String::new()), false));
    }
    let mut data = vec![];
    File::open(response.str("file"))?.take(limit as u64 + 1).read_to_end(&mut data)?;
    let more = data.len() > limit;
    data.truncate(limit);
    let kind = header_of(response, "content-type").unwrap_or("");
    let binary = regex!(r"^(image/(?!svg)|audio/|video/|font/|application/(pdf|zip|gzip|octet-stream|x-tar|vnd\.|msword|wasm))");
    if hit(binary, response.str("mime")) || data[..data.len().min(4096)].contains(&0) && !kind.to_lowercase().contains("utf-16") {
        return Ok((None, more));
    }
    let charset = group(regex!(r#"(?i)charset="?([\w.:-]+)"#), kind, 1).unwrap_or_default().to_lowercase();
    if ["iso-8859-1", "iso8859-1", "latin1", "latin-1", "l1"].contains(&charset.as_str()) {
        return Ok((Some(data.iter().map(|byte| *byte as char).collect()), more));
    }
    let encoding = encoding_rs::Encoding::for_label(charset.as_bytes()).unwrap_or(encoding_rs::UTF_8);
    Ok((Some(encoding.decode(&data).0.into_owned()), more))
}

struct Opening(Heads);

impl Handler for Opening {
    fn header(&mut self, line: &[u8]) {
        self.0.feed(line);
    }
    fn cancelled(&self) -> bool {
        cancelled()
    }
}

/// Relays a WebSocket: frames go to `emit`, and one JSON command per line comes from stdin.
pub fn websocket(prepared: &Prepared, workspace: &str, emit: Emit) -> Result<Value> {
    if curl::version() < (8, 11, 0) {
        return Err(Fail::Curl(-1, "WebSocket needs libcurl 8.11 or newer.".into()));
    }
    let jar = if prepared.settings.on("cookies") { Some(storage::cookie_lines(workspace)?) } else { None };
    let started = Instant::now();
    let mut opening = Opening(Heads::default());
    let mut easy = Easy::new()?;
    configure(&mut easy, prepared, jar.as_ref())?;
    easy.long(curl::CONNECT_ONLY, 2)?;
    let code = easy.perform(&mut opening);
    let opened = Instant::now();
    let head = opening.0.last();
    let mut result = json!({"status": head.status, "reason": head.reason, "headers": head.headers, "time": (opened - started).as_secs_f64() * 1000.0, "error": "", "errorCode": code});
    if code != curl::OK {
        result["error"] = if cancelled() { "Cancelled.".into() } else { explain(&easy, code).into() };
        return Ok(result);
    }
    emit(merge(json!({"type": "open"}), result.clone()));
    let (mut sent, mut received) = (0, 0);
    let (mut message, mut size) = (vec![], 0);
    let (mut pending, mut reading) = (crate::rest_of_input(), true);
    let mut closing: Option<Instant> = None;
    let socket = easy.info(curl::SOCKET) as libc::c_int;
    let system = |text: String| json!({"type": "message", "way": "system", "text": text, "time": now_ms()});
    while !cancelled() && closing.is_none_or(|since| since.elapsed().as_secs() < 3) {
        // TLS may hold decoded frames already, so always drain before waiting on the socket.
        match easy.ws_receive() {
            Err(Fail::Curl(code, text)) => {
                if code != i64::from(curl::GOT_NOTHING) {
                    result["error"] = text.into();
                }
                break;
            }
            Err(other) => return Err(other),
            Ok(Some((flags, data, last))) => {
                if flags & curl::WS_CLOSE != 0 {
                    let reason = data.get(..2).map(|code| format!(" ({})", u16::from_be_bytes([code[0], code[1]]))).unwrap_or_default();
                    emit(system(format!("Closed by the server{reason}")));
                    break;
                }
                if flags & (curl::WS_PING | curl::WS_PONG) != 0 {
                    continue;
                }
                let binary = flags & curl::WS_BINARY != 0;
                size += data.len();
                if message.len() < 65536 {
                    message.extend(data);
                }
                if last && flags & curl::WS_CONT == 0 {
                    received += 1;
                    let text = if binary { message.iter().take(4096).map(|byte| format!("{byte:02x}")).collect::<Vec<_>>().join(" ") }
                        else { String::from_utf8_lossy(&message[..message.len().min(65536)]).into_owned() };
                    emit(json!({"type": "message", "way": "in", "event": if binary { "binary" } else { "" }, "size": size, "time": now_ms(), "text": text}));
                    (message, size) = (vec![], 0);
                }
                continue;
            }
            Ok(None) => {}
        }
        while let Some(end) = pending.iter().position(|byte| *byte == b'\n') {
            let line: Vec<u8> = pending.drain(..=end).collect();
            let command: Value = serde_json::from_slice(&line).unwrap_or_default();
            if command.str("op") == "close" {
                easy.ws_send(&1000u16.to_be_bytes(), curl::WS_CLOSE)?;
                // Give the server a moment to answer, then stop waiting.
                (reading, closing) = (false, Some(Instant::now()));
            } else if let Some(text) = command.get("text").and_then(Value::as_str) {
                easy.ws_send(text.as_bytes(), curl::WS_TEXT)?;
                sent += 1;
                emit(json!({"type": "message", "way": "out", "text": clip(text, 65536), "size": text.len(), "time": now_ms()}));
            }
        }
        let watch = |fd| libc::pollfd { fd, events: libc::POLLIN, revents: 0 };
        // A negative descriptor is skipped.
        let mut ready = [watch(socket), watch(if reading { 0 } else { -1 })];
        unsafe { libc::poll(ready.as_mut_ptr(), 2, 1000) };
        if ready[1].revents != 0 {
            let mut buffer = [0u8; 65536];
            let count = unsafe { libc::read(0, buffer.as_mut_ptr().cast(), buffer.len()) };
            if count <= 0 {
                break;
            }
            pending.extend_from_slice(&buffer[..count as usize]);
        }
    }
    Ok(merge(result, json!({"duration": opened.elapsed().as_secs_f64() * 1000.0, "sent": sent, "received": received})))
}

/// Never outlive the shell: the kernel ends this process when its parent goes.
pub fn die_with_parent() {
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL);
        if libc::getppid() == 1 {
            std::process::exit(1);
        }
    }
}
