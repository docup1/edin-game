import { Navigate, useParams } from 'react-router';
import { appApi } from '../../core/api';
import { useApiSnapshot } from '../../core/api';
import { ResourceNotFound } from '../../core/ui/ResourceNotFound';
import { useGameController } from './controller';
import { GameView } from './view';
function GameContent({ id }: { id: string }) {
  return <GameView {...useGameController(id)} />;
}
export function GameFeature() {
  const { id } = useParams();
  const snapshot = useApiSnapshot();
  if (!id || !snapshot.games[id]) return <ResourceNotFound />;
  if (snapshot.games[id].players.length < appApi.getRoomConstraints().minPlayers) {
    return <Navigate to={`/lobby/${id}`} replace />;
  }
  return <GameContent key={id} id={id} />;
}
