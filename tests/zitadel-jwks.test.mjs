import assert from 'node:assert/strict';
import { createPublicKey, generateKeyPairSync } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import vm from 'node:vm';

const script = await readFile(new URL('../ops/prepare-zitadel-jwks.mjs', import.meta.url), 'utf8');

function exportedHelper() {
  const start = script.indexOf('export function jwksToCaddyfile');
  assert.notEqual(start, -1, 'JWKS helper is exported');
  const end = script.indexOf('\n}\n', start) + 2;
  const helperSource = script.slice(start, end).replace('export function', 'function');
  return vm.runInNewContext(`(${helperSource})`, { createPublicKey });
}

test('active RSA signing keys become Caddy jwks key directives and PEMs', () => {
  const { publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const jwk = publicKey.export({ format: 'jwk' });
  jwk.kid = 'zitadel-key-1';
  jwk.use = 'sig';
  jwk.alg = 'RS256';
  const generated = exportedHelper()({ keys: [jwk] });

  assert.match(generated.caddyfile, /jwks key zitadel-key-1 \/credentials\/zitadel-zitadel-key-1\.pem/);
  assert.equal(generated.keys.length, 1);
  assert.equal(createPublicKey(generated.keys[0].pem).asymmetricKeyType, 'rsa');
});

test('non-signing keys and unsafe key IDs are rejected or skipped', () => {
  const { publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const jwk = publicKey.export({ format: 'jwk' });
  assert.throws(() => exportedHelper()({ keys: [{ ...jwk, kid: '../bad', use: 'sig' }] }), /key id/);
  assert.throws(() => exportedHelper()({ keys: [{ ...jwk, kid: 'enc-key', use: 'enc' }] }), /no usable signing keys/);
});
