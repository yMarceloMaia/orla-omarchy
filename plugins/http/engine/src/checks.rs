//! Read values out of a response, and test them.
use crate::regex;
use crate::resolve::Context;
use crate::transfer::header_of;
use crate::util::*;
use fancy_regex::Regex;
use serde_json::{Value, json};

/// Why a value could not be read, in words for the user.
type Found<T> = std::result::Result<T, String>;

fn walk<'a>(data: &'a Value, path: &str) -> Found<&'a Value> {
    let path = path.trim();
    let path = path.strip_prefix('$').unwrap_or(path);
    let step = regex!(r#"^(?:\.?([^.\[\]"']+)|\[(-?\d+)\]|\[(?:"([^"]*)"|'([^']*)')\])"#);
    let (mut data, mut rest) = (data, path);
    while !rest.is_empty() {
        let Some(found) = step.captures(rest).ok().flatten() else {
            return Err(format!("Invalid path near “{}”", clip(rest, 20)));
        };
        let key = (1..=4).find_map(|index| found.get(index)).map_or("", |key| key.as_str());
        let next = match data {
            Value::Array(items) => key.trim().parse::<i64>().ok().and_then(|at| usize::try_from(if at < 0 { at + items.len() as i64 } else { at }).ok()).and_then(|at| items.get(at)),
            Value::Object(fields) => fields.get(key),
            _ => None,
        };
        data = next.ok_or_else(|| format!("{} was not found", if path.is_empty() { "$" } else { path }))?;
        rest = &rest[found.get(0).map_or(rest.len(), |all| all.end())..];
    }
    Ok(data)
}

fn plain(value: &Value) -> String {
    value.as_str().map_or_else(|| dumps(value), str::to_string)
}

fn pattern(text: &str) -> Found<Regex> {
    Regex::new(text).map_err(|error| format!("Invalid pattern: {error}"))
}

pub struct Answer<'a> {
    response: &'a Value,
    text: &'a str,
    parsed: Option<Value>,
}

impl<'a> Answer<'a> {
    pub fn new(response: &'a Value, text: &'a str) -> Answer<'a> {
        Answer { response, text, parsed: serde_json::from_str(text).ok() }
    }

    fn read(&self, source: &str, path: &str) -> Found<Value> {
        match source {
            "status" | "time" | "size" => Ok(json!(self.response.get(source).and_then(number).unwrap_or(0.0).round_ties_even() as i64)),
            "header" => header_of(self.response, path.trim()).map(Value::from).ok_or_else(|| format!("There is no {path} header")),
            "cookie" => self.response.list("cookies").iter().find(|cookie| cookie.str("name") == path.trim()).map(|cookie| cookie["value"].clone())
                .ok_or_else(|| format!("There is no {path} cookie")),
            "json" => walk(self.parsed.as_ref().ok_or("The response is not JSON")?, path).cloned(),
            "regex" => {
                let regex = pattern(path)?;
                let found = regex.captures(self.text).ok().flatten().ok_or("The pattern did not match")?;
                Ok(found.get(usize::from(regex.captures_len() > 1)).map_or(Value::Null, |part| part.as_str().into()))
            }
            _ => Ok(self.text.into()),
        }
    }
}

fn numeric(value: &Value) -> Found<f64> {
    number(value).ok_or_else(|| format!("{} is not a number", clip(&plain(value), 60)))
}

/// Equality of JSON values, where 1 and 1.0 are the same number.
fn same(left: &Value, right: &Value) -> bool {
    match (left, right) {
        (Value::Number(a), Value::Number(b)) => a == b || a.as_i64().is_none() | b.as_i64().is_none() && a.as_f64() == b.as_f64(),
        (Value::Array(a), Value::Array(b)) => a.len() == b.len() && a.iter().zip(b).all(|(a, b)| same(a, b)),
        (Value::Object(a), Value::Object(b)) => a.len() == b.len() && a.iter().all(|(key, a)| b.get(key).is_some_and(|b| same(a, b))),
        _ => left == right,
    }
}

fn compare(actual: &Value, op: &str, wanted: &str) -> Found<bool> {
    Ok(match op {
        "lt" => numeric(actual)? < numeric(&wanted.into())?,
        "gt" => numeric(actual)? > numeric(&wanted.into())?,
        "contains" => match actual {
            Value::Array(items) => items.iter().any(|item| plain(item) == wanted),
            other => plain(other).contains(wanted),
        },
        "matches" => hit(&pattern(wanted)?, &plain(actual)),
        "type" => wanted.trim().to_lowercase() == match actual {
            Value::String(_) => "string",
            Value::Bool(_) => "boolean",
            Value::Number(_) => "number",
            Value::Array(_) => "array",
            Value::Object(_) => "object",
            Value::Null => "null",
        },
        _ => {
            let equal = plain(actual) == wanted || !actual.is_string() && serde_json::from_str(wanted).is_ok_and(|wanted: Value| same(&wanted, actual));
            equal == (op == "eq")
        }
    })
}

fn words(op: &str) -> &str {
    match op {
        "eq" => "equals",
        "ne" => "is not",
        "lt" => "is less than",
        "gt" => "is greater than",
        "type" => "is of type",
        "missing" => "is missing",
        other => other,
    }
}

fn field<'a>(row: &'a Value, key: &str, fallback: &'a str) -> &'a str {
    row.get(key).and_then(Value::as_str).unwrap_or(fallback)
}

fn active<'a>(context: &'a Context, key: &str) -> impl Iterator<Item = &'a Value> {
    context.request.list(key).iter().filter(|row| row.get("enabled") != Some(&Value::Bool(false)))
}

pub fn assertions(context: &Context, answer: &Answer) -> Result<Vec<Value>> {
    active(context, "assertions").map(|row| {
        let (source, op) = (field(row, "source", "status"), field(row, "op", "eq"));
        let (path, wanted) = (context.field(row, "path")?, context.field(row, "value")?);
        let shown = if matches!(op, "exists" | "missing") { "" } else { &wanted };
        let name = [source, &path, words(op), shown].into_iter().filter(|part| !part.is_empty()).collect::<Vec<_>>().join(" ");
        let (ok, detail) = match answer.read(source, &path) {
            Ok(actual) => {
                let tested = if op == "missing" { Ok(false) } else if op == "exists" { Ok(true) } else { compare(&actual, op, &wanted) };
                match tested {
                    Ok(ok) => (ok, format!("Got {}", clip(&context.mask(&plain(&actual)), 200))),
                    Err(problem) => (false, problem),
                }
            }
            Err(problem) => (op == "missing", problem),
        };
        Ok(json!({"name": context.mask(&name), "ok": ok, "detail": if ok { "" } else { &detail }}))
    }).collect()
}

/// Values to save, and what could not be found.
pub fn extract(context: &Context, answer: &Answer) -> Result<(Vec<Value>, Vec<String>)> {
    let (mut found, mut problems) = (vec![], vec![]);
    for row in active(context, "extract").filter(|row| !row.text("name").trim().is_empty()) {
        match answer.read(field(row, "source", "json"), &context.field(row, "path")?) {
            Ok(value) => found.push(json!({"scope": if row.on("scope") { row.str("scope") } else { "environment" }, "name": row.text("name").trim(), "value": plain(&value),
                "secret": row.get("secret") != Some(&Value::Bool(false))})),
            Err(problem) => problems.push(format!("{} was not saved: {problem}.", row.text("name"))),
        }
    }
    Ok((found, problems))
}
