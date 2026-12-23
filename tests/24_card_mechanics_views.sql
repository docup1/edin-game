\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE
    u1 uuid := '24111111-1111-4111-8111-111111111111';
    u2 uuid := '24222222-2222-4222-8222-222222222222';
    u3 uuid := '24333333-3333-4333-8333-333333333333';
    g bigint; p1 bigint; c bigint; tpl bigint; default_tpl bigint; s jsonb;
BEGIN
    g := (api_create_game(u1,3,NULL)->>'game_id')::bigint;
    PERFORM api_join_game(u2,g,NULL); PERFORM api_join_game(u3,g,NULL);
    PERFORM api_start_game(u1,g);
    SELECT id_player INTO p1 FROM players WHERE id_game=g AND user_id=u1;
    INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
    VALUES ('Проверка','Два эффекта','test://view/' || gen_random_uuid(),
        '[{"code":"TRIGGER_ON_ENTER_STABLE","effect":{"code":"DRAW_FROM_DECK","count":2}}]')
    RETURNING id_card_template INTO tpl;
    INSERT INTO template_mechanics(id_card_template,id_mechanic)
    SELECT tpl,id_mechanic FROM mechanics WHERE mechanic_name::text IN
      ('COUNT_AS_UNICORN','TRIGGER_ON_ENTER_STABLE','DRAW_FROM_DECK');
    INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
    PERFORM sp_move_card(p1,c,'hand');
    s := api_get_game_state(u1,g);
    IF NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(s->'players') p,
          LATERAL jsonb_array_elements(p->'hand') h
        WHERE (h->>'card_id')::bigint=c AND jsonb_array_length(h->'mechanics')=3
          AND h->'effect_program'->0->'effect'->>'count'='2'
    ) THEN RAISE EXCEPTION 'Missing hand metadata: %',s; END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(api_get_game_state(u2,g)->'players') p
               WHERE (p->>'id_player')::bigint=p1 AND p->'hand' <> 'null'::jsonb)
    THEN RAISE EXCEPTION 'Private hand exposed'; END IF;
    PERFORM sp_move_card(p1,c,'stable');
    s := api_get_game_state(u2,g);
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(s->'players') p,
        LATERAL jsonb_array_elements(p->'stable') h
        WHERE (h->>'card_id')::bigint=c AND h->>'description'='Два эффекта'
          AND jsonb_array_length(h->'mechanics')=3)
    THEN RAISE EXCEPTION 'Missing stable metadata'; END IF;
    PERFORM sp_move_card(NULL,c,'discard');
    s := api_get_game_state(u2,g);
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(s->'discard') h
        WHERE (h->>'card_id')::bigint=c AND h->'effect_program'->0->>'code'='TRIGGER_ON_ENTER_STABLE')
    THEN RAISE EXCEPTION 'Missing discard metadata'; END IF;
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(fn_list_card_templates(NULL)) t
        WHERE (t->>'id')::bigint=tpl AND t->'effect_program'->0->'effect'->>'count'='2')
    THEN RAISE EXCEPTION 'Missing template metadata'; END IF;
    INSERT INTO card_templates(card_name,card_description,img_link)
    VALUES ('Стандартный триггер','Проверка','test://default/' || gen_random_uuid())
    RETURNING id_card_template INTO default_tpl;
    INSERT INTO template_mechanics(id_card_template,id_mechanic)
    SELECT default_tpl,id_mechanic FROM mechanics WHERE mechanic_name::text='TRIGGER_ON_TURN_START';
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(fn_list_card_templates(NULL)) t
        WHERE (t->>'id')::bigint=default_tpl
          AND t->'effect_program'->0->'effect'->>'code'='DRAW_FROM_DECK')
    THEN RAISE EXCEPTION 'Missing default trigger action'; END IF;
END $$;
ROLLBACK;
