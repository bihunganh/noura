-- A only, via the closed Food binding. Return no user identifiers or measurement values.
begin read only;
set local search_path=pg_catalog;
set local statement_timeout='5s';
set local lock_timeout='1s';
with a as (
  select actor from noura_m5.food_pilot
  where ends<=clock_timestamp()
    and encode(sha256(convert_to('noura-m5-food-v1/' || actor::text,'UTF8')),'hex')='__NOURA_FOOD_A_SHA256__'
), metrics as (
  select m.deleted_at is null as active
  from noura_progress_private.daily_metrics m join a on m.owner_id=a.actor
  where m.metric_date=date '2026-12-13'
), saved as (
  select s.id,s.owner_id,s.workout_date,s.version,
    count(*) over (partition by s.workout_date) as day_count
  from public.workout_sessions s join a on s.owner_id=a.actor
  where s.status='completed' and s.workout_date =date '2026-12-06'
), candidate as (
  select s.workout_date,s.version,e.position,e.side,e.load_mode_snapshot,x.display_name,
         s.day_count=1 as unique_day
  from saved s join public.workout_session_exercises e on e.session_id=s.id and e.owner_id=s.owner_id
  join public.workout_exercises x on x.id=e.exercise_id and not x.retired and x.display_name=e.display_name_snapshot
  join public.workout_exercise_bases b on b.exercise_id=e.exercise_id and b.id=e.basis_id
  where not b.retired and b.load_mode=e.load_mode_snapshot and e.side=any(b.allowed_sides)
    and (select count(*) from public.workout_sets z
         where z.owner_id=s.owner_id and z.session_id=s.id and z.entry_id=e.id)<100
  order by s.workout_date desc,s.id,e.position
  limit 1
)
select current_setting('transaction_read_only')='on' as read_only,
 (select count(*)=1 from a) as owner_match,
 (select count(*)=1 and bool_and(f.starts='2026-12-13T17:50:00Z'::timestamptz and f.issued=2 and f.preview_cap=2)
   from noura_m5.food_pilot f join a on a.actor=f.actor) as food_closed,
 (select count(*)=2 and count(*) filter(where applied)=1 and count(*) filter(where closed)=1
   from noura_m5.food_previews t join a on a.actor=t.actor) as two_tickets,
 (select count(*)=1 and bool_and(ends<=clock_timestamp() and starts='2026-12-14T02:49:00Z'::timestamptz
    and used=4 and total_cap=4 and account_cap=4 and minute_cap=1) from noura_m5_budget.pilot) as ai_closed,
 (select count(*)=1 and bool_and(used=4 and actor in (select actor from a)) from noura_m5_budget.participant) as counters_match,
 (select count(*)=1 and bool_and(reserved_at<=clock_timestamp()-interval '60 seconds')
    from noura_m5_budget.minute_slot) as minute_ready,
 not has_function_privilege('authenticated','public.m5_assistant_admit_v2(boolean)','EXECUTE')
 and not has_function_privilege('authenticated','noura_m5_budget.m5_assistant_admit_v2(boolean)','EXECUTE')
 and not has_schema_privilege('authenticated','noura_m5_budget','USAGE') as quota_revoked,
 not exists(select from metrics) as weight_free,
 not exists(select from noura_progress_private.mutation_receipts m join a on a.actor=m.owner_id
     where m.operation like 'metric_%' and m.result_snapshot#>>'{saved,date}'='2026-12-13') as weight_no_receipt,
 (select count(*)=1 from candidate where unique_day and version=2 and position=0 and side='bilateral'
    and load_mode_snapshot='externalTotal' and display_name='Đẩy ngực với thanh đòn') as workout_ready,
 (select count(*)=2 and count(*) filter(where z.performed and z.kind='working')=2
    from public.workout_sets z join saved s on s.owner_id=z.owner_id and s.id=z.session_id) as two_sets,
 (select count(*)=1 from public.catalog_foods where catalog_key='starter-v1-c26' and source_reference='fdc:1105314'
    and review_status='published' and published_at is not null and retired_at is null and calories_per_100g=97) as banana_ok,
 not exists(select from public.food_log_entries e join a on e.user_id=a.actor
    where e.diary_date='2026-12-14' and e.meal_kind='meal' and e.meal_number=3) as meal_three_free,
 (select count(*)=1 from public.food_log_entries e join a on e.user_id=a.actor where e.diary_date='2026-12-14'
    and e.meal_kind='meal' and e.meal_number=2 and e.source_reference_snapshot='fdc:169757'
    and e.quantity_grams=150 and e.calories_snapshot=195) as original_rice;
rollback;
