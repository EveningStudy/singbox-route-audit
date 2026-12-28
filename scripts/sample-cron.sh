#!/bin/sh
# Run every minute from cron to sample sing-box Clash API connections into RAM (/tmp)
set -eu

CLASH_API="${CLASH_API:-http://127.0.0.1:9090}"
AUDIT_FILE="${AUDIT_FILE:-/tmp/singbox-route-audit.json}"
SCRIPT_DIR="${SCRIPT_DIR:-/usr/local/bin}"

export AUDIT_FILE

if curl -sf --max-time 2 "${CLASH_API}/connections" | ucode "${SCRIPT_DIR}/route-audit-sample.uc"; then
  if [ -f "${AUDIT_FILE}.tmp" ]; then
    mv -f "${AUDIT_FILE}.tmp" "${AUDIT_FILE}"
  fi
fi
