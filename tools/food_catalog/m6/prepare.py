"""Offline only. Compile a deterministic DEV proposal, never connect to a database."""
import argparse
import hashlib
import json
import re
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
CAT = ROOT / 'data/food_catalog'
BASE = ROOT / 'docs/ai/evidence/m1-dev-catalog-6/applied-import.sql'
OUTPUT = CAT / 'm6/batch_01.json'
SQL = ROOT / 'supabase/proposals/m6_8007_food_batch_01.sql'
MEASURES = dict(energy='calories', protein='protein', fat='fat', carbohydrate='carbohydrate')


def check(cond, message):
    if not cond:
        raise ValueError(message)


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def pinned(path, sha, crlf=False):
    text = path.read_text('utf8')
    check(digest(text.replace('\n', '\r\n') if crlf else text) == sha, path)
    return text


def normalize(text):
    return ''.join(c for c in unicodedata.normalize('NFD', text.casefold().replace('đ', 'd'))
                   if c.isalnum())


def project(key, name, prep, src, values, reviewed):
    check(src['license_review']['decision'] == 'public_domain_approved', key)
    check(src['type'] == 'usda_fdc' and src['license_classification'] == 'public_domain'
          and src['attribution'] and 'CC0' in src['license_note'], key)
    check(re.fullmatch('fdc:[0-9]+', src['reference']), key)
    return dict(catalog_key=key, display_name=name, brand=None, preparation_state=prep,
                **{v+'_per_100g': values[k] for k, v in MEASURES.items()},
                source_type=src['type'], source_reference=src['reference'],
                source_version=src['version'], source_publication_date=src['publication_date'],
                source_retrieved_at=src['retrieved_on']+'T00:00:00Z', license_note=src['license_note'],
                attribution_text=src['attribution'], recipe_version=None,
                nutrition_estimated=False, review_status='published', reviewed_at=reviewed,
                published_at=None, retired_at=None)


