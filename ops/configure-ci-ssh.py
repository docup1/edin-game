#!/usr/bin/env python3
"""Configure the GitHub runner's SSH client from one JSON secret."""
import json
import os
import re
from pathlib import Path

credentials = json.loads(os.environ["SSH_CREDENTIALS"])
host, user = credentials["host"], credentials["user"]
if not re.fullmatch(r"[A-Za-z0-9._-]+", host) or not re.fullmatch(r"[A-Za-z0-9._-]+", user):
    raise SystemExit("Invalid SSH host or user")
key, known = credentials["private_key"], credentials["known_hosts"]
if "PRIVATE KEY-----" not in key or not known.strip():
    raise SystemExit("SSH key and known_hosts are required")

directory = Path.home() / ".ssh"
directory.mkdir(mode=0o700, exist_ok=True)
directory.chmod(0o700)
for name, content in (("edin_deploy", key), ("known_hosts", known)):
    target = directory / name
    fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as stream:
        stream.write(content.rstrip() + "\n")
    target.chmod(0o600)
with open(os.environ["GITHUB_ENV"], "a") as stream:
    stream.write(f"SSH_HOST={host}\nSSH_USER={user}\n")
