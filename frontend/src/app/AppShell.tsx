import { Link, Outlet } from 'react-router';
export function AppShell() {
  return (
    <>
      <header className="topbar">
        <Link className="brand" to="/">
          EDIN GAME
        </Link>
        <span className="avatar">В</span>
      </header>
      <Outlet />
    </>
  );
}