def prepare():
    base = json.loads(pinned(BASE,'83135f9c80a84aa826db463cd1f0eff2ca2d9d800f51ef31a4f9718ffba0143c').split('$j$')[1])
    first = json.loads(pinned(CAT/'manifest.v1.json',
                       'ff1d5dd2e9170532a4246e6808bd6895a1fd1d0a99f35765a92a1e8b817f7943'))['items']
    expansion = CAT / 'research/expansion_v1'
    ledger = json.loads(pinned(expansion/'nutrient_curation.batch_01.json',
                                'bc8a59ee837e80da296b37ecfe6bbbab7c67236d8ceb90c932ef95415bf2eb1d'))
    def read(file, key):
        return json.loads(pinned(expansion/(file+'.batch_01.json'),
                                 ledger[key+'_document_sha256'].split(':')[1], crlf=True))
    candidates = read('candidate_spec', 'candidate')
    sources = read('source_selection', 'source')['entries']
    check(len(first)==40 and len(base)==6 and len(candidates)==10,'size')
    rows = []
    for item in first:
        key = item['catalog_key']
        src, food = item['source'], item['nutrition']
        check(src['evidence']['locator'].startswith('https://fdc.nal.usda.gov/')
              and re.fullmatch('[a-f0-9]{64}',src['evidence']['sha256']),key)
        check(item['review']['status']=='reviewed' and not food['nutrition_estimated']
              and food['declaration_basis']==food['raw_source_values']['basis']=='per_100g',key)
        values = {k: food[v+'_per_100g'] for k,v in MEASURES.items()}
        check(all(food['raw_source_values'][v]==values[k] for k,v in MEASURES.items()),key)
        rows.append(project(key,item['display_name'],item['preparation_state'],src,values,
                            item['review']['reviewed_at']))
    for candidate, source, item in zip(candidates,sources,ledger['entries'],strict=True):
        binding, provenance = item['candidate_binding'],item['source_binding']
        key = binding['proposed_key']
        check(candidate['candidate_id']==binding['candidate_id']==source['candidate_binding']['candidate_id']
              and candidate['proposed_identity']['vietnamese_name']==binding['vietnamese_name'],key)
        origin = source['selected']['source']
        check(provenance['selected_fdc_id']==origin['record']['fdc_id']
              and provenance['exact_description']==origin['record']['exact_description']
              and provenance['archive_sha256']==origin['archive_sha256']
              and provenance['archive_url'].startswith('https://fdc.nal.usda.gov/'),key)
        check(provenance['license_review']['decision']=='public_domain_approved'
              and candidate['independent_review']['status']==source['source_review']['status']
                  ==item['review']['status']==ledger['review']['status']=='accepted',key)
        check(item['basis']=='per_100g' and not item['nutrition_estimated']
              and all(r['severity']=='non_blocking' for r in item['source_constraints']['risk_review']['risks']),key)
        values = {}
        for nutrient in item['nutrients']:
            if not nutrient['selected']:
                continue
            role = nutrient['role']
            check(role not in values and nutrient['unit']==('kcal' if role=='energy' else 'g')
                  and nutrient['basis']=='per_100g' and nutrient['review']['status']=='accepted'
                  and nutrient['source_fdc_id']==provenance['selected_fdc_id'],key)
            values[role]=nutrient['value']
        check(values==item['canonical_values'] and set(values)==set(MEASURES),key)
        release = 'Foundation Foods' if provenance['dataset_type']=='Foundation' else 'SR Legacy'
        src = dict(type='usda_fdc',reference='fdc:'+provenance['selected_fdc_id'],
                   license_classification='public_domain',version=release+', '+provenance['release'],
                   publication_date=provenance['publication_date'],retrieved_on=provenance['retrieved_on'],
                   attribution=provenance['attribution'],license_note='USDA FoodData Central · CC0 1.0',
                   license_review=provenance['license_review'])
        rows.append(project(key,binding['vietnamese_name'],provenance['exact_description'],src,
                            values,item['review']['reviewed_at']))
    return base,rows


def validate(base,rows):
    accepted = {r['catalog_key']:r for r in base}
    check(len(accepted)==6 and len(rows)==50,'membership')
    source_rows = json.loads(pinned(CAT/'m6/usda_check.json',
        '07d44d998645a53086d23ee75b2247472b675126b2b3ece8f8fa22d3b4c108ba'))
    actual = {f"fdc:{x['fdc']}":x['macros'] for x in source_rows}
    check(len(actual)==51,'USDA snapshot')
    warnings = []
    for i,row in enumerate(rows,1):
        key = row['catalog_key']
        check(key==f'starter-v1-c{i:02}' and 1<=len(row['display_name'])<=160
              and 1<=len(row['preparation_state'])<=120 and row['source_type']=='usda_fdc'
              and 'CC0' in row['license_note'] and row['attribution_text'],key)
        if key in accepted:
            check(row | {'published_at':accepted[key]['published_at']} == accepted[key],key)
        kcal,p,f,c = [row[v+'_per_100g'] for v in MEASURES.values()]
        check(all(type(v) in (float,int) and v>=0 and round(v,4)==v for v in [kcal,p,f,c])
            and p+f+c<=100 and 0<kcal<=900,key)
        a = actual.get(row['source_reference'],{})
        check([kcal,p,f,c]==[a.get('2048',a.get('2047',a.get('1008'))),
                               a.get('1003'),a.get('1004'),a.get('1005')],key)
        delta = abs(kcal-(4*(p+c)+9*f))
        check(delta<=max(10,0.30*kcal),key)
        if delta>max(5,0.10*kcal):
            warnings.append(dict(key=key,usda_kcal=kcal,diagnostic_kcal=round(4*(p+c)+9*f,4)))
    for field in ['catalog_key','source_reference','display_name']:
        check(len({normalize(row[field]) for row in rows})==len(rows),field)
    added=[r for r in rows if r['catalog_key'] not in accepted]
    return dict(batch='m6-8007-01',stage='local_proposal_only',basis='per_100g_edible',
                retained=base, additions=added, warnings=warnings)

