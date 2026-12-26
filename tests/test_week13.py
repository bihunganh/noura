import csv
import unittest
from src.week13_results import OUTPUT, rows, summary


class Week13(unittest.TestCase):
    def test_unique_samples(self):
        for file, key, n in [("sets.csv", "Mẫu", 5), ("read.csv", "Mã", 7)]:
            data = rows(file)
            self.assertEqual(len(data), n)
            self.assertEqual(len({r[key] for r in data}), n)

    def test_time_bounds(self):
        for row in rows("sets.csv"):
            self.assertGreater(int(row["Từ trước lệnh ms"]), int(row["Từ sau lệnh ms"]))
            self.assertGreater(int(row["Từ sau lệnh ms"]), 0)

    def test_thesis_and_published_table(self):
        data = summary()
        self.assertEqual([r[2] for r in data[1:]], [2000, 856, 502, 7])
        with OUTPUT.open(encoding="utf-8", newline="") as stream:
            self.assertEqual(list(csv.reader(stream)), [list(map(str, r)) for r in data])
