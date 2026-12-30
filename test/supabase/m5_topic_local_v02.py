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


TOPIC = {'supabase/proposals/m5_topic_activate_template_v01.sql': '4f8f2eaf71a888c8718a46510e4ec84ae56ed3dee4da993a1f6a4e581cbb6010', 'supabase/proposals/m5_topic_stop_v01.sql': 'bc6eed5d56c50ccd938f26b8cfaffcc6212e89e7f44b2b9c5454b515596b2f28', 'supabase/proposals/m5_topic_verify_v01.sql': 'be2dbf45dffe61653cf0d3560b8c74db8e045a24cbbc9c2297ed733c5967a40a'}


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
    query(fixtures["bootstrap"]())
    query(fixtures["APPLY"].read_text(encoding="utf8"))
    old=runpy.run_path(str(fixtures["BIND"]))["bind"]
    slot = query("""select to_char(timezone('UTC',clock_timestamp()) +
        interval '10 minutes', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');""")
    query(old(actor,slot).decode())
    stop=fixtures["STOP_FOOD"].read_text(encoding="utf8")
    paths={str(k):ROOT/k for k in TOPIC}
    require(all(digest(path)==TOPIC[k] for k,path in paths.items()), "topic source changed")
    def load(fragment):
        return next(path for k,path in paths.items() if fragment in k).read_text(encoding="utf8")
    raw=load("activate_template")
    def activation(owner=actor,time=slot):
        return raw.replace("__NOURA_OWNER_A_UUID__",str(uuid.UUID(owner))).replace("__NOURA_START_UTC__",time)
    def reject(label,sql):
        check(label,query(sql,denied="P0001"),"P0001")
    def admit(owner=actor,reserve=True,denied=False):
        return query(f"set role authenticated; set fixture.actor='{owner}'; set fixture.sid='{owner}'; "
                     f"select public.m5_assistant_admit_v2({str(reserve).lower()});",denied=denied)
    resume_path = ROOT / "supabase/proposals/m5_topic_resume_template_v02.sql"
    verify_path = ROOT / "supabase/proposals/m5_topic_verify_v02.sql"
    require(digest(resume_path) == "ec47f56dca50b7926f9783e3e428a0622af7e3200098c6ab7a79a78ccba5bf58" and digest(verify_path) == "c4be287f3b41301435699a69af3807467d4d05a6770d7671361414d38003a5c6", "v02 sources changed")
    def resume(owner=actor, prior=None, start=slot):
        body = resume_path.read_text(encoding="utf8")
        for token,value in [
            ("__NOURA_FOOD_A_SHA256__",hashlib.sha256(("noura-m5-food-v1/"+str(uuid.UUID(owner))).encode()).hexdigest()),
            ("__NOURA_PREVIOUS_UTC__",prior or previous),
            ("__NOURA_START_UTC__",start)
        ]:
            require(body.count(token)==1 and re.fullmatch(r"[0-9a-f]{64}|[0-9T:Z-]{20}",value),"binding")
            body=body.replace(token,value)
        return body
    def counts():
        return query("select a.used,b.used,total_cap,account_cap,minute_cap from noura_m5_budget.pilot a cross join noura_m5_budget.participant b")
    def minute():
        return query("select reserved_at from noura_m5_budget.minute_slot")
    query(stop)
    previous="2000-01-01T00:00:00Z"
    reject("empty budget",resume())
    query(activation())
    query("""update noura_m5_budget.pilot set starts=date_trunc('second',now()-interval '2 minutes'),
             ends=now()+interval '7 minutes'""")
    previous=query("""select to_char(timezone('UTC',starts), 'YYYY-MM-DD"T"HH24:MI:SS"Z"') from noura_m5_budget.pilot""")
    check("initial reservation",admit(),"reserved")
    reject("still active",resume())
    query(load("topic_stop"))
    check("closed after one",counts(),"1|1|3|3|1")
    check("grant revoked",admit(denied="42501"),"42501")
    reject("wrong participant",resume(owner=other))
    reject("wrong previous",resume(prior=slot))
    reject("start in past",resume(start=previous))
    reject("inconsistent usage", "begin;update noura_m5_budget.participant set used=0;"+resume())
    reject("extra participant",f"begin;insert into noura_m5_budget.participant(actor) values('{other}');"+resume())
    reject("missing minute", "begin;delete from noura_m5_budget.minute_slot;"+resume())
    reject("wrong time", "begin;update noura_m5_budget.minute_slot set reserved_at=now()+interval '1 hour';"+resume())
    reject("more than one minute row","begin;insert into noura_m5_budget.minute_slot values(now());"+resume())
    reject("food still active","begin;update noura_m5.food_pilot set starts=now(), ends=now()+interval '3 minutes';"+resume())
    check("unchanged after denials",counts(),"1|1|3|3|1")
    # A fresh reservation must not be cleared, even before the real opening.
    recent=minute()
    query(resume())
    check("recent minute survives",minute(),recent)
    report=query(verify_path.read_text(encoding="utf8")).split("|")
    check("recent minute blocks readiness",report[:-1],["t"]*19+["f"])
    check("resumed caps",counts(),"1|1|4|4|1")
    reject("no double grant",resume())
    check("not open yet",admit(),"denied")
    # Age the synthetic reservation only. No production template alters it.
    query("update noura_m5_budget.minute_slot set reserved_at=now()-interval '61 seconds'")
    report=query(verify_path.read_text(encoding="utf8")).split("|")
    check("20 verify conditions",report[:-1],["t"]*20)
    check("correct UTC start",query(f"select starts='{slot}' from noura_m5_budget.pilot"),"t")
    query("update noura_m5_budget.pilot set starts=now()-interval '1 minute', ends=now()+interval '9 minutes'")
    check("wrong owner",admit(other),"denied")
    check("other cannot read table",query("set role authenticated;select * from noura_m5_budget.participant",denied="42501"),"42501")
    check("read check",admit(reserve=False),"allowed")
    for n in (2,3,4):
        check("reservation "+str(n),admit(),"reserved")
        check("minute guard "+str(n),admit(),"quota")
        query("update noura_m5_budget.minute_slot set reserved_at=now()-interval '61 seconds'")
    check("no fifth",admit(),"quota")
    check("postflight",admit(reserve=False),"allowed")
    query(load("topic_stop"))
    check("closed",admit(denied="42501"),"42501")
    check("counts after stop",counts(),"4|4|4|4|1")
    check("no business changes",query(fixtures["COUNT"]),"0|0|0")
    check("food grants unchanged",query((ROOT/'supabase/proposals/m5_food_pilot_verify_v01.sql').read_text(encoding="utf8")).split("|"),["t"]*17)
    reject("no replay after stop",resume())


def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--approved-isolated-topic-v02-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    verify_inputs()
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-topic-v02-" + uuid.uuid4().hex)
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
        require(len(checks) == 38 and len({item["name"] for item in checks}) == 38, "case coverage")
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
