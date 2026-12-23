import { expect } from '@playwright/test';
import { spawn } from 'node:child_process';
import { launchGameBrowser } from './browser-launch.mjs';

const origin = process.env.LOADING_TEST_ORIGIN ?? 'http://127.0.0.1:5176';
const server = process.env.LOADING_TEST_ORIGIN ? null : spawn(process.execPath, [
  'node_modules/vite/bin/vite.js', '--host', '127.0.0.1', '--port', '5176', '--strictPort', '--bypass-lock',
], { stdio: 'inherit' });
const gate = () => {
  let release;
  const promise = new Promise(resolve => { release = resolve; });
  return { promise, release };
};
let browser;
try {
  for (let i = 0; i < 50; i++) {
    if (server && server.exitCode !== null) throw new Error('Vite exited before becoming ready');
    try { if ((await fetch(origin)).ok) break; } catch {}
    if (i === 49) throw new Error('Vite did not start');
    await new Promise(resolve => setTimeout(resolve, 200));
  }
  browser = await launchGameBrowser();
  const context = await browser.newContext({ reducedMotion: 'reduce' });
  const page = await context.newPage();
  const boot = gate();
  await page.route('**/src/app/main.tsx*', async route => {
    await boot.promise;
    await route.continue();
  });
  await page.goto(origin, { waitUntil: 'commit' });
  await expect(page.locator('.boot-loading')).toBeVisible();
  await expect(page.locator('.boot-loading')).toHaveCSS('animation-delay', '0.2s');
  await expect(page.locator('.boot-loading .loading-still')).toBeVisible();
  await expect(page.locator('.boot-loading .loading-motion')).toBeHidden();
  boot.release();
  await expect(page.getByRole('heading', { name: 'Единорожий переполох' })).toBeVisible();
  await expect(page.locator('.boot-loading')).toHaveCount(0);

  const stream = gate();
  await page.route('**/api/streams/games', async route => {
    await stream.promise;
    await route.fulfill({ contentType: 'text/event-stream', body: 'event: snapshot\ndata: [{"items":[]}]\n\n' });
  });
  await page.route('**/api/games*', async route => {
    await route.fulfill({ json: { items: [], data: { game_id: 123 } } });
  });
  await page.getByRole('link', { name: 'Играть' }).click();
  const loading = page.getByRole('status').filter({ hasText: 'Загружаем партии' });
  await expect(loading).toBeVisible();
  await expect(loading).toHaveCSS('animation-delay', '0.2s');
  await expect(loading.locator('img')).toHaveAttribute('src', /cards-still\.svg$/);
  stream.release();
  await expect(page.getByText('Подходящих партий пока нет.')).toBeVisible();
  await expect(loading).toHaveCount(0);

  const create = gate();
  await page.route('**/api/games', async route => {
    await create.promise;
    await route.fulfill({ json: { data: { game_id: 123 } } });
  });
  await page.getByRole('button', { name: 'Создать игру' }).click();
  await expect(page.locator('button .loading-mark')).toBeVisible();
  await expect(page.locator('button .loading-mark')).toHaveCSS('animation-delay', '0.2s');
  create.release();
  await expect(page).toHaveURL(/\/lobby\/123$/);
  await context.close();

  const preferences = await browser.newContext();
  await preferences.addInitScript(() => localStorage.setItem('edin-game-preferences', JSON.stringify({ motion: true })));
  const settingsPage = await preferences.newPage();
  const slowBoot = gate();
  await settingsPage.route('**/src/app/main.tsx*', async route => { await slowBoot.promise; await route.continue(); });
  await settingsPage.goto(origin, { waitUntil: 'commit' });
  await expect(settingsPage.locator('.boot-loading .loading-still')).toBeVisible();
  await expect(settingsPage.locator('.boot-loading .loading-motion')).toBeHidden();
  slowBoot.release();
  await expect(settingsPage.getByRole('heading', { name: 'Единорожий переполох' })).toBeVisible();
  await preferences.close();
  console.log('Loading UI: delayed boot, reduced motion, lobby and button feedback passed.');
} finally {
  await browser?.close();
  server?.kill();
}
