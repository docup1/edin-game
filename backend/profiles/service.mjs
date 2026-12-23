import { identityUuid } from './policy.mjs';
export { identityUuid } from './policy.mjs';
import { readFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import http from 'node:http';
import { pathToFileURL } from 'node:url';
const publicHost = new URL(process.env.OIDC_ISSUER ?? 'https://localhost:8443').host;

export function publicProfile(user, issuer) {
  const profile = user.human?.profile;
  if (!profile) return null;
  const safeName = (value) => typeof value === 'string' && !value.includes('@') ? value.trim().slice(0, 80) : '';
  const name = safeName(profile.nickName) || safeName(user.username);
  let avatar = null;
  try {
    const url = new URL(profile.avatarUrl, issuer);
    if (profile.avatarUrl && url.origin === new URL(issuer).origin && url.pathname.startsWith('/assets/v1/')) {
      avatar = url.href;
    }
  } catch { /* Invalid avatar URLs use initials. */ }
  return { name: name || null, avatar };
}

export function createResolver({ issuer, orgId, zitadelRequest, now = Date.now }) {
  let index = new Map(), indexAt = -Infinity, refreshing;
  const profiles = new Map();
  async function refreshIndex() {
    if (refreshing) return refreshing;
    refreshing = (async () => {
      const next = new Map();
      for (let offset = 0; ; offset += 100) {
        const page = await zitadelRequest({
          query: { offset: String(offset), limit: 100, asc: true },
          queries: [{ organizationIdQuery: { organizationId: orgId } }],
        });
        const users = page.result ?? [];
        for (const user of users) {
          if (user.userId && user.human) next.set(identityUuid(issuer, user.userId), user.userId);
        }
        if (users.length < 100 || offset + users.length >= Number(page.details?.totalResult ?? Infinity)) break;
      }
      index = next;
      indexAt = now();
    })().finally(() => { refreshing = undefined; });
    return refreshing;
  }
  return async function resolve(members) {
    if (now() - indexAt > 300000 || (members.some((m) => !index.has(m.user_id)) && now() - indexAt > 10000)) {
      await refreshIndex();
    }
    const ids = members.map((m) => index.get(m.user_id)).filter(Boolean);
    const missing = [...new Set(ids)].filter((id) => !profiles.has(id) || now() - profiles.get(id).at > 30000);
    if (missing.length) {
      const response = await zitadelRequest({
        query: { limit: 100 },
        queries: [{ inUserIdsQuery: { userIds: missing } }, { organizationIdQuery: { organizationId: orgId } }],
      });
      const found = new Map((response.result ?? []).map((u) => [u.userId, publicProfile(u, issuer)]));
      for (const id of missing) profiles.set(id, { value: found.get(id) ?? null, at: now() });
    }
    return members.map((m) => ({ id: m.id_player, ...(profiles.get(index.get(m.user_id))?.value ?? { name: null, avatar: null }) }));
  };
}

async function main() {
  const issuer = process.env.OIDC_ISSUER ?? 'https://localhost:8443';
  const endpoint = process.env.ZITADEL_ENDPOINT ?? 'http://zitadel:8081';
  const credentials = process.env.PROFILE_CREDENTIALS_DIR ?? '/credentials';
  const token = (await readFile(`${credentials}/token`, 'utf8')).trim();
  const orgId = (await readFile(`${credentials}/org-id`, 'utf8')).trim();
  if (!token || !orgId) throw new Error('Profile reader credentials missing');
  const resolve = createResolver({
    issuer, orgId,
    zitadelRequest: async (body) => {
      const response = await fetch(endpoint + '/v2/users', {
        method: 'POST',
        headers: {
          authorization: `Bearer ${token}`, 'content-type': 'application/json',
          host: publicHost, 'x-forwarded-host': publicHost, 'x-forwarded-proto': 'https',
          'x-zitadel-orgid': orgId,
        },
        body: JSON.stringify(body), signal: AbortSignal.timeout(10000),
      });
      if (!response.ok) throw new Error(`ZITADEL profile lookup HTTP ${response.status}`);
      return response.json();
    },
  });
  const withLocalAvatar = (profile, userId) => ({
    ...profile,
    playerId: userId,
    avatar: /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(userId) &&
      existsSync('/avatars/' + userId + '.jpg') ? '/api/profile/avatars/' + userId : profile.avatar,
  });
  http.createServer(async (req, res) => {
    res.setHeader('content-type', 'application/json');
    res.setHeader('cache-control', 'no-store');
    if (req.url === '/health' && req.method === 'GET') { res.end('{}'); return; }
    const player = /^\/api\/players\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/profile$/.exec(req.url ?? '');
    if (player && req.method === 'GET' && typeof req.headers['x-auth-subject'] === 'string') {
      try {
        const access = await fetch((process.env.GAME_MEMBERS_URL ?? 'http://caddy:8080') +
          '/internal/player-profile/' + player[1], { signal: AbortSignal.timeout(5000) });
        if (!access.ok) throw new Error('Summary unavailable');
        const { data } = await access.json();
        if (!data || data.missing) { res.writeHead(404).end('{}'); return; }
        const [profile] = await resolve([{ id_player: 0, user_id: player[1] }]);
        if (!profile.name) { res.writeHead(404).end('{}'); return; }
        res.end(JSON.stringify({ data: { ...withLocalAvatar(profile, player[1]), stats: data } }));
      } catch { res.writeHead(503).end('{}'); }
      return;
    }
    const match = /^\/api\/games\/(\d+)\/profiles$/.exec(req.url ?? '');
    const subject = req.headers['x-auth-subject'];
    if (req.method !== 'GET' || !match || typeof subject !== 'string' || !subject || subject.length > 512) {
      res.writeHead(400).end('{}'); return;
    }
    try {
      const access = await fetch(`${process.env.GAME_MEMBERS_URL ?? 'http://caddy:8080'}/internal/game-profiles/${match[1]}`, {
        headers: { 'x-auth-subject': subject }, signal: AbortSignal.timeout(5000),
      });
      if (!access.ok) { res.writeHead(access.status === 403 ? 403 : 502).end('{}'); return; }
      const { data } = await access.json();
      if (!Array.isArray(data?.players)) throw new Error('Invalid membership response');
      const profiles = await resolve(data.players);
      res.end(JSON.stringify({ data: profiles.map((profile, i) => withLocalAvatar(profile, data.players[i].user_id)) }));
    } catch (error) {
      console.error('Profile lookup failed:', error.message);
      res.writeHead(503).end('{}');
    }
  }).listen(Number(process.env.PORT ?? 3000), '127.0.0.1');
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();
