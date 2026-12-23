#!/usr/bin/env bash
# Run HTTP games against a disposable database and a loopback-only gateway.
set -euo pipefail
cd "$(dirname "$0")/.."

probe_db="edin_probe_$(date +%s)_$$"
probe_dir="$(mktemp -d)"
probe_port="${TEST_GATEWAY_PORT:-18080}"
database_created=0
gateway_created=0
cleanup() {
  if [ "$gateway_created" = 1 ]; then docker rm -f "$probe_db" >/dev/null 2>&1 || true; fi
  if [ "$database_created" = 1 ]; then
    docker compose exec -T db sh -ec 'dropdb -U "$POSTGRES_USER" --if-exists "$1"' sh "$probe_db" >/dev/null || true
  fi
  rm -rf "$probe_dir"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

docker compose exec -T db sh -ec 'createdb -U "$POSTGRES_USER" -O "$GAME_DB_USER" "$1"' sh "$probe_db"
database_created=1
docker compose exec -T db sh -ec '
  psql -X -v ON_ERROR_STOP=1 -q -U "$GAME_DB_USER" -d "$1" -f /opt/edin/init.sql
  for file in 09_mechanics_schema 10_mechanic_seed 11_starter_catalog 20_functions_game \
    21_functions_lobby 22_functions_admin 23_gateway_lobby 24_gateway_game 25_gateway_admin \
    26_game_turn_timeout 27_profile_games 28_game_mechanics; do
    psql -X -v ON_ERROR_STOP=1 -q -U "$GAME_DB_USER" -d "$1" -f "/opt/edin/db/$file.sql"
  done
' sh "$probe_db"

python3 - "$probe_dir/probe.Caddyfile" <<'PY'
from pathlib import Path
import sys
config = Path("backend/Caddyfile").read_text().split("\n:8080 {", 1)[0]
start = config.index("\tsecurity {")
end = config.index("\treactive_sql {", start)
config = config[:start] + config[end:]
config += """
http://:8080 {
  import /etc/caddy/api/lobby/*.caddy
  import /etc/caddy/api/game/*.caddy
  handle {
    respond 404
  }
}
"""
Path(sys.argv[1]).write_text(config)
PY
docker compose --profile app run -d --no-deps --name "$probe_db" \
  --publish "127.0.0.1:$probe_port:8080" --volume "$probe_dir/probe.Caddyfile:/tmp/probe.Caddyfile:ro" \
  --env "PROBE_DB=$probe_db" --entrypoint /bin/sh caddy -ec \
  'export DATABASE_URL="${DATABASE_URL%/*}/${PROBE_DB}?sslmode=disable"; exec /release/caddy run --config /tmp/probe.Caddyfile --adapter caddyfile' >/dev/null
gateway_created=1
ready=0
for _ in $(seq 1 30); do
  if curl -fsS -H 'X-Auth-Subject: readiness' "http://127.0.0.1:$probe_port/api/games" >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 1
done
if [ "$ready" != 1 ]; then docker logs "$probe_db"; exit 1; fi
TEST_GATEWAY_URL="http://127.0.0.1:$probe_port" python3 tests/multiplayer_http.py
