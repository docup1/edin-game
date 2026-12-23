import test from 'node:test';
import assert from 'node:assert/strict';
import { createResolver, identityUuid, publicProfile } from '../backend/profiles/service.mjs';

const issuer = 'https://localhost:8443';
test('identity mapping matches PostgreSQL', () => {
  assert.equal(identityUuid(issuer, 'test-subject'), '9c83db01-6d3b-252a-f0d6-59ffbe5cecac');
});
test('only public names and same-origin ZITADEL avatars are returned', () => {
  assert.deepEqual(publicProfile({
    username: 'mail@example.com',
    human: { profile: { displayName: 'mail@example.com', nickName: 'Луна', avatarUrl: '/assets/v1/avatar.png' }, email: { email: 'mail@example.com' } },
  }, issuer), { name: 'Луна', avatar: issuer + '/assets/v1/avatar.png' });
  assert.deepEqual(publicProfile({ human: { profile: { avatarUrl: 'https://other.example/avatar' } } }, issuer),
    { name: null, avatar: null });
});
test('resolver returns only requested members and refreshes public profiles', async () => {
  let time = 0, calls = 0, name = 'Луна';
  const resolve = createResolver({
    issuer, orgId: 'org', now: () => time,
    zitadelRequest: async (body) => {
      calls++;
      const users = [
        { userId: '1', human: { profile: { displayName: name } } },
        { userId: '2', human: { profile: { displayName: 'Другой' } } },
      ];
      return { result: body.queries.some((q) => q.inUserIdsQuery) ? users.filter((u) =>
        body.queries[0].inUserIdsQuery.userIds.includes(u.userId)) : users };
    },
  });
  const members = [{ id_player: 5, user_id: identityUuid(issuer, '1') }, { id_player: 6, user_id: 'missing' }];
  assert.deepEqual(await resolve(members), [
    { id: 5, name: 'Луна', avatar: null }, { id: 6, name: null, avatar: null },
  ]);
  await resolve(members);
  assert.equal(calls, 2);
  time = 31000; name = 'Радуга';
  assert.equal((await resolve(members))[0].name, 'Радуга');
});
