#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
compose=(docker compose)
if [[ -n "${EDIN_SHARED_DIR:-}" ]]; then
  compose+=(--project-name "${EDIN_COMPOSE_PROJECT:-edin-game}" --env-file "$EDIN_SHARED_DIR/.env" -f docker-compose.yml -f compose.production.yml)
fi
db_id=$("${compose[@]}" ps -q db)
[[ -n "$db_id" ]] || { echo 'Start the database first' >&2; exit 1; }
db_image=$(docker inspect --format '{{.Image}}' "$db_id")
arch=$(docker image inspect --format '{{.Architecture}}' "$db_image")
atlas="$PWD/.build/tools/atlas-$arch"
if [[ ! -x "$atlas" ]]; then
  if [[ -n "${EDIN_SHARED_DIR:-}" ]]; then
    echo 'The release is missing Atlas' >&2
    exit 1
  fi
  bash ops/install-atlas.sh "$arch"
fi
# Encode the database credentials without printing them.
# shellcheck disable=SC2016
DATABASE_URL=$("${compose[@]}" exec -T db sh -ec \
  'printf "%s\0%s\0%s" "$GAME_DB_USER" "$GAME_DB_PASSWORD" "${1:-$GAME_DB_NAME}"' sh "${1:-}" |
  python3 -c 'import sys, urllib.parse as u; a,b,c=sys.stdin.buffer.read().decode().split("\0"); print("postgres://%s:%s@127.0.0.1:5432/%s?sslmode=disable" % tuple(u.quote(x,safe="") for x in (a,b,c)))')
export DATABASE_URL
if [[ -n "${EDIN_ATLAS_BASELINE:-}" && "$EDIN_ATLAS_BASELINE" != 20261223007500 ]]; then
  echo 'Only the initial baseline may be adopted explicitly' >&2
  exit 1
fi
export ATLAS_BASELINE="${EDIN_ATLAS_BASELINE:-}"
# Atlas shares the database network namespace. No database port is published.
docker run --rm --network "container:$db_id" --env DATABASE_URL --env ATLAS_BASELINE \
  --volume "$atlas:/usr/local/bin/atlas:ro,z" --volume "$PWD/db/migrations:/migrations:ro,z" \
  --entrypoint /bin/sh "$db_image" -ec \
  'if [ -n "$ATLAS_BASELINE" ]; then
     exec /usr/local/bin/atlas migrate apply --dir file:///migrations --url "$DATABASE_URL" --skip-report --baseline "$ATLAS_BASELINE"
   fi
   exec /usr/local/bin/atlas migrate apply --dir file:///migrations --url "$DATABASE_URL" --skip-report'
