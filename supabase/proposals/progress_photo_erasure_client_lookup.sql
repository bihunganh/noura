-- OFFLINE CANDIDATE ONLY, not in a historical D1 manifest.
-- Requires the unchanged erasure candidate and DISABLED media runtime.
-- No schema exposure/runtime enablement or Storage call. Read-only status.
BEGIN;
SET LOCAL search_path='';
DO $g$ BEGIN
 IF current_user<>'postgres' OR to_regclass('noura_media_private.photo_erasure_jobs') IS NULL
 OR EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE enabled) THEN
  RAISE EXCEPTION 'Client lookup requires erasure prerequisites and disabled runtime';
 END IF;
END;$g$;
CREATE FUNCTION noura_media_api.lookup_progress_photo_erasure_for_actor(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,p_command uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE result jsonb;done boolean;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_command IS NULL OR p_expected_version IS NULL
 OR p_expected_version NOT BETWEEN 1 AND 2147483645 THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 result:=noura_media_private.lock_photo_erasure(p_owner,p_photo,p_command);
 IF result IS NULL OR (result->>'tombstone_version')::int<>p_expected_version+1
 OR NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 -- Existing helper validates both completed journal proof AND upload absence
 -- stamp before returning deleted. state='deleted' alone never proves absence.
 done:=result->>'state'='deleted';
 RETURN jsonb_build_object('kind','NOURA_PHOTO_ERASURE_LOOKUP_V1','owner_id',p_owner,
  'photo_id',p_photo,'command_id',p_command,'expected_version',p_expected_version,
  'version',(result->>'version')::int,'state',result->>'state','absence_verified',done);
END;$f$;
REVOKE ALL ON FUNCTION noura_media_api.lookup_progress_photo_erasure_for_actor(uuid,uuid,bigint,uuid,integer,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION noura_media_api.lookup_progress_photo_erasure_for_actor(uuid,uuid,bigint,uuid,integer,uuid)
 TO service_role;
COMMIT;
