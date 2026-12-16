#!/bin/sh
set -eu
origin=${AUTH_UI_ORIGIN:-https://localhost:8443}
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT

curl -kfsS "$origin/id/login" > "$temporary/login.html"
grep -q '/id/assets/' "$temporary/login.html"
curl -ksS -D "$temporary/legacy.headers" -o /dev/null "$origin/ui/v2/login/login?authRequest=probe"
grep -qi '^location: /id/login?authRequest=probe' "$temporary/legacy.headers"
curl -kfsS "$origin/.well-known/openid-configuration" |
  python3 -c 'import json,sys; assert json.load(sys.stdin)["issuer"] == sys.argv[1]' "$origin"
docker compose --profile app exec -T auth-ui node -e \
  "fetch('http://127.0.0.1:3000/readyz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
printf '%s\n' 'Datum Auth UI smoke checks passed.'
