// Exercise automatic turn start in four browser sessions against the isolated gateway.
import { expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { launchGameBrowser } from './browser-launch.mjs';

const fixture = JSON.parse(readFileSync(process.env.MECHANICS_GAME_FILE, 'utf8'));
const base = process.env.MECHANICS_GATEWAY_URL;
const browser = await launchGameBrowser();
const contexts = [];
try {
  const pages = [];
  for (const user of fixture.users) {
    const context = await browser.newContext();
    contexts.push(context);
    await context.addCookies([{ name: 'probe_user', value: user, url: base }]);
    const page = await context.newPage();
    pages.push(page);
  }
  const state = async (index) => {
    const response = await contexts[index].request.get(base + '/api/games/' + fixture.game);
    expect(response.ok()).toBe(true);
    return (await response.json()).data;
  };
  const next = (fixture.active + 1) % pages.length;
  const before = await state(next);
  const handSize = (s) => s.players.find(p => p.id_player === fixture.ids[next]).hand.length;
  await Promise.all(pages.map(page => page.goto(base + '/game/' + fixture.game)));
  await expect(pages[fixture.active].getByRole('button', { name: 'Завершить ход' })).toBeVisible();
  await pages[fixture.active].getByRole('button', { name: 'Завершить ход' }).click();
  await expect.poll(async () => (await state(next)).current_player_id).toBe(fixture.ids[next]);
  await expect.poll(async () => handSize(await state(next))).toBe(handSize(before) + 3);
  const after = await state(next);
  expect(after.choice).toBeNull();
  const shuffle = after.effect_log.indexOf('Колода перемешана');
  const draw = after.effect_log.findIndex(message => message.includes('берёт карты из колоды'));
  expect(shuffle).toBeGreaterThanOrEqual(0);
  expect(draw).toBeGreaterThanOrEqual(0);
  expect(draw).toBeLessThan(shuffle);
  for (const page of pages) {
    await expect(page.getByRole('heading', { name: 'Выберите следующий эффект' })).toHaveCount(0);
  }
  console.log('Turn start: entry order, reentry, automatic effects and normal draw passed in four browser sessions.');
} finally {
  await browser.close();
}
