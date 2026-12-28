#!/usr/bin/env bash
# ==============================================================================
# Automated One-Time USB Provisioning for Android Homelab (Linux / macOS)
# Downloads matching official GitHub Termux APKs (optional), disables Android
# 12+ Phantom Process Killer, grants SYSTEM_ALERT_WINDOW + Doze whitelist,
# installs APKs via --no-streaming, and optionally launches scrcpy.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOWNLOAD_APKS=false
APK_DIR=""
APK_PATTERN="*termux*.apk"
BYPASS_PLAY_PROTECT=false
LAUNCH_SCRCPY=false
SKIP_PHANTOM_FIX=false

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --download-apks         Download matching latest GitHub Releases APKs into ./downloads/
  --apk-dir <dir>         Install Termux APKs from an existing local folder
  --bypass-play-protect   Set verifier_verify_adb_installs=0 to avoid Termux:Boot false positives
  --launch-scrcpy         Launch scrcpy --turn-screen-off --stay-awake after provisioning
  --skip-phantom-fix      Skip Android 12+ Phantom Process Killer configuration
  -h, --help              Show this help message
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --download-apks) DOWNLOAD_APKS=true ;;
    --apk-dir) APK_DIR="${2:-}"; shift ;;
    --bypass-play-protect) BYPASS_PLAY_PROTECT=true ;;
    --launch-scrcpy) LAUNCH_SCRCPY=true ;;
    --skip-phantom-fix) SKIP_PHANTOM_FIX=true ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Error: required command '$1' not found on PATH." >&2
    exit 1
  fi
}

download_github_apk() {
  local repo="$1"
  local arch_regex="$2"
  local dest_dir="$3"
  need_cmd curl
  need_cmd python3

  local info url name
  info="$(curl -fsSL -H "User-Agent: android-homelab-provisioner" "https://api.github.com/repos/${repo}/releases/latest" | python3 -c '
import json, re, sys
data = json.load(sys.stdin)
pat = re.compile(sys.argv[1])
assets = [a for a in data.get("assets", []) if a["name"].endswith(".apk")]
match = next((a for a in assets if pat.search(a["name"])), assets[0] if assets else None)
if not match:
    sys.exit(1)
print(match["name"])
print(match["browser_download_url"])
' "${arch_regex}")"

  name="$(printf '%s\n' "${info}" | sed -n '1p')"
  url="$(printf '%s\n' "${info}" | sed -n '2p')"
  local out_path="${dest_dir}/${name}"
  if [ -f "${out_path}" ]; then
    echo "  Already downloaded: ${name}"
  else
    echo "  Downloading ${name}..."
    curl -fsSL -o "${out_path}" "${url}"
  fi
}

echo "==> Checking required tools..."
need_cmd adb
if [ "${LAUNCH_SCRCPY}" = "true" ]; then
  need_cmd scrcpy
fi

echo "==> Checking connected ADB device..."
if ! adb devices | grep -Eq $'\tdevice$'; then
  echo "Error: No authorized Android device found. Connect via USB-C and authorize USB Debugging." >&2
  exit 1
fi

MODEL="$(adb shell getprop ro.product.model | tr -d '\r')"
ANDROID_VER="$(adb shell getprop ro.build.version.release | tr -d '\r')"
echo "Connected: ${MODEL} (Android ${ANDROID_VER})"

if [ "${DOWNLOAD_APKS}" = "true" ]; then
  APK_DIR="${REPO_ROOT}/downloads"
  mkdir -p "${APK_DIR}"
  echo "==> Downloading official GitHub Termux APKs into '${APK_DIR}'..."
  ABI="$(adb shell getprop ro.product.cpu.abi | tr -d '\r')"
  ARCH_REGEX="universal"
  if [[ "${ABI}" == *arm64* ]]; then
    ARCH_REGEX="arm64-v8a|universal"
  fi
  download_github_apk "termux/termux-app" "${ARCH_REGEX}" "${APK_DIR}"
  download_github_apk "termux/termux-boot" "apk" "${APK_DIR}"
  download_github_apk "termux/termux-api" "apk" "${APK_DIR}"
fi

if [ "${SKIP_PHANTOM_FIX}" = "false" ]; then
  echo "==> Disabling Android 12+ Phantom Process Killer..."
  adb shell "/system/bin/device_config set_sync_disabled_for_tests persistent"
  adb shell "/system/bin/device_config put activity_manager max_phantom_processes 2147483647"
  adb shell "settings put global settings_enable_monitor_phantom_procs false"
  MAX_PROCS="$(adb shell "/system/bin/device_config get activity_manager max_phantom_processes" | tr -d '\r')"
  echo "Verified max_phantom_processes = ${MAX_PROCS}"
fi

if [ "${BYPASS_PLAY_PROTECT}" = "true" ]; then
  echo "==> Disabling ADB package verification for Termux:Boot install..."
  adb shell "settings put global verifier_verify_adb_installs 0"
fi

if [ -n "${APK_DIR}" ]; then
  if [ ! -d "${APK_DIR}" ]; then
    echo "Error: APK directory '${APK_DIR}' does not exist." >&2
    exit 1
  fi
  echo "==> Installing Termux APKs via --no-streaming (base app first)..."
  # Install base Termux APK first, then add-ons
  mapfile -t BASE_APKS < <(find "${APK_DIR}" -maxdepth 1 -type f \( -iname 'com.termux_*.apk' -o -iname 'termux-app*.apk' \) | sort)
  mapfile -t OTHER_APKS < <(find "${APK_DIR}" -maxdepth 1 -type f -iname "${APK_PATTERN}" ! -iname 'com.termux_*.apk' ! -iname 'termux-app*.apk' | sort)
  for apk in "${BASE_APKS[@]}" "${OTHER_APKS[@]}"; do
    [ -z "${apk}" ] && continue
    echo "  Installing $(basename "${apk}")..."
    adb install -r --no-streaming "${apk}"
  done
fi

echo "==> Whitelisting Termux & Tailscale packages from Android Doze..."
for pkg in com.termux com.termux.boot com.termux.api com.tailscale.ipn; do
  if adb shell "pm list packages ${pkg}" | grep -q "${pkg}"; then
    adb shell "dumpsys deviceidle whitelist +${pkg}" >/dev/null
    echo "  Whitelisted: ${pkg}"
  else
    echo "  [skip] Not installed yet: ${pkg}"
  fi
done

echo "==> Granting SYSTEM_ALERT_WINDOW (Appear on top) for Android 12+ Termux:Boot..."
for pkg in com.termux com.termux.boot; do
  if adb shell "pm list packages ${pkg}" | grep -q "${pkg}"; then
    adb shell "appops set ${pkg} SYSTEM_ALERT_WINDOW allow"
    echo "  Allowed Appear on top: ${pkg}"
  fi
done

echo "==> USB provisioning complete!"
echo "Next: open Termux:Boot once, set Battery -> Unrestricted, then run 'pkg install openssh && passwd && whoami && sshd' in Termux."

if [ "${LAUNCH_SCRCPY}" = "true" ]; then
  echo "==> Launching scrcpy with display turned off..."
  scrcpy --turn-screen-off --stay-awake --window-title "Android Homelab (${MODEL})"
fi
