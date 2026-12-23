#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" != --confirm-local-reset ]]; then
  echo 'Usage: bash ops/reset-local-data.sh --confirm-local-reset' >&2
  exit 1
fi
docker compose config --quiet
docker compose exec -T caddy node /opt/edin/ops/reset-local-players.mjs
umask 077
backup=".local-backups/reset-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p .local-backups
mkdir "$backup"
docker compose exec -T db sh -ec 'pg_dump -U "$GAME_DB_USER" -Fc "$GAME_DB_NAME"' > "$backup/game.dump"
docker compose exec -T db sh -ec 'pg_dump -U zitadel -Fc zitadel' > "$backup/zitadel.dump"
docker compose exec -T db pg_restore --list < "$backup/game.dump" >/dev/null
docker compose exec -T db pg_restore --list < "$backup/zitadel.dump" >/dev/null
cp .env "$backup/.env"
cp docker-compose.yml "$backup/docker-compose.yml"
docker compose exec -T caddy tar -C / -cf - avatars bootstrap credentials writer-credentials reader-credentials signup > "$backup/local-files.tar"
tar -tf "$backup/local-files.tar" >/dev/null
echo "Verified local backup: $backup"
docker compose exec -T caddy node /opt/edin/ops/reset-local-players.mjs --execute
docker compose exec -T db sh -ec 'psql -X -v ON_ERROR_STOP=1 -U "$GAME_DB_USER" -d "$GAME_DB_NAME" -c "TRUNCATE games RESTART IDENTITY CASCADE"'
echo 'Local player accounts and game history were reset.'
