//! The HTTP client's engine. One job per process: a JSON line on stdin, JSON events on stdout, nothing left running.
mod checks;
mod curl;
mod exchange;
mod oauth;
mod resolve;
mod scripts;
mod storage;
mod transfer;
mod util;

use resolve::{Body, Context, prepare, row_name};
use serde_json::{Value, json};
use std::collections::HashMap;
use std::io::{Read, Write};
use std::sync::Mutex;
use storage::Vault;
use transfer::Emit;
use util::*;

const SNAPSHOT: usize = 256 * 1024;
const COMPARE_LINES: usize = 20000;

fn emit(event: Value) {
    let mut out = std::io::stdout().lock();
    // Nobody listens any more: there is nothing left to do.
    if out.write_all((event.to_string() + "\n").as_bytes()).and_then(|()| out.flush()).is_err() {
        std::process::exit(0);
    }
}

static REST: Mutex<Vec<u8>> = Mutex::new(vec![]);

/// Bytes that arrived behind the first line: commands for a WebSocket.
pub fn rest_of_input() -> Vec<u8> {
    REST.lock().map(|mut rest| std::mem::take(&mut *rest)).unwrap_or_default()
}

fn read_job() -> Option<Value> {
    let (mut data, mut buffer) = (vec![], vec![0; 65536]);
    let mut input = std::io::stdin().lock();
    loop {
        let from = data.len();
        let count = input.read(&mut buffer).ok()?;
        data.extend_from_slice(&buffer[..count]);
        if let Some(at) = data[from..].iter().position(|byte| *byte == b'\n') {
            *REST.lock().ok()? = data.split_off(from + at + 1);
        } else if count > 0 {
            continue;
        }
        return serde_json::from_slice(&data).ok();
    }
}

fn failed(message: &str) -> Value {
    json!({"type": "response", "status": 0, "reason": "", "error": message, "headers": [], "cookies": [], "redirects": [], "time": 0, "size": 0, "text": "",
        "tests": [], "logs": [], "saved": [], "warnings": [], "sent": null})
}

fn is_write(request: &Value) -> bool {
    match request.str("kind") {
        "graphql" => request.get("body").is_some_and(|body| body.str("text").contains("mutation")),
        "ws" | "sse" => false,
        _ => matches!(request.text("method").to_uppercase().as_str(), "POST" | "PUT" | "PATCH" | "DELETE" | "CONNECT"),
    }
}

fn guarded(job: &Value) -> bool {
    job.get("environment").is_some_and(|environment| environment.on("guard")) && !job.on("confirmed")
}

#[derive(Default)]
struct Report {
    tests: Vec<Value>,
    logs: Vec<Value>,
    saved: Vec<Value>,
    warnings: Vec<String>,
}

/// Values a script or an extraction produced, seen by the rest of this run at once.
fn apply_sets(context: &mut Context, sets: &[Value]) -> Result<Vec<Value>> {
    let mut saved = vec![];
    for item in sets {
        let (name, scope) = (item.text("name"), item.str("scope"));
        let value = item.get("value").filter(|value| !value.is_null()).map(resolve::plain);
        if scope == "local" {
            match value {
                Some(value) => context.local.insert(name, value.into()),
                None => context.local.shift_remove(&name),
            };
            continue;
        }
        if scope.is_empty() {
            continue;
        }
        let found = match scope {
            "environment" => truthy(&context.environment),
            "collection" => context.chain.first().is_some_and(truthy),
            _ => false,
        };
        let scope = if found { scope } else { "workspace" };
        let level = |context: &Context| match scope {
            "environment" => context.environment.clone(),
            "collection" => context.chain[0].clone(),
            _ => context.workspace.clone(),
        };
        let mut node = level(context);
        let held = resolve::rows(&node, "variables").find(|row| row_name(row) == name).cloned();
        let table = list_mut(&mut node, "variables");
        let at = held.as_ref().and_then(|held| table.iter().position(|row| row == held));
        match value {
            None => {
                if let Some(at) = at {
                    table.remove(at);
                }
                saved.push(json!({"scope": scope, "name": name, "value": null}));
            }
            Some(mut value) => {
                let secret = item.get("secret").map_or_else(|| held.as_ref().is_some_and(|held| held.on("secret")) || sensitive(&name), truthy);
                if secret {
                    context.hide(&value);
                    if let Some(held) = &held
                        && context.literal(&held.get("value").map(resolve::plain).unwrap_or_default())? == value {
                        continue;
                    }
                    value = context.vault.keep(&value)?;
                }
                let row = json!({"name": name, "value": value, "secret": secret, "enabled": true});
                match at {
                    Some(at) => table[at] = merge(table[at].clone(), json!({"value": value, "secret": secret})),
                    None => table.push(row),
                }
                saved.push(json!({"scope": scope, "name": name, "value": value, "secret": secret}));
            }
        }
        match scope {
            "environment" => context.environment = node,
            "collection" => context.chain[0] = node,
            _ => context.workspace = node,
        }
    }
    context.reload();
    Ok(saved)
}

