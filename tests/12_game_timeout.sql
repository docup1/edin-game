\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '12111111-1111-4111-8111-111111111111';
    u2 uuid := '12222222-2222-4222-8222-222222222222';
    u3 uuid := '12333333-3333-4333-8333-333333333333';
    created jsonb;
    result jsonb;
    gid bigint;
    p1 bigint;
    p2 bigint;
    p3 bigint;
    affected integer;
BEGIN
    created := api_create_game(u1, 3, NULL);
    gid := (created->>'game_id')::bigint;
    PERFORM api_join_game(u2, gid, NULL);
    PERFORM api_join_game(u3, gid, NULL);
    result := api_start_game(u1, gid);
    IF result ? 'error' THEN RAISE EXCEPTION 'could not start fixture: %', result; END IF;

    SELECT id_player INTO p1 FROM players WHERE id_game = gid AND user_id = u1;
    SELECT id_player INTO p2 FROM players WHERE id_game = gid AND user_id = u2;
    SELECT id_player INTO p3 FROM players WHERE id_game = gid AND user_id = u3;

    UPDATE game_turn_action_state
       SET turn_started_at = clock_timestamp() - interval '5 minutes 1 second'
     WHERE id_game = gid;
    SELECT api_process_game_timeouts(gid) INTO affected;
    IF affected <> 1 THEN RAISE EXCEPTION 'expected one timed-out player, got %', affected; END IF;
    IF NOT EXISTS (SELECT 1 FROM players WHERE id_game = gid AND id_player = p1
                   AND disqualified_at IS NOT NULL AND disqualification_reason = 'turn_timeout') THEN
        RAISE EXCEPTION 'timed-out player must be disqualified';
    END IF;
    IF EXISTS (SELECT 1 FROM player_cards WHERE id_player = p1) THEN
        RAISE EXCEPTION 'disqualified player cards must go to discard';
    END IF;

    result := api_get_game_state(u2, gid);
    IF result->>'turn' IS DISTINCT FROM '2'
       OR result->>'current_player_id' IS DISTINCT FROM p2::text
       OR (result->>'your_turn')::boolean IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'next active player must receive turn two: %', result;
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(result->'players') AS player
        WHERE player->>'id_player' = p1::text AND (player->>'disqualified')::boolean
    ) THEN
        RAISE EXCEPTION 'snapshot must expose disqualified status: %', result;
    END IF;

    result := api_game_event(u2, gid, 'end', 2, NULL, NULL);
    IF result ? 'error' THEN RAISE EXCEPTION 'active player must complete turn: %', result; END IF;
    result := api_get_game_state(u3, gid);
    IF result->>'turn' IS DISTINCT FROM '3'
       OR result->>'current_player_id' IS DISTINCT FROM p3::text THEN
        RAISE EXCEPTION 'turn rotation must skip the disqualified player: %', result;
    END IF;

    UPDATE game_turn_action_state
       SET turn_started_at = clock_timestamp() - interval '5 minutes 1 second'
     WHERE id_game = gid;
    SELECT api_process_game_timeouts(gid) INTO affected;
    IF affected <> 1 THEN RAISE EXCEPTION 'expected second timeout, got %', affected; END IF;
    result := api_get_game_state(u3, gid);
    IF result->>'winner_id' IS DISTINCT FROM p2::text THEN
        RAISE EXCEPTION 'last active player must win: %', result;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM games WHERE id_game = gid AND finished_at IS NOT NULL) THEN
        RAISE EXCEPTION 'timeout victory must record the finish time';
    END IF;

    created := api_create_game(u1, 2, NULL);
    gid := (created->>'game_id')::bigint;
    PERFORM api_join_game(u2, gid, NULL);
    PERFORM api_start_game(u1, gid);
    UPDATE game_turn_action_state
       SET turn_started_at = clock_timestamp() - interval '5 minutes 1 second'
     WHERE id_game = gid;
    result := api_game_event(u1, gid, 'end', 1, NULL, NULL);
    IF result->>'error' IS DISTINCT FROM 'turn_expired' THEN
        RAISE EXCEPTION 'late action must be rejected while applying timeout: %', result;
    END IF;
END $$;
ROLLBACK;
