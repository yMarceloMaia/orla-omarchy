//! Turn a saved request into what goes on the wire: inheritance, variables, authentication and body.
use crate::regex;
use crate::storage::{Vault, home};
use crate::util::*;
use serde_json::{Map, Value, json};
use std::cell::RefCell;
use std::collections::{BTreeSet, HashMap};

pub const MASK: &str = "••••••";
pub const AGENT: (&str, &str) = ("User-Agent", "orla-http/1");

pub fn defaults() -> Value {
    json!({"timeout": 30000, "connectTimeout": 10000, "followRedirects": true, "maxRedirects": 10, "verifyTls": true, "proxy": "", "noProxy": "",
        "caFile": "", "certFile": "", "keyFile": "", "keyPassword": "", "cookies": true, "maxResponseMb": 50})
}

pub fn has_scheme(text: &str) -> bool {
    hit(regex!(r"(?i)^[a-z][a-z0-9+.-]*://"), text)
}

/// The rows of a table that are switched on and named.
pub fn rows<'a>(level: &'a Value, key: &str) -> impl Iterator<Item = &'a Value> {
    level.list(key).iter().filter(|row| row.get("enabled") != Some(&Value::Bool(false)) && !row.text("name").trim().is_empty())
}

pub fn row_name(row: &Value) -> String {
    row.text("name").trim().to_string()
}

fn generated(name: &str) -> Option<String> {
    Some(match name {
        "$guid" | "$uuid" | "$randomUUID" => uuid(),
        "$timestamp" => (now() as i64).to_string(),
        "$isoTimestamp" => iso_time(now()),
        "$randomInt" => (u32::from_le_bytes(random()) % 1001).to_string(),
        _ => return None,
    })
}

fn iso_time(seconds: f64) -> String {
    let millis = (seconds * 1000.0) as i64;
    let (days, rest) = (millis.div_euclid(86_400_000), millis.rem_euclid(86_400_000));
    // Civil date from days since 1970, counting years from March so the leap day comes last.
    let shifted = days + 719_468;
    let era = shifted.div_euclid(146_097);
    let day = shifted.rem_euclid(146_097);
    let year = (day - day / 1460 + day / 36_524 - day / 146_096) / 365;
    let of_year = day - (365 * year + year / 4 - year / 100);
    let slot = (5 * of_year + 2) / 153;
    let month = if slot < 10 { slot + 3 } else { slot - 9 };
    format!("{:04}-{:02}-{:02}T{:02}:{:02}:{:02}.{:03}Z", year + era * 400 + i64::from(month <= 2), month, of_year - (153 * slot + 2) / 5 + 1,
        rest / 3_600_000, rest / 60_000 % 60, rest / 1000 % 60, rest % 1000)
}

/// The levels a request inherits from, broadest first: workspace, environment, collection, folders, request.
pub struct Context<'v> {
    pub vault: &'v Vault,
    pub workspace: Value,
    pub environment: Value,
    pub chain: Vec<Value>,
    pub request: Value,
    pub local: Map<String, Value>,
    pub variables: Map<String, Value>,
    secrets: RefCell<BTreeSet<String>>,
    missing: RefCell<BTreeSet<String>>,
}

