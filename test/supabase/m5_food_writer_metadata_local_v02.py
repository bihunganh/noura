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
    # No entrypoint from the prior test is called. No grant to an actual user.
    query(fixtures["bootstrap"]())
    query(fixtures["APPLY"].read_text(encoding="utf-8"))
    query("create role fixture_reader nologin;")
    probe = "set role fixture_reader;\n" + PROBE.read_text(encoding="utf-8")
    fields = ["read_only", "unique_writer", "contracts", "writer_access",
              "direct_writes_closed", "no_extra_insert_trigger", "no_insert_rule",
              "expected_unique_indexes", "columns_sha256", "constraints_sha256"]

    def check(label, actual, expected):
        checks.append({"name": label, "actual": actual, "expected": expected})
        require(actual == expected, label)

    def sample():
        row = query(probe).split("|")
        require(len(row) == len(fields), "single row")
        return dict(zip(fields, row))

    reference = sample()
    for name in fields[:8]:
        check(name, reference[name], "t")
    for name in fields[8:]:
        check(name + "_shape", bool(re.fullmatch("[0-9a-f]{64}", reference[name])), True)
    check("reference_repeat", sample(), reference)
    # Each control only changes the synthetic cluster. Metadata probe stays byte-identical.
    def change(label, ddl, key, restore):
        query(ddl)
        changed = sample()
        check(label, [k for k in fields if changed[k] != reference[k]], [key])
        query(restore)
        check(label + "_restored", sample() == reference, True)

    log = "public.food_log_entries"
    receipt = "public.food_mutation_receipts"
    writer = "public.log_food_entry(uuid,uuid,uuid,uuid,numeric,date,text,integer,time,uuid)"
    change("null_inputs", f"alter function {writer} strict", "contracts",
           f"alter function {writer} called on null input")
    change("overload", "create function public.log_food_entry() returns int language sql as 'select 1'",
           "unique_writer", "drop function public.log_food_entry()")
    change("forced_rls", f"alter table {log} force row level security", "writer_access",
           f"alter table {log} no force row level security")
    change("column_write", f"grant insert(operation) on {receipt} to authenticated",
           "direct_writes_closed", f"revoke insert(operation) on {receipt} from authenticated")
    change("trigger", f"create trigger fixture before insert on {log} for each row execute function public.set_updated_at()",
           "no_extra_insert_trigger", f"drop trigger fixture on {log}")
    change("rule", f"create rule fixture as on insert to {log} do instead nothing",
           "no_insert_rule", f"drop rule fixture on {log}")
    change("unique", f"create unique index fixture on {log}(user_id, diary_date)",
           "expected_unique_indexes", "drop index public.fixture")
    change("extra_column", f"alter table {receipt} add column fixture int not null",
           "columns_sha256", f"alter table {receipt} drop column fixture")
    change("extra_check", f"alter table {log} add constraint fixture check (meal_number<2)",
           "constraints_sha256", f"alter table {log} drop constraint fixture")
    check("no_diary_receipt_or_applied", query(fixtures["COUNT"]), "0|0|0")
    check("pilot_empty", query("select count(*) from noura_m5.food_pilot"), "0")


def main():
    require(os.name == "nt" and ROOT == Path("C:/dev/noura-m5-20261212-2244")
            and Path.cwd() == ROOT and sys.version_info >= (3, 11), "wrong local environment")
    require(len(sys.argv) == 3 and sys.argv[1] == "--approved-isolated-food-metadata-v02-sha256"
            and sys.argv[2] == digest(Path(__file__)), "separate owner approval and hash required")
    verify_inputs()
    require(VALIDATION.resolve() == VALIDATION and VALIDATION.is_dir(), "validation directory")
    run = VALIDATION / ("m5-food-metadata-v02-" + uuid.uuid4().hex)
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
        require(len(checks) == 31 and len({item["name"] for item in checks}) == 31, "case coverage")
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
