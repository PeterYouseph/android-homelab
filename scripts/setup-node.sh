#!/usr/bin/env bash
# ==============================================================================
# Interactive One-Command Remote Deploy Wizard (Linux / macOS / Ubuntu WSL2)
# Automates:
#   1. .env generation (gitignored, chmod 600)
#   2. ED25519 SSH key creation & ~/.ssh/config entry (primary + LAN fallback)
#   3. ssh-copy-id authorization
#   4. Script upload & non-interactive modular Termux bootstrap (Modules A-E + Central)
#   5. Key-only sshd hardening (PasswordAuthentication no)
#   6. Live health & Homelab Central (:8000) verification
#   7. Optional global `homelab` shell alias installation
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${REPO_ROOT}/.env"

prompt() {
  local label="$1"
  local default_val="$2"
  local reply=""
  read -r -p "${label} [${default_val}]: " reply
  printf '%s' "${reply:-${default_val}}"
}

prompt_yn() {
  local label="$1"
  local default_yn="$2"
  local reply=""
  read -r -p "${label} (${default_yn}): " reply
  reply="${reply:-${default_yn}}"
  case "${reply}" in
    [Yy]*) echo "true" ;;
    *) echo "false" ;;
  esac
}

echo "================================================================"
echo "  Android Homelab — Automated Remote Setup Wizard"
echo "================================================================"
echo ""
echo "Before continuing, make sure Termux has 'sshd' running on port 8022"
echo "and note your 'whoami' username and 'wlan0' IP address."
echo ""

NODE_SSH_HOST="$(prompt "SSH alias name" "android-node")"
NODE_LAN_IP="$(prompt "Android LAN IP (from 'ip addr show wlan0')" "192.168.1.50")"
NODE_TAILSCALE_IP="$(prompt "Tailscale IP (100.x.y.z, optional — leave blank for LAN)" "")"
NODE_SSH_PORT="$(prompt "Termux SSH port" "8022")"
NODE_SSH_USER="$(prompt "Termux username (from 'whoami')" "u0_a300")"

echo ""
echo "Select optional modules (Module A Base: SSH + cron + thermal watchdog is always installed):"
ENABLE_CENTRAL="$(prompt_yn "Install Homelab Central Web Dashboard (:8000)?" "Y/n")"
ENABLE_MODULE_FILES="$(prompt_yn "Install Module B — Syncthing + FileBrowser?" "Y/n")"
ENABLE_MODULE_DEV="$(prompt_yn "Install Module C — Python, Node.js LTS, PM2?" "Y/n")"
ENABLE_MODULE_EXTERNAL="$(prompt_yn "Install Module D — cloudflared + Tailscale boot auto-connect?" "Y/n")"
ENABLE_MODULE_PROOT="$(prompt_yn "Install Module E — On-demand Debian (proot-distro, 0% idle)?" "Y/n")"
NTFY_URL="$(prompt "Optional ntfy.sh alert URL (leave blank to skip)" "")"

PRIMARY_HOST_IP="${NODE_TAILSCALE_IP:-${NODE_LAN_IP}}"
SSH_DIR="${HOME}/.ssh"
SSH_KEY="${SSH_DIR}/id_ed25519"
SSH_CONFIG="${SSH_DIR}/config"

echo ""
echo "==> 1/6 Writing local .env (gitignored, chmod 600)..."
cat > "${ENV_FILE}" <<EOF
NODE_SSH_HOST=${NODE_SSH_HOST}
NODE_LAN_IP=${NODE_LAN_IP}
NODE_TAILSCALE_IP=${NODE_TAILSCALE_IP}
NODE_SSH_PORT=${NODE_SSH_PORT}
NODE_SSH_USER=${NODE_SSH_USER}
NODE_SSH_KEY=${SSH_KEY}
LOCAL_BACKUP_DIR=./backups

ENABLE_MODULE_FILES=${ENABLE_MODULE_FILES}
ENABLE_MODULE_DEV=${ENABLE_MODULE_DEV}
ENABLE_MODULE_EXTERNAL=${ENABLE_MODULE_EXTERNAL}
ENABLE_MODULE_PROOT=${ENABLE_MODULE_PROOT}
PROOT_DISTRO_NAME=debian

ENABLE_CENTRAL=${ENABLE_CENTRAL}
CENTRAL_BIND=0.0.0.0
CENTRAL_PORT=8000
SYNCTHING_BIND=127.0.0.1
SYNCTHING_PORT=8384
FILEBROWSER_PORT=8080
FILEBROWSER_ROOT=/data/data/com.termux/files/home/storage/shared/Homelab

BATTERY_TEMP_WARN_C=38
BATTERY_TEMP_CRIT_C=40
BATTERY_MIN_LEVEL_PCT=20
BATTERY_LOG_MAX_LINES=4320

NTFY_URL=${NTFY_URL}
TELEGRAM_BOT_TOKEN=
TELEGRAM_CHAT_ID=
EOF
chmod 600 "${ENV_FILE}"

