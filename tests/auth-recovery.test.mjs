import assert from 'node:assert/strict';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { createServer } from '../auth-ui/node_modules/vite/dist/node/index.js';

process.env.NODE_ENV = 'test';
process.env.AUTH_PROVIDER = 'fake';
process.env.SESSION_SECRET = 'test-only-secret-for-auth-recovery-123456789';
process.env.PUBLIC_ORIGIN = 'https://game.onix.fun';
const root = fileURLToPath(new URL('../auth-ui/', import.meta.url));
const vite = await createServer({
  root, configFile: false, appType: 'custom',
  resolve: { alias: { '@': root + 'app' } },
  server: { middlewareMode: true, hmr: false, ws: false }, logLevel: 'error',
});
after(() => vite.close());
const { gameReturnUrl } = await vite.ssrLoadModule('/app/resources/edin-auth-return.server.ts');
const start = await vite.ssrLoadModule('/app/routes/edin-start.tsx');
const recover = await vite.ssrLoadModule('/app/routes/edin-auth-recovery.tsx');
const origin = 'https://game.onix.fun';

test('return destinations are limited to game pages on the trusted origin', () => {
  assert.equal(gameReturnUrl('/game/42?tab=cards', origin), origin + '/game/42?tab=cards');
  for (const value of ['https://evil.example/', '//evil.example/', '/auth/oauth2/zitadel',
    '/id/login', 'javascript:alert(1)', 'https://game.onix.fun@evil.example/']) {
    assert.equal(gameReturnUrl(value, origin), origin + '/');
  }
});

test('expired OAuth can retry once and retains the game destination', async () => {
  const first = await start.loader({ request: new Request(origin + '/id/start?redirect_url=%2Fgame%2F42') });
  assert.equal(new URL(first.headers.get('location')).pathname, '/auth/oauth2/zitadel');
  const cookie = first.headers.get('set-cookie').split(';')[0];
  const retry = await recover.loader({ request: new Request(origin + '/id/auth-recovery', { headers: { cookie } }) });
  const location = new URL(retry.headers.get('location'));
  assert.equal(location.searchParams.get('redirect_url'), origin + '/game/42');
  const retriedCookie = retry.headers.get('set-cookie').split(';')[0];
  const second = await recover.loader({ request: new Request(origin + '/id/auth-recovery', {
    headers: { cookie: retriedCookie },
  }) });
  assert.equal(second.data.retryUrl, '/id/start?redirect_url=https%3A%2F%2Fgame.onix.fun%2Fgame%2F42');
});

test('missing or tampered cookies show the recovery page', async () => {
  const result = await recover.loader({ request: new Request(origin + '/id/auth-recovery', {
    headers: { cookie: 'edin-auth-return=invalid' },
  }) });
  assert.equal(result.data.retryUrl, '/id/start?redirect_url=https%3A%2F%2Fgame.onix.fun%2F');
});
