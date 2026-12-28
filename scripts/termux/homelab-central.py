#!/usr/bin/env python3
"""
Android Homelab Central — Lightweight Web Dashboard & Telemetry API.

Zero external dependencies (Python 3 stdlib only). Automatically detects the
host Android device model, memory, storage, battery/thermal telemetry, active
services, tmux sessions, and PM2 processes.

Endpoints:
  GET  /             Responsive dark dashboard UI
  GET  /api/status   Live device, thermal, service, tmux, and PM2 JSON
  GET  /api/logs     Recent lines from battery.csv and boot.log
  GET  /healthz      Lightweight health probe
  POST /api/action   Strict allowlist of safe actions (watchdog, restart_services)
"""

from __future__ import annotations

import csv
import html
import json
import os
import shutil
import socket
import subprocess
import time
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

HOME = Path.home()
LOG_DIR = HOME / "logs"
BOOT_SCRIPT = HOME / ".termux" / "boot" / "00-start-homelab.sh"
WATCHDOG_SCRIPT = HOME / "android-homelab" / "battery-watchdog.sh"

BIND_HOST = os.environ.get("CENTRAL_BIND", "0.0.0.0")
BIND_PORT = int(os.environ.get("CENTRAL_PORT", "8000"))
FILEBROWSER_PORT = int(os.environ.get("FILEBROWSER_PORT", "8080"))
SYNCTHING_PORT = int(os.environ.get("SYNCTHING_PORT", "8384"))
SYNCTHING_BIND = os.environ.get("SYNCTHING_BIND", "127.0.0.1")
SSH_PORT = int(os.environ.get("NODE_SSH_PORT", "8022"))
SSH_ALIAS = os.environ.get("NODE_SSH_HOST", "android-node")
TEMP_WARN_C = float(os.environ.get("BATTERY_TEMP_WARN_C", "38"))
TEMP_CRIT_C = float(os.environ.get("BATTERY_TEMP_CRIT_C", "40"))


def run_cmd(args: list[str], timeout: float = 5.0) -> tuple[int, str]:
    """Run a subprocess safely without shell interpolation."""
    try:
        proc = subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return proc.returncode, (proc.stdout or proc.stderr).strip()
    except Exception as exc:
        return 1, str(exc)


def getprop(name: str, default: str = "") -> str:
    if not shutil.which("getprop"):
        return default
    code, out = run_cmd(["getprop", name], timeout=2.0)
    return out if code == 0 and out else default


def get_device_info() -> dict[str, str]:
    manufacturer = getprop("ro.product.manufacturer", "Android").strip().title()
    model = getprop("ro.product.model", "Homelab Node").strip()
    android_ver = getprop("ro.build.version.release", "").strip()
    label = f"{manufacturer} {model}".strip()
    if android_ver:
        label = f"{label} (Android {android_ver})"
    return {
        "manufacturer": manufacturer,
        "model": model,
        "android_version": android_ver,
        "label": label,
    }


def process_is_up(name: str) -> bool:
    code, _ = run_cmd(["pgrep", "-x", name], timeout=2.0)
    return code == 0


def get_battery_status() -> dict[str, Any]:
    if not shutil.which("termux-battery-status"):
        return {"available": False}
    code, out = run_cmd(["termux-battery-status"], timeout=4.0)
    if code != 0 or not out:
        return {"available": False, "error": out}
    try:
        data = json.loads(out)
        data["available"] = True
        return data
    except json.JSONDecodeError:
        return {"available": False, "error": "invalid JSON"}


def get_battery_history(limit: int = 36) -> list[dict[str, Any]]:
    csv_path = LOG_DIR / "battery.csv"
    if not csv_path.exists():
        return []
    rows: list[dict[str, Any]] = []
    try:
        with csv_path.open("r", encoding="utf-8", errors="replace") as fh:
            reader = csv.DictReader(fh)
            for row in reader:
                try:
                    rows.append(
                        {
                            "timestamp": row.get("timestamp", ""),
                            "percentage": int(float(row.get("percentage", 0))),
                            "status": row.get("status", "UNKNOWN"),
                            "temperature_c": float(row.get("temperature_c", 0.0)),
                            "health": row.get("health", "UNKNOWN"),
                        }
                    )
                except ValueError:
                    continue
    except OSError:
        return []
    return rows[-limit:]


