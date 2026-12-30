"""Isolated Windows PG17 fixture for the Progress SQL integration tests."""
import json
import os
from pathlib import Path
import re
import secrets
import socket
import subprocess

ROOT = Path(os.environ["LOCALAPPDATA"]) / "NouraAI" / "validation"
BIN = ROOT / "20261203-m2-postgres-runtime" / "pgsql" / "bin"


class ProgressPostgres:
    def __init__(self, pg_bin, run_dir):
        self.run = Path(run_dir).resolve()
        if (Path(pg_bin).resolve() != BIN or self.run.parent != ROOT
                or not re.fullmatch("m5-w1-7015-[a-f0-9]{32}", self.run.name)):
            raise ValueError("unexpected local fixture")
        self.data = self.run / "data"
        self.checks = []
        self.env = {k: os.environ[k] for k in ("SYSTEMROOT", "TEMP", "TMP", "COMSPEC", "USERPROFILE")}
        self.env.update(PATH=str(BIN) + ";" + self.env["SYSTEMROOT"] + r"\System32",
                        PGCONNECT_TIMEOUT="4", PGCLIENTENCODING="UTF8",
                        PGPASSWORD=secrets.token_urlsafe(32))

    def tool(self, name, *args, sql=None):
        return subprocess.run([str(BIN / (name + ".exe")), *args],
                              cwd=self.run, env=self.env, text=True, input=sql,
                              encoding="utf8", errors="replace",
                              capture_output=sql is not None,
                              stdout=None if sql is not None else subprocess.DEVNULL,
                              stderr=None if sql is not None else subprocess.DEVNULL,
                              creationflags=subprocess.CREATE_NO_WINDOW, timeout=120)

    def __enter__(self):
        self.run.mkdir(exist_ok=False)
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            self.port = str(sock.getsockname()[1])
        tmp = self.run / "init.tmp"
        try:
            with tmp.open("x", encoding="utf8") as f:
                f.write(self.env["PGPASSWORD"])
            init = self.tool("initdb", "-D", str(self.data), "-U", "postgres",
                             "--encoding=UTF8", "--no-locale", "--auth=scram-sha-256",
                             "--pwfile=" + str(tmp))
            if init.returncode:
                raise RuntimeError("initdb")
        finally:
            tmp.unlink(missing_ok=True)
        try:
            r = self.tool("pg_ctl", "-D", str(self.data), "-l", str(self.run / "local.log"),
                          "-o", "-h 127.0.0.1 -p " + self.port, "-w", "start")
            if r.returncode or Path(self.query("show data_directory;")).resolve() != self.data:
                raise RuntimeError("cluster identity")
            return self
        except BaseException:
            self.finish(False)
            raise

    @staticmethod
    def literal(text):
        return "'" + str(text).replace("'", "''") + "'"

    def check(self, label, condition):
        if not condition:
            raise AssertionError(label)
        self.checks.append(label)

    def query(self, sql, state=None):
        result = self.tool("psql", "-X", "-w", "-qAt", "-v", "ON_ERROR_STOP=1",
                           "-v", "VERBOSITY=sqlstate", "-h", "127.0.0.1", "-p", self.port,
                           "-U", "postgres", "-d", "postgres", sql=sql)
        if state and result.returncode == 3 and re.search(r"\b" + re.escape(state) + r"\b", result.stderr):
            return state
        if state or result.returncode:
            code = re.search(r"ERROR:\s+([A-Z0-9]{5})\b", result.stderr)
            raise RuntimeError("local postgres " + (code[1] if code else "unexpected result"))
        return result.stdout.strip()

    def finish(self, complete):
        if self.tool("pg_ctl", "-D", str(self.data), "status").returncode == 0:
            self.tool("pg_ctl", "-D", str(self.data), "-m", "fast", "-w", "stop")
        stopped = self.tool("pg_ctl", "-D", str(self.data), "status").returncode == 3
        with (self.run / "result.json").open("x", encoding="utf8") as f:
            json.dump(dict(synthetic_only=True, complete=complete, stopped=stopped,
                           checks=self.checks), f, indent=2)
        if not stopped:
            raise RuntimeError("check local shutdown")

    def __exit__(self, exc, *_):
        self.finish(exc is None)
