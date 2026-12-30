-- Proposed read-only pilot readiness check. Separate owner approval required.
-- One aggregate row for the six approved published keys and deployment prerequisites.
-- Do not call business functions or use this as a migration.
begin read only;
set local statement_timeout = '5s';
set local lock_timeout = '1s';
set local timezone = 'UTC';
with expected as (
  select x.* from pg_catalog.jsonb_populate_recordset(
    null::public.catalog_foods, $dev6$[{"catalog_key":"starter-v1-c01","display_name":"Ức gà bỏ da, không xương, sống","brand":null,"preparation_state":"raw, boneless, skinless","calories_per_100g":112,"carbohydrate_per_100g":0.000,"protein_per_100g":22.5,"fat_per_100g":1.93,"source_type":"usda_fdc","source_reference":"fdc:2646170","source_version":"Foundation Foods, April 2026","source_publication_date":"2023-10-26","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c02","display_name":"Ức gà bỏ da, không xương, nướng chín","brand":null,"preparation_state":"cooked, roasted, boneless, skinless","calories_per_100g":165,"carbohydrate_per_100g":0.000,"protein_per_100g":31.0,"fat_per_100g":3.57,"source_type":"usda_fdc","source_reference":"fdc:171477","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c04","display_name":"Trứng gà nguyên quả, luộc chín","brand":null,"preparation_state":"cooked, hard-boiled","calories_per_100g":155,"carbohydrate_per_100g":1.12,"protein_per_100g":12.6,"fat_per_100g":10.6,"source_type":"usda_fdc","source_reference":"fdc:173424","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c16","display_name":"Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối","brand":null,"preparation_state":"cooked, unenriched, without salt","calories_per_100g":130,"carbohydrate_per_100g":28.2,"protein_per_100g":2.69,"fat_per_100g":0.280,"source_type":"usda_fdc","source_reference":"fdc:169757","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c26","display_name":"Chuối chín hoặc hơi chín, tươi","brand":null,"preparation_state":"raw, peeled, ripe or slightly ripe","calories_per_100g":97.0,"carbohydrate_per_100g":23.0,"protein_per_100g":0.740,"fat_per_100g":0.290,"source_type":"usda_fdc","source_reference":"fdc:1105314","source_version":"Foundation Foods, April 2026","source_publication_date":"2020-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c39","display_name":"Dầu ô liu dùng cho salad hoặc nấu ăn","brand":null,"preparation_state":"as sold","calories_per_100g":884,"carbohydrate_per_100g":0.000,"protein_per_100g":0.000,"fat_per_100g":100,"source_type":"usda_fdc","source_reference":"fdc:171413","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-18T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null}]$dev6$::jsonb
  ) as x
), catalog_check as (
  select count(*) as expected_rows,
    count(f.id) as matched_keys,
    count(*) filter (where f.id is not null and
      f.catalog_key is not distinct from x.catalog_key
      and f.display_name is not distinct from x.display_name
      and f.brand is not distinct from x.brand
      and f.preparation_state is not distinct from x.preparation_state
      and f.calories_per_100g is not distinct from x.calories_per_100g
      and f.carbohydrate_per_100g is not distinct from x.carbohydrate_per_100g
      and f.protein_per_100g is not distinct from x.protein_per_100g
      and f.fat_per_100g is not distinct from x.fat_per_100g
      and f.source_type is not distinct from x.source_type
      and f.source_reference is not distinct from x.source_reference
      and f.source_version is not distinct from x.source_version
      and f.source_publication_date is not distinct from x.source_publication_date
      and f.source_retrieved_at is not distinct from x.source_retrieved_at
      and f.license_note is not distinct from x.license_note
      and f.attribution_text is not distinct from x.attribution_text
      and f.recipe_version is not distinct from x.recipe_version
      and f.nutrition_estimated is not distinct from x.nutrition_estimated
      and f.review_status is not distinct from x.review_status
      and f.reviewed_at is not distinct from x.reviewed_at
      and f.published_at is not distinct from x.published_at
      and f.retired_at is not distinct from x.retired_at
    ) as matched_full
  from expected x
  left join public.catalog_foods f
    on f.catalog_key = x.catalog_key and f.review_status='published'
    and f.retired_at is null and f.published_at is not null
), contract(signature, body_hash, definer) as (
  values
    ('noura_progress_api.owner()', '14f5e38b2a9d3bd0b1dc33556fbc82da60acb7c69372645aa1a2264ae07e828b', false),
    ('public.log_food_entry(uuid,uuid,uuid,uuid,numeric,date,text,integer,time without time zone,uuid)', '92b3a353eb10d21ee4fa9cbd4916ecb31f954822f8e101aff5347faa58c5c68c', true)
), dependencies as (
  select count(p.oid) as functions_found,
    count(*) filter (where p.prosecdef=c.definer and p.prokind='f'
      and p.prolang=(select oid from pg_catalog.pg_language where lanname='plpgsql')
      and pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(
        pg_catalog.replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')), 'hex')=c.body_hash
    ) as local_match,
    count(*) filter (where pg_catalog.has_schema_privilege(current_user,p.pronamespace,'USAGE')
      and pg_catalog.has_function_privilege(current_user,p.oid,'EXECUTE')
    ) as role_callable
  from contract c left join pg_catalog.pg_proc p on p.oid=pg_catalog.to_regprocedure(c.signature)
)
select
  k.expected_rows, k.matched_keys, k.matched_full,
  d.functions_found, d.local_match, d.role_callable,
  pg_catalog.to_regnamespace('noura_m5') is null as food_schema_free,
  pg_catalog.to_regnamespace('noura_m5_budget') is null as budget_schema_free,
  not exists (
    select 1 from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname in ('m5_food_action_v1','m5_assistant_admit_v2')
  ) as rpc_names_free
from catalog_check k cross join dependencies d;
rollback;
