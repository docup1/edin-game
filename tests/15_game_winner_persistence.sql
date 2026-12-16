\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '15111111-1111-4111-8111-111111111111';
    u2 uuid := '15222222-2222-4222-8222-222222222222';
    created jsonb;
    result jsonb;
    gid bigint;
    host bigint;
    card_id bigint;
    template_id bigint;
    count_mechanic bigint;
    historic_finished_at timestamptz;
BEGIN
    gid := (api_create_game(u1, 2, NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2, gid, NULL);
    PERFORM api_start_game(u1, gid);
    SELECT id_player INTO host FROM players WHERE id_game = gid AND user_id = u1;

    SELECT id_mechanic INTO count_mechanic
    FROM mechanics WHERE mechanic_name = 'COUNT_AS_UNICORN';
    template_id := (sp_upsert_card_template(NULL, 'Проверочная победа',
        'Тестовый единорог.', 'test://timeout/winner-persistence')->>'id')::bigint;
    PERFORM sp_set_card_mechanics(template_id, ARRAY[count_mechanic]);
    PERFORM sp_add_cards_to_game(gid, template_id, 7);
    FOR card_id IN SELECT id_card FROM cards
        WHERE id_game = gid AND id_card_template = template_id
    LOOP
        PERFORM sp_move_card(host, card_id, 'stable');
    END LOOP;

    IF api_winner(gid) IS DISTINCT FROM host THEN
        RAISE EXCEPTION 'seven unicorns must persist a winner';
    END IF;

    SELECT finished_at INTO historic_finished_at
    FROM games WHERE id_game = gid;
    IF historic_finished_at IS NULL THEN RAISE EXCEPTION 'new win must record its finish date'; END IF;

    result := api_game_event(u1, gid, 'end', 1, NULL, NULL);
    IF result->>'error' IS DISTINCT FROM 'game_finished' THEN
        RAISE EXCEPTION 'finished game must stay finished: %', result;
    END IF;
    IF (SELECT finished_at FROM games WHERE id_game = gid) IS DISTINCT FROM historic_finished_at THEN
        RAISE EXCEPTION 'checking a result must not change its finish date';
    END IF;

    DELETE FROM template_mechanics
    WHERE id_card_template = template_id AND id_mechanic = count_mechanic;
    IF api_winner(gid) IS DISTINCT FROM host THEN
        RAISE EXCEPTION 'catalogue edits must not reopen a persisted win';
    END IF;
    result := fn_get_profile_games(u1);
    IF NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(result->'completed') AS game
        WHERE (game->>'id')::bigint = gid AND game->>'result' = 'win'
    ) THEN
        RAISE EXCEPTION 'profile history must keep the winner after catalogue edits: %', result;
    END IF;
END $$;
ROLLBACK;
