import { useEffect, useState, type ReactNode } from 'react';
import { Link, useNavigation } from 'react-router';

function AuthLoadingArt() {
  return <span className="edin-loading-art" aria-hidden="true">
    <img className="edin-loading-motion" src="/id/images/loading/cards.svg" alt="" />
    <img className="edin-loading-still" src="/id/images/loading/cards-still.svg" alt="" />
  </span>;
}

export function AuthLoadingMark() {
  return <span className="edin-loading-mark" aria-hidden="true"><AuthLoadingArt /></span>;
}

export function AuthNavigationLoading() {
  const navigation = useNavigation();
  if (navigation.state !== 'loading' || navigation.formData) return null;
  return <div className="edin-loading-notice" role="status">
    <AuthLoadingArt /><span>Загружаем страницу…</span>
  </div>;
}

export function AuthPage({ title, description, children }: {
  title: string; description?: string; children: ReactNode;
}) {
  const [dark, setDark] = useState(false);
  useEffect(() => {
    try {
      const preferences = JSON.parse(localStorage.getItem('edin-game-preferences') ?? '{}');
      const value = preferences.dark === true;
      setDark(value);
      document.documentElement.classList.toggle('dark', value);
    } catch { /* Storage may be unavailable. */ }
  }, []);
  function toggleTheme() {
    const value = !dark;
    setDark(value);
    document.documentElement.classList.toggle('dark', value);
    try {
      const preferences = JSON.parse(localStorage.getItem('edin-game-preferences') ?? '{}');
      localStorage.setItem('edin-game-preferences', JSON.stringify({ ...preferences, dark: value }));
    } catch { /* The theme still works for this page. */ }
  }
  return <div className="edin-auth">
    <header className="edin-header">
      <a className="edin-brand" href="/"><img src="/id/images/edin.webp" alt="" width="42" height="42" />Единорожий переполох</a>
      <button className="edin-theme" type="button" onClick={toggleTheme} aria-label="Сменить тему">
        <img src={`/id/icons/openmoji/${dark ? '2600' : '1F319'}.svg`} alt="" aria-hidden="true" />
      </button>
    </header>
    <main className="edin-main">
      <section className="edin-card">
        <div className="edin-mark" aria-hidden="true"><img src="/id/images/edin.webp" alt="" width="90" height="90" /></div>
        <h1>{title}</h1>
        {description && <p className="edin-description">{description}</p>}
        {children}
      </section>
    </main>
    <footer className="edin-icon-credits">
      <a href="https://openmoji.org/">OpenMoji</a> ·{' '}
      <a href="https://creativecommons.org/licenses/by-sa/4.0/">CC BY-SA 4.0</a>
    </footer>
  </div>;
}

export function ContextFields({ csrf, requestId, organization }: {
  csrf: string; requestId?: string; organization?: string;
}) {
  return <>
    <input type="hidden" name="csrf" value={csrf} />
    {requestId && <input type="hidden" name="requestId" value={requestId} />}
    {organization && <input type="hidden" name="organization" value={organization} />}
  </>;
}

export function AuthError({ children }: { children: ReactNode }) {
  return <p className="edin-error" role="alert">{children}</p>;
}

export function AuthLink({ to, children }: { to: string; children: ReactNode }) {
  return <Link className="edin-link" to={to}>{children}</Link>;
}
