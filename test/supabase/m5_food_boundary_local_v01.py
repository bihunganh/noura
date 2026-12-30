"""R3a supplementary boundary checks. Isolated PG17 only. Never import a DEV config. Approval required.

Food checks are synthetic database probes, not proof of Supabase Auth,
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
CORE = ROOT / "supabase/migrations/20260816000100_create_core_profiles.sql"
SCHEMA = ROOT / "supabase/migrations/20260822000200_create_food_logging_schema.sql"
WRITER = ROOT / "supabase/migrations/20260901000100_create_food_log_mutation_rpcs.sql"
FOOD = ROOT / "supabase/proposals/m5_food_action_v02.sql"
DIGESTS = {
    ZIP: "520c8c6f19abb3b31fa83ec5e486e2f769eedd7593d94e60a7cda8a5bfb4df91",
    M3: "62ebc58f541030f4630efaad8cc9f37a75f7746233dba91a89812d49345fd264",
    CORE: "dcf4bbb56ef3c86a81b60b0b123b82e1e6a73ee0bf3bf8012b537edb0d125a9c",
    SCHEMA: "530ab302a4f2e5ebf88e544cab0ade1d68ba8daf988773ad69d8c35874e6b9a8",
    WRITER: "28f4bb6527da6fd47decc4d7c8e1425aa7e197fb4f138d8e52b28bbf90f10c1c",
    FOOD: "1806435a6fa211dd84cdc48849859a0ee5ec34ba88ce0929145af5574089c918",
}
A = "10000000-0000-4000-8000-000000000001"
B = "10000000-0000-4000-8000-000000000002"
SETUP = """
create role anon nologin;
create role authenticated nologin;
create schema extensions;
create schema auth;
grant usage on schema auth to authenticated;
create schema noura_progress_api;
create table auth.users(id uuid primary key, is_anonymous boolean default false,
    deleted_at timestamptz, banned_until timestamptz);
create table auth.sessions(id uuid primary key, user_id uuid, not_after timestamptz);
create table public.profiles(id uuid primary key, onboarding_completed_at timestamptz, nickname text);
create function auth.uid() returns uuid language sql stable as
  $$select current_setting('fixture.actor')::uuid$$;
create function auth.jwt() returns jsonb language sql stable as
  $$select jsonb_build_object('exp',floor(extract(epoch from now()))+600,
    'session_id',current_setting('fixture.sid'))$$;
