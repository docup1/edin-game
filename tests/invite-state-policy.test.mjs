import assert from 'node:assert/strict';
import test from 'node:test';

const policy = await import('../frontend/src/features/live/invite-state-policy.mjs').catch(() => ({}));

test('an invitation is joinable only while the lobby is open and has a free seat', () => {
  assert.equal(typeof policy.getInviteState, 'function');
  assert.equal(
    policy.getInviteState({ started: false, occupied: 1, seats: 4 }),
    'joinable',
  );
  assert.equal(policy.getInviteState({ started: false, occupied: 4, seats: 4 }), 'full');
  assert.equal(policy.getInviteState({ started: true, occupied: 1, seats: 4 }), 'started');
  assert.equal(policy.getInviteState(null), 'missing');
});

test('membership is determined from the authenticated player list without probing a forbidden game route', () => {
  assert.equal(typeof policy.getPartyAccess, 'function');
  assert.equal(policy.getPartyAccess([{ id: 12 }], 12), 'member');
  assert.equal(policy.getPartyAccess([{ id: 120 }], 12), 'invite');
  assert.equal(policy.getPartyAccess([], 12), 'invite');
});
