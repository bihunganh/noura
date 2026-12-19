"""Offline, no secrets. Verify the selected USDA values and exact app arithmetic."""
import csv
from decimal import Decimal, ROUND_HALF_UP
import io
import json
import zipfile

from prepare import ROOT, check
from prepare_03 import LABELS, select
from prepare_03_sql import build


def audit():
    target = ROOT / 'build/m6-food03'
    path = target / 'usda.zip'
    old, data = build()
    check(select(path, LABELS.read_text(encoding='utf-8-sig')) == data, 'USDA extraction drift')
    with zipfile.ZipFile(path) as z:
        def records(table):
            [file] = [p for p in z.namelist() if p.split('/')[-1] == table + '.csv']
            with io.TextIOWrapper(z.open(file), encoding='utf-8-sig') as stream:
                yield from csv.DictReader(stream)

        ids = {r['id']: r['fdc_id'] for r in records('food_nutrient_conversion_factor')}
        factors = {ids[r['food_nutrient_conversion_factor_id']]:
                   [r[key + '_value'] for key in ('protein', 'fat', 'carbohydrate')]
                   for r in records('food_calorie_conversion_factor')}
    all_rows = {f['catalog_key']: f for f in old + data['additions']}
    review = []
    for note in data['warnings']:
        row = all_rows[note['key']]
        coefficients = factors[row['source_reference'][4:]]
        result = sum(Decimal(coef) * Decimal(str(row[field + '_per_100g'])) for field, coef
                     in zip(['protein', 'fat', 'carbohydrate'], coefficients, strict=True))
        diff = abs(result - Decimal(str(row['calories_per_100g'])))
        check(diff <= Decimal('0.5'), note['key'])
        review.append(dict(note, name=row['display_name'], factors=coefficients,
                           calculated=str(result), delta=str(diff)))
    print('Archive verified, source-specific energy factors:', len(review),
          'max difference', max(Decimal(x['delta']) for x in review))
    (target / 'energy-review.json').write_text(
        json.dumps(review, ensure_ascii=False, indent=2), encoding='utf8')
    expected = {(key, grams) for key in all_rows for grams in ['0.0001','50','100','123.4567','5000']}
    count = 0
    for line in (target / 'dart.jsonl').read_text(encoding='utf-8-sig').splitlines():
        key, amount, actual = json.loads(line)
        expected.remove((key, amount))
        row = all_rows[key]
        for field, sql in {'kcal':'calories','carb':'carbohydrate','protein':'protein','fat':'fat'}.items():
            value = Decimal(str(row[sql + '_per_100g'])) * Decimal(amount) / 100
            check(value.quantize(Decimal('.0001'), rounding=ROUND_HALF_UP) == Decimal(actual[field]), key)
            count += 1
    check(not expected and count == 5000, 'incomplete test')
    print('Dart NutritionFood and restored log commands: 250 foods x 5 amounts x 4 fields = 5000 matches')


if __name__ == '__main__':
    audit()
