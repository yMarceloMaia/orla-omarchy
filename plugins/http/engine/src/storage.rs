//! Files the client keeps: history, cookies, response bodies, and secrets in the system keyring.
use crate::util::*;
use serde_json::{Map, Value, json};
use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::time::Duration;

const KEEP_BODIES: usize = 40;
const KEEP_BYTES: u64 = 200 * 1024 * 1024;

pub fn home() -> PathBuf {
    PathBuf::from(std::env::var_os("HOME").unwrap_or_default())
}

fn base(variable: &str, fallback: &str) -> PathBuf {
    std::env::var_os(variable).filter(|value| !value.is_empty()).map_or_else(|| home().join(fallback), PathBuf::from).join("orla/http")
}

pub fn state() -> PathBuf {
    base("XDG_STATE_HOME", ".local/state")
}

fn cache() -> PathBuf {
    base("XDG_CACHE_HOME", ".cache")
}

/// Creates a folder inside our own, which nobody else may read.
pub fn folder(path: &Path) -> Result<()> {
    fs::create_dir_all(path)?;
    for root in [state(), cache()] {
        if path.starts_with(&root) && fs::metadata(&root)?.permissions().mode() & 0o077 != 0 {
            fs::set_permissions(&root, fs::Permissions::from_mode(0o700))?;
        }
    }
    Ok(())
}

pub fn safe(id: &str) -> Result<&str> {
    let fine = (1..=64).contains(&id.len()) && id.bytes().all(|byte| byte.is_ascii_alphanumeric() || b"_-".contains(&byte));
    if fine { Ok(id) } else { job("Invalid identifier") }
}

pub fn private() -> OpenOptions {
    let mut options = OpenOptions::new();
    options.write(true).create(true).mode(0o600);
    options
}

pub fn write(path: &Path, text: &str) -> Result<()> {
    let parent = path.parent().unwrap_or(Path::new("/"));
    folder(parent)?;
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    let temporary = parent.join(format!(".{name}.{}", new_id()));
    let done = private().create_new(true).open(&temporary).and_then(|mut file| file.write_all(text.as_bytes())).and_then(|()| fs::rename(&temporary, path));
    if done.is_err() {
        let _ = fs::remove_file(&temporary);
    }
    Ok(done?)
}

fn beside(path: &Path, suffix: &str) -> PathBuf {
    let mut name = path.as_os_str().to_owned();
    name.push(suffix);
    name.into()
}

/// Holds the lock beside a file until dropped.
fn lock(path: &Path) -> Result<File> {
    folder(path.parent().unwrap_or(Path::new("/")))?;
    let file = private().open(beside(path, ".lock"))?;
    file.lock()?;
    Ok(file)
}

// Secrets. Documents only hold "@secret:<id>"; the value lives in the keyring, or in a private file without one.

pub struct Vault {
    known: RefCell<HashMap<String, Option<String>>>,
    file: PathBuf,
}

impl Vault {
    /// `pending` holds values typed a moment ago, which may not have reached the keyring yet.
    pub fn new(pending: Option<Value>) -> Vault {
        let known = pending.as_ref().and_then(Value::as_object).into_iter().flatten()
            .map(|(id, value)| (id.clone(), value.as_str().map(str::to_string))).collect();
        Vault { known: RefCell::new(known), file: state().join("secrets.json") }
    }

    fn tool(action: &str, id: &str, value: Option<&str>) -> Option<String> {
        let mut arguments = vec![action];
        if action == "store" {
            arguments.push("--label=Orla HTTP Client");
        }
        arguments.extend(["application", "orla-http", "secret", id]);
        let output = run(&which("secret-tool")?, &arguments, value, Some(Duration::from_secs(60)))?;
        output.status.success().then(|| String::from_utf8_lossy(&output.stdout).into_owned())
    }

    fn fallback(&self) -> Map<String, Value> {
        fs::read_to_string(&self.file).ok().and_then(|text| serde_json::from_str(&text).ok()).unwrap_or_default()
    }

    pub fn get(&self, id: &str) -> Option<String> {
        if let Some(value) = self.known.borrow().get(id) {
            return value.clone();
        }
        let value = Self::tool("lookup", id, None).or_else(|| self.fallback().get(id)?.as_str().map(str::to_string));
        self.known.borrow_mut().insert(id.into(), value.clone());
        value
    }

    /// Stores a value under this identifier and tells whether the keyring holds it.
    pub fn put(&self, id: &str, value: &str) -> Result<bool> {
        self.known.borrow_mut().insert(id.into(), Some(value.into()));
        if Self::tool("store", id, Some(value)).is_some() {
            return Ok(true);
        }
        let _lock = lock(&self.file)?;
        let mut held = self.fallback();
        held.insert(id.into(), value.into());
        write(&self.file, &Value::Object(held).to_string())?;
        Ok(false)
    }

    /// Stores a value under a new identifier and returns its reference.
    pub fn keep(&self, value: &str) -> Result<String> {
        let id = new_id();
        self.put(&id, value)?;
        Ok(format!("@secret:{id}"))
    }

