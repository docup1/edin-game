import { useNotifications } from '../../core/notifications';
import { usePreferences } from '../../core/settings/preferences';
import type { Preferences } from '../../core/settings/preferences';
export function useSettingsController() {
  const { settings, toggle } = usePreferences();
  const notify = useNotifications();
  return {
    settings,
    toggle: (key: keyof Preferences) => {
      toggle(key);
      notify('success', 'Настройка применена');
    },
  };
}
