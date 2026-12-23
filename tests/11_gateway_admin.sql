-- 11: контракт админских gateway-функций.
-- Проверяет частичную правку, полную замену механик и коды ошибок.
BEGIN;

DO $$
DECLARE
    v_tpl   bigint;
    v_other bigint;
    v       jsonb;
    v_uni   bigint;
    v_bad   bigint;
BEGIN
    SELECT (e->>'id')::bigint INTO v_uni
      FROM jsonb_array_elements(fn_list_mechanics()) e WHERE e->>'code' = 'COUNT_AS_UNICORN';
    SELECT (e->>'id')::bigint INTO v_bad
      FROM jsonb_array_elements(fn_list_mechanics()) e WHERE e->>'code' = 'DESTROY_IN_STABLE';
    ASSERT v_uni IS NOT NULL AND v_bad IS NOT NULL, 'механики не найдены в справочнике';

    -- создание с поддерживаемой механикой
    v := api_admin_upsert_card_template(NULL, 'API-карта', 'описание', 'adm-api://1', jsonb_build_array(v_uni));
    ASSERT (v->>'error') IS NULL, 'создание вернуло ошибку';
    v_tpl := (v->>'id')::bigint;
    ASSERT jsonb_array_length(v->'mechanics') = 1, 'механика не сохранена';

    -- Все механики поддерживаются, неизвестные идентификаторы отклоняются.
    v := api_admin_upsert_card_template(NULL, 'API-уничтожение', 'описание', 'adm-api://2',
                                         jsonb_build_array(v_bad));
    ASSERT (v->>'error') IS NULL, 'механика уничтожения не принята';
    ASSERT api_admin_upsert_card_template(NULL, 'API-плохая', 'o', 'adm-api://bad',
               '[999999999]'::jsonb)->>'error' = 'invalid_mechanics', 'неизвестная механика принята';
    ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(fn_list_mechanics()) m
                       WHERE m->>'supported' <> 'true'), 'не все механики поддерживаются';
    ASSERT api_admin_upsert_card_template(NULL, '   ', 'o', 'adm-api://3',
               '[]'::jsonb)->>'error' = 'invalid_card',
           'пустое имя принято';
    ASSERT api_admin_upsert_card_template(NULL, 'API-x', 'o', 'adm-api://4',
               '{}'::jsonb)->>'error' = 'invalid_mechanics',
           'не-массив механик принят';

    -- PATCH не перепроверяет унаследованные механики и меняет только поля
    v_other := (sp_upsert_card_template(NULL, 'Legacy', 'o', 'adm-api://legacy')->>'id')::bigint;
    PERFORM sp_set_card_mechanics(v_other, ARRAY[v_bad]);

    v := api_admin_patch_card_template(v_other, 'Legacy 2', NULL, NULL);
    ASSERT v->>'name' = 'Legacy 2', 'имя не изменилось';
    ASSERT v->>'description' = 'o' AND v->>'img_link' = 'adm-api://legacy',
           'PATCH затёр неуказанные поля';
    ASSERT jsonb_array_length(v->'mechanics') = 1, 'PATCH потерял унаследованную механику';

    ASSERT api_admin_patch_card_template(999999, 'x', NULL, NULL)->>'error' = 'not_found',
           'PATCH несуществующей карты';
    ASSERT api_admin_patch_card_template(v_tpl, '   ', NULL, NULL)->>'error' = 'invalid_card',
           'PATCH пустого имени';
    ASSERT api_admin_patch_card_template(v_other, NULL, NULL, 'adm-api://1')->>'error'
               = 'duplicate_img_link',
           'PATCH не поймал дубль картинки';

    -- полная замена механик
    v := api_admin_set_card_mechanics(v_tpl, jsonb_build_array(v_uni));
    ASSERT (v->>'error') IS NULL AND jsonb_array_length(v->'mechanics') = 1,
           'механики не заменены';
    ASSERT api_admin_set_card_mechanics(999999, jsonb_build_array(v_uni))->>'error' = 'not_found',
           'замена механик несуществующей карты';
    ASSERT api_admin_set_card_mechanics(v_tpl, '[999999999]'::jsonb)->>'error'
               = 'invalid_mechanics', 'неизвестная механика принята';
    ASSERT (SELECT count(*) FROM template_mechanics WHERE id_card_template = v_tpl) = 1,
           'неудачная замена изменила механики';

    RAISE NOTICE 'gateway admin OK';
END $$;

ROLLBACK;
