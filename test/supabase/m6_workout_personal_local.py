"""Local PG17 on loopback only, fabricated M2 sessions and owners."""
import json
import uuid
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
from pathlib import Path
from progress_api_postgres_harness import ProgressPostgres, BIN, ROOT

repo = Path(__file__).resolve().parents[2]
source = json.loads((repo / 'data/workout_m6/workout_70.json').read_text(encoding='utf8'))
catalog = {row['exercise_id']: row for row in source['items']}


def sql(file):
    return (repo / 'supabase/proposals' / (file + '.sql')).read_text(encoding='utf-8-sig')


def uid():
    return str(uuid.uuid4())


def compact(record):
    return json.dumps(record, ensure_ascii=False, separators=(',', ':'))


def main():
    # Harness restricts temporary cluster paths to the original M5 pattern.
    with ProgressPostgres(BIN, ROOT / ('m5-w1-7015-' + uuid.uuid4().hex)) as db:
        query, ok, lit = db.query, db.check, db.literal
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
          CREATE POLICY profile_owner ON public.profiles FOR SELECT TO authenticated USING(id=auth.uid());""")
        for file in ('20261202000100_workout_foundation','20261204000100_workout_timezone_preference',
                     '20261204000200_workout_calendar','20261204000300_workout_reads','20261204000400_workout_writer'):
            query(sql(file))
        signatures = {
            'owner()': '84955afbdb3983b4148eeae3528e3ba0',
            'dispatch(text,uuid,text,jsonb,uuid)': 'ce60e3ed9927756b1275bb9cc6ebcf43',
            'validate(uuid,jsonb)': 'be57f5b7a9d8c2ff3b50ee850d93110c',
        }
        for signature, expected in signatures.items():
            raw, windows = query(f"""SELECT md5(prosrc),
               md5(replace(replace(prosrc,chr(13)||chr(10),chr(10)),chr(10),chr(13)||chr(10)))
               FROM pg_proc WHERE oid='noura_workout_writer.{signature}'::regprocedure""").split('|')
            print(signature, raw, windows, flush=True)
            ok(f'{signature} PG raw={raw} CRLF={windows}', windows == expected)
        a,b,c = uid(),uid(),uid()
        sessions = {owner:uid() for owner in (a,b,c)}
        for owner, sid in sessions.items():
            query(f"""INSERT INTO public.profiles VALUES('{owner}',{"NULL" if owner == c else "now()"},'Demo');
                      INSERT INTO auth.sessions(id,user_id) VALUES('{sid}','{owner}');""")
        for row in catalog.values():
            if row["catalog_version"] == source["version"]:
                continue
            r = source['bases'][row['basis']]
            query(f"""INSERT INTO public.workout_exercises(id,display_name,catalog_version)
                VALUES('{row["exercise_id"]}',{lit(row["display_name"])},'{row["catalog_version"]}');
                INSERT INTO public.workout_exercise_bases VALUES('{row["exercise_id"]}','{r["basis_id"]}',
                  {lit(r["basis_label"])},'{r["load_mode"]}',ARRAY{r["allowed_sides"]},false);""")
        query(sql('m6_8007_workout_catalog'))
        proposal = sql('m6_8016_workout_personal')
        rollback = sql('m6_8016_workout_rollback_empty')
        query(proposal)
        query(rollback)
        ok('empty rollback restores original validator',query("SELECT to_regprocedure('noura_workout_writer.validate(uuid,jsonb)') IS NOT NULL")=='t')
        query(proposal)

        def as_user(owner, stmt, state=None):
            claims = compact(dict(sub=owner,session_id=sessions[owner]))
            return query(f"""BEGIN; SET LOCAL ROLE authenticated;
                SET LOCAL request.jwt.claim.sub='{owner}';SET LOCAL request.jwt.claims={lit(claims)};
                SELECT {stmt};COMMIT;""", state=state)

        create = "public.m6_create_workout_exercise('Bài riêng','Ngực','barbell-total-kg-v1')"
        ok('requires complete profile',as_user(c,create,state='42501')=='42501')
        ok('no anonymous create',query('SET ROLE anon; SELECT '+create,state='42501')=='42501')
        with ThreadPoolExecutor(2) as pool:
            own,duplicate = pool.map(lambda _: as_user(a,create),range(2))
        ok('same name concurrent retry',own==duplicate and own.startswith('noura-personal-'))
        other = as_user(b,create)
        ok('same label different owners',other!=own)
        ok('changed basis refused',as_user(a,create.replace('barbell-total-kg-v1','bodyweight-reps-v1'),state='22023')=='22023')
        for who,key in ((a,own),(b,other),(a,own)):
            ok('catalog restored for same owner',as_user(who,"count(*),max(id) FILTER (WHERE personal_owner IS NOT NULL) FROM public.workout_exercises")==f'71|{key}')
            ok('basis scoped',as_user(who,"count(*),max(exercise_id) FILTER (WHERE exercise_id LIKE 'noura-personal-%') FROM public.workout_exercise_bases")==f'71|{key}')
            ok('joined catalog scoped',as_user(who,"count(*),max(e.id) FILTER (WHERE personal_owner IS NOT NULL) FROM public.workout_exercise_bases b JOIN public.workout_exercises e ON b.exercise_id=e.id")==f'71|{key}')
        catalog[own] = dict(exercise_id=own,display_name='Bài riêng',catalog_version='noura-personal-v1.Ngực',basis='bar')
        catalog[other] = dict(catalog[own],exercise_id=other)
        today = query("SELECT (now() AT TIME ZONE 'UTC')::date")

        def command(title, exercises):
            entries = []
            for code,kg,reps,*sides in exercises:
                ex = catalog[code if code in catalog else 'noura-ex-'+code+'-v1']
                basis = source['bases'][ex['basis']]
                entries.append(dict(entry_id=uid(),exercise_id=ex['exercise_id'],display_name=ex['display_name'],
                       basis_id=basis['basis_id'],side=sides[0] if sides else 'bilateral',mode=basis['load_mode'],
                       catalog_version=ex['catalog_version'],sets=[dict(id=uid(),kind='working',performed=True,
                       load=f'{kg}.00' if kg else None,reps=reps)]))
            return dict(contract_version='noura-workout-v2',expected_version=0,target_status='completed',
                        draft=dict(id=uid(),date=today,timezone='UTC',title=title,exercises=entries))

        def invoke(who,action,key,cmd,proof=None):
            rpc = {'preview':'preview_workout_session','execute':'execute_workout_session','lookup':'lookup_workout_receipt'}[action]
            args = f"'{key}',{lit(compact(cmd))},"+(lit(compact(proof))+"::jsonb," if proof else '')+f"'{uid()}'"
            return json.loads(as_user(who,f"public.{rpc}({args})"))

        def read(who,key=None):
            arg = lit(key) if key else 'NULL'
            return json.loads(as_user(who,f"public.read_workout_snapshot({arg},NULL,NULL,NULL,'{uid()}')"))['sessions']

        def save(who,cmd):
            key = uid()
            proof = invoke(who,'preview',key,cmd)['confirmation']
            ok('applied once',invoke(who,'execute',key,cmd,proof)['outcome']=='applied')
            receipt = invoke(who,'lookup',key,cmd)
            ok('receipt resolved',receipt['outcome']=='applied')
            snapshot = read(who,cmd['draft']['id'])
            ok(cmd['draft']['title']+' reopened',len(snapshot)==1 and snapshot[0]['draft']==cmd['draft'])

        for title,rows in [
            ('Push',[('bench-barbell',40,8),('lateral-raise',10,12),('triceps-pushdown',15,10),('pushup-reps',None,12)]),
            ('Pull',[('lat-pulldown',35,10),('row-dumbbell',15,8,'left'),('row-dumbbell',15,7,'right'),('dumbbell-curl',10,10,'left')]),
            ('Legs',[('squat-barbell',50,8),('romanian-deadlift',40,8),('leg-extension',25,10),('calf-raise',None,15)])]:
            save(a,command(title,rows))
        history = read(a)
        sets = [s for row in history for ex in row['draft']['exercises'] for s in ex['sets'] if s['performed'] and s['kind']=='working']
        ok('3 sessions 12 working sets 2 reps-only 2235 kg reps',len(history)==3 and len(sets)==12 and
           sum(s['load'] is None for s in sets)==2 and sum(Decimal(s['load'] or 0)*s['reps'] for s in sets)==2235)
        private = command('Private',[(own,10,10)])
        denied = invoke(b,'preview',uid(),private)
        ok('cross-owner preview rejected',denied['outcome']=='rejected' and denied['known_not_applied'])
        proof = invoke(a,'preview',uid(),private)['confirmation']
        denied = invoke(b,'execute',uid(),private,proof)
        ok('cross-owner save rejected',denied['outcome']=='rejected' and denied['known_not_applied'])
        save(a,private)
        ok('A history hidden from B',not read(b,private['draft']['id']) and not read(b))
        save(b,command('B',[(other,15,10)]))
        ok('A sees own history after switching back',len(read(a))==4)
        ok('cannot rollback with personal rows',query(rollback,state='P0001')=='P0001')
        query(sql('m6_8016_workout_stop'))
        ok('paused creations',as_user(a,create,state='42501')=='42501')
        ok('history preserved on stop',len(read(a))==4)
        ok('direct exercise restriction retained',query(f"DELETE FROM public.workout_exercises WHERE id='{own}'",state='23503')=='23503')
        query(f"DELETE FROM public.profiles WHERE id='{a}'")
        for table,field in [('workout_exercises','personal_owner'),('workout_sessions','owner_id'),
                            ('workout_session_exercises','owner_id'),('workout_sets','owner_id'),
                            ('noura_workout_private.workout_mutation_receipts','owner_id'),
                            ('noura_workout_private.workout_previews','owner_id')]:
            ok('A cleared '+table,query(f"SELECT count(*) FROM {table} WHERE {field}='{a}'")=='0')
        ok('shared catalog and B retained',query("SELECT count(*) FROM public.workout_exercise_bases")=='71' and len(read(b))==1)
        query(f"DELETE FROM public.profiles WHERE id IN ('{b}','{c}')")
        ok('70 shared exercises and rules left',query("SELECT count(*) FROM public.workout_exercises e JOIN public.workout_exercise_bases b ON e.id=b.exercise_id")=='70')
    print(f'{len(db.checks)} local PG checks passed. Cluster stopped. Receipt: {db.run / "result.json"}')


if __name__ == '__main__':
    main()