impl<'v> Context<'v> {
    pub fn new(job: &Value, vault: &'v Vault) -> Context<'v> {
        let level = |key: &str| job.get(key).cloned().unwrap_or(Value::Null);
        let mut context = Context { vault, workspace: level("workspace"), environment: level("environment"), chain: job.list("chain").clone(), request: level("request"),
            local: Map::new(), variables: Map::new(), secrets: RefCell::default(), missing: RefCell::default() };
        context.reload();
        context
    }

    pub fn levels(&self) -> impl DoubleEndedIterator<Item = &Value> {
        [&self.workspace, &self.environment].into_iter().chain(&self.chain).chain([&self.request]).filter(|level| truthy(level))
    }

    pub fn reload(&mut self) {
        let mut found = Map::new();
        for level in self.levels() {
            if level.on("baseUrl") {
                found.insert("baseUrl".into(), level["baseUrl"].clone());
            }
            for row in rows(level, "variables") {
                found.insert(row_name(row), row.get("value").cloned().unwrap_or_default());
            }
        }
        found.extend(self.local.clone());
        self.variables = found;
    }

    /// The value itself, fetched from the keyring when it is a reference.
    pub fn literal(&self, value: &str) -> Result<String> {
        let Some(id) = secret_id(value) else { return Ok(value.into()) };
        let Some(secret) = self.vault.get(id) else {
            return refuse("A saved credential is missing from the keyring. Enter it again.");
        };
        self.hide(&secret);
        Ok(secret)
    }

    /// Never show this text, in any of the forms it may take on the way out.
    pub fn hide(&self, secret: &str) {
        if secret.chars().count() >= 4 {
            let quoted = quote_json(secret);
            self.secrets.borrow_mut().extend([secret.to_string(), encode(secret, ""), encode_form(secret), quoted[1..quoted.len() - 1].to_string()]);
        }
    }

    fn lookup(&self, name: &str, seen: &mut Vec<String>) -> Result<Option<String>> {
        if name.starts_with('$') {
            return Ok(generated(name));
        }
        if seen.iter().any(|each| each == name) {
            return refuse(format!("The variable {name} refers to itself."));
        }
        let Some(raw) = self.variables.get(name) else { return Ok(None) };
        seen.push(name.into());
        let value = self.fill(&self.literal(&plain(raw))?, seen)?;
        seen.pop();
        if sensitive(name) {
            self.hide(&value);
        }
        Ok(Some(value))
    }

    fn fill(&self, value: &str, seen: &mut Vec<String>) -> Result<String> {
        let value = self.literal(value)?;
        if !value.contains("{{") {
            return Ok(value);
        }
        let (mut out, mut at) = (String::new(), 0);
        for found in regex!(r"\{\{\s*([$\w.-]+)\s*\}\}").captures_iter(&value).flatten() {
            let (whole, name) = (found.get(0).expect("a match"), found.get(1).expect("a name").as_str());
            out.push_str(&value[at..whole.start()]);
            at = whole.end();
            if let Some(text) = self.lookup(name, seen)? {
                out.push_str(&text);
            } else {
                self.missing.borrow_mut().insert(name.into());
                out.push_str(whole.as_str());
            }
        }
        out.push_str(&value[at..]);
        Ok(out)
    }

    /// Text with its variables replaced.
    pub fn text(&self, value: &str) -> Result<String> {
        self.fill(value, &mut vec![])
    }

    /// A field with its variables replaced.
    pub fn field(&self, owner: &Value, key: &str) -> Result<String> {
        self.text(&owner.get(key).map(plain).unwrap_or_default())
    }

    pub fn settings(&self) -> Result<Value> {
        let mut merged = defaults();
        for level in self.levels() {
            for (key, value) in level.get("settings").and_then(Value::as_object).into_iter().flatten() {
                if merged.get(key).is_some() && !value.is_null() && value.as_str() != Some("") {
                    merged[key] = value.clone();
                }
            }
        }
        for (_, value) in object(&mut merged).iter_mut() {
            if let Value::String(text) = value {
                *text = self.text(text)?;
            }
        }
        Ok(merged)
    }

    pub fn auth(&self) -> Value {
        self.levels().rev().filter_map(|level| level.get("auth")).find(|auth| !matches!(auth.str("type"), "" | "inherit")).cloned().unwrap_or(json!({"type": "none"}))
    }

    pub fn mask(&self, text: &str) -> String {
        let secrets = self.secrets.borrow();
        let mut secrets: Vec<&String> = secrets.iter().collect();
        secrets.sort_by_key(|secret| std::cmp::Reverse(secret.chars().count()));
        secrets.into_iter().fold(text.to_string(), |text, secret| text.replace(secret, MASK))
    }

    pub fn mask_url(&self, url: &str) -> String {
        let mut parts = Url::parse(&self.mask(url));
        if let Some((_, place)) = parts.netloc.rsplit_once('@') {
            parts.netloc = format!("{MASK}@{place}");
        }
        parts.query = parts.query.split('&').map(|pair| match pair.split_once('=') {
            Some((name, _)) if sensitive(name) => format!("{name}={MASK}"),
            _ => pair.to_string(),
        }).collect::<Vec<_>>().join("&");
        parts.to_string()
    }

    pub fn mask_header(&self, name: &str, value: &str) -> String {
        if sensitive(name) { MASK.into() } else { self.mask(value) }
    }
}

/// A field's value as the text the user meant.
pub fn plain(value: &Value) -> String {
    match value {
        Value::Null => String::new(),
        Value::Bool(false) => "False".into(),
        other => scalar(other),
    }
}

pub type Headers = Vec<(String, String)>;

pub enum Body {
    None,
    Data(Vec<u8>),
    File(String),
    Multipart(Vec<Field>),
}

pub struct Field {
    pub name: String,
    pub value: String,
    pub file: bool,
    pub mime: String,
}

pub struct Prepared {
    pub kind: String,
    pub method: String,
    pub url: String,
    pub headers: Headers,
    pub settings: Value,
    pub body: Body,
    pub digest: Option<String>,
    pub warnings: Vec<String>,
}

pub fn header<'a>(headers: impl IntoIterator<Item = &'a (String, String)>, name: &str) -> &'a str {
    headers.into_iter().find(|(key, _)| key.eq_ignore_ascii_case(name)).map_or("", |(_, value)| value)
}

