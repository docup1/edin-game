export function getInviteState(game) {
  if (!game) return 'missing';
  if (game.started) return 'started';
  if (game.occupied >= game.seats) return 'full';
  return 'joinable';
}

export function getPartyAccess(games, id) {
  return games.some((game) => String(game.id) === String(id)) ? 'member' : 'invite';
}
