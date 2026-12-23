import type { AuthProvider } from '@/modules/auth/auth-provider';
import { addSession, readSessions, serializeSessions, sessionEntryFromSession } from '@/modules/auth/session/cookie';
import { REQUEST_ID_PATTERN } from '@/resources/schemas/request-id';
import { resolveOrg } from '@/resources/shared/resolve-org';
import { ProviderError, type User } from '@/modules/auth/types';
import { redirect } from 'react-router';
import { trustedAppOrigin } from '@/server/infra/app-origin.server';

export function ceremonyParams(params: URLSearchParams) {
  const raw = params.get('requestId') ?? '';
  return {
    requestId: REQUEST_ID_PATTERN.test(raw) && !raw.startsWith('device_') ? raw : undefined,
    organization: params.get('organization') || undefined,
  };
}

export async function passwordSignIn(
  provider: AuthProvider, request: Request, loginName: string, password: string,
  context: { requestId?: string; organization?: string }, switchAccount = false
) {
  const user = await provider.findUser(loginName, context.organization);
  if (!user) return null;
  return passwordSignInForUser(provider, request, user, password, context, loginName, switchAccount);
}

export async function passwordSignInForUser(
  provider: AuthProvider, request: Request, user: User, password: string,
  context: { requestId?: string; organization?: string }, identifier: string, switchAccount = false
) {
  const settings = await provider.getLoginSettings(user.orgId ?? await resolveOrg(provider, context.organization));
  if (!settings.allowPassword || settings.forceMfa || settings.forceMfaLocalOnly ||
      (settings.disableLoginWithEmail && identifier.includes('@'))) return null;
  try {
    const session = await provider.createSession({ password }, {
      userId: user.id, orgId: user.orgId, requestId: context.requestId,
    });
    if (!session.factors.password?.verifiedAt || session.user?.id !== user.id) return null;
    const entry = sessionEntryFromSession(session, {
      loginName: user.loginName, organization: context.organization, requestId: context.requestId,
    });
    const previous = await readSessions(request);
    const entries = switchAccount
      ? [entry, ...previous.filter((item) => item.id !== entry.id)]
      : addSession(previous, entry);
    const headers = new Headers();
    headers.append('set-cookie', await serializeSessions(entries));
    let target: string;
    if (context.requestId) {
      target = '/authorize?' + new URLSearchParams({ requestId: context.requestId, sessionId: session.id });
    } else if (switchAccount) {
      const origin = trustedAppOrigin(request);
      const login = new URL('/auth/oauth2/zitadel', origin);
      login.searchParams.set('redirect_url', origin + '/');
      target = login.href;
    } else {
      target = '/signed-in';
    }
    return redirect(target, { headers });
  } catch (error) {
    if (error instanceof ProviderError && ['INVALID_CREDENTIALS', 'NOT_FOUND', 'FAILED_PRECONDITION', 'PERMISSION_DENIED'].includes(error.code)) return null;
    throw error;
  }
}
