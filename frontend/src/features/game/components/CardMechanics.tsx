import { useEffect, useId, useLayoutEffect, useRef, useState } from 'react';
import { getMechanic, type Mechanic } from '../../../core/mechanics/catalog.mjs';
import type { Card } from '../../../core/api/types';
import { AssetIcon } from '../../../core/ui/Icon';

function MechanicTip({ mechanic, actions }: { mechanic: Mechanic; actions: string[] }) {
  const [open, setOpen] = useState(false);
  const pinned = useRef(false);
  const touchFocus = useRef(false);
  const container = useRef<HTMLDivElement>(null);
  const content = useRef<HTMLDivElement>(null);
  const id = useId();
  useLayoutEffect(() => {
    if (open) content.current?.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'instant' });
  }, [open]);
  useEffect(() => {
    if (!open) return;
    const outside = (event: PointerEvent) => {
      if (!container.current?.contains(event.target as Node)) {
        pinned.current = false;
        setOpen(false);
      }
    };
    const escape = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        pinned.current = false;
        setOpen(false);
      }
    };
    document.addEventListener('pointerdown', outside);
    document.addEventListener('keydown', escape);
    return () => {
      document.removeEventListener('pointerdown', outside);
      document.removeEventListener('keydown', escape);
    };
  }, [open]);
  return (
    <div
      ref={container}
      className="mechanic-tip"
      onPointerEnter={(event) => { if (event.pointerType === 'mouse') setOpen(true); }}
      onPointerLeave={(event) => {
        if (event.pointerType === 'mouse' && !pinned.current && !container.current?.contains(document.activeElement)) setOpen(false);
      }}
      onBlur={(event) => {
        if (!event.currentTarget.contains(event.relatedTarget)) { pinned.current = false; setOpen(false); }
      }}
      onKeyDown={(event) => {
        if (event.key === 'Escape' && open) {
          event.preventDefault();
          event.stopPropagation();
          pinned.current = false;
          setOpen(false);
        }
      }}
    >
      <button
        type="button"
        className="mechanic-tip-button"
        aria-expanded={open}
        aria-describedby={open ? id : undefined}
        onPointerDown={(event) => { touchFocus.current = event.pointerType === 'touch'; }}
        onFocus={() => {
          if (!touchFocus.current) setOpen(true);
          touchFocus.current = false;
        }}
        onClick={() => {
          touchFocus.current = false;
          pinned.current = !pinned.current;
          setOpen(pinned.current);
        }}
      >
        <AssetIcon code={mechanic.icon} /> {mechanic.name}
      </button>
      {open && <div ref={content} id={id} role="tooltip" className="mechanic-tip-content">
        <p>{mechanic.rule}</p>
        <p><strong>Пример</strong> {mechanic.example}</p>
        {actions.map((action, index) => <p key={index}><strong>Действие карты</strong> {action}</p>)}
      </div>}
    </div>
  );
}

export function CardMechanics({ card }: { card: Card }) {
  const codes = [...new Set(card.mechanics ?? [])];
  return (
    <aside className="card-browser-info" aria-label="Описание карты">
      <h3>{card.name}</h3>
      <p className="card-browser-description">{card.description || 'У карты нет описания.'}</p>
      <h4>Механики</h4>
      {codes.length ? <div className="mechanic-list">
        {codes.map((code) => {
          const mechanic = getMechanic(code);
          if (!mechanic) return <p key={code}>Неизвестная механика {code}</p>;
          const actions = (card.effectProgram ?? [])
            .filter((entry) => entry.code === code && (entry.effect || entry.blocked_code))
            .map((entry) => {
              if (entry.blocked_code) return `Запрещает: ${getMechanic(entry.blocked_code)?.name ?? entry.blocked_code}`;
              const effect = entry.effect!;
              return `${getMechanic(effect.code)?.name ?? effect.code}${effect.count ? ` × ${effect.count}` : ''}`;
            });
          return <MechanicTip key={code} mechanic={mechanic} actions={actions} />;
        })}
      </div> : <p>У этой карты нет механик.</p>}
    </aside>
  );
}
