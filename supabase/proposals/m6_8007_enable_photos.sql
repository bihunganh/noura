-- NOURA M6 Android DEV, single approved project only. Not an automatic migration.
-- External preflight by the operator: verify project noura-dev, active Edge
-- noura-progress-photo-read active with verify_jwt. C11 records v4, Supabase now reports v12.
-- Both files and the deployed bundle match. Last update 2026-12-12T03:42:17.161Z precedes C10/C11.
-- 2f45c4b5e3fa7ba3942842e725ee57704a6168a2eaa84a159b2f9fd1b5f84d53.
-- Confirm no read-origin changes since the retained C10/C11 witnesses. Do not
-- run this transaction when continuity is uncertain. Review policy expressions.
-- C10_RUNTIME_20261212 receipt read_isolation and C11 runtime matrix prove the
-- original retirement. Restore only the exact prior attestation timestamp from
-- the C11 receipt's g6-open.json, SHA256
-- 52f0270ff8884a08793c4b8aec85890b569ff61e0940e0e1152c359b2aa3ed88.
-- No new attestation, no grants, no legacy switch or photo/object/intent access.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='12s';
DO $guard$
DECLARE
  floor_at constant timestamptz := '2026-12-12T04:57:45.115720Z';
  recorded_at constant timestamptz := '2026-12-12T09:57:13.153944Z';
  changed integer;
