-- Resolve hand-discard penalties at most once per turn, in stable entry order.
-- The turn-start queue is built once for each turn, so no counter is needed.
CREATE OR REPLACE FUNCTION _game_turn_jobs(g bigint, owner_id bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE AS $$
DECLARE
    r record; job jsonb; jobs jsonb := '[]';
    discard_penalty_queued boolean := false;
BEGIN
    FOR r IN
        SELECT pc.id_card, _template_card_category(c.id_card_template) AS category
        FROM player_cards pc JOIN cards c USING (id_card)
        WHERE pc.id_player = owner_id AND pc.is_public
        ORDER BY pc.stable_entry_order, pc.id_card
    LOOP
        FOR job IN SELECT value FROM jsonb_array_elements(
            _game_trigger_jobs(r.id_card, owner_id, 'TRIGGER_ON_TURN_START'))
            WITH ORDINALITY AS x(value, ord) ORDER BY ord
        LOOP
            IF r.category = 'downgrade'
               AND job->'effect'->>'code' = 'DISCARD_FROM_HAND'
               AND job->'effect'->>'side' = 'self' THEN
                IF discard_penalty_queued THEN CONTINUE; END IF;
                discard_penalty_queued := true;
            END IF;
            jobs := jobs || jsonb_build_array(job);
        END LOOP;
    END LOOP;
    RETURN jobs;
END $$;

-- Move recurring penalties that remove cards from their owner's stable to
-- entry triggers. Keep other effects on the same template unchanged.
DO $$
DECLARE
    t record; entry jsonb; program jsonb; effect jsonb; changed boolean;
    enter_mechanic bigint; turn_mechanic bigint;
BEGIN
    SELECT id_mechanic INTO enter_mechanic FROM mechanics WHERE mechanic_name = 'TRIGGER_ON_ENTER_STABLE';
    SELECT id_mechanic INTO turn_mechanic FROM mechanics WHERE mechanic_name = 'TRIGGER_ON_TURN_START';
    FOR t IN SELECT id_card_template, effect_program FROM card_templates
             WHERE _template_card_category(id_card_template) = 'downgrade'
               AND jsonb_typeof(effect_program) = 'array'
    LOOP
        program := '[]';
        changed := false;
        FOR entry IN SELECT value FROM jsonb_array_elements(t.effect_program)
        LOOP
            effect := entry->'effect';
            IF entry->>'code' = 'TRIGGER_ON_TURN_START'
               AND effect->>'side' = 'self'
               AND (effect->>'code' IN ('SACRIFICE_FROM_STABLE','DESTROY_IN_STABLE','RETURN_TO_HAND')
                    OR (effect->>'zone' = 'stable' AND effect->>'code' IN
                        ('MOVE_TO_DISCARD','MOVE_TO_HAND','MOVE_TO_DECK'))) THEN
                entry := jsonb_set(entry, '{code}', '"TRIGGER_ON_ENTER_STABLE"'::jsonb);
                changed := true;
            END IF;
            program := program || jsonb_build_array(entry);
        END LOOP;
        IF NOT changed THEN CONTINUE; END IF;

        UPDATE card_templates SET effect_program = program,
            card_description = replace(card_description,
                'В начале своего хода отправьте единорога из своего стойла в сброс.',
                'При входе в стойло отправьте единорога из своего стойла в сброс.')
        WHERE id_card_template = t.id_card_template;
        INSERT INTO template_mechanics(id_card_template, id_mechanic)
        VALUES (t.id_card_template, enter_mechanic) ON CONFLICT DO NOTHING;
        IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(program) e
                       WHERE e->>'code' = 'TRIGGER_ON_TURN_START') THEN
            DELETE FROM template_mechanics WHERE id_card_template = t.id_card_template
                AND id_mechanic = turn_mechanic;
        END IF;
    END LOOP;
END $$;

-- Explain the shared limit on the starter cards.
UPDATE card_templates
SET card_description = 'В начале своего хода выберите карту из руки и сбросьте её. Все такие штрафы вместе срабатывают не более одного раза за ход.'
WHERE img_link ~ '^starter://(9[1-5])$'
  AND card_description = 'В начале своего хода выберите карту из руки и сбросьте её.';