"""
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
    source = FOOD.read_text(encoding="utf-8").strip()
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
    pieces.append(f"insert into auth.sessions values ('{ALT}','{A}',null);")

    def function(path, name):
        raw = path.read_text(encoding="utf-8")
        marker = "create function public." + name + "("
        require(raw.count(marker) == 1, "function " + name)
        pos = raw.index(marker)
        return raw[pos:raw.index("$function$;", pos) + len("$function$;")]

    pieces.extend([function(CORE, "set_updated_at"), SCHEMA.read_text(encoding="utf-8"),
                   function(WRITER, "log_food_entry")])
    pieces.append("revoke all on function public.log_food_entry(uuid,uuid,uuid,uuid,numeric,date,text,integer,time,uuid) from public,anon,authenticated;")
    # Commit only to the new local cluster. Do not run the historical catalog import.
    pieces.append(source.removesuffix("rollback;") + "commit;")
    approved = source.split("$dev6$")[1]
    rows = json.loads(approved)
    require(len(rows) == 6 and len(rows[0]) == 21, "fixed dev6 fixture")
    cols = ",".join(rows[0].keys())
    pieces.append(f"""
    insert into public.catalog_foods ({cols})
    select {cols} from jsonb_populate_recordset(null::public.catalog_foods,$dev6${approved}$dev6$);
    """)
    return "\n".join(pieces)


ALT = "10000000-0000-4000-8000-000000000003"
COUNT = """select (select count(*) from public.food_log_entries),
  (select count(*) from public.food_mutation_receipts),
  (select count(*) from noura_m5.food_previews where applied);"""


def exercise(query, checks):
    def check(label, value, expected):
        require(value == expected, label)
        checks.append({"name": label, "actual": value, "expected": expected})

    query(bootstrap())
    food_id = query("select id from public.catalog_foods where catalog_key='starter-v1-c16';")
    require(str(uuid.UUID(food_id)) == food_id, "fixture row")
    today = query("select to_char(timezone('UTC',now()),'YYYY-MM-DD');")
    date = f"date '{today}'"

    def call(i, mode="preview", grams="150", meal="2", day=date, actor=A, sid=None,
             food=food_id, ticket=None, offset=0):
        key = f"20000000-0000-4000-8000-{i:012d}"
        proof = "null" if ticket is None else f"'{uuid.UUID(ticket)}'"
        return (f"set role authenticated; set fixture.actor='{actor}'; set fixture.sid='{sid or actor}'; "
                f"select public.m5_food_action_v1('{mode}','{key}','{food}',{day},"
                f"{grams},'{meal}',{proof},{offset});")

    def read(*args, **kwargs):
        return json.loads(query(call(*args, **kwargs)))

    def reject(label, code, *args, **kwargs):
        check(label, query(call(*args, **kwargs), denied=code), code)

    query(f"""insert into noura_m5.food_pilot(actor,starts,ends,preview_cap)
          values ('{A}',now()-interval '1 minute',now()+interval '10 minutes',12);""")

    def pair(label, first_sql, second_sql, second_error=False):
        def waiting(app, kind):
            until = time.monotonic() + 3
            while time.monotonic() < until:
                if query("select count(*) from pg_stat_activity where "
                         f"application_name='{app}' and wait_event_type='{kind}';") == "1":
                    return True
                time.sleep(.05)
            return False

        with ThreadPoolExecutor(max_workers=2) as pool:
            first = pool.submit(query, "begin; " + first_sql + "select pg_sleep(5); commit;", "food_first")
            check(label + " first inside transaction", waiting("food_first", "Timeout"), True)
            second = pool.submit(query, second_sql, "food_second", second_error)
            check(label + " second observed waiting", waiting("food_second", "Lock"), True)
            left, right = first.result(), second.result()
        return json.loads(left), right if second_error else json.loads(right)

    def expired(i):
        query("update noura_m5.food_previews set expires_at=now()-interval '1 second' "
              f"where command_key='20000000-0000-4000-8000-{i:012d}';")

    # DB-F03: revoke only the synthetic session owning this ticket.
    seed = read(11)
    query(f"update auth.sessions set not_after=now()-interval '1 second' where id='{A}';")
    reject("revoked confirm", "42501", 11, "confirm", ticket=seed["challenge"])
    reject("revoked lookup", "42501", 11, "lookup")
    check("new session reads unsettled", read(11,"lookup",sid=ALT)["status"], "unknown")
    query(f"update auth.sessions set not_after=null where id='{A}';")
    check("no write after revocation", query(COUNT), "0|0|0")

    # DB-F05: close before an old confirmation. No follow-up writer.
    revoked = read(12)
    expired(12)
    closed, rejected = pair("close first", call(12,"close_expired"),
                            call(12,"confirm",ticket=revoked["challenge"]), "PT409")
    check("closed once", closed["status"], "closed_unapplied")
    check("late confirmation", rejected, "PT409")
    check("closed left journal empty", query(COUNT), "0|0|0")

    # DB-F05: confirmation wins, close must replay that original receipt.
    valid = read(13)
    saved, observed = pair("confirm first", call(13,"confirm",ticket=valid["challenge"]),
                           call(13,"close_expired"))
    check("writer applied", [saved["status"],saved["replayed"]], ["applied",False])
    check("closure observes commit", observed == {**saved,"replayed":True}, True)
    check("one log after contention", query(COUNT), "1|1|1")
    check("no double state",query("select count(*) from noura_m5.food_previews where applied and closed;"),"0")

    # DB-F07: use an offset for which the civil date differs from UTC.
    # No changes to the clock. Guard against crossing an actual day boundary.
    hour = int(query("select extract(hour from timezone('UTC',now()))::int;"))
    offset = 840 if hour >= 11 else -720
    other = date + ("+1" if offset > 0 else "-1")
    other_day = query(f"select to_char(({other})::timestamp,'YYYY-MM-DD');")
    shifted = read(14,day=other,offset=offset)
    check("opposite calendar",shifted["day"],other_day)
    check("different day",other_day != today,True)
    reject("civil tomorrow","22023",15,day=other+"+1",offset=offset)
    reject("civil 366 days ago","22023",16,day=other+"-366",offset=offset)
    earliest = read(17,day=other+"-365",offset=offset)
    check("civil 365 days ago",earliest["status"],"preview")
    result=read(17,"confirm",day=other+"-365",offset=offset,ticket=earliest["challenge"])
    check("M1 accepts boundary",result["status"],"applied")
    check("M1 stores civil day",query(f"select count(*) from public.food_log_entries where diary_date={other}-365;"),"1")
    check("UTC stable",query("select to_char(timezone('UTC',now()),'YYYY-MM-DD');"),today)

    # DB-F07: only one of two distinct keys can obtain the last preview.
    query("update noura_m5.food_pilot set preview_cap=issued+1;")
    last, over = pair("last slot",call(18),call(19),"PT429")
    check("last preview",last["status"],"preview")
    check("no extra preview",over,"PT429")
    check("exact preview count",query("select issued=preview_cap and issued="
          "(select count(*) from noura_m5.food_previews) from noura_m5.food_pilot;"),"t")
    query("update noura_m5.food_pilot set ends=now()-interval '1 second';")
    reject("window over","42501",20)
    check("recovery without issuing",read(13,"lookup",sid=ALT)==observed,True)
    check("closed remains closed",read(12,"lookup")["status"],"closed_unapplied")
    check("final counts",query(COUNT),"2|2|2")


def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--approved-food-boundary-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    verify_inputs()
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-food-boundary-" + uuid.uuid4().hex)
    run.mkdir()
    data = run / "data"
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = str(s.getsockname()[1])
    env = {k: os.environ[k] for k in ("SYSTEMROOT", "TEMP", "TMP", "COMSPEC", "USERPROFILE")}
    env.update(PATH=str(PORTABLE / "pgsql/bin") + ";" + env["SYSTEMROOT"] + r"\System32",
               PGPASSWORD=secrets.token_urlsafe(32), PGCONNECT_TIMEOUT="3",
               PGCLIENTENCODING="UTF8")
    def tool(name, *args, sql=None, app="m5_food"):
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

    def query(sql, app="m5_food", denied=False):
        result = tool("psql", "-X", "-qAt", "-w", "-h", "127.0.0.1", "-p", port,
                      "-U", "postgres", "-d", "postgres", "-v", "ON_ERROR_STOP=1",
                      "-v", "VERBOSITY=sqlstate", sql=sql, app=app)
        if denied:
            require(result.returncode == 3 and re.search(r"\b" + re.escape(denied) + r"\b", result.stderr), "expected denial")
            return denied
        if result.returncode:
            state = re.search(r"ERROR:\s+([A-Z0-9]{5})\b", result.stderr)
            raise RuntimeError("isolated SQL " + (state[1] if state else "unknown"))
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
