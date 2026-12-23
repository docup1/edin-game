\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '11111111-1111-4111-8111-111111111111';
    u2 uuid := '22222222-2222-4222-8222-222222222222';
    created jsonb;
    result jsonb;
    gid bigint;
    pid bigint;
    cid bigint;
    action_template bigint;
    action_card bigint;
    draw_mechanic bigint;
    extra_action_mechanic bigint;
    extra_action_template bigint;
    bonus_card bigint;
    hand_size integer;
    plain_template bigint;
    plain_mechanic bigint;
BEGIN
    created := api_create_game(u1, 2, NULL);
    gid := (created->>'game_id')::bigint;
    PERFORM api_join_game(u2, gid, NULL);
    result := api_start_game(u1, gid);
    IF result ? 'error' THEN RAISE EXCEPTION 'could not start fixture: %', result; END IF;
    SELECT id_player INTO pid FROM players WHERE id_game = gid AND user_id = u1;
    SELECT id_mechanic INTO extra_action_mechanic
    FROM mechanics WHERE mechanic_name = 'EXTRA_ACTION';
    extra_action_template := (sp_upsert_card_template(NULL, 'Тестовый дополнительный ход',
        'Разрешает дополнительное действие.', 'test://gateway/extra-action')->>'id')::bigint;
    PERFORM sp_set_card_mechanics(extra_action_template, ARRAY[extra_action_mechanic]);
    PERFORM sp_add_cards_to_game(gid, extra_action_template, 2);
    FOR bonus_card IN SELECT id_card FROM cards
        WHERE id_game = gid AND id_card_template = extra_action_template
    LOOP
        PERFORM sp_move_card(pid, bonus_card, 'stable');
    END LOOP;
    result := api_get_game_state(u1, gid);
    IF result->>'turn' IS DISTINCT FROM '1' OR (result->>'your_turn')::boolean IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'snapshot must expose current turn: %', result;
    END IF;
    IF jsonb_array_length(result->'available') <> 6 THEN
        RAISE EXCEPTION 'snapshot must expose playable cards for the current player';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(result->'players') p,
                   jsonb_array_elements(CASE WHEN jsonb_typeof(p->'hand') = 'array' THEN p->'hand' ELSE '[]'::jsonb END) card
                   WHERE p->>'id_player' = pid::text AND length(card->>'description') > 0) THEN
        RAISE EXCEPTION 'the player must see descriptions of cards in their hand';
    END IF;
    result := api_get_game_state(u2, gid);
    IF (result->>'your_turn')::boolean IS DISTINCT FROM false OR jsonb_array_length(result->'available') <> 0 THEN
        RAISE EXCEPTION 'opponent must not receive playable cards: %', result;
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(result->'players') p
               WHERE p->>'user_id' = u1::text AND p->'hand' <> 'null'::jsonb) THEN
        RAISE EXCEPTION 'snapshot leaked other player hand';
    END IF;

    SELECT id_mechanic INTO draw_mechanic FROM mechanics WHERE mechanic_name = 'DRAW_FROM_DECK';
    action_template := (sp_upsert_card_template(NULL, 'Тестовый добор', 'Разовый добор.',
        'test://gateway/action-draw')->>'id')::bigint;
    PERFORM sp_set_card_mechanics(action_template, ARRAY[draw_mechanic]);
    PERFORM sp_add_cards_to_game(gid, action_template, 1);
    SELECT id_card INTO action_card FROM cards
    WHERE id_game = gid AND id_card_template = action_template;
    PERFORM sp_move_card(pid, action_card, 'hand');
    SELECT count(*) INTO hand_size FROM player_cards WHERE id_player = pid AND NOT is_public;
    result := api_game_event(u1, gid, 'play', 1, action_card, NULL);
    IF result ? 'error'
       OR NOT EXISTS (SELECT 1 FROM discard WHERE id_card = action_card)
       OR EXISTS (SELECT 1 FROM player_cards WHERE id_card = action_card)
       OR (SELECT count(*) FROM player_cards WHERE id_player = pid AND NOT is_public) <> hand_size THEN
        RAISE EXCEPTION 'one-shot draw card must resolve, draw, and enter discard: %', result;
    END IF;

    SELECT id_card INTO cid FROM player_cards
    WHERE id_player = pid AND NOT is_public ORDER BY id_card LIMIT 1;
    result := api_game_event(u1, gid, 'discard', 1, cid, NULL);
    IF result->>'error' IS DISTINCT FROM 'invalid_action'
       OR NOT EXISTS (SELECT 1 FROM player_cards WHERE id_player = pid AND id_card = cid AND NOT is_public) THEN
        RAISE EXCEPTION 'discard below hand limit must be rejected: %', result;
    END IF;
    PERFORM sp_draw(gid, pid);
    result := api_game_event(u1, gid, 'discard', 1, cid, NULL);
    IF result ? 'error'
       OR EXISTS (SELECT 1 FROM player_cards WHERE id_player = pid AND id_card = cid)
       OR (SELECT count(*) FROM player_cards WHERE id_player = pid AND NOT is_public) <> 7 THEN
        RAISE EXCEPTION 'discard over hand limit must reduce hand to seven: %', result;
    END IF;

    -- A plain unicorn keeps this turn test independent of random card effects.
    SELECT id_mechanic INTO plain_mechanic FROM mechanics WHERE mechanic_name = 'COUNT_AS_UNICORN';
    plain_template := (sp_upsert_card_template(NULL, 'Простой единорог', 'Без эффекта',
        'test://gateway/plain-unicorn')->>'id')::bigint;
    PERFORM sp_set_card_mechanics(plain_template, ARRAY[plain_mechanic]);
    PERFORM sp_add_cards_to_game(gid, plain_template, 1);
    SELECT id_card INTO cid FROM cards WHERE id_game = gid AND id_card_template = plain_template;
    PERFORM sp_move_card(pid, cid, 'hand');
    result := api_game_event(u2, gid, 'play', 1, cid, NULL);
    IF result->>'error' IS DISTINCT FROM 'not_your_turn' THEN
        RAISE EXCEPTION 'another player must not play: %', result;
    END IF;
    result := api_game_event(u1, gid, 'play', 2, cid, NULL);
    IF result->>'error' IS DISTINCT FROM 'stale_turn' THEN
        RAISE EXCEPTION 'stale turn must be rejected: %', result;
    END IF;
    result := api_game_event(u1, gid, 'play', 1, cid, NULL);
    IF result ? 'error' OR NOT EXISTS (SELECT 1 FROM player_cards WHERE id_player = pid AND id_card = cid AND is_public) THEN
        RAISE EXCEPTION 'playing a card must move it to own stable: %', result;
    END IF;
    result := api_game_event(u1, gid, 'end', 1, NULL, NULL);
    IF result ? 'error' THEN RAISE EXCEPTION 'current player must end turn: %', result; END IF;
    result := api_game_event(u1, gid, 'end', 1, NULL, NULL);
    IF result->>'error' IS DISTINCT FROM 'stale_turn' THEN
        RAISE EXCEPTION 'old turn must not end twice: %', result;
    END IF;
    FOR cid IN SELECT c.id_card FROM cards c WHERE c.id_game = gid
        AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
        AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card)
        AND EXISTS (SELECT 1 FROM template_mechanics tm JOIN mechanics m USING (id_mechanic)
                    WHERE tm.id_card_template = c.id_card_template AND m.mechanic_name = 'COUNT_AS_UNICORN')
        ORDER BY c.id_card LIMIT 5 LOOP
        PERFORM sp_move_card(pid, cid, 'stable');
    END LOOP;
    result := api_get_game_state(u1, gid);
    IF result->>'winner_id' IS DISTINCT FROM pid::text THEN
        RAISE EXCEPTION 'seven unicorns must determine a winner: %', result;
    END IF;
    result := api_game_event(u2, gid, 'end', 2, NULL, NULL);
    IF result->>'error' IS DISTINCT FROM 'game_finished' THEN
        RAISE EXCEPTION 'finished game must reject moves: %', result;
    END IF;
END $$;
ROLLBACK;
