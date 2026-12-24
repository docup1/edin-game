import assert from 'node:assert/strict';
import { chromium, webkit } from '../frontend/node_modules/playwright/index.mjs';

const origin = process.env.AUTH_UI_ORIGIN ?? 'https://localhost:8443';
const browser = process.env.TEST_BROWSER === 'chrome'
  ? await chromium.launch({ channel: 'chrome' })
  : await webkit.launch();
const sizes = [
  [1440, 900], [1280, 720], [390, 844], [320, 568], [844, 390],
];
const paths = ['/id/login', '/id/signup', '/id/password/reset', '/id/password/new?code=layout-test&userId=1'];

try {
  for (const [width, height] of sizes) {
    const page = await browser.newPage({ viewport: { width, height }, ignoreHTTPSErrors: true });
    try {
      for (const path of paths) {
        const response = await page.goto(origin + path);
        assert.equal(response.status(), 200, path);
        await page.locator('.edin-card').waitFor();
        await page.locator('html[data-hydrated="true"]').waitFor();
        await page.evaluate(() => document.fonts.ready);
        const layout = await page.evaluate(() => {
          const main = document.querySelector('.edin-main');
          const card = document.querySelector('.edin-card');
          const padding = getComputedStyle(main);
          const rect = card.getBoundingClientRect();
          return {
            headers: document.querySelectorAll('.edin-auth header').length,
            viewportHeight: document.documentElement.clientHeight,
            viewportWidth: document.documentElement.clientWidth,
            scrollHeight: document.documentElement.scrollHeight,
            scrollWidth: document.documentElement.scrollWidth,
            requiredHeight: rect.height + parseFloat(padding.paddingTop) + parseFloat(padding.paddingBottom),
            cardBottom: rect.bottom + window.scrollY,
          };
        });
        const label = `${path} at ${width}×${height}: ${JSON.stringify(layout)}`;
        assert.equal(layout.headers, 0, label);
        assert.ok(layout.scrollWidth <= layout.viewportWidth + 1, label);
        assert.ok(layout.scrollHeight <= Math.max(layout.viewportHeight, layout.requiredHeight) + 2, label);
        assert.ok(layout.cardBottom <= layout.scrollHeight + 1, label);
        if (layout.requiredHeight <= layout.viewportHeight) {
          assert.ok(layout.scrollHeight <= layout.viewportHeight + 1, label);
        }
        const wasDark = await page.locator('html').evaluate((element) => element.classList.contains('dark'));
        await page.getByRole('button', { name: 'Сменить тему' }).click();
        assert.equal(await page.locator('html').evaluate((element) => element.classList.contains('dark')), !wasDark, label);
      }
    } finally {
      await page.close();
    }
  }
  console.log('Auth layout passed at 5 viewport sizes across 4 routes.');
} finally {
  await browser.close();
}
