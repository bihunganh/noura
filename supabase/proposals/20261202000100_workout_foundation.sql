-- DRAFT / NOT APPLIED. Kept outside migrations pending remote preflight/review.
-- Foundation only: empty tables + owner/catalog SELECT. NO runtime write RPC.
-- This does not implement completion/count/timezone/PR/confirmation semantics.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

DO $guard$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Workout foundation requires the reviewed administrator context';
  END IF;
  IF to_regclass('public.profiles') IS NULL
     OR to_regprocedure('auth.uid()') IS NULL
     OR to_regprocedure('pg_catalog.gen_random_uuid()') IS NULL THEN
    RAISE EXCEPTION 'Workout foundation prerequisites are absent';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_namespace WHERE nspname = 'noura_workout_private')
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relname LIKE 'workout\_%' ESCAPE '\'
     ) OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public' AND p.proname LIKE 'workout\_%' ESCAPE '\'
     ) THEN
    RAISE EXCEPTION 'Workout objects already exist; stop for reconciliation';
  END IF;
END;
$guard$;

CREATE SCHEMA noura_workout_private AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA noura_workout_private FROM PUBLIC, anon, authenticated;

CREATE TABLE public.workout_exercises (
  id text PRIMARY KEY CHECK (id ~ '^[a-z0-9][a-z0-9._-]{0,159}$'),
  display_name text NOT NULL CHECK (display_name = btrim(display_name) AND char_length(display_name) BETWEEN 1 AND 160),
  catalog_version text NOT NULL CHECK (catalog_version = btrim(catalog_version) AND char_length(catalog_version) BETWEEN 1 AND 160),
  retired boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.workout_exercise_bases (
  exercise_id text NOT NULL REFERENCES public.workout_exercises(id) ON DELETE RESTRICT,
  id text NOT NULL CHECK (id = btrim(id) AND char_length(id) BETWEEN 1 AND 160),
  basis_label text NOT NULL CHECK (basis_label = btrim(basis_label) AND char_length(basis_label) BETWEEN 1 AND 160),
  load_mode text NOT NULL CHECK (load_mode IN ('externalTotal', 'repsOnly')),
  allowed_sides text[] NOT NULL CHECK (
    array_ndims(allowed_sides) = 1 AND cardinality(allowed_sides) BETWEEN 1 AND 3
    AND array_position(allowed_sides, NULL) IS NULL
    AND allowed_sides <@ ARRAY['bilateral', 'left', 'right']::text[]
    AND cardinality(allowed_sides) =
      (('bilateral' = ANY(allowed_sides))::integer +
       ('left' = ANY(allowed_sides))::integer + ('right' = ANY(allowed_sides))::integer)
  ),
  retired boolean NOT NULL DEFAULT false,
  PRIMARY KEY (exercise_id, id)
);

CREATE TABLE public.workout_sessions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  workout_date date NOT NULL,
  timezone_iana text NOT NULL CHECK (timezone_iana = btrim(timezone_iana) AND char_length(timezone_iana) BETWEEN 1 AND 160),
  title text NOT NULL DEFAULT '' CHECK (title = btrim(title) AND char_length(title) <= 160),
  status text NOT NULL CHECK (status IN ('draft', 'completed')),
  version integer NOT NULL DEFAULT 1 CHECK (version >= 1),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (owner_id, id)
);
CREATE INDEX workout_sessions_owner_date_idx ON public.workout_sessions(owner_id, workout_date, id);

CREATE TABLE public.workout_session_exercises (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  owner_id uuid NOT NULL,
  session_id uuid NOT NULL,
  exercise_id text NOT NULL,
  basis_id text NOT NULL,
  display_name_snapshot text NOT NULL CHECK (display_name_snapshot = btrim(display_name_snapshot) AND char_length(display_name_snapshot) BETWEEN 1 AND 160),
  catalog_version_snapshot text NOT NULL CHECK (catalog_version_snapshot = btrim(catalog_version_snapshot) AND char_length(catalog_version_snapshot) BETWEEN 1 AND 160),
  load_mode_snapshot text NOT NULL CHECK (load_mode_snapshot IN ('externalTotal', 'repsOnly')),
  side text NOT NULL CHECK (side IN ('bilateral', 'left', 'right')),
  position integer NOT NULL CHECK (position BETWEEN 0 AND 49),
  FOREIGN KEY (owner_id, session_id) REFERENCES public.workout_sessions(owner_id, id) ON DELETE CASCADE,
  FOREIGN KEY (exercise_id, basis_id) REFERENCES public.workout_exercise_bases(exercise_id, id) ON DELETE RESTRICT,
  UNIQUE (owner_id, session_id, id, load_mode_snapshot),
  UNIQUE (session_id, position)
);
CREATE INDEX workout_session_exercises_basis_idx ON public.workout_session_exercises(exercise_id, basis_id);

