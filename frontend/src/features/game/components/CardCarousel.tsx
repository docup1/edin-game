import { useCallback, useEffect, useRef } from 'react';
import type { PointerEvent } from 'react';
import { useQuietMotion } from '../../../core/motion';
import { cardTypeLabels } from '../model';
import type { Card } from '../model';
import { CardFace } from './CardFace';
type Props = { cards: Card[]; index: number; onChange: (index: number) => void };
export function CardCarousel({ cards, index, onChange }: Props) {
  const track = useRef<HTMLDivElement>(null);
  const drag = useRef<{ x: number; scroll: number; moved: boolean } | null>(null);
  const suppressClick = useRef(false);
  const frame = useRef<number | null>(null);
  const quiet = useQuietMotion();
  const goTo = useCallback(
    (next: number) => {
      const el = track.current;
      const card = el?.querySelector<HTMLElement>(`[data-carousel-index="${next}"]`);
      if (!el || !card) return;
      el.scrollTo({
        left: card.offsetLeft + card.offsetWidth / 2 - el.clientWidth / 2,
        behavior: quiet ? 'instant' : 'smooth',
      });
    },
    [quiet],
  );

  useEffect(
    () => () => {
      if (frame.current !== null) cancelAnimationFrame(frame.current);
    },
    [],
  );
  function updateIndex() {
    if (frame.current !== null) return;
    frame.current = requestAnimationFrame(() => {
      frame.current = null;
      const el = track.current;
      if (!el) return;
      const center = el.scrollLeft + el.clientWidth / 2;
      const gap = Number.parseFloat(getComputedStyle(el).columnGap) || 0;
      let closest = 0;
      let distance = Infinity;
      el.querySelectorAll<HTMLElement>('[data-carousel-index]').forEach((node) => {
        const diff = Math.abs(node.offsetLeft + node.offsetWidth / 2 - center);
        const progress = Math.min(1, diff / (node.offsetWidth + gap));
        node.style.setProperty('--card-scale', String(quiet ? 1 : 1 - 0.18 * progress));
        if (diff < distance) {
          distance = diff;
          closest = Number(node.dataset.carouselIndex);
        }
      });
      if (closest !== index) onChange(closest);
    });
  }
  function pointerDown(e: PointerEvent<HTMLDivElement>) {
    if (e.pointerType !== 'mouse' || e.button !== 0) return;
    suppressClick.current = false;
    drag.current = { x: e.clientX, scroll: e.currentTarget.scrollLeft, moved: false };
  }
  function pointerMove(e: PointerEvent<HTMLDivElement>) {
    if (!drag.current) return;
    const delta = e.clientX - drag.current.x;
    if (Math.abs(delta) > 4) drag.current.moved = true;
    if (drag.current.moved) {
      if (!e.currentTarget.hasPointerCapture(e.pointerId))
        e.currentTarget.setPointerCapture(e.pointerId);
      e.preventDefault();
      e.currentTarget.scrollLeft = drag.current.scroll - delta;
    }
  }
  function pointerEnd() {
    if (drag.current?.moved) suppressClick.current = true;
    drag.current = null;
  }
  return (
    <>
      <div
        className="carousel-track"
        ref={track}
        onScroll={updateIndex}
        onPointerDown={pointerDown}
        onPointerMove={pointerMove}
        onPointerUp={pointerEnd}
        onPointerCancel={pointerEnd}
        aria-label="Карты: прокрутите влево или вправо"
        data-reduced-motion={quiet}
      >
        {cards.map((card, i) => (
          <button
            type="button"
            key={card.id}
            data-carousel-index={i}
            data-card-type={card.type}
            className={`game-card carousel-item ${i === index ? 'current' : ''}`}
            aria-label={`${card.name} · ${cardTypeLabels[card.type]}`}
            aria-current={i === index ? 'true' : undefined}
            onClick={() => {
              if (suppressClick.current) {
                suppressClick.current = false;
                return;
              }
              goTo(i);
            }}
          >
            <CardFace card={card} />
          </button>
        ))}
      </div>
      <div className="carousel-controls">
        <button
          className="neo-button"
          disabled={index === 0}
          onClick={() => goTo(index - 1)}
          aria-label="Предыдущая карта"
        >
          ←
        </button>
        <strong>
          {index + 1} / {cards.length}
        </strong>
        <button
          className="neo-button"
          disabled={index === cards.length - 1}
          onClick={() => goTo(index + 1)}
          aria-label="Следующая карта"
        >
          →
        </button>
      </div>
    </>
  );
}
