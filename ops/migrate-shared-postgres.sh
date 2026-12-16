#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
umask 077

test -f .env
game=$(docker compose ps -a -q db)
if [ -z "$game" ]; then
  echo "The old game database container is required." >&2
  exit 1
fi
project=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$game")
identity=$(docker ps -q --filter "label=com.docker.compose.project=$project" \
  --filter "label=com.docker.compose.service=zitadel-db")
if [ -z "$identity" ]; then
  echo "The running legacy zitadel-db container is required." >&2
  exit 1
fi
game_version=$(docker exec "$game" sh -ec 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -qtAX -c "SHOW server_version_num"')
identity_version=$(docker exec "$identity" sh -ec 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -qtAX -c "SHOW server_version_num"')
game_volume=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/var/lib/postgresql/data"}}{{.Name}}{{end}}{{end}}' "$game")
identity_volume=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/var/lib/postgresql/data"}}{{.Name}}{{end}}{{end}}' "$identity")
if [ "$game_version" -lt 160000 ] || [ "$game_version" -ge 170000 ] ||
   [ "$identity_version" -lt 170000 ] || [ "$identity_version" -ge 180000 ] ||
   [ "$game_volume" != "$project"_edin_pgdata ] ||
   [ "$identity_volume" != "$project"_zitadel_pgdata ]; then
  echo "Expected PostgreSQL 16 game and PostgreSQL 17 ZITADEL with the original named volumes." >&2
  exit 1
fi

directory=".local-backups/shared-postgres-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p .local-backups
mkdir "$directory"
echo "Stopping application writers. Backups: $directory"
trap 'echo "Migration interrupted. Keep the backups and original volumes; inspect the database before restarting services." >&2' EXIT
for service in caddy game-turn-scheduler auth-ui zitadel; do
  containers=$(docker ps -q --filter "label=com.docker.compose.project=$project" \
    --filter "label=com.docker.compose.service=$service")
  if [ -n "$containers" ]; then docker stop $containers >/dev/null; fi
done
docker exec "$game" sh -ec 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' > "$directory/game.dump"
docker exec "$identity" sh -ec 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' > "$directory/zitadel.dump"
docker exec -i "$game" pg_restore --list < "$directory/game.dump" >/dev/null
docker exec -i "$identity" pg_restore --list < "$directory/zitadel.dump" >/dev/null
docker exec "$game" sh -ec 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -qtAX -c "SELECT (SELECT count(*) FROM games), (SELECT count(*) FROM players), (SELECT count(*) FROM cards)"' > "$directory/game-counts.txt"
cp .env "$directory/.env"
docker compose --profile app run --rm -T --no-deps --entrypoint /bin/sh zitadel-setup \
  -ec 'tar -C / -cf - bootstrap credentials' > "$directory/credentials.tar"
tar -tf "$directory/credentials.tar" >/dev/null

docker stop "$game" "$identity" >/dev/null
docker compose up -d --no-deps --wait db
exists=$(docker compose exec -T db psql -X -U zitadel -d postgres -qtAX <<'SQL'
\getenv game_db GAME_DB_NAME
SELECT EXISTS (SELECT FROM pg_database WHERE datname = :'game_db');
SQL
)
if [ "$exists" != "f" ]; then
  echo "Target game database already exists. Refusing to overwrite it." >&2
  exit 1
fi
docker compose exec -T db sh /opt/edin/create-game-database.sh
docker compose exec -T db sh -ec 'pg_restore --exit-on-error --no-owner --no-acl -U "$GAME_DB_USER" -d "$GAME_DB_NAME"' < "$directory/game.dump"
docker compose exec -T db sh -ec 'psql -U "$GAME_DB_USER" -d "$GAME_DB_NAME" -qtAX -c "SELECT (SELECT count(*) FROM games), (SELECT count(*) FROM players), (SELECT count(*) FROM cards)"' > "$directory/restored-counts.txt"
cmp "$directory/game-counts.txt" "$directory/restored-counts.txt"
docker compose --profile app run --rm -T --no-deps db-update
trap - EXIT
echo "Migration verified. Start the stack with: docker compose --profile app up -d --remove-orphans"