CREATE TABLE public.workout_sets (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  owner_id uuid NOT NULL,
  session_id uuid NOT NULL,
  entry_id uuid NOT NULL,
  load_mode text NOT NULL CHECK (load_mode IN ('externalTotal', 'repsOnly')),
  kind text NOT NULL CHECK (kind IN ('working', 'warmup')),
  performed boolean NOT NULL,
  load_kg numeric(6,2),
  reps integer CHECK (reps BETWEEN 1 AND 1000),
  position integer NOT NULL CHECK (position BETWEEN 0 AND 99),
  CHECK ((load_mode = 'repsOnly' AND load_kg IS NULL) OR
         (load_mode = 'externalTotal' AND (load_kg IS NULL OR (load_kg > 0 AND load_kg <= 1000)))),
  CHECK (load_kg IS NULL OR load_kg::text NOT IN ('NaN', 'Infinity', '-Infinity')),
  FOREIGN KEY (owner_id, session_id, entry_id, load_mode)
    REFERENCES public.workout_session_exercises(owner_id, session_id, id, load_mode_snapshot) ON DELETE CASCADE,
  UNIQUE (session_id, entry_id, position)
);
CREATE INDEX workout_sets_owner_entry_idx ON public.workout_sets(owner_id, session_id, entry_id, load_mode);

-- Protected operational metadata, not business workout data. A future preview
-- RPC may create one immutable challenge per owner/key before user confirms.
-- Future save MUST recheck this binding itself; no public write bypass allowed.
CREATE TABLE noura_workout_private.workout_previews (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  command_key uuid NOT NULL,
  contract_version text NOT NULL CHECK (contract_version = 'noura-workout-v2'),
  canonical_envelope text NOT NULL CHECK (octet_length(canonical_envelope) BETWEEN 2 AND 1048576 AND jsonb_typeof(canonical_envelope::jsonb) = 'object'),
  warning_signature text NOT NULL CHECK (octet_length(warning_signature) BETWEEN 2 AND 262144 AND jsonb_typeof(warning_signature::jsonb) = 'array'),
  issued_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  CHECK (expires_at > issued_at AND expires_at <= issued_at + interval '5 minutes'),
  UNIQUE (owner_id, command_key)
);

-- Receipt is independent of challenge retention; replay returns original result.
-- No FK from receipt to ephemeral preview, or to a deletable workout session.
CREATE TABLE noura_workout_private.workout_mutation_receipts (
  owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  command_key uuid NOT NULL,
  operation text NOT NULL CHECK (operation = 'save_session'),
  contract_version text NOT NULL CHECK (contract_version IN ('noura-workout-v1', 'noura-workout-v2')),
  canonical_envelope text NOT NULL CHECK (octet_length(canonical_envelope) BETWEEN 2 AND 1048576 AND jsonb_typeof(canonical_envelope::jsonb) = 'object'),
  original_response jsonb NOT NULL CHECK (jsonb_typeof(original_response) = 'object' AND octet_length(original_response::text) <= 1048576),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (owner_id, command_key)
);

ALTER TABLE public.workout_exercises ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workout_exercise_bases ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workout_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workout_session_exercises ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workout_sets ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_workout_private.workout_previews ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_workout_private.workout_mutation_receipts ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.workout_exercises, public.workout_exercise_bases,
  public.workout_sessions, public.workout_session_exercises, public.workout_sets
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE noura_workout_private.workout_previews,
  noura_workout_private.workout_mutation_receipts FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.workout_exercises TO authenticated;
GRANT SELECT ON TABLE public.workout_exercise_bases TO authenticated;
GRANT SELECT ON TABLE public.workout_sessions TO authenticated;
GRANT SELECT ON TABLE public.workout_session_exercises TO authenticated;
GRANT SELECT ON TABLE public.workout_sets TO authenticated;

CREATE POLICY workout_exercises_select ON public.workout_exercises FOR SELECT TO authenticated USING (NOT retired);
CREATE POLICY workout_bases_select ON public.workout_exercise_bases FOR SELECT TO authenticated
  USING (NOT retired AND EXISTS (SELECT 1 FROM public.workout_exercises e WHERE e.id = exercise_id AND NOT e.retired));
CREATE POLICY workout_sessions_select ON public.workout_sessions FOR SELECT TO authenticated USING ((SELECT auth.uid()) = owner_id);
CREATE POLICY workout_entries_select ON public.workout_session_exercises FOR SELECT TO authenticated USING ((SELECT auth.uid()) = owner_id);
CREATE POLICY workout_sets_select ON public.workout_sets FOR SELECT TO authenticated USING ((SELECT auth.uid()) = owner_id);

COMMIT;