fn has(headers: &Headers, name: &str) -> bool {
    headers.iter().any(|(key, _)| key.eq_ignore_ascii_case(name))
}

fn url_for(context: &Context) -> Result<String> {
    let request = &context.request;
    let mut url = context.text(request.text("url").trim())?.trim().to_string();
    let base = context.text(&context.variables.get("baseUrl").map(plain).unwrap_or_default())?.trim().to_string();
    if !has_scheme(&url) {
        let with_port = regex!(r"(?i)^(localhost|\d+(\.\d+){3}|\[[0-9a-f:]+\]|[\w-]+(\.[\w-]+)*)(:\d+)(/|\?|$)");
        let domain = regex!(r"(?i)^(localhost|\d+(\.\d+){3}|[\w-]+(\.[\w-]+)+)(/|\?|$)");
        if hit(with_port, &url) || (base.is_empty() && hit(domain, &url)) {
            url = format!("http://{url}");
        } else if !base.is_empty() {
            let base = if has_scheme(&base) { base } else { format!("http://{base}") };
            let joint = if url.is_empty() || url.starts_with(['?', '/', '#']) || base.ends_with('/') { "" } else { "/" };
            url = format!("{}{joint}{url}", if url.starts_with('/') { base.trim_end_matches('/') } else { &base });
        } else {
            return refuse(if url.is_empty() { "Enter a URL." } else { "This path needs a base URL. Set one on the workspace or environment." });
        }
    }
    let mut parts = Url::parse(&url);
    let socket = request.str("kind") == "ws";
    if socket {
        parts.scheme = parts.scheme.replace("http", "ws");
    }
    let allowed = if socket { ["ws", "wss"] } else { ["http", "https"] };
    if !allowed.contains(&parts.scheme.as_str()) {
        return refuse(format!("Unsupported URL scheme: {}://", parts.scheme));
    }
    if parts.host().is_empty() {
        return refuse("The URL has no host.");
    }
    let mut values = HashMap::new();
    for row in rows(request, "pathParams") {
        values.insert(row_name(row), encode(&context.field(row, "value")?, ""));
    }
    let (mut path, mut at) = (String::new(), 0);
    for found in regex!(r"/(?::([A-Za-z_][\w-]*)|\{([\w-]+)\})(?=/|$|\.)").captures_iter(&parts.path).flatten() {
        let (whole, name) = (found.get(0).expect("a match"), found.get(1).or(found.get(2)).expect("a name").as_str());
        let Some(value) = values.get(name) else { continue };
        if value.is_empty() {
            return refuse(format!("The path parameter {name} is empty."));
        }
        path.push_str(&parts.path[at..whole.start()]);
        path.push('/');
        path.push_str(value);
        at = whole.end();
    }
    path.push_str(&parts.path[at..]);
    let mut query = if parts.query.is_empty() { vec![] } else { vec![parts.query.clone()] };
    for row in rows(request, "params") {
        query.push(encode(&context.field(row, "name")?, "[]") + "=" + &encode(&context.field(row, "value")?, ""));
    }
    if !parts.netloc.is_ascii() {
        let (login, place) = parts.netloc.rsplit_once('@').map_or(("", parts.netloc.as_str()), |(login, place)| (login, place));
        let (host, port) = place.split_once(':').map_or((place, String::new()), |(host, port)| (host, format!(":{port}")));
        let Ok(host) = idna::domain_to_ascii(host) else { return refuse("The host name is not valid.") };
        parts.netloc = if login.is_empty() { host + &port } else { format!("{}@{host}{port}", encode(login, ":%")) };
    }
    let keep = "/:@!$&'()*+,;=~%-._[]";
    let path = encode(&path, keep);
    parts.path = if path.is_empty() { "/".into() } else { path };
    parts.query = encode(&query.join("&"), &format!("{keep}?"));
    parts.fragment.clear();
    Ok(parts.to_string())
}

