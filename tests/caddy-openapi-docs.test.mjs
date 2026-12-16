import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const caddyfile = await readFile(new URL('../backend/Caddyfile', import.meta.url), 'utf8');
const openapi = await readFile(new URL('../backend/api/docs/openapi.get.caddy', import.meta.url), 'utf8');
const swagger = await readFile(new URL('../backend/api/docs/swagger.get.caddy', import.meta.url), 'utf8');
const auth = await readFile(new URL('../backend/Caddyfile.auth', import.meta.url), 'utf8');

test('API docs are served by Caddy', () => {
  assert.match(caddyfile, /import \/etc\/caddy\/api\/docs\/\*\.caddy/);
  assert.match(openapi, /path \/api\/openapi\.yaml/);
  assert.match(swagger, /path \/api\/docs \/api\/docs\//);
  assert.match(openapi, /rewrite \* \/openapi\.yaml/);
  assert.match(swagger, /rewrite \* \/index\.html/);
});

test('API docs stay behind the same authenticated Caddy route', () => {
  assert.match(auth, /route \/api\/\*\s*\{[\s\S]*authorize with users/);
  assert.match(auth, /@api_docs path \/api\/openapi\.yaml \/api\/docs \/api\/docs\//);
  assert.match(auth, /reverse_proxy 127\.0\.0\.1:8080/);
});