fn run_script(context: &mut Context, phase: &str, report: &mut Report, response: Option<Value>) -> Result<bool> {
    let code = context.request.text(phase);
    if code.trim().is_empty() || !context.request.on("scripts") {
        return Ok(true);
    }
    let result = scripts::run(&code, phase, context, response)?;
    report.logs.extend(result.list("logs").iter().map(|log| merge(log.clone(), json!({"text": context.mask(log.str("text"))}))));
    report.tests.extend(result.list("tests").iter().map(|test| merge(test.clone(), json!({"detail": context.mask(test.str("detail"))}))));
    let (headers, sets): (Vec<Value>, Vec<Value>) = result.list("sets").iter().cloned().partition(|item| item.get("header").is_some());
    if phase == "pre" {
        for item in headers {
            let name = item.str("header");
            let table = list_mut(&mut context.request, "headers");
            table.retain(|row| !row.text("name").eq_ignore_ascii_case(name));
            if !item["value"].is_null() {
                table.push(json!({"name": name, "value": item["value"], "enabled": true}));
            }
        }
        let changed = &result["request"];
        context.request["method"] = changed["method"].clone();
        context.request["url"] = changed["url"].clone();
        if !changed["body"].is_null() && context.request.pointer("/body/text") != Some(&changed["body"]) {
            let held = context.request.get("body").filter(|body| body.is_object()).cloned().unwrap_or(json!({}));
            context.request["body"] = merge(merge(json!({"type": "json"}), held), json!({"text": changed["body"]}));
        }
    }
    report.saved.extend(apply_sets(context, &sets)?);
    if result.on("error") {
        let name = if phase == "pre" { "Pre-request" } else { "Post-response" };
        report.logs.push(json!({"level": "error", "text": format!("{name} script: {}", context.mask(result.str("error")))}));
        return Ok(false);
    }
    Ok(true)
}

fn snapshot(request: &Value) -> Value {
    let mut copy = request.clone();
    if copy.pointer("/body/text").and_then(Value::as_str).is_some_and(|text| text.len() > SNAPSHOT) {
        copy["body"]["text"] = "".into();
        copy["bodyOmitted"] = true.into();
    }
    copy
}

/// The part of a run that can end with a message in the response instead of an answer.
fn exchange_with(context: &mut Context, run: &str, workspace: &str, report: &mut Report, sent: &mut Value, stream: Emit) -> Result<Value> {
    if !run_script(context, "pre", report, None)? {
        return refuse("The pre-request script failed, so nothing was sent.");
    }
    let auth = context.auth();
    let token = if auth.str("type") == "oauth2" { Some(oauth::token(context, &auth, run, stream, false)?) } else { None };
    let prepared = prepare(context, token.as_deref())?;
    report.warnings.extend(prepared.warnings.iter().cloned());
    let shown: Vec<_> = prepared.headers.iter().filter(|(_, value)| !value.is_empty()).map(|(name, value)| json!([name, context.mask_header(name, value)])).collect();
    let body = if let Body::Data(data) = &prepared.body { String::from_utf8_lossy(data).into_owned() } else { String::new() };
    *sent = json!({"method": prepared.method, "url": context.mask_url(&prepared.url), "headers": shown, "body": context.mask(clip(&body, 65536))});
    stream(merge(json!({"type": "sent"}), sent.clone()));
    if prepared.kind == "ws" {
        let base = merge(failed(""), json!({"sent": sent}));
        return Ok(merge(base, transfer::websocket(&prepared, workspace, stream)?));
    }
    let mut response = transfer::send(&prepared, run, Some(workspace), Some(stream))?;
    let (text, more) = transfer::text_of(&response, transfer::TEXT_LIMIT)?;
    response = merge(response, json!({"type": "response", "text": text.as_deref().unwrap_or(""), "binary": text.is_none(), "more": more, "sent": sent}));
    response["error"] = context.mask(response.str("error")).into();
    response["url"] = context.mask_url(response.str("url")).into();
    for hop in list_mut(&mut response, "redirects") {
        hop["url"] = context.mask_url(hop.str("url")).into();
    }
    if !response.on("error") {
        let whole = if more && text.is_some() && (context.request.on("assertions") || context.request.on("extract")) {
            transfer::text_of(&response, 16 * 1024 * 1024)?.0
        } else {
            text.clone()
        };
        let answer = checks::Answer::new(&response, whole.as_deref().unwrap_or(""));
        let (values, problems) = checks::extract(context, &answer)?;
        report.saved.extend(apply_sets(context, &values)?);
        report.warnings.extend(problems);
        report.tests.extend(checks::assertions(context, &answer)?);
        let seen = json!({"status": response["status"], "reason": response["reason"], "time": response["time"], "size": response["size"], "headers": response["headers"], "text": text});
        run_script(context, "post", report, Some(seen))?;
    }
    Ok(response)
}

