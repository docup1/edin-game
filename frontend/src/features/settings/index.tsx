import { useSettingsController } from './controller';
import { SettingsView } from './view';
export function SettingsFeature() {
  return <SettingsView {...useSettingsController()} />;
}
