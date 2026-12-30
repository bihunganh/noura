-- NEW OFFLINE D2 PROPOSAL. NOT APPLIED. Historical sources unchanged.
BEGIN;
SET LOCAL search_path='';
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
SELECT pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('noura-media-dev-d2',0));
-- OFFLINE PROPOSED EXECUTOR GUARD; NOT EXECUTED OR DB-VERIFIED.
DO $noura_executor_guard_v01$
BEGIN
 IF current_user <> 'postgres' OR pg_catalog.current_setting('transaction_read_only')::boolean THEN
  RAISE EXCEPTION 'NOURA migration executor/read-only mismatch';
 END IF;
 IF (SELECT count(*) FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
     WHERE n.nspname='storage' AND c.relname IN ('objects','buckets') AND c.relkind='r' AND c.relrowsecurity) <> 2 THEN
  RAISE EXCEPTION 'NOURA migration storage RLS unavailable';
 END IF;
 IF (SELECT count(*) FROM pg_catalog.pg_roles WHERE rolname IN ('anon','authenticated')) <> 2
 OR EXISTS (SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolname IN ('anon','authenticated')
     AND (r.rolsuper OR r.rolbypassrls OR pg_catalog.pg_has_role(r.oid,'service_role','MEMBER')
       OR EXISTS(SELECT 1 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
         WHERE n.nspname='storage' AND c.relname IN ('objects','buckets')
         AND pg_catalog.pg_has_role(r.oid,c.relowner,'MEMBER')))) THEN
  RAISE EXCEPTION 'NOURA migration client-role graph unsafe';
 END IF;
 -- Does NOT claim ownership/supautils execution permission. PostgreSQL must
 -- enforce actual privileges on each original DDL statement, within its transaction.
END;
$noura_executor_guard_v01$;

-- SOURCE supabase/proposals/progress_media_storage_deny_v01.sql SHA256 564fb71f79514acccf60f336141e57a7ec5a793eb3ff81b95aafe9e87a970397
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

-- SOURCE supabase/proposals/progress_media_grants_v01.sql SHA256 2ca3990cdc6865249e19e931c6a2901ebdf1bd3a299839eff908ffba0311855a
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

-- SOURCE supabase/proposals/progress_photo_upload_intents.sql SHA256 22349092cb64310a1e53feaa2bde6ce33fc96356f3c06569636badf8aa2f6865
SET LOCAL search_path='';

CREATE TABLE noura_media_private.photo_upload_jobs (
 photo_id uuid PRIMARY KEY,
 owner_id uuid NOT NULL,
 preference_version integer NOT NULL CHECK(preference_version>0),
 reserved_at timestamptz NOT NULL,
 reservation_expires_at timestamptz NOT NULL,
 intent_id uuid UNIQUE,
 intent_version integer,
 content_sha256 text,
 stored_bytes integer,
 width integer,
 height integer,
 normalizer_build_sha256 text REFERENCES noura_media_private.normalizer_builds(build_sha256),
 policy_version text,
 dispatched_at timestamptz,
 -- Future physical-absence verifier only; not populated or inferred by expiry.
 absence_verified_at timestamptz,
 FOREIGN KEY(owner_id,photo_id) REFERENCES noura_progress_private.photos(owner_id,id) ON DELETE RESTRICT,
 CHECK(reservation_expires_at=reserved_at+interval '15 minutes'),
 CHECK((intent_id IS NULL AND intent_version IS NULL AND content_sha256 IS NULL
  AND stored_bytes IS NULL AND width IS NULL AND height IS NULL
  AND normalizer_build_sha256 IS NULL AND policy_version IS NULL AND dispatched_at IS NULL)
 OR (intent_id IS NOT NULL AND intent_version IS NOT NULL AND intent_version BETWEEN 1 AND 2147483646
  AND content_sha256 IS NOT NULL AND content_sha256~'^[0-9a-f]{64}$'
  AND stored_bytes IS NOT NULL AND stored_bytes BETWEEN 4 AND 5242880
  AND width IS NOT NULL AND width BETWEEN 1 AND 2048 AND height IS NOT NULL AND height BETWEEN 1 AND 2048
  AND normalizer_build_sha256 IS NOT NULL AND policy_version IS NOT NULL
  AND policy_version='noura-photo-proposal-v01' AND dispatched_at IS NOT NULL))
);
CREATE INDEX photo_upload_jobs_owner_idx ON noura_media_private.photo_upload_jobs(owner_id,photo_id);
ALTER TABLE noura_media_private.photo_upload_jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON noura_media_private.photo_upload_jobs FROM PUBLIC,anon,authenticated,service_role;