def get_memory_info() -> dict[str, Any]:
    mem: dict[str, int] = {}
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as fh:
            for line in fh:
                parts = line.split()
                if len(parts) >= 2 and parts[0].endswith(":"):
                    mem[parts[0][:-1]] = int(parts[1])
    except OSError:
        return {}
    total_kb = mem.get("MemTotal", 0)
    avail_kb = mem.get("MemAvailable", mem.get("MemFree", 0))
    used_kb = max(total_kb - avail_kb, 0)
    return {
        "total_gb": round(total_kb / 1048576, 2),
        "used_gb": round(used_kb / 1048576, 2),
        "available_gb": round(avail_kb / 1048576, 2),
        "used_pct": round((used_kb / total_kb) * 100, 1) if total_kb else 0.0,
    }


def get_disk_info() -> dict[str, Any]:
    try:
        usage = shutil.disk_usage(str(HOME))
        total_gb = usage.total / (1024**3)
        used_gb = usage.used / (1024**3)
        free_gb = usage.free / (1024**3)
        return {
            "total_gb": round(total_gb, 1),
            "used_gb": round(used_gb, 1),
            "free_gb": round(free_gb, 1),
            "used_pct": round((usage.used / usage.total) * 100, 1) if usage.total else 0.0,
        }
    except OSError:
        return {}


def get_uptime_info() -> dict[str, Any]:
    uptime_s = 0.0
    load_avg = [0.0, 0.0, 0.0]
    human = ""
    try:
        with open("/proc/uptime", "r", encoding="utf-8") as fh:
            uptime_s = float(fh.read().split()[0])
    except OSError:
        pass
    try:
        with open("/proc/loadavg", "r", encoding="utf-8") as fh:
            parts = fh.read().split()
            if len(parts) >= 3:
                load_avg = [round(float(parts[0]), 2), round(float(parts[1]), 2), round(float(parts[2]), 2)]
    except (OSError, ValueError):
        pass

    if uptime_s > 0:
        hours, rem = divmod(int(uptime_s), 3600)
        mins, _ = divmod(rem, 60)
        days, hours = divmod(hours, 24)
        human = f"{days}d {hours}h {mins}m" if days else f"{hours}h {mins}m"
    else:
        # Android 12+ SELinux restricts /proc/uptime; fall back to `uptime` CLI
        code, out = run_cmd(["uptime"], timeout=2.0)
        if code == 0 and out:
            if " up " in out:
                human = out.split(" up ", 1)[1].split(",", 1)[0].strip()
            if "load average:" in out:
                loads = out.split("load average:", 1)[1].split(",")
                try:
                    load_avg = [round(float(x.strip()), 2) for x in loads[:3]]
                except ValueError:
                    pass
    return {"seconds": int(uptime_s), "human": human or "n/a", "load_avg": load_avg}


def get_pm2_processes() -> list[dict[str, Any]]:
    if not shutil.which("pm2"):
        return []
    code, out = run_cmd(["pm2", "jlist"], timeout=5.0)
    if code != 0 or not out:
        return []
    try:
        start = out.find("[")
        if start == -1:
            return []
        raw = json.loads(out[start:])
        items = []
        for p in raw:
            env = p.get("pm2_env", {}) or {}
            monit = p.get("monit", {}) or {}
            items.append(
                {
                    "id": p.get("pm_id"),
                    "name": p.get("name"),
                    "status": env.get("status", "unknown"),
                    "cpu_pct": monit.get("cpu", 0),
                    "mem_mb": round((monit.get("memory", 0) or 0) / 1048576, 1),
                    "restarts": env.get("restart_time", 0),
                }
            )
        return items
    except (json.JSONDecodeError, TypeError):
        return []


def get_tmux_sessions() -> list[str]:
    if not shutil.which("tmux"):
        return []
    code, out = run_cmd(["tmux", "list-sessions", "-F", "#{session_name}"], timeout=3.0)
    if code != 0 or not out:
        return []
    return [line.strip() for line in out.splitlines() if line.strip()]


def get_proot_installed() -> bool:
    if not shutil.which("proot-distro"):
        return False
    prefix = os.environ.get("PREFIX", "/data/data/com.termux/files/usr")
    rootfs = Path(prefix) / "var" / "lib" / "proot-distro" / "installed-rootfs"
    if rootfs.exists() and any(rootfs.iterdir()):
        return True
    code, out = run_cmd(["proot-distro", "list"], timeout=3.0)
    return code == 0 and "installed" in out.lower()


