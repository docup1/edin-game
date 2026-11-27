import { Dialog } from '../../../core/ui/Dialog';
import { cardTypeLabels } from '../model';
import type { Card } from '../model';
import { CardFace } from './CardFace';
export function CardDetails({
  card,
  onClose,
  onPlay,
}: {
  card: Card | null;
  onClose: () => void;
  onPlay?: () => void;
}) {
  return (
    <Dialog open={!!card} title="Просмотр карты" onClose={onClose} className="card-details-dialog">
      {card && (
        <>
          <div className="card-details-layout">
            <div className="game-card card-details-preview" data-card-type={card.type}>
              <CardFace card={card} />
            </div>
            <div className="card-details-copy">
              <h3>{card.name}</h3>
              <p>{card.description}</p>
              <span className="card-type" data-card-type={card.type}>
                {cardTypeLabels[card.type]}
              </span>
              {onPlay && (
                <p>
                  {card.kind === 'attack' || card.kind === 'return'
                    ? 'Для розыгрыша потребуется выбрать карту.'
                    : 'Карта доступна для розыгрыша.'}
                </p>
              )}
            </div>
          </div>
          <div className="card-details-actions">
            <button className="neo-button" onClick={onClose}>
              Закрыть
            </button>
            {onPlay && (
              <button className="neo-button primary" onClick={onPlay}>
                Сыграть
              </button>
            )}
          </div>
        </>
      )}
    </Dialog>
  );
}
