-- HTTP-facing lobby functions. All identity values must originate from the
-- trusted authentication middleware; the caller must never accept client IDs.
CREATE OR REPLACE FUNCTION api_update_game(p_user_id uuid, p_game_id bigint, p_seats integer,
                                           p_password_set boolean, p_password text)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE g games%ROWTYPE;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    IF NOT EXISTS (SELECT 1 FROM players WHERE id_game = p_game_id AND user_id = p_user_id AND is_admin) THEN
        RETURN jsonb_build_object('error', 'forbidden');
    END IF;
    IF g.move_status THEN RETURN jsonb_build_object('error', 'game_started'); END IF;
    IF p_seats IS NOT NULL AND (p_seats NOT BETWEEN 2 AND 6 OR
       p_seats < (SELECT count(*) FROM players WHERE id_game = p_game_id)) THEN
        RETURN jsonb_build_object('error', 'invalid_seats');
    END IF;
    IF p_password_set AND p_password IS NOT NULL AND octet_length(p_password) NOT BETWEEN 1 AND 72 THEN
        RETURN jsonb_build_object('error', 'invalid_password');
    END IF;
    IF p_seats IS NOT NULL THEN PERFORM sp_set_game_seats(p_game_id, p_seats); END IF;
    IF p_password_set THEN
        PERFORM sp_set_game_password(p_game_id, CASE WHEN p_password IS NULL THEN NULL ELSE crypt(p_password, gen_salt('bf', 10)) END);
    END IF;
    RETURN jsonb_build_object('game', _game_summary(p_game_id));
END $$;

