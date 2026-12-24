import http from 'node:http';
import { randomUUID, timingSafeEqual } from 'node:crypto';
import { identityUuid, validNickname } from './policy.mjs';
import { readFile, writeFile, rename, mkdir } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import path from 'node:path';

const issuer = process.env.OIDC_ISSUER ?? 'https://localhost:8443';
const publicHost = new URL(issuer).host;
const endpoint = process.env.ZITADEL_ENDPOINT ?? 'http://zitadel:8081';
const credentials = process.env.PROFILE_CREDENTIALS_DIR ?? '/credentials';
const token = (await readFile(`${credentials}/token`, 'utf8')).trim();
const orgId = (await readFile(`${credentials}/org-id`, 'utf8')).trim();
const signupKey = (await readFile(`${process.env.PROFILE_SIGNUP_DIR ?? '/signup'}/key`, 'utf8')).trim();
const avatarDir = process.env.PROFILE_AVATAR_DIR ?? '/avatars';
await mkdir(avatarDir, { recursive: true });

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
function respond(res, status, data) {
  res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
  res.end(JSON.stringify(data));
}
async function body(req) {
  let length = 0;
  const chunks = [];
  for await (const chunk of req) {
    length += chunk.length;
    if (length > 360000) throw Object.assign(new Error('Слишком большой файл.'), { status: 413 });
    chunks.push(chunk);
  }
  try { return JSON.parse(Buffer.concat(chunks).toString('utf8')); }
  catch { throw Object.assign(new Error('Некорректный запрос.'), { status: 400 }); }
}
async function zitadel(method, route, data) {
  const response = await fetch(endpoint + route, {
    method, headers: { authorization: 'Bearer ' + token, 'content-type': 'application/json',
      host: publicHost, 'x-forwarded-host': publicHost, 'x-forwarded-proto': 'https' },
    body: data === undefined ? undefined : JSON.stringify(data), signal: AbortSignal.timeout(10000),
  });
  if (!response.ok) {
    const status = response.status === 409 ? 409 : response.status === 404 ? 404 : 502;
    throw Object.assign(new Error(status === 409 ? 'Этот ник уже занят.' : 'ZITADEL не выполнил запрос.'), { status });
  }
  return response.json();
}
async function getHuman(id) {
  if (!/^[a-zA-Z0-9_-]{1,200}$/.test(id)) throw Object.assign(new Error('Нет доступа.'), { status: 403 });
  const { user } = await zitadel('GET', '/v2/users/' + encodeURIComponent(id));
  if (!user?.human || user.details?.resourceOwner !== orgId)
    throw Object.assign(new Error('Нет доступа.'), { status: 403 });
  return user;
}
function keyMatches(value) {
  if (typeof value !== 'string') return false;
  const a = Buffer.from(value), b = Buffer.from(signupKey);
  return a.length === b.length && timingSafeEqual(a, b);
}
// Accept only a bounded JPEG. Strip application metadata, including EXIF.
function cleanJpeg(bytes) {
  if (bytes.length > 256000 || bytes.length < 20 || bytes[0] !== 0xff || bytes[1] !== 0xd8 ||
      bytes.at(-2) !== 0xff || bytes.at(-1) !== 0xd9) throw new Error('Некорректное фото.');
  const parts = [bytes.subarray(0, 2)];
  let offset = 2, dimensions = false;
  while (offset + 4 <= bytes.length) {
    if (bytes[offset] !== 0xff) break;
    const marker = bytes[offset + 1], size = bytes.readUInt16BE(offset + 2);
    if (size < 2 || offset + 2 + size > bytes.length) break;
    if (marker === 0xc0 || marker === 0xc2) {
      if (size < 8) break;
      const height = bytes.readUInt16BE(offset + 5), width = bytes.readUInt16BE(offset + 7);
      if (!width || !height || width > 512 || height > 512) break;
      dimensions = true;
    }
    if (marker === 0xda) {
      if (!dimensions) break;
      parts.push(bytes.subarray(offset));
      return Buffer.concat(parts);
    }
    if (!(marker >= 0xe0 && marker <= 0xef) && marker !== 0xfe) parts.push(bytes.subarray(offset, offset + 2 + size));
    offset += 2 + size;
  }
  throw new Error('Некорректное фото.');
}
async function update(id, input) {
  const user = await getHuman(id);
  const nickname = input.nickname;
  const name = input.name;
  if (nickname !== undefined && !validNickname(nickname)) throw Object.assign(new Error('Ник должен содержать 3–24 буквы, цифры или _. '), { status: 422 });
  if (name !== undefined && (typeof name !== 'string' || !name.trim() || name.trim().length > 80 || /[\u0000-\u001f]/u.test(name)))
    throw Object.assign(new Error('Проверьте имя.'), { status: 422 });
  const profile = {};
  const current = user.human.profile ?? {};
  if (name !== undefined && current.givenName !== name.trim()) profile.givenName = name.trim();
  if (nickname !== undefined && current.nickName !== nickname) profile.nickName = nickname;
  if (nickname !== undefined && current.displayName !== nickname) profile.displayName = nickname;
  const changeLogin = nickname !== undefined && user.username !== nickname;
  if (changeLogin || Object.keys(profile).length) await zitadel('PATCH', '/v2/users/' + encodeURIComponent(id), {
    ...(changeLogin ? { username: nickname } : {}),
    ...(Object.keys(profile).length ? { human: { profile } } : {}),
  });
  return { loginChanged: changeLogin };
}
http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url ?? '/', 'http://profile-writer');
    if (url.pathname === '/health' && req.method === 'GET') return respond(res, 200, {});
    if (url.pathname === '/internal/signup/check' && req.method === 'POST') {
      if (!keyMatches(req.headers['x-profile-signup-key'])) return respond(res, 403, { message: 'Нет доступа.' });
      const input = await body(req);
      if (!validNickname(input.nickname) || typeof input.userId !== 'string')
        return respond(res, 422, { message: 'Проверьте ник.' });
      const user = await getHuman(input.userId);
      if (!user.human.email?.isVerified) return respond(res, 403, { message: 'Email не подтверждён.' });
      const matches = await zitadel('POST', '/management/v1/users/_search', {
        queries: [{ userNameQuery: { userName: input.nickname, method: 'TEXT_QUERY_METHOD_EQUALS_IGNORE_CASE' } }],
      });
      const available = !(matches.result ?? []).some((match) => (match.id ?? match.userId) !== input.userId);
      return respond(res, 200, { available });
    }
    if (url.pathname === '/internal/signup' && req.method === 'POST') {
      if (!keyMatches(req.headers['x-profile-signup-key'])) return respond(res, 403, { message: 'Нет доступа.' });
      const input = await body(req);
      if (!validNickname(input.nickname) || typeof input.userId !== 'string') return respond(res, 422, { message: 'Проверьте ник.' });
      const user = await getHuman(input.userId);
      if (!user.human.email?.isVerified) return respond(res, 403, { message: 'Email не подтверждён.' });
      return respond(res, 200, await update(input.userId, { nickname: input.nickname }));
    }
    const subject = req.headers['x-auth-subject'];
    if (typeof subject !== 'string' || !subject) return respond(res, 401, { message: 'Требуется вход.' });
    if (url.pathname === '/api/profile/me' && req.method === 'GET') {
      const user = await getHuman(subject), profile = user.human.profile ?? {};
      const avatarId = identityUuid(issuer, subject);
      return respond(res, 200, { name: profile.givenName ?? '', nickname: profile.nickName || user.username,
        avatar: existsSync(path.join(avatarDir, avatarId + '.jpg')) ? '/api/profile/avatars/' + avatarId : null });
    }
    if (url.pathname === '/api/profile/me' && req.method === 'PATCH') {
      return respond(res, 200, await update(subject, await body(req)));
    }
    if (url.pathname === '/api/profile/me/avatar' && req.method === 'PUT') {
      await getHuman(subject);
      const input = await body(req);
      if (typeof input.image !== 'string' || !/^[A-Za-z0-9+/]+={0,2}$/.test(input.image))
        return respond(res, 422, { message: 'Некорректное фото.' });
      let image;
      try { image = cleanJpeg(Buffer.from(input.image, 'base64')); }
      catch { return respond(res, 422, { message: 'Некорректное фото.' }); }
      const file = path.join(avatarDir, identityUuid(issuer, subject) + '.jpg');
      const temp = file + '.' + randomUUID();
      await writeFile(temp, image, { mode: 0o600 });
      await rename(temp, file);
      return respond(res, 200, {});
    }
    const avatar = /^\/api\/profile\/avatars\/([^/]+)$/.exec(url.pathname);
    if (avatar && req.method === 'GET' && uuid.test(avatar[1])) {
      let image;
      try { image = await readFile(path.join(avatarDir, avatar[1] + '.jpg')); }
      catch { return respond(res, 404, { message: 'Фото отсутствует.' }); }
      res.writeHead(200, { 'content-type': 'image/jpeg', 'cache-control': 'private, no-store', 'x-content-type-options': 'nosniff' });
      return res.end(image);
    }
    respond(res, 404, { message: 'Не найдено.' });
  } catch (error) {
    respond(res, error.status ?? 503, { message: error.status ? error.message : 'Не удалось сохранить профиль.' });
  }
}).listen(Number(process.env.PORT ?? 3000), '127.0.0.1');
