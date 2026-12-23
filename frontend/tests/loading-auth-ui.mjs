import { expect } from '@playwright/test';
import { launchGameBrowser } from './browser-launch.mjs';

const origin = process.env.AUTH_LOADING_ORIGIN ?? 'https://localhost:8443';
const browser = await launchGameBrowser();
try {
  for (const mode of ['system-reduced', 'game-reduced', 'animated']) {
    const page = await browser.newPage({ reducedMotion: mode === 'system-reduced' ? 'reduce' : 'no-preference' });
    if (mode === 'game-reduced') {
      await page.addInitScript(() => {
        if (location.protocol === 'https:' || location.protocol === 'http:') {
          localStorage.setItem('edin-game-preferences', JSON.stringify({ motion: true }));
        }
      });
    }
    let release;
    const gate = new Promise(resolve => { release = resolve; });
    try {
      await page.goto(origin + '/id/login');
      await expect(page.getByRole('heading', { name: 'Вход в игру' })).toBeVisible();
      await page.route('**/id/signup*', async route => { await gate; await route.continue(); });
      await page.getByRole('link', { name: 'Создать аккаунт' }).click();
      const notice = page.locator('.edin-loading-notice');
      await expect(notice).toBeVisible();
      await expect(notice).toHaveCSS('animation-delay', '0.2s');
      await expect(notice.locator(mode === 'animated' ? '.edin-loading-motion' : '.edin-loading-still')).toBeVisible();
      await expect(notice.locator(mode === 'animated' ? '.edin-loading-still' : '.edin-loading-motion')).toBeHidden();
      release();
      await expect(page.getByRole('heading', { name: 'Создать аккаунт' })).toBeVisible();
      await expect(notice).toHaveCount(0);
    } finally {
      release();
      await page.close();
    }
  }
  console.log('Auth loading feedback and motion preferences passed.');
} finally {
  await browser.close();
}
