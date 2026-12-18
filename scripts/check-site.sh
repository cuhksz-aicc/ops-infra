#!/usr/bin/env bash
# AICC site availability check (the site is campus-network only, so external
# uptime services cannot resolve it). Curl the health endpoint, require HTTP
# 200 and body "ok", then ping healthchecks.io success or /fail.
set -Eeuo pipefail

ENV_FILE="${ENV_FILE:-/etc/aicc/.env}"
DEFAULT_SITE_URL="https://aicc.cuhk.edu.cn/healthz"

if [ -f "$ENV_FILE" ]; then
  # shellcheck disable=SC1090
  set -a
  source "$ENV_FILE"
  set +a
fi
SITE_URL="${SITE_URL:-$DEFAULT_SITE_URL}"

if [ -z "${SITE_HEALTHCHECK_URL:-}" ]; then
  echo "SITE_HEALTHCHECK_URL is not set in ${ENV_FILE}" >&2
  exit 1
fi

fail() {
  curl -fsS --max-time 10 "${SITE_HEALTHCHECK_URL%/}/fail" >/dev/null 2>&1 || true
  echo "site check failed: $1" >&2
  exit 1
}

body="$(curl -fsS --max-time 10 "$SITE_URL" 2>/dev/null)" || fail "cannot fetch ${SITE_URL}"
if ! printf '%s\n' "$body" | grep -qx 'ok'; then
  fail "unexpected body from ${SITE_URL}"
fi

curl -fsS --max-time 10 "$SITE_HEALTHCHECK_URL" >/dev/null
echo "site ok: ${SITE_URL}"
