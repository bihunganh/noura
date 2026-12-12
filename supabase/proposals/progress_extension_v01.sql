-- NON-APPLIED PROPOSAL. Only btree_gist in existing extensions schema.
-- Must be a separately reviewed part of the DEV M3 apply scope.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $guard$
BEGIN
 IF current_user<>'postgres' OR to_regnamespace('extensions') IS NULL
   OR NOT EXISTS(SELECT 1 FROM pg_available_extension_versions WHERE name='btree_gist' AND version='1.7')
   OR EXISTS(SELECT 1 FROM pg_extension WHERE extname='btree_gist') THEN
   RAISE EXCEPTION 'Progress extension prerequisites/state require reconciliation';
 END IF;
END;$guard$;
CREATE EXTENSION btree_gist WITH SCHEMA extensions VERSION '1.7';
COMMIT;
