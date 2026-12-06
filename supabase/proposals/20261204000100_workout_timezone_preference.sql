-- DRAFT / NOT APPLIED. Account-default behavior approved 04/12/2026;
-- deployment/schema/security review and remote apply are NOT approved by that.
-- Independent of the Workout foundation; never updates saved Workout sessions.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';
DO $guard$
BEGIN
  IF current_user <> 'postgres' OR to_regclass('public.profiles') IS NULL
     OR to_regprocedure('auth.uid()') IS NULL THEN
    RAISE EXCEPTION 'Timezone preference prerequisites unavailable';
  END IF;
  IF to_regnamespace('noura_workout_preferences') IS NOT NULL
     OR to_regprocedure('public.read_workout_timezone()') IS NOT NULL
     OR to_regprocedure('public.set_workout_timezone(text,integer)') IS NOT NULL THEN
    RAISE EXCEPTION 'Timezone preference objects already exist; reconcile first';
  END IF;
END;
$guard$;

CREATE SCHEMA noura_workout_preferences AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA noura_workout_preferences FROM PUBLIC, anon, authenticated;
CREATE TABLE noura_workout_preferences.account_defaults (
  owner_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  timezone_iana text NOT NULL CHECK (timezone_iana = btrim(timezone_iana) AND char_length(timezone_iana) BETWEEN 1 AND 160),
  version integer NOT NULL CHECK (version BETWEEN 1 AND 2147483647),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE noura_workout_preferences.account_defaults ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE noura_workout_preferences.account_defaults FROM PUBLIC, anon, authenticated;
-- No client table privileges/policies. Narrow unexposed definer functions below
-- are the ONLY access path, deriving owner from auth.uid(), never a parameter.

CREATE FUNCTION noura_workout_preferences.valid_zone(p_zone text) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $fn$
  SELECT p_zone IS NOT NULL AND p_zone = pg_catalog.btrim(p_zone)
    AND pg_catalog.char_length(p_zone) BETWEEN 1 AND 160
    AND (p_zone = 'UTC' OR p_zone ~ '^[A-Za-z_]+(/[A-Za-z0-9_+.-]+)+$')
    AND p_zone !~ '^(posix|right)/'
    AND EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_zone);
$fn$;

CREATE FUNCTION noura_workout_preferences.read_default() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' SET timezone = 'UTC'
AS $fn$
DECLARE
  v_owner uuid := auth.uid();
  v_row noura_workout_preferences.account_defaults%ROWTYPE;
BEGIN
  IF v_owner IS NULL THEN RAISE EXCEPTION USING ERRCODE='28000', MESSAGE='Authentication required'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=v_owner
      AND p.onboarding_completed_at IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.regexp_replace(p.nickname, '^[[:space:]]+|[[:space:]]+$', '', 'g')) BETWEEN 2 AND 24) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Complete profile required';
  END IF;
  SELECT * INTO v_row FROM noura_workout_preferences.account_defaults WHERE owner_id=v_owner;
  IF NOT FOUND THEN
    RETURN pg_catalog.jsonb_build_object('owner_id',v_owner,'timezone_iana',NULL,'version',0,'updated_at',NULL);
  END IF;
  IF NOT noura_workout_preferences.valid_zone(v_row.timezone_iana) THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Timezone unavailable';
  END IF;
  RETURN pg_catalog.to_jsonb(v_row);
END;
$fn$;

CREATE FUNCTION noura_workout_preferences.set_default(p_zone text, p_expected integer) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' SET timezone = 'UTC'
AS $fn$
DECLARE
  v_owner uuid := auth.uid();
  v_row noura_workout_preferences.account_defaults%ROWTYPE;
BEGIN
  IF v_owner IS NULL THEN RAISE EXCEPTION USING ERRCODE='28000', MESSAGE='Authentication required'; END IF;
  -- Lock profile while checking completeness so a concurrent profile update
  -- cannot invalidate this precondition before the preference write commits.
  PERFORM 1 FROM public.profiles p WHERE p.id=v_owner
    AND p.onboarding_completed_at IS NOT NULL
    AND pg_catalog.char_length(pg_catalog.regexp_replace(p.nickname, '^[[:space:]]+|[[:space:]]+$', '', 'g')) BETWEEN 2 AND 24
    FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Complete profile required'; END IF;
  IF p_expected IS NULL OR p_expected < 0 OR NOT noura_workout_preferences.valid_zone(p_zone) THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid timezone preference';
  END IF;
  IF p_expected = 0 THEN
    INSERT INTO noura_workout_preferences.account_defaults(owner_id,timezone_iana,version)
      VALUES(v_owner,p_zone,1) ON CONFLICT(owner_id) DO NOTHING RETURNING * INTO v_row;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='Preference version changed'; END IF;
    RETURN pg_catalog.to_jsonb(v_row);
  END IF;
  SELECT * INTO v_row FROM noura_workout_preferences.account_defaults WHERE owner_id=v_owner FOR UPDATE;
  IF NOT FOUND OR v_row.version <> p_expected THEN
    RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='Preference version changed';
  END IF;
  IF v_row.timezone_iana = p_zone THEN RETURN pg_catalog.to_jsonb(v_row); END IF;
  IF v_row.version = 2147483647 THEN
    RAISE EXCEPTION USING ERRCODE='22003', MESSAGE='Preference version exhausted';
  END IF;
  UPDATE noura_workout_preferences.account_defaults SET timezone_iana=p_zone,
    version=version+1, updated_at=pg_catalog.clock_timestamp() WHERE owner_id=v_owner RETURNING * INTO v_row;
  RETURN pg_catalog.to_jsonb(v_row);
END;
$fn$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA noura_workout_preferences FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA noura_workout_preferences TO authenticated;
GRANT EXECUTE ON FUNCTION noura_workout_preferences.read_default() TO authenticated;
GRANT EXECUTE ON FUNCTION noura_workout_preferences.set_default(text,integer) TO authenticated;

CREATE FUNCTION public.read_workout_timezone() RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $fn$ SELECT noura_workout_preferences.read_default(); $fn$;
CREATE FUNCTION public.set_workout_timezone(p_timezone_iana text, p_expected_version integer) RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path = ''
AS $fn$ SELECT noura_workout_preferences.set_default(p_timezone_iana,p_expected_version); $fn$;
REVOKE ALL ON FUNCTION public.read_workout_timezone() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.set_workout_timezone(text,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.read_workout_timezone() TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_workout_timezone(text,integer) TO authenticated;
COMMIT;
