-- DRAFT / NOT APPLIED. Read-only extension of timezone-preference proposal.
-- No clock/owner parameter exposed to clients; no data or prior function changes.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';
DO $guard$
BEGIN
  IF current_user <> 'postgres' OR to_regclass('public.profiles') IS NULL
     OR to_regprocedure('noura_workout_preferences.valid_zone(text)') IS NULL THEN
    RAISE EXCEPTION 'Calendar prerequisites unavailable';
  END IF;
  IF to_regprocedure('public.read_workout_calendar(text,uuid)') IS NOT NULL
     OR to_regprocedure('noura_workout_preferences.calendar_window(text,timestamp with time zone)') IS NOT NULL
     OR to_regprocedure('noura_workout_preferences.read_calendar(text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION 'Calendar objects already exist; reconcile first';
  END IF;
END;
$guard$;

-- Nonexposed, owner-only deterministic clock input for local tests. IANA/tzdata
-- transitions and civil midnights have whole-second resolution. Check EVERY UTC
-- second for at most 5 minutes; stop BEFORE first differing local date. This
-- avoids assuming all days last24h or that ambiguous local midnight chooses its
-- earliest occurrence (e.g. Havana), and handles dateline/skipped civil dates.
CREATE FUNCTION noura_workout_preferences.calendar_window(p_zone text,p_at timestamptz) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='' SET timezone='UTC'
AS $fn$
DECLARE
  v_day date;
  v_base timestamptz;
  v_until timestamptz;
  v_candidate timestamptz;
  i integer;
BEGIN
  IF p_at IS NULL OR NOT pg_catalog.isfinite(p_at) OR NOT noura_workout_preferences.valid_zone(p_zone) THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Calendar input unavailable';
  END IF;
  v_day := (p_at AT TIME ZONE p_zone)::date;
  v_base := pg_catalog.date_trunc('second',p_at);
  v_until := v_base + interval '300 seconds';
  FOR i IN 1..300 LOOP
    v_candidate := v_base + i * interval '1 second';
    IF (v_candidate AT TIME ZONE p_zone)::date <> v_day THEN
      v_until := v_candidate;
      EXIT;
    END IF;
  END LOOP;
  RETURN pg_catalog.jsonb_build_object('protocol_version','noura-workout-calendar-v1',
    'timezone_iana',p_zone,'today',v_day,'issued_at',p_at,'valid_until',v_until);
END;
$fn$;

CREATE FUNCTION noura_workout_preferences.read_calendar(p_zone text,p_nonce uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='UTC'
AS $fn$
DECLARE v_owner uuid := auth.uid();
BEGIN
  IF v_owner IS NULL THEN RAISE EXCEPTION USING ERRCODE='28000', MESSAGE='Authentication required'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=v_owner
      AND p.onboarding_completed_at IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.regexp_replace(p.nickname,'^[[:space:]]+|[[:space:]]+$','','g')) BETWEEN 2 AND 24) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Complete profile required';
  END IF;
  IF p_nonce IS NULL THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Request nonce required'; END IF;
  RETURN noura_workout_preferences.calendar_window(p_zone,pg_catalog.statement_timestamp())
    || pg_catalog.jsonb_build_object('owner_id',v_owner,'request_nonce',p_nonce);
END;
$fn$;

REVOKE ALL ON FUNCTION noura_workout_preferences.calendar_window(text,timestamptz) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION noura_workout_preferences.read_calendar(text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION noura_workout_preferences.read_calendar(text,uuid) TO authenticated;
CREATE FUNCTION public.read_workout_calendar(p_timezone_iana text,p_request_nonce uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $fn$ SELECT noura_workout_preferences.read_calendar(p_timezone_iana,p_request_nonce); $fn$;
REVOKE ALL ON FUNCTION public.read_workout_calendar(text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.read_workout_calendar(text,uuid) TO authenticated;
COMMIT;