def get_ips() -> dict[str, str]:
    ips = {"lan": "", "tailscale": ""}
    if not shutil.which("ip"):
        return ips
    code, out = run_cmd(["ip", "-4", "-o", "addr", "show"], timeout=3.0)
    if code != 0:
        return ips
    for line in out.splitlines():
        parts = line.split()
        if len(parts) < 4:
            continue
        iface = parts[1]
        addr = parts[3].split("/")[0]
        if iface.startswith(("wlan", "eth")) and not ips["lan"]:
            ips["lan"] = addr
        elif iface.startswith("tun") and addr.startswith("100."):
            ips["tailscale"] = addr
    return ips


DEVICE_INFO = get_device_info()


def build_status_payload() -> dict[str, Any]:
    motd_path = HOME / ".homelab-motd"
    motd = motd_path.read_text(encoding="utf-8", errors="replace").strip() if motd_path.exists() else ""
    services = {
        "central": True,
        "sshd": process_is_up("sshd"),
        "crond": process_is_up("crond"),
        "syncthing": process_is_up("syncthing"),
        "filebrowser": process_is_up("filebrowser"),
        "cloudflared": process_is_up("cloudflared"),
    }
    return {
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "device": DEVICE_INFO,
        "hostname": socket.gethostname(),
        "ssh_alias": SSH_ALIAS,
        "user": os.environ.get("USER", "termux"),
        "ips": get_ips(),
        "uptime": get_uptime_info(),
        "memory": get_memory_info(),
        "disk": get_disk_info(),
        "battery": get_battery_status(),
        "battery_history": get_battery_history(),
        "thresholds": {"warn_c": TEMP_WARN_C, "crit_c": TEMP_CRIT_C},
        "services": services,
        "ports": {
            "central": BIND_PORT,
            "filebrowser": FILEBROWSER_PORT,
            "syncthing": SYNCTHING_PORT,
            "syncthing_bind": SYNCTHING_BIND,
            "ssh": SSH_PORT,
        },
        "tmux_sessions": get_tmux_sessions(),
        "pm2": get_pm2_processes(),
        "proot_installed": get_proot_installed(),
        "motd": motd,
    }


def read_tail(path: Path, lines: int = 25) -> str:
    if not path.exists():
        return "(file not created yet)"
    try:
        content = path.read_text(encoding="utf-8", errors="replace").splitlines()
        return "\n".join(content[-lines:])
    except OSError as exc:
        return f"(unable to read: {exc})"


