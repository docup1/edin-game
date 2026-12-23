// Run against the local stack with Mailpit enabled.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { webkit } from '../frontend/node_modules/playwright/index.mjs';

const origin = process.env.AUTH_UI_ORIGIN ?? 'https://localhost:8443';
const mailpit = process.env.MAILPIT_ORIGIN ?? 'http://localhost:8025';
const accounts = [];
const browser = await webkit.launch();
const context = await browser.newContext({ ignoreHTTPSErrors: true });
const page = await context.newPage();
page.setDefaultTimeout(30000);

async function verificationLink(email) {
  for (let attempt = 0; attempt < 60; attempt++) {
    const list = await (await fetch(mailpit + '/api/v1/messages?limit=100')).json();
    const message = list.messages?.find((item) => item.To?.some((to) => to.Address === email));
    if (message) {
      const body = await (await fetch(mailpit + '/api/v1/message/' + message.ID)).json();
      const text = (body.Text ?? '') + '\n' + (body.HTML ?? '').replaceAll('&amp;', '&');
      const link = text.match(/https?:\/\/[^\s"'<>]+\/id\/signup\/complete\?[^\s"'<>]+/);
      if (link) {
        const url = new URL(link[0]);
        assert.equal(url.origin, origin);
        return url;
      }
    }
    await new Promise((resolve) => setTimeout(resolve, 1000));
  }
  throw new Error('Verification email did not arrive');
}

async function register(direct) {
  const suffix = randomBytes(6).toString('hex');
  const email = 'edin-autologin-' + suffix + '@example.com';
  const nickname = 'Auto' + suffix;
  const password = 'Aa1!' + randomBytes(20).toString('hex');
  const account = { email };
  accounts.push(account);
  if (direct) {
    await page.goto(origin + '/id/signup');
  } else {
    await page.goto(origin + '/');
    await page.getByRole('link', { name: 'Создать аккаунт' }).click();
  }
  await page.getByRole('textbox', { name: 'Email', exact: true }).fill(email);
  await page.getByRole('button', { name: 'Отправить письмо' }).click();
  await page.getByRole('heading', { name: 'Проверьте почту' }).waitFor();
  const link = await verificationLink(email);
  account.id = link.searchParams.get('userId');
  assert.match(account.id ?? '', /^[a-zA-Z0-9_-]+$/);
  await page.goto(link.href);
  await page.getByRole('textbox', { name: 'Игровой ник' }).fill(nickname);
  await page.getByLabel('Новый пароль', { exact: true }).fill(password);
  await page.getByLabel('Повторите пароль').fill(password);
  await page.getByRole('button', { name: 'Установить пароль' }).click();
  await page.waitForURL((url) => url.origin === origin && url.pathname === '/', { timeout: 60000 });
  const response = await context.request.get(origin + '/api/profile/me');
  assert.equal(response.status(), 200, 'game session must be authenticated');
  assert.equal((await response.json()).nickname, nickname, 'the newly registered account must be active');
}

try {
  await register(false);
  console.log('Registration through the game OIDC request passed.');
  await register(true);
  console.log('Direct registration and switching the existing account passed.');
} finally {
  await browser.close();
  for (const account of accounts) {
    if (!account.id) continue;
    // Delete only the test user whose verified email matches this run.
    const cleanup = `
      import { readFile } from 'node:fs/promises';
      const [id, email] = process.argv.slice(1);
      const token = (await readFile('/bootstrap/admin.pat', 'utf8')).trim();
      const headers = { authorization: 'Bearer ' + token, host: 'localhost:8443',
        'x-forwarded-host': 'localhost:8443', 'x-forwarded-proto': 'https' };
      const url = 'http://zitadel:8081/v2/users/' + encodeURIComponent(id);
      const response = await fetch(url, { headers });
      if (!response.ok) throw new Error('Cannot inspect test user: ' + response.status);
      const user = (await response.json()).user;
      if (user?.human?.email?.email !== email || !email.startsWith('edin-autologin-'))
        throw new Error('Refusing to delete an unexpected user');
      const deleted = await fetch(url, { method: 'DELETE', headers });
      if (!deleted.ok) throw new Error('Cannot delete test user: ' + deleted.status);
    `;
    try {
      execFileSync('docker', ['compose', 'exec', '-T', 'caddy', 'node', '--input-type=module', '-e',
        cleanup, account.id, account.email], { stdio: 'pipe' });
    } catch (error) {
      console.error('Test account cleanup failed:', error.stderr?.toString() || error.message);
      process.exitCode = 1;
    }
  }
}
