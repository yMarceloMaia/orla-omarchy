//! Postman collections 2.x and environments.
use super::{folder, found, pair, request, split_query, used};
use crate::util::*;
use serde_json::{Value, json};

fn off(row: &Value) -> bool {
    row.on("disabled")
}

fn auth(value: Option<&Value>) -> Value {
    let inherit = json!({"type": "inherit"});
    let Some(value) = value.filter(|value| value.is_object()) else { return inherit };
    let kind = value.str("type");
    let get = |key: &str| match value.get(kind) {
        // Version 2.1 lists the fields; 2.0 has them as an object.
        Some(Value::Array(fields)) => fields.iter().rev().find(|row| row.str("key") == key).map(|row| row.text("value")).unwrap_or_default(),
        Some(fields) => fields.text(key),
        None => String::new(),
    };
    match kind {
        "noauth" => json!({"type": "none"}),
        "bearer" => json!({"type": "bearer", "token": get("token")}),
        "basic" | "digest" => json!({"type": kind, "username": get("username"), "password": get("password")}),
        "apikey" => json!({"type": "apikey", "name": get("key"), "value": get("value"), "in": if get("in").is_empty() { "header".into() } else { get("in") }}),
        "oauth2" => {
            let grant = match get("grant_type").as_str() {
                "password_credentials" => "password",
                "client_credentials" => "client_credentials",
                _ => "authorization_code",
            };
            json!({"type": "oauth2", "grant": grant, "authUrl": get("authUrl"), "tokenUrl": get("accessTokenUrl"), "clientId": get("clientId"), "clientSecret": get("clientSecret"), "scope": get("scope"),
                "username": get("username"), "password": get("password"), "clientAuth": if get("client_authentication") == "body" { "body" } else { "header" }})
        }
        _ => inherit,
    }
}

pub fn variables(values: &Value) -> Vec<Value> {
    values.as_array().into_iter().flatten().filter_map(|row| {
        let name = if row.on("key") { row.text("key") } else { row.text("id") };
        let enabled = row.get("enabled").is_none_or(truthy) && !off(row);
        (!name.is_empty()).then(|| merge(pair(&name, &row["value"], enabled), json!({"secret": row.str("type") == "secret"})))
    }).collect()
}

fn script(events: &Value, wanted: &str) -> String {
    let mut out = String::new();
    for event in events.as_array().into_iter().flatten() {
        if (event.str("listen") == "prerequest") == (wanted == "prerequest") {
            out = match event.pointer("/script/exec") {
                Some(Value::Array(lines)) => lines.iter().map(scalar).collect::<Vec<_>>().join("\n"),
                Some(text) => scalar(text),
                None => String::new(),
            };
        }
    }
    out
}

fn table(rows: &Value) -> Vec<Value> {
    rows.as_array().into_iter().flatten().filter(|row| row.is_object()).map(|row| pair(&row.text("key"), &row["value"], !off(row))).collect()
}

fn body(source: &Value, headers: &[Value]) -> Value {
    let body = &source["body"];
    match body.str("mode") {
        "raw" => {
            let text = body.text("raw");
            let language = body.pointer("/options/raw/language").and_then(Value::as_str).unwrap_or("text");
            let declared = headers.iter().find(|row| row.str("name").eq_ignore_ascii_case("content-type")).is_some_and(|row| row.str("value").contains("json"));
            let kind = if matches!(language, "json" | "xml" | "html") { language } else if declared || text.trim_start().starts_with(['{', '[']) { "json" } else { "text" };
            json!({"type": kind, "text": text})
        }
        "urlencoded" => json!({"type": "form", "fields": table(&body["urlencoded"])}),
        "formdata" => json!({"type": "multipart", "fields": body.list("formdata").iter().map(|row| {
            let file = row.str("type") == "file";
            let source = match &row["src"] {
                Value::Array(paths) => paths.first().cloned().unwrap_or_default(),
                other => other.clone(),
            };
            merge(pair(&row.text("key"), if file { &source } else { &row["value"] }, !off(row)), json!({"file": file}))
        }).collect::<Vec<_>>()}),
        "file" => json!({"type": "binary", "file": body["file"].text("src")}),
        "graphql" => json!({"type": "graphql", "text": body["graphql"].text("query"), "variables": body["graphql"].text("variables")}),
        _ => json!({"type": "none"}),
    }
}

pub fn load(data: &Value) -> Value {
    fn visit(children: &Value, parent: &str, items: &mut Vec<Value>) {
        for child in children.as_array().into_iter().flatten() {
            if let Some(children) = child.get("item") {
                let node = folder(&child.text("name"), parent, json!({"auth": auth(child.get("auth")), "variables": variables(&child["variable"])}));
                let id = node.text("id");
                items.push(node);
                visit(children, &id, items);
                continue;
            }
            let source = match &child["request"] {
                Value::String(url) => json!({"url": url}),
                other => other.clone(),
            };
            let url = match &source["url"] {
                Value::String(raw) => json!({"raw": raw}),
                other => other.clone(),
            };
            let (head, mut params) = split_query(&url.text("raw"));
            if url.on("query") {
                params = table(&url["query"]);
            }
            let headers = table(&source["header"]);
            let paths: Vec<Value> = url.list("variable").iter().map(|row| pair(&row.text("key"), &row["value"], true)).collect();
            let kind = if source["body"].str("mode") == "graphql" { "graphql" } else { "http" };
            let method = if source.on("method") { source.text("method").to_uppercase() } else { "GET".into() };
            items.push(request(&child.text("name"), parent, json!({"kind": kind, "method": method, "url": head, "params": params, "body": body(&source, &headers), "headers": headers,
                "pathParams": paths, "auth": auth(source.get("auth")), "pre": script(&child["event"], "prerequest"), "post": script(&child["event"], "test")})));
        }
    }
    let name = data["info"].text("name");
    let root = folder(if name.is_empty() { "Postman" } else { &name }, "", json!({"auth": auth(data.get("auth")), "variables": variables(&data["variable"])}));
    let id = root.text("id");
    let mut items = vec![root];
    visit(&data["item"], &id, &mut items);
    found("Postman collection", items, vec![])
}

