\set ON_ERROR_STOP on
BEGIN;

DO $$
DECLARE
    host_id uuid := '11111111-1111-4111-8111-111111111111';
    guest_id uuid := '22222222-2222-4222-8222-222222222222';
    outsider_id uuid := '33333333-3333-4333-8333-333333333333';
    created jsonb;
    result jsonb;
    game_id bigint;
    baby1 bigint;
    baby2 bigint;
BEGIN
    IF api_identity_uuid('https://id.example', 'user-42') IS NULL OR
       api_identity_uuid('https://id.example', 'user-42') <> api_identity_uuid('https://id.example', 'user-42') OR
       api_identity_uuid('https://id.example', 'user-42') = api_identity_uuid('https://id.example', 'user-43') OR
       api_identity_uuid('https://id.example', 'user-42') = api_identity_uuid('https://other.example', 'user-42') OR
       api_identity_uuid('', 'user-42') IS NOT NULL OR api_identity_uuid('https://id.example', '') IS NOT NULL THEN
        RAISE EXCEPTION 'identity mapping must be stable, scoped and reject empty inputs';
    END IF;
    IF api_create_game(host_id, 2, repeat('я', 40))->>'error' IS DISTINCT FROM 'invalid_password' THEN
        RAISE EXCEPTION 'bcrypt password limit is in bytes, not characters';
    END IF;
    INSERT INTO card_templates(card_name, card_description, img_link)
    VALUES ('Малыш: тест 1', 'Малыш', 'test://gateway-baby-1') RETURNING id_card_template INTO baby1;
    INSERT INTO card_templates(card_name, card_description, img_link)
    VALUES ('Малыш: тест 2', 'Малыш', 'test://gateway-baby-2') RETURNING id_card_template INTO baby2;
    created := api_create_game(host_id, 2, 'secret');
    game_id := (created->>'game_id')::bigint;
    IF game_id IS NULL OR NOT (created->>'is_host')::boolean THEN
        RAISE EXCEPTION 'create must return host and game';
    END IF;
    IF (SELECT count(*) FROM cards WHERE id_game = game_id) <> 100 THEN
        RAISE EXCEPTION 'create must populate the 100-card starter deck';
    END IF;
    INSERT INTO cards(id_game, id_card_template)
    SELECT game_id, id_card_template FROM card_templates WHERE id_card_template IN (baby1, baby2);
    INSERT INTO cards(id_game, id_card_template)
    SELECT game_id, id_card_template FROM card_templates WHERE id_card_template NOT IN (baby1, baby2) LIMIT 10;

    result := api_join_game(guest_id, game_id, 'wrong');
    IF result->>'error' IS DISTINCT FROM 'invalid_password' THEN
        RAISE EXCEPTION 'wrong password must be rejected: %', result;
    END IF;
    IF EXISTS (SELECT 1 FROM players WHERE id_game = game_id AND user_id = guest_id) THEN
        RAISE EXCEPTION 'wrong password created a seat';
    END IF;

    result := api_join_game(guest_id, game_id, 'secret');
    IF result->>'player_id' IS NULL OR (result->>'is_host')::boolean THEN
        RAISE EXCEPTION 'valid password must allow a guest: %', result;
    END IF;
    result := api_join_game(outsider_id, game_id, 'secret');
    IF result->>'error' IS DISTINCT FROM 'game_full' THEN
        RAISE EXCEPTION 'full game must reject another guest: %', result;
    END IF;
    result := api_get_game_state(outsider_id, game_id);
    IF result->>'error' IS DISTINCT FROM 'forbidden' THEN
        RAISE EXCEPTION 'nonparticipant must not see state: %', result;
    END IF;
    result := api_get_game_state(guest_id, game_id);
    IF result->>'game_id' IS DISTINCT FROM game_id::text THEN
        RAISE EXCEPTION 'participant must see state: %', result;
    END IF;
    result := api_update_game(guest_id, game_id, 3, false, NULL);
    IF result->>'error' IS DISTINCT FROM 'forbidden' THEN
        RAISE EXCEPTION 'only host may change room settings: %', result;
    END IF;
    result := api_update_game(host_id, game_id, 3, true, 'new-secret');
    IF result ? 'error' OR (SELECT number_of_players FROM games WHERE id_game = game_id) <> 3 OR
       NOT EXISTS (SELECT 1 FROM passwords WHERE id_game = game_id AND crypt('new-secret', password_hash) = password_hash) THEN
        RAISE EXCEPTION 'host room settings were not persisted: %', result;
    END IF;
    result := api_leave_game(outsider_id, game_id);
    IF result->>'error' IS DISTINCT FROM 'forbidden' THEN
        RAISE EXCEPTION 'outsider must not leave game: %', result;
    END IF;
    result := api_start_game(guest_id, game_id);
    IF result->>'error' IS DISTINCT FROM 'forbidden' THEN
        RAISE EXCEPTION 'guest must not start game: %', result;
    END IF;
    IF (SELECT move_status FROM games WHERE id_game = game_id) THEN
        RAISE EXCEPTION 'unauthorized start mutated game';
    END IF;
    result := api_cancel_game(guest_id, game_id);
    IF result->>'error' IS DISTINCT FROM 'forbidden' THEN
        RAISE EXCEPTION 'guest must not cancel game: %', result;
    END IF;
    result := api_start_game(host_id, game_id);
    IF result->>'game_id' IS DISTINCT FROM game_id::text OR
       NOT (SELECT move_status FROM games WHERE id_game = game_id) THEN
        RAISE EXCEPTION 'host must be able to start game: %', result;
    END IF;
    IF EXISTS (SELECT 1 FROM players p WHERE p.id_game = game_id AND
       ((SELECT count(*) FROM player_cards pc WHERE pc.id_player = p.id_player AND NOT pc.is_public) <> CASE WHEN p.is_admin THEN 6 ELSE 5 END OR
        (SELECT count(*) FROM player_cards pc WHERE pc.id_player = p.id_player AND pc.is_public) <> 1)) THEN
        RAISE EXCEPTION 'initial deal and first-turn draw are incorrect';
    END IF;
    result := api_cancel_game(host_id, game_id);
    IF result->>'error' IS DISTINCT FROM 'game_started' THEN
        RAISE EXCEPTION 'started game must not be cancelled: %', result;
    END IF;
    result := api_leave_game(guest_id, game_id);
    IF result ? 'error' OR NOT EXISTS (SELECT 1 FROM players WHERE id_game = game_id AND user_id = guest_id) OR
       EXISTS (SELECT 1 FROM player_cards pc JOIN players p USING (id_player) WHERE p.id_game = game_id AND p.user_id = guest_id AND NOT pc.is_public) THEN
        RAISE EXCEPTION 'leaving started game must retain seat and discard hand: %', result;
    END IF;
END $$;

ROLLBACK;
