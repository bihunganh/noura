-- PROPOSAL / NOT APPLIED. Private empty foundation, NO exposed API or Storage.
-- Requires separately reviewed btree_gist installation in extensions schema.
-- Does not implement session authorization, preview/execute/replay, photo quota,
-- calendar witness/future-date guard, upload or physical deletion.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path = pg_catalog, extensions;
DO $guard$
BEGIN
  IF current_user <> 'postgres' OR to_regclass('public.profiles') IS NULL
      OR NOT EXISTS (SELECT 1 FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace
                     WHERE e.extname='btree_gist' AND n.nspname='extensions') THEN
    RAISE EXCEPTION 'Progress foundation requires reviewed prerequisites/administrator';
  END IF;
  IF to_regnamespace('noura_progress_private') IS NOT NULL
      OR EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                 WHERE n.nspname='public' AND c.relname LIKE 'progress\_%' ESCAPE '\') THEN
    RAISE EXCEPTION 'Progress objects exist; reconcile before apply';
  END IF;
END;$guard$;

CREATE SCHEMA noura_progress_private AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA noura_progress_private FROM PUBLIC, anon, authenticated;

CREATE TABLE noura_progress_private.goal_phases (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  start_date date NOT NULL CHECK (start_date BETWEEN DATE '1900-01-01' AND DATE '2100-12-31'),
  end_date date NOT NULL CHECK (end_date BETWEEN DATE '1900-01-01' AND DATE '2100-12-31'),
  name text NOT NULL CHECK (name=btrim(name) AND char_length(name) BETWEEN 1 AND 80),
  objective text NOT NULL CHECK (objective=btrim(objective) AND char_length(objective) BETWEEN 1 AND 500),
  note text NOT NULL DEFAULT '' CHECK (note=btrim(note) AND char_length(note)<=1000),
  version integer NOT NULL CHECK (version>=1),
  deleted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (start_date<=end_date),
  UNIQUE(owner_id,id),
  EXCLUDE USING gist (owner_id extensions.gist_uuid_ops WITH =,
    daterange(start_date,end_date,'[]') WITH &&) WHERE (deleted_at IS NULL)
);
CREATE INDEX progress_phases_owner_date_idx ON noura_progress_private.goal_phases(owner_id,start_date,id);

CREATE TABLE noura_progress_private.daily_metrics (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  metric_date date NOT NULL CHECK (metric_date BETWEEN DATE '1900-01-01' AND DATE '2100-12-31'),
  timezone_snapshot text NOT NULL CHECK (char_length(timezone_snapshot) BETWEEN 1 AND 160 AND
    (timezone_snapshot='UTC' OR timezone_snapshot ~ '^[A-Za-z_]+(/[A-Za-z0-9_+.-]+)+$') AND
    timezone_snapshot !~ '^(posix|right)/'),
  -- Unconstrained NUMERIC + explicit scale check avoids numeric(6,2) silently
  -- rounding a third decimal before a CHECK can reject it.
  weight_kg numeric CHECK (weight_kg>0 AND weight_kg<=1000 AND weight_kg=trunc(weight_kg,2)),
  waist_cm numeric CHECK (waist_cm>0 AND waist_cm<=1000 AND waist_cm=trunc(waist_cm,2)),
  version integer NOT NULL CHECK (version>=1),
  deleted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(owner_id,metric_date),
  UNIQUE(owner_id,id),
  CHECK ((deleted_at IS NULL AND (weight_kg IS NOT NULL OR waist_cm IS NOT NULL)) OR
    (deleted_at IS NOT NULL AND weight_kg IS NULL AND waist_cm IS NULL))
);

