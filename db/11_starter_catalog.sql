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
           WHEN s.n <= 99 THEN '[{"code":"TRIGGER_ON_ENTER_STABLE","effect":{"code":"SACRIFICE_FROM_STABLE","zone":"stable","side":"self","filter":"unicorn"}}]'::jsonb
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
           WHEN s.n <= 95 THEN 'В начале своего хода выберите карту из руки и сбросьте её. Все такие штрафы вместе срабатывают не более одного раза за ход.'
           WHEN s.n <= 99 THEN 'При входе в стойло отправьте единорога из своего стойла в сброс.'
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