DASHBOARD_HTML = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>Android Homelab Central</title>
<style>
  :root {
    --bg: #0b0f17;
    --card: #131a26;
    --border: #233047;
    --text: #e6edf7;
    --muted: #8ea0ba;
    --ok: #22c55e;
    --warn: #f59e0b;
    --crit: #ef4444;
    --accent: #38bdf8;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    background: var(--bg);
    color: var(--text);
    line-height: 1.45;
  }
  .wrap { max-width: 1080px; margin: 0 auto; padding: 20px 16px 48px; }
  header {
    display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center;
    gap: 12px; margin-bottom: 18px; border-bottom: 1px solid var(--border); padding-bottom: 14px;
  }
  h1 { margin: 0; font-size: 1.35rem; letter-spacing: -0.01em; }
  .sub { color: var(--muted); font-size: 0.85rem; margin-top: 2px; }
  .actions { display: flex; flex-wrap: wrap; gap: 8px; }
  button, .btn {
    background: #1b2638; color: var(--text); border: 1px solid var(--border);
    padding: 8px 12px; border-radius: 8px; cursor: pointer; font-size: 0.84rem;
    text-decoration: none; display: inline-flex; align-items: center; gap: 6px;
  }
  button:hover, .btn:hover { border-color: var(--accent); color: #fff; }
  .btn-primary { background: #0e4a6e; border-color: #1c77ad; }
  .alert {
    padding: 10px 14px; border-radius: 10px; margin-bottom: 16px; font-size: 0.88rem;
    background: rgba(239, 68, 68, 0.14); border: 1px solid rgba(239, 68, 68, 0.45); color: #fecaca;
    display: none;
  }
  .grid { display: grid; gap: 14px; grid-template-columns: repeat(auto-fit, minmax(230px, 1fr)); }
  .grid-2 { display: grid; gap: 14px; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); margin-top: 14px; }
  .card {
    background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 14px 16px;
  }
  .card h2 {
    margin: 0 0 10px; font-size: 0.82rem; text-transform: uppercase; letter-spacing: 0.06em; color: var(--muted);
  }
  .metric { font-size: 1.65rem; font-weight: 700; }
  .meta { color: var(--muted); font-size: 0.82rem; margin-top: 4px; }
  .bar { height: 7px; background: #1e293b; border-radius: 99px; overflow: hidden; margin-top: 8px; }
  .bar > span { display: block; height: 100%; background: var(--accent); }
  .svc-list { display: flex; flex-direction: column; gap: 10px; }
  .svc {
    display: flex; justify-content: space-between; align-items: center; gap: 10px;
    padding: 10px 12px; background: #0f1520; border: 1px solid var(--border); border-radius: 10px;
  }
  .svc-name { font-weight: 600; font-size: 0.94rem; }
  .svc-desc { color: var(--muted); font-size: 0.78rem; }
  .pill {
    font-size: 0.72rem; font-weight: 700; padding: 3px 8px; border-radius: 99px;
    text-transform: uppercase; letter-spacing: 0.04em;
  }
  .up { background: rgba(34, 197, 94, 0.16); color: #86efac; border: 1px solid rgba(34, 197, 94, 0.4); }
  .down { background: rgba(148, 163, 184, 0.14); color: #cbd5e1; border: 1px solid rgba(148, 163, 184, 0.35); }
  .ok { color: var(--ok); }
  .warn { color: var(--warn); }
  .crit { color: var(--crit); }
  code {
    background: #0a0e16; border: 1px solid var(--border); border-radius: 6px;
    padding: 3px 6px; font-size: 0.78rem; color: #bae6fd; word-break: break-all;
  }
  pre {
    background: #090d14; border: 1px solid var(--border); border-radius: 8px;
    padding: 10px; font-size: 0.76rem; color: #cbd5e1; overflow-x: auto; max-height: 210px; margin: 0;
  }
  .cmd-row { display: flex; justify-content: space-between; align-items: center; gap: 8px; margin-bottom: 8px; }
  .toast {
    position: fixed; bottom: 18px; right: 18px; background: #1e293b; border: 1px solid var(--accent);
    padding: 10px 14px; border-radius: 10px; font-size: 0.84rem; display: none; z-index: 99;
  }
  svg.spark { width: 100%; height: 68px; display: block; margin-top: 8px; }
</style>
</head>
<body>
<div class="wrap">
  <header>
    <div>
      <h1 id="pageTitle">Android Homelab Central</h1>
      <div class="sub" id="subtitle">Loading live node telemetry...</div>
    </div>
    <div class="actions">
      <button onclick="refreshAll()">Refresh</button>
      <button onclick="triggerAction('watchdog')">Run Thermal Check</button>
      <button class="btn-primary" onclick="triggerAction('restart_services')">Ensure Services Up</button>
    </div>
  </header>

  <div class="alert" id="motdBanner"></div>

  <section class="grid">
    <div class="card">
      <h2>Battery & Thermal</h2>
      <div class="metric" id="battTemp">-- °C</div>
      <div class="meta" id="battMeta">--</div>
      <svg class="spark" id="tempSpark" viewBox="0 0 240 60" preserveAspectRatio="none"></svg>
    </div>
    <div class="card">
      <h2>Memory (RAM)</h2>
      <div class="metric" id="memMetric">--</div>
      <div class="meta" id="memMeta">--</div>
      <div class="bar"><span id="memBar" style="width:0%"></span></div>
    </div>
    <div class="card">
      <h2>Storage</h2>
      <div class="metric" id="diskMetric">--</div>
      <div class="meta" id="diskMeta">--</div>
      <div class="bar"><span id="diskBar" style="width:0%"></span></div>
    </div>
    <div class="card">
      <h2>Node & Network</h2>
      <div class="metric" id="uptimeMetric">--</div>
      <div class="meta" id="netMeta">--</div>
    </div>
  </section>

  <section class="grid-2">
    <div class="card">
      <h2>Apps & Services</h2>
      <div class="svc-list" id="servicesList"></div>
    </div>

    <div class="card">
      <h2>Quick Commands (Copy & Run on Workstation)</h2>
      <div id="commandsList"></div>
      <h2 style="margin-top:16px">PM2 Background Apps</h2>
      <div id="pm2List" class="meta">None running yet.</div>
    </div>
  </section>

  <section class="grid-2">
    <div class="card">
      <h2>Recent Thermal Telemetry (battery.csv)</h2>
      <pre id="batteryLog">Loading...</pre>
    </div>
    <div class="card">
      <h2>Boot & Service Log (boot.log)</h2>
      <pre id="bootLog">Loading...</pre>
    </div>
  </section>
</div>
<div class="toast" id="toast"></div>

<script>
function showToast(msg) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.style.display = 'block';
  clearTimeout(window._toastTimer);
  window._toastTimer = setTimeout(() => { el.style.display = 'none'; }, 2800);
}

function copyText(text, label) {
  if (navigator.clipboard && navigator.clipboard.writeText) {
    navigator.clipboard.writeText(text).then(() => showToast('Copied: ' + label));
  } else {
    const ta = document.createElement('textarea');
    ta.value = text; document.body.appendChild(ta); ta.select();
    document.execCommand('copy'); document.body.removeChild(ta);
    showToast('Copied: ' + label);
  }
}

function renderSparkline(history, warnC, critC) {
  const svg = document.getElementById('tempSpark');
  if (!history || history.length < 2) {
    svg.innerHTML = '<text x="4" y="34" fill="#8ea0ba" font-size="11">Collecting thermal history...</text>';
    return;
  }
  const temps = history.map(h => h.temperature_c);
  const minT = Math.min(...temps, 25);
  const maxT = Math.max(...temps, critC + 2);
  const span = Math.max(maxT - minT, 1);
  const pts = temps.map((t, i) => {
    const x = (i / (temps.length - 1)) * 236 + 2;
    const y = 56 - ((t - minT) / span) * 50;
    return `${x.toFixed(1)},${y.toFixed(1)}`;
  }).join(' ');
  const latest = temps[temps.length - 1];
  const color = latest >= critC ? '#ef4444' : (latest >= warnC ? '#f59e0b' : '#22c55e');
  svg.innerHTML = `<polyline fill="none" stroke="${color}" stroke-width="2.2" points="${pts}" />`;
}

function renderServices(data) {
  const host = window.location.hostname || data.ips.tailscale || data.ips.lan || '127.0.0.1';
  const alias = data.ssh_alias || 'android-node';
  const s = data.services;
  const p = data.ports;
  const fbUrl = `http://${host}:${p.filebrowser}`;
  const syncDirect = p.syncthing_bind !== '127.0.0.1';
  const syncUrl = `http://${host}:${p.syncthing}`;

  const items = [
    {
      name: 'FileBrowser',
      desc: `Web file manager on :${p.filebrowser} (LAN/Tailscale only)`,
      up: s.filebrowser,
      actionHtml: `<a class="btn btn-primary" href="${fbUrl}" target="_blank" rel="noopener">Open</a>`
    },
    {
      name: 'Syncthing',
      desc: syncDirect ? `P2P sync UI on :${p.syncthing}` : `P2P sync on 127.0.0.1:${p.syncthing} (SSH tunnel)`,
      up: s.syncthing,
      actionHtml: syncDirect
        ? `<a class="btn btn-primary" href="${syncUrl}" target="_blank" rel="noopener">Open</a>`
        : `<button onclick="copyText('ssh -N -L ${p.syncthing}:127.0.0.1:${p.syncthing} ${alias}', 'Syncthing tunnel')">Copy Tunnel</button>`
    },
    {
      name: 'OpenSSH Server',
      desc: `Key-only remote terminal on :${p.ssh}`,
      up: s.sshd,
      actionHtml: `<button onclick="copyText('ssh ${alias}', 'SSH command')">Copy ssh</button>`
    },
    {
      name: 'Cron & Thermal Watchdog',
      desc: 'Runs battery-watchdog.sh every 10 minutes',
      up: s.crond,
      actionHtml: `<span class="pill ${s.crond ? 'up' : 'down'}">${s.crond ? 'UP' : 'DOWN'}</span>`
    },
    {
      name: 'Cloudflare Tunnel (cloudflared)',
      desc: 'Optional HTTPS public tunnel (Module D)',
      up: s.cloudflared,
      actionHtml: `<span class="pill ${s.cloudflared ? 'up' : 'down'}">${s.cloudflared ? 'UP' : 'IDLE'}</span>`
    },
    {
      name: 'Debian Linux (proot-distro)',
      desc: data.proot_installed ? 'Installed • 0% idle CPU/RAM (on-demand)' : 'Not installed',
      up: data.proot_installed,
      actionHtml: `<button onclick="copyText('ssh -t ${alias} \\'proot-distro login debian\\'', 'Debian shell')">Copy Shell</button>`
    }
  ];

  document.getElementById('servicesList').innerHTML = items.map(it => `
    <div class="svc">
      <div>
        <div class="svc-name">${it.name} <span class="pill ${it.up ? 'up' : 'down'}" style="margin-left:6px">${it.up ? 'ACTIVE' : 'OFF'}</span></div>
        <div class="svc-desc">${it.desc}</div>
      </div>
      <div>${it.actionHtml}</div>
    </div>
  `).join('');

  const cmds = [
    ['Interactive SSH', `ssh ${alias}`],
    ['Syncthing UI Tunnel', `ssh -N -L ${p.syncthing}:127.0.0.1:${p.syncthing} ${alias}`],
    ['On-Demand Debian Shell', `ssh -t ${alias} 'proot-distro login debian'`],
    ['CLI Health Audit', './scripts/cli/homelab.sh status'],
    ['CLI Config Backup', './scripts/cli/homelab.sh backup']
  ];
  document.getElementById('commandsList').innerHTML = cmds.map(([label, cmd]) => `
    <div class="cmd-row">
      <div><div class="svc-desc">${label}</div><code>${cmd}</code></div>
      <button onclick='copyText(${JSON.stringify(cmd)}, ${JSON.stringify(label)})'>Copy</button>
    </div>
  `).join('');
}

async function refreshAll() {
  try {
    const [statusRes, logsRes] = await Promise.all([
      fetch('/api/status', { cache: 'no-store' }),
      fetch('/api/logs', { cache: 'no-store' })
    ]);
    const data = await statusRes.json();
    const logs = await logsRes.json();

    if (data.device && data.device.label) {
      document.getElementById('pageTitle').textContent = `${data.device.label} — Homelab Central`;
      document.title = `${data.device.model || 'Android'} Homelab Central`;
    }

    document.getElementById('subtitle').textContent =
      `Tailscale: ${data.ips.tailscale || 'offline'} • LAN: ${data.ips.lan || 'offline'} • Updated ${data.timestamp}`;

    const banner = document.getElementById('motdBanner');
    if (data.motd) {
      banner.textContent = data.motd;
      banner.style.display = 'block';
    } else {
      banner.style.display = 'none';
    }

    const b = data.battery;
    const tempEl = document.getElementById('battTemp');
    if (b.available) {
      const t = Number(b.temperature);
      tempEl.textContent = `${t.toFixed(1)} °C`;
      tempEl.className = 'metric ' + (t >= data.thresholds.crit_c ? 'crit' : (t >= data.thresholds.warn_c ? 'warn' : 'ok'));
      document.getElementById('battMeta').textContent =
        `${b.percentage}% • ${b.status} • ${b.plugged} • Health: ${b.health}`;
    } else {
      tempEl.textContent = 'N/A';
      document.getElementById('battMeta').textContent = 'Termux:API battery sensor unavailable';
    }
    renderSparkline(data.battery_history, data.thresholds.warn_c, data.thresholds.crit_c);

    if (data.memory.total_gb) {
      document.getElementById('memMetric').textContent = `${data.memory.used_gb} / ${data.memory.total_gb} GB`;
      document.getElementById('memMeta').textContent = `${data.memory.available_gb} GB available (${data.memory.used_pct}% used)`;
      document.getElementById('memBar').style.width = `${data.memory.used_pct}%`;
    }
    if (data.disk.total_gb) {
      document.getElementById('diskMetric').textContent = `${data.disk.free_gb} GB free`;
      document.getElementById('diskMeta').textContent = `${data.disk.used_gb} / ${data.disk.total_gb} GB used (${data.disk.used_pct}%)`;
      document.getElementById('diskBar').style.width = `${data.disk.used_pct}%`;
    }

    document.getElementById('uptimeMetric').textContent = data.uptime.human;
    document.getElementById('netMeta').textContent =
      `tmux: ${(data.tmux_sessions || []).join(', ') || 'none'} • load: ${(data.uptime.load_avg || []).join(', ')}`;

    renderServices(data);

    const pm2El = document.getElementById('pm2List');
    if (data.pm2 && data.pm2.length) {
      pm2El.innerHTML = data.pm2.map(app =>
        `<div class="svc"><div><div class="svc-name">${app.name}</div><div class="svc-desc">CPU ${app.cpu_pct}% • RAM ${app.mem_mb} MB • restarts ${app.restarts}</div></div><span class="pill ${app.status === 'online' ? 'up' : 'down'}">${app.status}</span></div>`
      ).join('');
    } else {
      pm2El.textContent = 'No PM2 apps deployed yet. Start one via SSH with: pm2 start app.js && pm2 save';
    }

    document.getElementById('batteryLog').textContent = logs.battery_csv || '';
    document.getElementById('bootLog').textContent = logs.boot_log || '';
  } catch (err) {
    showToast('Refresh error: ' + err.message);
  }
}

async function triggerAction(name) {
  try {
    const res = await fetch('/api/action', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: name })
    });
    const out = await res.json();
    showToast(out.message || 'Done');
    setTimeout(refreshAll, 900);
  } catch (err) {
    showToast('Action failed: ' + err.message);
  }
}

