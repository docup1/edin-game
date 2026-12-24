import assert from 'node:assert/strict';
import { mkdir, readFile } from 'node:fs/promises';
import path from 'node:path';
import { devices } from '@playwright/test';
import { launchGameBrowser } from './browser-launch.mjs';

const fixture = JSON.parse(await readFile(process.env.MECHANICS_GAME_FILE, 'utf8'));
const base = process.env.MECHANICS_GATEWAY_URL;
const screenshots = process.env.TOOLBAR_SCREENSHOT_DIR;
if (screenshots) await mkdir(screenshots, { recursive: true });
const browser = await launchGameBrowser();
const sizes = [
  ['desktop', 1440, 900], ['laptop', 1024, 768], ['tablet', 768, 1024],
  ['phone', 390, 844], ['small-phone', 320, 568], ['landscape', 844, 390],
  ['phone-landscape', 844, 390],
];

async function openPage(name, width, height, largeText = false) {
  const mobile = name === 'phone' || name === 'small-phone' || name === 'phone-landscape';
  const firefox = process.env.PLAYWRIGHT_ENGINE === 'firefox';
  const context = await browser.newContext({
    ...(mobile && !firefox ? devices['Pixel 7'] : {}), viewport: { width, height },
    deviceScaleFactor: 1,
    ...(mobile && !firefox ? { isMobile: true, hasTouch: true } : {}),
  });
  await context.addCookies([{ name: 'probe_user', value: fixture.users[fixture.active], url: base }]);
  const page = await context.newPage();
  await page.route('**/auth/whoami', route => route.fulfill({ json: { name: 'Радуга', picture: '/art/edin.webp' } }));
  await page.route('**/api/profile/me', route => route.fulfill({ json: { nickname: 'Радуга', avatar: '/art/edin.webp' } }));
  if (largeText) await page.addInitScript(() => localStorage.setItem('edin-game-preferences', JSON.stringify({ dark: true, largeText: true })));
  await page.goto(`${base}/game/${fixture.game}`);
  await page.locator('.game-toolbar .account-button').waitFor();
  await page.locator('.game-turn-clock').waitFor();
  await page.evaluate(() => document.fonts.ready);
  return { context, page };
}

async function checkToolbar(page, label) {
  const layout = await page.evaluate(() => {
    const clock = document.querySelector('.game-toolbar .game-turn-clock').getBoundingClientRect();
    const account = document.querySelector('.game-toolbar .account-button').getBoundingClientRect();
    const toolbar = document.querySelector('.game-toolbar').getBoundingClientRect();
    const hit = document.elementFromPoint(account.left + account.width / 2, account.top + account.height / 2);
    const seats = [...document.querySelectorAll('.table-wrap .seat')].map(seat => {
      const rect = seat.getBoundingClientRect();
      return { left: rect.left, right: rect.right };
    });
    return {
      clock: { left: clock.left, right: clock.right, top: clock.top, bottom: clock.bottom },
      account: { left: account.left, right: account.right, top: account.top, bottom: account.bottom },
      toolbar: { left: toolbar.left, right: toolbar.right, top: toolbar.top, bottom: toolbar.bottom },
      width: document.documentElement.clientWidth, scrollWidth: document.documentElement.scrollWidth,
      accountHittable: Boolean(hit?.closest('.account-button')), seats,
      overflow: [...document.querySelectorAll('body *')].filter(el => {
        const r = el.getBoundingClientRect();
        return r.right > document.documentElement.clientWidth + 1 && !el.closest('.hand-cards');
      }).slice(0, 12).map(el => [el.tagName, typeof el.className === 'string' ? el.className : '', Math.round(el.getBoundingClientRect().right)]),
    };
  });
  const message = `${label} ${JSON.stringify(layout)}`;
  assert.ok(layout.clock.right + 4 <= layout.account.left, message);
  assert.ok(Math.abs(layout.clock.top + layout.clock.bottom - layout.account.top - layout.account.bottom) <= 2, message);
  assert.ok(layout.clock.left >= 0 && layout.account.right <= layout.width + 1, message);
  assert.ok(layout.scrollWidth <= layout.width + 1 && layout.accountHittable, message);
  assert.ok(layout.seats.every(seat => seat.left >= -1 && seat.right <= layout.width + 1), message);
}

async function capture(page, name) {
  if (screenshots) await page.screenshot({ path: path.join(screenshots, name + '.png'), animations: 'disabled' });
}

try {
  for (const [name, width, height] of sizes) {
    const { context, page } = await openPage(name, width, height);
    try {
      await checkToolbar(page, name);
      if (width <= 600 || (name === 'phone-landscape' && process.env.PLAYWRIGHT_ENGINE !== 'firefox')) {
        for (const selector of ['.game-action-count', '.game-hand-limit']) {
          const label = page.locator(selector);
          if (await label.count()) assert.equal(await label.evaluate(el => getComputedStyle(el).clipPath), 'inset(50%)');
        }
      }
      await capture(page, name);
      if (name === 'desktop') {
        await page.locator('[data-hand-card]').first().click();
        await page.getByRole('button', { name: 'Подробнее', exact: true }).click();
        await page.locator('.card-browser').waitFor();
        await checkToolbar(page, 'card viewer');
        const [bar, viewer] = await Promise.all([page.locator('.game-toolbar').boundingBox(), page.locator('.card-browser .viewer-header').boundingBox()]);
        assert.ok(viewer.y >= bar.y + bar.height, 'card viewer must clear the toolbar');
        await page.getByRole('button', { name: 'Закрыть', exact: true }).click();
      }
    } finally { await context.close(); }
  }
  const dark = await openPage('phone', 390, 844, true);
  try { await checkToolbar(dark.page, 'dark large text'); await capture(dark.page, 'phone-dark-large-text'); }
  finally { await dark.context.close(); }

  const actor = await openPage('desktop', 1440, 900);
  try {
    await actor.page.getByRole('button', { name: /Кража для проверки/ }).click();
    await actor.page.getByRole('button', { name: 'Сыграть', exact: true }).click();
    await actor.page.getByRole('heading', { name: 'Выберите соперника' }).waitFor();
    for (const [name, width, height] of [sizes[0], sizes[3]]) {
      const { context, page } = await openPage(name, width, height);
      try {
        await page.getByRole('heading', { name: 'Выберите соперника' }).waitFor();
        await checkToolbar(page, `${name} choice`);
        assert.equal(await page.locator('[data-clock-kind="choice"]').count(), 1);
        const [bar, heading] = await Promise.all([page.locator('.game-toolbar').boundingBox(), page.getByRole('heading', { name: 'Выберите соперника' }).boundingBox()]);
        assert.ok(heading.y >= bar.y + bar.height, 'choice heading must clear the toolbar');
        await capture(page, name + '-choice');
      } finally { await context.close(); }
    }
  } finally { await actor.context.close(); }
  console.log('Game toolbar passed at 7 viewport sizes, with card viewer, choice, dark theme and large text.');
} finally { await browser.close(); }