    /// Removes secrets that no saved document mentions any more.
    pub fn collect(&self, ids: &[String]) -> Result<usize> {
        let mut used = HashSet::new();
        for (place, ending) in [("workspaces", "json"), ("history", "jsonl")] {
            for path in files(&state().join(place), ending) {
                used.extend(secret_ids(&String::from_utf8_lossy(&fs::read(path)?)));
            }
        }
        let gone: HashSet<&String> = ids.iter().filter(|id| is_secret_id(id) && !used.contains(*id)).collect();
        for id in &gone {
            Self::tool("clear", id, None);
        }
        let _lock = lock(&self.file)?;
        let mut held = self.fallback();
        let before = held.len();
        held.retain(|id, _| !gone.contains(id));
        if held.len() != before {
            write(&self.file, &Value::Object(held).to_string())?;
        }
        Ok(gone.len())
    }
}

fn files(folder: &Path, ending: &str) -> Vec<PathBuf> {
    fs::read_dir(folder).into_iter().flatten().flatten().map(|entry| entry.path()).filter(|path| path.extension().is_some_and(|found| found == ending)).collect()
}

// History: one JSON line per request, oldest first.

fn history_path(workspace: &str) -> Result<PathBuf> {
    Ok(state().join("history").join(format!("{}.jsonl", safe(workspace)?)))
}

pub fn history_rows(workspace: &str) -> Result<Vec<Value>> {
    let text = fs::read(history_path(workspace)?).unwrap_or_default();
    Ok(String::from_utf8_lossy(&text).lines().filter_map(|line| serde_json::from_str(line).ok()).filter(|row: &Value| safe(row.str("id")).is_ok()).collect())
}

fn history_save(workspace: &str, rows: &[Value]) -> Result<()> {
    write(&history_path(workspace)?, &rows.iter().map(|row| row.to_string() + "\n").collect::<String>())
}

pub fn history_add(workspace: &str, entry: &Value, limit: i64, max_bytes: u64) -> Result<()> {
    let Some(limit) = usize::try_from(limit).ok().filter(|limit| *limit > 0) else { return Ok(()) };
    let path = history_path(workspace)?;
    let _lock = lock(&path)?;
    private().append(true).open(&path)?.write_all((entry.to_string() + "\n").as_bytes())?;
    let text = fs::read(&path)?;
    let count = text.iter().filter(|byte| **byte == b'\n').count();
    // Trim with some slack, so a full history is not rewritten on every request.
    if count > limit + 5.max(limit / 10) || text.len() as u64 > max_bytes {
        let rows = history_rows(workspace)?;
        let (mut from, mut total) = (rows.len(), 0);
        for row in rows.iter().rev().take(limit) {
            total += row.to_string().len() as u64 + 1;
            if total * 5 > max_bytes * 4 && from < rows.len() {
                break;
            }
            from -= 1;
        }
        history_save(workspace, &rows[from..])?;
    }
    Ok(())
}

pub fn history_list(workspace: &str, limit: i64) -> Result<Vec<Value>> {
    let rows = history_rows(workspace)?;
    rows.into_iter().rev().take(usize::try_from(limit).unwrap_or(0)).map(|mut row| {
        let stored = body_path(row.str("id"))?.exists();
        object(&mut row).shift_remove("request");
        row["body"] = stored.into();
        Ok(row)
    }).collect()
}

/// Deletes entries, or all of them, and returns the secrets they mentioned.
pub fn history_delete(workspace: &str, ids: Option<&[String]>) -> Result<Vec<String>> {
    let gone = {
        let _lock = lock(&history_path(workspace)?)?;
        let (gone, kept): (Vec<_>, Vec<_>) = history_rows(workspace)?.into_iter().partition(|row| ids.is_none_or(|ids| ids.iter().any(|id| id == row.str("id"))));
        history_save(workspace, &kept)?;
        gone
    };
    let mut secrets = vec![];
    for row in &gone {
        let _ = fs::remove_file(body_path(row.str("id"))?);
        secrets.extend(secret_ids(&row.to_string()));
    }
    Ok(secrets)
}

// Response bodies: a bounded cache that backs saving, previews and comparisons.

pub fn body_path(run: &str) -> Result<PathBuf> {
    Ok(cache().join(format!("{}.body", safe(run)?)))
}

pub fn prune_bodies() {
    let mut found: Vec<_> = files(&cache(), "body").into_iter().filter_map(|path| {
        let data = path.metadata().ok()?;
        Some((data.modified().ok()?, data.len(), path))
    }).collect();
    found.sort_by(|left, right| right.cmp(left));
    let mut total = 0;
    for (index, (_, size, path)) in found.iter().enumerate() {
        total += size;
        if index >= KEEP_BODIES || (index > 0 && total > KEEP_BYTES) {
            let _ = fs::remove_file(path);
        }
    }
}

// Cookies: libcurl's own tab-separated format, one jar per workspace.

fn cookie_path(workspace: &str) -> Result<PathBuf> {
    Ok(state().join("cookies").join(format!("{}.txt", safe(workspace)?)))
}

