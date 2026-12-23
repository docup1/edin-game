#!/usr/bin/env python3
"""Generate a JSON secret for a new installation. Pipe to gh secret set."""
import json
import secrets

print(json.dumps({
    "POSTGRES_USER": "edin",
    "POSTGRES_PASSWORD": secrets.token_hex(24),
    "POSTGRES_DB": "edin",
    "ZITADEL_DB_PASSWORD": secrets.token_hex(24),
    "ZITADEL_MASTERKEY": secrets.token_hex(16),
    "ZITADEL_ADMIN_PASSWORD": "Aa1!" + secrets.token_hex(16),
    "AUTH_UI_SESSION_SECRET": secrets.token_hex(32),
    "CADDY_AUTH_SECRET": secrets.token_hex(32),
}, separators=(",", ":")))
