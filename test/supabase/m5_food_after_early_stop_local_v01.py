"""M5 offline metadata controls. Synthetic fixtures in a new local cluster only."""
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import secrets
import socket
import subprocess
import sys
import uuid

BASE = Path(__file__).resolve().with_name("m5_food_pilot_local_v01.py")
if hashlib.sha256(BASE.read_bytes()).hexdigest() != "f1889bebdf745e7b51cc85fe3618529714c998d3734abcad2bb7de204f2e0c68":
    raise RuntimeError("fixture harness changed")
fixtures = runpy.run_path(str(BASE))
ROOT, PORTABLE, VALIDATION = (fixtures[k] for k in ("ROOT", "PORTABLE", "VALIDATION"))
digest, require = fixtures["digest"], fixtures["require"]
PROBE = ROOT / "supabase/proposals/m5_food_writer_metadata_v01.sql"


def verify_inputs():
    require(digest(PROBE) == "5cebb8bc0af5bba316ccd06e91269b92772a4a3332d23949546dcadeeeaf109c", "metadata query changed")
    fixtures["verify_inputs"]()


def exercise(query, checks):
    def check(name, value, expected):
        require(value == expected, name)
        checks.append(dict(name=name,actual=value,expected=expected))

    source=ROOT/"test/supabase/m5_food_after_early_stop_bind_v01.py"
    require(digest(source)=="a252cc0b4da046e5304bf1ce8ab11627040f4611aff4ce1a55f570f9c255b2a1", "binder changed")
    renderer=runpy.run_path(str(source))
    renderer["self_test"]()
    actor=fixtures["A"]
    other=fixtures["B"]
    query(fixtures["bootstrap"]())
    query(fixtures["APPLY"].read_text(encoding="utf8"))
    old=runpy.run_path(str(fixtures["BIND"]))["bind"]
    slot = query("""select to_char(timezone('UTC',clock_timestamp()) +
        interval '10 minutes', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');""")
    query(old(actor,slot).decode())
    stop=fixtures["STOP_FOOD"].read_text(encoding="utf8")
    sql=renderer["bind"](actor,slot).decode()
    def denied(name, prefix, candidate=sql):
        check(name,query("begin; "+prefix+" "+candidate+" rollback;",denied="P0001"),"P0001")
    denied("no previous ticket","")
    food=query("select id from public.catalog_foods where catalog_key='starter-v1-c16'")
    day=query("select ((clock_timestamp() at time zone 'UTC')+interval '7 hours')::date;")
    def rpc(num, mode, proof=None, who=actor, reject=None):
        key=f"20000000-0000-4000-8000-{num:012d}"
        challenge="null" if proof is None else f"'{uuid.UUID(proof)}'"
        rpc_sql=(f"set role authenticated; set fixture.actor='{who}'; set fixture.sid='{who}'; "
                 f"select public.m5_food_action_v1('{mode}','{key}','{uuid.UUID(food)}','{day}',"
                 f"150.0000,'2',{challenge},420);")
        out=query(rpc_sql,denied=reject or False)
        return out if reject else json.loads(out)
    open_fake="update noura_m5.food_pilot set starts=now()-interval '1 minute',ends=now()+interval '19 minutes';"
    query(open_fake)
    ticket=rpc(1,'preview')
    check('first preview',ticket['status'],'preview')
    query(stop)
    check('old resolution',rpc(1,'lookup')['status'],'expired_unapplied')
    # Rehearse the original cap bump and an early STOP using only fake rows.
    query("""update noura_m5.food_pilot set starts='2026-12-13 10:42:00+00',ends='2026-12-13 10:43:09+00';""")
    denied("prior stopped slot not eligible","")
    old_renderer = ROOT / "test/supabase/m5_food_after_close_bind_v01.py"
    require(digest(old_renderer) == "42866a4233d68c9f6630d6e0cd6aafb99ed09461578408f9882168c2b4b468b4", "prior binder changed")
    prior = runpy.run_path(str(old_renderer))["bind"](actor,slot).decode()
    with_marker = """update noura_m5.food_pilot set preview_cap=2,
        starts=timestamptz '2026-12-13 17:17:22+00'-interval '1 microsecond',
        ends=timestamptz '2026-12-13 17:17:22+00';"""
    denied("not closed",with_marker)
    check("close first",rpc(1,'close_expired')['status'],'closed_unapplied')
    query(prior)
    denied("previous window still scheduled","")
    query(stop)
    check("early stop preserves quota and duration",query(
        "select preview_cap,issued,ends-starts=interval '1 microsecond' from noura_m5.food_pilot;"),"2|1|t")
    query(with_marker)
    denied("longer stop marker","update noura_m5.food_pilot set starts=starts-interval '1 microsecond';")
    denied("cutoff too early","update noura_m5.food_pilot set starts=starts-interval '1 minute',ends=ends-interval '1 minute';")
    denied("cutoff too late","update noura_m5.food_pilot set starts=starts+interval '1 minute',ends=ends+interval '1 minute';")
    denied("preview already consumed","update noura_m5.food_pilot set issued=2;")
    denied("cap reduced","update noura_m5.food_pilot set preview_cap=1;")
    denied("other owner","",renderer["bind"](other,slot).decode())
    denied("future expiry","update noura_m5.food_previews set expires_at=now()+interval '5 minutes';")
    denied("applied state","update noura_m5.food_previews set applied=true,closed=false;")
    denied("counter reset","update noura_m5.food_pilot set issued=0;")
    denied("cap altered","update noura_m5.food_pilot set preview_cap=3;")
    denied("cutoff moved","update noura_m5.food_pilot set ends=ends+interval '2 minutes';")
    denied("unexpected receipt","""insert into public.food_mutation_receipts
      (user_id,idempotency_key,operation,request_payload,result_resource_id,result_version)
      select actor,command_key,'log_food_entry','{}',gen_random_uuid(),1 from noura_m5.food_previews;""")
    check("negative cases left no rows",query(fixtures["COUNT"]),"0|0|0")
    query(sql)
    denied("second scheduling","")
    check("preserved first issued",query("select preview_cap,issued from noura_m5.food_pilot;"),"2|1")
    check("unchanged privileges",query(fixtures["ACTIVE"].read_text(encoding="utf8")),"|".join(["t"]*17))
    check("before slot",rpc(2,"preview",reject="42501"),"42501")
    query(open_fake)
    check("old key blocked",rpc(1,"confirm",ticket["challenge"],reject="PT409"),"PT409")
    check("different actor",rpc(2,"preview",who=other,reject="42501"),"42501")
    t=rpc(2,"preview")
    check("new key",t["key"]!=ticket["key"],True)
    check("new challenge",t["challenge"]!=ticket["challenge"],True)
    check("third preview blocked",rpc(3,"preview",reject="PT429"),"PT429")
    check("old proof rejected",rpc(2,"confirm",ticket["challenge"],reject="PT409"),"PT409")
    check("no pre-confirm write",query(fixtures["COUNT"]),"0|0|0")
    first=rpc(2,"confirm",t["challenge"])
    check("confirmed",[first["status"],first["replayed"],first["result_version"]],["applied",False,1])
    check("duplicate returns original",rpc(2,"confirm",t["challenge"]),dict(first,replayed=True))
    query(stop)
    check("same lookup after stop",rpc(2,"lookup"),dict(first,replayed=True))
    check("original closed after stop",rpc(1,"lookup")["status"],"closed_unapplied")
    check("single write",query(fixtures["COUNT"]),"1|1|1")
    check("stopped",query("select ends<=clock_timestamp(),preview_cap,issued from noura_m5.food_pilot;"),"t|2|2")
    check("original immutable",query("select count(*) from noura_m5.food_previews where closed and not applied;"),"1")


def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--approved-isolated-food-after-early-stop-v01-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    verify_inputs()
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-food-after-early-stop-v01-" + uuid.uuid4().hex)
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
                                  stderr=subprocess.DEVNULL, timeout=300 if name == "initdb" else 80,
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
        require(len(checks) == 39 and len({item["name"] for item in checks}) == 39, "case coverage")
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
