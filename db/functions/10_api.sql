CREATE OR REPLACE FUNCTION public.api_admin_add_cards(p_game_id bigint, p_template_id bigint, p_count integer) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE g games%ROWTYPE;
BEGIN
    IF p_count IS NULL OR p_count NOT BETWEEN 1 AND 1000 THEN
        RETURN jsonb_build_object('error', 'invalid_count');
    END IF;
    SELECT * INTO g FROM games WHERE id_game = p_game_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'not_found');
    END IF;
    IF g.move_status THEN
        RETURN jsonb_build_object('error', 'game_started');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM card_templates WHERE id_card_template = p_template_id) THEN
        RETURN jsonb_build_object('error', 'template_not_found');
    END IF;
    RETURN sp_add_cards_to_game(p_game_id, p_template_id, p_count);
END $$;

CREATE OR REPLACE FUNCTION public.api_admin_patch_card_template(p_id bigint, p_name text DEFAULT NULL::text, p_description text DEFAULT NULL::text, p_img_link text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE
    current_card card_templates%ROWTYPE;
BEGIN
    SELECT * INTO current_card FROM card_templates WHERE id_card_template = p_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'not_found');
    END IF;
    IF p_name IS NULL AND p_description IS NULL AND p_img_link IS NULL THEN
        RETURN jsonb_build_object('error', 'invalid_card');
    END IF;
    IF (p_name IS NOT NULL AND length(btrim(p_name)) NOT BETWEEN 1 AND 128)
       OR (p_description IS NOT NULL AND length(p_description) > 4000)
       OR (p_img_link IS NOT NULL AND length(btrim(p_img_link)) NOT BETWEEN 1 AND 512) THEN
        RETURN jsonb_build_object('error', 'invalid_card');
    END IF;
    -- Only the supplied fields change. Existing mechanics are kept as-is even
    -- when they belong to legacy cards; mechanics have their own endpoint.
    RETURN sp_upsert_card_template(
        p_id,
        COALESCE(btrim(p_name), current_card.card_name),
        COALESCE(p_description, current_card.card_description),
        COALESCE(btrim(p_img_link), current_card.img_link));
EXCEPTION
    WHEN unique_violation THEN
        RETURN jsonb_build_object('error', 'duplicate_img_link');
END $$;

CREATE OR REPLACE FUNCTION public.api_admin_set_card_mechanics(p_id bigint, p_mechanics jsonb) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE
    current_card card_templates%ROWTYPE;
    saved jsonb;
BEGIN
    SELECT * INTO current_card FROM card_templates WHERE id_card_template = p_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', 'not_found');
    END IF;
    saved := api_admin_upsert_card_template(
        p_id, current_card.card_name, current_card.card_description,
        current_card.img_link, p_mechanics);
    IF saved ? 'error' THEN
        RETURN saved;
    END IF;
    RETURN jsonb_build_object('id', p_id, 'mechanics', saved->'mechanics');
END $$;

CREATE OR REPLACE FUNCTION public.api_admin_upsert_card_template(p_id bigint, p_name text, p_description text, p_img_link text, p_mechanics jsonb) RETURNS jsonb
    LANGUAGE plpgsql
    AS $_$
DECLARE
    card jsonb;
    mechanics_result jsonb;
    mechanic_ids bigint[];
    mechanic_count integer;
BEGIN
    IF p_name IS NULL OR length(btrim(p_name)) NOT BETWEEN 1 AND 128
       OR p_description IS NULL OR length(p_description) > 4000
       OR p_img_link IS NULL OR length(btrim(p_img_link)) NOT BETWEEN 1 AND 512 THEN
        RETURN jsonb_build_object('error', 'invalid_card');
    END IF;
    IF p_mechanics IS NULL OR jsonb_typeof(p_mechanics) <> 'array' THEN
        RETURN jsonb_build_object('error', 'invalid_mechanics');
    END IF;
    IF jsonb_array_length(p_mechanics) > 32 THEN
        RETURN jsonb_build_object('error', 'invalid_mechanics');
    END IF;

    SELECT count(*), COALESCE(array_agg(DISTINCT value::bigint), ARRAY[]::bigint[])
      INTO mechanic_count, mechanic_ids
      FROM jsonb_array_elements_text(p_mechanics) AS item(value)
     WHERE value ~ '^[0-9]+$';
    IF mechanic_count <> jsonb_array_length(p_mechanics)
       OR cardinality(mechanic_ids) <> mechanic_count
       OR EXISTS (SELECT 1 FROM unnest(mechanic_ids) AS u(id)
                   WHERE NOT EXISTS (SELECT 1 FROM mechanics m WHERE m.id_mechanic = u.id)) THEN
        RETURN jsonb_build_object('error', 'invalid_mechanics');
    END IF;
    card := sp_upsert_card_template(p_id, btrim(p_name), p_description, p_img_link);
    mechanics_result := sp_set_card_mechanics((card->>'id')::bigint, mechanic_ids);
    RETURN card || jsonb_build_object('mechanics', mechanics_result->'mechanics');