def proposal(batch):
    def payload(key):
        data=json.dumps(batch[key],ensure_ascii=False,separators=(',',':'))
        check('$' not in data,key)
        return '$data$'+data+'$data$::jsonb'

    fields=','.join(batch['additions'][0])
    return f"""-- NOURA M6 / DEV only. Manual approval and external project verification required.
-- Executing publishes all additions in one transaction. Replay and drift abort.
BEGIN;
SET LOCAL lock_timeout='5s';
DO $publish$
DECLARE
  six constant jsonb := {payload('retained')};
  extra jsonb := {payload('additions')};
  stamp constant timestamptz := transaction_timestamp();
  inserted integer;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname=current_user AND (rolsuper OR rolbypassrls))
     OR current_setting('server_version_num')::int NOT BETWEEN 170000 AND 179999
  THEN RAISE EXCEPTION 'Expected DEV maintenance role on PostgreSQL 17'; END IF;
  LOCK TABLE public.catalog_foods, public.catalog_food_aliases, public.catalog_food_portions
    IN SHARE ROW EXCLUSIVE MODE;
  IF (SELECT count(*) FROM pg_catalog.pg_class WHERE relrowsecurity AND oid IN
     ('public.catalog_foods'::regclass,'public.catalog_food_aliases'::regclass,'public.catalog_food_portions'::regclass)) <> 3
     OR (SELECT count(*) FROM public.catalog_foods)<>6
     OR EXISTS(SELECT 1 FROM public.catalog_food_aliases)
     OR EXISTS(SELECT 1 FROM public.catalog_food_portions)
     OR EXISTS(SELECT {fields} FROM jsonb_populate_recordset(NULL::public.catalog_foods,six)
               EXCEPT ALL SELECT {fields} FROM public.catalog_foods)
  THEN RAISE EXCEPTION 'Unexpected catalog baseline or RLS state'; END IF;
  SELECT jsonb_agg(x || jsonb_build_object('published_at',stamp)) INTO extra
  FROM jsonb_array_elements(extra) AS e(x);
  INSERT INTO public.catalog_foods ({fields})
    SELECT {fields} FROM jsonb_populate_recordset(NULL::public.catalog_foods,extra);
  GET DIAGNOSTICS inserted = ROW_COUNT;
  IF inserted<>44 THEN RAISE EXCEPTION 'Unexpected food count'; END IF;
  IF (SELECT count(*) FROM public.catalog_foods)<>50 OR EXISTS(SELECT 1 FROM public.catalog_food_aliases)
     OR EXISTS(SELECT 1 FROM public.catalog_food_portions)
     OR EXISTS(SELECT {fields} FROM jsonb_populate_recordset(NULL::public.catalog_foods,six||extra)
               EXCEPT ALL SELECT {fields} FROM public.catalog_foods)
  THEN RAISE EXCEPTION 'Unexpected postflight'; END IF;
END;
$publish$;
SELECT count(*) AS catalog_total, count(*) FILTER(WHERE review_status='published') AS published,
       (SELECT count(*) FROM public.catalog_food_aliases) AS alias_total FROM public.catalog_foods;
COMMIT;
"""


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--generate',action='store_true')
    args=parser.parse_args()
    batch=validate(*prepare())
    for dest,body in [(OUTPUT,json.dumps(batch,ensure_ascii=False,indent=2)+'\n'),(SQL,proposal(batch))]:
        if args.generate:
            dest.write_text(body,encoding='utf8',newline='\n')
        check(dest.read_text('utf8')==body,dest)
        print(dest.name,digest(body))
    print('50 profiles, 6 preserved, 44 inserts ,',len(batch['warnings']),'energy checks')


if __name__=='__main__':
    main()
