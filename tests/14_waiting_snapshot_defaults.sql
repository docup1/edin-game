\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '14111111-1111-4111-8111-111111111111';
    gid bigint;
    state jsonb;
BEGIN
    gid := (api_create_game(u1, 2, NULL)->>'game_id')::bigint;
    state := api_get_game_state(u1, gid);
    IF state->>'actions_used' IS DISTINCT FROM '0'
       OR state->>'actions_remaining' IS DISTINCT FROM '1' THEN
        RAISE EXCEPTION 'waiting snapshots must preserve numeric action defaults: %', state;
    END IF;
END $$;
ROLLBACK;
