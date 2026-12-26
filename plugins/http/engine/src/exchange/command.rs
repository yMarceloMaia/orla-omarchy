//! cURL commands. They are only ever parsed, never run.
use super::{request, split_query, text_pair};
use crate::regex;
use crate::resolve::{AGENT, Body, Context, MASK, defaults, has_scheme, prepare};
use crate::util::*;
use serde_json::{Value, json};
use std::collections::{HashMap, VecDeque};

fn with_value(option: &str) -> Option<&'static str> {
    Some(match option {
        "-X" | "--request" => "method",
        "-H" | "--header" => "header",
        "-d" | "--data" | "--data-ascii" => "data",
        "--data-raw" => "raw",
        "--data-binary" => "binary",
        "--data-urlencode" => "urlencode",
        "--json" => "json",
        "-F" | "--form" => "form",
        "--form-string" => "formstring",
        "-u" | "--user" => "user",
        "-b" | "--cookie" => "cookie",
        "-A" | "--user-agent" => "agent",
        "-e" | "--referer" => "referer",
        "-x" | "--proxy" => "proxy",
        "--noproxy" => "noproxy",
        "-m" | "--max-time" => "maxtime",
        "--connect-timeout" => "connect",
        "-E" | "--cert" => "cert",
        "--key" => "key",
        "--pass" => "pass",
        "--cacert" => "cacert",
        "--url" => "url",
        "-T" | "--upload-file" => "upload",
        "--oauth2-bearer" => "bearer",
        "--max-redirs" => "redirs",
        _ => return None,
    })
}

fn flag(option: &str) -> Option<&'static str> {
    Some(match option {
        "-k" | "--insecure" => "insecure",
        "-L" | "--location" => "location",
        "-I" | "--head" => "head",
        "-G" | "--get" => "get",
        "--digest" => "digest",
        _ => return None,
    })
}

const IGNORED_VALUE: [&str; 32] = ["-o", "--output", "-w", "--write-out", "-c", "--cookie-jar", "--retry", "--retry-delay", "--retry-max-time", "--resolve", "--ciphers", "--limit-rate", "-D", "--dump-header",
    "--stderr", "-K", "--config", "--interface", "--cert-type", "--key-type", "--tls-max", "--trace", "--trace-ascii", "-r", "--range", "-y", "-Y", "-z", "--max-filesize", "-U", "--proxy-user", "--connect-to"];

/// The content of $'…', the quoting browsers use when they copy a request.
fn unescape(letters: &mut std::iter::Peekable<std::str::Chars>, out: &mut String) -> bool {
    let mut high: Option<u32> = None;
    while let Some(letter) = letters.next() {
        if letter == '\'' {
            return true;
        }
        if letter != '\\' {
            out.push(letter);
            continue;
        }
        let Some(kind) = letters.next() else { return false };
        let mut digits = |most: usize| {
            let mut code = String::new();
            while code.len() < most && letters.peek().is_some_and(char::is_ascii_hexdigit) {
                code.extend(letters.next());
            }
            u32::from_str_radix(&code, 16).ok()
        };
        let code = match kind {
            'u' => digits(4),
            'x' => digits(2),
            _ => None,
        };
        match (kind, code) {
            (_, Some(code)) => match (high.take(), code) {
                // Characters beyond the basic plane come as two halves.
                (Some(first), 0xDC00..=0xDFFF) => out.push(char::from_u32(0x10000 + ((first - 0xD800) << 10) + (code - 0xDC00)).unwrap_or('\u{fffd}')),
                (_, 0xD800..=0xDBFF) => high = Some(code),
                _ => out.push(char::from_u32(code).unwrap_or('\u{fffd}')),
            },
            ('n', _) => out.push('\n'),
            ('t', _) => out.push('\t'),
            ('r', _) => out.push('\r'),
            ('a', _) => out.push('\u{7}'),
            ('b', _) => out.push('\u{8}'),
            ('0', _) => out.push('\0'),
            ('\\' | '\'' | '"', _) => out.push(kind),
            _ => out.extend(['\\', kind]),
        }
    }
    false
}

