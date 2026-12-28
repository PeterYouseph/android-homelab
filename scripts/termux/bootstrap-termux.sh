#!/usr/bin/env bash
# ==============================================================================
# Idempotent Termux Bootstrap for Android Homelab
# Installs Module A (Base) plus configured Modules B (Files), C (Dev),
# D (External Access), E (On-Demand proot-distro Debian), and Homelab Central.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${HOME}/.homelab.env"

if [ -f "${ENV_FILE}" ]; then
  # shellcheck disable=SC1090
  source "${ENV_FILE}"
fi

ENABLE_MODULE_FILES="${ENABLE_MODULE_FILES:-true}"
ENABLE_MODULE_DEV="${ENABLE_MODULE_DEV:-true}"
ENABLE_MODULE_EXTERNAL="${ENABLE_MODULE_EXTERNAL:-true}"
ENABLE_MODULE_PROOT="${ENABLE_MODULE_PROOT:-true}"
ENABLE_CENTRAL="${ENABLE_CENTRAL:-true}"
PROOT_DISTRO_NAME="${PROOT_DISTRO_NAME:-debian}"

info() { printf '\n==> %s\n' "$*"; }

info "Updating Termux packages (non-interactive)..."
export DEBIAN_FRONTEND=noninteractive
pkg update -y
apt-get -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" upgrade

info "Installing Module A (Base: OpenSSH, Termux:API, cronie, tmux, utilities)..."
pkg install -y \
  openssh \
  termux-api \
  termux-services \
  tmux \
  cronie \
  htop \
  git \
  curl \
  rsync \
  jq \
  tar

if [ "${ENABLE_CENTRAL}" = "true" ] && [ "${ENABLE_MODULE_DEV}" != "true" ]; then
  info "Installing Python 3 runtime for Homelab Central..."
  pkg install -y python
fi

if [ "${ENABLE_MODULE_FILES}" = "true" ]; then
  info "Installing Module B (Files & Sync: Syncthing + FileBrowser)..."
  pkg install -y syncthing
  if pkg show filebrowser >/dev/null 2>&1; then
    pkg install -y filebrowser
  elif ! command -v filebrowser >/dev/null 2>&1; then
    echo "Installing FileBrowser official linux-arm64 release into ~/.local/bin..."
    mkdir -p "${HOME}/.local/bin"
    ARCH="$(uname -m)"
    FB_ARCH="arm64"
    case "${ARCH}" in
      armv7*|armhf) FB_ARCH="armv7" ;;
      x86_64|amd64) FB_ARCH="amd64" ;;
    esac
    FB_URL="https://github.com/filebrowser/filebrowser/releases/latest/download/linux-${FB_ARCH}-filebrowser.tar.gz"
    if curl -fsSL "${FB_URL}" | tar -xz -C "${HOME}/.local/bin" filebrowser; then
      chmod +x "${HOME}/.local/bin/filebrowser"
      echo "Installed filebrowser to ~/.local/bin/filebrowser"
    else
      echo "Warning: Could not download filebrowser automatically; install manually later." >&2
    fi
  fi
fi

if [ "${ENABLE_MODULE_DEV}" = "true" ]; then
  info "Installing Module C (Dev & Automation: Python, Node.js LTS, PM2)..."
  pkg install -y python nodejs-lts
  mkdir -p "${HOME}/.npm-global"
  npm config set prefix "${HOME}/.npm-global"
  export PATH="${HOME}/.npm-global/bin:${PATH}"
  if ! command -v pm2 >/dev/null 2>&1; then
    npm install -g pm2
  fi
fi

if [ "${ENABLE_MODULE_EXTERNAL}" = "true" ]; then
  info "Installing Module D (External Access: cloudflared)..."
  pkg install -y cloudflared
  echo "Reminder: Install the official Tailscale Android app for private mesh VPN access."
fi

if [ "${ENABLE_MODULE_PROOT}" = "true" ]; then
  info "Installing Module E (On-Demand Linux: proot-distro ${PROOT_DISTRO_NAME})..."
  pkg install -y proot-distro
  if ! proot-distro list 2>/dev/null | grep -Eq "${PROOT_DISTRO_NAME}.*installed"; then
    proot-distro install "${PROOT_DISTRO_NAME}"
  else
    echo "proot-distro '${PROOT_DISTRO_NAME}' is already installed."
  fi
  echo "Note: proot-distro stays idle (0% CPU/RAM) until invoked manually with: proot-distro login ${PROOT_DISTRO_NAME}"
fi

info "Configuring Termux:Boot hook, Homelab Central, and battery watchdog..."
mkdir -p "${HOME}/.termux/boot" "${HOME}/android-homelab" "${HOME}/logs"

if [ -f "${SCRIPT_DIR}/00-start-homelab.sh" ]; then
  cp "${SCRIPT_DIR}/00-start-homelab.sh" "${HOME}/.termux/boot/00-start-homelab.sh"
  chmod +x "${HOME}/.termux/boot/00-start-homelab.sh"
fi

for f in battery-watchdog.sh homelab-central.py; do
  if [ -f "${SCRIPT_DIR}/${f}" ]; then
    if [ "${SCRIPT_DIR}/${f}" != "${HOME}/android-homelab/${f}" ]; then
      cp "${SCRIPT_DIR}/${f}" "${HOME}/android-homelab/${f}"
    fi
    chmod +x "${HOME}/android-homelab/${f}"
  fi
done

# Register 10-minute cron watchdog idempotently
CRON_LINE="*/10 * * * * ${HOME}/android-homelab/battery-watchdog.sh >/dev/null 2>&1"
EXISTING_CRON="$(crontab -l 2>/dev/null || true)"
if ! printf '%s\n' "${EXISTING_CRON}" | grep -Fq "battery-watchdog.sh"; then
  {
    printf '%s\n' "${EXISTING_CRON}" | sed '/^$/d'
    echo "${CRON_LINE}"
  } | crontab -
  echo "Registered battery-watchdog.sh in crontab (every 10 minutes)."
fi

# Ensure PATH and MOTD warning hook in ~/.bashrc (idempotent)
BASHRC="${HOME}/.bashrc"
touch "${BASHRC}"
if ! grep -Fq "android-homelab-env" "${BASHRC}"; then
  cat <<'EOF' >> "${BASHRC}"

# >>> android-homelab-env >>>
export PATH="${HOME}/.npm-global/bin:${HOME}/.local/bin:${PATH}"
if [ -f "${HOME}/.homelab-motd" ]; then
  cat "${HOME}/.homelab-motd"
fi
# <<< android-homelab-env <<<
EOF
fi

info "Running boot startup script and initial thermal check..."
"${HOME}/.termux/boot/00-start-homelab.sh"
"${HOME}/android-homelab/battery-watchdog.sh" || true

info "Bootstrap complete!"
