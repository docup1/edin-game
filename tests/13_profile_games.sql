\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '13111111-1111-4111-8111-111111111111';
    u2 uuid := '13222222-2222-4222-8222-222222222222';
    u3 uuid := '13444444-4444-4444-8444-444444444444';
    outsider uuid := '13333333-3333-4333-8333-333333333333';
    waiting_game bigint;
    timeout_game bigint;
    profile jsonb;
    created jsonb;
BEGIN
    created := api_create_game(u1, 2, NULL);
    waiting_game := (created->>'game_id')::bigint;

    created := api_create_game(u1, 3, NULL);
    timeout_game := (created->>'game_id')::bigint;
    PERFORM api_join_game(u2, timeout_game, NULL);
    PERFORM api_join_game(u3, timeout_game, NULL);
    PERFORM api_start_game(u1, timeout_game);
    UPDATE game_turn_action_state
       SET turn_started_at = clock_timestamp() - interval '5 minutes 1 second'
     WHERE id_game = timeout_game;
    PERFORM api_process_game_timeouts(timeout_game);

    profile := fn_get_profile_games(u1);
    IF NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(profile->'active') AS game
        WHERE (game->>'id')::bigint = waiting_game
          AND game->>'status' = 'waiting'
          AND game->>'created_at' IS NOT NULL
    ) THEN
        RAISE EXCEPTION 'profile must show a newly-created waiting game with its date: %', profile;
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(profile->'completed') AS game
        WHERE (game->>'id')::bigint = timeout_game
          AND game->>'result' = 'disqualified'
          AND game->>'status' = 'playing'
          AND game->>'disqualified_at' IS NOT NULL
          AND game->>'finished_at' IS NULL
    ) THEN
        RAISE EXCEPTION 'profile must show the personal disqualification time while the match continues: %', profile;
    END IF;

    UPDATE game_turn_action_state
       SET turn_started_at = clock_timestamp() - interval '5 minutes 1 second'
     WHERE id_game = timeout_game;
    PERFORM api_process_game_timeouts(timeout_game);
    profile := fn_get_profile_games(u1);
    IF NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(profile->'completed') AS game
        WHERE (game->>'id')::bigint = timeout_game
          AND game->>'result' = 'disqualified'
          AND game->>'status' = 'completed'
          AND (game->>'disqualified_at')::timestamptz
              < (game->>'finished_at')::timestamptz
    ) THEN
        RAISE EXCEPTION 'a later match finish must not replace the player elimination time: %', profile;
    END IF;
    IF profile::text LIKE '%' || outsider::text || '%'
       OR profile::text LIKE '%' || u2::text || '%' THEN
        RAISE EXCEPTION 'profile response must not expose identities: %', profile;
    END IF;

    profile := fn_get_profile_games(outsider);
    IF jsonb_array_length(profile->'active') <> 0
       OR jsonb_array_length(profile->'completed') <> 0 THEN
        RAISE EXCEPTION 'another user must not see these matches: %', profile;
    END IF;
END $$;
ROLLBACK;
