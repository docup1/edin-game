
SET check_function_bodies = false;

CREATE OR REPLACE FUNCTION public.sp_draw(p_id_game bigint, p_id_player bigint)
 RETURNS bigint
 LANGUAGE plpgsql
AS $function$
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
END $function$;
RESET check_function_bodies;
