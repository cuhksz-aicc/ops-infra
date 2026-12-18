#!/usr/bin/env bash
# AICC disk usage check: ping healthchecks.io success or /fail.
# Reads DISK_HEALTHCHECK_URL (required) and DISK_THRESHOLD (default 80)
# from ENV_FILE, usually /etc/aicc/.env.
set -Eeuo pipefail

ENV_FILE="${ENV_FILE:-/etc/aicc/.env}"
THRESHOLD=80
MOUNT="/"

if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi
THRESHOLD="${DISK_THRESHOLD:-$THRESHOLD}"

usage="$(df -P "$MOUNT" | awk 'NR==2 {gsub(/%/, "", $5); print $5}')"
if ! [[ "$usage" =~ ^[0-9]+$ ]]; then
  echo "cannot read disk usage for ${MOUNT}" >&2
  exit 1
fi
if ! [[ "$THRESHOLD" =~ ^[0-9]+$ ]]; then
  echo "DISK_THRESHOLD must be an integer: ${THRESHOLD}" >&2
  exit 1
fi
if [ -z "${DISK_HEALTHCHECK_URL:-}" ]; then
  echo "DISK_HEALTHCHECK_URL is not set in ${ENV_FILE}" >&2
  exit 1
fi

if [ "$usage" -ge "$THRESHOLD" ]; then
  curl -fsS --max-time 10 "${DISK_HEALTHCHECK_URL%/}/fail" >/dev/null || true
  echo "disk usage ${usage}% >= ${THRESHOLD}% on ${MOUNT}; pinged /fail" >&2
  exit 1
fi

curl -fsS --max-time 10 "$DISK_HEALTHCHECK_URL" >/dev/null
echo "disk usage ${usage}% < ${THRESHOLD}% on ${MOUNT}; pinged ok"
