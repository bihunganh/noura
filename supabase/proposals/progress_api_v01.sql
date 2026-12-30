-- NON-APPLIED PROPOSAL. Apply ONLY after reviewed Progress foundation and scope.
-- Phase/daily-metric/preference RPC only. NO Storage/media/export/UI activation.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $guard$
BEGIN
  IF current_user<>'postgres' OR to_regclass('noura_progress_private.previews') IS NULL
    OR to_regprocedure('auth.uid()') IS NULL OR to_regprocedure('auth.jwt()') IS NULL
    OR to_regclass('auth.sessions') IS NULL OR to_regclass('auth.users') IS NULL
    OR to_regnamespace('noura_progress_api') IS NOT NULL
    OR EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
              WHERE n.nspname='public' AND p.proname LIKE '%progress%') THEN
    RAISE EXCEPTION 'Progress API prerequisites/collision require reconciliation';
  END IF;
  IF EXISTS(SELECT 1 FROM noura_progress_private.previews)
     OR EXISTS(SELECT 1 FROM noura_progress_private.mutation_receipts) THEN
    RAISE EXCEPTION 'Progress API v1 requires empty pre-API ledgers';
  END IF;
END;$guard$;

ALTER TABLE noura_progress_private.previews
  ADD COLUMN session_id uuid NOT NULL,
  ADD COLUMN confirmation_secret uuid NOT NULL DEFAULT pg_catalog.gen_random_uuid();
ALTER TABLE noura_progress_private.previews DROP CONSTRAINT previews_operation_check;
ALTER TABLE noura_progress_private.previews ADD CONSTRAINT previews_operation_v1_check CHECK
 (operation IN ('preference_set','phase_create','phase_patch','phase_delete','phase_restore',
  'metric_create','metric_patch','metric_delete','metric_restore'));
ALTER TABLE noura_progress_private.mutation_receipts DROP CONSTRAINT mutation_receipts_operation_check;
ALTER TABLE noura_progress_private.mutation_receipts ADD CONSTRAINT receipts_operation_v1_check CHECK
 (operation IN ('preference_set','phase_create','phase_patch','phase_delete','phase_restore',
  'metric_create','metric_patch','metric_delete','metric_restore'));

CREATE SCHEMA noura_progress_api AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA noura_progress_api FROM PUBLIC,anon,authenticated;

CREATE FUNCTION noura_progress_api.shape(j jsonb, required_keys text[], allowed_keys text[]) RETURNS void
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
BEGIN
 IF jsonb_typeof(j) IS DISTINCT FROM 'object' THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress input shape invalid';
 END IF;
 IF NOT (j ?& required_keys) OR EXISTS(SELECT 1 FROM jsonb_object_keys(j) k WHERE NOT(k=ANY(allowed_keys))) THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress input shape invalid';
 END IF;
