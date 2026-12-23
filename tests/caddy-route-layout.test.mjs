import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import test from 'node:test';

const root = new URL('../backend/api/', import.meta.url);
const caddyfile = await readFile(new URL('../backend/Caddyfile', import.meta.url), 'utf8');
const auth = await readFile(new URL('../backend/Caddyfile.auth', import.meta.url), 'utf8');
const api = await readFile(new URL('../API.md', import.meta.url), 'utf8');
const openapi = await readFile(new URL('../backend/docs/openapi.yaml', import.meta.url), 'utf8');

async function fragments(directory = root) {
  const entries = await readdir(directory, { withFileTypes: true });
  const nested = await Promise.all(
    entries.map((entry) => {
      const path = new URL(`${entry.name}${entry.isDirectory() ? '/' : ''}`, directory);
      return entry.isDirectory() ? fragments(path) : path.pathname.endsWith('.caddy') ? [path] : [];
    }),
  );
  return nested.flat();
}

test('each Caddy SQL route lives in one method-specific file under one domain zone', async () => {
  const files = await fragments();
  assert.equal(files.length, 25);

  const endpoints = [];
  for (const file of files) {
    const source = await readFile(file, 'utf8');
    const method = source.match(/^\s*method (GET|POST|PUT|PATCH|DELETE)\s*$/m)?.[1];
    const path = source.match(/^\s*path(?:_regexp)?\s+(.+)$/m)?.[1];
    assert.ok(method, `${file.pathname} declares exactly one HTTP method`);
    assert.ok(path, `${file.pathname} declares exactly one route matcher`);
    assert.match(file.pathname, /\/backend\/api\/(?:identity|lobby|game|profile|system|admin|docs)\/[^/]+\.[a-z]+\.caddy$/);
    endpoints.push(`${method} ${path}`);
  }
  assert.equal(new Set(endpoints).size, endpoints.length, 'method and route pairs are unique');

  for (const zone of ['lobby', 'game', 'profile', 'admin', 'docs']) {
    assert.match(caddyfile, new RegExp(`import /etc/caddy/api/${zone}/\\*\\.caddy`));
  }

  assert.match(caddyfile, /job game_timeouts \{[\s\S]*?interval 5s[\s\S]*?query "SELECT game_id AS id FROM api_process_due_game_timeouts\(\)"[\s\S]*?invalidate game id/);
  assert.doesNotMatch(caddyfile, /\/internal\/game-timeouts/);
  assert.doesNotMatch(auth, /reverse_proxy[^\n]*\/internal/);
});

test('the auth portal is the only current-user endpoint', () => {
  assert.match(api, /\/auth\/whoami/);
  assert.doesNotMatch(api, /\/api\/me(?:[`/\s]|$)/);
  assert.doesNotMatch(openapi, /^  \/api\/me:$/m);
  assert.doesNotMatch(auth, /^\s*route \/api\/me\s*\{/m);
});
