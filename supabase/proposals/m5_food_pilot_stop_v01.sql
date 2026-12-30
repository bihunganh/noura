-- PROPOSAL ONLY. Separate emergency action. Food only, keep lookup and explicit closure.
-- No recheck of external catalog, user eligibility, quota tables or grants required to stop.
do $stop_food$
declare
  cutoff timestamptz;
begin
  if current_user <> 'postgres' or current_setting('transaction_read_only') <> 'off' then
    raise exception 'M5 deployment identity or transaction mismatch';
  end if;
  if pg_catalog.current_setting('transaction_isolation') is distinct from 'read committed' then
    raise exception using errcode='25001', message='M5 requires a fresh READ COMMITTED transaction';
  end if;
  perform pg_catalog.set_config('search_path','pg_catalog',true);
  perform pg_catalog.set_config('lock_timeout','2s',true);
  lock table noura_m5.food_previews, noura_m5.food_pilot in exclusive mode;
  if (select count(*) from pg_catalog.pg_class c join pg_catalog.pg_namespace n
       on c.relnamespace=n.oid where n.nspname='noura_m5' and n.nspowner='postgres'::regrole
       and c.relname in ('food_pilot','food_previews') and c.relkind='r'
       and c.relowner='postgres'::regrole)<>2 then
    raise exception 'Food stop identity mismatch';
  end if;
  cutoff:=clock_timestamp();
  update noura_m5.food_pilot set starts=least(starts,cutoff-interval '1 microsecond'),
    ends=cutoff where ends>cutoff;
  update noura_m5.food_previews set expires_at=cutoff
    where not applied and not closed and expires_at>cutoff;
  if exists(select from noura_m5.food_pilot where ends>cutoff)
     or exists(select from noura_m5.food_previews where not applied and not closed and expires_at>cutoff) then
    raise exception 'Food stop incomplete';
  end if;
end;
$stop_food$;
