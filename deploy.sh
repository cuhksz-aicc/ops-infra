#!/usr/bin/env bash
# AICC deploy: git pull -> compose pull -> up --wait -> digest convergence -> healthcheck ping.
set -Eeuo pipefail

STATE_DIR="${STATE_DIR:-/opt/aicc/current}"
ENV_FILE="${ENV_FILE:-/etc/aicc/.env}"
LOCK_FILE="${LOCK_FILE:-/opt/aicc/deploy.lock}"

# shellcheck disable=SC1090
set -a
source "$ENV_FILE"
set +a

notify_fail() {
  if [ -n "${HEALTHCHECK_URL:-}" ]; then
    curl -fsS --max-time 10 "${HEALTHCHECK_URL%/}/fail" >/dev/null 2>&1 || true
  fi
}
trap notify_fail ERR

exec 9>"$LOCK_FILE"
flock -n 9 || { echo "another deploy is running"; exit 0; }

git -C "$STATE_DIR" pull --ff-only

cd "$STATE_DIR"

case "${TOPOLOGY:-same-host}" in
  same-host) COMPOSE_FILES=(-f compose.yaml -f compose.gateway.yaml) ;;
  remote)    COMPOSE_FILES=(-f compose.yaml -f compose.remote.yaml) ;;
  local)     COMPOSE_FILES=(-f compose.yaml -f compose.local.yaml) ;;
  *) echo "unknown TOPOLOGY=${TOPOLOGY}" >&2; exit 2 ;;
esac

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
