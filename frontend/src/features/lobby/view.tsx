import { Icon } from '../../core/ui/Icon';
import { Link } from 'react-router';
import { Button } from '../../core/ui/Button';
import { TextField } from '../../core/ui/TextField';
import { LoadingIndicator, LoadingMark } from '../../core/ui/Loading';
import type { useLobbyController } from './controller';
export function LobbyView({
  search,
  setSearch,
  mine,
  setMine,
  games,
  loading,
  busy,
  pendingAction,
  notice,
  error,
  passwords,
  setPasswords,
  createGame,
  joinGame,
}: ReturnType<typeof useLobbyController>) {
  return (
    <main className="page games-page">
      <Link className="back-link" to="/">
        <Icon name="back" /> На главную
      </Link>
      <div className="page-heading">
        <h1>
          <Icon name="search" /> Поиск игры
        </h1>
        <Button disabled={busy} loading={pendingAction === 'create'} onClick={() => void createGame()}>
          <Icon name="plus" /> Создать игру
        </Button>
      </div>
      <div className="neo-panel filters">
        <TextField
          label="Поиск"
          placeholder="Название или номер партии"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
        <div className="filter-row">
          <label>
            <input type="checkbox" checked={mine} onChange={(e) => setMine(e.target.checked)} /> Мои
            игры
          </label>
        </div>
      </div>
      {(notice || error) && <p role="alert">{notice || error}</p>}
      <div className="list-heading">
        <strong>{games.length} партий</strong>
        <span>Актуальный список</span>
      </div>
      {loading ? (
        <LoadingIndicator label="Загружаем партии…" />
      ) : (
        <div className="game-list">
          {games.map((g) => (
            <article className="neo-panel game-row" key={g.id}>
              <div>
                <h2>{g.name}</h2>
                <p>Партия #{g.id}</p>
              </div>
              <div>
                <strong>
                  {g.occupied}/{g.seats} игроков
                </strong>
                <p>
                  {g.mine
                    ? 'Вы участвуете'
                    : g.started
                      ? 'Игра началась'
                      : g.occupied === g.seats
                        ? 'Заполнена'
                        : 'Ожидание игроков'}
                </p>
              </div>
              <span>
                {g.needs_password && <Icon name="lock" />}
                {g.needs_password ? 'С паролем' : 'Без пароля'}
              </span>
              {g.needs_password && !g.mine && !g.started && g.occupied < g.seats && (
                <label>
                  Пароль{' '}
                  <input
                    type="password"
                    value={passwords[String(g.id)] ?? ''}
                    onChange={(event) =>
                      setPasswords({ ...passwords, [String(g.id)]: event.target.value })
                    }
                  />
                </label>
              )}
              {(g.started || g.occupied === g.seats) && !g.mine ? (
                <Button disabled variant="neutral">
                  {g.started ? 'Игра началась' : 'Нет мест'}
                </Button>
              ) : g.mine && g.started ? (
                <Link className="neo-button primary" to={`/game/${g.id}`}>
                  Вернуться в игру
                </Link>
              ) : (
                <button
                  className="neo-button primary"
                  disabled={busy}
                  onClick={() => void joinGame(g)}
                >
                  {pendingAction === String(g.id) && <LoadingMark />}Присоединиться
                </button>
              )}
            </article>
          ))}
          {games.length === 0 && <div className="neo-panel">Подходящих партий пока нет.</div>}
        </div>
      )}
    </main>
  );
}
