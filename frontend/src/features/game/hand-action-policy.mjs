export function getHandActionState(handCount, hasSelectedCard, isMyTurn, isBusy) {
  const overLimit = handCount > 7;
  return {
    overLimit,
    canDiscardSelected: overLimit && hasSelectedCard && isMyTurn && !isBusy,
    canEndTurn: isMyTurn && !overLimit && !isBusy,
  };
}
