import { useEffect, useState } from 'react';
import { apiClient } from '../../core/api/httpClient';
import { asCard, type Template } from '../../core/api/gameCard';
import type { Card } from '../../core/api/types';
import { Icon } from '../../core/ui/Icon';
import { CardFace, starterNumber } from '../game/components/CardFace';
import { CardDetails } from '../game/components/CardDetails';

function Gallery() {
  const [cards, setCards] = useState<Card[]>();
  const [failed, setFailed] = useState(false);
  const [selected, setSelected] = useState<Card | null>(null);
  useEffect(() => {
    const controller = new AbortController();
    apiClient
      .get<{ data: Template[] }>('/api/catalog', { signal: controller.signal })
      .then(({ data }) =>
        setCards(
          data
            .filter((t) => starterNumber(t.img_link))
            .sort((a, b) => starterNumber(a.img_link) - starterNumber(b.img_link))
            .map((t) => asCard({ ...t, card_id: t.id }, new Map())),
        ),
      )
      .catch(() => {
        if (!controller.signal.aborted) setFailed(true);
      });
    return () => controller.abort();
  }, []);
  if (failed)
    return <p role="alert">Не удалось загрузить колоду. Закройте галерею и откройте её снова.</p>;
  if (!cards) return <p role="status">Загружаем колоду…</p>;
  if (!cards.length) return <p>В стартовой колоде пока нет карт.</p>;
  return (
    <>
      <div className="deck-key">
        <span>
          <Icon name="star" /> Единорог
        </span>
        <span>
          <Icon name="cards" /> Добор
        </span>
        <span>
          <Icon name="shield" /> Защита
        </span>
        <span>
          <Icon name="steal" /> Кража
        </span>
      </div>
      <div className="deck-gallery">
        {cards.map((card) => (
          <button
            key={card.id}
            className="game-card"
            data-card-type={card.type}
            aria-label={card.name}
            title={card.name}
            onClick={() => setSelected(card)}
          >
            <CardFace card={card} />
          </button>
        ))}
      </div>
      <CardDetails card={selected} onClose={() => setSelected(null)} />
    </>
  );
}

export function DeckGallery() {
  const [open, setOpen] = useState(false);
  return (
    <details
      className="neo-panel deck-browser"
      onToggle={(event) => setOpen(event.currentTarget.open)}
    >
      <summary>
        <Icon name="cards" /> Стартовая колода
      </summary>
      {open && <Gallery />}
    </details>
  );
}
