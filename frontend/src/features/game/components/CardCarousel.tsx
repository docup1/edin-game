import { useCallback, useEffect, useLayoutEffect, useRef } from 'react';
import type { PointerEvent } from 'react';
import { useQuietMotion } from '../../../core/motion';
import { cardTypeLabels } from '../model';
import type { Card } from '../model';
import { CardFace } from './CardFace';
type Props = { cards: Card[]; index: number; onChange: (index: number) => void };
type Drag = { pointerId: number; x: number; scroll: number; target: number; moved: boolean };
export function CardCarousel({ cards, index, onChange }: Props) {
  const track = useRef<HTMLDivElement>(null);
  const drag = useRef<Drag | null>(null);
  const suppressClick = useRef(false);
  const updateFrame = useRef<number | null>(null);
  const dragFrame = useRef<number | null>(null);
  const quiet = useQuietMotion();
  const initialIndex = useRef(index);

  useLayoutEffect(() => {
    const el = track.current;
    const card = el?.querySelector<HTMLElement>(`[data-carousel-index="${initialIndex.current}"]`);
    if (el && card) el.scrollLeft = card.offsetLeft + card.offsetWidth / 2 - el.clientWidth / 2;
  }, []);

  const clampScroll = useCallback((value: number) => {
    const el = track.current;
    if (!el) return value;
    return Math.max(0, Math.min(value, el.scrollWidth - el.clientWidth));
  }, []);

  const nearestIndex = useCallback((scroll: number) => {
    const el = track.current;
    if (!el) return 0;
    const center = scroll + el.clientWidth / 2;
    let closest = 0;
    let distance = Infinity;
    el.querySelectorAll<HTMLElement>('[data-carousel-index]').forEach((node) => {
      const diff = Math.abs(node.offsetLeft + node.offsetWidth / 2 - center);
      if (diff < distance) {
        distance = diff;
        closest = Number(node.dataset.carouselIndex);
      }
    });
    return closest;
  }, []);

  const goTo = useCallback(
    (next: number) => {
      const el = track.current;
      const card = el?.querySelector<HTMLElement>(`[data-carousel-index="${next}"]`);
      if (!el || !card) return;
      el.scrollTo({
        left: clampScroll(card.offsetLeft + card.offsetWidth / 2 - el.clientWidth / 2),
        behavior: quiet ? 'instant' : 'smooth',
      });
    },
    [clampScroll, quiet],
  );

  useEffect(
    () => () => {
      if (updateFrame.current !== null) cancelAnimationFrame(updateFrame.current);
      if (dragFrame.current !== null) cancelAnimationFrame(dragFrame.current);
    },
    [],
  );

  function updateIndex() {
    if (updateFrame.current !== null) return;
    updateFrame.current = requestAnimationFrame(() => {
      updateFrame.current = null;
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

  function animateDrag() {
    if (dragFrame.current !== null) return;
    const step = () => {
      dragFrame.current = null;
      const el = track.current;
      const current = drag.current;
      if (!el || !current) return;
      const diff = current.target - el.scrollLeft;
      if (Math.abs(diff) < 0.5) {
        el.scrollLeft = current.target;
        return;
      }
      el.scrollLeft += diff * 0.22;
      dragFrame.current = requestAnimationFrame(step);
    };
    dragFrame.current = requestAnimationFrame(step);
  }

  function pointerDown(e: PointerEvent<HTMLDivElement>) {
    if (drag.current || (e.pointerType === 'mouse' && e.button !== 0)) return;
    suppressClick.current = false;
    drag.current = {
      pointerId: e.pointerId,
      x: e.clientX,
      scroll: e.currentTarget.scrollLeft,
      target: e.currentTarget.scrollLeft,
      moved: false,
    };
    e.currentTarget.style.scrollSnapType = 'none';
  }

  function pointerMove(e: PointerEvent<HTMLDivElement>) {
    const current = drag.current;
    if (!current || current.pointerId !== e.pointerId) return;
    const delta = e.clientX - current.x;
    if (!current.moved && Math.abs(delta) <= 4) return;
    if (!current.moved) {
      current.moved = true;
      if (!e.currentTarget.hasPointerCapture(e.pointerId))
        e.currentTarget.setPointerCapture(e.pointerId);
    }
    e.preventDefault();
    current.target = clampScroll(current.scroll - delta);
    if (quiet) {
      e.currentTarget.scrollLeft = current.target;
    } else {
      animateDrag();
    }
  }

  function pointerEnd(e: PointerEvent<HTMLDivElement>) {
    const current = drag.current;
    if (!current || current.pointerId !== e.pointerId) return;
    if (dragFrame.current !== null) {
      cancelAnimationFrame(dragFrame.current);
      dragFrame.current = null;
    }
    e.currentTarget.style.scrollSnapType = '';
    drag.current = null;
    if (!current.moved) return;
    suppressClick.current = true;
    goTo(nearestIndex(current.target));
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
          <Icon name="back" />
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
          <Icon name="next" />
        </button>
      </div>
    </>
  );
}
import { Icon } from '../../../core/ui/Icon';
