import assert from 'node:assert/strict';
import test from 'node:test';
import { formatTurnCountdown, secondsUntil } from '../frontend/src/features/game/turn-clock.mjs';

test('turn countdown is based on the server deadline and clamps expired turns to zero', () => {
  assert.equal(secondsUntil('2026-12-12T12:01:30.000Z', Date.parse('2026-12-12T12:00:00.000Z')), 90);
  assert.equal(secondsUntil('2026-12-12T11:59:00.000Z', Date.parse('2026-12-12T12:00:00.000Z')), 0);
  assert.equal(secondsUntil(null, Date.parse('2026-12-12T12:00:00.000Z')), null);
});

test('turn countdown formats minutes and seconds with two digits', () => {
  assert.equal(formatTurnCountdown(90), '01:30');
  assert.equal(formatTurnCountdown(0), '00:00');
});

test('turn countdown marks an unavailable deadline', () => {
  assert.equal(formatTurnCountdown(null), '--:--');
});
