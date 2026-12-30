"""Disposable PostgreSQL 17 writer checks; stdlib only, NEVER remote.

Run with --pg-bin <portable bin directory> --run-dir <external validation dir>.
Creates its own cluster, synthetic auth.uid()/profiles fixtures and loopback
SCRAM connection; stops the server in finally. Retains logs and stopped data.
Simulated DB roles/claims are NOT Supabase Auth, PostgREST or real JWT evidence.
"""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import socket
import subprocess
import uuid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pg-bin', required=True, type=Path)
    parser.add_argument('--run-dir', required=True, type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    proposal = root / 'supabase/proposals/20261204000400_workout_writer.sql'
    proposal_hash=hashlib.sha256(proposal.read_bytes()).hexdigest()
    sql = proposal.read_text(encoding='utf-8-sig')
    run = args.run_dir.resolve() / ('cluster-' + uuid.uuid4().hex)
    run.mkdir(parents=True)
    data = run / 'data'
    pg_bin = args.pg_bin.resolve()
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith('PG')}
    password = secrets.token_urlsafe(32)
    env.update(PGPASSWORD=password, PGCONNECT_TIMEOUT='5', PGAPPNAME='noura_local_workout_writer_test')
    flags = subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0
    checks = []
    started = False

    def tool(name, *argv, timeout=60):
        # Windows server children can inherit pipe handles and prevent EOF even
        # after pg_ctl exits. File handles avoid blocking communicate() on EOF.
        log_path = run / (name + '-' + uuid.uuid4().hex + '.log')
        with log_path.open('w', encoding='utf-8') as log:
            result = subprocess.run([str(pg_bin / (name + ('.exe' if os.name == 'nt' else ''))), *argv],
                                    env=env, stdout=log, stderr=subprocess.STDOUT,
                                    timeout=timeout, creationflags=flags)
        result.stdout = log_path.read_text(encoding='utf-8', errors='replace')
        result.stderr = ''
        return result

    version = tool('postgres', '--version')
    assert version.returncode == 0 and re.search(r'PostgreSQL\) 17\.', version.stdout), version.stdout
    with socket.socket() as s:
        s.bind(('127.0.0.1', 0))
        port = s.getsockname()[1]

    def query(text, state=None):
        # Every call explicitly targets OUR freshly initialized loopback cluster.
        p = subprocess.run([str(pg_bin / ('psql.exe' if os.name == 'nt' else 'psql')),
                            '-X', '-h', '127.0.0.1', '-p', str(port), '-U', 'postgres',
                            '-d', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1',
                            '-v', 'VERBOSITY=sqlstate'], input=text, env=env,
                           capture_output=True, text=True, timeout=30, creationflags=flags,
                           encoding='utf-8', errors='replace')
        if state:
            assert p.returncode != 0 and re.search(r'ERROR:\s+' + state + r'\b', p.stderr), p.stderr
        else:
            assert p.returncode == 0, p.stderr
        return p.stdout.strip()

    def check(name, text, expected='t', state=None):
        result = query(text, state)
        if state is None:
            assert result == expected, (name, result, expected)
        checks.append({'name': name, 'status': 'PASS', 'expected_sqlstate': state})
        if len(checks) % 25 == 0:
            print(f'{len(checks)} checks passed', flush=True)

    try:
        pwfile = run / 'init-password.txt'
        pwfile.write_text(password, encoding='utf-8')
        try:
            p = tool('initdb', '-D', str(data), '-U', 'postgres', '--encoding=UTF8',
                     '--no-locale', '--auth-local=trust', '--auth-host=scram-sha-256',
                     '--pwfile=' + str(pwfile))
            (run / 'initdb.log').write_text(p.stdout + p.stderr, encoding='utf-8')
            assert p.returncode == 0, p.stderr
        finally:
            pwfile.unlink(missing_ok=True)
        p = tool('pg_ctl', '-D', str(data), '-l', str(run / 'postgres.log'),
                 '-o', f'-h 127.0.0.1 -p {port} -c max_connections=12', '-w', 'start')
        assert p.returncode == 0, p.stdout + p.stderr
        started = True


        query("""CREATE ROLE anon NOLOGIN NOSUPERUSER NOBYPASSRLS;
          CREATE ROLE authenticated NOLOGIN NOSUPERUSER NOBYPASSRLS;
          GRANT USAGE ON SCHEMA public TO anon,authenticated;
          CREATE SCHEMA auth;
          CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
          CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$SELECT nullif(current_setting('request.jwt.claims',true),'')::jsonb$$;
          CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid NOT NULL,not_after timestamptz);
          GRANT USAGE ON SCHEMA auth TO anon,authenticated;
          CREATE TABLE public.profiles(id uuid PRIMARY KEY,onboarding_completed_at timestamptz,nickname text);
          ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
          GRANT SELECT ON public.profiles TO authenticated;
          CREATE POLICY profile_owner ON public.profiles FOR SELECT TO authenticated USING(id=auth.uid());
          CREATE TABLE public.food_log_entries(id integer,marker text);
          INSERT INTO public.food_log_entries VALUES(1,'nutrition unchanged');""")
        check('missing prerequisites rejects',sql,state='P0001')
        for file in ['20261202000100_workout_foundation.sql','20261204000100_workout_timezone_preference.sql','20261204000200_workout_calendar.sql','20261204000300_workout_reads.sql']:
            query((root/'supabase/proposals'/file).read_text(encoding='utf-8-sig'))
        a='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';b='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';c='cccccccc-cccc-4ccc-8ccc-cccccccccccc'
        sid='11111111-1111-4111-8111-111111111111';bsid='22222222-2222-4222-8222-222222222222';csid='33333333-3333-4333-8333-333333333333'
        query(f"INSERT INTO public.profiles VALUES('{a}',now(),'Noura A'),('{b}',now(),'Noura B'),('{c}',NULL,'Incomplete'); INSERT INTO auth.sessions(id,user_id) VALUES('{sid}','{a}'),('{bsid}','{b}'),('{csid}','{c}');")
        query("""INSERT INTO public.workout_exercises(id,display_name,catalog_version) VALUES('bench','Bench','r1'),('pushup','Pushup','r1');
          INSERT INTO public.workout_exercise_bases VALUES('bench','total','Total','externalTotal',ARRAY['bilateral'],false),('pushup','floor','Floor','repsOnly',ARRAY['bilateral'],false);""")
        check('apply writer proposal',sql,expected='')
        def literal(v):return "'"+v.replace("'","''")+"'"
        def compact(v):return json.dumps(v,ensure_ascii=False,separators=(',',':'))
        today=query("SELECT (now() AT TIME ZONE 'UTC')::date")
        def command(kg='80.00',reps=8,mode='externalTotal',status='completed'):
            return {'contract_version':'noura-workout-v2','expected_version':0,'target_status':status,'draft':{
              'id':str(uuid.uuid4()),'date':today,'timezone':'UTC','title':'Session','exercises':[
                {'entry_id':str(uuid.uuid4()),'exercise_id':'bench' if mode=='externalTotal' else 'pushup','display_name':'Bench' if mode=='externalTotal' else 'Pushup',
                 'basis_id':'total' if mode=='externalTotal' else 'floor','side':'bilateral','mode':mode,'catalog_version':'r1','sets':[
                    {'id':str(uuid.uuid4()),'kind':'working','performed':True,'load':kg if mode=='externalTotal' else None,'reps':reps}]}]}}
        def statement(action,key,env,proof=None,owner=a,role='authenticated',session=sid):
            rpc={'preview':'preview_workout_session','execute':'execute_workout_session','lookup':'lookup_workout_receipt'}[action]
            args=f"'{key}',{literal(compact(env))},"+(literal(compact(proof))+"::jsonb," if action=='execute' else '')+f"'{uuid.uuid4()}'"
            claims=compact({'sub':owner,'session_id':session})
            return f"BEGIN;SET LOCAL ROLE {role};SET LOCAL request.jwt.claim.sub={literal(owner)};SET LOCAL request.jwt.claims={literal(claims)};SELECT public.{rpc}({args});COMMIT;"
        def call(action,key,env,proof=None,**kw):return json.loads(query(statement(action,key,env,proof,**kw)))
        def ok(name,test):assert test,name;checks.append({'name':name,'status':'PASS','expected_sqlstate':None})
        def reject(name,env,action='preview',proof=None,key=None):
            result=call(action,key or str(uuid.uuid4()),env,proof);ok(name,result.get('outcome')=='rejected' and result.get('known_not_applied') is True);return result
        cmd=command();key=str(uuid.uuid4())
        for role in ['anon','authenticated']:
            for fn,sig in [('preview','uuid,text,uuid'),('execute','uuid,text,jsonb,uuid'),('lookup','uuid,text,uuid')]:
                name={'preview':'preview_workout_session','execute':'execute_workout_session','lookup':'lookup_workout_receipt'}[fn]
                check(role+' '+fn+' ACL',f"SELECT has_function_privilege('{role}','public.{name}({sig})','EXECUTE')={'true' if role=='authenticated' else 'false'}")
        check('anonymous blocked',statement('preview',key,cmd,role='anon'),state='42501')
        check('incomplete profile blocked',statement('preview',key,cmd,owner=c,session=csid),state='42501')
        check('missing identity blocked',statement('preview',key,cmd,owner=''),state='42501')
        check('foreign SDK session blocked',statement('preview',key,cmd,owner=b),state='42501')
        check('internal validator cannot bypass',"SET ROLE authenticated;SELECT noura_workout_writer.validate(NULL,'{}')",state='42501')
        check('client table write still denied',"SELECT NOT has_table_privilege('authenticated','public.workout_sessions','INSERT,UPDATE,DELETE')")
        check('receipt table still private',"SELECT NOT has_table_privilege('authenticated','noura_workout_private.workout_mutation_receipts','SELECT')")
        p=call('preview',key,cmd);proof=p['confirmation']
        ok('preview bound',p['outcome']=='preview' and proof['canonical_envelope']==compact(cmd) and proof['owner_id']==a and proof['command_key']==key)
        ok('no warning signature exact',proof['warning_signature']=='[]')
        check('preview no business mutation','SELECT count(*) FROM public.workout_sessions',expected='0')
        ok('same preview immutable',call('preview',key,cmd)['confirmation']==proof)
        reject('execute without preview',command(),action='execute',proof=proof)
        bad=dict(proof,token=str(uuid.uuid4()));reject('tampered token rejected',cmd,action='execute',proof=bad,key=key)
        saved=call('execute',key,cmd,proof);ok('confirmed execute stored exact',saved['outcome']=='applied' and saved['replayed'] is False and saved['saved']['draft']==cmd['draft'] and saved['saved']['version']==1)
        first=saved['saved'];ok('idempotent replay exact',call('execute',key,cmd,proof)['saved']==first and call('execute',key,cmd,proof)['replayed'] is True)
        changed=json.loads(compact(cmd));changed['draft']['title']='Different confirmed body'
        clash=call('execute',key,changed,proof);ok('changed envelope under applied key is bound stale conflict',clash.get('known_not_applied') is True and clash['stale'] is True and clash['canonical_envelope']==compact(changed))
        ok('key conflict preserves original receipt',call('execute',key,cmd,proof)['saved']==first)
        check('exactly one write','SELECT count(*) FROM public.workout_sessions',expected='1')
        query("UPDATE noura_workout_private.workout_previews SET issued_at=issued_at-interval '1 day',expires_at=expires_at-interval '1 day'; UPDATE public.workout_exercises SET retired=true")
        ok('replay ignores expired challenge/retired catalog',call('execute',key,cmd,proof)['saved']==first)
        check('wrong proof after applied is NOT known rejected',statement('execute',key,cmd,bad),state='42501')
        ok('receipt lookup exact',call('lookup',key,cmd)['saved']==first)
        ok('foreign owner lookup absent',call('lookup',key,cmd,owner=b,session=bsid)['outcome']=='absent')
        ok('absent legacy receipt read only',call('lookup',str(uuid.uuid4()),dict(cmd,contract_version='noura-workout-v1'))['outcome']=='absent')
        query("UPDATE public.workout_exercises SET retired=false")
        # Saved audit time survives edits and child replacement is atomic.
        update=json.loads(compact(cmd));update['expected_version']=1;update['draft']['title']='Updated';update['draft']['exercises'][0]['sets'][0]['reps']=5
        k2=str(uuid.uuid4());pr2=call('preview',k2,update)['confirmation'];s2=call('execute',k2,update,pr2)
        ok('edit increments version preserves audit',s2['saved']['version']==2 and s2['saved']['created_at']==first['created_at'])
        ok('old receipt remains immutable after edit',call('execute',key,cmd,proof)['saved']==first)
        check('replace children no duplicate','SELECT count(*) FROM public.workout_sets',expected='1')
        reject('stale expected version',update)
        # Two independent psql connections contend for the same owner lock.
        from concurrent.futures import ThreadPoolExecutor
        parallel=json.loads(compact(update));parallel['expected_version']=2;parallel['draft']['title']='Concurrent'
        keys=[str(uuid.uuid4()),str(uuid.uuid4())]
        proofs=[call('preview',k,parallel)['confirmation'] for k in keys]
        with ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(lambda i:call('execute',keys[i],parallel,proofs[i]),range(2)))
        ok('two-key concurrent stale race exactly one applies',sorted(x['outcome'] for x in results)==['applied','rejected'])
        dup=command();dk=str(uuid.uuid4());dp=call('preview',dk,dup)['confirmation']
        with ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(lambda _:call('execute',dk,dup,dp),range(2)))
        ok('same-key concurrent retry applies once',sorted(x['replayed'] for x in results)==[False,True] and results[0]['saved']==results[1]['saved'])
        # A child PK collision after parent insertion rolls back the whole txn.
        collision=command();collision['draft']['exercises'][0]['sets'][0]['id']=cmd['draft']['exercises'][0]['sets'][0]['id']
        ck=str(uuid.uuid4());cp=call('preview',ck,collision)['confirmation']
        check('late child failure rolls back',statement('execute',ck,collision,cp),state='23505')
        check('no partial session after child failure',f"SELECT NOT EXISTS(SELECT 1 FROM public.workout_sessions WHERE id='{collision['draft']['id']}')")
        check('no receipt after child failure',f"SELECT NOT EXISTS(SELECT 1 FROM noura_workout_private.workout_mutation_receipts WHERE command_key='{ck}')")
        check('no raw confirmation token in receipt',"SELECT bool_and(NOT original_response ? 'confirmation') FROM noura_workout_private.workout_mutation_receipts")
        # Expired not-applied command is explicitly safe to reject.
        late=command();lk=str(uuid.uuid4());lp=call('preview',lk,late)['confirmation']
        query(f"UPDATE noura_workout_private.workout_previews SET issued_at=issued_at-interval '1 day',expires_at=expires_at-interval '1 day' WHERE command_key='{lk}'")
        lp=json.loads(query(f"SELECT noura_workout_writer.proof(p) FROM noura_workout_private.workout_previews p WHERE command_key='{lk}'"))
        reject('expired challenge no receipt',late,action='execute',proof=lp,key=lk)
        # Partial/null, bodyweight and warmup semantics.
        partial=command(kg=None,reps=None,status='draft');pk=str(uuid.uuid4());pp=call('preview',pk,partial)['confirmation'];ok('partial draft persists null',call('execute',pk,partial,pp)['saved']['draft']==partial['draft'])
        reject('completed partial invalid',dict(partial,target_status='completed'))
        bw=command(mode='repsOnly');bk=str(uuid.uuid4());bp=call('preview',bk,bw)['confirmation'];ok('bodyweight saves null kg',call('execute',bk,bw,bp)['saved']['draft']==bw['draft'])
        warm=command();warm['draft']['exercises'][0]['sets'][0]['kind']='warmup';ok('warmup-only completion allowed',call('preview',str(uuid.uuid4()),warm)['outcome']=='preview')
        # Test each typed input rejection, no rounding/coercion/truncation.
        for label,mutate in [
          ('numeric kg',lambda x:x['draft']['exercises'][0]['sets'][0].update(load=80)),
          ('3dp kg',lambda x:x['draft']['exercises'][0]['sets'][0].update(load='80.001')),
          ('zero kg',lambda x:x['draft']['exercises'][0]['sets'][0].update(load='0.00')),
          ('over1000 kg',lambda x:x['draft']['exercises'][0]['sets'][0].update(load='1000.01')),
          ('fractional reps',lambda x:x['draft']['exercises'][0]['sets'][0].update(reps=1.5)),
          ('string reps',lambda x:x['draft']['exercises'][0]['sets'][0].update(reps='8')),
          ('zero reps',lambda x:x['draft']['exercises'][0]['sets'][0].update(reps=0)),
          ('over1000 reps',lambda x:x['draft']['exercises'][0]['sets'][0].update(reps=1001)),
          ('coerced boolean',lambda x:x['draft']['exercises'][0]['sets'][0].update(performed='true')),
          ('wrong side',lambda x:x['draft']['exercises'][0].update(side='left')),
          ('stale revision',lambda x:x['draft']['exercises'][0].update(catalog_version='old')),
          ('forged label',lambda x:x['draft']['exercises'][0].update(display_name='Fake')),
          ('forged mode',lambda x:x['draft']['exercises'][0].update(mode='repsOnly')),
          ('unknown owner field',lambda x:x['draft'].update(owner_id=b)),
          ('unknown audit field',lambda x:x['draft'].update(created_at='2020-01-01Z')),
          ('invalid timezone',lambda x:x['draft'].update(timezone='Unknown/Zone')),
          ('missing set field',lambda x:x['draft']['exercises'][0]['sets'][0].pop('load')),
          ('unperformed-only',lambda x:x['draft']['exercises'][0]['sets'][0].update(performed=False))]:
            x=command();mutate(x);reject(label,x)
        warn=command(kg='300.01',reps=31);wp=call('preview',str(uuid.uuid4()),warn)
        resource=warn['draft']['exercises'][0]['sets'][0]['id']
        signature=compact(sorted([compact(['set',resource,'load_high']),compact(['set',resource,'reps_high'])]))
        ok('warning signature matches Dart algorithm',wp['confirmation']['warning_signature']==signature)
        # Catalog race between preview and execute rejects without business DML.
        race=command();rk=str(uuid.uuid4());rp=call('preview',rk,race)['confirmation'];query("UPDATE public.workout_exercises SET catalog_version='r2' WHERE id='bench'")
        reject('catalog changed after preview',race,action='execute',proof=rp,key=rk)
        query("UPDATE public.workout_exercises SET catalog_version='r1' WHERE id='bench'")
        # Q5 boundaries/caps and stable-ID aggregation across repeated entries.
        def codes(value):return {x['code'] for x in call('preview',str(uuid.uuid4()),value)['warnings']}
        for kg,reps,expected in [('300.00',30,set()),('300.01',30,{'load_high'}),('300.00',31,{'reps_high'})]:
            ok('warning boundary '+kg+'/'+str(reps),codes(command(kg=kg,reps=reps))==expected)
        for amount in [10,11,40,41]:
            x=command();sample=x['draft']['exercises'][0]['sets'][0]
            x['draft']['exercises'][0]['sets']=[dict(sample,id=str(uuid.uuid4())) for _ in range(amount)]
            found=codes(x);ok('working warning count '+str(amount),('exercise_sets_high' in found)==(amount>10) and ('session_sets_high' in found)==(amount>40))
        ok('volume threshold exact no warning','volume_high' not in codes(command(kg='500.00',reps=100)))
        ok('volume threshold above warns','volume_high' in codes(command(kg='500.01',reps=100)))
        x=command();e=x['draft']['exercises'][0];e['sets']=[dict(e['sets'][0],id=str(uuid.uuid4())) for _ in range(100)]
        ok('100 sets per exercise allowed',call('preview',str(uuid.uuid4()),x)['outcome']=='preview')
        e['sets'].append(dict(e['sets'][0],id=str(uuid.uuid4())));reject('101 sets rejected',x)
        x=command();e=x['draft']['exercises'][0];e['sets']=[dict(e['sets'][0],id=str(uuid.uuid4())) for _ in range(60)]
        x['draft']['exercises'].append(dict(e,entry_id=str(uuid.uuid4()),sets=[dict(t,id=str(uuid.uuid4())) for t in e['sets']]))
        reject('repeated exercise entries aggregate cap',x)
        x=command();e=x['draft']['exercises'][0];x['draft']['exercises']=[dict(e,entry_id=str(uuid.uuid4()),sets=[]) for _ in range(50)];x['target_status']='draft'
        ok('50 entries allowed',call('preview',str(uuid.uuid4()),x)['outcome']=='preview')
        x['draft']['exercises'].append(dict(e,entry_id=str(uuid.uuid4()),sets=[]));reject('51 entries rejected',x)
        for delta,allowed in [(365,True),(366,False),(-1,False)]:
            x=command();x['draft']['date']=query(f"SELECT (now() AT TIME ZONE 'UTC')::date-({delta})")
            result=call('preview',str(uuid.uuid4()),x);ok('write date boundary '+str(delta),(result['outcome']=='preview')==allowed)
        query("INSERT INTO public.workout_exercises(id,display_name,catalog_version) SELECT 'fixture-'||i,'Fixture '||i,'r1' FROM generate_series(1,6) i; INSERT INTO public.workout_exercise_bases SELECT 'fixture-'||i,'total','Total','externalTotal',ARRAY['bilateral'],false FROM generate_series(1,6) i")
        x=command();base=x['draft']['exercises'][0];x['draft']['exercises']=[]
        for i in range(1,7):
            count=100 if i<=5 else 0
            x['draft']['exercises'].append(dict(base,entry_id=str(uuid.uuid4()),exercise_id='fixture-'+str(i),display_name='Fixture '+str(i),sets=[dict(base['sets'][0],id=str(uuid.uuid4())) for _ in range(count)]))
        ok('500 total sets allowed',call('preview',str(uuid.uuid4()),x)['outcome']=='preview')
        x['draft']['exercises'][-1]['sets']=[dict(base['sets'][0],id=str(uuid.uuid4()))];reject('501 total sets rejected',x)
        x=command();x['draft']['exercises'][0]['sets']*=2;reject('duplicate set IDs rejected',x)
        x=command();x['draft']['exercises']*=2;reject('duplicate entry IDs rejected',x)
        # AC-W1 exact 5 working sets / 2265 kg*rep and load-then-reps PR85x5.
        ac=command();base=ac['draft']['exercises'][0];ac['draft']['exercises']=[]
        for i,rows in [(1,[('80.00',8),('85.00',5),('80.00',10)]),(2,[('40.00',5),('40.00',5)])]:
            ac['draft']['exercises'].append(dict(base,entry_id=str(uuid.uuid4()),exercise_id='fixture-'+str(i),display_name='Fixture '+str(i),sets=[dict(base['sets'][0],id=str(uuid.uuid4()),load=kg,reps=reps) for kg,reps in rows]))
        ak=str(uuid.uuid4());ap=call('preview',ak,ac)['confirmation'];ac_saved=call('execute',ak,ac,ap)
        check('AC-W1 exact volume',f"SELECT sum(load_kg*reps)=2265 AND count(*)=5 FROM public.workout_sets WHERE session_id='{ac['draft']['id']}' AND kind='working' AND performed")
        check('AC-W1 PR85x5',f"SELECT load_kg=85 AND reps=5 FROM public.workout_sets WHERE session_id='{ac['draft']['id']}' ORDER BY load_kg DESC,reps DESC,id ASC LIMIT 1")
        ac_read=json.loads(query(f"BEGIN;SET LOCAL ROLE authenticated;SET LOCAL request.jwt.claim.sub='{a}';SELECT public.read_workout_snapshot(NULL,NULL,NULL,'fixture-1','{uuid.uuid4()}');COMMIT;"))
        ok('stored read keeps whole two-exercise fixture',len(ac_read['sessions'])==1 and len(ac_read['sessions'][0]['draft']['exercises'])==2)
        check('public wrappers invoker',"SELECT bool_and(NOT p.prosecdef) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname IN('preview_workout_session','execute_workout_session','lookup_workout_receipt')")
        check('one definer capability only',"SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='noura_workout_writer' AND p.prosecdef",expected='1')
        retained=json.loads(compact(parallel));retained['expected_version']=3
        retained['draft']['date']=query("SELECT (now() AT TIME ZONE 'UTC')::date-900")
        query(f"UPDATE public.workout_sessions SET workout_date='{retained['draft']['date']}' WHERE id='{retained['draft']['id']}'")
        oldkey=str(uuid.uuid4());oldproof=call('preview',oldkey,retained)['confirmation']
        ok('retained historical date outside365 remains editable',call('execute',oldkey,retained,oldproof)['saved']['version']==4)
        retained['expected_version']=4;retained['draft']['timezone']='Asia/Tokyo';reject('existing session timezone immutable',retained)
        # Row deletion revokes subsequent request despite otherwise valid claims.
        query(f"DELETE FROM auth.sessions WHERE id='{sid}'")
        check('revoked session denied',statement('lookup',key,cmd),state='42501')
        query(f"INSERT INTO auth.sessions(id,user_id) VALUES('{sid}','{a}')")
        query(f"UPDATE auth.sessions SET not_after=now()-interval '1 second' WHERE id='{sid}'")
        check('session deadline enforced despite extant row',statement('lookup',key,cmd),state='42501')
        query(f"UPDATE auth.sessions SET not_after=now()+interval '1 hour' WHERE id='{sid}'")
        ok('unexpired session deadline permits exact receipt',call('lookup',key,cmd)['saved']==first)
        check('Nutrition sentinel unchanged',"SELECT marker FROM public.food_log_entries WHERE id=1",expected='nutrition unchanged')
        check('reapply stops',sql,state='P0001')
        # F1: each deliberately contended call must reach a lock wait while
        # authorized, then fail auth after the deadline (never typed rejection).
        import time
        def await_activity(label,condition):
            until=time.monotonic()+8
            while time.monotonic()<until:
                if query(f"SELECT EXISTS(SELECT 1 FROM pg_stat_activity a WHERE application_name='{label}' AND ({condition}))")=='t':return
                time.sleep(.02)
            raise AssertionError('Expected activity not observed: '+label)
        def deadline_wait(kind):
            query(f"UPDATE auth.sessions SET not_after=NULL WHERE id='{sid}'")
            item=command();itemkey=str(uuid.uuid4())
            if kind=='session':
                originalkey=str(uuid.uuid4());originalproof=call('preview',originalkey,item)['confirmation'];call('execute',originalkey,item,originalproof)
                item['expected_version']=1;item['draft']['title']='Uncommitted edit'
            itemproof=call('preview',itemkey,item)['confirmation']
            blocker='noura-f1-blocker-'+kind;waiter='noura-f1-waiter-'+kind
            lock={'owner':f"SELECT pg_advisory_xact_lock(hashtextextended('noura-workout-owner:{a}',0))",'catalog':"SELECT id FROM public.workout_exercises WHERE id='bench' FOR UPDATE",'session':f"SELECT id FROM public.workout_sessions WHERE id='{item['draft']['id']}' FOR UPDATE"}[kind]
            with ThreadPoolExecutor(max_workers=2) as pool:
                held=pool.submit(query,f"SET application_name='{blocker}';BEGIN;{lock};SELECT pg_sleep(4);COMMIT;")
                await_activity(blocker,"EXISTS(SELECT 1 FROM pg_locks l WHERE l.pid=a.pid AND granted)")
                query(f"UPDATE auth.sessions SET not_after=clock_timestamp()+interval '2 seconds' WHERE id='{sid}'")
                request=pool.submit(query,f"SET application_name='{waiter}';"+statement('execute',itemkey,item,itemproof),state='42501')
                await_activity(waiter,"wait_event_type='Lock'")
                held.result();request.result()
            check('F1 no receipt after '+kind+' wait',f"SELECT NOT EXISTS(SELECT 1 FROM noura_workout_private.workout_mutation_receipts WHERE command_key='{itemkey}')")
            if kind=='session':check('F1 no edit after session wait',f"SELECT version=1 AND title='Session' FROM public.workout_sessions WHERE id='{item['draft']['id']}'")
            else:check('F1 no session after '+kind+' wait',f"SELECT NOT EXISTS(SELECT 1 FROM public.workout_sessions WHERE id='{item['draft']['id']}')")
            query(f"UPDATE auth.sessions SET not_after=NULL WHERE id='{sid}'")
        for kind in ['owner','catalog','session']:deadline_wait(kind)
        # F2: preserve unsupported stored representations; only exact known
        # v1 saved-only and v2 saved+digest are allowed to leave the database.
        format_cases=[]
        def receipt_case(name,version='noura-workout-v1',mutation=None,row_version=None,foreign=False,absent=False):
            body=json.loads(compact(cmd));body['contract_version']=version
            snapshot=json.loads(compact(first))
            if version=='noura-workout-v1':
                for ex_item in body['draft']['exercises']:ex_item.pop('catalog_version')
                for ex_item in snapshot['draft']['exercises']:ex_item.pop('catalog_version')
            stored={'saved':json.loads(compact(snapshot))}
            if version=='noura-workout-v2':stored['confirmation_sha256']='a'*64
            if mutation:mutation(stored)
            receiptkey=str(uuid.uuid4());stored_owner=b if foreign else a
            if not absent:
                query(f"INSERT INTO noura_workout_private.workout_mutation_receipts(owner_id,command_key,operation,contract_version,canonical_envelope,original_response) VALUES('{stored_owner}','{receiptkey}','save_session','{row_version or version}',{literal(compact(body))},{literal(compact(stored))}::jsonb)")
            before_hash=query(f"SELECT md5(row_to_json(r)::text) FROM noura_workout_private.workout_mutation_receipts r WHERE owner_id='{stored_owner}' AND command_key='{receiptkey}'")
            supported=name in ['known-v1','known-v2']
            if supported or foreign or absent:
                wire=call('lookup',receiptkey,body);sqlstate=None
                ok('F2 '+name+' outcome',wire['outcome']==('applied' if supported else 'absent'))
                if supported:ok('F2 '+name+' explicit format',wire['receipt_contract_version']==version and wire['receipt_format']==('noura-workout-receipt-v1' if version=='noura-workout-v1' else 'noura-workout-receipt-v2'))
            else:
                check('F2 '+name+' fails closed',statement('lookup',receiptkey,body),state='42501');wire=None;sqlstate='42501'
            after_hash=query(f"SELECT md5(row_to_json(r)::text) FROM noura_workout_private.workout_mutation_receipts r WHERE owner_id='{stored_owner}' AND command_key='{receiptkey}'")
            ok('F2 '+name+' receipt unchanged',before_hash==after_hash)
            format_cases.append(dict(name=name,key=receiptkey,command=body,expected_saved=snapshot,wire=wire,sqlstate=sqlstate,clear_expected=supported))
        receipt_case('known-v1')
        receipt_case('known-v2',version='noura-workout-v2')
        receipt_case('unknown-v1-root',mutation=lambda x:x.update(receipt_format='unknown-future-v99'))
        receipt_case('unknown-v2-root',version='noura-workout-v2',mutation=lambda x:x.update(receipt_format='unknown-future-v99'))
        receipt_case('contract-mismatch',version='noura-workout-v2',row_version='noura-workout-v1')
        receipt_case('unknown-saved-field',mutation=lambda x:x['saved'].update(receipt_format='unknown-future-v99'))
        receipt_case('unknown-draft-field',mutation=lambda x:x['saved']['draft'].update(future_unit='unknown'))
        receipt_case('unknown-entry-field',mutation=lambda x:x['saved']['draft']['exercises'][0].update(future_unit='unknown'))
        receipt_case('unknown-set-field',mutation=lambda x:x['saved']['draft']['exercises'][0]['sets'][0].update(future_unit='unknown'))
        receipt_case('bad-digest',version='noura-workout-v2',mutation=lambda x:x.update(confirmation_sha256='bad'))
        receipt_case('malformed-saved',mutation=lambda x:x.update(saved=None))
        receipt_case('foreign',foreign=True)
        receipt_case('absent',absent=True)
        (run/'receipt-format-fixtures.json').write_text(json.dumps(format_cases,ensure_ascii=False),encoding='utf8')
        (run/'dart-wire-fixture.json').write_text(json.dumps({'command':cmd,'preview':p,'saved':saved,'ac_read':ac_read},ensure_ascii=False),encoding='utf8')
        print(f'PASS: {len(checks)} PostgreSQL writer checks',flush=True)
    finally:
        # Also clean up a server whose start returned an uncertain outcome.
        owned_server_present = started or (data / 'postmaster.pid').exists()
        stop = tool('pg_ctl', '-D', str(data), '-m', 'fast', '-w', 'stop') if owned_server_present else None
        result = dict(status='PASS' if len(checks) > 0 and stop and stop.returncode == 0 and
                      not __import__('sys').exc_info()[0] else 'FAIL',
                      recorded_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),
                      postgres_version=version.stdout.strip(), port=port, listen='127.0.0.1',
                      proposal_sha256=proposal_hash,
                      checks=checks, server_stopped=bool(stop and stop.returncode == 0),
                      real_supabase_auth=False, remote_access=False, synthetic_fixtures_only=True,
                      retained_cluster=str(run))
        (run / 'result.json').write_text(json.dumps(result, indent=2), encoding='utf-8')
        print('Result:', run / 'result.json', flush=True)
        if started:
            assert stop.returncode == 0, stop.stdout + stop.stderr


if __name__ == '__main__':
    main()
