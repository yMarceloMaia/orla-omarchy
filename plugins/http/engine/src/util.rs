//! JSON helpers, URL pieces, and the few encodings the engine needs.
use fancy_regex::Regex;
use serde_json::{Map, Value};
use std::fmt::Write as _;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Output, Stdio};
use std::sync::mpsc;
use std::time::Duration;

/// What went wrong, and who should hear about it. `Request` and `Curl` are part of a response; the rest end the job.
#[derive(Debug)]
pub enum Fail {
    Request(String),
    Curl(i64, String),
    Job(String),
}

pub type Result<T> = std::result::Result<T, Fail>;

impl Fail {
    pub fn message(&self) -> &str {
        match self {
            Fail::Request(text) | Fail::Curl(_, text) | Fail::Job(text) => text,
        }
    }
}

impl From<std::io::Error> for Fail {
    fn from(error: std::io::Error) -> Self {
        let text = error.raw_os_error().map(|code| unsafe {
            std::ffi::CStr::from_ptr(libc::strerror(code)).to_string_lossy().into_owned()
        });
        Fail::Job(text.unwrap_or_else(|| "A file could not be read or written.".into()))
    }
}

pub fn job<T>(text: impl Into<String>) -> Result<T> {
    Err(Fail::Job(text.into()))
}

pub fn refuse<T>(text: impl Into<String>) -> Result<T> {
    Err(Fail::Request(text.into()))
}

#[macro_export]
macro_rules! regex {
    ($pattern:expr) => {{
        static CELL: std::sync::LazyLock<fancy_regex::Regex> = std::sync::LazyLock::new(|| fancy_regex::Regex::new($pattern).expect("valid pattern"));
        &*CELL
    }};
}

pub fn hit(pattern: &Regex, text: &str) -> bool {
    pattern.is_match(text).unwrap_or(false)
}

/// The text of one group of the first match.
pub fn group(pattern: &Regex, text: &str, index: usize) -> Option<String> {
    pattern.captures(text).ok().flatten()?.get(index).map(|found| found.as_str().to_string())
}

pub fn sensitive(name: &str) -> bool {
    hit(regex!(r"(?i)authorization|cookie|token|secret|passw|api[-_]?key|credential|session|signature|private[-_]?key"), name)
}

pub fn has_template(text: &str) -> bool {
    hit(regex!(r"\{\{\s*([$\w.-]+)\s*\}\}"), text)
}

/// The identifier inside "@secret:<id>", when that is the whole value.
pub fn secret_id(text: &str) -> Option<&str> {
    let id = text.strip_prefix("@secret:")?;
    is_secret_id(id).then_some(id)
}

pub fn is_secret_id(id: &str) -> bool {
    id.len() == 32 && id.bytes().all(|byte| matches!(byte, b'0'..=b'9' | b'a'..=b'f'))
}

/// Every secret identifier mentioned anywhere in a text.
pub fn secret_ids(text: &str) -> Vec<String> {
    text.match_indices("@secret:").filter_map(|(at, mark)| text.get(at + mark.len()..at + mark.len() + 32))
        .filter(|id| is_secret_id(id)).map(str::to_string).collect()
}

static EMPTY: Vec<Value> = Vec::new();

/// Lenient reading of documents that people and other programs write.
pub trait Json {
    fn str(&self, key: &str) -> &str;
    fn text(&self, key: &str) -> String;
    fn list(&self, key: &str) -> &Vec<Value>;
    fn on(&self, key: &str) -> bool;
    fn number(&self, key: &str, fallback: i64) -> i64;
}

impl Json for Value {
    /// A string field, or "" for anything else.
    fn str(&self, key: &str) -> &str {
        self.get(key).and_then(Value::as_str).unwrap_or("")
    }
    /// Any scalar as text; nothing and false are "".
    fn text(&self, key: &str) -> String {
        self.get(key).map(scalar).unwrap_or_default()
    }
    fn list(&self, key: &str) -> &Vec<Value> {
        self.get(key).and_then(Value::as_array).unwrap_or(&EMPTY)
    }
    fn on(&self, key: &str) -> bool {
        self.get(key).is_some_and(truthy)
    }
    fn number(&self, key: &str, fallback: i64) -> i64 {
        self.get(key).and_then(number).map_or(fallback, |value| value as i64)
    }
}

