const publicHost = new URL(process.env.OIDC_ISSUER ?? 'https://localhost:8443').host;
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { randomBytes } from 'node:crypto';

const endpoint = process.env.ZITADEL_ENDPOINT ?? 'http://zitadel:8081';
const admin = (await readFile('/bootstrap/admin.pat', 'utf8')).trim();
const dir = process.env.PROFILE_CREDENTIALS_DIR ?? '/credentials';
const secretDir = process.env.PROFILE_SIGNUP_DIR ?? '/signup';
await mkdir(dir, { recursive: true, mode: 0o700 });
await mkdir(secretDir, { recursive: true, mode: 0o700 });
async function optional(path) {
  try { return (await readFile(path, 'utf8')).trim(); } catch { return ''; }
}
async function save(path, value) { await writeFile(path, value, { mode: 0o600 }); }
async function request(method, path, body) {
  const response = await fetch(endpoint + path, {
    method, headers: { authorization: 'Bearer ' + admin, 'content-type': 'application/json',
      host: publicHost, 'x-forwarded-host': publicHost, 'x-forwarded-proto': 'https' },
    body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) throw new Error('ZITADEL setup failed: ' + path + ' (' + response.status + ')');
  return response.json();
}
const orgId = (await request('GET', '/management/v1/orgs/me')).org.id;
let userId = await optional(dir + '/user-id');
if (!userId) {
  const found = await request('POST', '/management/v1/users/_search', {
    queries: [{ userNameQuery: { userName: 'edin-profile-writer', method: 'TEXT_QUERY_METHOD_EQUALS' } }],
  });
  if (found.result?.length) throw new Error('Profile writer exists without local credentials');
  userId = (await request('POST', '/management/v1/users/machine', {
    userName: 'edin-profile-writer', name: 'Edin Profile Writer',
    description: 'Updates player profiles for the game',
  })).userId;
  await save(dir + '/user-id', userId);
}
const members = await request('POST', '/management/v1/orgs/me/members/_search', {});
const member = members.result?.find((item) => item.userId === userId);
if (!member) await request('POST', '/management/v1/orgs/me/members', { userId, roles: ['ORG_USER_MANAGER'] });
else if (!member.roles?.includes('ORG_USER_MANAGER'))
  await request('PUT', '/management/v1/orgs/me/members', { userId, roles: ['ORG_USER_MANAGER'] });
await save(dir + '/org-id', orgId);
const expires = await optional(dir + '/expires');
if (!(await optional(dir + '/token')) || !expires || Date.parse(expires) < Date.now() + 30 * 86400000) {
  const expirationDate = new Date(Date.now() + 365 * 86400000).toISOString();
  const pat = await request('POST', '/management/v1/users/' + encodeURIComponent(userId) + '/pats', { expirationDate });
  if (!pat.token) throw new Error('Profile writer token missing');
  await save(dir + '/token', pat.token);
  await save(dir + '/expires', expirationDate);
}
if (!(await optional(secretDir + '/key'))) await save(secretDir + '/key', randomBytes(32).toString('hex'));