/// Splits like a POSIX shell. Nothing is expanded.
fn shell_words(text: &str) -> Result<Vec<String>> {
    // A single-line field turns the breaks of a pasted command into spaces or line separators.
    let text = regex!("\\\\(\r?\n|\u{2028}|\u{2029}| +(?=-))").replace_all(text.trim(), " ");
    let (mut words, mut word, mut letters) = (vec![], None::<String>, text.chars().peekable());
    let open = || job("This cURL command has an unclosed quote.");
    while let Some(letter) = letters.next() {
        match letter {
            ' ' | '\t' | '\r' | '\n' => words.extend(word.take()),
            '\'' => {
                let word = word.get_or_insert_default();
                loop {
                    match letters.next() {
                        Some('\'') => break,
                        Some(letter) => word.push(letter),
                        None => return open(),
                    }
                }
            }
            '"' => {
                let word = word.get_or_insert_default();
                loop {
                    match letters.next() {
                        Some('"') => break,
                        Some('\\') => match letters.next() {
                            Some(letter @ ('"' | '\\')) => word.push(letter),
                            Some(letter) => word.extend(['\\', letter]),
                            None => return open(),
                        },
                        Some(letter) => word.push(letter),
                        None => return open(),
                    }
                }
            }
            '$' if letters.peek() == Some(&'\'') && word.is_none() => {
                letters.next();
                if !unescape(&mut letters, word.get_or_insert_default()) {
                    return open();
                }
            }
            '\\' => match letters.next() {
                Some(letter) => word.get_or_insert_default().push(letter),
                None => return open(),
            },
            letter => word.get_or_insert_default().push(letter),
        }
    }
    words.extend(word);
    Ok(words)
}

pub fn quote(word: &str) -> String {
    let plain = |letter: char| letter.is_ascii_alphanumeric() || "_@%+=:,./-".contains(letter);
    if !word.is_empty() && word.chars().all(plain) { word.into() } else { format!("'{}'", word.replace('\'', "'\"'\"'")) }
}

fn is(row: &Value, name: &str) -> bool {
    row.str("name").eq_ignore_ascii_case(name)
}

