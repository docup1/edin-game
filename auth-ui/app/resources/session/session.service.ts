import type { AuthProvider } from '@/modules/auth/auth-provider';
import { readSessions, mostRecent } from '@/modules/auth/session/cookie';
import { postLoginDestinationWithSource } from '@/resources/login/post-login-destination';
import { resolveOrg } from '@/resources/shared/resolve-org';
import { logAuthEvent } from '@/server/observability';

export type SignedInOutcome =
  | { kind: 'redirect'; location: string }
  | { kind: 'page'; loginName: string | null; userId: string | null };

/**
 * Config the /signed-in loader needs from the route (env values are owned by the route's
 * `env` import so the service stays free of env-loading side effects and is easy to test).
 */
export interface SignedInConfig {
  /** `${ZITADEL_API_URL}/ui/console` — where instance admins land. */
  consoleUrl: string;
  /** DEFAULT_APP_URL env — fallback when Zitadel has no default configured. */
  defaultAppUrl?: string;
}

/**
 * Resolve the /signed-in loader business logic to a typed outcome.
 *
 * A ceremony that still carries a protocol request must hand back to the orchestrator:
 * oidc_/saml_ to finish the callback (createCallback → client redirect with ?code=),
 * device_ to return to the /device/authorize consent screen (the MFA-setup-skip path lands
 * here with the requestId still threaded). /signed-in is only the terminal page for
 * standalone (requestId-less) logins.
 *
 * Otherwise: require an active cookie session (else /login), resolve the post-login
 * destination (admin console → Zitadel default → env default → none), emit the audit
 * events, and either redirect to the destination or hand back the terminal-page payload.
 */
export async function resolveSignedIn(
  provider: AuthProvider,
  request: Request,
  config: SignedInConfig
): Promise<SignedInOutcome> {
  const requestId = new URL(request.url).searchParams.get('requestId');
  const list = await readSessions(request);
  const recent = mostRecent(list);

  // OIDC/SAML ceremonies hand back to /authorize to finish the protocol callback
  // (createCallback → client ?code=). Hand back the active sessionId too so /authorize completes
  // via the session path (runCallback) instead of re-running decideAuthorize — without it a
  // prompt=select_account request loops straight back to /accounts. A device grant is DIFFERENT:
  // it hands back to the /device/authorize consent screen (see the device_ branch below).
  if (requestId && (requestId.startsWith('oidc_') || requestId.startsWith('saml_'))) {
    const params = new URLSearchParams({ requestId });
    if (recent) params.set('sessionId', recent.id);
    return { kind: 'redirect', location: `/authorize?${params.toString()}` };
  }

  // Post-login device-grant: a state-changing RFC 8628 consent grant must NOT be
  // auto-completed from this GET loader — the ?requestId= is forgeable and carries no consent
  // proof, so auto-completing here let an emailed /signed-in?requestId=device_<code> link
  // silently authorize an attacker's device against the victim's session. Hand back to the real
  // /device/authorize consent screen (mirrors authorize.service.ts' device_ branch), which
  // requires an explicit CSRF-protected Approve click showing the requesting app + scope.
  if (requestId && requestId.startsWith('device_')) {
    const params = new URLSearchParams({ user_code: requestId.slice('device_'.length) });
    return { kind: 'redirect', location: `/device/authorize?${params}` };
  }

  if (!recent) return { kind: 'redirect', location: '/login' };

  type Settings = Awaited<ReturnType<typeof provider.getLoginSettings>>;
  const [settings, isAdmin, session] = await Promise.all([
    // Org-first: the session's org wins, else the default org (old app's `organization ?? getDefaultOrg()`).
    provider.getLoginSettings(recent.organization ?? (await resolveOrg(provider))).catch((err) => {
      // Surface transient backend failure in the audit trail; behavior
      // (graceful degradation to env/none) is unchanged.
      logAuthEvent('post_login_settings', 'failure', {
        reason: err instanceof Error ? err.message : String(err),
      });
      return {} as Partial<Settings>;
    }),
    provider.isInstanceAdmin({ id: recent.id, token: recent.token }).catch((err) => {
      logAuthEvent('post_login_admin_check', 'failure', {
        reason: err instanceof Error ? err.message : String(err),
      });
      return false;
    }),
    // Best-effort: resolves the Zitadel user id for client-side analytics identify() on the
    // terminal page. A failure here never blocks the redirect/page resolution below.
    provider.getSession(recent.id, recent.token).catch((err) => {
      logAuthEvent('post_login_identity_fetch', 'failure', {
        reason: err instanceof Error ? err.message : String(err),
      });
      return null;
    }),
  ]);

  const { dest, source } = postLoginDestinationWithSource({
    isAdmin,
    consoleUrl: config.consoleUrl,
    defaultRedirectUri: settings.defaultRedirectUri,
    defaultAppUrl: config.defaultAppUrl,
  });

  logAuthEvent('post_login_redirect', dest ? 'success' : 'failure', { isAdmin, source });

  if (dest) return { kind: 'redirect', location: dest };

  // Nothing configured → terminal "You are signed in" page.
  return { kind: 'page', loginName: recent.loginName ?? null, userId: session?.user?.id ?? null };
}

// ─── /accounts — session listing + enrichment ────────────────────────────────
