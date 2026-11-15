#!/usr/bin/env bash
set -eu

BASE_URL="${BASE_URL:?Set BASE_URL}"
EXPECTED_VERSION="${EXPECTED_VERSION:?Set EXPECTED_VERSION}"

get_json() {
  curl --fail --silent --show-error --retry 3 --connect-timeout 5 --max-time 15 "$1"
}

health="$(get_json "${BASE_URL%/}/health")"
python3 -c 'import json, sys; data=json.loads(sys.argv[1]); assert data.get("status") == "ok", data' "$health"

version="$(get_json "${BASE_URL%/}/version")"
python3 -c 'import json, sys; data=json.loads(sys.argv[1]); assert data.get("status") == "ok", data; assert data.get("version") == sys.argv[2], data' "$version" "$EXPECTED_VERSION"

curl --fail --silent --show-error --retry 3 --connect-timeout 5 --max-time 15 \
  "${BASE_URL%/}/register" | grep -q '<form'

printf 'Release smoke checks passed for %s\n' "$EXPECTED_VERSION"
