-- Rules engine. All mutations run under the game row lock in api_game_event.
CREATE OR REPLACE FUNCTION _game_log(g bigint, msg text) RETURNS void
LANGUAGE sql AS $$ INSERT INTO game_effect_log(id_game, message) VALUES (g, msg) $$;

CREATE OR REPLACE FUNCTION _game_ensure_deck(g bigint) RETURNS void
LANGUAGE sql AS $$
    INSERT INTO game_deck_order(id_card, id_game, position)
    SELECT c.id_card, g, COALESCE((SELECT max(position) FROM game_deck_order WHERE id_game = g), 0)
           + row_number() OVER (ORDER BY c.id_card)
    FROM cards c
    WHERE c.id_game = g
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM game_deck_order o WHERE o.id_card = c.id_card)
    ON CONFLICT DO NOTHING
$$;

CREATE OR REPLACE FUNCTION _game_shuffle_deck(g bigint) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM game_deck_order WHERE id_game = g;
    INSERT INTO game_deck_order(id_card, id_game, position)
    SELECT c.id_card, g, row_number() OVER (ORDER BY random())
    FROM cards c WHERE c.id_game = g
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card);
END $$;

CREATE OR REPLACE FUNCTION sp_move_card(p_id_player bigint, p_id_card bigint, p_zone text)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE g bigint;
BEGIN
    SELECT id_game INTO g FROM cards WHERE id_card = p_id_card;
    IF g IS NULL THEN RAISE EXCEPTION 'card not found'; END IF;
    IF p_zone NOT IN ('hand','stable','deck','discard') THEN RAISE EXCEPTION 'invalid zone'; END IF;
    IF p_zone IN ('hand','stable') AND NOT EXISTS (
        SELECT 1 FROM players WHERE id_player = p_id_player AND id_game = g
    ) THEN RAISE EXCEPTION 'invalid player'; END IF;
    DELETE FROM player_cards WHERE id_card = p_id_card;
    DELETE FROM discard WHERE id_card = p_id_card;
    DELETE FROM game_deck_order WHERE id_card = p_id_card;
    IF p_zone IN ('hand','stable') THEN
        INSERT INTO player_cards(id_player,id_card,is_public) VALUES (p_id_player,p_id_card,p_zone = 'stable');
    ELSIF p_zone = 'discard' THEN
        INSERT INTO discard(id_card,position) VALUES (p_id_card, COALESCE((SELECT max(position) FROM discard),0)+1);
    ELSE
        INSERT INTO game_deck_order(id_card,id_game,position)
        VALUES (p_id_card,g,COALESCE((SELECT max(position) FROM game_deck_order WHERE id_game = g),0)+1);
    END IF;
END $$;

CREATE OR REPLACE FUNCTION sp_draw(p_id_game bigint, p_id_player bigint)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE picked bigint;
BEGIN
    PERFORM _game_ensure_deck(p_id_game);
    SELECT id_card INTO picked FROM game_deck_order WHERE id_game = p_id_game ORDER BY position, id_card LIMIT 1;
    IF picked IS NOT NULL THEN PERFORM sp_move_card(p_id_player,picked,'hand'); END IF;
    RETURN picked;
END $$;

CREATE OR REPLACE FUNCTION _game_program(card bigint) RETURNS jsonb
LANGUAGE sql STABLE AS $$
    SELECT _template_effect_program(c.id_card_template) FROM cards c WHERE c.id_card = card
$$;

CREATE OR REPLACE FUNCTION _game_trigger_jobs(card bigint, owner_id bigint, event_code text)
RETURNS jsonb LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'actor',owner_id,'source',card,'effect',e->'effect') ORDER BY ord),'[]'::jsonb)
    FROM jsonb_array_elements(_game_program(card)) WITH ORDINALITY AS x(e,ord)
    WHERE e->>'code' = event_code AND e ? 'effect'
$$;

CREATE OR REPLACE FUNCTION _game_group_jobs(jobs jsonb, owner_id bigint) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN jsonb_array_length(jobs) > 1
        THEN jsonb_build_array(jsonb_build_object('actor',owner_id,'order',jobs))
        ELSE jobs END
$$;

-- Simultaneous events resolve in seating order, starting with the active player.
CREATE OR REPLACE FUNCTION _game_order_owners(g bigint, jobs jsonb) RETURNS jsonb
LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(j ORDER BY
        CASE WHEN p.move_order >= active.move_order THEN 0 ELSE 1 END,
        p.move_order, ord),'[]'::jsonb)
    FROM jsonb_array_elements(jobs) WITH ORDINALITY AS x(j,ord)
    JOIN players p ON p.id_player = (j->>'actor')::bigint
    JOIN game_turn_action_state ts ON ts.id_game = g
    JOIN players active ON active.id_player = ts.id_player
$$;

-- Moving a card emits leave and enter events for the respective controllers.
CREATE OR REPLACE FUNCTION _game_recipient(g bigint, actor bigint, effect jsonb)
RETURNS bigint LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN effect->>'recipient' = 'next' THEN _api_next_active_player(g,actor) ELSE actor END
$$;

CREATE OR REPLACE FUNCTION _game_move(card bigint, recipient bigint, zone text, deck_position text DEFAULT 'bottom')
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE old_owner bigint; new_owner bigint; g bigint; jobs jsonb := '[]'; part jsonb; boundary bigint;
BEGIN
    SELECT id_game INTO g FROM cards WHERE id_card = card;
    SELECT id_player INTO old_owner FROM player_cards WHERE id_card = card AND is_public;
    PERFORM sp_move_card(recipient,card,zone);
    IF zone = 'deck' AND deck_position = 'top' THEN
        UPDATE game_deck_order SET position = COALESCE(
            (SELECT min(position) FROM game_deck_order WHERE id_game = g AND id_card <> card), 0) - 1
        WHERE id_card = card;
    ELSIF zone = 'deck' AND deck_position ~ '^[1-9][0-9]{0,5}$' THEN
        SELECT position INTO boundary FROM game_deck_order
        WHERE id_game = g AND id_card <> card ORDER BY position,id_card
        OFFSET (deck_position::integer - 1) LIMIT 1;
        IF boundary IS NOT NULL THEN
            UPDATE game_deck_order SET position = position + 1
            WHERE id_game = g AND id_card <> card AND position >= boundary;
            UPDATE game_deck_order SET position = boundary WHERE id_card = card;
        END IF;
    END IF;
    IF zone = 'stable' THEN new_owner := recipient; END IF;
    IF old_owner IS DISTINCT FROM new_owner THEN
        IF old_owner IS NOT NULL THEN
            part := _game_trigger_jobs(card,old_owner,'TRIGGER_ON_LEAVE_STABLE');
            jobs := jobs || _game_group_jobs(part,old_owner);
        END IF;
        IF new_owner IS NOT NULL THEN
            part := _game_trigger_jobs(card,new_owner,'TRIGGER_ON_ENTER_STABLE');
            jobs := jobs || _game_group_jobs(part,new_owner);
        END IF;
    END IF;
    RETURN _game_order_owners(g,jobs);
