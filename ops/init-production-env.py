#!/usr/bin/env python3
"""Write the persistent Compose environment from CI secrets."""
import base64
import json
import os
import re
import sys
import tempfile
from pathlib import Path

keys = (
    "POSTGRES_USER", "POSTGRES_PASSWORD", "POSTGRES_DB", "ZITADEL_DB_PASSWORD",
    "ZITADEL_MASTERKEY", "ZITADEL_ADMIN_PASSWORD", "AUTH_UI_SESSION_SECRET", "CADDY_AUTH_SECRET",
)
app = json.loads(os.environ["APP_CREDENTIALS"])
smtp = json.loads(os.environ["SMTP_CREDENTIALS"])
if any(not isinstance(app.get(key), str) or not re.fullmatch(r"[A-Za-z0-9_.!-]+", app[key]) for key in keys):
    raise SystemExit("Missing or invalid application credentials")
if len(app["ZITADEL_MASTERKEY"]) != 32:
    raise SystemExit("ZITADEL_MASTERKEY must contain 32 characters")
if not re.fullmatch(r"[^\s@$]+@[^\s@$]+\.[^\s@$]+", smtp.get("user", "")) or not smtp.get("password"):
    raise SystemExit("Invalid SMTP credentials")
values = {key: app[key] for key in keys}
values["SMTP_USER"] = smtp["user"]
values["SMTP_PASSWORD_B64"] = base64.b64encode(smtp["password"].encode()).decode()

target = Path(sys.argv[1])
target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
existed = target.exists()
if existed:
    previous = dict(line.split("=", 1) for line in target.read_text().splitlines() if "=" in line)
    if any(previous.get(key) != values[key] for key in keys):
        raise SystemExit("Application credentials differ from the existing database environment. Rotate them explicitly before deploying.")
content = "".join(f"{key}={value}\n" for key, value in values.items())
if target.exists() and target.read_text() == content:
    print("Keeping existing production environment")
else:
    with tempfile.NamedTemporaryFile(mode="w", dir=target.parent, delete=False) as stream:
        temporary = Path(stream.name)
        stream.write(content)
    temporary.chmod(0o600)
    os.replace(temporary, target)
    print("Updated production environment" if existed else "Created production environment")
