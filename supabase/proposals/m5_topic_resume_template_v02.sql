-- Offline proposal. One closed A slot, one spent reservation. Requires separate approval.
-- Cumulative allowance 4 = 1 already used + at most 3 new. No reset or replay.
do $pilot$
declare
  chosen uuid;
  prior constant timestamptz := '__NOURA_PREVIOUS_UTC__'::timestamptz;
  previous_stamp timestamptz;
  opens constant timestamptz := '__NOURA_START_UTC__'::timestamptz;
begin
  if current_user <> 'postgres' or current_setting('transaction_read_only') <> 'off'
    or current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'M5 identity or transaction mismatch';
  end if;
  perform pg_catalog.set_config('search_path','pg_catalog',true);
  perform pg_catalog.set_config('lock_timeout','2s',true);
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
  if chosen is null or not isfinite(prior)
    or encode(sha256(convert_to('noura-m5-food-v1/' || chosen::text,'UTF8')),'hex')
       is distinct from '__NOURA_FOOD_A_SHA256__'
    or (select count(*) from noura_m5_budget.participant)<>1
    or not exists(select from noura_m5_budget.participant where actor=chosen and used=1)
    or (select count(*) from noura_m5_budget.minute_slot)<>1
    or not exists(select from noura_m5_budget.pilot where singleton and starts=prior
        and ends<=clock_timestamp() and ends<=prior+interval '10 minutes'
        and previous_stamp>=starts and previous_stamp<ends
        and total_cap=3 and minute_cap=1 and account_cap=3 and used=1)
    or exists(select from noura_m5.food_pilot where ends>clock_timestamp() or actor<>chosen)
    or not exists(select from noura_m5.food_pilot where actor=chosen)
    or exists(select from noura_m5.food_previews where not closed and not applied) then
    raise exception 'M5 active or unresolved window';
  end if;
  perform 1 from auth.users u where u.id=chosen and not u.is_anonymous and u.deleted_at is null
    and (u.banned_until is null or u.banned_until<=clock_timestamp()) for share;
  if not found then raise exception 'M5 actor unavailable'; end if;
  perform 1 from public.profiles p where p.id=chosen and p.onboarding_completed_at is not null
    and char_length(regexp_replace(p.nickname,'^[[:space:]]+|[[:space:]]+$','','g')) between 2 and 24 for share;
  if not found then raise exception 'M5 profile unavailable'; end if;
  if not isfinite(opens) or opens<clock_timestamp()+interval '2 minutes'
     or opens>clock_timestamp()+interval '30 minutes' then
    raise exception 'M5 schedule outside bounds';
  end if;
  update noura_m5_budget.pilot
    set starts=opens, ends=opens+interval '10 minutes', total_cap=4, account_cap=4
    where singleton and starts=prior and used=1;
  if not found then raise exception 'M5 prior slot changed'; end if;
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
       and ends=opens+interval '10 minutes' and total_cap=4 and minute_cap=1 and account_cap=4 and used=1)
     or not exists(select from noura_m5_budget.participant where actor=chosen and used=1)
     or (select count(*) from noura_m5_budget.minute_slot where reserved_at=previous_stamp)<>1
     or opens<=clock_timestamp()+interval '1 minute' then
    raise exception 'M5 admission postcondition failed';
  end if;
end;
$pilot$;
