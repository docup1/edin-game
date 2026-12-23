import { AuthPage, AuthError, AuthLink, ContextFields } from '@/components/edin/auth-page';
import { ceremonyParams, passwordSignIn } from '@/resources/edin-password-login.server';
import { providerForRequest } from '@/server/auth-context.server';
import { assertCsrf, loaderCsrf } from '@/server/csrf';
import { recaptchaRejects } from '@/server/infra/recaptcha.server';
import { data, redirect, Form, useLoaderData, useActionData, useNavigation, type ActionFunctionArgs, type LoaderFunctionArgs } from 'react-router';

export const meta = () => [{ title: 'Вход — Единорожий переполох' }];
export async function loader({ request }: LoaderFunctionArgs) {
  const url = new URL(request.url);
  if (url.searchParams.has('authRequest') || url.searchParams.has('samlRequest'))
    return redirect('/authorize' + url.search);
  const { csrfToken, headers } = await loaderCsrf(request);
  return data({ csrfToken, ...ceremonyParams(url.searchParams), notice: url.searchParams.get('notice') }, { headers });
}
export async function action({ request }: ActionFunctionArgs) {
  const form = await request.formData();
  await assertCsrf(request, form);
  const loginName = String(form.get('loginName') ?? '').trim();
  const password = String(form.get('password') ?? '');
  if (!loginName || loginName.length > 254 || !password || password.length > 1024 ||
      await recaptchaRejects(String(form.get('recaptchaToken') ?? ''), 'login_password'))
    return data({ error: true }, { status: 400 });
  const result = await passwordSignIn(providerForRequest(request), request, loginName, password,
    ceremonyParams(new URLSearchParams(Array.from(form.entries(), ([k, v]) => [k, String(v)]))));
  return result ?? data({ error: true }, { status: 401 });
}
export default function Login() {
  const { csrfToken, requestId, organization, notice } = useLoaderData<typeof loader>();
  const result = useActionData<typeof action>();
  const busy = useNavigation().state !== 'idle';
  const query = new URLSearchParams();
  if (requestId) query.set('requestId', requestId);
  if (organization) query.set('organization', organization);
  const suffix = query.size ? '?' + query.toString() : '';
  return <AuthPage title="Вход в игру" description="Войдите, чтобы присоединиться к партии.">
    {notice === 'password-set' && <p className="edin-help" role="status">Пароль установлен. Теперь войдите в аккаунт.</p>}
    <Form method="post">
      <ContextFields csrf={csrfToken} requestId={requestId} organization={organization} />
      <label>Email<input name="loginName" type="email" autoComplete="username" required maxLength={254} /></label>
      <label>Пароль<input name="password" type="password" autoComplete="current-password" required maxLength={1024} /></label>
      {result?.error && <AuthError>Неверный email или пароль.</AuthError>}
      <button type="submit" disabled={busy}>Войти</button>
    </Form>
    <div className="edin-links">
      <AuthLink to={'/signup' + suffix}>Создать аккаунт</AuthLink>
      <AuthLink to={'/password/reset' + suffix}>Восстановить пароль</AuthLink>
    </div>
    <p className="edin-help">Если раньше вы входили по ключу, восстановите доступ через email.</p>
  </AuthPage>;
}
