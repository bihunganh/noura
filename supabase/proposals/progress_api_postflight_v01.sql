-- READ-ONLY inventory. No RPC/user records, secrets or confirmation material.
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
) AS progress_api_metadata FROM settings;
