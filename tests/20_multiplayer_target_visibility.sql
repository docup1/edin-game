\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '20111111-1111-4111-8111-111111111111';
    u2 uuid := '20222222-2222-4222-8222-222222222222';
    u3 uuid := '20333333-3333-4333-8333-333333333333';
    g bigint; p2 bigint; p3 bigint; steal bigint; next_card bigint; other_card bigint;
    available jsonb; result jsonb;
BEGIN
    g := (api_create_game(u1,3,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL);
    PERFORM api_join_game(u3,g,NULL);
    PERFORM api_start_game(u1,g);
    SELECT id_player INTO p2 FROM players WHERE id_game=g AND user_id=u2;
    SELECT id_player INTO p3 FROM players WHERE id_game=g AND user_id=u3;
    SELECT c.id_card INTO steal FROM cards c JOIN card_templates t USING(id_card_template)
    WHERE c.id_game=g AND t.effect_program @> '[{"code":"STEAL_FROM_STABLE","side":"next"}]' LIMIT 1;
    SELECT c.id_card INTO next_card FROM cards c JOIN card_templates t USING(id_card_template)
    WHERE c.id_game=g AND t.effect_program='[]'::jsonb ORDER BY c.id_card LIMIT 1;
    SELECT c.id_card INTO other_card FROM cards c JOIN card_templates t USING(id_card_template)
    WHERE c.id_game=g AND t.effect_program='[]'::jsonb AND c.id_card<>next_card ORDER BY c.id_card LIMIT 1;
    PERFORM sp_move_card(p2,next_card,'stable');
    PERFORM sp_move_card(p3,other_card,'stable');
    PERFORM sp_move_card((SELECT id_player FROM players WHERE id_game=g AND user_id=u1),steal,'hand');
    SELECT e INTO available FROM jsonb_array_elements(api_get_game_state(u1,g)->'available') e
    WHERE (e->>'card_id')::bigint=steal;
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(available->'targets') t WHERE (t->>'id')::bigint=next_card)
       OR EXISTS (SELECT 1 FROM jsonb_array_elements(available->'targets') t WHERE (t->>'id')::bigint=other_card) THEN
        RAISE EXCEPTION 'Targets must match the next player: %', available;
    END IF;
    result := api_game_event(u1,g,'play',1,steal,next_card);
    IF result ? 'error' THEN RAISE EXCEPTION 'Valid target rejected: %',result; END IF;
END $$;
ROLLBACK;
