//! Bring requests in from cURL, Postman, Insomnia and OpenAPI, and take them out again.
mod command;
mod insomnia;
mod openapi;
mod postman;

pub use command::to_curl;

use crate::regex;
use crate::resolve::{Body, Prepared, defaults, rows, seal};
use crate::storage::{self, Vault};
use crate::transfer;
use crate::util::*;
use serde_json::{Value, json};
use std::collections::HashMap;
use std::path::PathBuf;

const LIMIT: u64 = 30 * 1024 * 1024;

fn node(kind: &str, name: &str, parent: &str) -> Value {
    json!({"id": &new_id()[..16], "type": kind, "name": if name.is_empty() { "Untitled" } else { clip(name, 200) }, "parent": parent})
}

fn folder(name: &str, parent: &str, more: Value) -> Value {
    merge(node("folder", name, parent), more)
}

fn request(name: &str, parent: &str, more: Value) -> Value {
    let blank = json!({"kind": "http", "method": "GET", "url": "", "params": [], "pathParams": [], "headers": [], "auth": {"type": "inherit"}, "body": {"type": "none"}, "settings": {},
        "assertions": [], "extract": [], "pre": "", "post": "", "scripts": false});
    merge(merge(node("request", name, parent), blank), more)
}

/// A table row. Values that are not text are written as JSON.
fn pair(name: &str, value: &Value, enabled: bool) -> Value {
    let value = match value {
        Value::String(text) => text.clone(),
        Value::Null => String::new(),
        other => dumps(other),
    };
    json!({"name": name, "value": value, "enabled": enabled})
}

fn text_pair(name: &str, value: &str) -> Value {
    json!({"name": name, "value": value, "enabled": true})
}

fn split_query(url: &str) -> (String, Vec<Value>) {
    match url.split_once('?') {
        Some((head, query)) if !query.contains("{{") || query.contains('=') => {
            let query = query.split('#').next().unwrap_or("");
            (head.into(), parse_query(query).iter().map(|(name, value)| text_pair(name, value)).collect())
        }
        _ => (url.into(), vec![]),
    }
}

// Files

fn dialog(arguments: &[&str]) -> Result<Option<PathBuf>> {
    let Some(program) = which("zenity") else { return job("Choosing files needs Zenity. Paste the content instead.") };
    let mut all = vec!["--file-selection"];
    all.extend(arguments);
    let output = run(&program, &all, None, None).filter(|output| output.status.success());
    let path = output.map(|output| String::from_utf8_lossy(&output.stdout).trim_end_matches('\n').to_string()).unwrap_or_default();
    Ok((!path.trim().is_empty()).then(|| path.into()))
}

pub fn choose_open(title: &str) -> Result<Option<PathBuf>> {
    dialog(&[&format!("--title={title}")])
}

pub fn choose_save(name: &str) -> Result<Option<PathBuf>> {
    let name = regex!(r"[^\w. -]+").replace_all(name, "-").into_owned();
    let name = name.trim_matches([' ', '.', '-']);
    let place = storage::home().join(if name.is_empty() { "export" } else { name });
    dialog(&["--save", "--confirm-overwrite", "--title=Save", &format!("--filename={}", place.display())])
}

// Loading

/// YAML as the JSON it stands for: keys become text, and tags are dropped.
fn from_yaml(value: serde_yaml_ng::Value) -> Value {
    use serde_yaml_ng::Value as Yaml;
    match value {
        Yaml::Null => Value::Null,
        Yaml::Bool(on) => on.into(),
        Yaml::Number(number) => number.as_i64().map(Value::from).or(number.as_u64().map(Value::from)).or(number.as_f64().map(Value::from)).unwrap_or_default(),
        Yaml::String(text) => text.into(),
        Yaml::Sequence(items) => items.into_iter().map(from_yaml).collect(),
        Yaml::Mapping(fields) => Value::Object(fields.into_iter().map(|(key, item)| (scalar(&from_yaml(key)), from_yaml(item))).collect()),
        Yaml::Tagged(tagged) => from_yaml(tagged.value),
    }
}

