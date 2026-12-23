import { createBrowserRouter } from 'react-router';
import { MotionRoot } from '../core/motion';
import { InformationFeature } from '../features/information';
import { SettingsFeature } from '../features/settings';
import { AppShell } from './AppShell';
import { AccountPage } from './Account';
import { ProfileEditPage, PublicPlayerPage } from './PlayerProfile';
import { NotFoundPage } from './pages/NotFoundPage';
import { LiveGame } from '../features/live';
import { GamesPage } from './pages/GamesPage';
import { MenuFeature } from '../features/menu';
export const appRouter = createBrowserRouter([
  {
    element: <MotionRoot />,
    children: [
      { path: '/', element: <MenuFeature /> },
      { path: '/profile', element: <AccountPage /> },
      { path: '/profile/edit', element: <ProfileEditPage /> },
      { path: '/players/:id', element: <PublicPlayerPage /> },
      {
        element: <AppShell />,
        children: [
          { path: '/games', element: <GamesPage /> },
          { path: '/settings', element: <SettingsFeature /> },
          { path: '/information', element: <InformationFeature /> },
          { path: '*', element: <NotFoundPage /> },
        ],
      },
      { path: '/lobby/:id', element: <LiveGame /> },
      { path: '/game/:id', element: <LiveGame /> },
    ],
  },
]);
