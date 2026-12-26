//! Run request scripts in QuickJS inside bubblewrap: no network, no home folder, bounded time and memory.
use crate::resolve::{Context, plain, row_name, rows};
use crate::util::*;
use serde_json::{Map, Value, json};
use std::io::Read;
use std::os::fd::{AsRawFd, FromRawFd};
use std::process::{Command, Stdio};
use std::time::Duration;

const SECONDS: u64 = 5;
const MEMORY_KB: &str = "65536";
const OUTPUT: u64 = 4 * 1024 * 1024;

pub fn available() -> bool {
    which("qjs").is_some() && which("bwrap").is_some()
}

fn execute(source: &str) -> Result<String> {
    let real = |name| which(name).and_then(|path| path.canonicalize().ok());
    let (Some(engine), Some(jail)) = (real("qjs"), real("bwrap")) else {
        return refuse("Scripts need the quickjs-ng and bubblewrap packages. Install them, or turn scripts off for this request.");
    };
    // Anonymous memory, inherited by the jail alone: the script never exists as a file.
    let fd = unsafe { libc::memfd_create(c"orla-script".as_ptr(), 0) };
    if fd < 0 {
        return Err(std::io::Error::last_os_error().into());
    }
    let mut file = unsafe { std::fs::File::from_raw_fd(fd) };
    std::io::Write::write_all(&mut file, source.as_bytes())?;
    std::io::Seek::rewind(&mut file)?;
    let mut child = Command::new(jail)
        .args(["--unshare-all", "--die-with-parent", "--new-session", "--clearenv", "--cap-drop", "ALL", "--ro-bind"]).arg(engine)
        .args(["/engine/qjs", "--ro-bind", "/usr/lib", "/usr/lib", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64", "--ro-bind-data"]).arg(file.as_raw_fd().to_string())
        .args(["/engine/script.js", "--chdir", "/engine", "/engine/qjs", "--memory-limit", MEMORY_KB, "/engine/script.js"])
        .stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn()?;
    drop(file);
    let deadline = Deadline::new(&child, Duration::from_secs(SECONDS));
    let mut output = vec![];
    let read = child.stdout.take().map(|pipe| pipe.take(OUTPUT).read_to_end(&mut output));
    let late = deadline.passed();
    let _ = child.kill();
    let _ = child.wait();
    read.transpose()?;
    if late {
        return refuse(format!("The script was stopped after {SECONDS} seconds."));
    }
    Ok(String::from_utf8_lossy(&output).into_owned())
}

/// The variables of one level. A credential is only handed over when the script names its variable.
fn values(context: &Context, level: &Value, code: &str) -> Result<Map<String, Value>> {
    let mut found = Map::new();
    for row in rows(level, "variables") {
        let (name, value) = (row_name(row), row.get("value").map(plain).unwrap_or_default());
        if secret_id(&value).is_none() {
            found.insert(name, value.into());
        } else if mentions(code, &name) {
            found.insert(name, context.literal(&value)?.into());
        }
    }
    Ok(found)
}

fn mentions(code: &str, name: &str) -> bool {
    let part = |letter: char| letter.is_alphanumeric() || "_-".contains(letter);
    code.match_indices(name).any(|(at, _)| !code[..at].ends_with(part) && !code[at + name.len()..].starts_with(part))
}

pub fn run(code: &str, phase: &str, context: &Context, response: Option<Value>) -> Result<Value> {
    if !available() {
        return refuse("Scripts need the quickjs-ng and bubblewrap packages. Install them, or turn scripts off for this request.");
    }
    let mut merged = Map::new();
    for level in context.levels() {
        merged.extend(values(context, level, code)?);
    }
    merged.extend(context.local.clone());
    let request = &context.request;
    let headers: Vec<Value> = rows(request, "headers").map(|row| {
        let value = row.get("value").map(plain).unwrap_or_default();
        json!([row.text("name"), if secret_id(&value).is_some() { "" } else { &value }])
    }).collect();
    let marker = new_id();
    let data = json!({
        "code": code, "phase": phase, "marker": marker, "variables": merged,
        "scopes": {"workspace": values(context, &context.workspace, code)?, "environment": values(context, &context.environment, code)?,
            "collection": values(context, context.chain.first().unwrap_or(&Value::Null), code)?},
        "request": {"name": request.text("name"), "method": request.get("method").map_or("GET".into(), plain), "url": request.text("url"),
            "body": request.pointer("/body/text").cloned().unwrap_or_default(), "headers": headers},
        "response": response,
    });
    let output = execute(&format!("const __in = {data};\n{}", include_str!("sandbox.js")))?;
    let Some(found) = output.rfind(&marker) else {
        return refuse("The script stopped without a result. It may have used too much memory.");
    };
    serde_json::from_str(output[found + marker.len()..].trim()).or_else(|_| refuse("The script output was too large."))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Even with QuickJS's own system modules, the jail holds: no files, no environment, no home folder, no network.
    #[test]
    fn jail_holds() {
        if !available() {
            return;
        }
        let source = format!("import * as std from 'qjs:std'; import * as os from 'qjs:os';
            print(JSON.stringify([std.open({:?}, 'r') === null, std.getenv('HOME') ?? 'none', os.readdir('/')[0], os.readdir('/sys')[1] !== 0]))", concat!(env!("CARGO_MANIFEST_DIR"), "/Cargo.toml"));
        let found: Value = serde_json::from_str(execute(&source).unwrap().trim()).unwrap();
        assert_eq!((&found[0], &found[1], &found[3]), (&true.into(), &"none".into(), &true.into()));
        assert!(!found[2].to_string().contains("home"));
    }

    #[test]
    fn names_match_whole_words() {
        assert!(mentions("pm.environment.get('token')", "token"));
        assert!(!mentions("accessToken; my-token; token2", "token"));
    }
}
