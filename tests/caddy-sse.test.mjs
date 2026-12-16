import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const caddyfile = await readFile(new URL('../backend/Caddyfile', import.meta.url), 'utf8');
const lobby = await readFile(new URL('../backend/api/lobby/games.stream.get.caddy', import.meta.url), 'utf8');
const game = await readFile(new URL('../backend/api/game/game.stream.get.caddy', import.meta.url), 'utf8');

function blockAfter(source, marker) {
  const start = source.indexOf(marker);
  assert.notEqual(start, -1, `Caddyfile fragment contains ${marker}`);
  const open = source.indexOf('{', start);
  let depth = 0;
  for (let i = open; i < source.length; i++) {
    if (source[i] === '{') depth++;
    if (source[i] === '}' && --depth === 0) return source.slice(open + 1, i);
  }
  assert.fail(`Unclosed block after ${marker}`);
}

test('SSE handlers stream without a buffering reverse proxy', () => {
  for (const [source, marker] of [
    [lobby, 'handle @lobby_stream {'],
    [game, 'handle @stream {'],
  ]) {
    const block = blockAfter(source, marker);
    assert.match(block, /sql_sse\s*\{/);
    assert.doesNotMatch(block, /reverse_proxy\s*\{/);
  }
});

test('game SSE checks access before starting the stream', () => {
  const block = blockAfter(game, 'handle @stream {');
  const query = block.indexOf('sql_query access');
  const denied = block.indexOf('@denied');
  const stream = block.indexOf('sql_sse');
  assert.notEqual(query, -1);
  assert.notEqual(denied, -1);
  assert.notEqual(stream, -1);
  assert.ok(query < denied, 'access query runs before the denied matcher');
  assert.ok(denied < stream, 'denied matcher runs before the stream');
});

test('only the internal SQL listener disables timeout wrappers for SSE', () => {
  const global = blockAfter(caddyfile, '{');
  assert.match(global, /servers\s+:8080\s*\{[\s\S]*?read_body_idle\s+-1s[\s\S]*?write_idle\s+-1s/);
});