END;$f$;
CREATE FUNCTION noura_progress_api.uid(j jsonb) RETURNS uuid
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
BEGIN
 IF jsonb_typeof(j) IS DISTINCT FROM 'string' OR (j#>>'{}') !~
 '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress identifier invalid';
 END IF;
 RETURN (j#>>'{}')::uuid;
END;$f$;
CREATE FUNCTION noura_progress_api.ver(j jsonb) RETURNS integer
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
BEGIN
 IF jsonb_typeof(j) IS DISTINCT FROM 'number' OR (j#>>'{}') !~ '^(0|[1-9][0-9]{0,9})$' THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress version invalid';
 END IF;
 IF (j#>>'{}')::numeric>2147483647 THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress version invalid';
 END IF;
 RETURN (j#>>'{}')::integer;
END;$f$;
CREATE FUNCTION noura_progress_api.day(j jsonb) RETURNS date
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
DECLARE d date;
BEGIN
 IF jsonb_typeof(j) IS DISTINCT FROM 'string' OR (j#>>'{}') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress date invalid';
 END IF;
 BEGIN d:=(j#>>'{}')::date;
 EXCEPTION WHEN data_exception THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress date invalid';
 END;
 IF d<DATE '1900-01-01' OR d>DATE '2100-12-31' OR to_char(d,'YYYY-MM-DD')<>j#>>'{}' THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress date invalid';
 END IF;
 RETURN d;
END;$f$;
CREATE FUNCTION noura_progress_api.label(j jsonb, min_length integer, max_length integer) RETURNS text
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
DECLARE s text; whitespace text:=chr(9)||chr(10)||chr(11)||chr(12)||chr(13)||chr(32)||chr(133)||
 chr(160)||chr(5760)||chr(8192)||chr(8193)||chr(8194)||chr(8195)||chr(8196)||chr(8197)||
 chr(8198)||chr(8199)||chr(8200)||chr(8201)||chr(8202)||chr(8232)||chr(8233)||chr(8239)||
 chr(8287)||chr(12288)||chr(65279);
BEGIN
 IF jsonb_typeof(j) IS DISTINCT FROM 'string' THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress label invalid';
 END IF;
 s:=j#>>'{}';
 IF s<>btrim(s,whitespace) OR char_length(s)<min_length OR char_length(s)>max_length THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress label invalid';
 END IF;
 RETURN s;
END;$f$;
CREATE FUNCTION noura_progress_api.value(j jsonb) RETURNS numeric
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path='' AS $f$
DECLARE v numeric;
BEGIN
 IF j='null'::jsonb THEN RETURN NULL; END IF;
 IF jsonb_typeof(j) IS DISTINCT FROM 'string' OR (j#>>'{}') !~ '^(0|[1-9][0-9]{0,3})\.[0-9]{2}$' THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress metric decimal invalid';
 END IF;
 v:=(j#>>'{}')::numeric;
 IF v<=0 OR v>1000 THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress metric cap invalid';
 END IF;
 RETURN v;
END;$f$;
CREATE FUNCTION noura_progress_api.zone(z text) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $f$
 SELECT z IS NOT NULL AND char_length(z) BETWEEN 1 AND 160
 AND (z='UTC' OR z ~ '^[A-Za-z_]+(/[A-Za-z0-9_+.-]+)+$') AND z !~ '^(posix|right)/'
 AND EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=z);$f$;

-- Derives owner from verified request claims; never accepts caller owner/clock.
-- Locks prevent user/session/profile revocation between validation and mutation.
CREATE FUNCTION noura_progress_api.owner() RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
DECLARE u uuid:=auth.uid(); sid uuid; claims jsonb:=auth.jwt();
BEGIN
 IF u IS NULL OR jsonb_typeof(claims->'exp') IS DISTINCT FROM 'number'
    OR (claims->>'exp') !~ '^[0-9]{1,12}$' THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable';
 END IF;
 sid:=noura_progress_api.uid(claims->'session_id');
 PERFORM 1 FROM auth.users WHERE id=u AND is_anonymous IS NOT TRUE AND deleted_at IS NULL
    AND (banned_until IS NULL OR banned_until<=clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable'; END IF;
 PERFORM 1 FROM auth.sessions WHERE id=sid AND user_id=u
    AND (not_after IS NULL OR not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable'; END IF;
 PERFORM 1 FROM public.profiles WHERE id=u AND onboarding_completed_at IS NOT NULL
    AND char_length(regexp_replace(nickname,'^[[:space:]]+|[[:space:]]+$','','g')) BETWEEN 2 AND 24 FOR SHARE;
 IF NOT FOUND OR (claims->>'exp')::numeric<=extract(epoch FROM clock_timestamp()) THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable';
 END IF;
 RETURN u;
EXCEPTION WHEN SQLSTATE 'PQ001' OR invalid_text_representation THEN
 RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable';
END;$f$;

-- Pure, private calendar helper, second resolution as in the reviewed M2 model.
-- Stops before the first changed local date; does not assume every day is24h.
CREATE FUNCTION noura_progress_api.calendar_at(z text, stamp timestamptz) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $f$
DECLARE today date; base timestamptz; until_time timestamptz; candidate timestamptz; i integer;
BEGIN
 IF NOT noura_progress_api.zone(z) OR stamp IS NULL OR NOT isfinite(stamp) THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress calendar unavailable';
 END IF;
 today:=(stamp AT TIME ZONE z)::date; base:=date_trunc('second',stamp); until_time:=base+interval '300 seconds';
 FOR i IN 1..300 LOOP
   candidate:=base+i*interval '1 second';
   IF (candidate AT TIME ZONE z)::date<>today THEN until_time:=candidate; EXIT; END IF;
 END LOOP;
 RETURN jsonb_build_object('today',today,'issued_at',stamp,'valid_until',until_time);
END;$f$;
CREATE FUNCTION noura_progress_api.context(u uuid) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $f$
DECLARE p noura_progress_private.account_preferences%ROWTYPE;
BEGIN
 SELECT * INTO p FROM noura_progress_private.account_preferences WHERE owner_id=u;
 IF NOT FOUND THEN RETURN jsonb_build_object('timezone',NULL,'preference_version',0,'calendar',NULL); END IF;
 IF NOT noura_progress_api.zone(p.timezone_iana) THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress timezone unavailable';
 END IF;
 RETURN jsonb_build_object('timezone',p.timezone_iana,'preference_version',p.version,
   'calendar',noura_progress_api.calendar_at(p.timezone_iana,clock_timestamp()));
END;$f$;
CREATE FUNCTION noura_progress_api.metric_json(r noura_progress_private.daily_metrics) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $f$
 SELECT jsonb_build_object('id',r.id,'owner_id',r.owner_id,'date',r.metric_date,
 'timezone_snapshot',r.timezone_snapshot,'version',r.version,'deleted',r.deleted_at IS NOT NULL,
 'weight_kg',CASE WHEN r.weight_kg IS NULL THEN NULL ELSE to_char(r.weight_kg,'FM9990.00') END,
 'waist_cm',CASE WHEN r.waist_cm IS NULL THEN NULL ELSE to_char(r.waist_cm,'FM9990.00') END);$f$;
CREATE FUNCTION noura_progress_api.phase_json(r noura_progress_private.goal_phases) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $f$
 SELECT jsonb_build_object('id',r.id,'owner_id',r.owner_id,'start_date',r.start_date,'end_date',r.end_date,
 'name',r.name,'objective',r.objective,'note',r.note,'version',r.version,'deleted',r.deleted_at IS NOT NULL);$f$;
CREATE FUNCTION noura_progress_api.snapshot(u uuid, first_day date, last_day date) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $f$
DECLARE phases jsonb; metrics jsonb; photos jsonb; result jsonb;
BEGIN
 IF first_day IS NULL OR last_day IS NULL OR first_day<DATE '1900-01-01'
    OR last_day>DATE '2100-12-31' OR first_day>last_day THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress read range invalid';
 END IF;
 IF (SELECT count(*) FROM noura_progress_private.goal_phases WHERE owner_id=u)>1000
 OR (SELECT count(*) FROM noura_progress_private.daily_metrics WHERE owner_id=u AND metric_date BETWEEN first_day AND last_day)>5000
 OR (SELECT count(*) FROM noura_progress_private.photos WHERE owner_id=u AND photo_date BETWEEN first_day AND last_day)>5000 THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress read requires a narrower range or future pagination';
 END IF;
 SELECT coalesce(jsonb_agg(noura_progress_api.phase_json(p) ORDER BY start_date,id),'[]'::jsonb)
 INTO phases FROM noura_progress_private.goal_phases p WHERE owner_id=u;
 SELECT coalesce(jsonb_agg(noura_progress_api.metric_json(m) ORDER BY metric_date,id),'[]'::jsonb)
 INTO metrics FROM noura_progress_private.daily_metrics m WHERE owner_id=u AND metric_date BETWEEN first_day AND last_day;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'owner_id',owner_id,'date',photo_date,
   'version',version,'state',state) ORDER BY photo_date,id),'[]'::jsonb)
 INTO photos FROM noura_progress_private.photos WHERE owner_id=u AND photo_date BETWEEN first_day AND last_day;
 result:=jsonb_build_object('from',first_day,'to',last_day,'phases',phases,'metrics',metrics,'photos',photos);
 IF octet_length(result::text)>4194304 THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress read response exceeds technical size bound';
 END IF;
 RETURN result||jsonb_build_object('revision',encode(sha256(convert_to(result::text,'UTF8')),'hex'));
END;$f$;

-- Recomputes exact target + warnings, locking the current version. No DML.
CREATE FUNCTION noura_progress_api.prepare(u uuid, j jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $f$
#variable_conflict use_variable
DECLARE op text; v integer; c jsonb; d jsonb; p noura_progress_private.account_preferences%ROWTYPE;
 m noura_progress_private.daily_metrics%ROWTYPE; ph noura_progress_private.goal_phases%ROWTYPE;
 id uuid; day date; first_day date; last_day date; z text; w numeric; s numeric;
 target jsonb; warnings jsonb:='[]'::jsonb; nm text; objective text; note text; deleting boolean;
BEGIN
 PERFORM noura_progress_api.shape(j,ARRAY['contract','operation','expected_version','context','data'],
   ARRAY['contract','operation','expected_version','context','data']);
 IF j->>'contract' IS DISTINCT FROM 'noura-progress-server-v1' OR jsonb_typeof(j->'contract')<>'string' THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress contract invalid';
 END IF;
 op:=noura_progress_api.label(j->'operation',1,40);v:=noura_progress_api.ver(j->'expected_version');
 IF op NOT IN ('preference_set','phase_create','phase_patch','phase_delete','phase_restore',
 'metric_create','metric_patch','metric_delete','metric_restore') THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress operation invalid';
 END IF;
 IF v=2147483647 THEN RAISE EXCEPTION USING ERRCODE='PQ002',MESSAGE='Progress version exhausted'; END IF;
 c:=j->'context';d:=j->'data';
 PERFORM noura_progress_api.shape(c,ARRAY['timezone','preference_version'],ARRAY['timezone','preference_version']);
 SELECT * INTO p FROM noura_progress_private.account_preferences WHERE owner_id=u FOR UPDATE;
 IF noura_progress_api.ver(c->'preference_version')<>coalesce(p.version,0)
 OR (p.owner_id IS NULL AND c->'timezone' IS DISTINCT FROM 'null'::jsonb)
 OR (p.owner_id IS NOT NULL AND (jsonb_typeof(c->'timezone') IS DISTINCT FROM 'string' OR c->>'timezone'<>p.timezone_iana)) THEN
   RAISE EXCEPTION USING ERRCODE='PQ002',MESSAGE='Progress context changed';
 END IF;
 IF op='preference_set' THEN
   PERFORM noura_progress_api.shape(d,ARRAY['timezone'],ARRAY['timezone']);
   z:=noura_progress_api.label(d->'timezone',1,160);
   IF NOT noura_progress_api.zone(z) THEN RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress timezone invalid'; END IF;
   IF v<>coalesce(p.version,0) THEN RAISE EXCEPTION USING ERRCODE='PQ002',MESSAGE='Progress preference conflict'; END IF;
   RETURN jsonb_build_object('target',jsonb_build_object('timezone',z,'version',v+1),'warnings',warnings);
 END IF;
 IF p.owner_id IS NULL OR NOT noura_progress_api.zone(p.timezone_iana) THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Configure Progress timezone first';
 END IF;
 IF left(op,7)='metric_' THEN
   deleting:=op='metric_delete';
   PERFORM noura_progress_api.shape(d,ARRAY['id','date'],
     CASE WHEN deleting THEN ARRAY['id','date'] ELSE ARRAY['id','date','weight_kg','waist_cm'] END);
   id:=noura_progress_api.uid(d->'id');day:=noura_progress_api.day(d->'date');
   SELECT * INTO m FROM noura_progress_private.daily_metrics WHERE owner_id=u AND daily_metrics.id=id FOR UPDATE;
   IF v<>coalesce(m.version,0) OR (op='metric_create' AND m.id IS NOT NULL)
      OR (op IN('metric_patch','metric_delete') AND (m.id IS NULL OR m.deleted_at IS NOT NULL))
      OR (op='metric_restore' AND (m.id IS NULL OR m.deleted_at IS NULL))
      OR (m.id IS NOT NULL AND m.metric_date<>day)
      OR EXISTS(SELECT 1 FROM noura_progress_private.daily_metrics q WHERE q.owner_id=u AND q.metric_date=day AND q.id<>id) THEN
     RAISE EXCEPTION USING ERRCODE='PQ002',MESSAGE='Progress daily record conflict';
   END IF;
   IF NOT deleting AND day>(clock_timestamp() AT TIME ZONE p.timezone_iana)::date THEN
     RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Future Progress metric date denied';
   END IF;
   w:=CASE WHEN deleting THEN NULL WHEN d?'weight_kg' THEN noura_progress_api.value(d->'weight_kg') ELSE m.weight_kg END;
   s:=CASE WHEN deleting THEN NULL WHEN d?'waist_cm' THEN noura_progress_api.value(d->'waist_cm') ELSE m.waist_cm END;
   IF NOT deleting AND w IS NULL AND s IS NULL THEN
     RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='At least one Progress metric required';
   END IF;
   IF w<30 OR w>350 THEN warnings:=warnings||'"weight_check"'::jsonb; END IF;
   IF s<30 OR s>250 THEN warnings:=warnings||'"waist_check"'::jsonb; END IF;
   target:=jsonb_build_object('id',id,'owner_id',u,'date',day,
     'timezone_snapshot',coalesce(m.timezone_snapshot,p.timezone_iana),'version',v+1,'deleted',deleting,
     'weight_kg',CASE WHEN w IS NULL THEN NULL ELSE to_char(w,'FM9990.00') END,
     'waist_cm',CASE WHEN s IS NULL THEN NULL ELSE to_char(s,'FM9990.00') END);
 ELSE
   deleting:=op='phase_delete';
   PERFORM noura_progress_api.shape(d,CASE WHEN deleting THEN ARRAY['id'] ELSE ARRAY['id','start_date','end_date','name','objective','note'] END,
     CASE WHEN deleting THEN ARRAY['id'] ELSE ARRAY['id','start_date','end_date','name','objective','note'] END);
   id:=noura_progress_api.uid(d->'id');
   SELECT * INTO ph FROM noura_progress_private.goal_phases WHERE owner_id=u AND goal_phases.id=id FOR UPDATE;
   IF v<>coalesce(ph.version,0) OR (op='phase_create' AND ph.id IS NOT NULL)
     OR (op IN('phase_patch','phase_delete') AND (ph.id IS NULL OR ph.deleted_at IS NOT NULL))
     OR (op='phase_restore' AND (ph.id IS NULL OR ph.deleted_at IS NULL)) THEN
     RAISE EXCEPTION USING ERRCODE='PQ002',MESSAGE='Progress phase conflict';
   END IF;
   IF deleting THEN
     first_day:=ph.start_date;last_day:=ph.end_date;nm:=ph.name;objective:=ph.objective;note:=ph.note;
   ELSE
     first_day:=noura_progress_api.day(d->'start_date');last_day:=noura_progress_api.day(d->'end_date');
     nm:=noura_progress_api.label(d->'name',1,80);objective:=noura_progress_api.label(d->'objective',1,500);
     note:=noura_progress_api.label(d->'note',0,1000);
     IF first_day>last_day THEN RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress phase dates reversed'; END IF;
     IF EXISTS(SELECT 1 FROM noura_progress_private.goal_phases q WHERE q.owner_id=u AND q.id<>id
       AND q.deleted_at IS NULL AND daterange(q.start_date,q.end_date,'[]')&&daterange(first_day,last_day,'[]')) THEN
       RAISE EXCEPTION USING ERRCODE='PQ002',MESSAGE='Progress phases overlap';
     END IF;
   END IF;
   target:=jsonb_build_object('id',id,'owner_id',u,'start_date',first_day,'end_date',last_day,
     'name',nm,'objective',objective,'note',note,'version',v+1,'deleted',deleting);
 END IF;
 RETURN jsonb_build_object('target',target,'warnings',warnings);
END;$f$;

CREATE FUNCTION noura_progress_api.apply_target(u uuid, op text, target jsonb, expected integer) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='' SET timezone='UTC' AS $f$
#variable_conflict use_variable
DECLARE id uuid; deleted_stamp timestamptz;
BEGIN
 IF op='preference_set' THEN
   IF expected=0 THEN
     INSERT INTO noura_progress_private.account_preferences(owner_id,timezone_iana,version)
       VALUES(u,target->>'timezone',1);
   ELSE
     UPDATE noura_progress_private.account_preferences SET timezone_iana=target->>'timezone',version=expected+1,updated_at=clock_timestamp()
       WHERE owner_id=u AND version=expected;
     IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='PQ002',MESSAGE='Progress preference conflict'; END IF;
   END IF;
   RETURN;
 END IF;
 id:=(target->>'id')::uuid;
 deleted_stamp:=CASE WHEN (target->>'deleted')::boolean THEN clock_timestamp() ELSE NULL END;
 IF left(op,7)='metric_' THEN
   IF expected=0 THEN
     INSERT INTO noura_progress_private.daily_metrics(id,owner_id,metric_date,timezone_snapshot,version,weight_kg,waist_cm)
       VALUES(id,u,(target->>'date')::date,target->>'timezone_snapshot',1,(target->>'weight_kg')::numeric,(target->>'waist_cm')::numeric);
   ELSE
     UPDATE noura_progress_private.daily_metrics SET version=expected+1,weight_kg=(target->>'weight_kg')::numeric,
       waist_cm=(target->>'waist_cm')::numeric,deleted_at=deleted_stamp,updated_at=clock_timestamp()
       WHERE owner_id=u AND daily_metrics.id=id AND version=expected;
     IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='PQ002',MESSAGE='Progress metric conflict'; END IF;
   END IF;
 ELSE
   IF expected=0 THEN
     INSERT INTO noura_progress_private.goal_phases(id,owner_id,start_date,end_date,name,objective,note,version)
       VALUES(id,u,(target->>'start_date')::date,(target->>'end_date')::date,target->>'name',target->>'objective',target->>'note',1);
   ELSE
     UPDATE noura_progress_private.goal_phases SET start_date=(target->>'start_date')::date,end_date=(target->>'end_date')::date,
       name=target->>'name',objective=target->>'objective',note=target->>'note',version=expected+1,
       deleted_at=deleted_stamp,updated_at=clock_timestamp() WHERE owner_id=u AND goal_phases.id=id AND version=expected;
     IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='PQ002',MESSAGE='Progress phase conflict'; END IF;
   END IF;
 END IF;
END;$f$;

-- Sole privileged entry point. Owner-wide lock serializes writes and complete
-- reads; hash collisions only serialize unrelated owners, never mix their rows.
CREATE FUNCTION noura_progress_api.dispatch(action text, command_key uuid, envelope text,
 confirmation jsonb, first_day date, last_day date, request_nonce uuid) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path='' SET timezone='UTC' SET lock_timeout='5s' AS $f$
DECLARE u uuid; sid uuid; context jsonb; body jsonb; j jsonb; prep jsonb; target jsonb; stored_target jsonb;
 r noura_progress_private.mutation_receipts%ROWTYPE; p noura_progress_private.previews%ROWTYPE;
 no_receipt boolean:=false; proof_hash text; op text; stamp timestamptz; output jsonb;
BEGIN
 u:=noura_progress_api.owner();
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Progress API requires read committed isolation';
 END IF;
 IF request_nonce IS NULL OR action IS NULL OR action NOT IN('context','read','preview','execute','lookup') THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Progress request invalid';
 END IF;
 IF action IN('context','read') THEN
   PERFORM pg_advisory_xact_lock_shared(hashtextextended('noura-progress-v1:'||u::text,0));
 ELSE
   PERFORM pg_advisory_xact_lock(hashtextextended('noura-progress-v1:'||u::text,0));
 END IF;
 IF noura_progress_api.owner() IS DISTINCT FROM u THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable';
 END IF;
 sid:=noura_progress_api.uid(auth.jwt()->'session_id');
 IF action='context' THEN
   body:=noura_progress_api.context(u);
 ELSIF action='read' THEN
   body:=jsonb_build_object('snapshot',noura_progress_api.snapshot(u,first_day,last_day),'context',noura_progress_api.context(u));
 ELSE
   IF command_key IS NULL THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Progress command key required'; END IF;
   SELECT * INTO r FROM noura_progress_private.mutation_receipts q WHERE q.owner_id=u AND q.command_key=dispatch.command_key;
   no_receipt:=r.command_key IS NULL;
   IF NOT no_receipt THEN
     IF r.canonical_envelope IS DISTINCT FROM envelope OR
       (action='execute' AND (confirmation IS NULL OR
        encode(sha256(convert_to(confirmation::text,'UTF8')),'hex') IS DISTINCT FROM r.result_snapshot->>'confirmation_sha256')) THEN
       body:=jsonb_build_object('outcome','unknown','known_not_applied',false);
     ELSE
       body:=jsonb_build_object('outcome','applied','replayed',true,'saved',r.result_snapshot->'saved');
     END IF;
   ELSE
     IF envelope IS NULL OR octet_length(envelope) NOT BETWEEN 2 AND 16384 OR
        NOT (envelope IS JSON OBJECT WITH UNIQUE KEYS) THEN
       RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress envelope invalid';
     END IF;
     j:=envelope::jsonb;
     -- No receipt now does not prove an earlier network request can never arrive.
     IF action='lookup' THEN
       body:=jsonb_build_object('outcome','not_found','known_not_applied',false);
     ELSE
       prep:=noura_progress_api.prepare(u,j);target:=prep->'target';op:=j->>'operation';
       IF action='preview' THEN
         SELECT * INTO p FROM noura_progress_private.previews q WHERE q.owner_id=u
           AND q.command_key=dispatch.command_key AND q.canonical_envelope=envelope AND q.session_id=sid
           AND q.expires_at>clock_timestamp() AND q.warning_set=prep->'warnings' ORDER BY issued_at DESC,id LIMIT 1;
         IF NOT FOUND THEN
           stamp:=clock_timestamp();
           INSERT INTO noura_progress_private.previews(id,owner_id,command_key,contract_version,operation,
             canonical_envelope,expected_version,warning_set,issued_at,expires_at,session_id)
           VALUES(gen_random_uuid(),u,command_key,'noura-progress-server-v1',op,envelope,
             (j->>'expected_version')::integer,prep->'warnings',stamp,stamp+interval '5 minutes',sid) RETURNING * INTO p;
         END IF;
         body:=jsonb_build_object('outcome','preview','target',target,'warnings',prep->'warnings',
           'confirmation',jsonb_build_object('preview_id',p.id,'secret',p.confirmation_secret),
           'issued_at',p.issued_at,'expires_at',p.expires_at);
       ELSE
         PERFORM noura_progress_api.shape(confirmation,ARRAY['preview_id','secret'],ARRAY['preview_id','secret']);
         SELECT * INTO p FROM noura_progress_private.previews q WHERE q.owner_id=u AND q.id=noura_progress_api.uid(confirmation->'preview_id')
           AND q.command_key=dispatch.command_key AND q.canonical_envelope=envelope AND q.session_id=sid
           AND q.confirmation_secret=noura_progress_api.uid(confirmation->'secret') FOR UPDATE;
         IF NOT FOUND OR p.expires_at<=clock_timestamp() OR p.warning_set<>prep->'warnings' THEN
           RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress confirmation unavailable';
         END IF;
         IF noura_progress_api.owner() IS DISTINCT FROM u THEN
           RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable';
         END IF;
         -- Recheck date/context/version and expiry after every possible wait.
         prep:=noura_progress_api.prepare(u,j);target:=prep->'target';
         IF p.expires_at<=clock_timestamp() OR p.warning_set<>prep->'warnings' THEN
           RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress confirmation expired';
         END IF;
         PERFORM noura_progress_api.apply_target(u,op,target,(j->>'expected_version')::integer);
         IF op='preference_set' THEN
           SELECT jsonb_build_object('timezone',timezone_iana,'version',version) INTO stored_target
             FROM noura_progress_private.account_preferences WHERE owner_id=u;
         ELSIF left(op,7)='metric_' THEN
           SELECT noura_progress_api.metric_json(m) INTO stored_target FROM noura_progress_private.daily_metrics m
             WHERE owner_id=u AND id=(target->>'id')::uuid;
         ELSE
           SELECT noura_progress_api.phase_json(ph) INTO stored_target FROM noura_progress_private.goal_phases ph
             WHERE owner_id=u AND id=(target->>'id')::uuid;
         END IF;
         IF stored_target IS DISTINCT FROM target THEN
           RAISE EXCEPTION 'Progress stored result differs from confirmed target';
         END IF;
         proof_hash:=encode(sha256(convert_to(confirmation::text,'UTF8')),'hex');
         INSERT INTO noura_progress_private.mutation_receipts(owner_id,command_key,contract_version,operation,canonical_envelope,result_snapshot)
           VALUES(u,command_key,'noura-progress-server-v1',op,envelope,jsonb_build_object('saved',stored_target,'confirmation_sha256',proof_hash));
         body:=jsonb_build_object('outcome','applied','replayed',false,'saved',stored_target);
       END IF;
     END IF;
   END IF;
 END IF;
 output:=jsonb_build_object('protocol','noura-progress-api-v1','action',action,'owner_id',u,
   'request_nonce',request_nonce,'body',body);
 IF action IN('preview','execute','lookup') THEN
   output:=output||jsonb_build_object('command_key',command_key,'canonical_envelope',envelope);
 END IF;
 -- A constraint/receipt wait can outlive the earlier authorization check. A
 -- failure here rolls back business DML and receipt together. This is not a
 -- guarantee that COMMIT/network delivery finishes before a token deadline.
 IF noura_progress_api.owner() IS DISTINCT FROM u THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable';
 END IF;
 RETURN output;
EXCEPTION WHEN SQLSTATE 'PQ001' OR SQLSTATE 'PQ002' OR unique_violation OR exclusion_violation THEN
 -- Roll back this dispatch's preview/business/receipt effects before rejection.
 -- Never downgrade auth/serialization/transport/internal failures to no-write.
 IF u IS NULL OR NOT no_receipt OR action NOT IN('preview','execute','lookup') THEN RAISE; END IF;
 RETURN jsonb_build_object('protocol','noura-progress-api-v1','action',action,'owner_id',u,'request_nonce',request_nonce,
   'command_key',command_key,'canonical_envelope',envelope,'body',jsonb_build_object('outcome','rejected',
   'known_not_applied',true,'stale',SQLSTATE IN('PQ002','23505','23P01')));
END;$f$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA noura_progress_api FROM PUBLIC,anon,authenticated;
GRANT USAGE ON SCHEMA noura_progress_api TO authenticated;
GRANT EXECUTE ON FUNCTION noura_progress_api.dispatch(text,uuid,text,jsonb,date,date,uuid) TO authenticated;
CREATE FUNCTION public.read_progress_context(p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT noura_progress_api.dispatch('context',NULL,NULL,NULL,NULL,NULL,p_request_nonce);$f$;
CREATE FUNCTION public.read_progress_snapshot(p_from date,p_to date,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT noura_progress_api.dispatch('read',NULL,NULL,NULL,p_from,p_to,p_request_nonce);$f$;
CREATE FUNCTION public.preview_progress_mutation(p_command_key uuid,p_canonical_envelope text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT noura_progress_api.dispatch('preview',p_command_key,p_canonical_envelope,NULL,NULL,NULL,p_request_nonce);$f$;
CREATE FUNCTION public.execute_progress_mutation(p_command_key uuid,p_canonical_envelope text,p_confirmation jsonb,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT noura_progress_api.dispatch('execute',p_command_key,p_canonical_envelope,p_confirmation,NULL,NULL,p_request_nonce);$f$;
CREATE FUNCTION public.lookup_progress_receipt(p_command_key uuid,p_canonical_envelope text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$
 SELECT noura_progress_api.dispatch('lookup',p_command_key,p_canonical_envelope,NULL,NULL,NULL,p_request_nonce);$f$;
REVOKE ALL ON FUNCTION public.read_progress_context(uuid),public.read_progress_snapshot(date,date,uuid),
 public.preview_progress_mutation(uuid,text,uuid),public.execute_progress_mutation(uuid,text,jsonb,uuid),
 public.lookup_progress_receipt(uuid,text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.read_progress_context(uuid),public.read_progress_snapshot(date,date,uuid),
 public.preview_progress_mutation(uuid,text,uuid),public.execute_progress_mutation(uuid,text,jsonb,uuid),
 public.lookup_progress_receipt(uuid,text,uuid) TO authenticated;
COMMIT;
