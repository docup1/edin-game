import test from 'node:test';
import assert from 'node:assert/strict';
import { identityUuid, validNickname } from '../backend/profiles/policy.mjs';

test('nicknames accept normalized Cyrillic, Latin, digits and underscore', () => {
  for (const value of ['Архимаг', 'Wizard_42', 'Ёжик', 'abc', 'a'.repeat(24)])
    assert.equal(validNickname(value), true, value);
  for (const value of ['', 'ab', 'a'.repeat(25), 'a b', 'a@b', '😀abc', 'Е\u0308жик', null])
    assert.equal(validNickname(value), false, String(value));
});

test('identity mapping is stable and scoped to the issuer', () => {
  assert.equal(identityUuid('https://localhost:8443', 'test-subject'), '9c83db01-6d3b-252a-f0d6-59ffbe5cecac');
  assert.notEqual(identityUuid('https://a', 'subject'), identityUuid('https://b', 'subject'));
});
