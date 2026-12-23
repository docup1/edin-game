\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '22111111-1111-4111-8111-111111111111';
    u2 uuid := '22222222-2222-4222-8222-222222222222';
    u3 uuid := '22333333-3333-4333-8333-333333333333';
    u4 uuid := '22444444-4444-4444-8444-444444444444';
    g bigint; p2 bigint; p3 bigint; p4 bigint; tpl bigint; card bigint; n integer;
BEGIN
    g := (api_create_game(u1,4,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL); PERFORM api_join_game(u3,g,NULL); PERFORM api_join_game(u4,g,NULL);
    PERFORM api_start_game(u1,g);
    SELECT id_player INTO p2 FROM players WHERE id_game=g AND user_id=u2;
    SELECT id_player INTO p3 FROM players WHERE id_game=g AND user_id=u3;
    SELECT id_player INTO p4 FROM players WHERE id_game=g AND user_id=u4;
    INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
    VALUES ('Триггер начала','Тест','test://timeout/' || gen_random_uuid(),
        '[{"code":"TRIGGER_ON_TURN_START","effect":{"code":"DRAW_FROM_DECK","count":1}}]')
    RETURNING id_card_template INTO tpl;
    INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO card;
    PERFORM sp_move_card(p3,card,'stable');
    INSERT INTO game_player_modifiers(id_game,id_player,skip_turns) VALUES(g,p2,1);
    SELECT count(*) INTO n FROM player_cards WHERE id_player=p3 AND NOT is_public;
    UPDATE game_turn_action_state SET turn_started_at=clock_timestamp()-interval '6 minutes' WHERE id_game=g;
    IF api_process_game_timeouts(g) <> 1 THEN RAISE EXCEPTION 'Timeout not processed'; END IF;
    IF (SELECT id_player FROM game_turn_action_state WHERE id_game=g) IS DISTINCT FROM p3 OR
       (SELECT turn_number FROM game_turn_action_state WHERE id_game=g) <> 3 THEN
        RAISE EXCEPTION 'Timeout did not skip the next player';
    END IF;
    IF (SELECT count(*) FROM player_cards WHERE id_player=p3 AND NOT is_public) <> n+2 THEN
        RAISE EXCEPTION 'Turn start trigger did not resolve after timeout';
    END IF;
END $$;
ROLLBACK;
