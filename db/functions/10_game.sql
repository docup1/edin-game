CREATE OR REPLACE FUNCTION public._api_active_player_count(p_game_id bigint) RETURNS integer
    LANGUAGE sql STABLE
    AS $$
    SELECT count(*)::integer
    FROM players p
    WHERE p.id_game = p_game_id
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
$$;

CREATE OR REPLACE FUNCTION public._api_apply_game_timeout(p_game_id bigint, p_as_of timestamp with time zone DEFAULT clock_timestamp()) RETURNS boolean
    LANGUAGE plpgsql
    AS $$
DECLARE
    current_turn_state game_turn_action_state%ROWTYPE;
    current_order integer;
    next_player bigint;
    active_count integer;
    card_id bigint;
    inserted_rows integer;
BEGIN
    SELECT s.* INTO current_turn_state
    FROM game_turn_action_state s
    WHERE s.id_game = p_game_id
    FOR UPDATE;
    IF NOT FOUND OR current_turn_state.turn_started_at IS NULL
       OR current_turn_state.turn_started_at > p_as_of - interval '5 minutes' THEN
        RETURN FALSE;
    END IF;

    IF api_winner(p_game_id) IS NOT NULL THEN
        PERFORM _api_mark_game_finished(p_game_id);
        RETURN FALSE;
    END IF;
    IF _api_player_disqualified(p_game_id, current_turn_state.id_player) THEN
        RETURN FALSE;
    END IF;

    UPDATE players
       SET disqualified_at = clock_timestamp(), disqualification_reason = 'turn_timeout'
     WHERE id_game = p_game_id AND id_player = current_turn_state.id_player
       AND disqualified_at IS NULL;
    GET DIAGNOSTICS inserted_rows = ROW_COUNT;
    IF inserted_rows = 0 THEN RETURN FALSE; END IF;

    SELECT move_order INTO current_order
    FROM players
    WHERE id_game = p_game_id AND id_player = current_turn_state.id_player;
    FOR card_id IN
        SELECT id_card FROM player_cards WHERE id_player = current_turn_state.id_player
    LOOP
        PERFORM sp_move_card(NULL, card_id, 'discard');
    END LOOP;

    active_count := _api_active_player_count(p_game_id);
    IF active_count < 1 THEN
        UPDATE game_turn_action_state
           SET turn_started_at = NULL,
               turn_number = turn_number + 1,
               actions_used = 0
         WHERE id_game = p_game_id;
        UPDATE games
           SET finished_at = COALESCE(finished_at, clock_timestamp())
         WHERE id_game = p_game_id;
        RETURN TRUE;
    END IF;

    IF active_count = 1 THEN
        SELECT p.id_player INTO next_player
        FROM players p
        WHERE p.id_game = p_game_id
          AND NOT _api_player_disqualified(p_game_id, p.id_player)
        ORDER BY p.move_order LIMIT 1;
        UPDATE game_turn_action_state
           SET id_player = next_player,
               turn_number = turn_number + 1,
               actions_used = 0,
               turn_started_at = NULL
         WHERE id_game = p_game_id;
        PERFORM _api_mark_game_finished(p_game_id);
        RETURN TRUE;
    END IF;

    SELECT p.id_player INTO next_player
    FROM players p
    WHERE p.id_game = p_game_id
      AND p.move_order > current_order
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
    ORDER BY p.move_order LIMIT 1;
    IF next_player IS NULL THEN
        SELECT p.id_player INTO next_player
        FROM players p
        WHERE p.id_game = p_game_id
          AND NOT _api_player_disqualified(p_game_id, p.id_player)
        ORDER BY p.move_order LIMIT 1;
    END IF;
    IF next_player IS NULL THEN RETURN TRUE; END IF;

    -- Use the normal turn transition for skipped turns and start triggers.
    PERFORM _game_advance_turn(p_game_id,current_turn_state.id_player,current_turn_state.turn_number);
    RETURN TRUE;
END $$;

