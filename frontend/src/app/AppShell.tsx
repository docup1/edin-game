import { Link, Outlet } from 'react-router';
import { AccountButton } from './Account';
export function AppShell() {
  return (
    <>
      <header className="topbar">
        <Link className="brand" to="/" aria-label="На главную">
          <img src="/art/edin.webp" alt="" />
        </Link>
        <AccountButton />
      </header>
      <Outlet />
    </>
  );
}
