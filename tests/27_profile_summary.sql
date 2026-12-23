\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '27111111-1111-4111-8111-111111111111';
    u2 uuid := '27222222-2222-4222-8222-222222222222';
    u3 uuid := '27333333-3333-4333-8333-333333333333';
    g bigint;
    waiting bigint;
BEGIN
    IF fn_profile_summary(u1) <> '{"total":0,"wins":0,"losses":0,"active":0}'::jsonb THEN
        RAISE EXCEPTION 'Empty profile has nonzero statistics';
    END IF;
    waiting := (api_create_game(u1, 2, NULL)->>'game_id')::bigint;
    g := (api_create_game(u1, 3, NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2, g, NULL);
    PERFORM api_join_game(u3, g, NULL);
    PERFORM api_start_game(u1, g);
    PERFORM api_leave_game(u2, g);
    IF fn_profile_summary(u2) <> '{"total":1,"wins":0,"losses":1,"active":0}'::jsonb THEN
        RAISE EXCEPTION 'Leaving must complete the participation: %', fn_profile_summary(u2);
    END IF;
    PERFORM api_leave_game(u3, g);
    IF fn_profile_summary(u1) <> '{"total":1,"wins":1,"losses":0,"active":1}'::jsonb THEN
        RAISE EXCEPTION 'Winner and waiting game statistics are incorrect: %', fn_profile_summary(u1);
    END IF;
END $$;
ROLLBACK;
