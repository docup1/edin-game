#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
umask 077
directory="${1:-.local-backups/zitadel-$(date -u +%Y%m%dT%H%M%SZ)}"
mkdir -p "$(dirname "$directory")"
mkdir "$directory"
printf 'Creating protected backup in %s\n' "$directory"
docker compose exec -T db pg_dump -U zitadel -Fc zitadel > "$directory/zitadel.dump"
docker compose exec -T db pg_restore --list < "$directory/zitadel.dump" > /dev/null
docker compose run --rm -T --no-deps --entrypoint /bin/sh zitadel-setup \
  -ec 'tar -C / -cf - bootstrap credentials' > "$directory/credentials.tar"
tar -tf "$directory/credentials.tar" > /dev/null
cp .env docker-compose.yml "$directory/"
cp -R backend ops "$directory/"
printf 'Backup verified. Store this directory securely.\n'
