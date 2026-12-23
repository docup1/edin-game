-- Initial game schema, functions and starter catalog. Immutable after deployment.

-- Source: init.sql
-- =========================================================
-- ENUMS
-- =========================================================

CREATE EXTENSION pgcrypto;

CREATE TYPE mechanic_name_enum AS ENUM (
    'MOVE_TO_DECK',
    'MOVE_TO_HAND',
    'MOVE_TO_STABLE',
    'MOVE_TO_DISCARD',
    'RETURN_TO_HAND',
    'DRAW_FROM_DECK',
    'DISCARD_FROM_HAND',
    'SACRIFICE_FROM_STABLE',
    'DESTROY_IN_STABLE',
    'STEAL_FROM_STABLE',
    'SEARCH_IN_DECK',
    'SEARCH_IN_DISCARD',
    'SHUFFLE_DECK',
    'SKIP_PLAYER_TURN',
    'PROTECT_STABLE',
    'RESTRICT_CARD_PLAY',
    'TRIGGER_ON_TURN_START',
    'TRIGGER_ON_ENTER_STABLE',
    'TRIGGER_ON_LEAVE_STABLE',
    'COUNT_AS_UNICORN',
    'EXTRA_ACTION'
    );

CREATE TYPE mechanic_type_enum AS ENUM (
    'active',
    'passive'
    );

-- =========================================================
-- GAMES
-- =========================================================
CREATE TABLE games (
    id_game           BIGSERIAL PRIMARY KEY,
    move_status       BOOLEAN NOT NULL,
    number_of_players INT NOT NULL CHECK (number_of_players BETWEEN 0 AND 6),
    created_at        TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    started_at        TIMESTAMPTZ,
    finished_at       TIMESTAMPTZ,
    winner_id         BIGINT
);

-- =========================================================
-- PLAYERS
-- =========================================================
CREATE TABLE players (
    id_player   BIGSERIAL PRIMARY KEY,
    id_game     BIGINT NOT NULL,
    move_order  INT NOT NULL,
    user_id     UUID NOT NULL,
    is_admin    BOOLEAN NOT NULL,
    disqualified_at TIMESTAMPTZ,
    disqualification_reason TEXT,
    CONSTRAINT ck_player_disqualification CHECK (
        (disqualified_at IS NULL AND disqualification_reason IS NULL)
        OR (disqualified_at IS NOT NULL AND disqualification_reason IS NOT NULL
            AND disqualification_reason IN ('turn_timeout', 'choice_timeout'))
    ),

    CONSTRAINT fk_players_game
    FOREIGN KEY (id_game)
    REFERENCES games(id_game)
    ON DELETE CASCADE,

    -- игрок уникален в рамках игры
    CONSTRAINT uq_players_game_user UNIQUE (id_game, user_id),
    CONSTRAINT uq_players_game_order UNIQUE (id_game, move_order)
);

-- =========================================================
-- CARD TEMPLATES
-- =========================================================
CREATE TABLE card_templates (
    id_card_template BIGSERIAL PRIMARY KEY,
    card_name        VARCHAR(128) NOT NULL,
    card_description TEXT NOT NULL,
    img_link         VARCHAR(512) NOT NULL,

    CONSTRAINT uq_card_templates_img UNIQUE (img_link)
);

-- =========================================================
-- MECHANICS
-- =========================================================
CREATE TABLE mechanics (
    id_mechanic   BIGSERIAL PRIMARY KEY,
    mechanic_name mechanic_name_enum NOT NULL,
    mechanic_type mechanic_type_enum NOT NULL,

    CONSTRAINT uq_mechanic_name UNIQUE (mechanic_name)
);

-- =========================================================
-- TEMPLATE_MECHANICS (M:N)
-- =========================================================
CREATE TABLE template_mechanics (
    id_mechanic       BIGINT NOT NULL,
    id_card_template  BIGINT NOT NULL,

    PRIMARY KEY (id_mechanic, id_card_template),

    CONSTRAINT fk_tm_mechanic
    FOREIGN KEY (id_mechanic)
    REFERENCES mechanics(id_mechanic)
    ON DELETE CASCADE,

    CONSTRAINT fk_tm_template
    FOREIGN KEY (id_card_template)
    REFERENCES card_templates(id_card_template)
    ON DELETE CASCADE
);

-- =========================================================
-- CARDS (экземпляры карт в игре)
-- =========================================================
CREATE TABLE cards (
    id_card          BIGSERIAL PRIMARY KEY,
    id_game          BIGINT NOT NULL,
    id_card_template BIGINT NOT NULL,

    CONSTRAINT fk_cards_game
    FOREIGN KEY (id_game)
    REFERENCES games(id_game)
    ON DELETE CASCADE,

    CONSTRAINT fk_cards_template
    FOREIGN KEY (id_card_template)
    REFERENCES card_templates(id_card_template)
    ON DELETE RESTRICT
);

-- =========================================================
-- PASSWORDS
-- =========================================================
CREATE TABLE passwords (
    id_game       BIGINT PRIMARY KEY,
    password_hash VARCHAR(512) NOT NULL,

    CONSTRAINT fk_passwords_game
    FOREIGN KEY (id_game)
    REFERENCES games(id_game)
    ON DELETE CASCADE
);

-- =========================================================
-- MOVES
-- =========================================================
CREATE TABLE moves (
    id_move     BIGSERIAL PRIMARY KEY,
    id_player   BIGINT NOT NULL,
    move_number INT NOT NULL CHECK (move_number > 0),

    CONSTRAINT fk_moves_player
    FOREIGN KEY (id_player)
    REFERENCES players(id_player)
    ON DELETE RESTRICT,

    -- уникальность хода игрока
    CONSTRAINT uq_player_move UNIQUE (id_player, move_number)
);

-- =========================================================
-- CARDS IN MOVES
-- =========================================================
CREATE TABLE cards_in_moves (
    id_move BIGINT NOT NULL,
    id_card BIGINT NOT NULL,

    PRIMARY KEY (id_move, id_card),

    CONSTRAINT fk_cim_move
    FOREIGN KEY (id_move)
    REFERENCES moves(id_move)
    ON DELETE CASCADE,

    CONSTRAINT fk_cim_card
    FOREIGN KEY (id_card)
    REFERENCES cards(id_card)
    ON DELETE CASCADE
);

-- =========================================================
-- DISCARD
-- =========================================================
CREATE TABLE discard (
    id_card  BIGINT PRIMARY KEY,
    position INT NOT NULL CHECK (position > 0),

    CONSTRAINT fk_discard_card
    FOREIGN KEY (id_card)
    REFERENCES cards(id_card)
    ON DELETE CASCADE
);

-- =========================================================
-- PLAYER CARDS
-- =========================================================
CREATE TABLE player_cards (
    id_player BIGINT NOT NULL,
    id_card   BIGINT NOT NULL,
    is_public BOOLEAN NOT NULL,

    PRIMARY KEY (id_player, id_card),

    CONSTRAINT fk_pc_player
    FOREIGN KEY (id_player)
    REFERENCES players(id_player)
    ON DELETE CASCADE,

    CONSTRAINT fk_pc_card
    FOREIGN KEY (id_card)
    REFERENCES cards(id_card)
    ON DELETE CASCADE
);

-- Authoritative turn state and game history.
CREATE TABLE game_turn_action_state (
    id_game BIGINT PRIMARY KEY REFERENCES games(id_game) ON DELETE CASCADE,
    id_player BIGINT NOT NULL REFERENCES players(id_player) ON DELETE CASCADE,
    turn_number BIGINT NOT NULL CHECK (turn_number > 0),
    actions_used INTEGER NOT NULL DEFAULT 0 CHECK (actions_used >= 0),
    turn_started_at TIMESTAMPTZ
);

-- Source: db/09_mechanics_schema.sql
-- Upgrade the old name before loading the catalog.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_enum WHERE enumtypid = 'mechanic_name_enum'::regtype AND enumlabel = 'MOVE_TO_NURSERY')
       AND NOT EXISTS (SELECT 1 FROM pg_enum WHERE enumtypid = 'mechanic_name_enum'::regtype AND enumlabel = 'RETURN_TO_HAND') THEN
        ALTER TYPE mechanic_name_enum RENAME VALUE 'MOVE_TO_NURSERY' TO 'RETURN_TO_HAND';
    END IF;
END $$;

ALTER TABLE card_templates ADD COLUMN IF NOT EXISTS effect_program jsonb;
ALTER TABLE card_templates ADD COLUMN IF NOT EXISTS card_category text;
ALTER TABLE card_templates DROP CONSTRAINT IF EXISTS ck_card_category;
ALTER TABLE card_templates ADD CONSTRAINT ck_card_category CHECK (
    card_category IS NULL OR card_category IN ('baby_unicorn','unicorn','spell','upgrade','downgrade')
);
ALTER TABLE players DROP CONSTRAINT IF EXISTS ck_player_disqualification;
ALTER TABLE players ADD CONSTRAINT ck_player_disqualification CHECK (
    (disqualified_at IS NULL AND disqualification_reason IS NULL)
    OR (disqualified_at IS NOT NULL AND disqualification_reason IS NOT NULL
        AND disqualification_reason IN ('turn_timeout', 'choice_timeout', 'left'))
);

