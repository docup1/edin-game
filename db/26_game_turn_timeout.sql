-- Game history, turn clocks and timeout adjudication. Schema is defined in init.sql.
BEGIN;

CREATE OR REPLACE FUNCTION _api_track_new_game_time()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.move_status AND NEW.started_at IS NULL THEN
        NEW.started_at := clock_timestamp();
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE TRIGGER tr_game_history_insert
BEFORE INSERT ON games
FOR EACH ROW EXECUTE FUNCTION _api_track_new_game_time();

CREATE OR REPLACE FUNCTION _api_initialize_game_turn_clock()
RETURNS trigger LANGUAGE plpgsql AS $$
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

CREATE OR REPLACE TRIGGER tr_game_turn_clock_start
AFTER UPDATE OF move_status ON games
FOR EACH ROW EXECUTE FUNCTION _api_initialize_game_turn_clock();

CREATE OR REPLACE FUNCTION _api_player_disqualified(p_game_id bigint, p_player_id bigint)
RETURNS boolean LANGUAGE sql STABLE AS $$
    SELECT EXISTS (
        SELECT 1 FROM players
        WHERE id_game = p_game_id AND id_player = p_player_id
          AND disqualified_at IS NOT NULL
    )
$$;

CREATE OR REPLACE FUNCTION _api_active_player_count(p_game_id bigint)
RETURNS integer LANGUAGE sql STABLE AS $$
    SELECT count(*)::integer
    FROM players p
    WHERE p.id_game = p_game_id
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
$$;

CREATE OR REPLACE FUNCTION _api_next_active_player(p_game_id bigint, p_after_player bigint)
RETURNS bigint LANGUAGE plpgsql STABLE AS $$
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

CREATE OR REPLACE FUNCTION api_winner(p_game_id bigint)
RETURNS bigint LANGUAGE plpgsql STABLE AS $$
DECLARE
    game_started boolean;
    winner_id bigint;
    active_count integer;
BEGIN
    SELECT move_status INTO game_started FROM games WHERE id_game = p_game_id;
    IF NOT FOUND OR NOT game_started THEN RETURN NULL; END IF;

    SELECT g.winner_id INTO winner_id
    FROM games g
    WHERE g.id_game = p_game_id;
    IF winner_id IS NOT NULL THEN RETURN winner_id; END IF;
    -- Resolve the entire effect chain before checking victory.
    IF EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game = p_game_id) THEN RETURN NULL; END IF;

    SELECT p.id_player INTO winner_id
    FROM players p
    JOIN player_cards pc USING (id_player)
    JOIN cards c USING (id_card)
    JOIN template_mechanics tm USING (id_card_template)
    JOIN mechanics m USING (id_mechanic)
    WHERE p.id_game = p_game_id
      AND pc.is_public
      AND m.mechanic_name = 'COUNT_AS_UNICORN'
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
    GROUP BY p.id_player, p.move_order
    HAVING count(*) >= 7
    ORDER BY p.move_order
    LIMIT 1;
    IF winner_id IS NOT NULL THEN RETURN winner_id; END IF;

    SELECT count(*)::integer, min(p.id_player)
      INTO active_count, winner_id
    FROM players p
    WHERE p.id_game = p_game_id
      AND NOT _api_player_disqualified(p_game_id, p.id_player);
    IF active_count = 1 THEN RETURN winner_id; END IF;
    RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION _api_mark_game_finished(p_game_id bigint)
RETURNS void LANGUAGE plpgsql AS $$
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

CREATE OR REPLACE FUNCTION _api_record_game_winner()
RETURNS trigger LANGUAGE plpgsql AS $$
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

CREATE OR REPLACE TRIGGER tr_game_record_winner
AFTER INSERT OR UPDATE OR DELETE ON player_cards
FOR EACH ROW EXECUTE FUNCTION _api_record_game_winner();

CREATE OR REPLACE FUNCTION _api_finish_game_turn(
    p_game_id bigint, p_player_id bigint, p_turn bigint
) RETURNS void LANGUAGE plpgsql AS $$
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

CREATE OR REPLACE FUNCTION _api_apply_game_timeout(
    p_game_id bigint, p_as_of timestamptz DEFAULT clock_timestamp()
)
RETURNS boolean LANGUAGE plpgsql AS $$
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

CREATE OR REPLACE FUNCTION api_process_game_timeouts(p_game_id bigint DEFAULT NULL)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
    game_id bigint;
    processed integer := 0;
