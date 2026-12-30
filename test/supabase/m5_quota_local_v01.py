"""R3b. Isolated PG17 only. Never import a DEV config. Approval required.

A01 and A02 are synthetic database probes, not proof of Supabase Auth,
PostgREST, deployed permissions, provider costs or Android behavior.
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import hashlib
import json
import os
import re
import secrets
import socket
import subprocess
import sys
import time
import uuid
import zipfile

ROOT = Path(__file__).resolve().parents[2]
VALIDATION = Path("C:/Users/naru miner/AppData/Local/NouraAI/validation")
PORTABLE = VALIDATION / "20261203-m2-postgres-runtime"
ZIP = PORTABLE / "postgresql-17.12-2-windows-x64-binaries.zip"
M3 = ROOT / "supabase/proposals/progress_api_v01.sql"
QUOTA = ROOT / "supabase/proposals/m5_admission_v02.sql"
DIGESTS = {
    ZIP: "520c8c6f19abb3b31fa83ec5e486e2f769eedd7593d94e60a7cda8a5bfb4df91",
    M3: "62ebc58f541030f4630efaad8cc9f37a75f7746233dba91a89812d49345fd264",
    QUOTA: "9bc08b74b7cccf771b47614edfbe9798534273dc447d32e65582a55788777289",
}
A = "10000000-0000-4000-8000-000000000001"
B = "10000000-0000-4000-8000-000000000002"
SETUP = """
create role anon nologin;
create role authenticated nologin;
create schema auth;
create schema noura_progress_api;
create table auth.users(id uuid primary key, is_anonymous boolean default false,
    deleted_at timestamptz, banned_until timestamptz);
create table auth.sessions(id uuid primary key, user_id uuid, not_after timestamptz);
create table public.profiles(id uuid primary key, onboarding_completed_at timestamptz, nickname text);
create function auth.uid() returns uuid language sql stable as
  $$select current_setting('fixture.actor')::uuid$$;
create function auth.jwt() returns jsonb language sql stable as
  $$select jsonb_build_object('exp',floor(extract(epoch from now()))+600,
    'session_id',current_setting('fixture.actor'))$$;