CREATE TABLE IF NOT EXISTS game_deck_order (
    id_card bigint PRIMARY KEY REFERENCES cards(id_card) ON DELETE CASCADE,
    id_game bigint NOT NULL REFERENCES games(id_game) ON DELETE CASCADE,
    position bigint NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_game_deck_order ON game_deck_order(id_game, position);

CREATE TABLE IF NOT EXISTS game_effect_resolution (
    id_game bigint PRIMARY KEY REFERENCES games(id_game) ON DELETE CASCADE,
    queue jsonb NOT NULL DEFAULT '[]',
    pending jsonb,
    chooser bigint REFERENCES players(id_player) ON DELETE CASCADE,
    deadline timestamptz,
    paused_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    auto_finish boolean NOT NULL DEFAULT false,
    draw_after_start boolean NOT NULL DEFAULT false,
    steps integer NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS game_player_modifiers (
    id_game bigint NOT NULL REFERENCES games(id_game) ON DELETE CASCADE,
    id_player bigint NOT NULL REFERENCES players(id_player) ON DELETE CASCADE,
    skip_turns integer NOT NULL DEFAULT 0 CHECK (skip_turns >= 0),
    PRIMARY KEY (id_game, id_player)
);
CREATE TABLE IF NOT EXISTS game_effect_log (
    id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    id_game bigint NOT NULL REFERENCES games(id_game) ON DELETE CASCADE,
    message text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS ix_game_effect_log ON game_effect_log(id_game, id);
CREATE TABLE IF NOT EXISTS game_event_receipts (
    id_game bigint NOT NULL REFERENCES games(id_game) ON DELETE CASCADE,
    id_player bigint NOT NULL REFERENCES players(id_player) ON DELETE CASCADE,
    request_id text NOT NULL,
    payload jsonb NOT NULL,
    PRIMARY KEY (id_game, id_player, request_id)
);

ALTER TABLE game_effect_resolution ADD COLUMN IF NOT EXISTS draw_after_start boolean NOT NULL DEFAULT false;

-- Admin-created cards use these defaults when no explicit program is stored.
CREATE OR REPLACE FUNCTION _game_default_effect(code text) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE
      WHEN code IN ('TRIGGER_ON_TURN_START','TRIGGER_ON_ENTER_STABLE','TRIGGER_ON_LEAVE_STABLE')
        THEN jsonb_build_object('code',code,'effect',jsonb_build_object('code','DRAW_FROM_DECK','count',1))
      WHEN code = 'RESTRICT_CARD_PLAY' THEN jsonb_build_object('code',code,'blocked_code','STEAL_FROM_STABLE')
      WHEN code IN ('MOVE_TO_DECK','MOVE_TO_DISCARD','RETURN_TO_HAND','DESTROY_IN_STABLE','STEAL_FROM_STABLE')
        THEN jsonb_build_object('code',code,'zone','stable','side','next','position','top')
      WHEN code IN ('MOVE_TO_HAND','MOVE_TO_STABLE') THEN jsonb_build_object('code',code,'zone','discard','side','any')
      WHEN code = 'SACRIFICE_FROM_STABLE' THEN jsonb_build_object('code',code,'zone','stable','side','self')
      WHEN code IN ('DISCARD_FROM_HAND','SKIP_PLAYER_TURN') THEN jsonb_build_object('code',code,'side','next')
      WHEN code IN ('SEARCH_IN_DECK','SEARCH_IN_DISCARD') THEN jsonb_build_object('code',code,'filter','unicorn')
      ELSE jsonb_build_object('code',code) END
$$;

-- Resolve the same program for catalog templates and game instances.
CREATE OR REPLACE FUNCTION _template_effect_program(template_id bigint) RETURNS jsonb
LANGUAGE sql STABLE AS $$
    SELECT COALESCE(t.effect_program, (
        SELECT COALESCE(jsonb_agg(_game_default_effect(m.mechanic_name::text)
                                   ORDER BY m.id_mechanic),'[]'::jsonb)
        FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
        WHERE tm.id_card_template = t.id_card_template
          AND m.mechanic_name <> 'COUNT_AS_UNICORN'
    )) FROM card_templates t WHERE t.id_card_template = template_id
$$;

-- Older and admin-created templates may not have an explicit category.
CREATE OR REPLACE FUNCTION _template_card_category(template_id bigint) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT COALESCE(t.card_category, CASE
        WHEN EXISTS (SELECT 1 FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
            WHERE tm.id_card_template = t.id_card_template AND m.mechanic_name = 'COUNT_AS_UNICORN')
        THEN CASE WHEN t.card_name LIKE 'Малыш: %' THEN 'baby_unicorn' ELSE 'unicorn' END
        WHEN EXISTS (SELECT 1 FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
            WHERE tm.id_card_template = t.id_card_template AND m.mechanic_name IN
              ('PROTECT_STABLE','EXTRA_ACTION','RESTRICT_CARD_PLAY','TRIGGER_ON_TURN_START',
               'TRIGGER_ON_ENTER_STABLE','TRIGGER_ON_LEAVE_STABLE')) THEN 'upgrade'
        ELSE 'spell' END)
    FROM card_templates t WHERE t.id_card_template = template_id
$$;

-- Source: db/10_mechanic_seed.sql
-- =========================================================
-- СИД СПРАВОЧНИКА МЕХАНИК
-- Таблица mechanics не имеет name/description - только enum и тип.
-- Человекочитаемое имя = mechanic_name::text, описание отдаёт fn_list_mechanics.
-- =========================================================

INSERT INTO mechanics (mechanic_name, mechanic_type) VALUES
    ('MOVE_TO_DECK',            'active'),
    ('MOVE_TO_HAND',            'active'),
    ('MOVE_TO_STABLE',          'active'),
    ('MOVE_TO_DISCARD',         'active'),
    ('RETURN_TO_HAND',         'active'),
    ('DRAW_FROM_DECK',          'active'),
    ('DISCARD_FROM_HAND',       'active'),
    ('SACRIFICE_FROM_STABLE',   'active'),
    ('DESTROY_IN_STABLE',       'active'),
    ('STEAL_FROM_STABLE',       'active'),
    ('SEARCH_IN_DECK',          'active'),
    ('SEARCH_IN_DISCARD',       'active'),
    ('SHUFFLE_DECK',            'active'),
    ('SKIP_PLAYER_TURN',        'active'),
    ('PROTECT_STABLE',          'passive'),
    ('RESTRICT_CARD_PLAY',      'passive'),
    ('TRIGGER_ON_TURN_START',   'passive'),
    ('TRIGGER_ON_ENTER_STABLE', 'passive'),
    ('TRIGGER_ON_LEAVE_STABLE', 'passive'),
    ('COUNT_AS_UNICORN',        'passive'),
    ('EXTRA_ACTION',             'passive')
ON CONFLICT (mechanic_name) DO NOTHING;

-- Source: db/11_starter_catalog.sql
-- Preserve templates used by existing games when upgrading the starter deck.
-- Legacy links still resolve to the original illustrations in the client.
UPDATE card_templates SET img_link = 'legacy-' || img_link
WHERE img_link ~ '^starter://([1-9]|[1-9][0-9]|100)$' AND card_category IS NULL;

WITH starter AS (
    SELECT n FROM generate_series(1,100) n
), variants(slot, effect, description) AS (VALUES
    (0, '{"code":"MOVE_TO_DECK","zone":"stable","side":"next","position":"top"}'::jsonb, 'Переместите карту из стойла следующего игрока наверх колоды.'),
    (1, '{"code":"MOVE_TO_HAND","zone":"discard","side":"any"}', 'Возьмите выбранную карту из сброса в руку.'),
    (2, '{"code":"MOVE_TO_STABLE","zone":"discard","side":"any","filter":"unicorn"}', 'Поместите единорога из сброса в своё стойло.'),
    (3, '{"code":"MOVE_TO_DISCARD","zone":"stable","side":"next"}', 'Отправьте карту из стойла следующего игрока в сброс.'),
    (4, '{"code":"RETURN_TO_HAND","zone":"stable","side":"next"}', 'Верните карту из стойла следующего игрока в его руку.'),
    (5, '{"code":"DRAW_FROM_DECK","count":1}', 'Возьмите карту из колоды.'),
    (6, '{"code":"DISCARD_FROM_HAND","side":"next"}', 'Следующий игрок выбирает и сбрасывает карту с руки.'),
    (7, '{"code":"SACRIFICE_FROM_STABLE","zone":"stable","side":"self"}', 'Отправьте выбранную карту из своего стойла в сброс.'),
    (8, '{"code":"DESTROY_IN_STABLE","zone":"stable","side":"next"}', 'Уничтожьте выбранную карту в стойле следующего игрока.'),
    (9, '{"code":"STEAL_FROM_STABLE","zone":"stable","side":"next"}', 'Украдите карту из стойла следующего игрока в своё стойло.'),
    (10, '{"code":"SEARCH_IN_DECK","filter":"unicorn","shuffle_after":true}', 'Найдите единорога в колоде, возьмите его в руку и перемешайте колоду.'),
    (11, '{"code":"SEARCH_IN_DISCARD","filter":"unicorn"}', 'Найдите единорога в сбросе и возьмите его в руку.'),
    (12, '{"code":"SHUFFLE_DECK"}', 'Перемешайте колоду.'),
    (13, '{"code":"SKIP_PLAYER_TURN","side":"next"}', 'Следующий игрок пропускает свой следующий ход.')
), names AS (
    SELECT
      ARRAY['Искра','Радуга','Звёздочка','Облачко','Луна','Карамель'] AS babies,
      ARRAY['Лунный','Солнечный','Звёздный','Лесной','Морской','Радужный','Сахарный','Ледяной','Смелый','Сонный'] AS adjectives,
      ARRAY['рассвета','облаков','сада','кометы','ручья','магии','дружбы','мечты','радуги','поляны'] AS places,
      ARRAY['Вихрь колоды','Волшебный карман','Портал в стойло','Прыжок в сброс','Обратный билет',
            'Звёздный глоток','Чужая очередь','Цена заклинания','Громовая искра','Ловкая лапка',
            'Карта сокровищ','Поиск в сбросе','Мешок перемешивания','Пропуск хода',
            'Верхний портал','Сбор трофеев','Возвращающий вихрь','Пыль забвения','Домой по радуге',
            'Одна искра','Выбор соперника','Жертва ради магии','Грозовой удар','Карманный вор',
            'Карта звёзд','Находка в сбросе','Ветер в колоде','Смена очереди','Портал рассвета',
            'Тайник сокровищ','Зов стойла','Пепельный вихрь','Обратная тропа','Звёздный глоток','Чужой сброс'] AS spells,
      ARRAY['Щит радуги','Лесная защита','Облачный купол','Звёздный оберег','Морской щит',
            'Вторая искра','Часовая шестерёнка','Мешочек действий','Ускоритель','Звезда спешки',
            'Утренний колокольчик','Чаша рассвета','Лунный фонарь','Сундук изобилия','Комета удачи'] AS upgrades,
      ARRAY['Липкая карамель','Туман усталости','Забытый мешок','Сахарный сон','Ветер потерь',
            'Свеча расплаты','Колючий венок','Голодная туча','Камень жертвы','Проклятый алтарь'] AS downgrades
), entries AS (
    SELECT s.n,
      CASE WHEN s.n <= 6 THEN 'Малыш: ' || names.babies[s.n]
           WHEN s.n <= 40 THEN names.adjectives[1 + ((s.n-7)%10)] || ' единорог ' || names.places[1 + ((s.n-7)/10)]
           WHEN s.n <= 75 THEN names.spells[s.n-40]
           WHEN s.n <= 90 THEN names.upgrades[s.n-75]
           ELSE names.downgrades[s.n-90] END AS name,
      CASE WHEN s.n <= 6 THEN 'baby_unicorn' WHEN s.n <= 40 THEN 'unicorn'
           WHEN s.n <= 75 THEN 'spell' WHEN s.n <= 90 THEN 'upgrade' ELSE 'downgrade' END AS category,
      CASE WHEN s.n <= 18 THEN '[]'::jsonb
           WHEN s.n <= 26 THEN '[{"code":"TRIGGER_ON_ENTER_STABLE","effect":{"code":"DRAW_FROM_DECK","count":1}}]'::jsonb
           WHEN s.n <= 33 THEN '[{"code":"TRIGGER_ON_LEAVE_STABLE","effect":{"code":"DRAW_FROM_DECK","count":1}}]'::jsonb
           WHEN s.n <= 40 THEN '[{"code":"TRIGGER_ON_TURN_START","effect":{"code":"DRAW_FROM_DECK","count":1}}]'::jsonb
           WHEN s.n <= 75 THEN jsonb_build_array(
             CASE WHEN v.slot IN (0,3,4,6,8,9,13) AND ((s.n-41)/14)%2 = 1
               THEN v.effect || '{"side":"opponent"}'::jsonb ELSE v.effect END)
           WHEN s.n <= 80 THEN '[{"code":"PROTECT_STABLE"}]'::jsonb
           WHEN s.n <= 85 THEN '[{"code":"EXTRA_ACTION"}]'::jsonb
           WHEN s.n <= 90 THEN '[{"code":"TRIGGER_ON_TURN_START","effect":{"code":"DRAW_FROM_DECK","count":1}}]'::jsonb
           WHEN s.n <= 95 THEN '[{"code":"TRIGGER_ON_TURN_START","effect":{"code":"DISCARD_FROM_HAND","side":"self"}}]'::jsonb
           WHEN s.n <= 99 THEN '[{"code":"TRIGGER_ON_TURN_START","effect":{"code":"SACRIFICE_FROM_STABLE","zone":"stable","side":"self","filter":"unicorn"}}]'::jsonb
           ELSE '[{"code":"RESTRICT_CARD_PLAY","blocked_code":"STEAL_FROM_STABLE"}]'::jsonb
      END AS program,
      CASE WHEN s.n <= 18 THEN 'Считается единорогом.'
           WHEN s.n <= 26 THEN 'При входе в стойло возьмите карту из колоды.'
           WHEN s.n <= 33 THEN 'При выходе из стойла возьмите карту из колоды.'
           WHEN s.n <= 40 THEN 'В начале своего хода возьмите карту из колоды.'
           WHEN s.n <= 75 THEN
             CASE WHEN v.slot IN (0,3,4,6,8,9,13) AND ((s.n-41)/14)%2 = 1 THEN
               CASE v.slot WHEN 0 THEN 'Переместите карту из стойла выбранного соперника наверх колоды.'
                 WHEN 3 THEN 'Отправьте карту из стойла выбранного соперника в сброс.'
                 WHEN 4 THEN 'Верните карту из стойла выбранного соперника в его руку.'
                 WHEN 6 THEN 'Выберите соперника. Он сбрасывает карту с руки.'
                 WHEN 8 THEN 'Уничтожьте карту в стойле выбранного соперника.'
                 WHEN 9 THEN 'Украдите карту из стойла выбранного соперника в своё стойло.'
                 WHEN 13 THEN 'Выберите соперника. Он пропускает следующий ход.' END
             ELSE v.description END
           WHEN s.n <= 80 THEN 'Пока карта в стойле, его карты защищены от выбора соперниками.'
           WHEN s.n <= 85 THEN 'Пока карта в стойле, у вас на одно действие за ход больше.'
           WHEN s.n <= 90 THEN 'В начале своего хода возьмите карту из колоды.'
           WHEN s.n <= 95 THEN 'В начале своего хода выберите карту из руки и сбросьте её.'
           WHEN s.n <= 99 THEN 'В начале своего хода отправьте единорога из своего стойла в сброс.'
           ELSE 'Владелец этого штрафа не может разыгрывать карты с кражей.' END AS description
    FROM starter s CROSS JOIN names
    LEFT JOIN variants v ON s.n BETWEEN 41 AND 75 AND v.slot = (s.n-41)%14
)
INSERT INTO card_templates(card_name,card_description,img_link,effect_program,card_category)
SELECT name,description,'starter://' || n,program,category FROM entries
ON CONFLICT (img_link) DO UPDATE SET card_name = EXCLUDED.card_name,
    card_description = EXCLUDED.card_description, effect_program = EXCLUDED.effect_program,
    card_category = EXCLUDED.card_category;

DELETE FROM template_mechanics tm USING card_templates t
WHERE t.id_card_template = tm.id_card_template AND t.img_link ~ '^starter://([1-9]|[1-9][0-9]|100)$';

WITH templates AS (
    SELECT * FROM card_templates WHERE img_link ~ '^starter://([1-9]|[1-9][0-9]|100)$'
), codes AS (
    SELECT id_card_template, 'COUNT_AS_UNICORN' AS code FROM templates
    WHERE card_category IN ('baby_unicorn','unicorn')
    UNION
    SELECT t.id_card_template, e->>'code' FROM templates t
    CROSS JOIN LATERAL jsonb_array_elements(t.effect_program) e
    UNION
    SELECT t.id_card_template, e->'effect'->>'code' FROM templates t
    CROSS JOIN LATERAL jsonb_array_elements(t.effect_program) e WHERE e ? 'effect'
)
INSERT INTO template_mechanics(id_card_template,id_mechanic)
SELECT c.id_card_template,m.id_mechanic FROM codes c JOIN mechanics m ON m.mechanic_name::text = c.code
ON CONFLICT DO NOTHING;

-- Source: db/20_functions_game.sql
-- =============================================================================
--  ИГРА: ХЕЛПЕРЫ ЧТЕНИЯ И ПРИМИТИВЫ ДАННЫХ
-- =============================================================================
--  Домен "Игра" (см. functions/game.md). Файл грузится ПЕРВЫМ: на его хелперы
--  _* опираются лобби (db/21_functions_lobby.sql) и админка
--  (db/22_functions_admin.sql).
--
--  БД - тупое хранилище: только запросы, подзапросы и джоины. Никакой обработки
--  ошибок, ветвлений, циклов и правил игры. Всё, что можно посчитать на сервере
--  (чей ход, победа, доступные карты, единороги, защиты), считает сервер. Здесь
--  только данные и снимки состояния.
--
--  Соглашения:
--   * move_status = TRUE  -> партия началась (ставит сервер через
--     sp_set_game_started);
--   * number_of_players    -> максимум мест (2..6, следит сервер);
--   * имя партии синтетическое: 'Партия #<id>';
--   * зоны карты:
--       hand    = player_cards.is_public = FALSE;
--       stable  = player_cards.is_public = TRUE;
--       discard = строки в discard;
--       deck    = cards игры без строки в player_cards и без строки в discard;
--   * moves(id_player, move_number) - лог завершённых ходов; текущего игрока и
--     номер хода из него выводит сервер;
--   * пароль: сервер считает хеш сам, БД хранит его и отдаёт через
--     fn_get_game_password.
--
--  Публичные функции совпадают с контрактом API.md. Записывающие примитивы
--  ничего не проверяют: всё, что нарушает целостность, падает сырой ошибкой
--  схемы, а осмысленные HTTP-коды расставляет сервер.
-- =============================================================================


-- =============================================================================
--  ХЕЛПЕРЫ ЧТЕНИЯ
-- =============================================================================

-- [1] _template_mechanics
-- Механики шаблона как jsonb-массив кодов (для каталога и снимка партии).
CREATE OR REPLACE FUNCTION _template_mechanics(p_id_template bigint) RETURNS jsonb AS $$
    SELECT COALESCE(jsonb_agg(m.mechanic_name::text ORDER BY m.mechanic_name), '[]'::jsonb)
    FROM template_mechanics tm
    JOIN mechanics m ON m.id_mechanic = tm.id_mechanic
    WHERE tm.id_card_template = p_id_template;
$$ LANGUAGE sql STABLE;


-- [2] _cards_in_zone
-- Список карт в зоне. Для hand/stable игрок обязателен; stable без игрока
-- вернёт стойла всех игроков партии.
CREATE OR REPLACE FUNCTION _cards_in_zone(p_id_game bigint, p_zone text, p_id_player bigint DEFAULT NULL)
RETURNS SETOF bigint AS $$
    SELECT pc.id_card
    FROM player_cards pc
    JOIN players pl ON pl.id_player = pc.id_player
    WHERE pl.id_game = p_id_game
      AND p_zone IN ('hand', 'stable')
      AND pc.is_public = (p_zone = 'stable')
      AND (p_id_player IS NULL OR pc.id_player = p_id_player)
    UNION ALL
    SELECT c.id_card
    FROM cards c
    WHERE p_zone = 'deck'
      AND c.id_game = p_id_game
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card)
    UNION ALL
    SELECT d.id_card
    FROM discard d
    JOIN cards c ON c.id_card = d.id_card
    WHERE p_zone = 'discard'
      AND c.id_game = p_id_game;
$$ LANGUAGE sql STABLE;


-- [3] _hand
-- Рука игрока как jsonb-массив карт (card_id, template_id, имя).
CREATE OR REPLACE FUNCTION _hand(p_id_player bigint) RETURNS jsonb AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'card_id', c.id_card, 'template_id', c.id_card_template,
        'name', ct.card_name, 'description', ct.card_description, 'img_link', ct.img_link
    ) ORDER BY pc.id_card), '[]'::jsonb)
    FROM player_cards pc JOIN cards c ON c.id_card = pc.id_card
    JOIN card_templates ct ON ct.id_card_template = c.id_card_template
    WHERE pc.id_player = p_id_player AND NOT pc.is_public;
$$ LANGUAGE sql STABLE;

-- [4] _game_summary
-- Одна карточка партии для лобби и ответов на настройки.
CREATE OR REPLACE FUNCTION _game_summary(p_id_game bigint) RETURNS jsonb AS $$
    SELECT jsonb_build_object(
        'id',             g.id_game,
        'name',           'Партия #' || g.id_game,
        'seats',          g.number_of_players,
        'occupied',       (SELECT count(*) FROM players p WHERE p.id_game = g.id_game),
        'needs_password', EXISTS (SELECT 1 FROM passwords pw WHERE pw.id_game = g.id_game),
        'started',        g.move_status)
    FROM games g WHERE g.id_game = p_id_game;
$$ LANGUAGE sql STABLE;


-- =============================================================================
--  СНИМОК ПАРТИИ
-- =============================================================================

-- [5] fn_get_game_state
-- Сырое состояние партии: партия, игроки со стойлами, колода, сброс, лог ходов.
-- Ничего не считает: чей ход, победу, единорогов и доступные карты выводит
-- сервер. Руку отдаёт только запрошенному игроку (передайте p_id_player).
-- Если партии нет - вернёт NULL.
CREATE OR REPLACE FUNCTION fn_get_game_state(p_id_game bigint, p_id_player bigint DEFAULT NULL)
RETURNS jsonb AS $$
    SELECT jsonb_build_object(
        'game_id',    g.id_game,
        'name',       'Партия #' || g.id_game,
        'seats',      g.number_of_players,
        'started',    g.move_status,
        'deck_count', (SELECT count(*) FROM _cards_in_zone(g.id_game, 'deck')),
        'discard', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'card_id', c.id_card, 'template_id', c.id_card_template, 'name', ct.card_name)
                ORDER BY d.position)
            FROM discard d
            JOIN cards c ON c.id_card = d.id_card
            JOIN card_templates ct ON ct.id_card_template = c.id_card_template
            WHERE c.id_game = g.id_game), '[]'::jsonb),
        'players', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id_player',  p.id_player,
                'user_id',    p.user_id,
                'move_order', p.move_order,
                'is_host',    p.is_admin,
                'hand_count', (SELECT count(*) FROM _cards_in_zone(g.id_game, 'hand', p.id_player)),
                'hand',       CASE WHEN p.id_player = p_id_player THEN _hand(p.id_player) END,
                'stable', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                        'card_id',   c.id_card,
                        'template_id', c.id_card_template,
                        'name',      ct.card_name,
                        'mechanics', _template_mechanics(c.id_card_template))
                        ORDER BY pc.id_card)
                    FROM player_cards pc
                    JOIN cards c ON c.id_card = pc.id_card
                    JOIN card_templates ct ON ct.id_card_template = c.id_card_template
                    WHERE pc.id_player = p.id_player AND pc.is_public = TRUE), '[]'::jsonb)
            ) ORDER BY p.move_order)
            FROM players p WHERE p.id_game = g.id_game), '[]'::jsonb),
        'moves', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id_move',     m.id_move,
                'id_player',   m.id_player,
                'move_number', m.move_number)
                ORDER BY m.id_move)
            FROM moves m
            JOIN players p ON p.id_player = m.id_player
            WHERE p.id_game = g.id_game), '[]'::jsonb)
    )
    FROM games g WHERE g.id_game = p_id_game;
$$ LANGUAGE sql STABLE;


-- =============================================================================
--  ПРИМИТИВЫ ЗАПИСИ
-- =============================================================================

-- [6] sp_move_card
-- Универсальное перемещение карты в зону hand/stable/deck/discard.
-- Зона deck - просто изъятие карты из любой текущей зоны. Для hand/stable
-- нужен игрок; для deck/discard он игнорируется. Ничего не проверяет.
CREATE OR REPLACE FUNCTION sp_move_card(p_id_player bigint, p_id_card bigint, p_zone text)
RETURNS void AS $$
    DELETE FROM player_cards WHERE id_card = p_id_card;
    DELETE FROM discard WHERE id_card = p_id_card;
    INSERT INTO player_cards (id_player, id_card, is_public)
    SELECT p_id_player, p_id_card, (p_zone = 'stable')
    WHERE p_zone IN ('hand', 'stable');
    INSERT INTO discard (id_card, position)
    SELECT p_id_card, COALESCE((SELECT max(position) FROM discard), 0) + 1
    WHERE p_zone = 'discard'
    ON CONFLICT (id_card) DO NOTHING;
$$ LANGUAGE sql;


-- [7] sp_draw
-- Кладёт случайную карту колоды в руку игрока и возвращает её id.
-- Колода пуста - вернёт NULL.
CREATE OR REPLACE FUNCTION sp_draw(p_id_game bigint, p_id_player bigint) RETURNS bigint AS $$
    WITH pick AS (
        SELECT c.id_card
        FROM cards c
        WHERE c.id_game = p_id_game
          AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
          AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card)
        ORDER BY random()
        LIMIT 1
    ), ins AS (
        INSERT INTO player_cards (id_player, id_card, is_public)
        SELECT p_id_player, id_card, FALSE FROM pick
        RETURNING id_card
    )
    SELECT id_card FROM ins;
$$ LANGUAGE sql;


-- [8] sp_record_move
-- Записывает завершённый ход игрока (move_number = max по игроку + 1).
CREATE OR REPLACE FUNCTION sp_record_move(p_id_player bigint) RETURNS void AS $$
    INSERT INTO moves (id_player, move_number)
    SELECT p_id_player, COALESCE(max(move_number), 0) + 1
    FROM moves
    WHERE id_player = p_id_player;
$$ LANGUAGE sql;


-- [9] sp_set_game_started
-- Поднимает/опускает флаг "партия началась". Раздачей карт занимается сервер
-- (через sp_draw).
CREATE OR REPLACE FUNCTION sp_set_game_started(p_id_game bigint, p_started boolean)
RETURNS void AS $$
    UPDATE games SET move_status = p_started WHERE id_game = p_id_game;
