#!/usr/bin/env bash
# AICC deploy: read release manifest -> git pull -> compose pull -> up --wait
# -> image-ID convergence -> state record -> healthcheck ping.
# Failure notifications use an EXIT trap so explicit exits and timeouts also ping /fail.
# Usage: deploy.sh [--topology same-host|remote|local] [--dry-run]
#
# Production image selection:
# - default: svc-platform release/web-image (digest only)
# - emergency: /etc/aicc/web-image.override if present (root-owned, one line)
set -Eeuo pipefail

STATE_DIR="${STATE_DIR:-/opt/aicc/current}"
ENV_FILE="${ENV_FILE:-/etc/aicc/.env}"
LOCK_FILE="${LOCK_FILE:-/opt/aicc/deploy.lock}"
DRY_RUN=0
TOPOLOGY_OVERRIDE=""

notify_fail() {
  if [ -n "${HEALTHCHECK_URL:-}" ]; then
    curl -fsS --max-time 10 "${HEALTHCHECK_URL%/}/fail" >/dev/null 2>&1 || true
  fi
}

on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    notify_fail
  fi
}
trap on_exit EXIT

while [ "$#" -gt 0 ]; do
  case "$1" in
    --topology) TOPOLOGY_OVERRIDE="${2:-}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

TOPOLOGY="${TOPOLOGY_OVERRIDE:-${TOPOLOGY:-same-host}}"
RELEASE_MANIFEST_URL="${RELEASE_MANIFEST_URL:-https://raw.githubusercontent.com/cuhksz-aicc/svc-platform/main/release/web-image}"
RELEASE_IMAGE_OVERRIDE_FILE="${RELEASE_IMAGE_OVERRIDE_FILE:-/etc/aicc/web-image.override}"
DEPLOY_STATE_DIR="${DEPLOY_STATE_DIR:-/opt/aicc/state}"
CURRENT_IMAGE_FILE="${DEPLOY_STATE_DIR}/web-image.current"
PREVIOUS_IMAGE_FILE="${DEPLOY_STATE_DIR}/web-image.previous"

validate_image_ref() {
  local ref="${1:-}"
  if [[ ! "$ref" =~ ^ghcr\.io/cuhksz-aicc/svc-platform-web@sha256:[0-9a-f]{64}$ ]]; then
    echo "invalid release image reference" >&2
    return 1
  fi
}

read_release_image() {
  local raw

  if [ -e "$RELEASE_IMAGE_OVERRIDE_FILE" ]; then
    if [ ! -f "$RELEASE_IMAGE_OVERRIDE_FILE" ]; then
      echo "release override is not a regular file: ${RELEASE_IMAGE_OVERRIDE_FILE}" >&2
      return 1
    fi
    raw="$(<"$RELEASE_IMAGE_OVERRIDE_FILE")"
    echo "using host release override: ${RELEASE_IMAGE_OVERRIDE_FILE}" >&2
  else
    if ! raw="$(curl -fsS --max-time 30 -H 'Cache-Control: no-cache' "$RELEASE_MANIFEST_URL")"; then
      echo "cannot read release manifest: ${RELEASE_MANIFEST_URL}" >&2
      return 1
    fi
    echo "using release manifest: ${RELEASE_MANIFEST_URL}" >&2
  fi

  raw="${raw//$'\r'/}"
  if [ -z "$raw" ] || [[ "$raw" == *$'\n'* ]]; then
    echo "release image must be a single non-empty line" >&2
    return 1
  fi
  validate_image_ref "$raw" || return 1
  printf '%s' "$raw"
}

case "$TOPOLOGY" in
  same-host) COMPOSE_FILES=(-f compose.yaml -f compose.gateway.yaml) ;;
  remote)    COMPOSE_FILES=(-f compose.yaml -f compose.remote.yaml) ;;
  local)     COMPOSE_FILES=(-f compose.yaml -f compose.local.yaml) ;;
  *) echo "unknown TOPOLOGY=${TOPOLOGY}" >&2; exit 2 ;;
esac

if [ "$DRY_RUN" = "1" ]; then
  echo "TOPOLOGY=${TOPOLOGY}"
  echo "COMPOSE_FILES=${COMPOSE_FILES[*]}"
  echo "WEB_PORT=${WEB_PORT:-18081}"
  echo "STATE_DIR=${STATE_DIR}"
  echo "RELEASE_MANIFEST_URL=${RELEASE_MANIFEST_URL}"
  echo "RELEASE_IMAGE_OVERRIDE_FILE=${RELEASE_IMAGE_OVERRIDE_FILE}"
  echo "DEPLOY_STATE_DIR=${DEPLOY_STATE_DIR}"
  exit 0
fi

exec 9>"$LOCK_FILE"
flock -n 9 || { echo "another deploy is running"; exit 0; }

if ! desired="$(read_release_image)"; then
  exit 1
fi

install -d -m 0755 "$DEPLOY_STATE_DIR"

timeout 120 git -C "$STATE_DIR" pull --ff-only

cd "$STATE_DIR"

export AICC_WEB_IMAGE="$desired"

configured="$(docker compose "${COMPOSE_FILES[@]}" config --images | head -n1)"
if [ "$configured" != "$desired" ]; then
  echo "compose image mismatch: desired=${desired} configured=${configured}" >&2
  exit 1
fi

timeout 300 docker compose "${COMPOSE_FILES[@]}" pull --quiet
timeout 240 docker compose "${COMPOSE_FILES[@]}" up -d --wait --wait-timeout 120 --remove-orphans

container="$(docker compose "${COMPOSE_FILES[@]}" ps -q web)"
if [ -z "$container" ]; then
  echo "web container not found after compose up" >&2
  exit 1
fi

running_id="$(docker inspect --format '{{.Image}}' "$container")"
desired_id="$(docker image inspect --format '{{.Id}}' "$desired")"

if [ "$running_id" != "$desired_id" ]; then
  echo "image not converged: desired=${desired} desired_id=${desired_id} running_id=${running_id}" >&2
  exit 1
fi

if [ -s "$CURRENT_IMAGE_FILE" ]; then
  current_recorded="$(<"$CURRENT_IMAGE_FILE")"
else
  current_recorded=""
fi

if [ -n "$current_recorded" ] && [ "$current_recorded" != "$desired" ]; then
  printf '%s\n' "$current_recorded" > "${PREVIOUS_IMAGE_FILE}.tmp"
  mv "${PREVIOUS_IMAGE_FILE}.tmp" "$PREVIOUS_IMAGE_FILE"
fi

printf '%s\n' "$desired" > "${CURRENT_IMAGE_FILE}.tmp"
mv "${CURRENT_IMAGE_FILE}.tmp" "$CURRENT_IMAGE_FILE"

if [ -n "${HEALTHCHECK_URL:-}" ]; then
  curl -fsS --max-time 10 "$HEALTHCHECK_URL" >/dev/null
fi

echo "deployed ${desired} (image_id ${desired_id})"