END $$;

CREATE OR REPLACE FUNCTION _game_candidates(g bigint, actor bigint, effect jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE
    code text := effect->>'code'; zone text := effect->>'zone'; side text := COALESCE(effect->>'side','any');
    next_id bigint := _api_next_active_player(g,actor); result jsonb;
BEGIN
    IF code = 'DISCARD_FROM_HAND' THEN zone := 'hand';
    ELSIF code IN ('SEARCH_IN_DECK') THEN zone := 'deck';
    ELSIF code IN ('SEARCH_IN_DISCARD') THEN zone := 'discard';
    ELSIF code IN ('SACRIFICE_FROM_STABLE','DESTROY_IN_STABLE','STEAL_FROM_STABLE','RETURN_TO_HAND') THEN zone := 'stable';
    END IF;
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',c.id_card,'label',t.card_name,'owner',pc.id_player)
                              ORDER BY t.card_name,c.id_card),'[]'::jsonb)
    INTO result
    FROM _cards_in_zone(g,zone) z(id_card)
    JOIN cards c USING(id_card) JOIN card_templates t USING(id_card_template)
    LEFT JOIN player_cards pc USING(id_card)
    WHERE (zone NOT IN ('hand','stable') OR (
        (side = 'any' OR (side = 'self' AND pc.id_player = actor)
          OR (side = 'next' AND pc.id_player = next_id)
          OR (side = 'opponent' AND pc.id_player <> actor)
          OR (side = 'selected' AND pc.id_player = (effect->>'selected_player')::bigint))
        AND NOT _api_player_disqualified(g,pc.id_player)))
      AND (COALESCE(effect->>'filter','') <> 'unicorn' OR EXISTS (
          SELECT 1 FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
          WHERE tm.id_card_template = c.id_card_template AND m.mechanic_name = 'COUNT_AS_UNICORN'))
      AND (zone <> 'stable' OR pc.id_player = actor OR NOT EXISTS (
          SELECT 1 FROM player_cards shield JOIN cards sc USING(id_card)
          JOIN template_mechanics tm USING(id_card_template) JOIN mechanics m USING(id_mechanic)
          WHERE shield.id_player = pc.id_player AND shield.is_public AND m.mechanic_name = 'PROTECT_STABLE'));
    RETURN result;
END $$;

CREATE OR REPLACE FUNCTION _game_choice_owner(g bigint, actor bigint, effect jsonb)
RETURNS bigint LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN effect->>'code' = 'DISCARD_FROM_HAND' OR effect->>'zone' = 'hand'
        THEN CASE effect->>'side'
            WHEN 'next' THEN _api_next_active_player(g,actor)
            WHEN 'selected' THEN (effect->>'selected_player')::bigint
            ELSE actor END
        ELSE actor END
$$;

-- Only expose player identities here. Hand contents stay with their owner.
CREATE OR REPLACE FUNCTION _game_opponents(g bigint, actor bigint, effect jsonb)
RETURNS jsonb LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',p.id_player,
        'label','Игрок #' || p.id_player) ORDER BY p.move_order),'[]'::jsonb)
    FROM players p
    WHERE p.id_game = g AND p.id_player <> actor AND NOT _api_player_disqualified(g,p.id_player)
      AND (effect->>'code' = 'SKIP_PLAYER_TURN' OR EXISTS (
          SELECT 1 FROM jsonb_array_elements(_game_candidates(g,actor,effect)) c
          WHERE (c->>'owner')::bigint = p.id_player))
$$;

