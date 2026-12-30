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
  if (select count(*) from pg_catalog.pg_namespace where nspname in ('noura_m5','noura_m5_budget')
      and nspowner='postgres'::regrole)<>2 then
    raise exception 'M5 schema mismatch';
  end if;

  lock table noura_m5.food_previews, noura_m5.food_pilot, noura_m5_budget.pilot in exclusive mode;
  lock table noura_m5_budget.participant, noura_m5_budget.minute_slot in exclusive mode;
  if (select schemas_owned and tables_owned_rls and function_contracts and no_overloads from (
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
  ) as bound_objects) is not true then
    raise exception 'M5 object contract mismatch';
  end if;
  if exists(select 1 from noura_m5.food_pilot) or
     exists(select 1 from noura_m5.food_previews) or
     exists(select 1 from noura_m5_budget.pilot) or
     exists(select 1 from noura_m5_budget.participant) or
     exists(select 1 from noura_m5_budget.minute_slot) then
    raise exception 'M5 state exists; preserve recovery';
  end if;
revoke all on schema noura_m5 from public,anon,authenticated,service_role;
revoke all on table noura_m5.food_pilot, noura_m5.food_previews from public,anon,authenticated,service_role;
revoke all on function noura_m5.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid,integer) from public,anon,authenticated,service_role;
revoke all on function public.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid,integer) from public,anon,authenticated,service_role;
revoke all on schema noura_m5_budget from public,anon,authenticated,service_role;
revoke all on table noura_m5_budget.pilot, noura_m5_budget.participant, noura_m5_budget.minute_slot from public,anon,authenticated,service_role;
revoke all on function noura_m5_budget.m5_assistant_admit_v2(boolean) from public,anon,authenticated,service_role;
revoke all on function public.m5_assistant_admit_v2(boolean) from public,anon,authenticated,service_role;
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
