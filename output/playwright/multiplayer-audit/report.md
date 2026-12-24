# Отчёт о проверке механик в игре

21 сценарий, по четыре игрока в отдельной тестовой БД. Карты размещены заранее для воспроизводимости. Розыгрыш, выбор целей и завершение ходов выполнены в браузере. Результаты сверены с состоянием API.

Повторить проверку из корня проекта можно командой `RUN_MECHANICS_REPORT=1 bash tests/run_mechanics_browser.sh`. Для установленного Google Chrome добавьте `PLAYWRIGHT_CHROME_CHANNEL=chrome`.

## 1. MOVE_TO_DECK

✅ Карта из стойла оказалась наверху колоды и была взята следующим игроком.

![Игровой экран MOVE_TO_DECK](MOVE_TO_DECK-play.png)

[Карточка и описание механик](MOVE_TO_DECK-card.png)

## 2. MOVE_TO_HAND

✅ Выбранная карта из сброса перешла в руку игрока.

![Игровой экран MOVE_TO_HAND](MOVE_TO_HAND-play.png)

[Карточка и описание механик](MOVE_TO_HAND-card.png)

## 3. MOVE_TO_STABLE

✅ Единорог из сброса появился в стойле игрока.

![Игровой экран MOVE_TO_STABLE](MOVE_TO_STABLE-play.png)

[Карточка и описание механик](MOVE_TO_STABLE-card.png)

## 4. MOVE_TO_DISCARD

✅ Карта из чужого стойла отправилась в сброс.

![Игровой экран MOVE_TO_DISCARD](MOVE_TO_DISCARD-play.png)

[Карточка и описание механик](MOVE_TO_DISCARD-card.png)

## 5. RETURN_TO_HAND

✅ Карта вернулась в руку своего владельца.

![Игровой экран RETURN_TO_HAND](RETURN_TO_HAND-play.png)

[Карточка и описание механик](RETURN_TO_HAND-card.png)

## 6. DRAW_FROM_DECK

✅ Игрок получил карту из колоды.

![Игровой экран DRAW_FROM_DECK](DRAW_FROM_DECK-play.png)

[Карточка и описание механик](DRAW_FROM_DECK-card.png)

## 7. DISCARD_FROM_HAND

✅ Следующий игрок выбрал карту своей руки и сбросил её.

![Игровой экран DISCARD_FROM_HAND](DISCARD_FROM_HAND-play.png)

[Карточка и описание механик](DISCARD_FROM_HAND-card.png)

## 8. SACRIFICE_FROM_STABLE

✅ Выбранная карта своего стойла отправилась в сброс.

![Игровой экран SACRIFICE_FROM_STABLE](SACRIFICE_FROM_STABLE-play.png)

[Карточка и описание механик](SACRIFICE_FROM_STABLE-card.png)

## 9. DESTROY_IN_STABLE

✅ Выбранная карта чужого стойла отправилась в сброс.

![Игровой экран DESTROY_IN_STABLE](DESTROY_IN_STABLE-play.png)

[Карточка и описание механик](DESTROY_IN_STABLE-card.png)

## 10. STEAL_FROM_STABLE

✅ Карта перешла из чужого стойла в стойло игрока.

![Игровой экран STEAL_FROM_STABLE](STEAL_FROM_STABLE-play.png)

[Карточка и описание механик](STEAL_FROM_STABLE-card.png)

## 11. SEARCH_IN_DECK

✅ Выбранный единорог перешёл из колоды в руку.

![Игровой экран SEARCH_IN_DECK](SEARCH_IN_DECK-play.png)

[Карточка и описание механик](SEARCH_IN_DECK-card.png)

## 12. SEARCH_IN_DISCARD

✅ Выбранный единорог перешёл из сброса в руку.

![Игровой экран SEARCH_IN_DISCARD](SEARCH_IN_DISCARD-play.png)

[Карточка и описание механик](SEARCH_IN_DISCARD-card.png)

## 13. SHUFFLE_DECK

✅ Перемешивание отражено в журнале эффектов.

![Игровой экран SHUFFLE_DECK](SHUFFLE_DECK-play.png)

[Карточка и описание механик](SHUFFLE_DECK-card.png)

## 14. SKIP_PLAYER_TURN

✅ Следующий игрок пропустил ход.

![Игровой экран SKIP_PLAYER_TURN](SKIP_PLAYER_TURN-play.png)

[Карточка и описание механик](SKIP_PLAYER_TURN-card.png)

## 15. PROTECT_STABLE

✅ Защищённое стойло отсутствует среди целей уничтожения.

![Игровой экран PROTECT_STABLE](PROTECT_STABLE-play.png)

[Карточка и описание механик](PROTECT_STABLE-card.png)

## 16. RESTRICT_CARD_PLAY

✅ Владелец штрафа не может разыграть карту с кражей.

![Игровой экран RESTRICT_CARD_PLAY](RESTRICT_CARD_PLAY-play.png)

[Карточка и описание механик](RESTRICT_CARD_PLAY-card.png)

![Недоступная карта](RESTRICT_CARD_PLAY-blocked.png)

## 17. TRIGGER_ON_TURN_START

✅ В начале следующего хода сработал дополнительный добор.

![Игровой экран TRIGGER_ON_TURN_START](TRIGGER_ON_TURN_START-play.png)

[Карточка и описание механик](TRIGGER_ON_TURN_START-card.png)

## 18. TRIGGER_ON_ENTER_STABLE

✅ При входе карты в стойло сработал добор.

![Игровой экран TRIGGER_ON_ENTER_STABLE](TRIGGER_ON_ENTER_STABLE-play.png)

[Карточка и описание механик](TRIGGER_ON_ENTER_STABLE-card.png)

## 19. TRIGGER_ON_LEAVE_STABLE

✅ При выходе карты из стойла сработал добор.

![Игровой экран TRIGGER_ON_LEAVE_STABLE](TRIGGER_ON_LEAVE_STABLE-play.png)

[Карточка и описание механик](TRIGGER_ON_LEAVE_STABLE-card.png)

## 20. COUNT_AS_UNICORN

✅ Седьмой единорог принёс победу.

![Игровой экран COUNT_AS_UNICORN](COUNT_AS_UNICORN-play.png)

[Карточка и описание механик](COUNT_AS_UNICORN-card.png)

## 21. EXTRA_ACTION

✅ Бонус оставил дополнительное действие в текущем ходу.

![Игровой экран EXTRA_ACTION](EXTRA_ACTION-play.png)

[Карточка и описание механик](EXTRA_ACTION-card.png)