/// Runs one request from script to assertions and returns the response event.
fn execute(job: &Value, context: &mut Context, run: &str, stream: Emit) -> Result<Value> {
    storage::safe(run)?;
    let workspace = storage::safe(context.workspace.str("id"))?.to_string();
    let original = snapshot(&context.request);
    let (mut report, mut sent, started) = (Report::default(), Value::Null, now_ms());
    let outcome = exchange_with(context, run, &workspace, &mut report, &mut sent, stream);
    let mut response = match outcome {
        Ok(response) => response,
        Err(Fail::Request(text)) => merge(failed(&context.mask(&text)), json!({"sent": sent})),
        Err(Fail::Curl(code, text)) => merge(failed(&context.mask(&text)), json!({"sent": sent, "errorCode": code})),
        Err(other) => return Err(other),
    };
    let passed = report.tests.iter().filter(|test| test.on("ok")).count();
    let total = report.tests.len();
    response = merge(response, json!({"tests": report.tests, "logs": report.logs, "saved": report.saved, "warnings": report.warnings, "run": run, "at": started as i64}));
    if !sent.is_null() && job.get("record") != Some(&Value::Bool(false)) {
        let nothing = Value::Null;
        let environment = job.get("environment").unwrap_or(&nothing);
        let entry = json!({
            "id": run, "at": response["at"], "method": sent["method"], "kind": if original.on("kind") { original.str("kind") } else { "http" }, "url": sent["url"], "name": original.text("name"),
            "requestId": original.text("id"), "environment": environment.text("name"), "environmentId": environment.text("id"), "status": response["status"],
            "ms": response.get("time").and_then(number).unwrap_or(0.0).round_ties_even() as i64, "size": response["size"], "error": response.str("error").split('\n').next(),
            "mime": response.str("mime"), "passed": passed, "failed": total - passed, "request": original,
        });
        storage::history_add(&workspace, &entry, job.number("historyLimit", 200), job.number("historyMb", 20).max(0) as u64 * 1024 * 1024)?;
        storage::prune_bodies();
    }
    Ok(response)
}

fn run_one(job: &Value, vault: &Vault) -> Result<Value> {
    if guarded(job) && is_write(&job["request"]) {
        let method = if job["request"].on("method") { job["request"].str("method") } else { "GET" };
        return Ok(json!({"type": "confirm", "method": method, "environment": job["environment"].str("name"), "count": 1}));
    }
    let run = if job.on("run") { job.text("run") } else { new_id() };
    execute(job, &mut Context::new(job, vault), &run, &emit)
}

