import assert from 'node:assert/strict';
import test from 'node:test';
import { isNoChangesResponse } from '../ops/zitadel-setup-http.mjs';

test('Zitadel no-change responses are accepted only for HTTP 400', () => {
  assert.equal(isNoChangesResponse(400, 'No Changes (COMMAND-Nfh52)'), true);
  assert.equal(isNoChangesResponse(400, 'invalid action'), false);
  assert.equal(isNoChangesResponse(500, 'No Changes'), false);
});