$$ LANGUAGE sql;

-- Source: db/21_functions_lobby.sql
-- =============================================================================
--  ЛОББИ: СПИСОК, СОЗДАНИЕ, ВХОД/ВЫХОД, НАСТРОЙКИ
-- =============================================================================
--  Домен "Лобби" (см. functions/lobby.md). Грузится ПОСЛЕ
--  20_functions_game.sql (использует хелперы _game_summary/_hand) и до
--  22_functions_admin.sql.
--
--  БД - тупое хранилище: запросы без проверок и обработки ошибок. Свободные
--  места, пароль, права хоста и признак "партия началась" проверяет сервер;
--  сюда приходят уже готовые решения. Хеш пароля сервер сравнивает сам с тем,
--  что отдаёт fn_get_game_password.
-- =============================================================================


-- [1] fn_get_player
-- Места пользователя: в каких партиях он сидит.
CREATE OR REPLACE FUNCTION fn_get_player(p_user_id uuid) RETURNS jsonb AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id_player', p.id_player,
        'id_game',   p.id_game,
        'move_order',p.move_order,
        'is_host',   p.is_admin
    ) ORDER BY p.id_game), '[]'::jsonb)
    FROM players p WHERE p.user_id = p_user_id;
$$ LANGUAGE sql STABLE;


-- [2] fn_list_open_games
-- Список партий (карточка _game_summary). has_slot - только со свободными
-- местами, mine - только свои, search - по номеру или синтетическому имени.
CREATE OR REPLACE FUNCTION fn_list_open_games(
    p_has_slot boolean DEFAULT TRUE,
    p_mine     boolean DEFAULT FALSE,
    p_id_user  uuid    DEFAULT NULL,
    p_search   text    DEFAULT NULL
) RETURNS jsonb AS $$
    SELECT COALESCE(jsonb_agg(_game_summary(g.id_game) ORDER BY g.id_game), '[]'::jsonb)
    FROM games g
    WHERE (NOT p_has_slot
           OR (SELECT count(*) FROM players p WHERE p.id_game = g.id_game) < g.number_of_players)
      AND (NOT p_mine
           OR EXISTS (SELECT 1 FROM players p WHERE p.id_game = g.id_game AND p.user_id = p_id_user))
      AND (p_search IS NULL OR p_search = ''
           OR ('Партия #' || g.id_game) ILIKE '%' || p_search || '%'
           OR g.id_game::text ILIKE p_search || '%');
$$ LANGUAGE sql STABLE;


-- [3] fn_get_game_password
-- Хеш пароля партии или NULL, если пароля нет. Сравнивает сервер.
CREATE OR REPLACE FUNCTION fn_get_game_password(p_id_game bigint) RETURNS text AS $$
    SELECT password_hash FROM passwords WHERE id_game = p_id_game;
$$ LANGUAGE sql STABLE;


-- [4] sp_create_game
-- Создаёт партию и сажает создателя хостом. Число мест не проверяет.
CREATE OR REPLACE FUNCTION sp_create_game(
    p_user_id uuid, p_max_players int, p_password_hash text DEFAULT NULL
) RETURNS jsonb AS $$
    WITH g AS (
        INSERT INTO games (move_status, number_of_players)
        VALUES (FALSE, p_max_players)
        RETURNING id_game
    ), p AS (
        INSERT INTO players (id_game, move_order, user_id, is_admin)
        SELECT id_game, 1, p_user_id, TRUE FROM g
        RETURNING id_player, id_game
    ), pw AS (
        INSERT INTO passwords (id_game, password_hash)
        SELECT id_game, p_password_hash FROM g WHERE p_password_hash IS NOT NULL
    )
    SELECT jsonb_build_object('game_id', p.id_game, 'player_id', p.id_player, 'is_host', TRUE)
    FROM p;
$$ LANGUAGE sql;


-- [5] sp_join_game
-- Сажает игрока в партию. Пароль, свободное место и старт проверяет сервер.
-- Если игрок уже сидит за своим местом - вернёт его же (место сохраняется).
CREATE OR REPLACE FUNCTION sp_join_game(p_user_id uuid, p_id_game bigint) RETURNS jsonb AS $$
    WITH ins AS (
        INSERT INTO players (id_game, move_order, user_id, is_admin)
        VALUES (p_id_game,
                COALESCE((SELECT max(move_order) FROM players WHERE id_game = p_id_game), 0) + 1,
                p_user_id, FALSE)
        ON CONFLICT (id_game, user_id) DO UPDATE SET is_admin = players.is_admin
        RETURNING id_player, is_admin
    )
    SELECT jsonb_build_object(
        'player_id', ins.id_player,
        'is_host',   ins.is_admin,
        'hand',      _hand(ins.id_player))
    FROM ins;
$$ LANGUAGE sql;


-- [6] sp_leave_game
-- Свободные места и правила - на сервере. До старта место освобождается
-- (карты уходят каскадом); в игре место и лог ходов сохраняются, а рука
-- уходит в сброс. Оба правила включаются флагом move_status, поэтому
-- срабатывает ровно одно.
CREATE OR REPLACE FUNCTION sp_leave_game(p_id_player bigint) RETURNS void AS $$
    WITH gone AS (
        DELETE FROM player_cards pc
        USING players pl, games g
        WHERE pc.id_player = p_id_player
          AND pl.id_player = pc.id_player
          AND g.id_game = pl.id_game
          AND NOT pc.is_public
          AND g.move_status
        RETURNING pc.id_card
    )
    INSERT INTO discard (id_card, position)
    SELECT id_card, COALESCE((SELECT max(position) FROM discard), 0) + row_number() OVER ()
    FROM gone;

    DELETE FROM players pl
    USING games g
    WHERE pl.id_player = p_id_player
      AND g.id_game = pl.id_game
      AND NOT g.move_status;
$$ LANGUAGE sql;


-- [7] sp_set_game_seats
-- Меняет максимум мест партии. Диапазон и сравнение с занятыми - на сервере.
CREATE OR REPLACE FUNCTION sp_set_game_seats(p_id_game bigint, p_max_players int) RETURNS void AS $$
    UPDATE games SET number_of_players = p_max_players WHERE id_game = p_id_game;
$$ LANGUAGE sql;


-- [8] sp_set_game_password
-- Ставит пароль партии или снимает его (p_password_hash IS NULL).
CREATE OR REPLACE FUNCTION sp_set_game_password(p_id_game bigint, p_password_hash text) RETURNS void AS $$
    DELETE FROM passwords WHERE id_game = p_id_game;
    INSERT INTO passwords (id_game, password_hash)
    SELECT p_id_game, p_password_hash WHERE p_password_hash IS NOT NULL;
$$ LANGUAGE sql;


-- [9] sp_cancel_game
-- Удаляет партию вместе с игроками и картами (каскад). Лог ходов держит
-- RESTRICT на игроках, поэтому сначала чистим его.
CREATE OR REPLACE FUNCTION sp_cancel_game(p_id_game bigint) RETURNS void AS $$
    DELETE FROM moves m
    USING players p
    WHERE m.id_player = p.id_player AND p.id_game = p_id_game;

    DELETE FROM games WHERE id_game = p_id_game;
$$ LANGUAGE sql;

-- Source: db/22_functions_admin.sql
-- =============================================================================
--  АДМИНКА И КАТАЛОГ
-- =============================================================================
--  Домен "Админка и каталог" (см. functions/admin.md): справочник механик,
--  каталог шаблонов, наполнение колод. Грузится ПОСЛЕ 20_functions_game.sql
--  (использует _template_mechanics).
--
--  БД - тупое хранилище: запросы без проверок. Существование шаблона, роли
--  админа и допустимость действий проверяет сервер.
-- =============================================================================

-- [1] fn_list_mechanics
-- Справочник механик (id, код, тип, описание).
CREATE OR REPLACE FUNCTION fn_list_mechanics() RETURNS jsonb AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id',          id_mechanic,
        'code',        mechanic_name::text,
        'name',        mechanic_name::text,
        'type',        mechanic_type::text,
        'supported',   true,
        'description', CASE mechanic_name
            WHEN 'MOVE_TO_DECK'            THEN 'Положить карту в колоду с указанием позиции'
            WHEN 'MOVE_TO_HAND'            THEN 'Передать карту в руку игрока'
            WHEN 'MOVE_TO_STABLE'          THEN 'Поместить карту в стойло игрока'
            WHEN 'MOVE_TO_DISCARD'         THEN 'Отправить карту в сброс'
            WHEN 'RETURN_TO_HAND'          THEN 'Вернуть карту из стойла в руку текущего владельца'
            WHEN 'DRAW_FROM_DECK'          THEN 'Игрок берёт карту из колоды'
            WHEN 'DISCARD_FROM_HAND'       THEN 'Игрок сбрасывает карту с руки'
            WHEN 'SACRIFICE_FROM_STABLE'   THEN 'Игрок уничтожает карту у себя в стойле'
            WHEN 'DESTROY_IN_STABLE'       THEN 'Уничтожить карту цели в чужом стойле'
            WHEN 'STEAL_FROM_STABLE'       THEN 'Переместить карту цели в своё стойло'
            WHEN 'SEARCH_IN_DECK'          THEN 'Найти карту в колоде по условию'
            WHEN 'SEARCH_IN_DISCARD'       THEN 'Найти карту в сбросе по условию'
            WHEN 'SHUFFLE_DECK'            THEN 'Перемешать колоду'
            WHEN 'SKIP_PLAYER_TURN'        THEN 'Следующий ход игрока пропускается'
            WHEN 'PROTECT_STABLE'          THEN 'Защищает стойло от кражи карт'
            WHEN 'RESTRICT_CARD_PLAY'      THEN 'Запрет игроку играть карты'
            WHEN 'TRIGGER_ON_TURN_START'   THEN 'Запуск сценария в начале хода'
            WHEN 'TRIGGER_ON_ENTER_STABLE' THEN 'Запуск сценария при входе в стойло'
            WHEN 'TRIGGER_ON_LEAVE_STABLE' THEN 'Запуск сценария при выходе из стойла'
            WHEN 'COUNT_AS_UNICORN'        THEN 'Учитывается как единорог для победы'
            WHEN 'EXTRA_ACTION'            THEN 'Даёт владельцу стойла одно дополнительное действие за ход'
        END
    ) ORDER BY id_mechanic), '[]'::jsonb)
    FROM mechanics;
$$ LANGUAGE sql STABLE;


-- [2] fn_list_card_templates
-- Шаблоны с поиском по имени, описанию и коду механики; без поиска - весь каталог.
CREATE OR REPLACE FUNCTION fn_list_card_templates(p_search text DEFAULT NULL) RETURNS jsonb AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id',          ct.id_card_template,
        'name',        ct.card_name,
        'description', ct.card_description,
        'img_link',    ct.img_link,
        'category',    _template_card_category(ct.id_card_template),
        'mechanics',   _template_mechanics(ct.id_card_template),
        'effect_program', _template_effect_program(ct.id_card_template)
    ) ORDER BY ct.id_card_template), '[]'::jsonb)
    FROM card_templates ct
    WHERE p_search IS NULL OR p_search = ''
       OR ct.card_name ILIKE '%' || p_search || '%'
       OR ct.card_description ILIKE '%' || p_search || '%'
       OR EXISTS (
            SELECT 1 FROM template_mechanics tm
            JOIN mechanics m ON m.id_mechanic = tm.id_mechanic
            WHERE tm.id_card_template = ct.id_card_template
              AND m.mechanic_name::text ILIKE '%' || p_search || '%');
$$ LANGUAGE sql STABLE;


-- [3] fn_get_card_template
-- Один шаблон с механиками. Если нет - NULL.
CREATE OR REPLACE FUNCTION fn_get_card_template(p_id bigint) RETURNS jsonb AS $$
    SELECT jsonb_build_object(
        'id',          ct.id_card_template,
        'name',        ct.card_name,
        'description', ct.card_description,
        'img_link',    ct.img_link,
        'category',    _template_card_category(ct.id_card_template),
        'mechanics',   _template_mechanics(ct.id_card_template)
    )
    FROM card_templates ct WHERE ct.id_card_template = p_id;
$$ LANGUAGE sql STABLE;


-- [4] sp_upsert_card_template
-- Создаёт шаблон (p_id IS NULL) или правит указанные поля (COALESCE).
-- Возвращает объект шаблона.
CREATE OR REPLACE FUNCTION sp_upsert_card_template(
    p_id bigint DEFAULT NULL,
    p_name text DEFAULT NULL,
    p_description text DEFAULT NULL,
    p_img_link text DEFAULT NULL
) RETURNS jsonb AS $$
    INSERT INTO card_templates (id_card_template, card_name, card_description, img_link)
    SELECT COALESCE(p_id, nextval(pg_get_serial_sequence('card_templates', 'id_card_template'))),
           COALESCE(p_name,        ct.card_name),
           COALESCE(p_description, ct.card_description),
           COALESCE(p_img_link,    ct.img_link)
    FROM (SELECT 1) AS x
    LEFT JOIN card_templates ct ON ct.id_card_template = p_id
    ON CONFLICT (id_card_template) DO UPDATE
        SET card_name        = EXCLUDED.card_name,
            card_description = EXCLUDED.card_description,
            img_link         = EXCLUDED.img_link
    RETURNING jsonb_build_object(
        'id',          id_card_template,
        'name',        card_name,
        'description', card_description,
        'img_link',    img_link,
        'mechanics',   _template_mechanics(id_card_template));
$$ LANGUAGE sql;


-- [5] sp_set_card_mechanics
-- Полностью заменяет набор механик шаблона. Неизвестные id молча игнорируются.
CREATE OR REPLACE FUNCTION sp_set_card_mechanics(p_id_template bigint, p_ids bigint[])
RETURNS jsonb AS $$
    UPDATE card_templates SET effect_program = NULL WHERE id_card_template = p_id_template;
    DELETE FROM template_mechanics WHERE id_card_template = p_id_template;
    INSERT INTO template_mechanics (id_mechanic, id_card_template)
    SELECT i, p_id_template FROM unnest(COALESCE(p_ids, ARRAY[]::bigint[])) AS i;
    SELECT jsonb_build_object('mechanics', COALESCE(
        jsonb_agg(m.mechanic_name::text ORDER BY m.mechanic_name), '[]'::jsonb))
    FROM mechanics m
    WHERE m.id_mechanic = ANY(COALESCE(p_ids, ARRAY[]::bigint[]));
$$ LANGUAGE sql;


-- [6] sp_add_cards_to_game
-- Добавляет p_count карт шаблона в колоду партии. Возвращает, сколько добавилось.
CREATE OR REPLACE FUNCTION sp_add_cards_to_game(p_id_game bigint, p_id_template bigint, p_count int)
RETURNS jsonb AS $$
    WITH ins AS (
        INSERT INTO cards (id_game, id_card_template)
        SELECT p_id_game, p_id_template FROM generate_series(1, p_count)
        RETURNING 1
    )
    SELECT jsonb_build_object('added', count(*)) FROM ins;
$$ LANGUAGE sql;

-- Source: db/23_gateway_lobby.sql
-- HTTP-facing lobby functions. All identity values must originate from the
-- trusted authentication middleware; the caller must never accept client IDs.
CREATE OR REPLACE FUNCTION api_update_game(p_user_id uuid, p_game_id bigint, p_seats integer,
                                           p_password_set boolean, p_password text)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE g games%ROWTYPE;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    IF NOT EXISTS (SELECT 1 FROM players WHERE id_game = p_game_id AND user_id = p_user_id AND is_admin) THEN
        RETURN jsonb_build_object('error', 'forbidden');
    END IF;
    IF g.move_status THEN RETURN jsonb_build_object('error', 'game_started'); END IF;
    IF p_seats IS NOT NULL AND (p_seats NOT BETWEEN 2 AND 6 OR
       p_seats < (SELECT count(*) FROM players WHERE id_game = p_game_id)) THEN
        RETURN jsonb_build_object('error', 'invalid_seats');
    END IF;
    IF p_password_set AND p_password IS NOT NULL AND octet_length(p_password) NOT BETWEEN 1 AND 72 THEN
        RETURN jsonb_build_object('error', 'invalid_password');
    END IF;
    IF p_seats IS NOT NULL THEN PERFORM sp_set_game_seats(p_game_id, p_seats); END IF;
    IF p_password_set THEN
        PERFORM sp_set_game_password(p_game_id, CASE WHEN p_password IS NULL THEN NULL ELSE crypt(p_password, gen_salt('bf', 10)) END);
    END IF;
    RETURN jsonb_build_object('game', _game_summary(p_game_id));
END $$;