-- These service-only helpers extend the existing narrowly delegated actor guard.
-- Order: runtime -> owner advisory -> live actor -> preferences/photo/job/build.
-- Owner serialization prevents competing reservations from exceeding PH02 quota.
CREATE FUNCTION noura_media_private.reserve_photo_upload(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_day date,p_timezone text,p_preference integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE pref noura_progress_private.account_preferences%ROWTYPE;
 p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_upload_jobs%ROWTYPE;
 stamp timestamptz;used bigint;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_day IS NULL OR p_timezone IS NULL OR p_preference IS NULL
 OR p_day NOT BETWEEN date '1900-01-01' AND date '2100-12-31' THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 SELECT * INTO pref FROM noura_progress_private.account_preferences WHERE owner_id=p_owner FOR SHARE;
 IF NOT FOUND OR pref.timezone_iana<>p_timezone OR pref.version<>p_preference
 OR NOT EXISTS(SELECT 1 FROM pg_timezone_names WHERE name=p_timezone) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo FOR UPDATE;
 IF FOUND THEN
  SELECT * INTO j FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo FOR UPDATE;
  IF NOT FOUND OR p.owner_id<>p_owner OR p.photo_date<>p_day OR p.timezone_snapshot<>p_timezone
  OR j.owner_id<>p_owner OR j.preference_version<>p_preference THEN RETURN NULL; END IF;
 ELSE
  SELECT count(*) INTO used FROM noura_progress_private.photos q
   LEFT JOIN noura_media_private.photo_upload_jobs u ON u.photo_id=q.id AND u.owner_id=q.owner_id
   WHERE q.owner_id=p_owner AND q.photo_date=p_day AND
    (q.state NOT IN ('failed','deleted') OR u.absence_verified_at IS NULL);
  IF used>=3 OR NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
  stamp:=clock_timestamp();
  INSERT INTO noura_progress_private.photos(id,owner_id,photo_date,timezone_snapshot,object_key,state,version)
   VALUES(p_photo,p_owner,p_day,p_timezone,p_owner::text||'/'||p_photo::text||'.jpg','reserved',1) RETURNING * INTO p;
  INSERT INTO noura_media_private.photo_upload_jobs(photo_id,owner_id,preference_version,reserved_at,reservation_expires_at)
   VALUES(p_photo,p_owner,p_preference,stamp,stamp+interval '15 minutes') RETURNING * INTO j;
 END IF;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 RETURN jsonb_build_object('kind','NOURA_PHOTO_UPLOAD_JOB_V1','owner_id',p_owner,'photo_id',p_photo,
  'date',p.photo_date,'timezone_snapshot',p.timezone_snapshot,'version',p.version,'state',p.state,
  'reservation_expires_at',j.reservation_expires_at,'reservation_usable',j.reservation_expires_at>clock_timestamp(),
  'dispatch_claimed',j.intent_id IS NOT NULL);
END;$f$;

CREATE FUNCTION noura_media_private.begin_photo_processing(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_upload_jobs%ROWTYPE;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_expected_version IS NULL OR p_expected_version NOT BETWEEN 1 AND 2147483646 THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND OR j.reservation_expires_at<=clock_timestamp() OR j.intent_id IS NOT NULL
 OR NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 IF p.state='reserved' AND p.version=p_expected_version THEN
  UPDATE noura_progress_private.photos SET state='processing',version=version+1,updated_at=clock_timestamp() WHERE id=p_photo RETURNING * INTO p;
 ELSIF p.state<>'processing' OR p.version<>p_expected_version+1 THEN RETURN NULL;
 END IF;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 RETURN jsonb_build_object('kind','NOURA_PHOTO_PROCESSING_V1','owner_id',p_owner,'photo_id',p_photo,'version',p.version,'state',p.state);
END;$f$;

CREATE FUNCTION noura_media_private.claim_photo_upload(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,
 p_sha256 text,p_stored_bytes integer,p_width integer,p_height integer,p_build text,p_policy text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_upload_jobs%ROWTYPE;fresh boolean:=false;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_expected_version IS NULL OR p_expected_version NOT BETWEEN 1 AND 2147483646
 OR p_sha256 IS NULL OR p_sha256!~'^[0-9a-f]{64}$' OR p_stored_bytes IS NULL OR p_stored_bytes NOT BETWEEN 4 AND 5242880
 OR p_width IS NULL OR p_width NOT BETWEEN 1 AND 2048 OR p_height IS NULL OR p_height NOT BETWEEN 1 AND 2048
 OR p_build IS NULL OR p_policy IS DISTINCT FROM 'noura-photo-proposal-v01' THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 PERFORM 1 FROM noura_media_private.normalizer_builds WHERE build_sha256=p_build AND policy_version=p_policy AND enabled FOR SHARE;
 IF NOT FOUND OR NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 IF j.intent_id IS NULL THEN
  IF p.state<>'processing' OR p.version<>p_expected_version OR j.reservation_expires_at<=clock_timestamp() THEN RETURN NULL; END IF;
  UPDATE noura_media_private.photo_upload_jobs SET intent_id=gen_random_uuid(),intent_version=p_expected_version,
   content_sha256=p_sha256,stored_bytes=p_stored_bytes,width=p_width,height=p_height,
   normalizer_build_sha256=p_build,policy_version=p_policy,dispatched_at=clock_timestamp()
   WHERE photo_id=p_photo RETURNING * INTO j;
  fresh:=true;
 ELSE
  IF j.intent_version<>p_expected_version OR j.content_sha256<>p_sha256 OR j.stored_bytes<>p_stored_bytes
  OR j.width<>p_width OR j.height<>p_height OR j.normalizer_build_sha256<>p_build OR j.policy_version<>p_policy THEN RETURN NULL; END IF;
 END IF;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 -- A committed claim permits ONE dispatch. Lost response/replay never re-grants
 -- dispatch: callers retain the processing job and reconcile with readback.
 RETURN jsonb_build_object('kind','DURABLE_PROGRESS_PHOTO_UPLOAD_INTENT_V1','ownerId',p_owner,'photoId',p_photo,
  'expectedVersion',j.intent_version,'contentSha256',j.content_sha256,'storedBytes',j.stored_bytes,
  'intentId',j.intent_id,'dispatchAllowed',fresh);
END;$f$;

CREATE FUNCTION noura_media_api.reserve_progress_photo_upload(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_day date,p_timezone text,p_preference integer) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.reserve_photo_upload(p_owner,p_session,p_exp,p_photo,p_day,p_timezone,p_preference);$f$;
CREATE FUNCTION noura_media_api.begin_progress_photo_processing(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.begin_photo_processing(p_owner,p_session,p_exp,p_photo,p_expected_version);$f$;
CREATE FUNCTION noura_media_api.claim_progress_photo_upload(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,p_sha256 text,p_stored_bytes integer,p_width integer,p_height integer,p_build text,p_policy text) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.claim_photo_upload(p_owner,p_session,p_exp,p_photo,p_expected_version,p_sha256,p_stored_bytes,p_width,p_height,p_build,p_policy);$f$;

-- New job path publishes only a descriptor whose dispatch intent already
-- committed. The historical publisher stays byte-identical and service-only.
CREATE FUNCTION noura_media_private.publish_photo_job(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,
 p_stored_bytes integer,p_width integer,p_height integer,p_sha256 text,p_normalizer_build text,p_policy text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE j noura_media_private.photo_upload_jobs%ROWTYPE;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 PERFORM 1 FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo AND owner_id=p_owner FOR SHARE;
 IF NOT FOUND OR j.intent_id IS NULL OR j.absence_verified_at IS NOT NULL
 OR j.intent_version IS DISTINCT FROM p_expected_version OR j.content_sha256 IS DISTINCT FROM p_sha256
 OR j.stored_bytes IS DISTINCT FROM p_stored_bytes OR j.width IS DISTINCT FROM p_width OR j.height IS DISTINCT FROM p_height
 OR j.normalizer_build_sha256 IS DISTINCT FROM p_normalizer_build OR j.policy_version IS DISTINCT FROM p_policy THEN RETURN NULL; END IF;
 RETURN noura_media_private.publish_artifact(p_owner,p_session,p_exp,p_photo,p_expected_version,p_stored_bytes,p_width,p_height,p_sha256,p_normalizer_build,p_policy);
END;$f$;
CREATE FUNCTION noura_media_api.publish_progress_photo_job_artifact(p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,p_stored_bytes integer,p_width integer,p_height integer,p_sha256 text,p_normalizer_build text,p_policy text) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$ SELECT noura_media_private.publish_photo_job(p_owner,p_session,p_exp,p_photo,p_expected_version,p_stored_bytes,p_width,p_height,p_sha256,p_normalizer_build,p_policy);$f$;

REVOKE ALL ON FUNCTION noura_media_private.reserve_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_private.begin_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_private.claim_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.reserve_progress_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_api.begin_progress_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_api.claim_progress_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_private.publish_photo_job(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text),
 noura_media_api.publish_progress_photo_job_artifact(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION noura_media_private.reserve_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_private.begin_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_private.claim_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.reserve_progress_photo_upload(uuid,uuid,bigint,uuid,date,text,integer),
 noura_media_api.begin_progress_photo_processing(uuid,uuid,bigint,uuid,integer),
 noura_media_api.claim_progress_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_private.publish_photo_job(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text),
 noura_media_api.publish_progress_photo_job_artifact(uuid,uuid,bigint,uuid,integer,integer,integer,integer,text,text,text)
 TO service_role;

-- SOURCE supabase/proposals/progress_photo_upload_lookup.sql SHA256 fedd690f10e367715e12a5c62d84e9683565241c748b5d8377d5cc5e1013129a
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

-- SOURCE supabase/proposals/progress_photo_erasure.sql SHA256 b4b5a1ad5d870ba906f1711a5a595e5a8bbc3e7ead9eb1198f9d44dc75aa2914
SET LOCAL search_path='';
DO $guard$ BEGIN
 IF current_user<>'postgres' OR to_regclass('noura_media_private.photo_upload_jobs') IS NULL
 OR to_regclass('noura_media_private.photo_erasure_jobs') IS NOT NULL
 OR EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE enabled) THEN
  RAISE EXCEPTION 'Erasure candidate requires disabled media runtime and fresh schema';
 END IF;
END;$guard$;

CREATE TABLE noura_media_private.photo_writer_fences (
 photo_id uuid PRIMARY KEY REFERENCES noura_media_private.photo_upload_jobs(photo_id),
 owner_id uuid NOT NULL,
 intent_id uuid UNIQUE NOT NULL,
 acknowledged_at timestamptz,
 FOREIGN KEY(owner_id,photo_id) REFERENCES noura_progress_private.photos(owner_id,id)
);
CREATE TABLE noura_media_private.photo_erasure_jobs (
 photo_id uuid PRIMARY KEY,
 owner_id uuid NOT NULL,
 command_id uuid UNIQUE NOT NULL,
 requested_version integer NOT NULL CHECK(requested_version BETWEEN 1 AND 2147483645),
 tombstone_version integer NOT NULL CHECK(tombstone_version=requested_version+1),
 requested_at timestamptz NOT NULL,
 attempt_id uuid UNIQUE,
 dispatched_at timestamptz,
 witness_id uuid UNIQUE,
 absence_verified_at timestamptz,
 retain_until timestamptz,
 FOREIGN KEY(owner_id,photo_id) REFERENCES noura_progress_private.photos(owner_id,id),
 CHECK((attempt_id IS NULL)=(dispatched_at IS NULL)),
 CHECK((witness_id IS NULL)=(absence_verified_at IS NULL)),
 CHECK((absence_verified_at IS NULL)=(retain_until IS NULL)),
 CHECK(witness_id IS NULL OR attempt_id IS NOT NULL),
 CHECK(absence_verified_at IS NULL OR retain_until>=absence_verified_at+interval '30 days')
);
ALTER TABLE noura_media_private.photo_writer_fences ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_media_private.photo_erasure_jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON noura_media_private.photo_writer_fences,noura_media_private.photo_erasure_jobs
 FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX media_grants_photo_erasure_idx ON noura_media_private.read_grants(photo_id,owner_id);

REVOKE EXECUTE ON FUNCTION
 noura_media_private.claim_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.claim_progress_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text)
 FROM service_role;

CREATE FUNCTION noura_media_api.claim_progress_photo_upload_fenced(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,
 p_sha256 text,p_stored_bytes integer,p_width integer,p_height integer,p_build text,p_policy text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE result jsonb;
BEGIN
 -- Old helper takes the SAME owner advisory lock and live actor/photo locks.
 -- Only a newly committed one-dispatch intent gets a fence; never backfill one
 -- for a legacy/unknown writer or treat replay as a new dispatch permission.
 result:=noura_media_private.claim_photo_upload(p_owner,p_session,p_exp,p_photo,p_expected_version,
  p_sha256,p_stored_bytes,p_width,p_height,p_build,p_policy);
 IF result->>'dispatchAllowed'='true' THEN
  INSERT INTO noura_media_private.photo_writer_fences(photo_id,owner_id,intent_id)
   VALUES(p_photo,p_owner,(result->>'intentId')::uuid);
 END IF;
 RETURN result;
END;$f$;

CREATE FUNCTION noura_media_api.acknowledge_progress_photo_writer(p_owner uuid,p_photo uuid,p_intent uuid)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_intent IS NULL THEN RETURN false; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 -- Internal settlement after a trusted Storage 2xx, NOT a new user mutation.
 -- May settle after logout/tombstone. No timeout/expiry can settle a writer.
 UPDATE noura_media_private.photo_writer_fences f SET acknowledged_at=coalesce(f.acknowledged_at,clock_timestamp())
  WHERE f.owner_id=p_owner AND f.photo_id=p_photo AND f.intent_id=p_intent
  AND EXISTS(SELECT 1 FROM noura_media_private.photo_upload_jobs j
   WHERE j.photo_id=f.photo_id AND j.owner_id=f.owner_id AND j.intent_id=f.intent_id);
 RETURN FOUND;
END;$f$;

CREATE FUNCTION noura_media_api.request_progress_photo_erasure(
 p_owner uuid,p_session uuid,p_exp bigint,p_photo uuid,p_expected_version integer,p_command uuid,p_confirmed boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_erasure_jobs%ROWTYPE;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_command IS NULL OR p_confirmed IS DISTINCT FROM true
 OR p_expected_version IS NULL OR p_expected_version NOT BETWEEN 1 AND 2147483645 THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 IF NOT noura_media_private.lock_actor(p_owner,p_session,p_exp) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_erasure_jobs WHERE photo_id=p_photo FOR UPDATE;
 IF FOUND THEN
  IF j.owner_id<>p_owner OR j.command_id<>p_command OR j.requested_version<>p_expected_version THEN RETURN NULL; END IF;
 ELSE
  IF p.version<>p_expected_version OR p.state IN ('deleted','delete_pending') THEN RETURN NULL; END IF;
  INSERT INTO noura_media_private.photo_erasure_jobs(photo_id,owner_id,command_id,requested_version,tombstone_version,requested_at)
   VALUES(p_photo,p_owner,p_command,p_expected_version,p_expected_version+1,clock_timestamp()) RETURNING * INTO j;
  UPDATE noura_progress_private.photos SET state='delete_pending',version=version+1,updated_at=clock_timestamp() WHERE id=p_photo;
  UPDATE noura_media_private.read_grants SET revoked_at=coalesce(revoked_at,clock_timestamp()) WHERE photo_id=p_photo AND owner_id=p_owner;
 END IF;
 IF NOT noura_media_private.actor_current(p_owner,p_session,p_exp) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Private media unavailable';
 END IF;
 RETURN jsonb_build_object('owner_id',p_owner,'photo_id',p_photo,'command_id',p_command,
  'tombstone_version',j.tombstone_version,'state',CASE WHEN j.absence_verified_at IS NULL THEN 'delete_pending' ELSE 'deleted' END);
END;$f$;

-- Worker lookup locks the owner and photo for its transaction. All worker
-- mutations use this helper and cannot run ahead of a live upload claim.
CREATE FUNCTION noura_media_private.lock_photo_erasure(p_owner uuid,p_photo uuid,p_command uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE p noura_progress_private.photos%ROWTYPE;j noura_media_private.photo_erasure_jobs%ROWTYPE;
 u noura_media_private.photo_upload_jobs%ROWTYPE;safe boolean:=false;
BEGIN
 PERFORM noura_media_private.require_service();
 IF p_owner IS NULL OR p_photo IS NULL OR p_command IS NULL THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('noura-photo-upload:'||p_owner::text,0));
 SELECT * INTO p FROM noura_progress_private.photos WHERE id=p_photo AND owner_id=p_owner FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO j FROM noura_media_private.photo_erasure_jobs WHERE photo_id=p_photo AND owner_id=p_owner AND command_id=p_command FOR UPDATE;
 IF NOT FOUND OR p.state NOT IN ('delete_pending','deleted') THEN RETURN NULL; END IF;
 SELECT * INTO u FROM noura_media_private.photo_upload_jobs WHERE photo_id=p_photo AND owner_id=p_owner FOR SHARE;
 IF FOUND THEN
  safe:=(u.intent_id IS NULL AND NOT EXISTS(SELECT 1 FROM noura_media_private.photo_writer_fences WHERE photo_id=p_photo)) OR EXISTS(SELECT 1 FROM noura_media_private.photo_writer_fences f
   WHERE f.photo_id=p_photo AND f.owner_id=p_owner AND f.intent_id=u.intent_id AND f.acknowledged_at IS NOT NULL);
 END IF;
 IF p.state='deleted' THEN
  IF NOT safe OR p.version<>j.tombstone_version+1 OR j.attempt_id IS NULL OR j.witness_id IS NULL
  OR j.absence_verified_at IS NULL OR u.absence_verified_at IS DISTINCT FROM j.absence_verified_at THEN RETURN NULL; END IF;
 ELSIF p.version<>j.tombstone_version OR j.absence_verified_at IS NOT NULL THEN RETURN NULL;
 END IF;
 RETURN jsonb_build_object('owner_id',p_owner,'photo_id',p_photo,'command_id',p_command,
  'tombstone_version',j.tombstone_version,'writer_settled',safe,
  'attempt_id',j.attempt_id,'state',p.state,'version',p.version,
  'overdue',j.absence_verified_at IS NULL AND clock_timestamp()>j.requested_at+interval '24 hours');
END;$f$;

CREATE FUNCTION noura_media_api.lookup_progress_photo_erasure(p_owner uuid,p_photo uuid,p_command uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
 SELECT noura_media_private.lock_photo_erasure(p_owner,p_photo,p_command);$f$;

CREATE FUNCTION noura_media_api.claim_progress_photo_erasure(p_owner uuid,p_photo uuid,p_command uuid,p_attempt uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' AS $f$
DECLARE result jsonb;fresh boolean:=false;
BEGIN
 result:=noura_media_private.lock_photo_erasure(p_owner,p_photo,p_command);
 IF result IS NULL OR p_attempt IS NULL THEN RETURN NULL; END IF;
 IF result->>'writer_settled'='true' AND result->>'state'='delete_pending' AND result->>'attempt_id' IS NULL THEN
  UPDATE noura_media_private.photo_erasure_jobs SET attempt_id=p_attempt,dispatched_at=clock_timestamp() WHERE photo_id=p_photo;
  result:=jsonb_set(result,'{attempt_id}',to_jsonb(p_attempt));fresh:=true;
 END IF;
 RETURN result||jsonb_build_object('dispatch_allowed',fresh);
END;$f$;

CREATE FUNCTION noura_media_api.complete_progress_photo_erasure(p_owner uuid,p_photo uuid,p_command uuid,p_attempt uuid,p_witness uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $f$
DECLARE result jsonb;stamp timestamptz;
BEGIN
 result:=noura_media_private.lock_photo_erasure(p_owner,p_photo,p_command);
 IF result IS NULL OR p_attempt IS NULL OR p_witness IS NULL OR result->>'writer_settled'<>'true'
 OR (result->>'attempt_id')::uuid IS DISTINCT FROM p_attempt THEN RETURN NULL; END IF;
 IF result->>'state'='deleted' THEN RETURN result; END IF;
 IF (result->>'version')::int<>(result->>'tombstone_version')::int THEN RETURN NULL; END IF;
 -- Service adapter is the physical-absence authority. UUID alone is NOT an
 -- object proof: caller must consume its target-bound single-use witness.
 stamp:=clock_timestamp();
 UPDATE noura_progress_private.photos SET state='deleted',version=version+1,updated_at=stamp WHERE id=p_photo;
 UPDATE noura_media_private.photo_upload_jobs SET absence_verified_at=stamp WHERE photo_id=p_photo AND owner_id=p_owner;
 UPDATE noura_media_private.photo_erasure_jobs SET witness_id=p_witness,absence_verified_at=stamp,
  retain_until=stamp+interval '30 days' WHERE photo_id=p_photo;
 RETURN noura_media_private.lock_photo_erasure(p_owner,p_photo,p_command);
END;$f$;

REVOKE ALL ON FUNCTION
 noura_media_private.lock_photo_erasure(uuid,uuid,uuid),
 noura_media_api.claim_progress_photo_upload_fenced(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.acknowledge_progress_photo_writer(uuid,uuid,uuid),
 noura_media_api.request_progress_photo_erasure(uuid,uuid,bigint,uuid,integer,uuid,boolean),
 noura_media_api.lookup_progress_photo_erasure(uuid,uuid,uuid),
 noura_media_api.claim_progress_photo_erasure(uuid,uuid,uuid,uuid),
 noura_media_api.complete_progress_photo_erasure(uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION
 noura_media_api.claim_progress_photo_upload_fenced(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text),
 noura_media_api.acknowledge_progress_photo_writer(uuid,uuid,uuid),
 noura_media_api.request_progress_photo_erasure(uuid,uuid,bigint,uuid,integer,uuid,boolean),
 noura_media_api.lookup_progress_photo_erasure(uuid,uuid,uuid),
 noura_media_api.claim_progress_photo_erasure(uuid,uuid,uuid,uuid),
 noura_media_api.complete_progress_photo_erasure(uuid,uuid,uuid,uuid,uuid)
 TO service_role;

-- SOURCE supabase/proposals/progress_photo_erasure_client_lookup.sql SHA256 f9003d67958557cbc5db246656f4d38a71cf46cad1650e5bb92a1fbb6c5255e7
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

DO $d2_closed_post$
DECLARE target regclass; relation_name text; n bigint;
BEGIN
 IF (SELECT count(*) FROM noura_media_private.runtime_config)<>1
 OR EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE enabled) THEN
  RAISE EXCEPTION 'D2 closed-runtime invariant failed';
 END IF;
 FOREACH relation_name IN ARRAY ARRAY['normalizer_builds','normalized_artifacts',
  'read_grants','photo_upload_jobs','photo_writer_fences','photo_erasure_jobs'] LOOP
  target:=to_regclass('noura_media_private.'||relation_name);
  IF target IS NULL THEN RAISE EXCEPTION 'D2 relation missing'; END IF;
  EXECUTE format('SELECT count(*) FROM %s',target) INTO n;
  IF n<>0 THEN RAISE EXCEPTION 'D2 must not create application rows'; END IF;
 END LOOP;
 IF (SELECT count(*) FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace ns
  ON ns.oid=c.relnamespace WHERE ns.nspname='noura_media_private' AND c.relkind='r'
  AND c.relrowsecurity)<>7 THEN RAISE EXCEPTION 'D2 private RLS invariant failed'; END IF;
 IF EXISTS(SELECT 1 FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace ns
  ON ns.oid=p.pronamespace WHERE ns.nspname IN('noura_media_api','noura_media_private')
  AND (has_function_privilege('anon',p.oid,'EXECUTE')
    OR has_function_privilege('authenticated',p.oid,'EXECUTE'))) THEN
  RAISE EXCEPTION 'D2 client function access forbidden';
 END IF;
 IF has_function_privilege('service_role',
  'noura_media_api.claim_progress_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text)','EXECUTE')
 OR has_function_privilege('service_role',
  'noura_media_private.claim_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text)','EXECUTE') THEN
  RAISE EXCEPTION 'D2 unfenced writer grant forbidden';
 END IF;
 IF EXISTS(SELECT 1 FROM storage.buckets WHERE id='progress-private' OR name='progress-private')
 OR EXISTS(SELECT 1 FROM storage.objects WHERE bucket_id='progress-private') THEN
  RAISE EXCEPTION 'D2 bucket must be created separately, empty, after SQL';
 END IF;
END;
$d2_closed_post$;

COMMIT;
