type CardPosition = { card_id: number; name: string };
type TableSnapshot = {
  game_id: number;
  started: boolean;
  turn: number;
  deck_count: number;
  discard: CardPosition[];
  self_player_id: number;
  current_player_id: number;
  players: {
    id_player: number;
    hand: CardPosition[] | null;
    hand_count: number;
    stable: CardPosition[];
  }[];
};

export type TableActivity =
  | { kind: 'draw'; playerId: number; count: number; cardIds: number[] }
  | {
      kind: 'play' | 'steal' | 'discard';
      playerId: number;
      fromPlayerId: number;
      card: CardPosition;
    };

export function getTableActivity(
  previous: TableSnapshot | null,
  next: TableSnapshot,
): TableActivity[] {
  if (!previous || !next.started || previous.game_id !== next.game_id) return [];
  if (!previous.started) {
    return next.turn === 1
      ? [{ kind: 'draw', playerId: next.current_player_id, count: 1, cardIds: [] }]
      : [];
  }
  if (next.turn < previous.turn || next.turn > previous.turn + 1) return [];

  const activity: TableActivity[] = [];
  const actorId = previous.current_player_id;
  if (next.turn === previous.turn) {
    const oldStable = new Map(
      previous.players.flatMap((player) =>
        player.stable.map((card) => [card.card_id, player.id_player] as const),
      ),
    );
    const actor = next.players.find((player) => player.id_player === actorId);
    for (const card of actor?.stable ?? []) {
      const owner = oldStable.get(card.card_id);
      if (owner !== actorId) {
        activity.push({
          kind: owner === undefined ? 'play' : 'steal',
          playerId: actorId,
          fromPlayerId: owner ?? actorId,
          card,
        });
      }
    }
    const oldDiscard = new Set(previous.discard.map((card) => card.card_id));
    const addedToDiscard = next.discard.filter((card) => !oldDiscard.has(card.card_id));
    const actorBefore = previous.players.find((player) => player.id_player === actorId);
    const discarded = addedToDiscard[0];
    if (
      addedToDiscard.length === 1 &&
      discarded &&
      actor &&
      actorBefore &&
      (actorBefore.hand?.some((card) => card.card_id === discarded.card_id) ||
        (actorBefore.hand === null &&
          actorBefore.hand_count -
            actor.hand_count +
            Math.max(0, previous.deck_count - next.deck_count) ===
            1))
    ) {
      activity.push({
        kind: 'discard',
        playerId: actorId,
        fromPlayerId: actorId,
        card: discarded,
      });
    }
  }

  const count = previous.deck_count - next.deck_count;
  if (count > 0 && (next.turn === previous.turn || count === 1)) {
    const playerId = next.current_player_id;
    const before = previous.players.find((player) => player.id_player === playerId);
    const after = next.players.find((player) => player.id_player === playerId);
    if (before && after) {
      const oldCards = new Set(before.hand?.map((card) => card.card_id));
      activity.push({
        kind: 'draw',
        playerId,
        count,
        cardIds:
          playerId === next.self_player_id
            ? (after.hand ?? [])
                .filter((card) => !oldCards.has(card.card_id))
                .map((card) => card.card_id)
            : [],
      });
    }
  }
  return activity;
}
