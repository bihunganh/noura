-- NOURA DEV 7016. Single transaction, no business rows changed by installation.
set local lock_timeout='4s';
set local statement_timeout='15s';
do $check$
begin
 if current_user <> 'postgres' or (select count(*) from noura_m5.food_pilot)<>1
 or not exists(select from noura_m5.food_pilot where food_enabled)
 or to_regprocedure('public.delete_food_log_entry(uuid,integer,uuid)') is null
 or to_regprocedure('noura_workout_writer.owner()') is null
 or not has_schema_privilege('authenticated','noura_workout_writer','usage')
 then raise exception 'Check removal prerequisites'; end if;
end;$check$;
create table noura_workout_private.removal_members (
 owner_id uuid primary key references public.profiles(id) on delete cascade,
 enabled boolean not null default false
);
alter table noura_workout_private.removal_members enable row level security;
revoke all on noura_workout_private.removal_members from public,anon,authenticated;
insert into noura_workout_private.removal_members select actor,true from noura_m5.food_pilot where food_enabled;
create table noura_workout_private.removal_tickets (
 owner_id uuid not null references public.profiles(id) on delete cascade,
 command_key uuid not null,
 kind text not null check(kind in ('food','workout')),
 issued_at timestamptz not null default clock_timestamp(),
 session_id uuid not null,
 expected_version int not null check (expected_version>0),
 login_id uuid not null,
 challenge uuid not null default gen_random_uuid(),
 expires_at timestamptz not null,
 removed_at timestamptz,
 primary key(owner_id,command_key)
);
create unique index workout_one_removal on noura_workout_private.removal_tickets(kind,session_id)
 where removed_at is not null;
alter table noura_workout_private.removal_tickets enable row level security;
revoke all on noura_workout_private.removal_tickets from public,anon,authenticated;

create function noura_workout_writer.guard_removed_workout() returns trigger
language plpgsql security definer set search_path='' as $guard$
begin
 if exists(select 1 from noura_workout_private.removal_tickets
           where kind='workout' and session_id=new.id and removed_at is not null) then
   raise exception using errcode='WQ002',message='Workout version conflict';
 end if;
 return new;
end;
$guard$;
revoke all on function noura_workout_writer.guard_removed_workout() from public,anon,authenticated;
create trigger prevent_removed_workout_reuse before insert on public.workout_sessions
 for each row execute function noura_workout_writer.guard_removed_workout();

create function noura_workout_writer.remove_record_v1(
 p_kind text, p_mode text, p_key uuid, p_session uuid, p_version integer, p_proof uuid default null
) returns jsonb language plpgsql volatile security definer set search_path='' as $remove$
declare
 u uuid;
 sid uuid;
 ticket noura_workout_private.removal_tickets%rowtype;
 latest public.workout_sessions%rowtype;
 item public.food_log_entries%rowtype;
 meta jsonb;
 food_result record;
 hidden constant jsonb := '{"status":"unavailable"}'::jsonb;
