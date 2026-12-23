import { useEffect, useRef, useState } from 'react';
import type { ReactNode } from 'react';
import type { Card } from '../model';
import { CardCarousel } from './CardCarousel';
import { Icon } from '../../../core/ui/Icon';
import { CardMechanics } from './CardMechanics';
import { LoadingMark } from '../../../core/ui/Loading';

type Props = {
  title: string;
  cards: Card[];
  mode: 'view' | 'select';
  status?: string;
  searchable?: boolean;
  busy?: boolean;
  initialIndex?: number;
  actionLabel?: string;
  isActionDisabled?: (card: Card) => boolean;
  closeLabel?: string;
  captions?: Record<string, string>;
  emptyContent?: ReactNode;
  onClose?: () => void;
  onSelect?: (card: Card) => void;
};

export function CardBrowser({ title, cards, mode, status, searchable, busy, initialIndex = 0, actionLabel, isActionDisabled, closeLabel, captions, emptyContent, onClose, onSelect }: Props) {
  const screen = useRef<HTMLElement>(null);
  const [index, setIndex] = useState(initialIndex);
  const [query, setQuery] = useState('');
  const visible = cards.filter((card) => card.name.toLocaleLowerCase().includes(query.trim().toLocaleLowerCase()));
  const currentIndex = Math.min(index, Math.max(0, visible.length - 1));
  const current = visible[currentIndex];

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    screen.current?.focus();
    return () => { if (previous?.isConnected) previous.focus(); };
  }, []);

  return (
    <section
      ref={screen}
      className={`viewer-screen card-browser${mode === 'select' ? ' card-browser-select' : ''}`}
      aria-label={title}
      tabIndex={-1}
    >
      <header className="viewer-header">
        <div>
          <small>{mode === 'view' ? 'Просмотр карт' : 'Выбор карты'}</small>
          <h2>{title}</h2>
          {status && <p className="card-browser-status">{status}</p>}
        </div>
        {onClose && <button className="neo-button" onClick={onClose}>{closeLabel ?? 'Закрыть'} <Icon name={closeLabel ? 'back' : 'close'} /></button>}
      </header>
      {searchable && cards.length > 12 && (
        <input
          className="game-choice-search"
          aria-label="Поиск карты"
          placeholder="Найти карту"
          value={query}
          onChange={(event) => { setQuery(event.target.value); setIndex(0); }}
        />
      )}
      {current ? (
        <div className="card-browser-content">
          <div className="card-browser-stage">
            <CardCarousel key={query} cards={visible} index={currentIndex} onChange={setIndex} />
            {captions?.[current.id] && <p className="card-browser-caption">{captions[current.id]}</p>}
            {(mode === 'select' || actionLabel) && <div className="viewer-actions">
              <button className="neo-button primary" disabled={busy || isActionDisabled?.(current)} onClick={() => onSelect?.(current)}>{busy && <LoadingMark />}{actionLabel ?? 'Выбрать карту'}</button>
            </div>}
          </div>
          <CardMechanics key={current.id} card={current} />
        </div>
      ) : emptyContent ?? <p className="empty-view">{query ? 'Карты не найдены.' : 'Здесь пока нет карт.'}</p>}
    </section>
  );
}
