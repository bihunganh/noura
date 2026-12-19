-- OFFLINE DRAFT M5-F1. No grants for a runtime until reviewed and approved.
-- Test only inside a disposable transaction. Intentionally ends in ROLLBACK.
-- Depends on verified M1 writer, M3 owner helper, dev6 approvals and function roles.
begin;
create schema noura_m5;
revoke all on schema noura_m5 from public, anon, authenticated;
create table noura_m5.food_previews(
 actor uuid not null, command_key uuid not null, session_ref uuid not null,
 challenge uuid not null, request_body jsonb not null, source_digest bytea not null,
 expires_at timestamptz not null, applied boolean not null default false,
 primary key(actor,command_key)
);
alter table noura_m5.food_previews enable row level security;
revoke all on table noura_m5.food_previews from public, anon, authenticated;
-- No transcript, raw media, credential or duplicate receipt is stored.
create function public.m5_food_action_v1(
 p_mode text,p_key uuid,p_food uuid,p_day date,p_grams numeric,p_meal text,p_challenge uuid
) returns jsonb language plpgsql volatile security definer set search_path='' as $fn$
declare
 u uuid := noura_progress_api.owner();
 sid uuid := (auth.jwt()->>'session_id')::uuid;
 m integer; kind text; request_body jsonb; digest bytea; f public.catalog_foods%rowtype;
 ticket noura_m5.food_previews%rowtype; existing public.food_mutation_receipts%rowtype;
 result record; today date:=(transaction_timestamp() at time zone 'UTC')::date;
begin
 if u is null or sid is null or p_mode is null or p_mode not in ('preview','confirm','lookup')
   or (p_mode='confirm') is distinct from (p_challenge is not null)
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
 perform pg_advisory_xact_lock(hashtext(u::text),hashtext(p_key::text));
 select * into ticket from noura_m5.food_previews where actor=u and command_key=p_key for update;
 if ticket.actor is not null and ticket.request_body is distinct from request_body then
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
  return jsonb_build_object('status','applied','key',p_key,'resource_id',existing.result_resource_id,
   'result_version',existing.result_version,'replayed',true);
 end if;
 if ticket.applied is true then raise exception using errcode='55000',message='Receipt unavailable'; end if;
 if p_mode='lookup' then return jsonb_build_object('status','unknown','key',p_key); end if;
 if p_day not between today-366 and today+1 then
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
 digest:=sha256(convert_to(to_jsonb(f)::text,'UTF8'));
 if p_mode='preview' then
  if ticket.actor is not null then raise exception using errcode='23505',message='Preview key already used'; end if;
  perform noura_progress_api.owner();
  insert into noura_m5.food_previews(actor,command_key,session_ref,challenge,request_body,source_digest,expires_at)
   values(u,p_key,sid,gen_random_uuid(),request_body,digest,clock_timestamp()+interval '3 minutes') returning * into ticket;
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
 if result.replayed is not false or result.result_version is distinct from 1 or result.resource_id is null then
   raise exception using errcode='55000',message='Invalid receipt';
 end if;
 update noura_m5.food_previews set applied=true where actor=u and command_key=p_key;
 return jsonb_build_object('status','applied','key',p_key,'resource_id',result.resource_id,
   'result_version',result.result_version,'replayed',false);
end;$fn$;
revoke all on function public.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid) from public,anon,authenticated;
-- Candidate grant for transactional tests only. No client may reach private tables.
grant execute on function public.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid) to authenticated;
rollback;
