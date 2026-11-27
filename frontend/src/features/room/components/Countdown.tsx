import { useEffect, useRef, useState } from 'react';
export function Countdown({ onComplete }: { onComplete: () => void }) {
  const [count, setCount] = useState(3);
  const callback = useRef(onComplete);
  useEffect(() => {
    callback.current = onComplete;
  }, [onComplete]);
  useEffect(() => {
    const timers = [
      window.setTimeout(() => setCount(2), 1000),
      window.setTimeout(() => setCount(1), 2000),
      window.setTimeout(() => setCount(0), 3000),
      window.setTimeout(() => callback.current(), 3700),
    ];
    return () => timers.forEach(clearTimeout);
  }, []);
  return (
    <output className="countdown-overlay" aria-live="polite" aria-atomic="true">
      <span key={count} className="countdown-value">
        {count > 0 ? count : 'Погнали!!!'}
      </span>
    </output>
  );
}
