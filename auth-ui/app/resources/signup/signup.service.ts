import type { AuthProvider } from '@/modules/auth/auth-provider';
import { ProviderError } from '@/modules/auth/types';
import { resolveOrg } from '@/resources/shared/resolve-org';
import { signupCompleteUrlTemplate } from '@/resources/verify/verify-url-template';
import { allowResend } from '@/resources/signup/signup-resend-limit';
import { logAuthEvent, hashActor } from '@/server/observability';

export interface EmailLinkSignupInput {
  email: string; firstName: string; lastName: string;
  organization?: string; requestId?: string; origin: string;
}

export async function registerEmailLinkSignup(provider: AuthProvider, input: EmailLinkSignupInput) {
  const orgId = await resolveOrg(provider, input.organization);
  const template = signupCompleteUrlTemplate({ origin: input.origin, requestId: input.requestId });
  try {
    await provider.register({
      email: input.email, firstName: input.firstName, lastName: input.lastName,
      orgId, verifyUrlTemplate: template,
    });
  } catch (error) {
    if (!(error instanceof ProviderError && error.code === 'ALREADY_EXISTS')) throw error;
    // Allow an unfinished registration to be resumed by its email owner.
    try {
      const user = await provider.findUser(input.email, orgId);
      if (user && (await provider.listAuthMethods(user.id)).length === 0 && await allowResend(input.email)) {
        await provider.resendEmailCodeWithUrl(user.id, template);
      }
    } catch (resendError) {
      logAuthEvent('signup.resend', 'failure', { actor: hashActor(input.email),
        reason: resendError instanceof ProviderError ? resendError.code : 'UNKNOWN' });
    }
  }
  logAuthEvent('signup.requested', 'success', { actor: hashActor(input.email) });
}
