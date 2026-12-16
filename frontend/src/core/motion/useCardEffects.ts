import { useEffect, type RefObject } from 'react';
import type { TableActivity } from '../../features/game/table-activity';

export function useCardEffects(
  root: RefObject<HTMLDivElement | null>,
  activity: TableActivity[] | undefined,
  selfPlayerId: string,
  quiet: boolean,
) {
  useEffect(() => {
    const table = root.current;
    if (!table || !activity || quiet) return;
    const animations: Animation[] = [];
    const seat = (playerId: number) => table.querySelector(`[data-seat-player="${playerId}"]`);

    activity.forEach((action, index) => {
      const own = String(action.playerId) === selfPlayerId;
      const destination =
        action.kind === 'discard'
          ? table.querySelector('.discard-pile')
          : action.kind === 'draw' && own
            ? table.querySelector('.hand-toggle')
            : seat(action.playerId);
      const source =
        action.kind === 'draw'
          ? table.querySelector('.deck-pile')
          : (action.kind === 'play' || action.kind === 'discard') && own
            ? table.querySelector('.hand-toggle')
            : seat(action.fromPlayerId);
      if (!source || !destination) return;

      const from = source.getBoundingClientRect();
      const to = destination.getBoundingClientRect();
      const ghost = document.createElement('div');
      ghost.className = 'motion-flight game-card table-card-flight';
      ghost.setAttribute('aria-hidden', 'true');
      ghost.textContent = action.kind === 'draw' ? '✦' : action.card.name;
      ghost.style.left = `${from.left + from.width / 2}px`;
      ghost.style.top = `${from.top + from.height / 2}px`;
      if (action.kind === 'draw') {
        ghost.classList.add('table-card-back');
      } else {
        const face = table.querySelector(`[data-stable-card="${action.card.card_id}"]`);
        const artwork = face?.querySelector('.card-art');
        if (artwork) {
          ghost.dataset.cardType = (face as HTMLElement).dataset.cardType;
          ghost.replaceChildren(artwork.cloneNode(true));
        }
      }
      document.body.appendChild(ghost);
      const dx = to.left + to.width / 2 - from.left - from.width / 2;
      const dy = to.top + to.height / 2 - from.top - from.height / 2;
      const animation = ghost.animate(
        [
          { transform: 'translate(-50%, -50%) scale(.7)', opacity: 0.9 },
          {
            transform: `translate(calc(-50% + ${dx / 2}px), calc(-50% + ${dy / 2 - 60}px)) scale(1)`,
            opacity: 1,
          },
          {
            transform: `translate(calc(-50% + ${dx}px), calc(-50% + ${dy}px)) scale(.65)`,
            opacity: 0,
          },
        ],
        { duration: 480, delay: index * 100, easing: 'ease-out', fill: 'backwards' },
      );
      animation.onfinish = () => ghost.remove();
      animation.oncancel = () => ghost.remove();
      animations.push(animation);
    });

    return () => animations.forEach((animation) => animation.cancel());
  }, [root, activity, selfPlayerId, quiet]);
}
