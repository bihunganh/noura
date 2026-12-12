-- OFFLINE proposal; SELECT-only, exact retained namespace; no privileged helper calls.
WITH namespace_snapshot AS MATERIALIZED (
-- READ-ONLY SDK READER exact34; no Auth sessions, secrets or unrelated row bodies.
WITH base AS (
-- READ-ONLY ADMIN METADATA for R0 pre/postflight; NO Auth-session inventory.
-- Two approved owners only. No email/nickname/body values, credentials or writes.
WITH schema_state AS (
WITH settings AS MATERIALIZED (SELECT set_config('search_path','pg_catalog',true))
SELECT jsonb_build_object(
 'observed_at',clock_timestamp(),
 'postgres_version',current_setting('server_version'),
 'extension',(SELECT jsonb_build_object('name',e.extname,'version',e.extversion,'schema',n.nspname)
   FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace WHERE extname='btree_gist'),
 'private_tables',(SELECT jsonb_agg(jsonb_build_object('name',c.relname,'rls',c.relrowsecurity,
   'anon_select',has_table_privilege('anon',c.oid,'SELECT'),
   'auth_select',has_table_privilege('authenticated',c.oid,'SELECT'),
   'auth_write',has_table_privilege('authenticated',c.oid,'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) ORDER BY c.relname)
   FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='noura_progress_private' AND c.relkind='r'),
 'private_policies',(SELECT count(*) FROM pg_policies WHERE schemaname='noura_progress_private'),
 'columns',(SELECT jsonb_agg(jsonb_build_object('table',c.relname,'column',a.attname,
   'type',format_type(a.atttypid,a.atttypmod),'not_null',a.attnotnull,
   'default',pg_get_expr(d.adbin,d.adrelid)) ORDER BY c.relname,a.attnum)
   FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid JOIN pg_namespace n ON n.oid=c.relnamespace
   LEFT JOIN pg_attrdef d ON d.adrelid=c.oid AND d.adnum=a.attnum
   WHERE n.nspname='noura_progress_private' AND c.relkind='r' AND a.attnum>0 AND NOT a.attisdropped),
 'constraints',(SELECT jsonb_agg(jsonb_build_object('table',c.relname,'name',k.conname,
   'definition',pg_get_constraintdef(k.oid,true)) ORDER BY c.relname,k.conname)
   FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='noura_progress_private'),
 'indexes',(SELECT jsonb_agg(jsonb_build_object('table',c.relname,'name',ix.relname,
   'definition',pg_get_indexdef(ix.oid)) ORDER BY c.relname,ix.relname)
   FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid JOIN pg_class ix ON ix.oid=i.indexrelid
   JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='noura_progress_private'),
 'functions',(SELECT jsonb_agg(jsonb_build_object('schema',n.nspname,'name',p.proname,
   'args',pg_get_function_identity_arguments(p.oid),'definer',p.prosecdef,'config',p.proconfig,
   'anon_execute',has_function_privilege('anon',p.oid,'EXECUTE'),
   'auth_execute',has_function_privilege('authenticated',p.oid,'EXECUTE'),
   'body_sha256_lf',encode(sha256(convert_to(replace(p.prosrc,E'\r\n',E'\n'),'UTF8')),'hex')) ORDER BY n.nspname,p.proname)
   FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='noura_progress_api'
     OR (n.nspname='public' AND p.proname IN('read_progress_context','read_progress_snapshot',
      'preview_progress_mutation','execute_progress_mutation','lookup_progress_receipt')))
) AS progress_api_metadata FROM settings
), chosen(role,owner_id) AS (VALUES
('A','618d36e7-fbef-4ae2-91f4-48f05e3e9a1e'::uuid),
('B','5effae06-c2c7-4d3a-b9fe-bec8f25ee050'::uuid))
SELECT jsonb_build_object('observed_at',clock_timestamp(),'current_user',current_user,
'server_version',current_setting('server_version'),
'schema',schema_state.progress_api_metadata,
'migrations',(SELECT jsonb_agg(jsonb_build_object('version',version,'name',name) ORDER BY version) FROM supabase_migrations.schema_migrations),
'storage_bucket_count',(SELECT count(*) FROM storage.buckets),
'accounts',(SELECT jsonb_agg(jsonb_build_object('role',c.role,'owner_id',c.owner_id,
'user_exists',u.id IS NOT NULL,'email_confirmed',u.email_confirmed_at IS NOT NULL,
'user_flags_eligible',u.id IS NOT NULL AND u.is_anonymous IS NOT TRUE AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp()),
'profile_guard_eligible',coalesce(p.id IS NOT NULL AND p.onboarding_completed_at IS NOT NULL AND char_length(regexp_replace(p.nickname,'^[[:space:]]+|[[:space:]]+$','','g')) BETWEEN 2 AND 24,false),
'progress_counts',jsonb_build_object(
'account_preferences',(SELECT count(*) FROM noura_progress_private.account_preferences WHERE owner_id=c.owner_id),
'goal_phases',(SELECT count(*) FROM noura_progress_private.goal_phases WHERE owner_id=c.owner_id),
'daily_metrics',(SELECT count(*) FROM noura_progress_private.daily_metrics WHERE owner_id=c.owner_id),
'photos',(SELECT count(*) FROM noura_progress_private.photos WHERE owner_id=c.owner_id),
'previews',(SELECT count(*) FROM noura_progress_private.previews WHERE owner_id=c.owner_id),
'mutation_receipts',(SELECT count(*) FROM noura_progress_private.mutation_receipts WHERE owner_id=c.owner_id))) ORDER BY c.role)
FROM chosen c LEFT JOIN auth.users u ON u.id=c.owner_id LEFT JOIN public.profiles p ON p.id=c.owner_id)) AS r0_runtime_metadata FROM schema_state
), wanted AS (SELECT '{"ids":["6225cace-e706-42c8-8bd5-e29dce7da4f1","0fce567a-c932-4f6e-aec3-bc3da2e00132","f19d76e0-c027-461d-9909-329b8bb94011","736f9070-50f1-42c4-80ac-59c7781d326b","684131bd-df81-48ab-8cc5-bb0f6d0fbdb2","1afd9e14-3940-4e81-9bc2-10d0b6318bb6"],"keys":["1bf4d6ef-cf03-4872-813f-3ceafc49eea4","dc3b44e4-efc8-4a9c-ad46-55f4d070f95e","f40768f2-baad-4b48-9908-27e2a4d8cf56","5c5dc0d4-abaf-4c86-a6d2-a9f6a6e6f05e","d79de78d-0790-4c16-a41a-1fb23b6a1e2c","414f2d1e-09b1-4047-af2a-3eecf1f2ba2b","c5320d42-36cc-4ab0-b6d1-04398cfe9e35","7dab4b44-e42d-4580-86b3-3f0c8782dd91","ca1c484d-8ca5-4c11-8149-a81a2b532e9f","a439edc8-2f58-4164-a673-178bc5e41f15","44027067-4f61-4e80-afab-0aa7090a21a5","0db17f76-cfb6-4e74-b871-093e97c9fa3d","7584051f-9c52-447a-930b-2759c75e950c","97a04647-5e61-4201-ad18-0761264f63bb","b6c01e41-1122-42f4-995e-db21360aa263","b12c33b3-1fab-44a6-b97a-c9fbc8fccf51","727a8ecd-cc2c-44d3-a441-957d19d1011b","a0a7f853-dd01-4fc3-915d-bc720ab4b584"],"owners":{"A":"618d36e7-fbef-4ae2-91f4-48f05e3e9a1e","B":"5effae06-c2c7-4d3a-b9fe-bec8f25ee050"}}'::jsonb AS j),
owners AS (SELECT key AS actor,value::uuid AS owner_id FROM wanted,jsonb_each_text(j->'owners')),
ids AS (SELECT jsonb_array_elements_text(j->'ids')::uuid AS id FROM wanted),
command_keys AS (SELECT jsonb_array_elements_text(j->'keys')::uuid AS key FROM wanted)
SELECT jsonb_build_object('observed_at',clock_timestamp(),'phase','post',
'base',(SELECT r0_runtime_metadata FROM base), 'namespace',jsonb_build_object(
'global_entity_hits',jsonb_build_object(
 'goal_phases',(SELECT count(*) FROM noura_progress_private.goal_phases WHERE id IN(SELECT id FROM ids)),
 'daily_metrics',(SELECT count(*) FROM noura_progress_private.daily_metrics WHERE id IN(SELECT id FROM ids)),
 'photos',(SELECT count(*) FROM noura_progress_private.photos WHERE id IN(SELECT id FROM ids))),
'preferences',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'timezone',p.timezone_iana,'version',p.version) ORDER BY o.actor),'[]')
 FROM owners o JOIN noura_progress_private.account_preferences p ON p.owner_id=o.owner_id WHERE true),
'phases',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'row',pg_catalog.jsonb_build_object('id',p.id,'owner_id',p.owner_id,
 'start_date',p.start_date,'end_date',p.end_date,'name',p.name,
 'objective',p.objective,'note',p.note,'version',p.version,
 'deleted',p.deleted_at IS NOT NULL)) ORDER BY o.actor,p.id),'[]')
 FROM owners o JOIN noura_progress_private.goal_phases p ON p.owner_id=o.owner_id WHERE true AND p.id IN(SELECT id FROM ids)),