/// Runs requests in order in one process, carrying variables and cookies from one to the next.
fn run_many(job: &Value, vault: &Vault) -> Result<Value> {
    let steps = job.list("steps");
    let writes = steps.iter().filter(|step| is_write(&step["request"])).count();
    if guarded(job) && writes > 0 {
        return Ok(json!({"type": "confirm", "method": "", "environment": job["environment"].str("name"), "count": writes}));
    }
    let (mut done, mut good) = (0, 0);
    let mut base = json!({"workspace": job["workspace"], "environment": job["environment"]});
    // Folders appear in several chains: one copy each, so a saved variable reaches every later step.
    let mut shared: HashMap<String, Value> = HashMap::new();
    for (index, step) in steps.iter().enumerate() {
        if transfer::cancelled() {
            break;
        }
        let chain: Vec<Value> = step.list("chain").iter().map(|level| shared.entry(level.text("id")).or_insert_with(|| level.clone()).clone()).collect();
        let collection = chain.first().map(|level| level.text("id")).unwrap_or_default();
        emit(json!({"type": "step", "index": index, "state": "running"}));
        let mut context = Context::new(&merge(base.clone(), json!({"request": step["request"], "chain": chain})), vault);
        let result = execute(job, &mut context, &new_id(), &|_| {})?;
        for level in context.chain {
            shared.insert(level.text("id"), level);
        }
        base = json!({"workspace": context.workspace, "environment": context.environment});
        let tests = result.list("tests");
        let clean = !result.on("error") && tests.iter().all(|test| test.on("ok"));
        let ok = clean && (!tests.is_empty() || (200..400).contains(&result.number("status", 0)));
        done += 1;
        good += usize::from(ok);
        emit(json!({"type": "step", "index": index, "state": if ok { "passed" } else { "failed" }, "status": result["status"], "ms": result.get("time").and_then(number).unwrap_or(0.0).round_ties_even() as i64,
            "size": result["size"], "run": result["run"], "error": result.str("error").split('\n').next(), "tests": tests, "saved": result["saved"], "warnings": result["warnings"], "collection": collection}));
        if !ok && job.on("stopOnFailure") {
            break;
        }
        if job.number("delay", 0) > 0 && index + 1 < steps.len() {
            // A signal cuts the wait short, and the next turn notices it.
            unsafe { libc::usleep(job.number("delay", 0).min(60_000) as u32 * 1000) };
        }
    }
    Ok(json!({"type": "finished", "done": done, "passed": good, "total": steps.len()}))
}

fn lines_for_diff(run: &str) -> Result<Vec<String>> {
    let path = storage::body_path(run)?;
    let Ok(data) = path.metadata() else { return job("That response is no longer stored. Send the request again.") };
    if data.len() > 5 * 1024 * 1024 {
        return job("Responses over 5 MB cannot be compared here.");
    }
    let bytes = std::fs::read(path)?;
    let text = serde_json::from_slice(&bytes).map_or_else(|_| String::from_utf8_lossy(&bytes).into_owned(), |value| pretty(&sorted(value)));
    Ok(text.lines().map(str::to_string).collect())
}

fn compare(job_: &Value) -> Result<Value> {
    use similar::{Algorithm, DiffTag, capture_diff_slices_deadline, group_diff_ops};
    let (left, right) = (lines_for_diff(job_.str("left"))?, lines_for_diff(job_.str("right"))?);
    if left.len().max(right.len()) > COMPARE_LINES {
        return job(format!("Responses over {COMPARE_LINES} lines cannot be compared here."));
    }
    let limit = std::time::Instant::now() + std::time::Duration::from_secs(5);
    let ops = capture_diff_slices_deadline(Algorithm::Myers, &left, &right, Some(limit));
    let (mut lines, mut added, mut removed) = (vec![], 0, 0);
    let place = |from: usize, count: usize| match count {
        1 => format!("{}", from + 1),
        0 => format!("{from},0"),
        _ => format!("{},{count}", from + 1),
    };
    for group in group_diff_ops(ops, 3) {
        let (Some(first), Some(last)) = (group.first(), group.last()) else { continue };
        let (old, new) = (first.old_range().start..last.old_range().end, first.new_range().start..last.new_range().end);
        lines.push(json!({"kind": "@", "text": format!("@@ -{} +{} @@", place(old.start, old.len()), place(new.start, new.len()))}));
        for op in &group {
            if op.tag() == DiffTag::Equal {
                lines.extend(left[op.old_range()].iter().map(|line| json!({"kind": " ", "text": line})));
                continue;
            }
            removed += op.old_range().len();
            added += op.new_range().len();
            lines.extend(left[op.old_range()].iter().map(|line| json!({"kind": "-", "text": line})));
            lines.extend(right[op.new_range()].iter().map(|line| json!({"kind": "+", "text": line})));
        }
    }
    lines.truncate(5000);
    Ok(json!({"lines": lines, "added": added, "removed": removed}))
}

fn get_token(job_: &Value, vault: &Vault) -> Result<Value> {
    let context = Context::new(job_, vault);
    let auth = context.auth();
    if let Err(error) = oauth::token(&context, &auth, &new_id(), &emit, true) {
        return job(context.mask(error.message()));
    }
    let expires = oauth::held(&context, &auth).get("expires").and_then(number).unwrap_or(0.0) as libc::time_t;
    let until = if expires > 0 {
        let mut local: libc::tm = unsafe { std::mem::zeroed() };
        unsafe { libc::localtime_r(&expires, &mut local) };
        format!(" Valid until {:02}:{:02}.", local.tm_hour, local.tm_min)
    } else {
        String::new()
    };
    Ok(json!({"message": format!("Token saved.{until}")}))
}

