"""Pure offline renderer. No CLI for live IDs. Never log the returned bytes."""
from datetime import datetime, timezone
from hashlib import sha256
from pathlib import Path
from uuid import UUID

TEMPLATE = Path(__file__).resolve().parents[2] / "supabase/proposals/m5_food_after_early_stop_template_v01.sql"
PIN = "d72bbf6af5d7071d5207c44eca0137e1968e0934bab364bc1c5f0c8d64a274cc"
OWNER = "__NOURA_OWNER_A_UUID__"
START = "__NOURA_START_UTC__"


def bind(owner: str, start: str) -> bytes:
    """Caller must verify the separately approved DEV identity, UTC slot and final digest."""
    raw = TEMPLATE.read_bytes()
    if sha256(raw).hexdigest() != PIN:
        raise ValueError("Unexpected template")
    try:
        parsed = UUID(owner)
        stamp = datetime.strptime(start, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except (AttributeError, TypeError, ValueError):
        raise ValueError("Bad binding") from None
    if (parsed.version != 4 or str(parsed) != owner
            or stamp.strftime("%Y-%m-%dT%H:%M:%SZ") != start):
        raise ValueError("Noncanonical binding")
    source = raw.decode("utf-8")
    if source.count(OWNER) != 1 or source.count(START) != 1:
        raise ValueError("Invalid slot count")
    return source.replace(OWNER, owner).replace(START, start).encode("utf-8")


def self_test():
    owner = "10000000-0000-4000-8000-00000000000a"
    start = "2030-05-02T08:00:00Z"
    bound = bind(owner, start)
    if (bound.count(owner.encode()) != 1 or bound.count(start.encode()) != 1
            or bound != bind(owner, start) or b"__NOURA_" in bound):
        raise RuntimeError("Binding mismatch")
    bad = [(item, start) for item in
           ("", "A", owner.upper(), owner + "'", owner + "\n",
            "00000000-0000-0000-0000-000000000000", owner.replace("-4000-", "-1000-"))]
    bad += [(owner, item) for item in
            ("", start[:-1], start + "'", start.replace("05", "02").replace("-02T", "-31T"),
             start.replace("-05-", "-5-"), "now()", start.replace("Z", "+00:00"))]
    for pair in bad:
        try:
            bind(*pair)
        except ValueError:
            continue
        raise RuntimeError("Unsafe binding")
    print("Synthetic binding OK, rejected", len(bad))


if __name__ == "__main__":
    self_test()
