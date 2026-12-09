"""Reproduce numeric evidence from saved observations; no network or application mutation."""
import argparse
import csv
from decimal import Decimal, ROUND_HALF_UP
import hashlib
import io
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read(rel):
    return json.loads((ROOT / rel).read_text(encoding='utf-8'))


def csv_text(rows):
    stream = io.StringIO(newline='')
    writer = csv.DictWriter(stream, fieldnames=list(rows[0]), lineterminator='\n')
    writer.writeheader()
    writer.writerows(rows)
    return stream.getvalue()


def reproduce():
    inputs = read('evidence/mvp/input-sha256.json')
    for rel, expected in inputs.items():
        # Git can check out CRLF on Windows; compare documented LF-normalized text.
        data = (ROOT / rel).read_bytes().replace(b'\r\n', b'\n')
        if hashlib.sha256(data).hexdigest() != expected:
            raise ValueError(f'Evidence input changed: {rel}')
    dataset = read('evidence/mvp/data/nutrition-fixtures.json')
    saved = read('docs/ai/evidence/m0-m1-runtime-20261130/snapshot-exact-observed.json')
    catalog = read('docs/ai/evidence/m1-dev-catalog-6/manifest.v1.json')
    item = next(i for i in catalog['items'] if i['catalog_key'] == dataset['food_key'])
    columns = {'kcal': 'calories_per_100g', 'protein': 'protein_per_100g',
               'carb': 'carbohydrate_per_100g', 'fat': 'fat_per_100g'}
    rows = []
    for case in dataset['cases']:
        observed = next(r for r in saved['observed_rows'] if r['label'] == case['label'])
        assert Decimal(observed['grams']) == Decimal(case['grams'])
        for metric, source_key in columns.items():
            expected = (Decimal(str(item['nutrition'][source_key])) * Decimal(case['grams']) / 100).quantize(Decimal('.0001'), rounding=ROUND_HALF_UP)
            actual = Decimal(observed[metric])
            rows.append({'sample': case['label'], 'grams': case['grams'], 'metric': metric,
                         'unit': 'kcal' if metric == 'kcal' else 'g',
                         'expected': str(expected), 'observed_2026_11_30': str(actual),
                         'absolute_error': str(abs(actual - expected)),
                         'match': str(actual == expected).lower()})
    receipt = read('docs/ai/evidence/m0-m1-runtime-20261130.final.json')
    m3 = read('evidence/mvp/results/m3-diagnosis-receipt-20261209.json')
    m3tests = m3['tests']
    counts = [
        {'scope': 'M0-M1 Android DEV', 'date': '2026-11-30', 'passed': receipt['flutter_tests'],
         'skipped': 0, 'failed': 0, 'exit_code': next(i['exit_code'] for i in receipt['checks'] if i['name'] == 'tests'),
         'source': 'docs/ai/evidence/m0-m1-runtime-20261130.final.json'},
        {'scope': 'M3 offline diagnosis full Flutter', 'date': '2026-12-09',
         'passed': m3tests['full_Flutter']['passed'], 'skipped': m3tests['full_Flutter']['skipped'],
         'failed': m3tests['full_Flutter']['failed'], 'exit_code': m3tests['full_Flutter']['exit'],
         'source': 'evidence/mvp/results/m3-diagnosis-receipt-20261209.json'},
        {'scope': 'M3 isolated context test file', 'date': '2026-12-09',
         'passed': m3tests['isolated_context_file']['passed'], 'skipped': 0,
         'failed': m3tests['isolated_context_file']['failed'], 'exit_code': m3tests['isolated_context_file']['exit'],
         'source': 'evidence/mvp/results/m3-diagnosis-receipt-20261209.json'},
    ]
    return {'nutrition-snapshot-check.csv': csv_text(rows), 'test-summary.csv': csv_text(counts)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='Compare existing CSVs without writing files')
    args = parser.parse_args()
    for name, content in reproduce().items():
        path = ROOT / 'evidence/mvp/results' / name
        data = content.encode('utf-8')
        if args.check:
            if path.read_bytes() != data:
                raise ValueError(f'Result CSV changed: {name}')
        else:
            path.write_bytes(data)
        print(f'OK {name}')
    print('Historical evidence reprocessed; no fresh app/backend test claimed.')


if __name__ == '__main__':
    main()
