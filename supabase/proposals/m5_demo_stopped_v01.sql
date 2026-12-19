begin read only;
set local search_path=pg_catalog;
set local statement_timeout='5s';
set local lock_timeout='1s';
select (select count(*)=1 and bool_and(ends<=clock_timestamp() and total_cap=34 and account_cap=34 and minute_cap=5) from noura_m5_budget.pilot) as ended,
(select max(used) from noura_m5_budget.pilot) as reserved,
(select count(*)=1 and max(used)=(select max(used) from noura_m5_budget.pilot) from noura_m5_budget.participant) as consistent,
not has_function_privilege('authenticated','public.m5_assistant_admit_v2(boolean)','EXECUTE') and
not has_function_privilege('authenticated','noura_m5_budget.m5_assistant_admit_v2(boolean)','EXECUTE') and
not has_schema_privilege('authenticated','noura_m5_budget','USAGE') as revoked,
(select count(*)=1 and bool_and(ends<=clock_timestamp() and preview_cap=14 and issued between 2 and 14)
 from noura_m5.food_pilot) as food_closed,
not exists(select from noura_m5.food_previews where not applied and not closed and expires_at>clock_timestamp()) as tickets_inactive,
has_function_privilege('authenticated','public.m5_food_action_v1(text,uuid,uuid,date,numeric,text,uuid,integer)','EXECUTE') as recovery;
rollback;
