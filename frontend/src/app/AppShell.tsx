import { Link, Outlet } from 'react-router';
import { AccountButton } from './Account';
export function AppShell() {
  return (
    <>
      <header className="topbar">
        <Link className="brand" to="/">
          EDIN GAME
        </Link>
        <AccountButton />
      </header>
      <Outlet />
    </>
  );
}
