\set ON_ERROR_STOP on
BEGIN;
-- Повторное применение справочника сохраняет пользовательские карты и ссылки.
INSERT INTO card_templates(card_name,card_description,img_link)
VALUES ('Пользовательская карта','Описание','test://custom');
CREATE TEMP TABLE seed_probe AS
SELECT id_card_template FROM card_templates WHERE img_link='starter://1';
\i /opt/edin/db/data/00_mechanics.sql
\i /opt/edin/db/data/10_card_templates.sql
\i /opt/edin/db/data/20_template_mechanics.sql
\i /opt/edin/db/data/00_mechanics.sql
\i /opt/edin/db/data/10_card_templates.sql
\i /opt/edin/db/data/20_template_mechanics.sql
DO $$
BEGIN
  IF (SELECT count(*) FROM card_templates WHERE img_link ~ '^starter://[0-9]+$') <> 100
    THEN RAISE EXCEPTION 'Каталог не идемпотентен'; END IF;
  IF NOT EXISTS (SELECT 1 FROM card_templates WHERE img_link='test://custom' AND card_name='Пользовательская карта')
    THEN RAISE EXCEPTION 'Пользовательская карта изменилась'; END IF;
  IF NOT EXISTS (SELECT 1 FROM seed_probe p JOIN card_templates t USING(id_card_template) WHERE t.img_link='starter://1')
    THEN RAISE EXCEPTION 'Идентификатор карты изменился'; END IF;
END $$;
ROLLBACK;
