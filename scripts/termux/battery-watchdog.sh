#!/usr/bin/env bash
# ==============================================================================
# Battery & Thermal Watchdog (runs via cronie every 10 minutes on Termux)
# Logs CSV telemetry via Termux:API and sends alerts on thermal/power anomalies.
# ==============================================================================
set -euo pipefail

export PATH="/data/data/com.termux/files/usr/bin:/system/bin:${PATH}"

ENV_FILE="${HOME}/.homelab.env"
if [ -f "${ENV_FILE}" ]; then
  # shellcheck disable=SC1090
  source "${ENV_FILE}"
fi

DEVICE_MODEL="$(getprop ro.product.model 2>/dev/null | tr -d '\r' || echo 'Android Homelab')"
BATTERY_TEMP_WARN_C="${BATTERY_TEMP_WARN_C:-38}"
BATTERY_TEMP_CRIT_C="${BATTERY_TEMP_CRIT_C:-40}"
BATTERY_MIN_LEVEL_PCT="${BATTERY_MIN_LEVEL_PCT:-20}"
BATTERY_LOG_MAX_LINES="${BATTERY_LOG_MAX_LINES:-4320}"
NTFY_URL="${NTFY_URL:-}"
TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}"
TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID:-}"
ALERT_COOLDOWN_SEC=1800

LOG_DIR="${HOME}/logs"
CSV_FILE="${LOG_DIR}/battery.csv"
MOTD_FILE="${HOME}/.homelab-motd"
COOLDOWN_FILE="${LOG_DIR}/.last_alert_epoch"

mkdir -p "${LOG_DIR}"
if [ ! -f "${CSV_FILE}" ]; then
  echo "timestamp,percentage,status,temperature_c,health" > "${CSV_FILE}"
fi

if ! command -v termux-battery-status >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
  echo "[watchdog] Missing termux-battery-status or jq; skipping." >&2
  exit 0
fi

RAW_JSON="$(termux-battery-status 2>/dev/null || true)"
if [ -z "${RAW_JSON}" ]; then
  echo "[watchdog] termux-battery-status returned empty output." >&2
  exit 0
fi

PCT="$(printf '%s' "${RAW_JSON}" | jq -r '.percentage // -1')"
STATUS="$(printf '%s' "${RAW_JSON}" | jq -r '.status // "UNKNOWN"')"
TEMP_C="$(printf '%s' "${RAW_JSON}" | jq -r '.temperature // 0')"
HEALTH="$(printf '%s' "${RAW_JSON}" | jq -r '.health // "UNKNOWN"')"
NOW_ISO="$(date -Iseconds)"

echo "${NOW_ISO},${PCT},${STATUS},${TEMP_C},${HEALTH}" >> "${CSV_FILE}"

# Rotate CSV log to bound disk usage
LINE_COUNT="$(wc -l < "${CSV_FILE}")"
if [ "${LINE_COUNT}" -gt "${BATTERY_LOG_MAX_LINES}" ]; then
  TMP_FILE="${CSV_FILE}.tmp"
  {
    head -n 1 "${CSV_FILE}"
    tail -n "$((BATTERY_LOG_MAX_LINES - 1))" "${CSV_FILE}"
  } > "${TMP_FILE}"
  mv "${TMP_FILE}" "${CSV_FILE}"
fi

IS_CRIT_TEMP="$(awk -v t="${TEMP_C}" -v c="${BATTERY_TEMP_CRIT_C}" 'BEGIN { print (t >= c) ? 1 : 0 }')"
IS_WARN_TEMP="$(awk -v t="${TEMP_C}" -v w="${BATTERY_TEMP_WARN_C}" 'BEGIN { print (t >= w) ? 1 : 0 }')"
IS_LOW_BATT="$(awk -v p="${PCT}" -v m="${BATTERY_MIN_LEVEL_PCT}" 'BEGIN { print (p >= 0 && p < m) ? 1 : 0 }')"

ALERT_LEVEL=""
ALERT_MSG=""

if [ "${IS_CRIT_TEMP}" -eq 1 ]; then
  ALERT_LEVEL="CRITICAL"
  ALERT_MSG="${DEVICE_MODEL} battery temperature CRITICAL: ${TEMP_C}C (threshold ${BATTERY_TEMP_CRIT_C}C), level ${PCT}%, status ${STATUS}"
elif [ "${IS_LOW_BATT}" -eq 1 ]; then
  ALERT_LEVEL="CRITICAL"
  ALERT_MSG="${DEVICE_MODEL} battery level LOW: ${PCT}% (threshold ${BATTERY_MIN_LEVEL_PCT}%), status ${STATUS}, temp ${TEMP_C}C"
elif [ "${IS_WARN_TEMP}" -eq 1 ]; then
  ALERT_LEVEL="WARNING"
  ALERT_MSG="${DEVICE_MODEL} battery temperature WARNING: ${TEMP_C}C (threshold ${BATTERY_TEMP_WARN_C}C), level ${PCT}%, status ${STATUS}"
fi

if [ -n "${ALERT_LEVEL}" ]; then
  printf '[%s] %s (%s)\n' "${ALERT_LEVEL}" "${ALERT_MSG}" "${NOW_ISO}" > "${MOTD_FILE}"

  NOW_EPOCH="$(date +%s)"
  LAST_EPOCH=0
  if [ -f "${COOLDOWN_FILE}" ]; then
    LAST_EPOCH="$(cat "${COOLDOWN_FILE}" 2>/dev/null || echo 0)"
  fi

  if [ "$((NOW_EPOCH - LAST_EPOCH))" -ge "${ALERT_COOLDOWN_SEC}" ]; then
    if [ -n "${NTFY_URL}" ]; then
      curl -fsS -H "Title: ${DEVICE_MODEL} Homelab ${ALERT_LEVEL}" -d "${ALERT_MSG}" "${NTFY_URL}" >/dev/null 2>&1 || true
    fi
    if [ -n "${TELEGRAM_BOT_TOKEN}" ] && [ -n "${TELEGRAM_CHAT_ID}" ]; then
      curl -fsS -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
        -d "chat_id=${TELEGRAM_CHAT_ID}" \
        --data-urlencode "text=[${DEVICE_MODEL} ${ALERT_LEVEL}] ${ALERT_MSG}" >/dev/null 2>&1 || true
    fi
    echo "${NOW_EPOCH}" > "${COOLDOWN_FILE}"
  fi
else
  rm -f "${MOTD_FILE}"
fi