CREATE OR REPLACE FUNCTION _game_turn_jobs(g bigint, owner_id bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE AS $$
DECLARE r record; jobs jsonb := '[]';
BEGIN
    FOR r IN SELECT id_card FROM player_cards WHERE id_player = owner_id AND is_public ORDER BY id_card LOOP
        jobs := jobs || _game_trigger_jobs(r.id_card,owner_id,'TRIGGER_ON_TURN_START');
    END LOOP;
    RETURN _game_group_jobs(jobs,owner_id);
END $$;

CREATE OR REPLACE FUNCTION _game_effect_label(code text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE code
      WHEN 'MOVE_TO_DECK' THEN 'Перемещение в колоду'
      WHEN 'MOVE_TO_HAND' THEN 'Передача в руку'
      WHEN 'MOVE_TO_STABLE' THEN 'Перемещение в стойло'
      WHEN 'MOVE_TO_DISCARD' THEN 'Перемещение в сброс'
      WHEN 'RETURN_TO_HAND' THEN 'Возврат в руку'
      WHEN 'DRAW_FROM_DECK' THEN 'Добор'
      WHEN 'DISCARD_FROM_HAND' THEN 'Сброс с руки'
      WHEN 'SACRIFICE_FROM_STABLE' THEN 'Жертва'
      WHEN 'DESTROY_IN_STABLE' THEN 'Уничтожение'
      WHEN 'STEAL_FROM_STABLE' THEN 'Кража'
      WHEN 'SEARCH_IN_DECK' THEN 'Поиск в колоде'
      WHEN 'SEARCH_IN_DISCARD' THEN 'Поиск в сбросе'
      WHEN 'SHUFFLE_DECK' THEN 'Перемешивание'
      WHEN 'SKIP_PLAYER_TURN' THEN 'Пропуск хода'
      WHEN 'PROTECT_STABLE' THEN 'Защита стойла'
      WHEN 'RESTRICT_CARD_PLAY' THEN 'Запрет розыгрыша'
      WHEN 'TRIGGER_ON_TURN_START' THEN 'Начало хода'
      WHEN 'TRIGGER_ON_ENTER_STABLE' THEN 'Вход в стойло'
      WHEN 'TRIGGER_ON_LEAVE_STABLE' THEN 'Выход из стойла'
      WHEN 'COUNT_AS_UNICORN' THEN 'Единорог'
      WHEN 'EXTRA_ACTION' THEN 'Дополнительное действие'
      ELSE COALESCE(code,'Эффект') END
$$;

CREATE OR REPLACE FUNCTION _game_apply_selected(g bigint, actor bigint, effect jsonb, card bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE code text := effect->>'code'; owner_id bigint; jobs jsonb := '[]';
BEGIN
    SELECT id_player INTO owner_id FROM player_cards WHERE id_card = card AND is_public;
    CASE code
        WHEN 'MOVE_TO_DECK' THEN jobs := _game_move(card,NULL,'deck',COALESCE(effect->>'position','bottom'));
        WHEN 'MOVE_TO_HAND' THEN jobs := _game_move(card,_game_recipient(g,actor,effect),'hand');
        WHEN 'MOVE_TO_STABLE' THEN jobs := _game_move(card,_game_recipient(g,actor,effect),'stable');
        WHEN 'MOVE_TO_DISCARD' THEN jobs := _game_move(card,NULL,'discard');
        WHEN 'RETURN_TO_HAND' THEN jobs := _game_move(card,owner_id,'hand');
        WHEN 'SACRIFICE_FROM_STABLE' THEN jobs := _game_move(card,NULL,'discard');
        WHEN 'DESTROY_IN_STABLE' THEN jobs := _game_move(card,NULL,'discard');
        WHEN 'STEAL_FROM_STABLE' THEN jobs := _game_move(card,actor,'stable');
        WHEN 'DISCARD_FROM_HAND' THEN jobs := _game_move(card,NULL,'discard');
        WHEN 'SEARCH_IN_DECK' THEN jobs := _game_move(card,actor,'hand');
        WHEN 'SEARCH_IN_DISCARD' THEN jobs := _game_move(card,actor,'hand');
        ELSE RAISE EXCEPTION 'unsupported selected effect %', code;
    END CASE;
    IF COALESCE((effect->>'shuffle_after')::boolean,false) THEN PERFORM _game_shuffle_deck(g); END IF;
    -- The log does not reveal the identity of cards from private zones.
    PERFORM _game_log(g,format('Игрок #%s: %s',actor,CASE code
        WHEN 'MOVE_TO_DECK' THEN 'карта перемещена в колоду'
        WHEN 'MOVE_TO_HAND' THEN 'карта передана в руку'
        WHEN 'MOVE_TO_STABLE' THEN 'карта перемещена в стойло'
        WHEN 'MOVE_TO_DISCARD' THEN 'карта отправлена в сброс'
        WHEN 'RETURN_TO_HAND' THEN 'карта возвращена в руку'
        WHEN 'DISCARD_FROM_HAND' THEN 'карта сброшена с руки'
        WHEN 'SACRIFICE_FROM_STABLE' THEN 'карта из своего стойла отправлена в сброс'
        WHEN 'DESTROY_IN_STABLE' THEN 'карта уничтожена'
        WHEN 'STEAL_FROM_STABLE' THEN 'карта украдена'
        WHEN 'SEARCH_IN_DECK' THEN 'карта найдена в колоде'
        WHEN 'SEARCH_IN_DISCARD' THEN 'карта найдена в сбросе'
        ELSE code END));
    RETURN jobs;
END $$;

CREATE OR REPLACE FUNCTION _game_play_blocked(g bigint, actor bigint, card bigint)
RETURNS boolean LANGUAGE sql STABLE AS $$
    SELECT EXISTS (
        SELECT 1 FROM player_cards pc JOIN players p USING(id_player)
        JOIN cards source USING(id_card)
        CROSS JOIN LATERAL jsonb_array_elements(_game_program(source.id_card)) e
        WHERE p.id_game = g AND pc.is_public
          AND CASE WHEN _template_card_category(source.id_card_template) = 'downgrade'
                   THEN pc.id_player = actor ELSE pc.id_player <> actor END
          AND NOT _api_player_disqualified(g,pc.id_player)
          AND e->>'code' = 'RESTRICT_CARD_PLAY'
          AND EXISTS (
              SELECT 1 FROM cards c JOIN template_mechanics tm USING(id_card_template)
              JOIN mechanics m USING(id_mechanic)
              WHERE c.id_card = card AND m.mechanic_name::text = e->>'blocked_code'
          )
    )
$$;

-- A downgrade is placed on an active opponent whose stable is not protected.
CREATE OR REPLACE FUNCTION _game_downgrade_targets(g bigint, actor bigint)
RETURNS jsonb LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',p.id_player,
        'label','Игрок #' || p.id_player) ORDER BY p.move_order),'[]'::jsonb)
    FROM players p
    WHERE p.id_game = g AND p.id_player <> actor AND NOT _api_player_disqualified(g,p.id_player)
      AND NOT EXISTS (
          SELECT 1 FROM player_cards pc JOIN cards c USING(id_card)
          JOIN template_mechanics tm USING(id_card_template) JOIN mechanics m USING(id_mechanic)
          WHERE pc.id_player = p.id_player AND pc.is_public AND m.mechanic_name = 'PROTECT_STABLE'
      )
$$;

CREATE OR REPLACE FUNCTION _game_advance_turn(g bigint, player_id bigint, turn_no bigint)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE next_id bigint; skips integer; n integer := 0;
BEGIN
    PERFORM sp_record_move(player_id);
    next_id := _api_next_active_player(g,player_id);
    LOOP
        EXIT WHEN next_id IS NULL;
        SELECT skip_turns INTO skips FROM game_player_modifiers WHERE id_game = g AND id_player = next_id;
        EXIT WHEN COALESCE(skips,0) = 0;
        UPDATE game_player_modifiers SET skip_turns = skip_turns - 1 WHERE id_game = g AND id_player = next_id;
        PERFORM _game_log(g,format('Игрок #%s пропускает ход',next_id));
        PERFORM sp_record_move(next_id);
        turn_no := turn_no + 1;
        next_id := _api_next_active_player(g,next_id);
        n := n + 1;
        IF n > 1000 THEN RAISE EXCEPTION 'too many skipped turns'; END IF;
    END LOOP;
    IF next_id IS NULL THEN RETURN; END IF;
    INSERT INTO game_turn_action_state(id_game,id_player,turn_number,actions_used,turn_started_at)
    VALUES(g,next_id,turn_no+1,0,clock_timestamp())
    ON CONFLICT(id_game) DO UPDATE SET id_player = EXCLUDED.id_player, turn_number = EXCLUDED.turn_number,
        actions_used = 0, turn_started_at = EXCLUDED.turn_started_at;
    INSERT INTO game_effect_resolution(id_game,queue,draw_after_start) VALUES(g,_game_turn_jobs(g,next_id),true);
    PERFORM _game_run(g);
END $$;

