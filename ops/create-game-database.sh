#!/bin/sh
set -eu

: "$POSTGRES_USER" "$GAME_DB_USER" "$GAME_DB_PASSWORD" "$GAME_DB_NAME"

if [ "$GAME_DB_USER" = "$POSTGRES_USER" ] ||
   [ "$GAME_DB_NAME" = "zitadel" ] ||
   [ "$GAME_DB_NAME" = "postgres" ] ||
   [ "$GAME_DB_NAME" = "template0" ] ||
   [ "$GAME_DB_NAME" = "template1" ]; then
  echo "Game database and role must be separate from the ZITADEL cluster administrator." >&2
  exit 1
fi

psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d postgres <<'SQL'
\getenv game_user GAME_DB_USER
\getenv game_password GAME_DB_PASSWORD
\getenv game_db GAME_DB_NAME
SELECT format('CREATE ROLE %I LOGIN PASSWORD %L', :'game_user', :'game_password')
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'game_user')
\gexec
SELECT format('CREATE DATABASE %I OWNER %I', :'game_db', :'game_user')
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'game_db')
\gexec
REVOKE CONNECT ON DATABASE zitadel FROM PUBLIC;
SELECT format('REVOKE CONNECT ON DATABASE %I FROM PUBLIC', :'game_db')
\gexec
SQL
