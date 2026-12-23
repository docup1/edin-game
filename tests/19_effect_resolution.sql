\set ON_ERROR_STOP on
BEGIN;
CREATE FUNCTION pg_temp.make_card(g bigint, code text, program jsonb, unicorn boolean DEFAULT false)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE tpl bigint; c bigint;
BEGIN
    INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
    VALUES ('Проверка '||code,'Проверка', 'test://' || gen_random_uuid(),program)
    RETURNING id_card_template INTO tpl;
    INSERT INTO template_mechanics(id_card_template,id_mechanic)
    SELECT tpl,id_mechanic FROM mechanics WHERE mechanic_name::text=code
        OR (unicorn AND mechanic_name='COUNT_AS_UNICORN');
    INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
    RETURN c;
END $$;
DO $$
DECLARE
    u1 uuid := '19111111-1111-4111-8111-111111111111';
    u2 uuid := '19222222-2222-4222-8222-222222222222';
    u3 uuid := '19333333-3333-4333-8333-333333333333';
    g bigint; h bigint; guest bigint; third bigint; a bigint; b bigint; c bigint;
    result jsonb; view jsonb; before_hand integer; after_hand integer; turn_no bigint;
BEGIN
    IF (SELECT count(*) FROM mechanics) <> 21 OR
       (SELECT count(DISTINCT tm.id_mechanic) FROM template_mechanics tm JOIN card_templates t USING(id_card_template)
        WHERE t.img_link ~ '^starter://([1-9]|[1-9][0-9]|100)$') <> 21 THEN
        RAISE EXCEPTION 'Catalog must cover all 21 mechanics';
    END IF;
    g := (api_create_game(u1,3,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL); PERFORM api_join_game(u3,g,NULL); PERFORM api_start_game(u1,g);
    SELECT id_player INTO h FROM players WHERE id_game=g AND user_id=u1;
    SELECT id_player INTO guest FROM players WHERE id_game=g AND user_id=u2;
    SELECT id_player INTO third FROM players WHERE id_game=g AND user_id=u3;
    a := pg_temp.make_card(g,'TRIGGER_ON_TURN_START',
        '[{"code":"TRIGGER_ON_TURN_START","effect":{"code":"DRAW_FROM_DECK","count":1}}]',true);
    b := pg_temp.make_card(g,'TRIGGER_ON_TURN_START',
        '[{"code":"TRIGGER_ON_TURN_START","effect":{"code":"DRAW_FROM_DECK","count":1}}]',true);
    PERFORM sp_move_card(h,a,'stable'); PERFORM sp_move_card(h,b,'stable');
    PERFORM api_game_event(u1,g,'end',1,NULL,NULL);
    PERFORM api_game_event(u2,g,'end',2,NULL,NULL);
    SELECT count(*) INTO before_hand FROM player_cards WHERE id_player=h AND NOT is_public;
    result := api_game_event(u3,g,'end',3,NULL,NULL);
    IF result ? 'error' THEN RAISE EXCEPTION 'turn start failed: %',result; END IF;
    view := api_get_game_state(u1,g)->'choice';
    IF view->>'kind' <> 'order' OR jsonb_array_length(view->'options') <> 2 THEN
        RAISE EXCEPTION 'expected two ordered triggers: %',view;
    END IF;
    IF api_get_game_state(u2,g)->'choice' ? 'options' THEN RAISE EXCEPTION 'private choices leaked'; END IF;
    result := api_game_event(u2,g,'choose',4,NULL,1);
    IF result->>'error' <> 'no_pending_choice' THEN RAISE EXCEPTION 'wrong chooser accepted: %',result; END IF;
    result := api_game_event_v2(u1,g,'choose',4,NULL,2,'order-1');
    IF result ? 'error' THEN RAISE EXCEPTION 'order rejected: %',result; END IF;
    result := api_game_event_v2(u1,g,'choose',4,NULL,2,'order-1');
    IF result ? 'error' THEN RAISE EXCEPTION 'retry rejected: %',result; END IF;
    result := api_game_event_v2(u1,g,'choose',4,NULL,1,'order-1');
    IF result->>'error' <> 'request_conflict' THEN RAISE EXCEPTION 'request conflict accepted: %',result; END IF;
    SELECT count(*) INTO after_hand FROM player_cards WHERE id_player=h AND NOT is_public;
    IF after_hand <> before_hand+3 THEN RAISE EXCEPTION 'start triggers and normal draw: % -> %',before_hand,after_hand; END IF;
    IF EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game=g) THEN RAISE EXCEPTION 'resolution not cleared'; END IF;

    -- Reduce the hand to the normal limit before the next play.
    WHILE (SELECT count(*) FROM player_cards WHERE id_player=h AND NOT is_public) > 6 LOOP
        SELECT id_card INTO a FROM player_cards WHERE id_player=h AND NOT is_public LIMIT 1;
        PERFORM sp_move_card(NULL,a,'discard');
    END LOOP;

    -- The next player's private hand is visible only to that player.
    c := pg_temp.make_card(g,'DISCARD_FROM_HAND','[{"code":"DISCARD_FROM_HAND","side":"next"}]');
    PERFORM sp_move_card(h,c,'hand');
    result := api_game_event(u1,g,'play',4,c,NULL);
    IF result ? 'error' THEN RAISE EXCEPTION 'discard effect failed: %',result; END IF;
    view := api_get_game_state(u2,g)->'choice';
    IF view->>'code' <> 'DISCARD_FROM_HAND' OR NOT (view ? 'options')
       OR (api_get_game_state(u1,g)->'choice') ? 'options' THEN
        RAISE EXCEPTION 'private discard choice incorrect: %',view;
    END IF;
    result := api_game_event(u2,g,'choose',4,NULL,-1);
    IF result->>'error' <> 'invalid_target' THEN RAISE EXCEPTION 'invalid choice accepted: %',result; END IF;
    UPDATE game_effect_resolution SET deadline=clock_timestamp()-interval '1 second' WHERE id_game=g;
    IF api_process_game_timeouts(g) <> 1 THEN RAISE EXCEPTION 'choice timeout not processed'; END IF;
    IF NOT EXISTS (SELECT 1 FROM players WHERE id_player=guest AND disqualification_reason='choice_timeout') THEN
        RAISE EXCEPTION 'waiting player not disqualified';
    END IF;
    IF EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game=g) THEN RAISE EXCEPTION 'timed out choice stuck'; END IF;
    SELECT id_player,turn_number INTO a,turn_no FROM game_turn_action_state WHERE id_game=g;
    IF a <> third OR turn_no <> 5 THEN RAISE EXCEPTION 'wrong next turn: % / %',a,turn_no; END IF;

    -- A missing target must not prevent later effects.
    FOR a IN SELECT id_card FROM player_cards WHERE id_player=third AND is_public LOOP
        PERFORM sp_move_card(NULL,a,'discard');
    END LOOP;
    c := pg_temp.make_card(g,'SACRIFICE_FROM_STABLE',
        '[{"code":"SACRIFICE_FROM_STABLE","side":"self"},{"code":"DRAW_FROM_DECK","count":1}]');
    PERFORM sp_move_card(third,c,'hand');
    SELECT count(*) INTO before_hand FROM player_cards WHERE id_player=third AND NOT is_public;
    result := api_game_event(u3,g,'play',5,c,NULL);
    IF result ? 'error' THEN RAISE EXCEPTION 'no-target play failed: %',result; END IF;
    SELECT count(*) INTO after_hand FROM player_cards WHERE id_player=third AND NOT is_public;
    IF after_hand <> before_hand THEN RAISE EXCEPTION 'later draw did not resolve'; END IF;
    IF NOT EXISTS (SELECT 1 FROM game_effect_log WHERE id_game=g AND message LIKE '%нет допустимой цели') THEN
        RAISE EXCEPTION 'missing no-target log';
    END IF;
