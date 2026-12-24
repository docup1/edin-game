export function secondsUntil(deadlineAt: string | null | undefined, nowMilliseconds?: number): number | null;
export function formatTurnCountdown(seconds: number | null | undefined): string;
export function getGameClock(turnDeadline: string | null | undefined, choiceDeadline: string | null | undefined, finished?: boolean): { kind: 'turn' | 'choice'; deadline: string } | null;
