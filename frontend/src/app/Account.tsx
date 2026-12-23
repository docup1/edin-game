import { Icon } from '../core/ui/Icon';
import { useEffect, useState } from 'react';
import { Link, useLocation } from 'react-router';
import { OwnProfileContent } from './PlayerProfile';
import { LoadingIndicator } from '../core/ui/Loading';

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
  const [profile, setProfile] = useState<{ nickname: string; avatar: string | null } | null>(null);
  useEffect(() => {
    const controller = new AbortController();
    void fetch('/api/profile/me', { signal: controller.signal, headers: { Accept: 'application/json' } })
      .then((response) => response.ok ? response.json() : null)
      .then((value: { nickname: string; avatar: string | null } | null) => { if (value) setProfile(value); })
      .catch(() => {});
    return () => controller.abort();
  }, []);
  const avatar = profile?.avatar || identity.picture;
  return (
    <span className="avatar account-avatar" aria-hidden="true">
      {!failed && avatar && (avatar.startsWith('/') || avatar.startsWith('https://')) ? (
        <img src={avatar} alt="" onError={() => setFailed(true)} />
      ) : (
        Array.from((profile?.nickname || accountName(identity)).trim())[0]?.toLocaleUpperCase() || 'П'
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
    <main className="page citadel-account-page">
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
          <OwnProfileContent />
          <div className="citadel-account-actions">
            <a className="neo-button" href="/id/password/reset">Восстановить пароль</a>
            <a className="neo-button" href="/auth/logout">Выйти из аккаунта</a>
          </div>
        </>
      ) : unavailable ? (
        <p role="alert">Не удалось загрузить профиль.</p>
      ) : (
        <LoadingIndicator label={identity === null ? 'Переходим ко входу…' : 'Загружаем профиль…'} />
      )}
    </main>
  );
}