/// A later level replaces an inherited header with the same name; an empty value removes it.
fn headers_for(context: &Context) -> Result<Headers> {
    let mut merged: Vec<(String, Headers)> = vec![];
    for level in context.levels() {
        let mut fresh: Vec<(String, Headers)> = vec![];
        for row in rows(level, "headers") {
            let name = context.field(row, "name")?.trim().to_string();
            let pair = (name.clone(), context.field(row, "value")?);
            match fresh.iter_mut().find(|(key, _)| *key == name.to_lowercase()) {
                Some((_, group)) => group.push(pair),
                None => fresh.push((name.to_lowercase(), vec![pair])),
            }
        }
        for (key, group) in fresh {
            match merged.iter_mut().find(|(found, _)| *found == key) {
                Some(slot) => slot.1 = group,
                None => merged.push((key, group)),
            }
        }
    }
    Ok(merged.into_iter().flat_map(|(_, group)| group).collect())
}

pub fn expand_home(path: &str) -> String {
    match path.strip_prefix('~') {
        Some(rest) if rest.is_empty() || rest.starts_with('/') => home().to_string_lossy().trim_end_matches('/').to_string() + rest,
        _ => path.into(),
    }
}

fn file_for(context: &Context, owner: &Value, key: &str) -> Result<String> {
    let path = expand_home(context.field(owner, key)?.trim());
    if path.is_empty() {
        return refuse("Choose a file for the request body.");
    }
    if !std::path::Path::new(&path).is_file() {
        return refuse(format!("File not found: {path}"));
    }
    Ok(path)
}

/// The body and the content type it implies.
fn body_for(context: &Context) -> Result<(Body, String)> {
    let nothing = Value::Null;
    let body = context.request.get("body").unwrap_or(&nothing);
    let kind = if context.request.str("kind") == "graphql" { "graphql" } else { body.str("type") };
    if context.request.str("kind") == "ws" {
        return Ok((Body::None, String::new()));
    }
    let data = |text: String, mime: &str| Ok((Body::Data(text.into_bytes()), mime.to_string()));
    match kind {
        "" | "none" => Ok((Body::None, String::new())),
        "graphql" => {
            let variables = context.field(body, "variables")?;
            let variables = if variables.trim().is_empty() { json!({}) } else {
                serde_json::from_str(variables.trim()).or_else(|error| refuse(format!("The GraphQL variables are not valid JSON: {error}")))?
            };
            let mut payload = json!({"query": context.field(body, "text")?, "variables": variables});
            if body.on("operation") {
                payload["operationName"] = context.field(body, "operation")?.into();
            }
            data(dumps(&payload), "application/json")
        }
        "form" => {
            let pairs = rows(body, "fields").map(|row| Ok((context.field(row, "name")?, context.field(row, "value")?))).collect::<Result<Vec<_>>>()?;
            data(form(&pairs), "application/x-www-form-urlencoded")
        }
        "multipart" => {
            let fields = rows(body, "fields").map(|row| Ok(Field { name: context.field(row, "name")?, mime: row.text("contentType"), file: row.on("file"),
                value: if row.on("file") { file_for(context, row, "value")? } else { context.field(row, "value")? } })).collect::<Result<_>>()?;
            Ok((Body::Multipart(fields), String::new()))
        }
        "binary" => {
            let path = file_for(context, body, "file")?;
            let mime = mime_guess::from_path(&path).first_raw().unwrap_or("application/octet-stream").to_string();
            Ok((Body::File(path), mime))
        }
        _ => data(context.field(body, "text")?, match kind {
            "json" => "application/json",
            "xml" => "application/xml",
            "html" => "text/html; charset=utf-8",
            _ => "text/plain; charset=utf-8",
        }),
    }
}

