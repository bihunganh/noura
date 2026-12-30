-- READ ONLY role separation, not an executor attestation or permission grant.
-- No credentials, Auth rows, data mutation, SET ROLE or privileged helper calls.
BEGIN READ ONLY;
SET LOCAL statement_timeout='8s';
SET LOCAL row_security=off;
SELECT jsonb_build_object(
 'kind','NOURA_FREE_EXECUTOR_INSPECTION_V1',
 'observer',jsonb_build_object('current_user',current_user,'session_user',session_user,
   'read_only',current_setting('transaction_read_only'),
   'read_all_data_member',pg_has_role(current_user,'pg_read_all_data','USAGE'),
   'role',(SELECT jsonb_build_object('name',rolname,'super',rolsuper,'bypassrls',rolbypassrls,'inherit',rolinherit) FROM pg_roles WHERE rolname=current_user)),
 'executor_catalog',jsonb_build_object('identity_source','PG_CATALOG_NOT_SESSION','name','postgres',
   'role',(SELECT jsonb_build_object('name',rolname,'super',rolsuper,'bypassrls',rolbypassrls,'inherit',rolinherit) FROM pg_roles WHERE rolname='postgres'),
   'schemas',(SELECT jsonb_agg(jsonb_build_object('name',nspname,'usage',has_schema_privilege('postgres',oid,'USAGE'),'create',has_schema_privilege('postgres',oid,'CREATE')) ORDER BY nspname) FROM pg_namespace WHERE nspname IN ('noura_progress_private','noura_progress_api')),
   'tables',(SELECT jsonb_agg(jsonb_build_object('name',c.relname,'owner',pg_get_userbyid(c.relowner),'owner_usage',pg_has_role('postgres',c.relowner,'USAGE'),'trigger_privilege',has_table_privilege('postgres',c.oid,'TRIGGER')) ORDER BY c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='storage' AND c.relname IN ('objects','buckets'))),
 'private_client_table_grants',(SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='noura_progress_private' AND c.relkind IN ('r','p','v','m','f') AND (has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'))),
 'execution_proven',false,'elevation_performed',false
);
COMMIT;
