"""Validate batch 03 and generate reviewable SQL proposals. No database calls."""
import argparse
import json
import re
from datetime import date, datetime

from prepare import CAT, ROOT, check, digest, normalize
from prepare_02 import build as build_02


SOURCE = CAT / 'm6/batch_03.json'
SQL = ROOT / 'supabase/proposals/m6_food_batch_03.sql'
RETIRE = SQL.with_name('m6_food_batch_03_retire.sql')


def baseline():
    first, second = build_02()
    check(len(first) == len(second['additions']) == 50, 'unexpected baseline')
    # The second batch was reviewed and published at the transaction timestamp.
    return first + [r | {'review_status': 'published'} for r in second['additions']]


def validate(prior, batch):
    extra = batch['additions']
    check(batch['basis'] == 'per_100g_edible' and len(extra) == 150, 'expected 150 new foods')
    for idx, row in enumerate(extra, 101):
        key = f'm6-sr-c{idx}'
        check(row.keys() == prior[0].keys() and row['catalog_key'] == key, key)
        check(row['source_type'] == 'usda_fdc' and not row['nutrition_estimated']
              and row['review_status'] == 'draft'
              and all(row[k] is None for k in ('retired_at', 'reviewed_at', 'published_at',
                                               'recipe_version', 'brand')), key)
        check(re.fullmatch(r'fdc:[0-9]+', row['source_reference'])
              and 'CC0' in row['license_note'] and row['source_version']
              and row['attribution_text'] and row['source_reference'][4:] in row['attribution_text'], key)
        retrieved = datetime.fromisoformat(row['source_retrieved_at'])
        check(retrieved.tzinfo and date.fromisoformat(row['source_publication_date']) <= retrieved.date(), key)
        for field, maximum in (('display_name', 160), ('preparation_state', 120)):
            value = row[field]
            check(value.strip() == value and 1 <= len(value) <= maximum and normalize(value), key)
        values = [row[n + '_per_100g'] for n in ('calories', 'protein', 'fat', 'carbohydrate')]
        check(all(type(v) in (float, int) and 0 <= v == round(v, 4) for v in values), key)
        kcal, protein, fat, carb = values
        check(protein + fat + carb <= 100 and 0 < kcal <= 900, key)
        check(abs(kcal - 4 * (protein + carb) - 9 * fat) <= max(10, .30 * kcal), key)
    for field in ('catalog_key', 'source_reference', 'display_name'):
        check(len({normalize(row[field]) for row in prior + extra}) == 250, 'duplicate ' + field)


def build():
    prior = baseline()
    batch = json.loads(SOURCE.read_text('utf-8-sig'))
    validate(prior, batch)
    return prior, batch


def payload(rows):
    # Store common columns once so the SQL stays small enough for review.
    common = {k: v for k, v in rows[0].items() if all(r[k] == v for r in rows)}
    fields = [k for k in rows[0] if k not in common]

    def literal(value):
        raw = json.dumps(value, ensure_ascii=False, separators=(',', ':'), allow_nan=False)
        check('$' not in raw, 'unexpected delimiter')
        return '$rows$' + raw + '$rows$::jsonb'

    values = [[r[k] for k in fields] for r in rows]
    return f"""(SELECT jsonb_agg({literal(common)} ||
    (SELECT jsonb_object_agg(k, vals -> (ord::int-1))
     FROM jsonb_array_elements_text({literal(fields)}) WITH ORDINALITY AS cols(k,ord)))
    FROM jsonb_array_elements({literal(values)}) AS row_data(vals))"""


