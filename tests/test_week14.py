import csv
import unittest
from pathlib import Path


class RemoteStudy(unittest.TestCase):
    def test_first_attempts(self):
        path = Path(__file__).resolve().parents[1] / "experiments/results/week-14.csv"
        with path.open(encoding="utf-8", newline="") as stream:
            row, = csv.DictReader(stream)
        n = int(row["participants"])
        attempted = n * int(row["tasks_each"]) - int(row["untried"])
        done = int(row["independent"]) + int(row["assisted"])
        self.assertEqual(attempted, 31)
        self.assertEqual(done + int(row["failed"]), attempted)
        self.assertEqual(round(100 * int(row["independent"]) / attempted, 2), float(row["independent_pct"]))
        self.assertEqual(round(100 * done / attempted, 2), float(row["completed_pct"]))
        self.assertEqual(round(float(row["sus_sum"]) / n, 2), float(row["sus_mean"]))
