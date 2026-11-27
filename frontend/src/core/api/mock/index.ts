import { drawTemplate, initialSnapshot, makeGame, makeRoom, roomConstraints } from './fixtures';
import type { GameState, LobbyGame, MockSnapshot } from '../types';

let snapshot: MockSnapshot = initialSnapshot();
let sequence = 0;
let nextRoomId =
  Math.max(0, ...Object.keys(snapshot.rooms).map(Number).filter(Number.isFinite)) + 1;
const listeners = new Set<() => void>();
function publish(next: MockSnapshot) {
  snapshot = next;
  listeners.forEach((listener) => listener());
}
function updateGame(game: GameState) {
  publish({ ...snapshot, games: { ...snapshot.games, [game.id]: game } });
}
function preparePlay(gameId: string, cardId: string) {
  const game = snapshot.games[gameId];
  const card = game?.hand.find((item) => item.id === cardId);
  if (!game || game.currentPlayerId !== game.selfPlayerId || !card) return null;
  const targets =
    card.kind === 'attack'
      ? game.players
          .filter((p) => p.id !== game.selfPlayerId)
          .flatMap((p) =>
            p.stable.map((item) => ({ ...item, description: `${p.name} · ${item.description}` })),
          )
      : card.kind === 'return'
        ? game.discard
        : [];
  return { card, targets, requiresTarget: card.kind === 'attack' || card.kind === 'return' };
}
export const mockApi = {
  subscribe(listener: () => void) {
    listeners.add(listener);
    return () => listeners.delete(listener);
  },
  getSnapshot() {
    return snapshot;
  },
  getRooms() {
    return Object.values(snapshot.rooms).map((room) => room.game);
  },
  getRoom(id: string) {
    return snapshot.rooms[id];
  },
  getGame(id: string) {
    return snapshot.games[id];
  },
  getRoomConstraints() {
    return roomConstraints;
  },
  createRoom() {
    const id = String(nextRoomId++);
    const game: LobbyGame = {
      id,
      name: `Партия #${id}`,
      seats: roomConstraints.maxPlayers,
      occupied: 1,
      needs_password: false,
      mine: true,
    };
    const room = makeRoom(game);
    publish({
      ...snapshot,
      rooms: { ...snapshot.rooms, [id]: room },
      games: { ...snapshot.games, [id]: makeGame(room) },
    });
    return room;
  },
  updateRoom(
    id: string,
    changes: { name: string; seats: number; needsPassword: boolean; password: string },
  ) {
    const room = snapshot.rooms[id];
    if (
      !room ||
      !changes.name.trim() ||
      (changes.needsPassword && !room.game.needs_password && !changes.password.trim()) ||
      changes.seats < Math.max(roomConstraints.minPlayers, room.players.length) ||
      changes.seats > roomConstraints.maxPlayers
    )
      return false;
    const game = {
      ...room.game,
      name: changes.name.trim(),
      seats: changes.seats,
      needs_password: changes.needsPassword,
    };
    const updatedGame = snapshot.games[id];
    publish({
      ...snapshot,
      rooms: { ...snapshot.rooms, [id]: { ...room, game } },
      games: updatedGame
        ? { ...snapshot.games, [id]: { ...updatedGame, name: game.name } }
        : snapshot.games,
    });
    return true;
  },
  cancelRoom(id: string) {
    if (!snapshot.rooms[id]) return;
    const rooms = { ...snapshot.rooms };
    const games = { ...snapshot.games };
    delete rooms[id];
    delete games[id];
    publish({ ...snapshot, rooms, games });
  },
  startGame(id: string) {
    const room = snapshot.rooms[id];
    if (!room || room.players.length < roomConstraints.minPlayers) return false;
    const updated = { ...room, game: { ...room.game, started: true } };
    publish({
      ...snapshot,
      rooms: { ...snapshot.rooms, [id]: updated },
      games: { ...snapshot.games, [id]: makeGame(updated) },
    });
    return true;
  },
  preparePlay,
  playCard(id: string, cardId: string, targetId?: string) {
    const plan = preparePlay(id, cardId);
    const game = snapshot.games[id];
    if (!plan || !game) return false;
    const target = plan.targets.find((item) => item.id === targetId);
    if (plan.requiresTarget && !target) return false;
    const { card } = plan;
    let hand = game.hand.filter((item) => item.id !== card.id);
    let players = game.players;
    let discard = game.discard;
    let deck = game.deck;
    if (card.kind === 'stable')
      players = players.map((p) =>
        p.id === game.selfPlayerId ? { ...p, stable: [...p.stable, card] } : p,
      );
    else discard = [...discard, card];
    if (card.kind === 'attack' && target) {
      const originalTarget = game.players
        .flatMap((player) => player.stable)
        .find((item) => item.id === target.id);
      if (!originalTarget) return false;
      players = players.map((p) => ({
        ...p,
        stable: p.stable.filter((item) => item.id !== target.id),
      }));
      discard = [...discard, originalTarget];
    }
    if (card.kind === 'return' && target) {
      discard = discard.filter((item) => item.id !== target.id);
      hand = [...hand, target];
    }
    if (card.kind === 'draw' && deck > 0) {
      deck -= 1;
      sequence += 1;
      hand = [...hand, drawTemplate(`draw-${sequence}`)];
    }
    players = players.map((player) =>
      player.id === game.selfPlayerId ? { ...player, handCount: hand.length } : player,
    );
    updateGame({ ...game, hand, players, discard, deck });
    return true;
  },
  leaveGame(id: string) {
    const game = snapshot.games[id];
    const room = snapshot.rooms[id];
    if (!game || !room) return false;
    const updatedGame = {
      ...game,
      hand: [],
      players: game.players.map((player) =>
        player.id === game.selfPlayerId ? { ...player, handCount: 0 } : player,
      ),
      discard: [...game.discard, ...game.hand],
    };
    const updatedRoom = { ...room, game: { ...room.game, mine: true, started: true } };
    publish({
      ...snapshot,
      rooms: { ...snapshot.rooms, [id]: updatedRoom },
      games: { ...snapshot.games, [id]: updatedGame },
    });
    return true;
  },
  endTurn(id: string) {
    const game = snapshot.games[id];
    if (!game || game.currentPlayerId !== game.selfPlayerId || game.players.length < 2)
      return false;
    const index = game.players.findIndex((p) => p.id === game.currentPlayerId);
    const next = game.players[(index + 1) % game.players.length];
    updateGame({ ...game, currentPlayerId: next.id, turn: game.turn + 1 });
    return true;
  },
};
