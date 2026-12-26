//! Insomnia exports: version 4 (a flat list of resources) and version 5 (a tree).
use super::{folder, found, pair, request, split_query};
use crate::regex;
use crate::util::*;
use serde_json::{Value, json};
use std::collections::HashMap;

/// Insomnia writes {{ _.name }}; its template tags have no equivalent and stay as they are.
fn names(value: &mut Value) {
    match value {
        Value::String(text) if text.contains("{{") => *text = regex!(r"\{\{\s*(?:_\.)?([\w.-]+)\s*\}\}").replace_all(text, "{{${1}}}").into_owned(),
        Value::Array(items) => items.iter_mut().for_each(names),
        Value::Object(fields) => fields.values_mut().for_each(names),
        _ => {}
    }
}

/// Nested environment data as dotted variables.
fn flatten(data: &Value, prefix: &str, out: &mut Vec<Value>) {
    for (key, value) in data.as_object().into_iter().flatten() {
        if value.is_object() {
            flatten(value, &format!("{prefix}{key}."), out);
        } else {
            out.push(pair(&format!("{prefix}{key}"), value, true));
        }
    }
}

fn variables(data: &Value) -> Vec<Value> {
    let mut out = vec![];
    flatten(data, "", &mut out);
    out
}

fn auth(value: &Value) -> Value {
    if !truthy(value) {
        return json!({"type": "inherit"});
    }
    let kind = value.str("type");
    let get = |key: &str| value.text(key);
    match kind {
        _ if value.on("disabled") => json!({"type": "none"}),
        "none" => json!({"type": "none"}),
        "bearer" => json!({"type": "bearer", "token": get("token"), "prefix": get("prefix")}),
        "basic" | "digest" => json!({"type": kind, "username": get("username"), "password": get("password")}),
        "apikey" => json!({"type": "apikey", "name": get("key"), "value": get("value"), "in": match value.str("addTo") { "queryParams" => "query", "cookie" => "cookie", _ => "header" }}),
        "oauth2" => {
            let grant = match value.str("grantType") {
                grant @ ("client_credentials" | "password") => grant,
                _ => "authorization_code",
            };
            json!({"type": "oauth2", "grant": grant, "authUrl": get("authorizationUrl"), "tokenUrl": get("accessTokenUrl"), "clientId": get("clientId"), "clientSecret": get("clientSecret"), "scope": get("scope"),
                "audience": get("audience"), "username": get("username"), "password": get("password"), "clientAuth": if value.on("credentialsInBody") { "body" } else { "header" }})
        }
        _ => json!({"type": "inherit"}),
    }
}

fn load_request(source: &Value, parent: &str) -> Value {
    let body = &source["body"];
    let mime = body.str("mimeType");
    let fields = || body.list("params").iter().map(|row| {
        let file = row.str("type") == "file";
        merge(pair(&row.text("name"), if file { &row["fileName"] } else { &row["value"] }, !row.on("disabled")), json!({"file": file}))
    }).collect::<Vec<_>>();
    let mut kind = "http";
    let made = if mime == "application/graphql" {
        kind = "graphql";
        let text = body.text("text");
        let graph: Value = serde_json::from_str(if text.is_empty() { "{}" } else { &text }).unwrap_or(json!({"query": text}));
        let variables = match &graph["variables"] {
            Value::String(text) => text.clone(),
            other if truthy(other) => pretty(other),
            _ => String::new(),
        };
        json!({"type": "graphql", "text": graph.text("query"), "variables": variables})
    } else if mime.contains("urlencoded") {
        json!({"type": "form", "fields": fields()})
    } else if mime.contains("multipart") {
        json!({"type": "multipart", "fields": fields()})
    } else if body.on("fileName") {
        json!({"type": "binary", "file": body["fileName"]})
    } else if body.on("text") {
        let language = ["json", "xml", "html"].into_iter().find(|name| mime.contains(name)).unwrap_or("text");
        json!({"type": language, "text": body["text"]})
    } else {
        json!({"type": "none"})
    };
    let listed = |key: &str| source.list(key).iter().filter(|row| row.is_object()).map(|row| pair(&row.text("name"), &row["value"], !row.on("disabled"))).collect::<Vec<_>>();
    let (head, mut params) = split_query(&source.text("url"));
    params.extend(listed("parameters"));
    let id = if source.on("_id") { source.text("_id") } else { source["meta"].text("id") };
    if id.starts_with("ws-req") || head.starts_with("ws://") || head.starts_with("wss://") {
        kind = "ws";
    }
    let hook = |old: &str, new: &str| if source.on(old) { source.text(old) } else { source["scripts"].text(new) };
    let method = if source.on("method") { source.text("method").to_uppercase() } else { "GET".into() };
    request(&source.text("name"), parent, json!({"kind": kind, "method": method, "url": head, "params": params, "headers": listed("headers"), "pathParams": listed("pathParameters"), "body": made,
        "auth": auth(&source["authentication"]), "pre": hook("preRequestScript", "preRequest"), "post": hook("afterResponseScript", "afterResponse")}))
}

