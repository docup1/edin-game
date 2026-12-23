import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const read = (file) => readFile(new URL('../' + file, import.meta.url), 'utf8');
const runner = await read('ops/run-app.mjs');
const compose = await read('docker-compose.yml');
const setup = await read('ops/setup-zitadel.mjs');

test('login receives its own credentials and an unprivileged user', () => {
  assert.match(runner, /uid: 1001, gid: 1001/);
  assert.match(runner, /ZITADEL_SERVICE_USER_TOKEN: loginToken/);
  assert.match(runner, /SESSION_SECRET: process\.env\.AUTH_UI_SESSION_SECRET/);
  assert.match(runner, /PUBLIC_ORIGIN: publicOrigin/);
  assert.match(runner, /process\.env\.OIDC_ISSUER \?\? 'https:\/\/localhost:8443'/);
  assert.match(compose, /ZITADEL_DEFAULTINSTANCE_FEATURES_LOGINV2_BASEURI: https:\/\/localhost:8443\/id\//);
});

test('password-only UI exposes no passkey ceremony routes', async () => {
  const routes = await read('auth-ui/app/routes.ts');
  assert.match(routes, /edin-login/);
  assert.match(routes, /edin-signup-complete/);
  assert.doesNotMatch(routes, /route\(['"](?:setup|passkeys|login\/passkey)/);
  assert.match(setup, /PASSWORDLESS_TYPE_NOT_ALLOWED/);
});
