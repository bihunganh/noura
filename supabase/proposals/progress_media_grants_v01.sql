-- OFFLINE PROPOSAL ONLY. Not a migration/apply instruction; no Storage objects.
-- Service-only delegated Auth principal is verified by the gateway, then every
-- operation rechecks live DB eligibility after locks. Runtime starts DISABLED.
BEGIN;
DO $g$ BEGIN
 IF current_user<>'postgres' OR to_regnamespace('noura_media_private') IS NOT NULL
 OR to_regnamespace('noura_media_api') IS NOT NULL
 OR to_regclass('noura_progress_private.photos') IS NULL
 OR to_regclass('auth.users') IS NULL OR to_regclass('auth.sessions') IS NULL THEN
  RAISE EXCEPTION 'Media proposal prerequisites unavailable';
 END IF;
END;$g$;
CREATE SCHEMA noura_media_private AUTHORIZATION postgres;
CREATE SCHEMA noura_media_api AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA noura_media_private,noura_media_api FROM PUBLIC,anon,authenticated,service_role;
CREATE TABLE noura_media_private.runtime_config (
 singleton boolean PRIMARY KEY CHECK(singleton), enabled boolean NOT NULL DEFAULT false
);
INSERT INTO noura_media_private.runtime_config VALUES(true,false);
CREATE TABLE noura_media_private.normalizer_builds (
 build_sha256 text PRIMARY KEY CHECK(build_sha256~'^[0-9a-f]{64}$'),
 policy_version text NOT NULL CHECK(policy_version='noura-photo-proposal-v01'),
 enabled boolean NOT NULL DEFAULT false
);
CREATE TABLE noura_media_private.normalized_artifacts (
 photo_id uuid NOT NULL, owner_id uuid NOT NULL, photo_version integer NOT NULL CHECK(photo_version>0),
 stored_bytes integer NOT NULL CHECK(stored_bytes BETWEEN 4 AND 5242880),
 width integer NOT NULL CHECK(width BETWEEN 1 AND 2048), height integer NOT NULL CHECK(height BETWEEN 1 AND 2048),
 content_sha256 text NOT NULL CHECK(content_sha256~'^[0-9a-f]{64}$'),
 normalization_version text NOT NULL CHECK(normalization_version='noura-jpeg-stripped-v1'),
 normalizer_build_sha256 text NOT NULL REFERENCES noura_media_private.normalizer_builds(build_sha256),
 policy_version text NOT NULL CHECK(policy_version='noura-photo-proposal-v01'),
 completed_at timestamptz NOT NULL,
 PRIMARY KEY(photo_id,photo_version),
 FOREIGN KEY(owner_id,photo_id) REFERENCES noura_progress_private.photos(owner_id,id) ON DELETE RESTRICT
);
CREATE TABLE noura_media_private.read_grants (
 id uuid PRIMARY KEY, owner_id uuid NOT NULL, session_id uuid NOT NULL,
 photo_id uuid NOT NULL, photo_version integer NOT NULL CHECK(photo_version>0),
 proof_sha256 text NOT NULL CHECK(proof_sha256~'^[0-9a-f]{64}$'), mint_nonce uuid NOT NULL,
 issued_at timestamptz NOT NULL, expires_at timestamptz NOT NULL, revoked_at timestamptz,
 FOREIGN KEY(photo_id,photo_version) REFERENCES noura_media_private.normalized_artifacts(photo_id,photo_version),
 CHECK(expires_at>issued_at AND expires_at<=issued_at+interval '60 seconds')
);
CREATE INDEX media_grants_owner_session_idx ON noura_media_private.read_grants(owner_id,session_id,expires_at);
ALTER TABLE noura_media_private.runtime_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_media_private.normalizer_builds ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_media_private.normalized_artifacts ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_media_private.read_grants ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA noura_media_private FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION noura_media_private.require_service() RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
BEGIN
 IF current_setting('role',true) IS DISTINCT FROM 'service_role'
 THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 PERFORM 1 FROM noura_media_private.runtime_config WHERE singleton AND enabled FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable'; END IF;
