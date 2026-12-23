import { test, expect } from '@playwright/test';

test.beforeEach(async ({ page }) => {
  await page.goto('/tests/mechanics.html');
});

test('carousel updates the description and all mechanics, selection remains available', async ({ page }) => {
  const info = page.getByRole('complementary', { name: 'Описание карты' });
  await expect(info.getByRole('heading', { name: 'Искра' })).toBeVisible();
  await expect(info.getByRole('button')).toHaveCount(3);
  await page.getByRole('button', { name: 'Следующая карта' }).click();
  await expect(info.getByRole('heading', { name: 'Енот' })).toBeVisible();
  await expect(info.getByRole('button', { name: /Кража/ })).toBeVisible();
  await page.getByRole('button', { name: 'Выбрать карту' }).click();
  await expect(page.getByLabel('Результат выбора')).toHaveText('Енот');
  await page.getByRole('button', { name: 'Следующая карта' }).click();
  await expect(info.getByText('У этой карты нет механик.')).toBeVisible();
});

test('keyboard focus opens the tip and Escape closes it', async ({ page }) => {
  const trigger = page.getByRole('button', { name: /Вход в стойло/ });
  await page.getByRole('button', { name: /Считается единорогом/ }).focus();
  await page.keyboard.press('Tab');
  await expect(trigger).toBeFocused();
  await expect(page.getByRole('tooltip')).toContainText('Добор × 2');
  await page.keyboard.press('Escape');
  await expect(page.getByRole('tooltip')).toHaveCount(0);
  await expect(trigger).toBeFocused();
});

test('mouse hover opens and closes the tip without covering selection', async ({ page, isMobile }) => {
  test.skip(isMobile, 'Mouse interaction');
  const trigger = page.getByRole('button', { name: /Считается единорогом/ });
  await trigger.hover();
  await expect(page.getByRole('tooltip')).toBeVisible();
  const tip = await page.getByRole('tooltip').boundingBox();
  const select = await page.getByRole('button', { name: 'Выбрать карту' }).boundingBox();
  expect(tip && select && (tip.x >= select.x + select.width || select.x >= tip.x + tip.width ||
    tip.y >= select.y + select.height || select.y >= tip.y + tip.height)).toBeTruthy();
  await page.keyboard.press('Escape');
  await expect(page.getByRole('tooltip')).toHaveCount(0);
  await trigger.hover();
  await page.mouse.move(1, 1);
  await expect(page.getByRole('tooltip')).toHaveCount(0);
});

test('touch opens, toggles and dismisses tips within the viewport', async ({ page, isMobile }) => {
  test.skip(!isMobile, 'Touch interaction');
  const trigger = page.getByRole('button', { name: /Вход в стойло/ });
  await trigger.tap();
  const tip = page.getByRole('tooltip');
  await expect(tip).toContainText('Добор × 2');
  const box = await tip.boundingBox();
  const viewport = page.viewportSize()!;
  expect(box && box.x >= 0 && box.x + box.width <= viewport.width + 1 &&
    box.y >= 0 && box.y + box.height <= viewport.height + 1).toBeTruthy();
  await trigger.tap();
  await expect(tip).toHaveCount(0);
  await trigger.tap();
  await page.getByRole('heading', { name: 'Искра' }).tap();
  await expect(tip).toHaveCount(0);
});

test('rules show all 21 explanations and examples', async ({ page }) => {
  await page.goto('/tests/mechanics.html?rules');
  const section = page.locator('#mechanics');
  await expect(section.locator('article')).toHaveCount(21);
  await expect(section.getByText('Пример', { exact: true })).toHaveCount(21);
});
