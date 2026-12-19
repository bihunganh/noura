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
    from concurrent.futures import ThreadPoolExecutor
    patch = ROOT / "supabase/migrations/20261214170500_m5_continuous.sql"
    require(digest(patch) == "e9b6e598df3f55565150dacc08124dde69595834d461b51ffbda1368e34506de","continuous hash")
    query("""update noura_m5.food_pilot set starts=now()-interval '1 hour', ends=now()+interval '23 hours',
                preview_cap=14,issued=14;
             insert into noura_m5_budget.pilot select true,starts,ends,34,5,34,8 from noura_m5.food_pilot;
             insert into noura_m5_budget.participant select actor,8 from noura_m5.food_pilot;
             grant usage on schema noura_m5_budget to authenticated;
             grant execute on function noura_m5_budget.m5_assistant_admit_v2(boolean) to authenticated;
             grant execute on function public.m5_assistant_admit_v2(boolean) to authenticated;""")
    migrate = patch.read_text(encoding="utf8")
    check('drift stops rollout',query('begin;update noura_m5_budget.pilot set used=9;'+migrate+'commit;',denied='P0001'),'P0001')
    query('begin;'+migrate+'commit;')
    def admit(who=actor,reserve=True):
        return query(f"set role authenticated; set fixture.actor='{who}'; set fixture.sid='{who}'; "
                     f"select public.m5_assistant_admit_v2({str(reserve).lower()})")
    def counts():
        return query('select p.reserved_count,a.reserved_count,p.used,a.used from noura_m5_budget.pilot p cross join noura_m5_budget.participant a')
    def pair(fn):
        with ThreadPoolExecutor(2) as pool:
            return sorted(pool.map(fn,[0,1]))
    check('carried',counts(),'8|8|8|8')
    check('anon denied',query('set role anon;select public.m5_assistant_admit_v2(true);',denied='42501'),'42501')
    check('private flags protected',query('set role authenticated; select food_enabled from noura_m5.food_pilot;',denied='42501'),'42501')
    check('private budget protected',query('set role authenticated; select ai_enabled from noura_m5_budget.pilot;',denied='42501'),'42501')
    query("""update noura_m5.food_pilot set starts=now()-interval '3 days',ends=now()-interval '2 days';
             update noura_m5_budget.pilot set starts=now()-interval '3 days',ends=now()-interval '2 days'""")
    check('unlisted Food',rpc(1,'preview',who=other,reject='42501'),'42501')
    check('unlisted AI',admit(other),'denied')
    check('verify after old expiry',admit(reserve=False),'allowed')
    check('no reserve on verify',counts(),'8|8|8|8')
    for i in range(5):
        check('reserve '+str(i),admit(),'reserved')
    check('minute cap',admit(),'quota')
    check('no leak on quota',counts(),'13|13|8|8')
    query("update noura_m5_budget.minute_slot set reserved_at=now()-interval '61 seconds';update noura_m5_budget.pilot set reserved_count=29")
    check('project last concurrent',pair(lambda _:admit()),['quota','reserved'])
    check('last reply available',admit(reserve=False),'allowed')
    check('project full',counts(),'30|14|8|8')
    query("update noura_m5_budget.pilot set reserved_count=12;update noura_m5_budget.participant set reserved_count=30;")
    check('personal daily cap',admit(),'quota')
    query("update noura_m5_budget.pilot set reserved_day=reserved_day-1,reserved_count=30;update noura_m5_budget.participant set reserved_day=reserved_day-1;")
    check('day rollover',pair(lambda _:admit()),['reserved','reserved'])
    check('fresh day exactly two',counts(),'2|2|8|8')
    check('no midnight minute reset',query("select count(*) from noura_m5_budget.minute_slot"),'3')
    check('Pacific daylight and winter dates',query("""select (timestamptz '2026-07-15 06:59:59+00' at time zone 'America/Los_Angeles')::date,
          (timestamptz '2026-12-15 08:00:00+00' at time zone 'America/Los_Angeles')::date"""),'2026-07-14|2026-12-15')
    query("update noura_m5_budget.pilot set ai_enabled=false")
    check('AI emergency stop',admit(),'denied')
    t=rpc(1,'preview')
    rpc_token=t['challenge']
    check('Food independent of AI',t['status'],'preview')
    check('no action before confirm',query(fixtures['COUNT']),'0|0|0')
    check('same key edited payload',rpc(1,'confirm',t['challenge'],reject='23505',grams=100),'23505')
    check('rejected without write',query(fixtures['COUNT']),'0|0|0')
    check('duplicate commit',pair(lambda _:rpc(1,'confirm',t['challenge'])['replayed']),[False,True])
    check('one result',query(fixtures['COUNT']),'1|1|1')
    check('lost response lookup',rpc(1,'lookup')['status'],'applied')
    for i in range(2,10):
        check('preview '+str(i),rpc(i,'preview')['status'],'preview')
    def race(i):
        try:
            return rpc(10+i,'preview')['status']
        except RuntimeError as error:
            if 'PT429' not in str(error):raise
            return 'limited'
    check('food race',pair(race),['limited','preview'])
    check('food throttled',rpc(12,'preview',reject='PT429'),'PT429')
    query("update noura_m5.food_pilot set recent_previews=array[now()-interval '61 seconds']")
    for i in range(12,18):
        t=rpc(i,'preview')
        check('no historical cap '+str(i),t['status'],'preview')
    check('past finite limit',query("select count(*) from noura_m5.food_previews"),'16')
    check('bounded slots',query("select cardinality(recent_previews),issued from noura_m5.food_pilot"),'6|14')
    query("update noura_m5.food_pilot set food_enabled=false;update noura_m5_budget.pilot set ai_enabled=true")
    check('food stop',rpc(20,'preview',reject='42501'),'42501')
    check('food stop confirm',rpc(17,'confirm',t['challenge'],reject='42501'),'42501')
    check('lookup after stop',rpc(1,'lookup')['status'],'applied')
    check('pending unchanged',rpc(17,'lookup')['status'],'unknown')
    check('AI independent',admit(),'reserved')
    query("update noura_m5.food_previews set expires_at=now()-interval '1 second' where not applied")
    check('expiry lookup',rpc(17,'lookup')['status'],'expired_unapplied')
    check('close after stop',rpc(17,'close_expired')['status'],'closed_unapplied')
    check('no extra mutation',query(fixtures['COUNT']),'1|1|1')
    # Run only against the disposable fixture. A synthetic log exists here.
    src = fixtures["WRITER"].read_text(encoding="utf8")
    offset=src.index('create function public.delete_food_log_entry(')
    definition=src[offset:src.index('$function$;',offset)+len('$function$;')]
    query(definition+"""
      revoke all on function public.delete_food_log_entry(uuid,integer,uuid) from public,anon,authenticated;
      grant execute on function public.delete_food_log_entry(uuid,integer,uuid) to authenticated;""")
    target=uuid.UUID(query('select id from public.food_log_entries'))
    def remove(who,version,k,deny=False):
        return query(f"set role authenticated; set fixture.actor='{who}'; set fixture.sid='{who}'; "
          f"select replayed from public.delete_food_log_entry('{target}',{version},'70000000-0000-4000-8000-{k:012d}')",denied=deny)
    check('anon cannot remove',query(f"set role anon;select * from public.delete_food_log_entry('{target}',1,gen_random_uuid());",denied='42501'),'42501')
    check('foreign owner neutral response',remove(other,1,5),'f')
    check('row remains intact',query('select count(*) from public.food_log_entries'),'1')
    check('stale removal blocked',remove(actor,2,6,'PT409'),'PT409')
    check('stale preserves row',query('select count(*) from public.food_log_entries'),'1')
    check('duplicate removal',pair(lambda _:remove(actor,1,7)),['f','t'])
    check('log removed',query("select count(*) from public.food_log_entries"),'0')
    check('one owner receipt',query(f"select count(*) from public.food_mutation_receipts where user_id='{actor}' and operation='delete_food_log_entry'"),'1')
    check('old submit recovers original receipt',rpc(1,'confirm',rpc_token)['replayed'],True)
    check('never resurrect',query("select count(*) from public.food_log_entries"),'0')

def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--approved-isolated-continuous-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    verify_inputs()
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-removal-" + uuid.uuid4().hex)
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
        require(len(checks) == 68 and len({item["name"] for item in checks}) == len(checks), "case coverage")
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
