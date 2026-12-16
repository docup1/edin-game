import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import vm from 'node:vm';

const setup = await readFile(new URL('../ops/setup-zitadel.mjs', import.meta.url), 'utf8');
const source = setup.match(/const script = `([\s\S]*?)`;/)?.[1]
  .replaceAll('${clientId}', 'test-client')
  .replaceAll('${projectId}', 'test-project');
assert.ok(source, 'Zitadel action script is defined');

function runAction(context) {
  const claims = new Map();
  const sandbox = {
    api: { v1: { claims: { setClaim: (key, value) => claims.set(key, value) } } },
  };
  vm.runInNewContext(source, sandbox);
  sandbox.addProjectRoles({
    v1: {
      application: { getClientId: () => 'test-client' },
      ...context,
    },
  }, sandbox.api);
  return claims;
}

test('action tolerates token contexts without user grants', () => {
  const claims = runAction({ user: { grants: null } });

  assert.equal(JSON.stringify(claims.get('roles')), '[]');
});

test('action reads grants from an array and keeps only project roles', () => {
  const claims = runAction({
    user: {
      grants: [
        { projectId: 'test-project', roles: ['admin', 'user'] },
        { projectId: 'other-project', roles: ['ignored'] },
      ],
    },
  });

  assert.deepEqual([...claims.get('roles')], ['admin', 'user']);
});

test('action reads grants wrapped in a grants field', () => {
  const claims = runAction({
    user: {
      grants: {
        grants: [{ projectId: 'test-project', roles: ['admin'] }],
      },
    },
  });

  assert.deepEqual([...claims.get('roles')], ['admin']);
});

test('action falls back to top-level grants when user grants are absent', () => {
  const claims = runAction({
    grants: {
      grants: [{ projectId: 'test-project', roles: ['admin'] }],
    },
  });

  assert.deepEqual([...claims.get('roles')], ['admin']);
});

test('action ignores tokens for another OIDC client', () => {
  const claims = new Map();
  const sandbox = {
    api: { v1: { claims: { setClaim: (key, value) => claims.set(key, value) } } },
  };
  vm.runInNewContext(source, sandbox);
  sandbox.addProjectRoles({
    v1: {
      application: { getClientId: () => 'another-client' },
      user: { grants: [{ projectId: 'test-project', roles: ['admin'] }] },
    },
  }, sandbox.api);

  assert.equal(claims.has('roles'), false);
});
