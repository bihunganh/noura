-- READ ONLY metadata survey, not an apply or permission test.
-- Confirm Dashboard target independently: noura-dev / wuhxwgbhioooibquvbrt.
-- No user rows, JWTs, secrets, function bodies, preview tokens or receipts output.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '15s';

SELECT current_database() AS database_name, current_user AS database_role,
       current_setting('server_version') AS postgres_version;

SELECT to_regclass('public.profiles') IS NOT NULL AS profiles_exists,
       to_regprocedure('auth.uid()') IS NOT NULL AS auth_uid_exists,
       to_regprocedure('pg_catalog.gen_random_uuid()') IS NOT NULL AS builtin_uuid_exists,
       to_regclass('supabase_migrations.schema_migrations') IS NOT NULL AS migration_history_exists;

SELECT n.nspname AS schema_name, c.relname AS object_name, c.relkind, c.relrowsecurity
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE (n.nspname = 'public' AND (c.relname LIKE 'workout\_%' ESCAPE '\' OR
       c.relname IN ('profiles','nutrition_profiles','nutrition_targets','catalog_foods',
         'catalog_food_aliases','catalog_food_portions','user_foods','user_food_aliases',
         'user_food_portions','food_log_entries','food_mutation_receipts')))
   OR n.nspname = 'noura_workout_private'
ORDER BY n.nspname,c.relname;

SELECT nspname AS existing_workout_schema FROM pg_catalog.pg_namespace
WHERE nspname = 'noura_workout_private';

SELECT table_schema,table_name,column_name,data_type,udt_name,is_nullable
FROM information_schema.columns
WHERE (table_schema = 'public' AND table_name = 'profiles' AND column_name = 'id')
   OR (table_schema = 'supabase_migrations' AND table_name = 'schema_migrations')
ORDER BY table_schema,table_name,ordinal_position;

SELECT schemaname,tablename,policyname,roles,cmd,
       md5(coalesce(qual,'') || '|' || coalesce(with_check,'')) AS policy_definition_md5
FROM pg_catalog.pg_policies
WHERE schemaname = 'noura_workout_private' OR
      (schemaname = 'public' AND (tablename LIKE 'workout\_%' ESCAPE '\' OR
        tablename IN ('profiles','food_log_entries','food_mutation_receipts')))
ORDER BY schemaname,tablename,policyname;

SELECT r.rolname,n.nspname,c.relname,
       has_table_privilege(r.oid,c.oid,'SELECT') AS can_select,
       has_table_privilege(r.oid,c.oid,'INSERT') AS can_insert,
       has_table_privilege(r.oid,c.oid,'UPDATE') AS can_update,
       has_table_privilege(r.oid,c.oid,'DELETE') AS can_delete
FROM pg_catalog.pg_roles r CROSS JOIN pg_catalog.pg_class c
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE r.rolname IN ('anon','authenticated') AND c.relkind IN ('r','p')
  AND ((n.nspname = 'public' AND (c.relname LIKE 'workout\_%' ESCAPE '\' OR
       c.relname IN ('profiles','food_log_entries','food_mutation_receipts')))
       OR n.nspname = 'noura_workout_private')
ORDER BY r.rolname,n.nspname,c.relname;

SELECT n.nspname,p.proname,pg_catalog.pg_get_function_identity_arguments(p.oid) AS arguments,
       p.prosecdef,p.proconfig,md5(pg_catalog.pg_get_functiondef(p.oid)) AS definition_md5
FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
WHERE p.prokind = 'f' AND ((n.nspname = 'public' AND p.proname LIKE 'workout\_%' ESCAPE '\')
   OR n.nspname = 'noura_workout_private')
ORDER BY n.nspname,p.proname,arguments;

SELECT extname,extversion FROM pg_catalog.pg_extension
WHERE extname IN ('pgcrypto','uuid-ossp');
SELECT name FROM pg_catalog.pg_timezone_names WHERE name IN ('Asia/Ho_Chi_Minh','Etc/UTC');
ROLLBACK;