-- Each pending choice is persisted before returning to the client.
CREATE OR REPLACE FUNCTION _game_run(g bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    r game_effect_resolution%ROWTYPE; job jsonb; effect jsonb; candidates jsonb; new_jobs jsonb;
    actor bigint; chooser_id bigint; code text; picked bigint; i integer;
    turn_state game_turn_action_state%ROWTYPE; finish boolean; paused timestamptz;
BEGIN
    LOOP
        SELECT * INTO r FROM game_effect_resolution WHERE id_game = g FOR UPDATE;
        IF NOT FOUND OR r.pending IS NOT NULL THEN RETURN; END IF;
        IF jsonb_array_length(r.queue) = 0 OR r.steps >= 200 THEN
            IF r.steps >= 200 THEN PERFORM _game_log(g,'Цепочка эффектов остановлена после 200 действий'); END IF;
            finish := r.auto_finish;
            paused := r.paused_at;
            DELETE FROM game_effect_resolution WHERE id_game = g;
            UPDATE game_turn_action_state SET turn_started_at = turn_started_at + (clock_timestamp() - paused)
            WHERE id_game = g AND turn_started_at IS NOT NULL;
            PERFORM _api_mark_game_finished(g);
            IF r.draw_after_start AND api_winner(g) IS NULL THEN
                PERFORM sp_draw(g,(SELECT id_player FROM game_turn_action_state WHERE id_game = g));
            END IF;
            IF finish AND api_winner(g) IS NULL THEN
                SELECT * INTO turn_state FROM game_turn_action_state WHERE id_game = g;
                IF NOT _api_player_disqualified(g,turn_state.id_player)
                   AND turn_state.actions_used >= _api_game_action_limit(turn_state.id_player)
                   AND (SELECT count(*) FROM player_cards WHERE id_player = turn_state.id_player AND NOT is_public) <= 7 THEN
                    PERFORM _game_advance_turn(g,turn_state.id_player,turn_state.turn_number);
                END IF;
            END IF;
            RETURN;
        END IF;
        job := r.queue->0;
        UPDATE game_effect_resolution SET queue = r.queue - 0, steps = steps + 1 WHERE id_game = g;
        actor := (job->>'actor')::bigint;
        IF actor IS NULL OR _api_player_disqualified(g,actor) THEN CONTINUE; END IF;
        IF job ? 'order' THEN
            IF jsonb_array_length(job->'order') = 1 THEN
                UPDATE game_effect_resolution SET queue = (job->'order') || queue WHERE id_game = g;
                CONTINUE;
            END IF;
            UPDATE game_effect_resolution SET pending = job, chooser = actor,
                deadline = clock_timestamp() + interval '5 minutes' WHERE id_game = g;
            RETURN;
        END IF;
        IF job ? 'place_downgrade' THEN
            IF jsonb_array_length(_game_downgrade_targets(g,actor)) = 0 THEN
                PERFORM _game_log(g,'Нет доступного стойла для штрафа');
                CONTINUE;
            END IF;
            UPDATE game_effect_resolution SET pending = job, chooser = actor,
                deadline = clock_timestamp() + interval '5 minutes' WHERE id_game = g;
            RETURN;
        END IF;
        effect := job->'effect'; code := effect->>'code'; new_jobs := '[]';
        IF effect->>'side' = 'opponent'
           AND (code = 'SKIP_PLAYER_TURN' OR code = 'DISCARD_FROM_HAND' OR effect->>'zone' = 'hand') THEN
            IF jsonb_array_length(_game_opponents(g,actor,effect)) = 0 THEN
                PERFORM _game_log(g,format('%s: нет доступного соперника',_game_effect_label(code)));
                CONTINUE;
            END IF;
            UPDATE game_effect_resolution SET pending = job || '{"select_player":true}'::jsonb,
                chooser = actor, deadline = clock_timestamp() + interval '5 minutes' WHERE id_game = g;
            RETURN;
        END IF;
        CASE code
            WHEN 'DRAW_FROM_DECK' THEN
                FOR i IN 1..LEAST(GREATEST(COALESCE((effect->>'count')::integer,1),0),100) LOOP
                    PERFORM sp_draw(g,actor);
                END LOOP;
                PERFORM _game_log(g,format('Игрок #%s берёт карты из колоды',actor));
            WHEN 'SHUFFLE_DECK' THEN
                PERFORM _game_shuffle_deck(g);
                PERFORM _game_log(g,'Колода перемешана');
            WHEN 'SKIP_PLAYER_TURN' THEN
                chooser_id := CASE effect->>'side'
                    WHEN 'self' THEN actor
                    WHEN 'selected' THEN (effect->>'selected_player')::bigint
                    ELSE _api_next_active_player(g,actor) END;
                IF chooser_id IS NOT NULL THEN
                    INSERT INTO game_player_modifiers(id_game,id_player,skip_turns) VALUES(g,chooser_id,1)
                    ON CONFLICT(id_game,id_player) DO UPDATE SET skip_turns = game_player_modifiers.skip_turns + 1;
                    PERFORM _game_log(g,format('Игрок # %s пропустит следующий ход',chooser_id));
                END IF;
            WHEN 'PROTECT_STABLE', 'RESTRICT_CARD_PLAY', 'EXTRA_ACTION', 'COUNT_AS_UNICORN',
                 'TRIGGER_ON_TURN_START', 'TRIGGER_ON_ENTER_STABLE', 'TRIGGER_ON_LEAVE_STABLE' THEN
                NULL;
            WHEN 'MOVE_TO_DECK', 'MOVE_TO_HAND', 'MOVE_TO_STABLE', 'MOVE_TO_DISCARD',
                 'RETURN_TO_HAND', 'DISCARD_FROM_HAND', 'SACRIFICE_FROM_STABLE', 'DESTROY_IN_STABLE',
                 'STEAL_FROM_STABLE', 'SEARCH_IN_DECK', 'SEARCH_IN_DISCARD' THEN
                candidates := _game_candidates(g,actor,effect);
                IF jsonb_array_length(candidates) = 0 THEN
                    IF COALESCE((effect->>'shuffle_after')::boolean,false) THEN PERFORM _game_shuffle_deck(g); END IF;
                    PERFORM _game_log(g,format('%s: нет допустимой цели',_game_effect_label(code)));
                    CONTINUE;
                END IF;
                picked := (job->>'selected')::bigint;
                IF picked IS NOT NULL AND EXISTS (SELECT 1 FROM jsonb_array_elements(candidates) v WHERE (v->>'id')::bigint = picked) THEN
                    new_jobs := _game_apply_selected(g,actor,effect,picked);
                    UPDATE game_effect_resolution SET queue = new_jobs || queue WHERE id_game = g;
                ELSE
                    chooser_id := _game_choice_owner(g,actor,effect);
                    UPDATE game_effect_resolution SET pending = job, chooser = chooser_id,
                        deadline = clock_timestamp() + interval '5 minutes' WHERE id_game = g;
                    RETURN;
                END IF;
            ELSE
                PERFORM _game_log(g,format('Неизвестный эффект: %s',code));
        END CASE;
    END LOOP;
END $$;

-- A player can leave while another effect is waiting for a card choice.
CREATE OR REPLACE FUNCTION _game_revalidate_pending(g bigint) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE r game_effect_resolution%ROWTYPE; effect jsonb; actor bigint;
BEGIN
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g FOR UPDATE;
    IF NOT FOUND OR r.pending IS NULL OR r.pending ? 'order' THEN RETURN; END IF;
    effect := r.pending->'effect';
    actor := (r.pending->>'actor')::bigint;
    IF r.pending ? 'place_downgrade' THEN
        IF jsonb_array_length(_game_downgrade_targets(g,actor)) > 0 THEN RETURN; END IF;
    ELSIF COALESCE((r.pending->>'select_player')::boolean,false) THEN
        IF jsonb_array_length(_game_opponents(g,actor,effect)) > 0 THEN RETURN; END IF;
    ELSIF jsonb_array_length(_game_candidates(g,actor,effect)) > 0 THEN RETURN;
    END IF;
    IF COALESCE((effect->>'shuffle_after')::boolean,false) THEN PERFORM _game_shuffle_deck(g); END IF;
    PERFORM _game_log(g,format('%s: нет допустимой цели',_game_effect_label(effect->>'code')));
    UPDATE game_effect_resolution SET pending = NULL, chooser = NULL, deadline = NULL WHERE id_game = g;
    PERFORM _game_run(g);
END $$;

CREATE OR REPLACE FUNCTION _game_begin_turn_effects(g bigint) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE player_id bigint;
BEGIN
    SELECT id_player INTO player_id FROM game_turn_action_state WHERE id_game = g;
    IF player_id IS NULL THEN RETURN; END IF;
    INSERT INTO game_effect_resolution(id_game,queue,draw_after_start) VALUES(g,_game_turn_jobs(g,player_id),true);
    PERFORM _game_run(g);
END $$;

CREATE OR REPLACE FUNCTION _game_expire_choice(g bigint, as_of timestamptz)
RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE r game_effect_resolution%ROWTYPE; t game_turn_action_state%ROWTYPE; card_id bigint;
BEGIN
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g FOR UPDATE;
    IF NOT FOUND OR r.pending IS NULL OR r.deadline > as_of THEN RETURN false; END IF;
    UPDATE players SET disqualified_at = as_of, disqualification_reason = 'choice_timeout'
    WHERE id_player = r.chooser AND disqualified_at IS NULL;
    FOR card_id IN SELECT id_card FROM player_cards WHERE id_player = r.chooser LOOP
        PERFORM sp_move_card(NULL,card_id,'discard');
    END LOOP;
    PERFORM _game_log(g,format('Игрок #%s дисквалифицирован за отсутствие выбора',r.chooser));
    SELECT * INTO t FROM game_turn_action_state WHERE id_game = g;
    IF _api_active_player_count(g) <= 1 THEN
        DELETE FROM game_effect_resolution WHERE id_game = g;
        PERFORM _api_mark_game_finished(g);
        RETURN true;
    END IF;
    IF t.id_player = r.chooser THEN
        DELETE FROM game_effect_resolution WHERE id_game = g;
        PERFORM _api_mark_game_finished(g);
        IF api_winner(g) IS NULL THEN PERFORM _game_advance_turn(g,t.id_player,t.turn_number); END IF;
    ELSE
        UPDATE game_effect_resolution SET pending = NULL, chooser = NULL, deadline = NULL WHERE id_game = g;
        PERFORM _game_run(g);
    END IF;
    RETURN true;
END $$;

-- A player who leaves keeps their seat for history but no longer takes turns.
CREATE OR REPLACE FUNCTION _game_leave_player(g bigint, player_id bigint)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE t game_turn_action_state%ROWTYPE; r game_effect_resolution%ROWTYPE; card_id bigint;
BEGIN
    IF _api_player_disqualified(g,player_id) OR api_winner(g) IS NOT NULL THEN RETURN; END IF;
    SELECT * INTO t FROM game_turn_action_state WHERE id_game = g FOR UPDATE;
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g FOR UPDATE;
    UPDATE players SET disqualified_at = clock_timestamp(), disqualification_reason = 'left'
    WHERE id_game = g AND id_player = player_id AND disqualified_at IS NULL;
    FOR card_id IN SELECT id_card FROM player_cards WHERE id_player = player_id AND NOT is_public LOOP
        PERFORM sp_move_card(NULL,card_id,'discard');
    END LOOP;
    PERFORM _game_log(g,format('Игрок #%s вышел из партии',player_id));
    IF _api_active_player_count(g) <= 1 THEN
        DELETE FROM game_effect_resolution WHERE id_game = g;
        PERFORM _api_mark_game_finished(g);
        RETURN;
    END IF;
    IF t.id_player = player_id THEN
        DELETE FROM game_effect_resolution WHERE id_game = g;
        PERFORM _game_advance_turn(g,t.id_player,t.turn_number);
    ELSIF r.chooser = player_id AND r.pending IS NOT NULL THEN
        UPDATE game_effect_resolution SET pending = NULL, chooser = NULL, deadline = NULL WHERE id_game = g;
        PERFORM _game_run(g);
    ELSE
        PERFORM _game_revalidate_pending(g);
    END IF;
END $$;

CREATE OR REPLACE FUNCTION _game_event_v3(g_user uuid, g bigint, action text, turn_no bigint,
                                          card bigint, target bigint, chosen_player bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    game games%ROWTYPE; t game_turn_action_state%ROWTYPE; r game_effect_resolution%ROWTYPE;
    actor bigint; template bigint; program jsonb; effect jsonb; job jsonb; jobs jsonb := '[]';
    enter_jobs jsonb; candidates jsonb; chosen jsonb; ord bigint; selected_owner bigint;
    stable_card boolean; category text; hand_size integer; i integer;
BEGIN
    SELECT * INTO game FROM games WHERE id_game = g FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error','not_found'); END IF;
    SELECT id_player INTO actor FROM players WHERE id_game = g AND user_id = g_user;
    IF actor IS NULL THEN RETURN jsonb_build_object('error','forbidden'); END IF;
    IF NOT game.move_status THEN RETURN jsonb_build_object('error','game_not_started'); END IF;
    IF action IS DISTINCT FROM 'choose' AND chosen_player IS NOT NULL THEN
        RETURN jsonb_build_object('error','invalid_target');
    END IF;
    SELECT * INTO t FROM game_turn_action_state WHERE id_game = g FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error','turn_state_missing'); END IF;
    IF _game_expire_choice(g,clock_timestamp()) THEN RETURN jsonb_build_object('error','choice_expired'); END IF;
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g;
    IF NOT FOUND AND t.turn_started_at IS NOT NULL AND t.turn_started_at <= clock_timestamp() - interval '5 minutes' THEN
        PERFORM _api_apply_game_timeout(g,clock_timestamp());
        RETURN jsonb_build_object('error','turn_expired');
    END IF;
    IF _api_player_disqualified(g,actor) THEN RETURN jsonb_build_object('error','disqualified'); END IF;
    IF api_winner(g) IS NOT NULL THEN
        PERFORM _api_mark_game_finished(g);
        RETURN jsonb_build_object('error','game_finished');
    END IF;
    IF turn_no IS DISTINCT FROM t.turn_number THEN RETURN jsonb_build_object('error','stale_turn'); END IF;

    IF action = 'choose' THEN
        IF r.pending IS NULL OR r.chooser IS DISTINCT FROM actor THEN
            RETURN jsonb_build_object('error','no_pending_choice');
        END IF;
        job := r.pending;
        IF job ? 'place_downgrade' THEN
            IF target IS NOT NULL OR chosen_player IS NULL OR NOT EXISTS (
                SELECT 1 FROM jsonb_array_elements(_game_downgrade_targets(g,actor)) p
                WHERE (p->>'id')::bigint = chosen_player
            ) THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
            jobs := _game_move((job->>'source')::bigint,chosen_player,'stable');
        ELSIF COALESCE((job->>'select_player')::boolean,false) THEN
            effect := job->'effect';
            IF target IS NOT NULL OR chosen_player IS NULL OR NOT EXISTS (
                SELECT 1 FROM jsonb_array_elements(_game_opponents(g,(job->>'actor')::bigint,effect)) p
                WHERE (p->>'id')::bigint = chosen_player
            ) THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
            effect := effect || jsonb_build_object('side','selected','selected_player',chosen_player);
            jobs := jsonb_build_array((job - 'select_player') || jsonb_build_object('effect',effect));
        ELSIF job ? 'order' THEN
            IF chosen_player IS NOT NULL THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
            IF target IS NULL OR target < 1 OR target > jsonb_array_length(job->'order') THEN
                RETURN jsonb_build_object('error','invalid_target');
            END IF;
            chosen := (job->'order')->(target::integer-1);
            jobs := jsonb_build_array(chosen);
            IF jsonb_array_length(job->'order') > 1 THEN
                jobs := jobs || jsonb_build_array(jsonb_build_object('actor',actor,'order',(job->'order') - (target::integer-1)));
            END IF;
        ELSE
            effect := job->'effect';
            candidates := _game_candidates(g,(job->>'actor')::bigint,effect);
            IF effect->>'side' = 'opponent' AND (
                chosen_player IS NULL OR NOT EXISTS (
                    SELECT 1 FROM jsonb_array_elements(candidates) v
                    WHERE (v->>'id')::bigint = target AND (v->>'owner')::bigint = chosen_player
                )
            ) THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
            IF effect->>'side' IS DISTINCT FROM 'opponent' AND chosen_player IS NOT NULL THEN
                RETURN jsonb_build_object('error','invalid_target');
            END IF;
            IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(candidates) v WHERE (v->>'id')::bigint = target) THEN
                RETURN jsonb_build_object('error','invalid_target');
            END IF;
            jobs := _game_apply_selected(g,(job->>'actor')::bigint,effect,target);
        END IF;
        UPDATE game_effect_resolution SET pending = NULL, chooser = NULL, deadline = NULL,
            queue = jobs || queue WHERE id_game = g;
        PERFORM _game_run(g);
        RETURN '{}'::jsonb;
    END IF;

    IF r.id_game IS NOT NULL THEN RETURN jsonb_build_object('error','choice_pending'); END IF;
    IF actor <> t.id_player THEN RETURN jsonb_build_object('error','not_your_turn'); END IF;
    IF action = 'end' THEN
        IF (SELECT count(*) FROM player_cards WHERE id_player = actor AND NOT is_public) > 7 THEN
            RETURN jsonb_build_object('error','hand_limit');
        END IF;
        PERFORM _game_advance_turn(g,actor,t.turn_number);
        RETURN '{}'::jsonb;
    END IF;
    IF action IS NULL OR action NOT IN ('play','discard') THEN RETURN jsonb_build_object('error','invalid_action'); END IF;
    IF action = 'play' AND t.actions_used >= _api_game_action_limit(actor) THEN
        RETURN jsonb_build_object('error','action_limit');
    END IF;
    SELECT c.id_card_template INTO template FROM cards c JOIN player_cards pc USING(id_card)
    WHERE c.id_game = g AND c.id_card = card AND pc.id_player = actor AND NOT pc.is_public;
    IF template IS NULL THEN RETURN jsonb_build_object('error','card_not_in_hand'); END IF;
    IF action = 'discard' THEN
        SELECT count(*) INTO hand_size FROM player_cards WHERE id_player = actor AND NOT is_public;
        IF hand_size <= 7 THEN RETURN jsonb_build_object('error','invalid_action'); END IF;
        PERFORM sp_move_card(NULL,card,'discard');
        IF t.actions_used >= _api_game_action_limit(actor) AND hand_size - 1 <= 7 THEN
            PERFORM _game_advance_turn(g,actor,t.turn_number);
        END IF;
        RETURN '{}'::jsonb;
    END IF;
    IF _game_play_blocked(g,actor,card) THEN RETURN jsonb_build_object('error','card_restricted'); END IF;
    program := _game_program(card);
    -- Cards restricted to the next player retain their direct selection.
    SELECT e INTO effect FROM jsonb_array_elements(program) e WHERE e->>'code' = 'STEAL_FROM_STABLE' LIMIT 1;
    IF effect IS NOT NULL AND COALESCE(effect->>'side','next') <> 'opponent' THEN
        candidates := _game_candidates(g,actor,effect);
        IF target IS NULL AND jsonb_array_length(candidates) > 0 THEN
            RETURN jsonb_build_object('error','target_required');
        END IF;
        IF target IS NOT NULL AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(candidates) v WHERE (v->>'id')::bigint = target) THEN
            SELECT id_player INTO selected_owner FROM player_cards WHERE id_card = target AND is_public;
            IF selected_owner IS NOT NULL AND EXISTS (
                SELECT 1 FROM player_cards pc JOIN cards c USING(id_card)
                JOIN template_mechanics tm USING(id_card_template) JOIN mechanics m USING(id_mechanic)
                WHERE pc.id_player = selected_owner AND pc.is_public AND m.mechanic_name = 'PROTECT_STABLE'
            ) THEN RETURN jsonb_build_object('error','stable_protected'); END IF;
            RETURN jsonb_build_object('error','invalid_target');
        END IF;
    ELSIF effect IS NOT NULL AND target IS NOT NULL THEN
        RETURN jsonb_build_object('error','invalid_target');
    END IF;
    IF chosen_player IS NOT NULL THEN RETURN jsonb_build_object('error','invalid_target'); END IF;
    category := _template_card_category(template);
    stable_card := category IN ('baby_unicorn','unicorn','upgrade');
    INSERT INTO game_effect_resolution(id_game,auto_finish) VALUES(g,true);
    UPDATE game_turn_action_state SET actions_used = actions_used + 1 WHERE id_game = g;
    enter_jobs := _game_move(card,CASE WHEN stable_card THEN actor END,CASE WHEN stable_card THEN 'stable' ELSE 'discard' END);
    IF category = 'downgrade' THEN
        jobs := jsonb_build_array(jsonb_build_object('actor',actor,'source',card,'place_downgrade',true));
    END IF;
    FOR effect IN SELECT e FROM jsonb_array_elements(program) WITH ORDINALITY AS x(e,n)
        WHERE category <> 'downgrade' AND e->>'code' NOT IN ('PROTECT_STABLE','RESTRICT_CARD_PLAY','EXTRA_ACTION','COUNT_AS_UNICORN',
            'TRIGGER_ON_TURN_START','TRIGGER_ON_ENTER_STABLE','TRIGGER_ON_LEAVE_STABLE') ORDER BY n
    LOOP
        job := jsonb_build_object('actor',actor,'source',card,'effect',effect);
        IF effect->>'code' = 'STEAL_FROM_STABLE' AND target IS NOT NULL THEN
            job := job || jsonb_build_object('selected',target);
            target := NULL;
        END IF;
        jobs := jobs || jsonb_build_array(job);
    END LOOP;
    PERFORM _game_log(g,format('Игрок #%s разыграл «%s»',actor,
        (SELECT card_name FROM card_templates WHERE id_card_template = template)));
    UPDATE game_effect_resolution SET queue = enter_jobs || jobs WHERE id_game = g;
    PERFORM _game_run(g);
    RETURN '{}'::jsonb;