/// The request, and the options that have no equivalent.
pub fn from_curl(text: &str) -> Result<(Value, Vec<String>)> {
    let words = shell_words(&regex!(r"^\s*\$\s+").replace(text, ""))?;
    if words.first().and_then(|word| word.rsplit('/').next()) != Some("curl") {
        return job("This is not a cURL command.");
    }
    let mut got: HashMap<&str, Vec<String>> = HashMap::new();
    let (mut payload, mut form, mut flags, mut urls, mut ignored) = (vec![], vec![], vec![], vec![], vec![]);
    let mut queue: VecDeque<String> = words.into_iter().skip(1).collect();
    while let Some(word) = queue.pop_front() {
        if matches!(word.as_str(), ";" | "|" | "||" | "&&" | "&" | ">" | ">>" | "2>" | "2>&1") {
            break;
        }
        let (mut name, mut value) = (word.clone(), None);
        let letters: Vec<char> = word.chars().collect();
        if let Some((option, rest)) = word.split_once('=').filter(|(option, _)| option.starts_with("--") && with_value(option).is_some()) {
            (name, value) = (option.into(), Some(rest.to_string()));
        } else if letters.len() > 2 && letters[0] == '-' && letters[1].is_ascii_alphabetic() {
            // Short options may be glued together or to their value: -sSL, -XPOST.
            let rest: String = letters[2..].iter().collect();
            name = letters[..2].iter().collect();
            if with_value(&name).is_some() || IGNORED_VALUE.contains(&name.as_str()) {
                value = Some(rest);
            } else {
                queue.push_front(format!("-{rest}"));
            }
        }
        if let Some(key) = with_value(&name) {
            let Some(value) = value.or_else(|| queue.pop_front()) else { return job(format!("The option {name} has no value.")) };
            match key {
                "data" | "raw" | "binary" | "urlencode" | "json" => payload.push((key, value)),
                "form" | "formstring" => form.push((key, value)),
                _ => got.entry(key).or_default().push(value),
            }
        } else if IGNORED_VALUE.contains(&name.as_str()) {
            if value.or_else(|| queue.pop_front()).is_none() {
                return job(format!("The option {name} has no value."));
            }
            ignored.push(name);
        } else if let Some(flag) = flag(&name) {
            flags.push(flag);
        } else if !word.starts_with('-') {
            urls.push(word);
        }
    }
    let last = |key: &str| got.get(key).and_then(|values| values.last()).map(String::as_str);
    let filled = |key: &str| last(key).filter(|text| !text.is_empty());
    let on = |flag: &str| flags.contains(&flag);
    let url = filled("url").or(urls.first().map(String::as_str)).unwrap_or("");
    if url.is_empty() {
        return job("This cURL command has no URL.");
    }
    let url = if has_scheme(url) || url.starts_with("{{") { url.to_string() } else { format!("http://{url}") };
    let (url, mut params) = split_query(&url);
    let mut headers: Vec<Value> = got.get("header").into_iter().flatten().filter_map(|line| line.split_once(':'))
        .filter(|(name, _)| !name.trim().is_empty()).map(|(name, value)| text_pair(name.trim(), value.trim())).collect();
    for (key, name) in [("agent", "User-Agent"), ("referer", "Referer")] {
        if let Some(value) = filled(key) {
            headers.push(text_pair(name, value));
        }
    }
    if let Some(cookie) = filled("cookie") {
        if cookie.contains('=') {
            headers.push(text_pair("Cookie", cookie));
        } else {
            ignored.push("--cookie FILE".into());
        }
    }
    let mut auth = json!({"type": "inherit"});
    let authorization = headers.iter().position(|row| is(row, "authorization"));
    if let Some(login) = last("user") {
        let (user, password) = login.split_once(':').unwrap_or((login, ""));
        auth = json!({"type": if on("digest") { "digest" } else { "basic" }, "username": user, "password": password});
    } else if let Some(token) = filled("bearer") {
        auth = json!({"type": "bearer", "token": token});
    } else if let Some((at, value)) = authorization.map(|at| (at, headers[at].text("value"))).filter(|(_, value)| value.to_lowercase().starts_with("bearer ")) {
        auth = json!({"type": "bearer", "token": value[7..].trim()});
        headers.remove(at);
    }
    let (mut body, mut method) = (json!({"type": "none"}), "GET");
    if !payload.is_empty() {
        method = "POST";
        let content = headers.iter().find(|row| is(row, "content-type")).map(|row| row.text("value").to_lowercase()).unwrap_or_default();
        let file = payload.iter().find(|(kind, value)| matches!(*kind, "data" | "binary" | "json") && value.starts_with('@')).map(|(_, value)| &value[1..]);
        let json_flag = payload.iter().any(|(kind, _)| *kind == "json");
        let whole = |joint: &str| payload.iter().map(|(_, value)| value.as_str()).collect::<Vec<_>>().join(joint);
        if on("get") {
            method = "GET";
            params.extend(payload.iter().flat_map(|(_, text)| parse_query(text)).map(|(name, value)| text_pair(&name, &value)));
        } else if let Some(file) = file {
            body = json!({"type": "binary", "file": file});
        } else if json_flag || content.contains("json") {
            body = json!({"type": "json", "text": whole("")});
            if json_flag && !headers.iter().any(|row| is(row, "accept")) {
                headers.push(text_pair("Accept", "application/json"));
            }
        } else if content.contains("xml") || content.contains("html") || content.starts_with("text/") {
            body = json!({"type": if content.contains("xml") { "xml" } else if content.contains("html") { "html" } else { "text" }, "text": whole("&")});
        } else {
            let mut fields = vec![];
            for (kind, text) in &payload {
                if *kind == "urlencode" {
                    fields.push(text.split_once('=').map_or_else(|| text_pair(text, ""), |(name, value)| text_pair(name, value)));
                } else {
                    fields.extend(parse_query(text).iter().map(|(name, value)| text_pair(name, value)));
                }
            }
            let joined = whole("&");
            let other = !content.is_empty() && !content.contains("urlencoded");
            if other || fields.is_empty() || joined.trim_start().starts_with(['{', '[']) {
                let valid = serde_json::from_str::<Value>(&joined).is_ok();
                body = json!({"type": if valid { "json" } else { "text" }, "text": joined});
            } else {
                body = json!({"type": "form", "fields": fields});
            }
        }
    } else if !form.is_empty() {
        method = "POST";
        form.sort_by_key(|(kind, _)| *kind == "formstring");
        let fields: Vec<Value> = form.iter().map(|(kind, text)| {
            let (name, value) = text.split_once('=').unwrap_or((text, ""));
            match value.strip_prefix(['@', '<']).filter(|_| *kind == "form") {
                Some(file) => {
                    let mut parts = file.split(';');
                    let path = parts.next().unwrap_or("").trim_matches('"');
                    let mime = parts.find_map(|option| option.strip_prefix("type=")).unwrap_or("");
                    merge(text_pair(name, path), json!({"file": true, "contentType": mime}))
                }
                None => text_pair(name, value),
            }
        }).collect();
        body = json!({"type": "multipart", "fields": fields});
        headers.retain(|row| !(is(row, "content-type") && row.str("value").to_lowercase().contains("multipart")));
    } else if let Some(file) = last("upload") {
        (method, body) = ("PUT", json!({"type": "binary", "file": file}));
    }
    if on("head") {
        method = "HEAD";
    }
    let mut settings = json!({});
    if on("insecure") {
        settings["verifyTls"] = false.into();
    }
    settings["followRedirects"] = on("location").into();
    for (key, name) in [("proxy", "proxy"), ("noproxy", "noProxy"), ("cert", "certFile"), ("key", "keyFile"), ("cacert", "caFile"), ("pass", "keyPassword")] {
        if let Some(value) = filled(key) {
            settings[name] = value.into();
        }
    }
    for (key, name) in [("maxtime", "timeout"), ("connect", "connectTimeout")] {
        if let Some(seconds) = last(key).and_then(|text| text.trim().parse::<f64>().ok()) {
            settings[name] = ((seconds * 1000.0) as i64).into();
        }
    }
    if let Some(limit) = last("redirs").and_then(|text| text.parse::<u32>().ok()) {
        settings["maxRedirects"] = limit.into();
    }
    let parts = Url::parse(&url);
    let path = parts.path.trim_end_matches('/');
    let name = [path, &parts.netloc, &url].into_iter().find(|text| !text.is_empty()).unwrap_or("");
    let skip = name.chars().count().saturating_sub(80);
    let name: String = name.chars().skip(skip).collect();
    let method = filled("method").unwrap_or(method).to_uppercase();
    let mut made = request(&name, "", json!({"method": method, "url": url, "params": params, "headers": headers, "auth": auth, "body": body, "settings": settings}));
    if matches!(parts.scheme.as_str(), "ws" | "wss") {
        made["kind"] = "ws".into();
    }
    Ok((made, ignored))
}

