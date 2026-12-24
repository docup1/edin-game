export function secondsUntil(deadlineAt, nowMilliseconds = Date.now()) {
  if (!deadlineAt) return null;
  const deadlineMilliseconds = Date.parse(deadlineAt);
  if (!Number.isFinite(deadlineMilliseconds)) return null;
  return Math.max(0, Math.ceil((deadlineMilliseconds - nowMilliseconds) / 1000));
}

export function formatTurnCountdown(seconds) {
  if (seconds === null || seconds === undefined) return '--:--';
  const remaining = Math.max(0, Math.trunc(seconds));
  const minutes = Math.floor(remaining / 60);
  const secondsPart = remaining % 60;
  return `${String(minutes).padStart(2, '0')}:${String(secondsPart).padStart(2, '0')}`;
}

export function getGameClock(turnDeadline, choiceDeadline, finished = false) {
  if (finished) return null;
  if (secondsUntil(choiceDeadline) !== null) return { kind: 'choice', deadline: choiceDeadline };
  if (secondsUntil(turnDeadline) !== null) return { kind: 'turn', deadline: turnDeadline };
  return null;
}
