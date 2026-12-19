-- PREPARED ONLY. Separate approval and verified noura-dev binding required.
-- Fresh READ COMMITTED transaction only.
-- Submit this DO as one atomic statement, never split at semicolons.
do $m5_package$
declare
  prerequisites_ok boolean;
  cutoff timestamptz;
begin
  if current_user <> 'postgres' or current_setting('transaction_read_only') <> 'off' then
    raise exception 'M5 deployment identity or transaction mismatch';
  end if;
  if pg_catalog.current_setting('transaction_isolation') is distinct from 'read committed' then
    raise exception using errcode='25001', message='M5 requires a fresh READ COMMITTED transaction';
  end if;
  perform pg_catalog.set_config('search_path','pg_catalog',true);
  perform pg_catalog.set_config('lock_timeout','2s',true);
  if (select candidate_exists and can_create_schema and can_create_public_function and plpgsql_usage and owner_helper_found and owner_helper_owned_by_candidate and owner_schema_usage and owner_execute and food_writer_found and food_writer_owned_by_candidate and writer_schema_usage and writer_execute and auth_schema_usage and progress_uid_execute and auth_uid_execute and auth_jwt_execute and catalog_select and catalog_lock_prerequisite and receipt_select and receipt_lock_prerequisite and profiles_select and profiles_lock_prerequisite and users_select and users_lock_prerequisite and sessions_select and sessions_lock_prerequisite from (
with target as (
  select
    pg_catalog.to_regrole('postgres')::oid as candidate,
    pg_catalog.to_regnamespace('public')::oid as api_ns,
    pg_catalog.to_regnamespace('noura_progress_api')::oid as progress_ns,
    pg_catalog.to_regnamespace('auth')::oid as auth_ns,
    pg_catalog.to_regprocedure('noura_progress_api.owner()')::oid as owner_fn,
    pg_catalog.to_regprocedure('public.log_food_entry(uuid,uuid,uuid,uuid,numeric,date,text,integer,time without time zone,uuid)')::oid as writer_fn,
    pg_catalog.to_regprocedure('noura_progress_api.uid(jsonb)')::oid as uid_fn,
    pg_catalog.to_regprocedure('auth.uid()')::oid as auth_uid_fn,
    pg_catalog.to_regprocedure('auth.jwt()')::oid as auth_jwt_fn,
    pg_catalog.to_regclass('public.catalog_foods')::oid as catalog_rel,
    pg_catalog.to_regclass('public.food_mutation_receipts')::oid as receipt_rel,
    pg_catalog.to_regclass('public.profiles')::oid as profile_rel,
    pg_catalog.to_regclass('auth.users')::oid as user_rel,
    pg_catalog.to_regclass('auth.sessions')::oid as session_rel
)
select
  pg_catalog.current_setting('transaction_read_only') = 'on' as transaction_read_only,
  current_user = 'supabase_read_only_user' as observer_matches_prior_scoped_role,
  current_user = 'postgres' as observer_is_candidate,
  t.candidate is not null as candidate_exists,
  pg_catalog.has_database_privilege(t.candidate, pg_catalog.current_database(), 'CREATE') as can_create_schema,
  pg_catalog.has_schema_privilege(t.candidate, t.api_ns, 'CREATE') as can_create_public_function,
  pg_catalog.has_language_privilege(t.candidate, 'plpgsql'::text, 'USAGE') as plpgsql_usage,
  -- The two dependencies from the earlier check. Keep each result separate.
  h.oid is not null as owner_helper_found,
  h.proowner = t.candidate as owner_helper_owned_by_candidate,
  pg_catalog.has_schema_privilege(t.candidate, t.progress_ns, 'USAGE') as owner_schema_usage,
  pg_catalog.has_function_privilege(t.candidate, t.owner_fn, 'EXECUTE') as owner_execute,
  w.oid is not null as food_writer_found,
  w.proowner = t.candidate as food_writer_owned_by_candidate,
  pg_catalog.has_schema_privilege(t.candidate, t.api_ns, 'USAGE') as writer_schema_usage,
  pg_catalog.has_function_privilege(t.candidate, t.writer_fn, 'EXECUTE') as writer_execute,
  -- Existing invoker helper and direct dependencies. No function is called.
  pg_catalog.has_schema_privilege(t.candidate, t.auth_ns, 'USAGE') as auth_schema_usage,
  pg_catalog.has_function_privilege(t.candidate, t.uid_fn, 'EXECUTE') as progress_uid_execute,
  pg_catalog.has_function_privilege(t.candidate, t.auth_uid_fn, 'EXECUTE') as auth_uid_execute,
  pg_catalog.has_function_privilege(t.candidate, t.auth_jwt_fn, 'EXECUTE') as auth_jwt_execute,
  -- Metadata only. The proposals use locking reads. No table data or row locks here.
  pg_catalog.has_table_privilege(t.candidate, t.catalog_rel, 'SELECT') as catalog_select,
  pg_catalog.has_any_column_privilege(t.candidate, t.catalog_rel, 'UPDATE') as catalog_lock_prerequisite,
  pg_catalog.has_table_privilege(t.candidate, t.receipt_rel, 'SELECT') as receipt_select,
  pg_catalog.has_any_column_privilege(t.candidate, t.receipt_rel, 'UPDATE') as receipt_lock_prerequisite,
  pg_catalog.has_table_privilege(t.candidate, t.profile_rel, 'SELECT') as profiles_select,
  pg_catalog.has_any_column_privilege(t.candidate, t.profile_rel, 'UPDATE') as profiles_lock_prerequisite,
  pg_catalog.has_table_privilege(t.candidate, t.user_rel, 'SELECT') as users_select,
  pg_catalog.has_any_column_privilege(t.candidate, t.user_rel, 'UPDATE') as users_lock_prerequisite,
  pg_catalog.has_table_privilege(t.candidate, t.session_rel, 'SELECT') as sessions_select,
  pg_catalog.has_any_column_privilege(t.candidate, t.session_rel, 'UPDATE') as sessions_lock_prerequisite
from target t
left join pg_catalog.pg_proc h on h.oid = t.owner_fn
left join pg_catalog.pg_proc w on w.oid = t.writer_fn
  ) permissions_before_ddl) is not true then
    raise exception 'M5 dependency or owner permissions changed';
  end if;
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
  k.expected_rows=6 and k.matched_keys=6 and k.matched_full=6
  and d.functions_found=2 and d.local_match=2 and d.role_callable=2 and
  pg_catalog.to_regnamespace('noura_m5') is null and
  pg_catalog.to_regnamespace('noura_m5_budget') is null and
  not exists (
    select 1 from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname in ('m5_food_action_v1','m5_assistant_admit_v2')
  ) into prerequisites_ok