END $$;

CREATE OR REPLACE FUNCTION api_game_event_v3(p_user_id uuid, p_game_id bigint, p_action text, p_turn bigint,
    p_card_id bigint, p_target_id bigint, p_request_id text, p_player_id bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE actor bigint; prior jsonb; payload jsonb; result jsonb;
BEGIN
    PERFORM 1 FROM games WHERE id_game = p_game_id FOR UPDATE;
    SELECT id_player INTO actor FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF actor IS NULL THEN
        RETURN jsonb_build_object('error',CASE WHEN EXISTS (SELECT 1 FROM games WHERE id_game = p_game_id)
            THEN 'forbidden' ELSE 'not_found' END);
    END IF;
    payload := jsonb_build_array(p_action,p_turn,p_card_id,p_target_id);
    IF p_player_id IS NOT NULL THEN payload := payload || jsonb_build_array(p_player_id); END IF;
    IF p_request_id IS NOT NULL THEN
        SELECT r.payload INTO prior FROM game_event_receipts r
        WHERE r.id_game = p_game_id AND r.id_player = actor AND r.request_id = p_request_id;
        IF FOUND THEN
            IF prior = payload THEN RETURN '{}'::jsonb; END IF;
            RETURN jsonb_build_object('error','request_conflict');
        END IF;
    END IF;
    result := _game_event_v3(p_user_id,p_game_id,p_action,p_turn,p_card_id,p_target_id,p_player_id);
    IF p_request_id IS NOT NULL AND NOT result ? 'error' THEN
        INSERT INTO game_event_receipts VALUES(p_game_id,actor,p_request_id,payload);
    END IF;
    RETURN result;
END $$;

CREATE OR REPLACE FUNCTION api_game_event_v2(p_user_id uuid, p_game_id bigint, p_action text, p_turn bigint,
    p_card_id bigint, p_target_id bigint, p_request_id text)
RETURNS jsonb LANGUAGE sql AS $$
    SELECT api_game_event_v3(p_user_id,p_game_id,p_action,p_turn,p_card_id,p_target_id,p_request_id,NULL)
$$;

CREATE OR REPLACE FUNCTION api_game_event(p_user_id uuid, p_game_id bigint, p_action text,
    p_turn bigint, p_card_id bigint DEFAULT NULL, p_target_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE sql AS $$
    SELECT api_game_event_v2(p_user_id,p_game_id,p_action,p_turn,p_card_id,p_target_id,NULL)
$$;

CREATE OR REPLACE FUNCTION _game_card_view(card bigint) RETURNS jsonb
LANGUAGE sql STABLE AS $$
    SELECT jsonb_build_object('card_id',c.id_card,'template_id',c.id_card_template,
        'name',t.card_name,'description',t.card_description,'img_link',t.img_link,
        'category',_template_card_category(t.id_card_template),
        'mechanics',_template_mechanics(c.id_card_template),'effect_program',_game_program(c.id_card))
    FROM cards c JOIN card_templates t USING(id_card_template) WHERE c.id_card = card
$$;

-- Enrich only cards already visible in the snapshot.
CREATE OR REPLACE FUNCTION _game_enrich_cards(cards_view jsonb) RETURNS jsonb
LANGUAGE sql STABLE AS $$
    SELECT COALESCE(jsonb_agg(e || _game_card_view((e->>'card_id')::bigint) ORDER BY ord),'[]'::jsonb)
    FROM jsonb_array_elements(CASE WHEN jsonb_typeof(cards_view) = 'array' THEN cards_view ELSE '[]' END)
      WITH ORDINALITY AS x(e,ord)
$$;

CREATE OR REPLACE FUNCTION _game_pending_view(g bigint, viewer bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE r game_effect_resolution%ROWTYPE; options jsonb; job jsonb; v jsonb; n bigint;
BEGIN
    SELECT * INTO r FROM game_effect_resolution WHERE id_game = g AND pending IS NOT NULL;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF r.chooser <> viewer THEN
        RETURN jsonb_build_object('waiting_for',r.chooser,'deadline',r.deadline);
    END IF;
    job := r.pending;
    IF job ? 'place_downgrade' THEN
        RETURN jsonb_build_object('kind','player','code','PLACE_DOWNGRADE',
            'options',_game_downgrade_targets(g,(job->>'actor')::bigint),
            'deadline',r.deadline,'waiting_for',r.chooser);
    END IF;
    IF COALESCE((job->>'select_player')::boolean,false) THEN
        RETURN jsonb_build_object('kind','player','code',job->'effect'->>'code',
            'options',_game_opponents(g,(job->>'actor')::bigint,job->'effect'),
            'deadline',r.deadline,'waiting_for',r.chooser);
    END IF;
    IF job ? 'order' THEN
        SELECT COALESCE(jsonb_agg(jsonb_build_object('id',ord,'label',
            COALESCE(t.card_name,'Эффект') || ' · ' || _game_effect_label(e->'effect'->>'code'),
            'card',_game_card_view(c.id_card)) ORDER BY ord),'[]'::jsonb)
        INTO options FROM jsonb_array_elements(job->'order') WITH ORDINALITY AS x(e,ord)
        LEFT JOIN cards c ON c.id_card = (e->>'source')::bigint
        LEFT JOIN card_templates t USING(id_card_template);
        RETURN jsonb_build_object('kind','order','options',options,'deadline',r.deadline,'waiting_for',r.chooser);
    END IF;
    options := _game_candidates(g,(job->>'actor')::bigint,job->'effect');
    IF job->'effect'->>'side' = 'opponent' THEN
        SELECT COALESCE(jsonb_agg(jsonb_build_object('id',e->'id','label',e->>'label',
            'owner',e->'owner','card',_game_card_view((e->>'id')::bigint))),'[]'::jsonb)
        INTO v FROM jsonb_array_elements(options) e;
        RETURN jsonb_build_object('kind','player_card','code',job->'effect'->>'code',
            'players',_game_opponents(g,(job->>'actor')::bigint,job->'effect'),
            'options',v,'deadline',r.deadline,'waiting_for',r.chooser);
    END IF;
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',e->'id','label',e->>'label',
        'card',_game_card_view((e->>'id')::bigint))),'[]'::jsonb)
    INTO v FROM jsonb_array_elements(options) e;
    RETURN jsonb_build_object('kind','card','code',job->'effect'->>'code','options',v,
                              'deadline',r.deadline,'waiting_for',r.chooser);
