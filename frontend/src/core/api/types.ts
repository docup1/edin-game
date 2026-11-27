export interface LobbyGame {
  id: string;
  name: string;
  seats: number;
  occupied: number;
  needs_password: boolean;
  mine?: boolean;
  started?: boolean;
}
export type RoomPlayer = { id: string; name: string; host: boolean };
export type CardType =
  | 'baby_unicorn'
  | 'basic_unicorn'
  | 'magic_unicorn'
  | 'spell'
  | 'downgrade'
  | 'upgrade'
  | 'instant';
export type Card = {
  id: string;
  name: string;
  description: string;
  type: CardType;
  kind: 'stable' | 'attack' | 'return' | 'draw';
  icon: string;
  img_link?: string | null;
};
export type Player = { id: string; name: string; handCount: number; stable: Card[] };
export interface GameState {
  id: string;
  name: string;
  players: Player[];
  hand: Card[];
  discard: Card[];
  deck: number;
  turn: number;
  currentPlayerId: string;
  selfPlayerId: string;
}
export interface RoomState {
  game: LobbyGame;
  players: RoomPlayer[];
}
export interface MockSnapshot {
  rooms: Record<string, RoomState>;
  games: Record<string, GameState>;
}
