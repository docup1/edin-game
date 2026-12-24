# Игра

Хелперы чтения `_*`, снимок партии и примитивы записи — [`diagrams/game.mmd`](../diagrams/game.mmd), файл [`db/functions/10_primitives.sql`](../db/functions/10_primitives.sql). Верхние строки (`_*`) служебные: их зовут только другие функции БД, в публичный API они не входят. Чей ход, победу, единорогов, лимит действий, доступные карты и эффекты механик проверяет сервер.

| № | Функция | Принимает | Возвращает | Что делает | Зачем нужна |
|---|---|---|---|---|---|
| 1 | [`_template_mechanics`](../db/functions/10_game.sql#L1223) | `p_id_template bigint` | `jsonb` | Механики шаблона как jsonb-массив кодов | Единый формат механик для каталога и снимка партии |
| 2 | [`_cards_in_zone`](../db/functions/10_game.sql#L368) | `p_id_game bigint, p_zone text, p_id_player bigint DEFAULT NULL` | `SETOF bigint` | Список карт зоны: `hand`/`stable` (для игрока), `deck` (остаток колоды), `discard` (сброс партии) | Один примитив вместо `_hand`/`_stable`/`_deck_card_ids` |
| 3 | [`_hand`](../db/functions/10_game.sql#L1184) | `p_id_player bigint` | `jsonb` | Рука игрока: карты (`is_public = FALSE`) с `card_id`, `template_id`, именем | Снимок руки в `fn_get_game_state` и возврат из `sp_join_game` |
| 4 | [`_game_summary`](../db/functions/10_game.sql#L1117) | `p_id_game bigint` | `jsonb` | Карточка партии: `id`, `name`, места, занято, нужен ли пароль, началась ли | Единый формат партии для лобби и ответов на настройки |
| 5 | [`fn_get_game_state`](../db/functions/10_api.sql#L473) | `p_id_game bigint, p_id_player bigint DEFAULT NULL` | `jsonb` | Сырое состояние партии: партия, игроки со стойлами и механиками карт, колода, сброс, лог ходов. Руку отдаёт только запрошенному игроку. Ничего не считает. Нет партии → `NULL` | Основной снимок игры для клиента |
| 6 | [`sp_move_card`](../db/functions/10_primitives.sql#L113) | `p_id_player bigint, p_id_card bigint, p_zone text` | `void` | Перемещает карту в `hand`/`stable`/`deck`/`discard`. Зона `deck` — изъятие из текущей зоны; для `hand`/`stable` нужен игрок, для `deck`/`discard` он игнорируется. Ничего не проверяет | Один примитив перемещения карты |
| 7 | [`sp_draw`](../db/functions/10_primitives.sql#L41) | `p_id_game bigint, p_id_player bigint` | `bigint` | Кладёт случайную карту колоды в руку игрока и возвращает её id; колода пуста → `NULL` | Добор карт |
| 8 | [`sp_record_move`](../db/functions/10_primitives.sql#L137) | `p_id_player bigint` | `void` | Записывает завершённый ход игрока (`move_number = max по игроку + 1`) | Фиксация ходов в логе |
| 9 | [`sp_set_game_started`](../db/functions/10_primitives.sql#L173) | `p_id_game bigint, p_started boolean` | `void` | Поднимает или опускает флаг «партия началась». Раздачей карт занимается сервер | Начало игры |

## Лимит действий

`api_game_event` в [`db/functions/10_api.sql`](../db/functions/10_api.sql)
считает успешный `play` действием и сохраняет счётчик текущего хода в
`game_turn_action_state`. Вынужденный `discard`, добор и эффекты розыгрыша
счётчик не меняют. Каждая карта с `EXTRA_ACTION` в стойле игрока добавляет
одно разрешённое действие. После исчерпания лимита сервер завершает ход и
добирает карту следующему игроку; если рука больше 7 карт, он сначала ждёт
вынужденного сброса.


## Эффекты карт

`db/functions/10_game.sql` разрешает активные эффекты, события стойла и начала хода. Очередь и ожидающий выбор сохраняются в `game_effect_resolution`. Порядок колоды хранится в `game_deck_order`.

Действия `play`, `discard`, `end` и `choose` проходят через `api_game_event_v2`. Повторный запрос с тем же `request_id` и теми же данными не выполняется повторно. При отсутствии цели эффект пропускается. После пяти минут ожидания выбора игрок дисквалифицируется.

Программы стартовых карт и их описания задаются в `db/data/10_card_templates.sql`. Для карт, созданных через админку без явной программы, используются значения по умолчанию из `_game_default_effect`.
