# ADR-004: Zero-Dependency Homelab Central & Tailscale Boot Automation

- **Status:** Accepted
- **Date:** 2026-12-28

## Context

Managing multiple homelab services (SSH, Syncthing, FileBrowser, PM2, `cloudflared`, `proot-distro`) via raw ports and memorized CLI flags creates friction. Additionally, live testing on Android 12 / One UI 4.1 revealed two reboot reliability issues:
1. Android 12 blocks `Termux:Boot` background launches without `SYSTEM_ALERT_WINDOW`.
2. Tailscale does not always auto-wake its process on boot on aggressive vendor ROMs until triggered, even when *Always-on VPN* is enabled.

## Decision

1. **Zero-Dependency Python 3 Stdlib Web Dashboard (`homelab-central.py`, port `8000`) + Unified CLI (`scripts/cli/homelab.sh`):**
   - Dynamically detects the Android device model (`getprop`), RAM/storage totals, battery/thermal telemetry + inline SVG sparkline, active services, and PM2 processes.
   - Uses zero third-party packages (~12 MB RAM, ~0% idle CPU) and avoids `os.getloadavg()` / direct `/proc/uptime` failures on Android 12 Bionic/SELinux by falling back cleanly to the `uptime` CLI.
   - Restricts `POST /api/action` to an explicit allowlist (`watchdog`, `restart_services`) with zero arbitrary command execution.
2. **Tailscale Boot Auto-Connect in `00-start-homelab.sh`:**
   - If `tun0` (`100.x.y.z`) is not yet up at boot, `00-start-homelab.sh` broadcasts `com.tailscale.ipn.CONNECT_VPN` to `com.tailscale.ipn/.IPNReceiver` and falls back to launching the Tailscale activity after 6 seconds if needed.

## Consequences

- **Positive:** Single web bookmark and single CLI command control the entire homelab from any network; cold reboots recover hands-free with Tailscale online.
- **Trade-offs:** Intended strictly for private LAN/Tailscale networks; public exposure requires placing an auth proxy (e.g., Cloudflare Access) in front.
