// Optional native equivalent of sampler.py. Only fixed labels and numbers enter JSON.
use std::{
    fs,
    io::{self, BufRead, Write},
    path::{Path, PathBuf},
    thread,
    time::{Duration, Instant},
};

fn read(path: impl AsRef<Path>) -> String {
    fs::read_to_string(path)
        .unwrap_or_default()
        .trim()
        .to_lowercase()
}

fn counters() -> Option<[u64; 8]> {
    let file = fs::File::open("/proc/stat").ok()?;
    let line = io::BufReader::new(file).lines().next()?.ok()?;
    let mut fields = line.split_whitespace();
    if fields.next()? != "cpu" {
        return None;
    }
    let mut values = [0; 8];
    for v in &mut values {
        *v = fields.next()?.parse().ok()?;
    }
    Some(values)
}

fn load(prev: [u64; 8], now: [u64; 8]) -> Option<f64> {
    // iowait can decrease. Guest time is already included in user/nice.
    let delta: [u64; 8] = std::array::from_fn(|i| now[i].saturating_sub(prev[i]));
    let total: u64 = delta.iter().sum();
    (total > 0).then(|| 100.0 * (total - delta[3] - delta[4]) as f64 / total as f64)
}

fn usage(info: &str, total: &str, available: &str) -> String {
    let field = |key: &str| -> Option<u64> {
        info.lines()
            .find_map(|line| line.strip_prefix(key))?
            .split_whitespace()
            .next()?
            .parse()
            .ok()
    };
    match (field(total), field(available)) {
        (Some(t), Some(a)) => format!(
            r#"{{"used":{},"total":{}}}"#,
            t.saturating_sub(a) * 1024,
            t * 1024
        ),
        _ => "null".into(),
    }
}

type Sensor = (PathBuf, &'static str);
type Sensors = [Vec<Sensor>; 5];
fn paths(dir: impl AsRef<Path>, prefix: &str) -> Vec<PathBuf> {
    fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| e.file_name().to_string_lossy().starts_with(prefix))
        .map(|e| e.path())
        .collect()
}
fn sensors() -> Sensors {
    let mut groups: Sensors = Default::default();
    for device in paths("/sys/class/hwmon", "hwmon") {
        if !matches!(
            read(device.join("name")).replace('-', "_").as_str(),
            "coretemp" | "k10temp" | "zenpower" | "cpu_thermal" | "x86_pkg_temp"
        ) {
            continue;
        }
        for path in paths(&device, "temp") {
            let name = path.file_name().unwrap().to_string_lossy();
            let Some(stem) = name.strip_suffix("_input") else {
                continue;
            };
            let label = read(device.join(format!("{stem}_label")));
            let (index, source) = match label.as_str() {
                s if s.starts_with("package") || s == "tdie" => (0, "CPU package"),
                s if s.starts_with("core") => (1, "Hottest CPU core"),
                "tctl" => (2, "CPU control sensor (Tctl)"),
                _ if name == "temp1_input" => (3, "CPU sensor"),
                _ => continue,
            };
            groups[index].push((path, source));
        }
    }
    for zone in paths("/sys/class/thermal", "thermal_zone") {
        let source = match read(zone.join("type")).replace('-', "_").as_str() {
            "cpu_thermal" | "cpu" | "x86_pkg_temp" => "CPU thermal zone",
            "soc_thermal" => "SoC sensor",
            _ => continue,
        };
        groups[4].push((zone.join("temp"), source));
    }
    groups
}
fn temperature(groups: &Sensors) -> String {
    for group in groups {
        let best = group
            .iter()
            .filter_map(|(path, name)| {
                let v = read(path).parse::<i32>().ok()?;
                (-20000..=150000).contains(&v).then_some((v, name))
            })
            .max();
        if let Some((v, name)) = best {
            return format!(r#"{{"celsius":{},"source":"{}"}}"#, v as f64 / 1000., name);
        }
    }
    "null".into()
}
fn main() -> io::Result<()> {
    let mut prev = None;
    let mut groups = sensors();
    let mut refreshed = Instant::now();
    let mut out = io::stdout().lock();
    loop {
        if refreshed.elapsed() >= Duration::from_secs(30) {
            groups = sensors();
            refreshed = Instant::now();
        }
        let now = counters();
        let cpu = now
            .and_then(|n| prev.and_then(|p| load(p, n)))
            .map_or("null".into(), |v| v.to_string());
        prev = now;
        let info = fs::read_to_string("/proc/meminfo").unwrap_or_default();
        let ram = usage(&info, "MemTotal:", "MemAvailable:");
        let swap = usage(&info, "SwapTotal:", "SwapFree:");
        let temp = temperature(&groups);
        writeln!(
            out,
            r#"{{"cpu":{cpu},"ram":{ram},"swap":{swap},"temperature":{temp}}}"#
        )?;
        thread::sleep(Duration::from_secs(2));
    }
}

#[test]
fn counters_and_missing_data() {
    assert_eq!(load([0; 8], [0; 8]), None);
    assert_eq!(
        load([0, 0, 0, 0, 4, 0, 0, 0], [1, 0, 0, 3, 1, 0, 0, 0]),
        Some(25.)
    );
    assert_eq!(usage("", "T:", "A:"), "null");
    assert_eq!(
        usage("T: 2 kB\nA: 3 kB", "T:", "A:"),
        r#"{"used":0,"total":2048}"#
    );
    assert_eq!(temperature(&Default::default()), "null");
}
