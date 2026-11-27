import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { RouterProvider } from 'react-router';

import { appRouter } from './router';
import { PreferencesProvider } from '../core/settings/preferences';
import { NotificationsProvider } from '../core/notifications';
import '@fontsource/onest/400.css';
import '../core/styles/globals.css';

const mountNode = document.getElementById('root');

if (!mountNode) {
  throw new Error('Не найден корневой элемент приложения #root.');
}

createRoot(mountNode).render(
  <StrictMode>
    <PreferencesProvider>
      <NotificationsProvider>
        <RouterProvider router={appRouter} />
      </NotificationsProvider>
    </PreferencesProvider>
  </StrictMode>,
);
