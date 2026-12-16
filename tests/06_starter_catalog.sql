\set ON_ERROR_STOP on
BEGIN;
DO $$
BEGIN
    IF (SELECT count(*) FROM card_templates WHERE img_link LIKE 'starter://%') <> 100 THEN
        RAISE EXCEPTION 'starter catalog must contain exactly 100 templates';
    END IF;
    IF (SELECT count(*) FROM card_templates WHERE img_link LIKE 'starter://%'
        AND card_name LIKE 'Малыш: %') <> 6 THEN
        RAISE EXCEPTION 'starter catalog must contain six baby templates';
    END IF;
    IF EXISTS (SELECT 1 FROM card_templates t WHERE t.img_link LIKE 'starter://%'
               AND NOT EXISTS (SELECT 1 FROM template_mechanics tm WHERE tm.id_card_template = t.id_card_template)) THEN
        RAISE EXCEPTION 'each starter card must have a mechanic';
    END IF;
END $$;
ROLLBACK;
