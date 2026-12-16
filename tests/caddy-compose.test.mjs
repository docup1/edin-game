import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const compose = await readFile(new URL('../docker-compose.yml', import.meta.url), 'utf8');
const authSite = await readFile(new URL('../backend/Caddyfile.zitadel', import.meta.url), 'utf8');
const frontendSite = await readFile(new URL('../backend/Caddyfile.auth', import.meta.url), 'utf8');

test('Caddy publishes exactly one ingress port for frontend, API, and Zitadel', () => {
  const caddy = compose.match(/\n  caddy:\n([\s\S]*?)(?=\n  [a-z][a-z0-9-]*:\n|\nvolumes:)/)?.[1];
  assert.ok(caddy, 'Compose defines the caddy service');
  const ports = caddy.match(/^\s+- "[^\n]+"$/gm) ?? [];
  assert.deepEqual(ports, ['      - "8443:8443"']);
  assert.match(frontendSite, /https:\/\/localhost:8443/);
  assert.match(frontendSite, /root \* \/srv/);
  assert.match(frontendSite, /route \/api\/\*/);
  assert.match(frontendSite, /import \/etc\/caddy\/Caddyfile\.zitadel/);
  assert.match(frontendSite, /redir .*\/oidc\/v1\/end_session/);
  assert.match(authSite, /@auth_ui path \/id \/id\/\* \/ui\/v2\/login \/ui\/v2\/login\/\*/);
  assert.match(authSite, /reverse_proxy auth-ui:3000/);
  assert.doesNotMatch(compose, /platform: linux\/amd64/);
  assert.match(compose, /image: edin-game-auth-ui:1\.7\.0-edin\.1/);
  assert.doesNotMatch(compose, /ghcr\.io\/zitadel\/zitadel-login:/);
  assert.match(authSite, /reverse_proxy h2c:\/\/zitadel:8081/);
  assert.doesNotMatch(frontendSite + authSite, /(?:game|auth)\.localhost/);
});

test('turn timeouts run as a pinned Reactive SQL job without a Compose scheduler', () => {
  assert.match(compose, /sql_version=f62a6adb4105bf2e1e84112130c0bbaea8128dee/);
  assert.doesNotMatch(compose, /^  game-turn-scheduler:/m);
});

test('one PostgreSQL server hosts separate game and ZITADEL databases', () => {
  assert.doesNotMatch(compose, /^  zitadel-db:/m);
  assert.match(compose, /ZITADEL_DATABASE_POSTGRES_DSN: .*@db:5432\/zitadel/);
  assert.match(compose, /GAME_DB_NAME: \$\{POSTGRES_DB:-edin\}/);
  assert.match(compose, /zitadel_pgdata:\/var\/lib\/postgresql\/data/);
  assert.doesNotMatch(compose, /^  edin_pgdata:/m);
});
