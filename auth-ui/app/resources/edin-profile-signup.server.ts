import { readFile } from 'node:fs/promises';
import { createCookie } from 'react-router';
import { env } from '@/server/infra/env.server';

export const signupProof = createCookie('edin-signup-proof', {
  path: '/id/signup', httpOnly: true, secure: env.NODE_ENV === 'production',
  sameSite: 'lax', secrets: [env.SESSION_SECRET], maxAge: 600,
});
export { validNickname } from './edin-profile-policy';
export async function saveSignupNickname(userId: string, nickname: string) {
  const key = (await readFile(process.env.PROFILE_SIGNUP_KEY_FILE ?? '/profile-signup/key', 'utf8')).trim();
  const response = await fetch((process.env.PROFILE_WRITER_URL ?? 'http://profile-writer:3000') + '/internal/signup', {
    method: 'POST', headers: { 'content-type': 'application/json', 'x-profile-signup-key': key },
    body: JSON.stringify({ userId, nickname }), signal: AbortSignal.timeout(15000),
  });
  return response.status;
}

export async function checkSignupNickname(userId: string, nickname: string): Promise<boolean> {
  const key = (await readFile(process.env.PROFILE_SIGNUP_KEY_FILE ?? '/profile-signup/key', 'utf8')).trim();
  const response = await fetch((process.env.PROFILE_WRITER_URL ?? 'http://profile-writer:3000') + '/internal/signup/check', {
    method: 'POST', headers: { 'content-type': 'application/json', 'x-profile-signup-key': key },
    body: JSON.stringify({ userId, nickname }), signal: AbortSignal.timeout(10000),
  });
  if (!response.ok) throw new Error('Nickname check unavailable');
  const result = await response.json() as { available: boolean };
  return result.available === true;
}
