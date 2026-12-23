// Exercises each mechanic through the UI of a four-player isolated game.
import { expect } from '@playwright/test';
import { launchGameBrowser } from './browser-launch.mjs';
import assert from 'node:assert/strict';
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';

const base = process.env.MECHANICS_GATEWAY_URL;
const fixture = JSON.parse(readFileSync(process.env.MECHANICS_REPORT_FILE, 'utf8'));
const output = resolve(process.env.MECHANICS_REPORT_DIR ?? '../output/playwright/mechanics-report');
mkdirSync(output, { recursive: true });
const browser = await launchGameBrowser();
const contexts = [];
const pages = [];
const results = [];
let currentCode = '';
const esc = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const buttonFor = (page, name) => page.getByRole('button', { name: new RegExp('^' + esc(name) + ' ·') });
async function state(i, game) {
  const r = await contexts[i].request.get(base + '/api/games/' + game);
  assert.equal(r.status(), 200);
  return (await r.json()).data;
}
const allStates = game => Promise.all(pages.map((_, i) => state(i, game)));
async function shot(page, name) {
  await page.screenshot({ path: resolve(output, name + '.png'), animations: 'disabled' });
}
async function event(page, action, locator) {
  const response = page.waitForResponse(r => r.url().includes('/event?do=' + action) && r.request().method() === 'POST');
  await locator.click();
  const r = await response;
  if (r.status() !== 204) {
    const body = await r.text().catch(() => 'Response body unavailable');
    assert.fail(action + ': HTTP ' + r.status() + ' ' + body);
  }
}
async function play(i, id, directTarget = false) {
  const p = pages[i];
  const card = p.locator('[data-hand-card="' + id + '"]');
  if (await card.getAttribute('aria-pressed') !== 'true') await card.click();
  const button = p.getByRole('button', { name: 'Сыграть', exact: true });
  if (directTarget) await button.click();
  else await event(p, 'play', button);
}
async function selectChoice(game, preferred, capture) {
  let selected = null;
  for (let count = 0; count < 10; count++) {
    const snapshots = await allStates(game);
    const choice = snapshots.find(s => s.choice?.options)?.choice;
    if (!choice) return selected;
    const i = snapshots.findIndex(s => s.self_player_id === choice.waiting_for);
    const page = pages[i];
    if (choice.kind === 'player') {
      await expect(page.getByRole('heading', {
        name: choice.code === 'PLACE_DOWNGRADE' ? 'Кому отправить штраф?' : 'Выберите соперника',
      })).toBeVisible();
      if (capture) { await shot(page, currentCode + '-play'); capture = false; }
      await event(page, 'choose', page.locator('.game-opponent-options button').first());
    } else {
      let options = choice.options;
      if (choice.kind === 'player_card') {
        await expect(page.getByRole('heading', { name: 'Выберите соперника' })).toBeVisible();
        const owner = choice.players[0].id;
        await page.locator('.game-opponent-options button').first().click();
        options = options.filter(o => o.owner === owner);
      }
      assert.ok(options.length);
      const index = preferred == null ? 0 : options.findIndex(o => o.id === preferred);
      assert.ok(index >= 0, 'Preferred target is unavailable: ' + preferred);
      const item = page.locator('[data-carousel-index="' + index + '"]');
      await item.click();
      await expect(item).toHaveAttribute('aria-current', 'true');
      if (capture) { await shot(page, currentCode + '-play'); capture = false; }
      selected = options[index].id;
      await event(page, 'choose', page.getByRole('button', { name: 'Выбрать карту', exact: true }));
    }
    preferred = null;
  }
  throw new Error('Choice loop');
}
async function logShot(i, code, expectedText) {
  const page = pages[i];
  await page.getByRole('button', { name: 'Меню игры' }).click();
  await page.getByRole('button', { name: 'Журнал эффектов' }).click();
  await expect(page.getByRole('dialog').getByText('Журнал эффектов')).toBeVisible();
  await expect(page.getByRole('dialog')).toContainText(expectedText);
  await shot(page, code + '-play');
}
const inHand = (s, id) => s.players.some(p => p.hand?.some(c => c.card_id === id));
const inStable = (s, id, player) => s.players.some(p => p.id_player === player && p.stable.some(c => c.card_id === id));
const inDiscard = (s, id) => s.discard.some(c => c.card_id === id);
try {
  for (const user of fixture.users) {
    const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, reducedMotion: 'reduce' });
    contexts.push(context);
    await context.addCookies([{ name: 'probe_user', value: user, url: base }]);
    pages.push(await context.newPage());
  }
  for (const spec of fixture.cases) {
    currentCode = spec.code;
    const { game, code } = spec;
    const initial = await allStates(game);
    const ids = initial.map(s => s.self_player_id);
    const actor = initial[0];
    assert.equal(actor.current_player_id, ids[0]);
    const hand = actor.players.find(p => p.id_player === ids[0]).hand;
    const stable = actor.players.find(p => p.id_player === ids[0]).stable;
    const special = code === 'TRIGGER_ON_TURN_START' || code === 'TRIGGER_ON_LEAVE_STABLE';
    const displayed = special
      ? stable.find(c => c.mechanics.includes(code))
      : hand[0];
    assert.ok(displayed, code + ': missing fixture card');
    await Promise.all(pages.map(p => p.goto(base + '/game/' + game)));
    await expect(pages[0].locator('[data-seat-player="' + ids[0] + '"]')).toBeVisible();

    // Show the actual card and its mechanics in the game card browser.
    if (special) {
      await pages[0].locator('[data-seat-player="' + ids[0] + '"]').click();
      await buttonFor(pages[0], displayed.name).click();
      await expect(pages[0].getByRole('complementary', { name: 'Описание карты' }).getByRole('heading', { name: displayed.name })).toBeVisible();
    } else {
      await pages[0].locator('[data-hand-card="' + displayed.card_id + '"]').click();
      await pages[0].getByRole('button', { name: 'Подробнее' }).click();
      await expect(pages[0].getByRole('complementary', { name: 'Описание карты' }).getByRole('heading', { name: displayed.name })).toBeVisible();
    }
    await shot(pages[0], code + '-card');
    await pages[0].getByRole('button', { name: 'Закрыть', exact: true }).click();
    let target = null;
    if (code === 'TRIGGER_ON_TURN_START') {
      for (let i = 0; i < 4; i++) {
        await event(pages[i], 'end', pages[i].getByRole('button', { name: 'Завершить ход' }));
      }
      const after = await allStates(game);
      assert.equal(after[0].current_player_id, ids[0]);
      assert.equal(after[0].players.find(p => p.id_player === ids[0]).hand.length, 2);
      assert.ok(after[0].effect_log.some(x => x.includes('берёт карты из колоды')));
      await logShot(0, code, 'берёт карты из колоды');
      results.push(spec);
      continue;
    }
    const played = code === 'TRIGGER_ON_LEAVE_STABLE' ? hand[0].card_id : displayed.card_id;
    await play(0, played, code === 'STEAL_FROM_STABLE');
    if (code === 'STEAL_FROM_STABLE') {
      const available = actor.available.find(a => a.card_id === played);
      assert.ok(available?.needs_target && available.targets.length);
      const allowed = new Set(available.targets.map(t => t.id));
      const ordered = [...actor.players.flatMap(p => p.stable), ...actor.discard].filter(c => allowed.has(c.card_id));
      target = ordered[0].card_id;
      await expect(pages[0].getByRole('button', { name: 'Выбрать карту', exact: true })).toBeVisible();
      await shot(pages[0], code + '-play');
      await event(pages[0], 'play', pages[0].getByRole('button', { name: 'Выбрать карту', exact: true }));
    } else {
      const pending = (await allStates(game)).find(s => s.choice?.options)?.choice;
      if (pending) {
        const preferred = code === 'TRIGGER_ON_LEAVE_STABLE' ? displayed.card_id : null;
        target = await selectChoice(game, preferred, true);
      }
    }
    let after = await allStates(game);
    const s = after[0];
    if (code === 'MOVE_TO_DECK') assert.ok(after[1].players.find(p => p.id_player === ids[1]).hand.some(c => c.card_id === target));
    if (['MOVE_TO_HAND','SEARCH_IN_DECK','SEARCH_IN_DISCARD'].includes(code)) {
      assert.ok(s.players.find(p => p.id_player === ids[0]).hand.some(c => c.card_id === target));
    }
    if (code === 'MOVE_TO_STABLE') assert.ok(inStable(s, target, ids[0]));
    if (['MOVE_TO_DISCARD','DISCARD_FROM_HAND','SACRIFICE_FROM_STABLE','DESTROY_IN_STABLE'].includes(code)) assert.ok(inDiscard(s, target));
    if (code === 'RETURN_TO_HAND') assert.ok(after[1].players.find(p => p.id_player === ids[1]).hand.some(c => c.card_id === target));
    if (code === 'STEAL_FROM_STABLE') assert.ok(inStable(s, target, ids[0]));
    if (code === 'DRAW_FROM_DECK') assert.equal(s.players.find(p => p.id_player === ids[0]).hand.length, 1);
    if (code === 'SHUFFLE_DECK') assert.ok(s.effect_log.includes('Колода перемешана'));
    if (code === 'SKIP_PLAYER_TURN') assert.equal(s.current_player_id, ids[2]);
    if (code === 'COUNT_AS_UNICORN' || code === 'TRIGGER_ON_ENTER_STABLE' || code === 'EXTRA_ACTION' || code === 'PROTECT_STABLE') assert.ok(inStable(s, played, ids[0]));
    if (code === 'TRIGGER_ON_ENTER_STABLE' || code === 'TRIGGER_ON_LEAVE_STABLE') {
      assert.ok(s.effect_log.some(x => x.includes('берёт карты из колоды')));
      if (code === 'TRIGGER_ON_LEAVE_STABLE') assert.ok(inDiscard(s, displayed.card_id));
    }
    if (code === 'EXTRA_ACTION') assert.ok(s.your_turn && s.actions_remaining === 1);
    if (code === 'COUNT_AS_UNICORN') {
      assert.equal(s.winner_id, ids[0]);
      await expect(pages[0].getByRole('heading', { name: 'Вы победили!' })).toBeVisible();
      await shot(pages[0], code + '-play');
    }
    if (code === 'RESTRICT_CARD_PLAY') {
      const penalty = after[1].players.find(p => p.id_player === ids[1]).stable.find(c => c.card_id === played);
      assert.ok(penalty);
      const steal = after[1].players.find(p => p.id_player === ids[1]).hand.find(c => c.mechanics.includes('STEAL_FROM_STABLE'));
      assert.ok(steal && !after[1].available.some(a => a.card_id === steal.card_id));
      await pages[1].locator('[data-hand-card="' + steal.card_id + '"]').click();
      await expect(pages[1].getByRole('button', { name: 'Сыграть', exact: true })).toBeDisabled();
      await expect(pages[1].getByText('Эта карта сейчас недоступна для розыгрыша.', { exact: false })).toBeVisible();
      await shot(pages[1], code + '-blocked');
      await pages[1].getByRole('button', { name: 'Подробнее' }).click();
      await expect(pages[1].getByRole('button', { name: 'Сыграть карту' })).toBeDisabled();
    }
    if (code === 'PROTECT_STABLE') {
      const destroy = after[1].players.find(p => p.id_player === ids[1]).hand.find(c => c.mechanics.includes('DESTROY_IN_STABLE'));
      assert.ok(destroy && after[1].your_turn);
      await play(1, destroy.card_id);
      const next = (await allStates(game)).find(x => x.choice?.options)?.choice;
      assert.equal(next.kind, 'player_card');
      assert.ok(!next.players.some(p => p.id === ids[0]), 'Protected player offered as a target');
      await selectChoice(game, null, true);
      after = await allStates(game);
      assert.ok(inStable(after[0], played, ids[0]));
    } else if (!target && !['PROTECT_STABLE','COUNT_AS_UNICORN'].includes(code) && ![
      'MOVE_TO_DECK','MOVE_TO_HAND','MOVE_TO_STABLE','MOVE_TO_DISCARD','RETURN_TO_HAND',
      'DISCARD_FROM_HAND','SACRIFICE_FROM_STABLE','DESTROY_IN_STABLE','STEAL_FROM_STABLE',
      'SEARCH_IN_DECK','SEARCH_IN_DISCARD','RESTRICT_CARD_PLAY',
    ].includes(code)) {
      const expected = code === 'DRAW_FROM_DECK' || code === 'TRIGGER_ON_ENTER_STABLE'
        ? 'берёт карты из колоды'
        : code === 'SHUFFLE_DECK' ? 'Колода перемешана'
        : code === 'SKIP_PLAYER_TURN' ? 'пропустит следующий ход' : displayed.name;
      await logShot(0, code, expected);
    }
    results.push(spec);
    console.log(code + ' OK');
  }
  assert.equal(results.length, 21);
  const lines = [
    '# Отчёт о проверке механик в игре', '',
    '21 сценарий, по четыре игрока в отдельной тестовой БД. Карты размещены заранее для воспроизводимости. Розыгрыш, выбор целей и завершение ходов выполнены в браузере. Результаты сверены с состоянием API.', '',
    'Повторить проверку из корня проекта можно командой `RUN_MECHANICS_REPORT=1 bash tests/run_mechanics_browser.sh`. Для установленного Google Chrome добавьте `PLAYWRIGHT_CHROME_CHANNEL=chrome`.', '',
    ...results.flatMap((r, i) => [
      '## ' + (i + 1) + '. ' + r.code, '', '✅ ' + r.result, '',
      '![Игровой экран ' + r.code + '](' + r.code + '-play.png)', '',
      '[Карточка и описание механик](' + r.code + '-card.png)', '',
      ...(r.code === 'RESTRICT_CARD_PLAY' ? ['![Недоступная карта](RESTRICT_CARD_PLAY-blocked.png)', ''] : []),
    ]),
  ];
  writeFileSync(resolve(output, 'report.md'), lines.join('\n'));
  console.log('Report:', resolve(output, 'report.md'));
} catch (error) {
  if (pages.length) await pages[0].screenshot({ path: resolve(output, 'failure-' + currentCode + '.png') }).catch(() => {});
  throw error;
} finally {
  await browser.close();
}
