# Operations Runbook (Day-2)

Routine operations, maintenance, backups, and troubleshooting for your running Android homelab node.

---

## Everyday CLI Commands (`scripts/cli/homelab.sh` / `homelab` alias)

| Task | Command | Notes |
| :--- | :--- | :--- |
| **Open Web Central** | `homelab open` | Opens `http://<tailscale-or-lan-ip>:8000` in your default browser. |
| **Print all URLs** | `homelab url` | Prints direct links for Web Central, FileBrowser, and Syncthing tunnel. |
| **Full health & thermal audit** | `homelab status` | Audits SSH, uptime, RAM/disk, battery %, temperature, active services, `tmux`, and `pm2`. |
| **Tunnel Syncthing UI** | `homelab syncthing` | Opens SSH tunnel to `http://127.0.0.1:8384` cleanly. |
| **Interactive SSH** | `homelab ssh` | Connects over Tailscale (or LAN). |
| **On-demand Debian shell** | `homelab debian` | Enters `proot-distro login debian` (0% idle overhead when closed). |
| **Incremental config backup** | `homelab backup` | Pulls `~/.termux`, `~/android-homelab`, `~/logs`, and `~/.homelab.env` via `rsync` into gitignored `./backups/latest/`. |
| **Inspect logs** | `homelab logs` | Tails recent `battery.csv` and `boot.log` entries. |
| **Sync updated scripts to phone** | `homelab update` | Uploads updated `scripts/termux/*` and `.env` to the device and ensures services are running. |

---

## Managing Services on the Device

```bash
# List tmux sessions (central, syncthing, filebrowser)
homelab ssh "tmux ls"

# Inspect live logs of a service (detach with Ctrl-b then d)
ssh -t android-node "tmux attach -t central"
ssh -t android-node "tmux attach -t syncthing"
ssh -t android-node "tmux attach -t filebrowser"

# Manage PM2 bots/apps (Module C)
homelab pm2
ssh android-node "pm2 start bot.py --interpreter python3 --name my-bot && pm2 save"

# Change FileBrowser admin password safely
ssh android-node "tmux kill-session -t filebrowser && ~/.local/bin/filebrowser users update admin -p 'NEW_STRONG_PASSWORD' -d ~/.config/filebrowser/filebrowser.db && ~/.termux/boot/00-start-homelab.sh"
```

---

## Thermal & Battery Thresholds

| Metric | Normal | Warning | Critical Action |
| :--- | :---: | :---: | :--- |
| **Battery Temp** | `26–36 °C` | `38–39.9 °C` | **`>= 40 °C`**: Check airflow/case, verify slow 5V charger, turn Airplane Mode ON + Wi-Fi ON, check background Android updates or runaway CPU scripts (`htop`). |
| **Battery Level** | `80–85%` (capped) | `21–79%` | **`< 20%`**: Verify wall charger/cable connection. |

---

## Safe Monthly Termux Upgrades

Run upgrades inside a `tmux` session so a Wi-Fi hiccup cannot interrupt `dpkg`:

```bash
ssh -t android-node "tmux new -A -s maintenance"
# Inside tmux:
export DEBIAN_FRONTEND=noninteractive
pkg update -y && apt-get -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" upgrade
pm2 save
```

---

## Troubleshooting

| Symptom | Likely Cause | Resolution |
| :--- | :--- | :--- |
| **`homelab status` times out over Tailscale** | Workstation Tailscale disconnected, or phone rebooted before first PIN unlock | Test `NODE_SSH_HOST=android-node-lan ./scripts/cli/check-node.sh`; verify Tailscale is connected on your computer (`tailscale status`). |
| **Services did not start after reboot** | Missing Android 12 `SYSTEM_ALERT_WINDOW` (*Appear on top*), `Termux:Boot` never opened once, or PIN Direct Boot lock | Run `adb shell appops set com.termux SYSTEM_ALERT_WINDOW allow` & `com.termux.boot`, open `Termux:Boot` once, unlock screen once after reboot (or switch Screen Lock to *Swipe/None* on a dedicated device). |
| **Tailscale didn't auto-connect on reboot** | Vendor OS blocked background VPN wake | Ensure *Always-on VPN* is ON for Tailscale (with *Block connections without VPN* OFF); `00-start-homelab.sh` also auto-triggers `com.tailscale.ipn.CONNECT_VPN`. |
| **Background processes die randomly (Android 12+)** | Android Phantom Process Killer re-enabled after an OS update | Re-run `provision-windows.ps1` / `provision-unix.sh` via USB to re-apply `max_phantom_processes 2147483647`. |
| **`termux-battery-status` hangs or returns empty** | `Termux` and `Termux:API` installed from different sources (Play Store vs GitHub vs F-Droid) | Uninstall all Termux apps and reinstall all 3 APKs from the exact same source (all GitHub or all F-Droid). |
| **High idle temp (`>= 40 °C`) while Termux CPU is `< 1%`** | Android background app updates, cellular radio without SIM, or screen awake | Enable Airplane Mode + Wi-Fi ON, disable GPS/Bluetooth/NFC/AOD, turn off Play Store auto-updates, remove thick case, switch to 5V/1A–2A charger. |
