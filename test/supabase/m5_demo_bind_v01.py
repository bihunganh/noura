"""Offline, one approved predecessor only. No network, key storage or automatic grants."""
from datetime import datetime
from hashlib import sha256
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
PINS = {
    "open": "62514ef5490946ffa9066eb61ef5c1b4e81d736360c28793aa18dca4a9d0f80f",
    "verify": "53bcfdab42e9126c98dd330f9a6b2d2f3c20a0fd5af2862c39cd4844d09f974a",
    "stop": "51ff83712938f54caa244854a4d6159d716f5be28885c06bdea71e31c0ad29f4",
    "stopped": "cabe0afb80ecfa8637771097fbcb0fcbbb84e93e1df7092ad3fa6924656c7a75",
    "preflight": "26093e05a08db98f1eee4049ff9b9a5f050394828031b00b82479b2065a119a8",
    "weight_check": "de30af97aa4f0a64691576ea6715a1b0793e8797058ca6f38456e9ccac8a1570",
    "set_check": "4d175c77e04a8c23cebb3ca98fa7d39608d54af1c7a3ee06af17ad16ac31ecca",
    "food_check": "82a9ab6cec4ae20130cda89786243e1a2c693e670329a0331590b00ed9be2635",
}
OLD_FOOD = "2026-12-13T17:50:00Z"
OLD_AI = "2026-12-14T02:49:00Z"


def render(operation: str, *, actor_hash: str = "", opens: str = "") -> str:
    """Require exact template bytes, inputs and a reversible substitution."""
    if operation not in PINS:
        raise ValueError("unexpected operation")
    needs_owner = operation in ("preflight", "open", "food_check", "set_check", "weight_check")
    needs_time = operation in ("open", "stop", "food_check")
    if needs_owner:
        if not re.fullmatch("[0-9a-f]{64}", actor_hash):
            raise ValueError("expected owner binding")
    elif actor_hash != "":
        raise ValueError("no owner parameter")
    if needs_time:
        if not re.fullmatch("[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:00Z", opens):
            raise ValueError("use UTC minute")
        if datetime.fromisoformat(opens) <= datetime.fromisoformat(OLD_AI):
            raise ValueError("invalid slot")
    elif opens != "":
        raise ValueError("no time parameter")
    data = (ROOT / "supabase/proposals" / f"m5_demo_{operation}_v01.sql").read_bytes()
    if sha256(data).hexdigest() != PINS[operation]:
        raise ValueError("changed template")
    sql = raw = data.decode("utf-8")
    pairs = {}
    if needs_owner:
        pairs["__NOURA_FOOD_A_SHA256__"] = actor_hash
    if needs_time:
        pairs["__NOURA_START_UTC__"] = opens
    if operation == "open":
        pairs.update(__NOURA_PREVIOUS_UTC__=OLD_AI, __NOURA_FOOD_PREVIOUS_UTC__=OLD_FOOD)
    for key, value in pairs.items():
        if sql.count(key) != 1 or value in sql:
            raise ValueError("ambiguous input")
        sql = sql.replace(key, value)
    if "__NOURA_" in sql:
        raise ValueError("unbound")
    back = sql
    for key, value in pairs.items():
        if back.count(value) != 1:
            raise ValueError("non-unique binding")
        back = back.replace(value, key)
    if back != raw:
        raise ValueError("not reversible")
    if operation not in ("open", "stop"):
        if "begin read only;" not in sql or not sql.strip().endswith("rollback;"):
            raise ValueError("read-only expected")
    return sql


def self_test():
    fake = "ab" * 32
    t = "2026-12-14T04:00:00Z"
    for op in PINS:
        render(op, actor_hash=fake if op in ("open", "preflight", "weight_check",
                                             "food_check", "set_check") else "",
               opens=t if op in ("open", "stop", "food_check") else "")
    invalid = [
        ("open", fake.upper(), t), ("open", fake + "'", t),
        ("open", fake, OLD_AI), ("open", "", t), ("stop", fake, t),
        ("stop", "", t + "'"), ("open", fake, "2026-02-30T01:00:00Z"),
        ("open", fake, t.replace("00Z", "01Z")), ("open", fake, t[:-1]),
        ("verify", fake, ""), ("food_check", fake, ""), ("", "", ""),
    ]
    for op, actor, stamp in invalid:
        try:
            render(op, actor_hash=actor, opens=stamp)
        except ValueError:
            continue
        raise AssertionError("accepted invalid binding")
    print(len(PINS), "templates verified,", len(invalid), "invalid cases rejected")


if __name__ == "__main__":
    self_test()
