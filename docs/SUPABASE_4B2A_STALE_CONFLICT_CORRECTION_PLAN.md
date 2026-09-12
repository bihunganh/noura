# NOURA 4B2a stale-conflict correction plan

This document preserves the reviewed verification history for
`20260830000100_use_nonretryable_food_stale_conflicts.sql`. The migration was
applied successfully exactly once and must never be rerun. The SQL below is
historical read-only verification/reference material; this document does not
authorize Codex, Flutter, the Supabase CLI, or the runtime harness to connect
to or mutate `noura-dev`.

## Evidence and contract

- The original applied 4B2a raised `40001` for deterministic stale versions.
- Runtime logs prove repeated database attempts with increasing transaction
  IDs, but do not identify the exact infrastructure component that retried.
- The canceled stale transaction left no receipt or domain mutation.
- The correction preserves `stale version` and replaces `40001` with `PT409`,
  which PostgREST maps to HTTP 409 without using transaction class 40.
- The corrective migration was applied once. Its postflight was verified, and
  the resulting save/archive definitions retain `PT409` while stale-version
  `40001` is absent.
- Only the exact `save_user_food` and `archive_user_food` functions are
  replaced. `search_foods` is unchanged.
- The authoritative 4B2a ACL statements revoke `PUBLIC`, `anon`, and
  `authenticated`, then grant `authenticated`; they do not revoke the
  Supabase-managed `service_role` default EXECUTE grant. The previously
  reviewed ACL diagnostic confirmed the exact explicit set on all three 4B2a
  RPCs as owner `postgres`, `authenticated`, and `service_role`, each granted
  by `postgres` without grant option. `service_role` is therefore expected
  trusted server access, not browser/client exposure. Supabase documents
  [`service_role` as its elevated PostgREST role](https://supabase.com/docs/guides/database/postgres/roles)
  and documents [automatic function EXECUTE grants](https://supabase.com/docs/guides/api/securing-your-api)
  to `anon`, `authenticated`, and `service_role` on projects using the
  legacy/default privilege model; 4B2a explicitly removes the first two client
  defaults before granting back only `authenticated`.

## Historical manual preflight gate (read-only reference)

First verify the local Git blob hashes:

```powershell
git hash-object -- supabase/migrations/20260822000200_create_food_logging_schema.sql
git hash-object -- supabase/migrations/20260823000100_create_food_search_and_user_food_rpcs.sql
git hash-object -- supabase/migrations/20260830000100_use_nonretryable_food_stale_conflicts.sql
```

Expected:

- 4B1: `6e0b2db61ddfb716d286e15366bd54893d397598`
- 4B2a: `e4adf8c82380af59eeda35b4aa9e68254abe8d21`
- correction: `fe9d7d64483906366d2462b0171a0239766ea1d8`

Before the one approved application, this read-only script was reviewed for use
in Supabase SQL Editor -> Database. It does not invoke an RPC and does not print
function bodies. Source and expected contract tokens are compared after the
same lowercase and whitespace-removal canonicalization. It remains here only
as historical verification/reference material.

```sql
with
cfg(old_n, new_n, class40_n, good, bad) as (
  values (1, 0, 1, 'READY'::text, 'NOT READY'::text)
),
e(ord, name, sig, arg_names, arg_modes, in_types, all_types) as (
  values
  (1, 'save_user_food',
   'public.save_user_food(uuid,integer,text,text,text,numeric,numeric,numeric,numeric,text,numeric,text,numeric,text[],uuid)',
   array['p_user_food_id','p_expected_version','p_display_name','p_brand',
     'p_declaration_basis','p_declared_calories','p_declared_carbohydrate',
     'p_declared_protein','p_declared_fat','p_declared_serving_label',
     'p_declared_serving_grams','p_default_portion_label',
     'p_default_portion_grams','p_aliases','p_idempotency_key','resource_id',
     'result_version','replayed']::text[],
   array['i','i','i','i','i','i','i','i','i','i','i','i','i','i','i',
     't','t','t']::text[],
   array['uuid','integer','text','text','text','numeric','numeric','numeric',
     'numeric','text','numeric','text','numeric','text[]','uuid']::text[],
   array['uuid','integer','text','text','text','numeric','numeric','numeric',
     'numeric','text','numeric','text','numeric','text[]','uuid','uuid',
     'integer','boolean']::text[]),
  (2, 'archive_user_food',
   'public.archive_user_food(uuid,integer,uuid)',
   array['p_user_food_id','p_expected_version','p_idempotency_key',
     'resource_id','result_version','replayed']::text[],
   array['i','i','i','t','t','t']::text[],
   array['uuid','integer','uuid']::text[],
   array['uuid','integer','uuid','uuid','integer','boolean']::text[])
),
r as (
  select
    (select oid from pg_catalog.pg_roles where rolname = 'authenticated') auth,
    (select oid from pg_catalog.pg_roles where rolname = 'anon') anon,
    (select oid from pg_catalog.pg_roles where rolname = 'service_role') service,
    coalesce((select rolsuper from pg_catalog.pg_roles
      where rolname = current_user), false) current_su
),
raw as (
  select e.*, p.oid, n.nspname, p.proname, p.prokind, p.proowner,
    own.rolname owner_name, coalesce(own.rolsuper, false) owner_su,
    p.proacl, p.proargnames, p.proargmodes, p.proargdefaults,
    p.pronargdefaults, p.prorettype, p.proretset, p.provolatile,
    p.proparallel, p.proisstrict, p.prosecdef, p.proleakproof, p.proconfig,
    l.lanname,
    coalesce(
      cardinality(p.proconfig) = 1
      and split_part(p.proconfig[1], '=', 1) = 'search_path'
      and strpos(p.proconfig[1], '=') = char_length('search_path') + 1
      and substr(p.proconfig[1], strpos(p.proconfig[1], '=') + 1)
        in ('', '""'),
      false
    ) empty_search_path,
    case when p.oid is null then null else format('%I.%I(%s)', n.nspname,
      p.proname, pg_catalog.pg_get_function_identity_arguments(p.oid)) end
      actual_identity,
    coalesce(array(select pg_catalog.format_type(x.value, null)
      from unnest(coalesce(p.proargtypes::oid[], '{}'::oid[]))
        with ordinality x(value, arg_order) order by x.arg_order),
      '{}'::text[]) actual_in_types,
    coalesce(array(select pg_catalog.format_type(x.value, null)
      from unnest(coalesce(p.proallargtypes, p.proargtypes::oid[],
        '{}'::oid[])) with ordinality x(value, arg_order)
        order by x.arg_order), '{}'::text[]) actual_all_types,
    coalesce(array(select x.value::text
      from unnest(coalesce(p.proargmodes, '{}'::"char"[]))
        with ordinality x(value, arg_order) order by x.arg_order),
      '{}'::text[]) actual_modes,
    coalesce(p.proargnames, '{}'::text[]) actual_names,
    lower(regexp_replace(coalesce(p.prosrc, ''), '[[:space:]]+', '', 'g')) body,
    (select count(*) from pg_catalog.pg_proc q
      join pg_catalog.pg_namespace qn on qn.oid = q.pronamespace
      where qn.nspname = 'public' and q.proname = e.name
        and q.prokind = 'f') same_name_count
  from e
  left join pg_catalog.pg_proc p
    on p.oid = pg_catalog.to_regprocedure(e.sig)
  left join pg_catalog.pg_namespace n on n.oid = p.pronamespace
  left join pg_catalog.pg_roles own on own.oid = p.proowner
  left join pg_catalog.pg_language l on l.oid = p.prolang
),
xa as (
  select raw.ord, a.grantor grantor_oid, a.grantee grantee_oid,
    a.privilege_type, a.is_grantable,
    case when a.grantee = 0 then 'PUBLIC'
      else coalesce(g.rolname, format('<unknown oid %s>', a.grantee)) end
      grantee_name,
    coalesce(z.rolname, '<unknown>') grantor_name,
    coalesce(g.rolsuper, false) grantee_su
  from raw cross join lateral pg_catalog.aclexplode(raw.proacl) a
  left join pg_catalog.pg_roles g on g.oid = a.grantee
  left join pg_catalog.pg_roles z on z.oid = a.grantor
),
ea as (
  select raw.ord, a.grantee, a.privilege_type
  from raw cross join lateral pg_catalog.aclexplode(
    case when raw.oid is null then '{}'::aclitem[]
      else coalesce(raw.proacl, pg_catalog.acldefault('f', raw.proowner)) end
  ) a
),
m as (
  select raw.*, r.auth, r.anon, r.service, r.current_su,
    regexp_count(body, 'errcode=''40001'',message=''staleversion''') old_count,
    regexp_count(body, 'errcode=''pt409'',message=''staleversion''') new_count,
    regexp_count(body,
      'raiseexceptionusing[^;]*errcode=''40[0-9a-z]{3}''') class40_count,
    (select count(*) from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.auth) auth_direct,
    coalesce(pg_catalog.has_function_privilege(r.auth, raw.oid, 'EXECUTE'),
      false) auth_effective,
    (select count(*) from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.service)
      service_direct,
    coalesce(pg_catalog.has_function_privilege(r.service, raw.oid, 'EXECUTE'),
      false) service_effective,
    exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.anon) anon_direct,
    coalesce(pg_catalog.has_function_privilege(r.anon, raw.oid, 'EXECUTE'),
      false) anon_effective,
    exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = 0) public_direct,
    exists(select 1 from ea where ea.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee = 0) public_effective,
    exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = raw.proowner) owner_direct,
    (select count(*) from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE') explicit_execute_count,
    (select count(*) from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid <> 0
      and grantee_oid <> raw.proowner
      and grantee_oid is distinct from r.auth
      and grantee_oid is distinct from r.service
      and grantee_oid is distinct from r.anon) unexpected_direct,
    not exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.auth
      and (is_grantable or grantor_oid <> raw.proowner)) auth_grant_exact,
    not exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.service
      and (is_grantable or grantor_oid <> raw.proowner)) service_grant_exact,
    not exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = raw.proowner
      and (is_grantable or grantor_oid <> raw.proowner)) owner_grant_exact,
    coalesce((select jsonb_agg(jsonb_build_object(
      'grantee', xa.grantee_name,
      'classification', case when xa.grantee_oid = 0 then 'PUBLIC'
        when xa.grantee_oid = raw.proowner then 'owner'
        when xa.grantee_oid = r.auth then 'authenticated client'
        when xa.grantee_oid = r.service then 'trusted service role'
        when xa.grantee_oid = r.anon then 'anon client'
        when xa.grantee_su then 'superuser role' else 'other role' end,
      'privilege', xa.privilege_type, 'grantor', xa.grantor_name,
      'grantable', xa.is_grantable)
      order by xa.grantee_name, xa.privilege_type, xa.grantor_name)
      from xa where xa.ord = raw.ord), '[]'::jsonb) explicit_acl,
    coalesce(pg_catalog.pg_has_role(current_user, raw.owner_name, 'USAGE')
      and pg_catalog.has_schema_privilege(current_user, 'public', 'CREATE')
      and pg_catalog.has_language_privilege(current_user, raw.lanname, 'USAGE'),
      false) can_replace
  from raw cross join r
),
c as (
  select m.*, cfg.old_n, cfg.new_n, cfg.class40_n,
    coalesce(
      oid is not null and nspname = 'public' and proname = name
      and prokind = 'f' and oid = pg_catalog.to_regprocedure(sig)
      and same_name_count = 1 and actual_names = arg_names
      and actual_modes = arg_modes and actual_in_types = in_types
      and actual_all_types = all_types and pronargdefaults = 0
      and proargdefaults is null and prorettype = 'record'::regtype
      and proretset and lanname = 'plpgsql' and provolatile = 'v'
      and proparallel = 'u' and not proisstrict and prosecdef
      and not proleakproof and empty_search_path
      and owner_name = 'postgres' and old_count = cfg.old_n
      and new_count = cfg.new_n and class40_count = cfg.class40_n
      and auth is not null and anon is not null and service is not null
      and auth_direct = 1 and auth_effective and auth_grant_exact
      and service_direct = 1 and service_effective and service_grant_exact
      and owner_direct and owner_grant_exact and explicit_execute_count = 3
      and not anon_direct
      and not anon_effective and not public_direct and not public_effective
      and unexpected_direct = 0 and can_replace,
      false) ok
  from m cross join cfg
),
a as (
  select count(*)::integer active_count
  from pg_catalog.pg_stat_activity s
  where s.pid <> pg_catalog.pg_backend_pid()
    and s.backend_type = 'client backend' and s.state = 'active'
    and s.application_name ilike 'PostgREST%'
    and coalesce(s.query, '') ~* '(save_user_food|archive_user_food)'
),
o as (
  select coalesce((select count(*) = 2 and bool_and(ok) from c), false)
      and a.active_count = 0 ok, a.active_count
  from a
),
rows as (
  select 1 check_no, 'DECISION'::text category, 'OVERALL DECISION'::text check_name,
    case when o.ok then cfg.good else cfg.bad end status,
    jsonb_build_object('function_rows_expected', 2,
      'function_rows_passing', (select count(*) from c where ok),
      'active_matching_postgrest_calls', o.active_count)::text detail,
    true blocking
  from o cross join cfg
  union all
  select ord + 1, 'FUNCTION', sig,
    case when not ok then 'FAIL'
      when owner_direct or owner_su or current_su then 'INFO' else 'PASS' end,
    jsonb_build_object(
      'blocking_checks_passed', ok, 'function_exists', oid is not null,
      'actual_identity_signature', actual_identity,
      'schema_exact', nspname = 'public', 'name_exact', proname = name,
      'same_name_function_count', same_name_count,
      'no_overload', same_name_count = 1,
      'argument_names_exact', actual_names = arg_names,
      'argument_modes_exact', actual_modes = arg_modes,
      'input_types_exact', actual_in_types = in_types,
      'input_and_table_output_types_exact', actual_all_types = all_types,
      'zero_defaults', pronargdefaults = 0 and proargdefaults is null,
      'returns_record', prorettype = 'record'::regtype,
      'returns_set', proretset, 'language_plpgsql', lanname = 'plpgsql',
      'volatile', provolatile = 'v', 'parallel_unsafe', proparallel = 'u',
      'not_strict', not proisstrict, 'security_definer', prosecdef,
      'not_leakproof', not proleakproof,
      'config_exact_empty_search_path', empty_search_path,
      'actual_proconfig', to_jsonb(proconfig),
      'proconfig_setting_count', coalesce(cardinality(proconfig), 0),
      'owner', owner_name, 'owner_is_superuser', owner_su,
      'old_stale_count', old_count, 'expected_old_stale_count', old_n,
      'pt409_stale_count', new_count, 'expected_pt409_stale_count', new_n,
      'class40_raise_count', class40_count,
      'expected_class40_raise_count', class40_n,
      'proacl_state', case when proacl is null then 'NULL/default' else 'explicit' end,
      'explicit_acl', explicit_acl,
      'authenticated_explicit_execute', auth_direct = 1,
      'authenticated_effective_execute', auth_effective,
      'authenticated_grant_owner_granted_not_grantable', auth_grant_exact,
      'service_role_explicit_execute', service_direct = 1,
      'service_role_effective_execute', service_effective,
      'service_role_grant_owner_granted_not_grantable', service_grant_exact,
      'anon_explicit_execute', anon_direct,
      'anon_effective_execute', anon_effective,
      'public_explicit_execute', public_direct,
      'public_effective_execute', public_effective,
      'owner_explicit_execute', owner_direct,
      'owner_grant_owner_granted_not_grantable', owner_grant_exact,
      'explicit_execute_acl_count', explicit_execute_count,
      'unexpected_explicit_execute_count', unexpected_direct,
      'current_sql_editor_role', current_user,
      'current_role_is_superuser', current_su,
      'current_role_can_create_or_replace', can_replace)::text,
    true
  from c
  union all
  select 4, 'ACTIVITY', 'ACTIVE FOOD RPC BACKENDS',
    case when active_count = 0 then 'PASS' else 'FAIL' end,
    jsonb_build_object('active_matching_postgrest_calls', active_count)::text,
    true
  from a
)
select check_no, category, check_name, status, detail, blocking
from rows order by check_no;
```

The preflight must return exactly four rows: overall `READY`, the save detail,
the archive detail, and activity `PASS` with count zero. A function detail may
be `INFO` only when all blocking checks passed and the information is inherent
owner/superuser capability or an explicit owner ACL item. The owner is not an
unexpected client grantee. A non-owner/non-`authenticated` explicit EXECUTE
grantee other than the owner, `authenticated`, and the exact confirmed
`service_role` is blocking even when it is a superuser. The complete expected
explicit EXECUTE set is exactly those three entries; both client/server grants
must be owner-granted without grant option. `Success. No rows returned` is not
a pass. Every `WARN`, `FAIL`, missing/extra row, or overall result other than
`READY` must be reported and blocks application.

For `SET search_path = ''`, PostgreSQL can serialize the sole `proconfig`
setting as either `search_path=` or `search_path=""`. Both values mean an empty
path. The checker parses the sole setting into an exact `search_path` key and
accepts only an empty or harmlessly quoted-empty value; any additional setting,
different key, or nonempty path fails. The actual `proconfig` array and its
cardinality are returned safely in the function detail.

## Historical manual apply gate

The operator applied exactly
`20260830000100_use_nonretryable_food_stale_conflicts.sql` after structural
review, a reviewed four-row `READY` preflight, target confirmation, and separate
human approval. That one successful application completed this gate. Never
reapply the corrective migration, edit applied 4B1/4B2a, or combine fixtures or
4B2b with this completed correction.

## Historical manual postflight gate (read-only reference)

After the approved manual application, the script below was used to verify the
result. It is identical in scope to preflight; only the symmetric contract
expectation and decision labels differ. The postflight returned the reviewed
`VERIFIED` decision and remains here only as historical read-only reference
material.

```sql
with
cfg(old_n, new_n, class40_n, good, bad) as (
  values (0, 1, 0, 'VERIFIED'::text, 'NOT VERIFIED'::text)
),
e(ord, name, sig, arg_names, arg_modes, in_types, all_types) as (
  values
  (1, 'save_user_food',
   'public.save_user_food(uuid,integer,text,text,text,numeric,numeric,numeric,numeric,text,numeric,text,numeric,text[],uuid)',
   array['p_user_food_id','p_expected_version','p_display_name','p_brand',
     'p_declaration_basis','p_declared_calories','p_declared_carbohydrate',
     'p_declared_protein','p_declared_fat','p_declared_serving_label',
     'p_declared_serving_grams','p_default_portion_label',
     'p_default_portion_grams','p_aliases','p_idempotency_key','resource_id',
     'result_version','replayed']::text[],
   array['i','i','i','i','i','i','i','i','i','i','i','i','i','i','i',
     't','t','t']::text[],
   array['uuid','integer','text','text','text','numeric','numeric','numeric',
     'numeric','text','numeric','text','numeric','text[]','uuid']::text[],
   array['uuid','integer','text','text','text','numeric','numeric','numeric',
     'numeric','text','numeric','text','numeric','text[]','uuid','uuid',
     'integer','boolean']::text[]),
  (2, 'archive_user_food',
   'public.archive_user_food(uuid,integer,uuid)',
   array['p_user_food_id','p_expected_version','p_idempotency_key',
     'resource_id','result_version','replayed']::text[],
   array['i','i','i','t','t','t']::text[],
   array['uuid','integer','uuid']::text[],
   array['uuid','integer','uuid','uuid','integer','boolean']::text[])
),
r as (
  select
    (select oid from pg_catalog.pg_roles where rolname = 'authenticated') auth,
    (select oid from pg_catalog.pg_roles where rolname = 'anon') anon,
    (select oid from pg_catalog.pg_roles where rolname = 'service_role') service,
    coalesce((select rolsuper from pg_catalog.pg_roles
      where rolname = current_user), false) current_su
),
raw as (
  select e.*, p.oid, n.nspname, p.proname, p.prokind, p.proowner,
    own.rolname owner_name, coalesce(own.rolsuper, false) owner_su,
    p.proacl, p.proargnames, p.proargmodes, p.proargdefaults,
    p.pronargdefaults, p.prorettype, p.proretset, p.provolatile,
    p.proparallel, p.proisstrict, p.prosecdef, p.proleakproof, p.proconfig,
    l.lanname,
    coalesce(
      cardinality(p.proconfig) = 1
      and split_part(p.proconfig[1], '=', 1) = 'search_path'
      and strpos(p.proconfig[1], '=') = char_length('search_path') + 1
      and substr(p.proconfig[1], strpos(p.proconfig[1], '=') + 1)
        in ('', '""'),
      false
    ) empty_search_path,
    case when p.oid is null then null else format('%I.%I(%s)', n.nspname,
      p.proname, pg_catalog.pg_get_function_identity_arguments(p.oid)) end
      actual_identity,
    coalesce(array(select pg_catalog.format_type(x.value, null)
      from unnest(coalesce(p.proargtypes::oid[], '{}'::oid[]))
        with ordinality x(value, arg_order) order by x.arg_order),
      '{}'::text[]) actual_in_types,
    coalesce(array(select pg_catalog.format_type(x.value, null)
      from unnest(coalesce(p.proallargtypes, p.proargtypes::oid[],
        '{}'::oid[])) with ordinality x(value, arg_order)
        order by x.arg_order), '{}'::text[]) actual_all_types,
    coalesce(array(select x.value::text
      from unnest(coalesce(p.proargmodes, '{}'::"char"[]))
        with ordinality x(value, arg_order) order by x.arg_order),
      '{}'::text[]) actual_modes,
    coalesce(p.proargnames, '{}'::text[]) actual_names,
    lower(regexp_replace(coalesce(p.prosrc, ''), '[[:space:]]+', '', 'g')) body,
    (select count(*) from pg_catalog.pg_proc q
      join pg_catalog.pg_namespace qn on qn.oid = q.pronamespace
      where qn.nspname = 'public' and q.proname = e.name
        and q.prokind = 'f') same_name_count
  from e
  left join pg_catalog.pg_proc p
    on p.oid = pg_catalog.to_regprocedure(e.sig)
  left join pg_catalog.pg_namespace n on n.oid = p.pronamespace
  left join pg_catalog.pg_roles own on own.oid = p.proowner
  left join pg_catalog.pg_language l on l.oid = p.prolang
),
xa as (
  select raw.ord, a.grantor grantor_oid, a.grantee grantee_oid,
    a.privilege_type, a.is_grantable,
    case when a.grantee = 0 then 'PUBLIC'
      else coalesce(g.rolname, format('<unknown oid %s>', a.grantee)) end
      grantee_name,
    coalesce(z.rolname, '<unknown>') grantor_name,
    coalesce(g.rolsuper, false) grantee_su
  from raw cross join lateral pg_catalog.aclexplode(raw.proacl) a
  left join pg_catalog.pg_roles g on g.oid = a.grantee
  left join pg_catalog.pg_roles z on z.oid = a.grantor
),
ea as (
  select raw.ord, a.grantee, a.privilege_type
  from raw cross join lateral pg_catalog.aclexplode(
    case when raw.oid is null then '{}'::aclitem[]
      else coalesce(raw.proacl, pg_catalog.acldefault('f', raw.proowner)) end
  ) a
),
m as (
  select raw.*, r.auth, r.anon, r.service, r.current_su,
    regexp_count(body, 'errcode=''40001'',message=''staleversion''') old_count,
    regexp_count(body, 'errcode=''pt409'',message=''staleversion''') new_count,
    regexp_count(body,
      'raiseexceptionusing[^;]*errcode=''40[0-9a-z]{3}''') class40_count,
    (select count(*) from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.auth) auth_direct,
    coalesce(pg_catalog.has_function_privilege(r.auth, raw.oid, 'EXECUTE'),
      false) auth_effective,
    (select count(*) from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.service)
      service_direct,
    coalesce(pg_catalog.has_function_privilege(r.service, raw.oid, 'EXECUTE'),
      false) service_effective,
    exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.anon) anon_direct,
    coalesce(pg_catalog.has_function_privilege(r.anon, raw.oid, 'EXECUTE'),
      false) anon_effective,
    exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = 0) public_direct,
    exists(select 1 from ea where ea.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee = 0) public_effective,
    exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = raw.proowner) owner_direct,
    (select count(*) from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE') explicit_execute_count,
    (select count(*) from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid <> 0
      and grantee_oid <> raw.proowner
      and grantee_oid is distinct from r.auth
      and grantee_oid is distinct from r.service
      and grantee_oid is distinct from r.anon) unexpected_direct,
    not exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.auth
      and (is_grantable or grantor_oid <> raw.proowner)) auth_grant_exact,
    not exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = r.service
      and (is_grantable or grantor_oid <> raw.proowner)) service_grant_exact,
    not exists(select 1 from xa where xa.ord = raw.ord
      and privilege_type = 'EXECUTE' and grantee_oid = raw.proowner
      and (is_grantable or grantor_oid <> raw.proowner)) owner_grant_exact,
    coalesce((select jsonb_agg(jsonb_build_object(
      'grantee', xa.grantee_name,
      'classification', case when xa.grantee_oid = 0 then 'PUBLIC'
        when xa.grantee_oid = raw.proowner then 'owner'
        when xa.grantee_oid = r.auth then 'authenticated client'
        when xa.grantee_oid = r.service then 'trusted service role'
        when xa.grantee_oid = r.anon then 'anon client'
        when xa.grantee_su then 'superuser role' else 'other role' end,
      'privilege', xa.privilege_type, 'grantor', xa.grantor_name,
      'grantable', xa.is_grantable)
      order by xa.grantee_name, xa.privilege_type, xa.grantor_name)
      from xa where xa.ord = raw.ord), '[]'::jsonb) explicit_acl,
    coalesce(pg_catalog.pg_has_role(current_user, raw.owner_name, 'USAGE')
      and pg_catalog.has_schema_privilege(current_user, 'public', 'CREATE')
      and pg_catalog.has_language_privilege(current_user, raw.lanname, 'USAGE'),
      false) can_replace
  from raw cross join r
),
c as (
  select m.*, cfg.old_n, cfg.new_n, cfg.class40_n,
    coalesce(
      oid is not null and nspname = 'public' and proname = name
      and prokind = 'f' and oid = pg_catalog.to_regprocedure(sig)
      and same_name_count = 1 and actual_names = arg_names
      and actual_modes = arg_modes and actual_in_types = in_types
      and actual_all_types = all_types and pronargdefaults = 0
      and proargdefaults is null and prorettype = 'record'::regtype
      and proretset and lanname = 'plpgsql' and provolatile = 'v'
      and proparallel = 'u' and not proisstrict and prosecdef
      and not proleakproof and empty_search_path
      and owner_name = 'postgres' and old_count = cfg.old_n
      and new_count = cfg.new_n and class40_count = cfg.class40_n
      and auth is not null and anon is not null and service is not null
      and auth_direct = 1 and auth_effective and auth_grant_exact
      and service_direct = 1 and service_effective and service_grant_exact
      and owner_direct and owner_grant_exact and explicit_execute_count = 3
      and not anon_direct
      and not anon_effective and not public_direct and not public_effective
      and unexpected_direct = 0 and can_replace,
      false) ok
  from m cross join cfg
),
a as (
  select count(*)::integer active_count
  from pg_catalog.pg_stat_activity s
  where s.pid <> pg_catalog.pg_backend_pid()
    and s.backend_type = 'client backend' and s.state = 'active'
    and s.application_name ilike 'PostgREST%'
    and coalesce(s.query, '') ~* '(save_user_food|archive_user_food)'
),
o as (
  select coalesce((select count(*) = 2 and bool_and(ok) from c), false)
      and a.active_count = 0 ok, a.active_count
  from a
),
rows as (
  select 1 check_no, 'DECISION'::text category, 'OVERALL DECISION'::text check_name,
    case when o.ok then cfg.good else cfg.bad end status,
    jsonb_build_object('function_rows_expected', 2,
      'function_rows_passing', (select count(*) from c where ok),
      'active_matching_postgrest_calls', o.active_count)::text detail,
    true blocking
  from o cross join cfg
  union all
  select ord + 1, 'FUNCTION', sig,
    case when not ok then 'FAIL'
      when owner_direct or owner_su or current_su then 'INFO' else 'PASS' end,
    jsonb_build_object(
      'blocking_checks_passed', ok, 'function_exists', oid is not null,
      'actual_identity_signature', actual_identity,
      'schema_exact', nspname = 'public', 'name_exact', proname = name,
      'same_name_function_count', same_name_count,
      'no_overload', same_name_count = 1,
      'argument_names_exact', actual_names = arg_names,
      'argument_modes_exact', actual_modes = arg_modes,
      'input_types_exact', actual_in_types = in_types,
      'input_and_table_output_types_exact', actual_all_types = all_types,
      'zero_defaults', pronargdefaults = 0 and proargdefaults is null,
      'returns_record', prorettype = 'record'::regtype,
      'returns_set', proretset, 'language_plpgsql', lanname = 'plpgsql',
      'volatile', provolatile = 'v', 'parallel_unsafe', proparallel = 'u',
      'not_strict', not proisstrict, 'security_definer', prosecdef,
      'not_leakproof', not proleakproof,
      'config_exact_empty_search_path', empty_search_path,
      'actual_proconfig', to_jsonb(proconfig),
      'proconfig_setting_count', coalesce(cardinality(proconfig), 0),
      'owner', owner_name, 'owner_is_superuser', owner_su,
      'old_stale_count', old_count, 'expected_old_stale_count', old_n,
      'pt409_stale_count', new_count, 'expected_pt409_stale_count', new_n,
      'class40_raise_count', class40_count,
      'expected_class40_raise_count', class40_n,
      'proacl_state', case when proacl is null then 'NULL/default' else 'explicit' end,
      'explicit_acl', explicit_acl,
      'authenticated_explicit_execute', auth_direct = 1,
      'authenticated_effective_execute', auth_effective,
      'authenticated_grant_owner_granted_not_grantable', auth_grant_exact,
      'service_role_explicit_execute', service_direct = 1,
      'service_role_effective_execute', service_effective,
      'service_role_grant_owner_granted_not_grantable', service_grant_exact,
      'anon_explicit_execute', anon_direct,
      'anon_effective_execute', anon_effective,
      'public_explicit_execute', public_direct,
      'public_effective_execute', public_effective,
      'owner_explicit_execute', owner_direct,
      'owner_grant_owner_granted_not_grantable', owner_grant_exact,
      'explicit_execute_acl_count', explicit_execute_count,
      'unexpected_explicit_execute_count', unexpected_direct,
      'current_sql_editor_role', current_user,
      'current_role_is_superuser', current_su,
      'current_role_can_create_or_replace', can_replace)::text,
    true
  from c
  union all
  select 4, 'ACTIVITY', 'ACTIVE FOOD RPC BACKENDS',
    case when active_count = 0 then 'PASS' else 'FAIL' end,
    jsonb_build_object('active_matching_postgrest_calls', active_count)::text,
    true
  from a
)
select check_no, category, check_name, status, detail, blocking
from rows order by check_no;
```

Postflight must return exactly the same four ordered rows. Overall must be
`VERIFIED`; function rows may be `PASS` or the documented owner/admin `INFO`;
activity must be `PASS` with zero. `Success. No rows returned` is not a pass.
Every `WARN`, `FAIL`, missing/extra row, or overall result other than `VERIFIED`
was a blocking result before runtime resume.

## Completed runtime and cleanup scope

Runtime and cleanup completed successfully within the approved scope. Local
evidence is retained outside the main repository. The preserved sequential and
concurrency registries are referred to generically as
`<approved-sequential-run-id>` and `<approved-concurrency-run-id>`; their exact
identifiers, contents, generated observation SQL, and cleanup SQL must not be
added to this repository.

- Sequential executable cases 1-35 PASS. Case 16 returned the expected
  `PT409`/HTTP 409 once, with no retry storm or failed-mutation receipt.
- Cases 36-37 remain DEFERRED, not PASS. Catalog ranking requires approved
  deterministic catalog fixtures; recent-log ranking requires an approved log
  mutation or fixture route.
- Concurrency cases 38-42 PASS within the approved fresh registry scope. The
  preserved partial concurrency evidence remains separate outside this
  repository.
- Case 43 cleanup was VERIFIED. All 49 runtime artifacts were removed, and the
  post-cleanup verification passed 17/17 checks.
- The two test auth users and profiles were intentionally preserved. No active
  food RPC backend remains.
- 4B2b remains unapplied and absent. Reapplying 4B1, original 4B2a, or the
  corrective migration remains prohibited.
