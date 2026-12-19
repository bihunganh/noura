-- Run in one transaction. Keep receipt recovery and existing data.
do $stop_demo$
declare
  cutoff timestamptz;
begin
  if current_user <> 'postgres' or current_setting('transaction_read_only') <> 'off'
     or current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'M5 stop context';
  end if;
  perform pg_catalog.set_config('search_path','pg_catalog',true);
  perform pg_catalog.set_config('lock_timeout','2s',true);
  lock table noura_m5.food_previews, noura_m5.food_pilot, noura_m5_budget.pilot in exclusive mode;
  if not exists(select from noura_m5.food_pilot f join noura_m5_budget.pilot b
         on f.starts=b.starts and f.ends=b.ends
         where b.starts='__NOURA_START_UTC__'::timestamptz and f.preview_cap=14
           and b.total_cap=34 and b.account_cap=34 and b.minute_cap=5) then
    raise exception 'Unexpected demo window';
  end if;
  cutoff:=clock_timestamp();
  update noura_m5.food_pilot set starts=least(starts,cutoff-interval '1 microsecond'),
    ends=cutoff where ends>cutoff;
  update noura_m5.food_previews set expires_at=cutoff
    where not applied and not closed and expires_at>cutoff;
  update noura_m5_budget.pilot set starts=least(starts,cutoff-interval '1 microsecond'),
    ends=cutoff where ends>cutoff;
  revoke execute on function public.m5_assistant_admit_v2(boolean) from authenticated;
  revoke execute on function noura_m5_budget.m5_assistant_admit_v2(boolean) from authenticated;
  revoke usage on schema noura_m5_budget from authenticated;
  if exists(select from noura_m5.food_pilot where ends>cutoff)
     or exists(select from noura_m5.food_previews where not applied and not closed and expires_at>cutoff)
     or exists(select from noura_m5_budget.pilot where ends>cutoff)
     or has_function_privilege('authenticated','public.m5_assistant_admit_v2(boolean)','EXECUTE')
     or has_function_privilege('authenticated','noura_m5_budget.m5_assistant_admit_v2(boolean)','EXECUTE')
     or has_schema_privilege('authenticated','noura_m5_budget','USAGE') then
    raise exception 'M5 demo stop incomplete';
  end if;
end;
$stop_demo$;
