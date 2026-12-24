\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := gen_random_uuid();
    u2 uuid := gen_random_uuid();
    u3 uuid := gen_random_uuid();
    g bigint; other_game bigint; p1 bigint; p2 bigint; p3 bigint;
    c bigint; last_card bigint; stable_card bigint; hand_card bigint;
    other_card bigint; tpl bigint; recycled_card bigint; discard_count bigint;
BEGIN
    g := (api_create_game(u1,3,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL);
    PERFORM api_join_game(u3,g,NULL);
    PERFORM api_start_game(u1,g);
    SELECT id_player INTO p1 FROM players WHERE id_game=g AND user_id=u1;
    SELECT id_player INTO p2 FROM players WHERE id_game=g AND user_id=u2;
    SELECT id_player INTO p3 FROM players WHERE id_game=g AND user_id=u3;

    FOR c IN SELECT pc.id_card FROM player_cards pc JOIN players p USING(id_player) WHERE p.id_game=g LOOP
        PERFORM sp_move_card(NULL,c,'discard');
    END LOOP;
    SELECT id_card INTO stable_card FROM _cards_in_zone(g,'deck') AS d(id_card) LIMIT 1;
    PERFORM sp_move_card(p1,stable_card,'stable');
    SELECT id_card INTO hand_card FROM _cards_in_zone(g,'deck') AS d(id_card) LIMIT 1;
    PERFORM sp_move_card(p2,hand_card,'hand');
    SELECT id_card INTO last_card FROM _cards_in_zone(g,'deck') AS d(id_card) LIMIT 1;
    FOR c IN SELECT id_card FROM _cards_in_zone(g,'deck') AS d(id_card) WHERE id_card<>last_card LOOP
        PERFORM sp_move_card(NULL,c,'discard');
    END LOOP;

    -- A different game's discard must stay untouched.
    other_game := (api_create_game(gen_random_uuid(),2,NULL)->>'game_id')::bigint;
    SELECT id_card_template INTO tpl FROM cards WHERE id_card=last_card;
    PERFORM sp_add_cards_to_game(other_game,tpl,1);
    SELECT id_card INTO other_card FROM cards WHERE id_game=other_game;
    PERFORM sp_move_card(NULL,other_card,'discard');
    SELECT count(*) INTO discard_count FROM discard d JOIN cards c USING(id_card) WHERE c.id_game=g;
    IF discard_count < 2 THEN RAISE EXCEPTION 'Insufficient discard cards'; END IF;

    IF sp_draw(g,p3) IS DISTINCT FROM last_card THEN RAISE EXCEPTION 'Existing deck must be drawn first'; END IF;
    IF api_winner(g) IS NOT NULL THEN RAISE EXCEPTION 'Empty deck ended the game'; END IF;
    IF (SELECT count(*) FROM discard d JOIN cards c USING(id_card) WHERE c.id_game=g) <> discard_count THEN
        RAISE EXCEPTION 'Discard recycled before the deck was empty';
    END IF;

    recycled_card := sp_draw(g,p3);
    IF recycled_card IS NULL OR recycled_card = last_card THEN RAISE EXCEPTION 'No recycled draw'; END IF;
    IF (SELECT count(*) FROM game_deck_order WHERE id_game=g) <> discard_count - 1 OR
       EXISTS (SELECT 1 FROM discard d JOIN cards c USING(id_card) WHERE c.id_game=g) THEN
        RAISE EXCEPTION 'Discard was not fully recycled';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM player_cards WHERE id_card=stable_card AND id_player=p1 AND is_public) OR
       NOT EXISTS (SELECT 1 FROM player_cards WHERE id_card=hand_card AND id_player=p2 AND NOT is_public) OR
       NOT EXISTS (SELECT 1 FROM discard WHERE id_card=other_card) THEN
        RAISE EXCEPTION 'Other zones or games were modified';
    END IF;
    WHILE sp_draw(g,p3) IS NOT NULL LOOP END LOOP;
    IF api_winner(g) IS NOT NULL OR (SELECT finished_at FROM games WHERE id_game=g) IS NOT NULL THEN
        RAISE EXCEPTION 'Game ended without a victory condition';
    END IF;
END $$;
ROLLBACK;
