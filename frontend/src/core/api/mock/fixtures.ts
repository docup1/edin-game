import type {
  Card,
  CardType,
  LobbyGame,
  RoomState,
  GameState,
  MockSnapshot,
  Player,
} from '../types';
export const menuTitle = 'Карточная игра про единорогов';
export const roomConstraints = { minPlayers: 2, maxPlayers: 6 };
const names = ['Вы', 'Алексей', 'Мария', 'Дмитрий', 'Анна', 'Илья'];
const card = (
  id: string,
  name: string,
  description: string,
  kind: Card['kind'],
  icon: string,
  type: CardType,
): Card => ({ id, name, description, kind, icon, type });
const templates: Card[] = [
  card(
    'h1',
    'Обычный единорог',
    'Просто единорог. Считается за единорога.',
    'stable',
    '✦',
    'basic_unicorn',
  ),
  card('h2', 'Малыш-единорог', 'Ещё один единорог для стада.', 'stable', '♡', 'baby_unicorn'),
  card('h3', 'Единорог-гроза', 'Уничтожает карту в чужом стойле.', 'attack', 'ϟ', 'magic_unicorn'),
  card('h4', 'Щит стойла', 'Защищает стойло от уничтожения и жертв.', 'stable', '⬡', 'upgrade'),
  card('h5', 'Возврат', 'Достаёт выбранную карту из сброса в руку.', 'return', '↶', 'spell'),
  card('h6', 'Волшебный добор', 'Возьмите карту из колоды.', 'draw', '✧', 'spell'),
];
const fixtureGames: LobbyGame[] = [
  { id: '104', name: 'Вечер единорогов', seats: 6, occupied: 3, needs_password: false },
  { id: '105', name: 'Закрытая партия', seats: 6, occupied: 5, needs_password: true },
  { id: '106', name: 'Большое стадо', seats: 6, occupied: 6, needs_password: false },
  { id: '107', name: 'Наша партия', seats: 4, occupied: 2, needs_password: false, mine: true },
  {
    id: '108',
    name: 'Единороги в деле',
    seats: 4,
    occupied: 4,
    needs_password: false,
    started: true,
  },
];
export function makeRoom(game: LobbyGame): RoomState {
  return {
    game,
    players: names
      .slice(0, game.occupied)
      .map((name, i) => ({ id: i === 0 ? 'me' : `p${i}`, name, host: i === 0 })),
  };
}
export function makeGame(room: RoomState): GameState {
  const hand = templates.map((c) => ({ ...c }));
  const players: Player[] = room.players.map((p, i) => ({
    id: p.id,
    name: p.name,
    handCount: i === 0 ? hand.length : 3 + (i % 3),
    stable: Array.from({ length: i === 0 ? 3 : 2 + (i % 4) }, (_, j) => ({
      ...templates[(i + j) % 4],
      id: `${p.id}-stable-${j}`,
    })),
  }));
  return {
    id: room.game.id,
    name: room.game.name,
    players,
    hand,
    discard: [templates[0], templates[3], templates[1]].map((c, i) => ({
      ...c,
      id: `discard-${i}`,
    })),
    deck: 42,
    turn: 12,
    currentPlayerId: 'me',
    selfPlayerId: 'me',
  };
}
export function initialSnapshot(): MockSnapshot {
  const rooms = Object.fromEntries(fixtureGames.map((g) => [g.id, makeRoom({ ...g })]));
  return {
    rooms,
    games: Object.fromEntries(Object.entries(rooms).map(([id, room]) => [id, makeGame(room)])),
  };
}
export function drawTemplate(id: string): Card {
  return { ...templates[0], id };
}
