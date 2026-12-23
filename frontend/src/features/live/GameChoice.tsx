import { useEffect, useState } from 'react';
import { asCard, type RawCard, type Template } from '../../core/api/gameCard';
import type { Card, Player } from '../../core/api/types';
import { CardBrowser } from '../game/components/CardBrowser';
import { CardFace } from '../game/components/CardFace';
import { gameLandscape } from '../game/landscape.mjs';
import { formatTurnCountdown, secondsUntil } from '../game/turn-clock.mjs';
import { usePreferences } from '../../core/settings/preferences';
import { PlayerAvatar, playerName, type PlayerProfiles } from '../../core/api/playerProfiles';

export type GameChoice = {
  waiting_for: number;
  deadline: string;
  kind?: 'card' | 'order' | 'player' | 'player_card';
  code?: string;
  players?: { id: number; label: string }[];
  options?: { id: number; label: string; owner?: number; card?: RawCard | null }[];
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

export function GameChoicePrompt({ choice, gameId, profiles, players, selfId, templates, busy, onChoose }: {
  choice: GameChoice;
  gameId: number;
  profiles: PlayerProfiles;
  players: Player[];
  selfId: number;
  templates: Map<number, Template>;
  busy: boolean;
  onChoose: (targetId: number | null, playerId?: number) => void;
}) {
  const [seconds, setSeconds] = useState(() => secondsUntil(choice.deadline));
  const [selectedPlayer, setSelectedPlayer] = useState<number | null>(null);
  const { settings } = usePreferences();
  const backdrop = settings.backgrounds && (
    <div className="game-choice-backdrop" aria-hidden="true">
      <img src={`/landscapes/${gameLandscape(gameId)}.webp`} alt="" />
    </div>
  );
  useEffect(() => {
    const update = () => setSeconds(secondsUntil(choice.deadline));
    update();
    const timer = window.setInterval(update, 1000);
    return () => window.clearInterval(timer);
  }, [choice.deadline]);

  if (choice.waiting_for !== selfId) {
    return <div className="game-choice-wait" role="status">
      {playerName(choice.waiting_for, profiles)} выбирает · {formatTurnCountdown(seconds)}
    </div>;
  }

  if (choice.kind === 'player' || (choice.kind === 'player_card' && selectedPlayer === null)) {
    const targets = choice.kind === 'player' ? choice.options ?? [] : choice.players ?? [];
    return (
      <>{backdrop}<section className="viewer-screen card-browser card-browser-select game-opponent-picker" aria-label="Выбор соперника">
        <header className="viewer-header">
          <div>
            <small>Выбор игрока{choice.kind === 'player_card' ? ' · Шаг 1 из 2' : ''}</small>
            <h2>{choice.code === 'PLACE_DOWNGRADE' ? 'Кому отправить штраф?' : 'Выберите соперника'}</h2>
            <p className="card-browser-status">Осталось {formatTurnCountdown(seconds)}</p>
          </div>
        </header>
        <div className="game-opponent-options">
          {targets.map((player) => {
            const target = players.find((p) => p.id === String(player.id));
            return (
              <button key={player.id} className="neo-button" disabled={busy} onClick={() => {
                if (choice.kind === 'player') onChoose(null, player.id);
                else setSelectedPlayer(player.id);
              }}>
                <span className="seat-name">
                  <PlayerAvatar id={player.id} profiles={profiles} />
                  <strong>{playerName(player.id, profiles)}</strong>
                </span>
                {target && <>
                  <span className="seat-count">Рука {target.handCount} · Стойло {target.stable.length}</span>
                  <span className="mini-cards" aria-hidden="true">
                    {target.stable.slice(0, 6).map((card) => (
                      <span key={card.id} data-card-type={card.type}><CardFace card={card} /></span>
                    ))}
                  </span>
                </>}
                {choice.kind === 'player_card' && <small>Доступно карт: {(choice.options ?? []).filter((option) => option.owner === player.id).length}</small>}
              </button>
            );
          })}
        </div>
      </section></>
    );
  }

  const options = (choice.options ?? []).filter(
    (option) => choice.kind !== 'player_card' || option.owner === selectedPlayer,
  );
  const cards: Card[] = options.map((option) => {
    if (!option.card) return {
      id: String(option.id), name: option.label, description: '', type: 'spell',
      kind: 'return', icon: '2B50',
    };
    const card = asCard({ ...option.card, card_id: option.id }, templates);
    return choice.kind === 'order' ? { ...card, description: `${option.label} · ${card.description}` } : card;
  });
  return (
    <>{backdrop}<CardBrowser
      key={selectedPlayer ?? 'cards'}
      title={choice.kind === 'order' ? 'Выберите следующий эффект' : prompts[choice.code ?? ''] ?? 'Выберите карту'}
      cards={cards}
      mode="select"
      status={`${choice.kind === 'player_card' && selectedPlayer !== null ? `${playerName(selectedPlayer, profiles)} · ` : ''}Осталось ${formatTurnCountdown(seconds)}`}
      searchable
      busy={busy}
      onClose={choice.kind === 'player_card' ? () => setSelectedPlayer(null) : undefined}
      closeLabel="К выбору соперника"
      captions={choice.kind === 'order' ? Object.fromEntries((choice.options ?? []).map((option) => [String(option.id), option.label])) : undefined}
      onSelect={(card) => onChoose(Number(card.id), choice.kind === 'player_card' ? selectedPlayer ?? undefined : undefined)}
    /></>
  );
}
