"""Test the third food batch and diary writer on a temporary loopback PG17 only."""
from prepare_03_sql import ROOT, SQL, RETIRE, build, render, check
from pathlib import Path
import hashlib
import os
import runpy
import secrets
import shutil
import socket
import subprocess
import tempfile
import json


def run():
    fixture = ROOT / 'test/supabase/m5_food_pilot_local_v01.py'
    check(hashlib.sha256(fixture.read_bytes()).hexdigest()=='f1889bebdf745e7b51cc85fe3618529714c998d3734abcad2bb7de204f2e0c68','fixture changed')
    h=runpy.run_path(str(fixture))
    folder=h['PORTABLE']/'pgsql/bin'
    check(os.name=='nt' and ROOT==Path.cwd(),'environment')
    h['verify_inputs']()
    prior,batch=build()
    publish=SQL.read_text('utf8')
    retire=RETIRE.read_text('utf8')
    check(publish==render(prior,batch) and retire==render(prior,batch,True),'SQL drift')
    with socket.socket() as server:
        server.bind(('127.0.0.1',0))
        port=str(server.getsockname()[1])
    env={k:os.environ[k] for k in ('SYSTEMROOT','TEMP','TMP','COMSPEC','USERPROFILE')}
    env.update(PATH=str(folder)+';'+env['SYSTEMROOT']+r'\System32',PGPASSWORD=secrets.token_urlsafe(32),PGCONNECT_TIMEOUT='3',PGCLIENTENCODING='UTF8')
    base=Path(tempfile.mkdtemp(prefix='noura-food03-synthetic-')).resolve()
    data=base/'data'
    def tool(name,*args,sql=None):
        return subprocess.run([str(folder/(name+'.exe')),*args],cwd=base,env=env,
            input=sql,text=True,encoding='utf8',errors='replace',timeout=90,
            stdout=subprocess.PIPE if sql else subprocess.DEVNULL,
            stderr=subprocess.PIPE if sql else subprocess.DEVNULL,creationflags=subprocess.CREATE_NO_WINDOW)
    def query(sql,reject=None):
        r=tool('psql','-X','-qAt','-w','-h','127.0.0.1','-p',port,'-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1',sql=sql)
        check((r.returncode==3 and reject in r.stderr) if reject else r.returncode==0,r.stderr[:250])
        return r.stdout.strip()
    pw=base/'once.tmp'
    try:
        pw.write_text(env['PGPASSWORD'],encoding='utf8')
        check(tool('initdb','-D',str(data),'-U','postgres','--encoding=UTF8','--no-locale','--auth=scram-sha-256','--pwfile='+str(pw)).returncode==0,'init')
        pw.unlink()
        check(tool('pg_ctl','-D',str(data),'-l',str(base/'server.log'),'-o',f'-h 127.0.0.1 -p {port} -c max_connections=10','-w','start').returncode==0,'start')
        check(Path(query("SELECT current_setting('data_directory');")).resolve()==data,'cluster')
        query(h['bootstrap']())
        # Synthetic fixture baseline only. No 8007 import script is run.
        cols=','.join(prior[0])
        raw=json.dumps(prior[6:],ensure_ascii=False)
        query(f"""INSERT INTO public.catalog_foods ({cols})
            SELECT {cols} FROM jsonb_populate_recordset(null::public.catalog_foods,
            (SELECT jsonb_agg(x||jsonb_build_object('published_at',now(),
              'reviewed_at', coalesce((x->>'reviewed_at')::timestamptz,now()))) FROM jsonb_array_elements($fixture${raw}$fixture$::jsonb) e(x)));""")
        def snapshot(table, where=''):
            return query(f"""SELECT encode(sha256(convert_to(
                  jsonb_agg(to_jsonb(t) ORDER BY t.id)::text,'UTF8')), 'hex')
                  FROM public.{table} t {where};""")

        original = snapshot('catalog_foods')
        check(query('SELECT count(*) FROM public.catalog_foods;') == '100', 'baseline')
        query(retire, 'Changed baseline')
        # Each failing drift test executes in its own transaction and rolls
        # back as psql exits. All inputs and records are synthetic and local.
        def drift(script, key):
            return script.replace("DO $food$", f"""
                UPDATE public.catalog_foods SET display_name='Fixture edit'
                WHERE catalog_key='{key}';
                DO $food$""", 1)

        query(drift(publish, 'm6-sr-c51'), 'Changed baseline')
        check(snapshot('catalog_foods') == original, 'drift must be rolled back')
        check(query(publish) == '250|250', 'publish 250')
        query(publish, 'Changed baseline')
        query(drift(retire, 'm6-sr-c101'), 'Changed food payload')
        check(query("""SELECT count(*) FROM public.catalog_foods
            WHERE normalized_display_name=public.normalize_food_search_text(display_name)
              AND review_status='published' AND published_at<=now() AND retired_at IS NULL;""")
              == '250', 'active rows and normalized search names')
        print('PG17 isolated: baseline 100, publish 250, replay and drift rejected')

        search = (ROOT / 'supabase/migrations/20260823000100_create_food_search_and_user_food_rpcs.sql').read_text(encoding='utf8')
        start = search.index('create function public.search_foods(')
        end = search.index('$function$;', start) + len('$function$;')
        query(search[start:end])
        for field in ('display_name', 'normalized_display_name'):
            result = query(f"""SET fixture.actor='{h['A']}';
                SELECT count(DISTINCT c.id) FROM public.catalog_foods c
                CROSS JOIN LATERAL public.search_foods(c.{field},21,0) r
                WHERE r.source_kind='catalog' AND r.food_id=c.id AND r.display_name=c.display_name
                  AND r.calories_per_100g=c.calories_per_100g AND r.protein_per_100g=c.protein_per_100g
                  AND r.fat_per_100g=c.fat_per_100g AND r.carbohydrate_per_100g=c.carbohydrate_per_100g;""")
            check(result=='250', 'search by '+field+' produced '+result)
            print('PG17 isolated: search_foods limit 21, identity and four nutrients,', field, result)
        result = query(f"""SET fixture.actor='{h['B']}';
            SELECT count(DISTINCT r.food_id) FROM generate_series(0,500,20) p(n)
            CROSS JOIN LATERAL public.search_foods('a',21,p.n) r WHERE r.source_kind='catalog';
            SELECT count(*) FROM public.catalog_foods WHERE normalized_display_name LIKE '%a%';""")
        actual, expected = result.splitlines()
        check(actual==expected and int(expected)>21, 'pagination')
        print('PG17 isolated: search_foods pagination matches', expected)
        # Owner and UUIDs come exclusively from the pinned loopback fixture.
        # Exercise the same gram writer for 250 distinct food IDs and test replay.
        log = f"""SET fixture.actor='{h['A']}';
            SELECT count(*), count(*) FILTER (WHERE r.replayed)
            FROM public.catalog_foods c CROSS JOIN LATERAL public.log_food_entry(
                c.id, NULL, NULL, NULL, 123.4567, timezone('UTC', now())::date,
                'meal', 1, NULL, c.id) r;"""
        check(query(log) == '250|0', 'writer all items')
        check(query(log) == '250|250', 'idempotent replay')
        check(query("""SELECT count(*), count(DISTINCT c.id)
            FROM public.food_log_entries e JOIN public.catalog_foods c ON e.catalog_food_id=c.id
            WHERE e.food_name_snapshot=c.display_name AND e.quantity_grams=123.4567
              AND e.source_reference_snapshot=c.source_reference
              AND e.calories_snapshot=round(c.calories_per_100g * 1.234567, 4)
              AND e.protein_snapshot=round(c.protein_per_100g * 1.234567, 4)
              AND e.fat_snapshot=round(c.fat_per_100g * 1.234567, 4)
              AND e.carbohydrate_snapshot=round(c.carbohydrate_per_100g * 1.234567, 4);""")
              == '250|250', 'diary quantities, source and all nutrient snapshots')
        print('PG17 isolated: 250 distinct writer entries, 250 replays, all 4 nutrient totals match')
        history = snapshot('food_log_entries')
        check(query(retire) == '250|100', 'retire 150')
        query(retire, 'Changed baseline')
        check(query("SELECT count(*) FROM public.catalog_foods WHERE review_status='retired';")
              == '150', 'retired')
        check(snapshot('catalog_foods', "WHERE review_status='published'") == original, 'old foods changed')
        check(snapshot('food_log_entries') == history, 'history changed')
        query(f"""SET fixture.actor='{h['A']}';
            SELECT public.log_food_entry(id,NULL,NULL,NULL,100,timezone('UTC',now())::date,
                'meal',1,NULL,gen_random_uuid())
            FROM public.catalog_foods WHERE catalog_key='m6-sr-c101';""", 'resource unavailable')
        print('PG17 isolated: 150 retired, replay blocked, 100 originals and 250 diary entries preserved')
    finally:
        pw.unlink(missing_ok=True)
        if (data/'PG_VERSION').exists():
            if tool('pg_ctl','-D',str(data),'status').returncode==0:
                tool('pg_ctl','-D',str(data),'-m','fast','-w','stop')
            check(tool('pg_ctl','-D',str(data),'status').returncode==3,'shutdown')
        check(base.parent==Path(tempfile.gettempdir()).resolve() and base.name.startswith('noura-food03-synthetic-') and base.resolve()==base,'temporary path')
        shutil.rmtree(base)
        print('Removed isolated test cluster')


if __name__=='__main__':
    run()
