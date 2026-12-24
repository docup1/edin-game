#!/usr/bin/env bash
# Four real browser sessions against a disposable database and loopback gateway.
# Requires Docker Compose, frontend npm dependencies and Playwright Chromium.
set -euo pipefail
cd "$(dirname "$0")/.."

probe_db="edin_mech_$(date +%s)_$$"
probe_dir="$(mktemp -d)"
probe_port="${MECHANICS_GATEWAY_PORT:-18083}"
created=0
gateway=0
cleanup() {
  if [ "$gateway" = 1 ]; then
    docker stop "$probe_db" >/dev/null 2>&1 || true
    docker container rm "$probe_db" >/dev/null 2>&1 || true
  fi
  if [ "$created" = 1 ]; then
    docker compose exec -T db sh -ec 'dropdb -U "$POSTGRES_USER" --if-exists "$1"' sh "$probe_db" >/dev/null || true
  fi
  for file in probe.Caddyfile game.json report.json; do
    if [ -f "$probe_dir/$file" ]; then unlink "$probe_dir/$file"; fi
  done
  rmdir "$probe_dir" || true
}
trap cleanup EXIT
trap 'exit 130' INT TERM

if [ "${SKIP_FRONTEND_BUILD:-0}" != 1 ]; then
  make build
fi
docker compose exec -T db sh -ec 'createdb -U "$POSTGRES_USER" -O "$GAME_DB_USER" "$1"' sh "$probe_db"
created=1
bash ops/apply-migrations.sh "$probe_db"

if [ "${RUN_SQL_TESTS:-0}" = 1 ]; then
  # The legacy smoke tests also require the demo templates.
  docker compose exec -T db sh -ec 'psql -X -v ON_ERROR_STOP=1 -q -U "$GAME_DB_USER" -d "$1"' sh "$probe_db" < tests/fixtures/demo_seed.sql
  for file in tests/*.sql; do
    echo "SQL $file"
    docker compose exec -T db sh -ec 'psql -X -v ON_ERROR_STOP=1 -q -U "$GAME_DB_USER" -d "$1"' sh "$probe_db" < "$file"
  done
fi

python3 - "$probe_dir/probe.Caddyfile" <<'PY'
from pathlib import Path
import sys
config = Path("backend/Caddyfile").read_text().split("\n:8080 {", 1)[0]
start = config.index("\tsecurity {")
end = config.index("\treactive_sql {", start)
config = config[:start] + config[end:]
config += """
http://:8080 {
  request_header X-Auth-Subject {http.request.cookie.probe_user}
  handle /auth/whoami {
    respond 200
  }
  import /etc/caddy/api/admin/catalog.get.caddy
  import /etc/caddy/api/lobby/*.caddy
  import /etc/caddy/api/game/*.caddy
  handle {
    root * /srv
    try_files {path} /index.html
    file_server
  }
}
"""
Path(sys.argv[1]).write_text(config)
PY
# This gateway trusts test cookies and is exposed only on loopback.
gateway=1
docker compose run -d --no-deps --name "$probe_db" \
  --publish "127.0.0.1:$probe_port:8080" --volume "$probe_dir/probe.Caddyfile:/tmp/probe.Caddyfile:ro" \
  --env "PROBE_DB=$probe_db" --entrypoint /bin/sh caddy -ec \
  'export DATABASE_URL="${DATABASE_URL%/*}/${PROBE_DB}?sslmode=disable"; exec /opt/edin/runtime/caddy run --config /tmp/probe.Caddyfile --adapter caddyfile' >/dev/null
export MECHANICS_GATEWAY_URL="http://127.0.0.1:$probe_port"
export MECHANICS_GAME_FILE="$probe_dir/game.json"
ready=0
for _ in $(seq 1 30); do
  if curl -fsS -H 'Cookie: probe_user=ready' "$MECHANICS_GATEWAY_URL/api/games" >/dev/null 2>&1; then ready=1; break; fi
  sleep 1
done
if [ "$ready" != 1 ]; then docker logs "$probe_db"; exit 1; fi
read -r game actor observer <<VALUES
$(python3 tests/mechanics_browser_setup.py)
VALUES
docker compose exec -T db sh -ec 'psql -X -v ON_ERROR_STOP=1 -q -U "$GAME_DB_USER" -d "$1" -v game="$2" -v actor="$3" -v observer="$4"' \
  sh "$probe_db" "$game" "$actor" "$observer" < tests/fixtures/mechanics_browser.sql
(cd frontend && node tests/mechanics-multiplayer.mjs)

# Use a fresh game so the turn start check does not depend on earlier actions.
read -r game actor observer <<VALUES
$(python3 tests/mechanics_browser_setup.py)
VALUES
docker compose exec -T db sh -ec 'psql -X -v ON_ERROR_STOP=1 -q -U "$GAME_DB_USER" -d "$1" -v game="$2" -v actor="$3"' \
  sh "$probe_db" "$game" "$observer" < tests/fixtures/automatic_turn_start.sql
(cd frontend && node tests/automatic-turn-start.mjs)

if [ "${RUN_TOOLBAR_BROWSER:-0}" = 1 ]; then
  read -r game actor observer <<VALUES
$(python3 tests/mechanics_browser_setup.py)
VALUES
  docker compose exec -T db sh -ec 'psql -X -v ON_ERROR_STOP=1 -q -U "$GAME_DB_USER" -d "$1" -v game="$2" -v actor="$3" -v observer="$4"' \
    sh "$probe_db" "$game" "$actor" "$observer" < tests/fixtures/mechanics_browser.sql
  (cd frontend && node tests/game-toolbar-browser.mjs)
fi

if [ "${RUN_FULL_BROWSER_GAME:-0}" = 1 ]; then
  (cd frontend && node tests/multiplayer-full.mjs)
fi

if [ "${RUN_MECHANICS_REPORT:-0}" = 1 ]; then
  export MECHANICS_REPORT_FILE="$probe_dir/report.json"
  cases=$(python3 tests/mechanics_report_setup.py)
  docker compose exec -T db sh -ec 'psql -X -v ON_ERROR_STOP=1 -q -U "$GAME_DB_USER" -d "$1" -v cases="$2"' \
    sh "$probe_db" "$cases" < tests/fixtures/mechanics_report.sql
  (cd frontend && node tests/mechanics-report.mjs)
fi
