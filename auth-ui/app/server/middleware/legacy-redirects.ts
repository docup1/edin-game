import type { MiddlewareHandler } from 'hono';
export function legacyRedirectTarget(pathname: string, search: string): string | null {
  const match = /^\/ui\/v2\/login(\/.*)?$/.exec(pathname);
  if (!match) return null;
  const path = match[1] ?? '';
  const target = ['/register', '/signup'].includes(path) ? '/signup'
    : path === '/password/reset' ? '/password/reset' : '/login';
  return '/id' + target + search;
}
export const legacyRedirects: MiddlewareHandler = async (c, next) => {
  const url = new URL(c.req.url);
  const target = legacyRedirectTarget(url.pathname, url.search);
  if (target) return c.redirect(target, 301);
  await next();
};
