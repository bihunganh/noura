"""One synthetic multi-connection rehearsal in a fresh loopback PG17 cluster only."""
from concurrent.futures import ThreadPoolExecutor
import time
from pathlib import Path
import hashlib
import json
import os
import re
import secrets
import socket
import subprocess
import sys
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
APPLY = ROOT / "supabase/proposals/m5_disabled_apply_v02.sql"
VERIFY = ROOT / "supabase/proposals/m5_disabled_verify_v02.sql"
STOP = ROOT / "supabase/proposals/m5_disabled_stop_v02.sql"
ROLLBACK_EMPTY = ROOT / "supabase/proposals/m5_disabled_rollback_empty_v02.sql"
DIGESTS = {
    APPLY: "2164de6e24e2778f4700042dc5d13ee6cdae48e314f80b1af7cc185938a761d3",
    VERIFY: "3d6e89855cc6dbc22b8ca0869e9bbadf7c9f33185dd253c6ca09af4c4dff8f71",
    STOP: "df3b37d4ba99bf623d287164889124c24c777d0cc6c4d66a60b1efc48473e4cd",
    ROLLBACK_EMPTY: "11723f34c08624e464d5c260e8a9b971536f8f0799a34012df9abca0117b2fcf",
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
create role service_role nologin;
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
    # Use only the public six-row fixture. The proposal itself is not executed.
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


def exercise(query, checks, start_writer):
    def check(label, value, expected):
        require(value == expected, label)
        checks.append({"name": label, "actual": value, "expected": expected})

    query(bootstrap())
    food_id = query("select id from public.catalog_foods where catalog_key='starter-v1-c16';")
    require(str(uuid.UUID(food_id)) == food_id, "fixture row")
    today = query("select to_char(timezone('UTC',now()),'YYYY-MM-DD');")
    date = f"date '{today}'"

    def call(i, mode="preview", grams="150", meal="2", day=date, actor=A, sid=None,
             food=food_id, ticket=None):
        key = f"20000000-0000-4000-8000-{i:012d}"
        proof = "null" if ticket is None else f"'{uuid.UUID(ticket)}'"
        return (f"set role authenticated; set fixture.actor='{actor}'; set fixture.sid='{sid or actor}'; "
                f"select public.m5_food_action_v1('{mode}','{key}','{food}',{day},"
                f"{grams},'{meal}',{proof},0);")

    def read(*args, **kwargs):
        return json.loads(query(call(*args, **kwargs)))

    install = APPLY.read_text(encoding="utf-8")
    verify = VERIFY.read_text(encoding="utf-8")
    stop = STOP.read_text(encoding="utf-8")
    revert = ROLLBACK_EMPTY.read_text(encoding="utf-8")
    verified = "|".join(["t"] * 11)

    def wait_for(sql):
        end = time.monotonic() + 6
        while time.monotonic() < end:
            if query(sql, "m5_watch") == "t":
                return True
            time.sleep(0.04)
        return False

    # Require the lock dependency itself. Returning the right status by chance
    # on a sequential run is insufficient. Closing stdin on failure aborts the holder.
    def pair(label, first_sql, second_sql, denial=False):
        holder = start_writer()
        try:
            holder.stdin.write("begin;\n" + first_sql + "\nselect 1 as m5_ready where false;\n")
            holder.stdin.flush()
            ready = wait_for("""select count(*)=1 from pg_stat_activity
                 where application_name='m5_holder' and state='idle in transaction'
                 and query like '%m5_ready%';""")
            check(label + " holder ready", ready, True)
            with ThreadPoolExecutor(max_workers=1) as pool:
                future = pool.submit(query, second_sql, "m5_waiter", denial)
                try:
                    blocked = wait_for("""select count(*)=1 from pg_stat_activity w
                        join pg_stat_activity h on h.pid=any(pg_blocking_pids(w.pid))
                        where h.application_name='m5_holder' and w.application_name='m5_waiter'
                        and w.wait_event_type='Lock';""")
                    check(label + " lock edge", blocked, True)
                    output, _ = holder.communicate("commit;\n", timeout=12)
                    check(label + " holder committed", holder.returncode, 0)
                    return output.strip(), future.result(timeout=15)
                finally:
                    if holder.poll() is None:
                        holder.kill()
                        holder.wait(timeout=5)
        finally:
            if holder.poll() is None:
                holder.kill()
                holder.wait(timeout=5)
            for stream in (holder.stdin, holder.stdout, holder.stderr):
                if stream and not stream.closed:
                    stream.close()

    query(install)
    check("disabled", query(verify), verified)
    grants = """grant usage on schema noura_m5,noura_m5_budget to authenticated;
      grant execute on function public.m5_food_action_v1,
        public.m5_assistant_admit_v2,noura_m5.m5_food_action_v1,
        noura_m5_budget.m5_assistant_admit_v2 to authenticated;"""
    roster = f"""insert into noura_m5.food_pilot(actor,starts,ends,preview_cap)
        values ('{A}',now()-interval '1 minute',now()+interval '10 minutes',5);"""
    query(grants)
    # The second writer is a synthetic administrator. Abort the insert after
    # observing the lock so the next race starts with all five tables empty.
    left, right = pair("rollback first", revert,
        "begin;\n" + roster + "\nselect count(*) from noura_m5.food_pilot;\nrollback;")
    check("insert ran after unlock", right, "1")
    check("fixture aborted", query("select count(*) from noura_m5.food_pilot;"), "0")
    check("closed after empty rollback", query(verify), verified)
    query(grants)
    left, right = pair("insert first", roster, revert, "P0001")
    check("rollback saw committed pilot", right, "P0001")
    check("pilot retained", query("select count(*) from noura_m5.food_pilot;"), "1")
    check("access retained", read(9, "lookup")["status"], "unknown")
    query(f"""insert into noura_m5_budget.pilot
        values(true,now()-interval '1 minute',now()+interval '10 minutes',2,2,2,0);
      insert into noura_m5_budget.participant(actor) values ('{A}');""")
    reopen = """update noura_m5.food_pilot set starts=now()-interval '1 minute',
          ends=now()+interval '10 minutes';
        update noura_m5_budget.pilot set starts=now()-interval '1 minute',
          ends=now()+interval '10 minutes';"""
    admission = (f"set role authenticated; set fixture.actor='{A}'; set fixture.sid='{A}'; "
                 "select public.m5_assistant_admit_v2(true);")
    budget = """select (select used from noura_m5_budget.pilot),
           (select used from noura_m5_budget.participant),
           (select count(*) from noura_m5_budget.minute_slot);"""
    first = read(1)
    check("first preview", first["status"], "preview")
    check("no premature journal", query(COUNT), "0|0|0")
    confirm1 = call(1, "confirm", ticket=first["challenge"])
    left, right = pair("confirm first", confirm1, stop)
    receipt = json.loads(left)
    check("first applied", receipt["status"], "applied")
    check("stop took effect", query(call(3), denied="42501"), "42501")
    check("settled exactly once", query(COUNT), "1|1|1")
    check("receipt after stop", read(1, "lookup", sid=ALT) == {**receipt, "replayed": True}, True)
    query(reopen)
    second = read(2)
    check("second preview", second["status"], "preview")
    confirm2 = call(2, "confirm", ticket=second["challenge"])
    left, right = pair("stop before confirm", stop, confirm2, "42501")
    check("pending refused", right, "42501")
    check("pending expired", read(2, "lookup")["status"], "expired_unapplied")
    check("unchanged journal", query(COUNT), "1|1|1")
    query(reopen)
    check("no revival", query(confirm2, denied="PT409"), "PT409")
    check("explicit closure", read(2, "close_expired")["status"], "closed_unapplied")
    left, right = pair("reserve first", admission, stop)
    check("reservation retained", left, "reserved")
    check("reservation count", query(budget), "1|1|1")
    check("window ended", query(admission), "denied")
    query(reopen)
    left, right = pair("stop before reserve", stop, admission)
    check("reservation refused", right, "denied")
    check("no new reservation", query(budget), "1|1|1")
    check("nonempty recovery protected", query(revert, denied="P0001"), "P0001")
    check("other owner", read(1, "lookup", actor=B)["status"], "unknown")
    check("receipt retained", read(1, "lookup", sid=ALT) == {**receipt, "replayed": True}, True)
    check("retry replays", json.loads(query(confirm1)) == {**receipt, "replayed": True}, True)
    check("final journal", query(COUNT), "1|1|1")


def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--approved-isolated-race-v01-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    verify_inputs()
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-disabled-race-v01-" + uuid.uuid4().hex)
    run.mkdir()
    data = run / "data"
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = str(s.getsockname()[1])
    env = {k: os.environ[k] for k in ("SYSTEMROOT", "TEMP", "TMP", "COMSPEC", "USERPROFILE")}
    env.update(PATH=str(PORTABLE / "pgsql/bin") + ";" + env["SYSTEMROOT"] + r"\System32",
               PGPASSWORD=secrets.token_urlsafe(32), PGCONNECT_TIMEOUT="3",
               PGCLIENTENCODING="UTF8")
    def tool(name, *args, sql=None, app="m5_disabled"):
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

    def query(sql, app="m5_disabled", denied=False):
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

    def start_writer():
        return subprocess.Popen(
            [str(PORTABLE / "pgsql/bin/psql.exe"), "-X", "-qAt", "-w",
             "-h", "127.0.0.1", "-p", port, "-U", "postgres", "-d", "postgres",
             "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=sqlstate"],
            cwd=run, env={**env, "PGAPPNAME": "m5_holder",
                          "PGOPTIONS": "-c statement_timeout=10000 -c idle_in_transaction_session_timeout=20000"},
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, encoding="utf-8", errors="strict", creationflags=subprocess.CREATE_NO_WINDOW)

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
        exercise(query, checks, start_writer)
        require(len(checks) == 47 and len({item["name"] for item in checks}) == 47, "case coverage")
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
