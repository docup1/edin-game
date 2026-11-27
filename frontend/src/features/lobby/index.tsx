import { useLobbyController } from './controller';
import { LobbyView } from './view';
export function LobbyFeature() {
  return <LobbyView {...useLobbyController()} />;
}
