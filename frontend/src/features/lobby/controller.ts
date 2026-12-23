import { useEffect, useMemo, useState } from 'react';
import { useNavigate } from 'react-router';
import { apiClient, recoverExpiredSession } from '../../core/api/httpClient';
import { appEnv } from '../../core/config/env';
import type { LobbyGame } from '../../core/api/types';

type GameListResponse = { items: LobbyGame[] };
type CreateResponse = { data: { game_id: number } };

const errorMessage = (error: unknown) =>
  error instanceof Error ? error.message : 'Не удалось выполнить запрос.';

export function useLobbyController() {
  const [search, setSearch] = useState('');
  const [mine, setMine] = useState(false);
  const [games, setGames] = useState<LobbyGame[] | null>(null);
  const [mineIds, setMineIds] = useState<Set<string>>(new Set());
  const [passwords, setPasswords] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);
  const [pendingAction, setPendingAction] = useState<string | null>(null);
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');
  const navigate = useNavigate();

  useEffect(() => {
    const stream = new EventSource(`${appEnv.apiBaseUrl}/api/streams/games`, {
      withCredentials: true,
    });
    const update = (event: MessageEvent<string>) => {
      try {
        const rows = JSON.parse(event.data) as GameListResponse[];
        if (Array.isArray(rows[0]?.items)) {
          setGames(rows[0].items);
          setError('');
        }
      } catch {
        setError('Не удалось прочитать список партий.');
      }
    };
    stream.addEventListener('snapshot', update as EventListener);
    stream.onerror = () => {
      setError('Соединение прервано. Переподключаемся…');
      void recoverExpiredSession();
    };
    return () => {
      stream.removeEventListener('snapshot', update as EventListener);
      stream.close();
    };
  }, []);

  useEffect(() => {
    if (!games) return;
    let active = true;
    void apiClient
      .get<GameListResponse>('/api/games?has_slot=0&mine=1')
      .then((result) => {
        if (active) setMineIds(new Set(result.items.map((game) => String(game.id))));
      })
      .catch((cause: unknown) => {
        if (active) setNotice(errorMessage(cause));
      });
    return () => {
      active = false;
    };
  }, [games]);

  const visibleGames = useMemo(
    () =>
      (games ?? [])
        .map((game) => ({ ...game, mine: mineIds.has(String(game.id)) }))
        .filter(
          (game) =>
            !game.started &&
            (game.mine || game.occupied < game.seats) &&
            `${game.name} ${game.id}`.toLowerCase().includes(search.toLowerCase().trim()) &&
            (!mine || game.mine),
        ),
    [games, mineIds, mine, search],
  );

  async function createGame() {
    setPendingAction('create');
    setBusy(true);
    setNotice('');
    try {
      const result = await apiClient.post<CreateResponse>('/api/games', {
        max_players: 4,
        password: null,
      });
      navigate(`/lobby/${result.data.game_id}`);
    } catch (cause) {
      setNotice(errorMessage(cause));
    } finally {
      setBusy(false);
      setPendingAction(null);
    }
  }

  async function joinGame(game: LobbyGame) {
    setPendingAction(String(game.id));
    setBusy(true);
    setNotice('');
    try {
      await apiClient.post(`/api/games/${game.id}/join`, {
        password: passwords[String(game.id)] || null,
      });
      navigate(game.started ? `/game/${game.id}` : `/lobby/${game.id}`);
    } catch (cause) {
      setNotice(errorMessage(cause));
    } finally {
      setBusy(false);
      setPendingAction(null);
    }
  }

  return {
    search,
    setSearch,
    mine,
    setMine,
    games: visibleGames,
    loading: games === null,
    busy,
    pendingAction,
    notice,
    error,
    passwords,
    setPasswords,
    createGame,
    joinGame,
  };
}