CREATE OR REPLACE FUNCTION api_leave_game(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE g games%ROWTYPE; pid bigint;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    SELECT id_player INTO pid FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF pid IS NULL THEN RETURN jsonb_build_object('error', 'forbidden'); END IF;
    IF NOT g.move_status AND EXISTS (SELECT 1 FROM players WHERE id_player = pid AND is_admin) THEN
        RETURN jsonb_build_object('error', 'host_must_cancel');
    END IF;
    IF g.move_status THEN
        PERFORM _game_leave_player(p_game_id,pid);
    ELSE
        PERFORM sp_leave_game(pid);
    END IF;
    RETURN '{}'::jsonb;
END $$;

-- OIDC subjects are opaque strings, not necessarily UUIDs. Include the issuer
-- and a length prefix so identities from different providers cannot alias.
CREATE OR REPLACE FUNCTION api_identity_uuid(p_issuer text, p_subject text)
RETURNS uuid LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT CASE WHEN p_issuer = '' OR p_subject = '' THEN NULL ELSE
      substring(encode(digest(length(p_issuer)::text || ':' || p_issuer || p_subject, 'sha256'), 'hex') FROM 1 FOR 32)::uuid
    END;
$$;

CREATE OR REPLACE FUNCTION api_create_game(p_user_id uuid, p_max_players int, p_password text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE created jsonb;
BEGIN
    IF p_user_id IS NULL OR p_max_players IS NULL OR p_max_players NOT BETWEEN 2 AND 6 THEN
        RETURN jsonb_build_object('error', 'invalid_input');
    END IF;
    IF p_password IS NOT NULL AND (octet_length(p_password) < 1 OR octet_length(p_password) > 72) THEN
        RETURN jsonb_build_object('error', 'invalid_password');
    END IF;
    IF (SELECT count(*) FROM card_templates WHERE img_link ~ '^starter://[0-9]+$') <> 100 THEN
        RETURN jsonb_build_object('error', 'deck_incomplete');
    END IF;
    IF EXISTS (
        SELECT 1 FROM (VALUES ('baby_unicorn',6),('unicorn',34),('spell',35),('upgrade',15),('downgrade',10))
          AS expected(category, amount)
        WHERE (SELECT count(*) FROM card_templates t WHERE t.img_link ~ '^starter://[0-9]+$'
               AND _template_card_category(t.id_card_template) = expected.category) <> expected.amount
    ) THEN RETURN jsonb_build_object('error', 'deck_incomplete'); END IF;
    created := sp_create_game(p_user_id, p_max_players,
        CASE WHEN p_password IS NULL THEN NULL ELSE crypt(p_password, gen_salt('bf', 10)) END);
    INSERT INTO cards(id_game, id_card_template)
    SELECT (created->>'game_id')::bigint, id_card_template FROM card_templates
    WHERE img_link ~ '^starter://[0-9]+$';
    RETURN created;
END $$;

CREATE OR REPLACE FUNCTION api_start_game(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    g games%ROWTYPE;
    player record;
    baby_id bigint;
    player_count int;
    i int;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    IF NOT EXISTS (SELECT 1 FROM players WHERE id_game = p_game_id AND user_id = p_user_id AND is_admin) THEN
        RETURN jsonb_build_object('error', 'forbidden');
    END IF;
    IF g.move_status THEN RETURN jsonb_build_object('error', 'game_started'); END IF;
    SELECT count(*) INTO player_count FROM players WHERE id_game = p_game_id;
    IF player_count < 2 THEN RETURN jsonb_build_object('error', 'not_enough_players'); END IF;
    IF (SELECT count(*) FROM _cards_in_zone(p_game_id, 'deck')) < player_count * 6 OR
       (SELECT count(*) FROM cards c JOIN card_templates t USING (id_card_template)
        WHERE c.id_game = p_game_id AND _template_card_category(t.id_card_template) = 'baby_unicorn'
          AND c.id_card IN (SELECT * FROM _cards_in_zone(p_game_id, 'deck'))) < player_count THEN
        RETURN jsonb_build_object('error', 'deck_incomplete');
    END IF;
    PERFORM _game_shuffle_deck(p_game_id);
    -- Place babies before drawing, so the remaining babies cannot be drawn first.
    FOR player IN SELECT * FROM players WHERE id_game = p_game_id ORDER BY move_order LOOP
        SELECT c.id_card INTO baby_id FROM cards c JOIN card_templates t USING (id_card_template)
        WHERE c.id_game = p_game_id AND _template_card_category(t.id_card_template) = 'baby_unicorn'
          AND c.id_card IN (SELECT * FROM _cards_in_zone(p_game_id, 'deck'))
        ORDER BY c.id_card LIMIT 1;
        PERFORM sp_move_card(player.id_player, baby_id, 'stable');
    END LOOP;
    FOR player IN SELECT * FROM players WHERE id_game = p_game_id ORDER BY move_order LOOP
        FOR i IN 1..5 LOOP PERFORM sp_draw(p_game_id, player.id_player); END LOOP;
    END LOOP;
    UPDATE games SET move_status = TRUE WHERE id_game = p_game_id;
    PERFORM _game_begin_turn_effects(p_game_id);
    RETURN jsonb_build_object('game_id', p_game_id, 'first',
        (SELECT id_player FROM players WHERE id_game = p_game_id ORDER BY move_order LIMIT 1));
END $$;

CREATE OR REPLACE FUNCTION api_cancel_game(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE g games%ROWTYPE;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    IF NOT EXISTS (SELECT 1 FROM players WHERE id_game = p_game_id AND user_id = p_user_id AND is_admin) THEN
        RETURN jsonb_build_object('error', 'forbidden');
    END IF;
    IF g.move_status THEN RETURN jsonb_build_object('error', 'game_started'); END IF;
    PERFORM sp_cancel_game(p_game_id);
    RETURN '{}'::jsonb;
END $$;

CREATE OR REPLACE FUNCTION api_join_game(p_user_id uuid, p_game_id bigint, p_password text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    g games%ROWTYPE;
    player players%ROWTYPE;
    stored_hash text;
BEGIN
    IF p_user_id IS NULL OR p_game_id IS NULL THEN
        RETURN jsonb_build_object('error', 'invalid_input');
    END IF;
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'not_found');
    END IF;
    SELECT * INTO player FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF FOUND THEN
        RETURN jsonb_build_object('player_id', player.id_player, 'is_host', player.is_admin,
                                  'hand', _hand(player.id_player));
    END IF;
    IF g.move_status THEN
        RETURN jsonb_build_object('error', 'game_started');
    END IF;
    SELECT password_hash INTO stored_hash FROM passwords WHERE id_game = p_game_id;
    IF stored_hash IS NOT NULL AND (p_password IS NULL OR octet_length(p_password) > 72
                                    OR crypt(p_password, stored_hash) <> stored_hash) THEN
        RETURN jsonb_build_object('error', 'invalid_password');
    END IF;
    IF (SELECT count(*) FROM players WHERE id_game = p_game_id) >= g.number_of_players THEN
        RETURN jsonb_build_object('error', 'game_full');
    END IF;
    RETURN sp_join_game(p_user_id, p_game_id);
END $$;

-- Source: db/24_gateway_game.sql
-- Game action allowance. Turn handling and HTTP endpoints are defined in 26_game_turn_timeout.sql.

CREATE OR REPLACE FUNCTION _api_game_action_limit(p_player_id bigint)
RETURNS integer LANGUAGE sql STABLE AS $$
    SELECT 1 + count(*)::integer
    FROM player_cards pc
    JOIN cards c USING (id_card)
    JOIN template_mechanics tm USING (id_card_template)
    JOIN mechanics m USING (id_mechanic)
    WHERE pc.id_player = p_player_id
      AND pc.is_public
      AND m.mechanic_name = 'EXTRA_ACTION'
$$;

-- Source: db/25_gateway_admin.sql
-- Admin writes are reachable only through the edge Caddy admin-role policy.
-- Keeping the validation and mutation in one function makes each card edit
-- atomic while preserving the existing application schema.

CREATE OR REPLACE FUNCTION api_admin_upsert_card_template(
    p_id bigint,
    p_name text,
    p_description text,
    p_img_link text,
    p_mechanics jsonb
) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    card jsonb;
    mechanics_result jsonb;
    mechanic_ids bigint[];
    mechanic_count integer;
BEGIN
    IF p_name IS NULL OR length(btrim(p_name)) NOT BETWEEN 1 AND 128
       OR p_description IS NULL OR length(p_description) > 4000
       OR p_img_link IS NULL OR length(btrim(p_img_link)) NOT BETWEEN 1 AND 512 THEN
        RETURN jsonb_build_object('error', 'invalid_card');
    END IF;
    IF p_mechanics IS NULL OR jsonb_typeof(p_mechanics) <> 'array' THEN
        RETURN jsonb_build_object('error', 'invalid_mechanics');
    END IF;
    IF jsonb_array_length(p_mechanics) > 32 THEN
        RETURN jsonb_build_object('error', 'invalid_mechanics');
    END IF;

    SELECT count(*), COALESCE(array_agg(DISTINCT value::bigint), ARRAY[]::bigint[])
      INTO mechanic_count, mechanic_ids
      FROM jsonb_array_elements_text(p_mechanics) AS item(value)
     WHERE value ~ '^[0-9]+$';
    IF mechanic_count <> jsonb_array_length(p_mechanics)
       OR cardinality(mechanic_ids) <> mechanic_count
       OR EXISTS (SELECT 1 FROM unnest(mechanic_ids) AS u(id)
                   WHERE NOT EXISTS (SELECT 1 FROM mechanics m WHERE m.id_mechanic = u.id)) THEN
        RETURN jsonb_build_object('error', 'invalid_mechanics');
    END IF;
    card := sp_upsert_card_template(p_id, btrim(p_name), p_description, p_img_link);
    mechanics_result := sp_set_card_mechanics((card->>'id')::bigint, mechanic_ids);
    RETURN card || jsonb_build_object('mechanics', mechanics_result->'mechanics');
EXCEPTION
    WHEN invalid_text_representation OR numeric_value_out_of_range THEN
        RETURN jsonb_build_object('error', 'invalid_mechanics');
    WHEN unique_violation THEN
        RETURN jsonb_build_object('error', 'duplicate_img_link');
END $$;

CREATE OR REPLACE FUNCTION api_admin_patch_card_template(
    p_id bigint,
    p_name text DEFAULT NULL,
    p_description text DEFAULT NULL,
    p_img_link text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    current_card card_templates%ROWTYPE;
BEGIN
    SELECT * INTO current_card FROM card_templates WHERE id_card_template = p_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'not_found');
    END IF;
    IF p_name IS NULL AND p_description IS NULL AND p_img_link IS NULL THEN
        RETURN jsonb_build_object('error', 'invalid_card');
    END IF;
    IF (p_name IS NOT NULL AND length(btrim(p_name)) NOT BETWEEN 1 AND 128)
       OR (p_description IS NOT NULL AND length(p_description) > 4000)
       OR (p_img_link IS NOT NULL AND length(btrim(p_img_link)) NOT BETWEEN 1 AND 512) THEN
        RETURN jsonb_build_object('error', 'invalid_card');
    END IF;
    -- Only the supplied fields change. Existing mechanics are kept as-is even
    -- when they belong to legacy cards; mechanics have their own endpoint.
    RETURN sp_upsert_card_template(
        p_id,
        COALESCE(btrim(p_name), current_card.card_name),
        COALESCE(p_description, current_card.card_description),
        COALESCE(btrim(p_img_link), current_card.img_link));
EXCEPTION
    WHEN unique_violation THEN
        RETURN jsonb_build_object('error', 'duplicate_img_link');
END $$;

CREATE OR REPLACE FUNCTION api_admin_set_card_mechanics(
    p_id bigint,
    p_mechanics jsonb
) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    current_card card_templates%ROWTYPE;
    saved jsonb;
BEGIN
    SELECT * INTO current_card FROM card_templates WHERE id_card_template = p_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'not_found');
    END IF;
    saved := api_admin_upsert_card_template(
        p_id, current_card.card_name, current_card.card_description,
        current_card.img_link, p_mechanics);
    IF saved ? 'error' THEN
        RETURN saved;
    END IF;
    RETURN jsonb_build_object('id', p_id, 'mechanics', saved->'mechanics');
END $$;

CREATE OR REPLACE FUNCTION api_admin_add_cards(
    p_game_id bigint,
    p_template_id bigint,
    p_count integer
) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE g games%ROWTYPE;
BEGIN
    IF p_count IS NULL OR p_count NOT BETWEEN 1 AND 1000 THEN
        RETURN jsonb_build_object('error', 'invalid_count');
    END IF;
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'not_found');
    END IF;
    IF g.move_status THEN
        RETURN jsonb_build_object('error', 'game_started');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM card_templates WHERE id_card_template = p_template_id) THEN
        RETURN jsonb_build_object('error', 'template_not_found');
    END IF;
    RETURN sp_add_cards_to_game(p_game_id, p_template_id, p_count);
END $$;

-- Source: db/26_game_turn_timeout.sql
-- Game history, turn clocks and timeout adjudication. Schema is defined in init.sql.

CREATE OR REPLACE FUNCTION _api_track_new_game_time()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.move_status AND NEW.started_at IS NULL THEN
        NEW.started_at := clock_timestamp();
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE TRIGGER tr_game_history_insert
BEFORE INSERT ON games
FOR EACH ROW EXECUTE FUNCTION _api_track_new_game_time();

CREATE OR REPLACE FUNCTION _api_initialize_game_turn_clock()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    first_player bigint;
    current_turn bigint;
    started_at timestamptz := clock_timestamp();
BEGIN
    IF OLD.move_status OR NOT NEW.move_status THEN RETURN NEW; END IF;

    UPDATE games
       SET started_at = COALESCE(games.started_at, clock_timestamp())
     WHERE id_game = NEW.id_game;

    SELECT id_player INTO first_player
    FROM players WHERE id_game = NEW.id_game ORDER BY move_order LIMIT 1;
    IF first_player IS NULL THEN RETURN NEW; END IF;

    SELECT count(*) + 1 INTO current_turn
    FROM moves m JOIN players p USING (id_player)
    WHERE p.id_game = NEW.id_game;

    INSERT INTO game_turn_action_state
        (id_game, id_player, turn_number, actions_used, turn_started_at)
    VALUES (NEW.id_game, first_player, current_turn, 0, started_at)
    ON CONFLICT (id_game) DO UPDATE
       SET id_player = EXCLUDED.id_player,
           turn_number = EXCLUDED.turn_number,
           actions_used = 0,
           turn_started_at = EXCLUDED.turn_started_at;
    RETURN NEW;
END $$;

CREATE OR REPLACE TRIGGER tr_game_turn_clock_start
AFTER UPDATE OF move_status ON games
FOR EACH ROW EXECUTE FUNCTION _api_initialize_game_turn_clock();

CREATE OR REPLACE FUNCTION _api_player_disqualified(p_game_id bigint, p_player_id bigint)
RETURNS boolean LANGUAGE sql STABLE AS $$
    SELECT EXISTS (
        SELECT 1 FROM players
        WHERE id_game = p_game_id AND id_player = p_player_id
          AND disqualified_at IS NOT NULL
    )
$$;

CREATE OR REPLACE FUNCTION _api_active_player_count(p_game_id bigint)
RETURNS integer LANGUAGE sql STABLE AS $$
    SELECT count(*)::integer
    FROM players p
    WHERE p.id_game = p_game_id
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
$$;

CREATE OR REPLACE FUNCTION _api_next_active_player(p_game_id bigint, p_after_player bigint)
RETURNS bigint LANGUAGE plpgsql STABLE AS $$
DECLARE
    after_order integer;
    next_player bigint;
BEGIN
    SELECT move_order INTO after_order
    FROM players WHERE id_game = p_game_id AND id_player = p_after_player;

    SELECT p.id_player INTO next_player
    FROM players p
    WHERE p.id_game = p_game_id
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
      AND p.move_order > COALESCE(after_order, -2147483648)
    ORDER BY p.move_order
    LIMIT 1;

    IF next_player IS NULL THEN
        SELECT p.id_player INTO next_player
        FROM players p
        WHERE p.id_game = p_game_id
          AND NOT _api_player_disqualified(p_game_id, p.id_player)
        ORDER BY p.move_order
        LIMIT 1;
    END IF;
    RETURN next_player;
END $$;

CREATE OR REPLACE FUNCTION api_winner(p_game_id bigint)
RETURNS bigint LANGUAGE plpgsql STABLE AS $$
DECLARE
    game_started boolean;
    winner_id bigint;
    active_count integer;
BEGIN
    SELECT move_status INTO game_started FROM games WHERE id_game = p_game_id;
    IF NOT FOUND OR NOT game_started THEN RETURN NULL; END IF;

    SELECT g.winner_id INTO winner_id
    FROM games g
    WHERE g.id_game = p_game_id;
    IF winner_id IS NOT NULL THEN RETURN winner_id; END IF;
    -- Resolve the entire effect chain before checking victory.
    IF EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game = p_game_id) THEN RETURN NULL; END IF;

    SELECT p.id_player INTO winner_id
    FROM players p
    JOIN player_cards pc USING (id_player)
    JOIN cards c USING (id_card)
    JOIN template_mechanics tm USING (id_card_template)
    JOIN mechanics m USING (id_mechanic)
    WHERE p.id_game = p_game_id
      AND pc.is_public
      AND m.mechanic_name = 'COUNT_AS_UNICORN'
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
    GROUP BY p.id_player, p.move_order
    HAVING count(*) >= 7
    ORDER BY p.move_order
    LIMIT 1;
    IF winner_id IS NOT NULL THEN RETURN winner_id; END IF;

    SELECT count(*)::integer, min(p.id_player)
      INTO active_count, winner_id
    FROM players p
    WHERE p.id_game = p_game_id
      AND NOT _api_player_disqualified(p_game_id, p.id_player);
    IF active_count = 1 THEN RETURN winner_id; END IF;
    RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION _api_mark_game_finished(p_game_id bigint)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    winning_player bigint;
BEGIN
    winning_player := api_winner(p_game_id);
    IF winning_player IS NULL THEN RETURN; END IF;
    UPDATE games
       SET winner_id = COALESCE(games.winner_id, winning_player),
           finished_at = CASE
               WHEN games.winner_id IS NULL
               THEN COALESCE(games.finished_at, clock_timestamp())
               ELSE games.finished_at
           END
     WHERE id_game = p_game_id;
    UPDATE game_turn_action_state
       SET turn_started_at = NULL
     WHERE id_game = p_game_id;
END $$;

CREATE OR REPLACE FUNCTION _api_record_game_winner()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    game_id bigint;
BEGIN
    IF TG_OP = 'DELETE' THEN
        SELECT id_game INTO game_id FROM cards WHERE id_card = OLD.id_card;
    ELSE
        SELECT id_game INTO game_id FROM cards WHERE id_card = NEW.id_card;
    END IF;
    IF game_id IS NOT NULL THEN PERFORM _api_mark_game_finished(game_id); END IF;
    RETURN NULL;
END $$;

CREATE OR REPLACE TRIGGER tr_game_record_winner
AFTER INSERT OR UPDATE OR DELETE ON player_cards
FOR EACH ROW EXECUTE FUNCTION _api_record_game_winner();

CREATE OR REPLACE FUNCTION _api_finish_game_turn(
    p_game_id bigint, p_player_id bigint, p_turn bigint
) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    next_player bigint;
BEGIN
    PERFORM sp_record_move(p_player_id);
    next_player := _api_next_active_player(p_game_id, p_player_id);
    IF next_player IS NULL THEN RETURN; END IF;

    PERFORM sp_draw(p_game_id, next_player);
    INSERT INTO game_turn_action_state
        (id_game, id_player, turn_number, actions_used, turn_started_at)
    VALUES (p_game_id, next_player, p_turn + 1, 0, clock_timestamp())
    ON CONFLICT (id_game) DO UPDATE
       SET id_player = EXCLUDED.id_player,
           turn_number = EXCLUDED.turn_number,
           actions_used = 0,
           turn_started_at = EXCLUDED.turn_started_at;