pub fn number(value: &Value) -> Option<f64> {
    match value {
        Value::Number(number) => number.as_f64(),
        Value::String(text) => text.trim().parse().ok(),
        Value::Bool(on) => Some(f64::from(*on)),
        _ => None,
    }
}

pub fn scalar(value: &Value) -> String {
    match value {
        Value::String(text) => text.clone(),
        Value::Number(number) => number.to_string(),
        Value::Bool(true) => "True".into(),
        Value::Null | Value::Bool(false) => String::new(),
        other => dumps(other),
    }
}

pub fn truthy(value: &Value) -> bool {
    match value {
        Value::Null => false,
        Value::Bool(on) => *on,
        Value::Number(number) => number.as_f64() != Some(0.0),
        Value::String(text) => !text.is_empty(),
        Value::Array(items) => !items.is_empty(),
        Value::Object(fields) => !fields.is_empty(),
    }
}

/// Copies the fields of `more` over those of `base`.
pub fn merge(mut base: Value, more: Value) -> Value {
    if let (Value::Object(base), Value::Object(more)) = (&mut base, more) {
        base.extend(more);
    }
    base
}

pub fn object(value: &mut Value) -> &mut Map<String, Value> {
    if !value.is_object() {
        *value = Value::Object(Map::new());
    }
    value.as_object_mut().expect("just made an object")
}

/// The list under a key, created when missing.
pub fn list_mut<'a>(value: &'a mut Value, key: &str) -> &'a mut Vec<Value> {
    let slot = object(value).entry(key).or_insert_with(|| Value::Array(vec![]));
    if !slot.is_array() {
        *slot = Value::Array(vec![]);
    }
    slot.as_array_mut().expect("just made a list")
}

/// One line of JSON with a space after commas and colons, as people write it.
pub fn dumps(value: &Value) -> String {
    let mut out = String::new();
    write_json(value, &mut out);
    out
}

fn write_json(value: &Value, out: &mut String) {
    match value {
        Value::Array(items) => {
            out.push('[');
            for (at, item) in items.iter().enumerate() {
                if at > 0 {
                    out.push_str(", ");
                }
                write_json(item, out);
            }
            out.push(']');
        }
        Value::Object(fields) => {
            out.push('{');
            for (at, (key, item)) in fields.iter().enumerate() {
                if at > 0 {
                    out.push_str(", ");
                }
                out.push_str(&quote_json(key));
                out.push_str(": ");
                write_json(item, out);
            }
            out.push('}');
        }
        other => out.push_str(&other.to_string()),
    }
}

pub fn quote_json(text: &str) -> String {
    Value::String(text.into()).to_string()
}

pub fn pretty(value: &Value) -> String {
    serde_json::to_string_pretty(value).unwrap_or_default()
}

/// Object keys in alphabetical order, at every level.
pub fn sorted(value: Value) -> Value {
    match value {
        Value::Object(fields) => {
            let mut fields: Vec<_> = fields.into_iter().collect();
            fields.sort_by(|left, right| left.0.cmp(&right.0));
            Value::Object(fields.into_iter().map(|(key, item)| (key, sorted(item))).collect())
        }
        Value::Array(items) => Value::Array(items.into_iter().map(sorted).collect()),
        other => other,
    }
}

// Percent encoding

pub fn encode(text: &str, safe: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for byte in text.bytes() {
        if byte.is_ascii_alphanumeric() || b"_.-~".contains(&byte) || safe.as_bytes().contains(&byte) {
            out.push(byte as char);
        } else {
            let _ = write!(out, "%{byte:02X}");
        }
    }
    out
}

pub fn encode_form(text: &str) -> String {
    encode(text, " ").replace(' ', "+")
}

pub fn form(pairs: &[(String, String)]) -> String {
    pairs.iter().map(|(name, value)| encode_form(name) + "=" + &encode_form(value)).collect::<Vec<_>>().join("&")
}