begin
 u:=noura_workout_writer.owner();
 if p_kind is null or p_kind not in ('food','workout') or u is null or p_key is null or p_session is null or p_mode is null
    or p_mode not in ('preview','confirm','lookup','cancel')
    or p_version is null or p_version<0 or (p_version=0 and p_mode<>'preview')
    or ((p_mode in ('confirm','cancel')) <> (p_proof is not null))
 then return hidden; end if;
 if not exists(select from noura_workout_private.removal_members m where m.owner_id=u and (m.enabled or p_mode in ('lookup','cancel')) for share) then return hidden; end if;
 perform pg_advisory_xact_lock(hashtextextended('noura-workout-owner:'||u::text,0));
 if noura_workout_writer.owner() is distinct from u then return hidden; end if;
 sid:=(auth.jwt()->>'session_id')::uuid;
 select * into ticket from noura_workout_private.removal_tickets
    where owner_id=u and command_key=p_key for update;
 if found then
   if p_version=0 then p_version:=ticket.expected_version; end if;
   if ticket.kind<>p_kind or ticket.session_id<>p_session or ticket.expected_version<>p_version then return hidden; end if;
   if ticket.removed_at is not null then
     if p_mode='lookup' or (p_mode='confirm' and ticket.challenge=p_proof and ticket.login_id=sid) then
       return jsonb_build_object('status','removed','kind',p_kind,'key',p_key,'session',p_session,
         'version',p_version,'at',ticket.removed_at,'replayed',true);
     end if;
     return hidden;
   end if;
   if ticket.login_id is distinct from sid and p_mode<>'lookup' then return hidden; end if;
   if p_mode='cancel' and ticket.challenge=p_proof then
     update noura_workout_private.removal_tickets set expires_at='-infinity'
       where owner_id=u and command_key=p_key;
     return jsonb_build_object('status','cancelled','kind',p_kind,'key',p_key);
   end if;
   if ticket.expires_at<=clock_timestamp() then
     return jsonb_build_object('status','closed','kind',p_kind,'key',p_key);
   end if;
   if p_mode='lookup' then return jsonb_build_object('status','pending','kind',p_kind,'key',p_key); end if;
 elsif p_mode<>'preview' then return hidden;
 end if;

 if p_kind='workout' then
   select * into latest from public.workout_sessions where owner_id=u and id=p_session
     and status='completed' for update;
   if not found then return hidden; end if;
   if p_version=0 and p_mode='preview' then p_version:=latest.version; end if;
   if latest.version<>p_version then return hidden; end if;
   meta:=jsonb_build_object('date',latest.workout_date,'title',latest.title,
     'sets',(select count(*) from public.workout_sets where owner_id=u and session_id=p_session));
 else
   select * into item from public.food_log_entries where user_id=u and id=p_session for update;
   if not found then return hidden; end if;
   if p_version=0 and p_mode='preview' then p_version:=item.version; end if;
   if item.version<>p_version then return hidden; end if;
   meta:=jsonb_build_object('date',item.diary_date,'title',item.food_name_snapshot,
     'grams',item.quantity_grams,'meal',item.meal_number);
 end if;
 if p_mode='preview' then
   if ticket.command_key is null then
     if (select count(*) from noura_workout_private.removal_tickets where owner_id=u and issued_at>clock_timestamp()-interval '60 seconds')>=10
       then return jsonb_build_object('status','limited'); end if;
     delete from noura_workout_private.removal_tickets where owner_id=u and removed_at is null
        and expires_at<clock_timestamp()-interval '1 day' and issued_at<clock_timestamp()-interval '1 day';
     insert into noura_workout_private.removal_tickets
       (owner_id,command_key,kind,session_id,expected_version,login_id,expires_at)
       values(u,p_key,p_kind,p_session,p_version,sid,clock_timestamp()+interval '3 minutes')
       returning * into ticket;
   end if;
   return meta||jsonb_build_object('status','preview','kind',p_kind,'key',p_key,'session',p_session,
      'version',p_version,
      'proof',ticket.challenge,'expires',ticket.expires_at);
 end if;
 if p_mode<>'confirm' or ticket.challenge is distinct from p_proof or ticket.expires_at<=clock_timestamp()
   or noura_workout_writer.owner() is distinct from u then return hidden; end if;
 if p_kind='workout' then
   delete from public.workout_sessions where owner_id=u and id=p_session and version=p_version and status='completed';
   if not found then return hidden; end if;
 else
   select * into strict food_result from public.delete_food_log_entry(p_session,p_version,p_key);
   if food_result.resource_id is distinct from p_session or food_result.replayed is distinct from false or
      exists(select from public.food_log_entries where id=p_session and user_id=u)
   then raise exception 'Recheck diary result'; end if;
 end if;
 update noura_workout_private.removal_tickets set removed_at=clock_timestamp()
    where owner_id=u and command_key=p_key and removed_at is null returning * into strict ticket;
 return jsonb_build_object('status','removed','kind',p_kind,'key',p_key,'session',p_session,
   'version',p_version,'at',ticket.removed_at,'replayed',false);
end;
$remove$;
revoke all on function noura_workout_writer.remove_record_v1(text,text,uuid,uuid,integer,uuid)
 from public,anon,authenticated;
grant execute on function noura_workout_writer.remove_record_v1(text,text,uuid,uuid,integer,uuid) to authenticated;
create function public.m5_remove_record_v1(p_kind text,p_mode text,p_key uuid,p_session uuid,p_version integer,p_proof uuid default null)
 returns jsonb language sql volatile security invoker set search_path='' as $body$
 select noura_workout_writer.remove_record_v1(p_kind,p_mode,p_key,p_session,p_version,p_proof);
$body$;
revoke all on function public.m5_remove_record_v1(text,text,uuid,uuid,integer,uuid) from public,anon,authenticated;
grant execute on function public.m5_remove_record_v1(text,text,uuid,uuid,integer,uuid) to authenticated;
