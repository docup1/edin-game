#!/bin/sh
set -eu

sh /opt/edin/create-game-database.sh
for file in /opt/edin/init.sql \
  /opt/edin/db/09_mechanics_schema.sql /opt/edin/db/10_mechanic_seed.sql /opt/edin/db/11_starter_catalog.sql \
  /opt/edin/db/20_functions_game.sql /opt/edin/db/21_functions_lobby.sql \
  /opt/edin/db/22_functions_admin.sql /opt/edin/db/23_gateway_lobby.sql \
  /opt/edin/db/24_gateway_game.sql /opt/edin/db/25_gateway_admin.sql \
  /opt/edin/db/26_game_turn_timeout.sql /opt/edin/db/27_profile_games.sql /opt/edin/db/28_game_mechanics.sql \
  /opt/edin/db/90_demo_seed.sql; do
  psql -X -v ON_ERROR_STOP=1 -U "$GAME_DB_USER" -d "$GAME_DB_NAME" -f "$file"
done