fn out_table(node: &Value, key: &str) -> Vec<Value> {
    node.list(key).iter().map(|row| {
        let mut out = json!({"key": row.text("name"), "value": row.text("value")});
        if row.get("enabled") == Some(&Value::Bool(false)) {
            out["disabled"] = true.into();
        }
        out
    }).collect()
}

fn out_auth(node: &Value) -> Value {
    let auth = &node["auth"];
    let kind = auth.str("type");
    let keys: &[(&str, &str)] = match kind {
        "none" => return json!({"auth": {"type": "noauth"}}),
        "bearer" => &[("token", "token")],
        "basic" | "digest" => &[("username", "username"), ("password", "password")],
        "apikey" => &[("name", "key"), ("value", "value"), ("in", "in")],
        "oauth2" => &[("authUrl", "authUrl"), ("tokenUrl", "accessTokenUrl"), ("clientId", "clientId"), ("clientSecret", "clientSecret"), ("scope", "scope"), ("username", "username"), ("password", "password")],
        _ => return json!({}),
    };
    let mut fields: Vec<Value> = keys.iter().map(|(here, there)| json!({"key": there, "value": auth.text(here), "type": "string"})).collect();
    if kind == "oauth2" {
        let grant = match auth.str("grant") {
            "" => "client_credentials",
            "password" => "password_credentials",
            "authorization_code" => "authorization_code_with_pkce",
            other => other,
        };
        fields.push(json!({"key": "grant_type", "value": grant, "type": "string"}));
    }
    json!({"auth": {"type": kind, kind: fields}})
}

fn out_body(node: &Value) -> Value {
    let body = &node["body"];
    let kind = if node.str("kind") == "graphql" { "graphql" } else { body.str("type") };
    let made = match kind {
        "" | "none" => return json!({}),
        "form" => json!({"mode": "urlencoded", "urlencoded": out_table(body, "fields")}),
        "multipart" => json!({"mode": "formdata", "formdata": body.list("fields").iter().map(|row| if row.on("file") {
            json!({"key": row.text("name"), "type": "file", "src": row.text("value")})
        } else {
            json!({"key": row.text("name"), "type": "text", "value": row.text("value")})
        }).collect::<Vec<_>>()}),
        "binary" => json!({"mode": "file", "file": {"src": body.text("file")}}),
        "graphql" => json!({"mode": "graphql", "graphql": {"query": body.text("text"), "variables": body.text("variables")}}),
        _ => json!({"mode": "raw", "raw": body.text("text"), "options": {"raw": {"language": kind}}}),
    };
    json!({"body": made})
}

pub fn save(document: &Value) -> Value {
    fn children(items: &[Value], parent: &str) -> Vec<Value> {
        items.iter().filter(|node| node.str("parent") == parent).map(|node| {
            if node.str("type") == "folder" {
                return merge(json!({"name": node.text("name"), "item": children(items, node.str("id"))}), out_auth(node));
            }
            let query = used(node, "params").map(|row| format!("{}={}", row.text("name"), row.text("value"))).collect::<Vec<_>>().join("&");
            let events: Vec<Value> = [("pre", "prerequest"), ("post", "test")].into_iter().filter(|(key, _)| node.on(key))
                .map(|(key, listen)| json!({"listen": listen, "script": {"type": "text/javascript", "exec": node.str(key).split('\n').collect::<Vec<_>>()}})).collect();
            let method = if node.str("kind") == "graphql" { "POST".into() } else if node.on("method") { node.text("method") } else { "GET".into() };
            let raw = node.text("url") + &if query.is_empty() { query } else { format!("?{query}") };
            let sent = json!({"method": method, "header": out_table(node, "headers"), "url": {"raw": raw, "query": out_table(node, "params"), "variable": out_table(node, "pathParams")}});
            json!({"name": node.text("name"), "event": events, "response": [], "request": merge(merge(sent, out_auth(node)), out_body(node))})
        }).collect()
    }
    let items = document.list("items");
    let variables: Vec<Value> = items.iter().filter(|node| node.str("type") == "folder" && node.str("parent").is_empty()).flat_map(|node| node.list("variables"))
        .map(|row| json!({"key": row.text("name"), "value": row.text("value")})).collect();
    json!({"info": {"name": document.text("name"), "schema": "https://schema.getpostman.com/json/collection/v2.1.0/collection.json"}, "item": children(items, ""), "variable": variables})
}