def render(prior, batch, retire=False):
    validate(prior, batch)
    fields = ','.join(prior[0])
    # Historical reviewed_at is known for the first 50. For batch 02,
    # the two live timestamps must match each other, not the draft JSON.
    prior_match = ','.join(k for k in prior[0] if k not in ('published_at', 'reviewed_at'))
    # Do not assume the historical publication time. Use the timestamp in
    # the corresponding published row only as the batch 02 review expectation.
    prior_drift = f"""EXISTS (SELECT {prior_match} FROM jsonb_populate_recordset(NULL::public.catalog_foods, prior)
        EXCEPT ALL SELECT {prior_match} FROM public.catalog_foods)
    OR EXISTS (SELECT FROM jsonb_populate_recordset(NULL::public.catalog_foods, prior) p
        JOIN public.catalog_foods c USING(catalog_key)
        WHERE c.reviewed_at IS DISTINCT FROM coalesce(p.reviewed_at, c.published_at))"""
    shape_drift = """(SELECT count(*) FROM pg_catalog.pg_class WHERE relrowsecurity AND oid IN
       ('public.catalog_foods'::regclass, 'public.catalog_food_aliases'::regclass,
        'public.catalog_food_portions'::regclass)) <> 3
    OR EXISTS(SELECT FROM public.catalog_food_aliases)
    OR EXISTS(SELECT FROM public.catalog_food_portions)"""
    if retire:
        action = f"""SELECT jsonb_agg(x || jsonb_build_object('review_status','published',
           'published_at', c.published_at, 'reviewed_at', c.published_at))
    INTO extra FROM jsonb_array_elements(extra) e(x)
    JOIN public.catalog_foods c ON c.catalog_key=x->>'catalog_key';
  IF jsonb_array_length(extra) IS DISTINCT FROM 150
    OR EXISTS (SELECT {fields} FROM jsonb_populate_recordset(NULL::public.catalog_foods, extra)
        EXCEPT ALL SELECT {fields} FROM public.catalog_foods)
  THEN RAISE EXCEPTION 'Changed food payload'; END IF;
  SELECT jsonb_agg(x || jsonb_build_object('review_status','retired','retired_at',stamp))
    INTO extra FROM jsonb_array_elements(extra) e(x);
  UPDATE public.catalog_foods SET review_status='retired', retired_at=stamp
    WHERE catalog_key IN (SELECT x->>'catalog_key' FROM jsonb_array_elements(extra) e(x));"""
    else:
        action = f"""SELECT jsonb_agg(x || jsonb_build_object('review_status','published',
            'published_at', stamp, 'reviewed_at', stamp))
    INTO extra FROM jsonb_array_elements(extra) e(x);
  INSERT INTO public.catalog_foods ({fields})
    SELECT {fields} FROM jsonb_populate_recordset(NULL::public.catalog_foods, extra);"""
    return f"""-- NOURA M6 batch 03 · {'RETIRE' if retire else 'PUBLISH'} 150 foods on noura-dev only.
-- Requires separate approval and external project verification. Do not replay.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL search_path=pg_catalog;
DO $food$
DECLARE
  prior constant jsonb := {payload(prior)};
  extra jsonb := {payload(batch['additions'])};
  stamp constant timestamptz := transaction_timestamp();
  changed integer;
BEGIN
  IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname=current_user AND (rolsuper OR rolbypassrls))
     OR current_setting('server_version_num')::int NOT BETWEEN 170000 AND 179999
  THEN RAISE EXCEPTION 'Expected DEV maintenance role on PostgreSQL 17'; END IF;
  LOCK TABLE public.catalog_foods, public.catalog_food_aliases, public.catalog_food_portions
    IN SHARE ROW EXCLUSIVE MODE;
  IF {shape_drift}
    OR (SELECT count(*) FROM public.catalog_foods)<>{250 if retire else 100}
    OR EXISTS(SELECT FROM public.catalog_foods WHERE review_status<>'published' OR retired_at IS NOT NULL
              OR reviewed_at IS NULL OR published_at IS NULL OR published_at>stamp)
    OR {prior_drift}
  THEN RAISE EXCEPTION 'Changed baseline or RLS'; END IF;
  {action}
  GET DIAGNOSTICS changed = ROW_COUNT;
  IF changed<>150 OR (SELECT count(*) FROM public.catalog_foods)<>250
    OR (SELECT count(*) FROM public.catalog_foods WHERE review_status='published')<>{100 if retire else 250}
    OR (SELECT count(DISTINCT source_reference) FROM public.catalog_foods)<>250
    OR (SELECT count(DISTINCT normalized_display_name) FROM public.catalog_foods)<>250
    OR {shape_drift}
    OR {prior_drift}
    OR EXISTS (SELECT {fields} FROM jsonb_populate_recordset(NULL::public.catalog_foods, extra)
        EXCEPT ALL SELECT {fields} FROM public.catalog_foods)
  THEN RAISE EXCEPTION 'Unexpected postflight'; END IF;
END;
$food$;
SELECT count(*) AS total, count(*) FILTER(WHERE review_status='published') AS published FROM public.catalog_foods;
COMMIT;
"""


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--generate', action='store_true')
    generate = parser.parse_args().generate
    prior, batch = build()
    print(SOURCE.name, digest(SOURCE.read_text('utf8')))
    for path, retire in ((SQL, False), (RETIRE, True)):
        data = render(prior, batch, retire)
        if generate:
            path.write_text(data, encoding='utf8', newline='\n')
        check(path.read_text('utf8') == data, path)
        print(path.name, digest(data), len(data.encode('utf8')), 'bytes')
    print('100 baseline, 150 proposed, no database connection')
