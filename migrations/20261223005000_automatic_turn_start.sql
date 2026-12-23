-- Track when a card entered a stable. Returning to a stable gives it a new place.
CREATE SEQUENCE game_stable_entry_order_seq;
ALTER TABLE player_cards ADD COLUMN stable_entry_order bigint;
ALTER SEQUENCE game_stable_entry_order_seq OWNED BY player_cards.stable_entry_order;

-- Historical entry times are unavailable; establish a deterministic initial order.
WITH ranked AS (
    SELECT id_player, id_card, row_number() OVER (ORDER BY id_card, id_player) AS entry_order
    FROM player_cards WHERE is_public
)
UPDATE player_cards pc SET stable_entry_order = ranked.entry_order
FROM ranked WHERE pc.id_player = ranked.id_player AND pc.id_card = ranked.id_card;
SELECT setval('game_stable_entry_order_seq',
    COALESCE((SELECT max(stable_entry_order) FROM player_cards), 1),
    EXISTS (SELECT 1 FROM player_cards WHERE stable_entry_order IS NOT NULL));

CREATE FUNCTION _game_track_stable_entry() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT NEW.is_public THEN
        NEW.stable_entry_order := NULL;
    ELSIF TG_OP = 'INSERT' THEN
        NEW.stable_entry_order := nextval('game_stable_entry_order_seq');
    ELSIF NOT OLD.is_public OR NEW.id_player <> OLD.id_player OR NEW.id_card <> OLD.id_card THEN
        NEW.stable_entry_order := nextval('game_stable_entry_order_seq');
    ELSE
        NEW.stable_entry_order := OLD.stable_entry_order;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER track_stable_entry BEFORE INSERT OR UPDATE ON player_cards
FOR EACH ROW EXECUTE FUNCTION _game_track_stable_entry();
ALTER TABLE player_cards ADD CONSTRAINT ck_stable_entry_order
    CHECK (is_public = (stable_entry_order IS NOT NULL));
CREATE INDEX ix_player_cards_stable_entry ON player_cards(id_player, stable_entry_order, id_card)
    WHERE is_public;

-- Mandatory turn start effects resolve automatically in order of entry.
CREATE OR REPLACE FUNCTION _game_turn_jobs(g bigint, owner_id bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE AS $$
DECLARE r record; jobs jsonb := '[]';
BEGIN
    FOR r IN SELECT id_card FROM player_cards
             WHERE id_player = owner_id AND is_public
             ORDER BY stable_entry_order, id_card LOOP
        jobs := jobs || _game_trigger_jobs(r.id_card,owner_id,'TRIGGER_ON_TURN_START');
    END LOOP;
    RETURN jobs;
END $$;

-- Resume turn starts that were already waiting for an ordering choice.
DO $$
DECLARE r record; ordered_jobs jsonb;
BEGIN
    FOR r IN SELECT id_game, pending FROM game_effect_resolution
             WHERE draw_after_start AND pending ? 'order' ORDER BY id_game FOR UPDATE LOOP
        SELECT COALESCE(jsonb_agg(j ORDER BY pc.stable_entry_order NULLS LAST, ord), '[]'::jsonb)
        INTO ordered_jobs
        FROM jsonb_array_elements(r.pending->'order') WITH ORDINALITY AS x(j, ord)
        LEFT JOIN player_cards pc ON pc.id_card = (j->>'source')::bigint
            AND pc.id_player = (j->>'actor')::bigint AND pc.is_public;
        UPDATE game_effect_resolution SET queue = ordered_jobs || queue,
            pending = NULL, chooser = NULL, deadline = NULL WHERE id_game = r.id_game;
        PERFORM _game_run(r.id_game);
    END LOOP;
END $$;