from catalog_check k cross join dependencies d;
  if prerequisites_ok is not true then
    raise exception 'M5 contract, source or namespace mismatch';
  end if;
create schema noura_m5;
revoke all on schema noura_m5 from public, anon, authenticated;
-- Empty by default. No grants on the finite pilot roster or automatic reset.
create table noura_m5.food_pilot(
 actor uuid primary key, starts timestamptz not null, ends timestamptz not null,
 preview_cap integer not null check(preview_cap>0),
 issued integer not null default 0 check(issued between 0 and preview_cap),
 check(isfinite(starts) and isfinite(ends) and ends>starts and ends-starts<=interval '24 hours')
);
alter table noura_m5.food_pilot enable row level security;
revoke all on table noura_m5.food_pilot from public,anon,authenticated;
create table noura_m5.food_previews(
 actor uuid not null, command_key uuid not null, session_ref uuid not null,
 challenge uuid not null, payload_hash bytea not null, source_digest bytea not null,
 expires_at timestamptz not null, applied boolean not null default false,
 closed boolean not null default false,
 check (not (closed and applied)),
 primary key(actor,command_key)
);
alter table noura_m5.food_previews enable row level security;
revoke all on table noura_m5.food_previews from public, anon, authenticated;
-- No transcript, raw media, credential or duplicate receipt is stored.
create function noura_m5.m5_food_action_v1(
 p_mode text,p_key uuid,p_food uuid,p_day date,p_grams numeric,p_meal text,p_challenge uuid,p_offset_minutes integer
) returns jsonb language plpgsql volatile security definer set search_path='' set timezone='UTC' set datestyle='ISO, YMD' as $fn$
declare
 u uuid := noura_progress_api.owner();
 sid uuid := (auth.jwt()->>'session_id')::uuid;
 m integer; kind text; request_body jsonb; digest bytea; f public.catalog_foods%rowtype;
 ticket noura_m5.food_previews%rowtype; existing public.food_mutation_receipts%rowtype;
 pilot noura_m5.food_pilot%rowtype;
 result record; today date; bound jsonb; body_hash bytea;
 -- Operational mapping copied verbatim from approved, immutable dev6 import.
 -- Never execute the historical import. No catalog writes or portion changes.
 approved constant jsonb := $dev6$[{"catalog_key":"starter-v1-c01","display_name":"Ức gà bỏ da, không xương, sống","brand":null,"preparation_state":"raw, boneless, skinless","calories_per_100g":112,"carbohydrate_per_100g":0.000,"protein_per_100g":22.5,"fat_per_100g":1.93,"source_type":"usda_fdc","source_reference":"fdc:2646170","source_version":"Foundation Foods, April 2026","source_publication_date":"2023-10-26","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c02","display_name":"Ức gà bỏ da, không xương, nướng chín","brand":null,"preparation_state":"cooked, roasted, boneless, skinless","calories_per_100g":165,"carbohydrate_per_100g":0.000,"protein_per_100g":31.0,"fat_per_100g":3.57,"source_type":"usda_fdc","source_reference":"fdc:171477","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c04","display_name":"Trứng gà nguyên quả, luộc chín","brand":null,"preparation_state":"cooked, hard-boiled","calories_per_100g":155,"carbohydrate_per_100g":1.12,"protein_per_100g":12.6,"fat_per_100g":10.6,"source_type":"usda_fdc","source_reference":"fdc:173424","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c16","display_name":"Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối","brand":null,"preparation_state":"cooked, unenriched, without salt","calories_per_100g":130,"carbohydrate_per_100g":28.2,"protein_per_100g":2.69,"fat_per_100g":0.280,"source_type":"usda_fdc","source_reference":"fdc:169757","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c26","display_name":"Chuối chín hoặc hơi chín, tươi","brand":null,"preparation_state":"raw, peeled, ripe or slightly ripe","calories_per_100g":97.0,"carbohydrate_per_100g":23.0,"protein_per_100g":0.740,"fat_per_100g":0.290,"source_type":"usda_fdc","source_reference":"fdc:1105314","source_version":"Foundation Foods, April 2026","source_publication_date":"2020-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c39","display_name":"Dầu ô liu dùng cho salad hoặc nấu ăn","brand":null,"preparation_state":"as sold","calories_per_100g":884,"carbohydrate_per_100g":0.000,"protein_per_100g":0.000,"fat_per_100g":100,"source_type":"usda_fdc","source_reference":"fdc:171413","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-18T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null}]$dev6$::jsonb;
begin
 if u is null or sid is null or p_mode is null or p_mode not in ('preview','confirm','lookup','close_expired')
   or (p_mode='confirm') is distinct from (p_challenge is not null)
   or p_offset_minutes is null or p_offset_minutes not between -720 and 840
   or p_key is null or p_food is null or p_day is null or not isfinite(p_day)
   or p_grams is null or not(p_grams>0 and p_grams<=5000) or scale(p_grams)>4
   or p_meal is null or p_meal !~ '^(snack|[1-8])$' then
  raise exception using errcode='22023',message='Invalid food input';
 end if;
 kind:=case when p_meal='snack' then 'snack' else 'meal' end;
 m:=case when kind='meal' then p_meal::integer end;
 request_body:=jsonb_build_object('catalog_food_id',p_food,'catalog_food_portion_id',null,
 'user_food_id',null,'user_food_portion_id',null,'quantity_grams',round(p_grams,4),
 'diary_date',to_char(p_day::timestamp,'YYYY-MM-DD'),'meal_kind',kind,'meal_number',m,'consumed_time',null);
 body_hash:=sha256(convert_to(request_body::text,'UTF8'));
 bound:=jsonb_build_object('key',p_key,'food',p_food,'day',to_char(p_day::timestamp,'YYYY-MM-DD'),
    'grams',round(p_grams,4)::text,'meal',p_meal);
 -- Share the exact M1 writer lock across lookup, closure and submission.
 perform pg_advisory_xact_lock(hashtext(u::text),hashtext(p_key::text));
 perform noura_progress_api.owner();
 select * into ticket from noura_m5.food_previews where actor=u and command_key=p_key for update;
 if ticket.actor is not null and ticket.payload_hash is distinct from body_hash then
  raise exception using errcode='23505',message='Command conflict';
 end if;
 select * into existing from public.food_mutation_receipts where user_id=u and idempotency_key=p_key for update;
 if found then
  if ticket.applied is not true or p_mode='preview' or existing.operation is distinct from 'log_food_entry'
    or existing.request_payload is distinct from request_body or existing.result_resource_id is null
    or existing.result_version is distinct from 1 or
    (p_mode='confirm' and (ticket.session_ref<>sid or ticket.challenge is distinct from p_challenge)) then
    raise exception using errcode='23505',message='Receipt mismatch';
  end if;
  perform noura_progress_api.owner();
  return bound || jsonb_build_object('status','applied','resource_id',existing.result_resource_id,
   'result_version',existing.result_version,'replayed',true);
 end if;
 if ticket.applied is true then raise exception using errcode='55000',message='Receipt unavailable'; end if;
 if p_mode in ('lookup','close_expired') then
  -- Never infer failure from a missing receipt or a missing ticket.
  if ticket.actor is null then return bound || jsonb_build_object('status','unknown'); end if;
  if ticket.closed then return bound || jsonb_build_object('status','closed_unapplied'); end if;
  if ticket.expires_at>clock_timestamp() then return bound || jsonb_build_object('status','unknown'); end if;
  if p_mode='lookup' then return bound || jsonb_build_object('status','expired_unapplied'); end if;
  -- Explicit user decision only, after locked check for the original owner/key/body.
  perform noura_progress_api.owner();
  update noura_m5.food_previews set closed=true
    where actor=u and command_key=p_key and not applied and not closed and expires_at<=clock_timestamp();
  if not found then raise exception using errcode='PT409',message='Pending changed'; end if;
  return bound || jsonb_build_object('status','closed_unapplied');
 end if;
 if ticket.closed is true then raise exception using errcode='PT409',message='Closed preview'; end if;
 -- Recovery and receipt replay remain possible after the pilot window.
 select * into pilot from noura_m5.food_pilot where actor=u for update;
 if not found or clock_timestamp()<pilot.starts or clock_timestamp()>=pilot.ends then
  raise exception using errcode='42501',message='Food pilot unavailable';
 end if;
 -- Mirror the app's civil date. Offset is a client hint, bounded by the M1 UTC window.
 today:=((clock_timestamp() at time zone 'UTC') + make_interval(mins=>p_offset_minutes))::date;
 if p_day not between today-365 and today then
  raise exception using errcode='22023',message='Invalid diary day';
 end if;
 select * into f from public.catalog_foods where id=p_food and review_status='published'
  and retired_at is null and source_type='usda_fdc' and published_at is not null
  and (catalog_key,source_reference) in (
    ('starter-v1-c01','fdc:2646170'),('starter-v1-c02','fdc:171477'),
    ('starter-v1-c04','fdc:173424'),('starter-v1-c16','fdc:169757'),
    ('starter-v1-c26','fdc:1105314'),('starter-v1-c39','fdc:171413')
  ) for share;
 if not found then raise exception using errcode='P0002',message='Food unavailable'; end if;
 -- Compare all 21 approved operational fields using catalog SQL types.
 if not exists(
  select 1 from jsonb_populate_recordset(null::public.catalog_foods,approved) x
  where f.catalog_key is not distinct from x.catalog_key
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
 ) then raise exception using errcode='PT409',message='Catalog differs from approved snapshot'; end if;
 digest:=sha256(convert_to(to_jsonb(f)::text,'UTF8'));
 if p_mode='preview' then
  if ticket.actor is not null then raise exception using errcode='23505',message='Preview key already used'; end if;
  perform noura_progress_api.owner();
  update noura_m5.food_pilot set issued=issued+1
   where actor=u and issued<preview_cap and clock_timestamp()<ends;
  if not found then raise exception using errcode='PT429',message='Preview limit reached'; end if;
  insert into noura_m5.food_previews(actor,command_key,session_ref,challenge,payload_hash,source_digest,expires_at)
   values(u,p_key,sid,gen_random_uuid(),body_hash,digest,least(pilot.ends,clock_timestamp()+interval '3 minutes')) returning * into ticket;
  return jsonb_build_object('status','preview','key',p_key,'challenge',ticket.challenge,
   'expires',ticket.expires_at,'food',f.id,'name',f.display_name,'grams',round(p_grams,4)::text,
   'day',to_char(p_day::timestamp,'YYYY-MM-DD'),'meal',p_meal,
   'source',f.source_reference,'version',f.source_version,'preparation',f.preparation_state,'attribution',f.attribution_text,
   'nutrients',jsonb_build_object('kcal',round(f.calories_per_100g*p_grams/100,4)::text,
    'protein',round(f.protein_per_100g*p_grams/100,4)::text,'carb',round(f.carbohydrate_per_100g*p_grams/100,4)::text,
    'fat',round(f.fat_per_100g*p_grams/100,4)::text));
 end if;
 perform noura_progress_api.owner();
 if ticket.actor is null or ticket.challenge is distinct from p_challenge or ticket.session_ref is distinct from sid
    or ticket.expires_at<=clock_timestamp() or ticket.source_digest is distinct from digest then
   raise exception using errcode='PT409',message='Review food again';
 end if;
 select * into strict result from public.log_food_entry(p_food,null,null,null,p_grams,p_day,kind,m,null,p_key);
 perform noura_progress_api.owner();
 if not exists (select 1 from public.food_mutation_receipts where user_id=u
   and idempotency_key=p_key and operation='log_food_entry'
   and request_payload=request_body and result_resource_id=result.resource_id and result_version=1)
 then raise exception using errcode='55000',message='Missing bound receipt'; end if;
 if result.replayed is not false or result.result_version is distinct from 1 or result.resource_id is null then
   raise exception using errcode='55000',message='Invalid receipt';
 end if;
 update noura_m5.food_previews set applied=true where actor=u and command_key=p_key;
 return bound || jsonb_build_object('status','applied','resource_id',result.resource_id,
   'result_version',result.result_version,'replayed',false);
end;$fn$;
create function public.m5_food_action_v1(
 p_mode text,p_key uuid,p_food uuid,p_day date,p_grams numeric,p_meal text,p_challenge uuid,p_offset_minutes integer
) returns jsonb
language sql volatile security invoker set search_path='' as $api$
  select noura_m5.m5_food_action_v1($1,$2,$3,$4,$5,$6,$7,$8);
$api$;
create schema noura_m5_budget;
revoke all on schema noura_m5_budget from public,anon,authenticated;

-- One explicitly approved pilot window. No daily rollover, automatic top-up or retries.
create table noura_m5_budget.pilot(
 singleton boolean primary key check(singleton),
 starts timestamptz not null, ends timestamptz not null,
 total_cap integer not null check(total_cap>0),
 minute_cap integer not null check(minute_cap between 1 and total_cap),
 account_cap integer not null check(account_cap between 1 and total_cap),
 used integer not null default 0 check(used between 0 and total_cap),
 check(isfinite(starts) and isfinite(ends) and ends>starts and ends-starts<=interval '24 hours')
);
create table noura_m5_budget.participant(
 actor uuid primary key, used integer not null default 0 check(used>=0)
);
-- Only reservation times are required for the rolling minute. No prompt, topic or session.
create table noura_m5_budget.minute_slot(reserved_at timestamptz not null);
alter table noura_m5_budget.pilot enable row level security;
alter table noura_m5_budget.participant enable row level security;
alter table noura_m5_budget.minute_slot enable row level security;
revoke all on all tables in schema noura_m5_budget from public,anon,authenticated;

create function noura_m5_budget.m5_assistant_admit_v2(p_reserve boolean) returns text
language plpgsql volatile security definer set search_path='' as $f$
declare
 u uuid:=noura_progress_api.owner();
 cfg noura_m5_budget.pilot%rowtype;
 stamp timestamptz;
 personal integer;
begin
 if u is null or p_reserve is null then return 'denied'; end if;
 -- Serialize on the single pilot row even if several Edge isolates are active.
 select * into cfg from noura_m5_budget.pilot where singleton for update;
 if not found then return 'denied'; end if;
 select used into personal from noura_m5_budget.participant where actor=u for update;
 if not found or noura_progress_api.owner() is distinct from u then return 'denied'; end if;
 stamp:=clock_timestamp();
 if stamp<cfg.starts or stamp>=cfg.ends then return 'denied'; end if;
 if not p_reserve then return 'allowed'; end if;
 if cfg.used>=cfg.total_cap or personal>=cfg.account_cap then return 'quota'; end if;
 delete from noura_m5_budget.minute_slot where reserved_at<=stamp-interval '60 seconds';
 if (select count(*) from noura_m5_budget.minute_slot)>=cfg.minute_cap then return 'quota'; end if;
 update noura_m5_budget.pilot set used=used+1 where singleton;
 update noura_m5_budget.participant set used=used+1 where actor=u;
 insert into noura_m5_budget.minute_slot(reserved_at) values(stamp);
 return 'reserved';
end;$f$;
create function public.m5_assistant_admit_v2(p_reserve boolean) returns text
language sql volatile security invoker set search_path='' as $api$
  select noura_m5_budget.m5_assistant_admit_v2($1);
$api$;
revoke all on schema noura_m5 from public,anon,authenticated,service_role;
revoke all on table noura_m5.food_pilot, noura_m5.food_previews from public,anon,authenticated,service_role;
revoke all on function noura_m5.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid,integer) from public,anon,authenticated,service_role;
revoke all on function public.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid,integer) from public,anon,authenticated,service_role;
revoke all on schema noura_m5_budget from public,anon,authenticated,service_role;
revoke all on table noura_m5_budget.pilot, noura_m5_budget.participant, noura_m5_budget.minute_slot from public,anon,authenticated,service_role;
revoke all on function noura_m5_budget.m5_assistant_admit_v2(boolean) from public,anon,authenticated,service_role;
revoke all on function public.m5_assistant_admit_v2(boolean) from public,anon,authenticated,service_role;
  if exists(select 1 from noura_m5.food_pilot) or
     exists(select 1 from noura_m5.food_previews) or
     exists(select 1 from noura_m5_budget.pilot) or
     exists(select 1 from noura_m5_budget.participant) or
     exists(select 1 from noura_m5_budget.minute_slot) then
    raise exception 'M5 state exists; preserve recovery';
  end if;
  if (select schemas_owned and tables_owned_rls and no_policies and function_contracts and no_overloads and clients_cannot_execute and private_schema_closed and tables_closed and owner_only_function_acl and owner_only_table_acl and owner_only_schema_acl from (
with expected(signature, is_definer, body_hash) as (
  values
    ('noura_m5.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid,integer)',true,'42aecb94f32391394d0ebbe7ff2025ddc8f57d167a1be79d23af6a8b8aa2b882'),
    ('public.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid,integer)',false,'ad1b455edd797e9528e2fa3b95230ff6d0510be7fc617507747feb84ee01557d'),
    ('noura_m5_budget.m5_assistant_admit_v2(boolean)',true,'15177ec64ee6983ceedb771810082a6c465fd9b83c28b0ebd6251b9fb4f2f0c7'),
    ('public.m5_assistant_admit_v2(boolean)',false,'19603fce970b28f70286ab2d4fc4b48cd412acdbe75cd090a7f5b9311443bfd1')
), clients(actor) as (
  values ('anon'::name), ('authenticated'::name), ('service_role'::name)
), routines as (
  select p.*,e.body_hash,e.is_definer from expected e
  left join pg_catalog.pg_namespace ns on ns.nspname::text=split_part(e.signature,'.',1)
  left join pg_catalog.pg_proc p on p.pronamespace=ns.oid
    and p.proname::text=split_part(split_part(e.signature,'.',2),'(',1)
    and pg_catalog.replace(pg_catalog.oidvectortypes(p.proargtypes),' ','')=
        split_part(split_part(e.signature,'(',2),')',1)
), private_tables as (
  select c.* from pg_catalog.pg_class c
  join pg_catalog.pg_namespace ns on ns.oid=c.relnamespace
  where (ns.nspname='noura_m5' and c.relname in ('food_pilot','food_previews'))
     or (ns.nspname='noura_m5_budget' and c.relname in ('pilot','participant','minute_slot'))
), private_names as (
  select n.* from pg_catalog.pg_namespace n
  where n.nspname in ('noura_m5','noura_m5_budget')
)
select
  (select count(*)=2 and bool_and(n.nspowner='postgres'::regrole) from private_names n) as schemas_owned,
  (select count(*)=5 and bool_and(t.relkind='r' and t.relowner='postgres'::regrole
     and t.relrowsecurity and not t.relforcerowsecurity) from private_tables t) as tables_owned_rls,
  not exists(select 1 from private_tables t join pg_catalog.pg_policy pol on pol.polrelid=t.oid) as no_policies,
  (select count(r.oid)=4 and bool_and((r.prokind='f' and r.proowner='postgres'::regrole
     and r.prosecdef=r.is_definer and r.provolatile='v'
     and not r.proretset and not r.proisstrict and r.proargmodes is null
     and r.pronargdefaults=0 and r.provariadic=0
     and r.prolang=(select l.oid from pg_catalog.pg_language l
         where l.lanname::text=case when r.is_definer then 'plpgsql' else 'sql' end)
     and r.prorettype=case when r.proname='m5_food_action_v1'
         then 'pg_catalog.jsonb'::regtype else 'pg_catalog.text'::regtype end
     and r.proargnames is not distinct from (case when r.proname='m5_food_action_v1'
         then array['p_mode','p_key','p_food','p_day','p_grams','p_meal','p_challenge','p_offset_minutes']::text[]
         else array['p_reserve']::text[] end)
     and exists(select 1 from pg_catalog.unnest(r.proconfig) cfg(item)
                where cfg.item in ('search_path=""','search_path='))
     and pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(
           pg_catalog.replace(r.prosrc,E'\r\n',E'\n'),'UTF8')),'hex')=r.body_hash) is true)
     from routines r) as function_contracts,
  not exists (select 1 from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
     where (n.nspname in ('noura_m5','noura_m5_budget')
        or (n.nspname='public' and p.proname in ('m5_food_action_v1','m5_assistant_admit_v2')))
        and not exists(select 1 from routines r where r.oid=p.oid)) as no_overloads,
  not exists (select 1 from routines r, clients a
      where pg_catalog.has_function_privilege(a.actor,r.oid,'EXECUTE') is not false) as clients_cannot_execute,
  not exists (select 1 from private_names n, clients a
      where pg_catalog.has_schema_privilege(a.actor,n.oid,'USAGE,CREATE') is not false) as private_schema_closed,
  not exists (select 1 from private_tables t, clients a
      where pg_catalog.has_table_privilege(a.actor,t.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') is not false
         or pg_catalog.has_any_column_privilege(a.actor,t.oid,'SELECT,INSERT,UPDATE,REFERENCES') is not false) as tables_closed,
  not exists (select 1 from routines r, lateral pg_catalog.aclexplode(coalesce(r.proacl,pg_catalog.acldefault('f',r.proowner))) a
    where a.grantee<>r.proowner) as owner_only_function_acl,
  not exists (select 1 from private_tables t, lateral pg_catalog.aclexplode(coalesce(t.relacl,pg_catalog.acldefault('r',t.relowner))) a
    where a.grantee<>t.relowner) as owner_only_table_acl,
  not exists (select 1 from private_names n, lateral pg_catalog.aclexplode(coalesce(n.nspacl,pg_catalog.acldefault('n',n.nspowner))) a
    where a.grantee<>n.nspowner) as owner_only_schema_acl
  ) as postflight) is not true then
    raise exception 'M5 closed-state metadata mismatch';
  end if;
end;
$m5_package$;
