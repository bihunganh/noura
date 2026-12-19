-- One owner, one approved fixture. No actual owner IDs or receipt payloads returned.
begin read only;
set local search_path=pg_catalog;
set local statement_timeout='5s';
set local lock_timeout='1s';
with a as (
  select actor from noura_m5.food_pilot
  where starts=timestamptz '__NOURA_START_UTC__' and ends=starts+interval '24 hours' and preview_cap=14 and ends>clock_timestamp()
    and encode(sha256(convert_to('noura-m5-food-v1/' || actor::text,'UTF8')),'hex')='__NOURA_FOOD_A_SHA256__'
), d as (
  select m.* from noura_progress_private.daily_metrics m join a on a.actor=m.owner_id
  where m.metric_date=date '2026-12-13'
), r as (
  select r.operation,r.result_snapshot->'saved' as saved,
         r.result_snapshot->>'confirmation_sha256' as proof
  from noura_progress_private.mutation_receipts r join a on r.owner_id=a.actor
  where r.operation like 'metric_%' and r.result_snapshot#>>'{saved,date}'='2026-12-13'
)
select current_setting('transaction_read_only')='on' as read_only,
  (select count(*)=1 from a) as owner_match,
  (select count(*) from d) as rows_on_day,
  (select count(*) from r) as receipts_on_day,
  exists(select from d where deleted_at is null and version=1 and weight_kg=70.6 and waist_cm is null) as exact_row,
  exists(select from r join d on r.saved->>'id'=d.id::text and r.saved->>'owner_id'=d.owner_id::text
     where r.operation='metric_create' and r.saved->>'version'='1' and r.saved->>'deleted'='false'
       and (r.saved->>'weight_kg')::numeric=70.6 and r.saved->'waist_cm'='null'::jsonb
       and r.proof ~ '^[0-9a-f]{64}$') as exact_receipt;
rollback;
