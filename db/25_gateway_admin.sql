-- Admin writes are reachable only through the edge Caddy admin-role policy.
-- Keeping the validation and mutation in one function makes each card edit
-- atomic while preserving the existing application schema.

CREATE OR REPLACE FUNCTION api_admin_upsert_card_template(
    p_id bigint,
    p_name text,
    p_description text,
    p_img_link text,
    p_mechanics jsonb
) RETURNS jsonb LANGUAGE plpgsql AS $$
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
    IF EXISTS (SELECT 1 FROM mechanics m
               WHERE m.id_mechanic = ANY(mechanic_ids)
                 AND m.mechanic_name NOT IN ('COUNT_AS_UNICORN', 'DRAW_FROM_DECK',
                                             'PROTECT_STABLE', 'STEAL_FROM_STABLE',
                                             'EXTRA_ACTION')) THEN
        RETURN jsonb_build_object('error', 'unsupported_mechanics');
    END IF;

    card := sp_upsert_card_template(p_id, btrim(p_name), p_description, p_img_link);
    mechanics_result := sp_set_card_mechanics((card->>'id')::bigint, mechanic_ids);
    RETURN card || jsonb_build_object('mechanics', mechanics_result->'mechanics');
EXCEPTION
    WHEN invalid_text_representation OR numeric_value_out_of_range THEN
        RETURN jsonb_build_object('error', 'invalid_mechanics');
    WHEN unique_violation THEN
        RETURN jsonb_build_object('error', 'duplicate_img_link');
END $$;

CREATE OR REPLACE FUNCTION api_admin_patch_card_template(
    p_id bigint,
    p_name text DEFAULT NULL,
    p_description text DEFAULT NULL,
    p_img_link text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql AS $$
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

CREATE OR REPLACE FUNCTION api_admin_set_card_mechanics(
    p_id bigint,
    p_mechanics jsonb
) RETURNS jsonb LANGUAGE plpgsql AS $$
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

CREATE OR REPLACE FUNCTION api_admin_add_cards(
    p_game_id bigint,
    p_template_id bigint,
    p_count integer
) RETURNS jsonb LANGUAGE plpgsql AS $$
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
