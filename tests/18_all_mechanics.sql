\set ON_ERROR_STOP on
BEGIN;
CREATE FUNCTION pg_temp.effect_card(g bigint, code text, program jsonb DEFAULT NULL, permanent boolean DEFAULT false)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE tpl bigint; card bigint;
BEGIN
    INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
    VALUES ('Тест ' || code,'Тестовый эффект','test://' || gen_random_uuid(),
        COALESCE(program,CASE WHEN code = 'COUNT_AS_UNICORN' THEN '[]'::jsonb
            ELSE jsonb_build_array(_game_default_effect(code)) END)) RETURNING id_card_template INTO tpl;
    INSERT INTO template_mechanics(id_card_template,id_mechanic)
    SELECT tpl,id_mechanic FROM mechanics WHERE mechanic_name::text = code
        OR (permanent AND mechanic_name = 'COUNT_AS_UNICORN') ON CONFLICT DO NOTHING;
    INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO card;
    RETURN card;
END $$;

CREATE FUNCTION pg_temp.answer(g bigint, preferred bigint DEFAULT NULL) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE r game_effect_resolution%ROWTYPE; u uuid; view jsonb; picked bigint; result jsonb; n integer := 0;
BEGIN
    LOOP
        SELECT * INTO r FROM game_effect_resolution WHERE id_game = g;
        EXIT WHEN NOT FOUND OR r.pending IS NULL;
        SELECT user_id INTO u FROM players WHERE id_player = r.chooser;
        view := api_get_game_state(u,g)->'choice';
        SELECT (e->>'id')::bigint INTO picked FROM jsonb_array_elements(view->'options') e
        ORDER BY CASE WHEN (e->>'id')::bigint = preferred THEN 0 ELSE 1 END LIMIT 1;
        IF picked IS NULL THEN RAISE EXCEPTION 'No choices: %',view; END IF;
        result := api_game_event(u,g,'choose',(api_get_game_state(u,g)->>'turn')::bigint,NULL,picked);
        IF result ? 'error' THEN RAISE EXCEPTION 'Choice failed: % / %',result,view; END IF;
        n := n+1;
        IF n > 30 THEN RAISE EXCEPTION 'Choice loop'; END IF;
    END LOOP;
END $$;

DO $$
DECLARE
    u1 uuid := '18111111-1111-4111-8111-111111111111';
    u2 uuid := '18222222-2222-4222-8222-222222222222';
    code text; g bigint; host bigint; guest bigint; card bigint; target bigint; own bigint; hand bigint;
    x bigint; result jsonb; program jsonb; permanent boolean; before_count integer; turn_no bigint;
