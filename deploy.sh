#!/usr/bin/env bash
# AICC deploy: git pull -> compose pull -> up --wait -> digest convergence -> healthcheck ping.
# Failure notifications use an EXIT trap so explicit exits and timeouts also ping /fail.
# Usage: deploy.sh [--topology same-host|remote|local] [--dry-run]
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
  exit 0
fi

exec 9>"$LOCK_FILE"
flock -n 9 || { echo "another deploy is running"; exit 0; }

timeout 120 git -C "$STATE_DIR" pull --ff-only

cd "$STATE_DIR"

timeout 300 docker compose "${COMPOSE_FILES[@]}" pull --quiet
timeout 240 docker compose "${COMPOSE_FILES[@]}" up -d --wait --wait-timeout 120 --remove-orphans

container="$(docker compose "${COMPOSE_FILES[@]}" ps -q web)"
running="$(docker inspect --format '{{.Config.Image}}' "$container")"
desired="$(docker compose "${COMPOSE_FILES[@]}" config --images | head -n1)"

if [ "$running" != "$desired" ]; then
  echo "digest not converged: desired=${desired} running=${running}" >&2
  exit 1
fi

if [ -n "${HEALTHCHECK_URL:-}" ]; then
  curl -fsS --max-time 10 "$HEALTHCHECK_URL" >/dev/null
fi

echo "deployed ${desired}"
