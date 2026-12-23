import assert from 'node:assert/strict';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { createServer } from '../auth-ui/node_modules/vite/dist/node/index.js';

process.env.NODE_ENV = 'test';
process.env.AUTH_PROVIDER = 'fake';
process.env.SESSION_SECRET = 'test-only-secret-for-password-login-123456789';
const root = fileURLToPath(new URL('../auth-ui/', import.meta.url));
const vite = await createServer({
  root, configFile: false, appType: 'custom',
  resolve: { alias: { '@': root + 'app' } },
  server: { middlewareMode: true, hmr: false, ws: false }, logLevel: 'error',
});
after(() => vite.close());
const { passwordSignIn } = await vite.ssrLoadModule('/app/resources/edin-password-login.server.ts');
const request = new Request('https://localhost:8443/id/login');
const user = { id: 'user-1', orgId: 'org-1', loginName: 'Player' };

function provider(settings = {}) {
  return {
    findUser: async (identifier) => ['Player', 'player@example.com'].includes(identifier) ? user : null,
    getLoginSettings: async () => ({ allowPassword: true, ...settings }),
    createSession: async (_factors, checks) => {
      assert.equal(checks.userId, user.id);
      return {
        id: 'session-1', token: 'token-1', changedAt: '2026-01-01T00:00:00Z',
        expiresAt: '2026-01-02T00:00:00Z', user: { id: user.id },
        factors: { password: { verifiedAt: '2026-01-01T00:00:00Z' } },
      };
    },
  };
}

for (const identifier of ['Player', 'player@example.com']) {
  test('password sign-in accepts ' + identifier, async () => {
    const response = await passwordSignIn(provider(), request, identifier, '12345678', {});
    assert.equal(response.status, 302);
    assert.equal(response.headers.get('location'), '/signed-in');
    assert.match(response.headers.get('set-cookie'), /sessions=/);
  });
}

test('email sign-in respects the organization setting', async () => {
  assert.equal(await passwordSignIn(provider({ disableLoginWithEmail: true }), request,
    'player@example.com', '12345678', {}), null);
  assert.equal((await passwordSignIn(provider({ disableLoginWithEmail: true }), request,
    'Player', '12345678', {})).status, 302);
});