fn parse(text: &str) -> Result<Value> {
    if let Ok(value) = serde_json::from_str(text) {
        return Ok(value);
    }
    let Ok(mut value) = serde_yaml_ng::from_str::<serde_yaml_ng::Value>(text) else { return job("This is not valid JSON or YAML.") };
    let _ = value.apply_merge();
    Ok(from_yaml(value))
}

fn fetch(url: &str, job_: &Value) -> Result<String> {
    let verify = job_.pointer("/workspace/settings/verifyTls").filter(|value| !value.is_null()).cloned().unwrap_or(true.into());
    let settings = merge(defaults(), json!({"verifyTls": verify, "maxResponseMb": LIMIT >> 20}));
    let prepared = Prepared { kind: "http".into(), method: "GET".into(), url: url.into(), headers: vec![("Accept".into(), "application/json, */*".into())], settings, body: Body::None, digest: None, warnings: vec![] };
    let answer = transfer::send(&prepared, &new_id(), None, None)?;
    let text = transfer::text_of(&answer, LIMIT as usize)?.0;
    let _ = std::fs::remove_file(answer.str("file"));
    if answer.on("error") || answer.number("status", 0) >= 400 {
        let reason = if answer.on("error") { answer.text("error") } else { format!("The server answered {}.", answer["status"]) };
        return job(format!("Could not download that document. {reason}"));
    }
    Ok(text.unwrap_or_default())
}

const UNKNOWN: &str = "Unrecognized format. Use cURL, Postman, Insomnia, OpenAPI 3 or an Orla export.";

fn found(kind: &str, items: Vec<Value>, environments: Vec<Value>) -> Value {
    json!({"kind": kind, "items": items, "environments": environments})
}

fn detect(data: &Value) -> Result<Value> {
    if !data.is_object() {
        return job(UNKNOWN);
    }
    if data.str("orla") == "http-client" {
        let mut items: Vec<Value> = data.list("items").iter().filter(|item| matches!(item.str("type"), "folder" | "request") && !item.str("id").is_empty()).cloned().collect();
        for item in &mut items {
            item["scripts"] = false.into();
        }
        let environments = data.list("environments").iter().filter(|row| row.is_object()).cloned().collect();
        let workspace = data.get("workspace").filter(|workspace| workspace.is_object()).cloned().unwrap_or_default();
        return Ok(merge(found("Orla export", items, environments), json!({"workspace": workspace})));
    }
    if data.get("openapi").is_some() || data.get("swagger").is_some() {
        return openapi::load(data);
    }
    if data.get("resources").is_some() || data.str("type").starts_with("collection.insomnia") {
        return Ok(insomnia::load(data));
    }
    if data.get("info").is_some_and(Value::is_object) && data.get("item").is_some() {
        return Ok(postman::load(data));
    }
    if data.get("collection").is_some_and(|collection| collection.get("item").is_some()) {
        return Ok(postman::load(&data["collection"]));
    }
    if data.get("values").is_some_and(Value::is_array) && data.get("name").is_some() {
        let environment = json!({"name": data.text("name"), "variables": postman::variables(&data["values"])});
        return Ok(found("Postman environment", vec![], vec![environment]));
    }
    job(UNKNOWN)
}

/// Secret references are private to this computer: a document from elsewhere may not name one.
fn strip_references(value: &mut Value) {
    match value {
        Value::String(text) if !secret_ids(text).is_empty() => text.clear(),
        Value::Array(items) => items.iter_mut().for_each(strip_references),
        Value::Object(fields) => fields.values_mut().for_each(strip_references),
        _ => {}
    }
}

/// New identifiers, so an import never collides with what is already here.
fn renew(result: &mut Value) {
    let ids: HashMap<String, String> = result.list("items").iter().map(|item| (item.text("id"), new_id()[..16].to_string())).collect();
    for item in list_mut(result, "items") {
        let parent = ids.get(item.str("parent")).cloned().unwrap_or_default();
        item["id"] = ids.get(&item.text("id")).cloned().unwrap_or_default().into();
        item["parent"] = parent.into();
    }
    for environment in list_mut(result, "environments") {
        environment["id"] = new_id()[..16].into();
    }
}

