import { test, expect } from '@playwright/test';

const templates = Array.from({ length: 100 }, (_, index) => ({
  id: index + 1,
  name: index === 0 ? 'Малыш: Искра' : index === 1 ? 'Малыш: Радуга' : 'Карта ' + (index + 1),
  description: 'Считается единорогом.',
  img_link: 'starter://' + (index + 1),
  mechanics: ['COUNT_AS_UNICORN'],
  effect_program: [],
}));

test('starter deck opens directly in the rounded card browser', async ({ page, isMobile }) => {
  let requests = 0;
  await page.route('**/api/catalog', async (route) => {
    requests++;
    await route.fulfill({ json: { data: templates } });
  });
  await page.goto('/tests/mechanics.html?deck');
  const open = page.getByRole('button', { name: 'Стартовая колода' });
  await expect(open).toBeVisible();
  expect(requests).toBe(0);
  await open.click();
  const browser = page.getByRole('region', { name: 'Стартовая колода' });
  await expect(browser).toBeVisible();
  await expect(browser.locator('[data-carousel-index]')).toHaveCount(100);
  await expect(browser.locator('.carousel-item.current')).toHaveCSS('border-radius', '12px');
  await expect(browser.locator('.card-browser-info')).toHaveCSS('border-radius', '12px');
  await browser.getByRole('button', { name: 'Следующая карта' }).click();
  await expect(browser.getByRole('heading', { name: 'Малыш: Радуга' })).toBeVisible();
  const card = await browser.locator('.carousel-item.current').boundingBox();
  const info = await browser.locator('.card-browser-info').boundingBox();
  expect(card && info && (isMobile ? info.y >= card.y + card.height : info.x >= card.x + card.width)).toBeTruthy();
  await browser.getByRole('button', { name: /Считается единорогом/ }).click();
  await expect(browser.getByRole('tooltip')).toBeVisible();
  await page.keyboard.press('Escape');
  await browser.getByRole('button', { name: 'Закрыть', exact: true }).click();
  await expect(open).toBeFocused();
  await open.click();
  await expect(browser.locator('[data-carousel-index]')).toHaveCount(100);
  expect(requests).toBe(1);
});

test('failed loading can be retried in the browser', async ({ page }) => {
  let attempts = 0;
  await page.route('**/api/catalog', async (route) => {
    attempts++;
    await route.fulfill(attempts === 1 ? { status: 500, json: {} } : { json: { data: templates } });
  });
  await page.goto('/tests/mechanics.html?deck');
  await page.getByRole('button', { name: 'Стартовая колода' }).click();
  await expect(page.getByRole('alert')).toContainText('Не удалось загрузить колоду');
  await page.getByRole('button', { name: 'Повторить' }).click();
  await expect(page.getByRole('heading', { name: 'Малыш: Искра' })).toBeVisible();
});

test('explicit card categories show non-unicorn artwork and effects', async ({ page }) => {
  const categories = [
    { category: 'baby_unicorn', name: 'Малыш: Искра', mechanics: ['COUNT_AS_UNICORN'], program: [] },
    { category: 'spell', name: 'Вихрь', mechanics: ['DRAW_FROM_DECK'], program: [{ code: 'DRAW_FROM_DECK' }] },
    { category: 'upgrade', name: 'Щит', mechanics: ['PROTECT_STABLE'], program: [{ code: 'PROTECT_STABLE' }] },
    { category: 'downgrade', name: 'Карамель', mechanics: ['TRIGGER_ON_TURN_START', 'DISCARD_FROM_HAND'], program: [{ code: 'TRIGGER_ON_TURN_START', effect: { code: 'DISCARD_FROM_HAND' } }] },
  ];
  const data = categories.map((c, i) => ({
    id: i + 1, name: c.name, description: 'Описание', img_link: 'starter://' + [1, 41, 76, 91][i],
    category: c.category, mechanics: c.mechanics, effect_program: c.program,
  }));
  await page.route('**/api/catalog', (route) => route.fulfill({ json: { data } }));
  await page.goto('/tests/mechanics.html?deck');
  await page.getByRole('button', { name: 'Стартовая колода' }).click();
  const browser = page.getByRole('region', { name: 'Стартовая колода' });
  for (const [index, label] of ['Малыш-единорог', 'Заклинание', 'Бонус', 'Штраф'].entries()) {
    const current = browser.locator('.carousel-item.current');
    await expect(current.locator('.type-band')).toHaveText(label);
    await expect(current.locator('.sticker')).toHaveCount(index === 0 ? 1 : 0);
    await expect(current.locator('.card-symbol')).toHaveCount(0);
    await expect(current.locator('.card-illustration')).toHaveCount(index === 0 ? 0 : 1);
    if (index > 0) {
      await expect.poll(() => current.locator('.card-illustration').evaluate((img: HTMLImageElement) => img.complete && img.naturalWidth > 0)).toBe(true);
    }
    if (index < 3) await browser.getByRole('button', { name: 'Следующая карта' }).click();
  }
});


test('all generated card illustrations decode', async ({ page }) => {
  await page.goto('/tests/mechanics.html');
  const sizes = await page.evaluate(async () => Promise.all(
    Array.from({ length: 60 }, async (_, i) => {
      const response = await fetch('/art/cards/' + (i + 41) + '.webp');
      if (!response.ok) throw new Error('Missing illustration ' + (i + 41));
      const bitmap = await createImageBitmap(await response.blob());
      const size = [bitmap.width, bitmap.height];
      bitmap.close();
      return size;
    }),
  ));
  expect(sizes).toEqual(Array.from({ length: 60 }, () => [640, 640]));
});

test('missing illustration falls back to the mechanic symbol', async ({ page }) => {
  await page.route('**/api/catalog', (route) => route.fulfill({ json: { data: [{
    id: 41, name: 'Вихрь колоды', description: 'Переместите карту.',
    img_link: 'starter://41', category: 'spell', mechanics: ['MOVE_TO_DECK'],
    effect_program: [{ code: 'MOVE_TO_DECK' }],
  }] } }));
  await page.route('**/art/cards/41.webp', (route) => route.abort());
  await page.goto('/tests/mechanics.html?deck');
  await page.getByRole('button', { name: 'Стартовая колода' }).click();
  const current = page.locator('.carousel-item.current');
  await expect(current.locator('.card-symbol')).toBeVisible();
  await expect(current.locator('.card-illustration')).toHaveCount(0);
});