EXCEPTION
    WHEN invalid_text_representation OR numeric_value_out_of_range THEN
        RETURN jsonb_build_object('error', 'invalid_mechanics');
    WHEN unique_violation THEN
        RETURN jsonb_build_object('error', 'duplicate_img_link');
END $_$;

CREATE OR REPLACE FUNCTION public.api_cancel_game(p_user_id uuid, p_game_id bigint) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public.api_create_game(p_user_id uuid, p_max_players integer, p_password text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql
    AS $_$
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
END $_$;

CREATE OR REPLACE FUNCTION public.api_game_event(p_user_id uuid, p_game_id bigint, p_action text, p_turn bigint, p_card_id bigint DEFAULT NULL::bigint, p_target_id bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE sql
    AS $$
    SELECT api_game_event_v2(p_user_id,p_game_id,p_action,p_turn,p_card_id,p_target_id,NULL)
$$;

CREATE OR REPLACE FUNCTION public.api_game_event_v2(p_user_id uuid, p_game_id bigint, p_action text, p_turn bigint, p_card_id bigint, p_target_id bigint, p_request_id text) RETURNS jsonb
    LANGUAGE sql
    AS $$
    SELECT api_game_event_v3(p_user_id,p_game_id,p_action,p_turn,p_card_id,p_target_id,p_request_id,NULL)
$$;

CREATE OR REPLACE FUNCTION public.api_game_event_v3(p_user_id uuid, p_game_id bigint, p_action text, p_turn bigint, p_card_id bigint, p_target_id bigint, p_request_id text, p_player_id bigint) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE actor bigint; prior jsonb; payload jsonb; result jsonb;
BEGIN
    PERFORM 1 FROM games WHERE id_game = p_game_id FOR UPDATE;
    SELECT id_player INTO actor FROM players WHERE id_game = p_game_id AND user_id = p_user_id;
    IF actor IS NULL THEN
        RETURN jsonb_build_object('error',CASE WHEN EXISTS (SELECT 1 FROM games WHERE id_game = p_game_id)
            THEN 'forbidden' ELSE 'not_found' END);
    END IF;
    payload := jsonb_build_array(p_action,p_turn,p_card_id,p_target_id);
    IF p_player_id IS NOT NULL THEN payload := payload || jsonb_build_array(p_player_id); END IF;
    IF p_request_id IS NOT NULL THEN
        SELECT r.payload INTO prior FROM game_event_receipts r
        WHERE r.id_game = p_game_id AND r.id_player = actor AND r.request_id = p_request_id;
        IF FOUND THEN
            IF prior = payload THEN RETURN '{}'::jsonb; END IF;
            RETURN jsonb_build_object('error','request_conflict');
        END IF;
    END IF;
    result := _game_event_v3(p_user_id,p_game_id,p_action,p_turn,p_card_id,p_target_id,p_player_id);
    IF p_request_id IS NOT NULL AND NOT result ? 'error' THEN
        INSERT INTO game_event_receipts VALUES(p_game_id,actor,p_request_id,payload);
    END IF;
    RETURN result;
END $$;

CREATE OR REPLACE FUNCTION public.api_get_game_state(p_user_id uuid, p_game_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE s jsonb; choice jsonb; viewer bigint; available jsonb;
BEGIN
    s := _api_base_game_state(p_user_id,p_game_id);
    IF s IS NULL OR s ? 'error' THEN RETURN s; END IF;
    s := jsonb_set(s,'{discard}',_game_enrich_cards(s->'discard'));
    s := jsonb_set(s,'{players}',(
        SELECT COALESCE(jsonb_agg(
            jsonb_set(jsonb_set(p,'{stable}',_game_enrich_cards(p->'stable')),
                '{hand}',CASE WHEN jsonb_typeof(p->'hand') = 'array'
                    THEN _game_enrich_cards(p->'hand') ELSE 'null'::jsonb END)
            ORDER BY ord),'[]'::jsonb)
        FROM jsonb_array_elements(s->'players') WITH ORDINALITY AS x(p,ord)
    ));
    viewer := (s->>'self_player_id')::bigint;
    s := s || jsonb_build_object('effect_log', COALESCE((
        SELECT jsonb_agg(message ORDER BY id DESC) FROM (
            SELECT id,message FROM game_effect_log WHERE id_game = p_game_id ORDER BY id DESC LIMIT 30
        ) recent
    ),'[]'::jsonb));
    choice := _game_pending_view(p_game_id,viewer);
    IF choice IS NOT NULL THEN
        RETURN s || jsonb_build_object('choice',choice,'your_turn',false,'available','[]'::jsonb,
                                      'turn_deadline_at',NULL);
    END IF;
    SELECT COALESCE(jsonb_agg(
        e || jsonb_build_object(
            'needs_target', steal.effect IS NOT NULL AND COALESCE(steal.effect->>'side','next') <> 'opponent',
            'targets', CASE WHEN steal.effect IS NOT NULL AND COALESCE(steal.effect->>'side','next') <> 'opponent'
                THEN _game_candidates(p_game_id,viewer,steal.effect) ELSE '[]'::jsonb END
        ) ORDER BY (e->>'card_id')::bigint
    ),'[]'::jsonb) INTO available
    FROM jsonb_array_elements(COALESCE(s->'available','[]'::jsonb)) e
    LEFT JOIN LATERAL (
        SELECT x.effect FROM jsonb_array_elements(_game_program((e->>'card_id')::bigint)) AS x(effect)
        WHERE x.effect->>'code' = 'STEAL_FROM_STABLE' LIMIT 1
    ) steal ON true
    WHERE NOT _game_play_blocked(p_game_id,viewer,(e->>'card_id')::bigint);
    RETURN s || jsonb_build_object('choice',NULL,'available',available);
END $$;

CREATE OR REPLACE FUNCTION public.api_identity_uuid(p_issuer text, p_subject text) RETURNS uuid
    LANGUAGE sql IMMUTABLE STRICT
    AS $$
    SELECT CASE WHEN p_issuer = '' OR p_subject = '' THEN NULL ELSE
      substring(encode(digest(length(p_issuer)::text || ':' || p_issuer || p_subject, 'sha256'), 'hex') FROM 1 FOR 32)::uuid
    END;
$$;

CREATE OR REPLACE FUNCTION public.api_join_game(p_user_id uuid, p_game_id bigint, p_password text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public.api_leave_game(p_user_id uuid, p_game_id bigint) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public.api_process_due_game_timeouts() RETURNS TABLE(game_id bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE g bigint;
BEGIN
    FOR g IN
        SELECT games.id_game FROM games JOIN game_turn_action_state t USING(id_game)
        LEFT JOIN game_effect_resolution r USING(id_game)
        WHERE games.move_status AND games.winner_id IS NULL
          AND ((r.pending IS NOT NULL AND r.deadline <= clock_timestamp())
            OR (r.id_game IS NULL AND t.turn_started_at <= clock_timestamp() - interval '5 minutes'))
        ORDER BY games.id_game LIMIT 25 FOR UPDATE OF games SKIP LOCKED
    LOOP
        IF api_process_game_timeouts(g) > 0 THEN game_id := g; RETURN NEXT; END IF;
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION public.api_process_game_timeouts(p_game_id bigint DEFAULT NULL::bigint) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE g bigint; processed integer := 0;
BEGIN
    FOR g IN
        SELECT games.id_game FROM games
        JOIN game_turn_action_state t USING(id_game)
        LEFT JOIN game_effect_resolution r USING(id_game)
        WHERE (p_game_id IS NULL OR games.id_game = p_game_id)
          AND games.move_status AND games.winner_id IS NULL
          AND ((r.pending IS NOT NULL AND r.deadline <= clock_timestamp())
            OR (r.id_game IS NULL AND t.turn_started_at <= clock_timestamp() - interval '5 minutes'))
        ORDER BY games.id_game FOR UPDATE OF games SKIP LOCKED
    LOOP
        IF _game_expire_choice(g,clock_timestamp()) THEN
            processed := processed + 1;
        ELSIF NOT EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game = g)
              AND _api_apply_game_timeout(g,clock_timestamp()) THEN
            processed := processed + 1;
        END IF;
    END LOOP;
    RETURN processed;
END $$;

CREATE OR REPLACE FUNCTION public.api_start_game(p_user_id uuid, p_game_id bigint) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public.api_update_game(p_user_id uuid, p_game_id bigint, p_seats integer, p_password_set boolean, p_password text) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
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

CREATE OR REPLACE FUNCTION public.api_winner(p_game_id bigint) RETURNS bigint
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    game_started boolean;
    winner_id bigint;
    active_count integer;
BEGIN
    SELECT move_status INTO game_started FROM games WHERE id_game = p_game_id;
    IF NOT FOUND OR NOT game_started THEN RETURN NULL; END IF;

    SELECT g.winner_id INTO winner_id
    FROM games g
    WHERE g.id_game = p_game_id;
    IF winner_id IS NOT NULL THEN RETURN winner_id; END IF;
    -- Resolve the entire effect chain before checking victory.
    IF EXISTS (SELECT 1 FROM game_effect_resolution WHERE id_game = p_game_id) THEN RETURN NULL; END IF;

    SELECT p.id_player INTO winner_id
    FROM players p
    JOIN player_cards pc USING (id_player)
    JOIN cards c USING (id_card)
    JOIN template_mechanics tm USING (id_card_template)
    JOIN mechanics m USING (id_mechanic)
    WHERE p.id_game = p_game_id
      AND pc.is_public
      AND m.mechanic_name = 'COUNT_AS_UNICORN'
      AND NOT _api_player_disqualified(p_game_id, p.id_player)
    GROUP BY p.id_player, p.move_order
    HAVING count(*) >= 7
    ORDER BY p.move_order
    LIMIT 1;
    IF winner_id IS NOT NULL THEN RETURN winner_id; END IF;

    SELECT count(*)::integer, min(p.id_player)
      INTO active_count, winner_id
    FROM players p
    WHERE p.id_game = p_game_id
      AND NOT _api_player_disqualified(p_game_id, p.id_player);
    IF active_count = 1 THEN RETURN winner_id; END IF;
    RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION public.fn_get_card_template(p_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT jsonb_build_object(
        'id',          ct.id_card_template,
        'name',        ct.card_name,
        'description', ct.card_description,
        'img_link',    ct.img_link,
        'category',    _template_card_category(ct.id_card_template),
        'mechanics',   _template_mechanics(ct.id_card_template)
    )
    FROM card_templates ct WHERE ct.id_card_template = p_id;
$$;

CREATE OR REPLACE FUNCTION public.fn_get_game_password(p_id_game bigint) RETURNS text
    LANGUAGE sql STABLE
    AS $$
    SELECT password_hash FROM passwords WHERE id_game = p_id_game;
$$;

CREATE OR REPLACE FUNCTION public.fn_get_game_state(p_id_game bigint, p_id_player bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT jsonb_build_object(
        'game_id',    g.id_game,
        'name',       'Партия #' || g.id_game,
        'seats',      g.number_of_players,
        'started',    g.move_status,
        'deck_count', (SELECT count(*) FROM _cards_in_zone(g.id_game, 'deck')),
        'discard', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'card_id', c.id_card, 'template_id', c.id_card_template, 'name', ct.card_name)
                ORDER BY d.position)
            FROM discard d
            JOIN cards c ON c.id_card = d.id_card
            JOIN card_templates ct ON ct.id_card_template = c.id_card_template
            WHERE c.id_game = g.id_game), '[]'::jsonb),
        'players', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id_player',  p.id_player,
                'user_id',    p.user_id,
                'move_order', p.move_order,
                'is_host',    p.is_admin,
                'hand_count', (SELECT count(*) FROM _cards_in_zone(g.id_game, 'hand', p.id_player)),
                'hand',       CASE WHEN p.id_player = p_id_player THEN _hand(p.id_player) END,
                'stable', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                        'card_id',   c.id_card,
                        'template_id', c.id_card_template,
                        'name',      ct.card_name,
                        'mechanics', _template_mechanics(c.id_card_template))
                        ORDER BY pc.id_card)
                    FROM player_cards pc
                    JOIN cards c ON c.id_card = pc.id_card
                    JOIN card_templates ct ON ct.id_card_template = c.id_card_template
                    WHERE pc.id_player = p.id_player AND pc.is_public = TRUE), '[]'::jsonb)
            ) ORDER BY p.move_order)
            FROM players p WHERE p.id_game = g.id_game), '[]'::jsonb),
        'moves', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'id_move',     m.id_move,
                'id_player',   m.id_player,
                'move_number', m.move_number)
                ORDER BY m.id_move)
            FROM moves m
            JOIN players p ON p.id_player = m.id_player
            WHERE p.id_game = g.id_game), '[]'::jsonb)
    )
    FROM games g WHERE g.id_game = p_id_game;
