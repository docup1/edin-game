-- Arrange each isolated game. All actions under test are subsequently made in the browser.
SELECT set_config('probe.report_cases', :'cases', false);
DO $$
DECLARE
  spec jsonb; g bigint; actor bigint; opponent bigint; c bigint; n integer;
  code text;
BEGIN
  FOR spec IN SELECT value FROM jsonb_array_elements(current_setting('probe.report_cases')::jsonb) LOOP
    g := (spec->>'game')::bigint;
    code := spec->>'code';
    SELECT id_player INTO actor FROM players WHERE id_game=g ORDER BY move_order LIMIT 1;
    SELECT id_player INTO opponent FROM players WHERE id_game=g ORDER BY move_order OFFSET 1 LIMIT 1;
    FOR c IN SELECT pc.id_card FROM player_cards pc JOIN players p USING(id_player)
             WHERE p.id_game=g AND NOT pc.is_public LOOP
      PERFORM sp_move_card(NULL,c,'deck');
    END LOOP;
    -- One known target in each relevant zone, without changing the starting babies.
    SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
      WHERE cd.id_game=g AND t.img_link='starter://12';
    PERFORM sp_move_card(opponent,c,'stable');
    SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
      WHERE cd.id_game=g AND t.img_link='starter://13';
    PERFORM sp_move_card(actor,c,'stable');
    SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
      WHERE cd.id_game=g AND t.img_link='starter://14';
    PERFORM sp_move_card(NULL,c,'discard');
    SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
      WHERE cd.id_game=g AND t.img_link='starter://15';
    PERFORM sp_move_card(opponent,c,'hand');
    IF code = 'COUNT_AS_UNICORN' THEN
      FOR n IN 8..11 LOOP
        SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
          WHERE cd.id_game=g AND t.img_link='starter://' || n;
        PERFORM sp_move_card(actor,c,'stable');
      END LOOP;
    END IF;
    IF code = 'TRIGGER_ON_LEAVE_STABLE' THEN
      SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
        WHERE cd.id_game=g AND t.img_link='starter://27';
      PERFORM sp_move_card(actor,c,'stable');
      n := 48;
    ELSIF code = 'TRIGGER_ON_TURN_START' THEN
      n := (spec->>'card')::integer;
      SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
        WHERE cd.id_game=g AND t.img_link='starter://' || n;
      PERFORM sp_move_card(actor,c,'stable');
      CONTINUE;
    ELSE
      n := (spec->>'card')::integer;
    END IF;
    SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
      WHERE cd.id_game=g AND t.img_link='starter://' || n;
    PERFORM sp_move_card(actor,c,'hand');
    IF code IN ('PROTECT_STABLE','RESTRICT_CARD_PLAY') THEN
      n := CASE WHEN code='PROTECT_STABLE' THEN 63 ELSE 50 END;
      SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
        WHERE cd.id_game=g AND t.img_link='starter://' || n;
      PERFORM sp_move_card(opponent,c,'hand');
    END IF;
  END LOOP;
END $$;
