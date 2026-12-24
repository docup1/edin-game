// Run against the local stack with Mailpit enabled.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { chromium, webkit } from '../frontend/node_modules/playwright/index.mjs';

const origin = process.env.AUTH_UI_ORIGIN ?? 'https://localhost:8443';
const mailpit = process.env.MAILPIT_ORIGIN ?? 'http://localhost:8025';
const accounts = [];
const nicknames = [];
const browser = process.env.TEST_BROWSER === 'chrome'
  ? await chromium.launch({ channel: 'chrome' })
  : await webkit.launch();
const context = await browser.newContext({ ignoreHTTPSErrors: true });
const page = await context.newPage();
page.setDefaultTimeout(30000);

async function verificationLink(email, path = '/id/signup/complete') {
  for (let attempt = 0; attempt < 60; attempt++) {
    const list = await (await fetch(mailpit + '/api/v1/messages?limit=100')).json();
    const messages = list.messages?.filter((item) => item.To?.some((to) => to.Address === email)) ?? [];
    for (const message of messages) {
      const body = await (await fetch(mailpit + '/api/v1/message/' + message.ID)).json();
      const text = (body.Text ?? '') + '\n' + (body.HTML ?? '').replaceAll('&amp;', '&');
      const links = text.match(/https?:\/\/[^\s"'<>]+/g) ?? [];
      const link = links.find((value) => {
        try { return new URL(value).pathname === path; } catch { return false; }
      });
      if (link) {
        const url = new URL(link);
        assert.equal(url.origin, origin);
        const expectedButton = path === '/id/signup/complete' ? 'Подтвердить почту' : 'Установить новый пароль';
        assert.ok(body.Subject.includes('Единорожий переполох'), 'branded subject');
        assert.equal((body.HTML.match(/<a\s/gi) ?? []).length, 1, 'one action button');
        assert.ok(body.HTML.includes(expectedButton), 'localized button');
        assert.ok(body.HTML.includes('Команда Единорожьего переполоха'), 'signature');
        assert.match(body.HTML, /\/assets\/v1\/[^" ]+\/policy\/label\/logo-/, 'ZITADEL branding logo');
        assert.equal(body.From?.Name, 'Единорожий переполох', 'ZITADEL sender name');
        assert.equal((body.Inline ?? []).length, 0, 'ZITADEL uses the hosted logo');
        const visibleText = body.HTML.replace(/<[^>]*>/g, ' ');
        assert.ok(!visibleText.includes(url.searchParams.get('code')), 'no visible verification code');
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
  const password = '12345678';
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
  await page.getByRole('textbox', { name: 'Игровой ник' }).waitFor();
  const originalViewport = page.viewportSize();
  try {
    for (const viewport of [{ width: 390, height: 844 }, { width: 320, height: 568 }]) {
      await page.setViewportSize(viewport);
      const layout = await page.evaluate(() => {
        const main = document.querySelector('.edin-main');
        const card = document.querySelector('.edin-card').getBoundingClientRect();
        const style = getComputedStyle(main);
        return {
          height: document.documentElement.clientHeight,
          width: document.documentElement.clientWidth,
          scrollHeight: document.documentElement.scrollHeight,
          scrollWidth: document.documentElement.scrollWidth,
          requiredHeight: card.height + parseFloat(style.paddingTop) + parseFloat(style.paddingBottom),
        };
      });
      assert.equal(await page.locator('.edin-auth header').count(), 0);
      assert.ok(layout.scrollWidth <= layout.width + 1, JSON.stringify(layout));
      assert.ok(layout.scrollHeight <= Math.max(layout.height, layout.requiredHeight) + 2, JSON.stringify(layout));
    }
  } finally {
    if (originalViewport) await page.setViewportSize(originalViewport);
  }
  if (nicknames.length) {
    await page.getByRole('textbox', { name: 'Игровой ник' }).fill(nicknames[0]);
    await page.getByText('Этот ник уже занят', { exact: true }).waitFor();
    assert.equal(await page.getByRole('button', { name: 'Установить пароль' }).isDisabled(), true);
  }
  await page.getByRole('textbox', { name: 'Игровой ник' }).fill(nickname);
  await page.getByText('Ник свободен', { exact: true }).waitFor();
  await page.getByLabel('Новый пароль', { exact: true }).fill('1234567');
  await page.locator('.edin-validation-invalid').filter({ hasText: 'Минимум 8 символов' }).waitFor();
  await page.getByLabel('Повторите пароль').fill('12345678');
  await page.locator('.edin-validation-invalid').filter({ hasText: 'Пароли совпадают' }).waitFor();
  await page.getByLabel('Новый пароль', { exact: true }).fill(password);
  await page.locator('.edin-validation-valid').filter({ hasText: 'Пароли совпадают' }).waitFor();
  await page.getByRole('button', { name: 'Установить пароль' }).click();
  await page.waitForURL((url) => url.origin === origin && url.pathname === '/', { timeout: 60000 });
  const response = await context.request.get(origin + '/api/profile/me');
  assert.equal(response.status(), 200, 'game session must be authenticated');
  assert.equal((await response.json()).nickname, nickname, 'the newly registered account must be active');
  nicknames.push(nickname);
}

try {
  await register(false);
  console.log('Registration through the game OIDC request passed.');
  await register(true);
  console.log('Direct registration and switching the existing account passed.');
  const failedNavigation = [];
  page.on('response', (response) => {
    if (response.request().isNavigationRequest() && response.status() >= 400)
      failedNavigation.push([response.status(), new URL(response.url()).pathname]);
  });
  await page.goto(origin + '/auth/logout');
  await page.getByRole('button', { name: 'Выйти', exact: true }).click();
  await page.waitForURL((url) => url.pathname === '/id/login', { timeout: 30000 });
  assert.deepEqual(failedNavigation, [], 'logout must not return an error');
  assert.equal((await context.request.get(origin + '/api/profile/me', { maxRedirects: 0 })).status(), 401);
  console.log('Live validation and logout passed.');
  await page.getByRole('link', { name: 'Восстановить пароль' }).click();
  await page.getByRole('heading', { name: 'Восстановить пароль' }).waitFor();
  await page.getByRole('textbox', { name: 'Email' }).fill(accounts[1].email);
  await page.getByRole('button', { name: 'Отправить письмо' }).click();
  await page.getByRole('heading', { name: 'Проверьте почту' }).waitFor().catch(async (error) => {
    console.error('Recovery page', new URL(page.url()).pathname,
      await page.locator('h1, [role=alert]').allTextContents());
    throw error;
  });
  const reset = await verificationLink(accounts[1].email, '/id/password/new');
  await page.goto(reset.href);
  await page.getByLabel('Новый пароль', { exact: true }).fill('87654321');
  await page.getByLabel('Повторите пароль').fill('87654321');
  await page.getByRole('button', { name: 'Сохранить пароль' }).click();
  await page.getByRole('textbox', { name: 'Email или игровой ник' }).fill(nicknames[1]);
  await page.getByLabel('Пароль', { exact: true }).fill('87654321');
  await page.getByRole('button', { name: 'Войти', exact: true }).click();
  await page.waitForURL((url) => url.origin === origin && url.pathname === '/', { timeout: 60000 });
  const restored = await context.request.get(origin + '/api/profile/me');
  assert.equal(restored.status(), 200);
  assert.equal((await restored.json()).nickname, nicknames[1]);
  assert.deepEqual(failedNavigation, [], 'password recovery must not return an error');
  console.log('Password recovery and subsequent login passed.');
  // Allow the ZITADEL notification queue to settle before checking for duplicates.
  await new Promise((resolve) => setTimeout(resolve, 3000));
  const delivered = await (await fetch(mailpit + '/api/v1/messages?limit=100')).json();
  for (const [index, account] of accounts.entries()) {
    const messages = (delivered.messages ?? []).filter((item) =>
      item.To?.some((to) => to.Address === account.email));
    assert.equal(messages.length, index === 1 ? 2 : 1, 'one mail per requested action');
  }
  console.log('Exactly one ZITADEL email per registration or reset passed.');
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
  // Remove only messages addressed to the synthetic accounts created by this run.
  const mailbox = await (await fetch(mailpit + '/api/v1/messages?limit=1000')).json();
  const recipients = new Set(accounts.map((account) => account.email));
  const ids = (mailbox.messages ?? []).filter((message) =>
    message.To?.length === 1 && recipients.has(message.To[0].Address)).map((message) => message.ID);
  if (ids.length) {
    const deleted = await fetch(mailpit + '/api/v1/messages', {
      method: 'DELETE', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ IDs: ids }),
    });
    if (!deleted.ok) throw new Error('Test mail cleanup failed: ' + deleted.status);
  }

}
