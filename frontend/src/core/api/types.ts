export interface LobbyGame {
  id: string;
  name: string;
  seats: number;
  occupied: number;
  needs_password: boolean;
  mine?: boolean;
  started?: boolean;
}
export interface ProfileActiveGame {
  id: number;
  name: string;
  status: 'waiting' | 'playing';
  started: boolean;
  occupied: number;
  seats: number;
  created_at: string | null;
  started_at: string | null;
}
export interface ProfileCompletedGame {
  id: number;
  name: string;
  result: 'win' | 'loss' | 'disqualified' | 'left';
  status: 'playing' | 'completed';
  started_at: string | null;
  disqualified_at: string | null;
  finished_at: string | null;
}
export interface ProfileGamesResponse {
  active: ProfileActiveGame[];
  completed: ProfileCompletedGame[];
}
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
  effect?: 'shield' | 'cards' | 'steal' | 'star';
  img_link?: string | null;
  mechanics?: string[];
  effectProgram?: {
    code: string;
    count?: number;
    blocked_code?: string;
    effect?: { code: string; count?: number };
  }[] | null;
};
export type Player = {
  id: string;
  name: string;
  avatar?: string | null;
  profileId?: string;
  handCount: number;
  stable: Card[];
  disqualified?: boolean;
  disqualificationReason?: string | null;
};
