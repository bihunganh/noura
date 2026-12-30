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

    source=ROOT/"test/supabase/m5_food_after_close_bind_v01.py"
    require(digest(source)=="42866a4233d68c9f6630d6e0cd6aafb99ed09461578408f9882168c2b4b468b4", "binder changed")
    renderer=runpy.run_path(str(source))
    renderer["self_test"]()
    actor=fixtures["A"]
    other=fixtures["B"]
    inputs={'open': '62514ef5490946ffa9066eb61ef5c1b4e81d736360c28793aa18dca4a9d0f80f', 'verify': '53bcfdab42e9126c98dd330f9a6b2d2f3c20a0fd5af2862c39cd4844d09f974a', 'stop': '51ff83712938f54caa244854a4d6159d716f5be28885c06bdea71e31c0ad29f4', 'stopped': 'cabe0afb80ecfa8637771097fbcb0fcbbb84e93e1df7092ad3fa6924656c7a75'}
    def file(name):
        path=ROOT/'supabase/proposals'/('m5_demo_'+name+'_v01.sql')
        require(digest(path)==inputs[name],"template drift")
        return path.read_text(encoding="utf8")
    opening,verify,closing,post=[file(name) for name in ('open','verify','stop','stopped')]
    query(fixtures["bootstrap"]())
    query(fixtures["APPLY"].read_text(encoding="utf8"))
    old=runpy.run_path(str(fixtures["BIND"]))["bind"]
    slot = query("""select to_char(timezone('UTC',clock_timestamp()) +
        interval '10 minutes', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');""")
    query(old(actor,slot).decode())
    stop=fixtures["STOP_FOOD"].read_text(encoding="utf8")
    food=query("select id from public.catalog_foods where catalog_key='starter-v1-c16'")
    day=query("select ((clock_timestamp() at time zone 'UTC')+interval '7 hours')::date;")
    def rpc(num, mode, proof=None, who=actor, reject=None, grams=150):
        key=f"20000000-0000-4000-8000-{num:012d}"
        challenge="null" if proof is None else f"'{uuid.UUID(proof)}'"
        rpc_sql=(f"set role authenticated; set fixture.actor='{who}'; set fixture.sid='{who}'; "
                 f"select public.m5_food_action_v1('{mode}','{key}','{uuid.UUID(food)}','{day}',"
                 f"{grams},'2',{challenge},420);")
        out=query(rpc_sql,denied=reject or False)
        return out if reject else json.loads(out)
    open_fake="update noura_m5.food_pilot set starts=now()-interval '1 minute',ends=now()+interval '19 minutes';"
    query(open_fake)
    ticket=rpc(1,'preview')
    check('first preview',ticket['status'],'preview')
    query(stop)
    check('old resolution',rpc(1,'lookup')['status'],'expired_unapplied')

    check("closed first",rpc(1,"close_expired")["status"],"closed_unapplied")
    query(open_fake+"update noura_m5.food_pilot set preview_cap=2;")
    second=rpc(2,"preview")
    receipt=rpc(2,"confirm",second["challenge"])
    query(stop)
    check("saved second",query(fixtures["COUNT"]),"1|1|1")
    # Construct a spent, closed predecessor on synthetic rows only.
    previous='2026-12-14T02:49:00Z'
    food_slot='2026-12-13T17:50:00Z'
    query(f'''update noura_m5.food_pilot set starts='{food_slot}', ends='{food_slot}'::timestamptz+interval '1 minute';
              insert into noura_m5_budget.pilot values(true,'{previous}','{previous}'::timestamptz+interval '4 minutes',4,1,4,4);
              insert into noura_m5_budget.participant values('{actor}',4);
              insert into noura_m5_budget.minute_slot values('{previous}'::timestamptz+interval '2 minutes');''')
    def bind(owner=actor,start=slot):
        sql=opening
        for key,val in [('__NOURA_START_UTC__',start),('__NOURA_PREVIOUS_UTC__',previous),
                        ('__NOURA_FOOD_PREVIOUS_UTC__',food_slot),
                        ('__NOURA_FOOD_A_SHA256__',hashlib.sha256(('noura-m5-food-v1/'+str(uuid.UUID(owner))).encode()).hexdigest())]:
            require(sql.count(key)==1,"one placeholder")
            sql=sql.replace(key,val)
        return sql
    def deny(label,prefix='',body=None):
        check(label,query("begin;"+prefix+(body or bind())+"rollback;",denied='P0001'),'P0001')
    def admit(owner=actor,reserve=True,denied=False):
        return query(f"set role authenticated; set fixture.actor='{owner}'; set fixture.sid='{owner}'; "
                     f"select public.m5_assistant_admit_v2({str(reserve).lower()});",denied=denied)
    def counters():
        return query('select f.issued, b.used,p.used from noura_m5.food_pilot f cross join noura_m5_budget.pilot b cross join noura_m5_budget.participant p')
    def stop_at(instant):
        return closing.replace('__NOURA_START_UTC__',instant)
    deny('wrong owner',body=bind(other))
    deny('invalid start',body=bind(start=previous))
    deny('unexpected grant','grant usage on schema noura_m5_budget to authenticated;')
    deny('unresolved food','update noura_m5.food_previews set closed=false where closed;')
    deny('missing receipt','delete from public.food_mutation_receipts;')
    deny('missing participant','delete from noura_m5_budget.participant;')
    deny('unexpected participant',f"insert into noura_m5_budget.participant values('{other}',0);")
    deny('reset counters','update noura_m5_budget.pilot set used=0;')
    deny('changed food cap','update noura_m5.food_pilot set preview_cap=3;')
    deny('changed catalog',"update public.catalog_foods set calories_per_100g=90 where catalog_key='starter-v1-c16';")
    deny('minute drift','update noura_m5_budget.minute_slot set reserved_at=now();')
    deny('stop unrelated slot',body=stop_at(slot))
    check('unchanged counters',counters(),'2|4|4')
    check('no grant on denial',admit(denied='42501'),'42501')
    # Exercise early stop in a transaction that is rolled back on this cluster.
    check('early stop',query('begin;'+bind()+stop_at(slot)+'select ends<=clock_timestamp() from noura_m5.food_pilot;rollback;'),'t')
    query(bind())
    deny('no second grant')
    check('all admission conditions',query(verify).split('|')[:-1],['t']*21)
    check('retained counters',counters(),'2|4|4')
    check('AI before time',admit(),'denied')
    check('Food before time',rpc(3,'preview',reject='42501'),'42501')
    check('historical replay',rpc(2,'lookup'),dict(receipt,replayed=True))
    check('wrong stop guard',query(stop_at(previous),denied='P0001'),'P0001')
    active=query('''select to_char(timezone('UTC',clock_timestamp())-interval '5 minutes','YYYY-MM-DD"T"HH24:MI:SS"Z"');''')
    def times(instant):
        for table in ('noura_m5.food_pilot','noura_m5_budget.pilot'):
            query(f"update {table} set starts='{instant}', ends='{instant}'::timestamptz+interval '24 hours';")
    times(active)
    check('B food',rpc(3,'preview',who=other,reject='42501'),'42501')
    check('B AI',admit(other),'denied')
    check('A no direct access',query('set role authenticated;select * from noura_m5.food_previews;',denied='42501'),'42501')
    check('anonymous food',query('set role anon;select public.m5_food_action_v1(null,null,null,null,null,null,null,null);',denied='42501'),'42501')
    check('anonymous AI',query('set role anon;select public.m5_assistant_admit_v2(true);',denied='42501'),'42501')
    check('AI admission check',admit(reserve=False),'allowed')

    rpc(3,'preview')
    rpc(4,'preview')
    token=rpc(5,'preview',grams=100)
    saved=rpc(5,'confirm',token['challenge'],grams=100)
    query(stop_at(active))
    check("closed before split",query(post),'t|4|t|t|t|t|t')
    closed=query("select ends::text from noura_m5.food_pilot")
    pins={'m5_demo_food_only_resume_v01': 'bf1811b92d0d9dbc53605fc32e4cbb346836131ac5d0f6b26903284f81cfc88d', 'm5_demo_food_only_stop_v01': '0c88dda9d0d651830239d89c28e5ddcce24b35417e09561be1ccdf41680711be', 'm5_demo_ai_only_resume_v01': 'e1ccd98e25e34a425bff09638c78219023193dbf09c46ea9c26cb4d4b03a1c78'}
    def materialize(op):
        name='m5_demo_'+op+'_v01'
        path=ROOT/'supabase/proposals'/(name+'.sql')
        require(digest(path)==pins[name],'source changed')
        sql=path.read_text(encoding='utf8')
        owner=hashlib.sha256(('noura-m5-food-v1/'+actor).encode()).hexdigest()
        sql=sql.replace('__NOURA_START_UTC__',active).replace('__NOURA_CLOSED_UTC__',closed).replace('__NOURA_FOOD_A_SHA256__',owner)
        require('__NOURA_' not in sql,'unbound')
        return sql
    food_start=materialize('food_only_resume')
    ai_start=materialize('ai_only_resume')
    food_close=materialize('food_only_stop')
    deny('AI cannot start first',body=ai_start)
    deny('reject shifted cutoff',body=food_start.replace(closed,previous))
    deny('reject changed count','update noura_m5.food_pilot set issued=4;',food_start)
    deny('reject dropped receipt','delete from public.food_mutation_receipts;',food_start)
    deny('reject live ticket',"update noura_m5.food_previews set expires_at=now()+interval '1 minute' where not applied and not closed;",food_start)
    deny('reject actor drift',"update noura_m5.food_pilot set actor='"+other+"';",food_start)
    check('stop food separately',query('begin;'+food_start+food_close+"select ends<=now()+interval '1 minute' from noura_m5.food_pilot;rollback;"),'t')
    query(food_start)
    deny('no repeated food',body=food_start)
    check('independent food',counters(),'5|4|4')
    check('AI remains revoked',admit(denied='42501'),'42501')
    check('old expiry retained',rpc(3,'lookup')['status'],'expired_unapplied')
    check('old receipt retained',rpc(5,'lookup',grams=100),dict(saved,replayed=True))
    check('reject B preview',rpc(6,'preview',who=other,reject='42501'),'42501')
    query(ai_start)
    deny('no repeated AI',body=ai_start)
    deny('no food stop during AI',body=food_close)
    check('unchanged deadline',query("select f.ends=b.ends and f.ends=f.starts+interval '24 hours' from noura_m5.food_pilot f cross join noura_m5_budget.pilot b"),'t')
    check('AI B still denied',admit(other),'denied')
    check('AI active',admit(reserve=False),'allowed')
    check('three reserved',[admit() for _ in range(3)],['reserved']*3)
    check('food preview still works',rpc(6,'preview')['status'],'preview')
    check('counters retained',counters(),'6|7|7')
    query(stop_at(active))
    check('stop both',query(post),'t|7|t|t|t|t|t')
    check('no extra writes',query(fixtures["COUNT"]),'2|2|2')
    deny('never revive spent pilot',body=food_start)
def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--isolated-demo-split-v01-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    verify_inputs()
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-demo-split-v01-" + uuid.uuid4().hex)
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
        require(len(checks) == 57 and len({item["name"] for item in checks}) == 57, "case coverage")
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