CREATE TABLE noura_progress_private.photos (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  photo_date date NOT NULL CHECK (photo_date BETWEEN DATE '1900-01-01' AND DATE '2100-12-31'),
  timezone_snapshot text NOT NULL CHECK (char_length(timezone_snapshot) BETWEEN 1 AND 160 AND
    (timezone_snapshot='UTC' OR timezone_snapshot ~ '^[A-Za-z_]+(/[A-Za-z0-9_+.-]+)+$') AND
    timezone_snapshot !~ '^(posix|right)/'),
  object_key text NOT NULL UNIQUE CHECK (object_key=owner_id::text||'/'||id::text||'.jpg'),
  state text NOT NULL CHECK (state IN ('reserved','uploading','processing','ready','failed','delete_pending','deleted')),
  version integer NOT NULL CHECK (version>=1),
  stored_bytes integer CHECK (stored_bytes BETWEEN 1 AND 5242880),
  pixel_width integer CHECK (pixel_width BETWEEN 1 AND 2048),
  pixel_height integer CHECK (pixel_height BETWEEN 1 AND 2048),
  content_sha256 text CHECK (content_sha256 ~ '^[0-9a-f]{64}$'),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(owner_id,id),
  CHECK (state<>'ready' OR (stored_bytes IS NOT NULL AND pixel_width IS NOT NULL AND
    pixel_height IS NOT NULL AND content_sha256 IS NOT NULL))
);
CREATE INDEX progress_photos_owner_date_idx ON noura_progress_private.photos(owner_id,photo_date,id);
CREATE INDEX progress_photos_owner_state_idx ON noura_progress_private.photos(owner_id,state);

CREATE TABLE noura_progress_private.account_preferences (
  owner_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE RESTRICT,
  timezone_iana text NOT NULL CHECK (char_length(timezone_iana) BETWEEN 1 AND 160 AND
    (timezone_iana='UTC' OR timezone_iana ~ '^[A-Za-z_]+(/[A-Za-z0-9_+.-]+)+$') AND
    timezone_iana !~ '^(posix|right)/'),
  version integer NOT NULL CHECK (version>=1),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE noura_progress_private.previews (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  command_key uuid NOT NULL,
  contract_version text NOT NULL CHECK (contract_version='noura-progress-server-v1'),
  operation text NOT NULL CHECK (operation IN ('phase_create','phase_patch','phase_delete','phase_restore',
    'metric_create','metric_patch','metric_delete','metric_restore')),
  canonical_envelope text NOT NULL CHECK (octet_length(canonical_envelope) BETWEEN 2 AND 16384),
  expected_version integer NOT NULL CHECK (expected_version>=0),
  warning_set jsonb NOT NULL CHECK (jsonb_typeof(warning_set)='array'),
  issued_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  CHECK (expires_at>issued_at AND expires_at<=issued_at+INTERVAL '5 minutes'),
  UNIQUE(owner_id,id)
);
CREATE INDEX progress_previews_owner_command_idx ON noura_progress_private.previews(owner_id,command_key);

CREATE TABLE noura_progress_private.mutation_receipts (
  owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  command_key uuid NOT NULL,
  contract_version text NOT NULL CHECK (contract_version='noura-progress-server-v1'),
  operation text NOT NULL CHECK (operation IN ('phase_create','phase_patch','phase_delete','phase_restore',
    'metric_create','metric_patch','metric_delete','metric_restore')),
  canonical_envelope text NOT NULL CHECK (octet_length(canonical_envelope) BETWEEN 2 AND 16384),
  result_snapshot jsonb NOT NULL CHECK (jsonb_typeof(result_snapshot)='object'),
  applied_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(owner_id,command_key)
);

ALTER TABLE noura_progress_private.goal_phases ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_progress_private.daily_metrics ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_progress_private.photos ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_progress_private.account_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_progress_private.previews ENABLE ROW LEVEL SECURITY;
ALTER TABLE noura_progress_private.mutation_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA noura_progress_private FROM PUBLIC, anon, authenticated;
-- No client policy/grant/API. Future privileged dispatcher must derive owner
-- from verified auth/session/profile, validate exact shape and lock/CAS/replay.
COMMIT;
