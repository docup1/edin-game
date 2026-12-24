import { GameChoicePrompt, type GameChoice } from './GameChoice';
import { GameClock } from './GameClock';
import { getGameClock } from '../game/turn-clock.mjs';
import { Icon } from '../../core/ui/Icon';
import { LoadingIndicator, LoadingMark } from '../../core/ui/Loading';
import { AvatarImage, ProfileAvatar, playerName, usePlayerProfiles } from '../../core/api/playerProfiles';
import { asCard, type Template, type RawCard } from '../../core/api/gameCard';
import { AccountButton } from '../../app/Account';
import { Dialog } from '../../core/ui/Dialog';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router';
import { ApiError, apiClient, recoverExpiredSession } from '../../core/api/httpClient';
import { appEnv } from '../../core/config/env';
import { useNotifications } from '../../core/notifications';
import type { Card, Player } from '../../core/api/types';
import { GameView } from '../game/view';
import { getTableActivity, type TableActivity } from '../game/table-activity';
import { getInviteState, getPartyAccess } from './invite-state-policy.mjs';

type RawPlayer = {
  id_player: number;
  is_host: boolean;
  hand_count: number;
  hand: RawCard[] | null;
  stable: RawCard[];
  disqualified: boolean;
  disqualification_reason?: string | null;
};
type Snapshot = {
  game_id: number;
  name: string;
  seats: number;
  needs_password: boolean;
  started: boolean;
  turn: number;
  your_turn: boolean;
  actions_used: number;
  actions_allowed: number;
  actions_remaining: number;
  turn_deadline_at: string | null;
  self_disqualified: boolean;
  self_player_id: number;
  current_player_id: number;
  winner_id: number | null;
  deck_count: number;
  choice: GameChoice | null;
  effect_log?: string[];
  players: RawPlayer[];
  discard: RawCard[];
  available: { card_id: number; needs_target: boolean; targets: { id: number; label: string }[] }[];
};
type EventPayload = { data?: Snapshot };
type GameAccess = 'checking' | 'member' | 'invite' | 'error';
type InviteGame = {
  id: number | string;
  name: string;
  seats: number;
  occupied: number;
  needs_password: boolean;
  started: boolean;
};
type InviteGamesResponse = { items: InviteGame[] };
const errors: Record<string, string> = {
  forbidden: 'У вас нет доступа к этой партии.',
  not_found: 'Партия не найдена.',
  game_unavailable: 'Партия уже началась или в ней нет свободных мест.',
  invalid_password: 'Неверный пароль.',
  not_your_turn: 'Сейчас ход другого игрока.',
  stale_turn: 'Состояние партии обновилось. Попробуйте снова.',
  target_required: 'Для этой карты нужно выбрать цель.',
  invalid_target: 'Выбранная цель недоступна.',
  stable_protected: 'Стойло защищено от этого действия.',
  game_not_started: 'Партия ещё не началась.',
  game_finished: 'Партия уже завершена.',
  hand_limit: 'Сбросьте карты до завершения хода.',
  action_limit: 'Все доступные действия в этом ходу уже использованы.',
};
function message(error: unknown) {
  if (error instanceof Error && 'code' in error && typeof error.code === 'string')
    return errors[error.code] ?? error.message;
  return error instanceof Error ? error.message : 'Не удалось выполнить действие.';
}
function useGameSnapshot(id: string, onChoice: () => void) {
  const notify = useNotifications();
  const [result, setResult] = useState<{
    id: string;
    snapshot: Snapshot | null;
    error: string;
    access: GameAccess;
    activity?: TableActivity[];
  }>({ id, snapshot: null, error: '', access: 'checking' });
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let active = true;
    void apiClient
      .get<InviteGamesResponse>(`/api/games?has_slot=0&mine=1&search=${encodeURIComponent(id)}`)
      .then(({ items }) => {
        if (!active) return;
        setResult({
          id,
          snapshot: null,
          error: '',
          access: getPartyAccess(items, id),
        });
      })
      .catch((cause: unknown) => {
        if (!active) return;
        if (cause instanceof ApiError && cause.status === 403) {
          setResult({ id, snapshot: null, error: '', access: 'invite' });
          return;
        }
        setResult({ id, snapshot: null, error: message(cause), access: 'error' });
      });
    return () => {
      active = false;
    };
  }, [id, attempt]);
  const access = result.id === id ? result.access : 'checking';
  useEffect(() => {
    if (access !== 'member') return;
    const source = new EventSource(`${appEnv.apiBaseUrl}/api/games/${id}/stream`, {
      withCredentials: true,
    });
    let previous: Snapshot | null = null;
    let errorNotified = false;
    const receive = (event: MessageEvent<string>) => {
      try {
        const rows = JSON.parse(event.data) as EventPayload[];
        const snapshot = rows[0]?.data;
        if (snapshot?.players) {
          if (snapshot.choice?.waiting_for === snapshot.self_player_id) onChoice();
          errorNotified = false;
          const activity = getTableActivity(previous, snapshot);
          previous = snapshot;
          setResult((current) =>
            current.id === id
              ? {
                  ...current,
                  snapshot,
                  error: '',
                  activity: activity.length
                    ? activity
                    : current.snapshot?.turn === snapshot.turn
                      ? current.activity
                      : undefined,
                }
              : current,
          );
        }
      } catch {
        const errorMessage = 'Не удалось прочитать состояние партии.';
        setResult((current) => (current.id === id ? { ...current, error: errorMessage } : current));
        if (!errorNotified) notify(errorMessage);
        errorNotified = true;
      }
    };
    source.addEventListener('snapshot', receive as EventListener);
    source.onerror = () => {
      const errorMessage = 'Связь с партией потеряна. Переподключаемся…';
      previous = null;
      void recoverExpiredSession();
      setResult((current) =>
        current.id === id
          ? {
              ...current,
              activity: undefined,
              error: errorMessage,
            }
          : current,
      );
      if (!errorNotified) notify(errorMessage);
      errorNotified = true;
    };
    return () => {
      source.removeEventListener('snapshot', receive as EventListener);
      source.close();
    };
  }, [id, access, notify, onChoice]);
  return {
    snapshot: result.id === id && result.snapshot?.game_id === Number(id) ? result.snapshot : null,
    error: result.id === id ? result.error : '',
    activity: result.id === id ? result.activity : undefined,
    access,
    joined: () => {
      setResult((current) => ({
        id,
        snapshot: current.id === id ? current.snapshot : null,
        error: '',
        access: 'member',
      }));
    },
    retry: () => setAttempt((current) => current + 1),
  };
}

