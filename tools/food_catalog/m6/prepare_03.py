"""Recreate a fixed, reviewed selection from the USDA SR Legacy CSV archive, offline."""
import argparse
import csv
import hashlib
import io
import json
import zipfile
from pathlib import Path

from prepare import CAT, ROOT, check, digest, normalize
from prepare_03_sql import SOURCE, baseline, validate

URL = 'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_csv_2018-04.zip'
SHA = 'b80817294b8850530aaedf2e515c02593b1824f763a0ff356e5c2081643e6fd0'
LABELS = CAT / 'm6/names_03.tsv'
FIELDS = {'1008': 'calories', '1003': 'protein', '1004': 'fat', '1005': 'carbohydrate'}


def select(archive, labels):
    check(hashlib.sha256(archive.read_bytes()).hexdigest() == SHA, 'USDA archive checksum')
    selected = dict(csv.reader(labels.splitlines(), delimiter='\t'))
    check(len(selected) == len(labels.splitlines()) == 150, 'label selection')
    entries = {key: {} for key in selected}
    with zipfile.ZipFile(archive) as data:
        def read_csv(name):
            [file] = [p for p in data.namelist() if p.split('/')[-1] == name + '.csv']
            with io.TextIOWrapper(data.open(file), encoding='utf-8-sig') as stream:
                yield from csv.DictReader(stream)

        foods = {v['fdc_id']: v for v in read_csv('food') if v['fdc_id'] in selected}
        units = {v['id']: v['unit_name'].upper() for v in read_csv('nutrient')}
        for code in FIELDS:
            check(units[code] == ('KCAL' if code == '1008' else 'G'), code)
        for row in read_csv('food_nutrient'):
            key, nutrient = row['fdc_id'], row['nutrient_id']
            if key in selected and nutrient in FIELDS:
                field = FIELDS[nutrient] + '_per_100g'
                check(field not in entries[key], 'duplicate value ' + key)
                entries[key][field] = float(row['amount'])
    new, warnings = [], []
    for i, (key, name) in enumerate(selected.items(), 101):
        food, values = foods[key], entries[key]
        check(len(values) == 4 and food['data_type'] == 'sr_legacy_food', key)
        item = dict(catalog_key=f'm6-sr-c{i}', display_name=name, brand=None,
                    preparation_state=food['description'], **values,
                    source_type='usda_fdc', source_reference='fdc:' + key,
                    source_version='SR Legacy, April 2018',
                    source_publication_date=food['publication_date'],
                    source_retrieved_at='2026-12-16T00:00:00Z',
                    license_note='USDA FoodData Central · CC0 1.0',
                    attribution_text='USDA FoodData Central, SR Legacy · FDC ' + key,
                    recipe_version=None, nutrition_estimated=False, review_status='draft',
                    reviewed_at=None, published_at=None, retired_at=None)
        new.append(item)
        kcal, protein, fat, carb = (values[n + '_per_100g'] for n in FIELDS.values())
        diagnostic = 4 * (protein + carb) + 9 * fat
        if abs(kcal - diagnostic) > max(5, .10 * kcal):
            warnings.append(dict(key=item['catalog_key'], usda=kcal, diagnostic=round(diagnostic, 4)))
    check(len({normalize(r['preparation_state']) for r in new}) == 150, 'duplicate description')
    batch = dict(batch='m6-03', stage='awaiting_DEV_approval', basis='per_100g_edible',
                 archive=URL, snapshot=SHA, labels_sha256=digest(labels), additions=new, warnings=warnings)
    validate(baseline(), batch)
    return batch


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--archive', type=Path, default=ROOT / 'build/m6-food03/usda.zip')
    parser.add_argument('--generate', action='store_true')
    args = parser.parse_args()
    result = select(args.archive, LABELS.read_text(encoding='utf-8-sig'))
    text = json.dumps(result, ensure_ascii=False, indent=2) + '\n'
    if args.generate:
        SOURCE.write_text(text, encoding='utf8', newline='\n')
    check(text == SOURCE.read_text(encoding='utf8'), 'batch differs from archive')
    print('USDA SHA256 verified. 150 selected, 600 source values, 250 distinct codes and names.')
    print('batch sha256', digest(text), 'energy diagnostics', len(result['warnings']))
    for row in result['warnings']:
        print(result['additions'][int(row['key'].split('-c')[1]) - 101]['display_name'], row)
