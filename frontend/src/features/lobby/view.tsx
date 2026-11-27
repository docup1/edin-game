import { Link } from 'react-router';
import { Button } from '../../core/ui/Button';
import { TextField } from '../../core/ui/TextField';
import type { useLobbyController } from './controller';
export function LobbyView({
  search,
  setSearch,
  slots,
  setSlots,
  mine,
  setMine,
  games,
  createGame,
}: ReturnType<typeof useLobbyController>) {
  return (
    <main className="page">
      <Link className="back-link" to="/">
        ← На главную
      </Link>
      <div className="page-heading">
        <h1>Поиск игры</h1>
        <Button onClick={createGame}>Создать игру</Button>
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
            <input type="checkbox" checked={slots} onChange={(e) => setSlots(e.target.checked)} />{' '}
            Только со свободными местами
          </label>
          <label>
            <input type="checkbox" checked={mine} onChange={(e) => setMine(e.target.checked)} /> Мои
            игры
          </label>
        </div>
      </div>
      <div className="list-heading">
        <strong>{games.length} партий</strong>
        <span>Актуальный список</span>
      </div>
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
            <span>{g.needs_password ? '▣ С паролем' : 'Без пароля'}</span>
            {(g.started || g.occupied === g.seats) && !g.mine ? (
              <Button disabled variant="neutral">
                {g.started ? 'Игра началась' : 'Нет мест'}
              </Button>
            ) : (
              <Link
                className="neo-button primary"
                to={g.started && g.mine ? `/game/${g.id}` : `/lobby/${g.id}`}
              >
                {g.mine ? 'Вернуться' : 'Присоединиться'}
              </Link>
            )}
          </article>
        ))}
        {games.length === 0 && <div className="neo-panel">Подходящих партий пока нет.</div>}
      </div>
    </main>
  );
}
