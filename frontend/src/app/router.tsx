import { createBrowserRouter } from 'react-router';
import { MotionRoot } from '../core/motion';
import { InformationFeature } from '../features/information';
import { SettingsFeature } from '../features/settings';
import { AppShell } from './AppShell';
import { NotFoundPage } from './pages/NotFoundPage';
import { LobbyFeature } from '../features/lobby';
import { MenuFeature } from '../features/menu';
import { RoomFeature } from '../features/room';
import { GameFeature } from '../features/game';
export const appRouter = createBrowserRouter([
  {
    element: <MotionRoot />,
    children: [
      { path: '/', element: <MenuFeature /> },
      {
        element: <AppShell />,
        children: [
          { path: '/games', element: <LobbyFeature /> },
          { path: '/settings', element: <SettingsFeature /> },
          { path: '/information', element: <InformationFeature /> },
          { path: '*', element: <NotFoundPage /> },
        ],
      },
      { path: '/lobby/:id', element: <RoomFeature /> },
      { path: '/game/:id', element: <GameFeature /> },
    ],
  },
]);