END;$f$;
CREATE FUNCTION noura_media_private.actor_current(u uuid,s uuid,e bigint) RETURNS boolean
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT u IS NOT NULL AND s IS NOT NULL AND e BETWEEN 1 AND 253402300799
 AND e>extract(epoch FROM clock_timestamp())
 AND EXISTS(SELECT 1 FROM auth.users WHERE id=u AND is_anonymous IS NOT TRUE AND deleted_at IS NULL
   AND (banned_until IS NULL OR banned_until<=clock_timestamp()))
 AND EXISTS(SELECT 1 FROM auth.sessions WHERE id=s AND user_id=u AND (not_after IS NULL OR not_after>clock_timestamp()))
 AND EXISTS(SELECT 1 FROM public.profiles WHERE id=u AND onboarding_completed_at IS NOT NULL
   AND char_length(regexp_replace(nickname,'^[[:space:]]+|[[:space:]]+$','','g')) BETWEEN 2 AND 24);$f$;
CREATE FUNCTION noura_media_private.lock_actor(u uuid,s uuid,e bigint) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
BEGIN
 IF u IS NULL OR s IS NULL OR e IS NULL OR e NOT BETWEEN 1 AND 253402300799 THEN RETURN false; END IF;
 PERFORM 1 FROM auth.users WHERE id=u FOR SHARE;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM auth.sessions WHERE id=s AND user_id=u FOR SHARE;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM public.profiles WHERE id=u FOR SHARE;
 RETURN FOUND AND noura_media_private.actor_current(u,s,e);
END;$f$;

