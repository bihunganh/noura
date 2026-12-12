-- Additive offline proposal, OUTSIDE D1. No runtime enabling or Storage change.
BEGIN;
SET LOCAL search_path='';
CREATE FUNCTION noura_media_private.lookup_photo_upload(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_upload_jobs%ROWTYPE;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR SHARE;
 IF NOT FOUND OR p.state NOT IN ('processing','ready') THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo AND owner_id=p_owner FOR SHARE;
 IF NOT FOUND OR j.intent_id IS NULL OR j.absence_verified_at IS NOT NULL
 OR p.version<>(j.intent_version+(CASE WHEN p.state='ready' THEN 1 ELSE 0 END)) THEN RETURN NULL; END IF;
 PERFORM 1 FROM noura_media_private.normalizer_builds WHERE build_sha256=j.normalizer_build_sha256 AND policy_version=j.policy_version AND enabled FOR SHARE;
 IF NOT FOUND OR NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 -- Exact committed intent only. No insert/update, new claim, lease renewal,
 -- quota release, signed URL, client key or object bytes in this lookup.
 RETURN jsonb_build_object('kind','NOURA_PHOTO_UPLOAD_LOOKUP_V1','owner_id',p_owner,'photo_id',p_photo,
  'state',p.state,'version',p.version,'intent_version',j.intent_version,
  'normalization_version','noura-jpeg-stripped-v1','policy_version',j.policy_version,
  'normalizer_build_sha256',j.normalizer_build_sha256,'content_sha256',j.content_sha256,
  'stored_bytes',j.stored_bytes,'width',j.width,'height',j.height);
END;$f$;
CREATE FUNCTION noura_media_api.lookup_progress_photo_upload(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT noura_media_private.lookup_photo_upload(p_owner,p_session,p_exp,p_photo);$f$;
REVOKE ALL ON FUNCTION noura_media_private.lookup_photo_upload(uuid,uuid,bigint,uuid),
 noura_media_api.lookup_progress_photo_upload(uuid,uuid,bigint,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION noura_media_private.lookup_photo_upload(uuid,uuid,bigint,uuid),
 noura_media_api.lookup_progress_photo_upload(uuid,uuid,bigint,uuid) TO service_role;
COMMIT;
