import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { generateKeyPairSync } from 'node:crypto';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';

function findHandlers(value, predicate, found = []) {
  if (!value || typeof value !== 'object') return found;
  if (predicate(value)) found.push(value);
  for (const child of Object.values(value)) findHandlers(child, predicate, found);
  return found;
}

test('Caddy relays failed OAuth callbacks to the game recovery page', async () => {
  const dir = await mkdtemp(path.join(tmpdir(), 'edin-caddy-test-'));
  try {
    const { publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
    await writeFile(path.join(dir, 'test.pem'), publicKey.export({ type: 'spki', format: 'pem' }));
    await writeFile(path.join(dir, 'zitadel-jwks.caddy'), 'jwks key test /credentials/test.pem\n');
    const arch = process.env.TARGETARCH || (process.arch === 'arm64' ? 'arm64' : 'amd64');
    for (const site of ['Caddyfile.auth', 'Caddyfile.production']) {
      const config = JSON.parse(execFileSync('docker', [
        'run', '--rm', '--entrypoint', '/opt/caddy',
        '-v', path.resolve('.build/linux-' + arch + '/current/caddy') + ':/opt/caddy:ro',
        '-v', path.resolve('backend') + ':/etc/caddy:ro',
        '-v', dir + ':/credentials:ro',
        '-e', 'EDIN_AUTH_CONFIG=' + site,
        '-e', 'OIDC_ISSUER=https://localhost:8443',
        '-e', 'OIDC_CLIENT_ID=test', '-e', 'OIDC_CLIENT_SECRET=test',
        '-e', 'CADDY_AUTH_SECRET=01234567890123456789012345678901',
        '-e', 'DATABASE_URL=postgres://test:test@localhost:5432/test',
        'postgres:17-alpine', 'adapt', '--config', '/etc/caddy/Caddyfile', '--adapter', 'caddyfile',
      ], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }));
      const servers = Object.values(config.apps.http.servers);
      const loopback = servers.find((server) => server.listen?.includes('127.0.0.1:8082'));
      assert.deepEqual(loopback?.trusted_proxies?.ranges, ['127.0.0.1/32']);
      const proxies = findHandlers(config, (item) => item.handler === 'reverse_proxy' &&
        item.upstreams?.some((upstream) => upstream.dial === '127.0.0.1:8082'));
      assert.equal(proxies.length, 1);
      const response = proxies[0].handle_response[0];
      assert.ok(response.match.status_code.includes(401));
      const redirect = findHandlers(response, (item) => item.handler === 'static_response')[0];
      assert.equal(redirect.status_code, 303);
      assert.deepEqual(redirect.headers.Location, ['/id/auth-recovery']);
    }
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});