pub fn decode_form(text: &str) -> String {
    let bytes = text.as_bytes();
    let (mut out, mut at) = (Vec::with_capacity(bytes.len()), 0);
    while at < bytes.len() {
        let pair = (bytes[at] == b'%').then(|| bytes.get(at + 1..at + 3)).flatten()
            .filter(|pair| pair.iter().all(u8::is_ascii_hexdigit)).and_then(|pair| u8::from_str_radix(std::str::from_utf8(pair).ok()?, 16).ok());
        if let Some(byte) = pair {
            out.push(byte);
            at += 3;
        } else {
            out.push(if bytes[at] == b'+' { b' ' } else { bytes[at] });
            at += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

pub fn parse_query(text: &str) -> Vec<(String, String)> {
    text.split('&').filter(|part| !part.is_empty()).map(|part| {
        let (name, value) = part.split_once('=').unwrap_or((part, ""));
        (decode_form(name), decode_form(value))
    }).collect()
}

// URLs

#[derive(Clone, Default, Debug)]
pub struct Url {
    pub scheme: String,
    pub netloc: String,
    pub path: String,
    pub query: String,
    pub fragment: String,
}

impl Url {
    pub fn parse(text: &str) -> Url {
        let clean: String = text.chars().filter(|letter| !matches!(letter, '\t' | '\r' | '\n')).collect();
        let rest = clean.trim_start_matches(|letter: char| letter <= ' ');
        let mut url = Url::default();
        let mut rest = match rest.split_once(':') {
            Some((scheme, after)) if scheme.starts_with(|letter: char| letter.is_ascii_alphabetic())
                && scheme.chars().all(|letter| letter.is_ascii_alphanumeric() || "+-.".contains(letter)) => {
                url.scheme = scheme.to_ascii_lowercase();
                after
            }
            _ => rest,
        };
        if let Some(after) = rest.strip_prefix("//") {
            let end = after.find(['/', '?', '#']).unwrap_or(after.len());
            url.netloc = after[..end].into();
            rest = &after[end..];
        }
        let (rest, fragment) = rest.split_once('#').unwrap_or((rest, ""));
        let (path, query) = rest.split_once('?').unwrap_or((rest, ""));
        (url.path, url.query, url.fragment) = (path.into(), query.into(), fragment.into());
        url
    }

    pub fn host(&self) -> String {
        let place = self.netloc.rsplit('@').next().unwrap_or("");
        match place.strip_prefix('[') {
            Some(rest) => rest.split(']').next().unwrap_or("").to_ascii_lowercase(),
            None => place.split(':').next().unwrap_or("").to_lowercase(),
        }
    }

    pub fn port(&self) -> Option<u16> {
        let place = self.netloc.rsplit('@').next().unwrap_or("");
        place.rsplit(']').next().unwrap_or("").rsplit_once(':').and_then(|(_, port)| port.parse().ok())
    }

    /// Where a Location header leads from here.
    pub fn join(&self, location: &str) -> String {
        let next = Url::parse(location);
        if !next.scheme.is_empty() {
            return next.to_string();
        }
        if !next.netloc.is_empty() {
            return Url { scheme: self.scheme.clone(), ..next }.to_string();
        }
        let (path, query) = if next.path.is_empty() {
            (self.path.clone(), if next.query.is_empty() { self.query.clone() } else { next.query })
        } else if next.path.starts_with('/') {
            (next.path, next.query)
        } else {
            (self.path.rsplit_once('/').map_or("", |(folder, _)| folder).to_string() + "/" + &next.path, next.query)
        };
        let mut parts: Vec<&str> = vec![];
        let last = path.rsplit('/').next().unwrap_or("");
        for part in path.split('/') {
            match part {
                "." => {}
                ".." => {
                    if parts.len() > 1 {
                        parts.pop();
                    }
                }
                part => parts.push(part),
            }
        }
        if matches!(last, "." | "..") {
            parts.push("");
        }
        Url { scheme: self.scheme.clone(), netloc: self.netloc.clone(), path: parts.join("/"), query, fragment: next.fragment }.to_string()
    }
}

impl std::fmt::Display for Url {
    fn fmt(&self, out: &mut std::fmt::Formatter) -> std::fmt::Result {
        if !self.scheme.is_empty() {
            write!(out, "{}:", self.scheme)?;
        }
        if !self.netloc.is_empty() {
            write!(out, "//{}", self.netloc)?;
        }
        if !self.netloc.is_empty() && !self.path.is_empty() && !self.path.starts_with('/') {
            write!(out, "/")?;
        }
        write!(out, "{}", self.path)?;
        if !self.query.is_empty() {
            write!(out, "?{}", self.query)?;
        }
        if !self.fragment.is_empty() {
            write!(out, "#{}", self.fragment)?;
        }
        Ok(())
    }
}

// Bytes

pub fn base64(data: &[u8], url: bool) -> String {
    let table: &[u8; 64] = if url { b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_" } else { b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/" };
    let mut out = String::new();
    for chunk in data.chunks(3) {
        let bits = (u32::from(chunk[0]) << 16) | (u32::from(*chunk.get(1).unwrap_or(&0)) << 8) | u32::from(*chunk.get(2).unwrap_or(&0));
        for at in 0..4 {
            if at <= chunk.len() {
                out.push(table[(bits >> (18 - 6 * at) & 63) as usize] as char);
            } else if !url {
                out.push('=');
            }
        }
    }
    out
}

pub fn random<const SIZE: usize>() -> [u8; SIZE] {
    let mut bytes = [0; SIZE];
    std::fs::File::open("/dev/urandom").and_then(|mut file| file.read_exact(&mut bytes)).expect("the system random source");
    bytes
}

pub fn hex(data: &[u8]) -> String {
    data.iter().fold(String::new(), |mut out, byte| {
        let _ = write!(out, "{byte:02x}");
        out
    })
}

/// A random UUID without its dashes.
pub fn new_id() -> String {
    let mut bytes = random::<16>();
    bytes[6] = bytes[6] & 0x0f | 0x40;
    bytes[8] = bytes[8] & 0x3f | 0x80;
    hex(&bytes)
}

pub fn uuid() -> String {
    let id = new_id();
    format!("{}-{}-{}-{}-{}", &id[..8], &id[8..12], &id[12..16], &id[16..20], &id[20..])
}

pub fn now() -> f64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0.0, |since| since.as_secs_f64())
}

pub fn now_ms() -> f64 {
    now() * 1000.0
}

/// At most this many bytes, cut between characters.
pub fn clip(text: &str, characters: usize) -> &str {
    text.char_indices().nth(characters).map_or(text, |(at, _)| &text[..at])
}

// Programs

pub fn which(name: &str) -> Option<PathBuf> {
    use std::os::unix::fs::PermissionsExt;
    std::env::split_paths(&std::env::var_os("PATH")?).map(|folder| folder.join(name))
        .find(|path| path.metadata().is_ok_and(|data| data.is_file() && data.permissions().mode() & 0o111 != 0))
}

/// Ends the program after the limit. Dropping the guard calls the watch off; it tells whether time ran out.
pub struct Deadline {
    done: mpsc::Sender<()>,
    watch: std::thread::JoinHandle<bool>,
}

impl Deadline {
    pub fn new(child: &Child, limit: Duration) -> Deadline {
        let (done, wait) = mpsc::channel::<()>();
        let id = child.id() as i32;
        let watch = std::thread::spawn(move || {
            let late = wait.recv_timeout(limit) == Err(mpsc::RecvTimeoutError::Timeout);
            if late {
                unsafe { libc::kill(id, libc::SIGKILL) };
            }
            late
        });
        Deadline { done, watch }
    }
    pub fn passed(self) -> bool {
        let _ = self.done.send(());
        self.watch.join().unwrap_or(false)
    }
}

pub fn run(program: &Path, arguments: &[&str], input: Option<&str>, limit: Option<Duration>) -> Option<Output> {
    use std::io::Write;
    let mut child = Command::new(program).args(arguments).stdin(if input.is_some() { Stdio::piped() } else { Stdio::null() })
        .stdout(Stdio::piped()).stderr(Stdio::null()).spawn().ok()?;
    let deadline = limit.map(|limit| Deadline::new(&child, limit));
    if let (Some(input), Some(mut pipe)) = (input, child.stdin.take()) {
        let _ = pipe.write_all(input.as_bytes());
    }
    let output = child.wait_with_output().ok();
    if deadline.is_some_and(Deadline::passed) { None } else { output }
}
