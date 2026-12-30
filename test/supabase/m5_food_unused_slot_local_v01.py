"""One synthetic multi-connection rehearsal in a fresh loopback PG17 cluster only."""
from concurrent.futures import ThreadPoolExecutor
import time
import runpy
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
BIND = ROOT / "test/supabase/m5_food_pilot_bind_v01.py"
TEMPLATE = ROOT / "supabase/proposals/m5_food_pilot_activate_template_v01.sql"
ACTIVE = ROOT / "supabase/proposals/m5_food_pilot_verify_v01.sql"
STOP_FOOD = ROOT / "supabase/proposals/m5_food_pilot_stop_v01.sql"
UNUSED = ROOT / "supabase/proposals/m5_food_unused_slot_template_v01.sql"
DIGESTS = {
    UNUSED: "cc6cd8e7c435c1dc9aca66d33a4f7aaec410bf1cf8d5e67f85e06400f648cf11",
    BIND: "7fa3e33fb52e14eb157315d14ca8603add97d11a523b14a06e7d7dcff3de55b9",
    TEMPLATE: "afcefb627ab3f34f24bf9c5451e2fe3ad5683432a0d10ed5f4138b4ba90394ba",
    ACTIVE: "152fff8ea53006c919e19348ff79dacec761572bfb3241c8835f3faa4dfa26fa",
    STOP_FOOD: "334188ca1f5ff2a23a420bfa2cbc52cd621e70ee8bdc77d834db85a54310fbc2",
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
    stop = STOP_FOOD.read_text(encoding="utf-8")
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


    # This process accepts no owner or clock argument. Only the pinned fixture is used.
    query(install)
    check("starts closed", query(verify), verified)
    bind = runpy.run_path(str(BIND))["bind"]
    active_check = ACTIVE.read_text(encoding="utf-8")
    active_ok = "|".join(["t"] * 17)

    def stamp(minutes):
        return query("select to_char(timezone('UTC',clock_timestamp()) + "
                     f"interval '{minutes} minutes', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"');")

    slot = stamp(8)
    activate = bind(A, slot).decode("utf-8")
    empty = "select count(*) from noura_m5.food_pilot;"
    # First insert is never committed on a fault. Check both grants and data.
    for label, prefix, payload in [
        ("absent user", "", bind(ALT, slot).decode("utf-8")),
        ("out of range", "", bind(A, stamp(45)).decode("utf-8")),
        ("late slot", "", bind(A, stamp(-1)).decode("utf-8")),
        ("wrong role", "set local role authenticated;", activate),
        ("stale catalog", "update public.catalog_foods set calories_per_100g=131 "
                          "where catalog_key='starter-v1-c16';", activate),
        ("extra permission", "grant usage on schema noura_m5_budget to authenticated;", activate),
        ("banned", "update auth.users set banned_until=now()+interval '2 hours' "
                   f"where id='{A}';", activate),
        ("unready", f"update public.profiles set onboarding_completed_at=null where id='{A}';", activate),
        ("existing roster", "insert into noura_m5.food_pilot(actor,starts,ends,preview_cap) "
                            f"values ('{B}',now(),now()+interval '1 hour',1);", activate),
        ("after grant", "", activate.replace("or opens<=clock_timestamp()+interval '1 minute'",
                                            "or true")),
    ]:
        check(label+" refused", query("begin;\n"+prefix+"\n"+payload+"\nrollback;", denied="P0001"), "P0001")
        check(label+" empty", query(empty), "0")
        check(label+" closed", query(verify), verified)

    query(activate)
    check("metadata after grant", query(active_check), active_ok)
    query("create role m5_observer nologin;")
    check("observer", query("set role m5_observer;\n"+active_check), active_ok)
    check("one timed slot", query(f"""select count(*)=1 and bool_and(actor='{A}'
        and starts='{slot}'::timestamptz and ends-starts=interval '20 minutes'
        and preview_cap=1 and issued=0) from noura_m5.food_pilot;"""), "t")
    check("second activation refused", query(activate, denied="P0001"), "P0001")
    check("too early", query(call(1), denied="42501"), "42501")
    check("no automatic log", query(COUNT), "0|0|0")
    check("anon denied", query(call(1).replace("role authenticated", "role anon"), denied="42501"), "42501")
    check("service denied", query(call(1).replace("role authenticated", "role service_role"),
                                  denied="42501"), "42501")
    check("direct table denied", query("set role authenticated; select * from noura_m5.food_pilot;",
                                       denied="42501"), "42501")
    check("quota RPC denied", query("set role authenticated; select public.m5_assistant_admit_v2(true);",
                                    denied="42501"), "42501")

    # Only in the fake cluster: first roll back a rehearsal of stopping before T.
    scheduled = query("begin;\n"+stop+"\nselect bool_and(ends<=clock_timestamp()) "
                      "from noura_m5.food_pilot;\nrollback;")
    check("can stop before start", scheduled, "t")
    # Rehearse a committed early stop, then model its exact recorded UTC minute
    # only in this new disposable cluster. Do not accept a live clock or owner.
    unused = UNUSED.read_text(encoding="utf-8")
    def render_unused(actor, when):
        require(actor in (A, B) and re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ", when),
                "synthetic binding only")
        return unused.replace("__NOURA_OWNER_A_UUID__", actor).replace("__NOURA_START_UTC__", when)

    new_slot = stamp(12)
    candidate = render_unused(A, new_slot)
    check("still scheduled refused", query(candidate, denied="P0001"), "P0001")
    query(stop)
    check("stop marker", query("select ends-starts=interval '1 microsecond' and ends<=now() "
                               "from noura_m5.food_pilot;"), "t")
    check("stopped denies preview", query(call(1), denied="42501"), "42501")
    cutoff = "timestamptz '2026-12-13 09:55:31+00'"
    query(f"update noura_m5.food_pilot set starts={cutoff}-interval '1 microsecond',ends={cutoff};")
    unchanged = (f"select count(*)=1 and bool_and(actor='{A}' and ends={cutoff} and "
                 "ends-starts=interval '1 microsecond' and issued=0 and preview_cap=1) "
                 "from noura_m5.food_pilot;")
    cases = [
        ("wrong owner", "", render_unused(B, new_slot)),
        ("expired proposal", "", render_unused(A, stamp(-1))),
        ("too far ahead", "", render_unused(A, stamp(45))),
        ("ticket consumed", "update noura_m5.food_pilot set issued=1;", candidate),
        ("altered cap", "update noura_m5.food_pilot set preview_cap=2;", candidate),
        ("wrong stop minute", "update noura_m5.food_pilot set starts=starts-interval '5 minutes', "
         "ends=ends-interval '5 minutes';", candidate),
        ("ordinary expired", "update noura_m5.food_pilot set starts=ends-interval '20 minutes';", candidate),
        ("unexpected roster", "insert into noura_m5.food_pilot(actor,starts,ends,preview_cap) "
         f"values ('{B}',now(),now()+interval '1 hour',1);", candidate),
        ("missing grant", "revoke usage on schema noura_m5 from authenticated;", candidate),
        ("extra grant", "grant usage on schema noura_m5_budget to authenticated;", candidate),
        ("leftover proof", "insert into noura_m5.food_previews"
         "(actor,command_key,session_ref,challenge,payload_hash,source_digest,expires_at) "
         f"values ('{A}','{A}','{A}','{A}',decode('00','hex'),decode('00','hex'),now());", candidate),
        ("source drift", "update public.catalog_foods set calories_per_100g=131 "
         "where catalog_key='starter-v1-c16';", candidate),
        ("ineligible A", f"update auth.users set deleted_at=now() where id='{A}';", candidate),
        ("late failure", "", candidate.replace("or opens<=clock_timestamp()+interval '1 minute'", "or true")),
    ]
    for label, prefix, stmt in cases:
        check("slot rejection " + label,
              query("begin;\n" + prefix + "\n" + stmt + "\nrollback;", denied="P0001"), "P0001")
        check("slot unchanged " + label, query(unchanged), "t")
    query(candidate)
    check("only time changed", query(f"select count(*)=1 and bool_and(actor='{A}' and issued=0 "
          f"and preview_cap=1 and starts='{new_slot}'::timestamptz and ends-starts=interval '20 minutes') "
          "from noura_m5.food_pilot;"), "t")
    check("second reschedule rejected", query(candidate, denied="P0001"), "P0001")
    check("grants preserved", query(active_check), active_ok)
    check("no journal before window", query(COUNT), "0|0|0")
    check("still before slot", query(call(1), denied="42501"), "42501")
    # Advance the fixture to the window instead of waiting eight minutes.
    query("update noura_m5.food_pilot set starts=now()-interval '1 minute',ends=now()+interval '19 minutes';")
    check("B denied", query(call(1, actor=B), denied="42501"), "42501")
    check("B private denied", query(call(1, actor=B).replace("public.m5_food_action_v1",
        "noura_m5.m5_food_action_v1"), denied="42501"), "42501")
    check("before preview", query("select issued from noura_m5.food_pilot;"), "0")
    left, right = pair("one preview", call(1), call(2), "PT429")
    ticket = json.loads(left)
    check("allowed preview", ticket["status"], "preview")
    check("second refused", right, "PT429")
    check("one ticket", query("select issued,(select count(*) from noura_m5.food_previews) "
                              "from noura_m5.food_pilot;"), "1|1")
    check("zero log", query(COUNT), "0|0|0")
    check("no application before confirm", read(1,"lookup")["status"], "unknown")
    check("wrong body", query(call(1,"confirm",grams="125",ticket=ticket["challenge"]),
                              denied="23505"), "23505")
    check("wrong session", query(call(1,"confirm",sid=ALT,ticket=ticket["challenge"]),
                                 denied="PT409"), "PT409")
    check("wrong session no write", query(COUNT), "0|0|0")
    # Exercise stopping with a pending preview in a rolled-back local branch only.
    closed_preview = query("begin;\n"+stop+"\n"+call(1,"lookup")+"\nrollback;")
    check("stop expires pending", json.loads(closed_preview)["status"], "expired_unapplied")
    confirm = call(1,"confirm",ticket=ticket["challenge"])
    left, right = pair("same ticket", confirm, confirm)
    receipt = json.loads(left)
    check("one applied", receipt["status"]=="applied" and receipt["replayed"] is False, True)
    check("same receipt", json.loads(right)=={**receipt,"replayed":True}, True)
    check("one business row", query(COUNT), "1|1|1")
    query(stop)
    check("cannot issue", query(call(3), denied="42501"), "42501")
    check("receipt after stop", read(1,"lookup",sid=ALT)=={**receipt,"replayed":True}, True)
    check("B cannot read receipt", read(1,"lookup",actor=B)["status"], "unknown")

    # B has a previous manual M1 receipt under exactly the same key as A.
    # Use a rolled-back transaction only. Exercise the endpoint as B, with no B pilot.
    manual = f"""begin;
      set local fixture.actor='{B}';
      set local fixture.sid='{B}';
      select result_version,replayed from public.log_food_entry(
        '{food_id}',null,null,null,150,{date},'meal',2,null,
        '20000000-0000-4000-8000-000000000001');
      set local role authenticated;
      do $fixture$
      begin
        perform public.m5_food_action_v1('lookup','20000000-0000-4000-8000-000000000001',
          '{food_id}',{date},150,'2',null,0);
        raise exception 'unexpected M5 result for M1 key';
      exception when unique_violation then
        if sqlerrm <> 'Receipt mismatch' then raise; end if;
      end;
      $fixture$;
      reset role;
      {COUNT}
      rollback;"""
    check("B manual key conflict", query(manual), "1|f\n2|2|1")
    check("manual branch rolled back", query(COUNT), "1|1|1")
    check("B lookup after rollback", read(1,"lookup",actor=B)["status"], "unknown")
    check("A unaffected by B conflict", read(1,"lookup",sid=ALT)=={**receipt,"replayed":True}, True)
    check("cannot rollback data", query(revert, denied="P0001"), "P0001")
    check("cannot reopen", query(activate, denied="P0001"), "P0001")
    check("keeps recovery", query(active_check), active_ok)
    check("no duplicates", query(COUNT), "1|1|1")
    check("budget empty", query("select (select count(*) from noura_m5_budget.pilot),"
        "(select count(*) from noura_m5_budget.participant),"
        "(select count(*) from noura_m5_budget.minute_slot);"), "0|0|0")


def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--approved-isolated-food-unused-slot-v01-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    verify_inputs()
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-food-unused-slot-v01-" + uuid.uuid4().hex)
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
        require(len(checks) == 111 and len({item["name"] for item in checks}) == 111, "case coverage")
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
