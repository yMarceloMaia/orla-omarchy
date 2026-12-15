#!/usr/bin/python3 -I
"""Docker CLI adapter. Only project the metadata used by the panel."""
import ipaddress
import json
import os
import re
import subprocess
import sys
from urllib.parse import urlsplit


def docker(*args, timeout=15):
    result = subprocess.run(["docker", *args], capture_output=True, text=True,
                            errors="replace", timeout=timeout)
    if result.returncode:
        raise ValueError(result.stderr.strip()[:600] or "Docker did not complete the operation.")
    return result.stdout.strip()


def memory_bytes(value):
    match = re.fullmatch(r"([\d.]+)\s*([KMGT]?i?B)", value)
    if not match:
        return 0
    unit = match[2]
    power = "BKMGT".index(unit[0])
    return float(match[1]) * (1024 if "i" in unit else 1000) ** power


def browser_host():
    endpoint = os.getenv("DOCKER_HOST", "")
    if not endpoint or os.getenv("DOCKER_CONTEXT"):
        endpoint = docker("context", "inspect", "--format", "{{.Endpoints.docker.Host}}")
    return "localhost" if endpoint.startswith("unix:") else urlsplit(endpoint).hostname


def ports(bindings, endpoint):
    result = set()
    for target, entries in (bindings or {}).items():
        if not target.endswith("/tcp"):
            continue
        for entry in entries or []:
            ip = ipaddress.ip_address(entry["HostIp"] or "0.0.0.0")
            host = endpoint if ip.is_unspecified else str(ip)
            if not host or (ip.is_loopback and endpoint != "localhost"):
                continue
            if ":" in host:
                host = "[" + host + "]"
            scheme = "https" if target == "443/tcp" else "http"
            result.add(f'{scheme}://{host}:{int(entry["HostPort"])}')
    return sorted(result)


def snapshot(detail):
    ids = docker("ps", "-aq", "--no-trunc").splitlines()
    rows = []
    if ids:
        fields = [".Id", ".Name", '.State.Status', '.Config.Labels', '.NetworkSettings.Ports']
        fmt = "\t".join("{{json " + field + "}}" for field in fields)
        endpoint = browser_host()
        fmt += "\t{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}"
        for line in docker("inspect", "--type", "container", "--format", fmt, *ids).splitlines():
            metadata, health = line.rsplit("\t", 1)
            cid, name, state, labels, bindings = map(json.loads, metadata.split("\t"))
            rows.append(dict(workingDir=(labels or {}).get("com.docker.compose.project.working_dir") if endpoint == "localhost" else None,
                             service=(labels or {}).get("com.docker.compose.service"), health=health, id=cid, name=name.lstrip("/"), state=state,
                             project=(labels or {}).get("com.docker.compose.project") or "No Compose project",
                             urls=ports(bindings, endpoint), cpu=None, ram=None))
    warnings = ""
    active = [row for row in rows if row["state"] == "running"]
    if detail and active:
        try:
            lines = docker("stats", "--no-stream", "--no-trunc", "--format",
                           "{{.ID}}\t{{.CPUPerc}}\t{{.MemUsage}}", *(r["id"] for r in active))
            by_id = {row["id"]: row for row in active}
            for line in lines.splitlines():
                cid, cpu, ram = line.split("\t")
                if cid in by_id:
                    by_id[cid].update(cpu=float(cpu.rstrip("%")), ram=memory_bytes(ram.split("/")[0].strip()))
        except (ValueError, subprocess.TimeoutExpired):
            warnings = "Resource metrics are unavailable."
    rows.sort(key=lambda r: (r["project"].casefold(), r["name"].casefold()))
    return dict(rows=rows, warning=warnings)


def main(args):
    if args in (["summary"], ["detail"]):
        return snapshot(args == ["detail"])
    op, cid = args
    if not re.fullmatch("[0-9a-f]{64}", cid):
        raise ValueError("Invalid container ID.")
    if op == "health":
        state = json.loads(docker("inspect", "--format", "{{json .State.Health}}", cid) or "null")
        if not state:
            return dict(message="No health check configured.")
        recent = [f'{log["End"]} · exit code {log["ExitCode"]}\n{log["Output"].strip()[:500]}'
                  for log in state.get("Log", [])[-3:]]
        return dict(message="\n".join([state["Status"], *recent]))
    if op in ("start", "stop", "restart"):
        docker(op, cid, timeout=90)
        return dict(message="Operation complete.")
    raise ValueError("Unknown operation.")


def reply(args):
    try:
        return main(args)
    except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
        error = str(exc)
        return dict(error=error, locked="permission denied" in error.lower())


if __name__ == "__main__":
    if os.geteuid() == 0:
        sys.exit("Run Docker Manager as your desktop user.")
    print(json.dumps(reply(sys.argv[1:])))
