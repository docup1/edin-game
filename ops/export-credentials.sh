#!/usr/bin/env bash
# Export existing named volumes without exposing their contents in logs.
set -euo pipefail
db_container=$(docker compose ps -a -q db)
[[ -n "$db_container" ]] || { echo 'Database container not found.' >&2; exit 1; }
project=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$db_container")
for volume in zitadel_bootstrap oidc_credentials; do
  docker volume inspect "${project}_$volume" >/dev/null
done
docker run --rm --network none \
  --mount "type=volume,source=${project}_zitadel_bootstrap,target=/bootstrap,readonly" \
  --mount "type=volume,source=${project}_oidc_credentials,target=/credentials,readonly" \
  postgres:17-alpine tar -C / -cf - bootstrap credentials
