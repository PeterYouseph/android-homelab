# android-homelab

[![Version](https://img.shields.io/badge/version-1.0.0-blue.svg)](VERSION)
[![Validate](https://github.com/PeterYouseph/android-homelab/actions/workflows/validate.yml/badge.svg)](.github/workflows/validate.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
[![No Root Required](https://img.shields.io/badge/root-not%20required-brightgreen.svg)](docs/adr/ADR-001-termux-userspace-without-root.md)

Turn **any spare or broken-touchscreen Android phone/tablet** (Android 9–15) into a silent, low-power (~3–5W), 24/7 **Linux mini-server & homelab** — **without rooting**, complete with a **zero-dependency Web Control Center (`:8000`)**, **automated setup wizards**, **battery/thermal safety watchdog**, and **hands-free cold reboot recovery** (including Tailscale VPN auto-reconnect).

---

## Why Repurpose an Old Android Phone?

An old flagship phone (e.g., Galaxy S10+, Pixel, Xiaomi, OnePlus, Motorola) with 6–12 GB RAM and 64–256 GB UFS storage often outperforms a Raspberry Pi 4 — with a **built-in battery UPS**, **Wi-Fi**, **thermal sensors**, and **zero extra hardware cost**. Even phones with a **dead touchscreen** work effortlessly using a USB mouse once + `scrcpy` + SSH.

---

## What You Get Out of the Box

| Component | Purpose | Idle Footprint |
| :--- | :--- | :--- |
| **Homelab Central (`:8000`)** | Sleek, zero-dependency Python 3 stdlib Web Dashboard — live battery/thermal sparkline, dynamic device model, RAM/storage, service status, one-click links/commands, PM2 table, logs & safe allowlisted actions | ~12 MB RAM, ~0% CPU |
| **Automated Provisioners** | One-command USB setup for **Windows (`provision-windows.ps1`)** and **Linux/macOS (`provision-unix.sh`)** — auto-downloads matching official Termux APKs, fixes Android 12+ Phantom Process Killer, grants `SYSTEM_ALERT_WINDOW` for `Termux:Boot`, whitelists Doze, and launches `scrcpy --turn-screen-off` | One-time setup |
| **Interactive Deploy Wizard** | `./scripts/setup-node.sh` automates SSH keys, `~/.ssh/config`, `.env`, modular Termux bootstrap, key-only SSH hardening, and live health verification | One-time setup |
| **Module A — Base** | OpenSSH (`:8022`), `Termux:Boot` auto-start, `Termux:API`, `cronie`, `tmux`, `termux-wake-lock`, 10-min battery/thermal watchdog (`ntfy.sh` / Telegram / MOTD alerts) | ~20 MB RAM, <1% CPU |
| **Module B — Files & Sync** | **Syncthing** (`127.0.0.1:8384` via SSH tunnel) + **FileBrowser** (`:8080`, LAN/Tailscale only) | Low at idle |
| **Module C — Dev & Bots** | **Python 3**, **Node.js LTS**, `git`, `pm2` (`pm2 resurrect` on boot) for 24/7 bots, scrapers & APIs | Scales with your apps |
| **Module D — Anywhere Access** | **Tailscale** (auto-reconnected on boot via `CONNECT_VPN` broadcast) + **`cloudflared`** (Cloudflare Tunnel) | ~30–50 MB RAM |
| **Module E — On-Demand Linux** | **`proot-distro` (Debian)** — full `apt`/glibc shell on demand (`homelab debian`) | **0% CPU / 0 MB RAM idle** |
| **Cross-Platform CLI Hub** | `homelab open`, `status`, `syncthing`, `ssh`, `debian`, `backup`, `logs`, `pm2`, `update` (Linux, macOS & WSL2) | Workstation CLI |

> [!WARNING]
> **24/7 Battery Safety First:** Never keep a lithium-ion phone plugged in at 100% indefinitely without thermal controls. Enable your vendor's **80–85% charge limit** (see [Vendor Guide](docs/vendors.md)), disable Fast Charging, use a slow **5V / 1A–2A charger**, keep the screen OFF, and monitor the automated thermal watchdog (`>= 40 °C` alert).

---

## 3-Step Automated Quickstart

### Step 1: One-Time Phone Prep & USB Provisioning
Enable **Developer Options → USB Debugging** and your vendor's **80–85% battery limit** ([Vendor Guide](docs/vendors.md)), connect USB-C to your computer, and run **one** command:

**Windows PowerShell:**
```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\provision-windows.ps1 -DownloadApks -BypassPlayProtectAdb -LaunchScrcpy
```

**Linux / macOS:**
```bash
./scripts/provision-unix.sh --download-apks --bypass-play-protect --launch-scrcpy
```

Inside `scrcpy` (phone screen stays off):
1. Open **Termux:Boot** once and close it.
2. Set **Battery → Unrestricted** for `Termux`, `Termux:Boot`, and `Termux:API`.
3. Open **Termux** and start initial SSH:
   ```bash
   pkg update && pkg upgrade -y && pkg install -y openssh
   passwd
   whoami
   ip addr show wlan0 | grep inet
   sshd
   ```

### Step 2: Automated Remote Deploy (Linux / macOS / WSL2)
Run the interactive deploy wizard — it generates your ED25519 SSH key, configures `~/.ssh/config`, writes `.env`, pushes scripts, runs the full modular bootstrap, hardens SSH to key-only, and verifies **Homelab Central** live:

```bash
./scripts/setup-node.sh
```

### Step 3: Open Your Central Hub from Anywhere
```bash
./scripts/cli/homelab.sh open    # Opens http://<device-ip>:8000 in your browser
./scripts/cli/homelab.sh status  # Full health, RAM, disk, services & thermal audit
./scripts/cli/homelab.sh backup  # Incremental rsync backup of Termux configs
```

*(Install Tailscale on your Android device + computer for permanent `100.x.y.z` access from any network worldwide — `00-start-homelab.sh` automatically reconnects Tailscale on reboot!)*

---

## Architecture Overview

```mermaid
flowchart TB
    subgraph PC["Your Computer (Windows / macOS / Linux / WSL2)"]
        USB["One-Time USB Provisioning\n(ADB hardening + APKs + scrcpy)"]
        CLI["Daily Operations\n(homelab CLI + SSH + rsync + Browser)"]
    end

    subgraph PHONE["Any Android Device (Android 9–15, No Root)"]
        OS["Android Layer\n• 80–85% Charge Cap + Slow 5V Charger\n• Phantom Process Killer OFF (Android 12+)\n• SYSTEM_ALERT_WINDOW + Doze Whitelist\n• Tailscale VPN (auto-connected on boot)"]
        BOOT["Termux:Boot\n(00-start-homelab.sh)"]
        API["Termux:API\n(Battery & Temp Sensors)"]

        subgraph TERMUX["Termux Native Userspace (24/7)"]
            CENTRAL["Homelab Central (:8000)\nPython 3 stdlib Dashboard & API"]
            SSHD["OpenSSH (:8022)"]
            CRON["cronie + Thermal Watchdog"]
            FILES["Syncthing (:8384) + FileBrowser (:8080)"]
            DEV["Python / Node.js / PM2 / cloudflared"]
        end

        PROOT["proot-distro: Debian\n(On-demand CLI • 0% idle)"]
    end

    USB -->|USB-C once| OS
    CLI -->|SSH :8022 & HTTP :8000| OS
    BOOT --> TERMUX
    CRON --> API
    TERMUX -. on-demand .-> PROOT
```

---

## Documentation

- **[Setup Guide](docs/setup-guide.md)** — Full step-by-step walkthrough (broken-touchscreen tips, Windows/Linux/macOS USB setup, Tailscale anywhere access, reboot testing).
- **[Vendor Battery & Background Guide](docs/vendors.md)** — Exact charge-cap & background settings for Samsung One UI, Google Pixel, Xiaomi/HyperOS, Motorola, OnePlus, Sony, and universal smart-plug cycling.
- **[Architecture](docs/architecture.md)** — Port map, security model, resource/thermal budget, and verified headless boot chain.
- **[Operations Runbook](docs/runbook.md)** — Day-2 management, updates, backups, thermal thresholds, and troubleshooting table.
- **Architecture Decision Records (ADRs):**
  - [ADR-001: Termux Userspace Without Root](docs/adr/ADR-001-termux-userspace-without-root.md)
  - [ADR-002: Battery Protection & Thermal Watchdog](docs/adr/ADR-002-battery-protection-and-thermal-watchdog.md)
  - [ADR-003: Cross-Platform USB Provisioning & Headless SSH Split](docs/adr/ADR-003-cross-platform-usb-and-ssh-workflow.md)
  - [ADR-004: Zero-Dependency Homelab Central & Tailscale Boot Automation](docs/adr/ADR-004-homelab-central-and-tailscale-boot-automation.md)
- **[Security Policy](SECURITY.md)** • **[Contributing](CONTRIBUTING.md)** • **[Changelog](CHANGELOG.md)**

---

## License

MIT License — see [LICENSE](LICENSE).
