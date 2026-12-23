import { Link, Outlet } from 'react-router';
import { AccountButton } from './Account';
export function AppShell() {
  return (
    <>
      <header className="topbar">
        <Link className="brand" to="/">
          <img src="/art/edin.webp" alt="" />
          Единорожий переполох
        </Link>
        <AccountButton />
      </header>
      <Outlet />
    </>
  );
}
