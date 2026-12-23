const publicHost = new URL(process.env.OIDC_ISSUER ?? 'https://localhost:8443').host;
import { mkdir, readFile, writeFile } from 'node:fs/promises';

const directory = process.env.PROFILE_CREDENTIALS_DIR ?? '/credentials';
const endpoint = process.env.ZITADEL_ENDPOINT ?? 'http://zitadel:8081';
const adminToken = (await readFile('/bootstrap/admin.pat', 'utf8')).trim();
await mkdir(directory, { recursive: true, mode: 0o700 });
async function readOptional(name) {
  try { return (await readFile(`${directory}/${name}`, 'utf8')).trim(); }
  catch { return ''; }
}
async function request(method, path, body) {
  const response = await fetch(endpoint + path, {
    method,
    headers: {
      authorization: `Bearer ${adminToken}`,
      'content-type': 'application/json',
      host: publicHost,
      'x-forwarded-host': publicHost,
      'x-forwarded-proto': 'https',
    },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) throw new Error(`Profile reader setup failed at ${path} (HTTP ${response.status})`);
  return response.json();
}
const save = (name, value) => writeFile(`${directory}/${name}`, value, { mode: 0o600 });
const org = (await request('GET', '/management/v1/orgs/me')).org;
if (!org?.id) throw new Error('ZITADEL organization not found');
let userId = await readOptional('user-id');
if (!userId) {
  const users = await request('POST', '/management/v1/users/_search', {
    queries: [{ userNameQuery: { userName: 'edin-profile-reader', method: 'TEXT_QUERY_METHOD_EQUALS' } }],
  });
  if (users.result?.length) throw new Error('Profile reader username already exists without local credentials');
  userId = (await request('POST', '/management/v1/users/machine', {
      userName: 'edin-profile-reader', name: 'Edin Profile Reader',
      description: 'Read-only profile lookup for game participants',
    })).userId;
  if (!userId) throw new Error('Profile reader account was not created');
  await save('user-id', userId);
}
const members = await request('POST', '/management/v1/orgs/me/members/_search', {});
const member = members.result?.find((item) => item.userId === userId);
if (!member) {
  await request('POST', '/management/v1/orgs/me/members', { userId, roles: ['ORG_OWNER_VIEWER'] });
} else if (!member.roles?.includes('ORG_OWNER_VIEWER')) {
  await request('PUT', '/management/v1/orgs/me/members', { userId, roles: ['ORG_OWNER_VIEWER'] });
}
await save('org-id', org.id);
const expires = await readOptional('expires');
if (!(await readOptional('token')) || !expires || Date.parse(expires) < Date.now() + 30 * 86400000) {
  const expirationDate = new Date(Date.now() + 365 * 86400000).toISOString();
  const pat = await request('POST', `/management/v1/users/${encodeURIComponent(userId)}/pats`, { expirationDate });
  if (!pat.token) throw new Error('Profile reader token was not returned');
  await save('token', pat.token);
  await save('expires', expirationDate);
}
