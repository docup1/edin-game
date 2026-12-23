import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const script = readFileSync(new URL('../frontend/public/appearance.js', import.meta.url), 'utf8');

function start(session, preferences, random) {
  const attributes = new Set();
  const root = {
    dataset: {},
    toggleAttribute(name, value) {
      if (value) attributes.add(name);
      else attributes.delete(name);
    },
  };
  runInNewContext(script, {
    document: { documentElement: root },
    sessionStorage: {
      getItem: key => session.get(key) ?? null,
      setItem: (key, value) => session.set(key, value),
    },
    localStorage: { getItem: () => JSON.stringify(preferences) },
    Math: { random: () => random, floor: Math.floor },
  });
  return { world: root.dataset.world, disabled: attributes.has('data-world-off') };
}

test('world survives navigation and respects the background preference', () => {
  const session = new Map();
  const first = start(session, {}, 0.1);
  assert.equal(first.world, 'rainbow');
  assert.deepEqual(start(session, { backgrounds: false }, 0.9), {
    world: 'rainbow', disabled: true,
  });
  assert.equal(start(new Map(), {}, 0.9).world, 'ice');
});

test('auth and game use the same session selection', () => {
  assert.equal(readFileSync(new URL('../auth-ui/app/appearance.js', import.meta.url), 'utf8'), script);
});
