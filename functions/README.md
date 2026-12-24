# Функции БД

Исходники находятся в [db/functions](../db/functions). Игровая логика и примитивы записи лежат в `10_game.sql` и `10_primitives.sql`. Функции API, лобби и каталога находятся в `10_api.sql`. Миграции создаются по инструкции в [db/README.md](../db/README.md).

## Полный индекс

`№` — нумерация внутри файла. Имя функции ведёт на её определение, домен — на файл с описанием.

### Игра — [`game.md`](game.md)

| № | Функция | № | Функция |
|---|---|---|---|
| 1 | [`_template_mechanics`](../db/functions/10_game.sql#L1223) | 6 | [`sp_move_card`](../db/functions/10_primitives.sql#L113) |
| 2 | [`_cards_in_zone`](../db/functions/10_game.sql#L368) | 7 | [`sp_draw`](../db/functions/10_primitives.sql#L41) |
| 3 | [`_hand`](../db/functions/10_game.sql#L1184) | 8 | [`sp_record_move`](../db/functions/10_primitives.sql#L137) |
| 4 | [`_game_summary`](../db/functions/10_game.sql#L1117) | 9 | [`sp_set_game_started`](../db/functions/10_primitives.sql#L173) |
| 5 | [`fn_get_game_state`](../db/functions/10_api.sql#L473) | | |

### Лобби — [`lobby.md`](lobby.md)

| № | Функция | № | Функция |
|---|---|---|---|
| 1 | [`fn_get_player`](../db/functions/10_api.sql#L524) | 6 | [`sp_leave_game`](../db/functions/10_primitives.sql#L89) |
| 2 | [`fn_list_open_games`](../db/functions/10_api.sql#L652) | 7 | [`sp_set_game_seats`](../db/functions/10_primitives.sql#L167) |
| 3 | [`fn_get_game_password`](../db/functions/10_api.sql#L467) | 8 | [`sp_set_game_password`](../db/functions/10_primitives.sql#L159) |
| 4 | [`sp_create_game`](../db/functions/10_primitives.sql#L22) | 9 | [`sp_cancel_game`](../db/functions/10_primitives.sql#L12) |
| 5 | [`sp_join_game`](../db/functions/10_primitives.sql#L71) | | |

### Админка и каталог — [`admin.md`](admin.md)

| № | Функция | № | Функция |
|---|---|---|---|
| 1 | [`fn_list_mechanics`](../db/functions/10_api.sql#L616) | 4 | [`sp_upsert_card_template`](../db/functions/10_primitives.sql#L179) |
| 2 | [`fn_list_card_templates`](../db/functions/10_api.sql#L593) | 5 | [`sp_set_card_mechanics`](../db/functions/10_primitives.sql#L146) |
| 3 | [`fn_get_card_template`](../db/functions/10_api.sql#L453) | 6 | [`sp_add_cards_to_game`](../db/functions/10_primitives.sql#L1) |
