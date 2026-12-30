-- Offline proposal only. No change to any hosted package.
-- Completed sessions only. A reviewed UI must bind preview, confirm and recovery.
begin;
create table noura_workout_private.removal_tickets (
 owner_id uuid not null references public.profiles(id) on delete cascade,
 command_key uuid not null,
 session_id uuid not null,
 expected_version int not null check (expected_version>0),
 login_id uuid not null,
 challenge uuid not null default gen_random_uuid(),
 expires_at timestamptz not null,
 removed_at timestamptz,
 primary key(owner_id,command_key)
);
create unique index workout_one_removal on noura_workout_private.removal_tickets(session_id)
 where removed_at is not null;
alter table noura_workout_private.removal_tickets enable row level security;
revoke all on noura_workout_private.removal_tickets from public,anon,authenticated;

create function noura_workout_writer.guard_removed_workout() returns trigger
language plpgsql security definer set search_path='' as $guard$
begin
 if exists(select 1 from noura_workout_private.removal_tickets
           where session_id=new.id and removed_at is not null) then
   raise exception using errcode='WQ002',message='Workout version conflict';
 end if;
 return new;
end;
$guard$;
revoke all on function noura_workout_writer.guard_removed_workout() from public,anon,authenticated;
create trigger prevent_removed_workout_reuse before insert on public.workout_sessions
 for each row execute function noura_workout_writer.guard_removed_workout();

create function noura_workout_writer.remove_session_v1(
 p_mode text, p_key uuid, p_session uuid, p_version integer, p_proof uuid default null
) returns jsonb language plpgsql volatile security definer set search_path='' as $remove$
declare
 u uuid;
 sid uuid;
 ticket noura_workout_private.removal_tickets%rowtype;
 latest public.workout_sessions%rowtype;
 hidden constant jsonb := '{"status":"unavailable"}'::jsonb;
begin
 u:=noura_workout_writer.owner();
 if u is null or p_key is null or p_session is null or p_mode is null
    or p_mode not in ('preview','confirm','lookup','cancel')
    or p_version is null or p_version<1
    or ((p_mode in ('confirm','cancel')) <> (p_proof is not null))
 then return hidden; end if;
 perform pg_advisory_xact_lock(hashtextextended('noura-workout-owner:'||u::text,0));
 if noura_workout_writer.owner() is distinct from u then return hidden; end if;
 sid:=(auth.jwt()->>'session_id')::uuid;
 select * into ticket from noura_workout_private.removal_tickets
    where owner_id=u and command_key=p_key for update;
 if found then
   if ticket.session_id<>p_session or ticket.expected_version<>p_version then return hidden; end if;
   if ticket.removed_at is not null then
     if p_mode='lookup' or (p_mode='confirm' and ticket.challenge=p_proof and ticket.login_id=sid) then
       return jsonb_build_object('status','removed','key',p_key,'session',p_session,
         'version',p_version,'at',ticket.removed_at,'replayed',true);
     end if;
     return hidden;
   end if;
   if ticket.login_id is distinct from sid then return hidden; end if;
   if p_mode='cancel' and ticket.challenge=p_proof then
     update noura_workout_private.removal_tickets set expires_at='-infinity'
       where owner_id=u and command_key=p_key;
     return jsonb_build_object('status','cancelled','key',p_key);
   end if;
   if ticket.expires_at<=clock_timestamp() then
     return jsonb_build_object('status','closed','key',p_key);
   end if;
   if p_mode='lookup' then return jsonb_build_object('status','pending','key',p_key); end if;
 elsif p_mode<>'preview' then return hidden;
 end if;

 select * into latest from public.workout_sessions where owner_id=u and id=p_session
   and version=p_version and status='completed' for update;
 if not found then return hidden; end if;
 if p_mode='preview' then
   if ticket.command_key is null then
     insert into noura_workout_private.removal_tickets
       (owner_id,command_key,session_id,expected_version,login_id,expires_at)
       values(u,p_key,p_session,p_version,sid,clock_timestamp()+interval '3 minutes')
       returning * into ticket;
   end if;
   return jsonb_build_object('status','preview','key',p_key,'session',p_session,
      'version',p_version,'date',latest.workout_date,'title',latest.title,
      'sets',(select count(*) from public.workout_sets where owner_id=u and session_id=p_session),
      'proof',ticket.challenge,'expires',ticket.expires_at);
 end if;
 if p_mode<>'confirm' or ticket.challenge is distinct from p_proof or ticket.expires_at<=clock_timestamp()
   or noura_workout_writer.owner() is distinct from u then return hidden; end if;
 delete from public.workout_sessions where owner_id=u and id=p_session and version=p_version and status='completed';
 if not found then return hidden; end if;
 update noura_workout_private.removal_tickets set removed_at=clock_timestamp()
    where owner_id=u and command_key=p_key and removed_at is null returning * into strict ticket;
 return jsonb_build_object('status','removed','key',p_key,'session',p_session,
   'version',p_version,'at',ticket.removed_at,'replayed',false);
end;
$remove$;
revoke all on function noura_workout_writer.remove_session_v1(text,uuid,uuid,integer,uuid)
 from public,anon,authenticated;
grant execute on function noura_workout_writer.remove_session_v1(text,uuid,uuid,integer,uuid) to authenticated;
commit;
