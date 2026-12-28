#!/usr/bin/env bash
# ==============================================================================
# Incremental Configuration Backup (runs via rsync over SSH)
# Pulls Termux boot hooks, scripts, logs, and .homelab.env into ./backups/latest/
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CALLER_SSH_HOST="${NODE_SSH_HOST:-}"
if [ -f "${REPO_ROOT}/.env" ]; then
  # shellcheck disable=SC1091
  source "${REPO_ROOT}/.env"
fi

NODE_SSH_HOST="${CALLER_SSH_HOST:-${NODE_SSH_HOST:-android-node}}"
LOCAL_BACKUP_DIR="${LOCAL_BACKUP_DIR:-${REPO_ROOT}/backups}"
TARGET_DIR="${LOCAL_BACKUP_DIR}/latest"

if ! command -v rsync >/dev/null 2>&1; then
  echo "Error: rsync is required. Install rsync on your workstation first." >&2
  exit 1
fi

mkdir -p "${TARGET_DIR}"

echo "==> Backing up Android homelab configs from '${NODE_SSH_HOST}' to '${TARGET_DIR}'..."

for remote_path in ".termux" "android-homelab" "logs"; do
  echo "  Syncing ~/${remote_path}..."
  rsync -az --delete --ignore-missing-args \
    "${NODE_SSH_HOST}:~/${remote_path}" "${TARGET_DIR}/"
done

echo "  Syncing ~/.homelab.env (if present)..."
rsync -az --ignore-missing-args "${NODE_SSH_HOST}:~/.homelab.env" "${TARGET_DIR}/" || true

date -Iseconds > "${TARGET_DIR}/last_backup.txt"
echo "==> Backup completed: ${TARGET_DIR}"
