import { useEffect } from 'react';
import { AnimatePresence, MotionConfig, motion, useReducedMotion } from 'motion/react';
import { useOutlet, useLocation } from 'react-router';
import { usePreferences } from '../settings/preferences';
export const spring = { type: 'spring' as const, stiffness: 440, damping: 27 };
export function useQuietMotion() {
  const { settings } = usePreferences();
  const system = useReducedMotion();
  return settings.motion || !!system;
}
export function MotionRoot() {
  const quiet = useQuietMotion();
  const location = useLocation();
  const outlet = useOutlet();
  useEffect(() => {
    if (quiet) return;
    const timers = new Set<number>();
    const click = (event: MouseEvent) => {
      const button = (event.target as Element).closest('button:not(:disabled), a.neo-button');
      if (!button) return;
      const r = button.getBoundingClientRect();
      ['2728', '1F31F', '2B50'].forEach((symbol, i) => {
        const spark = document.createElement('img');
        spark.className = 'motion-spark';
        spark.src = `/icons/openmoji/${symbol}.svg`;
        spark.alt = '';
        spark.setAttribute('aria-hidden', 'true');
        spark.style.left = `${r.left + r.width / 2}px`;
        spark.style.top = `${r.top + r.height / 2}px`;
        spark.style.filter = `hue-rotate(${[280, 150, 0][i]}deg)`;
        spark.style.setProperty('--spark-x', `${(i - 1) * 25}px`);
        spark.style.setProperty('--spark-y', `${-20 - i * 8}px`);
        document.body.appendChild(spark);
        const timer = window.setTimeout(() => {
          spark.remove();
          timers.delete(timer);
        }, 600);
        timers.add(timer);
      });
    };
    document.addEventListener('click', click);
    return () => {
      document.removeEventListener('click', click);
      timers.forEach(clearTimeout);
      document.querySelectorAll('.motion-spark').forEach((e) => e.remove());
    };
  }, [quiet]);
  return (
    <MotionConfig
      reducedMotion={quiet ? 'always' : 'never'}
      transition={quiet ? { duration: 0 } : spring}
    >
      <AnimatePresence mode="wait" initial={false}>
        <motion.div
          key={location.pathname}
          className="route-screen"
          initial={quiet ? false : { opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={
            quiet
              ? { opacity: 0, transition: { duration: 0 } }
              : { opacity: 0, transition: { duration: 0.16 } }
          }
          transition={{ duration: quiet ? 0 : 0.14 }}
        >
          {outlet}
        </motion.div>
      </AnimatePresence>
      <AnimatePresence initial={false}>
        {!quiet && (
          <motion.div
            key={location.key}
            className="route-rainbow"
            aria-hidden="true"
            initial={{ scaleX: 1, originX: 1 }}
            animate={{ scaleX: 0 }}
            exit={{ opacity: 0 }}
            transition={{ duration: 0.25, delay: 0.16, ease: 'easeInOut' }}
          />
        )}
      </AnimatePresence>
    </MotionConfig>
  );
}