BEGIN
    FOR code IN SELECT mechanic_name::text FROM mechanics ORDER BY id_mechanic LOOP
        g := (api_create_game(u1,2,NULL)->>'game_id')::bigint;
        PERFORM api_join_game(u2,g,NULL);
        PERFORM api_start_game(u1,g);
        SELECT id_player INTO host FROM players WHERE id_game=g AND user_id=u1;
        SELECT id_player INTO guest FROM players WHERE id_game=g AND user_id=u2;
        FOR x IN SELECT pc.id_card FROM player_cards pc JOIN players p USING(id_player) WHERE p.id_game=g LOOP
            PERFORM sp_move_card(NULL,x,'discard');
        END LOOP;
        own := pg_temp.effect_card(g,'COUNT_AS_UNICORN');
        target := pg_temp.effect_card(g,'COUNT_AS_UNICORN');
        hand := pg_temp.effect_card(g,'COUNT_AS_UNICORN');
        PERFORM sp_move_card(host,own,'stable');
        PERFORM sp_move_card(guest,target,'stable');
        PERFORM sp_move_card(guest,hand,'hand');
        permanent := code IN ('COUNT_AS_UNICORN','PROTECT_STABLE','RESTRICT_CARD_PLAY','EXTRA_ACTION',
            'TRIGGER_ON_TURN_START','TRIGGER_ON_ENTER_STABLE','TRIGGER_ON_LEAVE_STABLE');
        program := CASE
            WHEN code = 'COUNT_AS_UNICORN' THEN '[]'::jsonb
            WHEN code IN ('SACRIFICE_FROM_STABLE') THEN '[{"code":"SACRIFICE_FROM_STABLE","side":"self"}]'::jsonb
            ELSE jsonb_build_array(_game_default_effect(code)) END;
        card := pg_temp.effect_card(g,code,program,permanent);
        PERFORM sp_move_card(host,card,'hand');
        SELECT count(*) INTO before_count FROM player_cards WHERE id_player=host AND NOT is_public;
        result := api_game_event(u1,g,'play',1,card,CASE WHEN code='STEAL_FROM_STABLE' THEN target END);
        IF result ? 'error' THEN RAISE EXCEPTION '% play failed: %',code,result; END IF;
        IF EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game=g AND pending IS NOT NULL) THEN
            PERFORM pg_temp.answer(g,CASE WHEN code IN ('SACRIFICE_FROM_STABLE') THEN own
                WHEN code='DISCARD_FROM_HAND' THEN hand
                WHEN code IN ('MOVE_TO_HAND','MOVE_TO_STABLE','SEARCH_IN_DISCARD') THEN NULL ELSE target END);
        END IF;
        CASE code
          WHEN 'MOVE_TO_DECK' THEN
            IF NOT EXISTS (SELECT 1 FROM player_cards WHERE id_card=target AND id_player=guest AND NOT is_public) THEN RAISE EXCEPTION '% failed: top card was not drawn',code; END IF;
          WHEN 'MOVE_TO_HAND' THEN
            IF NOT EXISTS (SELECT 1 FROM player_cards WHERE id_player=host AND NOT is_public AND id_card<>card) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'MOVE_TO_STABLE' THEN
            IF (SELECT count(*) FROM player_cards WHERE id_player=host AND is_public) <> 2 THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'MOVE_TO_DISCARD' THEN
            IF NOT EXISTS (SELECT 1 FROM discard WHERE id_card=target) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'RETURN_TO_HAND' THEN
            IF NOT EXISTS (SELECT 1 FROM player_cards WHERE id_card=target AND id_player=guest AND NOT is_public) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'DRAW_FROM_DECK' THEN
            IF (SELECT count(*) FROM player_cards WHERE id_player=host AND NOT is_public) <> before_count THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'DISCARD_FROM_HAND' THEN
            IF NOT EXISTS (SELECT 1 FROM discard WHERE id_card=hand) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'SACRIFICE_FROM_STABLE' THEN
            IF NOT EXISTS (SELECT 1 FROM discard WHERE id_card=own) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'DESTROY_IN_STABLE' THEN
            IF NOT EXISTS (SELECT 1 FROM discard WHERE id_card=target) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'STEAL_FROM_STABLE' THEN
            IF NOT EXISTS (SELECT 1 FROM player_cards WHERE id_card=target AND id_player=host AND is_public) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'SEARCH_IN_DECK', 'SEARCH_IN_DISCARD' THEN
            IF (SELECT count(*) FROM player_cards WHERE id_player=host AND NOT is_public) <> 1 THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'SHUFFLE_DECK' THEN
            IF NOT EXISTS (SELECT 1 FROM game_effect_log WHERE id_game=g AND message='Колода перемешана') THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'SKIP_PLAYER_TURN' THEN
            SELECT turn_number INTO turn_no FROM game_turn_action_state WHERE id_game=g;
            IF turn_no <> 3 THEN RAISE EXCEPTION '% failed: %',code,turn_no; END IF;
          WHEN 'PROTECT_STABLE' THEN
            IF jsonb_array_length(_game_candidates(g,guest,'{"code":"DESTROY_IN_STABLE","side":"next"}')) <> 0 THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'RESTRICT_CARD_PLAY' THEN
            x := pg_temp.effect_card(g,'STEAL_FROM_STABLE');
            IF NOT _game_play_blocked(g,guest,x) THEN RAISE EXCEPTION '% failed',code; END IF;
            PERFORM sp_move_card(guest,x,'hand');
            result := api_game_event(u2,g,'play',2,x,NULL);
            IF result->>'error' IS DISTINCT FROM 'card_restricted' THEN RAISE EXCEPTION '% play not blocked: %',code,result; END IF;
          WHEN 'TRIGGER_ON_TURN_START' THEN
            PERFORM api_game_event(u2,g,'end',2,NULL,NULL);
            IF NOT EXISTS (SELECT 1 FROM game_effect_log WHERE id_game=g AND message=format('Игрок #%s берёт карты из колоды',host)) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'TRIGGER_ON_ENTER_STABLE' THEN
            IF NOT EXISTS (SELECT 1 FROM game_effect_log WHERE id_game=g AND message=format('Игрок #%s берёт карты из колоды',host)) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'TRIGGER_ON_LEAVE_STABLE' THEN
            PERFORM api_game_event(u2,g,'end',2,NULL,NULL);
            x := pg_temp.effect_card(g,'RETURN_TO_HAND','[{"code":"RETURN_TO_HAND","side":"self"}]');
            PERFORM sp_move_card(host,x,'hand');
            result := api_game_event(u1,g,'play',3,x,NULL);
            IF result ? 'error' THEN RAISE EXCEPTION '% return play failed: %',code,result; END IF;
            PERFORM pg_temp.answer(g,card);
            IF NOT EXISTS (SELECT 1 FROM game_effect_log WHERE id_game=g AND message=format('Игрок #%s берёт карты из колоды',host)) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'COUNT_AS_UNICORN' THEN
            IF NOT EXISTS (SELECT 1 FROM player_cards WHERE id_card=card AND id_player=host AND is_public) THEN RAISE EXCEPTION '% failed',code; END IF;
          WHEN 'EXTRA_ACTION' THEN
            IF _api_game_action_limit(host) <> 2 THEN RAISE EXCEPTION '% failed',code; END IF;
        END CASE;
    END LOOP;
END $$;
ROLLBACK;
