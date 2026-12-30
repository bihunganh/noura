-- Separate stop, preserves counters and Food receipt recovery. No fresh entitlement.
do $stop$
declare
  cutoff timestamptz;
begin
  if current_user <> 'postgres' or current_setting('transaction_read_only') <> 'off'
    or current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'M5 identity or transaction mismatch';
  end if;
  perform pg_catalog.set_config('search_path','pg_catalog',true);
  perform pg_catalog.set_config('lock_timeout','2s',true);
  lock table noura_m5_budget.pilot in exclusive mode;
  cutoff:=clock_timestamp();
  update noura_m5_budget.pilot set starts=least(starts,cutoff-interval '1 microsecond'),
    ends=cutoff where ends>cutoff;
  revoke execute on function public.m5_assistant_admit_v2(boolean) from authenticated;
  revoke execute on function noura_m5_budget.m5_assistant_admit_v2(boolean) from authenticated;
  revoke usage on schema noura_m5_budget from authenticated;
  if exists(select from noura_m5_budget.pilot where ends>cutoff)
    or has_function_privilege('authenticated','public.m5_assistant_admit_v2(boolean)','EXECUTE')
    or has_function_privilege('authenticated','noura_m5_budget.m5_assistant_admit_v2(boolean)','EXECUTE')
    or has_schema_privilege('authenticated','noura_m5_budget','USAGE') then
    raise exception 'M5 admission stop incomplete';
  end if;
end;
$stop$;
