SELECT set_config('probe.game', :'game', false);
SELECT set_config('probe.actor', :'actor', false);
DO $$
DECLARE
    g bigint := current_setting('probe.game')::bigint;
    actor bigint := current_setting('probe.actor')::bigint;
    tpl bigint; draw_card bigint; shuffle_card bigint; jobs jsonb;
BEGIN
    INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
    VALUES ('Добор в начале хода','Возьмите две карты.','test://turn-draw/' || g,
        '[{"code":"TRIGGER_ON_TURN_START","effect":{"code":"DRAW_FROM_DECK","count":2}}]')
    RETURNING id_card_template INTO tpl;
    INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO draw_card;
    INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
    VALUES ('Перемешивание в начале хода','Перемешайте колоду.','test://turn-shuffle/' || g,
        '[{"code":"TRIGGER_ON_TURN_START","effect":{"code":"SHUFFLE_DECK"}}]')
    RETURNING id_card_template INTO tpl;
    INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO shuffle_card;

    -- Enter in reverse ID order to distinguish entry order from card creation order.
    PERFORM sp_move_card(actor,shuffle_card,'stable');
    PERFORM sp_move_card(actor,draw_card,'stable');
    jobs := _game_turn_jobs(g,actor);
    IF jsonb_array_length(jobs) <> 2 OR (jobs->0->>'source')::bigint <> shuffle_card
       OR (jobs->1->>'source')::bigint <> draw_card THEN
        RAISE EXCEPTION 'Incorrect entry order: %',jobs;
    END IF;
    PERFORM sp_move_card(actor,shuffle_card,'hand');
    PERFORM sp_move_card(actor,shuffle_card,'stable');
    jobs := _game_turn_jobs(g,actor);
    IF (jobs->0->>'source')::bigint <> draw_card OR (jobs->1->>'source')::bigint <> shuffle_card THEN
        RAISE EXCEPTION 'Reentered card must be last: %',jobs;
    END IF;
    -- Restore shuffle first for the browser log check.
    PERFORM sp_move_card(actor,draw_card,'hand');
    PERFORM sp_move_card(actor,draw_card,'stable');
END $$;
