# Complete Setup Guide

Turn any spare Android 9–15 phone or tablet (even with a broken touchscreen) into a fully automated, headless 24/7 Linux homelab.

## Prerequisites

- **Android device** (Android 9–15, ARM64 recommended, 4 GB+ RAM ideal).
- **If touchscreen is broken:** A cheap USB-OTG adapter + USB mouse for the one-time Phase 0 settings (after Phase 1, `scrcpy` + SSH replace the screen completely).
- **USB data cable** connected to a Windows, macOS, or Linux workstation.
- **Slow USB wall charger (5V / 1A–2A)** for safe 24/7 operation.

---

## Phase 0: One-Time Phone Preparation

Configure these settings once on the Android device:

1. **Enable USB Debugging:**
   - *Settings → About phone → Build number* (tap 7 times) → *Developer options → **USB debugging** ON*.
   - On Android 12+, if *Disable child process restrictions* is visible under Developer options, enable it too (our ADB script also disables Phantom Process Killer automatically).
2. **Enable Battery Protection (Critical for 24/7 Use):**
   - Enable your vendor's **80–85% charge limit** and turn **OFF** Fast/Super-Fast Charging. See [docs/vendors.md](vendors.md) for exact menu paths by brand (Samsung, Pixel, Xiaomi, Motorola, OnePlus, Sony, or smart-plug automation).
3. **Reduce Idle Heat & Power Draw:**
   - Connect to Wi-Fi, then turn **Airplane Mode ON** and toggle **Wi-Fi back ON** (shuts down the cellular modem when no SIM is installed).
   - Turn **OFF** Location (GPS), Bluetooth, NFC, and **Always On Display**.
   - Disable Play Store / vendor store auto-updates and uninstall unused apps.
   - Set *Display → Screen timeout* to **15–30 seconds** (prevents AMOLED burn-in).
4. **Optional — 100% Hands-Free Reboots:**
   - Android 12+ Direct Boot keeps app data encrypted after a reboot until the first unlock. If you remove personal/banking accounts from this dedicated homelab device and set *Screen lock* to **Swipe** or **None**, reboots recover completely hands-free without needing a mouse or PIN!

---

## Phase 1: Automated USB Provisioning (Windows / Linux / macOS)

> [!IMPORTANT]
> **Never install Termux from the Google Play Store.** The Play Store build is deprecated. Furthermore, **Termux**, **Termux:Boot**, and **Termux:API** MUST all come from the **same source** (all GitHub Releases OR all F-Droid) so Android accepts their shared signing key.

Plug the Android device into your computer via USB-C and tap **Allow USB debugging** (*Always allow from this computer*).

### Option A: Windows PowerShell
First install `scrcpy` (includes `adb`) if you don't have it, then open a **new** PowerShell window:
```powershell
winget install Genymobile.scrcpy
```
In the **new** PowerShell window, run:
```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\provision-windows.ps1 -DownloadApks -BypassPlayProtectAdb -LaunchScrcpy
```
*(Prefer F-Droid APKs you downloaded manually into `Downloads`? Run `.\scripts\provision-windows.ps1 -ApkDir "$env:USERPROFILE\Downloads" -BypassPlayProtectAdb -LaunchScrcpy` instead.)*

### Option B: Linux / macOS
Ensure `adb`, `scrcpy`, and `curl` are installed (`sudo apt install android-tools-adb scrcpy curl` on Debian/Ubuntu or `brew install android-platform-tools scrcpy` on macOS), then run:
```bash
./scripts/provision-unix.sh --download-apks --bypass-play-protect --launch-scrcpy
```

**What both provisioners automate:**
- Downloads matching official GitHub Releases APKs (`termux-app`, `termux-boot`, `termux-api`) into `./downloads/` (gitignored).
- Disables Android 12+ **Phantom Process Killer** (`max_phantom_processes = 2147483647`).
- Installs `com.termux` first using `adb install -r --no-streaming` (prevents Samsung/Android USB disconnects on large 100+ MB APKs).
- Whitelists `com.termux`, `com.termux.boot`, `com.termux.api`, and `com.tailscale.ipn` from Android Doze.
- Grants `SYSTEM_ALERT_WINDOW` (*Appear on top*) to `com.termux` and `com.termux.boot` (required on Android 12+ for `Termux:Boot`).
- Launches `scrcpy --turn-screen-off --stay-awake` so your phone's AMOLED stays off while you control it from your PC.

