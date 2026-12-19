from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import json,sys,uuid
from progress_api_postgres_harness import ProgressPostgres, BIN, ROOT
from m5_continuous_local import fixtures
root=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(root/'tool/m5_receipt_lab'))
from run_local import setup,KEY


def main():
    run=ROOT/('m5-w1-7015-'+uuid.uuid4().hex)
    print(run.name,flush=True)
    with ProgressPostgres(BIN,run) as db:
        query=db.query
        meta=setup(db)
        a=sid=fixtures["A"]
        b=bsid=fixtures["B"]
        def food(op,proof="null"):
            return json.loads(query(f"""set role authenticated;set fixture.actor='{a}';set fixture.sid='{sid}';
                select public.m5_food_action_v1('{op}','{KEY}','{meta['food']}','{meta['day']}',150,'2',{proof},420);"""))
        t=food("preview")
        item=food("confirm","'"+t['challenge']+"'")['resource_id']
        sql=fixtures['WRITER'].read_text(encoding='utf8')
        n=sql.index('create function public.delete_food_log_entry(')
        query(sql[n:sql.index('$function$;',n)+len('$function$;')])
        query("""alter table public.profiles enable row level security;
            grant usage on schema public to anon,authenticated;
            grant select on public.profiles to authenticated;
            create policy profile_owner on public.profiles for select to authenticated using(id=auth.uid());""")
        for file in ['20261202000100_workout_foundation.sql','20261204000100_workout_timezone_preference.sql','20261204000200_workout_calendar.sql','20261204000300_workout_reads.sql']:
            query((root/'supabase/proposals'/file).read_text(encoding='utf-8-sig'))
        query("""INSERT INTO public.workout_exercises(id,display_name,catalog_version) VALUES('bench','Bench','r1'),('pushup','Pushup','r1');
          INSERT INTO public.workout_exercise_bases VALUES('bench','total','Total','externalTotal',ARRAY['bilateral'],false),('pushup','floor','Floor','repsOnly',ARRAY['bilateral'],false);""")
        query((root/'supabase/proposals/20261204000400_workout_writer.sql').read_text(encoding='utf-8-sig'))
        query('begin;'+(root/'supabase/migrations/20261214181500_m5_remove.sql').read_text(encoding='utf8')+'commit;')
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
            return f"BEGIN;SET LOCAL ROLE {role};SET LOCAL fixture.actor='{owner}';SET LOCAL fixture.sid='{session}';SET LOCAL request.jwt.claim.sub={literal(owner)};SET LOCAL request.jwt.claims={literal(claims)};SELECT public.{rpc}({args});COMMIT;"
        def call(action,key,env,proof=None,**kw):return json.loads(query(statement(action,key,env,proof,**kw)))
        def new_workout():
            request=command()
            key=str(uuid.uuid4())
            proof=call('preview',key,request)['confirmation']
            assert call('execute',key,request,proof)['outcome']=='applied'
            return request['draft']['id'],request,key,proof
        wid,original,create_key,create_proof=new_workout()
        other_wid,_,_,_=new_workout()
        def remove(mode,key,proof=None,target=wid,version=1,owner=a,session=sid,role='authenticated',state=None,kind='workout'):
            claims=compact(dict(sub=owner,session_id=session))
            arg="null" if not proof else "'"+str(uuid.UUID(proof))+"'"
            line=f"""begin; set local role {role};set local fixture.actor='{owner}';set local fixture.sid='{session}';set local request.jwt.claim.sub='{owner}';
              set local request.jwt.claims={literal(claims)};
              select public.m5_remove_record_v1('{kind}','{mode}','{key}','{target}',{version},{arg});commit;"""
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
        fkey=k()
        pr=remove('preview',fkey,target=item,version=0,kind='food')
        ok('food correct preview',pr['grams']==150 and pr['version']==1 and pr['meal']==2)
        ok('food unavailable to B',remove('preview',k(),target=item,version=0,kind='food',owner=b,session=bsid)==no)
        ok('food cannot use workout proof',remove('confirm',fkey,prev['proof'],target=item,kind='food')==no)
        ok('kind mismatch',remove('confirm',fkey,pr['proof'],target=item,kind='workout')==no)
        ok('new login cannot confirm',remove('confirm',fkey,pr['proof'],target=item,kind='food',session=fixtures['ALT'])==no)
        with ThreadPoolExecutor(2) as pool:
            rr=list(pool.map(lambda _:remove('confirm',fkey,pr['proof'],target=item,kind='food'),range(2)))
        ok('diary double confirmation',sorted(z['replayed'] for z in rr)==[False,True])
        ok('diary removed',query('select count(*) from public.food_log_entries')=='0')
        ok('one diary receipt',query("select count(*) from public.food_mutation_receipts where operation='delete_food_log_entry'")=='1')
        query('update noura_workout_private.removal_members set enabled=false')
        ok('can recover after stop',remove('lookup',fkey,target=item,kind='food',session=fixtures['ALT'])['status']=='removed')
        ok('cannot create after stop',remove('preview',k(),target=other_wid,version=0)==no)
        query(f"delete from auth.sessions where id='{sid}'")
        ok('revoked login cannot read receipt',remove('lookup',key,state='42501')=='denied')
        print(len(db.checks),'isolated checks complete',flush=True)


if __name__=='__main__':
    main()
