import { useState } from 'react';
import { useNavigate } from 'react-router';
import { appApi, useApiSnapshot } from '../../core/api';
export function useLobbyController() {
  const [search, setSearch] = useState('');
  const [slots, setSlots] = useState(false);
  const [mine, setMine] = useState(false);
  const navigate = useNavigate();
  const snapshot = useApiSnapshot();
  const games = Object.values(snapshot.rooms)
    .map((room) => room.game)
    .filter(
      (g) =>
        `${g.name} ${g.id}`.toLowerCase().includes(search.toLowerCase().trim()) &&
        (!slots || g.occupied < g.seats) &&
        (!mine || g.mine),
    );
  function createGame() {
    const room = appApi.createRoom();
    navigate(`/lobby/${room.game.id}`);
  }
  return { search, setSearch, slots, setSlots, mine, setMine, games, createGame };
}
