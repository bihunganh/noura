-- READ-ONLY CATALOG ORACLE. No application/Auth row or image reads.
-- Execute with search_path='' for stable deparsed definitions. Not a migration.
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
);