"""
CALL = "select public.m5_assistant_admit_v2"
COUNT = """select p.used, a.used, (select count(*) from noura_m5_budget.minute_slot)
           from noura_m5_budget.pilot p cross join noura_m5_budget.participant a;"""


def require(condition, label):
    if not condition:
        raise RuntimeError(label)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify_inputs():
    for path, expected in DIGESTS.items():
        require(digest(path) == expected, "source digest")
    files = [p for p in (PORTABLE / "pgsql").rglob("*") if p.is_file()]
    require(len(files) == 1572, "portable file count")
    with zipfile.ZipFile(ZIP) as archive:
        for p in files:
            name = p.relative_to(PORTABLE).as_posix()
            require(p.resolve() == p and digest(p) == hashlib.sha256(archive.read(name)).hexdigest(),
                    "portable bytes")
    for exe in ("postgres", "psql", "pg_ctl", "initdb"):
        require((PORTABLE / "pgsql/bin" / (exe + ".exe")).is_file(), "required binary")


def bootstrap():
    helper = M3.read_text(encoding="utf-8")
    source = QUOTA.read_text(encoding="utf-8").strip()
    require(source.count("rollback;") == 1 and source.endswith("rollback;")
            and source.count("begin;") == 1, "proposal transaction")
    pieces = [SETUP]
    for name in ("uid", "owner"):
        start = "CREATE FUNCTION noura_progress_api." + name + "("
        require(helper.count(start) == 1, "unique helper")
        pos = helper.index(start)
        end = helper.index("END;$f$;", pos) + len("END;$f$;")
        pieces.append(helper[pos:end])
    for actor in (A, B):
        pieces.append(f"""
        insert into auth.users(id) values ('{actor}');
        insert into auth.sessions values ('{actor}','{actor}',null);
        insert into public.profiles values ('{actor}',now(),'Fixture');
        """)
    # Only the new synthetic cluster must see the schema from multiple sessions.
    # Leave the checked-in proposal and its rollback intact on disk.
    pieces.append(source.removesuffix("rollback;") + "commit;")
    return "\n".join(pieces)


def request(actor=A, reserve=True):
    require(actor in (A, B), "fixture")
    return (f"set role authenticated; set fixture.actor='{actor}'; "
            f"{CALL}({'true' if reserve else 'false'});")


def exercise(query, checks):
    def check(name, actual, expected):
        require(actual == expected, name)
        checks.append({"name": name, "actual": actual, "expected": expected})

    query(bootstrap())
    check("empty pilot", query(request()), "denied")
    check("guest", query("select has_function_privilege('anon',"
                         "'public.m5_assistant_admit_v2(boolean)','execute');"), "f")
    query("""insert into noura_m5_budget.pilot
             values(true,now()-interval '1 minute',now()+interval '5 minutes',1,1,1,0);""")
    check("empty roster", query(request()), "denied")
    query(f"insert into noura_m5_budget.participant(actor) values ('{A}');")
    check("other participant", query(request(B)), "denied")
    check("preflight", query(request(reserve=False)), "allowed")
    check("preflight cost", query(COUNT), "0|0|0")
    query("update auth.sessions set not_after=now()-interval '2 seconds';")
    check("expired synthetic session", query(request(), denied=True), "42501")
    query("update auth.sessions set not_after=null;")
    # The first transaction must hold its reservation while the second waits.
    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(query, "begin; " + request() + "select pg_sleep(4); commit;", "m5_first")
        def wait_for(app, kind):
            until = time.monotonic() + 3
            while time.monotonic() < until:
                probe = ("select count(*) from pg_stat_activity where "
                         f"application_name='{app}' and wait_event_type='{kind}';")
                if query(probe) == "1":
                    return True
                time.sleep(.04)
            return False
        check("first holds reservation", wait_for("m5_first", "Timeout"), True)
        second = pool.submit(query, request(), "m5_second")
        check("second waits on lock", wait_for("m5_second", "Lock"), True)
        check("one remaining", [first.result(), second.result()], ["reserved", "quota"])
    check("exact debit", query(COUNT), "1|1|1")
    query("update noura_m5_budget.pilot set total_cap=4;")
    check("individual limit", query(request()), "quota")
    query("update noura_m5_budget.pilot set account_cap=4;")
    check("rolling minute", query(request()), "quota")
    query("update noura_m5_budget.minute_slot set reserved_at=now()-interval '61 seconds';")
    check("aged fixture slot", query(request()), "reserved")
    check("no refund", query(COUNT), "2|2|1")
    query("update noura_m5_budget.pilot set total_cap=2, minute_cap=2, account_cap=2;")
    query("update noura_m5_budget.minute_slot set reserved_at=now()-interval '61 seconds';")
    # B still has a personal allowance and there is room in the last minute.
    query(f"insert into noura_m5_budget.participant(actor) values ('{B}');")
    check("window cap", query(request(B)), "quota")
    check("no debit for B", query(f"select used from noura_m5_budget.participant where actor='{B}';"), "0")
    query("update noura_m5_budget.pilot set ends=now()-interval '1 second';")
    check("closed", query(request()), "denied")
    check("no rollover", query(COUNT[:-1] + f" where a.actor='{A}';"), "2|2|1")


def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--approved-isolated-quota-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    verify_inputs()
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-quota-" + uuid.uuid4().hex)
    run.mkdir()
    data = run / "data"
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = str(s.getsockname()[1])
    env = {k: os.environ[k] for k in ("SYSTEMROOT", "TEMP", "TMP", "COMSPEC", "USERPROFILE")}
    env.update(PATH=str(PORTABLE / "pgsql/bin") + ";" + env["SYSTEMROOT"] + r"\System32",
               PGPASSWORD=secrets.token_urlsafe(32), PGCONNECT_TIMEOUT="3",
               PGCLIENTENCODING="UTF8")
    def tool(name, *args, sql=None, app="m5_quota"):
        exe = PORTABLE / "pgsql/bin" / (name + ".exe")
        # Do not pass open capture pipes to the Windows server child.
        if name != "psql":
            return subprocess.run([str(exe), *args], cwd=run, env=env,
                                  stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL, timeout=80,
                                  creationflags=subprocess.CREATE_NO_WINDOW)
        return subprocess.run([str(exe), *args], cwd=run, env={**env, "PGAPPNAME": app,
                                  "PGOPTIONS": "-c statement_timeout=10000"},
                              input=sql, text=True, encoding="utf-8", errors="replace",
                              timeout=45, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)

    def query(sql, app="m5_quota", denied=False):
        result = tool("psql", "-X", "-qAt", "-w", "-h", "127.0.0.1", "-p", port,
                      "-U", "postgres", "-d", "postgres", "-v", "ON_ERROR_STOP=1",
                      "-v", "VERBOSITY=sqlstate", sql=sql, app=app)
        if denied:
            require(result.returncode == 3 and re.search(r"\b42501\b", result.stderr), "expected denial")
            return "42501"
        require(result.returncode == 0, "isolated SQL failed")
        return result.stdout.strip()

    checks = []
    complete = stopped = False
    password_file = run / "once.tmp"
    try:
        try:
            with password_file.open("x", encoding="utf-8") as stream:
                stream.write(env["PGPASSWORD"])
            init = tool("initdb", "-D", str(data), "-U", "postgres", "--encoding=UTF8",
                        "--no-locale", "--auth=scram-sha-256", "--pwfile=" + str(password_file))
            require(init.returncode == 0, "initialization")
        finally:
            password_file.unlink(missing_ok=True)
        start = tool("pg_ctl", "-D", str(data), "-l", str(run / "local.log"),
                     "-o", f"-h 127.0.0.1 -p {port} -c max_connections=12", "-w", "start")
        require(start.returncode == 0, "cluster startup")
        require(query("select current_setting('data_directory');").replace("\\","/").lower()
                == data.as_posix().lower(), "cluster identity")
        exercise(query, checks)
        complete = True
    finally:
        if (data / "PG_VERSION").is_file():
            def status():
                return tool("pg_ctl", "-D", str(data), "status").returncode
            if status() == 0:
                tool("pg_ctl", "-D", str(data), "-m", "fast", "-w", "stop")
            stopped = status() == 3
        report = {"synthetic_only": True, "complete": complete, "stopped": stopped,
                  "runner": sys.argv[2], "checks": checks}
        with (run / "result.json").open("x", encoding="utf-8") as stream:
            json.dump(report, stream, indent=2)
        print(run.name, len(checks), "complete", complete, "stopped", stopped)
        require(stopped, "check local shutdown")


if __name__ == "__main__":
    main()
