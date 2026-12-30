"""Build the bounded demo SQL in memory. This module never connects or executes."""
from datetime import datetime, timezone
from hashlib import sha256
from pathlib import Path
import re

BASE = Path(__file__).resolve().parents[2] / "supabase" / "proposals"
START = "2026-12-14T03:39:00Z"
CLOSED = "2026-12-14T05:43:45.537981Z"
END = datetime(2026, 12, 15, 3, 39, tzinfo=timezone.utc)
PINS = {
    "food_only_resume": "bf1811b92d0d9dbc53605fc32e4cbb346836131ac5d0f6b26903284f81cfc88d",
    "food_only_stop": "0c88dda9d0d651830239d89c28e5ddcce24b35417e09561be1ccdf41680711be",
    "ai_only_resume": "e1ccd98e25e34a425bff09638c78219023193dbf09c46ea9c26cb4d4b03a1c78",
    "stop": "51ff83712938f54caa244854a4d6159d716f5be28885c06bdea71e31c0ad29f4"
}


def render(step, *, actor_hash="", edge_verified=False, at=None):
    if step not in PINS:
        raise ValueError("unknown template")
    if step.endswith("_resume") and (at or datetime.now(timezone.utc)) >= END:
        raise ValueError("original window ended")
    if step == "ai_only_resume" and edge_verified is not True:
        raise ValueError("check the pilot configuration, code and JWT first")
    data = (BASE / f"m5_demo_{step}_v01.sql").read_bytes()
    if sha256(data).hexdigest() != PINS[step]:
        raise ValueError("template drift")
    source = data.decode("utf8")
    values = {"__NOURA_START_UTC__": START}
    if step.endswith("_resume"):
        values["__NOURA_CLOSED_UTC__"] = CLOSED
    if step != "stop":
        if not re.fullmatch("[0-9a-f]{64}", actor_hash):
            raise ValueError("missing owner binding")
        values["__NOURA_FOOD_A_SHA256__"] = actor_hash
    elif actor_hash:
        raise ValueError("unused parameter")
    sql = source
    for key, val in values.items():
        if sql.count(key) != 1 or val in sql:
            raise ValueError("ambiguous binding")
        sql = sql.replace(key, val)
    restored = sql
    for key, val in values.items():
        restored = restored.replace(val, key)
    if "__NOURA_" in sql or restored != source:
        raise ValueError("invalid binding")
    return sql


if __name__ == "__main__":
    sample = "ab" * 32
    when = datetime(2026, 12, 14, 6, 0, tzinfo=timezone.utc)
    for action in PINS:
        render(action, actor_hash=sample if action != "stop" else "", edge_verified=True, at=when)
    for step, who, checked, moment in [
        ("ai_only_resume", sample, False, when),
        ("food_only_resume", sample, True, END),
        ("food_only_resume", "wrong", True, when),
        ("food_only_stop", "", True, when),
        ("stop", sample, True, when),
        ("other", "", True, when),
    ]:
        try:
            render(step, actor_hash=who, edge_verified=checked, at=moment)
        except ValueError:
            continue
        raise AssertionError("negative case accepted")
    print("4 templates verified, 6 invalid inputs blocked")
