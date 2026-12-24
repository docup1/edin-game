import { AuthLoadingMark, AuthPage, AuthError, AuthLink, ContextFields } from '@/components/edin/auth-page';
import { AuthPasswordFields } from '@/components/edin/auth-validation';
import { useEffect, useState } from 'react';
import { ceremonyParams } from '@/resources/edin-password-login.server';
import { submitNewPassword } from '@/resources/password';
import { resolveOrg } from '@/resources/shared/resolve-org';
import { providerForRequest } from '@/server/auth-context.server';
import { assertCsrf, loaderCsrf } from '@/server/csrf';
import { data, redirect, Form, useLoaderData, useActionData, useNavigation, type ActionFunctionArgs, type LoaderFunctionArgs } from 'react-router';

export const meta = () => [{ title: 'Новый пароль — Единорожий переполох' }];
export async function loader({ request }: LoaderFunctionArgs) {
  const url = new URL(request.url);
  const { csrfToken, headers } = await loaderCsrf(request);
  return data({ csrfToken, code: url.searchParams.get('code') ?? '', userId: url.searchParams.get('userId') ?? '', ...ceremonyParams(url.searchParams) }, { headers });
}
export async function action({ request }: ActionFunctionArgs) {
  const form = await request.formData();
  await assertCsrf(request, form);
  const provider = providerForRequest(request);
  const fields = Object.fromEntries(form);
  const organization = typeof fields.organization === 'string' ? fields.organization : undefined;
  const policy = await provider.getPasswordComplexity(await resolveOrg(provider, organization));
  const result = await submitNewPassword(provider, fields, policy);
  if (!result.ok) return data({ error: result.error }, { status: 400 });
  const context = ceremonyParams(new URLSearchParams(Array.from(form.entries(), ([k, v]) => [k, String(v)])));
  const query = new URLSearchParams({ notice: 'password-set' });
  if (context.requestId) query.set('requestId', context.requestId);
  if (context.organization) query.set('organization', context.organization);
  return redirect('/login?' + query.toString());
}
export default function NewPassword() {
  const { csrfToken, code, userId, requestId, organization } = useLoaderData<typeof loader>();
  const result = useActionData<typeof action>();
  const busy = useNavigation().state !== 'idle';
  const [valid, setValid] = useState(false);
  const [hydrated, setHydrated] = useState(false);
  useEffect(() => setHydrated(true), []);
  if (!code || !userId || result?.error === 'INVALID_CREDENTIALS') return <AuthPage title="Ссылка недействительна" description="Запросите новое письмо для восстановления пароля.">
    <AuthLink to="/password/reset">Восстановить пароль</AuthLink>
  </AuthPage>;
  return <AuthPage title="Новый пароль" description="Установите новый пароль для аккаунта.">
    <Form method="post">
      <ContextFields csrf={csrfToken} requestId={requestId} organization={organization} />
      <input type="hidden" name="code" value={code} /><input type="hidden" name="userId" value={userId} />
      <AuthPasswordFields onValidityChange={setValid} />
      {result && <AuthError>Проверьте совпадение паролей и требования к паролю.</AuthError>}
      <button type="submit" disabled={busy || (hydrated && !valid)}>{busy && <AuthLoadingMark />}Сохранить пароль</button>
    </Form>
  </AuthPage>;
}
