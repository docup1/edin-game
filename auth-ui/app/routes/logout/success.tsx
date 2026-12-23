import { AuthPage, AuthLink } from '@/components/edin/auth-page';
import { completeOidcLogout } from '@/resources/session';
import { providerForRequest } from '@/server/auth-context.server';
import { data, type LoaderFunctionArgs, type MetaFunction } from 'react-router';

export const meta: MetaFunction = () => [{ title: 'Выход — Единорожий переполох' }];

// Complete the provider-side logout and clear the local session cookie.
export async function loader({ request }: LoaderFunctionArgs) {
  const provider = providerForRequest(request);
  const outcome = await completeOidcLogout(provider, request);

  const headers = new Headers();
  headers.append('set-cookie', outcome.setCookie);

  return data(null, { headers });
}

export default function LogoutSuccess() {
  return <AuthPage title="Вы вышли" description="Сеанс завершён.">
    <AuthLink to="/login">Войти снова</AuthLink>
  </AuthPage>;
}
