"""Offline integrity checks only. No DB/HTTP connection or execution of the local PG runner."""
import ast
import hashlib
import json
from pathlib import Path
import re
import runpy

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "docs/m5/M5_FOOD_PILOT_01_20261213.json"


def require(condition):
    if not condition:
        raise ValueError("Pilot package mismatch")


def load_package():
    obj = json.loads(MANIFEST.read_bytes())
    require(obj["id"] == "M5-FOOD-PILOT-01" and not obj["live_authorized"])
    files = {}
    for name, item in obj["artifacts"].items():
        path = (ROOT / item["file"]).resolve()
        require(path.is_relative_to(ROOT))
        data = path.read_bytes()
        require(len(data) == item["bytes"] and hashlib.sha256(data).hexdigest() == item["sha256"])
        files[name] = data.decode("utf8")
    for name, value in obj["pins"].items():
        path = (ROOT / name).resolve()
        require(path.is_relative_to(ROOT) and hashlib.sha256(path.read_bytes()).hexdigest() == value)
    return obj, files


def valid(rows, flags):
    return (type(rows) is list and len(rows) == 1 and type(rows[0]) is dict
            and rows[0].keys() == flags.keys() and all(x is True for x in rows[0].values()))


def main():
    obj, contents = load_package()
    flags = obj["verify"]["expected"]
    require(len(flags) == 17 and valid([flags], flags))
    bad = [[], [flags, flags], flags, [dict(flags, extra=True)], [None], None]
    for name in flags:
        bad.append([{k: True for k in flags if k != name}])
        bad.extend([[{**flags, name: x}] for x in (False, None, 0, 1, "true", "t", [], {})])
    require(len(bad) == 159 and not any(valid(rows, flags) for rows in bad))
    install, verify, stop = (contents[k] for k in ("activation_template", "verify", "stop"))
    require(verify.endswith("rollback;\n") and "begin read only;" in verify)
    require(all(verify.count(" as " + k) == 1 for k in flags))
    require(verify[verify.index("with expected"):].split(";\nrollback;")[0] in install)
    require(all(install.count(token) == 1 for token in ("__NOURA_OWNER_A_UUID__", "__NOURA_START_UTC__")))
    require(install.count("insert into ") == 1 and "insert into noura_m5.food_pilot(" in install)
    require("interval '20 minutes',1,0" in install)
    grants = re.findall(r"(?im)^\s*(grant [^;]+);", install)
    require(len(grants) == 3 and all(x.endswith(" to authenticated") for x in grants))
    require(all("budget" not in x and "on table" not in x for x in grants))
    require("budget" not in stop and stop.count("update noura_m5.") == 2)
    require(not re.search(r"(?im)^\s*(grant|revoke|insert|drop|delete|truncate)\b", stop))
    runner = contents["local_runner"]
    require("len(checks) == 75" in runner and runner.count('= pair("') == 2)
    require(all(obj["artifacts"][k]["sha256"] in runner
                for k in ("activation_template", "verify", "stop", "binder")))
    ast.parse(runner)
    compile(runner, "<local-only-runner>", "exec")
    binder = ROOT / obj["artifacts"]["binder"]["file"]
    require(binder.resolve() == ROOT / "test/supabase/m5_food_pilot_bind_v01.py")
    runpy.run_path(str(binder))["self_test"]()
    print("Offline package OK, metadata accepted 1/rejected 159. No SQL executed.")


if __name__ == "__main__":
    main()
