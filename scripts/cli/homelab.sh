#!/usr/bin/env bash
# ==============================================================================
# Android Homelab CLI Hub (Linux / macOS / Ubuntu WSL2)
# Single entrypoint for everyday access to all homelab features.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CALLER_SSH_HOST="${NODE_SSH_HOST:-}"
if [ -f "${REPO_ROOT}/.env" ]; then
  # shellcheck disable=SC1091
  source "${REPO_ROOT}/.env"
fi

NODE_SSH_HOST="${CALLER_SSH_HOST:-${NODE_SSH_HOST:-android-node}}"
NODE_HOST_ADDR="${NODE_TAILSCALE_IP:-${NODE_LAN_IP:-192.168.1.50}}"
CENTRAL_PORT="${CENTRAL_PORT:-8000}"
FILEBROWSER_PORT="${FILEBROWSER_PORT:-8080}"
SYNCTHING_PORT="${SYNCTHING_PORT:-8384}"

usage() {
  cat <<EOF
Android Homelab CLI Hub

Usage: $(basename "$0") <command>

Commands:
  url         Print direct URLs for Web Central and FileBrowser
  open        Open Homelab Web Central in your default browser
  status      Run full remote health & thermal audit (check-node.sh)
  ssh [cmd]   Open interactive SSH shell (or run a remote command)
  debian      Enter on-demand Debian shell (proot-distro)
  syncthing   Open SSH tunnel for Syncthing UI (http://127.0.0.1:${SYNCTHING_PORT})
  backup      Run incremental rsync config backup (backup-node.sh)
  logs        Show latest battery/thermal and boot logs from the Android node
  pm2         Show PM2 background app status on the node
  update      Push updated local Termux scripts & .env to the node and restart Central
  help        Show this help message
EOF
}

cmd="${1:-help}"
shift || true

case "${cmd}" in
  url)
    echo "Web Central : http://${NODE_HOST_ADDR}:${CENTRAL_PORT}"
    echo "FileBrowser : http://${NODE_HOST_ADDR}:${FILEBROWSER_PORT}"
    echo "Syncthing   : run '$(basename "$0") syncthing' then open http://127.0.0.1:${SYNCTHING_PORT}"
    ;;
  open)
    URL="http://${NODE_HOST_ADDR}:${CENTRAL_PORT}"
    echo "Opening ${URL}..."
    if command -v explorer.exe >/dev/null 2>&1; then
      explorer.exe "${URL}" >/dev/null 2>&1 || true
    elif command -v open >/dev/null 2>&1; then
      open "${URL}" >/dev/null 2>&1 || true
    elif command -v xdg-open >/dev/null 2>&1; then
      xdg-open "${URL}" >/dev/null 2>&1 || true
    else
      echo "Open in browser: ${URL}"
    fi
    ;;
  status)
    exec "${REPO_ROOT}/scripts/cli/check-node.sh"
    ;;
  ssh)
    exec ssh "${NODE_SSH_HOST}" "$@"
    ;;
  debian)
    exec ssh -t "${NODE_SSH_HOST}" "proot-distro login debian"
    ;;
  syncthing)
    echo "Opening Syncthing UI tunnel at http://127.0.0.1:${SYNCTHING_PORT} (Ctrl+C to close)..."
    exec ssh -N -L "${SYNCTHING_PORT}:127.0.0.1:${SYNCTHING_PORT}" "${NODE_SSH_HOST}"
    ;;
  backup)
    exec "${REPO_ROOT}/scripts/cli/backup-node.sh"
    ;;
  logs)
    ssh "${NODE_SSH_HOST}" "echo '=== battery.csv ==='; tail -n 15 ~/logs/battery.csv 2>/dev/null; echo ''; echo '=== boot.log ==='; tail -n 15 ~/logs/boot.log 2>/dev/null"
    ;;
  pm2)
    ssh "${NODE_SSH_HOST}" "export PATH=\"\${HOME}/.npm-global/bin:\${PATH}\"; pm2 status --no-color"
    ;;
  update)
    echo "==> Syncing updated Termux scripts to '${NODE_SSH_HOST}'..."
    if [ -f "${REPO_ROOT}/.env" ]; then
      scp "${REPO_ROOT}/.env" "${NODE_SSH_HOST}:~/.homelab.env"
    fi
    scp "${REPO_ROOT}"/scripts/termux/*.sh "${REPO_ROOT}"/scripts/termux/*.py "${NODE_SSH_HOST}:~/android-homelab/"
    ssh "${NODE_SSH_HOST}" "chmod 600 ~/.homelab.env 2>/dev/null || true; chmod +x ~/android-homelab/*.sh ~/android-homelab/*.py && cp ~/android-homelab/00-start-homelab.sh ~/.termux/boot/00-start-homelab.sh && chmod +x ~/.termux/boot/00-start-homelab.sh && tmux kill-session -t central 2>/dev/null || true; ~/.termux/boot/00-start-homelab.sh"
    echo "==> Node updated and Homelab Central restarted."
    ;;
  help|-h|--help)
    usage
    ;;
  *)
    echo "Unknown command: ${cmd}" >&2
    usage >&2
    exit 1
    ;;
esac