$$;

CREATE OR REPLACE FUNCTION public.fn_get_player(p_user_id uuid) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id_player', p.id_player,
        'id_game',   p.id_game,
        'move_order',p.move_order,
        'is_host',   p.is_admin
    ) ORDER BY p.id_game), '[]'::jsonb)
    FROM players p WHERE p.user_id = p_user_id;
$$;

CREATE OR REPLACE FUNCTION public.fn_get_profile_games(p_user_id uuid) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    WITH memberships AS (
        SELECT p.id_player,
               p.id_game,
               g.move_status,
               g.number_of_players,
               api_winner(g.id_game) AS winner_id,
               g.created_at,
               g.started_at,
               g.finished_at,
               p.disqualified_at, p.disqualification_reason
        FROM players p
        JOIN games g ON g.id_game = p.id_game
        WHERE p.user_id = p_user_id
    ), active_games AS (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'id', m.id_game,
            'name', 'Партия #' || m.id_game,
            'status', CASE WHEN m.move_status THEN 'playing' ELSE 'waiting' END,
            'started', m.move_status,
            'occupied', (SELECT count(*) FROM players p WHERE p.id_game = m.id_game),
            'seats', m.number_of_players,
            'created_at', m.created_at,
            'started_at', m.started_at
        ) ORDER BY m.id_game DESC), '[]'::jsonb) AS games
        FROM memberships m
        WHERE m.disqualified_at IS NULL
          AND m.winner_id IS NULL
    ), completed_games AS (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'id', m.id_game,
            'name', 'Партия #' || m.id_game,
            'result', CASE
                WHEN m.disqualification_reason = 'left' THEN 'left'
                WHEN m.disqualified_at IS NOT NULL THEN 'disqualified'
                WHEN m.winner_id = m.id_player THEN 'win'
                ELSE 'loss'
            END,
            'status', CASE WHEN m.winner_id IS NULL THEN 'playing' ELSE 'completed' END,
            'started_at', m.started_at,
            'disqualified_at', m.disqualified_at,
            'finished_at', m.finished_at
        ) ORDER BY COALESCE(m.disqualified_at, m.finished_at, m.started_at) DESC NULLS LAST,
                   m.id_game DESC), '[]'::jsonb) AS games
        FROM memberships m
        WHERE m.disqualified_at IS NOT NULL
           OR m.winner_id IS NOT NULL
    )
    SELECT jsonb_build_object(
        'active', active_games.games,
        'completed', completed_games.games
    )
    FROM active_games CROSS JOIN completed_games
