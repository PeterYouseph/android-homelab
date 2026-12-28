# Security Policy

## Scope & Security Model

**android-homelab** is designed for **private LAN and private mesh VPN (Tailscale)** deployments without rooting your Android device.

### Key Protections Built In
- **Key-Only SSH:** `setup-node.sh` configures ED25519 key authentication and hardens `$PREFIX/etc/ssh/sshd_config` with `PasswordAuthentication no`.
- **Zero-RCE Web Dashboard:** `homelab-central.py` uses Python 3 stdlib only, runs zero shell interpolation (`subprocess` argument lists only), and restricts `POST /api/action` to a strict allowlist (`watchdog`, `restart_services`).
- **Private Binding Defaults:** Syncthing Web UI binds strictly to `127.0.0.1:8384` (accessed via SSH tunnel). FileBrowser and Homelab Central are intended for private LAN / Tailscale access only — **do not port-forward them to the public internet**.
- **Battery & Thermal Safety:** Enforces charge limiting (vendor 80–85% cap or smart plug), slow 5V charging, AMOLED screen-off operation, and an automated 10-minute thermal watchdog (`>= 40 °C` alert).
- **Secret Hygiene:** `.gitignore` and `./scripts/validate.sh` block `.env`, private keys, logs, backups, and downloaded APKs from Git commits.

## Reporting a Vulnerability

If you discover a security issue in any script or the Homelab Central dashboard, please open a GitHub Security Advisory (or private issue) with reproduction steps instead of posting exploit details publicly.
