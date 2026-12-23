import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const gameArt = new URL('../public/art/loading/', import.meta.url);
const authArt = new URL('../../auth-ui/public/images/loading/', import.meta.url);

test('game and authentication use identical loading artwork', () => {
  for (const name of ['cards.svg', 'cards-still.svg']) {
    assert.equal(readFileSync(new URL(name, gameArt), 'utf8'), readFileSync(new URL(name, authArt), 'utf8'));
  }
});

test('animated artwork respects reduced motion and still artwork has no animation', () => {
  const animated = readFileSync(new URL('cards.svg', gameArt), 'utf8');
  const still = readFileSync(new URL('cards-still.svg', gameArt), 'utf8');
  assert.match(animated, /prefers-reduced-motion:reduce/);
  assert.match(animated, /@keyframes/);
  assert.doesNotMatch(still, /animation|@keyframes/);
});
