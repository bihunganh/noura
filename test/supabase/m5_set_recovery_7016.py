"""Synthetic PG only. Reuse setup from m5_remove_7016 and discard one workout response."""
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
        wid,original,_,_=new_workout()
        update=json.loads(compact(original))
        update["expected_version"]=1
        entry=update["draft"]["exercises"][0]
        entry["sets"].append(dict(id=str(uuid.uuid4()),kind="working",
                                  performed=True,load="20.00",reps=6))
        key=str(uuid.uuid4())
        ok=db.check

        def counts():
            return query(f"""select version,
              (select count(*) from public.workout_sets where session_id='{wid}'),
              (select count(*) from public.workout_sets where session_id='{wid}'
               and load_kg=20 and reps=6),
              (select count(*) from noura_workout_private.workout_mutation_receipts)
              from public.workout_sessions where id='{wid}'""")

        ok("initial single set and create receipt",counts()=="1|1|0|1")
        proof=call('preview',key,update)['confirmation']
        ok("preview does not save a set",counts()=="1|1|0|1")
        ok("no receipt before commit",call('lookup',key,update)['outcome']=='absent')
        # Deliberately discard the application result. Each query invokes a new psql.
        query(statement('execute',key,update,proof))
        ok("independent observer finds exactly one new set and receipt",counts()=="2|2|1|2")
        ok("B has no receipt for A",call('lookup',key,update,owner=b,session=bsid)['outcome']=='absent')
        result=call('lookup',key,update)
        ok("A recovered receipt after lost response",result['outcome']=='applied' and result['replayed'])
        with ThreadPoolExecutor(max_workers=2) as workers:
            retries=list(workers.map(lambda _:call('execute',key,update,proof),range(2)))
        ok("both late retries return original saved state",
           all(x['replayed'] and x['saved']==result['saved'] for x in retries))
        ok("retry preserves count version and values",counts()=="2|2|1|2")
        ok("lookup stable",call('lookup',key,update)['saved']==result['saved'])


if __name__=='__main__':
    main()
