import { createCookie, redirect } from 'react-router';
import { env } from '@/server/infra/env.server';

// Only game pages are valid return destinations.
export function gameReturnUrl(value: string | null | undefined, origin: string): string {
  const fallback = new URL('/', origin).href;
  if (!value) return fallback;
  try {
    const url = new URL(value, origin);
    if (url.origin !== new URL(origin).origin || url.username || url.password ||
        !/^\/(?:$|(?:profile(?:\/edit)?|games|information|settings)$|(?:game|lobby)\/\d+$|players\/[a-f0-9-]+$)/u.test(url.pathname))
      return fallback;
    return url.href;
  } catch {
    return fallback;
  }
}

export const gameAuthReturn = createCookie('edin-auth-return', {
  path: '/id', httpOnly: true, secure: env.NODE_ENV === 'production',
  sameSite: 'lax', secrets: [env.SESSION_SECRET], maxAge: 1800,
});

export function gameLoginRedirect(origin: string, destination: string, cookie: string) {
  const login = new URL('/auth/oauth2/zitadel', origin);
  login.searchParams.set('redirect_url', gameReturnUrl(destination, origin));
  return redirect(login.href, { headers: { 'set-cookie': cookie, 'cache-control': 'no-store' } });
}
