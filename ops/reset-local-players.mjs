import { readFile, unlink } from 'node:fs/promises';
import { createHash } from 'node:crypto';

if (process.env.OIDC_ISSUER !== 'https://localhost:8443' ||
    process.env.ZITADEL_ENDPOINT !== 'http://zitadel:8081')
  throw new Error('Reset is allowed only for the local Compose stack');
const execute = process.argv.includes('--execute');
const token = (await readFile('/bootstrap/admin.pat', 'utf8')).trim();
async function request(method, route, body) {
  const response = await fetch(process.env.ZITADEL_ENDPOINT + route, {
    method, headers: { authorization: 'Bearer ' + token, 'content-type': 'application/json',
      host: 'localhost:8443', 'x-forwarded-host': 'localhost:8443', 'x-forwarded-proto': 'https' },
    body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) throw new Error('ZITADEL request failed: ' + route + ' (' + response.status + ')');
  return response.json();
}
async function all(route, extra = {}) {
  const result = [];
  for (let offset = 0; ; offset += 100) {
    const page = await request('POST', route, { ...extra, query: { offset: String(offset), limit: 100, asc: true } });
    const rows = page.result ?? [];
    result.push(...rows);
    if (rows.length < 100 || result.length >= Number(page.details?.totalResult ?? Infinity)) return result;
  }
}
const orgId = (await request('GET', '/management/v1/orgs/me')).org.id;
const members = await all('/management/v1/orgs/me/members/_search');
const grants = await all('/management/v1/users/grants/_search');
const protectedIds = new Set([
  ...members.map((m) => m.userId),
  ...grants.filter((g) => (g.roleKeys ?? []).includes('admin')).map((g) => g.userId),
]);
const users = await all('/v2/users', { queries: [{ organizationIdQuery: { organizationId: orgId } }] });
const players = users.filter((u) => u.human && u.details?.resourceOwner === orgId && !protectedIds.has(u.userId));
console.log(`Local players: ${players.length}; protected organization members/admins: ${protectedIds.size}`);
if (!execute) process.exit(0);
for (const player of players) {
  await request('DELETE', '/v2/users/' + encodeURIComponent(player.userId));
  const issuer = process.env.OIDC_ISSUER;
  const hash = createHash('sha256').update(`${[...issuer].length}:${issuer}${player.userId}`).digest('hex').slice(0, 32);
  const id = `${hash.slice(0, 8)}-${hash.slice(8, 12)}-${hash.slice(12, 16)}-${hash.slice(16, 20)}-${hash.slice(20)}`;
  await unlink('/avatars/' + id + '.jpg').catch((error) => { if (error.code !== 'ENOENT') throw error; });
}
console.log('Local player accounts removed: ' + players.length);
