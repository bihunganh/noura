"""Local synthetic PG role separation. No DEV, keys, API, grants on real DB."""
import json
import os
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, 'C:/dev/noura-m2-workout-20261202-151651-verified/test/supabase')
from progress_api_postgres_harness import ProgressPostgres


class Tests(unittest.TestCase):
    def test_readonly_observer_is_not_migration_executor(self):
        pg = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
        evidence = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261210-m3-free-delta-review/executor-inspection')
        lab = ProgressPostgres(pg, evidence)
        lab.env = {k: v for k, v in lab.env.items() if k.upper() in {
            'PATH', 'SYSTEMROOT', 'SYSTEMDRIVE', 'WINDIR', 'TEMP', 'TMP',
            'USERPROFILE', 'APPDATA', 'LOCALAPPDATA', 'PGPASSWORD',
            'PGCONNECT_TIMEOUT', 'PGAPPNAME'}}
        with lab as db:
            db.query("""
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN;
CREATE ROLE supabase_storage_admin NOLOGIN;
CREATE ROLE supabase_read_only_user NOLOGIN BYPASSRLS;
GRANT pg_read_all_data TO supabase_read_only_user;
CREATE SCHEMA storage; CREATE SCHEMA noura_progress_private;
CREATE SCHEMA noura_progress_api;
CREATE TABLE storage.objects(id uuid); CREATE TABLE storage.buckets(id text);
ALTER TABLE storage.objects OWNER TO supabase_storage_admin;
ALTER TABLE storage.buckets OWNER TO supabase_storage_admin;
CREATE TABLE noura_progress_private.synthetic(id uuid);
""")
            sql = (ROOT/'supabase/proposals/progress_photo_sdk_free_executor_inspection.sql').read_text(encoding='utf-8')
            observed = json.loads(db.query(sql.replace('BEGIN READ ONLY;',
                'BEGIN READ ONLY; SET LOCAL ROLE supabase_read_only_user;', 1)))
            observer = observed['observer']
            self.assertEqual(observer['current_user'], 'supabase_read_only_user')
            self.assertEqual(observer['read_only'], 'on')
            self.assertTrue(observer['read_all_data_member'])
            self.assertFalse(observer['role']['super'])
            self.assertTrue(observer['role']['bypassrls'])
            catalog = observed['executor_catalog']
            self.assertEqual(catalog['identity_source'], 'PG_CATALOG_NOT_SESSION')
            self.assertNotEqual(catalog['name'], observer['current_user'])
            self.assertEqual({x['name'] for x in catalog['tables']}, {'objects', 'buckets'})
            self.assertEqual(observed['private_client_table_grants'], 0)
            self.assertFalse(observed['execution_proven'])
            self.assertFalse(observed['elevation_performed'])
            # A read-only observer cannot act as the executor even though its
            # catalog query reports permissions belonging to postgres.
            db.query("BEGIN READ ONLY; SET LOCAL ROLE supabase_read_only_user; CREATE TABLE public.must_not_exist(id int); COMMIT;", state='25006')
            self.assertEqual(db.query("SELECT to_regclass('public.must_not_exist') IS NULL"), 't')
            (db.run/'observation.json').write_text(json.dumps(observed, indent=2)+'\n', encoding='utf-8')
            lab.checks.extend(['honest read-only observer', 'executor catalog not identity',
                'no old private client table grants', 'no execution/elevation attestation',
                'read-only role rejects DDL'])


if __name__ == '__main__':
    unittest.main()
