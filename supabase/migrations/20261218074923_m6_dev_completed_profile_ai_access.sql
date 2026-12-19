-- M6 DEV only. No application table grants, no changes to ACT or owner validation.
set local lock_timeout = '3s';
set local statement_timeout = '12s';

do $guard$
begin
  if md5(pg_get_functiondef('noura_progress_api.owner()'::regprocedure)) <> 'b5ae0ac961d4d62e0ba818e3633f5ba2'
    or md5(pg_get_functiondef('public.m5_assistant_admit_v2(boolean)'::regprocedure)) <> 'eaf31edd27feb01f7bfa3a5402131017'
    or md5(pg_get_functiondef('noura_m5_budget.m5_assistant_admit_v2(boolean)'::regprocedure)) <> '8d5b714275a5bc13943de6074929c5bd'
    or not exists (select 1 from pg_proc where oid='noura_m5_budget.m5_assistant_admit_v2(boolean)'::regprocedure
        and proowner=current_user::regrole and prosecdef)
    or exists (select 1 from pg_proc where oid in (
        'public.m5_assistant_admit_v2(boolean)'::regprocedure,
        'noura_m5_budget.m5_assistant_admit_v2(boolean)'::regprocedure)
      and (has_function_privilege('anon',oid,'execute') or has_function_privilege('service_role',oid,'execute')
          or not has_function_privilege('authenticated',oid,'execute')))
    then raise exception 'Unexpected M6 DEV AI configuration';
  end if;
end;
$guard$;

CREATE OR REPLACE FUNCTION noura_m5_budget.m5_assistant_admit_v2(p_reserve boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid:=noura_progress_api.owner();
 cfg noura_m5_budget.pilot%rowtype;
 person noura_m5_budget.participant%rowtype;
 stamp timestamptz; quota_day date; global_n integer; personal_n integer;
begin
 if u is null or p_reserve is null then return 'denied'; end if;
 select * into cfg from noura_m5_budget.pilot where singleton for update;
 if not found or not cfg.ai_enabled then return 'denied'; end if;
 select * into person from noura_m5_budget.participant where actor=u for update;
 -- The verified owner is already an active, non-anonymous user with completed onboarding.
 -- A missing budget row means first use. An explicit suspension must never re-enable itself.
 if (found and person.ai_enabled is not true) or noura_progress_api.owner() is distinct from u then return 'denied'; end if;
 -- Preflight and postflight never enroll, spend or reset a quota.
 if not p_reserve then return 'allowed'; end if;
 stamp:=clock_timestamp();
 quota_day:=(stamp at time zone 'America/Los_Angeles')::date;
 if cfg.reserved_day>quota_day or person.reserved_day>quota_day then return 'denied'; end if;
 global_n:=case when cfg.reserved_day=quota_day then cfg.reserved_count else 0 end;
 personal_n:=case when person.reserved_day=quota_day then person.reserved_count else 0 end;
 if global_n>=30 or personal_n>=30 then return 'quota'; end if;
 delete from noura_m5_budget.minute_slot where reserved_at<=stamp-interval '60 seconds';
 if (select count(*) from noura_m5_budget.minute_slot)>=5 then return 'quota'; end if;
 -- The global budget row serializes reservations. A concurrent administrative
 -- block wins even when it was inserted after the initial participant lookup.
 if person.actor is null then
   insert into noura_m5_budget.participant(actor,ai_enabled) values(u,true)
    on conflict(actor) do nothing;
   if not found then return 'denied'; end if;
 end if;
 update noura_m5_budget.pilot set reserved_day=quota_day,reserved_count=global_n+1 where singleton;
 update noura_m5_budget.participant set reserved_day=quota_day,reserved_count=personal_n+1 where actor=u;
 insert into noura_m5_budget.minute_slot(reserved_at) values(stamp);
 return 'reserved';
end;$function$;
