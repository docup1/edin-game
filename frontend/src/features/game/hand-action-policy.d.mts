export function getHandActionState(
  handCount: number,
  hasSelectedCard: boolean,
  isMyTurn: boolean,
  isBusy: boolean,
): {
  overLimit: boolean;
  canDiscardSelected: boolean;
  canEndTurn: boolean;
};
