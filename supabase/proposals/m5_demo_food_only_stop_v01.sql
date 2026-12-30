-- Only close the food window. Keep AI closed and preserve all receipts.
do $close$
declare
  opens constant timestamptz := '__NOURA_START_UTC__'::timestamptz;
  cutoff timestamptz;
begin
  if current_user<>'postgres' or current_setting('transaction_isolation')<>'read committed' then
    raise exception 'M5 stop context';
  end if;
  perform pg_catalog.set_config('search_path','pg_catalog',true);
  perform pg_catalog.set_config('lock_timeout','2s',true);
  lock table noura_m5.food_previews, noura_m5.food_pilot, noura_m5_budget.pilot in exclusive mode;
  cutoff:=clock_timestamp();
  if not exists(select from noura_m5_budget.pilot where starts=opens and ends<=cutoff and used=4)
     or not exists(select from noura_m5.food_pilot where starts=opens and ends=opens+interval '24 hours'
       and preview_cap=14 and issued between 5 and 14
       and encode(sha256(convert_to('noura-m5-food-v1/' || actor::text,'UTF8')),'hex')='__NOURA_FOOD_A_SHA256__') then
    raise exception 'M5 stop unrelated';
  end if;
  update noura_m5.food_pilot set ends=cutoff where starts=opens and ends>cutoff;
  update noura_m5.food_previews set expires_at=cutoff where not applied and not closed and expires_at>cutoff;
  if exists(select from noura_m5.food_pilot where ends>cutoff) then raise exception 'M5 stop failed'; end if;
end;
$close$;
