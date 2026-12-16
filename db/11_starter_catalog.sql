-- Stable keys make this seed safe to apply to an existing installation.
WITH starter AS (
    SELECT n,
           CASE WHEN n <= 6 THEN 'Малыш: ' || (ARRAY['Искра','Радуга','Звёздочка','Облачко','Луна','Карамель'])[n]
                ELSE (ARRAY['Лунный','Солнечный','Звёздный','Лесной','Морской','Радужный','Сахарный','Ледяной','Смелый','Сонный'])[1 + ((n - 7) % 10)]
                     || ' единорог ' || (ARRAY['рассвета','облаков','сада','кометы','ручья','магии','дружбы','мечты','радуги','поляны'])[1 + ((n - 7) / 10)] END AS name,
           CASE WHEN n <= 6 OR (n - 7) % 4 = 0 THEN 'Считается единорогом.'
                WHEN (n - 7) % 4 = 1 THEN 'Считается единорогом. При розыгрыше возьмите 1 карту из колоды.'
                WHEN (n - 7) % 4 = 2 THEN 'Считается единорогом. Защищает стойло от кражи карт.'
                ELSE 'Считается единорогом. При розыгрыше украдите выбранную карту из чужого стойла.' END AS description
    FROM generate_series(1, 100) AS n
), inserted AS (
    INSERT INTO card_templates(card_name, card_description, img_link)
    SELECT name, description, 'starter://' || n FROM starter
    ON CONFLICT (img_link) DO NOTHING
    RETURNING id_card_template, img_link
), bindings AS (
    SELECT id_card_template, 'COUNT_AS_UNICORN' AS code FROM inserted
    UNION ALL
    SELECT id_card_template, CASE ((substring(img_link FROM '[0-9]+$')::int - 7) % 4)
      WHEN 1 THEN 'DRAW_FROM_DECK' WHEN 2 THEN 'PROTECT_STABLE' WHEN 3 THEN 'STEAL_FROM_STABLE' END
    FROM inserted WHERE substring(img_link FROM '[0-9]+$')::int > 6
)
INSERT INTO template_mechanics(id_card_template, id_mechanic)
SELECT b.id_card_template, m.id_mechanic FROM bindings b JOIN mechanics m ON m.mechanic_name::text = b.code
ON CONFLICT DO NOTHING;

-- Keep built-in descriptions accurate when the seed is applied to an existing DB.
UPDATE card_templates ct
SET card_description = CASE
    WHEN n <= 6 OR (n - 7) % 4 = 0 THEN 'Считается единорогом.'
    WHEN (n - 7) % 4 = 1 THEN 'Считается единорогом. При розыгрыше возьмите 1 карту из колоды.'
    WHEN (n - 7) % 4 = 2 THEN 'Считается единорогом. Защищает стойло от кражи карт.'
    ELSE 'Считается единорогом. При розыгрыше украдите выбранную карту из чужого стойла.'
END
FROM generate_series(1, 100) AS n
WHERE ct.img_link = 'starter://' || n;

-- Reapply missing mechanic links for starter cards that already existed.
WITH starter_mechanics AS (
    SELECT ct.id_card_template,
           unnest(CASE
               WHEN n <= 6 OR (n - 7) % 4 = 0 THEN ARRAY['COUNT_AS_UNICORN']::text[]
               ELSE ARRAY['COUNT_AS_UNICORN', CASE (n - 7) % 4
                   WHEN 1 THEN 'DRAW_FROM_DECK'
                   WHEN 2 THEN 'PROTECT_STABLE'
                   ELSE 'STEAL_FROM_STABLE'
               END]::text[]
           END) AS code
    FROM card_templates ct
    CROSS JOIN LATERAL (SELECT substring(ct.img_link FROM '[0-9]+$')::int AS n) parsed
    WHERE ct.img_link ~ '^starter://([1-9]|[1-9][0-9]|100)$'
)
INSERT INTO template_mechanics(id_card_template, id_mechanic)
SELECT starter_mechanics.id_card_template, m.id_mechanic
FROM starter_mechanics
JOIN mechanics m ON m.mechanic_name::text = starter_mechanics.code
ON CONFLICT DO NOTHING;