/// A command for a terminal. Without credentials, every secret becomes a placeholder.
pub fn to_curl(mut context: Context, credentials: bool) -> Result<String> {
    let stand_in = |level: &mut Value| {
        if level.get("auth").is_some_and(|auth| auth.str("type") == "oauth2") {
            level["auth"] = json!({"type": "bearer", "token": "<access-token>"});
        }
    };
    [&mut context.workspace, &mut context.environment, &mut context.request].into_iter().chain(&mut context.chain).for_each(stand_in);
    let prepared = prepare(&context, None)?;
    let shown = |text: String| text.replace(MASK, "<secret>");
    let hide = |text: &str| if credentials { text.to_string() } else { shown(context.mask(text)) };
    let mut words = vec![vec!["curl".to_string()]];
    let mut add = |group: &[&str]| words.push(group.iter().map(|word| word.to_string()).collect());
    let default = if matches!(prepared.body, Body::None) { "GET" } else { "POST" };
    if prepared.method == "HEAD" {
        add(&["--head"]);
    } else if prepared.method != default {
        add(&["--request", &prepared.method]);
    }
    add(&["--url", &if credentials { prepared.url.clone() } else { shown(context.mask_url(&prepared.url)) }]);
    for (name, value) in &prepared.headers {
        if (name.as_str(), value.as_str()) == AGENT {
            continue;
        }
        let value = if credentials { value.clone() } else { shown(context.mask_header(name, value)) };
        add(&["--header", &if value.is_empty() { format!("{name};") } else { format!("{name}: {value}") }]);
    }
    if let Some(login) = &prepared.digest {
        add(&["--digest"]);
        add(&["--user", &hide(login)]);
    }
    match &prepared.body {
        Body::None => {}
        Body::Data(data) => add(&["--data-raw", &hide(&String::from_utf8_lossy(data))]),
        Body::File(path) => add(&["--data-binary", &format!("@{path}")]),
        Body::Multipart(fields) => {
            for field in fields {
                if field.file {
                    let mime = if field.mime.is_empty() { String::new() } else { format!(";type={}", field.mime) };
                    add(&["--form", &format!("{}=@{}{mime}", field.name, field.value)]);
                } else {
                    add(&["--form-string", &hide(&format!("{}={}", field.name, field.value))]);
                }
            }
        }
    }
    let settings = &prepared.settings;
    if settings.on("followRedirects") {
        add(&["--location"]);
    }
    if !settings.on("verifyTls") {
        add(&["--insecure"]);
    }
    let timeout = settings.number("timeout", 30000);
    if timeout != defaults().number("timeout", 30000) {
        add(&["--max-time", &format!("{}", timeout as f64 / 1000.0)]);
    }
    for (key, option) in [("proxy", "--proxy"), ("caFile", "--cacert"), ("certFile", "--cert"), ("keyFile", "--key")] {
        if settings.on(key) {
            let value = settings.str(key);
            let value = if key == "proxy" && !credentials { regex!(r"//[^/@]*@").replace_all(value, "//<secret>@").into_owned() } else { value.into() };
            add(&[option, &value]);
        }
    }
    Ok(words.iter().map(|group| group.iter().map(|word| quote(word)).collect::<Vec<_>>().join(" ")).collect::<Vec<_>>().join(" \\\n  "))
}