### One-Time In-Phone Step (Inside `scrcpy`)
1. Open the **Termux:Boot** app icon once and close it (registers Android's `BOOT_COMPLETED` receiver).
2. Set *Settings → Apps → Battery → **Unrestricted*** for **Termux**, **Termux:Boot**, and **Termux:API**. *(See [docs/vendors.md](vendors.md) for vendor quirks.)*
3. Open **Termux** and start initial SSH:
   ```bash
   pkg update && pkg upgrade -y && pkg install -y openssh
   passwd          # Temporary password for ssh-copy-id
   whoami          # Note this username (e.g., u0_a300)
   ip addr show wlan0 | grep inet
   sshd            # Starts OpenSSH on port 8022
   ```

---

## Phase 2: One-Command Remote Deploy Wizard (Linux / macOS / WSL2)

From your workstation terminal (Ubuntu WSL2 on Windows, Linux, or macOS), run:

```bash
./scripts/setup-node.sh
```

The interactive wizard automatically:
1. Prompts for your SSH alias (default `android-node`), LAN IP, optional Tailscale IP, Termux username (`whoami`), module choices (B–E + Central), and optional `ntfy.sh`/Telegram alert settings.
2. Generates an ED25519 SSH key (`~/.ssh/id_ed25519`) if you don't have one yet.
3. Adds clean `Host <alias>` (and `<alias>-lan` fallback) entries to `~/.ssh/config` (`chmod 600`).
4. Runs `ssh-copy-id` to authorize passwordless SSH.
5. Writes your gitignored `.env` (`chmod 600`), uploads all Termux scripts + `homelab-central.py`, and executes the non-interactive modular bootstrap.
6. Hardens `$PREFIX/etc/ssh/sshd_config` to key-only authentication (`PasswordAuthentication no`).
7. Verifies **Homelab Central** (`http://<node-ip>:8000/healthz`) and runs a full live health audit.
8. Offers to install a global `homelab` shell alias in `~/.bashrc` or `~/.zshrc`.

---

## Phase 3: Anywhere Access via Tailscale (Recommended)

To reach SSH, **Homelab Central (`:8000`)**, Syncthing, and FileBrowser from **any network in the world** with zero router port-forwarding:

1. **On the Android device (via `scrcpy`):** Install the official **Tailscale** app (Play Store or F-Droid), sign in, toggle ON, set *Battery → **Unrestricted***, and enable **Always-on VPN** in *Android Settings → VPN → Tailscale (gear)* (leave *Block connections without VPN* **OFF** so LAN fallback always works).
2. **On your computer:** Install Tailscale (`winget install Tailscale.Tailscale` on Windows, `brew install --cask tailscale` on macOS, or `curl -fsSL https://tailscale.com/install.sh | sh` on Linux) and sign in with the same account. *(On Windows + WSL2, installing Tailscale on Windows automatically routes `100.x.y.z` from WSL2.)*
3. Update `NODE_TAILSCALE_IP` in `.env` and `HostName` in `~/.ssh/config` (or re-run `./scripts/setup-node.sh`).
4. On cold reboots, `00-start-homelab.sh` automatically broadcasts `com.tailscale.ipn.CONNECT_VPN` (with launcher fallback) so Tailscale comes back online hands-free!

---

## Phase 4: Final Burn-In & Reboot Test

1. Unplug the phone from PC USB, remove thick phone cases, and plug into a **slow 5V / 1A–2A wall charger** in a ventilated spot.
2. Wait 10–15 minutes and run `./scripts/cli/homelab.sh status` — verify battery temp settles below **36 °C** and charge caps at **80–85%**.
3. **Reboot the Android device**, wait ~90 seconds (unlock once if PIN-locked), and run `./scripts/cli/homelab.sh status` to confirm every service (`sshd`, `crond`, `syncthing`, `filebrowser`, `homelab-central :8000`, and Tailscale) recovered automatically.
