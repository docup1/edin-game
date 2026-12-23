#!/usr/bin/env bash
set -euo pipefail
# Check the public HTTPS path on the native proxy, including the OIDC redirect.
curl --fail --silent --show-error --resolve game.onix.fun:443:127.0.0.1 \
  https://game.onix.fun/.well-known/openid-configuration |
  python3 -c 'import json,sys; assert json.load(sys.stdin)["issuer"] == "https://game.onix.fun"'
curl --fail --silent --show-error --resolve game.onix.fun:443:127.0.0.1 \
  --dump-header - --output /dev/null https://game.onix.fun/auth/oauth2/zitadel |
  python3 -c 'import sys,urllib.parse as u; headers=sys.stdin.read().splitlines(); loc=next(h.split(":",1)[1].strip() for h in headers if h.lower().startswith("location:")); q=u.parse_qs(u.urlsplit(loc).query); assert q["redirect_uri"] == ["https://game.onix.fun/auth/oauth2/zitadel/authorization-code-callback"]'
curl --fail --silent --show-error --location --max-redirs 12 --resolve game.onix.fun:443:127.0.0.1 \
  --output /dev/null https://game.onix.fun/
echo 'Public HTTPS and OIDC login checks passed'