echo "==> 2/6 Preparing ED25519 SSH key and ~/.ssh/config..."
mkdir -p "${SSH_DIR}"
chmod 700 "${SSH_DIR}"
if [ ! -f "${SSH_KEY}" ]; then
  ssh-keygen -t ed25519 -N "" -C "workstation-to-${NODE_SSH_HOST}" -f "${SSH_KEY}"
fi

touch "${SSH_CONFIG}"
chmod 600 "${SSH_CONFIG}"
if ! grep -Fq "Host ${NODE_SSH_HOST}" "${SSH_CONFIG}"; then
  cat >> "${SSH_CONFIG}" <<EOF

# >>> android-homelab (${NODE_SSH_HOST}) >>>
Host ${NODE_SSH_HOST}
    HostName ${PRIMARY_HOST_IP}
    Port ${NODE_SSH_PORT}
    User ${NODE_SSH_USER}
    IdentityFile ${SSH_KEY}
    ServerAliveInterval 30
    ServerAliveCountMax 3
EOF
  if [ -n "${NODE_TAILSCALE_IP}" ]; then
    cat >> "${SSH_CONFIG}" <<EOF

Host ${NODE_SSH_HOST}-lan
    HostName ${NODE_LAN_IP}
    Port ${NODE_SSH_PORT}
    User ${NODE_SSH_USER}
    IdentityFile ${SSH_KEY}
    ServerAliveInterval 30
    ServerAliveCountMax 3
EOF
  fi
  echo "# <<< android-homelab (${NODE_SSH_HOST}) <<<" >> "${SSH_CONFIG}"
  echo "Added Host '${NODE_SSH_HOST}' to ${SSH_CONFIG}."
else
  echo "Host '${NODE_SSH_HOST}' already exists in ${SSH_CONFIG}; keeping existing entry."
fi

echo "==> 3/6 Authorizing SSH key on ${NODE_SSH_HOST}..."
if ! ssh -o BatchMode=yes -o ConnectTimeout=6 "${NODE_SSH_HOST}" true 2>/dev/null; then
  echo "Enter the temporary Termux password you set with 'passwd':"
  ssh-copy-id -i "${SSH_KEY}.pub" "${NODE_SSH_HOST}"
else
  echo "Passwordless SSH already authorized."
fi

echo "==> 4/6 Uploading scripts and running modular Termux bootstrap..."
ssh "${NODE_SSH_HOST}" "mkdir -p ~/android-homelab"
scp "${ENV_FILE}" "${NODE_SSH_HOST}:~/.homelab.env"
scp "${REPO_ROOT}"/scripts/termux/*.sh "${REPO_ROOT}"/scripts/termux/*.py "${NODE_SSH_HOST}:~/android-homelab/"
ssh "${NODE_SSH_HOST}" "chmod 600 ~/.homelab.env && chmod +x ~/android-homelab/*.sh ~/android-homelab/*.py && ~/android-homelab/bootstrap-termux.sh"

echo "==> 5/6 Hardening OpenSSH to key-only authentication..."
ssh "${NODE_SSH_HOST}" "grep -q '^PasswordAuthentication no' \$PREFIX/etc/ssh/sshd_config || echo 'PasswordAuthentication no' >> \$PREFIX/etc/ssh/sshd_config; sshd -t"

echo "==> 6/6 Running live audit & verifying Homelab Central..."
"${REPO_ROOT}/scripts/cli/check-node.sh"

if [ "${ENABLE_CENTRAL}" = "true" ]; then
  if curl -fsS --max-time 5 "http://${PRIMARY_HOST_IP}:8000/healthz" >/dev/null 2>&1; then
    echo ""
    echo "Homelab Central is LIVE at: http://${PRIMARY_HOST_IP}:8000"
  fi
fi

INSTALL_ALIAS="$(prompt_yn "Add 'homelab' shortcut alias to your shell rc (~/.bashrc or ~/.zshrc)?" "Y/n")"
if [ "${INSTALL_ALIAS}" = "true" ]; then
  RC_FILE="${HOME}/.bashrc"
  if [ -n "${ZSH_VERSION:-}" ] || [ "$(basename "${SHELL:-}")" = "zsh" ]; then
    RC_FILE="${HOME}/.zshrc"
  fi
  touch "${RC_FILE}"
  if ! grep -Fq "android-homelab-cli" "${RC_FILE}"; then
    cat >> "${RC_FILE}" <<EOF

# android-homelab-cli
alias homelab='${REPO_ROOT}/scripts/cli/homelab.sh'
EOF
    echo "Added 'homelab' alias to ${RC_FILE}. Run: source ${RC_FILE}"
  fi
fi

echo ""
echo "================================================================"
echo "  Setup Complete!"
echo "  Web Central : http://${PRIMARY_HOST_IP}:8000"
echo "  CLI Hub     : ${REPO_ROOT}/scripts/cli/homelab.sh help"
echo "================================================================"