$$;

CREATE OR REPLACE FUNCTION public.fn_list_card_templates(p_search text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id',          ct.id_card_template,
        'name',        ct.card_name,
        'description', ct.card_description,
        'img_link',    ct.img_link,
        'category',    _template_card_category(ct.id_card_template),
        'mechanics',   _template_mechanics(ct.id_card_template),
        'effect_program', _template_effect_program(ct.id_card_template)
    ) ORDER BY ct.id_card_template), '[]'::jsonb)
    FROM card_templates ct
    WHERE p_search IS NULL OR p_search = ''
       OR ct.card_name ILIKE '%' || p_search || '%'
       OR ct.card_description ILIKE '%' || p_search || '%'
       OR EXISTS (
            SELECT 1 FROM template_mechanics tm
            JOIN mechanics m ON m.id_mechanic = tm.id_mechanic
            WHERE tm.id_card_template = ct.id_card_template
              AND m.mechanic_name::text ILIKE '%' || p_search || '%');
$$;

CREATE OR REPLACE FUNCTION public.fn_list_mechanics() RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id',          id_mechanic,
        'code',        mechanic_name::text,
        'name',        mechanic_name::text,
        'type',        mechanic_type::text,
        'supported',   true,
        'description', CASE mechanic_name
            WHEN 'MOVE_TO_DECK'            THEN 'Положить карту в колоду с указанием позиции'
            WHEN 'MOVE_TO_HAND'            THEN 'Передать карту в руку игрока'
            WHEN 'MOVE_TO_STABLE'          THEN 'Поместить карту в стойло игрока'
            WHEN 'MOVE_TO_DISCARD'         THEN 'Отправить карту в сброс'
            WHEN 'RETURN_TO_HAND'          THEN 'Вернуть карту из стойла в руку текущего владельца'
            WHEN 'DRAW_FROM_DECK'          THEN 'Игрок берёт карту из колоды'
            WHEN 'DISCARD_FROM_HAND'       THEN 'Игрок сбрасывает карту с руки'
            WHEN 'SACRIFICE_FROM_STABLE'   THEN 'Игрок уничтожает карту у себя в стойле'
            WHEN 'DESTROY_IN_STABLE'       THEN 'Уничтожить карту цели в чужом стойле'
            WHEN 'STEAL_FROM_STABLE'       THEN 'Переместить карту цели в своё стойло'
            WHEN 'SEARCH_IN_DECK'          THEN 'Найти карту в колоде по условию'
            WHEN 'SEARCH_IN_DISCARD'       THEN 'Найти карту в сбросе по условию'
            WHEN 'SHUFFLE_DECK'            THEN 'Перемешать колоду'
            WHEN 'SKIP_PLAYER_TURN'        THEN 'Следующий ход игрока пропускается'
            WHEN 'PROTECT_STABLE'          THEN 'Защищает стойло от кражи карт'
            WHEN 'RESTRICT_CARD_PLAY'      THEN 'Запрет игроку играть карты'
            WHEN 'TRIGGER_ON_TURN_START'   THEN 'Запуск сценария в начале хода'
            WHEN 'TRIGGER_ON_ENTER_STABLE' THEN 'Запуск сценария при входе в стойло'
            WHEN 'TRIGGER_ON_LEAVE_STABLE' THEN 'Запуск сценария при выходе из стойла'
            WHEN 'COUNT_AS_UNICORN'        THEN 'Учитывается как единорог для победы'
            WHEN 'EXTRA_ACTION'            THEN 'Даёт владельцу стойла одно дополнительное действие за ход'
        END
    ) ORDER BY id_mechanic), '[]'::jsonb)
    FROM mechanics;
