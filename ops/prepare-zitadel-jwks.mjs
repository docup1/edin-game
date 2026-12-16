import { createPublicKey } from 'node:crypto';
import { request } from 'node:http';
import { mkdir, readdir, rm, writeFile } from 'node:fs/promises';

export function jwksToCaddyfile(jwks) {
  if (!Array.isArray(jwks?.keys)) throw new Error('Zitadel returned an invalid JWKS document');

  const keys = [];
  for (const key of jwks.keys) {
    if (key.use && key.use !== 'sig') continue;
    if (key.alg && !['RS256', 'RS384', 'RS512', 'ES256', 'ES384', 'ES512', 'EdDSA'].includes(key.alg)) continue;
    if (!key.kid || !/^[A-Za-z0-9._-]+$/.test(key.kid)) throw new Error(`Invalid Zitadel signing key id: ${key.kid}`);
    const pem = createPublicKey({ key, format: 'jwk' }).export({ format: 'pem', type: 'spki' }).toString();
    keys.push({ id: key.kid, pem });
  }
  if (keys.length === 0) throw new Error('Zitadel JWKS has no usable signing keys');

  return {
    keys,
    caddyfile: keys.map(({ id }) => `jwks key ${id} /credentials/zitadel-${id}.pem`).join('\n'),
  };
}

const endpoint = new URL(process.env.ZITADEL_ENDPOINT ?? 'http://zitadel:8081');
const outputDir = process.env.OIDC_CREDENTIALS_DIR ?? '/credentials';
const jwks = await new Promise((resolve, reject) => {
  const req = request(new URL('/oauth/v2/keys', endpoint), {
    headers: { Host: process.env.ZITADEL_PUBLIC_HOST ?? 'localhost:8443' },
    timeout: 10_000,
  }, (response) => {
    let body = '';
    response.setEncoding('utf8');
    response.on('data', (chunk) => { body += chunk; });
    response.on('end', () => {
      if (response.statusCode !== 200) return reject(new Error(`Zitadel JWKS request failed with HTTP ${response.statusCode}`));
      try {
        resolve(JSON.parse(body));
      } catch (error) {
        reject(error);
      }
    });
  });
  req.on('timeout', () => req.destroy(new Error('Zitadel JWKS request timed out')));
  req.on('error', reject);
  req.end();
});

const generated = jwksToCaddyfile(jwks);
await mkdir(outputDir, { recursive: true });
for (const name of await readdir(outputDir)) {
  if (name.startsWith('zitadel-') && name.endsWith('.pem')) await rm(`${outputDir}/${name}`);
}
for (const { id, pem } of generated.keys) {
  await writeFile(`${outputDir}/zitadel-${id}.pem`, pem, { mode: 0o444 });
}
await writeFile(`${outputDir}/zitadel-jwks.caddy`, generated.caddyfile, { mode: 0o444 });
console.log(`Prepared ${generated.keys.length} Zitadel signing key(s)`);