'metrics',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'row',pg_catalog.jsonb_build_object('id',p.id,'owner_id',p.owner_id,
 'date',p.metric_date,'timezone_snapshot',p.timezone_snapshot,'version',p.version,
 'deleted',p.deleted_at IS NOT NULL,
 'weight_kg',CASE WHEN p.weight_kg IS NULL THEN NULL ELSE pg_catalog.to_char(p.weight_kg,'FM9990.00') END,
 'waist_cm',CASE WHEN p.waist_cm IS NULL THEN NULL ELSE pg_catalog.to_char(p.waist_cm,'FM9990.00') END)) ORDER BY o.actor,p.id),'[]')
 FROM owners o JOIN noura_progress_private.daily_metrics p ON p.owner_id=o.owner_id WHERE true AND p.id IN(SELECT id FROM ids)),
'previews',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'key',p.command_key,
 'envelope_sha256',encode(sha256(convert_to(p.canonical_envelope,'UTF8')),'hex'),'operation',p.operation,
 'expected_version',p.expected_version,'warnings',p.warning_set,'expired',p.expires_at<=clock_timestamp(),
 'ttl_seconds',extract(epoch FROM p.expires_at-p.issued_at)::integer) ORDER BY o.actor,p.command_key),'[]')
 FROM owners o JOIN noura_progress_private.previews p ON p.owner_id=o.owner_id WHERE p.command_key IN(SELECT key FROM command_keys)),