-- The privileged helpers are necessary to read private Auth/photo tables without
-- granting service-role direct table DML. They are NOT public/user APIs. No
-- caller-supplied owner is trusted without service-role ACL + live delegated checks.
CREATE FUNCTION noura_media_private.authorize_read(
 p_owner uuid,p_session uuid,p_jwt_exp bigint,p_photo uuid,p_version integer,
 p_grant uuid,p_proof_sha256 text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE; a noura_media_private.normalized_artifacts%ROWTYPE;
 g noura_media_private.read_grants%ROWTYPE; until_at timestamptz; session_until timestamptz;
 ms bigint; ttl bigint; stamp timestamptz;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_photo IS NULL OR p_grant IS NULL OR p_version IS NULL OR p_request_nonce IS NULL
 OR p_proof_sha256 IS NULL OR p_proof_sha256!~'^[0-9a-f]{64}$'
 OR NOT noura_media_private.lock_actor(p_owner,p_session,p_jwt_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR SHARE;
 IF NOT FOUND OR p.version<>p_version OR p.state<>'ready' THEN RETURN NULL; END IF;
 SELECT * INTO a FROM noura_media_private.normalized_artifacts WHERE photo_id=p_photo AND photo_version=p_version AND owner_id=p_owner FOR SHARE;
 IF NOT FOUND OR a.stored_bytes<>p.stored_bytes OR a.width<>p.pixel_width OR a.height<>p.pixel_height
 OR a.content_sha256<>p.content_sha256 THEN RETURN NULL; END IF;
 PERFORM 1 FROM noura_media_private.normalizer_builds WHERE build_sha256=a.normalizer_build_sha256
   AND policy_version=a.policy_version AND enabled FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO g FROM noura_media_private.read_grants WHERE id=p_grant FOR SHARE;
 IF NOT FOUND OR g.owner_id<>p_owner OR g.session_id<>p_session OR g.photo_id<>p_photo
 OR g.photo_version<>p_version OR g.proof_sha256<>p_proof_sha256 OR g.revoked_at IS NOT NULL THEN RETURN NULL; END IF;
 -- All waits have finished. Row locks prevent committed delete/logout/profile
 -- changes until transaction end; time predicates MUST be evaluated again here.
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_jwt_exp) THEN RETURN NULL; END IF;
 SELECT not_after INTO session_until FROM auth.sessions WHERE id=p_session AND user_id=p_owner;
 stamp:=clock_timestamp();
 until_at:=least(g.expires_at,to_timestamp(p_jwt_exp::double precision),coalesce(session_until,'infinity'::timestamptz));
 ms:=floor(extract(epoch FROM (until_at-stamp))*1000)::bigint;
 ttl:=floor(extract(epoch FROM (g.expires_at-g.issued_at))*1000)::bigint;
 IF ms<=0 OR ttl<=0 OR ttl>60000 OR ms>ttl THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('kind','NOURA_MEDIA_READ_AUTHORIZATION_V1','ownerId',p_owner,'sessionId',p_session,
  'photoId',p_photo,'version',p_version,'grantId',p_grant,'requestNonce',p_request_nonce,
  'userEligible',true,'sessionCurrent',true,'profileEligible',true,'photoState','ready',
  'ttlMs',ttl,'remainingMs',ms,'proofSha256',g.proof_sha256,'objectKey',p.object_key,
  'normalizationVersion',a.normalization_version,'storedBytes',a.stored_bytes,'width',a.width,'height',a.height,'contentSha256',a.content_sha256);
END;$f$;

CREATE FUNCTION noura_media_private.mint_grant(
 p_owner uuid,p_session uuid,p_jwt_exp bigint,p_photo uuid,p_version integer,
 p_grant uuid,p_proof_sha256 text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE; g noura_media_private.read_grants%ROWTYPE;
 stamp timestamptz; deadline timestamptz; session_until timestamptz;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_photo IS NULL OR p_grant IS NULL OR p_version IS NULL OR p_request_nonce IS NULL
 OR p_proof_sha256 IS NULL OR p_proof_sha256!~'^[0-9a-f]{64}$'
 OR NOT noura_media_private.lock_actor(p_owner,p_session,p_jwt_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR SHARE;
 IF NOT FOUND OR p.version<>p_version OR p.state<>'ready' THEN RETURN NULL; END IF;
 PERFORM 1 FROM noura_media_private.normalized_artifacts a JOIN noura_media_private.normalizer_builds b
 ON b.build_sha256=a.normalizer_build_sha256 AND b.enabled AND b.policy_version=a.policy_version
 WHERE a.owner_id=p_owner AND a.photo_id=p_photo AND a.photo_version=p_version
 AND a.stored_bytes=p.stored_bytes AND a.width=p.pixel_width AND a.height=p.pixel_height AND a.content_sha256=p.content_sha256 FOR SHARE OF a,b;
 IF NOT FOUND OR NOT noura_media_private.actor_current(p_owner,p_session,p_jwt_exp) THEN RETURN NULL; END IF;
 SELECT not_after INTO session_until FROM auth.sessions WHERE id=p_session AND user_id=p_owner;
 stamp:=clock_timestamp();deadline:=least(stamp+interval '60 seconds',to_timestamp(p_jwt_exp::double precision),coalesce(session_until,'infinity'::timestamptz));
 IF deadline<=stamp THEN RETURN NULL; END IF;
 INSERT INTO noura_media_private.read_grants(id,owner_id,session_id,photo_id,photo_version,proof_sha256,mint_nonce,issued_at,expires_at)
 VALUES(p_grant,p_owner,p_session,p_photo,p_version,p_proof_sha256,p_request_nonce,stamp,deadline)
 ON CONFLICT(id) DO NOTHING;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_jwt_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 SELECT * INTO g FROM noura_media_private.read_grants WHERE id=p_grant FOR SHARE;
 IF g.owner_id<>p_owner OR g.session_id<>p_session OR g.photo_id<>p_photo OR g.photo_version<>p_version
 OR g.proof_sha256<>p_proof_sha256 OR g.mint_nonce<>p_request_nonce THEN RETURN NULL; END IF;
 -- Repeating identical mint IDs never extends the original deadline.
 RETURN noura_media_private.authorize_read(p_owner,p_session,p_jwt_exp,p_photo,p_version,p_grant,p_proof_sha256,p_request_nonce);
END;$f$;

CREATE FUNCTION noura_media_private.publish_artifact(
 p_owner uuid,p_session uuid,p_jwt_exp bigint,p_photo uuid,p_expected_version integer,
 p_stored_bytes integer,p_width integer,p_height integer,p_sha256 text,p_normalizer_build text,p_policy text) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE; a noura_media_private.normalized_artifacts%ROWTYPE;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_photo IS NULL OR p_expected_version IS NULL OR p_expected_version NOT BETWEEN 1 AND 2147483646
 OR p_stored_bytes IS NULL OR p_stored_bytes NOT BETWEEN 4 AND 5242880
 OR p_width IS NULL OR p_width NOT BETWEEN 1 AND 2048 OR p_height IS NULL OR p_height NOT BETWEEN 1 AND 2048
 OR p_sha256 IS NULL OR p_sha256!~'^[0-9a-f]{64}$' OR p_normalizer_build IS NULL
 OR p_policy IS DISTINCT FROM 'noura-photo-proposal-v01'
 OR NOT noura_media_private.lock_actor(p_owner,p_session,p_jwt_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 PERFORM 1 FROM noura_media_private.normalizer_builds WHERE build_sha256=p_normalizer_build AND policy_version=p_policy AND enabled FOR SHARE;
 IF NOT FOUND OR NOT noura_media_private.actor_current(p_owner,p_session,p_jwt_exp) THEN RETURN NULL; END IF;
 IF p.state='ready' AND p.version=p_expected_version+1 THEN
  SELECT * INTO a FROM noura_media_private.normalized_artifacts WHERE photo_id=p_photo AND photo_version=p.version AND owner_id=p_owner FOR SHARE;
  IF NOT FOUND OR a.content_sha256<>p_sha256 OR a.stored_bytes<>p_stored_bytes OR a.width<>p_width OR a.height<>p_height
  OR a.normalizer_build_sha256<>p_normalizer_build OR a.policy_version<>p_policy
  OR p.content_sha256<>p_sha256 OR p.stored_bytes<>p_stored_bytes OR p.pixel_width<>p_width OR p.pixel_height<>p_height THEN RETURN NULL; END IF;
 ELSIF p.state='processing' AND p.version=p_expected_version THEN
  UPDATE noura_progress_private.photos SET state='ready',version=version+1,stored_bytes=p_stored_bytes,
   pixel_width=p_width,pixel_height=p_height,content_sha256=p_sha256,updated_at=clock_timestamp() WHERE id=p_photo;
  INSERT INTO noura_media_private.normalized_artifacts(photo_id,owner_id,photo_version,stored_bytes,width,height,content_sha256,normalization_version,normalizer_build_sha256,policy_version,completed_at)
  VALUES(p_photo,p_owner,p_expected_version+1,p_stored_bytes,p_width,p_height,p_sha256,'noura-jpeg-stripped-v1',p_normalizer_build,p_policy,clock_timestamp());
 ELSE RETURN NULL; END IF;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_jwt_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 RETURN jsonb_build_object('photo_id',p_photo,'version',p_expected_version+1,'state','ready','content_sha256',p_sha256);
END;$f$;

CREATE FUNCTION noura_media_api.authorize_progress_media_read_v01(p_owner uuid,p_session uuid,p_jwt_exp bigint,p_photo uuid,p_version integer,p_grant uuid,p_proof_sha256 text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.authorize_read(p_owner,p_session,p_jwt_exp,p_photo,p_version,p_grant,p_proof_sha256,p_request_nonce);$f$;
CREATE FUNCTION noura_media_api.mint_progress_media_grant_v01(p_owner uuid,p_session uuid,p_jwt_exp bigint,p_photo uuid,p_version integer,p_grant uuid,p_proof_sha256 text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.mint_grant(p_owner,p_session,p_jwt_exp,p_photo,p_version,p_grant,p_proof_sha256,p_request_nonce);$f$;
CREATE FUNCTION noura_media_api.publish_progress_media_artifact_v01(p_owner uuid,p_session uuid,p_jwt_exp bigint,p_photo uuid,p_expected_version integer,p_stored_bytes integer,p_width integer,p_height integer,p_sha256 text,p_normalizer_build text,p_policy text) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.publish_artifact(p_owner,p_session,p_jwt_exp,p_photo,p_expected_version,p_stored_bytes,p_width,p_height,p_sha256,p_normalizer_build,p_policy);$f$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA noura_media_private,noura_media_api FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA noura_media_private,noura_media_api TO service_role;
GRANT EXECUTE ON FUNCTION noura_media_private.authorize_read(uuid,uuid,bigint,uuid,integer,uuid,text,uuid),
 noura_media_private.mint_grant(uuid,uuid,bigint,uuid,integer,uuid,text,uuid),
 noura_media_private.publish_artifact(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text) TO service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA noura_media_api TO service_role;
COMMIT;
