\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '23111111-1111-4111-8111-111111111111';
    u2 uuid := '23222222-2222-4222-8222-222222222222';
    u3 uuid := '23333333-3333-4333-8333-333333333333';
    u4 uuid := '23444444-4444-4444-8444-444444444444';
    g bigint; p1 bigint; p2 bigint; p3 bigint; c2 bigint; c3 bigint; action_card bigint; tpl bigint;
    result jsonb; choice jsonb;
BEGIN
    g := (api_create_game(u1,4,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL); PERFORM api_join_game(u3,g,NULL); PERFORM api_join_game(u4,g,NULL);
    PERFORM api_start_game(u1,g);
    SELECT id_player INTO p1 FROM players WHERE id_game=g AND user_id=u1;
    SELECT id_player INTO p2 FROM players WHERE id_game=g AND user_id=u2;
    SELECT id_player INTO p3 FROM players WHERE id_game=g AND user_id=u3;
    SELECT id_card INTO c2 FROM player_cards WHERE id_player=p2 AND is_public LIMIT 1;
    SELECT id_card INTO c3 FROM player_cards WHERE id_player=p3 AND is_public LIMIT 1;
    INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
    VALUES ('Кража','Выбор соперника','test://opponent/' || gen_random_uuid(),
        '[{"code":"STEAL_FROM_STABLE","side":"opponent"}]') RETURNING id_card_template INTO tpl;
    INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO action_card;
    PERFORM sp_move_card(p1,action_card,'hand');
    result := api_game_event_v3(u1,g,'play',1,action_card,NULL,'play',NULL);
    choice := api_get_game_state(u1,g)->'choice';
    IF result ? 'error' OR choice->>'kind' <> 'player_card'
       OR jsonb_array_length(choice->'players') <> 3
       OR (api_get_game_state(u2,g)->'choice') ? 'options' THEN
        RAISE EXCEPTION 'Invalid opponent choice: % / %',result,choice;
    END IF;
    result := api_game_event_v3(u1,g,'choose',1,NULL,c2,'wrong-owner',p3);
    IF result->>'error' IS DISTINCT FROM 'invalid_target' THEN
        RAISE EXCEPTION 'Mismatched owner accepted: %',result;
    END IF;
    result := api_game_event_v3(u1,g,'choose',1,NULL,c3,'choose',p3);
    IF result ? 'error' OR NOT EXISTS (
        SELECT 1 FROM player_cards WHERE id_card=c3 AND id_player=p1 AND is_public
    ) THEN RAISE EXCEPTION 'Selected card was not stolen: %',result; END IF;
    result := api_game_event_v3(u1,g,'choose',1,NULL,c3,'choose',p3);
    IF result ? 'error' THEN RAISE EXCEPTION 'Retry failed: %',result; END IF;
    result := api_game_event_v3(u1,g,'choose',1,NULL,c3,'choose',p2);
    IF result->>'error' IS DISTINCT FROM 'request_conflict' THEN
        RAISE EXCEPTION 'Changed retry accepted: %',result;
    END IF;
END $$;
ROLLBACK;
