export type InviteState = 'joinable' | 'full' | 'started' | 'missing';

export interface InviteGameSummary {
  started: boolean;
  occupied: number;
  seats: number;
}

export function getInviteState(game: InviteGameSummary | null | undefined): InviteState;

export function getPartyAccess(
  games: Array<{ id: string | number }>,
  id: string | number,
): 'member' | 'invite';
