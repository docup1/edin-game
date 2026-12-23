SELECT set_config('probe.game', :'game', false);
SELECT set_config('probe.actor', :'actor', false);
SELECT set_config('probe.observer', :'observer', false);
DO $$
DECLARE
 g bigint := current_setting('probe.game')::bigint;
 actor bigint := current_setting('probe.actor')::bigint;
 observer bigint := current_setting('probe.observer')::bigint;
 tpl bigint; c bigint;
BEGIN
 INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
 VALUES ('Тройная искра','При входе возьмите две карты.','test://triple-spark/' || g,
 '[{"code":"TRIGGER_ON_ENTER_STABLE","effect":{"code":"DRAW_FROM_DECK","count":2}}]')
 RETURNING id_card_template INTO tpl;
 INSERT INTO template_mechanics(id_card_template,id_mechanic)
 SELECT tpl,id_mechanic FROM mechanics WHERE mechanic_name::text IN
 ('COUNT_AS_UNICORN','TRIGGER_ON_ENTER_STABLE','DRAW_FROM_DECK');
 INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
 PERFORM sp_move_card(actor,c,'hand');
 INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
 PERFORM sp_move_card(observer,c,'stable');
 INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
 PERFORM sp_move_card(NULL,c,'discard');
 INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
 VALUES ('Поиск для проверки','Найдите единорога в колоде.','test://search-spark/' || g,
 '[{"code":"SEARCH_IN_DECK","filter":"unicorn","shuffle_after":true}]')
 RETURNING id_card_template INTO tpl;
 INSERT INTO template_mechanics(id_card_template,id_mechanic)
 SELECT tpl,id_mechanic FROM mechanics WHERE mechanic_name::text='SEARCH_IN_DECK';
 INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
 PERFORM sp_move_card(actor,c,'hand');
 INSERT INTO card_templates(card_name,card_description,img_link,effect_program)
 VALUES ('Кража для проверки','Выберите соперника и украдите карту из его стойла.',
 'test://steal-spark/' || g,'[{"code":"STEAL_FROM_STABLE","side":"opponent"}]')
 RETURNING id_card_template INTO tpl;
 INSERT INTO template_mechanics(id_card_template,id_mechanic)
 SELECT tpl,id_mechanic FROM mechanics WHERE mechanic_name::text='STEAL_FROM_STABLE';
 INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
 PERFORM sp_move_card(actor,c,'hand');
 SELECT id_card_template INTO tpl FROM card_templates
 WHERE effect_program->0->>'code'='EXTRA_ACTION' AND img_link LIKE 'starter://%' LIMIT 1;
 INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
 PERFORM sp_move_card(actor,c,'stable');
 INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
 PERFORM sp_move_card(actor,c,'stable');
 INSERT INTO cards(id_game,id_card_template) VALUES(g,tpl) RETURNING id_card INTO c;
 PERFORM sp_move_card(actor,c,'stable');
 SELECT cd.id_card INTO c FROM cards cd JOIN card_templates t USING(id_card_template)
 WHERE cd.id_game=g AND t.img_link='starter://91';
 PERFORM sp_move_card(actor,c,'hand');
END $$;
