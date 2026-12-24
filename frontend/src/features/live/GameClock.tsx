import { useEffect, useState } from 'react';
import { formatTurnCountdown, secondsUntil } from '../game/turn-clock.mjs';

export function GameClock({ kind, deadline }: { kind: 'turn' | 'choice'; deadline: string }) {
  const [seconds, setSeconds] = useState(() => secondsUntil(deadline));

  useEffect(() => {
    const update = () => setSeconds(secondsUntil(deadline));
    update();
    const timer = window.setInterval(update, 1000);
    return () => window.clearInterval(timer);
  }, [deadline]);

  const countdown = formatTurnCountdown(seconds);
  const label = kind === 'choice' ? 'Выбор' : 'Ход';
  return (
    <time
      className={`game-turn-clock game-clock-fixed${seconds !== null && seconds <= 60 ? ' is-warning' : ''}`}
      dateTime={deadline}
      aria-label={`${label}: осталось ${countdown}`}
      data-clock-kind={kind}
    >
      {label}: {countdown}
    </time>
  );
}
