#!/bin/sh
set -eu
if [ -e .env ]; then
  if ! grep -q '^AUTH_UI_SESSION_SECRET=.' .env; then
    umask 077
    printf '\nAUTH_UI_SESSION_SECRET=%s\n' "$(openssl rand -hex 32)" >> .env
    printf '%s\n' 'Added the Auth UI session secret to .env.'
  else
    printf '%s\n' '.env already exists; keeping its values.'
  fi
  exit 0
fi
umask 077
{
  printf '%s\n' 'POSTGRES_USER=edin' 'POSTGRES_PASSWORD=edin' 'POSTGRES_DB=edin' 'POSTGRES_PORT=5433'
  printf 'ZITADEL_DB_PASSWORD=%s\n' "$(openssl rand -hex 24)"
  printf 'ZITADEL_MASTERKEY=%s\n' "$(openssl rand -hex 16)"
  printf 'AUTH_UI_SESSION_SECRET=%s\n' "$(openssl rand -hex 32)"
  printf 'ZITADEL_ADMIN_PASSWORD=Aa1!%s\n' "$(openssl rand -hex 16)"
  printf 'CADDY_AUTH_SECRET=%s\n' "$(openssl rand -hex 32)"
} > .env
printf '%s\n' 'Created .env with local development credentials.'
