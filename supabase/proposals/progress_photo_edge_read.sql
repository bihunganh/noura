-- C10 reviewed transition. Run only with BOTH gates closed. No image/intent
-- mutation, policy widening, key export or Storage object writes. The owner's
-- Edge Function exception12Dec2026 authorizes the replacement read boundary.
BEGIN;
SET LOCAL lock_timeout='5s';
LOCK TABLE noura_progress_private.photos,noura_progress_private.sdk_photo_intents IN SHARE MODE;
DO $guard$ BEGIN
 IF current_user<>'postgres'
 OR md5(pg_get_functiondef('noura_progress_private.sdk_photo_allowed(text,boolean)'::regprocedure))<>'f6f8dabbe7cea6f8796dbb2ca36f3453'
 OR (SELECT count(*) FROM noura_progress_private.sdk_photo_runtime)<>1
 OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_runtime WHERE singleton AND NOT enabled)
 OR (SELECT count(*) FROM noura_media_private.runtime_config)<>1
 OR NOT EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE singleton AND NOT enabled)
 OR to_regprocedure('noura_progress_api.edge_photo_inspect(uuid)') IS NOT NULL
 THEN RAISE EXCEPTION 'Edge read closed baseline mismatch';END IF;
 PERFORM set_config('noura.edge_photos',md5((SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY id),'[]')::text FROM noura_progress_private.photos p)),true);
 PERFORM set_config('noura.edge_intents',md5((SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY photo_id),'[]')::text FROM noura_progress_private.sdk_photo_intents p)),true);
 PERFORM set_config('noura.edge_bucket_guard',(SELECT pg_get_expr(polqual,polrelid)||'|'||pg_get_expr(polwithcheck,polrelid)||'|'||polroles::text FROM pg_policy WHERE polrelid='storage.buckets'::regclass AND polname='noura_media_bucket_deny_v01'),true);
END;$guard$;
ALTER TABLE noura_progress_private.sdk_photo_runtime
 ADD COLUMN edge_read_not_before timestamptz NOT NULL DEFAULT 'infinity',
 ADD COLUMN edge_read_attested_at timestamptz,
 ADD CONSTRAINT edge_read_attestation CHECK(edge_read_attested_at IS NULL OR
   (isfinite(edge_read_attested_at) AND isfinite(edge_read_not_before) AND edge_read_attested_at>=edge_read_not_before));
-- Dashboard read-only proof: noura-dev Access token expiry=3600seconds. This
-- floor is a minimum retirement interval, NOT proof of CDN eviction. A later
-- canonical route denial witness must be recorded before attestation/opening.
UPDATE noura_progress_private.sdk_photo_runtime
 SET edge_read_not_before=clock_timestamp()+interval '3660seconds' WHERE singleton;
CREATE OR REPLACE FUNCTION noura_progress_private.sdk_photo_allowed(path text, writing boolean)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE u uuid;p noura_progress_private.photos%ROWTYPE;
BEGIN
 u:=noura_progress_private.sdk_photo_actor();
 SELECT * INTO p FROM noura_progress_private.photos WHERE owner_id=u AND object_key=path;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents i WHERE i.photo_id=p.id AND i.owner_id=u) THEN RETURN false; END IF;
 IF writing THEN RETURN storage.allow_only_operation('object.upload') AND p.state='uploading'
  AND EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents WHERE photo_id=p.id AND dispatched AND NOT writer_settled AND delete_command IS NULL); END IF;
 -- Metadata-info remains owner/session/ready bound for Storage protocol
 -- compatibility. Byte GET, sign/list/copy/move never get a user SELECT allow.
 RETURN (storage.allow_only_operation('object.get_authenticated_info') AND p.state='ready')
     OR (storage.allow_only_operation('object.delete_many') AND p.state='delete_pending');
EXCEPTION WHEN insufficient_privilege OR invalid_text_representation THEN RETURN false;
END;$function$;
CREATE FUNCTION noura_progress_api.edge_photo_inspect(p_photo uuid) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $function$
DECLARE u uuid:=noura_progress_private.sdk_photo_actor();r jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_runtime WHERE singleton AND enabled
   AND isfinite(edge_read_not_before) AND clock_timestamp()>=edge_read_not_before
   AND edge_read_attested_at IS NOT NULL AND edge_read_attested_at>=edge_read_not_before)
 THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private photo unavailable';END IF;
 r:=noura_progress_api.sdk_photo_inspect(p_photo);
 IF r IS NULL OR r->>'owner_id' IS DISTINCT FROM u::text OR r->>'photo_id' IS DISTINCT FROM p_photo::text
 OR r->>'state' IS DISTINCT FROM 'ready' OR r->>'version' IS DISTINCT FROM '3'
 OR r->'object_verified' IS DISTINCT FROM 'true'::jsonb OR r->'writer_settled' IS DISTINCT FROM 'true'::jsonb
 OR r->'delete_command' IS DISTINCT FROM 'null'::jsonb
 THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private photo unavailable';END IF;
 RETURN r;
END;$function$;
REVOKE ALL ON FUNCTION noura_progress_api.edge_photo_inspect(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION noura_progress_api.edge_photo_inspect(uuid) TO authenticated;
DO $post$ BEGIN
 IF current_setting('noura.edge_photos') IS DISTINCT FROM md5((SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY id),'[]')::text FROM noura_progress_private.photos p))
 OR current_setting('noura.edge_intents') IS DISTINCT FROM md5((SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY photo_id),'[]')::text FROM noura_progress_private.sdk_photo_intents p))
 OR current_setting('noura.edge_bucket_guard') IS DISTINCT FROM (SELECT pg_get_expr(polqual,polrelid)||'|'||pg_get_expr(polwithcheck,polrelid)||'|'||polroles::text FROM pg_policy WHERE polrelid='storage.buckets'::regclass AND polname='noura_media_bucket_deny_v01')
 OR EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_runtime WHERE enabled OR edge_read_attested_at IS NOT NULL)
 OR EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE enabled)
 THEN RAISE EXCEPTION 'Edge read data/closed gate postguard mismatch';END IF;
END;$post$;
COMMIT;
