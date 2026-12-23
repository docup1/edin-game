import { Icon } from '../core/ui/Icon';
import { useEffect, useState } from 'react';
import { Link, useLocation } from 'react-router';
import { ProfileGames } from './ProfileGames';

type Identity = {
  name?: string;
  email?: string;
  preferred_username?: string;
  picture?: string;
};

function useIdentity() {
  const [identity, setIdentity] = useState<Identity | null | undefined>(undefined);
  const [unavailable, setUnavailable] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    void fetch('/auth/whoami', {
      headers: { Accept: 'application/json' },
      redirect: 'manual',
      signal: controller.signal,
    })
      .then(async (response) => {
        if (response.type === 'opaqueredirect' || response.status === 401) {
          setIdentity(null);
          return;
        }
        if (!response.ok) throw new Error('Не удалось загрузить профиль');
        setIdentity((await response.json()) as Identity);
      })
      .catch(() => {
        if (!controller.signal.aborted) setUnavailable(true);
      });
    return () => controller.abort();
  }, []);

  return { identity, unavailable };
}

function accountName(identity: Identity) {
  return identity.name || identity.preferred_username || identity.email || 'Профиль';
}

function Avatar({ identity }: { identity: Identity }) {
  const [failed, setFailed] = useState(false);
  return (
    <span className="avatar account-avatar" aria-hidden="true">
      {!failed && identity.picture?.startsWith('https://') ? (
        <img src={identity.picture} alt="" onError={() => setFailed(true)} />
      ) : (
        Array.from(accountName(identity).trim())[0]?.toLocaleUpperCase() || 'П'
      )}
    </span>
  );
}

export function AccountButton() {
  const { identity } = useIdentity();
  const location = useLocation();
  const returnTo = location.pathname + location.search + location.hash;
  const profile = `/profile?returnTo=${encodeURIComponent(returnTo)}`;

  return identity ? (
    <Link className="account-button" to={profile} aria-label="Открыть профиль">
      <Avatar identity={identity} />
    </Link>
  ) : (
    <a className="neo-button" href={profile}>
      {identity === null ? 'Войти' : 'Профиль'}
    </a>
  );
}

export function AccountPage() {
  const { identity, unavailable } = useIdentity();
  const { search, pathname } = useLocation();
  const requested = new URLSearchParams(search).get('returnTo');
  const returnTo =
    requested &&
    /^\/(?![/\\])/u.test(requested) &&
    /^\/(?:$|[?#]|games(?:[?#]|$)|information(?:[?#]|$)|settings(?:[?#]|$)|(?:game|lobby)\/\d+(?:[?#]|$))/u.test(
      requested,
    )
      ? requested
      : '/';

  useEffect(() => {
    if (identity === null) {
      const destination = new URL(pathname + search, window.location.origin);
      window.location.replace(
        `/auth/oauth2/zitadel?redirect_url=${encodeURIComponent(destination.href)}`,
      );
    }
  }, [identity, pathname, search]);

  return (
    <main className="page">
      <Link className="back-link" to={returnTo}>
        <Icon name="back" /> Назад
      </Link>
      <div className="page-heading">
        <h1>
          <Icon name="profile" /> Профиль
        </h1>
      </div>
      {identity ? (
        <>
          <section className="neo-panel account-panel">
            <Avatar identity={identity} />
            <div>
              <h2>{accountName(identity)}</h2>
              {identity.email && identity.email !== accountName(identity) && (
                <p>{identity.email}</p>
              )}
            </div>
            <a className="neo-button" href="/id/password/reset">
              Восстановить пароль
            </a>
            <a className="neo-button" href="/auth/logout">
              Выйти из аккаунта
            </a>
          </section>
          <ProfileGames />
        </>
      ) : (
        <p role="status">
          {unavailable
            ? 'Не удалось загрузить профиль.'
            : identity === null
              ? 'Переходим ко входу…'
              : 'Загружаем профиль…'}
        </p>
      )}
    </main>
  );
}
