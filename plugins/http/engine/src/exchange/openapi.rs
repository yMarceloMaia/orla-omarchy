//! OpenAPI 3.0 and 3.1 documents.
use super::{folder, found, pair, request};
use crate::resolve::has_scheme;
use crate::util::*;
use serde_json::{Map, Value, json};
use std::collections::HashMap;

static NOTHING: Value = Value::Null;

struct Document<'a>(&'a Value);

impl<'a> Document<'a> {
    /// The value itself, or what its $ref points to inside this document.
    fn follow(&self, mut value: &'a Value) -> &'a Value {
        let mut seen: Vec<&str> = vec![];
        while let Some(target) = value.get("$ref") {
            let Some(path) = target.as_str().filter(|path| path.starts_with("#/") && !seen.contains(path)) else { return &NOTHING };
            seen.push(path);
            value = self.0.pointer(&path[1..]).unwrap_or(&NOTHING);
        }
        value
    }

    /// A plausible value for a schema.
    fn sample(&self, schema: &'a Value, depth: usize) -> Value {
        let schema = self.follow(schema);
        for key in ["example", "default", "const"] {
            if let Some(value) = schema.get(key) {
                return value.clone();
            }
        }
        for key in ["examples", "enum"] {
            if let Some(first) = schema.list(key).first() {
                return first.clone();
            }
        }
        if depth > 6 {
            return Value::Null;
        }
        if schema.on("allOf") {
            let mut merged = Map::new();
            for part in schema.list("allOf") {
                if let Value::Object(fields) = self.sample(part, depth + 1) {
                    merged.extend(fields);
                }
            }
            merged.extend(self.properties(schema, depth + 1));
            return merged.into();
        }
        for key in ["oneOf", "anyOf"] {
            if let Some(first) = schema.list(key).first() {
                return self.sample(first, depth + 1);
            }
        }
        let kind = match &schema["type"] {
            Value::Array(kinds) => kinds.iter().filter_map(Value::as_str).find(|kind| *kind != "null").unwrap_or(""),
            other => other.as_str().unwrap_or(""),
        };
        if kind == "object" || schema.get("properties").is_some() {
            return self.properties(schema, depth).into();
        }
        match kind {
            "array" => match self.sample(&schema["items"], depth + 1) {
                Value::Null => json!([]),
                item => json!([item]),
            },
            "integer" | "number" => json!(0),
            "boolean" => json!(true),
            "string" => json!(match schema.str("format") {
                "date" => "2026-01-01",
                "date-time" => "2026-01-01T00:00:00Z",
                "uuid" => "00000000-0000-4000-8000-000000000000",
                "email" => "user@example.com",
                "uri" => "https://example.com",
                _ => "string",
            }),
            _ => Value::Null,
        }
    }

    fn properties(&self, schema: &'a Value, depth: usize) -> Map<String, Value> {
        schema["properties"].as_object().into_iter().flatten().filter(|(_, value)| !self.follow(value).on("readOnly"))
            .map(|(name, value)| (name.clone(), self.sample(value, depth + 1))).collect()
    }

    fn security(&self, rules: Option<&Value>) -> Value {
        let Some(rules) = rules.filter(|rules| !rules.is_null()) else { return json!({"type": "inherit"}) };
        let name = rules.as_array().into_iter().flatten().filter_map(Value::as_object).find_map(|rule| rule.keys().next());
        let scheme = name.and_then(|name| self.0["components"]["securitySchemes"].get(name)).map_or(&NOTHING, |scheme| self.follow(scheme));
        if !truthy(scheme) {
            return json!({"type": "none"});
        }
        match scheme.str("type") {
            "http" if scheme.str("scheme").eq_ignore_ascii_case("basic") => json!({"type": "basic", "username": "{{username}}", "password": "{{password}}"}),
            "apiKey" => json!({"type": "apikey", "name": scheme.text("name"), "value": "{{apiKey}}", "in": if scheme.on("in") { scheme.str("in") } else { "header" }}),
            "oauth2" => {
                let flows = &scheme["flows"];
                let (flow, grant) = [("clientCredentials", "client_credentials"), ("authorizationCode", "authorization_code"), ("password", "password")].into_iter()
                    .find_map(|(key, grant)| Some((flows.get(key)?, grant))).unwrap_or((&NOTHING, "client_credentials"));
                let scopes = flow["scopes"].as_object().map(|scopes| scopes.keys().cloned().collect::<Vec<_>>().join(" ")).unwrap_or_default();
                json!({"type": "oauth2", "grant": grant, "authUrl": flow.text("authorizationUrl"), "tokenUrl": flow.text("tokenUrl"), "clientId": "{{clientId}}", "clientSecret": "{{clientSecret}}", "scope": scopes})
            }
            _ => json!({"type": "bearer", "token": "{{accessToken}}"}),
        }
    }

    fn body(&self, operation: &'a Value) -> Value {
        let content = self.follow(&operation["requestBody"])["content"].as_object();
        let Some((mime, media)) = content.and_then(|content| content.iter().find(|(name, _)| name.contains("json")).or_else(|| content.iter().next())) else {
            return json!({"type": "none"});
        };
        let named = media["examples"].as_object().and_then(|examples| examples.values().next()).map(|example| self.follow(example)["value"].clone());
        let example = media.get("example").filter(|example| !example.is_null()).cloned().or(named.filter(|example| !example.is_null())).unwrap_or_else(|| self.sample(&media["schema"], 0));
        if mime.contains("json") {
            json!({"type": "json", "text": pretty(&example)})
        } else if mime.contains("form") {
            let schema = &self.follow(&media["schema"])["properties"];
            let fields: Vec<Value> = example.as_object().into_iter().flatten().map(|(name, value)| {
                let file = self.follow(&schema[name.as_str()]).str("format") == "binary";
                merge(pair(name, if file { &NOTHING } else { value }, true), json!({"file": file}))
            }).collect();
            json!({"type": if mime.contains("multipart") { "multipart" } else { "form" }, "fields": fields})
        } else if mime.contains("xml") || mime.starts_with("text/") {
            json!({"type": if mime.contains("xml") { "xml" } else { "text" }, "text": example.as_str().unwrap_or("")})
        } else {
            json!({"type": "binary", "file": ""})
        }
    }
}

pub fn load(data: &Value) -> Result<Value> {
    let version = data.text("openapi");
    if !version.starts_with("3.0") && !version.starts_with("3.1") {
        let hint = if data.on("swagger") { " Convert this Swagger 2.0 file first." } else { "" };
        return job(format!("Only OpenAPI 3.0 and 3.1 documents are supported.{hint}"));
    }
    let document = Document(data);
    let server = data.list("servers").first().unwrap_or(&NOTHING);
    let mut base = server.text("url");
    for (name, value) in server["variables"].as_object().into_iter().flatten() {
        base = base.replace(&format!("{{{name}}}"), &value.text("default"));
    }
    let base = base.trim_end_matches('/');
    let (address, prefix) = if has_scheme(base) { (base, "") } else { ("", base) };
    let title = data["info"].text("title");
    let root = folder(if title.is_empty() { "OpenAPI" } else { &title }, "", json!({"auth": document.security(data.get("security")), "baseUrl": address, "variables": []}));
    let top = root.text("id");
    let (mut items, mut folders) = (vec![root], HashMap::new());
    for (path, entry) in data["paths"].as_object().into_iter().flatten() {
        let entry = document.follow(entry);
        for method in ["get", "post", "put", "patch", "delete", "head", "options", "trace"] {
            let Some(operation) = entry.get(method).filter(|operation| operation.is_object()) else { continue };
            let tag = operation.list("tags").first().map(scalar).unwrap_or_default();
            if !tag.is_empty() && !folders.contains_key(&tag) {
                let node = folder(&tag, &top, json!({}));
                folders.insert(tag.clone(), node.text("id"));
                items.push(node);
            }
            // The operation's parameters replace those of the path.
            let mut parameters: Vec<&Value> = vec![];
            for parameter in entry.list("parameters").iter().chain(operation.list("parameters")).map(|parameter| document.follow(parameter)) {
                let same = |other: &&Value| other["name"] == parameter["name"] && other["in"] == parameter["in"];
                match parameters.iter().position(same) {
                    Some(at) => parameters[at] = parameter,
                    None => parameters.push(parameter),
                }
            }
            let listed = |place: &str| parameters.iter().filter(|parameter| parameter.str("in") == place).map(|parameter| {
                let value = parameter.get("example").cloned().unwrap_or_else(|| document.sample(&parameter["schema"], 0));
                pair(&parameter.text("name"), if value == "string" { &NOTHING } else { &value }, place == "path" || parameter.on("required"))
            }).collect::<Vec<_>>();
            let (mut headers, cookies) = (listed("header"), listed("cookie"));
            if !cookies.is_empty() {
                let cookie = cookies.iter().map(|row| format!("{}={}", row.str("name"), row.str("value"))).collect::<Vec<_>>().join("; ");
                headers.push(pair("Cookie", &cookie.into(), true));
            }
            let name = ["summary", "operationId"].into_iter().map(|key| operation.text(key)).find(|text| !text.is_empty()).unwrap_or_else(|| format!("{} {path}", method.to_uppercase()));
            items.push(request(&name, folders.get(&tag).unwrap_or(&top), json!({"method": method.to_uppercase(), "url": format!("{prefix}{path}"), "params": listed("query"), "pathParams": listed("path"),
                "headers": headers, "body": document.body(operation), "auth": document.security(operation.get("security"))})));
        }
    }
    Ok(found("OpenAPI document", items, vec![]))
}