CREATE OR REPLACE FUNCTION api_leave_game(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE g games%ROWTYPE; pid bigint;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    SELECT id_player INTO pid FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF pid IS NULL THEN RETURN jsonb_build_object('error', 'forbidden'); END IF;
    IF NOT g.move_status AND EXISTS (SELECT 1 FROM players WHERE id_player = pid AND is_admin) THEN
        RETURN jsonb_build_object('error', 'host_must_cancel');
    END IF;
    IF g.move_status THEN
        PERFORM _game_leave_player(p_game_id,pid);
    ELSE
        PERFORM sp_leave_game(pid);
    END IF;
    RETURN '{}'::jsonb;
END $$;

-- OIDC subjects are opaque strings, not necessarily UUIDs. Include the issuer
-- and a length prefix so identities from different providers cannot alias.
CREATE OR REPLACE FUNCTION api_identity_uuid(p_issuer text, p_subject text)
RETURNS uuid LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT CASE WHEN p_issuer = '' OR p_subject = '' THEN NULL ELSE
      substring(encode(digest(length(p_issuer)::text || ':' || p_issuer || p_subject, 'sha256'), 'hex') FROM 1 FOR 32)::uuid
    END;
$$;

CREATE OR REPLACE FUNCTION api_create_game(p_user_id uuid, p_max_players int, p_password text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE created jsonb;
BEGIN
    IF p_user_id IS NULL OR p_max_players IS NULL OR p_max_players NOT BETWEEN 2 AND 6 THEN
        RETURN jsonb_build_object('error', 'invalid_input');
    END IF;
    IF p_password IS NOT NULL AND (octet_length(p_password) < 1 OR octet_length(p_password) > 72) THEN
        RETURN jsonb_build_object('error', 'invalid_password');
    END IF;
    IF (SELECT count(*) FROM card_templates WHERE img_link ~ '^starter://[0-9]+$') <> 100 THEN
        RETURN jsonb_build_object('error', 'deck_incomplete');
    END IF;
    IF EXISTS (
        SELECT 1 FROM (VALUES ('baby_unicorn',6),('unicorn',34),('spell',35),('upgrade',15),('downgrade',10))
          AS expected(category, amount)
        WHERE (SELECT count(*) FROM card_templates t WHERE t.img_link ~ '^starter://[0-9]+$'
               AND _template_card_category(t.id_card_template) = expected.category) <> expected.amount
    ) THEN RETURN jsonb_build_object('error', 'deck_incomplete'); END IF;
    created := sp_create_game(p_user_id, p_max_players,
        CASE WHEN p_password IS NULL THEN NULL ELSE crypt(p_password, gen_salt('bf', 10)) END);
    INSERT INTO cards(id_game, id_card_template)
    SELECT (created->>'game_id')::bigint, id_card_template FROM card_templates
    WHERE img_link ~ '^starter://[0-9]+$';
    RETURN created;
END $$;

CREATE OR REPLACE FUNCTION api_start_game(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    g games%ROWTYPE;
    player record;
    baby_id bigint;
    player_count int;
    i int;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    IF NOT EXISTS (SELECT 1 FROM players WHERE id_game = p_game_id AND user_id = p_user_id AND is_admin) THEN
        RETURN jsonb_build_object('error', 'forbidden');
    END IF;
    IF g.move_status THEN RETURN jsonb_build_object('error', 'game_started'); END IF;
    SELECT count(*) INTO player_count FROM players WHERE id_game = p_game_id;
    IF player_count < 2 THEN RETURN jsonb_build_object('error', 'not_enough_players'); END IF;
    IF (SELECT count(*) FROM _cards_in_zone(p_game_id, 'deck')) < player_count * 6 OR
       (SELECT count(*) FROM cards c JOIN card_templates t USING (id_card_template)
        WHERE c.id_game = p_game_id AND _template_card_category(t.id_card_template) = 'baby_unicorn'
          AND c.id_card IN (SELECT * FROM _cards_in_zone(p_game_id, 'deck'))) < player_count THEN
        RETURN jsonb_build_object('error', 'deck_incomplete');
    END IF;
    PERFORM _game_shuffle_deck(p_game_id);
    -- Place babies before drawing, so the remaining babies cannot be drawn first.
    FOR player IN SELECT * FROM players WHERE id_game = p_game_id ORDER BY move_order LOOP
        SELECT c.id_card INTO baby_id FROM cards c JOIN card_templates t USING (id_card_template)
        WHERE c.id_game = p_game_id AND _template_card_category(t.id_card_template) = 'baby_unicorn'
          AND c.id_card IN (SELECT * FROM _cards_in_zone(p_game_id, 'deck'))
        ORDER BY c.id_card LIMIT 1;
        PERFORM sp_move_card(player.id_player, baby_id, 'stable');
    END LOOP;
    FOR player IN SELECT * FROM players WHERE id_game = p_game_id ORDER BY move_order LOOP
        FOR i IN 1..5 LOOP PERFORM sp_draw(p_game_id, player.id_player); END LOOP;
    END LOOP;
    UPDATE games SET move_status = TRUE WHERE id_game = p_game_id;
    PERFORM _game_begin_turn_effects(p_game_id);
    RETURN jsonb_build_object('game_id', p_game_id, 'first',
        (SELECT id_player FROM players WHERE id_game = p_game_id ORDER BY move_order LIMIT 1));
END $$;

CREATE OR REPLACE FUNCTION api_cancel_game(p_user_id uuid, p_game_id bigint)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE g games%ROWTYPE;
BEGIN
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('error', 'not_found'); END IF;
    IF NOT EXISTS (SELECT 1 FROM players WHERE id_game = p_game_id AND user_id = p_user_id AND is_admin) THEN
        RETURN jsonb_build_object('error', 'forbidden');
    END IF;
    IF g.move_status THEN RETURN jsonb_build_object('error', 'game_started'); END IF;
    PERFORM sp_cancel_game(p_game_id);
    RETURN '{}'::jsonb;
END $$;

CREATE OR REPLACE FUNCTION api_join_game(p_user_id uuid, p_game_id bigint, p_password text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    g games%ROWTYPE;
    player players%ROWTYPE;
    stored_hash text;
BEGIN
    IF p_user_id IS NULL OR p_game_id IS NULL THEN
        RETURN jsonb_build_object('error', 'invalid_input');
    END IF;
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'not_found');
    END IF;
    SELECT * INTO player FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF FOUND THEN
        RETURN jsonb_build_object('player_id', player.id_player, 'is_host', player.is_admin,
                                  'hand', _hand(player.id_player));
    END IF;
    IF g.move_status THEN
        RETURN jsonb_build_object('error', 'game_started');
    END IF;
    SELECT password_hash INTO stored_hash FROM passwords WHERE id_game = p_game_id;
    IF stored_hash IS NOT NULL AND (p_password IS NULL OR octet_length(p_password) > 72
                                    OR crypt(p_password, stored_hash) <> stored_hash) THEN
        RETURN jsonb_build_object('error', 'invalid_password');
    END IF;
    IF (SELECT count(*) FROM players WHERE id_game = p_game_id) >= g.number_of_players THEN
        RETURN jsonb_build_object('error', 'game_full');
    END IF;
    RETURN sp_join_game(p_user_id, p_game_id);
END $$;
