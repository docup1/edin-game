import { useEffect, useState } from 'react';
import { apiClient } from '../../core/api/httpClient';
import { asCard, type Template } from '../../core/api/gameCard';
import type { Card } from '../../core/api/types';
import { Icon } from '../../core/ui/Icon';
import { starterNumber } from '../game/components/CardFace';
import { CardBrowser } from '../game/components/CardBrowser';
import { LoadingIndicator } from '../../core/ui/Loading';

export function DeckGallery() {
  const [open, setOpen] = useState(false);
  const [cards, setCards] = useState<Card[]>();
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    if (!open || cards || failed) return;
    const controller = new AbortController();
    apiClient.get<{ data: Template[] }>('/api/catalog', { signal: controller.signal })
      .then(({ data }) => {
        if (controller.signal.aborted) return;
        setCards(data
          .filter((template) => template.img_link.startsWith('starter://') && starterNumber(template.img_link))
          .sort((a, b) => starterNumber(a.img_link) - starterNumber(b.img_link))
          .map((template) => asCard({ ...template, card_id: template.id }, new Map())));
      })
      .catch(() => {
        if (!controller.signal.aborted) setFailed(true);
      });
    return () => controller.abort();
  }, [open, cards, failed]);

  return (
    <>
      <button className="neo-button deck-open-button" onClick={() => { setFailed(false); setOpen(true); }}>
        <Icon name="cards" /> Стартовая колода
      </button>
      {open && <CardBrowser
        title="Стартовая колода"
        cards={cards ?? []}
        mode="view"
        onClose={() => setOpen(false)}
        emptyContent={!cards ? failed
          ? <div className="empty-view" role="alert">
              <p>Не удалось загрузить колоду.</p>
              <button className="neo-button" onClick={() => setFailed(false)}>Повторить</button>
            </div>
          : <LoadingIndicator label="Загружаем колоду…" />
          : cards.length === 0 ? <p className="empty-view">В стартовой колоде пока нет карт.</p> : undefined}
      />}
    </>
  );
}
