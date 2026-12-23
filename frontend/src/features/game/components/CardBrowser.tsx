import { useEffect, useRef, useState } from 'react';
import { cardTypeLabels, type Card } from '../model';
import { CardCarousel } from './CardCarousel';

type Props = {
  title: string;
  cards: Card[];
  mode: 'view' | 'select';
  status?: string;
  searchable?: boolean;
  busy?: boolean;
  initialIndex?: number;
  actionLabel?: string;
  captions?: Record<string, string>;
  onClose?: () => void;
  onSelect?: (card: Card) => void;
};

export function CardBrowser({ title, cards, mode, status, searchable, busy, initialIndex = 0, actionLabel, captions, onClose, onSelect }: Props) {
  const screen = useRef<HTMLElement>(null);
  const [index, setIndex] = useState(initialIndex);
  const [query, setQuery] = useState('');
  const [details, setDetails] = useState(false);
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
        {onClose && <button className="neo-button" onClick={onClose}>Закрыть ✕</button>}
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
        <>
          <CardCarousel key={query} cards={visible} index={currentIndex} onChange={setIndex} />
          {captions?.[current.id] && <p className="card-browser-caption">{captions[current.id]}</p>}
          <div className="viewer-actions">
            <button className="neo-button" aria-expanded={details} onClick={() => setDetails(!details)}>
              {details ? 'Скрыть детали' : 'Подробнее'}
            </button>
            {(mode === 'select' || actionLabel) && <button className="neo-button primary" disabled={busy} onClick={() => onSelect?.(current)}>{actionLabel ?? 'Выбрать карту'}</button>}
          </div>
          {details && <div className="card-browser-details" role="status">
            <strong>{current.name}</strong> · {cardTypeLabels[current.type]}
            <p>{current.description}</p>
          </div>}
        </>
      ) : <p className="empty-view">{query ? 'Карты не найдены.' : 'Здесь пока нет карт.'}</p>}
    </section>
  );
}
