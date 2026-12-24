\set ON_ERROR_STOP on
BEGIN;

CREATE FUNCTION pg_temp.starter_card(g bigint, n integer) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE c bigint;
BEGIN
    INSERT INTO cards(id_game,id_card_template)
    SELECT g,id_card_template FROM card_templates WHERE img_link = 'starter://' || n
    RETURNING id_card INTO STRICT c;
    RETURN c;
END $$;

DO $$
DECLARE
    u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid();
    g bigint; p1 bigint; p2 bigint; sacrifice bigint; discard1 bigint; discard2 bigint;
    target bigint; result jsonb; jobs jsonb; pending jsonb; hand_card bigint;
BEGIN
    g := (api_create_game(u1,2,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL);
    PERFORM api_start_game(u1,g);
    SELECT id_player INTO p1 FROM players WHERE id_game=g AND user_id=u1;
    SELECT id_player INTO p2 FROM players WHERE id_game=g AND user_id=u2;

    -- Existing hand penalties should produce one choice at the next turn start.
    discard1 := pg_temp.starter_card(g,91);
    discard2 := pg_temp.starter_card(g,92);
    PERFORM sp_move_card(p2,discard1,'stable');
    PERFORM sp_move_card(p2,discard2,'stable');
    jobs := _game_turn_jobs(g,p2);
    IF jsonb_array_length(jobs) <> 1 OR (jobs->0->>'source')::bigint <> discard1 THEN
        RAISE EXCEPTION 'Expected the oldest discard penalty only: %',jobs;
    END IF;

    sacrifice := pg_temp.starter_card(g,96);
    PERFORM sp_move_card(p1,sacrifice,'hand');
    result := api_game_event_v3(u1,g,'play',1,sacrifice,NULL,'play',NULL);
    IF result ? 'error' THEN RAISE EXCEPTION 'Play failed: %',result; END IF;
    result := api_game_event_v3(u1,g,'choose',1,NULL,NULL,'place',p2);
    IF result ? 'error' THEN RAISE EXCEPTION 'Placement failed: %',result; END IF;
    SELECT r.pending INTO pending FROM game_effect_resolution r WHERE r.id_game=g;
    IF pending->'effect'->>'code' IS DISTINCT FROM 'SACRIFICE_FROM_STABLE' THEN
        RAISE EXCEPTION 'Expected sacrifice on entry: %',pending;
    END IF;
    SELECT pc.id_card INTO target FROM player_cards pc JOIN cards c USING(id_card)
    WHERE pc.id_player=p2 AND pc.is_public AND EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
        WHERE tm.id_card_template=c.id_card_template AND m.mechanic_name='COUNT_AS_UNICORN'
    ) LIMIT 1;
    IF target IS NULL THEN RAISE EXCEPTION 'No starting unicorn'; END IF;
    result := api_game_event_v3(u2,g,'choose',1,NULL,target,'sacrifice',NULL);
    IF result ? 'error' THEN RAISE EXCEPTION 'Sacrifice failed: %',result; END IF;
    IF (SELECT turn_number FROM game_turn_action_state WHERE id_game=g) <> 2 THEN
        RAISE EXCEPTION 'Turn did not advance';
    END IF;
    SELECT r.pending INTO pending FROM game_effect_resolution r WHERE r.id_game=g;
    IF pending->'effect'->>'code' IS DISTINCT FROM 'DISCARD_FROM_HAND' THEN
        RAISE EXCEPTION 'Expected one hand discard at turn start: %',pending;
    END IF;
    SELECT id_card INTO hand_card FROM player_cards WHERE id_player=p2 AND NOT is_public LIMIT 1;
    result := api_game_event_v3(u2,g,'choose',2,NULL,hand_card,'discard',NULL);
    IF result ? 'error' THEN RAISE EXCEPTION 'Discard failed: %',result; END IF;
    IF EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game=g) THEN
        RAISE EXCEPTION 'A second penalty is still waiting';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM player_cards WHERE id_card=sacrifice AND id_player=p2 AND is_public) THEN
        RAISE EXCEPTION 'The penalty should remain in the stable';
    END IF;
END $$;
ROLLBACK;
