#!/bin/sh
# Единая точка входа для pipeline на pre-production сервере: развернуть релиз,
# проверить его или вернуть предыдущий. Скрипт живёт на сервере, поэтому
# pipeline не передаёт пути и URL аргументами командной строки.
set -eu

REPO_DIR="${REPO_DIR:-/srv/diary}"
BASE_URL="${BASE_URL:-http://host.docker.internal:8081}"
ENV_FILE="${DEPLOY_ENV_FILE:-deploy/.env.deploy}"

cd "$REPO_DIR"

usage() {
  echo "usage: release-tool {deploy|verify|rollback} <tag>" >&2
  exit 2
}

case "${1:-}" in
  deploy)
    tag="${2:?tag is required}"
    exec env BASE_URL="$BASE_URL" DEPLOY_ENV_FILE="$ENV_FILE" \
      IMAGE_TAG="$tag" APP_VERSION="$tag" bash scripts/deploy.sh
    ;;
  verify)
    tag="${2:?tag is required}"
    exec env BASE_URL="$BASE_URL" EXPECTED_VERSION="$tag" bash scripts/release_smoke.sh
    ;;
  rollback)
    tag="${2:?tag is required}"
    exec env BASE_URL="$BASE_URL" DEPLOY_ENV_FILE="$ENV_FILE" \
      ROLLBACK_TAG="$tag" bash scripts/rollback.sh
    ;;
  *)
    usage
    ;;
esac
