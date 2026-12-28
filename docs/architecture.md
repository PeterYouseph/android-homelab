# System Architecture

## Design Goals

`android-homelab` turns any spare Android 9–15 device (including devices with broken touchscreens) into a reliable, low-power (~3–5W), 24/7 headless Linux mini-server **without rooting the device**, while keeping idle CPU and battery heat as low as possible.

## Port & Service Map

Because Termux runs unrooted in Android userspace, all services bind to **unprivileged ports (`> 1024`)**:

| Service | Default Port | Bind Scope | Module | Startup Mechanism |
| :--- | :---: | :--- | :---: | :--- |
| **Homelab Central** | `8000` | LAN / Tailscale | Central Hub | `~/.termux/boot/00-start-homelab.sh` (`tmux: central`) |
| **OpenSSH (`sshd`)** | `8022` | LAN / Tailscale | A (Base) | `~/.termux/boot/00-start-homelab.sh` |
| **Syncthing Web UI** | `8384` | `127.0.0.1` (SSH tunnel) | B (Files) | `~/.termux/boot/00-start-homelab.sh` (`tmux: syncthing`) |
| **Syncthing Sync** | `22000` (TCP/UDP) | LAN / Relay | B (Files) | Managed by Syncthing |
| **FileBrowser Web UI** | `8080` | LAN / Tailscale | B (Files) | `~/.termux/boot/00-start-homelab.sh` (`tmux: filebrowser`) |
| **PM2 Apps / Bots** | Custom (`3000+`) | LAN / Localhost | C (Dev) | `pm2 resurrect` in boot hook |
| **Cloudflare Tunnel** | Outbound HTTPS | No inbound port | D (External) | Optional `tmux` / `termux-services` |

## Resource & Thermal Budget

On repurposed smartphones, **sustained heat** (not RAM or CPU) is the primary operational constraint:

| Workload Layer | Typical Idle RAM | Typical Idle CPU | Recommendation |
| :--- | :---: | :---: | :--- |
| **Android OS (screen off, Airplane Mode + Wi-Fi)** | ~2.0–3.0 GB | < 2% | Disable GPS, Bluetooth, NFC, AOD, and auto-updates |
| **Native Termux Stack (Central + Modules A–D)** | ~250–450 MB | < 1% | Ideal for 24/7 operation on slow 5V/1A–2A charger |
| **`proot-distro` (Module E) — Installed, idle** | **0 MB** | **0%** | Safe on disk (~400 MB); keep strictly on-demand |
| **`proot-distro` (Module E) — Active shell** | 50–300 MB | +10–30% syscall overhead | Great for `apt`/compilers/CLIs; avoid 24/7 daemons inside `proot` |

## Verified Cold-Reboot Recovery Chain

```text
Android Reboot
  └─► Direct Boot Decrypt (automatic with Swipe/None, or after 1st PIN unlock)
        └─► BOOT_COMPLETED → Termux:Boot (requires SYSTEM_ALERT_WINDOW on Android 12+)
              └─► ~/.termux/boot/00-start-homelab.sh
                    ├── termux-wake-lock
                    ├── sshd (:8022) & crond (10-min thermal watchdog)
                    ├── tmux: syncthing (:8384), filebrowser (:8080), central (:8000)
                    ├── pm2 resurrect
                    └── Tailscale CONNECT_VPN broadcast (with launcher fallback)
```

## Security Model

1. **Key-Only SSH:** `setup-node.sh` configures ED25519 keys and writes `PasswordAuthentication no` to `$PREFIX/etc/ssh/sshd_config`.
2. **Zero-RCE Dashboard:** `homelab-central.py` uses Python 3 stdlib only, avoids `shell=True`, and restricts `POST /api/action` to `watchdog` and `restart_services`.
3. **Private Network Boundaries:** Keep **Homelab Central (`:8000`)** and **FileBrowser (`:8080`)** strictly on private LAN / Tailscale networks — never port-forward them to the public internet. Use **Cloudflare Tunnel (`cloudflared`)** with Cloudflare Access if you ever publish a web app publicly.
4. **No Committed Secrets:** `.env`, SSH keys, `.apk` files, logs, and backups are blocked by `.gitignore` and audited by `./scripts/validate.sh`.
