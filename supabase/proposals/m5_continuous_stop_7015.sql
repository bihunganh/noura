-- Emergency operation for the continuous DEV release only. Never run as setup.
-- Leave lookup/close and old receipts intact. Existing earlier pilot clocks no longer apply.
begin;
set local lock_timeout='4s';
set local statement_timeout='15s';
do $stop$
begin
 if current_user<>'postgres' or
    (select count(*) from noura_m5.food_pilot)<>1 or
    (select count(*) from noura_m5_budget.pilot)<>1 or
    (select count(*) from noura_m5_budget.participant)<>1 or
    not exists (select from noura_m5.food_pilot join noura_m5_budget.participant using(actor))
 then raise exception 'Recheck active configuration'; end if;
 update noura_m5.food_pilot set food_enabled=false;
 update noura_m5_budget.pilot set ai_enabled=false where singleton;
 if exists(select from noura_m5.food_pilot where food_enabled)
 or exists(select from noura_m5_budget.pilot where ai_enabled)
 then raise exception 'Stop verification failed'; end if;
end;$stop$;
commit;
