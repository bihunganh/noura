-- NEW READ-ONLY D2 projection; no application/Auth bodies or writes.
WITH previous_audit AS MATERIALIZED (
-- OFFLINE proposal: observer identity is not a migration-executor claim.
WITH read_audit AS MATERIALIZED (
-- READ-ONLY D1v3 combined audit/capability. Old sources immutable.
WITH audit_record AS MATERIALIZED (
-- READ-ONLY D1 audit; fixed catalog and count queries only. No DDL or Storage DML.
WITH settings AS MATERIALIZED (SELECT set_config('search_path','',true)),
defs AS MATERIALIZED (SELECT q.* FROM settings CROSS JOIN LATERAL (
SELECT jsonb_build_object(
 'deny', (SELECT coalesce(jsonb_agg(jsonb_build_object(
   'table', c.relname, 'name', p.polname, 'permissive', p.polpermissive,
   'command', p.polcmd,
   'roles', (SELECT jsonb_agg(r.rolname ORDER BY r.rolname) FROM pg_roles r WHERE r.oid=ANY(p.polroles)),
   'using', pg_get_expr(p.polqual,p.polrelid), 'check', pg_get_expr(p.polwithcheck,p.polrelid)
  ) ORDER BY c.relname,p.polname),'[]'::jsonb)
  FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid
  WHERE c.relnamespace=to_regnamespace('storage')
  AND p.polname IN ('noura_media_objects_deny_v01','noura_media_bucket_deny_v01')),
 'media', jsonb_build_object(
  'schemas', (SELECT coalesce(jsonb_agg(jsonb_build_object('name',n.nspname,
   'owner',pg_get_userbyid(n.nspowner),'acl',n.nspacl::text) ORDER BY n.nspname),'[]'::jsonb)
   FROM pg_namespace n WHERE n.nspname IN ('noura_media_api','noura_media_private')),
  'relations', (SELECT coalesce(jsonb_agg(jsonb_build_object(
   'name',c.relname,'kind',c.relkind,'owner',pg_get_userbyid(c.relowner),
   'rls',c.relrowsecurity,'force',c.relforcerowsecurity,'acl',c.relacl::text,
   'columns',(SELECT coalesce(jsonb_agg(jsonb_build_object('name',a.attname,
    'type',format_type(a.atttypid,a.atttypmod),'notnull',a.attnotnull,
    'default',pg_get_expr(ad.adbin,ad.adrelid)) ORDER BY a.attnum),'[]'::jsonb)
    FROM pg_attribute a LEFT JOIN pg_attrdef ad ON ad.adrelid=a.attrelid AND ad.adnum=a.attnum
    WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped),
   'constraints',(SELECT coalesce(jsonb_agg(pg_get_constraintdef(co.oid,true) ORDER BY co.conname),'[]'::jsonb)
    FROM pg_constraint co WHERE co.conrelid=c.oid),
   'index',CASE WHEN c.relkind='i' THEN pg_get_indexdef(c.oid) ELSE NULL END
  ) ORDER BY c.relname),'[]'::jsonb) FROM pg_class c
   WHERE c.relnamespace=to_regnamespace('noura_media_private')),
  'functions', (SELECT coalesce(jsonb_agg(jsonb_build_object('schema',n.nspname,
   'name',p.proname,'args',pg_get_function_identity_arguments(p.oid),
   'owner',pg_get_userbyid(p.proowner),'acl',p.proacl::text,
   'definition',pg_get_functiondef(p.oid)) ORDER BY n.nspname,p.proname,
    pg_get_function_identity_arguments(p.oid)),'[]'::jsonb)
   FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname IN ('noura_media_api','noura_media_private'))
 ),
 'storage_rls', (SELECT count(*)=2 AND bool_and(c.relrowsecurity)
  FROM pg_class c WHERE c.oid IN (to_regclass('storage.objects'),to_regclass('storage.buckets'))),
 'policy_owner_ok', (SELECT count(*)=2 AND bool_and(
  (SELECT rolsuper FROM pg_roles WHERE rolname=current_user) OR pg_has_role(current_user,c.relowner,'USAGE'))
  FROM pg_class c WHERE c.oid IN (to_regclass('storage.objects'),to_regclass('storage.buckets'))),
 'client_role_graph_safe', (SELECT count(*)=2 AND bool_and(NOT r.rolsuper AND NOT r.rolbypassrls
  AND NOT pg_has_role(r.oid,'service_role','MEMBER')
  AND NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.oid IN
   (to_regclass('storage.objects'),to_regclass('storage.buckets')) AND pg_has_role(r.oid,c.relowner,'MEMBER')))
  FROM pg_roles r WHERE r.rolname IN ('anon','authenticated'))
)
) AS q(value))

SELECT jsonb_build_object(
 'observed_at',clock_timestamp(), 'current_user',current_user,
 'd1',(SELECT value FROM defs),
 'api_relations',(SELECT coalesce(jsonb_agg(relname ORDER BY relname),'[]'::jsonb) FROM pg_class WHERE relnamespace=to_regnamespace('noura_media_api')),
 'buckets',(SELECT coalesce(jsonb_agg(to_jsonb(b)-'owner'-'owner_id' ORDER BY b.id),'[]'::jsonb) FROM storage.buckets b),
 'object_counts',(SELECT coalesce(jsonb_object_agg(bucket_id,n),'{}'::jsonb) FROM (SELECT bucket_id,count(*) AS n FROM storage.objects GROUP BY bucket_id) s),
 'bucket_columns',(SELECT jsonb_agg(attname ORDER BY attname) FROM pg_attribute WHERE attrelid='storage.buckets'::regclass AND attnum>0 AND NOT attisdropped),
 'role_graph',(SELECT coalesce(jsonb_agg(jsonb_build_object('member',m.rolname,'role',r.rolname,'inherit',a.inherit_option,'set',a.set_option) ORDER BY m.rolname,r.rolname),'[]'::jsonb) FROM pg_auth_members a JOIN pg_roles m ON m.oid=a.member JOIN pg_roles r ON r.oid=a.roleid),
 'roles',(SELECT jsonb_agg(jsonb_build_object('name',rolname,'super',rolsuper,'bypass',rolbypassrls,'inherit',rolinherit) ORDER BY rolname) FROM pg_roles),
 'policies',(SELECT coalesce(jsonb_agg(jsonb_build_object('table',c.relname,'name',p.polname,'permissive',p.polpermissive,'command',p.polcmd,'roles',p.polroles::text,'using',pg_get_expr(p.polqual,p.polrelid),'check',pg_get_expr(p.polwithcheck,p.polrelid)) ORDER BY c.relname,p.polname),'[]'::jsonb) FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid WHERE c.relnamespace='storage'::regnamespace),
 'default_acl',(SELECT coalesce(jsonb_agg(jsonb_build_object('role',pg_get_userbyid(d.defaclrole),'schema',coalesce(n.nspname,''),'type',d.defaclobjtype,'acl',d.defaclacl::text) ORDER BY pg_get_userbyid(d.defaclrole),n.nspname,d.defaclobjtype),'[]'::jsonb) FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace),
 'api_overrides',(SELECT coalesce(jsonb_agg(jsonb_build_object('role',coalesce(r.rolname,''),'database',coalesce(db.datname,''),'setting',setting) ORDER BY r.rolname,db.datname,setting),'[]'::jsonb) FROM pg_db_role_setting s LEFT JOIN pg_roles r ON r.oid=s.setrole LEFT JOIN pg_database db ON db.oid=s.setdatabase CROSS JOIN LATERAL unnest(s.setconfig) AS setting WHERE setting LIKE 'pgrst.db_schemas=%' OR setting LIKE 'pgrst.db_extra_search_path=%' OR setting LIKE 'pgrst.db_pre_config=%'),
 'functions',(SELECT coalesce(jsonb_agg(jsonb_build_object('schema',n.nspname,'signature',p.oid::regprocedure::text,'owner',pg_get_userbyid(p.proowner),'definer',p.prosecdef,'language',l.lanname,'config',p.proconfig,'acl',p.proacl::text,'definition',pg_get_functiondef(p.oid),'clients',(SELECT jsonb_agg(r.rolname ORDER BY r.rolname) FROM pg_roles r WHERE r.rolname IN ('anon','authenticated') AND has_schema_privilege(r.oid,n.oid,'USAGE') AND has_function_privilege(r.oid,p.oid,'EXECUTE'))) ORDER BY n.nspname,p.oid::regprocedure::text),'[]'::jsonb) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_language l ON l.oid=p.prolang WHERE p.prokind IN ('f','p','w') AND n.nspname NOT IN ('pg_catalog','information_schema') AND n.nspname NOT LIKE 'pg_toast%' AND n.nspname NOT LIKE 'pg_temp%'),
 'views',(SELECT coalesce(jsonb_agg(jsonb_build_object('schema',n.nspname,'name',c.relname,'kind',c.relkind,'owner',pg_get_userbyid(c.relowner),'options',c.reloptions,'definition',pg_get_viewdef(c.oid,true),'clients',(SELECT jsonb_agg(r.rolname ORDER BY r.rolname) FROM pg_roles r WHERE r.rolname IN ('anon','authenticated') AND has_schema_privilege(r.oid,n.oid,'USAGE') AND has_table_privilege(r.oid,c.oid,'SELECT'))) ORDER BY n.nspname,c.relname),'[]'::jsonb) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE c.relkind IN ('v','m') AND n.nspname NOT IN ('pg_catalog','information_schema') AND n.nspname NOT LIKE 'pg_%'),
 'triggers',(SELECT coalesce(jsonb_agg(jsonb_build_object('schema',n.nspname,'table',c.relname,'name',t.tgname,'enabled',t.tgenabled,'function',t.tgfoid::regprocedure::text,'definition',pg_get_triggerdef(t.oid,true)) ORDER BY n.nspname,c.relname,t.tgname),'[]'::jsonb) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE NOT t.tgisinternal AND n.nspname NOT IN ('pg_catalog','information_schema') AND n.nspname NOT LIKE 'pg_%'),
 'event_triggers',(SELECT coalesce(jsonb_agg(jsonb_build_object('name',evtname,'event',evtevent,'owner',pg_get_userbyid(evtowner),'function',evtfoid::regprocedure::text,'enabled',evtenabled,'tags',evttags) ORDER BY evtname),'[]'::jsonb) FROM pg_event_trigger),
 'runtime_rows',CASE WHEN to_regclass('noura_media_private.runtime_config') IS NULL THEN NULL ELSE ((xpath('/table/row/v/text()',query_to_xml('SELECT count(*) AS v FROM noura_media_private.runtime_config',true,false,'')))[1]::text)::bigint END,
 'enabled_rows',CASE WHEN to_regclass('noura_media_private.runtime_config') IS NULL THEN NULL ELSE ((xpath('/table/row/v/text()',query_to_xml('SELECT count(*) AS v FROM noura_media_private.runtime_config WHERE enabled',true,false,'')))[1]::text)::bigint END,
 'build_rows',CASE WHEN to_regclass('noura_media_private.normalizer_builds') IS NULL THEN NULL ELSE ((xpath('/table/row/v/text()',query_to_xml('SELECT count(*) AS v FROM noura_media_private.normalizer_builds',true,false,'')))[1]::text)::bigint END,
 'artifact_rows',CASE WHEN to_regclass('noura_media_private.normalized_artifacts') IS NULL THEN NULL ELSE ((xpath('/table/row/v/text()',query_to_xml('SELECT count(*) AS v FROM noura_media_private.normalized_artifacts',true,false,'')))[1]::text)::bigint END,
 'grant_rows',CASE WHEN to_regclass('noura_media_private.read_grants') IS NULL THEN NULL ELSE ((xpath('/table/row/v/text()',query_to_xml('SELECT count(*) AS v FROM noura_media_private.read_grants',true,false,'')))[1]::text)::bigint END
) AS d1_audit
), capability_record AS MATERIALIZED (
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
) AS d1_owner_capability
) SELECT pg_catalog.jsonb_build_object('d1_audit',a.d1_audit,'d1_owner_capability',c.d1_owner_capability) AS d1_preflight_observation FROM audit_record a CROSS JOIN capability_record c
) SELECT pg_catalog.jsonb_build_object('kind','D1_READONLY_AUDIT_V01',
 'observer',pg_catalog.jsonb_build_object(
 'current_user',current_user,'session_user',session_user,
 'transaction_read_only',pg_catalog.current_setting('transaction_read_only')::boolean,
 'read_all_data_member',pg_catalog.pg_has_role(current_user,'pg_read_all_data','USAGE'),
 'role',(SELECT pg_catalog.jsonb_build_object('name',rolname,'super',rolsuper,
 'bypass',rolbypassrls,'inherit',rolinherit) FROM pg_catalog.pg_roles WHERE rolname=current_user)),
 'audit',a.d1_preflight_observation,
 'catalog_executor',pg_catalog.jsonb_build_object('identity_source','PG_CATALOG_NOT_SESSION',
 'name','postgres','role',(SELECT pg_catalog.jsonb_build_object('name',rolname,
 'super',rolsuper,'bypass',rolbypassrls,'inherit',rolinherit)
 FROM pg_catalog.pg_roles WHERE rolname='postgres'),
 'targets',(SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
 'schema',n.nspname,'name',c.relname,'owner',pg_catalog.pg_get_userbyid(c.relowner),
 'rls',c.relrowsecurity,'owner_usage',pg_catalog.pg_has_role('postgres',c.relowner,'USAGE'),
 'owner_member',pg_catalog.pg_has_role('postgres',c.relowner,'MEMBER')) ORDER BY c.relname),'[]'::jsonb)
 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname='storage' AND c.relname IN ('objects','buckets') AND c.relkind='r')),
 'execution_proof',false) AS d1_readonly_audit FROM read_audit a
), visibility AS (
 SELECT count(*)=7 AND bool_and(has_table_privilege(current_user,c.oid,'SELECT')
  AND ((SELECT rolsuper OR rolbypassrls FROM pg_catalog.pg_roles WHERE rolname=current_user)
    OR (NOT c.relforcerowsecurity AND pg_has_role(current_user,c.relowner,'USAGE')))) AS authoritative
 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace ns ON ns.oid=c.relnamespace
 WHERE ns.nspname='noura_media_private' AND c.relkind='r'
)
SELECT jsonb_build_object('kind','D2_READONLY_MEDIA_STATE_V01',
 'd1',a.d1_readonly_audit,'count_visibility_verified',v.authoritative,
 'function_count',(SELECT count(*) FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace ns
  ON ns.oid=p.pronamespace WHERE ns.nspname IN('noura_media_api','noura_media_private')),
 'function_body_sha256_lf',(SELECT coalesce(jsonb_object_agg(ns.nspname||'.'||p.proname,
  encode(sha256(convert_to(replace(p.prosrc,E'\r\n',E'\n'),'UTF8')),'hex')),'{}'::jsonb)
  FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace ns ON ns.oid=p.pronamespace
  WHERE ns.nspname IN('noura_media_api','noura_media_private')),
 'upload_job_rows',CASE WHEN v.authoritative THEN
  ((xpath('/table/row/n/text()',query_to_xml('SELECT count(*) AS n FROM noura_media_private.photo_upload_jobs',true,false,'')))[1]::text)::bigint ELSE NULL END,
 'writer_fence_rows',CASE WHEN v.authoritative THEN
  ((xpath('/table/row/n/text()',query_to_xml('SELECT count(*) AS n FROM noura_media_private.photo_writer_fences',true,false,'')))[1]::text)::bigint ELSE NULL END,
 'erasure_job_rows',CASE WHEN v.authoritative THEN
  ((xpath('/table/row/n/text()',query_to_xml('SELECT count(*) AS n FROM noura_media_private.photo_erasure_jobs',true,false,'')))[1]::text)::bigint ELSE NULL END
) AS d2_readonly_audit FROM previous_audit a CROSS JOIN visibility v;
