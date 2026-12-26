"""Recompute the week 13 thesis table from de-identified device observations."""
import csv
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "experiments/results/week-13.csv"


def rows(name):
    with (ROOT / "evidence/week-13/results" / name).open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def summary():
    sets = rows("sets.csv")
    queries = rows("read.csv")
    return [
        ["build", "metric", "value", "n"],
        [8086, "total_kg_reps", sum(int(r["Tải kg"]) * int(r["Số lần"]) for r in sets), len(sets)],
        [8086, "median_before_ms", median(int(r["Từ trước lệnh ms"]) for r in sets), len(sets)],
        [8086, "median_after_ms", median(int(r["Từ sau lệnh ms"]) for r in sets), len(sets)],
        [8084, "matched_queries", sum(r["Kết quả"] == "Khớp" for r in queries), len(queries)],
    ]


if __name__ == "__main__":
    with OUTPUT.open("w", encoding="utf-8", newline="") as stream:
        csv.writer(stream, lineterminator="\n").writerows(summary())
