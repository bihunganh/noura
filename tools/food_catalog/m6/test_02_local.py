"""Test the 8016 food catalog on a temporary loopback PG17 only."""
from prepare_02 import ROOT, SQL, RETIRE, build, render, check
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
    base=Path(tempfile.mkdtemp(prefix='noura-food-8016-synthetic-')).resolve()
    data=base/'data'
    def tool(name,*args,sql=None):
        return subprocess.run([str(folder/(name+'.exe')),*args],cwd=base,env=env,
            input=sql,text=True,encoding='utf8',errors='replace',timeout=90,
            stdout=subprocess.PIPE if sql else subprocess.DEVNULL,
            stderr=subprocess.PIPE if sql else subprocess.DEVNULL,creationflags=subprocess.CREATE_NO_WINDOW)
    def query(sql,reject=False):
        r=tool('psql','-X','-qAt','-w','-h','127.0.0.1','-p',port,'-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1',sql=sql)
        check((r.returncode==3 and 'Changed baseline' in r.stderr) if reject else r.returncode==0,r.stderr[:250])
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
            (SELECT jsonb_agg(x||jsonb_build_object('published_at',now())) FROM jsonb_array_elements($fixture${raw}$fixture$::jsonb) e(x)));""")
        check(query('SELECT count(*) FROM public.catalog_foods;')=='50','baseline')
        query(retire,True)
        check(query(publish)=='100|100','publish')
        query(publish,True)
        check(query(retire)=='100|50','retire')
        query(retire,True)
        check(query("SELECT count(*) FROM public.catalog_foods WHERE review_status='retired' AND catalog_key LIKE 'm6-sr-%'")=='50','retired')
        print('PG17 isolated: baseline, early retirement rejected, publish, replay rejected, retire, replay rejected, retained history OK')
    finally:
        pw.unlink(missing_ok=True)
        if (data/'PG_VERSION').exists():
            if tool('pg_ctl','-D',str(data),'status').returncode==0:
                tool('pg_ctl','-D',str(data),'-m','fast','-w','stop')
            check(tool('pg_ctl','-D',str(data),'status').returncode==3,'shutdown')
        check(base.parent==Path(tempfile.gettempdir()).resolve() and base.name.startswith('noura-food-8016-synthetic-') and base.resolve()==base,'temporary path')
        shutil.rmtree(base)
        print('Removed isolated test cluster')


if __name__=='__main__':
    run()