CREATE OR REPLACE FUNCTION public._api_base_game_state(p_user_id uuid, p_game_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    player_id bigint;
    current_player bigint;
    current_turn bigint;
    current_turn_started timestamptz;
    player_count integer;
    state jsonb;
    player_rows jsonb := '[]'::jsonb;
    playable jsonb := '[]'::jsonb;
    started boolean;
    actions_used integer := 0;
    actions_allowed integer := 1;
    actions_remaining integer := 1;
BEGIN
    SELECT move_status INTO started FROM games WHERE id_game = p_game_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    SELECT id_player INTO player_id
    FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF player_id IS NULL THEN RETURN jsonb_build_object('error', 'forbidden'); END IF;

    SELECT s.turn_number, s.id_player, s.actions_used, s.turn_started_at
      INTO current_turn, current_player, actions_used, current_turn_started
    FROM game_turn_action_state s WHERE s.id_game = p_game_id;
    IF NOT FOUND THEN
        actions_used := 0;
        current_turn_started := NULL;
        SELECT count(*) + 1 INTO current_turn
        FROM moves m JOIN players p USING (id_player)
        WHERE p.id_game = p_game_id;
        SELECT count(*) INTO player_count FROM players WHERE id_game = p_game_id;
        IF player_count > 0 THEN
            SELECT id_player INTO current_player
            FROM players WHERE id_game = p_game_id
            ORDER BY move_order OFFSET ((current_turn - 1) % player_count) LIMIT 1;
        END IF;
    END IF;

    actions_allowed := _api_game_action_limit(current_player);
    actions_remaining := GREATEST(actions_allowed - actions_used, 0);
    IF started AND player_id = current_player AND actions_remaining > 0
       AND NOT _api_player_disqualified(p_game_id, player_id)
       AND api_winner(p_game_id) IS NULL THEN
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'card_id', c.id_card,
            'needs_target', EXISTS (
                SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
                WHERE tm.id_card_template = c.id_card_template
                  AND m.mechanic_name = 'STEAL_FROM_STABLE'
            ),
            'targets', CASE WHEN EXISTS (
                SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
                WHERE tm.id_card_template = c.id_card_template
                  AND m.mechanic_name = 'STEAL_FROM_STABLE'
            ) THEN COALESCE((
                SELECT jsonb_agg(jsonb_build_object('id', target.id_card, 'label', t.card_name))
                FROM player_cards target
                JOIN players owner USING (id_player)
                JOIN cards tc USING (id_card)
                JOIN card_templates t USING (id_card_template)
                WHERE owner.id_game = p_game_id AND owner.id_player <> player_id
                  AND target.is_public
                  AND NOT _api_player_disqualified(p_game_id, owner.id_player)
                  AND NOT EXISTS (
                      SELECT 1 FROM player_cards pc2 JOIN cards c2 USING (id_card)
                      JOIN template_mechanics tm2 USING (id_card_template)
                      JOIN mechanics m2 USING (id_mechanic)
                      WHERE pc2.id_player = owner.id_player AND pc2.is_public
                        AND m2.mechanic_name = 'PROTECT_STABLE'
                  )
            ), '[]'::jsonb) ELSE '[]'::jsonb END
        ) ORDER BY c.id_card), '[]'::jsonb)
        INTO playable
        FROM player_cards pc JOIN cards c USING (id_card)
        WHERE pc.id_player = player_id AND NOT pc.is_public;
    END IF;

    state := fn_get_game_state(p_game_id, player_id);
    SELECT COALESCE(jsonb_agg(
        item.player || jsonb_build_object(
            'disqualified', _api_player_disqualified(p_game_id, (item.player->>'id_player')::bigint),
            'disqualification_reason', (SELECT disqualification_reason FROM players
                WHERE id_player = (item.player->>'id_player')::bigint)
        ) ORDER BY (item.player->>'move_order')::integer
    ), '[]'::jsonb)
    INTO player_rows
    FROM jsonb_array_elements(state->'players') AS item(player);

    RETURN state || jsonb_build_object(
        'players', player_rows,
        'needs_password', EXISTS (SELECT 1 FROM passwords WHERE id_game = p_game_id),
        'turn', current_turn,
        'your_turn', started AND player_id = current_player
            AND NOT _api_player_disqualified(p_game_id, player_id)
            AND api_winner(p_game_id) IS NULL,
        'self_disqualified', _api_player_disqualified(p_game_id, player_id),
        'self_player_id', player_id,
        'current_player_id', current_player,
        'winner_id', api_winner(p_game_id),
        'turn_deadline_at', CASE
            WHEN started AND current_turn_started IS NOT NULL AND api_winner(p_game_id) IS NULL
            THEN current_turn_started + interval '5 minutes'
            ELSE NULL
        END,
        'available', playable,
        'actions_used', actions_used,
        'actions_allowed', actions_allowed,
        'actions_remaining', actions_remaining
    );
