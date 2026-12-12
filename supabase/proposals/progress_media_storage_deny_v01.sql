-- OFFLINE CANDIDATE ONLY. Not applied. Must pass future isolated runtime review.
-- Add only two restrictive policies; never mutate managed Storage records.
-- Apply BEFORE creating the new empty progress-private bucket. No client allow.
BEGIN;
DO $guard$
BEGIN
 IF current_user <> 'postgres'
 OR to_regclass('storage.objects') IS NULL
 OR to_regclass('storage.buckets') IS NULL THEN
  RAISE EXCEPTION 'Storage prerequisites unavailable';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_class WHERE oid='storage.objects'::regclass AND relrowsecurity)
 OR NOT EXISTS (SELECT 1 FROM pg_class WHERE oid='storage.buckets'::regclass AND relrowsecurity)
 OR EXISTS (SELECT 1 FROM pg_roles WHERE rolname IN ('anon','authenticated') AND (rolsuper OR rolbypassrls))
 OR (SELECT count(*) FROM pg_roles WHERE rolname IN ('anon','authenticated')) <> 2
 OR pg_has_role('anon','service_role','MEMBER')
 OR pg_has_role('authenticated','service_role','MEMBER') THEN
  RAISE EXCEPTION 'Storage role or RLS prerequisite failed';
 END IF;
 IF EXISTS (SELECT 1 FROM storage.buckets WHERE id='progress-private' OR name='progress-private')
 OR EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id='progress-private')
 OR EXISTS (SELECT 1 FROM pg_policy WHERE polrelid IN ('storage.objects'::regclass,'storage.buckets'::regclass)
  AND polname IN ('noura_media_objects_deny_v01','noura_media_bucket_deny_v01')) THEN
  RAISE EXCEPTION 'Storage target collision; reconcile without retry';
 END IF;
 -- CREATE POLICY also requires table ownership/membership. Do not change
 -- ownership, elevate roles or disable RLS to make this candidate pass.
END;
$guard$;
CREATE POLICY noura_media_objects_deny_v01 ON storage.objects
 AS RESTRICTIVE FOR ALL TO anon, authenticated
 USING (bucket_id IS DISTINCT FROM 'progress-private')
 WITH CHECK (bucket_id IS DISTINCT FROM 'progress-private');
CREATE POLICY noura_media_bucket_deny_v01 ON storage.buckets
 AS RESTRICTIVE FOR ALL TO anon, authenticated
 USING (id IS DISTINCT FROM 'progress-private')
 WITH CHECK (id IS DISTINCT FROM 'progress-private');
COMMIT;
