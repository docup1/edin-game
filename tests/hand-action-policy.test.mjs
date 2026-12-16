import assert from 'node:assert/strict';
import test from 'node:test';
import { getHandActionState } from '../frontend/src/features/game/hand-action-policy.mjs';

test('a player with more than seven cards must discard before ending the turn', () => {
  assert.deepEqual(getHandActionState(8, true, true, false), {
    overLimit: true,
    canDiscardSelected: true,
    canEndTurn: false,
  });
});

test('a player at the hand limit can end their turn without discarding', () => {
  assert.deepEqual(getHandActionState(7, true, true, false), {
    overLimit: false,
    canDiscardSelected: false,
    canEndTurn: true,
  });
});

test('only the active player can discard and pending actions stay disabled', () => {
  assert.deepEqual(getHandActionState(8, true, false, false), {
    overLimit: true,
    canDiscardSelected: false,
    canEndTurn: false,
  });
  assert.deepEqual(getHandActionState(8, true, true, true), {
    overLimit: true,
    canDiscardSelected: false,
    canEndTurn: false,
  });
});
