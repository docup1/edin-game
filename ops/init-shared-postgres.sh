#!/bin/sh
set -eu
# Create the game database and role. Atlas applies the game schema after startup.
sh /opt/edin/create-game-database.sh
