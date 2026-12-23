import { expect, test } from '@playwright/test';

test('host can edit lobby settings on desktop and mobile', async ({ page }) => {
  const snapshot = {
    game_id: 123, name: 'Партия', seats: 4, needs_password: false, started: false,
    self_player_id: 1, players: [
      { id_player: 1, is_host: true, hand_count: 0, hand: [], stable: [], disqualified: false },
    ],
    available: [], discard: [], turn: 0,
  };
  await page.addInitScript((initial) => {
    class TestEventSource extends EventTarget {
      constructor() {
        super();
        setTimeout(() => this.dispatchEvent(new MessageEvent('snapshot', {
          data: JSON.stringify([{ data: initial }]),
        })), 0);
      }
      close() {}
    }
    Object.defineProperty(window, 'EventSource', { value: TestEventSource });
  }, snapshot);
  let update: unknown;
  await page.route((url) => url.pathname.startsWith('/api/'), async (route) => {
    const request = route.request();
    const path = new URL(request.url()).pathname;
    if (request.method() === 'PATCH') {
      update = request.postDataJSON();
      await route.fulfill({ json: { data: {} } });
    } else if (path === '/api/games') {
      await route.fulfill({ json: { items: [{ id: 123 }] } });
    } else {
      await route.fulfill({ json: { data: [] } });
    }
  });
  await page.goto('/lobby/123');
  await expect(page.getByRole('heading', { name: 'Параметры партии' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Копировать приглашение' })).toHaveCount(1);
  const settings = page.getByRole('button', { name: 'Настройки партии' });
  await expect(settings).toHaveCount(1);
  await expect(settings).toBeInViewport();
  const mobile = await page.evaluate(() => matchMedia('(max-width: 800px)').matches);
  if (mobile) {
    await expect(page.locator('.room-footer').getByRole('button', { name: 'Настройки партии' })).toBeVisible();
  } else {
    await expect(page.locator('.room-sidebar').getByRole('button', { name: 'Настройки партии' })).toBeVisible();
  }
  await settings.click();
  const dialog = page.getByRole('dialog', { name: 'Настройки партии' });
  await expect(dialog).toBeVisible();
  await dialog.getByLabel('Максимальное число игроков').selectOption('6');
  await dialog.getByRole('button', { name: 'Отмена' }).click();
  await page.getByRole('button', { name: 'Настройки партии' }).click();
  await expect(dialog.getByLabel('Максимальное число игроков')).toHaveValue('4');
  await dialog.getByLabel('Максимальное число игроков').selectOption('5');
  await dialog.getByRole('button', { name: 'Сохранить' }).click();
  await expect(dialog).toHaveCount(0);
  expect(update).toMatchObject({ max_players: 5, password_set: false });
});
