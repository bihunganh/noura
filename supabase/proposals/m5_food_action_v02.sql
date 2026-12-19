-- OFFLINE DRAFT M5-F2. SUPERSEDES F1 FOR REVIEW ONLY. No grants for a runtime until reviewed and approved.
-- Test only inside a disposable transaction. Intentionally ends in ROLLBACK.
-- Depends on verified M1 writer, M3 owner helper, dev6 approvals and function roles.
begin;
set local lock_timeout='2s';
set local statement_timeout='12s';
create schema noura_m5;
revoke all on schema noura_m5 from public, anon, authenticated;
-- Empty by default. No grants on the finite pilot roster or automatic reset.
create table noura_m5.food_pilot(
 actor uuid primary key, starts timestamptz not null, ends timestamptz not null,
 preview_cap integer not null check(preview_cap>0),
 issued integer not null default 0 check(issued between 0 and preview_cap),
 check(isfinite(starts) and isfinite(ends) and ends>starts and ends-starts<=interval '24 hours')
);
alter table noura_m5.food_pilot enable row level security;
revoke all on table noura_m5.food_pilot from public,anon,authenticated;
create table noura_m5.food_previews(
 actor uuid not null, command_key uuid not null, session_ref uuid not null,
 challenge uuid not null, payload_hash bytea not null, source_digest bytea not null,
 expires_at timestamptz not null, applied boolean not null default false,
 closed boolean not null default false,
 check (not (closed and applied)),
 primary key(actor,command_key)
);
alter table noura_m5.food_previews enable row level security;
revoke all on table noura_m5.food_previews from public, anon, authenticated;
-- No transcript, raw media, credential or duplicate receipt is stored.
create function public.m5_food_action_v1(
 p_mode text,p_key uuid,p_food uuid,p_day date,p_grams numeric,p_meal text,p_challenge uuid,p_offset_minutes integer
) returns jsonb language plpgsql volatile security definer set search_path='' set timezone='UTC' set datestyle='ISO, YMD' as $fn$
declare
 u uuid := noura_progress_api.owner();
 sid uuid := (auth.jwt()->>'session_id')::uuid;
 m integer; kind text; request_body jsonb; digest bytea; f public.catalog_foods%rowtype;
 ticket noura_m5.food_previews%rowtype; existing public.food_mutation_receipts%rowtype;
 pilot noura_m5.food_pilot%rowtype;
 result record; today date; bound jsonb; body_hash bytea;
 -- Operational mapping copied verbatim from approved, immutable dev6 import.
 -- Never execute the historical import. No catalog writes or portion changes.
 approved constant jsonb := $dev6$[{"catalog_key":"starter-v1-c01","display_name":"Ức gà bỏ da, không xương, sống","brand":null,"preparation_state":"raw, boneless, skinless","calories_per_100g":112,"carbohydrate_per_100g":0.000,"protein_per_100g":22.5,"fat_per_100g":1.93,"source_type":"usda_fdc","source_reference":"fdc:2646170","source_version":"Foundation Foods, April 2026","source_publication_date":"2023-10-26","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c02","display_name":"Ức gà bỏ da, không xương, nướng chín","brand":null,"preparation_state":"cooked, roasted, boneless, skinless","calories_per_100g":165,"carbohydrate_per_100g":0.000,"protein_per_100g":31.0,"fat_per_100g":3.57,"source_type":"usda_fdc","source_reference":"fdc:171477","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c04","display_name":"Trứng gà nguyên quả, luộc chín","brand":null,"preparation_state":"cooked, hard-boiled","calories_per_100g":155,"carbohydrate_per_100g":1.12,"protein_per_100g":12.6,"fat_per_100g":10.6,"source_type":"usda_fdc","source_reference":"fdc:173424","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c16","display_name":"Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối","brand":null,"preparation_state":"cooked, unenriched, without salt","calories_per_100g":130,"carbohydrate_per_100g":28.2,"protein_per_100g":2.69,"fat_per_100g":0.280,"source_type":"usda_fdc","source_reference":"fdc:169757","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c26","display_name":"Chuối chín hoặc hơi chín, tươi","brand":null,"preparation_state":"raw, peeled, ripe or slightly ripe","calories_per_100g":97.0,"carbohydrate_per_100g":23.0,"protein_per_100g":0.740,"fat_per_100g":0.290,"source_type":"usda_fdc","source_reference":"fdc:1105314","source_version":"Foundation Foods, April 2026","source_publication_date":"2020-04-01","source_retrieved_at":"2026-09-16T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null},{"catalog_key":"starter-v1-c39","display_name":"Dầu ô liu dùng cho salad hoặc nấu ăn","brand":null,"preparation_state":"as sold","calories_per_100g":884,"carbohydrate_per_100g":0.000,"protein_per_100g":0.000,"fat_per_100g":100,"source_type":"usda_fdc","source_reference":"fdc:171413","source_version":"SR Legacy, April 2018","source_publication_date":"2019-04-01","source_retrieved_at":"2026-09-18T00:00:00Z","license_note":"USDA FoodData Central data is dedicated to the public domain under CC0 1.0. Attribution retained: U.S. Department of Agriculture, Agricultural Research Service, FoodData Central.","attribution_text":"U.S. Department of Agriculture, Agricultural Research Service, FoodData Central","recipe_version":null,"nutrition_estimated":false,"review_status":"published","reviewed_at":"2026-10-06T10:30:51Z","published_at":"2026-11-29T09:52:53Z","retired_at":null}]$dev6$::jsonb;
begin
 if u is null or sid is null or p_mode is null or p_mode not in ('preview','confirm','lookup','close_expired')
   or (p_mode='confirm') is distinct from (p_challenge is not null)
   or p_offset_minutes is null or p_offset_minutes not between -720 and 840
   or p_key is null or p_food is null or p_day is null or not isfinite(p_day)
   or p_grams is null or not(p_grams>0 and p_grams<=5000) or scale(p_grams)>4
   or p_meal is null or p_meal !~ '^(snack|[1-8])$' then
  raise exception using errcode='22023',message='Invalid food input';
 end if;
 kind:=case when p_meal='snack' then 'snack' else 'meal' end;
 m:=case when kind='meal' then p_meal::integer end;
 request_body:=jsonb_build_object('catalog_food_id',p_food,'catalog_food_portion_id',null,
 'user_food_id',null,'user_food_portion_id',null,'quantity_grams',round(p_grams,4),
 'diary_date',to_char(p_day::timestamp,'YYYY-MM-DD'),'meal_kind',kind,'meal_number',m,'consumed_time',null);
 body_hash:=sha256(convert_to(request_body::text,'UTF8'));
 bound:=jsonb_build_object('key',p_key,'food',p_food,'day',to_char(p_day::timestamp,'YYYY-MM-DD'),
    'grams',round(p_grams,4)::text,'meal',p_meal);
 -- Share the exact M1 writer lock across lookup, closure and submission.
 perform pg_advisory_xact_lock(hashtext(u::text),hashtext(p_key::text));
 perform noura_progress_api.owner();
 select * into ticket from noura_m5.food_previews where actor=u and command_key=p_key for update;
 if ticket.actor is not null and ticket.payload_hash is distinct from body_hash then
  raise exception using errcode='23505',message='Command conflict';
 end if;
 select * into existing from public.food_mutation_receipts where user_id=u and idempotency_key=p_key for update;
 if found then
  if ticket.applied is not true or p_mode='preview' or existing.operation is distinct from 'log_food_entry'
    or existing.request_payload is distinct from request_body or existing.result_resource_id is null
    or existing.result_version is distinct from 1 or
    (p_mode='confirm' and (ticket.session_ref<>sid or ticket.challenge is distinct from p_challenge)) then
    raise exception using errcode='23505',message='Receipt mismatch';
  end if;
  perform noura_progress_api.owner();
  return bound || jsonb_build_object('status','applied','resource_id',existing.result_resource_id,
   'result_version',existing.result_version,'replayed',true);
 end if;
 if ticket.applied is true then raise exception using errcode='55000',message='Receipt unavailable'; end if;
 if p_mode in ('lookup','close_expired') then
  -- Never infer failure from a missing receipt or a missing ticket.
  if ticket.actor is null then return bound || jsonb_build_object('status','unknown'); end if;
  if ticket.closed then return bound || jsonb_build_object('status','closed_unapplied'); end if;
  if ticket.expires_at>clock_timestamp() then return bound || jsonb_build_object('status','unknown'); end if;
  if p_mode='lookup' then return bound || jsonb_build_object('status','expired_unapplied'); end if;
  -- Explicit user decision only, after locked check for the original owner/key/body.
  perform noura_progress_api.owner();
  update noura_m5.food_previews set closed=true
    where actor=u and command_key=p_key and not applied and not closed and expires_at<=clock_timestamp();
  if not found then raise exception using errcode='PT409',message='Pending changed'; end if;
  return bound || jsonb_build_object('status','closed_unapplied');
 end if;
 if ticket.closed is true then raise exception using errcode='PT409',message='Closed preview'; end if;
 -- Recovery and receipt replay remain possible after the pilot window.
 select * into pilot from noura_m5.food_pilot where actor=u for update;
 if not found or clock_timestamp()<pilot.starts or clock_timestamp()>=pilot.ends then
  raise exception using errcode='42501',message='Food pilot unavailable';
 end if;
 -- Mirror the app's civil date. Offset is a client hint, bounded by the M1 UTC window.
 today:=((clock_timestamp() at time zone 'UTC') + make_interval(mins=>p_offset_minutes))::date;
 if p_day not between today-365 and today then
  raise exception using errcode='22023',message='Invalid diary day';
 end if;
 select * into f from public.catalog_foods where id=p_food and review_status='published'
  and retired_at is null and source_type='usda_fdc' and published_at is not null
  and (catalog_key,source_reference) in (
    ('starter-v1-c01','fdc:2646170'),('starter-v1-c02','fdc:171477'),
    ('starter-v1-c04','fdc:173424'),('starter-v1-c16','fdc:169757'),
    ('starter-v1-c26','fdc:1105314'),('starter-v1-c39','fdc:171413')
  ) for share;
 if not found then raise exception using errcode='P0002',message='Food unavailable'; end if;
 -- Compare all 21 approved operational fields using catalog SQL types.
 if not exists(
  select 1 from jsonb_populate_recordset(null::public.catalog_foods,approved) x
  where f.catalog_key is not distinct from x.catalog_key
    and f.display_name is not distinct from x.display_name
    and f.brand is not distinct from x.brand
    and f.preparation_state is not distinct from x.preparation_state
    and f.calories_per_100g is not distinct from x.calories_per_100g
    and f.carbohydrate_per_100g is not distinct from x.carbohydrate_per_100g
    and f.protein_per_100g is not distinct from x.protein_per_100g
    and f.fat_per_100g is not distinct from x.fat_per_100g
    and f.source_type is not distinct from x.source_type
    and f.source_reference is not distinct from x.source_reference
    and f.source_version is not distinct from x.source_version
    and f.source_publication_date is not distinct from x.source_publication_date
    and f.source_retrieved_at is not distinct from x.source_retrieved_at
    and f.license_note is not distinct from x.license_note
    and f.attribution_text is not distinct from x.attribution_text
    and f.recipe_version is not distinct from x.recipe_version
    and f.nutrition_estimated is not distinct from x.nutrition_estimated
    and f.review_status is not distinct from x.review_status
    and f.reviewed_at is not distinct from x.reviewed_at
    and f.published_at is not distinct from x.published_at
    and f.retired_at is not distinct from x.retired_at
 ) then raise exception using errcode='PT409',message='Catalog differs from approved snapshot'; end if;
 digest:=sha256(convert_to(to_jsonb(f)::text,'UTF8'));
 if p_mode='preview' then
  if ticket.actor is not null then raise exception using errcode='23505',message='Preview key already used'; end if;
  perform noura_progress_api.owner();
  update noura_m5.food_pilot set issued=issued+1
   where actor=u and issued<preview_cap and clock_timestamp()<ends;
  if not found then raise exception using errcode='PT429',message='Preview limit reached'; end if;
  insert into noura_m5.food_previews(actor,command_key,session_ref,challenge,payload_hash,source_digest,expires_at)
   values(u,p_key,sid,gen_random_uuid(),body_hash,digest,least(pilot.ends,clock_timestamp()+interval '3 minutes')) returning * into ticket;
  return jsonb_build_object('status','preview','key',p_key,'challenge',ticket.challenge,
   'expires',ticket.expires_at,'food',f.id,'name',f.display_name,'grams',round(p_grams,4)::text,
   'day',to_char(p_day::timestamp,'YYYY-MM-DD'),'meal',p_meal,
   'source',f.source_reference,'version',f.source_version,'preparation',f.preparation_state,'attribution',f.attribution_text,
   'nutrients',jsonb_build_object('kcal',round(f.calories_per_100g*p_grams/100,4)::text,
    'protein',round(f.protein_per_100g*p_grams/100,4)::text,'carb',round(f.carbohydrate_per_100g*p_grams/100,4)::text,
    'fat',round(f.fat_per_100g*p_grams/100,4)::text));
 end if;
 perform noura_progress_api.owner();
 if ticket.actor is null or ticket.challenge is distinct from p_challenge or ticket.session_ref is distinct from sid
    or ticket.expires_at<=clock_timestamp() or ticket.source_digest is distinct from digest then
   raise exception using errcode='PT409',message='Review food again';
 end if;
 select * into strict result from public.log_food_entry(p_food,null,null,null,p_grams,p_day,kind,m,null,p_key);
 perform noura_progress_api.owner();
 if not exists (select 1 from public.food_mutation_receipts where user_id=u
   and idempotency_key=p_key and operation='log_food_entry'
   and request_payload=request_body and result_resource_id=result.resource_id and result_version=1)
 then raise exception using errcode='55000',message='Missing bound receipt'; end if;
 if result.replayed is not false or result.result_version is distinct from 1 or result.resource_id is null then
   raise exception using errcode='55000',message='Invalid receipt';
 end if;
 update noura_m5.food_previews set applied=true where actor=u and command_key=p_key;
 return bound || jsonb_build_object('status','applied','resource_id',result.resource_id,
   'result_version',result.result_version,'replayed',false);
end;$fn$;
revoke all on function public.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid,integer) from public,anon,authenticated;
-- Candidate grant for transactional tests only. No client may reach private tables.
grant execute on function public.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid,integer) to authenticated;
rollback;
