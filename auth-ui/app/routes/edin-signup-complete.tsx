import { AuthLoadingMark, AuthPage, AuthError, AuthLink, ContextFields } from '@/components/edin/auth-page';
import { ceremonyParams } from '@/resources/edin-password-login.server';
import { newPasswordSchemaFor } from '@/resources/password/password.schema';
import { resolveOrg } from '@/resources/shared/resolve-org';
import { ProviderError } from '@/modules/auth/types';
import { providerForRequest } from '@/server/auth-context.server';
import { assertCsrf, loaderCsrf } from '@/server/csrf';
import { saveSignupNickname, signupProof } from '@/resources/edin-profile-signup.server';
import { validNickname } from '@/resources/edin-profile-policy';
import { finishSignupLogin } from '@/resources/edin-signup-login.server';
import { AuthPasswordFields, ValidationMark, type ValidationState } from '@/components/edin/auth-validation';
import { useEffect, useRef, useState } from 'react';
import { data, Form, useFetcher, useLoaderData, useActionData, useNavigation, type ActionFunctionArgs, type LoaderFunctionArgs } from 'react-router';
import type { action as checkAction } from './edin-signup-check';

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
  const nickname = String(form.get('nickname') ?? '').trim().normalize('NFC');
  if (!validNickname(nickname)) return data({ error: 'nickname' }, { status: 400 });
  const proof = await signupProof.parse(request.headers.get('cookie'));
  let verified = proof?.userId === userId && proof?.code === code;
  try {
    if (!verified) {
      await provider.verifyEmail(userId, code);
      verified = true;
    }
    const status = await saveSignupNickname(userId, nickname);
    if (status !== 200) {
      const headers = new Headers();
      headers.append('set-cookie', await signupProof.serialize({ userId, code }));
      return data({ error: status === 409 ? 'taken' : 'profile' }, { status: status === 409 ? 409 : 503, headers });
    }
    const setupCode = await provider.createPasswordSetupCode(userId);
    await provider.setPasswordWithCode(userId, setupCode, password);
  } catch (error) {
    if (error instanceof ProviderError && !verified) return data({ error: 'link' }, { status: 400 });
    if (verified) {
      const headers = new Headers();
      headers.append('set-cookie', await signupProof.serialize({ userId, code }));
      return data({ error: 'profile' }, { status: 503, headers });
    }
    throw error;
  }
  return finishSignupLogin(provider, request, userId, nickname, password, context,
    await signupProof.serialize('', { maxAge: 0 }));
}
export default function SignupComplete() {
  const { csrfToken, code, userId, requestId, organization } = useLoaderData<typeof loader>();
  const result = useActionData<typeof action>();
  const busy = useNavigation().state !== 'idle';
  const verification = useFetcher<typeof checkAction>();
  const check = useFetcher<typeof checkAction>();
  const started = useRef(false);
  const [hydrated, setHydrated] = useState(false);
  const [nickname, setNickname] = useState('');
  const [passwordValid, setPasswordValid] = useState(false);
  const [retry, setRetry] = useState(0);
  const { submit: verify } = verification;
  const { submit: checkNickname } = check;
  useEffect(() => {
    setHydrated(true);
    if (!code || !userId || started.current) return;
    started.current = true;
    const form = new FormData();
    for (const [key, value] of Object.entries({ csrf: csrfToken, intent: 'verify', code, userId }))
      form.set(key, value);
    verify(form, { method: 'post', action: '/signup/check' });
  }, [code, userId, csrfToken, verify]);
  const normalized = nickname.trim().normalize('NFC');
  const valid = validNickname(normalized);
  const verified = verification.data?.state === 'verified';
  useEffect(() => {
    if (!verified || !valid) return;
    const timer = setTimeout(() => {
      const form = new FormData();
      form.set('csrf', csrfToken);
      form.set('intent', 'check');
      form.set('nickname', normalized);
      checkNickname(form, { method: 'post', action: '/signup/check' });
    }, 500);
    return () => clearTimeout(timer);
  }, [verified, valid, normalized, csrfToken, checkNickname, retry]);
  const checked = check.data && 'nickname' in check.data && check.data.nickname === normalized ? check.data.state : null;
  const nicknameState: ValidationState = !normalized ? 'empty' : !valid ? 'invalid'
    : !verified || check.state !== 'idle' || !checked ? 'checking'
    : checked === 'available' ? 'valid' : 'invalid';
  const nicknameMessage = !normalized ? 'Ник должен содержать 3–24 буквы, цифры или _'
    : !valid ? 'Проверьте длину и символы ника'
    : nicknameState === 'checking' ? 'Проверяем ник…'
    : checked === 'available' ? 'Ник свободен'
    : checked === 'taken' ? 'Этот ник уже занят' : 'Не удалось проверить ник';
  if (!code || !userId || result?.error === 'link' || verification.data?.state === 'link') return <AuthPage title="Ссылка недействительна" description="Запросите восстановление пароля по email или начните регистрацию заново.">
    <div className="edin-links"><AuthLink to="/password/reset">Восстановить пароль</AuthLink><AuthLink to="/signup">Регистрация</AuthLink></div>
  </AuthPage>;
  return <AuthPage title="Установите пароль" description="Создайте пароль для своего аккаунта.">
    <Form method="post">
      <ContextFields csrf={csrfToken} requestId={requestId} organization={organization} />
      <input type="hidden" name="code" value={code} /><input type="hidden" name="userId" value={userId} />
      <label>Игровой ник<input name="nickname" autoComplete="username" required minLength={3} maxLength={24}
        placeholder="Например, Архимаг" value={nickname} onChange={(e) => setNickname(e.target.value)} /></label>
      <ValidationMark state={nicknameState}>{nicknameMessage}</ValidationMark>
      {checked === 'check-unavailable' && <button className="edin-link" type="button" onClick={() => setRetry(retry + 1)}>Проверить ещё раз</button>}
      {verification.data?.state === 'unavailable' && <AuthError>Не удалось подтвердить email. Обновите страницу и попробуйте ещё раз.</AuthError>}
      <AuthPasswordFields onValidityChange={setPasswordValid} />
      {result?.error === 'password' && <AuthError>Пароли должны совпадать и соответствовать требованиям игры.</AuthError>}
      {result?.error === 'nickname' && <AuthError>Ник должен содержать 3–24 буквы, цифры или подчёркивание.</AuthError>}
      {result?.error === 'taken' && <AuthError>Этот ник уже занят. Выберите другой.</AuthError>}
      {result?.error === 'profile' && <AuthError>Не удалось завершить регистрацию. Попробуйте ещё раз.</AuthError>}
      <button type="submit" disabled={busy || (hydrated && (nicknameState !== 'valid' || !passwordValid))}>
        {busy && <AuthLoadingMark />}Установить пароль
      </button>
    </Form>
  </AuthPage>;
}
