\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '17111111-1111-4111-8111-111111111111';
    u2 uuid := '17222222-2222-4222-8222-222222222222';
    due1 bigint;
    due2 bigint;
    pending bigint;
    processed_ids bigint[];
BEGIN
    due1 := (api_create_game(u1, 2, NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2, due1, NULL);
    PERFORM api_start_game(u1, due1);
    due2 := (api_create_game(u1, 2, NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2, due2, NULL);
    PERFORM api_start_game(u1, due2);
    pending := (api_create_game(u1, 2, NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2, pending, NULL);
    PERFORM api_start_game(u1, pending);

    UPDATE game_turn_action_state
       SET turn_started_at = clock_timestamp() - interval '5 minutes 1 second'
     WHERE id_game IN (due1, due2);

    SELECT array_agg(game_id ORDER BY game_id) INTO processed_ids
      FROM api_process_due_game_timeouts()
     WHERE game_id IN (due1, due2, pending);
    IF processed_ids IS DISTINCT FROM ARRAY[due1, due2] THEN
        RAISE EXCEPTION 'expected only due games, got %', processed_ids;
    END IF;
    IF EXISTS (SELECT 1 FROM players WHERE id_game = pending AND disqualified_at IS NOT NULL)
       OR (SELECT count(*) FROM players WHERE id_game IN (due1, due2) AND disqualified_at IS NOT NULL) <> 2 THEN
        RAISE EXCEPTION 'incorrect disqualification state';
    END IF;
    IF EXISTS (SELECT 1 FROM api_process_due_game_timeouts() WHERE game_id IN (due1, due2, pending)) THEN
        RAISE EXCEPTION 'processed games must not be returned again';
    END IF;
END $$;
ROLLBACK;