END $$;
DO $$
DECLARE
    u1 uuid := '19111111-1111-4111-8111-111111111111';
    u2 uuid := '19222222-2222-4222-8222-222222222222';
    g bigint; h bigint; guest bigint; c bigint; top_card bigint; inserted bigint; result jsonb;
BEGIN
    g := (api_create_game(u1,2,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL); PERFORM api_start_game(u1,g);
    SELECT id_player INTO h FROM players WHERE id_game=g AND user_id=u1;
    SELECT id_player INTO guest FROM players WHERE id_game=g AND user_id=u2;
    c := pg_temp.make_card(g,'DISCARD_FROM_HAND','[{"code":"DISCARD_FROM_HAND","side":"next"}]');
    PERFORM sp_move_card(h,c,'hand');
    result := api_game_event(u1,g,'play',1,c,NULL);
    IF result ? 'error' THEN RAISE EXCEPTION 'play failed: %',result; END IF;
    PERFORM api_leave_game(u2,g);
    IF EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game=g) THEN
        RAISE EXCEPTION 'empty choice remains after leaving';
    END IF;
    PERFORM _game_ensure_deck(g);
    SELECT id_card INTO top_card FROM game_deck_order WHERE id_game=g ORDER BY position,id_card LIMIT 1;
    inserted := pg_temp.make_card(g,'COUNT_AS_UNICORN','[]');
    PERFORM sp_move_card(h,inserted,'hand');
    PERFORM _game_move(inserted,NULL,'deck','2');
    IF (SELECT id_card FROM game_deck_order WHERE id_game=g ORDER BY position,id_card LIMIT 1) <> top_card
       OR (SELECT id_card FROM game_deck_order WHERE id_game=g ORDER BY position,id_card OFFSET 1 LIMIT 1) <> inserted THEN
        RAISE EXCEPTION 'incorrect deck position';
    END IF;
END $$;
ROLLBACK;
