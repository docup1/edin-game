import { AuthPage } from '@/components/edin/auth-page';
import { gameAuthReturn, gameLoginRedirect, gameReturnUrl } from '@/resources/edin-auth-return.server';
import { trustedAppOrigin } from '@/server/infra/app-origin.server';
import { data, useLoaderData, type LoaderFunctionArgs } from 'react-router';

export async function loader({ request }: LoaderFunctionArgs) {
  const origin = trustedAppOrigin(request);
  const saved = await gameAuthReturn.parse(request.headers.get('cookie'));
  const destination = gameReturnUrl(saved?.destination, origin);
  if (saved && !saved.retried) {
    // The portal's OAuth state can expire while the player checks email.
    // Start a fresh transaction once using the existing provider session.
    const cookie = await gameAuthReturn.serialize({ destination, retried: true });
    return gameLoginRedirect(origin, destination, cookie);
  }
  const query = new URLSearchParams({ redirect_url: destination });
  return data({ retryUrl: '/id/start?' + query }, { headers: { 'cache-control': 'no-store' } });
}

export default function AuthRecovery() {
  const { retryUrl } = useLoaderData<typeof loader>();
  return <AuthPage title="Не удалось завершить вход"
    description="Попробуйте войти ещё раз. Если регистрация уже завершена, создавать аккаунт заново не нужно.">
    <div className="edin-links">
      <a className="edin-link" href={retryUrl}>Повторить вход</a>
      <a className="edin-link" href="/">Вернуться в игру</a>
    </div>
  </AuthPage>;
}
