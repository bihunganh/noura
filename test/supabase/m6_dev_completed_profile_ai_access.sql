-- Test only on generated identities and temporary tables. Run in one transaction.
set local lock_timeout = '3s';
set local statement_timeout = '12s';

-- This isolated test may also be run after deployment. No live tables are read or written.


create temporary table pilot(singleton boolean primary key, ai_enabled boolean, reserved_day date, reserved_count int) on commit drop;
create temporary table participant(actor uuid primary key, ai_enabled boolean, reserved_day date, reserved_count int default 0) on commit drop;
create temporary table minute_slot(reserved_at timestamptz) on commit drop;
-- Copy the DEV check against entirely synthetic inputs. No auth settings or real sessions.
create temporary table simulated(account uuid, payload jsonb) on commit drop;
create temporary table users(id uuid, is_anonymous boolean, deleted_at timestamptz, banned_until timestamptz) on commit drop;
create temporary table sessions(id uuid, user_id uuid, not_after timestamptz) on commit drop;
create temporary table profiles(id uuid, onboarding_completed_at timestamptz, nickname text) on commit drop;
CREATE OR REPLACE FUNCTION pg_temp.uid(j jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
BEGIN
 IF jsonb_typeof(j) IS DISTINCT FROM 'string' OR (j#>>'{}') !~
 '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
   RAISE EXCEPTION USING ERRCODE='PQ001',MESSAGE='Progress identifier invalid';
 END IF;
 RETURN (j#>>'{}')::uuid;
END;$function$;
CREATE OR REPLACE FUNCTION pg_temp.owner()
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE u uuid:=(select account from pg_temp.simulated); sid uuid; claims jsonb:=(select payload from pg_temp.simulated);
BEGIN
 IF u IS NULL OR jsonb_typeof(claims->'exp') IS DISTINCT FROM 'number'
    OR (claims->>'exp') !~ '^[0-9]{1,12}$' THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable';
 END IF;
 sid:=pg_temp.uid(claims->'session_id');
 PERFORM 1 FROM pg_temp.users WHERE id=u AND is_anonymous IS NOT TRUE AND deleted_at IS NULL
    AND (banned_until IS NULL OR banned_until<=clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable'; END IF;
 PERFORM 1 FROM pg_temp.sessions WHERE id=sid AND user_id=u
    AND (not_after IS NULL OR not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable'; END IF;
 PERFORM 1 FROM pg_temp.profiles WHERE id=u AND onboarding_completed_at IS NOT NULL
    AND char_length(regexp_replace(nickname,'^[[:space:]]+|[[:space:]]+$','','g')) BETWEEN 2 AND 24 FOR SHARE;
 IF NOT FOUND OR (claims->>'exp')::numeric<=extract(epoch FROM clock_timestamp()) THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable';
 END IF;
 RETURN u;
EXCEPTION WHEN SQLSTATE 'PQ001' OR invalid_text_representation THEN
 RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Progress authorization unavailable';
END;$function$;
CREATE OR REPLACE FUNCTION pg_temp.m5_assistant_admit_v2(p_reserve boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO ''
AS $function$
declare
 u uuid:=pg_temp.owner();
 cfg pg_temp.pilot%rowtype;
 person pg_temp.participant%rowtype;
 stamp timestamptz; quota_day date; global_n integer; personal_n integer;
begin
 if u is null or p_reserve is null then return 'denied'; end if;
 select * into cfg from pg_temp.pilot where singleton for update;
 if not found or not cfg.ai_enabled then return 'denied'; end if;
 select * into person from pg_temp.participant where actor=u for update;
 -- The verified owner is already an active, non-anonymous user with completed onboarding.
 -- A missing budget row means first use. An explicit suspension must never re-enable itself.
 if (found and person.ai_enabled is not true) or pg_temp.owner() is distinct from u then return 'denied'; end if;
 -- Preflight and postflight never enroll, spend or reset a quota.
 if not p_reserve then return 'allowed'; end if;
 stamp:=clock_timestamp();
 quota_day:=(stamp at time zone 'America/Los_Angeles')::date;
 if cfg.reserved_day>quota_day or person.reserved_day>quota_day then return 'denied'; end if;
 global_n:=case when cfg.reserved_day=quota_day then cfg.reserved_count else 0 end;
 personal_n:=case when person.reserved_day=quota_day then person.reserved_count else 0 end;
 if global_n>=30 or personal_n>=30 then return 'quota'; end if;
 delete from pg_temp.minute_slot where reserved_at<=stamp-interval '60 seconds';
 if (select count(*) from pg_temp.minute_slot)>=5 then return 'quota'; end if;
 -- The global budget row serializes reservations. A concurrent administrative
 -- block wins even when it was inserted after the initial participant lookup.
 if person.actor is null then
   insert into pg_temp.participant(actor,ai_enabled) values(u,true)
    on conflict(actor) do nothing;
   if not found then return 'denied'; end if;
 end if;
 update pg_temp.pilot set reserved_day=quota_day,reserved_count=global_n+1 where singleton;
 update pg_temp.participant set reserved_day=quota_day,reserved_count=personal_n+1 where actor=u;
 insert into pg_temp.minute_slot(reserved_at) values(stamp);
 return 'reserved';
end;$function$;


create function pg_temp.expect_denied() returns void language plpgsql set search_path='' as $case$
begin
 perform pg_temp.m5_assistant_admit_v2(true);
 raise exception 'Invalid synthetic session passed admission';
exception when insufficient_privilege then return;
end;
$case$;
do $test$
declare
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); sa uuid:=gen_random_uuid(); sb uuid:=gen_random_uuid();
 exp bigint:=extract(epoch from clock_timestamp())::bigint+600;
 qd date:=(clock_timestamp() at time zone 'America/Los_Angeles')::date;
begin
 insert into pg_temp.pilot values(true,true,qd,0);
 insert into pg_temp.users values(a,false,null,null),(b,false,null,null);
 insert into pg_temp.profiles values(a,null,'Demo A'),(b,clock_timestamp(),'Demo B');
 insert into pg_temp.sessions values(sa,a,null),(sb,b,null);
 insert into pg_temp.simulated values(a,jsonb_build_object('session_id',sa,'exp',exp));
 perform pg_temp.expect_denied();
 update pg_temp.profiles set onboarding_completed_at=clock_timestamp(), nickname=' ' where id=a;
 perform pg_temp.expect_denied();
 update pg_temp.profiles set nickname='Demo A' where id=a;
 update pg_temp.users set is_anonymous=true where id=a;
 perform pg_temp.expect_denied();
 update pg_temp.users set is_anonymous=false,banned_until=clock_timestamp()+interval '1 hour' where id=a;
 perform pg_temp.expect_denied();
 update pg_temp.users set banned_until=null,deleted_at=clock_timestamp() where id=a;
 perform pg_temp.expect_denied();
 update pg_temp.users set deleted_at=null where id=a;
 update pg_temp.sessions set not_after=clock_timestamp()-interval '1 minute' where id=sa;
 perform pg_temp.expect_denied();
 update pg_temp.sessions set not_after=null where id=sa;
 update pg_temp.simulated set payload=jsonb_build_object('session_id',sb,'exp',exp);
 perform pg_temp.expect_denied();
 update pg_temp.simulated set payload=jsonb_build_object('session_id',sa,'exp',exp-1200);
 perform pg_temp.expect_denied();
 update pg_temp.simulated set payload=jsonb_build_object('session_id',sa,'exp',exp);
 if pg_temp.m5_assistant_admit_v2(null) <> 'denied' or pg_temp.m5_assistant_admit_v2(false) <> 'allowed'
    or exists(select 1 from pg_temp.participant) then raise exception 'preflight'; end if;
 if pg_temp.m5_assistant_admit_v2(true) <> 'reserved' then raise exception 'first use'; end if;
 update pg_temp.simulated set account=b, payload=jsonb_build_object('session_id',sb,'exp',exp);
 if pg_temp.m5_assistant_admit_v2(true) <> 'reserved' then raise exception 'second owner'; end if;
 if (select count(*) from pg_temp.participant where reserved_count=1)<>2 then raise exception 'isolation';end if;
 update pg_temp.participant set ai_enabled=false where actor=b;
 if pg_temp.m5_assistant_admit_v2(false) <> 'denied' or pg_temp.m5_assistant_admit_v2(true)<>'denied' then raise exception 'blocked';end if;
 update pg_temp.simulated set account=a, payload=jsonb_build_object('session_id',sa,'exp',exp);
 update pg_temp.pilot set ai_enabled=false;
 if pg_temp.m5_assistant_admit_v2(true)<>'denied' then raise exception 'paused';end if;
 update pg_temp.pilot set ai_enabled=true;
 for i in 1..3 loop
  if pg_temp.m5_assistant_admit_v2(true)<>'reserved' then raise exception 'minute boundary'; end if;
 end loop;
 if pg_temp.m5_assistant_admit_v2(true)<>'quota' or (select reserved_count from pg_temp.pilot)<>5 then raise exception 'minute limit';end if;
 update pg_temp.minute_slot set reserved_at=clock_timestamp()-interval '61 seconds';
 update pg_temp.pilot set reserved_count=29;
 if pg_temp.m5_assistant_admit_v2(true)<>'reserved' then raise exception 'final slot';end if;
 if pg_temp.m5_assistant_admit_v2(false)<>'allowed' then raise exception 'postflight';end if;
 if pg_temp.m5_assistant_admit_v2(true)<>'quota' then raise exception 'day cap';end if;
 update pg_temp.pilot set reserved_day=qd-1;
 update pg_temp.participant set reserved_day=qd-1 where actor=a;
 if pg_temp.m5_assistant_admit_v2(true)<>'reserved' then raise exception 'reset';end if;
 if (select reserved_count from pg_temp.pilot)<>1 or (select reserved_count from pg_temp.participant where actor=a)<>1 then raise exception 'bad count';end if;
end;
$test$;
drop function pg_temp.m5_assistant_admit_v2(boolean);
drop function pg_temp.expect_denied();
drop function pg_temp.owner();
drop function pg_temp.uid(jsonb);
select 'PASS' as budget_test;
