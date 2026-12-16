import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const compose = await readFile(new URL('../docker-compose.yml', import.meta.url), 'utf8');
const setup = await readFile(new URL('../ops/setup-zitadel.mjs', import.meta.url), 'utf8');
const routes = await readFile(new URL('../backend/Caddyfile.zitadel', import.meta.url), 'utf8');

test('Datum receives only the login-client credential and a separate signing secret', () => {
  const service = compose.match(/\n  auth-ui:\n([\s\S]*?)(?=\n  [a-z][a-z0-9-]*:\n)/)?.[1];
  assert.ok(service);
  assert.match(service, /auth_ui_credentials:\/credentials:ro/);
  assert.doesNotMatch(service, /zitadel_bootstrap|admin\.pat/);
  assert.match(service, /SESSION_SECRET: \$\{AUTH_UI_SESSION_SECRET:-\}/);
  assert.match(service, /AUTH_PROVIDER: zitadel/);
  assert.match(service, /PUBLIC_ORIGIN: https:\/\/localhost:8443/);
});

test('the bootstrap and proxy agree on the Datum login base path', () => {
  assert.match(compose, /ZITADEL_DEFAULTINSTANCE_FEATURES_LOGINV2_BASEURI: https:\/\/localhost:8443\/id\//);
  assert.match(setup, /baseUri: 'https:\/\/localhost:8443\/id\/'/);
  assert.match(setup, /PASSWORDLESS_TYPE_NOT_ALLOWED/);
  assert.match(routes, /\/id \/id\/\* \/ui\/v2\/login \/ui\/v2\/login\/\*/);
});

test('password-only UI exposes no passkey ceremony routes', async () => {
  const routes = await readFile(new URL('../auth-ui/app/routes.ts', import.meta.url), 'utf8');
  assert.match(routes, /edin-login/);
  assert.match(routes, /edin-signup-complete/);
  assert.doesNotMatch(routes, /route\(['"](?:setup|passkeys|login\/passkey)/);
  assert.match(compose, /build: \.\/auth-ui/);
});
