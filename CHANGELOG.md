# Changelog

All notable changes to **android-homelab** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-12-28

### Added
- **Automated Cross-Platform Device Provisioning:**
  - `scripts/provision-windows.ps1` (Windows PowerShell) and `scripts/provision-unix.sh` (Linux/macOS) with automatic official GitHub APK downloading (`-DownloadApks` / `--download-apks`), WinGet `adb.exe` auto-detection, `--no-streaming` large APK installs, optional Play Protect USB verification toggle, Android 12+ Phantom Process Killer disablement, `SYSTEM_ALERT_WINDOW` (*Appear on top*) grant for `Termux:Boot`, Doze whitelisting (`Termux`, `Termux:Boot`, `Termux:API`, `Tailscale`), and `scrcpy --turn-screen-off`.
- **Interactive One-Command Remote Deploy Wizard (`scripts/setup-node.sh`):**
  - Automates ED25519 SSH key generation, `~/.ssh/config` setup (primary + LAN fallback), `ssh-copy-id`, `.env` creation, Termux script upload, non-interactive modular bootstrap, `sshd` key-only hardening, live dashboard verification, and optional `homelab` CLI alias installation.
- **Zero-Dependency Homelab Central Dashboard (`scripts/termux/homelab-central.py`):**
  - Self-contained Python 3 stdlib web hub (`:8000`) with automatic Android device model detection (`getprop`), live battery/thermal telemetry & SVG sparkline, dynamic RAM/storage bars, service status & quick links (FileBrowser, Syncthing, OpenSSH, PM2, `cloudflared`, Debian `proot-distro`), log viewer, and allowlisted actions (`watchdog`, `restart_services`).
- **Modular Termux Stack (`scripts/termux/bootstrap-termux.sh`, `00-start-homelab.sh`, `battery-watchdog.sh`):**
  - Modules A–E (Base SSH/cron/watchdog, Syncthing + FileBrowser, Python/Node.js/PM2, `cloudflared` + Tailscale boot auto-connect via `CONNECT_VPN`, and zero-idle on-demand `proot-distro` Debian).
- **Cross-Platform CLI Hub (`scripts/cli/homelab.sh`):**
  - Single command for `open`, `url`, `status`, `ssh`, `debian`, `syncthing`, `backup`, `logs`, `pm2`, and `update` on Linux, macOS, and WSL2.
- **Engineering Docs, Vendor Guide & CI:**
  - `README.md`, `docs/architecture.md`, `docs/setup-guide.md`, `docs/runbook.md`, `docs/vendors.md`, `docs/adr/ADR-001` through `ADR-004`, `SECURITY.md`, `CONTRIBUTING.md`, `./scripts/validate.sh`, `./scripts/release.sh`, and GitHub Actions CI.
