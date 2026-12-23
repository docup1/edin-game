import { usePreferences } from '../../core/settings/preferences';
import { gameLandscape } from './landscape.mjs';
import { Icon } from '../../core/ui/Icon';
import { AccountButton } from '../../app/Account';
import { useEffect, useRef, useState } from 'react';
import { AnimatePresence, motion, useMotionValue } from 'motion/react';
import { createPortal } from 'react-dom';
import { useQuietMotion } from '../../core/motion';
import { useCardEffects } from '../../core/motion/useCardEffects';
import { GameMenu } from './components/GameMenu';
import { CardFace } from './components/CardFace';
import { CardBrowser } from './components/CardBrowser';
import { cardTypeLabels } from './model';
import type { Card } from './model';
import type { Player } from '../../core/api/types';
import { ProfileAvatar, type PlayerProfiles } from '../../core/api/playerProfiles';
import type { TableActivity } from './table-activity';
import { getHandActionState } from './hand-action-policy.mjs';
import { formatTurnCountdown, secondsUntil } from './turn-clock.mjs';
type GameViewer = { title: string; cards: Card[]; mode: 'view' | 'attack' | 'return' };
export interface GameViewController {
  gameId: number;
  profiles: PlayerProfiles;
  activity?: TableActivity[];
  effectLog: string[];
  targetHint?: string;
  players: Player[];
  hand: Card[];
  playableCardIds: string[];
  discard: Card[];
  deck: number;
  currentPlayerId: string;
  selfPlayerId: string;
  myTurn: boolean;
  actionsRemaining: number;
  gameFinished: boolean;
  turnDeadlineAt: string | null;
  selfDisqualified: boolean;
  busy: boolean;
  selected: string | null;
  setSelected: (id: string | null) => void;
  handOpen: boolean;
  setHandOpen: (open: boolean) => void;
  viewer: GameViewer | null;
  setViewer: (viewer: GameViewer | null) => void;
  choiceActive: boolean;
  open: (title: string, cards: Card[], mode?: GameViewer['mode']) => void;
  play: (id?: string) => void;
  discardCard: (id: string) => void;
  confirmTarget: (cardId: string) => void;
  endTurn: () => void;
  leaveGame: () => void;
}
export function GameView(c: GameViewController) {
  const quiet = useQuietMotion();
  const { settings } = usePreferences();
  const landscape = gameLandscape(c.gameId);
  const table = useRef<HTMLDivElement>(null);
  useCardEffects(table, c.activity, c.selfPlayerId, quiet);
  const [dragging, setDragging] = useState(false);
  const [detailsSource, setDetailsSource] = useState<'hand' | null>(null);
  const [turnSeconds, setTurnSeconds] = useState(() => secondsUntil(c.turnDeadlineAt));
  const [dragCard, setDragCard] = useState<{
    card: Card;
    left: number;
    top: number;
    width: number;
    height: number;
  } | null>(null);
  const dragX = useMotionValue(0);
  const dragY = useMotionValue(0);
  const dragged = useRef(false);
  const origin = useRef<DOMRect | null>(null);
  useEffect(() => {
    const update = () => setTurnSeconds(secondsUntil(c.turnDeadlineAt));
    update();
    if (!c.turnDeadlineAt || c.gameFinished) return;
    const timer = window.setInterval(update, 1000);
    return () => window.clearInterval(timer);
  }, [c.turnDeadlineAt, c.gameFinished]);
  const count = c.players.length;
  const selfIndex = c.players.findIndex((player) => player.id === c.selfPlayerId);
  const playersInView =
    selfIndex < 0 ? c.players : [...c.players.slice(selfIndex), ...c.players.slice(0, selfIndex)];
  const canPlay = c.myTurn && c.actionsRemaining > 0 && !c.busy && !c.selfDisqualified;
  const selectedPlayable = Boolean(c.selected && c.playableCardIds.includes(c.selected));
  const handActions = getHandActionState(c.hand.length, Boolean(c.selected), c.myTurn, c.busy);
  const sides = count === 2 ? 4 : count;
  const points =
    count === 2
      ? [
          [5, 5],
          [95, 5],
          [95, 95],
          [5, 95],
        ]
      : Array.from({ length: sides }, (_, i) => {
          const a = Math.PI / 2 - Math.PI / sides + (i * 2 * Math.PI) / sides;
          return [50 + 48 * Math.cos(a), 50 + 48 * Math.sin(a)];
        });
  const positions =
    count === 2
      ? [
          [50, 92],
          [50, 8],
        ]
      : Array.from({ length: count }, (_, i) => {
          const a = Math.PI / 2 + (i * 2 * Math.PI) / count;
          const edgeDistance = Math.max(43, 48 * Math.cos(Math.PI / count) + 1.5);
          return [50 + edgeDistance * Math.cos(a), 50 + edgeDistance * Math.sin(a)];
        });
  const drawnIds = new Set(
    c.activity?.flatMap((action) => (action.kind === 'draw' ? action.cardIds.map(String) : [])),
  );
  const activityText = c.activity?.map((action) => {
    const own = String(action.playerId) === c.selfPlayerId;
    const actor = own ? 'Вы' : c.players.find((p) => p.id === String(action.playerId))?.name ?? 'Участник';
    if (action.kind === 'draw') {
      const count = action.count === 1 ? 'карту' : `карт из колоды: ${action.count}`;
      return `${actor} ${own ? 'взяли' : 'взял'} ${count}`;
    }
    if (action.kind === 'discard') return `В сбросе «${action.card.name}»`;
    const verb = action.kind === 'steal' ? (own ? 'украли' : 'украл') : own ? 'сыграли' : 'сыграл';
    return `${actor} ${verb} «${action.card.name}»`;
  });
  const selectedCard = c.hand.find((card) => card.id === c.selected);
  const browserOpen = Boolean(c.viewer || detailsSource);
  return (
    <div
      className="game-page"
      ref={table}
      inert={c.gameFinished || c.choiceActive}
      aria-hidden={c.gameFinished || c.choiceActive || undefined}
    >
      <div className="game-toolbar" inert={browserOpen}>
        <GameMenu onLeave={c.leaveGame} effectLog={c.effectLog} profiles={c.profiles} />
        <div className="game-toolbar-actions">
          {c.turnDeadlineAt && !c.gameFinished && (
            <time
              className={`game-turn-clock${turnSeconds !== null && turnSeconds <= 60 ? ' is-warning' : ''}`}
              dateTime={c.turnDeadlineAt}
              aria-label={`До автоматического исключения осталось ${formatTurnCountdown(turnSeconds)}`}
            >
              Ход: {formatTurnCountdown(turnSeconds)}
            </time>
          )}
          {c.myTurn && c.actionsRemaining > 0 && (
            <span className="game-action-count" role="status">
              Действий осталось: {c.actionsRemaining}
            </span>
          )}
          {handActions.overLimit && c.myTurn && (
            <span id="game-hand-limit-notice" className="game-hand-limit" role="status">
              Сбросьте карты до 7, чтобы завершить ход.
            </span>
          )}
          {c.myTurn && (
            <button
              className="neo-button primary"
              disabled={!handActions.canEndTurn}
              aria-describedby={handActions.overLimit ? 'game-hand-limit-notice' : undefined}
              onClick={c.endTurn}
            >
              Завершить ход
            </button>
          )}
          <AccountButton />
        </div>
      </div>
      {c.selfDisqualified && (
        <div className="game-disqualified-banner" role="status">
          Вы выбыли из партии. Вы можете наблюдать до её завершения.
        </div>
      )}
      <main className={`game-layout ${dragging ? 'is-drop-target' : ''}`} inert={browserOpen}>
        {settings.backgrounds && (
          <div className="game-landscape" data-world={landscape} aria-hidden="true">
            <img src={`/landscapes/${landscape}.webp`} alt="" draggable={false} />
          </div>
        )}
        <motion.div
          layout={!quiet}
          transition={{ layout: { duration: quiet ? 0 : 0.22, ease: 'easeOut' } }}
          className={`table-wrap ${count === 2 ? 'table-wrap-two' : ''}`}
        >
          <svg
            className="table-shape"
            viewBox="0 0 100 100"
            preserveAspectRatio="none"
            aria-hidden="true"
          >
            <polygon points={points.map((p) => p.join(',')).join(' ')} />
          </svg>
          <div className="table-center">
            <div className="piles">
              <div className="pile deck-pile" aria-label={`Колода: ${c.deck} карт`}>
                <span>
                  <img src="/art/edin.webp" alt="" className="deck-logo" />
                </span>
                <strong>{c.deck}</strong>
                <small>Колода</small>
              </div>
              <button className="pile discard-pile" onClick={() => c.open('Сброс', c.discard)}>
                <span>
                  <Icon name="discard" />
                </span>
                <strong>{c.discard.length}</strong>
                <small>Сброс</small>
              </button>
            </div>
          </div>
          {playersInView.map((p, i) => (
            <div
              key={p.id}
              className={`seat seat-${i}${p.disqualified ? ' is-disqualified' : ''}`}
              data-current={p.id === c.currentPlayerId || undefined}
              data-seat-player={p.id}
              data-disqualified={p.disqualified || undefined}
              style={{ left: `${positions[i][0]}%`, top: `${positions[i][1]}%` }}
            >
              <span className="seat-name">
                <ProfileAvatar name={p.name} avatar={p.avatar} playerId={p.profileId} />
                <strong>{p.name}</strong>
                {p.id === c.selfPlayerId && <small className="seat-self-badge">Вы</small>}
                {p.disqualified && <small>{p.disqualificationReason === 'left' ? 'Вышел' : 'Дисквалифицирован'}</small>}
                {p.id === c.currentPlayerId && <i aria-label="Текущий ход" />}
              </span>
              <button className="seat-content" onClick={() => c.open(`${p.name} · Стойло`, p.stable)}
                aria-label={`${p.disqualified ? 'Выбыл. ' : ''}Открыть стойло: ${p.name}`}>
              <span className="seat-count">
                Рука {p.id === c.selfPlayerId ? c.hand.length : p.handCount} · Стойло{' '}
                {p.stable.length}
              </span>
              <span className="mini-cards">
                {p.stable.slice(0, 6).map((card) => (
                  <span
                    key={card.id}
                    data-stable-card={card.id}
                    data-card-type={card.type}
                    aria-label={card.name}
                  >
                    <CardFace card={card} />
                  </span>
                ))}
              </span>
              </button>
            </div>
          ))}
        </motion.div>
      </main>
      <section className={`hand-drawer ${c.handOpen ? 'is-open' : ''}`} inert={browserOpen}>
        <p className="table-activity" role="status">
          {selectedCard
            ? [selectedCard.name, selectedCard.description, c.targetHint,
                c.myTurn && c.actionsRemaining > 0 && !selectedPlayable
                  ? 'Эта карта сейчас недоступна для розыгрыша.' : undefined]
                .filter(Boolean)
                .join(' · ')
            : activityText?.join('. ') ||
              (c.myTurn
                ? c.deck > 0
                  ? 'Ваш ход. Выберите карту.'
                  : 'Ваш ход. Колода пуста.'
                : '')}
        </p>
        <div className="hand-bar">
          <button
            className="hand-toggle"
            onClick={() => c.setHandOpen(!c.handOpen)}
            aria-expanded={c.handOpen}
          >
            <Icon name="cards" /> Рука · {c.hand.length} <Icon name={c.handOpen ? 'down' : 'up'} />
          </button>
          <div className="hand-actions">
            <button
              className="neo-button"
              disabled={!c.selected || c.busy}
              onClick={() => setDetailsSource('hand')}
            >
              Подробнее
            </button>
            {handActions.overLimit && c.myTurn && (
              <button
                className="neo-button"
                disabled={!handActions.canDiscardSelected}
                onClick={() => c.selected && c.discardCard(c.selected)}
              >
                Сбросить
              </button>
            )}
            <button
              className="neo-button primary"
              disabled={!canPlay || !selectedPlayable}
              onClick={() => c.play()}
            >
              Сыграть
            </button>
          </div>
        </div>
        <AnimatePresence initial={false} mode="popLayout">
          {c.handOpen && (
            <motion.div
              key="hand"
              className="hand-cards"
              initial={quiet ? false : { opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              exit={quiet ? { opacity: 0, transition: { duration: 0 } } : { opacity: 0, y: 20 }}
              transition={{ duration: quiet ? 0 : 0.18, ease: 'easeOut' }}
            >
              {c.hand.length ? (
                c.hand.map((card) => (
                  <motion.button
                    key={card.id}
                    data-hand-card={card.id}
                    data-card-type={card.type}
                    data-just-drawn={drawnIds.has(card.id) || undefined}
                    className={`game-card hand-card ${c.selected === card.id ? 'selected' : ''}`}
                    style={{ opacity: dragCard?.card.id === card.id ? 0 : 1 }}
                    onPointerDown={(event) => {
                      origin.current = event.currentTarget.getBoundingClientRect();
                    }}
                    drag={canPlay && c.playableCardIds.includes(card.id) ? 'y' : false}
                    dragSnapToOrigin
                    dragMomentum={false}
                    onDragStart={(_, info) => {
                      const r = origin.current;
                      if (r) {
                        dragX.set(info.offset.x);
                        dragY.set(info.offset.y);
                        setDragCard({
                          card,
                          left: r.left,
                          top: r.top,
                          width: r.width,
                          height: r.height,
                        });
                      }
                      dragged.current = true;
                      setDragging(true);
                    }}
                    onDrag={(_, info) => {
                      dragX.set(info.offset.x);
                      dragY.set(info.offset.y);
                    }}
                    onDragEnd={(event, info) => {
                      setDragging(false);
                      setDragCard(null);
                      const r = document.querySelector('.game-layout')?.getBoundingClientRect();
                      if (
                        event.type === 'pointerup' &&
                        r &&
                        info.point.x >= r.left &&
                        info.point.x <= r.right &&
                        info.point.y >= r.top &&
                        info.point.y <= r.bottom
                      )
                        c.play(card.id);
                      window.setTimeout(() => {
                        dragged.current = false;
                      }, 0);
                    }}
                    whileDrag={{ zIndex: 20 }}
                    onClick={() => {
                      if (dragged.current) return;
                      if (c.selected === card.id) setDetailsSource('hand');
                      else c.setSelected(card.id);
                    }}
                    aria-label={`${card.name} · ${cardTypeLabels[card.type]} · ${card.description}`}
                    aria-pressed={c.selected === card.id}
                  >
                    <CardFace card={card} />
                  </motion.button>
                ))
              ) : (
                <p>В руке пока нет карт.</p>
              )}
            </motion.div>
          )}
        </AnimatePresence>
      </section>
      {dragCard &&
        createPortal(
          <motion.div
            aria-hidden="true"
            data-card-type={dragCard.card.type}
            className="game-card drag-card-overlay"
            style={{
              left: dragCard.left,
              top: dragCard.top,
              width: dragCard.width,
              height: dragCard.height,
              x: dragX,
              y: dragY,
            }}
          >
            <CardFace card={dragCard.card} />
          </motion.div>,
          document.body,
        )}
      {c.viewer && (
        <CardBrowser
          key={c.viewer.title}
          title={c.viewer.title}
          cards={c.viewer.cards}
          mode={c.viewer.mode === 'view' ? 'view' : 'select'}
          busy={c.busy}
          onClose={() => c.setViewer(null)}
          onSelect={(card) => c.confirmTarget(card.id)}
        />
      )}
      {detailsSource === 'hand' && selectedCard && (
        <CardBrowser
          title="Карты в руке"
          cards={c.hand}
          mode="view"
          initialIndex={c.hand.findIndex((card) => card.id === selectedCard.id)}
          actionLabel={canPlay ? 'Сыграть карту' : undefined}
          isActionDisabled={(card) => !c.playableCardIds.includes(card.id)}
          onClose={() => setDetailsSource(null)}
          onSelect={(card) => { setDetailsSource(null); c.play(card.id); }}
        />
      )}
    </div>
  );
}
