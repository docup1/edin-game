import { type RouteConfig, index, route } from '@react-router/dev/routes';

// Only password and email recovery ceremonies are exposed.
export default [
  index('routes/_index.tsx'),
  route('authorize', 'routes/authorize/index.tsx'),
  route('login', 'routes/edin-login.tsx'),
  route('start', 'routes/edin-start.tsx'),
  route('auth-recovery', 'routes/edin-auth-recovery.tsx'),
  route('signup', 'routes/edin-signup.tsx'),
  route('signup/complete', 'routes/edin-signup-complete.tsx'),
  route('signup/check', 'routes/edin-signup-check.tsx'),
  route('password/reset', 'routes/edin-reset.tsx'),
  route('password/new', 'routes/edin-password.tsx'),
  route('logout', 'routes/logout/index.tsx'),
  route('logout/success', 'routes/logout/success.tsx'),
  route('signed-in', 'routes/signed-in.tsx'),
  route('error', 'routes/error.tsx'),
  route('*', 'routes/catchall.tsx'),
] satisfies RouteConfig;
