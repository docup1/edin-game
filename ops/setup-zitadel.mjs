import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { isNoChangesResponse } from './zitadel-setup-http.mjs';
import { setupZitadelMail } from './setup-zitadel-mail.mjs';

const publicOrigin = process.env.OIDC_ISSUER ?? 'https://localhost:8443';
const publicHost = new URL(publicOrigin).host;
const directory = process.env.OIDC_CREDENTIALS_DIR ?? '/credentials';
const endpoint = process.env.ZITADEL_ENDPOINT ?? 'http://zitadel:8081';
const token = (await readFile('/bootstrap/admin.pat', 'utf8')).trim();
await mkdir(directory, { recursive: true, mode: 0o700 });

async function request(method, path, body) {
  let response;
  for (let attempt = 0; attempt < 30; attempt++) {
    try {
      response = await fetch(endpoint + path, {
        method,
        headers: {
          authorization: `Bearer ${token}`,
          'content-type': 'application/json',
          host: publicHost,
          'x-forwarded-host': publicHost,
          'x-forwarded-proto': 'https',
        },
        body: JSON.stringify(body),
      });
      break;
    } catch {
      await new Promise((resolve) => setTimeout(resolve, 1000));
    }
  }
  if (!response) throw new Error('Zitadel did not become reachable');
  if (!response.ok) {
    const detail = await response.text();
    if (isNoChangesResponse(response.status, detail)) return {};
    throw new Error(`Zitadel setup failed: ${path} returned ${response.status}`);
  }
  return response.json();
}

async function readOptional(path) {
  try {
    return (await readFile(`${directory}/${path}`, 'utf8')).trim();
  } catch {
    return null;
  }
}

// Keep the local Mailpit provider for development. Production supplies SMTP credentials.
const smtpHost = process.env.SMTP_HOST ?? 'mailpit:1025';
const smtpUser = process.env.SMTP_USER;
const smtpPassword = process.env.SMTP_PASSWORD_B64
  ? Buffer.from(process.env.SMTP_PASSWORD_B64, 'base64').toString('utf8')
  : process.env.SMTP_PASSWORD;
if (smtpUser && !smtpPassword) throw new Error('SMTP password is required');
const smtpConfig = {
  senderAddress: process.env.SMTP_FROM ?? 'edin@localhost',
  senderName: 'Единорожий переполох',
  host: smtpHost,
  tls: process.env.SMTP_TLS === 'true',
  ...(smtpUser ? { user: smtpUser, plain: { password: smtpPassword } } : { none: {} }),
  description: smtpUser ? 'Edin production SMTP' : 'Edin local Mailpit',
};
const { result: emailProviders = [] } = await request('POST', '/admin/v1/email/_search', {});
let provider = emailProviders.find((item) => item.smtp?.host === smtpHost);
if (!provider) {
  const created = await request('POST', '/admin/v1/email/smtp', smtpConfig);
  provider = { id: created.id };
} else if (smtpUser || provider.smtp?.senderName !== smtpConfig.senderName) {
  await request('PUT', `/admin/v1/email/smtp/${provider.id}`, smtpConfig);
}
if (!provider.id) throw new Error('Zitadel did not return the SMTP provider ID');
if (provider.state !== 'EMAIL_PROVIDER_ACTIVE') {
  await request('POST', `/admin/v1/email/${provider.id}/_activate`, {});
}

await setupZitadelMail({ request, endpoint, token, publicHost });

// Keep the instance password policy aligned with the game form.
const passwordPolicy = {
  minLength: 8,
  hasUppercase: false,
  hasLowercase: false,
  hasNumber: false,
  hasSymbol: false,
};
const { policy: currentPasswordPolicy } = await request('GET', '/admin/v1/policies/password/complexity');
if (!currentPasswordPolicy || Number(currentPasswordPolicy.minLength) !== 8 ||
    ['hasUppercase', 'hasLowercase', 'hasNumber', 'hasSymbol'].some((key) => currentPasswordPolicy[key])) {
  await request('PUT', '/admin/v1/policies/password/complexity', passwordPolicy);
}

// Edin uses passwords and email recovery. Existing WebAuthn credentials remain
// stored for rollback, but the login policy must not allow their use.
const { policy } = await request('GET', '/admin/v1/policies/login');
if (!policy) throw new Error('Zitadel did not return its default login policy');
const { details, isDefault, secondFactors, multiFactors, ...loginPolicy } = policy;
await request('PUT', '/admin/v1/policies/login', {
  ...loginPolicy,
  allowUsernamePassword: true,
  allowRegister: true,
  allowExternalIdp: false,
  forceMfa: false,
  passwordlessType: 'PASSWORDLESS_TYPE_NOT_ALLOWED',
  hidePasswordReset: false,
  disableLoginWithEmail: false,
  disableLoginWithPhone: true,
  mfaInitSkipLifetime: '0s',
});