export function LiveTable() {
  const { id = '' } = useParams();
  const navigate = useNavigate();
  const notify = useNotifications();
  const [viewer, setViewer] = useState<{
    title: string;
    cards: Card[];
    mode: 'view' | 'attack' | 'return';
    pending?: { turn: number; cardId: string };
  } | null>(null);
  const closeViewerForChoice = useCallback(() => setViewer(null), []);
  const { snapshot, error, activity, access, joined, retry } = useGameSnapshot(id, closeViewerForChoice);
  const profiles = usePlayerProfiles(snapshot?.game_id, snapshot?.players.map((p) => p.id_player).join(',') ?? '');
  const [templates, setTemplates] = useState<Template[]>([]);
  const [selected, setSelected] = useState<string | null>(null);
  const [handOpen, setHandOpen] = useState(true);
  const [busy, setBusy] = useState(false);
  const actionPending = useRef(false);
  useEffect(() => {
    let active = true;
    void apiClient
      .get<{ data: Template[] }>('/api/catalog')
      .then((r) => {
        if (active) setTemplates(r.data);
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, []);
  const byTemplate = useMemo(() => new Map(templates.map((item) => [item.id, item])), [templates]);
  const hand = (
    snapshot?.players.find((p) => p.id_player === snapshot.self_player_id)?.hand ?? []
  ).map((card) => asCard(card, byTemplate));
  const selectedCard = hand.find((card) => card.id === selected);
  const selectedAction = snapshot?.available.find((action) => action.card_id === Number(selected));
  const targetHint = selectedAction?.needs_target
    ? selectedAction.targets.length
      ? 'После розыгрыша выберите цель.'
      : 'Доступных целей нет. Карта сыграется без выбора цели.'
    : undefined;
  const discard = (snapshot?.discard ?? []).map((card) => asCard(card, byTemplate));
  const players: Player[] = (snapshot?.players ?? []).map((player) => ({
    id: String(player.id_player),
    name: playerName(player.id_player, profiles),
    avatar: profiles.get(player.id_player)?.avatar,
    profileId: profiles.get(player.id_player)?.playerId,
    handCount: player.hand_count,
    stable: player.stable.map((card) => asCard(card, byTemplate)),
    disqualified: player.disqualified,
    disqualificationReason: player.disqualification_reason,
  }));
  const perform = useCallback(
    async (path: string, body?: unknown, method = 'POST') => {
      if (actionPending.current) return false;
      actionPending.current = true;
      setBusy(true);
      try {
        await apiClient.request(path, { method, body });
        return true;
      } catch (e) {
        notify(message(e));
        return false;
      } finally {
        actionPending.current = false;
        setBusy(false);
      }
    },
    [notify],
  );
  const open = (title: string, cards: Card[], mode: 'view' | 'attack' | 'return' = 'view') => {
    setViewer({ title, cards, mode });
  };
  const play = (cardId = selected ?? undefined) => {
    const card = hand.find((item) => item.id === cardId);
    if (!card || !snapshot?.your_turn || error || actionPending.current) return;
    const available = snapshot.available.find((item) => item.card_id === Number(card.id));
    if (!available) {
      notify('Эта карта сейчас недоступна.');
      return;
    }
    if (available.needs_target && available.targets.length) {
      const targets = [...snapshot.players.flatMap((p) => p.stable), ...snapshot.discard]
        .filter((target) => available.targets.some((item) => item.id === target.card_id))
        .map((target) => asCard(target, byTemplate));
      setSelected(card.id);
      setViewer({
        title:
          card.kind === 'attack' ? 'Выберите карту в чужом стойле' : 'Выберите карту из сброса',
        cards: targets,
        mode: card.kind === 'attack' ? 'attack' : 'return',
        pending: { turn: snapshot.turn, cardId: card.id },
      });
      return;
    }
    void perform(`/api/games/${id}/event?do=play`, {
      turn: snapshot.turn,
      request_id: crypto.randomUUID(),
      card_id: Number(card.id),
    }).then((ok) => {
      if (ok) setSelected(null);
    });
  };
  const confirmTarget = (targetId: string) => {
    const pending = viewer?.pending;
    const target = viewer?.cards.find((card) => card.id === targetId);
    if (!pending || !target || !snapshot || actionPending.current) return;
    const available = snapshot.available.find((item) => item.card_id === Number(pending.cardId));
    if (
      error ||
      !snapshot.your_turn ||
      pending.turn !== snapshot.turn ||
      !available?.targets.some((item) => item.id === Number(target.id))
    ) {
      setViewer(null);
      notify('Цель больше недоступна. Сыграйте карту заново.');
      return;
    }
    void perform(`/api/games/${id}/event?do=play`, {
      turn: snapshot.turn,
      request_id: crypto.randomUUID(),
      card_id: Number(pending.cardId),
      target_id: Number(target.id),
    }).then((ok) => {
      setViewer(null);
      if (ok) setSelected(null);
    });
  };
  if (access === 'invite') return <InviteLobby id={id} onJoined={joined} />;
  if (access === 'error')
    return (
      <main className="page">
        <Link to="/games"><Icon name="back" /> К партиям</Link>
        <p role="alert">{error || 'Не удалось подключиться к партии.'}</p>
        <button className="neo-button" onClick={retry}>
          Повторить
        </button>
      </main>
    );
  if (!snapshot)
    return (
      <main className="page">
        <Link to="/games"><Icon name="back" /> К партиям</Link>
        {error ? <p role="alert">{error}</p> : <LoadingIndicator label="Подключаемся к партии…" />}
      </main>
    );
  if (!snapshot.started)
    return (
      <LiveRoom
        snapshot={snapshot}
        profiles={profiles}
        busy={busy}
        perform={perform}
        navigate={navigate}
        error={error}
      />
    );
  const winnerName =
    snapshot.winner_id === null
      ? null
      : (players.find((player) => player.id === String(snapshot.winner_id))?.name ??
        `Игрок #${snapshot.winner_id}`);
  const selfWon = snapshot.winner_id === snapshot.self_player_id;
  const clock = getGameClock(snapshot.turn_deadline_at, snapshot.choice?.deadline, winnerName !== null);
  return (
    <>
      {clock && <GameClock key={clock.deadline} kind={clock.kind} deadline={clock.deadline} />}
      <GameView
        gameId={snapshot.game_id}
        profiles={profiles}
        activity={activity}
        effectLog={snapshot.effect_log ?? []}
        players={players}
        hand={hand}
        playableCardIds={snapshot.available.map((action) => String(action.card_id))}
        discard={discard}
        deck={snapshot.deck_count}
        currentPlayerId={String(snapshot.current_player_id)}
        selfPlayerId={String(snapshot.self_player_id)}
        myTurn={snapshot.your_turn && !error}
        actionsRemaining={snapshot.actions_remaining}
        gameFinished={winnerName !== null}
        selfDisqualified={snapshot.self_disqualified}
        busy={busy}
        selected={selectedCard?.id ?? null}
        targetHint={targetHint}
        setSelected={setSelected}
        handOpen={handOpen}
        setHandOpen={setHandOpen}
        viewer={viewer}
        setViewer={setViewer}
        choiceActive={Boolean(snapshot.choice && snapshot.choice.waiting_for === snapshot.self_player_id)}
        open={open}
        play={play}
        discardCard={(cardId) => {
          if (!snapshot.your_turn || hand.length <= 7) return;
          void perform(`/api/games/${id}/event?do=discard`, {
            turn: snapshot.turn,
            request_id: crypto.randomUUID(),
            card_id: Number(cardId),
          }).then((ok) => {
            if (ok) setSelected(null);
          });
        }}
        confirmTarget={confirmTarget}
        endTurn={() => {
          if (snapshot.your_turn)
            void perform(`/api/games/${id}/event?do=end`, {
              turn: snapshot.turn,
              request_id: crypto.randomUUID(),
            });
        }}
        leaveGame={() => {
          void perform(`/api/games/${id}/leave`).then((ok) => {
            if (ok) navigate('/games');
          });
        }}
      />
      {snapshot.choice && (
        <GameChoicePrompt
          key={snapshot.choice.deadline}
          choice={snapshot.choice}
          profiles={profiles}
          players={players}
          gameId={Number(id)}
          selfId={snapshot.self_player_id}
          templates={byTemplate}
          busy={busy}
          onChoose={(target, playerId) => {
            void perform(`/api/games/${id}/event?do=choose`, {
              turn: snapshot.turn,
              request_id: crypto.randomUUID(),
              target_id: target,
              ...(playerId === undefined ? {} : { player_id: playerId }),
            });
          }}
        />
      )}
      {winnerName && (
        <div
          className="game-victory-overlay"
          role="dialog"
          aria-modal="true"
          aria-labelledby="game-victory-title"
        >
          <section className="game-victory-card">
            <span className="game-victory-badge" aria-hidden="true">
              <img alt="" src="/art/motifs/trophy.svg" width="46" />
            </span>
            <AvatarImage name={winnerName} avatar={profiles.get(snapshot.winner_id!)?.avatar} />
            <p className="game-victory-eyebrow">Партия завершена</p>
            <h1 id="game-victory-title">{selfWon ? 'Вы победили!' : 'Победитель определён'}</h1>
            <p>{selfWon ? 'Поздравляем с победой.' : `${winnerName} победил.`}</p>
            <button className="neo-button primary" autoFocus onClick={() => navigate('/games')}>
              К партиям
            </button>
          </section>
        </div>
      )}
      {busy && <LoadingIndicator variant="notice" label="Отправляем действие…" />}
    </>
  );
}

function InviteLobby({ id, onJoined }: { id: string; onJoined: () => void }) {
  const notify = useNotifications();
  const [attempt, setAttempt] = useState(0);
  const [loaded, setLoaded] = useState<{
    key: string;
    game: InviteGame | null;
    loading: boolean;
    error: string;
  }>({ key: '', game: null, loading: true, error: '' });
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const key = `${id}:${attempt}`;
  useEffect(() => {
    let active = true;
    void apiClient
      .get<InviteGamesResponse>(`/api/games?has_slot=0&search=${encodeURIComponent(id)}`)
      .then(({ items }) => {
        if (!active) return;
        setLoaded({
          key,
          game: items.find((item) => String(item.id) === id) ?? null,
          loading: false,
          error: '',
        });
      })
      .catch((cause: unknown) => {
        if (active) setLoaded({ key, game: null, loading: false, error: message(cause) });
      });
    return () => {
      active = false;
    };
  }, [id, attempt, key]);

  const loading = loaded.key !== key || loaded.loading;
  const game = loaded.key === key ? loaded.game : null;
  const loadError = loaded.key === key ? loaded.error : '';
  const state = getInviteState(game);
  const join = async () => {
    setBusy(true);
    try {
      await apiClient.post(`/api/games/${id}/join`, { password: password || null });
      onJoined();
    } catch (cause) {
      notify(message(cause));
      if (cause instanceof ApiError && cause.status === 404) {
        setLoaded((current) => (current.key === key ? { ...current, game: null } : current));
      }
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="room-page">
      <header className="room-header">
        <div>
          <h1>{game?.name ?? `Партия #${id}`}</h1>
          <p>Приглашение в игру</p>
        </div>
        <div className="room-header-actions">
          <Link className="neo-button" to="/games">
            К партиям
          </Link>
          <AccountButton />
        </div>
      </header>
      <main className="invite-content">
        <section className="neo-panel invite-panel" aria-live="polite">
          {loading ? (
            <LoadingIndicator label="Загружаем приглашение…" />
          ) : loadError ? (
            <>
              <p role="alert">{loadError}</p>
              <button className="neo-button" onClick={() => setAttempt((value) => value + 1)}>
                Повторить
              </button>
            </>
          ) : !game ? (
            <p role="alert">Партия не найдена или приглашение больше не действует.</p>
          ) : (
            <>
              <h2>{game.name}</h2>
              <dl className="room-info-list">
                <div>
                  <dt>Игроки</dt>
                  <dd>
                    {game.occupied}/{game.seats}
                  </dd>
                </div>
                <div>
                  <dt>Защита паролем</dt>
                  <dd>{game.needs_password ? 'Включена' : 'Отключена'}</dd>
                </div>
              </dl>
              {state === 'joinable' ? (
                <>
                  {game.needs_password && (
                    <div className="room-form">
                      <label>
                        Пароль партии
                        <input
                          type="password"
                          value={password}
                          onChange={(event) => setPassword(event.target.value)}
                          autoComplete="current-password"
                        />
                      </label>
                    </div>
                  )}
                  <button
                    className="neo-button primary"
                    disabled={busy}
                    onClick={() => void join()}
                  >
                    {busy && <LoadingMark />}{busy ? 'Подключаемся…' : 'Присоединиться'}
                  </button>
                </>
              ) : (
                <p className="room-notice" role="status">
                  {state === 'started'
                    ? 'Партия уже началась. Вход по приглашению закрыт.'
                    : 'В партии больше нет свободных мест.'}
                </p>
              )}
            </>
          )}
        </section>
      </main>
      <footer className="room-footer">
        <Link className="neo-button" to="/games">
          Вернуться к играм
        </Link>
      </footer>
    </div>
  );
}

function LiveRoom({
  snapshot,
  profiles,
  busy,
  perform,
  navigate,
  error,
}: {
  snapshot: Snapshot;
  profiles: import('../../core/api/playerProfiles').PlayerProfiles;
  busy: boolean;
  perform: (path: string, body?: unknown, method?: string) => Promise<boolean>;
  navigate: (path: string) => void;
  error: string;
}) {
  const [modal, setModal] = useState(false);
  const [cancelOpen, setCancelOpen] = useState(false);
  const [seats, setSeats] = useState(snapshot.seats);
  const [passwordSet, setPasswordSet] = useState(snapshot.needs_password);
  const [password, setPassword] = useState('');
  const self = snapshot.players.find((p) => p.id_player === snapshot.self_player_id);
  const free = Math.max(0, snapshot.seats - snapshot.players.length);
  const openSettings = () => {
    setSeats(snapshot.seats);
    setPasswordSet(snapshot.needs_password);
    setPassword('');
    setModal(true);
  };
  const save = async () => {
    const passwordChanged =
      passwordSet !== snapshot.needs_password || (passwordSet && password.length > 0);
    const ok = await perform(
      `/api/games/${snapshot.game_id}`,
      {
        max_players: seats,
        password_set: passwordChanged,
        password: passwordSet && password ? password : null,
      },
      'PATCH',
    );
    if (ok) setModal(false);
  };
  const start = async () => {
    await perform(`/api/games/${snapshot.game_id}/start`);
  };
  const cancel = async () => {
    const ok = await perform(`/api/games/${snapshot.game_id}`, undefined, 'DELETE');
    if (ok) {
      setCancelOpen(false);
      navigate('/games');
    }
  };
  return (
    <div className="room-page">
      <header className="room-header">
        <div>
          <h1>{snapshot.name}</h1>
          <p>
            Партия #{snapshot.game_id} · {snapshot.players.length}/{snapshot.seats} игроков
          </p>
        </div>
        <div className="room-header-actions">
          <span className="room-connected">● Подключено</span>
          <button
            className="neo-button"
            onClick={() => void navigator.clipboard.writeText(location.href)}
          >
            Копировать приглашение
          </button>
          <Link className="neo-button room-app-settings" to="/settings">
            Настройки
          </Link>
          <AccountButton />
        </div>
      </header>
      <main className="room-content">
        <section className="room-participants">
          <div className="room-section-heading">
            <h2>Участники</h2>
            <span>{free ? `Свободных мест: ${free}` : 'Все места заняты'}</span>
          </div>
          {error && <output className="room-notice">{error}</output>}
          <div className="room-player-grid">
            {snapshot.players.map((p) => (
              <article
                key={p.id_player}
                className={`room-player ${p.id_player === snapshot.self_player_id ? 'is-self' : ''}`}
              >
                <ProfileAvatar name={playerName(p.id_player, profiles)} avatar={profiles.get(p.id_player)?.avatar}
                  playerId={profiles.get(p.id_player)?.playerId} />
                <strong>{playerName(p.id_player, profiles)}</strong>
                <div className="room-player-roles">
                  {p.id_player === snapshot.self_player_id && <span className="room-role">Вы</span>}
                  <span className="room-role">{p.is_host ? 'Хост' : 'Участник'}</span>
                </div>
                <span className="room-player-status">● Подключён</span>
              </article>
            ))}
          </div>
        </section>
        <aside className="room-sidebar">
          <div className="neo-panel room-settings">
            <h2>Параметры партии</h2>
            <dl>
              <div>
                <dt>Максимум игроков</dt>
                <dd>{snapshot.seats}</dd>
              </div>
              <div>
                <dt>Защита паролем</dt>
                <dd>{snapshot.needs_password ? 'Включена' : 'Отключена'}</dd>
              </div>
            </dl>
            {self?.is_host && (
              <button className="neo-button room-settings-desktop-action" onClick={openSettings}>
                Настройки партии
              </button>
            )}
          </div>
        </aside>
      </main>
      <footer className="room-footer">
        <div>
          {self?.is_host && (
            <>
              <button
                className="neo-button primary"
                disabled={busy || snapshot.players.length < 2}
                onClick={() => void start()}
              >
                Начать игру
              </button>
              <button className="neo-button" disabled={busy} onClick={() => setCancelOpen(true)}>
                Отменить игру
              </button>
            </>
          )}
          {!self?.is_host && (
            <button
              className="neo-button"
              disabled={busy}
              onClick={() =>
                void perform(`/api/games/${snapshot.game_id}/leave`).then((ok) => {
                  if (ok) navigate('/games');
                })
              }
            >
              Покинуть партию
            </button>
          )}
        </div>
        <span>
          {snapshot.players.length >= 2 ? 'Все участники подключены.' : 'Ожидаем ещё игроков.'}
        </span>
        {self?.is_host && (
          <button className="neo-button room-settings-mobile-action" onClick={openSettings}>
            Настройки партии
          </button>
        )}
      </footer>
      <Dialog
        open={cancelOpen}
        title="Отменить игру?"
        onClose={() => { if (!busy) setCancelOpen(false); }}
      >
        <p>Партия будет удалена для всех участников.</p>
        {error && <p role="alert">{error}</p>}
        <div className="room-dialog-actions">
          <button className="neo-button" disabled={busy} onClick={() => setCancelOpen(false)}>
            Назад
          </button>
          <button className="neo-button game-leave-confirm" disabled={busy} onClick={() => void cancel()}>
            Отменить игру
          </button>
        </div>
      </Dialog>
      {modal && (
        <div className="room-modal-backdrop" onClick={() => setModal(false)}>
          <section
            className="room-dialog neo-panel"
            role="dialog"
            aria-modal="true"
            aria-labelledby="room-settings-title"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="room-dialog-heading">
              <h2 id="room-settings-title">Настройки партии</h2>
              <button className="neo-button" aria-label="Закрыть настройки" onClick={() => setModal(false)}>
                ×
              </button>
            </div>
            <div className="room-form">
              <label>
                Максимальное число игроков
                <select value={seats} onChange={(e) => setSeats(Number(e.target.value))}>
                  {[2, 3, 4, 5, 6].map((n) => (
                    <option key={n} value={n} disabled={n < snapshot.players.length}>
                      {n}
                    </option>
                  ))}
                </select>
              </label>
              <label className="room-checkbox">
                <input
                  type="checkbox"
                  checked={passwordSet}
                  onChange={(e) => setPasswordSet(e.target.checked)}
                />{' '}
                Защитить паролем
              </label>
              {passwordSet && (
                <label>
                  Новый пароль
                  <input
                    type="password"
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    placeholder={snapshot.needs_password ? 'Оставьте пустым, чтобы сохранить' : ''}
                  />
                </label>
              )}
              <div className="room-dialog-actions">
                <button className="neo-button" onClick={() => setModal(false)}>
                  Отмена
                </button>
                <button className="neo-button primary" disabled={busy} onClick={() => void save()}>
                  Сохранить
                </button>
              </div>
            </div>
          </section>
        </div>
      )}
    </div>
  );
}
