CREATE OR REPLACE FUNCTION fn_profile_summary(p_user_id uuid)
RETURNS jsonb LANGUAGE sql STABLE AS $$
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
