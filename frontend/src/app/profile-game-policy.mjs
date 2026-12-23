export function profileGameStatusLabel(game) {
  return game.status === 'waiting' ? 'Ожидание игроков' : 'Игра идёт';
}

export function profileGameResultLabel(game) {
  if (game.result === 'left') return game.status === 'playing' ? 'Выход · партия продолжается' : 'Выход из партии';
  if (game.result === 'win') return 'Победа';
  if (game.result === 'loss') return 'Поражение';
  if (game.result === 'disqualified' && game.status === 'playing') {
    return 'Дисквалификация · партия продолжается';
  }
  if (game.result === 'disqualified') return 'Дисквалификация';
  return 'Результат неизвестен';
}

export function profileGameDate(game) {
  return game.result === 'disqualified' || game.result === 'left'
    ? { value: game.disqualified_at ?? null, label: 'Выбыли' }
    : { value: game.finished_at ?? null, label: 'Завершена' };
}

export function formatProfileGameDate(value) {
  if (!value) return null;
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) return null;
  return new Intl.DateTimeFormat('ru-RU', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
  }).format(date);
}
