-- PROPOSED READ-ONLY discovery. NOT authorized/executed against DEV.
-- No user/session rows, passwords, DDL probes, setting changes or file access.
WITH targets AS (
 SELECT c.oid,n.nspname AS schema,c.relname AS name,c.relowner,
        c.relrowsecurity AS rls,c.relforcerowsecurity AS force_rls
 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname='storage' AND c.relname IN ('objects','buckets') AND c.relkind='r'
), selected_settings AS (
 SELECT name,setting,context,source,pending_restart
 FROM pg_catalog.pg_settings WHERE name IN
 ('shared_preload_libraries','session_preload_libraries','local_preload_libraries',
  'supautils.version','supautils.policy_grants')
)
SELECT pg_catalog.jsonb_build_object(
 'observed_at',pg_catalog.clock_timestamp(),'current_user',current_user,
 'session_user',session_user,'database',pg_catalog.current_database(),
 'server_version',pg_catalog.current_setting('server_version'),
 'role',(SELECT pg_catalog.jsonb_build_object('name',rolname,'super',rolsuper,
  'bypass',rolbypassrls,'inherit',rolinherit) FROM pg_catalog.pg_roles WHERE rolname=current_user),
 'settings',(SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(s) ORDER BY s.name),'[]'::jsonb) FROM selected_settings s),
 'policy_grants',pg_catalog.current_setting('supautils.policy_grants',true),
 'supautils_version',pg_catalog.current_setting('supautils.version',true),
 'targets',(SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
  'schema',t.schema,'name',t.name,'owner',pg_catalog.pg_get_userbyid(t.relowner),
  'rls',t.rls,'force_rls',t.force_rls,
  'owner_usage',pg_catalog.pg_has_role(current_user,t.relowner,'USAGE'),
  'owner_member',pg_catalog.pg_has_role(current_user,t.relowner,'MEMBER'),
  'client_owner_membership',(SELECT coalesce(pg_catalog.jsonb_agg(r.rolname ORDER BY r.rolname),'[]'::jsonb)
    FROM pg_catalog.pg_roles r WHERE r.rolname IN ('anon','authenticated')
    AND (r.rolsuper OR r.rolbypassrls OR pg_catalog.pg_has_role(r.oid,t.relowner,'MEMBER')))
 ) ORDER BY t.name),'[]'::jsonb) FROM targets t)
) AS d1_owner_capability;
