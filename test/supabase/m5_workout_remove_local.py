"""Synthetic deletion fixture. The create path is shared with run_workout_writer_postgres."""
import uuid
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from progress_api_postgres_harness import ProgressPostgres, BIN, ROOT


def main():
    root=Path(__file__).resolve().parents[2]
    run=ROOT/('m5-w1-7015-'+uuid.uuid4().hex)
    print(run.name,flush=True)
    with ProgressPostgres(BIN,run) as db:
        query=db.query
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
        for file in ['20261202000100_workout_foundation.sql','20261204000100_workout_timezone_preference.sql','20261204000200_workout_calendar.sql','20261204000300_workout_reads.sql']:
            query((root/'supabase/proposals'/file).read_text(encoding='utf-8-sig'))
        a='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';b='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';c='cccccccc-cccc-4ccc-8ccc-cccccccccccc'
        sid='11111111-1111-4111-8111-111111111111';bsid='22222222-2222-4222-8222-222222222222';csid='33333333-3333-4333-8333-333333333333'
        query(f"INSERT INTO public.profiles VALUES('{a}',now(),'Noura A'),('{b}',now(),'Noura B'),('{c}',NULL,'Incomplete'); INSERT INTO auth.sessions(id,user_id) VALUES('{sid}','{a}'),('{bsid}','{b}'),('{csid}','{c}');")
        query("""INSERT INTO public.workout_exercises(id,display_name,catalog_version) VALUES('bench','Bench','r1'),('pushup','Pushup','r1');
          INSERT INTO public.workout_exercise_bases VALUES('bench','total','Total','externalTotal',ARRAY['bilateral'],false),('pushup','floor','Floor','repsOnly',ARRAY['bilateral'],false);""")
        query((root/'supabase/proposals/20261204000400_workout_writer.sql').read_text(encoding='utf-8-sig'))
        query((root/'supabase/proposals/m5_workout_remove_local_v01.sql').read_text(encoding='utf-8'))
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
        def new_workout():
            request=command()
            key=str(uuid.uuid4())
            proof=call('preview',key,request)['confirmation']
            assert call('execute',key,request,proof)['outcome']=='applied'
            return request['draft']['id'],request,key,proof
        wid,original,create_key,create_proof=new_workout()
        other_wid,_,_,_=new_workout()
        def remove(mode,key,proof=None,target=wid,version=1,owner=a,session=sid,role='authenticated',state=None):
            claims=compact(dict(sub=owner,session_id=session))
            arg="null" if not proof else "'"+str(uuid.UUID(proof))+"'"
            line=f"""begin; set local role {role};set local request.jwt.claim.sub='{owner}';
              set local request.jwt.claims={literal(claims)};
              select noura_workout_writer.remove_session_v1('{mode}','{key}','{target}',{version},{arg});commit;"""
            res=db.query(line,state=state)
            return 'denied' if state else json.loads(res)
        def rows():
            return query(f"""select (select count(*) from public.workout_sessions where id='{wid}'),
               (select count(*) from public.workout_session_exercises where session_id='{wid}'),
               (select count(*) from public.workout_sets where session_id='{wid}'),
               (select count(*) from noura_workout_private.removal_tickets where removed_at is not null)""")
        def k():return str(uuid.uuid4())
        no={'status':'unavailable'}
        ok=db.check
        ok('two completed sessions',query("select count(*) from public.workout_sessions")=='2')
        ok('anonymous denied',remove('preview',k(),role='anon',state='42501')=='denied')
        ok('private ticket store',query("select not has_table_privilege('authenticated','noura_workout_private.removal_tickets','SELECT,INSERT,UPDATE,DELETE')")=='t')
        ok('unavailable to B',remove('preview',k(),owner=b,session=bsid)==no)
        ok('same shape absent',remove('preview',k(),target=k())==no)
        ok('wrong version',remove('preview',k(),version=2)==no)
        ok('cannot confirm without preview',remove('confirm',k(),k())==no)
        cancel_key=k()
        prev=remove('preview',cancel_key)
        ok('preview only',prev['sets']==1 and rows()=='1|1|1|0')
        ok('preview scoped',prev['session']==wid and prev['version']==1 and prev['date']==today)
        ok('cancel',remove('cancel',cancel_key,prev['proof'])['status']=='cancelled')
        ok('cancelled confirm closed',remove('confirm',cancel_key,prev['proof'])['status']=='closed' and rows()=='1|1|1|0')
        stale_key=k()
        stale=remove('preview',stale_key,target=other_wid)
        query(f"update public.workout_sessions set version=version+1 where id='{other_wid}'")
        ok('changed after preview',remove('confirm',stale_key,stale['proof'],target=other_wid)==no)
        old=k()
        proof=remove('preview',old)['proof']
        query(f"update noura_workout_private.removal_tickets set expires_at=now()-interval '5 seconds' where command_key='{old}'")
        ok('expired preview',remove('confirm',old,proof)['status']=='closed')
        key=k()
        pr=remove('preview',key)
        ok('stable preview',remove('preview',key)==pr)
        ok('same key other session',remove('preview',key,target=other_wid,version=2)==no)
        ok('second user cannot confirm',remove('confirm',key,pr['proof'],owner=b,session=bsid)==no)
        ok('wrong proof',remove('confirm',key,k())==no)
        ok('pre-commit lookup',remove('lookup',key)['status']=='pending')
        ok('no changes before confirmation',rows()=='1|1|1|0')
        with ThreadPoolExecutor(2) as pool:
            both=list(pool.map(lambda _:remove('confirm',key,pr['proof']), range(2)))
        ok('two concurrent confirmations one commit',sorted(x['replayed'] for x in both)==[False,True])
        ok('exact receipt',both[0]['at']==both[1]['at'] and both[0]['session']==wid)
        ok('deleted children and one receipt',rows()=='0|0|0|1')
        ok('lost response lookup',remove('lookup',key)==next(x for x in both if x['replayed']))
        ok('no receipt to B',remove('lookup',key,owner=b,session=bsid)==no)
        ok('other session preserved',query(f"select count(*) from public.workout_sessions where id='{other_wid}' and version=2")=='1')
        ok('old receipt replay historical only',call('execute',create_key,original,create_proof)['outcome']=='applied' and rows()=='0|0|0|1')
        db.query(f"""insert into public.workout_sessions (id,owner_id,workout_date,timezone_iana,status)
                     values('{wid}','{a}',current_date,'UTC','completed')""",state='WQ002')
        ok('removed ID remains retired',rows()=='0|0|0|1')
        query(f"delete from auth.sessions where id='{sid}'")
        ok('revoked login cannot read receipt',remove('lookup',key,state='42501')=='denied')
        print(len(db.checks),'isolated checks complete',flush=True)


if __name__=='__main__':
    main()
