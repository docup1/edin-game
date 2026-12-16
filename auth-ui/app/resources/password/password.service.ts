import type { AuthProvider } from '@/modules/auth/auth-provider';
import type { PasswordComplexity } from '@/modules/auth/types';
import { ProviderError } from '@/modules/auth/types';
import { newPasswordSchemaFor } from '@/resources/password/password.schema';
import { verifyUrlTemplate } from '@/resources/verify/verify-url-template';
import { logAuthEvent, hashActor } from '@/server/observability';
import { constantTimeNoop } from '@/server/timing';

// ── reset (request a reset email) ─────────────────────────────────────────────

export interface RequestPasswordResetInput {
  loginName: string;
  organization?: string;
  /**
   * TRUSTED app origin (scheme + host), e.g. from trustedAppOrigin(request).
   * SECURITY: this MUST come from trusted config (PUBLIC_ORIGIN), never the
   * client-controllable request Host header — otherwise an attacker could redirect
   * a victim's reset link (and the real reset code + userId) to their own host.
   */
  origin: string;
  /** Carried through so the post-reset step can resume an OIDC/SAML ceremony. */
  requestId?: string;
}

/**
 * Enumeration-safe password-reset dispatch.
 *
 * Builds the URL template the provider embeds in the reset email. {{.Code}},
 * {{.UserID}}, {{.OrgID}} are provider-side placeholders Zitadel substitutes when
 * it sends the mail; they must stay RAW (not percent-encoded).
 *
 * ENUMERATION SAFETY: we look up the user and only call sendPasswordReset when
 * found, but BOTH branches emit the SAME audit event and yield the IDENTICAL
 * outcome. An attacker observing responses or logs cannot distinguish a known
 * account from an unknown one. The caller renders the generic check-your-email
 * response regardless of branch.
 */
export async function requestPasswordReset(
  provider: AuthProvider,
  { loginName, organization, origin, requestId }: RequestPasswordResetInput
): Promise<void> {
  const urlTemplate = verifyUrlTemplate({
    origin,
    path: '/password/new',
    requestId,
  });

  const user = await provider.findUser(loginName, organization);
  if (user) {
    await provider.sendPasswordReset(user.id, urlTemplate);
  } else {
    // constantTimeNoop: single-tick yield to avoid a trivial timing difference.
    // Full constant-time hardening (matching sendPasswordReset cost profile) is
    // a Phase 6 item (ENH-01).
    await constantTimeNoop();
  }

  // Same event regardless of branch — never branch audit on account existence.
  logAuthEvent('password.reset.requested', 'success', { actor: hashActor(loginName) });
}

// ── new (set a password from a reset code) ────────────────────────────────────

export type NewPasswordError = 'INVALID_INPUT' | 'INVALID_CREDENTIALS' | 'PASSWORD_COMPLEXITY';

export type SubmitNewPasswordResult =
  { ok: true; target: string } | { ok: false; error: NewPasswordError };

/**
 * Parse + dispatch a "set new password" submission.
 *
 * The requestId allowlist lives in `newPasswordSchema`, so a tampered
 * mid-ceremony requestId is rejected here at the boundary (→ INVALID_INPUT) and can
 * never forward into /authorize.
 *
 * On success returns the post-reset redirect target (the route performs redirect()).
 * Provider failures are mapped to friendly typed errors; non-mapped errors re-throw.
 */
export async function submitNewPassword(
  provider: AuthProvider,
  formEntries: Record<string, unknown>,
  // The org's fetched complexity policy (the route resolves the org + fetches it, then threads it
  // in) so the SERVER validation matches the policy-driven UI. Omitted → legacy min-8/no-classes.
  policy?: PasswordComplexity
): Promise<SubmitNewPasswordResult> {
  const parsed = newPasswordSchemaFor(policy).safeParse(formEntries);
  if (!parsed.success) return { ok: false, error: 'INVALID_INPUT' };

  const { code, userId, password, requestId } = parsed.data;

  try {
    await provider.setPasswordWithCode(userId, code, password);
    logAuthEvent('password.reset.completed', 'success', { userId });
    const target = requestId ? `/authorize?requestId=${requestId}` : '/login';
    return { ok: true, target };
  } catch (error) {
    logAuthEvent('password.reset.completed', 'failure', { userId });
    if (error instanceof ProviderError) {
      if (error.code === 'INVALID_CREDENTIALS') {
        // The reset code is invalid or expired — safe to surface since the code is the secret.
        return { ok: false, error: 'INVALID_CREDENTIALS' };
      }
      if (error.code === 'PASSWORD_COMPLEXITY') {
        return { ok: false, error: 'PASSWORD_COMPLEXITY' };
      }
    }
    throw error;
  }
}
