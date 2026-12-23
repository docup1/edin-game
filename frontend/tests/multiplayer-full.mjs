// Full game played through the UI against the disposable mechanics gateway.
import { chromium, devices, expect } from '@playwright/test';
import { randomUUID } from 'node:crypto';

const base = process.env.MECHANICS_GATEWAY_URL;
if (!base) throw new Error('MECHANICS_GATEWAY_URL is required');
const browser = await chromium.launch({ channel: process.env.PLAYWRIGHT_CHROME_CHANNEL || undefined });
const contexts = [];
const pages = [];
const errors = [];
const trace = [];
const choiceTitles = {
  MOVE_TO_DECK: 'Выберите карту для перемещения в колоду',
  MOVE_TO_HAND: 'Выберите карту для руки',
  MOVE_TO_STABLE: 'Выберите карту для стойла',
  MOVE_TO_DISCARD: 'Выберите карту для сброса',
  RETURN_TO_HAND: 'Выберите карту для возврата в руку',
  DISCARD_FROM_HAND: 'Выберите карту для сброса с руки',
  SACRIFICE_FROM_STABLE: 'Выберите карту из своего стойла',
  DESTROY_IN_STABLE: 'Выберите карту для уничтожения',
  STEAL_FROM_STABLE: 'Выберите карту для кражи',
  SEARCH_IN_DECK: 'Выберите карту из колоды',
  SEARCH_IN_DISCARD: 'Выберите карту из сброса',
};
let seed = 8241;
function pick(items) {
  seed = (seed * 1664525 + 1013904223) >>> 0;
  return items[seed % items.length];
}
async function click(page, locator) {
  if (page === pages[3]) await locator.tap();
  else await locator.click();
}
async function submit(page, action, locator) {
  const response = page.waitForResponse(
    r => r.url().includes('/event?do=' + action) && r.request().method() === 'POST',
    { timeout: 15000 },
  );
  await click(page, locator);
  const result = await response;
  if (result.status() !== 204) throw new Error(action + ' returned HTTP ' + result.status() + ': ' + (await result.text()));
}

try {
  for (let i = 0; i < 4; i++) {
    const context = await browser.newContext(i === 3 ? devices['Pixel 7'] : {
      viewport: { width: 1440, height: 900 },
    });
    contexts.push(context);
    await context.addCookies([{ name: 'probe_user', value: 'full-' + randomUUID(), url: base }]);
    const page = await context.newPage();
    page.on('pageerror', e => errors.push(e.message));
    pages.push(page);
  }
  async function api(i, path, data) {
    const response = data === undefined
      ? await contexts[i].request.get(base + path)
      : await contexts[i].request.post(base + path, { data });
    if (!response.ok()) throw new Error(path + ' returned HTTP ' + response.status());
    return response.status() === 204 ? null : response.json();
  }
  const game = (await api(0, '/api/games', { max_players: 4, password: null })).data.game_id;
  for (let i = 1; i < 4; i++) await api(i, '/api/games/' + game + '/join', { password: null });
  await api(0, '/api/games/' + game + '/start', {});
  const states = async () => Promise.all(pages.map((_, i) => api(i, '/api/games/' + game).then(r => r.data)));
  const initial = await states();
  const ids = initial.map(s => s.self_player_id);
  await Promise.all(pages.map(p => p.goto(base + '/game/' + game)));
  await Promise.all(pages.map(p => expect(p.locator('[data-hand-card]').first()).toBeVisible()));
  const stats = { plays: 0, choices: 0, discards: 0, ends: 0 };
  for (let step = 0; step < 450; step++) {
    const snapshots = await states();
    const first = snapshots[0];
    expect(snapshots.every(s => s.turn === first.turn && s.current_player_id === first.current_player_id)).toBe(true);
    if (first.winner_id !== null) {
      await Promise.all(pages.map(p => expect(p.getByRole('dialog').getByText(/Вы победили!|Победитель определён/)).toBeVisible()));
      if (errors.length) throw new Error(errors.join('\n'));
      console.log('Full four-player UI game finished:', { turns: first.turn, winner: first.winner_id, ...stats });
      break;
    }
    if (step === 449) throw new Error('Game did not finish within 450 actions');
    const choice = snapshots.find(s => s.choice?.options)?.choice;
    if (choice) {
      const actor = ids.indexOf(choice.waiting_for);
      const page = pages[actor];
      trace.push([first.turn, actor, 'choose', choice.code, choice.kind]);
      if (choice.kind === 'player') {
        await expect(page.getByRole('heading', {
          name: choice.code === 'PLACE_DOWNGRADE' ? 'Кому отправить штраф?' : 'Выберите соперника',
          exact: true,
        })).toBeVisible();
        await submit(page, 'choose', page.locator('.game-opponent-options button').first());
      } else {
        if (choice.kind === 'player_card') {
          await expect(page.getByRole('heading', { name: 'Выберите соперника', exact: true })).toBeVisible();
          await click(page, page.locator('.game-opponent-options button').first());
        }
        const title = choice.kind === 'order' ? 'Выберите следующий эффект' : choiceTitles[choice.code];
        await expect(page.getByRole('heading', { name: title, exact: true })).toBeVisible();
        if (choice.kind !== 'player_card' && choice.options[0]?.card?.name) {
          await expect(page.locator('.carousel-item.current')).toHaveAttribute(
            'aria-label', new RegExp('^' + choice.options[0].card.name.replace(/[.*+?^\${}()|[\]\\]/g, '\\$&') + ' · '),
          );
        }
        await submit(page, 'choose', page.getByRole('button', { name: 'Выбрать карту', exact: true }));
      }
      stats.choices++;
      continue;
    }
    const actor = ids.indexOf(first.current_player_id);
    const state = snapshots[actor];
    const page = pages[actor];
    expect(state.your_turn).toBe(true);
    const hand = state.players.find(p => p.id_player === ids[actor]).hand;
    if (state.available.length) {
      const card = pick(state.available);
      trace.push([first.turn, actor, 'play', card.card_id]);
      await click(page, page.locator('[data-hand-card="' + card.card_id + '"]'));
      if (card.needs_target && card.targets.length) {
        await click(page, page.getByRole('button', { name: 'Сыграть', exact: true }));
        await submit(page, 'play', page.getByRole('button', { name: 'Выбрать карту', exact: true }));
      } else {
        await submit(page, 'play', page.getByRole('button', { name: 'Сыграть', exact: true }));
      }
      await expect(page.locator('[data-hand-card="' + card.card_id + '"]')).toHaveCount(0);
      stats.plays++;
    } else if (hand.length > 7) {
      const card = pick(hand);
      trace.push([first.turn, actor, 'discard', card.card_id]);
      await click(page, page.locator('[data-hand-card="' + card.card_id + '"]'));
      await submit(page, 'discard', page.getByRole('button', { name: 'Сбросить', exact: true }));
      await expect(page.locator('[data-hand-card="' + card.card_id + '"]')).toHaveCount(0);
      stats.discards++;
    } else {
      trace.push([first.turn, actor, 'end']);
      await submit(page, 'end', page.getByRole('button', { name: 'Завершить ход' }));
      stats.ends++;
    }
  }
} catch (error) {
  console.error('Last actions:', trace.slice(-12));
  throw error;
} finally {
  await browser.close();
}