BEGIN
  PERFORM 1 FROM noura_media_private.runtime_config WHERE singleton FOR SHARE;
  PERFORM 1 FROM noura_progress_private.sdk_photo_runtime WHERE singleton FOR UPDATE;
  IF (SELECT count(*) FROM noura_media_private.runtime_config) <> 1
    OR NOT EXISTS (SELECT 1 FROM noura_media_private.runtime_config WHERE singleton AND NOT enabled)
    OR (SELECT count(*) FROM noura_progress_private.sdk_photo_runtime) <> 1
    OR NOT EXISTS (SELECT 1 FROM noura_progress_private.sdk_photo_runtime
        WHERE singleton AND NOT enabled AND edge_read_not_before=floor_at
          AND edge_read_attested_at IS NULL)
    OR recorded_at < floor_at OR recorded_at > clock_timestamp()
    OR md5(pg_get_functiondef('noura_progress_private.sdk_photo_allowed(text,boolean)'::regprocedure))
       IS DISTINCT FROM '246d2acb888fcef764b88dc1348c0e8c'
  THEN RAISE EXCEPTION 'M6 private photo closed baseline mismatch'; END IF;

  IF EXISTS (
    WITH expected(routine,digest,client_exec) AS (VALUES
      ('noura_progress_api.owner', '07fd190765a9bd680e8326353c29acac',false),
      ('noura_progress_private.sdk_photo_actor', '409d8c1ae5664ef093ae53c5996f9e02',false),
      ('noura_progress_private.sdk_photo_allowed', '8c84e008a3b16bad8f8c38cd267f767b',true),
      ('noura_progress_private.sdk_photo_storage_barrier', '8ead6e9d08ea5346f1d35db9e0d86caa',false),
      ('noura_progress_private.sdk_photo_storage_published', '476c516ce946ccaff240dd0a36062129',false),
      ('noura_progress_api.sdk_photo_reserve', '3f7b899c1ceb3d32fbdad5c30d19cce1',true),
      ('noura_progress_api.sdk_photo_begin', 'e3c3fd4f42fa2b741dbbff815ad78fe0',true),
      ('noura_progress_api.sdk_photo_inspect', '55fb2041580c9cc1f91682d3602962c8',true),
      ('noura_progress_api.sdk_photo_delete', '0b8b10a6ac4c37551c6c37af10c639e4',true),
      ('noura_progress_api.edge_photo_inspect', 'c0aae49a7cf2fb979bd3eec27ed63df1',true)
    )
    SELECT 1 FROM expected e LEFT JOIN pg_proc p ON p.oid=to_regproc(e.routine)
    WHERE p.oid IS NULL OR md5(p.prosrc) IS DISTINCT FROM e.digest
       OR p.prosecdef IS DISTINCT FROM (e.routine <> 'noura_progress_api.owner')
       OR NOT coalesce('search_path=""'=ANY(p.proconfig),false)
       OR has_function_privilege('anon',p.oid,'EXECUTE')
       OR has_function_privilege('authenticated',p.oid,'EXECUTE') IS DISTINCT FROM e.client_exec
  ) THEN RAISE EXCEPTION 'M6 private photo routine or ACL drift'; END IF;

  IF NOT has_schema_privilege('authenticated','noura_progress_api','USAGE')
    OR NOT has_schema_privilege('authenticated','noura_progress_private','USAGE')
    OR NOT EXISTS (SELECT 1 FROM storage.buckets b WHERE b.id='progress-private'
        AND b.public IS FALSE AND file_size_limit=5242880
        AND allowed_mime_types=ARRAY['image/jpeg']::text[])
    OR (SELECT count(*) FROM pg_class c WHERE c.relrowsecurity AND c.oid IN
        ('storage.objects'::regclass,'storage.buckets'::regclass,
         'noura_progress_private.photos'::regclass,'noura_progress_private.sdk_photo_intents'::regclass,
         'noura_progress_private.sdk_photo_runtime'::regclass)) <> 5
    OR EXISTS (SELECT 1 FROM pg_class c CROSS JOIN (VALUES ('anon'),('authenticated')) AS who(role_name)
        WHERE c.oid IN ('noura_progress_private.photos'::regclass,
          'noura_progress_private.sdk_photo_intents'::regclass,'noura_progress_private.sdk_photo_runtime'::regclass)
          AND has_table_privilege(who.role_name::name,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE'))
    OR (SELECT count(*) FROM pg_trigger t WHERE t.tgrelid='storage.objects'::regclass AND t.tgenabled='O'
         AND ((t.tgname='noura_sdk_photo_storage_barrier' AND t.tgfoid='noura_progress_private.sdk_photo_storage_barrier()'::regprocedure)
           OR (t.tgname='noura_sdk_photo_storage_published' AND t.tgfoid='noura_progress_private.sdk_photo_storage_published()'::regprocedure))) <> 2
    OR (SELECT count(*) FROM pg_policy p WHERE
        (p.polrelid='storage.buckets'::regclass AND p.polname='noura_media_bucket_deny_v01' AND NOT p.polpermissive)
        OR (p.polrelid='storage.objects'::regclass
          AND ((p.polname='noura_media_objects_deny_v01' AND NOT p.polpermissive AND p.polcmd='*')
            OR (p.polpermissive AND p.polroles=ARRAY['authenticated'::regrole::oid]
              AND ((p.polname='noura_sdk_photo_insert' AND p.polcmd='a')
                OR (p.polname='noura_sdk_photo_select' AND p.polcmd='r')
                OR (p.polname='noura_sdk_photo_delete' AND p.polcmd='d'))))
          AND concat(pg_get_expr(p.polqual,p.polrelid),pg_get_expr(p.polwithcheck,p.polrelid)) LIKE '%sdk_photo_allowed%')) <> 5
  THEN RAISE EXCEPTION 'M6 private photo storage baseline mismatch'; END IF;

  UPDATE noura_progress_private.sdk_photo_runtime
     SET enabled=true, edge_read_attested_at=recorded_at
   WHERE singleton AND NOT enabled AND edge_read_attested_at IS NULL AND edge_read_not_before=floor_at;
  GET DIAGNOSTICS changed = ROW_COUNT;
  IF changed <> 1 OR NOT EXISTS (SELECT 1 FROM noura_progress_private.sdk_photo_runtime
       WHERE singleton AND enabled AND edge_read_not_before=floor_at AND edge_read_attested_at=recorded_at)
     OR EXISTS (SELECT 1 FROM noura_media_private.runtime_config WHERE enabled)
  THEN RAISE EXCEPTION 'M6 private photo postcondition failed'; END IF;
END;$guard$;
SELECT enabled AS sdk,edge_read_not_before,edge_read_attested_at,
       (SELECT enabled FROM noura_media_private.runtime_config WHERE singleton) AS legacy
  FROM noura_progress_private.sdk_photo_runtime WHERE singleton;
COMMIT;