BEGIN
    IF p_game_id IS NOT NULL THEN
        PERFORM 1 FROM games g WHERE g.id_game = p_game_id FOR UPDATE SKIP LOCKED;
        IF NOT FOUND THEN RETURN 0; END IF;
        IF _api_apply_game_timeout(p_game_id) THEN RETURN 1; END IF;
        RETURN 0;
    END IF;

    FOR game_id IN
        SELECT g.id_game
        FROM games g
        JOIN game_turn_action_state s ON s.id_game = g.id_game
        WHERE g.move_status
          AND s.turn_started_at <= clock_timestamp() - interval '5 minutes'
          AND api_winner(g.id_game) IS NULL
        ORDER BY g.id_game
        FOR UPDATE OF g SKIP LOCKED
    LOOP
        IF _api_apply_game_timeout(game_id) THEN processed := processed + 1; END IF;
    END LOOP;
    RETURN processed;
END $$;

-- Return only changed game IDs for the Reactive SQL background job.
-- Limit each transaction and skip games currently locked by player requests.
CREATE OR REPLACE FUNCTION api_process_due_game_timeouts()
RETURNS TABLE (game_id bigint) LANGUAGE plpgsql AS $$
DECLARE
    due_game_id bigint;
BEGIN
    FOR due_game_id IN
        SELECT g.id_game
        FROM games g
        JOIN game_turn_action_state s ON s.id_game = g.id_game
        WHERE g.move_status
          AND s.turn_started_at <= clock_timestamp() - interval '5 minutes'
          AND api_winner(g.id_game) IS NULL
        ORDER BY g.id_game
        LIMIT 25
        FOR UPDATE OF g SKIP LOCKED
    LOOP
        IF api_process_game_timeouts(due_game_id) > 0 THEN
            game_id := due_game_id;
            RETURN NEXT;
        END IF;
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION api_game_event(
    p_user_id uuid, p_game_id bigint, p_action text, p_turn bigint,
    p_card_id bigint DEFAULT NULL, p_target_id bigint DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    g games%ROWTYPE;
    turn_state game_turn_action_state%ROWTYPE;
    player_id bigint;
    current_player bigint;
    current_turn bigint;
    card_template bigint;
    target_owner bigint;
    hand_size integer;
    actions_used integer;
    actions_allowed integer;
    expired_player bigint;
    adjudication_time timestamptz;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    adjudication_time := clock_timestamp();
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    SELECT id_player INTO player_id
    FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF player_id IS NULL THEN RETURN jsonb_build_object('error', 'forbidden'); END IF;
    IF NOT g.move_status THEN RETURN jsonb_build_object('error', 'game_not_started'); END IF;

    SELECT * INTO turn_state
    FROM game_turn_action_state WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'turn_state_missing'); END IF;
    current_player := turn_state.id_player;
    current_turn := turn_state.turn_number;

    IF turn_state.turn_started_at IS NOT NULL
       AND turn_state.turn_started_at <= adjudication_time - interval '5 minutes' THEN
        expired_player := current_player;
        IF _api_apply_game_timeout(p_game_id, adjudication_time) THEN
            IF expired_player = player_id THEN
                RETURN jsonb_build_object('error', 'turn_expired');
            END IF;
            RETURN jsonb_build_object('error', 'stale_turn');
        END IF;
    END IF;

    IF _api_player_disqualified(p_game_id, player_id) THEN
        RETURN jsonb_build_object('error', 'disqualified');
    END IF;
    IF api_winner(p_game_id) IS NOT NULL THEN
        PERFORM _api_mark_game_finished(p_game_id);
        RETURN jsonb_build_object('error', 'game_finished');
    END IF;
    IF p_turn IS DISTINCT FROM current_turn THEN
        RETURN jsonb_build_object('error', 'stale_turn');
    END IF;
    IF player_id <> current_player THEN
        RETURN jsonb_build_object('error', 'not_your_turn');
    END IF;

    actions_used := turn_state.actions_used;
    actions_allowed := _api_game_action_limit(player_id);

    IF p_action = 'end' THEN
        IF (SELECT count(*) FROM player_cards
            WHERE id_player = player_id AND NOT is_public) > 7 THEN
            RETURN jsonb_build_object('error', 'hand_limit');
        END IF;
        PERFORM _api_finish_game_turn(p_game_id, player_id, current_turn);
        RETURN '{}'::jsonb;
    END IF;
    IF p_action IS NULL OR p_action NOT IN ('play', 'discard') THEN
        RETURN jsonb_build_object('error', 'invalid_action');
    END IF;
    IF p_action = 'play' AND actions_used >= actions_allowed THEN
        RETURN jsonb_build_object('error', 'action_limit');
    END IF;

    SELECT c.id_card_template INTO card_template
    FROM cards c JOIN player_cards pc USING (id_card)
    WHERE c.id_game = p_game_id AND c.id_card = p_card_id
      AND pc.id_player = player_id AND NOT pc.is_public;
    IF card_template IS NULL THEN
        RETURN jsonb_build_object('error', 'card_not_in_hand');
    END IF;

    IF p_action = 'discard' THEN
        SELECT count(*) INTO hand_size
        FROM player_cards WHERE id_player = player_id AND NOT is_public;
        IF hand_size <= 7 THEN RETURN jsonb_build_object('error', 'invalid_action'); END IF;
        PERFORM sp_move_card(NULL, p_card_id, 'discard');
        SELECT count(*) INTO hand_size
        FROM player_cards WHERE id_player = player_id AND NOT is_public;
        IF actions_used >= actions_allowed AND hand_size <= 7
           AND api_winner(p_game_id) IS NULL THEN
            PERFORM _api_finish_game_turn(p_game_id, player_id, current_turn);
        END IF;
        RETURN '{}'::jsonb;
    END IF;

    IF p_target_id IS NULL AND EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
        WHERE tm.id_card_template = card_template AND m.mechanic_name = 'STEAL_FROM_STABLE'
    ) AND EXISTS (
        SELECT 1 FROM player_cards pc JOIN players p USING (id_player)
        WHERE p.id_game = p_game_id AND p.id_player <> player_id AND pc.is_public
          AND NOT _api_player_disqualified(p_game_id, p.id_player)
          AND NOT EXISTS (
              SELECT 1 FROM player_cards p2 JOIN cards c2 USING (id_card)
              JOIN template_mechanics tm2 USING (id_card_template)
              JOIN mechanics m2 USING (id_mechanic)
              WHERE p2.id_player = p.id_player AND p2.is_public
                AND m2.mechanic_name = 'PROTECT_STABLE'
          )
    ) THEN
        RETURN jsonb_build_object('error', 'target_required');
    END IF;

    IF p_target_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
        WHERE tm.id_card_template = card_template AND m.mechanic_name = 'STEAL_FROM_STABLE'
    ) THEN
        SELECT pc.id_player INTO target_owner
        FROM player_cards pc JOIN players p USING (id_player)
        WHERE pc.id_card = p_target_id AND pc.is_public AND p.id_game = p_game_id
          AND p.id_player <> player_id
          AND NOT _api_player_disqualified(p_game_id, p.id_player);
        IF target_owner IS NULL THEN
            RETURN jsonb_build_object('error', 'invalid_target');
        END IF;
        IF EXISTS (
            SELECT 1 FROM player_cards pc JOIN cards c USING (id_card)
            JOIN template_mechanics tm USING (id_card_template)
            JOIN mechanics m USING (id_mechanic)
            WHERE pc.id_player = target_owner AND pc.is_public
              AND m.mechanic_name = 'PROTECT_STABLE'
        ) THEN
            RETURN jsonb_build_object('error', 'stable_protected');
        END IF;
    END IF;

    IF EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
        WHERE tm.id_card_template = card_template
          AND m.mechanic_name IN ('COUNT_AS_UNICORN', 'PROTECT_STABLE', 'EXTRA_ACTION')
    ) THEN
        PERFORM sp_move_card(player_id, p_card_id, 'stable');
    ELSE
        PERFORM sp_move_card(NULL, p_card_id, 'discard');
    END IF;

    IF EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
        WHERE tm.id_card_template = card_template AND m.mechanic_name = 'DRAW_FROM_DECK'
    ) THEN
        PERFORM sp_draw(p_game_id, player_id);
    END IF;
    IF target_owner IS NOT NULL THEN
        PERFORM sp_move_card(player_id, p_target_id, 'stable');
    END IF;

    UPDATE game_turn_action_state
       SET actions_used = game_turn_action_state.actions_used + 1
     WHERE id_game = p_game_id
     RETURNING game_turn_action_state.actions_used INTO actions_used;
    actions_allowed := _api_game_action_limit(player_id);
    SELECT count(*) INTO hand_size
    FROM player_cards WHERE id_player = player_id AND NOT is_public;

    PERFORM _api_mark_game_finished(p_game_id);
    IF api_winner(p_game_id) IS NULL
       AND actions_used >= actions_allowed AND hand_size <= 7 THEN
        PERFORM _api_finish_game_turn(p_game_id, player_id, current_turn);
    END IF;
    RETURN '{}'::jsonb;
END $$;

CREATE OR REPLACE FUNCTION _api_base_game_state(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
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

COMMIT;