END $$;

CREATE OR REPLACE FUNCTION _api_apply_game_timeout(
    p_game_id bigint, p_as_of timestamptz DEFAULT clock_timestamp()
)
RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE
    current_turn_state game_turn_action_state%ROWTYPE;
    current_order integer;
    next_player bigint;
    active_count integer;
    card_id bigint;
    inserted_rows integer;
BEGIN
    SELECT s.* INTO current_turn_state
    FROM game_turn_action_state s
    WHERE s.id_game = p_game_id
    FOR UPDATE;
    IF NOT FOUND OR current_turn_state.turn_started_at IS NULL
       OR current_turn_state.turn_started_at > p_as_of - interval '5 minutes' THEN
        RETURN FALSE;
    END IF;

    IF api_winner(p_game_id) IS NOT NULL THEN
        PERFORM _api_mark_game_finished(p_game_id);
        RETURN FALSE;
    END IF;
    IF _api_player_disqualified(p_game_id, current_turn_state.id_player) THEN
        RETURN FALSE;
    END IF;

    UPDATE players
       SET disqualified_at = clock_timestamp(), disqualification_reason = 'turn_timeout'
     WHERE id_game = p_game_id AND id_player = current_turn_state.id_player
       AND disqualified_at IS NULL;
    GET DIAGNOSTICS inserted_rows = ROW_COUNT;
    IF inserted_rows = 0 THEN RETURN FALSE; END IF;

    SELECT move_order INTO current_order
    FROM players
    WHERE id_game = p_game_id AND id_player = current_turn_state.id_player;
    FOR card_id IN
        SELECT id_card FROM player_cards WHERE id_player = current_turn_state.id_player
    LOOP
        PERFORM sp_move_card(NULL, card_id, 'discard');
    END LOOP;

    active_count := _api_active_player_count(p_game_id);
    IF active_count < 1 THEN
        UPDATE game_turn_action_state
           SET turn_started_at = NULL,
               turn_number = turn_number + 1,
               actions_used = 0
         WHERE id_game = p_game_id;
        UPDATE games
           SET finished_at = COALESCE(finished_at, clock_timestamp())
         WHERE id_game = p_game_id;
        RETURN TRUE;
    END IF;

    IF active_count = 1 THEN
        SELECT p.id_player INTO next_player
        FROM players p
        WHERE p.id_game = p_game_id
          AND NOT _api_player_disqualified(p_game_id, p.id_player)
        ORDER BY p.move_order LIMIT 1;
        UPDATE game_turn_action_state
           SET id_player = next_player,
               turn_number = turn_number + 1,
               actions_used = 0,
               turn_started_at = NULL
         WHERE id_game = p_game_id;
        PERFORM _api_mark_game_finished(p_game_id);
        RETURN TRUE;
    END IF;

    SELECT p.id_player INTO next_player
    FROM players p
    WHERE p.id_game = p_game_id
      AND p.move_order > current_order
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
    ORDER BY p.move_order LIMIT 1;
    IF next_player IS NULL THEN
        SELECT p.id_player INTO next_player
        FROM players p
        WHERE p.id_game = p_game_id
          AND NOT _api_player_disqualified(p_game_id, p.id_player)
        ORDER BY p.move_order LIMIT 1;
    END IF;
    IF next_player IS NULL THEN RETURN TRUE; END IF;

    -- Use the normal turn transition for skipped turns and start triggers.
    PERFORM _game_advance_turn(p_game_id,current_turn_state.id_player,current_turn_state.turn_number);
    RETURN TRUE;
END $$;

CREATE OR REPLACE FUNCTION api_process_game_timeouts(p_game_id bigint DEFAULT NULL)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
    game_id bigint;
    processed integer := 0;
BEGIN
    IF p_game_id IS NOT NULL THEN
        PERFORM 1 FROM games g WHERE g.id_game = p_game_id FOR UPDATE SKIP LOCKED;
        IF NOT FOUND THEN RETURN 0; END IF;
        IF _api_apply_game_timeout(p_game_id) THEN RETURN 1; END IF;
        RETURN 0;
    END IF;

    FOR game_id IN
        SELECT g.id_game
        FROM games g
        JOIN game_turn_action_state s ON s.id_game = g.id_game
        WHERE g.move_status
          AND s.turn_started_at <= clock_timestamp() - interval '5 minutes'
          AND api_winner(g.id_game) IS NULL
        ORDER BY g.id_game
        FOR UPDATE OF g SKIP LOCKED
    LOOP
        IF _api_apply_game_timeout(game_id) THEN processed := processed + 1; END IF;
    END LOOP;
    RETURN processed;
END $$;

-- Return only changed game IDs for the Reactive SQL background job.
-- Limit each transaction and skip games currently locked by player requests.
CREATE OR REPLACE FUNCTION api_process_due_game_timeouts()
RETURNS TABLE (game_id bigint) LANGUAGE plpgsql AS $$
DECLARE
    due_game_id bigint;
BEGIN
    FOR due_game_id IN
        SELECT g.id_game
        FROM games g
        JOIN game_turn_action_state s ON s.id_game = g.id_game
        WHERE g.move_status
          AND s.turn_started_at <= clock_timestamp() - interval '5 minutes'
          AND api_winner(g.id_game) IS NULL
        ORDER BY g.id_game
        LIMIT 25
        FOR UPDATE OF g SKIP LOCKED
    LOOP
        IF api_process_game_timeouts(due_game_id) > 0 THEN
            game_id := due_game_id;
            RETURN NEXT;
        END IF;
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION api_game_event(
    p_user_id uuid, p_game_id bigint, p_action text, p_turn bigint,
    p_card_id bigint DEFAULT NULL, p_target_id bigint DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    g games%ROWTYPE;
    turn_state game_turn_action_state%ROWTYPE;
    player_id bigint;
    current_player bigint;
    current_turn bigint;
    card_template bigint;
    target_owner bigint;
    hand_size integer;
    actions_used integer;
    actions_allowed integer;
    expired_player bigint;
    adjudication_time timestamptz;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    adjudication_time := clock_timestamp();
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    SELECT id_player INTO player_id
    FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF player_id IS NULL THEN RETURN jsonb_build_object('error', 'forbidden'); END IF;
    IF NOT g.move_status THEN RETURN jsonb_build_object('error', 'game_not_started'); END IF;

    SELECT * INTO turn_state
    FROM game_turn_action_state WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'turn_state_missing'); END IF;
    current_player := turn_state.id_player;
    current_turn := turn_state.turn_number;

    IF turn_state.turn_started_at IS NOT NULL
       AND turn_state.turn_started_at <= adjudication_time - interval '5 minutes' THEN
        expired_player := current_player;
        IF _api_apply_game_timeout(p_game_id, adjudication_time) THEN
            IF expired_player = player_id THEN
                RETURN jsonb_build_object('error', 'turn_expired');
            END IF;
            RETURN jsonb_build_object('error', 'stale_turn');
        END IF;
    END IF;

    IF _api_player_disqualified(p_game_id, player_id) THEN
        RETURN jsonb_build_object('error', 'disqualified');
    END IF;
    IF api_winner(p_game_id) IS NOT NULL THEN
        PERFORM _api_mark_game_finished(p_game_id);
        RETURN jsonb_build_object('error', 'game_finished');
    END IF;
    IF p_turn IS DISTINCT FROM current_turn THEN
        RETURN jsonb_build_object('error', 'stale_turn');
    END IF;
    IF player_id <> current_player THEN
        RETURN jsonb_build_object('error', 'not_your_turn');
    END IF;

    actions_used := turn_state.actions_used;
    actions_allowed := _api_game_action_limit(player_id);

    IF p_action = 'end' THEN
        IF (SELECT count(*) FROM player_cards
            WHERE id_player = player_id AND NOT is_public) > 7 THEN
            RETURN jsonb_build_object('error', 'hand_limit');
        END IF;
        PERFORM _api_finish_game_turn(p_game_id, player_id, current_turn);
        RETURN '{}'::jsonb;
    END IF;
    IF p_action IS NULL OR p_action NOT IN ('play', 'discard') THEN
        RETURN jsonb_build_object('error', 'invalid_action');
    END IF;
    IF p_action = 'play' AND actions_used >= actions_allowed THEN
        RETURN jsonb_build_object('error', 'action_limit');
    END IF;

    SELECT c.id_card_template INTO card_template
    FROM cards c JOIN player_cards pc USING (id_card)
    WHERE c.id_game = p_game_id AND c.id_card = p_card_id
      AND pc.id_player = player_id AND NOT pc.is_public;
    IF card_template IS NULL THEN
        RETURN jsonb_build_object('error', 'card_not_in_hand');
    END IF;

    IF p_action = 'discard' THEN
        SELECT count(*) INTO hand_size
        FROM player_cards WHERE id_player = player_id AND NOT is_public;
        IF hand_size <= 7 THEN RETURN jsonb_build_object('error', 'invalid_action'); END IF;
        PERFORM sp_move_card(NULL, p_card_id, 'discard');
        SELECT count(*) INTO hand_size
        FROM player_cards WHERE id_player = player_id AND NOT is_public;
        IF actions_used >= actions_allowed AND hand_size <= 7
           AND api_winner(p_game_id) IS NULL THEN
            PERFORM _api_finish_game_turn(p_game_id, player_id, current_turn);
        END IF;
        RETURN '{}'::jsonb;
    END IF;

    IF p_target_id IS NULL AND EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
        WHERE tm.id_card_template = card_template AND m.mechanic_name = 'STEAL_FROM_STABLE'
    ) AND EXISTS (
        SELECT 1 FROM player_cards pc JOIN players p USING (id_player)
        WHERE p.id_game = p_game_id AND p.id_player <> player_id AND pc.is_public
          AND NOT _api_player_disqualified(p_game_id, p.id_player)
          AND NOT EXISTS (
              SELECT 1 FROM player_cards p2 JOIN cards c2 USING (id_card)
              JOIN template_mechanics tm2 USING (id_card_template)
              JOIN mechanics m2 USING (id_mechanic)
              WHERE p2.id_player = p.id_player AND p2.is_public
                AND m2.mechanic_name = 'PROTECT_STABLE'
          )
    ) THEN
        RETURN jsonb_build_object('error', 'target_required');
    END IF;

    IF p_target_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
        WHERE tm.id_card_template = card_template AND m.mechanic_name = 'STEAL_FROM_STABLE'
    ) THEN
        SELECT pc.id_player INTO target_owner
        FROM player_cards pc JOIN players p USING (id_player)
        WHERE pc.id_card = p_target_id AND pc.is_public AND p.id_game = p_game_id
          AND p.id_player <> player_id
          AND NOT _api_player_disqualified(p_game_id, p.id_player);
        IF target_owner IS NULL THEN
            RETURN jsonb_build_object('error', 'invalid_target');
        END IF;
        IF EXISTS (
            SELECT 1 FROM player_cards pc JOIN cards c USING (id_card)
            JOIN template_mechanics tm USING (id_card_template)
            JOIN mechanics m USING (id_mechanic)
            WHERE pc.id_player = target_owner AND pc.is_public
              AND m.mechanic_name = 'PROTECT_STABLE'
        ) THEN
            RETURN jsonb_build_object('error', 'stable_protected');
        END IF;
    END IF;

    IF EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
        WHERE tm.id_card_template = card_template
          AND m.mechanic_name IN ('COUNT_AS_UNICORN', 'PROTECT_STABLE', 'EXTRA_ACTION')
    ) THEN
        PERFORM sp_move_card(player_id, p_card_id, 'stable');
    ELSE
        PERFORM sp_move_card(NULL, p_card_id, 'discard');
    END IF;

    IF EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
        WHERE tm.id_card_template = card_template AND m.mechanic_name = 'DRAW_FROM_DECK'
    ) THEN
        PERFORM sp_draw(p_game_id, player_id);
    END IF;
    IF target_owner IS NOT NULL THEN
        PERFORM sp_move_card(player_id, p_target_id, 'stable');
    END IF;

    UPDATE game_turn_action_state
       SET actions_used = game_turn_action_state.actions_used + 1
     WHERE id_game = p_game_id
     RETURNING game_turn_action_state.actions_used INTO actions_used;
    actions_allowed := _api_game_action_limit(player_id);
    SELECT count(*) INTO hand_size
    FROM player_cards WHERE id_player = player_id AND NOT is_public;

    PERFORM _api_mark_game_finished(p_game_id);
    IF api_winner(p_game_id) IS NULL
       AND actions_used >= actions_allowed AND hand_size <= 7 THEN
        PERFORM _api_finish_game_turn(p_game_id, player_id, current_turn);
    END IF;
    RETURN '{}'::jsonb;
END $$;

CREATE OR REPLACE FUNCTION _api_base_game_state(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE
    player_id bigint;
    current_player bigint;
    current_turn bigint;
    current_turn_started timestamptz;
    player_count integer;
    state jsonb;
    player_rows jsonb := '[]'::jsonb;
    playable jsonb := '[]'::jsonb;
    started boolean;
    actions_used integer := 0;
    actions_allowed integer := 1;
    actions_remaining integer := 1;
BEGIN
    SELECT move_status INTO started FROM games WHERE id_game = p_game_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    SELECT id_player INTO player_id
    FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF player_id IS NULL THEN RETURN jsonb_build_object('error', 'forbidden'); END IF;

    SELECT s.turn_number, s.id_player, s.actions_used, s.turn_started_at
      INTO current_turn, current_player, actions_used, current_turn_started
    FROM game_turn_action_state s WHERE s.id_game = p_game_id;
    IF NOT FOUND THEN
        actions_used := 0;
        current_turn_started := NULL;
        SELECT count(*) + 1 INTO current_turn
        FROM moves m JOIN players p USING (id_player)
        WHERE p.id_game = p_game_id;
        SELECT count(*) INTO player_count FROM players WHERE id_game = p_game_id;
        IF player_count > 0 THEN
            SELECT id_player INTO current_player
            FROM players WHERE id_game = p_game_id
            ORDER BY move_order OFFSET ((current_turn - 1) % player_count) LIMIT 1;
        END IF;
    END IF;

    actions_allowed := _api_game_action_limit(current_player);
    actions_remaining := GREATEST(actions_allowed - actions_used, 0);
    IF started AND player_id = current_player AND actions_remaining > 0
       AND NOT _api_player_disqualified(p_game_id, player_id)
       AND api_winner(p_game_id) IS NULL THEN
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'card_id', c.id_card,
            'needs_target', EXISTS (
                SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
                WHERE tm.id_card_template = c.id_card_template
                  AND m.mechanic_name = 'STEAL_FROM_STABLE'
            ),
            'targets', CASE WHEN EXISTS (
                SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
                WHERE tm.id_card_template = c.id_card_template
                  AND m.mechanic_name = 'STEAL_FROM_STABLE'
            ) THEN COALESCE((
                SELECT jsonb_agg(jsonb_build_object('id', target.id_card, 'label', t.card_name))
                FROM player_cards target
                JOIN players owner USING (id_player)
                JOIN cards tc USING (id_card)
                JOIN card_templates t USING (id_card_template)
                WHERE owner.id_game = p_game_id AND owner.id_player <> player_id
                  AND target.is_public
                  AND NOT _api_player_disqualified(p_game_id, owner.id_player)
                  AND NOT EXISTS (
                      SELECT 1 FROM player_cards pc2 JOIN cards c2 USING (id_card)
                      JOIN template_mechanics tm2 USING (id_card_template)
                      JOIN mechanics m2 USING (id_mechanic)
                      WHERE pc2.id_player = owner.id_player AND pc2.is_public
                        AND m2.mechanic_name = 'PROTECT_STABLE'
                  )
            ), '[]'::jsonb) ELSE '[]'::jsonb END
        ) ORDER BY c.id_card), '[]'::jsonb)
        INTO playable
        FROM player_cards pc JOIN cards c USING (id_card)
        WHERE pc.id_player = player_id AND NOT pc.is_public;
    END IF;

    state := fn_get_game_state(p_game_id, player_id);
    SELECT COALESCE(jsonb_agg(
        item.player || jsonb_build_object(
            'disqualified', _api_player_disqualified(p_game_id, (item.player->>'id_player')::bigint),
            'disqualification_reason', (SELECT disqualification_reason FROM players
                WHERE id_player = (item.player->>'id_player')::bigint)
        ) ORDER BY (item.player->>'move_order')::integer
    ), '[]'::jsonb)
    INTO player_rows
    FROM jsonb_array_elements(state->'players') AS item(player);

    RETURN state || jsonb_build_object(
        'players', player_rows,
        'needs_password', EXISTS (SELECT 1 FROM passwords WHERE id_game = p_game_id),
        'turn', current_turn,
        'your_turn', started AND player_id = current_player
            AND NOT _api_player_disqualified(p_game_id, player_id)
            AND api_winner(p_game_id) IS NULL,
        'self_disqualified', _api_player_disqualified(p_game_id, player_id),
        'self_player_id', player_id,
        'current_player_id', current_player,
        'winner_id', api_winner(p_game_id),
        'turn_deadline_at', CASE
            WHEN started AND current_turn_started IS NOT NULL AND api_winner(p_game_id) IS NULL
            THEN current_turn_started + interval '5 minutes'
            ELSE NULL
        END,
        'available', playable,
        'actions_used', actions_used,
        'actions_allowed', actions_allowed,
        'actions_remaining', actions_remaining
    );
END $$;