pub fn basic(user: &str, password: &str) -> String {
    base64(format!("{user}:{password}").as_bytes(), false)
}

fn set_header(headers: &mut Headers, name: &str, value: String) {
    headers.retain(|(key, _)| !key.eq_ignore_ascii_case(name));
    headers.push((name.into(), value));
}

fn add_cookie(headers: &mut Headers, cookie: String) {
    let mut held: Vec<String> = headers.iter().filter(|(name, _)| name.eq_ignore_ascii_case("cookie")).map(|(_, value)| value.clone()).collect();
    held.push(cookie);
    set_header(headers, "Cookie", held.join("; "));
}

fn apply_auth(context: &Context, auth: &Value, url: &mut String, headers: &mut Headers, digest: &mut Option<String>, token: Option<&str>) -> Result<()> {
    let value = |key: &str| context.field(auth, key);
    let kind = auth.str("type");
    match kind {
        "bearer" | "oauth2" => {
            let secret = if kind == "oauth2" { token.unwrap_or("").to_string() } else { value("token")? };
            if secret.is_empty() {
                return refuse("The bearer token is empty.");
            }
            context.hide(&secret);
            let prefix = value("prefix")?;
            set_header(headers, "Authorization", format!("{} {secret}", if prefix.is_empty() { "Bearer" } else { &prefix }));
        }
        "basic" | "digest" => {
            let (user, password) = (value("username")?, value("password")?);
            context.hide(&password);
            if kind == "digest" {
                *digest = Some(format!("{user}:{password}"));
            } else {
                let encoded = basic(&user, &password);
                context.hide(&encoded);
                set_header(headers, "Authorization", format!("Basic {encoded}"));
            }
        }
        "apikey" => {
            let (name, secret) = (value("name")?.trim().to_string(), value("value")?);
            if name.is_empty() {
                return refuse("Name the API key.");
            }
            context.hide(&secret);
            match auth.str("in") {
                "query" => {
                    let joint = if url.contains('?') { '&' } else { '?' };
                    *url += &format!("{joint}{}={}", encode(&name, ""), encode(&secret, ""));
                }
                "cookie" => add_cookie(headers, format!("{name}={secret}")),
                _ => set_header(headers, &name, secret),
            }
        }
        "cookie" => {
            let cookie = value("value")?;
            context.hide(&cookie);
            add_cookie(headers, cookie);
        }
        "headers" => {
            for row in rows(auth, "rows") {
                let secret = context.field(row, "value")?;
                context.hide(&secret);
                set_header(headers, context.field(row, "name")?.trim(), secret);
            }
        }
        _ => {}
    }
    Ok(())
}

