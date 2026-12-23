import { useEffect, useState } from 'react';
import { asCard, type RawCard, type Template } from '../../core/api/gameCard';
import type { Card } from '../../core/api/types';
import { CardBrowser } from '../game/components/CardBrowser';
import { formatTurnCountdown, secondsUntil } from '../game/turn-clock.mjs';

export type GameChoice = {
  waiting_for: number;
  deadline: string;
  kind?: 'card' | 'order';
  code?: string;
  options?: { id: number; label: string; card?: RawCard | null }[];
};

const prompts: Record<string, string> = {
  MOVE_TO_DECK: 'Выберите карту для перемещения в колоду',
  MOVE_TO_HAND: 'Выберите карту для руки',
  MOVE_TO_STABLE: 'Выберите карту для стойла',
  MOVE_TO_DISCARD: 'Выберите карту для сброса',
  RETURN_TO_HAND: 'Выберите карту для возврата в руку',
  DISCARD_FROM_HAND: 'Выберите карту для сброса с руки',
  SACRIFICE_FROM_STABLE: 'Выберите карту из своего стойла',
  DESTROY_IN_STABLE: 'Выберите карту для уничтожения',
  STEAL_FROM_STABLE: 'Выберите карту для кражи',
  SEARCH_IN_DECK: 'Выберите карту из колоды',
  SEARCH_IN_DISCARD: 'Выберите карту из сброса',
};

export function GameChoicePrompt({ choice, selfId, templates, busy, onChoose }: {
  choice: GameChoice;
  selfId: number;
  templates: Map<number, Template>;
  busy: boolean;
  onChoose: (id: number) => void;
}) {
  const [seconds, setSeconds] = useState(() => secondsUntil(choice.deadline));
  useEffect(() => {
    const update = () => setSeconds(secondsUntil(choice.deadline));
    update();
    const timer = window.setInterval(update, 1000);
    return () => window.clearInterval(timer);
  }, [choice.deadline]);

  if (choice.waiting_for !== selfId) {
    return <div className="game-choice-wait" role="status">
      Игрок #{choice.waiting_for} выбирает · {formatTurnCountdown(seconds)}
    </div>;
  }

  const cards: Card[] = (choice.options ?? []).map((option) => {
    if (!option.card) return {
      id: String(option.id), name: option.label, description: '', type: 'spell',
      kind: 'return', icon: '✦',
    };
    const card = asCard({ ...option.card, card_id: option.id }, templates);
    return choice.kind === 'order' ? { ...card, description: `${option.label} · ${card.description}` } : card;
  });
  return (
    <CardBrowser
      title={choice.kind === 'order' ? 'Выберите следующий эффект' : prompts[choice.code ?? ''] ?? 'Выберите карту'}
      cards={cards}
      mode="select"
      status={`Осталось ${formatTurnCountdown(seconds)}`}
      searchable
      busy={busy}
      captions={choice.kind === 'order' ? Object.fromEntries((choice.options ?? []).map((option) => [String(option.id), option.label])) : undefined}
      onSelect={(card) => onChoose(Number(card.id))}
    />
  );
}
