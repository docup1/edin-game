-- Game action allowance. Turn handling and HTTP endpoints are defined in 26_game_turn_timeout.sql.

CREATE OR REPLACE FUNCTION _api_game_action_limit(p_player_id bigint)
RETURNS integer LANGUAGE sql STABLE AS $$
    SELECT 1 + count(*)::integer
    FROM player_cards pc
    JOIN cards c USING (id_card)
    JOIN template_mechanics tm USING (id_card_template)
    JOIN mechanics m USING (id_mechanic)
    WHERE pc.id_player = p_player_id
      AND pc.is_public
      AND m.mechanic_name = 'EXTRA_ACTION'
$$;