fn named(source: &Value, fallback: &str) -> String {
    if source.on("name") { source.text("name") } else { fallback.into() }
}

struct Flat<'a> {
    groups: HashMap<&'a str, &'a Value>,
    known: HashMap<String, String>,
    items: Vec<Value>,
}

impl Flat<'_> {
    /// The folder a resource belongs to, created on first use together with the ones above it.
    fn place(&mut self, key: &str) -> String {
        if let (Some(row), false) = (self.groups.get(key).copied(), self.known.contains_key(key)) {
            self.known.insert(key.into(), String::new());
            let parent = self.place(row.str("parentId"));
            let node = folder(&row.text("name"), &parent, json!({"variables": variables(&row["environment"]), "auth": auth(&row["authentication"])}));
            self.known.insert(key.into(), node.text("id"));
            self.items.push(node);
        }
        self.known.get(key).cloned().unwrap_or_else(|| self.items.first().map(|node| node.text("id")).unwrap_or_default())
    }
}

fn load_flat(data: &Value) -> (Vec<Value>, Vec<Value>) {
    let mut rows: Vec<&Value> = data.list("resources").iter().collect();
    let kind = |row: &Value| row.text("_type");
    let mut flat = Flat { groups: rows.iter().filter(|row| kind(row) == "request_group").map(|row| (row.str("_id"), *row)).collect(), known: HashMap::new(), items: vec![] };
    let mut spaces = vec![];
    for row in rows.iter().filter(|row| kind(row) == "workspace") {
        let node = folder(&named(row, "Insomnia"), "", json!({}));
        flat.known.insert(row.text("_id"), node.text("id"));
        spaces.push(row.text("_id"));
        flat.items.push(node);
    }
    let order = |row: &Value| row.get("metaSortKey").and_then(number).unwrap_or(0.0);
    rows.sort_by(|left, right| order(left).total_cmp(&order(right)));
    for row in rows.iter().filter(|row| kind(row) == "request_group") {
        flat.place(row.str("_id"));
    }
    for row in rows.iter().filter(|row| matches!(row.str("_type"), "request" | "websocket_request")) {
        let parent = flat.place(row.str("parentId"));
        flat.items.push(load_request(row, &parent));
    }
    let mut environments = vec![];
    for row in rows.iter().filter(|row| kind(row) == "environment" && row.on("data")) {
        // The base environment belongs to the workspace itself.
        if spaces.contains(&row.text("parentId")) {
            let id = flat.known.get(row.str("parentId")).cloned().unwrap_or_default();
            if let Some(node) = flat.items.iter_mut().find(|node| node.str("id") == id) {
                node["variables"] = variables(&row["data"]).into();
            }
        } else {
            environments.push(json!({"name": named(row, "Environment"), "variables": variables(&row["data"])}));
        }
    }
    (flat.items, environments)
}

fn load_tree(data: &Value) -> (Vec<Value>, Vec<Value>) {
    fn visit(children: &Value, parent: &str, items: &mut Vec<Value>) {
        for child in children.as_array().into_iter().flatten() {
            if let Some(children) = child.get("children") {
                let node = folder(&child.text("name"), parent, json!({"variables": variables(&child["environment"]), "auth": auth(&child["authentication"])}));
                let id = node.text("id");
                items.push(node);
                visit(children, &id, items);
            } else {
                items.push(load_request(child, parent));
            }
        }
    }
    let base = &data["environments"];
    let root = folder(&named(data, "Insomnia"), "", json!({"variables": variables(&base["data"])}));
    let id = root.text("id");
    let mut items = vec![root];
    visit(&data["collection"], &id, &mut items);
    let environments = base.list("subEnvironments").iter().map(|row| json!({"name": named(row, "Environment"), "variables": variables(&row["data"])})).collect();
    (items, environments)
}

pub fn load(data: &Value) -> Value {
    let mut data = data.clone();
    names(&mut data);
    let (items, environments) = if data.get("resources").is_some() { load_flat(&data) } else { load_tree(&data) };
    found("Insomnia export", items, environments)
}