-- Source: db/27_profile_games.sql
CREATE OR REPLACE FUNCTION fn_get_profile_games(p_user_id uuid)
RETURNS jsonb LANGUAGE sql STABLE AS $$
    WITH memberships AS (
        SELECT p.id_player,
               p.id_game,
               g.move_status,
               g.number_of_players,
               api_winner(g.id_game) AS winner_id,
               g.created_at,
               g.started_at,
               g.finished_at,
               p.disqualified_at, p.disqualification_reason
        FROM players p
        JOIN games g ON g.id_game = p.id_game
        WHERE p.user_id = p_user_id
    ), active_games AS (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'id', m.id_game,
            'name', 'Партия #' || m.id_game,
            'status', CASE WHEN m.move_status THEN 'playing' ELSE 'waiting' END,
            'started', m.move_status,
            'occupied', (SELECT count(*) FROM players p WHERE p.id_game = m.id_game),
            'seats', m.number_of_players,
            'created_at', m.created_at,
            'started_at', m.started_at
        ) ORDER BY m.id_game DESC), '[]'::jsonb) AS games
        FROM memberships m
        WHERE m.disqualified_at IS NULL
          AND m.winner_id IS NULL
    ), completed_games AS (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'id', m.id_game,
            'name', 'Партия #' || m.id_game,
            'result', CASE
                WHEN m.disqualification_reason = 'left' THEN 'left'
                WHEN m.disqualified_at IS NOT NULL THEN 'disqualified'
                WHEN m.winner_id = m.id_player THEN 'win'
                ELSE 'loss'
            END,
            'status', CASE WHEN m.winner_id IS NULL THEN 'playing' ELSE 'completed' END,
            'started_at', m.started_at,
            'disqualified_at', m.disqualified_at,
            'finished_at', m.finished_at
        ) ORDER BY COALESCE(m.disqualified_at, m.finished_at, m.started_at) DESC NULLS LAST,
                   m.id_game DESC), '[]'::jsonb) AS games
        FROM memberships m
        WHERE m.disqualified_at IS NOT NULL
           OR m.winner_id IS NOT NULL
    )
    SELECT jsonb_build_object(
        'active', active_games.games,
        'completed', completed_games.games
    )
    FROM active_games CROSS JOIN completed_games
$$;

-- Source: db/28_game_mechanics.sql
-- Rules engine. All mutations run under the game row lock in api_game_event.
CREATE OR REPLACE FUNCTION _game_log(g bigint, msg text) RETURNS void
LANGUAGE sql AS $$ INSERT INTO game_effect_log(id_game, message) VALUES (g, msg) $$;

CREATE OR REPLACE FUNCTION _game_ensure_deck(g bigint) RETURNS void
LANGUAGE sql AS $$
    INSERT INTO game_deck_order(id_card, id_game, position)
    SELECT c.id_card, g, COALESCE((SELECT max(position) FROM game_deck_order WHERE id_game = g), 0)
           + row_number() OVER (ORDER BY c.id_card)
    FROM cards c
    WHERE c.id_game = g
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM game_deck_order o WHERE o.id_card = c.id_card)
    ON CONFLICT DO NOTHING
$$;

CREATE OR REPLACE FUNCTION _game_shuffle_deck(g bigint) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM game_deck_order WHERE id_game = g;
    INSERT INTO game_deck_order(id_card, id_game, position)
    SELECT c.id_card, g, row_number() OVER (ORDER BY random())
    FROM cards c WHERE c.id_game = g
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card);
END $$;

CREATE OR REPLACE FUNCTION sp_move_card(p_id_player bigint, p_id_card bigint, p_zone text)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE g bigint;
BEGIN
    SELECT id_game INTO g FROM cards WHERE id_card = p_id_card;
    IF g IS NULL THEN RAISE EXCEPTION 'card not found'; END IF;
    IF p_zone NOT IN ('hand','stable','deck','discard') THEN RAISE EXCEPTION 'invalid zone'; END IF;
    IF p_zone IN ('hand','stable') AND NOT EXISTS (
        SELECT 1 FROM players WHERE id_player = p_id_player AND id_game = g
    ) THEN RAISE EXCEPTION 'invalid player'; END IF;
    DELETE FROM player_cards WHERE id_card = p_id_card;
    DELETE FROM discard WHERE id_card = p_id_card;
    DELETE FROM game_deck_order WHERE id_card = p_id_card;
    IF p_zone IN ('hand','stable') THEN
        INSERT INTO player_cards(id_player,id_card,is_public) VALUES (p_id_player,p_id_card,p_zone = 'stable');
    ELSIF p_zone = 'discard' THEN
        INSERT INTO discard(id_card,position) VALUES (p_id_card, COALESCE((SELECT max(position) FROM discard),0)+1);
    ELSE
        INSERT INTO game_deck_order(id_card,id_game,position)
        VALUES (p_id_card,g,COALESCE((SELECT max(position) FROM game_deck_order WHERE id_game = g),0)+1);
    END IF;
END $$;

CREATE OR REPLACE FUNCTION sp_draw(p_id_game bigint, p_id_player bigint)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE picked bigint;
BEGIN
    PERFORM _game_ensure_deck(p_id_game);
    SELECT id_card INTO picked FROM game_deck_order WHERE id_game = p_id_game ORDER BY position, id_card LIMIT 1;
    IF picked IS NOT NULL THEN PERFORM sp_move_card(p_id_player,picked,'hand'); END IF;
    RETURN picked;
END $$;

CREATE OR REPLACE FUNCTION _game_program(card bigint) RETURNS jsonb
LANGUAGE sql STABLE AS $$
    SELECT _template_effect_program(c.id_card_template) FROM cards c WHERE c.id_card = card
$$;

CREATE OR REPLACE FUNCTION _game_trigger_jobs(card bigint, owner_id bigint, event_code text)
RETURNS jsonb LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'actor',owner_id,'source',card,'effect',e->'effect') ORDER BY ord),'[]'::jsonb)
    FROM jsonb_array_elements(_game_program(card)) WITH ORDINALITY AS x(e,ord)
    WHERE e->>'code' = event_code AND e ? 'effect'
$$;

CREATE OR REPLACE FUNCTION _game_group_jobs(jobs jsonb, owner_id bigint) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN jsonb_array_length(jobs) > 1
        THEN jsonb_build_array(jsonb_build_object('actor',owner_id,'order',jobs))
        ELSE jobs END
$$;

-- Simultaneous events resolve in seating order, starting with the active player.
CREATE OR REPLACE FUNCTION _game_order_owners(g bigint, jobs jsonb) RETURNS jsonb
LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(j ORDER BY
        CASE WHEN p.move_order >= active.move_order THEN 0 ELSE 1 END,
        p.move_order, ord),'[]'::jsonb)
    FROM jsonb_array_elements(jobs) WITH ORDINALITY AS x(j,ord)
    JOIN players p ON p.id_player = (j->>'actor')::bigint
    JOIN game_turn_action_state ts ON ts.id_game = g
    JOIN players active ON active.id_player = ts.id_player
$$;

-- Moving a card emits leave and enter events for the respective controllers.
CREATE OR REPLACE FUNCTION _game_recipient(g bigint, actor bigint, effect jsonb)
RETURNS bigint LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN effect->>'recipient' = 'next' THEN _api_next_active_player(g,actor) ELSE actor END
$$;

CREATE OR REPLACE FUNCTION _game_move(card bigint, recipient bigint, zone text, deck_position text DEFAULT 'bottom')
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE old_owner bigint; new_owner bigint; g bigint; jobs jsonb := '[]'; part jsonb; boundary bigint;
BEGIN
    SELECT id_game INTO g FROM cards WHERE id_card = card;
    SELECT id_player INTO old_owner FROM player_cards WHERE id_card = card AND is_public;
    PERFORM sp_move_card(recipient,card,zone);
    IF zone = 'deck' AND deck_position = 'top' THEN
        UPDATE game_deck_order SET position = COALESCE(
            (SELECT min(position) FROM game_deck_order WHERE id_game = g AND id_card <> card), 0) - 1
        WHERE id_card = card;
    ELSIF zone = 'deck' AND deck_position ~ '^[1-9][0-9]{0,5}$' THEN
        SELECT position INTO boundary FROM game_deck_order
        WHERE id_game = g AND id_card <> card ORDER BY position,id_card
        OFFSET (deck_position::integer - 1) LIMIT 1;
        IF boundary IS NOT NULL THEN
            UPDATE game_deck_order SET position = position + 1
            WHERE id_game = g AND id_card <> card AND position >= boundary;
            UPDATE game_deck_order SET position = boundary WHERE id_card = card;
        END IF;
    END IF;
    IF zone = 'stable' THEN new_owner := recipient; END IF;
    IF old_owner IS DISTINCT FROM new_owner THEN
        IF old_owner IS NOT NULL THEN
            part := _game_trigger_jobs(card,old_owner,'TRIGGER_ON_LEAVE_STABLE');
            jobs := jobs || _game_group_jobs(part,old_owner);
        END IF;
        IF new_owner IS NOT NULL THEN
            part := _game_trigger_jobs(card,new_owner,'TRIGGER_ON_ENTER_STABLE');
            jobs := jobs || _game_group_jobs(part,new_owner);
        END IF;
    END IF;
    RETURN _game_order_owners(g,jobs);
END $$;

CREATE OR REPLACE FUNCTION _game_candidates(g bigint, actor bigint, effect jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE
    code text := effect->>'code'; zone text := effect->>'zone'; side text := COALESCE(effect->>'side','any');
    next_id bigint := _api_next_active_player(g,actor); result jsonb;
BEGIN
    IF code = 'DISCARD_FROM_HAND' THEN zone := 'hand';
    ELSIF code IN ('SEARCH_IN_DECK') THEN zone := 'deck';
    ELSIF code IN ('SEARCH_IN_DISCARD') THEN zone := 'discard';
    ELSIF code IN ('SACRIFICE_FROM_STABLE','DESTROY_IN_STABLE','STEAL_FROM_STABLE','RETURN_TO_HAND') THEN zone := 'stable';
    END IF;
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',c.id_card,'label',t.card_name,'owner',pc.id_player)
                              ORDER BY t.card_name,c.id_card),'[]'::jsonb)
    INTO result
    FROM _cards_in_zone(g,zone) z(id_card)
    JOIN cards c USING(id_card) JOIN card_templates t USING(id_card_template)
    LEFT JOIN player_cards pc USING(id_card)
    WHERE (zone NOT IN ('hand','stable') OR (
        (side = 'any' OR (side = 'self' AND pc.id_player = actor)
          OR (side = 'next' AND pc.id_player = next_id)
          OR (side = 'opponent' AND pc.id_player <> actor)
          OR (side = 'selected' AND pc.id_player = (effect->>'selected_player')::bigint))
        AND NOT _api_player_disqualified(g,pc.id_player)))
      AND (COALESCE(effect->>'filter','') <> 'unicorn' OR EXISTS (
          SELECT 1 FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
          WHERE tm.id_card_template = c.id_card_template AND m.mechanic_name = 'COUNT_AS_UNICORN'))
      AND (zone <> 'stable' OR pc.id_player = actor OR NOT EXISTS (
          SELECT 1 FROM player_cards shield JOIN cards sc USING(id_card)
          JOIN template_mechanics tm USING(id_card_template) JOIN mechanics m USING(id_mechanic)
          WHERE shield.id_player = pc.id_player AND shield.is_public AND m.mechanic_name = 'PROTECT_STABLE'));
    RETURN result;
END $$;

CREATE OR REPLACE FUNCTION _game_choice_owner(g bigint, actor bigint, effect jsonb)
RETURNS bigint LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN effect->>'code' = 'DISCARD_FROM_HAND' OR effect->>'zone' = 'hand'
        THEN CASE effect->>'side'
            WHEN 'next' THEN _api_next_active_player(g,actor)
            WHEN 'selected' THEN (effect->>'selected_player')::bigint
            ELSE actor END
        ELSE actor END
$$;

-- Only expose player identities here. Hand contents stay with their owner.
CREATE OR REPLACE FUNCTION _game_opponents(g bigint, actor bigint, effect jsonb)
RETURNS jsonb LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',p.id_player,
        'label','Игрок #' || p.id_player) ORDER BY p.move_order),'[]'::jsonb)
    FROM players p
    WHERE p.id_game = g AND p.id_player <> actor AND NOT _api_player_disqualified(g,p.id_player)
      AND (effect->>'code' = 'SKIP_PLAYER_TURN' OR EXISTS (
          SELECT 1 FROM jsonb_array_elements(_game_candidates(g,actor,effect)) c
          WHERE (c->>'owner')::bigint = p.id_player))
$$;

CREATE OR REPLACE FUNCTION _game_turn_jobs(g bigint, owner_id bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE AS $$
DECLARE r record; jobs jsonb := '[]';
BEGIN
    FOR r IN SELECT id_card FROM player_cards WHERE id_player = owner_id AND is_public ORDER BY id_card LOOP
        jobs := jobs || _game_trigger_jobs(r.id_card,owner_id,'TRIGGER_ON_TURN_START');
    END LOOP;
    RETURN _game_group_jobs(jobs,owner_id);
END $$;

CREATE OR REPLACE FUNCTION _game_effect_label(code text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE code
      WHEN 'MOVE_TO_DECK' THEN 'Перемещение в колоду'
      WHEN 'MOVE_TO_HAND' THEN 'Передача в руку'
      WHEN 'MOVE_TO_STABLE' THEN 'Перемещение в стойло'
      WHEN 'MOVE_TO_DISCARD' THEN 'Перемещение в сброс'
      WHEN 'RETURN_TO_HAND' THEN 'Возврат в руку'
      WHEN 'DRAW_FROM_DECK' THEN 'Добор'
      WHEN 'DISCARD_FROM_HAND' THEN 'Сброс с руки'
      WHEN 'SACRIFICE_FROM_STABLE' THEN 'Жертва'
      WHEN 'DESTROY_IN_STABLE' THEN 'Уничтожение'
      WHEN 'STEAL_FROM_STABLE' THEN 'Кража'
      WHEN 'SEARCH_IN_DECK' THEN 'Поиск в колоде'
      WHEN 'SEARCH_IN_DISCARD' THEN 'Поиск в сбросе'
      WHEN 'SHUFFLE_DECK' THEN 'Перемешивание'
      WHEN 'SKIP_PLAYER_TURN' THEN 'Пропуск хода'
      WHEN 'PROTECT_STABLE' THEN 'Защита стойла'
      WHEN 'RESTRICT_CARD_PLAY' THEN 'Запрет розыгрыша'
      WHEN 'TRIGGER_ON_TURN_START' THEN 'Начало хода'
      WHEN 'TRIGGER_ON_ENTER_STABLE' THEN 'Вход в стойло'
      WHEN 'TRIGGER_ON_LEAVE_STABLE' THEN 'Выход из стойла'
      WHEN 'COUNT_AS_UNICORN' THEN 'Единорог'
      WHEN 'EXTRA_ACTION' THEN 'Дополнительное действие'
      ELSE COALESCE(code,'Эффект') END
$$;

CREATE OR REPLACE FUNCTION _game_apply_selected(g bigint, actor bigint, effect jsonb, card bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE code text := effect->>'code'; owner_id bigint; jobs jsonb := '[]';
BEGIN
    SELECT id_player INTO owner_id FROM player_cards WHERE id_card = card AND is_public;
    CASE code
        WHEN 'MOVE_TO_DECK' THEN jobs := _game_move(card,NULL,'deck',COALESCE(effect->>'position','bottom'));
        WHEN 'MOVE_TO_HAND' THEN jobs := _game_move(card,_game_recipient(g,actor,effect),'hand');
        WHEN 'MOVE_TO_STABLE' THEN jobs := _game_move(card,_game_recipient(g,actor,effect),'stable');
        WHEN 'MOVE_TO_DISCARD' THEN jobs := _game_move(card,NULL,'discard');
        WHEN 'RETURN_TO_HAND' THEN jobs := _game_move(card,owner_id,'hand');
        WHEN 'SACRIFICE_FROM_STABLE' THEN jobs := _game_move(card,NULL,'discard');
        WHEN 'DESTROY_IN_STABLE' THEN jobs := _game_move(card,NULL,'discard');
        WHEN 'STEAL_FROM_STABLE' THEN jobs := _game_move(card,actor,'stable');
        WHEN 'DISCARD_FROM_HAND' THEN jobs := _game_move(card,NULL,'discard');
        WHEN 'SEARCH_IN_DECK' THEN jobs := _game_move(card,actor,'hand');
        WHEN 'SEARCH_IN_DISCARD' THEN jobs := _game_move(card,actor,'hand');
        ELSE RAISE EXCEPTION 'unsupported selected effect %', code;
    END CASE;
    IF COALESCE((effect->>'shuffle_after')::boolean,false) THEN PERFORM _game_shuffle_deck(g); END IF;
    -- The log does not reveal the identity of cards from private zones.
    PERFORM _game_log(g,format('Игрок #%s: %s',actor,CASE code
        WHEN 'MOVE_TO_DECK' THEN 'карта перемещена в колоду'
        WHEN 'MOVE_TO_HAND' THEN 'карта передана в руку'
        WHEN 'MOVE_TO_STABLE' THEN 'карта перемещена в стойло'
        WHEN 'MOVE_TO_DISCARD' THEN 'карта отправлена в сброс'
        WHEN 'RETURN_TO_HAND' THEN 'карта возвращена в руку'
        WHEN 'DISCARD_FROM_HAND' THEN 'карта сброшена с руки'
        WHEN 'SACRIFICE_FROM_STABLE' THEN 'карта из своего стойла отправлена в сброс'
        WHEN 'DESTROY_IN_STABLE' THEN 'карта уничтожена'
        WHEN 'STEAL_FROM_STABLE' THEN 'карта украдена'
        WHEN 'SEARCH_IN_DECK' THEN 'карта найдена в колоде'
        WHEN 'SEARCH_IN_DISCARD' THEN 'карта найдена в сбросе'
        ELSE code END));
    RETURN jobs;
END $$;

CREATE OR REPLACE FUNCTION _game_play_blocked(g bigint, actor bigint, card bigint)
RETURNS boolean LANGUAGE sql STABLE AS $$
    SELECT EXISTS (
        SELECT 1 FROM player_cards pc JOIN players p USING(id_player)
        JOIN cards source USING(id_card)
        CROSS JOIN LATERAL jsonb_array_elements(_game_program(source.id_card)) e
        WHERE p.id_game = g AND pc.is_public
          AND CASE WHEN _template_card_category(source.id_card_template) = 'downgrade'
                   THEN pc.id_player = actor ELSE pc.id_player <> actor END
          AND NOT _api_player_disqualified(g,pc.id_player)
          AND e->>'code' = 'RESTRICT_CARD_PLAY'
          AND EXISTS (
              SELECT 1 FROM cards c JOIN template_mechanics tm USING(id_card_template)
              JOIN mechanics m USING(id_mechanic)
              WHERE c.id_card = card AND m.mechanic_name::text = e->>'blocked_code'
          )
    )
$$;

-- A downgrade is placed on an active opponent whose stable is not protected.
CREATE OR REPLACE FUNCTION _game_downgrade_targets(g bigint, actor bigint)
RETURNS jsonb LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',p.id_player,
        'label','Игрок #' || p.id_player) ORDER BY p.move_order),'[]'::jsonb)
    FROM players p
    WHERE p.id_game = g AND p.id_player <> actor AND NOT _api_player_disqualified(g,p.id_player)
      AND NOT EXISTS (
          SELECT 1 FROM player_cards pc JOIN cards c USING(id_card)
          JOIN template_mechanics tm USING(id_card_template) JOIN mechanics m USING(id_mechanic)
          WHERE pc.id_player = p.id_player AND pc.is_public AND m.mechanic_name = 'PROTECT_STABLE'
      )
