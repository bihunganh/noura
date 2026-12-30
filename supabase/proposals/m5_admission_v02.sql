-- R3b review only. No configured window, account list, or provider entitlement.
begin;
set local lock_timeout='2s';
set local statement_timeout='10s';
create schema noura_m5_budget;
revoke all on schema noura_m5_budget from public,anon,authenticated;

-- One explicitly approved pilot window. No daily rollover, automatic top-up or retries.
create table noura_m5_budget.pilot(
 singleton boolean primary key check(singleton),
 starts timestamptz not null, ends timestamptz not null,
 total_cap integer not null check(total_cap>0),
 minute_cap integer not null check(minute_cap between 1 and total_cap),
 account_cap integer not null check(account_cap between 1 and total_cap),
 used integer not null default 0 check(used between 0 and total_cap),
 check(isfinite(starts) and isfinite(ends) and ends>starts and ends-starts<=interval '24 hours')
);
create table noura_m5_budget.participant(
 actor uuid primary key, used integer not null default 0 check(used>=0)
);
-- Only reservation times are required for the rolling minute. No prompt, topic or session.
create table noura_m5_budget.minute_slot(reserved_at timestamptz not null);
alter table noura_m5_budget.pilot enable row level security;
alter table noura_m5_budget.participant enable row level security;
alter table noura_m5_budget.minute_slot enable row level security;
revoke all on all tables in schema noura_m5_budget from public,anon,authenticated;

create function public.m5_assistant_admit_v2(p_reserve boolean) returns text
language plpgsql volatile security definer set search_path='' as $f$
declare
 u uuid:=noura_progress_api.owner();
 cfg noura_m5_budget.pilot%rowtype;
 stamp timestamptz;
 personal integer;
begin
 if u is null or p_reserve is null then return 'denied'; end if;
 -- Serialize on the single pilot row even if several Edge isolates are active.
 select * into cfg from noura_m5_budget.pilot where singleton for update;
 if not found then return 'denied'; end if;
 select used into personal from noura_m5_budget.participant where actor=u for update;
 if not found or noura_progress_api.owner() is distinct from u then return 'denied'; end if;
 stamp:=clock_timestamp();
 if stamp<cfg.starts or stamp>=cfg.ends then return 'denied'; end if;
 if not p_reserve then return 'allowed'; end if;
 if cfg.used>=cfg.total_cap or personal>=cfg.account_cap then return 'quota'; end if;
 delete from noura_m5_budget.minute_slot where reserved_at<=stamp-interval '60 seconds';
 if (select count(*) from noura_m5_budget.minute_slot)>=cfg.minute_cap then return 'quota'; end if;
 update noura_m5_budget.pilot set used=used+1 where singleton;
 update noura_m5_budget.participant set used=used+1 where actor=u;
 insert into noura_m5_budget.minute_slot(reserved_at) values(stamp);
 return 'reserved';
end;$f$;
revoke all on function public.m5_assistant_admit_v2(boolean) from public,anon,authenticated;
grant execute on function public.m5_assistant_admit_v2(boolean) to authenticated;
rollback;
