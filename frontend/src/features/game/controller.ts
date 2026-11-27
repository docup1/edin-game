import { useEffect, useRef, useState } from 'react';
import { useNavigate } from 'react-router';
import { useNotifications } from '../../core/notifications';
import { appApi, useApiSnapshot } from '../../core/api';
import type { Card } from './model';
type Viewer = { title: string; cards: Card[]; mode: 'view' | 'attack' | 'return' };
export function useGameController(id: string) {
  const actionLock = useRef(false);
  const announcedTurn = useRef<string | null>(null);
  const notify = useNotifications();
  const navigate = useNavigate();
  const snapshot = useApiSnapshot();
  const game = snapshot.games[id];
  const myTurn = game.currentPlayerId === game.selfPlayerId;
  const currentPlayerName =
    game.players.find((player) => player.id === game.currentPlayerId)?.name ?? '';
  const [selected, setSelected] = useState<string | null>(null);
  const [handOpen, setHandOpen] = useState(true);
  const [viewer, setViewer] = useState<Viewer | null>(null);
  const [index, setIndex] = useState(0);
  useEffect(() => {
    const turnKey = `${game.turn}:${game.currentPlayerId}`;
    if (announcedTurn.current === turnKey) return;
    announcedTurn.current = turnKey;
    notify(
      'info',
      myTurn
        ? 'Ваш ход'
        : `Сейчас ходит ${currentPlayerName} · ${game.turn}. Ожидаем действия игрока`,
    );
  }, [game.turn, game.currentPlayerId, currentPlayerName, myTurn, notify]);
  function open(title: string, cards: Card[], mode: Viewer['mode'] = 'view') {
    setViewer({ title, cards, mode });
    setIndex(0);
  }
  function finishPlay(card: Card, target?: Card) {
    if (actionLock.current) return;
    const plan = appApi.preparePlay(id, card.id);
    if (!plan || (plan.requiresTarget && !plan.targets.some((item) => item.id === target?.id))) {
      notify('error', 'Действие недоступно');
      return;
    }
    actionLock.current = true;
    window.setTimeout(() => {
      actionLock.current = false;
    }, 0);
    window.dispatchEvent(new CustomEvent('edin-card-play', { detail: { card, target } }));
    if (appApi.playCard(id, card.id, target?.id)) {
      setSelected(null);
      setViewer(null);
      notify('success', `Карта «${card.name}» разыграна`);
    } else {
      notify('error', 'Не удалось разыграть карту');
    }
  }
  function play(cardId = selected) {
    if (!cardId || actionLock.current) return;
    const plan = appApi.preparePlay(id, cardId);
    if (!plan) {
      notify('error', 'Действие недоступно');
      return;
    }
    setSelected(plan.card.id);
    if (plan.requiresTarget && plan.targets.length === 0) {
      notify('warning', 'Нет доступных карт для выбора');
      return;
    }
    if (plan.requiresTarget) {
      open(
        plan.card.kind === 'attack' ? 'Выберите карту в чужом стойле' : 'Выберите карту из сброса',
        plan.targets,
        plan.card.kind === 'attack' ? 'attack' : 'return',
      );
      return;
    }
    finishPlay(plan.card);
  }
  function confirmTarget() {
    const card = game.hand.find((item) => item.id === selected);
    const target = viewer?.cards[index];
    if (card && target) finishPlay(card, target);
  }
  function endTurn() {
    if (appApi.endTurn(id)) {
      setSelected(null);
    } else {
      notify('error', 'Не удалось завершить ход');
    }
  }
  function leaveGame() {
    if (appApi.leaveGame(id)) {
      notify('info', 'Вы покинули игру');
      navigate('/games');
    } else notify('error', 'Не удалось покинуть игру');
  }
  return {
    leaveGame,
    game,
    players: game.players,
    hand: game.hand,
    discard: game.discard,
    deck: game.deck,
    turn: game.turn,
    selfPlayerId: game.selfPlayerId,
    currentPlayerId: game.currentPlayerId,
    myTurn,
    selected,
    setSelected,
    handOpen,
    setHandOpen,
    viewer,
    setViewer,
    index,
    setIndex,
    open,
    play,
    confirmTarget,
    endTurn,
  };
}
