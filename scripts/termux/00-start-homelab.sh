#!/data/data/com.termux/files/usr/bin/bash
# ==============================================================================
# Termux:Boot Startup Hook (~/.termux/boot/00-start-homelab.sh)
# Idempotent headless startup for 24/7 Android homelab services.
# Note: proot-distro (Module E) is intentionally NOT started at boot to keep
# idle CPU/RAM/thermal overhead at zero.
# ==============================================================================
set -euo pipefail

export PATH="/data/data/com.termux/files/usr/bin:${HOME}/.npm-global/bin:${HOME}/.local/bin:/system/bin:${PATH}"

ENV_FILE="${HOME}/.homelab.env"
if [ -f "${ENV_FILE}" ]; then
  # shellcheck disable=SC1090
  source "${ENV_FILE}"
fi

ENABLE_MODULE_FILES="${ENABLE_MODULE_FILES:-true}"
ENABLE_MODULE_DEV="${ENABLE_MODULE_DEV:-true}"
ENABLE_MODULE_EXTERNAL="${ENABLE_MODULE_EXTERNAL:-true}"
ENABLE_CENTRAL="${ENABLE_CENTRAL:-true}"
SYNCTHING_BIND="${SYNCTHING_BIND:-127.0.0.1}"
SYNCTHING_PORT="${SYNCTHING_PORT:-8384}"
FILEBROWSER_PORT="${FILEBROWSER_PORT:-8080}"
FILEBROWSER_ROOT="${FILEBROWSER_ROOT:-${HOME}/storage/shared/Homelab}"

LOG_DIR="${HOME}/logs"
mkdir -p "${LOG_DIR}"
BOOT_LOG="${LOG_DIR}/boot.log"

log() {
  printf '%s [boot] %s\n' "$(date -Iseconds)" "$*" >> "${BOOT_LOG}"
}

ensure_tmux_service() {
  local session_name="$1"
  local cmd="$2"
  if ! command -v tmux >/dev/null 2>&1; then
    log "tmux not installed; skipping session '${session_name}'"
    return 0
  fi
  if ! tmux has-session -t "${session_name}" 2>/dev/null; then
    tmux new-session -d -s "${session_name}" "${cmd}"
    log "Started tmux session '${session_name}'"
  else
    log "tmux session '${session_name}' already running"
  fi
}

log "Starting android-homelab services..."

if command -v termux-wake-lock >/dev/null 2>&1; then
  termux-wake-lock
  log "Acquired termux-wake-lock"
fi

# Module A: OpenSSH & cronie
if command -v sshd >/dev/null 2>&1 && ! pgrep -x sshd >/dev/null 2>&1; then
  sshd
  log "Started sshd"
fi

if command -v crond >/dev/null 2>&1 && ! pgrep -x crond >/dev/null 2>&1; then
  crond
  log "Started crond"
fi

# Module B: Syncthing & FileBrowser
if [ "${ENABLE_MODULE_FILES}" = "true" ]; then
  if command -v syncthing >/dev/null 2>&1; then
    ensure_tmux_service "syncthing" "syncthing serve --no-browser --gui-address=${SYNCTHING_BIND}:${SYNCTHING_PORT}"
  fi
  if command -v filebrowser >/dev/null 2>&1; then
    mkdir -p "${FILEBROWSER_ROOT}" "${HOME}/.config/filebrowser"
    ensure_tmux_service "filebrowser" "filebrowser -a 0.0.0.0 -p ${FILEBROWSER_PORT} -r '${FILEBROWSER_ROOT}' -d '${HOME}/.config/filebrowser/filebrowser.db'"
  fi
fi

# Homelab Central Web Dashboard (Python 3 stdlib)
if [ "${ENABLE_CENTRAL}" = "true" ] && command -v python3 >/dev/null 2>&1 && [ -f "${HOME}/android-homelab/homelab-central.py" ]; then
  ensure_tmux_service "central" "set -a; [ -f '${ENV_FILE}' ] && source '${ENV_FILE}'; set +a; python3 '${HOME}/android-homelab/homelab-central.py'"
fi

# Module D: Auto-connect Tailscale VPN on boot if tun0 is not up yet
if [ "${ENABLE_MODULE_EXTERNAL}" = "true" ] && command -v am >/dev/null 2>&1; then
  if ! ip -4 addr show tun0 2>/dev/null | grep -q "inet 100\."; then
    log "Tailscale tun0 not up; triggering CONNECT_VPN broadcast..."
    am broadcast -a com.tailscale.ipn.CONNECT_VPN -n com.tailscale.ipn/.IPNReceiver >/dev/null 2>&1 || true
    sleep 6
    if ! ip -4 addr show tun0 2>/dev/null | grep -q "inet 100\."; then
      log "Tailscale still down; launching Tailscale activity to auto-toggle VPN..."
      am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p com.tailscale.ipn >/dev/null 2>&1 || true
    fi
  fi
fi

# Module C: PM2 saved processes
if [ "${ENABLE_MODULE_DEV}" = "true" ] && command -v pm2 >/dev/null 2>&1; then
  if [ -f "${HOME}/.pm2/dump.pm2" ]; then
    pm2 resurrect >> "${BOOT_LOG}" 2>&1 || log "pm2 resurrect returned non-zero"
    log "Triggered pm2 resurrect"
  fi
fi

log "Homelab startup complete."