$$;

CREATE OR REPLACE FUNCTION _game_advance_turn(g bigint, player_id bigint, turn_no bigint)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE next_id bigint; skips integer; n integer := 0;
BEGIN
    PERFORM sp_record_move(player_id);
    next_id := _api_next_active_player(g,player_id);
    LOOP
        EXIT WHEN next_id IS NULL;
        SELECT skip_turns INTO skips FROM game_player_modifiers WHERE id_game = g AND id_player = next_id;
        EXIT WHEN COALESCE(skips,0) = 0;
        UPDATE game_player_modifiers SET skip_turns = skip_turns - 1 WHERE id_game = g AND id_player = next_id;
        PERFORM _game_log(g,format('Игрок #%s пропускает ход',next_id));
        PERFORM sp_record_move(next_id);
        turn_no := turn_no + 1;
        next_id := _api_next_active_player(g,next_id);
        n := n + 1;
        IF n > 1000 THEN RAISE EXCEPTION 'too many skipped turns'; END IF;
    END LOOP;
    IF next_id IS NULL THEN RETURN; END IF;
    INSERT INTO game_turn_action_state(id_game,id_player,turn_number,actions_used,turn_started_at)
    VALUES(g,next_id,turn_no+1,0,clock_timestamp())
    ON CONFLICT(id_game) DO UPDATE SET id_player = EXCLUDED.id_player, turn_number = EXCLUDED.turn_number,
        actions_used = 0, turn_started_at = EXCLUDED.turn_started_at;
    INSERT INTO game_effect_resolution(id_game,queue,draw_after_start) VALUES(g,_game_turn_jobs(g,next_id),true);
    PERFORM _game_run(g);
END $$;

-- Each pending choice is persisted before returning to the client.
CREATE OR REPLACE FUNCTION _game_run(g bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    r game_effect_resolution%ROWTYPE; job jsonb; effect jsonb; candidates jsonb; new_jobs jsonb;
    actor bigint; chooser_id bigint; code text; picked bigint; i integer;
    turn_state game_turn_action_state%ROWTYPE; finish boolean; paused timestamptz;
BEGIN
    LOOP
        SELECT * INTO r FROM game_effect_resolution WHERE id_game = g FOR UPDATE;
        IF NOT FOUND OR r.pending IS NOT NULL THEN RETURN; END IF;
        IF jsonb_array_length(r.queue) = 0 OR r.steps >= 200 THEN
            IF r.steps >= 200 THEN PERFORM _game_log(g,'Цепочка эффектов остановлена после 200 действий'); END IF;
            finish := r.auto_finish;
            paused := r.paused_at;
            DELETE FROM game_effect_resolution WHERE id_game = g;
            UPDATE game_turn_action_state SET turn_started_at = turn_started_at + (clock_timestamp() - paused)
            WHERE id_game = g AND turn_started_at IS NOT NULL;
            PERFORM _api_mark_game_finished(g);
            IF r.draw_after_start AND api_winner(g) IS NULL THEN
                PERFORM sp_draw(g,(SELECT id_player FROM game_turn_action_state WHERE id_game = g));
            END IF;
            IF finish AND api_winner(g) IS NULL THEN
                SELECT * INTO turn_state FROM game_turn_action_state WHERE id_game = g;
                IF NOT _api_player_disqualified(g,turn_state.id_player)
                   AND turn_state.actions_used >= _api_game_action_limit(turn_state.id_player)
                   AND (SELECT count(*) FROM player_cards WHERE id_player = turn_state.id_player AND NOT is_public) <= 7 THEN
                    PERFORM _game_advance_turn(g,turn_state.id_player,turn_state.turn_number);
                END IF;
            END IF;
            RETURN;
        END IF;
        job := r.queue->0;
        UPDATE game_effect_resolution SET queue = r.queue - 0, steps = steps + 1 WHERE id_game = g;
        actor := (job->>'actor')::bigint;
        IF actor IS NULL OR _api_player_disqualified(g,actor) THEN CONTINUE; END IF;
        IF job ? 'order' THEN
            IF jsonb_array_length(job->'order') = 1 THEN
                UPDATE game_effect_resolution SET queue = (job->'order') || queue WHERE id_game = g;
                CONTINUE;
            END IF;
            UPDATE game_effect_resolution SET pending = job, chooser = actor,
                deadline = clock_timestamp() + interval '5 minutes' WHERE id_game = g;
            RETURN;
        END IF;
        IF job ? 'place_downgrade' THEN
            IF jsonb_array_length(_game_downgrade_targets(g,actor)) = 0 THEN
                PERFORM _game_log(g,'Нет доступного стойла для штрафа');
                CONTINUE;
            END IF;
            UPDATE game_effect_resolution SET pending = job, chooser = actor,
                deadline = clock_timestamp() + interval '5 minutes' WHERE id_game = g;
            RETURN;
        END IF;
        effect := job->'effect'; code := effect->>'code'; new_jobs := '[]';
        IF effect->>'side' = 'opponent'
           AND (code = 'SKIP_PLAYER_TURN' OR code = 'DISCARD_FROM_HAND' OR effect->>'zone' = 'hand') THEN
            IF jsonb_array_length(_game_opponents(g,actor,effect)) = 0 THEN
                PERFORM _game_log(g,format('%s: нет доступного соперника',_game_effect_label(code)));
                CONTINUE;
            END IF;
            UPDATE game_effect_resolution SET pending = job || '{"select_player":true}'::jsonb,
                chooser = actor, deadline = clock_timestamp() + interval '5 minutes' WHERE id_game = g;
            RETURN;
        END IF;
        CASE code
            WHEN 'DRAW_FROM_DECK' THEN
                FOR i IN 1..LEAST(GREATEST(COALESCE((effect->>'count')::integer,1),0),100) LOOP
                    PERFORM sp_draw(g,actor);
                END LOOP;
                PERFORM _game_log(g,format('Игрок #%s берёт карты из колоды',actor));
            WHEN 'SHUFFLE_DECK' THEN
                PERFORM _game_shuffle_deck(g);
                PERFORM _game_log(g,'Колода перемешана');
            WHEN 'SKIP_PLAYER_TURN' THEN
                chooser_id := CASE effect->>'side'
                    WHEN 'self' THEN actor
                    WHEN 'selected' THEN (effect->>'selected_player')::bigint
                    ELSE _api_next_active_player(g,actor) END;
                IF chooser_id IS NOT NULL THEN
                    INSERT INTO game_player_modifiers(id_game,id_player,skip_turns) VALUES(g,chooser_id,1)
                    ON CONFLICT(id_game,id_player) DO UPDATE SET skip_turns = game_player_modifiers.skip_turns + 1;
                    PERFORM _game_log(g,format('Игрок # %s пропустит следующий ход',chooser_id));
                END IF;
            WHEN 'PROTECT_STABLE', 'RESTRICT_CARD_PLAY', 'EXTRA_ACTION', 'COUNT_AS_UNICORN',
                 'TRIGGER_ON_TURN_START', 'TRIGGER_ON_ENTER_STABLE', 'TRIGGER_ON_LEAVE_STABLE' THEN
                NULL;
            WHEN 'MOVE_TO_DECK', 'MOVE_TO_HAND', 'MOVE_TO_STABLE', 'MOVE_TO_DISCARD',
                 'RETURN_TO_HAND', 'DISCARD_FROM_HAND', 'SACRIFICE_FROM_STABLE', 'DESTROY_IN_STABLE',
                 'STEAL_FROM_STABLE', 'SEARCH_IN_DECK', 'SEARCH_IN_DISCARD' THEN
                candidates := _game_candidates(g,actor,effect);
                IF jsonb_array_length(candidates) = 0 THEN
                    IF COALESCE((effect->>'shuffle_after')::boolean,false) THEN PERFORM _game_shuffle_deck(g); END IF;
                    PERFORM _game_log(g,format('%s: нет допустимой цели',_game_effect_label(code)));
                    CONTINUE;
                END IF;
                picked := (job->>'selected')::bigint;
                IF picked IS NOT NULL AND EXISTS (SELECT 1 FROM jsonb_array_elements(candidates) v WHERE (v->>'id')::bigint = picked) THEN
                    new_jobs := _game_apply_selected(g,actor,effect,picked);
                    UPDATE game_effect_resolution SET queue = new_jobs || queue WHERE id_game = g;
                ELSE
                    chooser_id := _game_choice_owner(g,actor,effect);
                    UPDATE game_effect_resolution SET pending = job, chooser = chooser_id,
                        deadline = clock_timestamp() + interval '5 minutes' WHERE id_game = g;
                    RETURN;
                END IF;
            ELSE
                PERFORM _game_log(g,format('Неизвестный эффект: %s',code));
        END CASE;
    END LOOP;
END $$;

-- A player can leave while another effect is waiting for a card choice.
CREATE OR REPLACE FUNCTION _game_revalidate_pending(g bigint) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE r game_effect_resolution%ROWTYPE; effect jsonb; actor bigint;
BEGIN
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g FOR UPDATE;
    IF NOT FOUND OR r.pending IS NULL OR r.pending ? 'order' THEN RETURN; END IF;
    effect := r.pending->'effect';
    actor := (r.pending->>'actor')::bigint;
    IF r.pending ? 'place_downgrade' THEN
        IF jsonb_array_length(_game_downgrade_targets(g,actor)) > 0 THEN RETURN; END IF;
    ELSIF COALESCE((r.pending->>'select_player')::boolean,false) THEN
        IF jsonb_array_length(_game_opponents(g,actor,effect)) > 0 THEN RETURN; END IF;
    ELSIF jsonb_array_length(_game_candidates(g,actor,effect)) > 0 THEN RETURN;
    END IF;
    IF COALESCE((effect->>'shuffle_after')::boolean,false) THEN PERFORM _game_shuffle_deck(g); END IF;
    PERFORM _game_log(g,format('%s: нет допустимой цели',_game_effect_label(effect->>'code')));
    UPDATE game_effect_resolution SET pending = NULL, chooser = NULL, deadline = NULL WHERE id_game = g;
    PERFORM _game_run(g);
END $$;

CREATE OR REPLACE FUNCTION _game_begin_turn_effects(g bigint) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE player_id bigint;
BEGIN
    SELECT id_player INTO player_id FROM game_turn_action_state WHERE id_game = g;
    IF player_id IS NULL THEN RETURN; END IF;
    INSERT INTO game_effect_resolution(id_game,queue,draw_after_start) VALUES(g,_game_turn_jobs(g,player_id),true);
    PERFORM _game_run(g);
END $$;

CREATE OR REPLACE FUNCTION _game_expire_choice(g bigint, as_of timestamptz)
RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE r game_effect_resolution%ROWTYPE; t game_turn_action_state%ROWTYPE; card_id bigint;
BEGIN
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g FOR UPDATE;
    IF NOT FOUND OR r.pending IS NULL OR r.deadline > as_of THEN RETURN false; END IF;
    UPDATE players SET disqualified_at = as_of, disqualification_reason = 'choice_timeout'
    WHERE id_player = r.chooser AND disqualified_at IS NULL;
    FOR card_id IN SELECT id_card FROM player_cards WHERE id_player = r.chooser LOOP
        PERFORM sp_move_card(NULL,card_id,'discard');
    END LOOP;
    PERFORM _game_log(g,format('Игрок #%s дисквалифицирован за отсутствие выбора',r.chooser));
    SELECT * INTO t FROM game_turn_action_state WHERE id_game = g;
    IF _api_active_player_count(g) <= 1 THEN
        DELETE FROM game_effect_resolution WHERE id_game = g;
        PERFORM _api_mark_game_finished(g);
        RETURN true;
    END IF;
    IF t.id_player = r.chooser THEN
        DELETE FROM game_effect_resolution WHERE id_game = g;
        PERFORM _api_mark_game_finished(g);
        IF api_winner(g) IS NULL THEN PERFORM _game_advance_turn(g,t.id_player,t.turn_number); END IF;
    ELSE
        UPDATE game_effect_resolution SET pending = NULL, chooser = NULL, deadline = NULL WHERE id_game = g;
        PERFORM _game_run(g);
    END IF;
    RETURN true;
END $$;

-- A player who leaves keeps their seat for history but no longer takes turns.
CREATE OR REPLACE FUNCTION _game_leave_player(g bigint, player_id bigint)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE t game_turn_action_state%ROWTYPE; r game_effect_resolution%ROWTYPE; card_id bigint;
BEGIN
    IF _api_player_disqualified(g,player_id) OR api_winner(g) IS NOT NULL THEN RETURN; END IF;
    SELECT * INTO t FROM game_turn_action_state WHERE id_game = g FOR UPDATE;
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g FOR UPDATE;
    UPDATE players SET disqualified_at = clock_timestamp(), disqualification_reason = 'left'
    WHERE id_game = g AND id_player = player_id AND disqualified_at IS NULL;
    FOR card_id IN SELECT id_card FROM player_cards WHERE id_player = player_id AND NOT is_public LOOP
        PERFORM sp_move_card(NULL,card_id,'discard');
    END LOOP;
    PERFORM _game_log(g,format('Игрок #%s вышел из партии',player_id));
    IF _api_active_player_count(g) <= 1 THEN
        DELETE FROM game_effect_resolution WHERE id_game = g;
        PERFORM _api_mark_game_finished(g);
        RETURN;
    END IF;
    IF t.id_player = player_id THEN
        DELETE FROM game_effect_resolution WHERE id_game = g;
        PERFORM _game_advance_turn(g,t.id_player,t.turn_number);
    ELSIF r.chooser = player_id AND r.pending IS NOT NULL THEN
        UPDATE game_effect_resolution SET pending = NULL, chooser = NULL, deadline = NULL WHERE id_game = g;
        PERFORM _game_run(g);
    ELSE
        PERFORM _game_revalidate_pending(g);
    END IF;
END $$;

CREATE OR REPLACE FUNCTION _game_event_v3(g_user uuid, g bigint, action text, turn_no bigint,
                                          card bigint, target bigint, chosen_player bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    game games%ROWTYPE; t game_turn_action_state%ROWTYPE; r game_effect_resolution%ROWTYPE;
    actor bigint; template bigint; program jsonb; effect jsonb; job jsonb; jobs jsonb := '[]';
    enter_jobs jsonb; candidates jsonb; chosen jsonb; ord bigint; selected_owner bigint;
    stable_card boolean; category text; hand_size integer; i integer;
BEGIN
    SELECT * INTO game FROM games WHERE id_game = g FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error','not_found'); END IF;
    SELECT id_player INTO actor FROM players WHERE id_game = g AND user_id = g_user;
    IF actor IS NULL THEN RETURN jsonb_build_object('error','forbidden'); END IF;
    IF NOT game.move_status THEN RETURN jsonb_build_object('error','game_not_started'); END IF;
    IF action IS DISTINCT FROM 'choose' AND chosen_player IS NOT NULL THEN
        RETURN jsonb_build_object('error','invalid_target');
    END IF;
    SELECT * INTO t FROM game_turn_action_state WHERE id_game = g FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error','turn_state_missing'); END IF;
    IF _game_expire_choice(g,clock_timestamp()) THEN RETURN jsonb_build_object('error','choice_expired'); END IF;
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g;
    IF NOT FOUND AND t.turn_started_at IS NOT NULL AND t.turn_started_at <= clock_timestamp() - interval '5 minutes' THEN
        PERFORM _api_apply_game_timeout(g,clock_timestamp());
        RETURN jsonb_build_object('error','turn_expired');
    END IF;
    IF _api_player_disqualified(g,actor) THEN RETURN jsonb_build_object('error','disqualified'); END IF;
    IF api_winner(g) IS NOT NULL THEN
        PERFORM _api_mark_game_finished(g);
        RETURN jsonb_build_object('error','game_finished');
    END IF;
    IF turn_no IS DISTINCT FROM t.turn_number THEN RETURN jsonb_build_object('error','stale_turn'); END IF;

    IF action = 'choose' THEN
        IF r.pending IS NULL OR r.chooser IS DISTINCT FROM actor THEN
            RETURN jsonb_build_object('error','no_pending_choice');
        END IF;
        job := r.pending;
        IF job ? 'place_downgrade' THEN
            IF target IS NOT NULL OR chosen_player IS NULL OR NOT EXISTS (
                SELECT 1 FROM jsonb_array_elements(_game_downgrade_targets(g,actor)) p
                WHERE (p->>'id')::bigint = chosen_player
            ) THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
            jobs := _game_move((job->>'source')::bigint,chosen_player,'stable');
        ELSIF COALESCE((job->>'select_player')::boolean,false) THEN
            effect := job->'effect';
            IF target IS NOT NULL OR chosen_player IS NULL OR NOT EXISTS (
                SELECT 1 FROM jsonb_array_elements(_game_opponents(g,(job->>'actor')::bigint,effect)) p
                WHERE (p->>'id')::bigint = chosen_player
            ) THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
            effect := effect || jsonb_build_object('side','selected','selected_player',chosen_player);
            jobs := jsonb_build_array((job - 'select_player') || jsonb_build_object('effect',effect));
        ELSIF job ? 'order' THEN
            IF chosen_player IS NOT NULL THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
            IF target IS NULL OR target < 1 OR target > jsonb_array_length(job->'order') THEN
                RETURN jsonb_build_object('error','invalid_target');
            END IF;
            chosen := (job->'order')->(target::integer-1);
            jobs := jsonb_build_array(chosen);
            IF jsonb_array_length(job->'order') > 1 THEN
                jobs := jobs || jsonb_build_array(jsonb_build_object('actor',actor,'order',(job->'order') - (target::integer-1)));
            END IF;
        ELSE
            effect := job->'effect';
            candidates := _game_candidates(g,(job->>'actor')::bigint,effect);
            IF effect->>'side' = 'opponent' AND (
                chosen_player IS NULL OR NOT EXISTS (
                    SELECT 1 FROM jsonb_array_elements(candidates) v
                    WHERE (v->>'id')::bigint = target AND (v->>'owner')::bigint = chosen_player
                )
            ) THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
            IF effect->>'side' IS DISTINCT FROM 'opponent' AND chosen_player IS NOT NULL THEN
                RETURN jsonb_build_object('error','invalid_target');
            END IF;
            IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(candidates) v WHERE (v->>'id')::bigint = target) THEN
                RETURN jsonb_build_object('error','invalid_target');
            END IF;
            jobs := _game_apply_selected(g,(job->>'actor')::bigint,effect,target);
        END IF;
        UPDATE game_effect_resolution SET pending = NULL, chooser = NULL, deadline = NULL,
            queue = jobs || queue WHERE id_game = g;
        PERFORM _game_run(g);
        RETURN '{}'::jsonb;
    END IF;

    IF r.id_game IS NOT NULL THEN RETURN jsonb_build_object('error','choice_pending'); END IF;
    IF actor <> t.id_player THEN RETURN jsonb_build_object('error','not_your_turn'); END IF;
    IF action = 'end' THEN
        IF (SELECT count(*) FROM player_cards WHERE id_player = actor AND NOT is_public) > 7 THEN
            RETURN jsonb_build_object('error','hand_limit');
        END IF;
        PERFORM _game_advance_turn(g,actor,t.turn_number);
        RETURN '{}'::jsonb;
    END IF;
    IF action IS NULL OR action NOT IN ('play','discard') THEN RETURN jsonb_build_object('error','invalid_action'); END IF;
    IF action = 'play' AND t.actions_used >= _api_game_action_limit(actor) THEN
        RETURN jsonb_build_object('error','action_limit');
    END IF;
    SELECT c.id_card_template INTO template FROM cards c JOIN player_cards pc USING(id_card)
    WHERE c.id_game = g AND c.id_card = card AND pc.id_player = actor AND NOT pc.is_public;
    IF template IS NULL THEN RETURN jsonb_build_object('error','card_not_in_hand'); END IF;
    IF action = 'discard' THEN
        SELECT count(*) INTO hand_size FROM player_cards WHERE id_player = actor AND NOT is_public;
        IF hand_size <= 7 THEN RETURN jsonb_build_object('error','invalid_action'); END IF;
        PERFORM sp_move_card(NULL,card,'discard');
        IF t.actions_used >= _api_game_action_limit(actor) AND hand_size - 1 <= 7 THEN
            PERFORM _game_advance_turn(g,actor,t.turn_number);
        END IF;
        RETURN '{}'::jsonb;
    END IF;
    IF _game_play_blocked(g,actor,card) THEN RETURN jsonb_build_object('error','card_restricted'); END IF;
    program := _game_program(card);
    -- Cards restricted to the next player retain their direct selection.
    SELECT e INTO effect FROM jsonb_array_elements(program) e WHERE e->>'code' = 'STEAL_FROM_STABLE' LIMIT 1;
    IF effect IS NOT NULL AND COALESCE(effect->>'side','next') <> 'opponent' THEN
        candidates := _game_candidates(g,actor,effect);
        IF target IS NULL AND jsonb_array_length(candidates) > 0 THEN
            RETURN jsonb_build_object('error','target_required');
        END IF;
        IF target IS NOT NULL AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(candidates) v WHERE (v->>'id')::bigint = target) THEN
            SELECT id_player INTO selected_owner FROM player_cards WHERE id_card = target AND is_public;
            IF selected_owner IS NOT NULL AND EXISTS (
                SELECT 1 FROM player_cards pc JOIN cards c USING(id_card)
                JOIN template_mechanics tm USING(id_card_template) JOIN mechanics m USING(id_mechanic)
                WHERE pc.id_player = selected_owner AND pc.is_public AND m.mechanic_name = 'PROTECT_STABLE'
            ) THEN RETURN jsonb_build_object('error','stable_protected'); END IF;
            RETURN jsonb_build_object('error','invalid_target');
        END IF;
    ELSIF effect IS NOT NULL AND target IS NOT NULL THEN
        RETURN jsonb_build_object('error','invalid_target');
    END IF;
    IF chosen_player IS NOT NULL THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
    category := _template_card_category(template);
    stable_card := category IN ('baby_unicorn','unicorn','upgrade');
    INSERT INTO game_effect_resolution(id_game,auto_finish) VALUES(g,true);
    UPDATE game_turn_action_state SET actions_used = actions_used + 1 WHERE id_game = g;
    enter_jobs := _game_move(card,CASE WHEN stable_card THEN actor END,CASE WHEN stable_card THEN 'stable' ELSE 'discard' END);
    IF category = 'downgrade' THEN
        jobs := jsonb_build_array(jsonb_build_object('actor',actor,'source',card,'place_downgrade',true));
    END IF;
    FOR effect IN SELECT e FROM jsonb_array_elements(program) WITH ORDINALITY AS x(e,n)
        WHERE category <> 'downgrade' AND e->>'code' NOT IN ('PROTECT_STABLE','RESTRICT_CARD_PLAY','EXTRA_ACTION','COUNT_AS_UNICORN',
            'TRIGGER_ON_TURN_START','TRIGGER_ON_ENTER_STABLE','TRIGGER_ON_LEAVE_STABLE') ORDER BY n
    LOOP
        job := jsonb_build_object('actor',actor,'source',card,'effect',effect);
        IF effect->>'code' = 'STEAL_FROM_STABLE' AND target IS NOT NULL THEN
            job := job || jsonb_build_object('selected',target);
            target := NULL;
        END IF;
        jobs := jobs || jsonb_build_array(job);
    END LOOP;
    PERFORM _game_log(g,format('Игрок #%s разыграл «%s»',actor,
        (SELECT card_name FROM card_templates WHERE id_card_template = template)));
    UPDATE game_effect_resolution SET queue = enter_jobs || jobs WHERE id_game = g;
    PERFORM _game_run(g);
    RETURN '{}'::jsonb;
