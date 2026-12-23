import { AuthLoadingMark, AuthPage, AuthError, AuthLink, ContextFields } from '@/components/edin/auth-page';
import { ceremonyParams } from '@/resources/edin-password-login.server';
import { registerEmailLinkSignup } from '@/resources/signup';
import { resolveOrg } from '@/resources/shared/resolve-org';
import { ProviderError } from '@/modules/auth/types';
import { providerForRequest } from '@/server/auth-context.server';
import { assertCsrf, loaderCsrf } from '@/server/csrf';
import { trustedAppOrigin } from '@/server/infra/app-origin.server';
import { env } from '@/server/infra/env.server';
import { z } from 'zod';
import { data, Form, Link, useLoaderData, useActionData, useNavigation, type ActionFunctionArgs, type LoaderFunctionArgs } from 'react-router';

export const meta = () => [{ title: 'Регистрация — Единорожий переполох' }];
const emailSchema = z.string().trim().email().max(254);
export async function loader({ request }: LoaderFunctionArgs) {
  const { csrfToken, headers } = await loaderCsrf(request);
  return data({ csrfToken, ...ceremonyParams(new URL(request.url).searchParams) }, { headers });
}
export async function action({ request }: ActionFunctionArgs) {
  const form = await request.formData();
  await assertCsrf(request, form);
  const email = emailSchema.safeParse(form.get('email'));
  const context = ceremonyParams(new URLSearchParams(Array.from(form.entries(), ([k, v]) => [k, String(v)])));
  const provider = providerForRequest(request);
  const settings = await provider.getLoginSettings(await resolveOrg(provider, context.organization));
  if (!email.success || !settings.allowRegister || !env.AUTH_EMAIL_DELIVERY_ENABLED)
    return data({ error: true }, { status: 400 });
  try {
    await registerEmailLinkSignup(provider, {
      email: email.data, firstName: email.data.split('@')[0].slice(0, 64),
      lastName: 'Игрок', ...context, origin: trustedAppOrigin(request),
    });
  } catch (error) {
    // Existing accounts receive the same response as a new registration.
    if (!(error instanceof ProviderError && error.code === 'ALREADY_EXISTS')) throw error;
  }
  return data({ sent: true });
}
export default function Signup() {
  const { csrfToken, requestId, organization } = useLoaderData<typeof loader>();
  const result = useActionData<typeof action>();
  const busy = useNavigation().state !== 'idle';
  const query = new URLSearchParams();
  if (requestId) query.set('requestId', requestId);
  if (organization) query.set('organization', organization);
  const login = '/login' + (query.size ? '?' + query.toString() : '');
  if (result && 'sent' in result) return <AuthPage title="Проверьте почту" description="Если регистрация доступна для этого адреса, вы получите письмо со ссылкой для продолжения.">
    <AuthLink to={login}>Вернуться ко входу</AuthLink>
  </AuthPage>;
  return <AuthPage title="Создать аккаунт" description="Укажите email. После подтверждения адреса вы сможете установить пароль.">
    <Form method="post">
      <ContextFields csrf={csrfToken} requestId={requestId} organization={organization} />
      <label>Email<input type="email" name="email" autoComplete="email" required maxLength={254} /></label>
      {result && 'error' in result && <AuthError>Проверьте адрес и попробуйте ещё раз.</AuthError>}
      <button type="submit" disabled={busy}>{busy && <AuthLoadingMark />}Отправить письмо</button>
    </Form>
    <div className="edin-links"><Link className="edin-link" to={login}>Уже есть аккаунт</Link></div>
  </AuthPage>;
}
