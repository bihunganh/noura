"""Syntax/shape check in a NEW loopback PG cluster with synthetic profiles only."""
import argparse
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "test/supabase"))
from progress_api_postgres_harness import ProgressPostgres  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pg-bin", required=True)
    parser.add_argument("--run-dir", required=True)
    args = parser.parse_args()
    manifest = json.loads((ROOT / "docs/m3/PROGRESS_M3_R0_RUNNER_MANIFEST_20261206.json").read_text(encoding="utf-8"))
    with ProgressPostgres(args.pg_bin, args.run_dir) as db:
        db.query("""CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN;
        CREATE SCHEMA extensions; CREATE SCHEMA auth; CREATE SCHEMA storage;
        CREATE TABLE storage.buckets(id text PRIMARY KEY);
        CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
        CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$ SELECT NULL::uuid $$;
        CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean DEFAULT false,
          banned_until timestamptz,deleted_at timestamptz,email_confirmed_at timestamptz);
        CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid,not_after timestamptz);
        CREATE TABLE public.profiles(id uuid PRIMARY KEY,nickname text,onboarding_completed_at timestamptz);
        CREATE SCHEMA supabase_migrations;
        CREATE TABLE supabase_migrations.schema_migrations(version text PRIMARY KEY,name text);""")
        for owner in ["618d36e7-fbef-4ae2-91f4-48f05e3e9a1e", "5effae06-c2c7-4d3a-b9fe-bec8f25ee050"]:
            db.query(f"INSERT INTO auth.users(id,email_confirmed_at) VALUES('{owner}',clock_timestamp()); INSERT INTO public.profiles VALUES('{owner}','Synthetic',clock_timestamp());")
        for migration in manifest["expected_migrations"]:
            db.query("INSERT INTO supabase_migrations.schema_migrations VALUES("+db.literal(migration["version"])+","+db.literal(migration["name"])+");")
        for path in ["supabase/proposals/progress_extension_v01.sql", "supabase/proposals/progress_foundation_v01.sql", "supabase/proposals/progress_api_v01.sql"]:
            db.query((ROOT / path).read_text(encoding="utf-8"))
        sql = ROOT / "tools/progress_runtime/r0_metadata.READONLY.sql"
        data = json.loads(db.query(sql.read_text(encoding="utf-8")))
        schema = {k: v for k, v in data["schema"].items() if k not in {"observed_at", "postgres_version"}}
        db.check("metadata seven schema sections match", schema == manifest["expected_schema"])
        db.check("two explicit synthetic owners and eligible flags", len(data["accounts"]) == 2 and all(a["user_flags_eligible"] and a["profile_guard_eligible"] for a in data["accounts"]))
        db.check("all twelve owner/table counts zero", all(v == 0 for a in data["accounts"] for v in a["progress_counts"].values()))
        db.check("synthetic migration manifest returned in order", data["migrations"] == manifest["expected_migrations"])
        db.check("no storage bucket", data["storage_bucket_count"] == 0)
        db.check_sql("metadata does not create synthetic Auth sessions", "SELECT count(*)=0 FROM auth.sessions;")
        (db.run / "r0-metadata-result.json").write_text(json.dumps({"scope": "SYNTHETIC_LOCAL_PG_NOT_REMOTE_NOT_JWT", "sql_sha256": hashlib.sha256(sql.read_bytes()).hexdigest(), "metadata": data}, indent=2)+"\n", encoding="utf-8")


if __name__ == "__main__":
    main()
