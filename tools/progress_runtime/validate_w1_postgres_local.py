"""W1 raw protocol + actual PG17 SQL in a NEW loopback cluster, synthetic Auth.

Never DEV. Expiry is injected only into this disposable local cluster while a
fake monotonic clock advances. This is not natural expiry/live JWT evidence.
"""
import argparse
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import sys
import threading

import r0_runner as common
import w1_protocol as protocol
import w1_metadata as metadata
from test_w1_protocol import Backend, FakeClock

sys.path.insert(0, str(common.REPO / "test/supabase"))
from progress_api_postgres_harness import ProgressPostgres


class SqlClock(FakeClock):
    def now(self):
        return common.utcnow()


class SqlBackend(Backend):
    def __init__(self, clock, db):
        super().__init__(clock)
        self.db = db

    def send(self, q, headers, payload, discard=False):
        if q["channel"] == "auth":
            return super().send(q, headers, payload, discard)
        self.calls.append(q["id"])
        actor, lit = self.role(headers), self.db.literal
        action = q["action"]
        args = []
        if action == "snapshot":
            args += [lit(payload["p_from"]) + "::date", lit(payload["p_to"]) + "::date"]
        if q["command"]:
            args += [lit(payload["p_command_key"]) + "::uuid", lit(payload["p_canonical_envelope"])]
        if action == "execute":
            args += [lit(json.dumps(payload["p_confirmation"])) + "::jsonb"]
        args += [lit(payload["p_request_nonce"]) + "::uuid"]
        claims = {} if actor is None else {"sub": common.OWNERS[actor],
            "session_id": "10000000-0000-0000-0000-00000000000" + ("1" if actor == "A" else "2"),
            "exp": int(common.utcnow().timestamp()) + 3600}
        query = ("BEGIN;SET LOCAL ROLE " + ("anon" if actor is None else "authenticated") +
                 ";SET LOCAL request.jwt.claims=" + lit(json.dumps(claims)) + ";SELECT public." +
                 q["path"].split("/")[-1] + "(" + ",".join(args) + ");COMMIT;")
        if actor is None:
            self.db.query(query, state="42501")
            return self._reply(401, {"code": "42501"})
        raw = self.db.query(query)
        return self._reply(200, json.loads(raw), discard)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pg-bin", required=True)
    parser.add_argument("--run-dir", required=True)
    args = parser.parse_args()
    m = protocol.scope()
    with ProgressPostgres(args.pg_bin, args.run_dir) as db:
        db.query("""CREATE ROLE anon NOLOGIN NOBYPASSRLS; CREATE ROLE authenticated NOLOGIN NOBYPASSRLS;
        CREATE SCHEMA extensions; CREATE SCHEMA auth; CREATE SCHEMA storage;
        CREATE TABLE storage.buckets(id text PRIMARY KEY);
        CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS
          $$ SELECT coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}') $$;
        CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT (auth.jwt()->>'sub')::uuid $$;
        GRANT USAGE ON SCHEMA auth TO anon,authenticated;
        CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean DEFAULT false,banned_until timestamptz,
          deleted_at timestamptz,email_confirmed_at timestamptz);
        CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid NOT NULL,not_after timestamptz);
        CREATE TABLE public.profiles(id uuid PRIMARY KEY,nickname text,onboarding_completed_at timestamptz);
        CREATE SCHEMA supabase_migrations;
        CREATE TABLE supabase_migrations.schema_migrations(version text PRIMARY KEY,name text);
        CREATE TABLE public.w1_legacy_sentinel(id int PRIMARY KEY,value text);
        INSERT INTO public.w1_legacy_sentinel VALUES(1,'unchanged synthetic legacy');""")
        for source in ["progress_extension_v01.sql", "progress_foundation_v01.sql", "progress_api_v01.sql"]:
            db.query((common.REPO / "supabase/proposals" / source).read_text(encoding="utf-8"))
        for actor, owner in common.OWNERS.items():
            sid = "10000000-0000-0000-0000-00000000000" + ("1" if actor == "A" else "2")
            db.query("INSERT INTO auth.users(id,email_confirmed_at) VALUES('" + owner + "',clock_timestamp());" +
                     "INSERT INTO public.profiles VALUES('" + owner + "','Synthetic',clock_timestamp());" +
                     "INSERT INTO auth.sessions VALUES('" + sid + "','" + owner + "',NULL);")
        for migration in m["preflight"]["expected_migrations"]:
            db.query("INSERT INTO supabase_migrations.schema_migrations VALUES(" +
                     db.literal(migration["version"]) + "," + db.literal(migration["name"]) + ");")

        def observe(phase):
            raw = json.loads(db.query(metadata.sql(phase)))
            meta = {"evidence_kind": "SYNTHETIC_W1_METADATA", "project": {"id": common.PROJECT,
                    "name": "noura-dev", "region": "ap-southeast-1", "status": "ACTIVE_HEALTHY"}, "database": raw}
            metadata.validate(meta, phase, local_test=True)
            common.write_new(db.run / ("w1-" + phase + "-metadata.json"), meta)
            return meta

        observe("pre")
        db.check("read-only preflight SQL and empty namespace match", True)
        clock = SqlClock()
        shifted = False

        def expire(tick):
            nonlocal shifted
            if tick >= 302 and not shifted:
                key = m["commands"]["A_EXPIRED"]["key"]
                db.query("WITH stamp AS(SELECT clock_timestamp() AS t) UPDATE noura_progress_private.previews "
                    "SET issued_at=stamp.t-interval '301 seconds',expires_at=stamp.t-interval '1 second' FROM stamp "
                    "WHERE command_key='" + key + "';")
                shifted = True
        clock.hook = expire
        backend = SqlBackend(clock, db)
        by_nonce = {q["parameters"]["p_request_nonce"]: q for q in m["request_schedule"] if q["channel"] == "postgrest"}

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def handle_request(self):
                length = int(self.headers.get("content-length", 0))
                payload = json.loads(self.rfile.read(length)) if length else None
                headers = {k.lower(): v for k, v in self.headers.items()}
                if self.path.startswith("/rest/"):
                    q = by_nonce[payload["p_request_nonce"]]
                else:
                    actor = ("A" if payload["email"] == "a@example.invalid" else "B") if payload else backend.role(headers)
                    op = "password" if "/token?" in self.path else "getUser" if self.command == "GET" else "logout_local"
                    q = next(q for q in m["request_schedule"] if q["channel"] == "auth" and q["actor"] == actor and q["operation"] == op)
                response = backend.send(q, headers, payload)
                self.send_response(response.status)
                self.send_header("content-type", "application/json")
                self.end_headers()
                if response.body:
                    self.wfile.write(response.body)
            do_GET = handle_request
            do_POST = handle_request

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            engine = protocol.Engine.for_testing(protocol.HttpTransport.for_testing(server.server_port), db.run / "engine", clock=clock)
            result = engine.run({"A": protocol.Credential("a@example.invalid", "synthetic-A"),
                                 "B": protocol.Credential("b@example.invalid", "synthetic-B")})
            common.write_new(db.run / "w1-synthetic-result.json", result)
            db.check("actual HTTP -> PG wrappers full73request protocol flow", result["status"] == "AWAITING_ADMIN_POSTFLIGHT")
            db.check("all18W/D cases pass synthetic SQL", set(result["cases"].values()) == {"PASS"})
            db.check("proof/journal resolved and no extra requests", result["journal"] == "RESOLVED_APPLIED" and len(result["request_trace"]) == 73)
            db.check("local SQL expiry injected only for isolated challenge", shifted)
            observe("post")
            db.check("postflight exact33row footprint and historical receipts", True)
            db.check("legacy sentinel unchanged", db.query("SELECT value FROM public.w1_legacy_sentinel;") == "unchanged synthetic legacy")
            db.check("synthetic cannot be live evidence", result["evidence_scope"] == "SYNTHETIC_NOT_LIVE_W1")
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)


if __name__ == "__main__":
    main()
