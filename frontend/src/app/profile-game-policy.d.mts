export type ProfileGameStatus = 'waiting' | 'playing' | 'completed';
export type ProfileGameResult = 'win' | 'loss' | 'disqualified' | 'left';

export function profileGameStatusLabel(game: { status: ProfileGameStatus }): string;
export function profileGameResultLabel(game: {
  result: ProfileGameResult;
  status: 'playing' | 'completed';
}): string;
export function profileGameDate(game: {
  result: ProfileGameResult;
  disqualified_at?: string | null;
  finished_at?: string | null;
}): { value: string | null; label: 'Выбыли' | 'Завершена' };
export function formatProfileGameDate(value: string | null | undefined): string | null;