'receipts',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',o.actor,'key',p.command_key,
 'envelope_sha256',encode(sha256(convert_to(p.canonical_envelope,'UTF8')),'hex'),'operation',p.operation,
 'saved',CASE WHEN true THEN p.result_snapshot->'saved' ELSE NULL END) ORDER BY o.actor,p.command_key),'[]')
 FROM owners o JOIN noura_progress_private.mutation_receipts p ON p.owner_id=o.owner_id WHERE p.command_key IN(SELECT key FROM command_keys))
)) AS sdk_read_metadata,
(SELECT count(*)=2 AND bool_and(CASE id
 WHEN '618d36e7-fbef-4ae2-91f4-48f05e3e9a1e'::uuid THEN lower(email)='hunganh@example.com'
 WHEN '5effae06-c2c7-4d3a-b9fe-bec8f25ee050'::uuid THEN lower(email)='dev-b@example.test'
 ELSE false END) FROM auth.users WHERE id IN ('618d36e7-fbef-4ae2-91f4-48f05e3e9a1e','5effae06-c2c7-4d3a-b9fe-bec8f25ee050')) AS aliases_match,
(to_regnamespace('noura_media_api') IS NULL AND to_regnamespace('noura_media_private') IS NULL
 AND NOT EXISTS(SELECT 1 FROM pg_policy WHERE polname IN ('noura_media_objects_deny_v01','noura_media_bucket_deny_v01'))) AS media_absent
) SELECT pg_catalog.jsonb_build_object(
 'kind','D1_READONLY_NAMESPACE_V01','observer',pg_catalog.jsonb_build_object(
 'current_user',current_user,'session_user',session_user,
 'transaction_read_only',pg_catalog.current_setting('transaction_read_only')::boolean,
 'read_all_data_member',pg_catalog.pg_has_role(current_user,'pg_read_all_data','USAGE'),
 'role',(SELECT pg_catalog.jsonb_build_object('name',rolname,'super',rolsuper,
 'bypass',rolbypassrls,'inherit',rolinherit) FROM pg_catalog.pg_roles WHERE rolname=current_user)),
 'snapshot',pg_catalog.to_jsonb(n)) AS d1_readonly_namespace FROM namespace_snapshot n;
