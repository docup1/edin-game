import { AuthLoadingMark, AuthPage, AuthError, AuthLink, ContextFields } from '@/components/edin/auth-page';
import { ceremonyParams } from '@/resources/edin-password-login.server';
import { requestPasswordReset } from '@/resources/password';
import { providerForRequest } from '@/server/auth-context.server';
import { assertCsrf, loaderCsrf } from '@/server/csrf';
import { trustedAppOrigin } from '@/server/infra/app-origin.server';
import { env } from '@/server/infra/env.server';
import { z } from 'zod';
import { data, Form, useLoaderData, useActionData, useNavigation, type ActionFunctionArgs, type LoaderFunctionArgs } from 'react-router';

export const meta = () => [{ title: 'Восстановление пароля — Единорожий переполох' }];
export async function loader({ request }: LoaderFunctionArgs) {
  const { csrfToken, headers } = await loaderCsrf(request);
  return data({ csrfToken, ...ceremonyParams(new URL(request.url).searchParams) }, { headers });
}
export async function action({ request }: ActionFunctionArgs) {
  const form = await request.formData();
  await assertCsrf(request, form);
  const email = z.string().trim().email().max(254).safeParse(form.get('loginName'));
  if (!email.success || !env.AUTH_EMAIL_DELIVERY_ENABLED) return data({ error: true }, { status: 400 });
  const context = ceremonyParams(new URLSearchParams(Array.from(form.entries(), ([k, v]) => [k, String(v)])));
  await requestPasswordReset(providerForRequest(request), { loginName: email.data, ...context, origin: trustedAppOrigin(request) });
  return data({ sent: true });
}
export default function Reset() {
  const { csrfToken, requestId, organization } = useLoaderData<typeof loader>();
  const result = useActionData<typeof action>();
  const busy = useNavigation().state !== 'idle';
  if (result && 'sent' in result) return <AuthPage title="Проверьте почту" description="Если аккаунт существует, вы получите письмо для установки нового пароля.">
    <AuthLink to="/login">Вернуться ко входу</AuthLink>
  </AuthPage>;
  return <AuthPage title="Восстановить пароль" description="Укажите email аккаунта. Это также поможет восстановить доступ после входа по ключу.">
    <Form method="post">
      <ContextFields csrf={csrfToken} requestId={requestId} organization={organization} />
      <label>Email<input type="email" name="loginName" autoComplete="email" required maxLength={254} /></label>
      {result && 'error' in result && <AuthError>Проверьте email и попробуйте ещё раз.</AuthError>}
      <button type="submit" disabled={busy}>{busy && <AuthLoadingMark />}Отправить письмо</button>
    </Form>
    <div className="edin-links"><AuthLink to="/login">Вернуться ко входу</AuthLink></div>
  </AuthPage>;
}