refreshAll();
setInterval(refreshAll, 30000);
</script>
</body>
</html>
"""


class CentralHandler(BaseHTTPRequestHandler):
    def log_message(self, format: str, *args: Any) -> None:
        return

    def _send_json(self, payload: dict[str, Any], status: int = HTTPStatus.OK) -> None:
        body = json.dumps(payload, indent=2).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _send_html(self, content: str) -> None:
        body = content.encode("utf-8")
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_HEAD(self) -> None:
        self.send_response(
            HTTPStatus.OK if self.path in ("/", "/index.html", "/healthz", "/api/status") else HTTPStatus.NOT_FOUND
        )
        self.end_headers()

    def do_GET(self) -> None:
        if self.path in ("/", "/index.html"):
            self._send_html(DASHBOARD_HTML)
        elif self.path == "/api/status":
            self._send_json(build_status_payload())
        elif self.path == "/api/logs":
            self._send_json(
                {
                    "battery_csv": read_tail(LOG_DIR / "battery.csv", 25),
                    "boot_log": read_tail(LOG_DIR / "boot.log", 25),
                }
            )
        elif self.path == "/healthz":
            self._send_json({"ok": True})
        else:
            self._send_json({"error": f"Not found: {html.escape(self.path)}"}, HTTPStatus.NOT_FOUND)

    def do_POST(self) -> None:
        if self.path != "/api/action":
            self._send_json({"error": "Not found"}, HTTPStatus.NOT_FOUND)
            return
        length = int(self.headers.get("Content-Length", "0") or 0)
        raw = self.rfile.read(min(length, 4096)).decode("utf-8", errors="replace")
        try:
            body = json.loads(raw) if raw else {}
        except json.JSONDecodeError:
            self._send_json({"error": "Invalid JSON"}, HTTPStatus.BAD_REQUEST)
            return

        action = body.get("action", "")
        if action == "watchdog" and WATCHDOG_SCRIPT.exists():
            code, out = run_cmd([str(WATCHDOG_SCRIPT)], timeout=10.0)
            self._send_json(
                {
                    "ok": code == 0,
                    "message": "Thermal watchdog executed." if code == 0 else f"Watchdog failed: {out}",
                }
            )
        elif action == "restart_services" and BOOT_SCRIPT.exists():
            code, out = run_cmd([str(BOOT_SCRIPT)], timeout=15.0)
            self._send_json(
                {
                    "ok": code == 0,
                    "message": "Ensured all enabled services are running." if code == 0 else f"Failed: {out}",
                }
            )
        else:
            self._send_json({"error": "Unsupported action"}, HTTPStatus.BAD_REQUEST)


def main() -> None:
    server = ThreadingHTTPServer((BIND_HOST, BIND_PORT), CentralHandler)
    print(f"android-homelab central listening on http://{BIND_HOST}:{BIND_PORT}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
