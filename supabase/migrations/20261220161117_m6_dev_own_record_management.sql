-- DEV: every profile may manage its own records through the existing RPC.
-- No changes to data table grants, RLS, receipt checks or other pilot features.
set local lock_timeout = '4s';
set local statement_timeout = '15s';

create function noura_workout_private.enrol_removal_member_v1()
returns trigger language plpgsql security definer set search_path = ''
as $enrol$
begin
  if tg_relid <> 'public.profiles'::regclass or tg_op <> 'INSERT' then
    raise exception 'Unexpected membership source';
  end if;
  insert into noura_workout_private.removal_members(owner_id, enabled)
  values (new.id, true) on conflict (owner_id) do nothing;
  return new;
end
$enrol$;

revoke all on function noura_workout_private.enrol_removal_member_v1()
from public, anon, authenticated;

create trigger enrol_removal_member_v1
after insert on public.profiles
for each row execute function noura_workout_private.enrol_removal_member_v1();

-- Install the trigger before backfill. Never reactivate an explicit revocation.
insert into noura_workout_private.removal_members(owner_id, enabled)
select p.id, true from public.profiles p
on conflict (owner_id) do nothing;

