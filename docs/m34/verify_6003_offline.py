"""Check the archived M34 6003 evidence offline with Python 3.10+."""
import hashlib
import json
import os
import re
import sys
from datetime import date
from decimal import Decimal
from pathlib import Path


def require(ok, context):
    if not ok:
        raise ValueError(context)


def digest(path):
    with path.open("rb") as stream:
        h = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
        return h.hexdigest()


def lines(path):
    raw = path.read_text(encoding="utf-8-sig")
    return re.sub(r"^\[\d+,\d+\]\[\d+,\d+\] ", "", raw, flags=re.M).splitlines()


def check_cards(row, cards, tag):
    start, end = row["d1"], row["d2"]
    days = (date.fromisoformat(end) - date.fromisoformat(start)).days + 1
    logged, kcal, avg, *macros = row["food"]
    sessions, sets, loaded, volume = row["workout"]

    def exact(label):
        require(cards.count(label) == 1, f"{tag} missing or duplicate {label}")

    def nutrients(values):
        return " / ".join(f"{value or 0:.2f}" for value in values)

    exact(f"Ngày có log: {logged}/{days} ngày")
    exact(f"Tổng kcal: {kcal:.2f}")
    exact(f"Tổng protein/carb/fat (g): {nutrients(macros[:3])}")
    if logged:
        exact(f"Trung bình trên {logged} ngày có log: {avg:.2f} kcal")
        exact(f"TB protein/carb/fat (g), mẫu số {logged} ngày: {nutrients(macros[3:])}")
    else:
        exact("Chưa có dữ liệu để tính trung bình")
        require(not any(x.startswith(("TB ", "Trung bình trên ")) for x in cards), tag)
    exact("Adherence: tạm chưa tính")
    exact(f"Buổi đã ghi hoàn tất: {sessions}")
    exact(f"Working sets: {sets} • có tải {loaded} • reps-only {sets-loaded}")
    exact("Chưa ghi nhận tải ngoài" if volume is None else f"Volume tải ngoài: {volume:.2f} kg·rep")

    # Attach each measurement to its own date. Reject swapped endpoints.
    endpoints = {day: (kg, cm) for day, kg, cm in row["endpoints"] or []}
    for day in {start, end}:
        if day in endpoints:
            kg, cm = endpoints[day]
            suffix = re.escape(f"{kg:.2f} kg / {cm:.2f} cm")
            pattern = rf"{day} • v[1-9]\d*: {suffix}"
            require(sum(bool(re.fullmatch(pattern, x)) for x in cards) == 1, (tag, day))
        else:
            exact(f"{day} • Chưa có số đo")
    photos = row["photos"] or []
    chips = [x for x in cards if re.fullmatch(r"\d{4}-\d\d-\d\d", x)]
    require(chips == (photos if len(photos) > 1 else []), (tag, "photo dates"))
    if len(photos) == 1:
        exact(f"1 ảnh sẵn sàng ngày {photos[0]}")
    if not photos:
        exact("Chưa có ảnh sẵn sàng trong khoảng này.")
    if len(endpoints) == 2:
        for i, unit in enumerate(("kg", "cm")):
            delta = endpoints[end][i] - endpoints[start][i]
            exact(f"{'+' if delta > 0 else ''}{delta:.2f} {unit}")
    else:
        require(not any(re.fullmatch(r"[+-]?\d+\.\d\d (kg|cm)", x) for x in cards), tag)


def check_rejections(rows, data):
    """Perturb copies in memory. Archived evidence stays byte-identical."""
    samples = {r["tag"]: r for r in rows if r["actor"] == "A"}
    errors = [
        ("r5", "70.00 kg / 80.00 cm", "71.00 kg / 79.00 cm"),
        ("r3", "2026-11-30 • Chưa có số đo", "2026-11-29 • Chưa có số đo"),
        ("r1", "Ngày có log: 2/9", "Ngày có log: 2/90"),
        ("r1", "Working sets: 10", "Working sets: 100"),
        ("r5", "2026-11-22", "2026-11-23"),
        ("r4empty", "Chưa có dữ liệu để tính trung bình", "Trung bình trên 1 ngày có log: 0.00 kcal"),
        ("r5", "+1.00 kg", "-1.00 kg"),
    ]
    for i, (tag, old, new) in enumerate(errors):
        text = "\n".join(lines(data / f"{tag}-cards.txt"))
        require(text.count(old) == 1, (tag, old))
        if i == 0:
            require(text.count(new) == 1, (tag, new))
            text = text.replace(new, "{swap}").replace(old, new).replace("{swap}", old)
        else:
            text = text.replace(old, new)
        try:
            check_cards(samples[tag], text.splitlines(), tag)
        except ValueError:
            continue
        raise ValueError(f"Undetected error in {tag} at {old}")
    print(f"PASS: rejected {len(errors)} in-memory errors including swapped phase endpoints")


def main():
    folder = Path(__file__).resolve().parent
    receipt = json.loads((folder / "M34_ANDROID_6003_20261212.json").read_text("utf8"))
    data = Path(sys.argv[1]) if len(sys.argv) == 2 else Path(os.path.expandvars(receipt["local_root"]))
    for base, key in [(folder.parent.parent, "source_sha256"), (data, "local_evidence_sha256")]:
        for name, expected in receipt[key].items():
            require(digest(base / name) == expected, name)
    build = receipt["build"]
    require(digest(data / build["apk"]) == build["apk_and_installed_sha256"], "APK")
    rows = json.loads((data / "reference.json").read_text("utf-8-sig"), parse_float=Decimal)
    keys = {("A", t) for t in ("r1", "r2", "r3", "r4one", "r4empty", "r5")}
    keys.update({("B", "r1"), ("B", "r5")})
    require(len(rows) == len(keys) and {(r["actor"], r["tag"]) for r in rows} == keys, "matrix")
    for row in rows:
        tag = row["tag"]
        if row["actor"] == "B":
            tag = "r6-b-r1" if tag == "r1" else "r6-b-c11"
        check_cards(row, lines(data / f"{tag}-cards.txt"), tag)
        repeats = {"r1": ["r6-a-r1-cards"], "r5": ["restart-c11", "r5-after-ttl"]}
        for repeat in repeats.get(tag, []):
            check_cards(row, lines(data / f"{repeat}.txt"), repeat)
    for tag, start, end in [("r1-pair", "2026-11-29", "2026-12-07"),
                            ("r5-pair", "2026-11-20", "2026-11-26"),
                            ("r5-refresh", "2026-11-20", "2026-11-26")]:
        labels = lines(data / f"{tag}.txt")
        require(f"Hai ảnh đã chọn • {start} và {end}" in labels, tag)
    print("PASS: source, evidence, APK, 8 cases, 3 repeat views, 3 ordered photo pairs")
    check_rejections(rows, data)


if __name__ == "__main__":
    main()
