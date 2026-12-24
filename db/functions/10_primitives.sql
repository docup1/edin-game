CREATE OR REPLACE FUNCTION public.sp_add_cards_to_game(p_id_game bigint, p_id_template bigint, p_count integer) RETURNS jsonb
    LANGUAGE sql
    AS $$
    WITH ins AS (
        INSERT INTO cards (id_game, id_card_template)
        SELECT p_id_game, p_id_template FROM generate_series(1, p_count)
        RETURNING 1
    )
    SELECT jsonb_build_object('added', count(*)) FROM ins;
$$;

CREATE OR REPLACE FUNCTION public.sp_cancel_game(p_id_game bigint) RETURNS void
    LANGUAGE sql
    AS $$
    DELETE FROM moves m
    USING players p
    WHERE m.id_player = p.id_player AND p.id_game = p_id_game;

    DELETE FROM games WHERE id_game = p_id_game;
$$;

CREATE OR REPLACE FUNCTION public.sp_create_game(p_user_id uuid, p_max_players integer, p_password_hash text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE sql
    AS $$
    WITH g AS (
        INSERT INTO games (move_status, number_of_players)
        VALUES (FALSE, p_max_players)
        RETURNING id_game
    ), p AS (
        INSERT INTO players (id_game, move_order, user_id, is_admin)
        SELECT id_game, 1, p_user_id, TRUE FROM g
        RETURNING id_player, id_game
    ), pw AS (
        INSERT INTO passwords (id_game, password_hash)
        SELECT id_game, p_password_hash FROM g WHERE p_password_hash IS NOT NULL
    )
    SELECT jsonb_build_object('game_id', p.id_game, 'player_id', p.id_player, 'is_host', TRUE)
    FROM p;
$$;

CREATE OR REPLACE FUNCTION public.sp_draw(p_id_game bigint, p_id_player bigint) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
DECLARE picked bigint;
BEGIN
    -- Serialize draws and recycling within a game.
    PERFORM 1 FROM games WHERE id_game = p_id_game FOR UPDATE;
    PERFORM _game_ensure_deck(p_id_game);
    SELECT id_card INTO picked FROM game_deck_order
    WHERE id_game = p_id_game ORDER BY position, id_card LIMIT 1;

    IF picked IS NULL THEN
        WITH recycled AS (
            DELETE FROM discard d USING cards c
            WHERE d.id_card = c.id_card AND c.id_game = p_id_game
            RETURNING d.id_card
        )
        INSERT INTO game_deck_order(id_card, id_game, position)
        SELECT id_card, p_id_game, row_number() OVER (ORDER BY random()) FROM recycled;
        IF FOUND THEN
            PERFORM _game_log(p_id_game, 'Сброс перемешан в новую колоду');
            SELECT id_card INTO picked FROM game_deck_order
            WHERE id_game = p_id_game ORDER BY position, id_card LIMIT 1;
        END IF;
    END IF;

    IF picked IS NOT NULL THEN PERFORM sp_move_card(p_id_player, picked, 'hand'); END IF;
    RETURN picked;
END $$;

CREATE OR REPLACE FUNCTION public.sp_join_game(p_user_id uuid, p_id_game bigint) RETURNS jsonb
    LANGUAGE sql
    AS $$
    WITH ins AS (
        INSERT INTO players (id_game, move_order, user_id, is_admin)
        VALUES (p_id_game,
                COALESCE((SELECT max(move_order) FROM players WHERE id_game = p_id_game), 0) + 1,
                p_user_id, FALSE)
        ON CONFLICT (id_game, user_id) DO UPDATE SET is_admin = players.is_admin
        RETURNING id_player, is_admin
    )
    SELECT jsonb_build_object(
        'player_id', ins.id_player,
        'is_host',   ins.is_admin,
        'hand',      _hand(ins.id_player))
    FROM ins;
$$;

CREATE OR REPLACE FUNCTION public.sp_leave_game(p_id_player bigint) RETURNS void
    LANGUAGE sql
    AS $$
    WITH gone AS (
        DELETE FROM player_cards pc
        USING players pl, games g
        WHERE pc.id_player = p_id_player
          AND pl.id_player = pc.id_player
          AND g.id_game = pl.id_game
          AND NOT pc.is_public
          AND g.move_status
        RETURNING pc.id_card
    )
    INSERT INTO discard (id_card, position)
    SELECT id_card, COALESCE((SELECT max(position) FROM discard), 0) + row_number() OVER ()
    FROM gone;

    DELETE FROM players pl
    USING games g
    WHERE pl.id_player = p_id_player
      AND g.id_game = pl.id_game
      AND NOT g.move_status;
$$;

CREATE OR REPLACE FUNCTION public.sp_move_card(p_id_player bigint, p_id_card bigint, p_zone text) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE g bigint;
BEGIN
    SELECT id_game INTO g FROM cards WHERE id_card = p_id_card;
    IF g IS NULL THEN RAISE EXCEPTION 'card not found'; END IF;
    IF p_zone NOT IN ('hand','stable','deck','discard') THEN RAISE EXCEPTION 'invalid zone'; END IF;
    IF p_zone IN ('hand','stable') AND NOT EXISTS (
        SELECT 1 FROM players WHERE id_player = p_id_player AND id_game = g
    ) THEN RAISE EXCEPTION 'invalid player'; END IF;
    DELETE FROM player_cards WHERE id_card = p_id_card;
    DELETE FROM discard WHERE id_card = p_id_card;
    DELETE FROM game_deck_order WHERE id_card = p_id_card;
    IF p_zone IN ('hand','stable') THEN
        INSERT INTO player_cards(id_player,id_card,is_public) VALUES (p_id_player,p_id_card,p_zone = 'stable');
    ELSIF p_zone = 'discard' THEN
        INSERT INTO discard(id_card,position) VALUES (p_id_card, COALESCE((SELECT max(position) FROM discard),0)+1);
    ELSE
        INSERT INTO game_deck_order(id_card,id_game,position)
        VALUES (p_id_card,g,COALESCE((SELECT max(position) FROM game_deck_order WHERE id_game = g),0)+1);
    END IF;
END $$;

CREATE OR REPLACE FUNCTION public.sp_record_move(p_id_player bigint) RETURNS void
    LANGUAGE sql
    AS $$
    INSERT INTO moves (id_player, move_number)
    SELECT p_id_player, COALESCE(max(move_number), 0) + 1
    FROM moves
    WHERE id_player = p_id_player;
$$;

CREATE OR REPLACE FUNCTION public.sp_set_card_mechanics(p_id_template bigint, p_ids bigint[]) RETURNS jsonb
    LANGUAGE sql
    AS $$
    UPDATE card_templates SET effect_program = NULL WHERE id_card_template = p_id_template;
    DELETE FROM template_mechanics WHERE id_card_template = p_id_template;
    INSERT INTO template_mechanics (id_mechanic, id_card_template)
    SELECT i, p_id_template FROM unnest(COALESCE(p_ids, ARRAY[]::bigint[])) AS i;
    SELECT jsonb_build_object('mechanics', COALESCE(
        jsonb_agg(m.mechanic_name::text ORDER BY m.mechanic_name), '[]'::jsonb))
    FROM mechanics m
    WHERE m.id_mechanic = ANY(COALESCE(p_ids, ARRAY[]::bigint[]));
$$;

CREATE OR REPLACE FUNCTION public.sp_set_game_password(p_id_game bigint, p_password_hash text) RETURNS void
    LANGUAGE sql
    AS $$
    DELETE FROM passwords WHERE id_game = p_id_game;
    INSERT INTO passwords (id_game, password_hash)
    SELECT p_id_game, p_password_hash WHERE p_password_hash IS NOT NULL;
$$;

CREATE OR REPLACE FUNCTION public.sp_set_game_seats(p_id_game bigint, p_max_players integer) RETURNS void
    LANGUAGE sql
    AS $$
    UPDATE games SET number_of_players = p_max_players WHERE id_game = p_id_game;
$$;

CREATE OR REPLACE FUNCTION public.sp_set_game_started(p_id_game bigint, p_started boolean) RETURNS void
    LANGUAGE sql
    AS $$
    UPDATE games SET move_status = p_started WHERE id_game = p_id_game;
$$;

CREATE OR REPLACE FUNCTION public.sp_upsert_card_template(p_id bigint DEFAULT NULL::bigint, p_name text DEFAULT NULL::text, p_description text DEFAULT NULL::text, p_img_link text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE sql
    AS $$
    INSERT INTO card_templates (id_card_template, card_name, card_description, img_link)
    SELECT COALESCE(p_id, nextval(pg_get_serial_sequence('card_templates', 'id_card_template'))),
           COALESCE(p_name,        ct.card_name),
           COALESCE(p_description, ct.card_description),
           COALESCE(p_img_link,    ct.img_link)
    FROM (SELECT 1) AS x
    LEFT JOIN card_templates ct ON ct.id_card_template = p_id
    ON CONFLICT (id_card_template) DO UPDATE
        SET card_name        = EXCLUDED.card_name,
            card_description = EXCLUDED.card_description,
            img_link         = EXCLUDED.img_link
    RETURNING jsonb_build_object(
        'id',          id_card_template,
        'name',        card_name,
        'description', card_description,
        'img_link',    img_link,
        'mechanics',   _template_mechanics(id_card_template));
$$;
