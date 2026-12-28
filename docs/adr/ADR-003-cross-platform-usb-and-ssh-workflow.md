# ADR-003: Cross-Platform Automated USB Provisioning & Headless SSH Split

- **Status:** Accepted
- **Date:** 2026-12-28

## Context

Homelab users run Windows (often with WSL2), macOS, or Linux workstations. On Windows + WSL2, USB devices attach to the Windows host rather than WSL2, while SSH/Git/rsync automation is far cleaner in Bash. Meanwhile, manual APK hunting, Play Protect popups, and Android 12+ ADB hardening steps are the top reasons beginners get stuck.

## Decision

Split provisioning into two clean, automated stages:
1. **One-Time USB Provisioning:** Native scripts for both Windows (`scripts/provision-windows.ps1`) and Linux/macOS (`scripts/provision-unix.sh`) that automatically download matching GitHub Termux APKs, disable Android 12+ Phantom Process Killer, grant `SYSTEM_ALERT_WINDOW` + Doze whitelists, install via `--no-streaming`, and launch `scrcpy --turn-screen-off`.
2. **Remote Headless Deployment & Day-2 Ops:** Cross-platform Bash wizard (`scripts/setup-node.sh`) and CLI (`scripts/cli/homelab.sh`) running over SSH/Tailscale from Linux, macOS, or Ubuntu WSL2.

## Consequences

- **Positive:** Eliminates `usbipd-win` complexity on Windows/WSL2, works natively on macOS and Linux, and reduces initial setup to two commands.
- **Trade-offs:** Maintains both a PowerShell and a Unix shell USB provisioner, kept tightly aligned and validated by CI.
