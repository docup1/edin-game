#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${EDIN_SHARED_DIR:?Set EDIN_SHARED_DIR to the persistent shared directory}"
export TARGETARCH="${TARGETARCH:-amd64}"
project="${EDIN_COMPOSE_PROJECT:-edin-game}"
compose=(docker compose --project-name "$project" --env-file "$EDIN_SHARED_DIR/.env" -f docker-compose.yml -f compose.production.yml)

"${compose[@]}" config --quiet
if [[ "${1:-}" == --app-only ]]; then
  "${compose[@]}" up -d --no-deps --force-recreate --wait --wait-timeout 240 caddy
  exit
fi
[[ -f ".build/linux-$TARGETARCH/current/.complete" ]] || { echo 'Missing application build' >&2; exit 1; }
[[ -x ".build/tools/atlas-$TARGETARCH" ]] || { echo 'Missing Atlas binary' >&2; exit 1; }

# PostgreSQL initializes only the databases and roles. Atlas owns the game schema.
"${compose[@]}" up -d --wait --wait-timeout 240 db zitadel
bash ops/apply-migrations.sh
"${compose[@]}" up -d --no-deps --force-recreate --wait --wait-timeout 240 caddy
"${compose[@]}" exec -T caddy node /opt/edin/ops/check-game-api.mjs
bash ops/check-production.sh