// Remove additional factors from the instance default policy. Existing user
// credentials are retained so an operator can restore the policy if needed.
for (const factor of secondFactors ?? []) {
  await request('DELETE', `/admin/v1/policies/login/second_factors/${encodeURIComponent(factor)}`);
}
for (const factor of multiFactors ?? []) {
  await request('DELETE', `/admin/v1/policies/login/multi_factors/${encodeURIComponent(factor)}`);
}

// Existing instances persist the Login V2 base URL across container updates.
await request('PUT', '/v2/features/instance', {
  loginV2: { required: true, baseUri: publicOrigin + '/id/' },
});

let projectId = await readOptional('project-id');
if (!projectId) {
  const project = await request('POST', '/management/v1/projects', { name: 'Edin Game' });
  projectId = project.id;
  await writeFile(`${directory}/project-id`, projectId, { mode: 0o600 });
}
// Without role assertion the Complement Token action does not receive the
// user's project grants and every token would carry an empty roles claim.
await request('PUT', `/management/v1/projects/${projectId}`, {
  name: 'Edin Game',
  projectRoleAssertion: true,
});

let clientId = await readOptional('client-id');
let clientSecret = await readOptional('client-secret');
const oidcConfig = {
  redirectUris: [publicOrigin + '/auth/oauth2/zitadel/authorization-code-callback'],
  postLogoutRedirectUris: [publicOrigin + '/auth/signed-out'],
  responseTypes: ['OIDC_RESPONSE_TYPE_CODE'],
  grantTypes: ['OIDC_GRANT_TYPE_AUTHORIZATION_CODE'],
  appType: 'OIDC_APP_TYPE_WEB',
  authMethodType: 'OIDC_AUTH_METHOD_TYPE_BASIC',
  idTokenUserinfoAssertion: true,
  devMode: publicOrigin.startsWith('https://localhost'),
};

if (!clientId || !clientSecret) {
  const app = await request('POST', `/management/v1/projects/${projectId}/apps/oidc`, {
    name: 'Edin Game Web',
    ...oidcConfig,
  });
  if (!app.clientId || !app.clientSecret) throw new Error('Zitadel did not return OIDC credentials');
  clientId = app.clientId;
  clientSecret = app.clientSecret;
  await request('POST', `/management/v1/projects/${projectId}/roles`, {
    roleKey: 'admin',
    displayName: 'Администратор игры',
  });
  await writeFile(`${directory}/client-secret`, clientSecret, { mode: 0o600 });
  await writeFile(`${directory}/client-id`, clientId, { mode: 0o600 });
} else {
  const apps = await request('POST', `/management/v1/projects/${projectId}/apps/_search`, {});
  const app = apps.result?.find((candidate) => candidate.oidcConfig?.clientId === clientId);
  if (!app) throw new Error('The existing Edin Game OIDC application was not found');
  await request('PUT', `/management/v1/projects/${projectId}/apps/${app.id}/oidc_config`, oidcConfig);
}

const script = `function addProjectRoles(ctx, api) {
  if (ctx.v1.application.getClientId() !== '${clientId}') return;
  var grantsList = (ctx.v1.user && ctx.v1.user.grants) || ctx.v1.grants;
  var grants = Array.isArray(grantsList) ? grantsList : (grantsList && grantsList.grants) || [];
  var roles = [];
  grants.forEach(function (grant) {
    if (grant.projectId === '${projectId}') {
      (grant.roles || []).forEach(function (role) { roles.push(role); });
    }
  });
  api.v1.claims.setClaim('roles', roles);
}`;
const actionId = await readOptional('action-id');
if (actionId) {
  await request('PUT', `/management/v1/actions/${actionId}`, { name: 'addProjectRoles', script });
} else {
  const action = await request('POST', '/management/v1/actions', { name: 'addProjectRoles', script });
  await writeFile(`${directory}/action-id`, action.id, { mode: 0o600 });
}
const installedActionId = actionId ?? (await readFile(`${directory}/action-id`, 'utf8')).trim();
await request('POST', '/management/v1/flows/2/trigger/4', { actionIds: [installedActionId] });