pub fn cookie_lines(workspace: &str) -> Result<Vec<String>> {
    let text = fs::read(cookie_path(workspace)?).unwrap_or_default();
    Ok(String::from_utf8_lossy(&text).lines().filter(|line| line.split('\t').count() == 7).map(str::to_string).collect())
}

type CookieKey = (String, String, String);

fn cookie_key(line: &str) -> CookieKey {
    let fields: Vec<&str> = line.split('\t').collect();
    let field = |at: usize| fields.get(at).copied().unwrap_or("").to_string();
    (field(0).trim_start_matches("#HttpOnly_").to_string(), field(2), field(5))
}

/// Lines by key, in order; a later line replaces an earlier one in place.
struct Jar(Vec<(CookieKey, String)>);

impl Jar {
    fn new(lines: &[String]) -> Jar {
        let mut jar = Jar(vec![]);
        for line in lines {
            jar.set(cookie_key(line), line.clone());
        }
        jar
    }
    fn get(&self, key: &CookieKey) -> Option<&String> {
        self.0.iter().find(|(found, _)| found == key).map(|(_, line)| line)
    }
    fn set(&mut self, key: CookieKey, line: String) {
        match self.0.iter_mut().find(|(found, _)| *found == key) {
            Some(slot) => slot.1 = line,
            None => self.0.push((key, line)),
        }
    }
    fn text(&self) -> String {
        self.0.iter().map(|(_, line)| line.clone() + "\n").collect()
    }
}

/// Applies what one transfer changed, keeping what others wrote meanwhile.
pub fn cookies_merge(workspace: &str, before: &[String], after: &[String]) -> Result<()> {
    let (old, new) = (Jar::new(before), Jar::new(after));
    let changed: Vec<_> = new.0.iter().filter(|(key, line)| old.get(key) != Some(line)).cloned().collect();
    let removed: Vec<_> = old.0.iter().filter(|(key, _)| new.get(key).is_none()).map(|(key, _)| key.clone()).collect();
    if changed.is_empty() && removed.is_empty() {
        return Ok(());
    }
    let path = cookie_path(workspace)?;
    let _lock = lock(&path)?;
    let mut current = Jar::new(&cookie_lines(workspace)?);
    current.0.retain(|(key, _)| !removed.contains(key));
    for (key, line) in changed {
        current.set(key, line);
    }
    write(&path, &current.text())
}

pub fn cookies_list(workspace: &str) -> Result<Vec<Value>> {
    let mut rows = vec![];
    for line in cookie_lines(workspace)? {
        let fields: Vec<&str> = line.split('\t').collect();
        let expires: i64 = fields[4].parse().unwrap_or(0);
        if expires != 0 && (expires as f64) < now() {
            continue;
        }
        rows.push(json!({"domain": fields[0].trim_start_matches("#HttpOnly_"), "path": fields[2], "name": fields[5], "value": fields[6],
            "secure": fields[3] == "TRUE", "httpOnly": fields[0].starts_with("#HttpOnly_"), "expires": expires}));
    }
    rows.sort_by_key(|row| (row.str("domain").to_string(), row.str("name").to_string()));
    Ok(rows)
}

pub fn cookie_change(workspace: &str, row: &Value, remove: bool) -> Result<()> {
    let [domain, path, name, value] = ["domain", "path", "name", "value"].map(|key| row.text(key));
    if [&domain, &path, &name, &value].iter().any(|field| field.contains(['\t', '\r', '\n'])) || domain.is_empty() || name.is_empty() {
        return job("A cookie needs a domain and a name, without tabs or line breaks.");
    }
    let path = if path.is_empty() { "/".to_string() } else { path };
    let file = cookie_path(workspace)?;
    let _lock = lock(&file)?;
    let mut jar = Jar::new(&cookie_lines(workspace)?);
    let key = (domain.clone(), path.clone(), name.clone());
    jar.0.retain(|(found, _)| *found != key);
    if !remove {
        let flag = |on: bool| if on { "TRUE" } else { "FALSE" };
        let line = [if row.on("httpOnly") { format!("#HttpOnly_{domain}") } else { domain.clone() }, flag(domain.starts_with('.')).into(), path,
            flag(row.on("secure")).into(), row.number("expires", 0).to_string(), name, value].join("\t");
        jar.set(key, line);
    }
    write(&file, &jar.text())
}

pub fn cookies_clear(workspace: &str) -> Result<()> {
    write(&cookie_path(workspace)?, "")
}

pub fn forget_workspace(workspace: &str) -> Result<Vec<String>> {
    let mut secrets = history_delete(workspace, None)?;
    let path = state().join("workspaces").join(format!("{}.json", safe(workspace)?));
    secrets.extend(secret_ids(&String::from_utf8_lossy(&fs::read(&path).unwrap_or_default())));
    for each in [path, history_path(workspace)?, cookie_path(workspace)?] {
        let _ = fs::remove_file(&each);
        let _ = fs::remove_file(beside(&each, ".lock"));
    }
    Ok(secrets)
}
