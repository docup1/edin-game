import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const read = (file) => readFile(new URL('../' + file, import.meta.url), 'utf8');
const compose = await read('docker-compose.yml');
const authSite = await read('backend/Caddyfile.zitadel');
const frontendSite = (await read('backend/Caddyfile.auth')) + (await read('backend/Caddyfile.web'));

test('only the runtime services and optional mail are defined', () => {
  const services = compose.split('\nvolumes:')[0].match(/^  [a-z][a-z0-9-]*:$/gm);
  assert.deepEqual(services, ['  caddy:', '  mailpit:', '  zitadel:', '  db:']);
  assert.doesNotMatch(compose, /^    build:/m);
  assert.match(compose, /current\/frontend:.*\/srv:ro/);
  assert.match(compose, /profiles: \[mail\]/);
  assert.match(frontendSite, /https:\/\/localhost:8443/);
  assert.match(frontendSite, /reverse_proxy 127\.0\.0\.1:3001/);
  assert.match(authSite, /reverse_proxy 127\.0\.0\.1:3000/);
  assert.match(authSite, /reverse_proxy h2c:\/\/zitadel:8081/);
});

test('one PostgreSQL server keeps the game and ZITADEL data volumes', () => {
  assert.match(compose, /ZITADEL_DATABASE_POSTGRES_DSN: .*@db:5432\/zitadel/);
  assert.match(compose, /GAME_DB_NAME: \$\{POSTGRES_DB:-edin\}/);
  assert.match(compose, /zitadel_pgdata:\/var\/lib\/postgresql\/data/);
});
