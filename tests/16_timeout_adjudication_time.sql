\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '16111111-1111-4111-8111-111111111111';
    u2 uuid := '16222222-2222-4222-8222-222222222222';
    gid bigint;
    as_of timestamptz;
    processed boolean;
BEGIN
    gid := (api_create_game(u1, 2, NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2, gid, NULL);
    PERFORM api_start_game(u1, gid);

    UPDATE game_turn_action_state
       SET turn_started_at = clock_timestamp() - interval '5 minutes 1 second'
     WHERE id_game = gid;
    as_of := clock_timestamp() - interval '2 seconds';
    SELECT _api_apply_game_timeout(gid, as_of) INTO processed;
    IF processed THEN RAISE EXCEPTION 'a request adjudicated before deadline must not time out'; END IF;
    IF EXISTS (SELECT 1 FROM players WHERE id_game = gid AND disqualified_at IS NOT NULL) THEN
        RAISE EXCEPTION 'pre-deadline adjudication must preserve the player';
    END IF;
END $$;
ROLLBACK;