END $$;

CREATE OR REPLACE FUNCTION api_game_event_v3(p_user_id uuid, p_game_id bigint, p_action text, p_turn bigint,
    p_card_id bigint, p_target_id bigint, p_request_id text, p_player_id bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE actor bigint; prior jsonb; payload jsonb; result jsonb;
BEGIN
    PERFORM 1 FROM games WHERE id_game = p_game_id FOR UPDATE;
    SELECT id_player INTO actor FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF actor IS NULL THEN
        RETURN jsonb_build_object('error',CASE WHEN EXISTS (SELECT 1 FROM games WHERE id_game = p_game_id)
            THEN 'forbidden' ELSE 'not_found' END);
    END IF;
    payload := jsonb_build_array(p_action,p_turn,p_card_id,p_target_id);
    IF p_player_id IS NOT NULL THEN payload := payload || jsonb_build_array(p_player_id); END IF;
    IF p_request_id IS NOT NULL THEN
        SELECT r.payload INTO prior FROM game_event_receipts r
        WHERE r.id_game = p_game_id AND r.id_player = actor AND r.request_id = p_request_id;
        IF FOUND THEN
            IF prior = payload THEN RETURN '{}'::jsonb; END IF;
            RETURN jsonb_build_object('error','request_conflict');
        END IF;
    END IF;
    result := _game_event_v3(p_user_id,p_game_id,p_action,p_turn,p_card_id,p_target_id,p_player_id);
    IF p_request_id IS NOT NULL AND NOT result ? 'error' THEN
        INSERT INTO game_event_receipts VALUES(p_game_id,actor,p_request_id,payload);
    END IF;
    RETURN result;
END $$;

CREATE OR REPLACE FUNCTION api_game_event_v2(p_user_id uuid, p_game_id bigint, p_action text, p_turn bigint,
    p_card_id bigint, p_target_id bigint, p_request_id text)
RETURNS jsonb LANGUAGE sql AS $$
    SELECT api_game_event_v3(p_user_id,p_game_id,p_action,p_turn,p_card_id,p_target_id,p_request_id,NULL)
$$;

CREATE OR REPLACE FUNCTION api_game_event(p_user_id uuid, p_game_id bigint, p_action text,
    p_turn bigint, p_card_id bigint DEFAULT NULL, p_target_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE sql AS $$
    SELECT api_game_event_v2(p_user_id,p_game_id,p_action,p_turn,p_card_id,p_target_id,NULL)
$$;

CREATE OR REPLACE FUNCTION _game_card_view(card bigint) RETURNS jsonb
LANGUAGE sql STABLE AS $$
    SELECT jsonb_build_object('card_id',c.id_card,'template_id',c.id_card_template,
        'name',t.card_name,'description',t.card_description,'img_link',t.img_link,
        'category',_template_card_category(t.id_card_template),
        'mechanics',_template_mechanics(c.id_card_template),'effect_program',_game_program(c.id_card))
    FROM cards c JOIN card_templates t USING(id_card_template) WHERE c.id_card = card
$$;

-- Enrich only cards already visible in the snapshot.
CREATE OR REPLACE FUNCTION _game_enrich_cards(cards_view jsonb) RETURNS jsonb
LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(e || _game_card_view((e->>'card_id')::bigint) ORDER BY ord),'[]'::jsonb)
    FROM jsonb_array_elements(CASE WHEN jsonb_typeof(cards_view) = 'array' THEN cards_view ELSE '[]' END)
      WITH ORDINALITY AS x(e,ord)
$$;

CREATE OR REPLACE FUNCTION _game_pending_view(g bigint, viewer bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE r game_effect_resolution%ROWTYPE; options jsonb; job jsonb; v jsonb; n bigint;
BEGIN
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g AND pending IS NOT NULL;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF r.chooser <> viewer THEN
        RETURN jsonb_build_object('waiting_for',r.chooser,'deadline',r.deadline);
    END IF;
    job := r.pending;
    IF job ? 'place_downgrade' THEN
        RETURN jsonb_build_object('kind','player','code','PLACE_DOWNGRADE',
            'options',_game_downgrade_targets(g,(job->>'actor')::bigint),
            'deadline',r.deadline,'waiting_for',r.chooser);
    END IF;
    IF COALESCE((job->>'select_player')::boolean,false) THEN
        RETURN jsonb_build_object('kind','player','code',job->'effect'->>'code',
            'options',_game_opponents(g,(job->>'actor')::bigint,job->'effect'),
            'deadline',r.deadline,'waiting_for',r.chooser);
    END IF;
    IF job ? 'order' THEN
        SELECT COALESCE(jsonb_agg(jsonb_build_object('id',ord,'label',
            COALESCE(t.card_name,'Эффект') || ' · ' || _game_effect_label(e->'effect'->>'code'),
            'card',_game_card_view(c.id_card)) ORDER BY ord),'[]'::jsonb)
        INTO options FROM jsonb_array_elements(job->'order') WITH ORDINALITY AS x(e,ord)
        LEFT JOIN cards c ON c.id_card = (e->>'source')::bigint
        LEFT JOIN card_templates t USING(id_card_template);
        RETURN jsonb_build_object('kind','order','options',options,'deadline',r.deadline,'waiting_for',r.chooser);
    END IF;
    options := _game_candidates(g,(job->>'actor')::bigint,job->'effect');
    IF job->'effect'->>'side' = 'opponent' THEN
        SELECT COALESCE(jsonb_agg(jsonb_build_object('id',e->'id','label',e->>'label',
            'owner',e->'owner','card',_game_card_view((e->>'id')::bigint))),'[]'::jsonb)
        INTO v FROM jsonb_array_elements(options) e;
        RETURN jsonb_build_object('kind','player_card','code',job->'effect'->>'code',
            'players',_game_opponents(g,(job->>'actor')::bigint,job->'effect'),
            'options',v,'deadline',r.deadline,'waiting_for',r.chooser);
    END IF;
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',e->'id','label',e->>'label',
        'card',_game_card_view((e->>'id')::bigint))),'[]'::jsonb)
    INTO v FROM jsonb_array_elements(options) e;
    RETURN jsonb_build_object('kind','card','code',job->'effect'->>'code','options',v,
                              'deadline',r.deadline,'waiting_for',r.chooser);
END $$;

CREATE OR REPLACE FUNCTION api_get_game_state(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE s jsonb; choice jsonb; viewer bigint; available jsonb;
BEGIN
    s := _api_base_game_state(p_user_id,p_game_id);
    IF s IS NULL OR s ? 'error' THEN RETURN s; END IF;
    s := jsonb_set(s,'{discard}',_game_enrich_cards(s->'discard'));
    s := jsonb_set(s,'{players}',(
        SELECT COALESCE(jsonb_agg(
            jsonb_set(jsonb_set(p,'{stable}',_game_enrich_cards(p->'stable')),
                '{hand}',CASE WHEN jsonb_typeof(p->'hand') = 'array'
                    THEN _game_enrich_cards(p->'hand') ELSE 'null'::jsonb END)
            ORDER BY ord),'[]'::jsonb)
        FROM jsonb_array_elements(s->'players') WITH ORDINALITY AS x(p,ord)
    ));
    viewer := (s->>'self_player_id')::bigint;
    s := s || jsonb_build_object('effect_log', COALESCE((
        SELECT jsonb_agg(message ORDER BY id DESC) FROM (
            SELECT id,message FROM game_effect_log WHERE id_game = p_game_id ORDER BY id DESC LIMIT 30
        ) recent
    ),'[]'::jsonb));
    choice := _game_pending_view(p_game_id,viewer);
    IF choice IS NOT NULL THEN
        RETURN s || jsonb_build_object('choice',choice,'your_turn',false,'available','[]'::jsonb,
                                      'turn_deadline_at',NULL);
    END IF;
    SELECT COALESCE(jsonb_agg(
        e || jsonb_build_object(
            'needs_target', steal.effect IS NOT NULL AND COALESCE(steal.effect->>'side','next') <> 'opponent',
            'targets', CASE WHEN steal.effect IS NOT NULL AND COALESCE(steal.effect->>'side','next') <> 'opponent'
                THEN _game_candidates(p_game_id,viewer,steal.effect) ELSE '[]'::jsonb END
        ) ORDER BY (e->>'card_id')::bigint
    ),'[]'::jsonb) INTO available
    FROM jsonb_array_elements(COALESCE(s->'available','[]'::jsonb)) e
    LEFT JOIN LATERAL (
        SELECT x.effect FROM jsonb_array_elements(_game_program((e->>'card_id')::bigint)) AS x(effect)
        WHERE x.effect->>'code' = 'STEAL_FROM_STABLE' LIMIT 1
    ) steal ON true
    WHERE NOT _game_play_blocked(p_game_id,viewer,(e->>'card_id')::bigint);
    RETURN s || jsonb_build_object('choice',NULL,'available',available);
END $$;

CREATE OR REPLACE FUNCTION api_process_game_timeouts(p_game_id bigint DEFAULT NULL)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE g bigint; processed integer := 0;
BEGIN
    FOR g IN
        SELECT games.id_game FROM games
        JOIN game_turn_action_state t USING(id_game)
        LEFT JOIN game_effect_resolution r USING(id_game)
        WHERE (p_game_id IS NULL OR games.id_game = p_game_id)
          AND games.move_status AND games.winner_id IS NULL
          AND ((r.pending IS NOT NULL AND r.deadline <= clock_timestamp())
            OR (r.id_game IS NULL AND t.turn_started_at <= clock_timestamp() - interval '5 minutes'))
        ORDER BY games.id_game FOR UPDATE OF games SKIP LOCKED
    LOOP
        IF _game_expire_choice(g,clock_timestamp()) THEN
            processed := processed + 1;
        ELSIF NOT EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game = g)
              AND _api_apply_game_timeout(g,clock_timestamp()) THEN
            processed := processed + 1;
        END IF;
    END LOOP;
    RETURN processed;
END $$;

CREATE OR REPLACE FUNCTION api_process_due_game_timeouts()
RETURNS TABLE(game_id bigint) LANGUAGE plpgsql AS $$
DECLARE g bigint;
BEGIN
    FOR g IN
        SELECT games.id_game FROM games JOIN game_turn_action_state t USING(id_game)
        LEFT JOIN game_effect_resolution r USING(id_game)
        WHERE games.move_status AND games.winner_id IS NULL
          AND ((r.pending IS NOT NULL AND r.deadline <= clock_timestamp())
            OR (r.id_game IS NULL AND t.turn_started_at <= clock_timestamp() - interval '5 minutes'))
        ORDER BY games.id_game LIMIT 25 FOR UPDATE OF games SKIP LOCKED
    LOOP
        IF api_process_game_timeouts(g) > 0 THEN game_id := g; RETURN NEXT; END IF;
    END LOOP;
END $$;

-- Source: db/29_profile_summary.sql
CREATE OR REPLACE FUNCTION fn_profile_summary(p_user_id uuid)
RETURNS jsonb LANGUAGE sql STABLE AS $$
  WITH memberships AS (
    SELECT p.id_player, p.disqualified_at, p.disqualification_reason, api_winner(g.id_game) AS winner
    FROM players p JOIN games g ON g.id_game = p.id_game WHERE p.user_id = p_user_id
  )
  SELECT jsonb_build_object(
    'total', count(*) FILTER (WHERE disqualified_at IS NOT NULL OR winner IS NOT NULL),
    'wins', count(*) FILTER (WHERE disqualified_at IS NULL AND winner = id_player),
    'losses', count(*) FILTER (WHERE disqualified_at IS NOT NULL OR (winner IS NOT NULL AND winner <> id_player)),
    'active', count(*) FILTER (WHERE disqualified_at IS NULL AND winner IS NULL)
  ) FROM memberships
$$;
