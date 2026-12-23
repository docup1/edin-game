import assert from 'node:assert/strict';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { createServer } from '../auth-ui/node_modules/vite/dist/node/index.js';

process.env.NODE_ENV = 'test';
process.env.AUTH_PROVIDER = 'fake';
process.env.SESSION_SECRET = 'test-only-secret-for-signup-login-123456789';
const root = fileURLToPath(new URL('../auth-ui/', import.meta.url));
const vite = await createServer({
  root, configFile: false, appType: 'custom',
  resolve: { alias: { '@': root + 'app' } },
  server: { middlewareMode: true, hmr: false, ws: false }, logLevel: 'error',
});
after(() => vite.close());
const { finishSignupLogin, signupLoginHint } =
  await vite.ssrLoadModule('/app/resources/edin-signup-login.server.ts');
const request = new Request('https://localhost:8443/id/signup/complete');
const user = { id: 'user-1', loginName: 'Player', verifiedEmail: 'player@example.com' };

test('failed automatic sign-in returns to login with a signed email hint', async () => {
  const provider = {
    getUser: async () => user,
    getLoginSettings: async () => ({ allowPassword: false }),
  };
  const response = await finishSignupLogin(provider, request, user.id, 'Player', 'secret-password',
    { requestId: 'request-123', organization: 'org-1' }, 'proof=; Max-Age=0');
  const location = new URL(response.headers.get('location'), request.url);
  assert.equal(location.pathname, '/login');
  assert.equal(location.searchParams.get('notice'), 'signup-login-failed');
  assert.equal(location.searchParams.get('requestId'), 'request-123');
  assert.equal(location.searchParams.get('organization'), 'org-1');
  assert.doesNotMatch(location.href, /secret-password|player@example/);
  const cookies = response.headers.getSetCookie();
  assert.ok(cookies.includes('proof=; Max-Age=0'));
  const hint = cookies.find((cookie) => cookie.startsWith('edin-signup-login-hint='));
  assert.ok(hint);
  assert.match(hint, /HttpOnly/i);
  assert.deepEqual(await signupLoginHint.parse(hint.split(';')[0]), { identifier: user.verifiedEmail });
});

test('provider errors after registration also allow manual sign-in', async () => {
  const response = await finishSignupLogin({
    getUser: async () => { throw new Error('unavailable'); },
  }, request, user.id, 'Player', 'secret-password', {}, 'proof=; Max-Age=0');
  assert.match(response.headers.get('location'), /notice=signup-login-failed/);
  const hint = response.headers.getSetCookie().find((cookie) => cookie.startsWith('edin-signup-login-hint='));
  assert.deepEqual(await signupLoginHint.parse(hint.split(';')[0]), { identifier: 'Player' });
});
