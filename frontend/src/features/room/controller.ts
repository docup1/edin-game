import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router';
import { useNotifications } from '../../core/notifications';
import { appApi, useApiSnapshot } from '../../core/api';
import type { RoomModal } from './model';
export function useRoomController(id: string) {
  const navigate = useNavigate();
  const notify = useNotifications();
  const snapshot = useApiSnapshot();
  const room = snapshot.rooms[id];
  const game = room.game;
  const players = room.players;
  const { minPlayers, maxPlayers } = appApi.getRoomConstraints();
  const [modal, setModal] = useState<RoomModal>(null);
  const [notice, setNotice] = useState('');
  const [draftName, setDraftName] = useState(game.name);
  const [draftSeats, setDraftSeats] = useState(game.seats);
  const [draftProtected, setDraftProtected] = useState(game.needs_password);
  const [password, setPassword] = useState('');
  function openSettings() {
    setDraftName(game.name);
    setDraftSeats(game.seats);
    setDraftProtected(game.needs_password);
    setPassword('');
    setModal('settings');
  }
  function saveSettings() {
    if (
      appApi.updateRoom(id, {
        name: draftName,
        seats: draftSeats,
        needsPassword: draftProtected,
        password,
      })
    ) {
      setModal(null);
      setNotice('Настройки сохранены');
      notify('success', 'Настройки партии сохранены');
    }
  }
  async function copyInvite() {
    try {
      await navigator.clipboard.writeText(window.location.href);
      setNotice('Ссылка скопирована');
      notify('success', 'Приглашение скопировано');
    } catch {
      setNotice('Не удалось скопировать ссылку');
      notify('error', 'Не удалось скопировать приглашение');
    }
  }
  function cancelRoom() {
    appApi.cancelRoom(id);
    notify('warning', 'Игра отменена');
    navigate('/games');
  }
  function finishStarting() {
    if (appApi.startGame(id)) {
      notify('info', 'Игра начинается');
      navigate(`/game/${id}`);
    } else {
      notify('error', 'Не удалось начать игру');
      setModal(null);
    }
  }
  useEffect(() => {
    if (!modal) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && modal !== 'starting') setModal(null);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [modal]);
  return {
    game,
    name: game.name,
    seats: game.seats,
    protectedRoom: game.needs_password,
    players,
    minPlayers,
    maxPlayers,
    modal,
    setModal,
    notice,
    draftName,
    setDraftName,
    draftSeats,
    setDraftSeats,
    draftProtected,
    setDraftProtected,
    password,
    setPassword,
    openSettings,
    saveSettings,
    copyInvite,
    finishStarting,
    cancelRoom,
  };
}
