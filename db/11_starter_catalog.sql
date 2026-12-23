-- The 100 illustration keys remain stable. Effects are data consumed by the game engine.
WITH starter AS (
    SELECT n,
        CASE WHEN n <= 6 THEN 'Малыш: ' || (ARRAY['Искра','Радуга','Звёздочка','Облачко','Луна','Карамель'])[n]
             ELSE (ARRAY['Лунный','Солнечный','Звёздный','Лесной','Морской','Радужный','Сахарный','Ледяной','Смелый','Сонный'])[1 + ((n - 7) % 10)]
                 || ' единорог ' || (ARRAY['рассвета','облаков','сада','кометы','ручья','магии','дружбы','мечты','радуги','поляны'])[1 + ((n - 7) / 10)]
        END AS name
    FROM generate_series(1, 100) n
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
    (13, '{"code":"SKIP_PLAYER_TURN","side":"next"}', 'Следующий игрок пропускает свой следующий ход.'),
    (14, '{"code":"PROTECT_STABLE"}', 'Пока карта в стойле, его карты защищены от действий соперников.'),
    (15, '{"code":"RESTRICT_CARD_PLAY","blocked_code":"STEAL_FROM_STABLE"}', 'Пока карта в стойле, соперники не могут разыгрывать карты с кражей.'),
    (16, '{"code":"TRIGGER_ON_TURN_START","effect":{"code":"DRAW_FROM_DECK","count":1}}', 'В начале вашего хода возьмите карту из колоды.'),
    (17, '{"code":"TRIGGER_ON_ENTER_STABLE","effect":{"code":"DRAW_FROM_DECK","count":1}}', 'При входе в стойло возьмите карту из колоды.'),
    (18, '{"code":"TRIGGER_ON_LEAVE_STABLE","effect":{"code":"DRAW_FROM_DECK","count":1}}', 'При выходе из стойла возьмите карту из колоды.'),
    (19, '{"code":"EXTRA_ACTION"}', 'Пока карта в стойле, у вас на одно действие за ход больше.')
), prepared AS (
    SELECT s.*, v.effect, v.description, CASE WHEN s.n <= 6 THEN '[]'::jsonb
        ELSE jsonb_build_array(v.effect) END AS program
    FROM starter s LEFT JOIN variants v ON s.n > 6 AND v.slot = (s.n - 7) % 20
)
INSERT INTO card_templates(card_name, card_description, img_link, effect_program)
SELECT name, CASE WHEN n <= 6 THEN 'Считается единорогом.' ELSE description END,
       'starter://' || n, program
FROM prepared
ON CONFLICT (img_link) DO UPDATE SET
    card_name = EXCLUDED.card_name, card_description = EXCLUDED.card_description,
    effect_program = EXCLUDED.effect_program;

DELETE FROM template_mechanics tm USING card_templates t
WHERE t.id_card_template = tm.id_card_template AND t.img_link ~ '^starter://([1-9]|[1-9][0-9]|100)$';

WITH templates AS (
    SELECT * FROM card_templates WHERE img_link ~ '^starter://([1-9]|[1-9][0-9]|100)$'
), codes AS (
    SELECT id_card_template, 'COUNT_AS_UNICORN' AS code FROM templates
    UNION
    SELECT t.id_card_template, e->>'code' FROM templates t
    CROSS JOIN LATERAL jsonb_array_elements(t.effect_program) e
    UNION
    SELECT t.id_card_template, e->'effect'->>'code' FROM templates t
    CROSS JOIN LATERAL jsonb_array_elements(t.effect_program) e WHERE e ? 'effect'
)
INSERT INTO template_mechanics(id_card_template, id_mechanic)
SELECT c.id_card_template, m.id_mechanic FROM codes c JOIN mechanics m ON m.mechanic_name::text = c.code
ON CONFLICT DO NOTHING;