END $$;

CREATE OR REPLACE FUNCTION api_get_game_state(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE s jsonb; choice jsonb; viewer bigint; available jsonb;
BEGIN
    s := _api_base_game_state(p_user_id,p_game_id);
    IF s IS NULL OR s ? 'error' THEN RETURN s; END IF;
    s := jsonb_set(s,'{discard}',_game_enrich_cards(s->'discard'));
    s := jsonb_set(s,'{players}',(
        SELECT COALESCE(jsonb_agg(
            jsonb_set(jsonb_set(p,'{stable}',_game_enrich_cards(p->'stable')),
                '{hand}',CASE WHEN jsonb_typeof(p->'hand') = 'array'
                    THEN _game_enrich_cards(p->'hand') ELSE 'null'::jsonb END)
            ORDER BY ord),'[]'::jsonb)
        FROM jsonb_array_elements(s->'players') WITH ORDINALITY AS x(p,ord)
    ));
    viewer := (s->>'self_player_id')::bigint;
    s := s || jsonb_build_object('effect_log', COALESCE((
        SELECT jsonb_agg(message ORDER BY id DESC) FROM (
            SELECT id,message FROM game_effect_log WHERE id_game = p_game_id ORDER BY id DESC LIMIT 30
        ) recent
    ),'[]'::jsonb));
    choice := _game_pending_view(p_game_id,viewer);
    IF choice IS NOT NULL THEN
        RETURN s || jsonb_build_object('choice',choice,'your_turn',false,'available','[]'::jsonb,
                                      'turn_deadline_at',NULL);
    END IF;
    SELECT COALESCE(jsonb_agg(
        e || jsonb_build_object(
            'needs_target', steal.effect IS NOT NULL AND COALESCE(steal.effect->>'side','next') <> 'opponent',
            'targets', CASE WHEN steal.effect IS NOT NULL AND COALESCE(steal.effect->>'side','next') <> 'opponent'
                THEN _game_candidates(p_game_id,viewer,steal.effect) ELSE '[]'::jsonb END
        ) ORDER BY (e->>'card_id')::bigint
    ),'[]'::jsonb) INTO available
    FROM jsonb_array_elements(COALESCE(s->'available','[]'::jsonb)) e
    LEFT JOIN LATERAL (
        SELECT x.effect FROM jsonb_array_elements(_game_program((e->>'card_id')::bigint)) AS x(effect)
        WHERE x.effect->>'code' = 'STEAL_FROM_STABLE' LIMIT 1
    ) steal ON true
    WHERE NOT _game_play_blocked(p_game_id,viewer,(e->>'card_id')::bigint);
    RETURN s || jsonb_build_object('choice',NULL,'available',available);
END $$;

CREATE OR REPLACE FUNCTION api_process_game_timeouts(p_game_id bigint DEFAULT NULL)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE g bigint; processed integer := 0;
BEGIN
    FOR g IN
        SELECT games.id_game FROM games
        JOIN game_turn_action_state t USING(id_game)
        LEFT JOIN game_effect_resolution r USING(id_game)
        WHERE (p_game_id IS NULL OR games.id_game = p_game_id)
          AND games.move_status AND games.winner_id IS NULL
          AND ((r.pending IS NOT NULL AND r.deadline <= clock_timestamp())
            OR (r.id_game IS NULL AND t.turn_started_at <= clock_timestamp() - interval '5 minutes'))
        ORDER BY games.id_game FOR UPDATE OF games SKIP LOCKED
    LOOP
        IF _game_expire_choice(g,clock_timestamp()) THEN
            processed := processed + 1;
        ELSIF NOT EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game = g)
              AND _api_apply_game_timeout(g,clock_timestamp()) THEN
            processed := processed + 1;
        END IF;
    END LOOP;
    RETURN processed;
END $$;

CREATE OR REPLACE FUNCTION api_process_due_game_timeouts()
RETURNS TABLE(game_id bigint) LANGUAGE plpgsql AS $$
DECLARE g bigint;
BEGIN
    FOR g IN
        SELECT games.id_game FROM games JOIN game_turn_action_state t USING(id_game)
        LEFT JOIN game_effect_resolution r USING(id_game)
        WHERE games.move_status AND games.winner_id IS NULL
          AND ((r.pending IS NOT NULL AND r.deadline <= clock_timestamp())
            OR (r.id_game IS NULL AND t.turn_started_at <= clock_timestamp() - interval '5 minutes'))
        ORDER BY games.id_game LIMIT 25 FOR UPDATE OF games SKIP LOCKED
    LOOP
        IF api_process_game_timeouts(g) > 0 THEN game_id := g; RETURN NEXT; END IF;
    END LOOP;
END $$;
