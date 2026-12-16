import { AuthPage } from '@/components/edin/auth-page';
import { identifyUser } from '@/modules/analytics/rybbit';
import { resolveSignedIn } from '@/resources/session';
import { providerForRequest } from '@/server/auth-context.server';
import { loaderCsrf } from '@/server/csrf';
import { env } from '@/server/infra/env.server';
import { useEffect } from 'react';
import { data, redirect, useLoaderData, type LoaderFunctionArgs } from 'react-router';
import type { MetaFunction } from 'react-router';

export const meta: MetaFunction = () => [{ title: 'Signed in' }];

export async function loader({ request }: LoaderFunctionArgs) {
  const provider = providerForRequest(request);
  const outcome = await resolveSignedIn(provider, request, {
    consoleUrl: `${env.ZITADEL_API_URL}/ui/console`,
    defaultAppUrl: env.DEFAULT_APP_URL,
  });

  // Ceremony hand-back (OIDC/SAML → /authorize, device_ → the /device/authorize consent screen)
  // or a configured post-login destination. A device grant is NEVER auto-completed here — it
  // routes to the CSRF-protected /device/authorize consent screen (see resolveSignedIn).
  if (outcome.kind === 'redirect') return redirect(outcome.location);

  // Terminal "You are signed in" page — mint a CSRF token for the sign-out form.
  const { csrfToken, headers } = await loaderCsrf(request);
  return data({ loginName: outcome.loginName, userId: outcome.userId, csrfToken }, { headers });
}

export default function SignedIn() {
  const { loginName, userId, csrfToken } = useLoaderData<typeof loader>();
  useEffect(() => { if (userId) identifyUser(userId); }, [userId]);
  return <AuthPage title="Вы вошли" description={loginName ? `Аккаунт ${loginName}` : undefined}>
    <a className="edin-link" href="/">Вернуться в игру</a>
    <form method="post" action="/id/logout?index">
      <input type="hidden" name="csrf" value={csrfToken} />
      <button type="submit">Выйти</button>
    </form>
  </AuthPage>;
}
