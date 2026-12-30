begin read only;
set local statement_timeout='5s';
set local search_path=pg_catalog;
select current_setting('transaction_read_only')='on' as read_only,
  (select count(*)=1 and bool_and(starts=timestamptz '__START__' and ends=starts+interval '24 hours' and ends>clock_timestamp() and total_cap=34 and account_cap=34 and minute_cap=5) from noura_m5_budget.pilot) as active,
  (select max(used) from noura_m5_budget.pilot) as reserved,
  (select count(*)=1 and max(used)=(select max(used) from noura_m5_budget.pilot) from noura_m5_budget.participant) as consistent,
  (select max(issued) from noura_m5.food_pilot where starts=timestamptz '__START__' and preview_cap=14) as food_issued;
rollback;
