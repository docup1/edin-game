import type { AuthProvider } from '@/modules/auth/auth-provider';
import { passwordSignInForUser } from '@/resources/edin-password-login.server';
import { APP_BASENAME } from '@/resources/shared/app-basename';
import { env } from '@/server/infra/env.server';
import { createCookie, redirect } from 'react-router';

export const signupLoginHint = createCookie('edin-signup-login-hint', {
  path: APP_BASENAME + '/login', httpOnly: true, secure: env.NODE_ENV === 'production',
  sameSite: 'lax', secrets: [env.SESSION_SECRET], maxAge: 300,
});

export async function finishSignupLogin(
  provider: AuthProvider, request: Request, userId: string, nickname: string, password: string,
  context: { requestId?: string; organization?: string }, clearProof: string
) {
  let identifier = nickname;
  try {
    const user = await provider.getUser(userId);
    if (user?.id === userId) {
      identifier = user.verifiedEmail || nickname;
      const response = await passwordSignInForUser(provider, request, { ...user, loginName: nickname },
        password, context, nickname, true);
      if (response) {
        response.headers.append('set-cookie', clearProof);
        return response;
      }
    }
  } catch {
    // The password has already been saved. Let the player sign in manually.
  }
  const query = new URLSearchParams({ notice: 'signup-login-failed' });
  if (context.requestId) query.set('requestId', context.requestId);
  if (context.organization) query.set('organization', context.organization);
  const headers = new Headers();
  headers.append('set-cookie', clearProof);
  headers.append('set-cookie', await signupLoginHint.serialize({ identifier }));
  return redirect('/login?' + query.toString(), { headers });
}