fn strings(value: &Value, key: &str) -> Vec<String> {
    value.list(key).iter().filter_map(Value::as_str).map(str::to_string).collect()
}

fn history(job_: &Value) -> Result<Value> {
    let workspace = storage::safe(job_.str("workspaceId"))?;
    match job_.str("op") {
        "get" => {
            let row = storage::history_rows(workspace)?.into_iter().find(|row| row.str("id") == job_.str("id"));
            return row.map_or_else(|| job("This entry is no longer in the history."), |row| Ok(json!({"entry": row})));
        }
        "delete" | "clear" => {
            let ids = strings(job_, "ids");
            let secrets = storage::history_delete(workspace, (job_.str("op") == "delete").then_some(&ids))?;
            Vault::new(None).collect(&secrets)?;
        }
        _ => {}
    }
    Ok(json!({"rows": storage::history_list(workspace, job_.number("limit", 200))?}))
}

fn cookies(job: &Value) -> Result<Value> {
    let workspace = storage::safe(job.str("workspaceId"))?;
    match job.str("op") {
        "clear" => storage::cookies_clear(workspace)?,
        op @ ("set" | "remove") => storage::cookie_change(workspace, &job["cookie"], op == "remove")?,
        _ => {}
    }
    Ok(json!({"rows": storage::cookies_list(workspace)?}))
}

fn save_body(job_: &Value) -> Result<Value> {
    let source = storage::body_path(job_.str("run"))?;
    if !source.exists() {
        return job("This response is no longer stored. Send the request again.");
    }
    let name = if job_.on("name") { job_.str("name") } else { "response" };
    let Some(target) = exchange::choose_save(name)? else { return Ok(json!({"message": ""})) };
    // Copied by content: the cache is private, and the saved file gets the usual permissions.
    std::io::copy(&mut std::fs::File::open(source)?, &mut std::fs::File::create(&target)?)?;
    Ok(json!({"message": format!("Saved to {}", target.file_name().unwrap_or_default().to_string_lossy())}))
}

fn answer(job_: &Value, vault: &Vault) -> Result<Value> {
    Ok(match job_.str("action") {
        "run" => run_one(job_, vault)?,
        "runner" => run_many(job_, vault)?,
        "token" => get_token(job_, vault)?,
        "history" => history(job_)?,
        "cookies" => cookies(job_)?,
        "compare" => compare(job_)?,
        "save" => save_body(job_)?,
        "secret" => {
            if !is_secret_id(job_.str("id")) {
                return job("Invalid identifier");
            }
            json!({"keyring": vault.put(job_.str("id"), job_.str("value"))?})
        }
        "reveal" => json!({"value": vault.get(job_.str("id")).unwrap_or_default()}),
        "collect" => json!({"gone": vault.collect(&strings(job_, "ids"))?}),
        "forget" => json!({"gone": vault.collect(&storage::forget_workspace(job_.str("workspaceId"))?)?}),
        "pick" => {
            let path = exchange::choose_open(if job_.on("title") { job_.str("title") } else { "Choose a file" })?;
            json!({"path": path.map(|path| path.to_string_lossy().into_owned()).unwrap_or_default()})
        }
        "curl" => json!({"text": exchange::to_curl(Context::new(job_, vault), job_.on("credentials"))?}),
        "import" => exchange::load(job_, vault)?,
        "export" => exchange::save(job_, vault)?,
        "tools" => json!({"scripts": scripts::available(), "websocket": curl::version() >= (8, 11, 0)}),
        _ => return job("Unknown action"),
    })
}

fn main() {
    // Name nothing on a crash: details could carry a credential into the shell's log.
    std::panic::set_hook(Box::new(|_| {
        println!("{}", json!({"type": "failed", "error": "The HTTP engine failed."}));
        std::process::exit(1);
    }));
    transfer::die_with_parent();
    let Some(mut job) = read_job() else {
        emit(json!({"type": "failed", "error": "The HTTP engine received no job."}));
        std::process::exit(1);
    };
    curl::init();
    if ["run", "runner", "token"].contains(&job.str("action")) {
        transfer::watch_for_cancel();
    }
    let vault = Vault::new(object(&mut job).shift_remove("pendingSecrets"));
    let result = answer(&job, &vault).unwrap_or_else(|error| json!({"error": error.message()}));
    emit(if result.get("type").is_some() { result } else { merge(json!({"type": "result"}), result) });
}
