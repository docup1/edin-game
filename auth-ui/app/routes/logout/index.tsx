import { AuthPage } from '@/components/edin/auth-page';
import { AuthFormFields } from '@/components/auth-form/auth-form-fields';
import { mostRecent, readSessions } from '@/modules/auth/session/cookie';
import {
  performLogout,
  logoutOutcomeToResponse,
  completeOidcLogout,
  validatePostLogoutRedirect,
} from '@/resources/session';
import { APP_BASENAME } from '@/resources/shared/app-basename';
import { providerForRequest } from '@/server/auth-context.server';
import { assertCsrf, loaderCsrf } from '@/server/csrf';
import { logAuthEvent } from '@/server/observability';
import {
  data,
  redirect,
  useLoaderData,
  type ActionFunctionArgs,
  type LoaderFunctionArgs,
} from 'react-router';
import type { MetaFunction } from 'react-router';

export const meta: MetaFunction = () => [{ title: 'Выход — Единорожий переполох' }];

/** Hidden form value that asks the POST to sign out of every account in this browser. */
const SCOPE_ALL = 'all';

export async function loader({ request }: LoaderFunctionArgs) {
  const url = new URL(request.url);

  // Zitadel's end_session bounces here with a logout_token. The token is NOT trusted as proof of
  // anything: any page can trigger this GET, so it never touches sessions. It renders the same
  // confirm page as the no-token path, and the sign-out-of-all runs only from the CSRF-protected
  // POST below (scope=all). The validated post_logout_redirect rides along in the form action.
  const endSessionAll = url.searchParams.has('logout_token');
  if (endSessionAll) {
    logAuthEvent('logout', 'failure', { reason: 'logout_token_unverified' });
  }

  const sessions = await readSessions(request);
  const postLogoutRedirect = endSessionAll ? validatePostLogoutRedirect(request) : null;
  // Nothing to sign out of: skip the confirm click and go straight to the (allowlist-validated)
  // destination, as the end_session handshake did before. No session state is touched.
  if (endSessionAll && sessions.length === 0) {
    return redirect(postLogoutRedirect ?? '/logout/success');
  }

  const { csrfToken, headers } = await loaderCsrf(request);
  // Show which account is being signed out of, mirroring password/change.tsx's pattern.
  // Empty string (no active session) falls back to the generic confirm copy below.
  const loginName = mostRecent(sessions)?.loginName ?? '';
  return data({ csrfToken, loginName, endSessionAll, postLogoutRedirect }, { headers });
}

export async function action({ request }: ActionFunctionArgs) {
  const form = await request.formData();
  await assertCsrf(request, form); // CSRF on the state-changing POST

  const provider = providerForRequest(request);
  // scope=all: the end_session handshake, confirmed by the user — every session in the cookie.
  const outcome =
    form.get('scope') === SCOPE_ALL
      ? await completeOidcLogout(provider, request)
      : await performLogout(provider, request);
  return logoutOutcomeToResponse(outcome);
}

/** The confirm form for the end_session handshake: posts scope=all, keeps the redirect target. */
function EndSessionForm({
  csrf,
  postLogoutRedirect,
}: {
  csrf: string;
  postLogoutRedirect: string | null;
}) {
  const query = new URLSearchParams({ index: '' });
  if (postLogoutRedirect) query.set('post_logout_redirect', postLogoutRedirect);
  return (
    <form method="post" action={`${APP_BASENAME}/logout?${query.toString()}`}>
      <AuthFormFields csrf={csrf} />
      <input type="hidden" name="scope" value={SCOPE_ALL} />
      <button type="submit">Выйти</button>
    </form>
  );
}

export default function Logout() {
  const { csrfToken, loginName, endSessionAll, postLogoutRedirect } = useLoaderData<typeof loader>();
  return <AuthPage title="Выйти из аккаунта?" description={loginName ? `Аккаунт ${loginName}` : undefined}>
    {endSessionAll ? <EndSessionForm csrf={csrfToken} postLogoutRedirect={postLogoutRedirect} /> :
      <form method="post" action="/id/logout?index">
        <input type="hidden" name="csrf" value={csrfToken} />
        <button type="submit">Выйти</button>
      </form>}
    <div className="edin-links"><a className="edin-link" href="/">Вернуться в игру</a></div>
  </AuthPage>;
}
