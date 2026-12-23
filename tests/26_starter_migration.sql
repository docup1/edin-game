\set ON_ERROR_STOP on
BEGIN;
-- Simulate one legacy starter template already referenced by a game.
UPDATE card_templates SET img_link='test://replaced-baby' WHERE img_link='starter://1';
INSERT INTO card_templates(card_name,card_description,img_link)
VALUES ('Малыш: Старый','Считается единорогом.','starter://1');
INSERT INTO template_mechanics(id_card_template,id_mechanic)
SELECT t.id_card_template,m.id_mechanic FROM card_templates t CROSS JOIN mechanics m
WHERE t.img_link='starter://1' AND m.mechanic_name='COUNT_AS_UNICORN';
CREATE TEMP TABLE migration_probe(template_id bigint, card_id bigint);
-- Use an actual game and keep a reference to its legacy card.
DO $$
DECLARE g bigint; c bigint; tpl bigint;
BEGIN
  g := (sp_create_game(gen_random_uuid(),2,NULL)->>'game_id')::bigint;
  SELECT id_card_template INTO tpl FROM card_templates WHERE img_link='starter://1';
  INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
  INSERT INTO migration_probe VALUES(tpl,c);
END $$;
\i /opt/edin/db/11_starter_catalog.sql
\i /opt/edin/db/11_starter_catalog.sql
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM migration_probe p JOIN cards c ON c.id_card=p.card_id
    JOIN card_templates t ON t.id_card_template=c.id_card_template
    WHERE t.id_card_template=p.template_id AND t.img_link='legacy-starter://1'
      AND t.card_name='Малыш: Старый' AND _template_card_category(t.id_card_template)='baby_unicorn')
    THEN RAISE EXCEPTION 'Legacy card changed during migration'; END IF;
  IF (SELECT count(*) FROM card_templates WHERE img_link ~ '^starter://[0-9]+$') <> 100
    THEN RAISE EXCEPTION 'Migration is not idempotent'; END IF;
END $$;
ROLLBACK;
