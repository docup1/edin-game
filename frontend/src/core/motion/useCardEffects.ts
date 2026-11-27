import { useEffect } from 'react';
import type { Card } from '../api/types';
export function useCardEffects(quiet: boolean) {
  useEffect(() => {
    if (quiet) return;
    const timeouts = new Set<number>();
    const animations = new Set<Animation>();
    const handler = (event: Event) => {
      const { card, target } = (event as CustomEvent<{ card: Card; target?: Card }>).detail;
      const source = document.querySelector<HTMLElement>(`[data-hand-card="${card.id}"]`);
      const destination = document.querySelector<HTMLElement>(
        card.kind === 'stable' ? '.seat-0' : '.discard-pile',
      );
      const fly = (from: HTMLElement | null, to: HTMLElement | null, symbol: string) => {
        if (!from || !to) return;
        const a = from.getBoundingClientRect(),
          b = to.getBoundingClientRect();
        if (!a.width || !b.width) return;
        const ghost = document.createElement('div');
        ghost.className = 'motion-flight game-card';
        const artwork = from.matches('[data-hand-card]') ? from.querySelector('.card-art') : null;
        if (artwork) {
          ghost.dataset.cardType = card.type;
          ghost.appendChild(artwork.cloneNode(true));
        } else {
          ghost.textContent = symbol;
        }
        Object.assign(ghost.style, {
          left: `${a.left}px`,
          top: `${a.top}px`,
          width: `${a.width}px`,
          height: `${a.height}px`,
          minHeight: '0',
          display: 'grid',
          placeItems: 'center',
          fontSize: '32px',
          background: '#fff',
        });
        document.body.appendChild(ghost);
        const animation = ghost.animate(
          [
            { transform: 'translate(0,0) rotate(0deg) scale(1)', opacity: 1 },
            {
              transform: `translate(${b.left - a.left}px,${b.top - a.top}px) rotate(14deg) scale(.38)`,
              opacity: 0.2,
            },
          ],
          { duration: 600, easing: 'cubic-bezier(.2,.75,.3,1)', fill: 'forwards' },
        );
        animations.add(animation);
        animation.onfinish = () => {
          ghost.remove();
          animations.delete(animation);
        };
        animation.oncancel = () => {
          ghost.remove();
          animations.delete(animation);
        };
      };
      fly(source, destination, card.icon);
      if (card.kind === 'draw')
        fly(document.querySelector('.deck-pile'), document.querySelector('.hand-toggle'), '✦');
      if (card.kind === 'return' && target)
        fly(
          document.querySelector('.discard-pile'),
          document.querySelector('.hand-toggle'),
          target.icon,
        );
      if (destination) {
        const r = destination.getBoundingClientRect();
        ['✦', '✧', '★', '✦', '✧'].forEach((symbol, i) => {
          const spark = document.createElement('span');
          spark.className = 'motion-spark';
          spark.textContent = symbol;
          spark.style.left = `${r.left + r.width / 2}px`;
          spark.style.top = `${r.top + r.height / 2}px`;
          spark.style.color = ['#f2639d', '#7b78cd', '#f9a900', '#00a8d4', '#7acb54'][i];
          spark.style.setProperty('--spark-x', `${(i - 2) * 22}px`);
          spark.style.setProperty('--spark-y', `${-32 - Math.abs(i - 2) * 8}px`);
          document.body.appendChild(spark);
          const timer = window.setTimeout(() => {
            spark.remove();
            timeouts.delete(timer);
          }, 600);
          timeouts.add(timer);
        });
      }
    };
    window.addEventListener('edin-card-play', handler);
    return () => {
      window.removeEventListener('edin-card-play', handler);
      animations.forEach((a) => a.cancel());
      timeouts.forEach(clearTimeout);
      document.querySelectorAll('.motion-spark').forEach((e) => e.remove());
    };
  }, [quiet]);
}
