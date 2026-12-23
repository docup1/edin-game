#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${TARGETARCH:?Run make up}"
[[ -f ".build/linux-$TARGETARCH/current/.complete" ]] || { echo 'Run make build first.' >&2; exit 1; }
docker compose config --quiet
docker compose up -d --wait db zitadel
bash ops/apply-migrations.sh
# Recreate caddy to attach the newly selected release even when Compose config is unchanged.
docker compose up -d --no-deps --force-recreate --wait caddy
# Remove only the obsolete application services from the former Compose layout.
db_container=$(docker compose ps -q db)
project=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$db_container")
for service in auth-ui profile-reader profile-writer auth-ui-credentials profile-reader-setup \
  profile-writer-setup zitadel-setup zitadel-jwks db-update caddy-build frontend-build; do
  ids=$(docker ps -aq --filter "label=com.docker.compose.project=$project" --filter "label=com.docker.compose.service=$service")
  if [[ -n "$ids" ]]; then
    echo "Removing obsolete containers for $service (volumes retained)"
    docker rm -f $ids >/dev/null
  fi
done
if [[ "${WITH_MAIL:-0}" == 1 ]]; then
  docker compose --profile mail up -d mailpit
else
  docker compose --profile mail stop mailpit
fi
echo 'Game: https://localhost:8443'
