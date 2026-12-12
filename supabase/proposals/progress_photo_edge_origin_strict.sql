-- Tighten the C10 Edge cutover: no client SELECT for ANY ready-object Storage
-- operation, including info. Metadata comes only from the session-checked RPC.
-- Both gates must be closed; no photo/intent/object mutation or paid cache purge.
BEGIN;
SET LOCAL lock_timeout='5s';
LOCK TABLE noura_progress_private.photos,noura_progress_private.sdk_photo_intents IN SHARE MODE;
DO $guard$ BEGIN
 IF current_user<>'postgres'
 OR md5(pg_get_functiondef('noura_progress_private.sdk_photo_allowed(text,boolean)'::regprocedure))<>'13dae089bbba72c24566027483317eba'
 OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_runtime WHERE singleton AND NOT enabled AND edge_read_attested_at IS NULL)
 OR NOT EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE singleton AND NOT enabled)
 THEN RAISE EXCEPTION 'Strict Edge origin closed baseline mismatch';END IF;
 PERFORM set_config('noura.strict_photos',md5((SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY id),'[]')::text FROM noura_progress_private.photos p)),true);
 PERFORM set_config('noura.strict_intents',md5((SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY photo_id),'[]')::text FROM noura_progress_private.sdk_photo_intents p)),true);
END;$guard$;
CREATE OR REPLACE FUNCTION noura_progress_private.sdk_photo_allowed(path text, writing boolean)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE u uuid;p noura_progress_private.photos%ROWTYPE;
BEGIN
 u:=noura_progress_private.sdk_photo_actor();
 SELECT * INTO p FROM noura_progress_private.photos WHERE owner_id=u AND object_key=path;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents i WHERE i.photo_id=p.id AND i.owner_id=u) THEN RETURN false; END IF;
 IF writing THEN RETURN storage.allow_only_operation('object.upload') AND p.state='uploading'
  AND EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_intents WHERE photo_id=p.id AND dispatched AND NOT writer_settled AND delete_command IS NULL); END IF;
 -- Do not give a ready row SELECT even for info: hosted authenticated GET can
 -- use that metadata access before returning cached bytes. Edge uses its strict
 -- user RPC witness and server-only Storage credential, never client info.
 RETURN storage.allow_only_operation('object.delete_many') AND p.state='delete_pending';
EXCEPTION WHEN insufficient_privilege OR invalid_text_representation THEN RETURN false;
END;$function$;
-- Retire the fresh read authorization observed during C10's failed open-gate
-- test. Time alone is not cache eviction; repeat actual canonical witnesses.
UPDATE noura_progress_private.sdk_photo_runtime
 SET edge_read_not_before=clock_timestamp()+interval '3660seconds',edge_read_attested_at=NULL WHERE singleton;
DO $post$ BEGIN
 IF current_setting('noura.strict_photos') IS DISTINCT FROM md5((SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY id),'[]')::text FROM noura_progress_private.photos p))
 OR current_setting('noura.strict_intents') IS DISTINCT FROM md5((SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY photo_id),'[]')::text FROM noura_progress_private.sdk_photo_intents p))
 OR EXISTS(SELECT 1 FROM noura_progress_private.sdk_photo_runtime WHERE enabled OR edge_read_attested_at IS NOT NULL)
 OR EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE enabled)
 THEN RAISE EXCEPTION 'Strict Edge origin postguard mismatch';END IF;
END;$post$;
COMMIT;