$$;

CREATE OR REPLACE FUNCTION public.fn_list_open_games(p_has_slot boolean DEFAULT true, p_mine boolean DEFAULT false, p_id_user uuid DEFAULT NULL::uuid, p_search text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
    SELECT COALESCE(jsonb_agg(_game_summary(g.id_game) ORDER BY g.id_game), '[]'::jsonb)
    FROM games g
    WHERE (NOT p_has_slot
           OR (SELECT count(*) FROM players p WHERE p.id_game = g.id_game) < g.number_of_players)
      AND (NOT p_mine
           OR EXISTS (SELECT 1 FROM players p WHERE p.id_game = g.id_game AND p.user_id = p_id_user))
      AND (p_search IS NULL OR p_search = ''
           OR ('Партия #' || g.id_game) ILIKE '%' || p_search || '%'
           OR g.id_game::text ILIKE p_search || '%');
$$;

CREATE OR REPLACE FUNCTION public.fn_profile_summary(p_user_id uuid) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
  WITH memberships AS (
    SELECT p.id_player, p.disqualified_at, p.disqualification_reason, api_winner(g.id_game) AS winner
    FROM players p JOIN games g ON g.id_game = p.id_game WHERE p.user_id = p_user_id
  )
  SELECT jsonb_build_object(
    'total', count(*) FILTER (WHERE disqualified_at IS NOT NULL OR winner IS NOT NULL),
    'wins', count(*) FILTER (WHERE disqualified_at IS NULL AND winner = id_player),
    'losses', count(*) FILTER (WHERE disqualified_at IS NOT NULL OR (winner IS NOT NULL AND winner <> id_player)),
    'active', count(*) FILTER (WHERE disqualified_at IS NULL AND winner IS NULL)
  ) FROM memberships
$$;
