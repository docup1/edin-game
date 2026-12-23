\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
  expected record; n integer; i integer; g bigint; users uuid[]; players_ids bigint[];
  card bigint; shield bigint; result jsonb; choice jsonb; target bigint; hand_card bigint;
BEGIN
  FOR expected IN SELECT * FROM (VALUES
    ('baby_unicorn',6),('unicorn',34),('spell',35),('upgrade',15),('downgrade',10)
  ) AS x(category, amount) LOOP
    SELECT count(*) INTO n FROM card_templates t WHERE t.img_link ~ '^starter://[0-9]+$'
      AND _template_card_category(t.id_card_template)=expected.category;
    IF n <> expected.amount THEN RAISE EXCEPTION '%: expected %, got %',expected.category,expected.amount,n; END IF;
  END LOOP;
  IF (SELECT count(*) FROM template_mechanics tm JOIN card_templates t USING(id_card_template)
      JOIN mechanics m USING(id_mechanic) WHERE t.img_link ~ '^starter://[0-9]+$'
      AND m.mechanic_name='COUNT_AS_UNICORN') <> 40 THEN RAISE EXCEPTION 'Wrong unicorn count'; END IF;
  IF (SELECT count(DISTINCT tm.id_mechanic) FROM template_mechanics tm JOIN card_templates t USING(id_card_template)
      WHERE t.img_link ~ '^starter://[0-9]+$') <> 21 THEN RAISE EXCEPTION 'Missing mechanic'; END IF;
  IF EXISTS (SELECT 1 FROM card_templates t WHERE t.img_link ~ '^starter://[0-9]+$'
      AND (_template_card_category(t.id_card_template) IN ('spell','upgrade','downgrade'))
      AND _template_mechanics(t.id_card_template) @> '["COUNT_AS_UNICORN"]') THEN
    RAISE EXCEPTION 'Non-unicorn counted as unicorn';
  END IF;

  FOR n IN 2..6 LOOP
    users := ARRAY(SELECT gen_random_uuid() FROM generate_series(1,n));
    g := (api_create_game(users[1],n,NULL)->>'game_id')::bigint;
    FOR i IN 2..n LOOP PERFORM api_join_game(users[i],g,NULL); END LOOP;
    result := api_start_game(users[1],g);
    IF result ? 'error' THEN RAISE EXCEPTION 'Start failed: %',result; END IF;
    IF (SELECT count(*) FROM cards WHERE id_game=g) <> 100 THEN RAISE EXCEPTION 'Wrong deck size'; END IF;
    IF EXISTS (
      SELECT 1 FROM players p WHERE p.id_game=g AND
      (SELECT count(*) FROM player_cards pc JOIN cards c USING(id_card)
       JOIN card_templates t USING(id_card_template) WHERE pc.id_player=p.id_player AND pc.is_public
       AND _template_card_category(t.id_card_template)='baby_unicorn') <> 1
    ) THEN RAISE EXCEPTION 'Missing starting baby for % players',n; END IF;
  END LOOP;

  users := ARRAY(SELECT gen_random_uuid() FROM generate_series(1,4));
  g := (api_create_game(users[1],4,NULL)->>'game_id')::bigint;
  FOR i IN 2..4 LOOP PERFORM api_join_game(users[i],g,NULL); END LOOP;
  PERFORM api_start_game(users[1],g);
  SELECT array_agg(id_player ORDER BY move_order) INTO players_ids FROM players WHERE id_game=g;
  SELECT c.id_card INTO shield FROM cards c JOIN card_templates t USING(id_card_template)
    WHERE c.id_game=g AND t.img_link='starter://76';
  PERFORM sp_move_card(players_ids[2],shield,'stable');
  SELECT c.id_card INTO card FROM cards c JOIN card_templates t USING(id_card_template)
    WHERE c.id_game=g AND t.img_link='starter://91';
  PERFORM sp_move_card(players_ids[1],card,'hand');
  result := api_game_event_v3(users[1],g,'play',1,card,NULL,'play',NULL);
  choice := api_get_game_state(users[1],g)->'choice';
  IF result ? 'error' OR choice->>'kind' <> 'player'
    OR jsonb_array_length(choice->'options') <> 2
    OR EXISTS (SELECT 1 FROM jsonb_array_elements(choice->'options') p WHERE (p->>'id')::bigint=players_ids[2])
    THEN RAISE EXCEPTION 'Downgrade targets invalid: % / %',result,choice; END IF;
  result := api_game_event_v3(users[1],g,'choose',1,NULL,NULL,'invalid',players_ids[2]);
  IF result->>'error' IS DISTINCT FROM 'invalid_target' THEN RAISE EXCEPTION 'Protected target accepted'; END IF;
  result := api_game_event_v3(users[1],g,'choose',1,NULL,NULL,'choose',players_ids[3]);
  IF result ? 'error' OR NOT EXISTS (SELECT 1 FROM player_cards WHERE id_card=card AND id_player=players_ids[3] AND is_public)
    THEN RAISE EXCEPTION 'Downgrade placement failed: %',result; END IF;
  PERFORM api_game_event(users[2],g,'end',2);
  choice := api_get_game_state(users[3],g)->'choice';
  IF choice->>'code' IS DISTINCT FROM 'DISCARD_FROM_HAND' THEN
    RAISE EXCEPTION 'Downgrade did not trigger: %',choice;
  END IF;
  SELECT (e->>'id')::bigint INTO hand_card FROM jsonb_array_elements(choice->'options') e LIMIT 1;
  result := api_game_event_v3(users[3],g,'choose',3,NULL,hand_card,'discard',NULL);
  IF result ? 'error' OR NOT EXISTS (SELECT 1 FROM discard WHERE id_card=hand_card)
    THEN RAISE EXCEPTION 'Downgrade discard failed: %',result; END IF;

  -- A restriction on a downgrade applies to its owner.
  SELECT c.id_card INTO card FROM cards c JOIN card_templates t USING(id_card_template)
    WHERE c.id_game=g AND t.img_link='starter://100';
  PERFORM sp_move_card(players_ids[3],card,'stable');
  SELECT c.id_card INTO target FROM cards c JOIN card_templates t USING(id_card_template)
    WHERE c.id_game=g AND t.img_link='starter://50';
  IF NOT _game_play_blocked(g,players_ids[3],target) OR _game_play_blocked(g,players_ids[4],target)
    THEN RAISE EXCEPTION 'Downgrade restriction applied to wrong player'; END IF;
END $$;
ROLLBACK;
