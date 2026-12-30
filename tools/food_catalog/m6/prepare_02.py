"""NOURA 8016 offline food proposal. This script makes no database connection."""
import argparse
import json
from prepare import CAT, ROOT, check, digest, normalize, pinned, prepare, validate

SNAP = CAT / 'm6/sr_legacy_02.json'
HASH = 'c85160aefad047efd6a59cc0eaa148040d7d3c7172c52f3a43ddaffae4e74042'
OUT = CAT / 'm6/batch_02.json'
SQL = ROOT / 'supabase/proposals/m6_8016_food_batch_02.sql'
RETIRE = SQL.with_name('m6_8016_food_batch_02_retire.sql')


def build():
    base = validate(*prepare())
    prior = base['retained'] + base['additions']
    doc = json.loads(pinned(SNAP, HASH))
    extra, warnings = [], []
    check(len(doc['foods']) == 50, 'size')
    for i, entry in enumerate(doc['foods'], 51):
        src, macros = entry['source'], entry['macros']
        key = f'm6-sr-c{i}'
        check(src['data_type'] == 'sr_legacy_food' and src['fdc_id'].isdigit(), key)
        check(1 <= len(src['description']) <= 120 and 1 <= len(entry['name']) <= 160, key)
        e, p, f, c = [float(macros[n]) for n in ['1008','1003','1004','1005']]
        check(all(0 <= v == round(v, 4) for v in [e,p,f,c]) and p+f+c<=100 and 0<e<=900, key)
        alt = 4*(p+c)+9*f
        check(abs(e-alt)<=max(10,.30*e), key)
        if abs(e-alt)>max(5,.10*e):
            warnings.append(dict(key=key, usda=e, diagnostic=round(alt,4)))
        extra.append(dict(catalog_key=key,display_name=entry['name'],brand=None,
            preparation_state=src['description'],calories_per_100g=e,protein_per_100g=p,
            fat_per_100g=f,carbohydrate_per_100g=c,source_type='usda_fdc',
            source_reference='fdc:'+src['fdc_id'],source_version='SR Legacy, April 2018',
            source_publication_date=src['publication_date'],source_retrieved_at=doc['retrieved']+'T00:00:00Z',
            license_note='USDA FoodData Central · CC0 1.0',attribution_text='USDA FoodData Central, SR Legacy · FDC '+src['fdc_id'],
            recipe_version=None,nutrition_estimated=False,review_status='draft',
            reviewed_at=None,published_at=None,retired_at=None))
    for k in ['catalog_key','display_name','source_reference']:
        check(len({normalize(item[k]) for item in prior+extra})==100, k)
    check(len({normalize(x['preparation_state']) for x in extra})==50,'USDA description')
    return prior, dict(batch='m6-8016-02',stage='awaiting_DEV_approval',basis='per_100g_edible',
                       snapshot=HASH,additions=extra,warnings=warnings)


def render(prior, batch, retire=False):
    def payload(rows):
        raw=json.dumps(rows,ensure_ascii=False,separators=(',',':'))
        check('$' not in raw,'payload')
        return '$rows$'+raw+'$rows$::jsonb'
    fields=','.join(prior[0])
    stable=','.join(k for k in prior[0] if k not in ['published_at','reviewed_at','review_status','retired_at'])
    def mismatch(data, cols=fields):
        return f"""EXISTS(SELECT {cols} FROM jsonb_populate_recordset(NULL::public.catalog_foods,{data})
          EXCEPT ALL SELECT {cols} FROM public.catalog_foods)"""
    before=100 if retire else 50
    action = f"""
    IF {mismatch('extra',stable)}
    THEN RAISE EXCEPTION 'Changed food payload'; END IF;
    UPDATE public.catalog_foods SET review_status='retired', retired_at=stamp
    WHERE catalog_key IN (SELECT x->>'catalog_key' FROM jsonb_array_elements(extra) e(x));""" if retire else f"""
    SELECT jsonb_agg(x || jsonb_build_object('published_at',stamp,'reviewed_at',stamp,'review_status','published'))
    INTO extra FROM jsonb_array_elements(extra) e(x);
    INSERT INTO public.catalog_foods ({fields})
    SELECT {fields} FROM jsonb_populate_recordset(NULL::public.catalog_foods,extra);"""
    post = mismatch('extra') if not retire else mismatch('extra',stable)
    return f"""-- NOURA M6 {'RETIRE' if retire else 'PUBLISH'} 50 rows only. Requires separate approval and external DEV project verification.
BEGIN;
SET LOCAL lock_timeout='5s';
DO $food$
DECLARE
  prior constant jsonb := {payload(prior)};
  extra jsonb := {payload(batch['additions'])};
  stamp constant timestamptz := transaction_timestamp();
  changed integer;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname=current_user AND (rolsuper OR rolbypassrls))
    OR current_setting('server_version_num')::int NOT BETWEEN 170000 AND 179999
  THEN RAISE EXCEPTION 'Expected DEV maintenance role on PostgreSQL 17'; END IF;
  LOCK TABLE public.catalog_foods, public.catalog_food_aliases, public.catalog_food_portions IN SHARE ROW EXCLUSIVE MODE;
  IF (SELECT count(*) FROM pg_catalog.pg_class WHERE relrowsecurity AND oid IN
     ('public.catalog_foods'::regclass,'public.catalog_food_aliases'::regclass,'public.catalog_food_portions'::regclass)) <> 3
    OR (SELECT count(*) FROM public.catalog_foods)<>{before}
    OR EXISTS(SELECT 1 FROM public.catalog_foods WHERE review_status<>'published' OR published_at IS NULL OR retired_at IS NOT NULL)
    OR EXISTS(SELECT 1 FROM public.catalog_food_aliases)
    OR EXISTS(SELECT 1 FROM public.catalog_food_portions)
    OR {mismatch('prior',','.join(k for k in prior[0] if k!='published_at'))}
  THEN RAISE EXCEPTION 'Changed baseline or RLS'; END IF;
  {action}
  GET DIAGNOSTICS changed = ROW_COUNT;
  IF changed<>50 OR (SELECT count(*) FROM public.catalog_foods)<>100
    OR (SELECT count(*) FROM public.catalog_foods WHERE review_status='published')<>{50 if retire else 100}
    OR (SELECT count(DISTINCT source_reference) FROM public.catalog_foods)<>100
    OR (SELECT count(DISTINCT normalized_display_name) FROM public.catalog_foods)<>100
    OR {post}
  THEN RAISE EXCEPTION 'Unexpected postflight'; END IF;
END;
$food$;
SELECT count(*) AS total, count(*) FILTER(WHERE review_status='published') AS published FROM public.catalog_foods;
COMMIT;
"""


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--generate',action='store_true')
    prior, batch=build()
    generate=parser.parse_args().generate
    for p, data in [(OUT,json.dumps(batch,ensure_ascii=False,indent=2)+'\n'),
                    (SQL,render(prior,batch)),(RETIRE,render(prior,batch,True))]:
        if generate:
            p.write_text(data,encoding='utf8',newline='\n')
        check(p.read_text('utf8')==data,p)
        print(p.name,digest(data))
    print('50 baseline, 50 proposed, warnings',len(batch['warnings']))
