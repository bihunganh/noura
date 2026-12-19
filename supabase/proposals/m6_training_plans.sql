-- DEV proposal. Only planning data, separate from workout facts.
begin;
create table public.m6_training_plans (
 owner_id uuid primary key references auth.users(id) on delete cascade,
 revision bigint not null default 1 check(revision > 0),
 payload jsonb not null check (
   jsonb_typeof(payload)='object' and
   payload ?& array['templates','programs','calendar','settings'] and
   jsonb_typeof(payload->'templates')='array' and
   jsonb_typeof(payload->'programs')='array' and
   jsonb_typeof(payload->'calendar')='object' and
   jsonb_typeof(payload->'settings')='object' and
   octet_length(payload::text) <= 2097152
 ),
 updated_at timestamptz not null default now()
);
alter table public.m6_training_plans enable row level security;
alter table public.m6_training_plans force row level security;
revoke all on public.m6_training_plans from public, anon, authenticated;
grant select on public.m6_training_plans to authenticated;
create policy read_own_training_plan on public.m6_training_plans
 for select to authenticated using (owner_id=(select auth.uid()));
-- Owner is always derived from the request. No delete or arbitrary owner parameter.
create function public.save_m6_training_plan(p_owner uuid,p_revision bigint,p_payload jsonb)
returns bigint language plpgsql security definer set search_path=''
as $plan$
declare who uuid:=auth.uid(); v bigint;
begin
 if who is null or who is distinct from p_owner then
   raise exception 'training_owner_mismatch' using errcode='42501';
 end if;
 if p_revision=0 then
  insert into public.m6_training_plans(owner_id,payload) values (who,p_payload)
  on conflict do nothing returning revision into v;
 elsif p_revision>0 then
  update public.m6_training_plans set payload=p_payload,revision=revision+1,updated_at=now()
  where owner_id=who and revision=p_revision returning revision into v;
 end if;
 if v is null then raise exception 'training_revision_conflict' using errcode='40001'; end if;
 return v;
end;
$plan$;
revoke all on function public.save_m6_training_plan(uuid,bigint,jsonb) from public, anon, authenticated;
grant execute on function public.save_m6_training_plan(uuid,bigint,jsonb) to authenticated;
commit;
