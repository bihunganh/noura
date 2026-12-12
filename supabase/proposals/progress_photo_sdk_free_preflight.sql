-- Offline review artifact. Future execution needs separate DEV approval.
-- Metadata/counts only. No auth/user rows, URLs, keys, bodies or object paths.
BEGIN READ ONLY;
SET LOCAL statement_timeout='8s';
SET LOCAL lock_timeout='2s';
SET LOCAL row_security=off;
SELECT jsonb_build_object(
 'kind','NOURA_FREE_PHOTO_CATALOG_V1',
 'read_only',current_setting('transaction_read_only'),'actor',current_user,'server_version_num',current_setting('server_version_num'),
 'legacy_runtime', (SELECT jsonb_build_object('rows',count(*),'closed_singleton',count(*) FILTER(WHERE singleton IS TRUE AND enabled IS FALSE)) FROM noura_media_private.runtime_config),
 'bucket',(SELECT jsonb_build_object('private',NOT public,'limit',file_size_limit,'mime',allowed_mime_types,'versioning',to_jsonb(b)->>'versioning_status') FROM storage.buckets b WHERE id='progress-private'),
 'rls',(SELECT jsonb_agg(jsonb_build_object('schema',n.nspname,'relation',c.relname,'enabled',c.relrowsecurity,'forced',c.relforcerowsecurity,'owner',pg_get_userbyid(c.relowner)) ORDER BY n.nspname,c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE (n.nspname='storage' AND c.relname IN ('objects','buckets')) OR (n.nspname='noura_progress_private' AND c.relname IN ('photos','sdk_photo_intents','sdk_photo_runtime'))),
 'bucket_admin_guard',(SELECT jsonb_build_object('permissive',polpermissive,'command',polcmd,'using',pg_get_expr(polqual,polrelid),'check',pg_get_expr(polwithcheck,polrelid),'roles',polroles::text) FROM pg_policy WHERE polrelid='storage.buckets'::regclass AND polname='noura_media_bucket_deny_v01'),
 'target_object_policies',(SELECT jsonb_agg(jsonb_build_object('name',polname,'permissive',polpermissive,'command',polcmd,'roles',polroles::text,'using',pg_get_expr(polqual,polrelid),'check',pg_get_expr(polwithcheck,polrelid)) ORDER BY polname) FROM pg_policy WHERE polrelid='storage.objects'::regclass AND polname IN ('noura_media_objects_deny_v01','noura_sdk_photo_insert','noura_sdk_photo_select','noura_sdk_photo_delete')),
 'other_storage_policy_md5',(SELECT md5(coalesce(jsonb_agg(jsonb_build_object('relation',c.relname,'name',p.polname,'kind',p.polcmd,'roles',p.polroles::text,'permissive',p.polpermissive,'using',pg_get_expr(p.polqual,p.polrelid),'check',pg_get_expr(p.polwithcheck,p.polrelid)) ORDER BY c.relname,p.polname)::text,'[]')) FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='storage' AND NOT(c.relname='objects' AND p.polname IN ('noura_media_objects_deny_v01','noura_sdk_photo_insert','noura_sdk_photo_select','noura_sdk_photo_delete'))),
 'non_delta_progress_routine_md5',(SELECT md5(coalesce(jsonb_agg(jsonb_build_object('schema',n.nspname,'name',p.proname,'args',pg_get_function_identity_arguments(p.oid),'owner',p.proowner,'acl',p.proacl::text,'body',md5(pg_get_functiondef(p.oid))) ORDER BY n.nspname,p.proname,p.oid)::text,'[]')) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('noura_progress_private','noura_progress_api','noura_media_private','noura_media_api') AND p.proname NOT LIKE 'sdk_photo_%'),
 'required_routines',(SELECT jsonb_agg(jsonb_build_object('schema',n.nspname,'name',p.proname,'args',pg_get_function_identity_arguments(p.oid),'owner',pg_get_userbyid(p.proowner),'secdef',p.prosecdef,'body_md5',md5(pg_get_functiondef(p.oid))) ORDER BY n.nspname,p.proname) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname='storage' AND p.proname='allow_only_operation') OR (n.nspname='noura_progress_api' AND p.proname='owner')),
 'target_triggers',(SELECT jsonb_agg(jsonb_build_object('name',t.tgname,'enabled',t.tgenabled,'function_schema',n.nspname,'function',p.proname,'trigger_type',t.tgtype::int,'definition_md5',md5(pg_get_triggerdef(t.oid))) ORDER BY t.tgname) FROM pg_trigger t JOIN pg_proc p ON p.oid=t.tgfoid JOIN pg_namespace n ON n.oid=p.pronamespace WHERE t.tgrelid='storage.objects'::regclass AND NOT t.tgisinternal),
 'object_trigger_ddl_role',(SELECT jsonb_build_object('owner',pg_get_userbyid(c.relowner),'member_of_owner',pg_has_role(current_user,c.relowner,'USAGE'),'has_trigger_privilege',has_table_privilege(current_user,c.oid,'TRIGGER')) FROM pg_class c WHERE oid='storage.objects'::regclass),
 'private_client_reachability',(SELECT jsonb_agg(jsonb_build_object('name',p.proname,'args',pg_get_function_identity_arguments(p.oid),'body_md5',md5(p.prosrc),'config',p.proconfig,'secdef',p.prosecdef,'owner',pg_get_userbyid(p.proowner),'authenticated_exec',has_function_privilege('authenticated',p.oid,'EXECUTE'),'anon_exec',has_function_privilege('anon',p.oid,'EXECUTE')) ORDER BY p.proname,p.oid) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='noura_progress_private'),
 'schemas',(SELECT jsonb_agg(jsonb_build_object('name',nspname,'acl',nspacl::text) ORDER BY nspname) FROM pg_namespace WHERE nspname IN ('noura_progress_private','noura_progress_api')),
 'client_roles',(SELECT jsonb_agg(jsonb_build_object('name',rolname,'oid',oid,'super',rolsuper,'bypassrls',rolbypassrls,'member_service_role',pg_has_role(rolname,'service_role','MEMBER')) ORDER BY rolname) FROM pg_roles WHERE rolname IN ('anon','authenticated')),
 'photo_state_counts',(SELECT coalesce(jsonb_object_agg(state,n),'{}'::jsonb) FROM (SELECT state,count(*) n FROM noura_progress_private.photos GROUP BY state) q),
 'phase_rows',(SELECT count(*) FROM noura_progress_private.goal_phases),
 'metric_rows',(SELECT count(*) FROM noura_progress_private.daily_metrics),
 'target_object_count',(SELECT count(*) FROM storage.objects WHERE bucket_id='progress-private'),
 'migration_history_present',to_regclass('supabase_migrations.schema_migrations') IS NOT NULL,
 'existing_sdk_tables',(SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='noura_progress_private' AND c.relname IN ('sdk_photo_intents','sdk_photo_runtime'))

);
COMMIT;
