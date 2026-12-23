// Run with MECHANICS_GAME_FILE pointing to the fixture created by run_mechanics_browser.sh.
import { chromium, devices, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';

const fixture = JSON.parse(readFileSync(process.env.MECHANICS_GAME_FILE, 'utf8'));
const base = process.env.MECHANICS_GATEWAY_URL ?? 'http://127.0.0.1:18083';
const browser = await chromium.launch({ channel: process.env.PLAYWRIGHT_CHROME_CHANNEL || undefined });
const contexts = [];
const errors = [];
try {
  const pages = [];
  for (const [index, user] of fixture.users.entries()) {
    const context = await browser.newContext(index === 3 ? devices['Pixel 7'] : { viewport: { width: 1440, height: 900 } });
    contexts.push(context);
    await context.addCookies([{ name: 'probe_user', value: user, url: base }]);
    const page = await context.newPage();
    page.on('pageerror', (error) => errors.push(error.message));
    pages.push(page);
  }
  await Promise.all(pages.map((page) => page.goto(base + '/game/' + fixture.game)));
  await Promise.all(pages.map((page) => expect(page.locator('[data-hand-card]').first()).toBeVisible()));
  const mobile = pages[3];
  await mobile.locator('[data-seat-player="' + fixture.ids[(fixture.active + 1) % 4] + '"]').tap();
  await mobile.getByRole('button', { name: /Тройная искра ·/ }).tap();
  await mobile.getByRole('button', { name: /Вход в стойло/ }).tap();
  await expect(mobile.getByRole('tooltip')).toContainText('Добор × 2');
  await mobile.getByRole('button', { name: /Вход в стойло/ }).tap();
  await expect(mobile.getByRole('tooltip')).toHaveCount(0);
  await mobile.getByRole('button', { name: 'Закрыть', exact: true }).tap();
  const active = pages[fixture.active];
  const observer = pages[(fixture.active + 1) % pages.length];
  const handCard = (name) => active.getByRole('button', { name: new RegExp(name) }).and(active.locator('[data-hand-card]'));

  await handCard('Тройная искра').click();
  await active.getByRole('button', { name: 'Подробнее' }).click();
  let panel = active.getByRole('complementary', { name: 'Описание карты' });
  await expect(panel.getByRole('heading', { name: 'Тройная искра' })).toBeVisible();
  await expect(panel.getByRole('button')).toHaveCount(3);
  await panel.getByRole('button', { name: /Вход в стойло/ }).hover();
  await expect(active.getByRole('tooltip')).toContainText('Добор × 2');
  await active.keyboard.press('Escape');
  await expect(active.getByRole('tooltip')).toHaveCount(0);
  await panel.getByRole('button', { name: /Считается единорогом/ }).focus();
  await expect(active.getByRole('tooltip')).toBeVisible();
  await active.keyboard.press('Escape');
  await active.getByRole('region', { name: 'Карты в руке' }).getByRole('button', { name: /Поиск для проверки/ }).click();
  await expect(panel.getByRole('heading', { name: 'Поиск для проверки' })).toBeVisible();
  await active.getByRole('button', { name: 'Закрыть', exact: true }).click();

  await observer.locator('[data-seat-player="' + fixture.ids[(fixture.active + 1) % 4] + '"]').click();
  const observerPanel = observer.getByRole('complementary', { name: 'Описание карты' });
  await observer.getByRole('button', { name: /Тройная искра ·/ }).click();
  await expect(observerPanel.getByRole('heading', { name: 'Тройная искра' })).toBeVisible();
  await observer.getByRole('button', { name: 'Закрыть', exact: true }).click();
  await observer.getByRole('button', { name: /Сброс/ }).first().click();
  await observer.getByRole('button', { name: /Тройная искра ·/ }).click();
  await expect(observerPanel.getByRole('heading', { name: 'Тройная искра' })).toBeVisible();
  await observer.getByRole('button', { name: 'Закрыть', exact: true }).click();

  await handCard('Поиск для проверки').click();
  await active.getByRole('button', { name: 'Сыграть', exact: true }).click();
  await expect(active.getByRole('heading', { name: 'Выберите карту из колоды' })).toBeVisible();
  panel = active.getByRole('complementary', { name: 'Описание карты' });
  await expect(panel.getByRole('button').first()).toBeVisible();
  await expect(observer.getByRole('status').filter({ hasText: /выбирает/ })).toBeVisible();
  await active.getByRole('button', { name: 'Следующая карта' }).click();
  await active.getByRole('button', { name: 'Выбрать карту' }).click();
  await expect(active.getByRole('heading', { name: 'Выберите карту из колоды' })).toHaveCount(0);

  await handCard('Тройная искра').click();
  await active.getByRole('button', { name: 'Сыграть', exact: true }).click();
  const actorSeat = observer.locator('[data-seat-player="' + fixture.ids[fixture.active] + '"]');
  await expect(actorSeat.locator('[aria-label="Тройная искра"]')).toBeVisible();
  await actorSeat.click();
  const stable = observer.getByRole('complementary', { name: 'Описание карты' });
  await observer.getByRole('button', { name: /Тройная искра ·/ }).click();
  await expect(stable.getByRole('heading', { name: 'Тройная искра' })).toBeVisible();
  await expect(stable.getByRole('button')).toHaveCount(3);
  await observer.getByRole('button', { name: 'Закрыть', exact: true }).click();

  await handCard('Кража для проверки').click();
  await active.getByRole('button', { name: 'Сыграть', exact: true }).click();
  await expect(active.getByRole('heading', { name: 'Выберите соперника' })).toBeVisible();
  const opponentId = fixture.ids[(fixture.active + 1) % 4];
  await active.getByRole('button', { name: new RegExp('(?:Игрок #|Участник )' + opponentId + '(?:\\D|$)') }).click();
  await expect(active.getByRole('heading', { name: 'Выберите карту для кражи' })).toBeVisible();
  await active.getByRole('button', { name: /Тройная искра ·/ }).click();
  await expect(active.getByRole('complementary', { name: 'Описание карты' }).getByRole('heading', { name: 'Тройная искра' })).toBeVisible();
  await active.getByRole('button', { name: 'Выбрать карту' }).click();
  await expect.poll(async () => {
    const response = await active.request.get(base + '/api/games/' + fixture.game);
    const { data } = await response.json();
    return data.players.find((player) => player.id_player === fixture.ids[fixture.active])
      .stable.filter((card) => card.name === 'Тройная искра').length;
  }).toBe(2);

  await handCard('Липкая карамель').click();
  await active.getByRole('button', { name: 'Сыграть', exact: true }).click();
  await expect(active.getByRole('heading', { name: 'Кому отправить штраф?' })).toBeVisible();
  await active.getByRole('button', { name: new RegExp('(?:Игрок #|Участник )' + opponentId + '(?:\\D|$)') }).click();
  await expect.poll(async () => {
    const response = await active.request.get(base + '/api/games/' + fixture.game);
    const { data } = await response.json();
    return data.players.find((player) => player.id_player === opponentId)
      .stable.some((card) => card.name === 'Липкая карамель' && card.category === 'downgrade');
  }).toBe(true);

  await mobile.goto(base + '/information');
  await expect(mobile.locator('#mechanics article')).toHaveCount(21);
  await expect(mobile.locator('#mechanics').getByText('Пример', { exact: true })).toHaveCount(21);
  if (errors.length) throw new Error(errors.join('\n'));
  console.log('Four browser sessions: hand, stable, discard, deck and opponent choices, trigger, tooltips and rules passed.');
} finally {
  await Promise.all(contexts.map((context) => context.close()));
  await browser.close();
}
