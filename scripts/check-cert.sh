#!/usr/bin/env bash
# AICC TLS certificate expiry check: read the certificate presented for
# CERT_HOST:CERT_PORT with SNI, compare its notAfter with today, then ping
# healthchecks.io success or /fail.
set -Eeuo pipefail

ENV_FILE="${ENV_FILE:-/etc/aicc/.env}"
DEFAULT_HOST="aicc.cuhk.edu.cn"
DEFAULT_PORT="443"
DEFAULT_MIN_DAYS="14"

if [ -f "$ENV_FILE" ]; then
  # shellcheck disable=SC1090
  set -a
  source "$ENV_FILE"
  set +a
fi
HOST="${CERT_HOST:-$DEFAULT_HOST}"
PORT="${CERT_PORT:-$DEFAULT_PORT}"
MIN_DAYS="${CERT_MIN_DAYS:-$DEFAULT_MIN_DAYS}"

if [ -z "${CERT_HEALTHCHECK_URL:-}" ]; then
  echo "CERT_HEALTHCHECK_URL is not set in ${ENV_FILE}" >&2
  exit 1
fi
if ! [[ "$MIN_DAYS" =~ ^[0-9]+$ ]]; then
  echo "CERT_MIN_DAYS must be an integer: ${MIN_DAYS}" >&2
  exit 1
fi

fail() {
  curl -fsS --max-time 10 "${CERT_HEALTHCHECK_URL%/}/fail" >/dev/null 2>&1 || true
  echo "certificate check failed: $1" >&2
  exit 1
}

enddate="$(timeout 10 openssl s_client -servername "$HOST" -connect "${HOST}:${PORT}" </dev/null 2>/dev/null \
  | openssl x509 -noout -enddate 2>/dev/null)" || fail "cannot read certificate for ${HOST}:${PORT}"
enddate="${enddate#notAfter=}"
end_epoch="$(date -d "$enddate" +%s 2>/dev/null)" || fail "cannot parse certificate end date: ${enddate}"
now_epoch="$(date +%s)"
days_left=$(( (end_epoch - now_epoch) / 86400 ))

if [ "$days_left" -lt "$MIN_DAYS" ]; then
  fail "certificate for ${HOST} expires in ${days_left} days (threshold ${MIN_DAYS})"
fi

curl -fsS --max-time 10 "$CERT_HEALTHCHECK_URL" >/dev/null
echo "certificate for ${HOST} valid for ${days_left} days; pinged ok"
