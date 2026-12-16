import type { AuthProvider } from '@/modules/auth/auth-provider';
import { addSession, readSessions, serializeSessions, sessionEntryFromSession } from '@/modules/auth/session/cookie';
import { REQUEST_ID_PATTERN } from '@/resources/schemas/request-id';
import { resolveOrg } from '@/resources/shared/resolve-org';
import { ProviderError } from '@/modules/auth/types';
import { redirect } from 'react-router';

export function ceremonyParams(params: URLSearchParams) {
  const raw = params.get('requestId') ?? '';
  return {
    requestId: REQUEST_ID_PATTERN.test(raw) && !raw.startsWith('device_') ? raw : undefined,
    organization: params.get('organization') || undefined,
  };
}

export async function passwordSignIn(
  provider: AuthProvider, request: Request, loginName: string, password: string,
  context: { requestId?: string; organization?: string }
) {
  const user = await provider.findUser(loginName, context.organization);
  if (!user) return null;
  const settings = await provider.getLoginSettings(user.orgId ?? await resolveOrg(provider, context.organization));
  if (!settings.allowPassword || settings.forceMfa || settings.forceMfaLocalOnly ||
      settings.disableLoginWithEmail) return null;
  try {
    const session = await provider.createSession({ password }, {
      userId: user.id, orgId: user.orgId, requestId: context.requestId,
    });
    if (!session.factors.password?.verifiedAt || session.user?.id !== user.id) return null;
    const entries = addSession(await readSessions(request), sessionEntryFromSession(session, {
      loginName: user.loginName, organization: context.organization, requestId: context.requestId,
    }));
    const headers = new Headers();
    headers.append('set-cookie', await serializeSessions(entries));
    const target = context.requestId
      ? '/authorize?' + new URLSearchParams({ requestId: context.requestId, sessionId: session.id })
      : '/signed-in';
    return redirect(target, { headers });
  } catch (error) {
    if (error instanceof ProviderError && ['INVALID_CREDENTIALS', 'NOT_FOUND', 'FAILED_PRECONDITION', 'PERMISSION_DENIED'].includes(error.code)) return null;
    throw error;
  }
}
