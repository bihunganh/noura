-- Past targets are annotations, never changes to the actual plan timeline.
create table public.noura_past_targets (
  user_id uuid not null references public.profiles(id) on delete cascade,
  effective_on date not null check (effective_on >= date '1900-01-01'),
  daily_calories integer not null check (daily_calories between 1 and 10000),
  protein_grams integer not null check (protein_grams between 1 and 1000 and 4*protein_grams <= daily_calories),
  recorded_at timestamptz not null default clock_timestamp(),
  primary key (user_id, effective_on),
  check (effective_on < (recorded_at at time zone 'Asia/Ho_Chi_Minh')::date)
);
alter table public.noura_past_targets enable row level security;
revoke all on public.noura_past_targets from public, anon, authenticated;
grant select,delete on public.noura_past_targets to authenticated;
grant insert (user_id,effective_on,daily_calories,protein_grams) on public.noura_past_targets to authenticated;
create policy own_past_targets on public.noura_past_targets for all to authenticated
using (user_id=(select auth.uid())) with check (user_id=(select auth.uid())
 and effective_on < (statement_timestamp() at time zone 'Asia/Ho_Chi_Minh')::date);

create function public.noura_target_window(p_owner uuid,p_from date,p_to date)
returns jsonb language plpgsql stable security invoker set search_path='' as $fn$
begin
 if p_owner is null or p_owner is distinct from auth.uid() then raise insufficient_privilege; end if;
 if p_from is null or p_to is null or not isfinite(p_from) or not isfinite(p_to)
    or p_from<date '1900-01-01' or p_to<p_from or p_to-p_from>=90 then raise invalid_parameter_value; end if;
 return jsonb_build_object('owner',p_owner,'from',p_from,'to',p_to,
  'observed',statement_timestamp(),
  'base',coalesce((select jsonb_agg(t order by t.effective_on desc) from
   (select * from public.noura_daily_goals where user_id=p_owner and effective_on<=p_to
    order by effective_on desc limit (p_to-p_from+2)) t),'[]'::jsonb),
  'past',coalesce((select jsonb_agg(h order by h.effective_on) from public.noura_past_targets h
    where h.user_id=p_owner and h.effective_on between p_from and p_to),'[]'::jsonb));
end;
$fn$;
revoke all on function public.noura_target_window(uuid,date,date) from public,anon,authenticated;
grant execute on function public.noura_target_window(uuid,date,date) to authenticated;

create function public.noura_set_past_targets(p_owner uuid,p_from date,p_to date,p_kcal int,p_protein int,p_expected jsonb,p_clear boolean)
returns int language plpgsql volatile security invoker set search_path='' as $fn$
declare prior jsonb; affected int;
begin
 if p_owner is null or p_owner is distinct from auth.uid() then raise insufficient_privilege; end if;
 if p_to >= (statement_timestamp() at time zone 'Asia/Ho_Chi_Minh')::date
    or p_clear is null or (p_clear and (p_kcal is not null or p_protein is not null))
    or (not p_clear and (p_kcal is null or p_protein is null)) then raise invalid_parameter_value; end if;
 perform pg_advisory_xact_lock(hashtextextended('past-target:'||p_owner::text,0));
 prior:=public.noura_target_window(p_owner,p_from,p_to);
 if p_expected is distinct from (prior->'past') then
  raise exception 'Target range changed' using errcode='40001';
 end if;
 delete from public.noura_past_targets where user_id=p_owner and effective_on between p_from and p_to;
 get diagnostics affected = row_count;
 if not p_clear then
  insert into public.noura_past_targets(user_id,effective_on,daily_calories,protein_grams)
   select p_owner,p_from+i,p_kcal,p_protein from generate_series(0,p_to-p_from) i;
  get diagnostics affected = row_count;
 end if;
 return affected;
end;
$fn$;
revoke all on function public.noura_set_past_targets(uuid,date,date,int,int,jsonb,boolean) from public,anon,authenticated;
grant execute on function public.noura_set_past_targets(uuid,date,date,int,int,jsonb,boolean) to authenticated;