pub fn prepare(context: &Context, token: Option<&str>) -> Result<Prepared> {
    let request = &context.request;
    let kind = if request.on("kind") { request.text("kind") } else { "http".into() };
    let method = match kind.as_str() {
        "graphql" => "POST".into(),
        "ws" => "GET".into(),
        _ if request.on("method") => request.text("method").to_uppercase(),
        _ => "GET".to_string(),
    };
    if !hit(regex!(r"^[A-Za-z][A-Za-z0-9_-]{0,31}$"), &method) {
        return refuse("Invalid HTTP method.");
    }
    context.missing.borrow_mut().clear();
    let mut headers = headers_for(context)?;
    let mut url = url_for(context)?;
    let settings = context.settings()?;
    let mut digest = None;
    // An explicit Authorization header on the request wins over inherited authentication.
    let own = rows(request, "headers").any(|row| row_name(row).eq_ignore_ascii_case("authorization"));
    let inherits = matches!(request.get("auth").map_or("", |auth| auth.str("type")), "" | "inherit");
    if !(own && inherits) {
        apply_auth(context, &context.auth(), &mut url, &mut headers, &mut digest, token)?;
    }
    let names = |set: &BTreeSet<String>| set.iter().cloned().collect::<Vec<_>>();
    let undefined = names(&context.missing.borrow());
    if !undefined.is_empty() {
        return refuse(format!("Undefined variable{}: {}", if undefined.len() > 1 { "s" } else { "" }, undefined.join(", ")));
    }
    let (mut body, mut mime) = body_for(context)?;
    let mut warnings: Vec<String> = names(&context.missing.borrow()).into_iter().map(|name| format!("{name} is not defined and was sent as written.")).collect();
    if matches!(method.as_str(), "HEAD" | "TRACE" | "CONNECT") && !matches!(body, Body::None) {
        warnings.push(format!("{method} requests have no body, so it was not sent."));
        (body, mime) = (Body::None, String::new());
    }
    if !mime.is_empty() && !has(&headers, "content-type") {
        headers.push(("Content-Type".into(), mime));
    }
    if kind == "sse" && !has(&headers, "accept") {
        headers.push(("Accept".into(), "text/event-stream".into()));
    }
    if !has(&headers, "user-agent") {
        headers.push((AGENT.0.into(), AGENT.1.into()));
    }
    for (name, value) in &headers {
        if !hit(regex!(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$"), name) {
            return refuse(format!("Invalid header name: {}", clip(name, 60)));
        }
        if value.contains(['\r', '\n', '\0']) {
            return refuse(format!("The {name} header contains a line break."));
        }
    }
    Ok(Prepared { kind, method, url, headers, settings, body, digest, warnings })
}

/// Moves literal credentials of an imported or pasted document into the vault, in place.
pub fn seal(node: &mut Value, vault: &Vault) -> Result<()> {
    fn protect(owner: &mut Value, key: &str, vault: &Vault) -> Result<()> {
        if let Some(Value::String(text)) = owner.get_mut(key)
            && !text.is_empty() && !has_template(text) && secret_id(text).is_none() {
            *text = vault.keep(text)?;
        }
        Ok(())
    }
    for table in ["variables", "headers", "params"] {
        for row in node.get_mut(table).and_then(Value::as_array_mut).into_iter().flatten() {
            if row.on("secret") || sensitive(&row.text("name")) {
                if table == "variables" {
                    object(row).insert("secret".into(), true.into());
                }
                protect(row, "value", vault)?;
            }
        }
    }
    for row in node.pointer_mut("/body/fields").and_then(Value::as_array_mut).into_iter().flatten() {
        if !row.on("file") && sensitive(&row.text("name")) {
            protect(row, "value", vault)?;
        }
    }
    if let Some(auth) = node.get_mut("auth") {
        for key in ["token", "password", "value", "clientSecret"] {
            protect(auth, key, vault)?;
        }
        for row in auth.get_mut("rows").and_then(Value::as_array_mut).into_iter().flatten() {
            protect(row, "value", vault)?;
        }
    }
    if let Some(settings) = node.get_mut("settings") {
        protect(settings, "keyPassword", vault)?;
    }
    for key in ["environments", "items"] {
        for child in node.get_mut(key).and_then(Value::as_array_mut).into_iter().flatten() {
            seal(child, vault)?;
        }
    }
    Ok(())
}
