#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
arch=${TARGETARCH:-amd64}
atlas="$PWD/.build/tools/atlas-$arch"
[[ -x "$atlas" ]] || { echo 'Install Atlas with ops/install-atlas.sh first' >&2; exit 1; }
name="edin-atlas-test-$$"
cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; }
trap cleanup EXIT
docker run -d --rm --name "$name" -e POSTGRES_PASSWORD=atlas_test postgres:17-alpine >/dev/null
for _ in $(seq 1 60); do
  if docker exec "$name" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$name" psql -U postgres -v ON_ERROR_STOP=1 \
  -c "CREATE ROLE edin LOGIN PASSWORD 'atlas_test'" -c 'CREATE DATABASE edin OWNER edin' >/dev/null
apply() {
  docker run --rm --network "container:$name" \
    -v "$atlas:/usr/local/bin/atlas:ro,z" -v "$PWD/db/migrations:/migrations:ro,z" \
    --entrypoint /usr/local/bin/atlas postgres:17-alpine migrate apply \
    --dir file:///migrations --url 'postgres://edin:atlas_test@127.0.0.1:5432/edin?sslmode=disable' --skip-report
}
apply >/dev/null
apply >/dev/null
docker exec "$name" psql -U edin -d edin -v ON_ERROR_STOP=1 -qtAX \
  -c "SELECT fn_profile_summary('00000000-0000-0000-0000-000000000000'::uuid)" | grep -q '"total": 0'
echo 'Atlas migrations applied and verified twice'
