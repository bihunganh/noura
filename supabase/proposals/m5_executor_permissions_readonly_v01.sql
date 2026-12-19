-- NOURA M5. Proposed DEV metadata check, not a migration.
-- Approval for this exact file is required. One observer call. No role change.
-- The candidate is looked up by name, never supplied by the client or inferred
-- from the connection. Catalog evidence cannot prove the future DDL identity.
begin read only;
set local statement_timeout = '5s';
set local lock_timeout = '1s';
set local search_path = pg_catalog;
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
left join pg_catalog.pg_proc w on w.oid = t.writer_fn;
rollback;
