import { useMenuController } from './controller';
import { MenuView } from './view';
export function MenuFeature() {
  return <MenuView {...useMenuController()} />;
}
