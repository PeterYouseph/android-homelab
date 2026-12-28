#!/usr/bin/env bash
# ==============================================================================
# Remote Node Health & Thermal Audit (runs via SSH from workstation)
# Preserves caller NODE_SSH_HOST override (e.g., NODE_SSH_HOST=android-node-lan).
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CALLER_SSH_HOST="${NODE_SSH_HOST:-}"
if [ -f "${REPO_ROOT}/.env" ]; then
  # shellcheck disable=SC1091
  source "${REPO_ROOT}/.env"
fi

NODE_SSH_HOST="${CALLER_SSH_HOST:-${NODE_SSH_HOST:-android-node}}"
CENTRAL_PORT="${CENTRAL_PORT:-8000}"

echo "==> Auditing Android Homelab via SSH host '${NODE_SSH_HOST}'..."

ssh -o ConnectTimeout=8 "${NODE_SSH_HOST}" bash -s "${CENTRAL_PORT}" <<'REMOTE_AUDIT'
set -euo pipefail
CENTRAL_PORT="${1:-8000}"
export PATH="/data/data/com.termux/files/usr/bin:${HOME}/.npm-global/bin:${HOME}/.local/bin:/system/bin:${PATH}"

echo "--- Device & System ---"
MODEL="$(getprop ro.product.model 2>/dev/null | tr -d '\r' || echo 'Android')"
VER="$(getprop ro.build.version.release 2>/dev/null | tr -d '\r' || echo '?')"
echo "Device: ${MODEL} (Android ${VER})"
uname -srm
uptime

echo ""
echo "--- Memory & Storage ---"
free -h 2>/dev/null || true
df -h "${HOME}" /sdcard 2>/dev/null || df -h "${HOME}"

echo ""
echo "--- Battery & Thermal Telemetry ---"
if command -v termux-battery-status >/dev/null 2>&1; then
  termux-battery-status
else
  echo "termux-battery-status not available"
fi

echo ""
echo "--- Active Core Processes ---"
for proc in sshd crond syncthing filebrowser cloudflared; do
  if pgrep -x "${proc}" >/dev/null 2>&1; then
    printf '  [UP]   %s\n' "${proc}"
  else
    printf '  [DOWN] %s\n' "${proc}"
  fi
done
if curl -fsS --max-time 2 "http://127.0.0.1:${CENTRAL_PORT}/healthz" >/dev/null 2>&1; then
  printf '  [UP]   homelab-central (:%s)\n' "${CENTRAL_PORT}"
else
  printf '  [DOWN] homelab-central (:%s)\n' "${CENTRAL_PORT}"
fi

echo ""
echo "--- tmux Sessions ---"
tmux ls 2>/dev/null || echo "  (none)"

echo ""
echo "--- PM2 Processes ---"
if command -v pm2 >/dev/null 2>&1; then
  pm2 status --no-color 2>/dev/null || echo "  (none)"
else
  echo "  (pm2 not installed)"
fi

echo ""
echo "--- Recent Thermal Log (last 5 entries) ---"
if [ -f "${HOME}/logs/battery.csv" ]; then
  tail -n 5 "${HOME}/logs/battery.csv"
else
  echo "  (no battery.csv yet)"
fi
REMOTE_AUDIT

echo ""
echo "==> Audit finished successfully."
