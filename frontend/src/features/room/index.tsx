import { useParams } from 'react-router';
import { useApiSnapshot } from '../../core/api';
import { ResourceNotFound } from '../../core/ui/ResourceNotFound';
import { useRoomController } from './controller';
import { RoomView } from './view';
function RoomContent({ id }: { id: string }) {
  return <RoomView {...useRoomController(id)} />;
}
export function RoomFeature() {
  const { id } = useParams();
  const snapshot = useApiSnapshot();
  if (!id || !snapshot.rooms[id]) return <ResourceNotFound />;
  return <RoomContent key={id} id={id} />;
}
