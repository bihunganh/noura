begin read only;
set local statement_timeout = '5s';
set local lock_timeout = '1s';
set local search_path = pg_catalog;
with pilot as (
  select actor, starts, ends, issued, preview_cap
  from noura_m5.food_pilot
  where starts = timestamptz '__NOURA_START_UTC__' and preview_cap=14
    and encode(sha256(convert_to('noura-m5-food-v1/' || actor::text,'UTF8')),'hex')
      = '__NOURA_FOOD_A_SHA256__'
), tickets as (
  select t.actor, t.command_key, t.applied, t.closed, t.payload_hash
  from noura_m5.food_previews t join pilot p on p.actor=t.actor
), entries as (
  select e.id, e.user_id, e.catalog_food_id, e.version, e.logged_at, e.diary_date,
         e.meal_kind, e.meal_number, e.quantity_grams, e.source_reference_snapshot,
         e.calories_snapshot, e.protein_snapshot, e.carbohydrate_snapshot, e.fat_snapshot
  from public.food_log_entries e join pilot p on p.actor=e.user_id
  where e.diary_date=date '2026-12-14' and e.meal_kind='meal' and e.meal_number=3
), receipts as (
  select r.user_id, r.result_resource_id, r.result_version, r.operation,
         r.created_at, r.request_payload, t.applied, t.closed, t.payload_hash
  from tickets t join public.food_mutation_receipts r
    on r.user_id=t.actor and r.idempotency_key=t.command_key
), linked as (
  select e.id, e.version, e.logged_at, r.created_at, p.starts, p.ends,
    r.operation='log_food_entry' and r.result_version=e.version and e.version=1
    and r.applied and not r.closed
    and r.request_payload=jsonb_build_object('catalog_food_id',e.catalog_food_id,
      'catalog_food_portion_id',null,'user_food_id',null,'user_food_portion_id',null,
      'quantity_grams',e.quantity_grams,'diary_date','2026-12-14',
      'meal_kind','meal','meal_number',3,'consumed_time',null)
    and r.payload_hash=sha256(convert_to(r.request_payload::text,'UTF8')) as matched
  from entries e join receipts r on r.user_id=e.user_id and r.result_resource_id=e.id
  join pilot p on p.actor=e.user_id
)
select current_setting('transaction_read_only')='on' as read_only,
  (select count(*)=1 from pilot where starts<=current_timestamp and ends>current_timestamp) as active,
  (select max(issued) from pilot) as issued,
  (select count(*) from tickets) as ticket_count,
  (select count(*) from tickets where applied) as applied_count,
  (select count(*) from entries) as meal_count,
  (select count(*) from receipts) as total_receipts,
  (select count(*)=1 from entries where source_reference_snapshot='fdc:1105314'
     and quantity_grams=100 and calories_snapshot=97 and protein_snapshot=0.74
     and carbohydrate_snapshot=23 and fat_snapshot=0.29) as exact_values,
  (select count(*)=1 from linked where matched and logged_at>=starts and logged_at<ends
      and created_at>=starts and created_at<ends) as bound_receipt;
rollback;