END $$;

CREATE OR REPLACE FUNCTION public._api_finish_game_turn(p_game_id bigint, p_player_id bigint, p_turn bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE
    next_player bigint;
BEGIN
    PERFORM sp_record_move(p_player_id);
    next_player := _api_next_active_player(p_game_id, p_player_id);
    IF next_player IS NULL THEN RETURN; END IF;

    PERFORM sp_draw(p_game_id, next_player);
    INSERT INTO game_turn_action_state
        (id_game, id_player, turn_number, actions_used, turn_started_at)
    VALUES (p_game_id, next_player, p_turn + 1, 0, clock_timestamp())
    ON CONFLICT (id_game) DO UPDATE
       SET id_player = EXCLUDED.id_player,
           turn_number = EXCLUDED.turn_number,
           actions_used = 0,
           turn_started_at = EXCLUDED.turn_started_at;
END $$;

CREATE OR REPLACE FUNCTION public._api_game_action_limit(p_player_id bigint) RETURNS integer
    LANGUAGE sql STABLE
    AS $$
    SELECT 1 + count(*)::integer
    FROM player_cards pc
    JOIN cards c USING (id_card)
    JOIN template_mechanics tm USING (id_card_template)
    JOIN mechanics m USING (id_mechanic)
    WHERE pc.id_player = p_player_id
      AND pc.is_public
      AND m.mechanic_name = 'EXTRA_ACTION'
$$;

CREATE OR REPLACE FUNCTION public._api_initialize_game_turn_clock() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    first_player bigint;
    current_turn bigint;
    started_at timestamptz := clock_timestamp();
BEGIN
    IF OLD.move_status OR NOT NEW.move_status THEN RETURN NEW; END IF;

    UPDATE games
       SET started_at = COALESCE(games.started_at, clock_timestamp())
     WHERE id_game = NEW.id_game;

    SELECT id_player INTO first_player
    FROM players WHERE id_game = NEW.id_game ORDER BY move_order LIMIT 1;
    IF first_player IS NULL THEN RETURN NEW; END IF;

    SELECT count(*) + 1 INTO current_turn
    FROM moves m JOIN players p USING (id_player)
    WHERE p.id_game = NEW.id_game;

    INSERT INTO game_turn_action_state
        (id_game, id_player, turn_number, actions_used, turn_started_at)
    VALUES (NEW.id_game, first_player, current_turn, 0, started_at)
    ON CONFLICT (id_game) DO UPDATE
       SET id_player = EXCLUDED.id_player,
           turn_number = EXCLUDED.turn_number,
           actions_used = 0,
           turn_started_at = EXCLUDED.turn_started_at;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public._api_mark_game_finished(p_game_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE
    winning_player bigint;
BEGIN
    winning_player := api_winner(p_game_id);
    IF winning_player IS NULL THEN RETURN; END IF;
    UPDATE games
       SET winner_id = COALESCE(games.winner_id, winning_player),
           finished_at = CASE
               WHEN games.winner_id IS NULL
               THEN COALESCE(games.finished_at, clock_timestamp())
               ELSE games.finished_at
           END
     WHERE id_game = p_game_id;
    UPDATE game_turn_action_state
       SET turn_started_at = NULL
     WHERE id_game = p_game_id;
END $$;

CREATE OR REPLACE FUNCTION public._api_next_active_player(p_game_id bigint, p_after_player bigint) RETURNS bigint
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    after_order integer;
    next_player bigint;
BEGIN
    SELECT move_order INTO after_order
    FROM players WHERE id_game = p_game_id AND id_player = p_after_player;

    SELECT p.id_player INTO next_player
    FROM players p
    WHERE p.id_game = p_game_id
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
      AND p.move_order > COALESCE(after_order, -2147483648)
    ORDER BY p.move_order
    LIMIT 1;

    IF next_player IS NULL THEN
        SELECT p.id_player INTO next_player
        FROM players p
        WHERE p.id_game = p_game_id
          AND NOT _api_player_disqualified(p_game_id, p.id_player)
        ORDER BY p.move_order
        LIMIT 1;
    END IF;
    RETURN next_player;
END $$;

CREATE OR REPLACE FUNCTION public._api_player_disqualified(p_game_id bigint, p_player_id bigint) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
    SELECT EXISTS (
        SELECT 1 FROM players
        WHERE id_game = p_game_id AND id_player = p_player_id
          AND disqualified_at IS NOT NULL
    )
$$;

CREATE OR REPLACE FUNCTION public._api_record_game_winner() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    game_id bigint;
BEGIN
    IF TG_OP = 'DELETE' THEN
        SELECT id_game INTO game_id FROM cards WHERE id_card = OLD.id_card;
    ELSE
        SELECT id_game INTO game_id FROM cards WHERE id_card = NEW.id_card;
    END IF;
    IF game_id IS NOT NULL THEN PERFORM _api_mark_game_finished(game_id); END IF;
    RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION public._api_track_new_game_time() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.move_status AND NEW.started_at IS NULL THEN
        NEW.started_at := clock_timestamp();
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public._cards_in_zone(p_id_game bigint, p_zone text, p_id_player bigint DEFAULT NULL::bigint) RETURNS SETOF bigint
    LANGUAGE sql STABLE
    AS $$
    SELECT pc.id_card
    FROM player_cards pc
    JOIN players pl ON pl.id_player = pc.id_player
    WHERE pl.id_game = p_id_game
      AND p_zone IN ('hand', 'stable')
      AND pc.is_public = (p_zone = 'stable')
      AND (p_id_player IS NULL OR pc.id_player = p_id_player)
    UNION ALL
    SELECT c.id_card
    FROM cards c
    WHERE p_zone = 'deck'
      AND c.id_game = p_id_game
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card)
    UNION ALL
    SELECT d.id_card
    FROM discard d
    JOIN cards c ON c.id_card = d.id_card
    WHERE p_zone = 'discard'
      AND c.id_game = p_id_game;
$$;

CREATE OR REPLACE FUNCTION public._game_advance_turn(g bigint, player_id bigint, turn_no bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_apply_selected(g bigint, actor bigint, effect jsonb, card bigint) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_begin_turn_effects(g bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE player_id bigint;
BEGIN
    SELECT id_player INTO player_id FROM game_turn_action_state WHERE id_game = g;
    IF player_id IS NULL THEN RETURN; END IF;
    INSERT INTO game_effect_resolution(id_game,queue,draw_after_start) VALUES(g,_game_turn_jobs(g,player_id),true);
    PERFORM _game_run(g);
END $$;

CREATE OR REPLACE FUNCTION public._game_candidates(g bigint, actor bigint, effect jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_card_view(card bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT jsonb_build_object('card_id',c.id_card,'template_id',c.id_card_template,
        'name',t.card_name,'description',t.card_description,'img_link',t.img_link,
        'category',_template_card_category(t.id_card_template),
        'mechanics',_template_mechanics(c.id_card_template),'effect_program',_game_program(c.id_card))
    FROM cards c JOIN card_templates t USING(id_card_template) WHERE c.id_card = card
$$;

CREATE OR REPLACE FUNCTION public._game_choice_owner(g bigint, actor bigint, effect jsonb) RETURNS bigint
    LANGUAGE sql STABLE
    AS $$
    SELECT CASE WHEN effect->>'code' = 'DISCARD_FROM_HAND' OR effect->>'zone' = 'hand'
        THEN CASE effect->>'side'
            WHEN 'next' THEN _api_next_active_player(g,actor)
            WHEN 'selected' THEN (effect->>'selected_player')::bigint
            ELSE actor END
        ELSE actor END
$$;

CREATE OR REPLACE FUNCTION public._game_default_effect(code text) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
    SELECT CASE
      WHEN code IN ('TRIGGER_ON_TURN_START','TRIGGER_ON_ENTER_STABLE','TRIGGER_ON_LEAVE_STABLE')
        THEN jsonb_build_object('code',code,'effect',jsonb_build_object('code','DRAW_FROM_DECK','count',1))
      WHEN code = 'RESTRICT_CARD_PLAY' THEN jsonb_build_object('code',code,'blocked_code','STEAL_FROM_STABLE')
      WHEN code IN ('MOVE_TO_DECK','MOVE_TO_DISCARD','RETURN_TO_HAND','DESTROY_IN_STABLE','STEAL_FROM_STABLE')
        THEN jsonb_build_object('code',code,'zone','stable','side','next','position','top')
      WHEN code IN ('MOVE_TO_HAND','MOVE_TO_STABLE') THEN jsonb_build_object('code',code,'zone','discard','side','any')
      WHEN code = 'SACRIFICE_FROM_STABLE' THEN jsonb_build_object('code',code,'zone','stable','side','self')
      WHEN code IN ('DISCARD_FROM_HAND','SKIP_PLAYER_TURN') THEN jsonb_build_object('code',code,'side','next')
      WHEN code IN ('SEARCH_IN_DECK','SEARCH_IN_DISCARD') THEN jsonb_build_object('code',code,'filter','unicorn')
      ELSE jsonb_build_object('code',code) END
$$;

CREATE OR REPLACE FUNCTION public._game_downgrade_targets(g bigint, actor bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_effect_label(code text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_enrich_cards(cards_view jsonb) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(e || _game_card_view((e->>'card_id')::bigint) ORDER BY ord),'[]'::jsonb)
    FROM jsonb_array_elements(CASE WHEN jsonb_typeof(cards_view) = 'array' THEN cards_view ELSE '[]' END)
      WITH ORDINALITY AS x(e,ord)
$$;

CREATE OR REPLACE FUNCTION public._game_ensure_deck(g bigint) RETURNS void
    LANGUAGE sql
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_event_v3(g_user uuid, g bigint, action text, turn_no bigint, card bigint, target bigint, chosen_player bigint) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_expire_choice(g bigint, as_of timestamp with time zone) RETURNS boolean
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_group_jobs(jobs jsonb, owner_id bigint) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
    SELECT CASE WHEN jsonb_array_length(jobs) > 1
        THEN jsonb_build_array(jsonb_build_object('actor',owner_id,'order',jobs))
        ELSE jobs END
$$;

CREATE OR REPLACE FUNCTION public._game_leave_player(g bigint, player_id bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_log(g bigint, msg text) RETURNS void
    LANGUAGE sql
    AS $$ INSERT INTO game_effect_log(id_game, message) VALUES (g, msg) $$;

CREATE OR REPLACE FUNCTION public._game_move(card bigint, recipient bigint, zone text, deck_position text DEFAULT 'bottom'::text) RETURNS jsonb
    LANGUAGE plpgsql
    AS $_$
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
END $_$;

CREATE OR REPLACE FUNCTION public._game_opponents(g bigint, actor bigint, effect jsonb) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',p.id_player,
        'label','Игрок #' || p.id_player) ORDER BY p.move_order),'[]'::jsonb)
    FROM players p
    WHERE p.id_game = g AND p.id_player <> actor AND NOT _api_player_disqualified(g,p.id_player)
      AND (effect->>'code' = 'SKIP_PLAYER_TURN' OR EXISTS (
          SELECT 1 FROM jsonb_array_elements(_game_candidates(g,actor,effect)) c
          WHERE (c->>'owner')::bigint = p.id_player))
$$;

CREATE OR REPLACE FUNCTION public._game_order_owners(g bigint, jobs jsonb) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(j ORDER BY
        CASE WHEN p.move_order >= active.move_order THEN 0 ELSE 1 END,
        p.move_order, ord),'[]'::jsonb)
    FROM jsonb_array_elements(jobs) WITH ORDINALITY AS x(j,ord)
    JOIN players p ON p.id_player = (j->>'actor')::bigint
    JOIN game_turn_action_state ts ON ts.id_game = g
    JOIN players active ON active.id_player = ts.id_player
$$;

CREATE OR REPLACE FUNCTION public._game_pending_view(g bigint, viewer bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_play_blocked(g bigint, actor bigint, card bigint) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_program(card bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT _template_effect_program(c.id_card_template) FROM cards c WHERE c.id_card = card
$$;

CREATE OR REPLACE FUNCTION public._game_recipient(g bigint, actor bigint, effect jsonb) RETURNS bigint
    LANGUAGE sql STABLE
    AS $$
    SELECT CASE WHEN effect->>'recipient' = 'next' THEN _api_next_active_player(g,actor) ELSE actor END
$$;

CREATE OR REPLACE FUNCTION public._game_revalidate_pending(g bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_run(g bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_shuffle_deck(g bigint) RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
    DELETE FROM game_deck_order WHERE id_game = g;
    INSERT INTO game_deck_order(id_card, id_game, position)
    SELECT c.id_card, g, row_number() OVER (ORDER BY random())
    FROM cards c WHERE c.id_game = g
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card);
END $$;

CREATE OR REPLACE FUNCTION public._game_summary(p_id_game bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT jsonb_build_object(
        'id',             g.id_game,
        'name',           'Партия #' || g.id_game,
        'seats',          g.number_of_players,
        'occupied',       (SELECT count(*) FROM players p WHERE p.id_game = g.id_game),
        'needs_password', EXISTS (SELECT 1 FROM passwords pw WHERE pw.id_game = g.id_game),
        'started',        g.move_status)
    FROM games g WHERE g.id_game = p_id_game;
$$;

CREATE OR REPLACE FUNCTION public._game_track_stable_entry() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public._game_trigger_jobs(card bigint, owner_id bigint, event_code text) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'actor',owner_id,'source',card,'effect',e->'effect') ORDER BY ord),'[]'::jsonb)
    FROM jsonb_array_elements(_game_program(card)) WITH ORDINALITY AS x(e,ord)
    WHERE e->>'code' = event_code AND e ? 'effect'
$$;

CREATE OR REPLACE FUNCTION public._game_turn_jobs(g bigint, owner_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    r record; job jsonb; jobs jsonb := '[]';
    discard_penalty_queued boolean := false;
BEGIN
    FOR r IN
        SELECT pc.id_card, _template_card_category(c.id_card_template) AS category
        FROM player_cards pc JOIN cards c USING (id_card)
        WHERE pc.id_player = owner_id AND pc.is_public
        ORDER BY pc.stable_entry_order, pc.id_card
    LOOP
        FOR job IN SELECT value FROM jsonb_array_elements(
            _game_trigger_jobs(r.id_card, owner_id, 'TRIGGER_ON_TURN_START'))
            WITH ORDINALITY AS x(value, ord) ORDER BY ord
        LOOP
            IF r.category = 'downgrade'
               AND job->'effect'->>'code' = 'DISCARD_FROM_HAND'
               AND job->'effect'->>'side' = 'self' THEN
                IF discard_penalty_queued THEN CONTINUE; END IF;
                discard_penalty_queued := true;
            END IF;
            jobs := jobs || jsonb_build_array(job);
        END LOOP;
    END LOOP;
    RETURN jobs;
END $$;

CREATE OR REPLACE FUNCTION public._hand(p_id_player bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'card_id', c.id_card, 'template_id', c.id_card_template,
        'name', ct.card_name, 'description', ct.card_description, 'img_link', ct.img_link
    ) ORDER BY pc.id_card), '[]'::jsonb)
    FROM player_cards pc JOIN cards c ON c.id_card = pc.id_card
    JOIN card_templates ct ON ct.id_card_template = c.id_card_template
    WHERE pc.id_player = p_id_player AND NOT pc.is_public;
$$;

CREATE OR REPLACE FUNCTION public._template_card_category(template_id bigint) RETURNS text
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(t.card_category, CASE
        WHEN EXISTS (SELECT 1 FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
            WHERE tm.id_card_template = t.id_card_template AND m.mechanic_name = 'COUNT_AS_UNICORN')
        THEN CASE WHEN t.card_name LIKE 'Малыш: %' THEN 'baby_unicorn' ELSE 'unicorn' END
        WHEN EXISTS (SELECT 1 FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
            WHERE tm.id_card_template = t.id_card_template AND m.mechanic_name IN
              ('PROTECT_STABLE','EXTRA_ACTION','RESTRICT_CARD_PLAY','TRIGGER_ON_TURN_START',
               'TRIGGER_ON_ENTER_STABLE','TRIGGER_ON_LEAVE_STABLE')) THEN 'upgrade'
        ELSE 'spell' END)
    FROM card_templates t WHERE t.id_card_template = template_id
$$;

CREATE OR REPLACE FUNCTION public._template_effect_program(template_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(t.effect_program, (
        SELECT COALESCE(jsonb_agg(_game_default_effect(m.mechanic_name::text)
                                   ORDER BY m.id_mechanic),'[]'::jsonb)
        FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
        WHERE tm.id_card_template = t.id_card_template
          AND m.mechanic_name <> 'COUNT_AS_UNICORN'
    )) FROM card_templates t WHERE t.id_card_template = template_id
$$;

CREATE OR REPLACE FUNCTION public._template_mechanics(p_id_template bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(m.mechanic_name::text ORDER BY m.mechanic_name), '[]'::jsonb)
    FROM template_mechanics tm
    JOIN mechanics m ON m.id_mechanic = tm.id_mechanic
    WHERE tm.id_card_template = p_id_template;
$$;
