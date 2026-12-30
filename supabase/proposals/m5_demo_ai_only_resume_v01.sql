-- AI only, after Food recovery and confirmation of the pilot flag. Resume the unused portion of the exact original window once. No new grant.
do $pilot$
declare
  chosen uuid;
  prerequisites_ok boolean;
  closed_at constant timestamptz := '__NOURA_CLOSED_UTC__'::timestamptz;
  deadline timestamptz;
  previous_stamp timestamptz;
  opens constant timestamptz := '__NOURA_START_UTC__'::timestamptz;
begin
  if current_user <> 'postgres' or current_setting('transaction_read_only') <> 'off'
    or current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'M5 identity or transaction mismatch';
  end if;
  perform pg_catalog.set_config('search_path','pg_catalog',true);
  perform pg_catalog.set_config('lock_timeout','2s',true);
  perform pg_catalog.set_config('statement_timeout','10s',true);
  lock table noura_m5.food_previews, noura_m5.food_pilot, noura_m5_budget.pilot,
    noura_m5_budget.participant, noura_m5_budget.minute_slot in exclusive mode;
  if (select schemas_owned and tables_owned_rls and no_policies and function_contracts and no_overloads and only_food_execute and only_food_usage and public_reachable and tables_closed and food_function_acl and owner_only_table_acl and food_schema_acl and no_user_triggers and no_rewrite_rules and no_inheritance and owner_only_column_acl and no_extra_relations from (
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
  not exists(select 1 from routines r cross join clients a
    where pg_catalog.has_function_privilege(a.actor,r.oid,'EXECUTE')
      is distinct from (a.actor='authenticated' and r.proname='m5_food_action_v1')
    or pg_catalog.has_function_privilege(a.actor,r.oid,'EXECUTE WITH GRANT OPTION') is not false
  ) as only_food_execute,
  not exists(select 1 from private_names n cross join clients a
    where pg_catalog.has_schema_privilege(a.actor,n.oid,'USAGE')
      is distinct from (n.nspname='noura_m5' and a.actor='authenticated')
    or pg_catalog.has_schema_privilege(a.actor,n.oid,'CREATE,USAGE WITH GRANT OPTION') is not false
  ) as only_food_usage,
  pg_catalog.has_schema_privilege('authenticated','public','USAGE') as public_reachable,
  not exists (select 1 from private_tables t, clients a
      where pg_catalog.has_table_privilege(a.actor,t.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') is not false
         or pg_catalog.has_any_column_privilege(a.actor,t.oid,'SELECT,INSERT,UPDATE,REFERENCES') is not false) as tables_closed,
  not exists (select 1 from routines r, lateral pg_catalog.aclexplode(coalesce(r.proacl,pg_catalog.acldefault('f',r.proowner))) a
    where a.grantee<>r.proowner and not
     (r.proname='m5_food_action_v1' and a.grantee='authenticated'::regrole
       and a.privilege_type='EXECUTE' and not a.is_grantable)) as food_function_acl,
  not exists (select 1 from private_tables t, lateral pg_catalog.aclexplode(coalesce(t.relacl,pg_catalog.acldefault('r',t.relowner))) a
    where a.grantee<>t.relowner) as owner_only_table_acl,
  not exists (select 1 from private_names n, lateral pg_catalog.aclexplode(coalesce(n.nspacl,pg_catalog.acldefault('n',n.nspowner))) a
    where a.grantee<>n.nspowner and not
     (n.nspname='noura_m5' and a.grantee='authenticated'::regrole
       and a.privilege_type='USAGE' and not a.is_grantable)) as food_schema_acl,
  not exists(select 1 from private_tables t join pg_catalog.pg_trigger g on g.tgrelid=t.oid
             where not g.tgisinternal) as no_user_triggers,
  not exists(select 1 from private_tables t join pg_catalog.pg_rewrite w on w.ev_class=t.oid)
    as no_rewrite_rules,
  not exists(select 1 from private_tables t join pg_catalog.pg_inherits i
             on t.oid in (i.inhrelid,i.inhparent)) as no_inheritance,
  not exists(select 1 from private_tables t join pg_catalog.pg_attribute c on c.attrelid=t.oid
      cross join lateral pg_catalog.aclexplode(c.attacl) a
      where a.grantee<>t.relowner) as owner_only_column_acl,
  (select count(*)=5 from pg_catalog.pg_class c join private_names n on n.oid=c.relnamespace
      where c.relkind in ('r','p','v','m','f','S')) as no_extra_relations
) checks) is not true then raise exception 'M5 preflight mismatch'; end if;
  select actor into chosen from noura_m5_budget.participant;
  select reserved_at into previous_stamp from noura_m5_budget.minute_slot;
  if chosen is null or not isfinite(opens)
    or encode(sha256(convert_to('noura-m5-food-v1/' || chosen::text,'UTF8')),'hex')
       is distinct from '__NOURA_FOOD_A_SHA256__'
    or (select count(*) from noura_m5_budget.participant)<>1
    or not exists(select from noura_m5_budget.participant where actor=chosen and used=4)
    or (select count(*) from noura_m5_budget.minute_slot)<>1
    or not exists(select from noura_m5_budget.pilot where singleton and starts=opens
        and ends=closed_at and ends<=clock_timestamp() and ends>opens
        and previous_stamp<opens
        and total_cap=34 and minute_cap=5 and account_cap=34 and used=4)
    or exists(select from noura_m5.food_pilot where ends<>opens+interval '24 hours' or actor<>chosen)
    or not exists(select from noura_m5.food_pilot where actor=chosen)
    or exists(select from noura_m5.food_previews where not closed and not applied and expires_at>clock_timestamp()) then
    raise exception 'M5 active or unresolved window';
  end if;
  if (select count(*) from noura_m5.food_pilot)<>1
     or not exists(select from noura_m5.food_pilot
         where actor=chosen and starts=opens and ends=opens+interval '24 hours'
           and issued=5 and preview_cap=14)
     or (select count(*) from noura_m5.food_previews)<>5
     or (select count(*) from noura_m5.food_previews t where t.actor=chosen and not t.applied
          and not t.closed and t.expires_at<=closed_at and not exists(
            select from public.food_mutation_receipts f where f.user_id=t.actor and f.idempotency_key=t.command_key))<>2
     or (select count(*) from noura_m5.food_previews t
          where t.actor=chosen and t.closed and not t.applied and t.expires_at<=clock_timestamp()
          and not exists(select from public.food_mutation_receipts f
                   where f.user_id=t.actor and f.idempotency_key=t.command_key))<>1
     or (select count(*) from noura_m5.food_previews t join public.food_mutation_receipts f
          on f.user_id=t.actor and f.idempotency_key=t.command_key
          where t.actor=chosen and t.applied and not t.closed and f.operation='log_food_entry'
            and f.result_version=1 and f.result_resource_id is not null
            and t.payload_hash=sha256(convert_to(f.request_payload::text,'UTF8')))<>2
     or previous_stamp>clock_timestamp()-interval '60 seconds' then
    raise exception 'M5 demo baseline changed';
  end if;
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
  and d.functions_found=2 and d.local_match=2 and d.role_callable=2
  into prerequisites_ok
from catalog_check k cross join dependencies d;
  if prerequisites_ok is not true then
    raise exception 'Food source or dependency changed';
  end if;

  perform 1 from auth.users u where u.id=chosen and not u.is_anonymous and u.deleted_at is null
    and (u.banned_until is null or u.banned_until<=clock_timestamp()) for share;
  if not found then raise exception 'M5 actor unavailable'; end if;
  perform 1 from public.profiles p where p.id=chosen and p.onboarding_completed_at is not null
    and char_length(regexp_replace(p.nickname,'^[[:space:]]+|[[:space:]]+$','','g')) between 2 and 24 for share;
  if not found then raise exception 'M5 profile unavailable'; end if;
  deadline:=opens+interval '24 hours';
  if not isfinite(opens) or not isfinite(closed_at) or deadline<=clock_timestamp()+interval '10 minutes' then
    raise exception 'M5 original deadline too close';
  end if;
  update noura_m5_budget.pilot set ends=deadline
    where singleton and starts=opens and ends=closed_at and used=4 and total_cap=34 and minute_cap=5 and account_cap=34;
  if not found then raise exception 'M5 AI pilot baseline changed'; end if;
  grant usage on schema noura_m5_budget to authenticated;
  grant execute on function noura_m5_budget.m5_assistant_admit_v2(boolean) to authenticated;
  grant execute on function public.m5_assistant_admit_v2(boolean) to authenticated;
  if (select schemas_owned and tables_owned_rls and no_policies and function_contracts and no_overloads and exact_pilot_execute and exact_pilot_usage and public_reachable and tables_closed and pilot_function_acl and owner_only_table_acl and pilot_schema_acl and no_user_triggers and no_rewrite_rules and no_inheritance and owner_only_column_acl and no_extra_relations from (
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
  not exists(select 1 from routines r cross join clients a
    where pg_catalog.has_function_privilege(a.actor,r.oid,'EXECUTE')
      is distinct from (a.actor='authenticated')
    or pg_catalog.has_function_privilege(a.actor,r.oid,'EXECUTE WITH GRANT OPTION') is not false
  ) as exact_pilot_execute,
  not exists(select 1 from private_names n cross join clients a
    where pg_catalog.has_schema_privilege(a.actor,n.oid,'USAGE')
      is distinct from (a.actor='authenticated')
    or pg_catalog.has_schema_privilege(a.actor,n.oid,'CREATE,USAGE WITH GRANT OPTION') is not false
  ) as exact_pilot_usage,
  pg_catalog.has_schema_privilege('authenticated','public','USAGE') as public_reachable,
  not exists (select 1 from private_tables t, clients a
      where pg_catalog.has_table_privilege(a.actor,t.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') is not false
         or pg_catalog.has_any_column_privilege(a.actor,t.oid,'SELECT,INSERT,UPDATE,REFERENCES') is not false) as tables_closed,
  not exists (select 1 from routines r, lateral pg_catalog.aclexplode(coalesce(r.proacl,pg_catalog.acldefault('f',r.proowner))) a
    where a.grantee<>r.proowner and not
     (a.grantee='authenticated'::regrole
       and a.privilege_type='EXECUTE' and not a.is_grantable)) as pilot_function_acl,
  not exists (select 1 from private_tables t, lateral pg_catalog.aclexplode(coalesce(t.relacl,pg_catalog.acldefault('r',t.relowner))) a
    where a.grantee<>t.relowner) as owner_only_table_acl,
  not exists (select 1 from private_names n, lateral pg_catalog.aclexplode(coalesce(n.nspacl,pg_catalog.acldefault('n',n.nspowner))) a
    where a.grantee<>n.nspowner and not
     (a.grantee='authenticated'::regrole
       and a.privilege_type='USAGE' and not a.is_grantable)) as pilot_schema_acl,
  not exists(select 1 from private_tables t join pg_catalog.pg_trigger g on g.tgrelid=t.oid
             where not g.tgisinternal) as no_user_triggers,
  not exists(select 1 from private_tables t join pg_catalog.pg_rewrite w on w.ev_class=t.oid)
    as no_rewrite_rules,
  not exists(select 1 from private_tables t join pg_catalog.pg_inherits i
             on t.oid in (i.inhrelid,i.inhparent)) as no_inheritance,
  not exists(select 1 from private_tables t join pg_catalog.pg_attribute c on c.attrelid=t.oid
      cross join lateral pg_catalog.aclexplode(c.attacl) a
      where a.grantee<>t.relowner) as owner_only_column_acl,
  (select count(*)=5 from pg_catalog.pg_class c join private_names n on n.oid=c.relnamespace
      where c.relkind in ('r','p','v','m','f','S')) as no_extra_relations
) checks) is not true
     or not exists(select from noura_m5_budget.pilot where singleton and starts=opens
       and ends=opens+interval '24 hours' and total_cap=34 and minute_cap=5 and account_cap=34 and used=4)
     or not exists(select from noura_m5.food_pilot where actor=chosen and starts=opens
       and ends=opens+interval '24 hours' and preview_cap=14 and issued=5)
     or not exists(select from noura_m5_budget.participant where actor=chosen and used=4)
     or (select count(*) from noura_m5_budget.minute_slot where reserved_at=previous_stamp)<>1
     or deadline<=clock_timestamp()+interval '1 minute' then
    raise exception 'M5 admission postcondition failed';
  end if;
end;
$pilot$;
