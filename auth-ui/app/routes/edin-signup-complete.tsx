import { AuthPage, AuthError, AuthLink, ContextFields } from '@/components/edin/auth-page';
import { ceremonyParams } from '@/resources/edin-password-login.server';
import { newPasswordSchemaFor } from '@/resources/password/password.schema';
import { resolveOrg } from '@/resources/shared/resolve-org';
import { ProviderError } from '@/modules/auth/types';
import { providerForRequest } from '@/server/auth-context.server';
import { assertCsrf, loaderCsrf } from '@/server/csrf';
import { data, redirect, Form, useLoaderData, useActionData, useNavigation, type ActionFunctionArgs, type LoaderFunctionArgs } from 'react-router';

export const meta = () => [{ title: 'Установка пароля — Единорожий переполох' }];
export async function loader({ request }: LoaderFunctionArgs) {
  const url = new URL(request.url);
  const context = ceremonyParams(url.searchParams);
  const { csrfToken, headers } = await loaderCsrf(request);
  return data({ csrfToken, code: url.searchParams.get('code') ?? '', userId: url.searchParams.get('userId') ?? '', ...context }, { headers });
}
export async function action({ request }: ActionFunctionArgs) {
  const form = await request.formData();
  await assertCsrf(request, form);
  const fields = Object.fromEntries(form);
  const provider = providerForRequest(request);
  const context = ceremonyParams(new URLSearchParams(Array.from(form.entries(), ([k, v]) => [k, String(v)])));
  const policy = await provider.getPasswordComplexity(await resolveOrg(provider, context.organization));
  const parsed = newPasswordSchemaFor(policy).safeParse(fields);
  if (!parsed.success) return data({ error: 'password' }, { status: 400 });
  const { userId, code, password } = parsed.data;
  try {
    await provider.verifyEmail(userId, code);
    const setupCode = await provider.createPasswordSetupCode(userId);
    await provider.setPasswordWithCode(userId, setupCode, password);
  } catch (error) {
    if (error instanceof ProviderError) return data({ error: 'link' }, { status: 400 });
    throw error;
  }
  const query = new URLSearchParams({ notice: 'password-set' });
  if (context.requestId) query.set('requestId', context.requestId);
  if (context.organization) query.set('organization', context.organization);
  return redirect('/login?' + query.toString());
}
export default function SignupComplete() {
  const { csrfToken, code, userId, requestId, organization } = useLoaderData<typeof loader>();
  const result = useActionData<typeof action>();
  const busy = useNavigation().state !== 'idle';
  if (!code || !userId || result?.error === 'link') return <AuthPage title="Ссылка недействительна" description="Запросите восстановление пароля по email или начните регистрацию заново.">
    <div className="edin-links"><AuthLink to="/password/reset">Восстановить пароль</AuthLink><AuthLink to="/signup">Регистрация</AuthLink></div>
  </AuthPage>;
  return <AuthPage title="Установите пароль" description="Создайте пароль для своего аккаунта.">
    <Form method="post">
      <ContextFields csrf={csrfToken} requestId={requestId} organization={organization} />
      <input type="hidden" name="code" value={code} /><input type="hidden" name="userId" value={userId} />
      <label>Новый пароль<input type="password" name="password" autoComplete="new-password" required maxLength={1024} /></label>
      <label>Повторите пароль<input type="password" name="confirm" autoComplete="new-password" required maxLength={1024} /></label>
      {result?.error === 'password' && <AuthError>Пароли должны совпадать и соответствовать требованиям игры.</AuthError>}
      <button type="submit" disabled={busy}>Установить пароль</button>
    </Form>
  </AuthPage>;
}
