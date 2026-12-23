CREATE OR REPLACE FUNCTION fn_get_profile_games(p_user_id uuid)
RETURNS jsonb LANGUAGE sql STABLE AS $$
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