pub fn load(job_: &Value, vault: &Vault) -> Result<Value> {
    let mut text = job_.text("text");
    if job_.on("pick") {
        let Some(path) = choose_open("Import a collection, environment or cURL command")? else { return Ok(found("", vec![], vec![])) };
        if path.metadata()?.len() > LIMIT {
            return job("Files over 30 MB cannot be imported.");
        }
        text = String::from_utf8_lossy(&std::fs::read(path)?).trim_start_matches('\u{feff}').to_string();
    }
    text = text.trim().to_string();
    if text.is_empty() {
        return job("There is nothing to import.");
    }
    if hit(regex!(r"^https?://\S+$"), &text) {
        text = fetch(&text, job_)?.trim().trim_start_matches('\u{feff}').to_string();
    }
    let mut ignored = vec![];
    let mut result = if hit(regex!(r"^(\$\s+)?\S*curl\s"), &text) || text == "curl" {
        let (made, skipped) = command::from_curl(&text)?;
        ignored = skipped;
        merge(found("cURL command", vec![made], vec![]), json!({"single": true}))
    } else {
        detect(&parse(&text)?)?
    };
    strip_references(&mut result);
    renew(&mut result);
    for key in ["items", "environments"] {
        for node in list_mut(&mut result, key) {
            seal(node, vault)?;
        }
    }
    if let Some(workspace) = result.get_mut("workspace").filter(|workspace| truthy(workspace)) {
        seal(workspace, vault)?;
    }
    result["ignored"] = ignored.into();
    Ok(result)
}

// Saving

fn literal(value: Option<&Value>) -> bool {
    value.and_then(Value::as_str).is_some_and(|text| !text.is_empty() && !has_template(text))
}

/// Drops credentials: every keyring reference, and literals in fields that look like one.
fn without_secrets(value: &mut Value) {
    match value {
        Value::Array(items) => items.iter_mut().for_each(without_secrets),
        Value::String(text) if !secret_ids(text).is_empty() => text.clear(),
        Value::Object(fields) => {
            fields.shift_remove("tokenRef");
            fields.values_mut().for_each(without_secrets);
            if literal(value.get("value")) && value.get("name").is_some() && (value.on("secret") || sensitive(&value.text("name"))) {
                value["value"] = "".into();
            }
            if matches!(value.str("type"), "bearer" | "basic" | "digest" | "apikey" | "oauth2" | "cookie") {
                for key in ["token", "password", "value", "clientSecret"] {
                    if literal(value.get(key)) {
                        value[key] = "".into();
                    }
                }
            }
            if literal(value.get("proxy")) {
                value["proxy"] = regex!(r"//[^/@]*@").replace_all(value.str("proxy"), "//").into_owned().into();
            }
        }
        _ => {}
    }
}

fn with_secrets(value: &mut Value, vault: &Vault) {
    match value {
        Value::Array(items) => items.iter_mut().for_each(|item| with_secrets(item, vault)),
        Value::Object(fields) => {
            fields.shift_remove("tokenRef");
            fields.values_mut().for_each(|item| with_secrets(item, vault));
        }
        Value::String(text) => {
            if let Some(secret) = secret_id(text).map(|id| vault.get(id).unwrap_or_default()) {
                *text = secret;
            }
        }
        _ => {}
    }
}

pub fn save(job_: &Value, vault: &Vault) -> Result<Value> {
    let mut document = job_["document"].clone();
    if job_.on("credentials") {
        with_secrets(&mut document, vault);
    } else {
        without_secrets(&mut document);
    }
    let name = if document.on("name") { document.text("name") } else { "requests".into() };
    let (text, suffix) = if job_.str("format") == "postman" {
        (pretty(&postman::save(&document)), ".postman_collection.json")
    } else {
        (pretty(&merge(json!({"orla": "http-client", "version": 1}), document)), ".orla-http.json")
    };
    let Some(target) = choose_save(&(name + suffix))? else { return Ok(json!({"message": ""})) };
    storage::write(&target, &(text + "\n"))?;
    Ok(json!({"message": format!("Saved to {}", target.file_name().unwrap_or_default().to_string_lossy())}))
}

/// Rows in use, for exporters.
fn used<'a>(node: &'a Value, key: &str) -> impl Iterator<Item = &'a Value> {
    rows(node, key)
}
