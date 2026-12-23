import { test, expect } from '@playwright/test';

test('target picker shows player statistics and stable cards', async ({ page }) => {
  await page.goto('/tests/mechanics.html?targets');
  const rainbow = page.getByRole('button', { name: /Радуга.*Рука 4.*Стойло 1/ });
  await expect(rainbow).toBeVisible();
  await expect(rainbow.locator('.mini-cards > span')).toHaveCount(1);
  await expect(rainbow.locator('.starter-art')).toBeVisible();
  await expect(page.getByRole('button', { name: /Луна.*Рука 3.*Стойло 0/ })).toBeVisible();
  await rainbow.click();
  await expect(page.getByRole('heading', { name: 'Выберите карту' })).toBeVisible();
  await page.getByRole('button', { name: 'К выбору соперника' }).click();
  await expect(rainbow).toBeVisible();
});
