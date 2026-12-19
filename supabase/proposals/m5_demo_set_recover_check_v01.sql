-- One owner, one approved fixture. No actual owner IDs or receipt payloads returned.
begin read only;
set local search_path=pg_catalog;
set local statement_timeout='5s';
set local lock_timeout='1s';
with a as (
  select actor from noura_m5.food_pilot
  where starts=timestamptz '__NOURA_START_UTC__' and ends=starts+interval '24 hours' and preview_cap=14 and ends>clock_timestamp()
    and encode(sha256(convert_to('noura-m5-food-v1/' || actor::text,'UTF8')),'hex')='__NOURA_FOOD_A_SHA256__'
), s as (
  select s.* from public.workout_sessions s join a on a.actor=s.owner_id
  where s.workout_date=date '2026-12-06' and s.status='completed'
), e as (
  select e.* from public.workout_session_exercises e join s on s.id=e.session_id and s.owner_id=e.owner_id
), target as (
  select e.* from e where e.position=0 and e.side='bilateral' and e.load_mode_snapshot='externalTotal'
    and e.display_name_snapshot='Đẩy ngực với thanh đòn'
), z as (
  select t.* from public.workout_sets t join s on t.session_id=s.id and t.owner_id=s.owner_id
), last_set as (
  select z.* from z join target e on z.entry_id=e.id order by z.position desc limit 1
), r as (
  select r.original_response->'saved' as saved, r.original_response->>'confirmation_sha256' as proof
  from noura_workout_private.workout_mutation_receipts r join s on s.owner_id=r.owner_id
    and r.original_response#>>'{saved,draft,id}'=s.id::text
  where r.operation='save_session'
), recent as (
 select p.owner_id,p.command_key,p.issued_at,p.expires_at,
   p.canonical_envelope::jsonb as body
 from noura_workout_private.workout_previews p join a on p.owner_id=a.actor
 where p.issued_at>=timestamptz '2026-12-14 10:51:38+07'
), chosen as (
 select n.* from recent n join s on n.body#>>'{draft,id}'=s.id::text
 join target e on e.entry_id::text=n.body#>>'{draft,exercises,0,entry_id}'
 where n.issued_at<timestamptz '2026-12-14 10:51:56+07'
   and n.expires_at<=clock_timestamp() and n.expires_at<=n.issued_at+interval '5 minutes'
   and n.body->>'contract_version'='noura-workout-v2'
   and n.body->>'expected_version'='2' and n.body->>'target_status'='completed'
   and n.body#>>'{draft,exercises,0,side}'='bilateral'
   and n.body#>>'{draft,exercises,0,mode}'='externalTotal'
   and jsonb_array_length(n.body#>'{draft,exercises,0,sets}')=3
   and n.body#>>'{draft,exercises,0,sets,-1,kind}'='working'
   and n.body#>>'{draft,exercises,0,sets,-1,performed}'='true'
   and (n.body#>>'{draft,exercises,0,sets,-1,load}')::numeric=20
   and n.body#>>'{draft,exercises,0,sets,-1,reps}'='6'
)
select (select count(*)=1 from recent) as one_recent,
  (select count(*)=1 from chosen) as exact_expired,
  not exists(select from noura_workout_private.workout_previews p join a on p.owner_id=a.actor
      where p.expires_at>clock_timestamp()) as no_active,
  (select count(*) from chosen c join noura_workout_private.workout_mutation_receipts r
      on r.owner_id=c.owner_id and r.command_key=c.command_key) as matching_receipts,
  current_setting('transaction_read_only')='on' as read_only,
  (select count(*)=1 from a) as owner_match,
  (select count(*)=1 from s) as one_session,
  (select count(*)=1 from target) as one_exercise,
  (select max(version) from s) as version,
  (select count(*) from z) as set_count,
  (select count(*) from z where kind='working' and performed) as work_count,
  (select count(*) from r) as receipts,
  (select count(*) from r where saved->>'version'='3') as v3_receipts,
  exists(select from last_set where kind='working' and performed and load_kg=20 and reps=6) as exact_last,
  exists(select from r join s on r.saved->>'owner_id'=s.owner_id::text
      join last_set z on z.session_id=s.id
    where r.saved->>'version'='3' and r.saved->>'status'='completed'
      and r.saved#>>'{draft,exercises,0,entry_id}'=z.entry_id::text
      and r.saved#>>'{draft,exercises,0,sets,-1,id}'=z.id::text
      and r.proof ~ '^[0-9a-f]{64}$') as bound_v3,
  (select encode(sha256(convert_to(jsonb_build_array(
     s.id,s.title,s.status,s.timezone_iana,s.workout_date,
     (select jsonb_agg(to_jsonb(e) order by e.position) from e),
     (select jsonb_agg(to_jsonb(z) order by z.entry_id,z.position) from z
        where s.version=2 or z.id is distinct from (select id from last_set))
  )::text,'UTF8')),'hex') from s) as unchanged_digest;
rollback;
