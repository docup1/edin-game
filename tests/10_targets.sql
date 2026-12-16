\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '11111111-1111-4111-8111-111111111111';
    u2 uuid := '22222222-2222-4222-8222-222222222222';
    gid bigint;
    host bigint;
    guest bigint;
    card bigint;
    target bigint;
    shield bigint;
    next_target bigint;
    action_template bigint;
    action_card bigint;
    steal_mechanic bigint;
    extra_action_mechanic bigint;
    extra_action_template bigint;
    bonus_card bigint;
    result jsonb;
BEGIN
    gid := (api_create_game(u1, 2, NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2, gid, NULL);
    PERFORM api_start_game(u1, gid);
    SELECT id_player INTO host FROM players WHERE id_game = gid AND user_id = u1;
    SELECT id_player INTO guest FROM players WHERE id_game = gid AND user_id = u2;
    SELECT id_mechanic INTO extra_action_mechanic
    FROM mechanics WHERE mechanic_name = 'EXTRA_ACTION';
    extra_action_template := (sp_upsert_card_template(NULL, 'Тестовая дополнительная акция',
        'Разрешает ещё одно действие.', 'test://gateway/target-extra-action')->>'id')::bigint;
    PERFORM sp_set_card_mechanics(extra_action_template, ARRAY[extra_action_mechanic]);
    PERFORM sp_add_cards_to_game(gid, extra_action_template, 1);
    SELECT id_card INTO bonus_card FROM cards
    WHERE id_game = gid AND id_card_template = extra_action_template LIMIT 1;
    PERFORM sp_move_card(host, bonus_card, 'stable');
    SELECT c.id_card INTO card FROM cards c
    JOIN template_mechanics tm USING(id_card_template) JOIN mechanics m USING(id_mechanic)
    WHERE c.id_game = gid AND m.mechanic_name = 'STEAL_FROM_STABLE'
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card) LIMIT 1;
    PERFORM sp_move_card(host, card, 'hand');
    SELECT id_card INTO target FROM player_cards WHERE id_player = guest AND is_public LIMIT 1;
    result := api_game_event(u1, gid, 'play', 1, card, NULL);
    IF result->>'error' IS DISTINCT FROM 'target_required' THEN
        RAISE EXCEPTION 'a playable steal must require a target: %', result;
    END IF;
    SELECT c.id_card INTO shield FROM cards c
    JOIN template_mechanics tm USING(id_card_template) JOIN mechanics m USING(id_mechanic)
    WHERE c.id_game = gid AND m.mechanic_name = 'PROTECT_STABLE'
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card) LIMIT 1;
    PERFORM sp_move_card(guest, shield, 'stable');
    result := api_get_game_state(u1, gid);
    IF NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(result->'available') a
        WHERE (a->>'card_id')::bigint = card
          AND (a->>'needs_target')::boolean
          AND jsonb_array_length(a->'targets') = 0) THEN
        RAISE EXCEPTION 'protected stable must not be offered as a steal target: %', result;
    END IF;
    result := api_game_event(u1, gid, 'play', 1, card, target);
    IF result->>'error' IS DISTINCT FROM 'stable_protected'
       OR NOT EXISTS (SELECT 1 FROM player_cards WHERE id_player = guest AND id_card = target AND is_public) THEN
        RAISE EXCEPTION 'a protected card must not be stolen: %', result;
    END IF;
    PERFORM sp_move_card(NULL, shield, 'discard');
    result := api_game_event(u1, gid, 'play', 1, card, target);
    IF result ? 'error' OR NOT EXISTS (SELECT 1 FROM player_cards WHERE id_player = host AND id_card = target AND is_public) THEN
        RAISE EXCEPTION 'a chosen target must move to the host stable: %', result;
    END IF;
    SELECT id_card INTO next_target FROM cards c WHERE c.id_game = gid
      AND NOT EXISTS (SELECT 1 FROM player_cards pc WHERE pc.id_card = c.id_card)
      AND NOT EXISTS (SELECT 1 FROM discard d WHERE d.id_card = c.id_card)
      AND NOT EXISTS (
        SELECT 1 FROM template_mechanics tm JOIN mechanics m USING(id_mechanic)
        WHERE tm.id_card_template = c.id_card_template AND m.mechanic_name = 'PROTECT_STABLE'
      ) LIMIT 1;
    PERFORM sp_move_card(guest, next_target, 'stable');
    SELECT id_mechanic INTO steal_mechanic FROM mechanics WHERE mechanic_name = 'STEAL_FROM_STABLE';
    action_template := (sp_upsert_card_template(NULL, 'Тестовая кража', 'Разовая кража.',
        'test://gateway/action-steal')->>'id')::bigint;
    PERFORM sp_set_card_mechanics(action_template, ARRAY[steal_mechanic]);
    PERFORM sp_add_cards_to_game(gid, action_template, 1);
    SELECT id_card INTO action_card FROM cards
    WHERE id_game = gid AND id_card_template = action_template;
    PERFORM sp_move_card(host, action_card, 'hand');
    result := api_game_event(u1, gid, 'play', 1, action_card, next_target);
    IF result ? 'error'
       OR NOT EXISTS (SELECT 1 FROM discard WHERE id_card = action_card)
       OR EXISTS (SELECT 1 FROM player_cards WHERE id_card = action_card)
       OR NOT EXISTS (SELECT 1 FROM player_cards WHERE id_player = host AND id_card = next_target AND is_public) THEN
        RAISE EXCEPTION 'one-shot theft must discard itself and steal the selected card: %', result;
    END IF;
END $$;
ROLLBACK;
