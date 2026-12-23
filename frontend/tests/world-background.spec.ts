import { expect, test } from '@playwright/test';

test('mobile scenery stays centered while scrolling', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.addInitScript(() => sessionStorage.setItem('edin-session-world', 'ice'));
  await page.goto('/settings');
  await expect(page.locator('.settings-page')).toBeVisible();
  const scenery = () => page.evaluate(() => {
    const style = getComputedStyle(document.body, '::before');
    return {
      position: style.position,
      size: style.backgroundSize,
      x: style.backgroundPositionX,
      y: style.backgroundPositionY,
      top: style.top,
      bottom: style.bottom,
    };
  });
  const before = await scenery();
  expect(before).toMatchObject({
    position: 'fixed', size: 'cover', x: '50%', y: '50%', top: '0px', bottom: '0px',
  });
  await page.evaluate(() => {
    const spacer = document.createElement('div');
    spacer.style.height = '2000px';
    document.body.appendChild(spacer);
    window.scrollTo(0, 800);
  });
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBeGreaterThan(0);
  expect(await scenery()).toEqual(before);
});
