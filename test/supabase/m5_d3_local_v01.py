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


def exercise(query,checks):
    def check(name,value,expected):
        require(value==expected,name)
        checks.append(dict(name=name,actual=value,expected=expected))
    ddl=ROOT/"supabase/migrations/20261214155000_nutrition_goal_versions.sql"
    require(digest(ddl)=="95b31a2e3cf09eb90f923795348f80297e3744c6c0e998efd6ea2fce7c6bb0cd","DDL changed")
    query("""create role authenticated; create role anon; create schema auth;
      create function auth.uid() returns uuid language sql stable as $$
      select current_setting('test.actor',true)::uuid $$;
      grant usage on schema auth to authenticated;
      create table public.nutrition_targets(user_id uuid primary key,daily_calories int,protein_grams int,
        created_at timestamptz,updated_at timestamptz,calculated_at timestamptz);""")
    a,b=str(uuid.uuid4()),str(uuid.uuid4())
    query(f"insert into nutrition_targets values('{a}',2000,120,'2026-01-01Z','2026-01-02 17:00Z','2026-01-02 16:59Z');")
    query("begin;"+ddl.read_text()+"commit;")
    select="select count(*) from nutrition_goal_versions"
    check("seed effective next full day",query(select+" where effective_on='2026-01-04';"),"1")
    query(f"insert into nutrition_targets values('{b}',1800,80,now(),now(),now());")
    check("insert",query(select+";"),"2")
    query(f"update nutrition_targets set daily_calories=2200 where user_id='{a}';update nutrition_targets set daily_calories=2300,protein_grams=0 where user_id='{a}';")
    check("day coalesced",query(select+";"),"3")
    check("old frozen",query(select+" where daily_calories=2000 and protein_grams=120;"),"1")
    check("last version wins",query(select+" where daily_calories=2300 and protein_grams=0;"),"1")
    for actor,n,label,other in [(a,2,'A',b),(b,1,'B',a)]:
        role=f"set role authenticated;set test.actor='{actor}';"
        check(label+" own",query(role+select+";"),str(n))
        check(label+" other",query(role+select+f" where user_id='{other}';"),"0")
        for verb in ["update nutrition_goal_versions set protein_grams=111","delete from nutrition_goal_versions","insert into nutrition_goal_versions default values"]:
            check(label+" denied "+verb.split()[0],query(role+verb+";",denied="42501"),"42501")
    check("anon",query("set role anon;"+select+";",denied="42501"),"42501")
    check("no function access",query("select has_function_privilege('authenticated','public.noura_capture_goal()','EXECUTE');"),"f")
    query(f"delete from nutrition_targets where user_id='{b}';")
    check("delete cascade",query(select+";"),"2")

def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--approved-isolated-d3-v01-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    require((PORTABLE / "pgsql/bin/pg_ctl.exe").is_file(),"local postgres")
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-d3-v01-" + uuid.uuid4().hex)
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
        require(len(checks) == 18 and len({item["name"] for item in checks}) == 18, "case coverage")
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
