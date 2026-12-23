\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '21111111-1111-4111-8111-111111111111';
    u2 uuid := '21222222-2222-4222-8222-222222222222';
    u3 uuid := '21333333-3333-4333-8333-333333333333';
    u4 uuid := '21444444-4444-4444-8444-444444444444';
    g bigint; p1 bigint; p2 bigint; p3 bigint; p4 bigint; card bigint; tpl bigint;
    result jsonb; state jsonb;
BEGIN
    g := (api_create_game(u1,4,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL); PERFORM api_join_game(u3,g,NULL); PERFORM api_join_game(u4,g,NULL);
    PERFORM api_start_game(u1,g);
    SELECT id_player INTO p1 FROM players WHERE id_game=g AND user_id=u1;
    SELECT id_player INTO p2 FROM players WHERE id_game=g AND user_id=u2;
    SELECT id_player INTO p3 FROM players WHERE id_game=g AND user_id=u3;
    SELECT id_player INTO p4 FROM players WHERE id_game=g AND user_id=u4;
    PERFORM api_leave_game(u2,g);
    IF NOT _api_player_disqualified(g,p2) THEN RAISE EXCEPTION 'Departed player remains active'; END IF;
    IF EXISTS (SELECT 1 FROM player_cards WHERE id_player=p2 AND NOT is_public) OR
       NOT EXISTS (SELECT 1 FROM player_cards WHERE id_player=p2 AND is_public) THEN
        RAISE EXCEPTION 'Departed hand or stable is incorrect';
    END IF;
    result := api_game_event(u1,g,'end',1);
    IF result ? 'error' OR (SELECT id_player FROM game_turn_action_state WHERE id_game=g) <> p3 THEN
        RAISE EXCEPTION 'Turn did not skip departed player: %',result;
    END IF;
    PERFORM api_leave_game(u3,g);
    IF (SELECT id_player FROM game_turn_action_state WHERE id_game=g) <> p4 THEN
        RAISE EXCEPTION 'Current player leaving did not advance turn';
    END IF;
    PERFORM api_leave_game(u4,g);
    IF (SELECT winner_id FROM games WHERE id_game=g) IS DISTINCT FROM p1 THEN
        RAISE EXCEPTION 'Last active player did not win';
    END IF;
    PERFORM api_leave_game(u2,g);

    -- The next player leaves while choosing which card to discard.
    g := (api_create_game(u1,3,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL); PERFORM api_join_game(u3,g,NULL); PERFORM api_start_game(u1,g);
    SELECT id_player INTO p1 FROM players WHERE id_game=g AND user_id=u1;
    SELECT id_player INTO p2 FROM players WHERE id_game=g AND user_id=u2;
    SELECT id_player INTO p3 FROM players WHERE id_game=g AND user_id=u3;
    INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
    VALUES ('Тест выхода','Тест','test://departure/' || gen_random_uuid(),
        '[{"code":"DISCARD_FROM_HAND","side":"next"}]') RETURNING id_card_template INTO tpl;
    INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO card;
    PERFORM sp_move_card(p1,card,'hand');
    result := api_game_event(u1,g,'play',1,card,NULL);
    state := api_get_game_state(u2,g);
    IF result ? 'error' OR (state->'choice'->>'waiting_for')::bigint IS DISTINCT FROM p2 THEN
        RAISE EXCEPTION 'Expected next player choice: % / %',result,state->'choice';
    END IF;
    PERFORM api_leave_game(u2,g);
    IF EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game=g) OR
       (SELECT id_player FROM game_turn_action_state WHERE id_game=g) <> p3 THEN
        RAISE EXCEPTION 'Leaving chooser left the game waiting';
    END IF;
END $$;
ROLLBACK;
